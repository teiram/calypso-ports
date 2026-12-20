// Accesses of the CPU port of VERA to the video memory, in order. A write to half a
// byte (VERA FX) reads the word first. The last word is kept: VERA reads the next
// byte after each access.

module vram_cpu (
    input clk_vera,
    input clk,                  // 4 x clk_vera
    input reset,

    // From VERA, a pulse of clk_vera for each access
    input access,
    input write,
    input port,
    input [16:0] addr,
    input [31:0] wrdata,
    input [7:0] wrnibbles,

    // Data read, for a clock of clk_vera
    output reg done,
    output reg done_port,
    output reg [7:0] rddata,

    // SDRAM
    output reg rd_req,
    output [14:0] rd_addr,
    input rd_gnt,
    input rd_dv,
    input rd_second,
    input [31:0] rd_data,
    output reg wr_req,
    output [14:0] wr_addr,
    output [31:0] wr_data,
    output [3:0] wr_mask,
    input wr_gnt,

    output nearly_full,
    output reg overflow
);

    (* ramstyle = "logic" *) reg [58:0] fifo[8];
    reg [3:0] wr_ptr = 4'd0;
    reg [3:0] rd_ptr = 4'd0;
    wire [3:0] level = wr_ptr - rd_ptr;
    assign nearly_full = level[3] | level[2];

    always @(posedge clk_vera) begin
        // A write without any nibble (transparent) does nothing
        if (access && !(write && wrnibbles == 8'd0)) begin
            fifo[wr_ptr[2:0]] <= {write, port, addr, wrdata, wrnibbles};
            wr_ptr <= wr_ptr + 4'd1;
            if (level[3]) overflow <= 1'b1;
        end
        if (reset) begin
            wr_ptr <= 4'd0;
            overflow <= 1'b0;
        end
    end

    reg e_write;
    reg e_port;
    reg [16:0] e_addr;
    reg [31:0] e_data;
    reg [7:0] e_nibbles;
    wire [3:0] any = {|e_nibbles[7:6], |e_nibbles[5:4], |e_nibbles[3:2], |e_nibbles[1:0]};
    wire [3:0] all = {&e_nibbles[7:6], &e_nibbles[5:4], &e_nibbles[3:2], &e_nibbles[1:0]};

    assign rd_addr = e_addr[16:2];
    assign wr_addr = e_addr[16:2];
    assign wr_data = e_data;
    assign wr_mask = any;

    localparam [2:0] IDLE = 3'd0;
    localparam [2:0] START = 3'd1;
    localparam [2:0] READ = 3'd2;
    localparam [2:0] REST = 3'd3;       // the second half of the burst
    localparam [2:0] WRITE = 3'd4;
    localparam [2:0] DATA = 3'd5;       // from the word kept

    reg [2:0] state = IDLE;
    reg result_t = 1'b0;
    reg result_port;
    reg [7:0] result;
    reg [31:0] word;
    reg took = 1'b0;

    // The last word read or written
    reg [14:0] last_addr;
    reg [31:0] last_data;
    reg last_valid = 1'b0;
    wire last_hit = last_valid && (last_addr == e_addr[16:2]);

    integer n;
    always @(posedge clk) begin
        if (rd_gnt) rd_req <= 1'b0;

        case (state)
            IDLE: if (rd_ptr != wr_ptr) begin
                {e_write, e_port, e_addr, e_data, e_nibbles} <= fifo[rd_ptr[2:0]];
                rd_ptr <= rd_ptr + 4'd1;
                state <= START;
            end
            START: begin
                if (e_write && any == all) begin
                    wr_req <= 1'b1;
                    state <= WRITE;
                end else if (last_hit) begin
                    word <= last_data;
                    state <= DATA;
                end else begin
                    rd_req <= 1'b1;
                    state <= READ;
                end
            end
            READ: if (rd_dv) begin
                word <= rd_data;
                state <= REST;
            end
            REST: begin
                // The rest of the burst is for nobody
                if (!took) begin
                    last_addr <= e_addr[16:2];
                    last_data <= word;
                    last_valid <= 1'b1;
                    for (n = 0; n < 8; n = n + 1)
                        if (!e_nibbles[n]) e_data[n*4 +: 4] <= word[n*4 +: 4];
                    if (!e_write) begin
                        result <= word[e_addr[1:0]*8 +: 8];
                        result_port <= e_port;
                        result_t <= ~result_t;
                    end
                end
                took <= 1'b1;
                if (rd_dv) begin
                    took <= 1'b0;
                    wr_req <= e_write;
                    state <= e_write ? WRITE : IDLE;
                end
            end
            DATA: begin
                for (n = 0; n < 8; n = n + 1)
                    if (!e_nibbles[n]) e_data[n*4 +: 4] <= word[n*4 +: 4];
                if (!e_write) begin
                    result <= word[e_addr[1:0]*8 +: 8];
                    result_port <= e_port;
                    result_t <= ~result_t;
                end
                wr_req <= e_write;
                state <= e_write ? WRITE : IDLE;
            end
            WRITE: if (wr_gnt) begin
                wr_req <= 1'b0;
                state <= IDLE;
                if (last_hit)
                    for (n = 0; n < 4; n = n + 1)
                        if (any[n]) last_data[n*8 +: 8] <= e_data[n*8 +: 8];
            end
            default: state <= IDLE;
        endcase

        if (reset) begin
            state <= IDLE;
            rd_req <= 1'b0;
            wr_req <= 1'b0;
            rd_ptr <= 4'd0;
            last_valid <= 1'b0;
            took <= 1'b0;
        end
    end

    reg result_last = 1'b0;
    always @(posedge clk_vera) begin
        result_last <= result_t;
        done <= (result_t != result_last);
        done_port <= result_port;
        rddata <= result;
    end

endmodule
