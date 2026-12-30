// Dimension 68000 (Micro Craft, 1983): the computer, without the things of the board.
//
//   000000  RAM: 256 KB, 512 KB or 8 MB less 64 KB
//   FE0000  (colours of the RGB card, that is not here)
//   FF0000  ROM, 8 KB
//   FF8000  video (6845)          FFC400  DUART          FFD000  floppy disks (uPD765)
//   FF8800  six slots of 2 KB     FFC800  speaker        FFD400  trap registers
//                                 FFCC00  paddles        FFD800  printer
//
// When it starts, the ROM is at 000000 and the registers at 008000. Any access to FFDC00 puts the RAM there.
//
// Shaeon (Carlos Palmero) for rwmist-devel. GPL v3 or later.

module dim68k #(
    parameter SDRAM_ROWS = 12,
    parameter SDRAM_COLS = 8
) (
    input clk, // 85.909 MHz
    input clk_cap, // the same, 7.5 ns later
    input pll_locked,
    input reset_in,

    inout [15:0] SDRAM_DQ,
    output [12:0] SDRAM_A,
    output SDRAM_DQMH,
    output SDRAM_DQML,
    output [1:0] SDRAM_BA,
    output SDRAM_nCS,
    output SDRAM_nWE,
    output SDRAM_nRAS,
    output SDRAM_nCAS,

    input [1:0] opt_ram, // 0: 512 KB, 1: 256 KB, 2: 8 MB less 64 KB
    input [1:0] opt_cpu, // 0: with the waits of the video, 1: without them, 2: 14.3 MHz, 3: 21.5 MHz, that is not in the menu
    input opt_z80,
    input opt_6512,
    input opt_fast_disk,
    input [1:0] opt_wprot,
    input opt_spanish,

    // ROM: 8 KB of the computer and 4 KB of characters
    input rom_wr,
    input [13:0] rom_addr,
    input [7:0] rom_din,

    input key_strobe,
    input key_pressed,
    input key_extended,
    input [7:0] key_code,
    input release_all,

    input [7:0] paddle[4],
    input [3:0] buttons,

    // drives A, B and the hard disk
    input [2:0] img_mounted,
    input [31:0] img_size,
    output [31:0] sd_lba,
    output [2:0] sd_rd,
    output [2:0] sd_wr,
    input sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_buff_dout,
    output [7:0] sd_buff_din,
    input sd_buff_wr,

    input rxd,
    output txd,

    input progressive,
    output pix,
    output hs,
    output vs,
    output hb,
    output vb,
    output color,
    output dot,
    output [3:0] nibble,
    output dot_2,
    output [3:0] nibble_2,

    output reg speaker,
    output led,

    // for the simulation
    output [23:0] dbg_addr,
    output dbg_rd,
    output dbg_wr,
    output [15:0] dbg_data,
    output [1:0] dbg_ds
);

    /////////////////  CLOCKS  /////////////////

    wire z80_running, apple_running;
    wire cpu_as_n;

    // 7.159 MHz, or twice as much
    reg [3:0] div;
    reg ce_p, ce_n;
    reg ce_z80;
    reg frozen; // the Z80 or the 6512 has the memory
    always @(posedge clk) begin
        ce_z80 <= div == 4'd0;
        div <= div == 4'd11 ? 4'd0 : div + 4'd1;
        case (opt_cpu)
            2'd3: {ce_p, ce_n} <= {div[1:0] == 2'd2, div[1:0] == 2'd0} & {2{~frozen}};
            2'd2: {ce_p, ce_n} <= {div == 4'd2 | div == 4'd8, div == 4'd5 | div == 4'd11} & {2{~frozen}};
            default: {ce_p, ce_n} <= {div == 4'd2, div == 4'd8} & {2{~frozen}};
        endcase
        // it stops between two cycles, always with the clock in the same place
        if (opt_cpu == 2'd3 ? div[1:0] == 2'd1 : div == 4'd0 | opt_cpu == 2'd2 & div == 4'd6)
            frozen <= (z80_running | apple_running) & (frozen | cpu_as_n);
    end

    reg [9:0] refresh_div;
    wire refresh = refresh_div == 10'd640; // 7.5 us
    always @(posedge clk)
        refresh_div <= refresh ? 10'd0 : refresh_div + 10'd1;

    wire sdram_ready;
    reg reset;
    always @(posedge clk)
        reset <= reset_in | ~pll_locked | ~sdram_ready;

    /////////////////  CPU  /////////////////

    wire [15:0] cpu_dout;
    reg [15:0] cpu_din;
    wire [23:1] cpu_a;
    wire cpu_uds_n, cpu_lds_n, cpu_rw;
    wire [2:0] cpu_fc;
    wire cpu_as = ~cpu_as_n;
    wire iack = &cpu_fc;
    reg cpu_dtack;
    wire duart_irq;

    // level 7: DUART. The slots 6 to 1 have the levels 1 to 6, but these cards do not use them
    reg irq_7;
    always @(posedge clk)
        if (ce_n)
            irq_7 <= duart_irq;

    fx68k cpu(
        .clk(clk),
        .HALTn(1'b1),
        .extReset(reset),
        .pwrUp(reset),
        .enPhi1(ce_p),
        .enPhi2(ce_n),
        .eRWn(cpu_rw),
        .ASn(cpu_as_n),
        .UDSn(cpu_uds_n),
        .LDSn(cpu_lds_n),
        .E(),
        .VMAn(),
        .FC0(cpu_fc[0]),
        .FC1(cpu_fc[1]),
        .FC2(cpu_fc[2]),
        .BGn(),
        .oRESETn(),
        .oHALTEDn(),
        .DTACKn(~cpu_dtack),
        .VPAn(~iack),
        .BERRn(1'b1),
        .BRn(1'b1),
        .BGACKn(1'b1),
        .IPL0n(~irq_7),
        .IPL1n(~irq_7),
        .IPL2n(~irq_7),
        .iEdb(cpu_din),
        .oEdb(cpu_dout),
        .eab(cpu_a)
    );

    // Address and data are good before these registers, that are the only ones that see the control lines at once
    reg act_rd, act_wr, act_was, act_d, act_r2;
    reg [1:0] act_ds;
    always @(posedge clk) begin
        act_rd <= cpu_as & cpu_rw & (~cpu_uds_n | ~cpu_lds_n) & ~iack;
        act_wr <= cpu_as & ~cpu_rw & (~cpu_uds_n | ~cpu_lds_n);
        act_was <= cpu_as & ~cpu_rw;
        act_ds <= {~cpu_uds_n, ~cpu_lds_n};
        act_d <= act_rd | act_wr;
        act_r2 <= act_rd | act_was;
    end
    wire stb = (act_rd | act_wr) & ~act_d;
    wire rd_stb = stb & act_rd;
    wire wr_stb = stb & act_wr;
    wire [23:0] a = {cpu_a, 1'b0};

    /////////////////  MAP  /////////////////

    reg boot;
    wire a_top = &a[23:16] | boot & a[23:16] == 8'h00;
    wire a_rom = a_top & a[15:13] == 3'd0;
    wire a_spare = &a[23:16] & ~a[15] & ~a_rom; // MAME has RAM here
    wire a_io = a_top & a[15];
    wire a_crt = a_io & a[14:11] == 4'b0000;
    wire a_slot = a_io & ~a[14] & a[13:11] != 3'd0 & a[13:11] != 3'd7;
    wire a_other = a_io & a[14];
    wire a_duart = a_other & a[13:10] == 4'h1; // C400
    wire a_speaker = a_other & a[13:10] == 4'h2; // C800
    wire a_paddle = a_other & a[13:10] == 4'h3; // CC00
    wire a_disk = a_other & a[13:10] == 4'h4; // D000
    wire a_trap = a_other & a[13:10] == 4'h5; // D400
    wire a_boot = a_other & a[13:10] == 4'h7; // DC00

    // the last 64 KB of the chip are the spare RAM
    wire below = opt_ram == 2'd2 ? ~a[23] & ~&a[22:16] : opt_ram == 2'd1 ? a[23:18] == 6'd0 : a[23:19] == 5'd0;
    wire a_ram = below & ~a_top;
    wire a_sdram = a_ram | a_spare;

    // byte registers in the odd bytes, and also in the even ones where the program writes a byte there
    wire [7:0] low = cpu_dout[7:0];

    always @(posedge clk) begin
        if (reset)
            boot <= 1'b1;
        else if (stb & a_boot)
            boot <= 1'b0;
    end

    /////////////////  ROM  /////////////////

    (* ramstyle = "M9K" *) reg [7:0] rom_h[4096];
    (* ramstyle = "M9K" *) reg [7:0] rom_l[4096];
    reg [15:0] rom_q;
    wire rom_low_wr = rom_wr & ~rom_addr[13];
    always @(posedge clk) begin
        if (rom_low_wr & ~rom_addr[0])
            rom_h[rom_addr[12:1]] <= rom_din;
        rom_q[15:8] <= rom_h[a[12:1]];
    end
    always @(posedge clk) begin
        if (rom_low_wr & rom_addr[0])
            rom_l[rom_addr[12:1]] <= rom_din;
        rom_q[7:0] <= rom_l[a[12:1]];
    end

    /////////////////  VIDEO  /////////////////

    wire [23:0] vid_a;
    wire vid_req;
    wire [15:0] vid_d;
    wire [7:0] crt_q;
    wire steal;

    dim_video video(
        .clk(clk),
        .reset(reset),
        .index_wr(wr_stb & a_crt & act_ds[0] & a[3:1] == 3'd0),
        .data_wr(wr_stb & a_crt & act_ds[0] & a[3:1] == 3'd1),
        .page_wr(wr_stb & a_crt & act_ds[0] & a[3:1] == 3'd2),
        .mode_wr(wr_stb & a_crt & act_ds[0] & a[3:1] == 3'd4),
        .restart(stb & a_crt & a[3:1] == 3'd5),
        .din(low),
        .dout(crt_q),
        .vid_a(vid_a),
        .vid_req(vid_req),
        .vid_d(vid_d),
        .steal(steal),
        .font_wr(rom_wr & rom_addr[13:12] == 2'b10),
        .font_addr(rom_addr[11:0]),
        .font_din(rom_din),
        .progressive(progressive),
        .pix(pix),
        .hs(hs),
        .vs(vs),
        .hb(hb),
        .vb(vb),
        .color(color),
        .dot(dot),
        .nibble(nibble),
        .dot_2(dot_2),
        .nibble_2(nibble_2)
    );

    /////////////////  SERIAL PORTS  /////////////////

    wire kbd_line;
    wire [1:0] duart_txd;
    wire [7:0] duart_q;
    assign txd = duart_txd[1];

    dim_kbd kbd(
        .clk(clk),
        .reset(reset),
        .key_strobe(key_strobe),
        .key_pressed(key_pressed),
        .key_extended(key_extended),
        .key_code(key_code),
        .release_all(release_all),
        .spanish(opt_spanish),
        .txd(kbd_line)
    );

    dim_duart duart(
        .clk(clk),
        .reset(reset),
        .rd(rd_stb & a_duart & act_ds[0]),
        .wr(wr_stb & a_duart & act_ds[0]),
        .addr(a[4:1]),
        .din(low),
        .dout(duart_q),
        .irq(duart_irq),
        // the printer is always ready, and nothing gets to it. There is carrier
        .ip(6'b000000),
        .op(),
        .rxd({rxd, kbd_line}),
        .txd(duart_txd)
    );

    /////////////////  SPEAKER AND PADDLES  /////////////////

    always @(posedge clk) begin
        if (reset)
            speaker <= 1'b0;
        else if (stb & a_speaker)
            speaker <= ~speaker;
    end

    // each unit takes 7.8 us, as the loop of the manual
    reg [9:0] pad_div;
    reg [8:0] pad_time;
    reg [3:0] pad_on;
    integer p;
    always @(posedge clk) begin
        pad_div <= pad_div + 10'd1;
        if (pad_div == 10'd672) begin
            pad_div <= 10'd0;
            if (~pad_time[8])
                pad_time <= pad_time + 9'd1;
        end
        for (p = 0; p < 4; p = p + 1)
            pad_on[p] <= pad_time < {1'b0, paddle[p]};
        if (stb & a_paddle & a[4:1] == 4'd0) begin
            pad_time <= 9'd0;
            pad_div <= 10'd0;
        end
    end
    wire [7:0] paddle_q = {a[4] & (a[3] ? pad_on[a[2:1]] : buttons[a[2:1]]), 7'd0};

    /////////////////  FLOPPY DISKS  /////////////////

    wire [7:0] fdc_status, fdc_q;
    wire fdc_int_n;
    wire [31:0] fdc_lba;
    wire [1:0] fdc_rd, fdc_wr;
    wire [7:0] fdc_sd_din;
    wire fdc_led;
    reg [1:0] sd_who;
    localparam [1:0] FDC = 2'd0, HDD = 2'd1, APPLE = 2'd2;
    wire sd_for_hdd;

    dim_fdc fdc(
        .clk(clk),
        .reset(reset),
        .rd(rd_stb & a_disk & act_ds[0] & a[2:1] == 2'd1),
        .wr(wr_stb & a_disk & act_ds[0] & a[2:1] == 2'd1),
        .control_wr(wr_stb & a_disk & act_ds[0] & a[2:1] == 2'd2),
        .din(low),
        .status(fdc_status),
        .dout(fdc_q),
        .int_n(fdc_int_n),
        .fast(opt_fast_disk),
        .wprot(opt_wprot),
        .img_mounted(img_mounted[1:0]),
        .img_size(img_size),
        .sd_lba(fdc_lba),
        .sd_rd(fdc_rd),
        .sd_wr(fdc_wr),
        .sd_ack(sd_ack & sd_who == FDC),
        .sd_buff_addr(sd_buff_addr),
        .sd_buff_dout(sd_buff_dout),
        .sd_buff_din(fdc_sd_din),
        .sd_buff_wr(sd_buff_wr),
        .led(fdc_led)
    );

    /////////////////  CARDS  /////////////////

    // Slot 1: Z80. Slot 2: 6512. Slot 6: hard disk, that is there only with an image
    wire hdd_present;
    wire slot_z80 = a_slot & a[13:11] == 3'd1 & opt_z80;
    wire slot_hdd = a_slot & a[13:11] == 3'd6 & hdd_present;
    wire slot_6512 = a_slot & a[13:11] == 3'd2 & opt_6512;
    wire apple_wr = wr_stb & slot_6512 & a[10:3] == 8'h20;
    wire hdd_wr = wr_stb & slot_hdd & a[10:1] == 10'd0;
    wire z80_wr = wr_stb & slot_z80 & a[10:3] == 8'h20;

    // identification, in the odd bytes
    reg [7:0] id_q;
    always @(*) begin
        id_q = 8'h00;
        case ({a[13], a[7:1]})
            8'h01, 8'h81: id_q = 8'h01;
            8'h03: id_q = 8'h02;
            8'h83: id_q = 8'h04;
            8'h04: id_q = "z";
            8'h05: id_q = "-";
            8'h06: id_q = "8";
            8'h07: id_q = "0";
            default: ;
        endcase
        if (slot_6512)
            case (a[7:1])
                7'h01, 7'h03: id_q = 8'h01;
                7'h04: id_q = "6";
                7'h05: id_q = "5";
                7'h06: id_q = "1";
                7'h07: id_q = "2";
                default: id_q = 8'h00;
            endcase
    end

    wire [7:0] hdd_status;
    wire [22:0] hdd_a;
    wire hdd_req, hdd_we;
    wire [1:0] hdd_ds;
    wire [15:0] hdd_d;
    reg hdd_ack;
    reg [15:0] hdd_q;
    wire [31:0] hdd_lba;
    wire hdd_sd_rd, hdd_sd_wr;
    wire [7:0] hdd_sd_din;
    wire hdd_led;

    dim_hdd hdd(
        .clk(clk),
        .reset(reset),
        .wr(hdd_wr),
        .din(cpu_dout),
        .status(hdd_status),
        .mem_a(hdd_a),
        .mem_req(hdd_req),
        .mem_ack(hdd_ack),
        .mem_we(hdd_we),
        .mem_ds(hdd_ds),
        .mem_d(hdd_d),
        .mem_q(hdd_q),
        .img_mounted(img_mounted[2]),
        .img_size(img_size),
        .present(hdd_present),
        .sd_lba(hdd_lba),
        .sd_rd(hdd_sd_rd),
        .sd_wr(hdd_sd_wr),
        .sd_ack(sd_ack & sd_for_hdd),
        .sd_buff_addr(sd_buff_addr),
        .sd_buff_dout(sd_buff_dout),
        .sd_buff_din(hdd_sd_din),
        .sd_buff_wr(sd_buff_wr),
        .led(hdd_led)
    );

    wire [31:0] apple_lba;
    wire [1:0] apple_rd, apple_sd_wr;
    wire [7:0] apple_sd_din;
    wire apple_led;

    // The three of them share the SD card: the one that asks first ends before the others
    reg sd_taken;
    wire hdd_wants = hdd_sd_rd | hdd_sd_wr;
    wire fdc_wants = |{fdc_rd, fdc_wr};
    wire apple_wants = |{apple_rd, apple_sd_wr};
    always @(posedge clk) begin
        if (~sd_taken & ~sd_ack) begin
            if (hdd_wants | fdc_wants | apple_wants) begin
                sd_taken <= 1'b1;
                sd_who <= fdc_wants ? FDC : hdd_wants ? HDD : APPLE;
            end
        end else if (~(sd_who == HDD ? hdd_wants : sd_who == APPLE ? apple_wants : fdc_wants) & ~sd_ack) begin
            sd_taken <= 1'b0;
        end
        if (reset)
            sd_taken <= 1'b0;
    end
    assign sd_for_hdd = sd_who == HDD;
    wire sd_for_apple = sd_who == APPLE;
    assign sd_lba = sd_for_hdd ? hdd_lba : sd_for_apple ? apple_lba : fdc_lba;
    assign sd_rd = ~sd_taken ? 3'd0 : sd_for_hdd ? {hdd_sd_rd, 2'b00} : {1'b0, sd_for_apple ? apple_rd : fdc_rd};
    assign sd_wr = ~sd_taken ? 3'd0 : sd_for_hdd ? {hdd_sd_wr, 2'b00} : {1'b0, sd_for_apple ? apple_sd_wr : fdc_wr};
    assign sd_buff_din = sd_for_hdd ? hdd_sd_din : sd_for_apple ? apple_sd_din : fdc_sd_din;
    assign led = fdc_led | hdd_led | apple_led;

    // The trap bits of the memory. Between a write to FFD402 and one to FFD400, any access to the memory marks its
    // bytes with the bit 0 that was written. The Z80 and the 6512 stop at them
    reg marking, mark;
    always @(posedge clk) begin
        if (wr_stb & a_trap & ~a[2]) begin
            marking <= a[1];
            if (a[1])
                mark <= cpu_dout[0];
        end
        if (reset)
            {marking, mark} <= 2'b00;
    end

    wire [16:0] z80_mark, apple_mark;
    wire marked;
    dim_marks marks(
        .clk(clk),
        .wr(stb & marking & a_ram),
        .wr_addr(a[23:1]),
        .wr_ds(act_ds),
        .mark(mark),
        .a(apple_running ? apple_mark : z80_mark),
        .marked(marked)
    );

    wire [23:0] z80_trapped, apple_trapped;
    reg last_6512; // the one that has stopped
    always @(posedge clk)
        last_6512 <= apple_running | last_6512 & ~z80_running;
    wire [23:0] trapped = last_6512 ? apple_trapped : z80_trapped;

    wire [22:0] z80_a;
    wire z80_req, z80_we;
    wire [1:0] z80_ds;
    wire [15:0] z80_d;
    reg z80_ack;
    reg [15:0] z80_q;

    dim_z80 z80(
        .clk(clk),
        .ce(ce_z80),
        .reset(reset),
        .stop_wr(z80_wr & a[2:1] == 2'd0),
        .go_wr(z80_wr & a[2:1] == 2'd1),
        .page_wr(z80_wr & a[2:1] == 2'd2),
        .din(low),
        .running(z80_running),
        .trapped(z80_trapped),
        .mark_a(z80_mark),
        .marked(marked),
        .mem_a(z80_a),
        .mem_req(z80_req),
        .mem_ack(z80_ack),
        .mem_we(z80_we),
        .mem_ds(z80_ds),
        .mem_d(z80_d),
        .mem_q(z80_q)
    );

    wire [22:0] apple_a;
    wire apple_req, apple_we;
    wire [1:0] apple_ds;
    wire [15:0] apple_d;
    reg apple_ack;
    reg [15:0] apple_q;

    dim_6512 apple(
        .clk(clk),
        .reset(reset),
        .reset_wr(apple_wr & a[2:1] == 2'd0),
        .go_wr(apple_wr & a[2:1] == 2'd1),
        .config_wr(apple_wr & a[2:1] == 2'd2),
        .din(low),
        .running(apple_running),
        .trapped(apple_trapped),
        .mark_a(apple_mark),
        .marked(marked),
        .mem_a(apple_a),
        .mem_req(apple_req),
        .mem_ack(apple_ack),
        .mem_we(apple_we),
        .mem_ds(apple_ds),
        .mem_d(apple_d),
        .mem_q(apple_q),
        .fast(opt_fast_disk),
        .wprot(opt_wprot),
        .img_mounted(img_mounted[1:0]),
        .img_size(img_size),
        .sd_lba(apple_lba),
        .sd_rd(apple_rd),
        .sd_wr(apple_sd_wr),
        .sd_ack(sd_ack & sd_for_apple),
        .sd_buff_addr(sd_buff_addr),
        .sd_buff_dout(sd_buff_dout),
        .sd_buff_din(apple_sd_din),
        .sd_buff_wr(sd_buff_wr),
        .led(apple_led)
    );

    /////////////////  MEMORY  /////////////////

    reg aux_req, aux_we, aux_on;
    reg [1:0] aux_who; // 0: hard disk, 1: Z80, 2: 6512
    reg [22:0] aux_a;
    reg [1:0] aux_ds;
    reg [15:0] aux_d;
    wire aux_ack;
    wire [15:0] aux_q;
    always @(posedge clk) begin
        if (aux_on) begin
            if (aux_ack == aux_req) begin
                aux_on <= 1'b0;
                case (aux_who)
                    2'd0: {hdd_ack, hdd_q} <= {hdd_req, aux_q};
                    2'd1: {z80_ack, z80_q} <= {z80_req, aux_q};
                    default: {apple_ack, apple_q} <= {apple_req, aux_q};
                endcase
            end
        end else if (hdd_req != hdd_ack) begin
            {aux_on, aux_who, aux_req} <= {3'b100, ~aux_req};
            {aux_a, aux_we, aux_ds, aux_d} <= {hdd_a, hdd_we, hdd_ds, hdd_d};
        end else if (z80_req != z80_ack) begin
            {aux_on, aux_who, aux_req} <= {3'b101, ~aux_req};
            {aux_a, aux_we, aux_ds, aux_d} <= {z80_a, z80_we, z80_ds, z80_d};
        end else if (apple_req != apple_ack) begin
            {aux_on, aux_who, aux_req} <= {3'b110, ~aux_req};
            {aux_a, aux_we, aux_ds, aux_d} <= {apple_a, apple_we, apple_ds, apple_d};
        end
    end

    // The video takes half of the time of the memory: the CPU waits for the other half
    reg granted;
    always @(posedge clk) begin
        if (~cpu_as)
            granted <= 1'b0;
        else if (~steal)
            granted <= 1'b1;
    end
    wire no_wait = opt_cpu != 2'd0 | granted;

    wire [15:0] sd_q;
    wire sd_dtack;

    sdram_dim #(
        .ROWS(SDRAM_ROWS),
        .COLS(SDRAM_COLS)
    ) sdram(
        .SDRAM_DQ(SDRAM_DQ),
        .SDRAM_A(SDRAM_A),
        .SDRAM_DQMH(SDRAM_DQMH),
        .SDRAM_DQML(SDRAM_DQML),
        .SDRAM_BA(SDRAM_BA),
        .SDRAM_nCS(SDRAM_nCS),
        .SDRAM_nWE(SDRAM_nWE),
        .SDRAM_nRAS(SDRAM_nRAS),
        .SDRAM_nCAS(SDRAM_nCAS),
        .init(~pll_locked),
        .clk(clk),
        .clk_cap(clk_cap),
        .refresh(refresh),
        .ready(sdram_ready),
        // the spare RAM of FF2000 is in the last 64 KB of the 8 MB of the chip
        .cpu_a(a[22:1] | {{7{a_spare}}, 15'd0}),
        .cpu_d(cpu_dout),
        .cpu_rd(act_rd & a_sdram),
        .cpu_wr(act_was & a_sdram),
        .cpu_ds(act_ds & {2{act_wr}}),
        .cpu_q(sd_q),
        .cpu_dtack(sd_dtack),
        .vid_a(vid_a[22:1]),
        .vid_req(vid_req),
        .vid_q(vid_d),
        .aux_a(aux_a[21:0]),
        .aux_d(aux_d),
        .aux_we(aux_we),
        .aux_ds(aux_ds),
        .aux_req(aux_req),
        .aux_ack(aux_ack),
        .aux_q(aux_q)
    );

    /////////////////  DATA FOR THE CPU  /////////////////

    // the registers change when they are read, so what they had is kept
    reg [15:0] io_q;
    always @(posedge clk) begin
        if (stb) begin
            io_q <= 16'hffff;
            if (a_crt)
                io_q <= {8'hff, crt_q};
            if (slot_z80 | slot_6512)
                io_q <= {8'hff, id_q};
            if (slot_hdd)
                io_q <= {hdd_status, id_q};
            if (a_duart)
                io_q <= {duart_q, duart_q};
            if (a_paddle)
                io_q <= {paddle_q, paddle_q};
            if (a_disk)
                io_q <= a[2:1] == 2'd0 ? {fdc_int_n, 7'd0, fdc_status} : {8'hff, fdc_q};
            if (a_trap)
                io_q <= a[1] ? {8'd0, trapped[23:16]} : trapped[15:0];
        end
        cpu_din <= a_sdram ? sd_q : a_rom ? rom_q : a_io ? io_q : 16'hffff;
        cpu_dtack <= cpu_as & no_wait & (a_sdram ? sd_dtack : act_r2 & (act_was | act_d));
    end

    assign dbg_addr = {a[23:1], act_ds == 2'b01};
    assign dbg_rd = rd_stb;
    assign dbg_wr = wr_stb;
    assign dbg_data = act_wr ? cpu_dout : cpu_din;
    assign dbg_ds = act_ds;

    initial begin
        {div, ce_p, ce_n, ce_z80, frozen, refresh_div, irq_7} = 0;
        {act_rd, act_wr, act_was, act_d, act_r2, act_ds, cpu_dtack, granted} = 0;
        {speaker, pad_div, pad_time, pad_on, sd_who, sd_taken, last_6512, marking, mark} = 0;
        {aux_req, aux_we, aux_who, aux_on, hdd_ack, z80_ack, apple_ack} = 0;
        {boot, reset} = 2'b11;
    end

endmodule
