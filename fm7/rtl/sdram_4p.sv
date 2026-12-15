// SDRAM controller, four read/write ports with fixed priority (port 0 first).
//
// Toggle handshake: the client changes req with the other inputs stable and waits for
// ack == req. Every read returns the aligned 32-bit word of the address (two columns),
// every write is one byte. A port gets one 8-clock slot per access, refresh takes one
// slot when due.
// Meant for ~96 MHz, with SDRAM_CLK coming from a shifted PLL output (see fm7.sdc).

module sdram_4p #(
    parameter MHZ = 96
) (
    input clk,
    input init,
    output reg ready,

    output reg [11:0] sd_a,
    output reg [1:0] sd_ba,
    output reg [1:0] sd_dqm,
    output sd_ncs,
    output sd_nras,
    output sd_ncas,
    output sd_nwe,
    output reg [15:0] sd_dq_o,
    output reg sd_dq_oe,
    input [15:0] sd_dq_i,

    input [3:0] req,
    output reg [3:0] ack,
    input [3:0] we,
    input [22:0] addr0,
    input [22:0] addr1,
    input [22:0] addr2,
    input [22:0] addr3,
    input [7:0] din1,
    input [7:0] din2,
    input [7:0] din3,
    output reg [31:0] dout0,
    output reg [31:0] dout1,
    output reg [31:0] dout2,
    output reg [31:0] dout3
);

    localparam CMD_NOP = 4'b0111;
    localparam CMD_ACTIVE = 4'b0011;
    localparam CMD_READ = 4'b0101;
    localparam CMD_WRITE = 4'b0100;
    localparam CMD_PRECHARGE = 4'b0010;
    localparam CMD_REFRESH = 4'b0001;
    localparam CMD_MODE = 4'b0000;

    // single access, CAS latency 2, burst length 1
    localparam [11:0] MODE = 12'b00_1_00_010_0_000;

    // 64 ms / 4096 rows
    localparam [11:0] REFRESH_CLKS = 12'(15 * MHZ);
    // 200 us of 8-clock slots
    localparam [12:0] INIT_SLOTS = 13'(25 * MHZ + 16);

    reg [3:0] cmd;
    assign sd_ncs = cmd[3];
    assign sd_nras = cmd[2];
    assign sd_ncas = cmd[1];
    assign sd_nwe = cmd[0];

    reg [2:0] t;
    reg [12:0] init_cnt;
    reg [11:0] rfsh_cnt;
    reg rfsh_due;
    reg [15:0] dq_in;

    reg busy;
    reg is_we;
    reg [1:0] port;
    reg [22:0] a;
    reg [7:0] d;
    reg [15:0] lo;

    wire [3:0] pend = req ^ ack;
    reg [1:0] sel;
    reg [22:0] sel_a;
    reg [7:0] sel_d;
    always @(*) begin
        sel = pend[0] ? 2'd0 : pend[1] ? 2'd1 : pend[2] ? 2'd2 : 2'd3;
        case (sel)
            2'd0: {sel_a, sel_d} = {addr0, 8'd0};
            2'd1: {sel_a, sel_d} = {addr1, din1};
            2'd2: {sel_a, sel_d} = {addr2, din2};
            default: {sel_a, sel_d} = {addr3, din3};
        endcase
    end

    always @(posedge clk) begin
        dq_in <= sd_dq_i;
        cmd <= CMD_NOP;
        sd_dqm <= 2'b11;
        sd_dq_oe <= 1'b0;
        t <= t + 3'd1;

        if (rfsh_cnt == REFRESH_CLKS) begin
            rfsh_cnt <= 12'd0;
            rfsh_due <= 1'b1;
        end else begin
            rfsh_cnt <= rfsh_cnt + 12'd1;
        end

        if (init) begin
            t <= 3'd0;
            init_cnt <= INIT_SLOTS;
            ready <= 1'b0;
            busy <= 1'b0;
            ack <= 4'd0;
            rfsh_cnt <= 12'd0;
            rfsh_due <= 1'b0;
        end else if (!ready) begin
            if (t == 3'd0) begin
                init_cnt <= init_cnt - 13'd1;
                if (init_cnt == 13'd12) begin
                    cmd <= CMD_PRECHARGE;
                    sd_a[10] <= 1'b1;
                end else if (init_cnt < 13'd12 && init_cnt > 13'd2) begin
                    cmd <= CMD_REFRESH;
                end else if (init_cnt == 13'd2) begin
                    cmd <= CMD_MODE;
                    sd_a <= MODE;
                    sd_ba <= 2'b00;
                end else if (init_cnt == 13'd1) begin
                    ready <= 1'b1;
                end
            end
        end else begin
            case (t)
                3'd0: begin
                    busy <= 1'b0;
                    if (rfsh_due) begin
                        cmd <= CMD_REFRESH;
                        rfsh_due <= 1'b0;
                    end else if (pend != 4'd0) begin
                        busy <= 1'b1;
                        cmd <= CMD_ACTIVE;
                        port <= sel;
                        a <= sel_a;
                        d <= sel_d;
                        is_we <= we[sel];
                        sd_ba <= sel_a[22:21];
                        sd_a <= sel_a[20:9];
                    end else begin
                        // nothing to do: look again on the next clock
                        t <= 3'd0;
                    end
                end

                3'd2: if (busy) begin
                    if (is_we) begin
                        cmd <= CMD_WRITE;
                        sd_a <= {4'b0100, a[8:1]};
                        sd_dqm <= {~a[0], a[0]};
                        sd_dq_o <= {d, d};
                        sd_dq_oe <= 1'b1;
                        ack[port] <= req[port];
                    end else begin
                        cmd <= CMD_READ;
                        sd_a <= {4'b0000, a[8:2], 1'b0};
                        sd_dqm <= 2'b00;
                    end
                end

                3'd3: if (busy && !is_we) begin
                    cmd <= CMD_READ;
                    sd_a <= {4'b0100, a[8:2], 1'b1};
                    sd_dqm <= 2'b00;
                end

                3'd6: lo <= dq_in;

                3'd7: if (busy && !is_we) begin
                    case (port)
                        2'd0: dout0 <= {dq_in, lo};
                        2'd1: dout1 <= {dq_in, lo};
                        2'd2: dout2 <= {dq_in, lo};
                        default: dout3 <= {dq_in, lo};
                    endcase
                    ack[port] <= req[port];
                end

                default: ;
            endcase
        end
    end

endmodule
