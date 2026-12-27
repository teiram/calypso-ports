// RAM and ROM of the master CPU in the SDRAM, 50 MHz. An access takes 8 clocks, and the data of a
// read is ready 6 clocks after it starts. The CPU goes first, and has more than 40 clocks.
//
//   0000-7fff RAM
//   8000-ffff ROM

module memory(
    input clk,
    input init,

    input cpu_rd,
    input cpu_wr,
    input [15:0] cpu_addr,
    input [7:0] cpu_din,
    output reg [7:0] cpu_dout,

    // loading, and the file of the battery RAM
    input aux_rd,
    input aux_wr,
    input [15:0] aux_addr,
    input [7:0] aux_din,
    output reg [7:0] aux_dout,
    output reg aux_done,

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

    localparam START = 14'd12500; // 250 us
    localparam REFRESH_CLKS = 9'd380; // 7.6 us

    reg [2:0] command;
    reg [15:0] dq;
    reg dq_out;

    assign {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} = command;
    assign SDRAM_nCS = 1'b0;
    assign SDRAM_CKE = 1'b1;
    assign SDRAM_DQ = dq_out ? dq : 16'hzzzz;

    reg [13:0] start;
    reg [2:0] state;
    reg [8:0] refresh;
    reg cpu_ask;
    reg cpu_write;
    reg aux_ask;
    reg aux_write;
    reg for_cpu;
    reg writing;
    reg [15:0] at;
    reg [7:0] data;

    initial begin
        start = START;
        state = 3'd0;
        command = NOP;
        dq_out = 1'b0;
        cpu_ask = 1'b0;
        aux_ask = 1'b0;
        refresh = 9'd0;
    end

    always @(posedge clk) begin
        command <= NOP;
        dq_out <= 1'b0;
        aux_done <= 1'b0;
        if (refresh != REFRESH_CLKS)
            refresh <= refresh + 9'd1;

        if (init) begin
            start <= START;
            state <= 3'd0;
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
            state <= state + 3'd1;
            case (state)
                3'd0: begin
                    state <= 3'd0;
                    if (~cpu_ask & refresh == REFRESH_CLKS) begin
                        refresh <= 9'd0;
                        command <= REFRESH;
                        writing <= 1'b1;
                        for_cpu <= 1'b1;
                        state <= 3'd3;
                    end else if (cpu_ask | aux_ask) begin
                        command <= ACTIVE;
                        SDRAM_BA <= 2'd0;
                        SDRAM_A <= {6'd0, cpu_ask ? cpu_addr[15:9] : aux_addr[15:9]};
                        at <= cpu_ask ? cpu_addr : aux_addr;
                        data <= cpu_ask ? cpu_din : aux_din;
                        writing <= cpu_ask ? cpu_write : aux_write;
                        for_cpu <= cpu_ask;
                        if (cpu_ask)
                            cpu_ask <= 1'b0;
                        else
                            aux_ask <= 1'b0;
                        state <= 3'd1;
                    end
                end
                3'd2: begin
                    command <= writing ? WRITE : READ;
                    SDRAM_A <= {5'b00100, at[8:1]}; // with precharge
                    {SDRAM_DQMH, SDRAM_DQML} <= writing ? {~at[0], at[0]} : 2'b00;
                    dq <= {data, data};
                    dq_out <= writing;
                end
                3'd5: if (~writing) begin
                    if (for_cpu)
                        cpu_dout <= at[0] ? SDRAM_DQ[15:8] : SDRAM_DQ[7:0];
                    else
                        aux_dout <= at[0] ? SDRAM_DQ[15:8] : SDRAM_DQ[7:0];
                end
                3'd6: aux_done <= ~for_cpu;
                default: ;
            endcase
        end

        if (cpu_rd | cpu_wr) begin
            cpu_ask <= 1'b1;
            cpu_write <= cpu_wr;
        end
        if (aux_rd | aux_wr) begin
            aux_ask <= 1'b1;
            aux_write <= aux_wr;
        end
    end

endmodule
