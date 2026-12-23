//============================================================================
//  Buffer for the files sent by the io controller
//
//  The core stores one byte in each free memory slot and the slots are up to
//  0.8 us apart, the io controller can be faster. The file reaches the core at
//  its own pace and the download ends when the last byte is out.
//============================================================================

module ioctl_fifo #(
    parameter ADDR_BITS = 11
)(
    input clk,

    input in_download,
    input in_wr,
    input [7:0] in_index,
    input [7:0] in_data,

    input busy,                  // The last byte is not stored yet
    output reg out_download = 1'b0,
    output reg out_wr = 1'b0,
    output reg [7:0] out_index,
    output reg [24:0] out_addr,
    output reg [7:0] out_data
);

(* ramstyle = "M9K, no_rw_check" *) reg [7:0] mem[2**ADDR_BITS];
reg [7:0] mem_q;
reg [ADDR_BITS-1:0] wr_ptr = 'd0;
reg [ADDR_BITS-1:0] wr_ptr_last = 'd0;     // a byte can be read one clock after writing it
reg [ADDR_BITS-1:0] rd_ptr = 'd0;
reg [24:0] next_addr;
reg in_last = 1'b0;
reg [2:0] gap = 3'd0;

always @(posedge clk)
begin
    if (in_wr) mem[wr_ptr] <= in_data;
    mem_q <= mem[rd_ptr];
end

always @(posedge clk)
begin
    in_last <= in_download;
    out_wr <= 1'b0;
    wr_ptr_last <= wr_ptr;
    if (in_wr) wr_ptr <= wr_ptr + 1'd1;
    if (gap != 3'd0) gap <= gap - 3'd1;

    if (in_download && !in_last)
    begin
        out_download <= 1'b1;
        out_index <= in_index;
        next_addr <= 25'd0;
        gap <= 3'd7;
    end
    else if (out_download && gap == 3'd0 && !busy)
    begin
        if (wr_ptr_last != rd_ptr)
        begin
            out_wr <= 1'b1;
            out_addr <= next_addr;
            out_data <= mem_q;
            next_addr <= next_addr + 25'd1;
            rd_ptr <= rd_ptr + 1'd1;
            gap <= 3'd4;
        end
        else if (!in_download && wr_ptr == rd_ptr) out_download <= 1'b0;
    end
end

endmodule
