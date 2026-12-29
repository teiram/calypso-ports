// The whole machine with a model of the SDRAM.

module alto_tb(
    input clk,
    input clk_vid,
    input init,
    input reset,
    input ram3k,
    input [63:0] keys,
    input mouse_strobe,
    input [8:0] mouse_dx,
    input [8:0] mouse_dy,
    input [1:0] img_mounted,
    input [63:0] img_size,
    output [31:0] sd_lba,
    output [1:0] sd_rd,
    output [1:0] sd_wr,
    input sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_dout,
    input sd_dout_strobe,
    output [7:0] sd_din,
    output loading,
    output unsaved,
    output [1:0] pixels,
    output hsync,
    output vsync,
    output hblank,
    output vblank
);

    wire [11:0] sd_a;
    wire [1:0] sd_ba;
    wire sd_ras_n;
    wire sd_cas_n;
    wire sd_we_n;
    wire [15:0] sd_dq_out;
    wire sd_dq_oe;
    wire [15:0] sd_dq_in;

    alto_machine #(.INIT_CLOCKS(100)) machine(
        .*,
        .video_mode(2'd1),
        .border(2'd2),
        .frame(),
        .gray(),
        .mouse_buttons(3'd0),
        .mouse_dx($signed(mouse_dx)),
        .mouse_dy($signed(mouse_dy))
    );

    sdram_chip chip(
        .clk(clk),
        .a(sd_a),
        .ba(sd_ba),
        .ras_n(sd_ras_n),
        .cas_n(sd_cas_n),
        .we_n(sd_we_n),
        .dq_in(sd_dq_out),
        .dq_oe(sd_dq_oe),
        .dq_out(sd_dq_in)
    );

endmodule
