// Track RAM of the 5.25" WOZ controller: 8 KB of block RAM, as the original controller's
// own (port A: track loads and block saves, port B: the drive). Bitstream tracks are
// 6.5 KB at most; flux tracks are not used.

module woz_track_bram #(
    parameter AW = 13
) (
    input             clk,

    // drive
    input      [15:0] rd_addr,
    output     [7:0]  rd_q,
    input             wr_we,
    input      [15:0] wr_addr,
    input      [7:0]  wr_data,

    // track loads
    input             ld_we,
    input      [15:0] ld_addr,
    input      [7:0]  ld_data,

    // block saves: registered read of {sv_blk, sv_addr}
    input             sv_active,
    input      [6:0]  sv_blk,
    input      [8:0]  sv_addr,
    output     [7:0]  sv_q
);

wire [AW-1:0] addr_a = sv_active ? {sv_blk[AW-10:0], sv_addr} : ld_addr[AW-1:0];
wire [AW-1:0] addr_b = wr_we ? wr_addr[AW-1:0] : rd_addr[AW-1:0];

bram #(.width_a(8), .widthad_a(AW)) ram (
    .clock_a(clk),
    .wren_a(ld_we),
    .address_a(addr_a),
    .data_a(ld_data),
    .q_a(sv_q),
    .clock_b(clk),
    .wren_b(wr_we),
    .address_b(addr_b),
    .data_b(wr_data),
    .q_b(rd_q)
);

endmodule
