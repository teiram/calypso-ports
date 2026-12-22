// Sharp MZ-800, with the video RAM of the MZ-1R25

module machine #(
    parameter QD_LEAD_MS = 1940 // from the start of the motor of the Quick Disk to the data
) (
    input clk, // 35.5 MHz, 10 times the CPU and 2 times the dot clock
    input reset,
    input pause,
    input mode_switch, // at the back: 1 MZ-800, 0 MZ-700

    // SDRAM, through the arbiter
    output mem_rd,
    output mem_wr,
    output [15:0] addr,
    output [7:0] mem_din,
    input [7:0] mem_dout,
    output mem_free, // the CPU will not use the memory for a while

    output [3:0] kb_row,
    input [7:0] kb_keys,

    input play_key, // of the recorder
    input tape_in,
    output reg motor,
    output tape_out,

    input [5:0] joy_a, // button 2, button 1, right, left, down, up
    input [5:0] joy_b,

    // Quick Disk
    input qd_on,
    input qd_mounted,
    input [63:0] qd_size,
    output [31:0] sd_lba,
    output sd_rd,
    output sd_wr,
    input sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_buff_dout,
    output [7:0] sd_buff_din,
    input sd_buff_wr,

    // floppy drives, the interface is there with a disk in any of them
    input fd_on,
    input fd_fast,
    input [1:0] fd_mounted,
    input [63:0] fd_size,
    output [31:0] fd_lba,
    output [1:0] fd_rd,
    output [1:0] fd_wr,
    input fd_ack,
    output [7:0] fd_buff_din,
    output fd_motor,

    output sound,
    output [13:0] psg,

    output hs,
    output vs,
    output hb,
    output vb,
    output [3:0] color, // I, G, R, B
    output [10:0] h, // the dot after the one of the color, from the left border
    output [8:0] v,
    output ce_dot
);

    /////////////////  CPU  /////////////////

    reg [3:0] div;
    assign ce_dot = ~div[0];
    wire phase_p = div == 4'd0;
    wire cen_p = phase_p & ~pause;
    wire cen_n = div == 4'd5 & ~pause;

    initial div = 4'd0;

    always @(posedge clk)
        div <= div == 4'd9 ? 4'd0 : div + 4'd1;

    wire m1_n;
    wire mreq_n;
    wire iorq_n;
    wire rd_n;
    wire wr_n;
    wire rfsh_n;
    wire wait_n;
    wire int_n;
    wire [7:0] dout;
    reg [7:0] din;

    T80pa cpu(
        .RESET_n(~reset),
        .CLK(clk),
        .CEN_p(cen_p),
        .CEN_n(cen_n),
        .WAIT_n(wait_n),
        .INT_n(int_n),
        .NMI_n(1'b1),
        .BUSRQ_n(1'b1),
        .M1_n(m1_n),
        .MREQ_n(mreq_n),
        .IORQ_n(iorq_n),
        .RD_n(rd_n),
        .WR_n(wr_n),
        .RFSH_n(rfsh_n),
        .HALT_n(),
        .BUSAK_n(),
        .A(addr),
        .DI(din),
        .DO(dout)
    );

    reg old_m1_n;
    reg old_rd;
    reg old_wr;
    reg old_out;
    reg old_in;
    reg old_rfsh_n;
    wire rd = ~mreq_n & ~rd_n;
    wire wr = ~mreq_n & ~wr_n;
    wire out = ~iorq_n & ~wr_n;
    wire in = ~iorq_n & ~rd_n & m1_n;
    wire wr_stb = wr & ~old_wr;
    wire rd_end = ~rd & old_rd;
    wire out_stb = out & ~old_out;
    wire in_stb = in & ~old_in;
    wire in_end = ~in & old_in;

    always @(posedge clk) begin
        old_m1_n <= m1_n;
        old_rd <= rd;
        old_wr <= wr;
        old_out <= out;
        old_in <= in;
        old_rfsh_n <= rfsh_n;
    end

    /////////////////  BANKS  /////////////////

    wire [3:0] dmd;
    wire mode700 = dmd[3];
    reg rom_0;
    reg rom_1;
    reg vram_on;
    reg rom_e;
    reg closed; // nothing at E000 - FFFF

    always @(posedge clk) begin
        if (reset) begin
            {rom_0, rom_1, vram_on, rom_e, closed} <= 5'b11110;
        end else if (out_stb & addr[7:3] == 5'b11100) begin
            case (addr[2:0])
                3'd0: {rom_0, rom_1} <= 2'b00;
                3'd1: rom_e <= 1'b0;
                3'd2: rom_0 <= 1'b1;
                3'd3: rom_e <= 1'b1;
                3'd4: begin
                    {rom_0, rom_e, closed} <= 3'b110;
                    {rom_1, vram_on} <= {2{~mode700}};
                end
                3'd5: closed <= 1'b1;
                3'd6: closed <= 1'b0;
                default: ;
            endcase
        end else if (in_stb & addr[7:1] == 7'b1110000) begin
            {rom_1, vram_on} <= {2{~addr[0]}};
        end
    end

    wire [3:0] page = addr[15:12];
    wire top = page[3:1] == 3'b111;
    wire top_rom = top & rom_e & ~closed;
    wire registers = top_rom & addr[12:4] == 9'd0; // E000 - E00F
    wire rom_sel = (page == 4'h0 & rom_0) | (page == 4'h1 & rom_1) | (top_rom & ~registers);
    wire vram_sel = mode700 ? (page == 4'hc & vram_on) | (page == 4'hd & rom_e)
                            : vram_on & page[3:2] == 2'b10 & (~page[1] | dmd[2]);
    wire io_sel = registers & mode700;
    wire ram_sel = ~rom_sel & ~vram_sel & ~registers & ~(top & closed);

    /////////////////  MEMORY  /////////////////

    // monitor 1Z-013B, characters, and the loader with the monitor 9Z-504M
    reg [7:0] rom[16384];
    reg [7:0] rom_q;

    initial $readmemh("rom/mz800.hex", rom);

    always @(posedge clk)
        rom_q <= rom[{addr[15], addr[12:0]}];

    assign mem_rd = (~m1_n & old_m1_n) | (rd & ~old_rd & m1_n & ram_sel);
    assign mem_wr = wr_stb & ram_sel;
    assign mem_din = dout;
    assign mem_free = ~rfsh_n & old_rfsh_n;

    /////////////////  I/O  /////////////////

    wire io = ~iorq_n & m1_n;
    wire io_d = io & ~mode700 & addr[7:3] == 5'b11010; // D0 - D7
    wire gdg_status_cs = io & addr[7:0] == 8'hce;
    wire joy_a_cs = io & addr[7:0] == 8'hf0;
    wire joy_b_cs = io & addr[7:0] == 8'hf1;
    wire psg_cs = io & addr[7:0] == 8'hf2;
    wire qd_cs = io & addr[7:2] == 6'b111101 & qd_on; // F4 - F7
    wire fd_cs = io & addr[7:3] == 5'b11011 & fd_on; // D8 - DF
    wire pio_cs = io & addr[7:2] == 6'b111111; // FC - FF
    wire ppi_cs = io_d & ~addr[2] | io_sel & addr[3:2] == 2'd0;
    wire pit_cs = io_d & addr[2] | io_sel & addr[3:2] == 2'd1;
    // when a read of the port ends, the next one is for the other byte
    wire pit_in_end = in_end & ~mode700 & addr[7:2] == 6'b110101;
    wire e008_cs = io_sel & addr[3:0] == 4'd8;
    wire dev_wr = wr_stb | out_stb;

    wire [7:0] gdg_dout;
    wire [7:0] pio_dout;
    wire [7:0] pio_vector;
    wire pio_vector_on;
    wire pio_int_n;
    wire [7:0] qd_dout;
    wire [7:0] fd_dout;
    wire fd_int_n;
    wire [7:0] ppi_dout;
    wire [7:0] pit_dout;
    wire [7:0] pa;
    wire [7:0] pc;
    wire hbln;
    wire vbln;
    wire sts_hs;
    wire sts_vs;
    wire tempo;
    reg cursor;

    always @(*) begin
        if (mreq_n)
            din = pio_vector_on ? pio_vector :
                  rd_n ? 8'hff :
                  gdg_status_cs ? {hbln, vbln, sts_hs, sts_vs, 2'b00, mode_switch, tempo} :
                  joy_a_cs ? {2'b11, pa[4] ? 6'h3f : ~joy_a} :
                  joy_b_cs ? {2'b11, pa[5] ? 6'h3f : ~joy_b} :
                  qd_cs ? qd_dout :
                  fd_cs ? fd_dout :
                  pio_cs ? pio_dout :
                  ppi_cs ? ppi_dout :
                  pit_cs ? pit_dout : 8'hff;
        else if (rom_sel)
            din = rom_q;
        else if (vram_sel)
            din = gdg_dout;
        else if (ppi_cs)
            din = ppi_dout;
        else if (pit_cs)
            din = pit_dout;
        else if (e008_cs)
            din = {hbln, 6'd0, tempo};
        else if (ram_sel)
            din = mem_dout;
        else
            din = 8'hff;
    end

    ppi ppi(
        .clk(clk),
        .reset(reset),
        .cs(ppi_cs),
        .wr(dev_wr),
        .addr(addr[1:0]),
        .din(dout),
        .dout(ppi_dout),
        .pa(pa),
        .pb_in(kb_keys),
        .pc_in({vbln, cursor, tape_in, motor, 4'hf}),
        .pc(pc)
    );

    assign kb_row = pa[3:0];
    assign tape_out = pc[1];

    /////////////////  WAIT  /////////////////

    wire gdg_wait_n;
    wire gdg_busy;
    wire gdg_out = io & (addr[7:2] == 6'b110011);
    reg [3:0] psg_div;
    reg psg_wait;
    reg [1:0] psg_min;
    reg psg_taken;

    // The sound chip takes a byte in 16 cycles, that start at a multiple of 16: 19 to 34 of wait
    always @(posedge clk) begin
        if (reset) begin
            psg_wait <= 1'b0;
            psg_div <= 4'd0;
        end else begin
            if (phase_p)
                psg_div <= psg_div + 4'd1;
            if (out_stb & psg_cs) begin
                psg_wait <= 1'b1;
                psg_min <= 2'd3;
                psg_taken <= 1'b0;
            end else if (phase_p & psg_wait) begin
                if (|psg_min)
                    psg_min <= psg_min - 2'd1;
                else if (psg_div == 4'd0)
                    {psg_taken, psg_wait} <= {1'b1, ~psg_taken};
            end
        end
    end

    assign wait_n = gdg_wait_n & ~(psg_cs & (psg_wait | out_stb)) & ~(gdg_out & ~wr_n & gdg_busy);

    /////////////////  QUICK DISK  /////////////////

    // MZ-1E19, its software is in the ROM
    wire qd_drive2_rd;
    wire qd_drive2_wr;

    quickdisk #(
        .CLK_HZ(35_500_000),
        .LEAD_MS(QD_LEAD_MS))
    quickdisk(
        .clk(clk),
        .cen(1'b1),
        .reset(reset),

        .sel(qd_cs),
        .addr({2'b01, addr[1:0]}),
        .rd(~rd_n),
        .wr(~wr_n),
        .din(dout),
        .dout(qd_dout),

        .img_mounted({1'b0, qd_mounted}),
        .img_size(qd_size),

        .sd_lba(sd_lba),
        .sd_rd({qd_drive2_rd, sd_rd}),
        .sd_wr({qd_drive2_wr, sd_wr}),
        .sd_ack(sd_ack),
        .sd_buff_addr(sd_buff_addr),
        .sd_buff_dout(sd_buff_dout),
        .sd_buff_din(sd_buff_din),
        .sd_buff_wr(sd_buff_wr)
    );

    /////////////////  FLOPPY DRIVES  /////////////////

    // MZ-1E05, its software is in the ROM
    floppy #(
        .CLK_HZ(35_500_000))
    floppy(
        .clk(clk),
        .reset(reset),
        .fast(fd_fast),

        .sel(fd_cs),
        .addr(addr[2:0]),
        .rd(~rd_n),
        .wr(~wr_n),
        .din(dout),
        .dout(fd_dout),
        .int_n(fd_int_n),
        .motor(fd_motor),

        .img_mounted(fd_mounted),
        .img_size(fd_size),

        .sd_lba(fd_lba),
        .sd_rd(fd_rd),
        .sd_wr(fd_wr),
        .sd_ack(fd_ack),
        .sd_buff_addr(sd_buff_addr),
        .sd_buff_dout(sd_buff_dout),
        .sd_buff_din(fd_buff_din),
        .sd_buff_wr(sd_buff_wr)
    );

    /////////////////  TIMERS  /////////////////

    // The cursor blinks with a 556: its capacitor charges with the output high, up to 2/3, and
    // discharges with it low, down to 1/3. PA7 low holds the output low. The short pulses of the
    // programs do not empty the capacitor, so the blink goes on.
    localparam CLK_KHZ = 35_500;
    localparam CURSOR_LOW = CLK_KHZ*197;
    localparam CURSOR_HIGH = CLK_KHZ*533;

    reg [24:0] cursor_level;

    initial begin
        cursor = 1'b0;
        cursor_level = 25'd0;
    end

    always @(posedge clk) begin
        if (cursor)
            cursor_level <= cursor_level + 25'd1;
        else if (|cursor_level)
            cursor_level <= cursor_level - 25'd1;

        if (~pa[7] | cursor_level >= CURSOR_HIGH)
            cursor <= 1'b0;
        else if (cursor_level <= CURSOR_LOW)
            cursor <= 1'b1;
    end

    reg gate_0;
    wire pit_clk;
    wire [2:0] pit_out;

    always @(posedge clk) begin
        if (reset)
            gate_0 <= 1'b0;
        else if (wr_stb & e008_cs)
            gate_0 <= dout[0];
    end

    pit pit(
        .clk(clk),
        .reset(reset),
        .cs(pit_cs | pit_in_end),
        .wr(dev_wr),
        .rd(rd_end | pit_in_end),
        .addr(addr[1:0]),
        .din(dout),
        .dout(pit_dout),
        .count_clk({pit_out[1], hs, pit_clk}),
        .gate({2'b11, gate_0 | ~mode700}),
        .out(pit_out)
    );

    assign sound = pit_out[0] & pc[0];
    assign int_n = ~(pit_out[2] & pc[2]) & pio_int_n & fd_int_n;

    // the timer and the vertical blanking, there is no printer
    z80pio pio(
        .clk(clk),
        .reset(reset),
        .cs(pio_cs),
        .wr(out_stb),
        .port_b(addr[0]),
        .control(~addr[1]),
        .din(dout),
        .dout(pio_dout),
        .m1_n(m1_n),
        .iorq_n(iorq_n),
        .rd(rd),
        .bus(din),
        .int_n(pio_int_n),
        .vector_on(pio_vector_on),
        .vector(pio_vector),
        .pa_in({2'b11, vbln, ~pit_out[0], 4'b0010}),
        .pb_in(8'hff)
    );

    sn76489 sn76489(
        .clk(clk),
        .cen(cen_p),
        .reset(reset),
        .wr(out_stb & psg_cs),
        .din(dout),
        .sound(psg)
    );

    /////////////////  RECORDER  /////////////////

    // PC3 toggles the motor while PLAY is pressed, not in the first half a second, as the monitor
    // also moves PC3 when it starts. Some programs wait until PLAY is not pressed.
    reg [24:0] play_cnt;
    reg old_pc3;
    wire started = play_cnt == CLK_KHZ*500;
    wire play = started & play_key;

    always @(posedge clk) begin
        old_pc3 <= pc[3];
        if (reset)
            play_cnt <= 25'd0;
        else if (~started)
            play_cnt <= play_cnt + 25'd1;
        if (reset | ~play)
            motor <= 1'b0;
        else if (pc[3] & ~old_pc3)
            motor <= ~motor;
    end

    /////////////////  VIDEO  /////////////////

    gdg gdg(
        .clk(clk),
        .ce(ce_dot),
        .cen_p(phase_p),
        .reset(reset),

        .io_wr(out_stb),
        .addr(addr),
        .din(dout),

        .vram_sel(vram_sel),
        .mreq_n(mreq_n),
        .rfsh_n(rfsh_n),
        .rd_n(rd_n),
        .wr_stb(wr_stb),
        .dout(gdg_dout),
        .wait_n(gdg_wait_n),
        .io_busy(gdg_busy),

        .dmd(dmd),

        .hbln(hbln),
        .vbln(vbln),
        .sts_hs(sts_hs),
        .sts_vs(sts_vs),
        .tempo(tempo),
        .pit_clk(pit_clk),

        .hs(hs),
        .vs(vs),
        .hb(hb),
        .vb(vb),
        .color(color),
        .h(h),
        .v(v)
    );

endmodule
