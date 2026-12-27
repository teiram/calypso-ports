// RAM and ROM of the master CPU and RAM of the TF-20 in the SDRAM, 50 MHz. An access takes 8 clocks,
// and the data of a read is ready 6 clocks after it starts. The CPU goes first, and has more than
// 40 clocks. The Z80 of the TF-20 waits for its data, 30 clocks at the most.
//
//   00000-07fff RAM
//   08000-0ffff ROM
//   10000-1ffff RAM of the TF-20
//   20000-21fff option ROM, at 6000 for the CPU

module memory(
    input clk,
    input init,

    input cpu_rd,
    input cpu_wr,
    input [15:0] cpu_addr,
    input cpu_option, // the option ROM
    input [7:0] cpu_din,
    output reg [7:0] cpu_dout,

    input fd_rd,
    input fd_wr,
    input [15:0] fd_addr,
    input [7:0] fd_din,
    output reg [7:0] fd_dout,
    output reg fd_done,

    // loading of the option ROM. It has its own request, as the RAM can still be clearing, or reading
    // its file, when it arrives. The address and the data stay until the next byte
    input option_wr,
    input [12:0] option_addr,
    input [7:0] option_din,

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
    reg fd_ask;
    reg fd_write;
    reg option_ask;
    reg aux_ask;
    reg aux_write;
    reg for_cpu;
    reg for_fd;
    reg for_aux;
    reg writing;
    reg [17:0] at;
    reg [7:0] data;
    wire [17:0] next_at = cpu_ask ? (cpu_option ? {5'b10000, cpu_addr[12:0]} : {2'b00, cpu_addr}) :
        fd_ask ? {2'b01, fd_addr} : option_ask ? {5'b10000, option_addr} : {2'b00, aux_addr};

    initial begin
        start = START;
        state = 3'd0;
        command = NOP;
        dq_out = 1'b0;
        cpu_ask = 1'b0;
        fd_ask = 1'b0;
        option_ask = 1'b0;
        aux_ask = 1'b0;
        refresh = 9'd0;
    end

    always @(posedge clk) begin
        command <= NOP;
        dq_out <= 1'b0;
        fd_done <= 1'b0;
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
                        for_cpu <= 1'b0;
                        for_fd <= 1'b0;
                        for_aux <= 1'b0;
                        state <= 3'd3;
                    end else if (cpu_ask | fd_ask | option_ask | aux_ask) begin
                        command <= ACTIVE;
                        SDRAM_BA <= 2'd0;
                        SDRAM_A <= {4'd0, next_at[17:9]};
                        at <= next_at;
                        data <= cpu_ask ? cpu_din : fd_ask ? fd_din : option_ask ? option_din : aux_din;
                        writing <= cpu_ask ? cpu_write : fd_ask ? fd_write : option_ask | aux_write;
                        for_cpu <= cpu_ask;
                        for_fd <= ~cpu_ask & fd_ask;
                        for_aux <= ~cpu_ask & ~fd_ask & ~option_ask;
                        if (cpu_ask)
                            cpu_ask <= 1'b0;
                        else if (fd_ask)
                            fd_ask <= 1'b0;
                        else if (option_ask)
                            option_ask <= 1'b0;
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
                    else if (for_fd)
                        fd_dout <= at[0] ? SDRAM_DQ[15:8] : SDRAM_DQ[7:0];
                    else
                        aux_dout <= at[0] ? SDRAM_DQ[15:8] : SDRAM_DQ[7:0];
                end
                3'd6: aux_done <= for_aux;
                default: ;
            endcase
            // one clock before the others: the Z80 is waiting
            if (state == 3'd5)
                fd_done <= for_fd;
        end

        if (cpu_rd | cpu_wr) begin
            cpu_ask <= 1'b1;
            cpu_write <= cpu_wr;
        end
        if (fd_rd | fd_wr) begin
            fd_ask <= 1'b1;
            fd_write <= fd_wr;
        end
        if (option_wr)
            option_ask <= 1'b1;
        if (aux_rd | aux_wr) begin
            aux_ask <= 1'b1;
            aux_write <= aux_wr;
        end
    end

endmodule
