// MIDI bytes from the ACIA to the io controller. 1 KB (one M9K, 320 ms of MIDI), as the
// io controller does not read it while it is busy with the SD card.
module midi_fifo (
    input            clk,
    input            reset,

    input      [7:0] in,
    input            in_enable,

    output reg [7:0] out,
    input            out_strobe,    // one clock per byte read
    output reg       data_available
);

(* ramstyle = "M9K, no_rw_check" *) reg [7:0] fifo[0:1023];
reg [9:0] write_ptr;
reg [9:0] read_ptr;

wire full = (write_ptr + 10'd1) == read_ptr;
wire empty = write_ptr == read_ptr;

always @(posedge clk) begin
    if (in_enable & ~full) fifo[write_ptr] <= in;
    out <= fifo[read_ptr];
    data_available <= ~empty;

    if (reset) begin
        write_ptr <= 10'd0;
        read_ptr <= 10'd0;
        data_available <= 1'b0;
    end else begin
        if (in_enable & ~full) write_ptr <= write_ptr + 10'd1;
        if (out_strobe & ~empty) read_ptr <= read_ptr + 10'd1;
    end
end

endmodule
