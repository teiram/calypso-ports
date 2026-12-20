// Commander X16: CPU, VERA, YM2151, VIAs and the devices of the I2C bus (SMC and clock).
//
// Memory in the SDRAM (4 MB in two banks):
//   $000000  2 MB of banked RAM, $A000-$BFFF
//   $200000  ROM, 32 banks of 16 KB, $C000-$FFFF
//   $280000  low RAM, $0000-$9EFF
//
// With TEST it has the test of the memories (test/test.s) in place of the ROM.

module x16_core #(
    parameter TEST = 0
) (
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

    // ROM file, the core has to be in reset
    input rom_download,
    input rom_wr,               // a clock of clk25 for each byte
    input [18:0] rom_addr,
    input [7:0] rom_data,
    output rom_busy,

    input [10:0] ps2_key,       // bit 10 changes with each key
    input [24:0] ps2_mouse,     // bit 24 changes with each packet
    input [7:0] ps2_wheel,
    input [11:0] joystick_0,
    input [11:0] joystick_1,
    input [64:0] rtc,           // bit 64 changes with each time

    // SD card image, with clk50
    input img_mounted,
    input [63:0] img_size,
    output [31:0] sd_lba,
    output sd_rd,
    output sd_wr,
    input sd_ack,
    input sd_ack_conf,
    output sd_conf,
    output sd_sdhc,
    input [8:0] sd_buff_addr,
    input [7:0] sd_buff_dout,
    output [7:0] sd_buff_din,
    input sd_buff_wr,

    output [3:0] video_r,
    output [3:0] video_g,
    output [3:0] video_b,
    output video_hs,
    output video_vs,
    output video_de,

    output signed [15:0] audio_l,
    output signed [15:0] audio_r,

    output reg [6:0] test_leds,
    output overflow
);

    /////////////////  Frame of the SDRAM  /////////////////

    wire [3:0] pos;
    wire clk50_en;
    wire cpu_tick;
    wire cpu_en;
    wire idle_next;
    wire idle;
    wire mem_ready;

    frame_gen frame_gen(
        .clk(clk100),
        .clk_vera(clk25),

        .pos(pos),
        .clk50_en(clk50_en),
        .cpu_en(cpu_tick),
        .idle_next(idle_next),
        .idle(idle)
    );

    /////////////////  CPU  /////////////////

    wire smc_reset;
    reg [5:0] smc_reset_cnt = 6'd0;
    reg cpu_reset = 1'b1;
    always @(posedge clk25) begin
        if (smc_reset) smc_reset_cnt <= 6'h3f;
        else if (smc_reset_cnt != 6'd0 && cpu_tick) smc_reset_cnt <= smc_reset_cnt - 6'd1;
        cpu_reset <= reset | rom_download | ~mem_ready | (smc_reset_cnt != 6'd0);
    end

    wire [15:0] cpu_addr;
    wire [7:0] cpu_dout;
    reg [7:0] cpu_din;
    wire cpu_rwn;
    wire cpu_valid;
    wire cpu_vpb;
    wire vera_irq_n;
    wire via1_irq_n;
    wire via2_irq_n;
    wire ym_irq_n;
    wire smc_nmi;

    reg [3:0] nmi_cnt = 4'd0;
    always @(posedge clk25) begin
        if (smc_nmi) nmi_cnt <= 4'd15;
        else if (nmi_cnt != 4'd0 && cpu_tick) nmi_cnt <= nmi_cnt - 4'd1;
    end

    p65c816_wrap cpu(
        .clk(clk25),
        .enable(cpu_en),
        .res_n(~cpu_reset),
        .irq_n(vera_irq_n & via1_irq_n & via2_irq_n & ym_irq_n),
        .nmi_n(nmi_cnt == 4'd0),
        .rdy(1'b1),

        .r_w_n(cpu_rwn),
        .sync(),
        .addr(cpu_addr),
        .din(cpu_din),
        .dout(cpu_dout),
        .pc(),
        .emu_mode(),
        .i_flag(),
        .vpb(cpu_vpb),
        .bus_valid(cpu_valid)
    );

    // The internal cycles have addresses that nobody has to see
    wire cpu_cycle = cpu_valid | ~cpu_rwn;
    wire sel_io = (cpu_addr[15:8] == 8'h9f);
    wire sel_via1 = sel_io && (cpu_addr[7:4] == 4'h0);
    wire sel_via2 = sel_io && (cpu_addr[7:4] == 4'h1);
    wire sel_vera = sel_io && (cpu_addr[7:5] == 3'b001);
    wire sel_ym = sel_io && (cpu_addr[7:4] == 4'h4);
    wire sel_test = (TEST != 0) && sel_io && (cpu_addr[7:4] == 4'h6);
    wire sel_rom = (cpu_addr[15:14] == 2'b11);
    wire sel_banked = (cpu_addr[15:13] == 3'b101);
    wire sel_low = !sel_rom && !sel_banked && !sel_io;

    // The video memory is slower than the one of VERA. The CPU waits if it wants a byte
    // that is not there yet, if there are too many writes or, in the modes of FX that
    // make several reads, until they end. Never more than 4 us.
    wire vera_busy;
    wire vera_full;
    wire vera_fx_busy;
    reg [4:0] hold_cnt = 5'd0;
    wire cpu_hold = cpu_cycle && sel_vera && !(&hold_cnt) && (vera_full || vera_fx_busy ||
        (cpu_rwn && vera_busy && (cpu_addr[4:0] == 5'h03 || cpu_addr[4:0] == 5'h04)));

    always @(posedge clk25)
        if (cpu_tick) hold_cnt <= cpu_hold ? hold_cnt + 5'd1 : 5'd0;

    assign cpu_en = cpu_tick && !cpu_hold;

    wire cpu_wr = cpu_en && !cpu_rwn;

    // Reading a vector selects the bank 0 of the ROM
    reg [7:0] ram_bank = 8'd0;
    reg [7:0] rom_bank = 8'd0;
    wire [7:0] rom_bank_now = cpu_vpb ? rom_bank : 8'd0;
    reg rom_big = 1'b0;         // a ROM with more than 16 banks
    wire rom_there = (rom_bank_now[7:5] == 3'd0) && (rom_big || !rom_bank_now[4]);

    always @(posedge clk25) begin
        if (cpu_en && !cpu_vpb) rom_bank <= 8'd0;
        else if (cpu_wr && cpu_addr == 16'h0001) rom_bank <= cpu_dout;
        if (cpu_wr && cpu_addr == 16'h0000) ram_bank <= cpu_dout;
        if (cpu_wr && sel_test) test_leds <= cpu_dout[6:0];
        if (cpu_reset) begin
            ram_bank <= 8'd0;
            rom_bank <= 8'd0;
            test_leds <= 7'd0;
        end
    end

    wire [7:0] test_dout;
    generate
        if (TEST != 0) begin : test
            (* ramstyle = "M9K" *) reg [7:0] rom[8192];
            reg [7:0] rom_q;
`ifdef SHORT_TEST
            initial $readmemh("test/short.hex", rom);
`else
            initial $readmemh("test/test.hex", rom);
`endif
            always @(posedge clk25) rom_q <= rom[cpu_addr[12:0]];
            assign test_dout = rom_q;
        end else begin : no_test
            assign test_dout = 8'hff;
        end
    endgenerate

    /////////////////  ROM file  /////////////////

    // Each byte waits for a frame of the SDRAM, like an access of the CPU
    reg ld_wait = 1'b0;
    reg ld_on = 1'b0;
    reg [18:0] ld_addr;
    reg [7:0] ld_data;
    assign rom_busy = ld_wait | ld_on | ~mem_ready;

    always @(posedge clk25) begin
        if (cpu_tick) begin
            ld_on <= ld_wait;
            ld_wait <= 1'b0;
        end
        if (rom_wr) begin
            ld_wait <= 1'b1;
            ld_addr <= rom_addr;
            ld_data <= rom_data;
            rom_big <= rom_addr[18];
        end
    end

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

    reg [21:0] m_addr;
    always @(*) begin
        if (ld_on) m_addr = {3'b100, ld_addr};
        else if (sel_rom) m_addr = {3'b100, rom_bank_now[4:0], cpu_addr[13:0]};
        else if (sel_banked) m_addr = {1'b0, ram_bank, cpu_addr[12:0]};
        else m_addr = {6'b101000, cpu_addr};
    end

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

        .m_req(!idle && (ld_on || (!cpu_reset && cpu_cycle && (sel_low || sel_banked || (sel_rom && cpu_rwn))))),
        .m_we(ld_on || !cpu_rwn),
        .m_addr(m_addr),
        .m_din(ld_on ? ld_data : cpu_dout),
        .m_dout(ram_dout)
    );

    /////////////////  VERA  /////////////////

    wire [7:0] vera_dout;
    wire vera_lrck;
    wire vera_bck;
    wire vera_data;
    wire spi_sck;
    wire spi_mosi;
    wire spi_miso;
    wire spi_cs_n;
    reg card_on = 1'b0;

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
        .data_busy(vera_busy),
        .fx_busy(vera_fx_busy),
        .queue_full(vera_full),

        .bus_addr(cpu_addr[4:0]),
        .bus_rd(cpu_en && cpu_valid && sel_vera && cpu_rwn),
        .bus_wr(cpu_wr && sel_vera),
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

        .spi_sck(spi_sck),
        .spi_mosi(spi_mosi),
        .spi_miso(spi_miso | ~card_on),
        .spi_ssel_n_sd(spi_cs_n),

        .audio_lrck(vera_lrck),
        .audio_bck(vera_bck),
        .audio_data(vera_data)
    );

    /////////////////  SD card  /////////////////

    // Without an image there is no card
    reg card_there = 1'b0;
    reg mounted_last = 1'b0;

    always @(posedge clk50) begin
        mounted_last <= img_mounted;
        if (img_mounted && !mounted_last) card_there <= (img_size != 64'd0);
        if (!card_there) card_on <= 1'b0;
        else if (spi_cs_n) card_on <= 1'b1;
    end

    sd_card_x16 sd_card(
        .clk_sys(clk50),

        .img_mounted(img_mounted),
        .img_size(img_size),
        .sd_lba(sd_lba),
        .sd_rd(sd_rd),
        .sd_wr(sd_wr),
        .sd_ack(sd_ack),
        .sd_ack_conf(sd_ack_conf),
        .sd_conf(sd_conf),
        .sd_sdhc(sd_sdhc),
        .sd_busy(),
        .sd_buff_addr(sd_buff_addr),
        .sd_buff_dout(sd_buff_dout),
        .sd_buff_din(sd_buff_din),
        .sd_buff_wr(sd_buff_wr),
        .allow_sdhc(1'b1),

        .sd_cs(spi_cs_n | ~card_on),
        .sd_sck(spi_sck),
        .sd_sdi(spi_mosi),
        .sd_sdo(spi_miso)
    );

    /////////////////  VIAs, SMC and clock  /////////////////

    wire [7:0] via1_dout;
    wire [7:0] via1_pa;
    wire [7:0] via1_pa_oe;
    wire [7:0] via1_pb;
    wire [7:0] via1_pb_oe;
    wire [7:0] via2_dout;
    wire [7:0] via2_pa;
    wire [7:0] via2_pa_oe;
    wire [7:0] via2_pb;
    wire [7:0] via2_pb_oe;

    // I2C in PA0 (data) and PA1 (clock)
    wire smc_low;
    wire rtc_low;
    wire sda = ~((via1_pa_oe[0] & ~via1_pa[0]) | smc_low | rtc_low);
    wire scl = ~(via1_pa_oe[1] & ~via1_pa[1]);

    wire pad_latch = via1_pa[2] | ~via1_pa_oe[2];
    wire pad_clk = via1_pa[3] | ~via1_pa_oe[3];
    wire pad1_data;
    wire pad2_data;

    via65c22 via1(
        .clk(clk25),
        .ce(cpu_tick),
        .reset_n(~cpu_reset),

        .cs(cpu_cycle & sel_via1),
        .rwn(cpu_rwn),
        .enable(1'b1),
        .addr(cpu_addr[3:0]),
        .di(cpu_dout),
        .do_o(via1_dout),

        .pa_in({pad1_data, pad2_data, 2'b11, pad_clk, pad_latch, scl, sda}),
        .pa_out(via1_pa),
        .pa_oe(via1_pa_oe),
        .pb_in({2'b11, via1_pb[5:0] | ~via1_pb_oe[5:0]}),
        .pb_out(via1_pb),
        .pb_oe(via1_pb_oe),
        .ca1_in(1'b0),
        .ca2_in(1'b0),
        .cb1_in(1'b0),
        .cb2_in(1'b0),

        .irq_n(via1_irq_n)
    );

    // User port, with nothing
    via65c22 via2(
        .clk(clk25),
        .ce(cpu_tick),
        .reset_n(~cpu_reset),

        .cs(cpu_cycle & sel_via2),
        .rwn(cpu_rwn),
        .enable(1'b1),
        .addr(cpu_addr[3:0]),
        .di(cpu_dout),
        .do_o(via2_dout),

        .pa_in(via2_pa | ~via2_pa_oe),
        .pa_out(via2_pa),
        .pa_oe(via2_pa_oe),
        .pb_in(via2_pb | ~via2_pb_oe),
        .pb_out(via2_pb),
        .pb_oe(via2_pb_oe),
        .ca1_in(1'b1),
        .ca2_in(1'b0),
        .cb1_in(1'b0),
        .cb2_in(1'b0),

        .irq_n(via2_irq_n)
    );

    snes_pad pad1(
        .clk(clk25),
        .reset_n(~cpu_reset),
        .joy(joystick_0),
        .latch(pad_latch),
        .jclk(pad_clk),
        .data(pad1_data)
    );

    snes_pad pad2(
        .clk(clk25),
        .reset_n(~cpu_reset),
        .joy(joystick_1),
        .latch(pad_latch),
        .jclk(pad_clk),
        .data(pad2_data)
    );

    wire [7:0] key_byte;
    wire key_valid;

    ps2_to_smc_bridge #(
        .TPM_DELAY(12_500_000),         // 500 ms and 10.9 times each second
        .TPM_RATE(2_293_578))
    keyboard(
        .clk(clk25),
        .reset_n(~cpu_reset),
        .ps2_key(ps2_key),
        .ps2_mouse(ps2_mouse),
        .ps2_mouse_wheel(ps2_wheel),
        .uart_byte(key_byte),
        .uart_byte_valid(key_valid)
    );

    smc_x16 smc(
        .clk(clk25),
        .reset_n(~(reset | rom_download | ~mem_ready)),
        .sda_bus(sda),
        .scl_bus(scl),
        .sda_drive_low(smc_low),
        .uart_byte(key_byte),
        .uart_byte_valid(key_valid),
        .power_off_req(),
        .reset_req(smc_reset),
        .nmi_req(smc_nmi),
        .act_led_r(),
        .dbg_kbd_count(),
        .dbg_saw_start(),
        .dbg_saw_addr_match(),
        .dbg_saw_byte(),
        .dbg_saw_repeat(),
        .dbg_saw_stop(),
        .dbg_saw_tx(),
        .dbg_last_cmd(),
        .dbg_last_addr_byte(),
        .dbg_kbd_pop(),
        .dbg_tx_byte()
    );

    rtc_x16 #(
        .CLK_HZ(25_000_000))
    clock(
        .clk(clk25),
        .reset_n(~(reset | rom_download | ~mem_ready)),
        .sda_bus(sda),
        .scl_bus(scl),
        .sda_drive_low(rtc_low),
        .hps_rtc(rtc),
        .nv_we(1'b0),
        .nv_addr(7'd0),
        .nv_wdata(8'd0),
        .nv_snoop_we(),
        .nv_snoop_addr(),
        .nv_snoop_data(),
        .nv_dirty_toggle()
    );

    /////////////////  Sound  /////////////////

    wire [7:0] ym_dout;
    wire signed [15:0] ym_l;
    wire signed [15:0] ym_r;
    wire signed [15:0] vera_l;
    wire signed [15:0] vera_r;

    ym_x16 ym(
        .clk(clk25),
        .reset(cpu_reset),

        .wr(cpu_wr && sel_ym),
        .addr(cpu_addr[0]),
        .din(cpu_dout),
        .dout(ym_dout),
        .irq_n(ym_irq_n),

        .left(ym_l),
        .right(ym_r)
    );

    i2s_rx i2s_rx(
        .clk(clk25),
        .lrck(vera_lrck),
        .bck(vera_bck),
        .data(vera_data),
        .left(vera_l),
        .right(vera_r)
    );

    function signed [15:0] mix(input signed [15:0] a, input signed [15:0] b);
        reg signed [16:0] sum;
        begin
            sum = {a[15], a} + {b[15], b};
            mix = (sum[16] == sum[15]) ? sum[15:0] : {sum[16], {15{~sum[16]}}};
        end
    endfunction

    assign audio_l = mix(ym_l, vera_l);
    assign audio_r = mix(ym_r, vera_r);

    /////////////////  Data for the CPU  /////////////////

    always @(*) begin
        if (sel_io) begin
            if (sel_vera) cpu_din = vera_dout;
            else if (sel_via1) cpu_din = via1_dout;
            else if (sel_via2) cpu_din = via2_dout;
            else if (sel_ym) cpu_din = ym_dout;
            else if (sel_test) cpu_din = {7'd0, overflow};
            else cpu_din = 8'hff;
        end else if (sel_rom && TEST != 0) begin
            cpu_din = test_dout;
        end else if (sel_rom && !rom_there) begin
            cpu_din = 8'hff;
        end else begin
            cpu_din = ram_dout;
        end
    end

endmodule
