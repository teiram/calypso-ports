// Presents one user_io SD slot (bytes, 512 per block) as a MiSTer hps_io WIDE slot
// (16-bit words, 256 per block, low byte first). A word is written with its odd byte.

module sd_wide (
    input clk,

    // user_io side (from sd_mux)
    input [8:0] addr,
    input [7:0] dout,
    input dout_strobe,
    output [7:0] din,

    // hps_io WIDE side
    output [7:0] buff_addr,
    output [15:0] buff_dout,
    output buff_wr,
    input [15:0] buff_din
);

    reg [7:0] even;

    always @(posedge clk) begin
        if (dout_strobe && !addr[0])
            even <= dout;
    end

    assign buff_addr = addr[8:1];
    assign buff_dout = {dout, even};
    assign buff_wr = dout_strobe & addr[0];
    assign din = addr[0] ? buff_din[15:8] : buff_din[7:0];

endmodule
