// RAM, IPL ROM and kanji ROM of the SMC-777 in the SDRAM, with the clock of the machine (32 MHz).
// The data of a read is ready 5 clocks after the request, and the Z80 takes it after 8. The
// refresh goes after each access: the next one is never less than 16 clocks later.
//
//   00000-0ffff RAM
//   10000-      boot.rom: IPL ROM, and the kanji ROM from 14000

module memory(
    input clk,
    input init,

    input rd,
    input wr,
    input rom,
    input [15:0] addr,
    input [7:0] din,
    output reg [7:0] dout,
    input kanji_rd,
    input [17:0] kanji_addr,

    input load_wr,
    input [17:0] load_addr,
    input [7:0] load_din,

    output reg [12:0] SDRAM_A,
    inout [15:0] SDRAM_DQ,
    output reg SDRAM_DQML,
    output reg SDRAM_DQMH,
    output SDRAM_nCS,
    output SDRAM_nRAS,
    output SDRAM_nCAS,
    output SDRAM_nWE,
    output reg [1:0] SDRAM_BA,
    output SDRAM_CKE
);

    localparam NOP = 3'b111;
    localparam ACTIVE = 3'b011;
    localparam READ = 3'b101;
    localparam WRITE = 3'b100;
    localparam PRECHARGE = 3'b010;
    localparam REFRESH = 3'b001;
    localparam MODE = 3'b000;

    localparam START = 14'd8000; // 250 us
    localparam QUIET = 8'd250; // without accesses, 7.8 us

    reg [2:0] command;
    reg [15:0] dq;
    reg dq_out;

    assign {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} = command;
    assign SDRAM_nCS = 1'b0;
    assign SDRAM_CKE = 1'b1;
    assign SDRAM_DQ = dq_out ? dq : 16'hzzzz;

    reg [13:0] start;
    reg [3:0] state;
    reg [7:0] quiet;
    reg old_rd;
    reg old_wr;
    reg old_kanji;
    reg load;
    reg [18:0] load_at;
    reg [7:0] load_data;
    reg writing;
    reg [18:0] at;
    reg [7:0] data;

    wire ask_rd = rd & ~old_rd;
    wire ask_wr = wr & ~old_wr;
    wire ask_kanji = kanji_rd & ~old_kanji;
    wire [18:0] cpu_at = ask_kanji ? 19'h14000 + {1'b0, kanji_addr} : {2'b00, ask_rd & rom, addr};
    wire [18:0] next_at = ask_rd | ask_wr | ask_kanji ? cpu_at : load_at;

    initial begin
        start = START;
        state = 4'd0;
        command = NOP;
        dq_out = 1'b0;
        load = 1'b0;
        {old_rd, old_wr, old_kanji} = 3'd0;
        quiet = 8'd0;
    end

    always @(posedge clk) begin
        command <= NOP;
        dq_out <= 1'b0;

        if (load_wr) begin
            load <= 1'b1;
            load_at <= 19'h10000 + {1'b0, load_addr};
            load_data <= load_din;
        end

        if (init) begin
            start <= START;
            state <= 4'd0;
        end else if (start != 14'd0) begin
            start <= start - 14'd1;
            {SDRAM_DQMH, SDRAM_DQML} <= 2'b11;
            case (start)
                14'd60: begin
                    command <= PRECHARGE;
                    SDRAM_A <= 13'h0400;
                end
                14'd50, 14'd40: command <= REFRESH;
                14'd20: begin
                    command <= MODE;
                    SDRAM_BA <= 2'd0;
                    SDRAM_A <= 13'h0220; // a word, CAS latency 2
                end
                default: ;
            endcase
        end else begin
            state <= state + 4'd1;
            quiet <= quiet + 8'd1;
            case (state)
                4'd0: begin
                    state <= 4'd0;
                    old_rd <= rd;
                    old_wr <= wr;
                    old_kanji <= kanji_rd;
                    if (ask_rd | ask_wr | ask_kanji | load) begin
                        command <= ACTIVE;
                        SDRAM_BA <= 2'd0;
                        SDRAM_A <= {3'd0, next_at[18:9]};
                        at <= next_at;
                        data <= ask_wr ? din : load_data;
                        writing <= ~ask_rd & ~ask_kanji;
                        if (~(ask_rd | ask_wr | ask_kanji))
                            load <= load_wr;
                        state <= 4'd1;
                    end else if (quiet >= QUIET) begin
                        quiet <= 8'd0;
                        command <= REFRESH;
                        state <= 4'd8;
                    end
                end
                4'd1: begin
                    command <= writing ? WRITE : READ;
                    SDRAM_A <= {5'b00100, at[8:1]}; // with precharge
                    {SDRAM_DQMH, SDRAM_DQML} <= writing ? {~at[0], at[0]} : 2'b00;
                    dq <= {data, data};
                    dq_out <= writing;
                end
                4'd4: if (~writing) dout <= at[0] ? SDRAM_DQ[15:8] : SDRAM_DQ[7:0];
                4'd6: begin
                    quiet <= 8'd0;
                    command <= REFRESH;
                end
                4'd9: state <= 4'd0;
                default: ;
            endcase
        end
    end

endmodule
