// Commander X16: CPU, address decoding and VERA. For now with a test program in a ROM
// of 8 KB in $E000.
//
// Memory in the SDRAM (4 MB in two banks):
//   $000000  2 MB of banked RAM, $A000-$BFFF
//   $280000  low RAM, $0000-$9EFF

module x16_core (
    input clk25,
    input clk50,
    input clk100,
    input reset,

    inout [15:0] SDRAM_DQ,
    output [11:0] SDRAM_A,
    output SDRAM_DQML,
    output SDRAM_DQMH,
    output [1:0] SDRAM_BA,
    output SDRAM_nCS,
    output SDRAM_nWE,
    output SDRAM_nRAS,
    output SDRAM_nCAS,
    output SDRAM_CKE,
    input sdram_init,

    output [3:0] video_r,
    output [3:0] video_g,
    output [3:0] video_b,
    output video_hs,
    output video_vs,
    output video_de,

    output audio_lrck,
    output audio_bck,
    output audio_data,

    output reg [6:0] leds
);

    /////////////////  Frame of the SDRAM  /////////////////

    wire [3:0] pos;
    wire clk50_en;
    wire cpu_en;
    wire idle_next;
    wire idle;
    wire mem_ready;

    frame_gen frame_gen(
        .clk(clk100),
        .clk_vera(clk25),

        .pos(pos),
        .clk50_en(clk50_en),
        .cpu_en(cpu_en),
        .idle_next(idle_next),
        .idle(idle)
    );

    /////////////////  CPU  /////////////////

    reg cpu_reset = 1'b1;
    always @(posedge clk25) cpu_reset <= reset | ~mem_ready;

    wire [15:0] cpu_addr;
    wire [7:0] cpu_dout;
    reg [7:0] cpu_din;
    wire cpu_rwn;
    wire cpu_valid;
    wire vera_irq_n;

    p65c816_wrap cpu(
        .clk(clk25),
        .enable(cpu_en),
        .res_n(~cpu_reset),
        .irq_n(vera_irq_n),
        .nmi_n(1'b1),
        .rdy(1'b1),

        .r_w_n(cpu_rwn),
        .sync(),
        .addr(cpu_addr),
        .din(cpu_din),
        .dout(cpu_dout),
        .pc(),
        .emu_mode(),
        .i_flag(),
        .vpb(),
        .bus_valid(cpu_valid)
    );

    wire sel_io = (cpu_addr[15:8] == 8'h9f);
    wire sel_vera = sel_io && (cpu_addr[7:5] == 3'b001);
    wire sel_leds = sel_io && (cpu_addr[7:5] == 3'b011);
    wire sel_banked = (cpu_addr[15:13] == 3'b101);
    wire sel_low = !cpu_addr[15] || (cpu_addr[15:13] == 3'b100 && !sel_io);
    wire sel_rom = (cpu_addr[15:13] == 3'b111);

    reg [7:0] ram_bank = 8'd0;

    always @(posedge clk25) begin
        if (cpu_en && cpu_valid && !cpu_rwn) begin
            if (cpu_addr == 16'h0000) ram_bank <= cpu_dout;
            if (sel_leds) leds <= cpu_dout[6:0];
        end
        if (cpu_reset) leds <= 7'd0;
    end

    (* ramstyle = "M9K" *) reg [7:0] rom[8192];
`ifdef SHORT_TEST
    initial $readmemh("test/short.hex", rom);
`else
    initial $readmemh("test/test.hex", rom);
`endif
    reg [7:0] rom_dout;
    always @(posedge clk25) rom_dout <= rom[cpu_addr[12:0]];

    /////////////////  SDRAM  /////////////////

    wire [5:0] rd_req;
    wire [89:0] rd_addr;
    wire [5:0] rd_gnt;
    wire [5:0] rd_dv;
    wire rd_second;
    wire [31:0] rd_data;
    wire wr_req;
    wire [14:0] wr_addr;
    wire [31:0] wr_data;
    wire [3:0] wr_mask;
    wire wr_gnt;
    wire [7:0] ram_dout;

    sdram_x16 sdram(
        .SDRAM_DQ(SDRAM_DQ),
        .SDRAM_A(SDRAM_A),
        .SDRAM_DQML(SDRAM_DQML),
        .SDRAM_DQMH(SDRAM_DQMH),
        .SDRAM_BA(SDRAM_BA),
        .SDRAM_nCS(SDRAM_nCS),
        .SDRAM_nWE(SDRAM_nWE),
        .SDRAM_nRAS(SDRAM_nRAS),
        .SDRAM_nCAS(SDRAM_nCAS),
        .SDRAM_CKE(SDRAM_CKE),

        .init(sdram_init),
        .clk(clk100),
        .pos(pos),
        .idle_next(idle_next),
        .ready(mem_ready),

        .rd_req(rd_req),
        .rd_addr(rd_addr),
        .rd_gnt(rd_gnt),
        .rd_dv(rd_dv),
        .rd_second(rd_second),
        .rd_data(rd_data),

        .vw_req(wr_req),
        .vw_addr(wr_addr),
        .vw_data(wr_data),
        .vw_mask(wr_mask),
        .vw_gnt(wr_gnt),

        .m_req(cpu_valid && (sel_low || sel_banked) && !idle && !cpu_reset),
        .m_we(!cpu_rwn),
        .m_addr(sel_banked ? {1'b0, ram_bank, cpu_addr[12:0]} : {6'b101000, cpu_addr}),
        .m_din(cpu_dout),
        .m_dout(ram_dout)
    );

    /////////////////  VERA  /////////////////

    wire [7:0] vera_dout;
    wire overflow;

    vera_top vera(
        .clk25(clk25),
        .clk50(clk50),
        .clk100(clk100),
        .clk50_en(clk50_en),
        .mem_ready(mem_ready),

        .mem_rd_req(rd_req),
        .mem_rd_addr(rd_addr),
        .mem_rd_gnt(rd_gnt),
        .mem_rd_dv(rd_dv),
        .mem_rd_second(rd_second),
        .mem_rd_data(rd_data),
        .mem_wr_req(wr_req),
        .mem_wr_addr(wr_addr),
        .mem_wr_data(wr_data),
        .mem_wr_mask(wr_mask),
        .mem_wr_gnt(wr_gnt),
        .mem_overflow(overflow),

        .bus_addr(cpu_addr[4:0]),
        .bus_rd(cpu_en && cpu_valid && sel_vera && cpu_rwn),
        .bus_wr(cpu_en && cpu_valid && sel_vera && !cpu_rwn),
        .bus_wrdata(cpu_dout),
        .bus_rddata(vera_dout),
        .irq_n(vera_irq_n),

        .vga_r(video_r),
        .vga_g(video_g),
        .vga_b(video_b),
        .vga_hsync(video_hs),
        .vga_vsync(video_vs),
        .vga_de(video_de),
        .vga_opaque(),

        .spi_sck(),
        .spi_mosi(),
        .spi_miso(1'b1),
        .spi_ssel_n_sd(),

        .audio_lrck(audio_lrck),
        .audio_bck(audio_bck),
        .audio_data(audio_data)
    );

    always @(*) begin
        if (sel_vera) cpu_din = vera_dout;
        else if (sel_leds) cpu_din = {7'd0, overflow};
        else if (sel_rom) cpu_din = rom_dout;
        else cpu_din = ram_dout;
    end

endmodule
