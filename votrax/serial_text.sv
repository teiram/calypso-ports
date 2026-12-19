//============================================================================
//  Serial port of the Type 'N Talk: a 6850 ACIA as the CPU sees it, fed with a
//  text loaded in memory. The ROM polls the status and takes the characters at
//  its own pace, so the text needs no other flow control.
//
//  Start and stop begin with a BREAK (framing error), that makes the ROM drop
//  the phonemes still queued.
//============================================================================

module serial_text #(
    parameter ADDR_BITS = 15,
    parameter BREAK_CLOCKS = 18_000_000       // 0.5 s
)(
    input clk,
    input reset,

    // Text memory
    input load,
    input load_wr,
    input [24:0] load_addr,
    input [7:0] load_data,

    input start,
    input stop,
    output reg playing,

    // CPU bus, rs = 0 status, rs = 1 data
    input rd,
    input wr,
    input rs,
    input [7:0] din,
    output [7:0] dout,

    // Echo of the text sent by the ROM
    output reg [7:0] tx_data,
    output reg tx_strobe
);

localparam [7:0] CR = 8'h0d;
localparam [7:0] LF = 8'h0a;
localparam [7:0] TAB = 8'h09;

reg [7:0] mem[2**ADDR_BITS];
reg [7:0] mem_q;
reg [ADDR_BITS:0] text_len = 'd0;
reg [ADDR_BITS:0] ptr;

wire load_fits = (load_addr[24:ADDR_BITS] == 'd0);

always @(posedge clk)
begin
    if (load && load_wr && load_fits) mem[load_addr[ADDR_BITS-1:0]] <= load_data;
    mem_q <= mem[ptr[ADDR_BITS-1:0]];
end

reg load_last;
reg start_last;
reg stop_last;
reg rd_last;
reg wr_last;
reg play_pending;
reg [24:0] break_cnt = 'd0;
wire break_on = (break_cnt != 'd0);

reg [7:0] rx_data;
reg rx_full;
reg [1:0] mem_wait;

assign dout = rs ? rx_data : {3'b000, break_on, 2'b00, 1'b1, rx_full};

always @(posedge clk)
begin
    load_last <= load;
    start_last <= start;
    stop_last <= stop;
    rd_last <= rd & rs;
    wr_last <= wr & rs;
    tx_strobe <= 1'b0;

    if (load && !load_last) text_len <= 'd0;
    if (load && load_wr && load_fits) text_len <= load_addr[ADDR_BITS-1:0] + 1'd1;

    if (break_on) break_cnt <= break_cnt - 1'd1;

    if (reset)
    begin
        playing <= 1'b0;
        play_pending <= 1'b0;
        rx_full <= 1'b0;
        break_cnt <= 'd0;
    end
    else
    begin
        // The end of the access, the CPU has the data
        if (rd_last && !(rd & rs)) rx_full <= 1'b0;

        if (wr && rs && !wr_last)
        begin
            tx_data <= din;
            tx_strobe <= 1'b1;
        end

        if (play_pending && !break_on && !load)
        begin
            play_pending <= 1'b0;
            playing <= 1'b1;
            ptr <= 'd0;
            mem_wait <= 2'd2;
        end
        else if (playing && !rx_full && !(rd & rs) && !rd_last)
        begin
            if (mem_wait != 2'd0) mem_wait <= mem_wait - 2'd1;
            else if (ptr == text_len)
            begin
                // The ROM speaks a line when it gets the CR
                rx_data <= CR;
                rx_full <= 1'b1;
                playing <= 1'b0;
            end
            else
            begin
                ptr <= ptr + 1'd1;
                mem_wait <= 2'd2;
                rx_data <= (mem_q == LF) ? CR : (mem_q == TAB) ? 8'h20 : mem_q;
                rx_full <= !mem_q[7];         // Plain ASCII only
            end
        end

        if ((start && !start_last) || (!load && load_last))
        begin
            break_cnt <= BREAK_CLOCKS;
            play_pending <= 1'b1;
            playing <= 1'b0;
            rx_full <= 1'b0;
        end

        if ((stop && !stop_last) || (load && !load_last))
        begin
            break_cnt <= BREAK_CLOCKS;
            play_pending <= 1'b0;
            playing <= 1'b0;
            rx_full <= 1'b0;
        end
    end
end

endmodule
