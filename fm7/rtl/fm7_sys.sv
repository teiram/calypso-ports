// The whole machine with its memory, without the MiST side: simulated as it is by sim/.
//
// SDRAM, byte addresses:
//   $000000  tape image, up to 4 MB
//   $400000  ROM file: system ROM sets, 64 KB each (FM-7, Secoinsa FM-7, FM-8), then the
//            kanji ROM at $430000
//   $7e0000  video RAM, 4 bytes per cell: blue, red, green, -
//   $7f0000  main RAM

module fm7_sys(
    input clk,
    input clk_ram,
    input locked,
    input reset,

    output [11:0] sd_a,
    output [1:0] sd_ba,
    output [1:0] sd_dqm,
    output sd_ncs,
    output sd_nras,
    output sd_ncas,
    output sd_nwe,
    output [15:0] sd_dq_o,
    output sd_dq_oe,
    input [15:0] sd_dq_i,

    input fm8,
    input romset,
    input [1:0] bootrom_sel,
    input tape_rewind,
    input tape_turbo,
    input tape_audio,
    input joykey_en,

    input rom_download,
    input tape_download,
    input ioctl_wr,
    input [24:0] ioctl_addr,
    input [7:0] ioctl_dout,

    input [10:0] ps2_key,
    input [11:0] joystick_0,
    input [11:0] joystick_1,

    input [1:0] img_mounted,
    input img_readonly,
    input [63:0] img_size,
    input [2:0] disk_index [2],
    output [31:0] sd_lba [2],
    output [1:0] sd_rd,
    output [1:0] sd_wr,
    input [1:0] sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_buff_dout,
    output [7:0] sd_buff_din [2],
    input sd_buff_wr,

    output ce_pix,
    output [2:0] grb,
    output hsync_n,
    output vsync_n,
    output hblank,
    output vblank,
    output signed [15:0] audio,
    output tape_playing,
    output no_rom
);

    localparam [22:0] ROM_BASE = 23'h400000;
    localparam [22:0] KANJI_BASE = 23'h430000;
    localparam [6:0] VRAM_BASE = 7'b1111110;
    localparam [6:0] RAM_BASE = 7'b1111111;

    /////////////////  MEMORY  ////////////////////////

    wire mem_ready;
    wire [3:0] req;
    wire [3:0] ack;
    wire [3:0] we;
    wire [22:0] mem_addr [4];
    wire [7:0] mem_din [4];
    wire [31:0] mem_q [4];
    assign we[0] = 1'b0;
    assign mem_din[0] = 8'd0;

    // init is released with clk: it is synchronous to clk_ram
    reg ram_init = 1'b1;
    always @(posedge clk)
        ram_init <= ~locked;

    sdram_4p #(
        .MHZ(96))
    sdram(
        .clk(clk_ram),
        .init(ram_init),
        .ready(mem_ready),

        .sd_a(sd_a),
        .sd_ba(sd_ba),
        .sd_dqm(sd_dqm),
        .sd_ncs(sd_ncs),
        .sd_nras(sd_nras),
        .sd_ncas(sd_ncas),
        .sd_nwe(sd_nwe),
        .sd_dq_o(sd_dq_o),
        .sd_dq_oe(sd_dq_oe),
        .sd_dq_i(sd_dq_i),

        .req(req),
        .ack(ack),
        .we(we),
        .addr0(mem_addr[0]),
        .addr1(mem_addr[1]),
        .addr2(mem_addr[2]),
        .addr3(mem_addr[3]),
        .din1(mem_din[1]),
        .din2(mem_din[2]),
        .din3(mem_din[3]),
        .dout0(mem_q[0]),
        .dout1(mem_q[1]),
        .dout2(mem_q[2]),
        .dout3(mem_q[3])
    );

    // until the first access both sides of every handshake must be 0
    reg mem_ok;
    always @(posedge clk)
        mem_ok <= mem_ready;

    /////////////////  ROM AND TAPE FILES  ////////////////////////

    reg [24:0] rom_bytes = 25'd0;
    reg [24:0] tape_size = 25'd0;
    reg old_tape_dl;
    always @(posedge clk) begin
        old_tape_dl <= tape_download;
        if (ioctl_wr & rom_download)
            rom_bytes <= ioctl_addr + 25'd1;
        if (ioctl_wr & tape_download)
            tape_size <= ioctl_addr + 25'd1;
    end
    // a set is 45056 bytes, 64 KB apart
    wire set0_valid = rom_bytes >= 25'd45056;
    wire set1_valid = rom_bytes >= 25'd110592;
    wire set2_valid = rom_bytes >= 25'd176128;
    assign no_rom = ~set0_valid;

    wire aux_ready;
    wire [15:0] aux_dout;

    wire [24:0] set_addr;
    wire set_rd;
    wire set_gnt;
    wire set_ready;
    wire [1:0] active_set;
    wire ld_m152_wr;
    wire ld_m153_wr;
    wire ld_m154_wr;
    wire [14:0] ld_addr;
    wire [7:0] ld_data;
    wire romload_busy;

    // the RAM clears its side of the handshakes while it starts
    wire hard_reset = reset | ~mem_ok;

    ROMLOAD #(
        .BASE({2'b00, ROM_BASE}))
    ROMLOAD(
        .CLKSYS(clk),
        .RESETn(~hard_reset),
        .SET_VALID(set0_valid),
        .SET_HAS_1(set1_valid),
        .SET_HAS_2(set2_valid),
        .SET_SEL(fm8 ? 2'd2 : {1'b0, romset}),
        .DL_ACTIVE(rom_download | tape_download),
        .ROMSET_ADDR(set_addr),
        .ROMSET_RD(set_rd),
        .ROMSET_GNT(set_gnt),
        .ROMSET_READY(set_ready),
        .ROMSET_DATA(aux_dout),
        .LD_M151_WR(),
        .LD_M152_WR(ld_m152_wr),
        .LD_M153_WR(ld_m153_wr),
        .LD_M154_WR(ld_m154_wr),
        .LD_ADDR(ld_addr),
        .LD_DATA(ld_data),
        .ACTIVE_SEL(active_set),
        .BUSY(romload_busy)
    );

    wire [24:0] tape_addr;
    wire tape_rd;
    wire tape_tick;
    wire cin;
    wire motor;
    wire t77_playing;
    assign tape_playing = t77_playing && tape_size != 25'd0;
    t77_decode t77_decode(
        .CLKSYS(clk),
        .start(motor),
        .data(aux_dout),
        .data_stb(aux_ready),
        .rewind((old_tape_dl & ~tape_download) | tape_rewind),
        .tick(tape_tick),
        .image_size(tape_size),
        .eot(),
        .sdram_addr(tape_addr),
        .sdram_rd(tape_rd),
        .sout(cin),
        .playing(t77_playing),
        .position()
    );

    wire [16:0] kanji_addr;
    wire kanji_rd;
    wire kanji_gnt;
    wire kanji_ready;
    aux_mem aux_mem(
        .clk(clk),
        .reset(~mem_ok),

        .dl_wr(ioctl_wr & (rom_download | tape_download)),
        .dl_addr(rom_download ? ROM_BASE + {4'd0, ioctl_addr[18:0]} : {1'b0, ioctl_addr[21:0]}),
        .dl_data(ioctl_dout),

        .tape_addr(tape_addr),
        .tape_rd(tape_rd),

        .kanji_addr({2'b00, KANJI_BASE} + {8'd0, kanji_addr}),
        .kanji_rd(kanji_rd),
        .kanji_gnt(kanji_gnt),
        .kanji_ready(kanji_ready),

        .romset_addr(set_addr),
        .romset_rd(set_rd),
        .romset_gnt(set_gnt),
        .romset_ready(set_ready),

        .ready(aux_ready),
        .dout(aux_dout),

        .req(req[3]),
        .ack(ack[3]),
        .we(we[3]),
        .addr(mem_addr[3]),
        .din(mem_din[3]),
        .q(mem_q[3])
    );

    /////////////////  CORE  ////////////////////////

    wire main_rom;
    wire [15:0] main_addr;
    wire [1:0] sub_plane;
    wire [13:0] sub_addr;
    wire [13:0] fetch_addr;
    assign mem_addr[0] = {VRAM_BASE, fetch_addr, 2'b00};
    assign mem_addr[1] = main_rom ? {5'b10000, active_set, 1'b0, main_addr[14:0]} : {RAM_BASE, main_addr};
    assign mem_addr[2] = {VRAM_BASE, sub_addr, sub_plane};

    wire [9:0] psg_snd;
    wire buzzer;

    fm7_core core(
        .clk(clk),
        .resetn(~hard_reset & ~romload_busy),
        .fm8(fm8),
        .bootrom_sel(bootrom_sel),

        .main_req(req[1]),
        .main_ack(ack[1]),
        .main_we(we[1]),
        .main_rom(main_rom),
        .main_addr(main_addr),
        .main_din(mem_din[1]),
        .main_dout(mem_q[1][8*main_addr[1:0] +: 8]),

        .sub_req(req[2]),
        .sub_ack(ack[2]),
        .sub_we(we[2]),
        .sub_plane(sub_plane),
        .sub_addr(sub_addr),
        .sub_din(mem_din[2]),
        .sub_dout(mem_q[2][8*sub_plane +: 8]),

        .fetch_req(req[0]),
        .fetch_addr(fetch_addr),
        .fetch_data(mem_q[0][23:0]),

        .kanji_addr(kanji_addr),
        .kanji_rd(kanji_rd),
        .kanji_gnt(kanji_gnt),
        .kanji_ready(kanji_ready),
        .kanji_data(aux_dout),

        .ld_m152_wr(ld_m152_wr),
        .ld_m153_wr(ld_m153_wr),
        .ld_m154_wr(ld_m154_wr),
        .ld_addr(ld_addr),
        .ld_data(ld_data),

        .ce_pix(ce_pix),
        .grb(grb),
        .hsync_n(hsync_n),
        .vsync_n(vsync_n),
        .hblank(hblank),
        .vblank(vblank),

        .ps2_key(ps2_key),
        .joystick_0(joystick_0[5:0]),
        .joystick_1(joystick_1[5:0]),
        .joykey_pad(joystick_0),
        .joykey_en(joykey_en),

        .psg_snd(psg_snd),
        .buzzer(buzzer),

        .cin(cin),
        .motor(motor),
        .tape_turbo(tape_turbo & tape_playing),
        .turbo_on(),
        .tape_tick(tape_tick),

        .img_mounted(img_mounted),
        .img_readonly(img_readonly),
        .img_size(img_size),
        .disk_index(disk_index),
        .sd_lba(sd_lba),
        .sd_rd(sd_rd),
        .sd_wr(sd_wr),
        .sd_ack(sd_ack),
        .sd_buff_addr(sd_buff_addr),
        .sd_buff_dout(sd_buff_dout),
        .sd_buff_din(sd_buff_din),
        .sd_buff_wr(sd_buff_wr)
    );

    AUDIOMIX AUDIOMIX(
        .tape_audio(tape_audio),
        .psg_snd(psg_snd),
        .fm_snd(16'sd0),
        .buzzer(buzzer),
        .cassette(cin & motor),
        .relay_snd(9'sd0),
        .audio(audio)
    );

endmodule
