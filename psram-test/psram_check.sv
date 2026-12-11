// Random data test of the PSRAM. The contents are a hash of the address and a seed that
// changes every pass, or a fixed pattern that switches the four data lines at once on
// every clock (F0F0) or on every second one (FF00). A pass writes the whole chip and reads it back word by word, in
// bursts of 32, and then with MIXED_OPS random operations as a frame buffer does:
// bursts of 1 to 32 words from any address, and word and byte writes in between, which
// repeat the data already there.

module psram_check #(
    parameter AW = 22,
    parameter MIXED_OPS = 4194304,
    parameter START_BIT = 28
) (
    input clk,
    input reset,
    input [1:0] pattern,        // 0 random, 1 F0F0, 2 FF00

    output reg [21:0] addr,
    output reg [15:0] din,
    output reg [1:0] wtbt,
    output reg [5:0] rlen,
    output reg rd,
    output reg we,
    input [15:0] dout,
    input dvalid,
    input ready,

    output reg reading,
    output in_fill,             // only writes
    output in_reads,            // only reads
    output reg [3:0] bad_lines, // data lines seen wrong
    output progress,
    output reg [2:0] passes,
    output reg single_err,
    output reg burst_err,
    output reg mixed_err
);

localparam P_FILL = 2'd0;
localparam P_SINGLE = 2'd1;
localparam P_BURST = 2'd2;
localparam P_MIXED = 2'd3;

typedef enum bit [2:0] {
    S_START,
    S_NEXT,
    S_HASH,
    S_REQ,
    S_BUSY,
    S_DONE
} state_t;

state_t state = S_START;
reg [1:0] phase;
reg [START_BIT:0] start_cnt = 'd0;
reg [22:0] ops;
reg [1:0] hash_cnt;
reg [15:0] seed;
reg [31:0] rnd = 32'h1;
reg is_write;

// hash, two clocks after its address
reg [21:0] h_addr;
reg [35:0] h_mul;
reg [15:0] h_out;
always @(posedge clk) begin
    h_mul <= {h_addr[17:0] ^ {2{seed[8:0]}}} * 18'h2d4b5;
    case (pattern)
        2'd1: h_out <= 16'hf0f0;
        2'd2: h_out <= 16'hff00;
        default: h_out <= h_mul[31:16] ^ h_mul[15:0] ^ seed ^ {h_addr[21:18], 12'd0};
    endcase
end

// checker: the next word of a burst comes 4 clocks later
reg [15:0] chk_dout;
reg [2:0] chk_valid = 3'b000;
reg [1:0] chk_phase;
reg bad;
reg [3:0] bad_sio;
wire [15:0] diff = chk_dout ^ h_out;

wire [5:0] rnd_len = {1'b0, rnd[26:22]} + 6'd1;
wire [9:0] page_left = 10'd512 - {1'b0, rnd[8:0]};
wire [21:0] last = {{(22-AW){1'b0}}, {AW{1'b1}}};
wire sweep_end = phase == P_BURST ? addr[21:5] == last[21:5] : addr == last;

assign in_fill = phase == P_FILL;
assign in_reads = phase == P_SINGLE || phase == P_BURST;
assign progress = phase == P_MIXED ? ops[21] : addr[AW-1];

always @(posedge clk) begin
    rd <= 1'b0;
    we <= 1'b0;
    rnd <= {rnd[30:0], rnd[31] ^ rnd[21] ^ rnd[1] ^ rnd[0]};

    chk_valid <= {chk_valid[1:0], dvalid};
    chk_dout <= dout;
    chk_phase <= phase;
    bad <= chk_dout != h_out;
    bad_sio <= diff[3:0] | diff[7:4] | diff[11:8] | diff[15:12];
    if (chk_valid[0])
        h_addr <= h_addr + 22'd1;
    if (chk_valid[1] & bad) begin
        bad_lines <= bad_lines | bad_sio;
        case (chk_phase)
            P_SINGLE: single_err <= 1'b1;
            P_BURST: burst_err <= 1'b1;
            default: mixed_err <= 1'b1;
        endcase
    end

    case (state)
        S_START: begin
            start_cnt <= start_cnt + 1'd1;
            if (start_cnt[START_BIT] && ready) begin
                phase <= P_FILL;
                addr <= 22'd0;
                state <= S_NEXT;
            end
        end

        // choose the operation
        S_NEXT: begin
            is_write <= phase == P_FILL;
            wtbt <= 2'b11;
            rlen <= phase == P_BURST ? 6'd32 : 6'd1;
            if (phase == P_MIXED) begin
                addr <= rnd[21:0] & last;
                is_write <= rnd[27];
                if (rnd[27])
                    wtbt <= rnd[29:28] == 2'b00 ? 2'b11 : rnd[29:28];
                else
                    rlen <= {4'd0, rnd_len} > page_left ? page_left[5:0] : rnd_len;
            end
            reading <= phase != P_FILL;
            hash_cnt <= 2'd3;
            state <= S_HASH;
        end
        S_HASH: begin
            h_addr <= addr;
            hash_cnt <= hash_cnt - 2'd1;
            if (hash_cnt == 2'd0)
                state <= S_REQ;
        end
        S_REQ:
            if (ready) begin
                // the byte that must not be written carries wrong data
                din <= {wtbt[1] ? h_out[15:8] : ~h_out[15:8], wtbt[0] ? h_out[7:0] : ~h_out[7:0]};
                we <= is_write;
                rd <= ~is_write;
                state <= S_BUSY;
            end
        S_BUSY:
            if (!ready && !rd && !we)
                state <= S_DONE;
        S_DONE:
            if (ready && chk_valid == 3'b000 && !dvalid) begin
                state <= S_NEXT;
                if (phase == P_MIXED) begin
                    ops <= ops + 23'd1;
                    if (ops == MIXED_OPS - 1) begin
                        phase <= P_FILL;
                        addr <= 22'd0;
                        seed <= rnd[15:0];
                        passes <= passes + 3'd1;
                    end
                end else if (sweep_end) begin
                    phase <= phase + 2'd1;
                    addr <= 22'd0;
                    ops <= 23'd0;
                end else
                    addr <= addr + (phase == P_BURST ? 22'd32 : 22'd1);
            end
        default:
            state <= S_START;
    endcase

    if (reset) begin
        state <= S_START;
        start_cnt <= 'd0;
        phase <= P_FILL;
        addr <= 22'd0;
        seed <= 16'h1234;
        passes <= 3'd0;
        reading <= 1'b0;
        chk_valid <= 3'b000;
        single_err <= 1'b0;
        burst_err <= 1'b0;
        mixed_err <= 1'b0;
        bad_lines <= 4'b0000;
    end
end

endmodule
