// Sharp MZ-700, European and Japanese, and MZ-1500

module machine #(
    parameter QD_LEAD_MS = 1940 // from the start of the motor of the Quick Disk to the data
) (
    input clk, // 35.47 MHz, 10 times the CPU and 4 times the dot clock
    input reset,
    input pause,
    input [1:0] model, // 0 MZ-700, 1 Japanese MZ-700, 2 MZ-1500

    // SDRAM, through the arbiter
    output mem_rd,
    output mem_wr,
    output [15:0] addr,
    output [7:0] mem_din,
    input [7:0] mem_dout,
    output mem_free, // the CPU will not use the memory for a while

    output [3:0] kb_row,
    input [7:0] kb_keys,

    input tape_in,
    output reg motor,
    output tape_out,

    input joy_on,
    input [5:0] joy_a, // button 2, button 1, up, down, left, right
    input [5:0] joy_b,

    input pcg_on,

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
    output [13:0] psg_l,
    output [13:0] psg_r,

    output hs,
    output vs,
    output hb,
    output vb,
    output r,
    output g,
    output b
);

    /////////////////  CPU  /////////////////

    wire japan = model != 2'd0;
    wire mz1500 = model == 2'd2;

    // The Japanese models have 3.5795 MHz: two of each 21 cycles are a clock shorter
    reg [3:0] div;
    reg [4:0] cycle;
    wire short_cycle = japan & (cycle == 5'd0 | cycle == 5'd10);
    wire div_last = div == (short_cycle ? 4'd8 : 4'd9);
    wire cen_p = div == 4'd0 & ~pause;
    wire cen_n = div == 4'd5 & ~pause;

    initial begin
        div = 4'd0;
        cycle = 5'd0;
    end

    always @(posedge clk) begin
        if (~pause) begin
            div <= div_last ? 4'd0 : div + 4'd1;
            if (div_last)
                cycle <= cycle == 5'd20 ? 5'd0 : cycle + 5'd1;
        end
    end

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
    reg old_rfsh_n;
    wire rd = ~mreq_n & ~rd_n;
    wire wr = ~mreq_n & ~wr_n;
    wire out = ~iorq_n & ~wr_n;
    wire wr_stb = wr & ~old_wr;
    wire rd_end = ~rd & old_rd;
    wire out_stb = out & ~old_out;

    always @(posedge clk) begin
        old_m1_n <= m1_n;
        old_rd <= rd;
        old_wr <= wr;
        old_out <= out;
        old_rfsh_n <= rfsh_n;
    end

    /////////////////  BANKS  /////////////////

    reg low_rom;
    reg high_io;
    reg high_on;
    reg pcg_bank_on; // MZ-1500: the memory of the PCG, or the character ROM
    reg [1:0] pcg_bank;

    always @(posedge clk) begin
        if (reset) begin
            {low_rom, high_io, high_on} <= 3'b111;
            pcg_bank_on <= 1'b0;
            pcg_bank <= 2'd0;
        end else if (out_stb & addr[7:3] == 5'b11100) begin
            case (addr[2:0])
                3'd0: low_rom <= 1'b0;
                3'd1: high_io <= 1'b0;
                3'd2: low_rom <= 1'b1;
                3'd3: high_io <= 1'b1;
                3'd4: begin
                    {low_rom, high_io, high_on} <= 3'b111;
                    pcg_bank_on <= 1'b0;
                end
                3'd5: begin
                    high_on <= mz1500;
                    pcg_bank_on <= mz1500;
                    pcg_bank <= dout[1:0];
                end
                3'd6: begin
                    high_on <= 1'b1;
                    pcg_bank_on <= 1'b0;
                end
                default: ;
            endcase
        end
    end

    wire low = addr[15:12] == 4'h0;
    wire high = addr[15:12] >= 4'hd;
    wire rom_sel = low & low_rom;
    wire high_free = high_on & ~pcg_bank_on;
    wire vram_sel = addr[15:12] == 4'hd & high_io & high_free;
    wire io_sel = addr[15:5] == 11'b11100000000 & high_io & high_free;
    wire ram_sel = high ? ~high_io & high_free : 1'b1;
    wire pcg_win = pcg_bank_on & (addr[15:12] == 4'hd | addr[15:12] == 4'he);
    wire ext_sel = mz1500 & addr[15:11] >= 5'b11101 & high_io & high_free; // E800 - FFFF

    /////////////////  MEMORY  /////////////////

    reg [7:0] rom[4096];
    reg [7:0] rom_e_q;
    reg [7:0] rom_j[4096];
    reg [7:0] rom_j_q;
    reg [7:0] ext_rom[6144];
    reg [7:0] ext_rom_q;
    reg [1:0] rom_start;
    wire [7:0] rom_q;
    reg [7:0] chars[2048];
    reg [7:0] chars_q;
    reg [7:0] char;
    reg [7:0] attrs[2048];
    reg [7:0] attrs_q;
    reg [7:0] attr;
    wire [10:0] char_addr;
    wire [1:0] ext_page = addr[12:11] - 2'd1;

    initial begin
        $readmemh("rom/monitor.hex", rom);
        $readmemh("rom/monitor_j.hex", rom_j);
        $readmemh("rom/mz1500.hex", ext_rom);
    end

    always @(posedge clk) begin
        rom_e_q <= rom[addr[11:0]];
        rom_j_q <= rom_j[addr[11:0]];
        ext_rom_q <= ext_rom[{ext_page, addr[10:0]}];
        rom_start <= {addr[11:0] == 12'd2, addr[11:0] == 12'd1};
    end

    // the monitor of the MZ-1500 is the Japanese one, but it starts with JP E800
    assign rom_q = ~japan ? rom_e_q :
                   mz1500 & rom_start[0] ? 8'h00 :
                   mz1500 & rom_start[1] ? 8'he8 : rom_j_q;

    always @(posedge clk) begin
        if (wr_stb & vram_sel & ~addr[11])
            chars[addr[10:0]] <= dout;
        chars_q <= chars[addr[10:0]];
    end

    always @(posedge clk)
        char <= chars[char_addr];

    always @(posedge clk) begin
        if (wr_stb & vram_sel & addr[11])
            attrs[addr[10:0]] <= dout;
        attrs_q <= attrs[addr[10:0]];
    end

    always @(posedge clk)
        attr <= attrs[char_addr];

    // the RAM is under the ROM, also for the writes
    assign mem_rd = (~m1_n & old_m1_n) | (rd & ~old_rd & m1_n & ram_sel);
    assign mem_wr = wr_stb & ram_sel & ~rom_sel;
    assign mem_din = dout;
    assign mem_free = ~rfsh_n & old_rfsh_n;

    /////////////////  WAIT  /////////////////

    wire blnk;
    wire blnk_pcg;
    reg waited;

    // a cycle for the ROM, until the next blanking for the video RAM
    always @(posedge clk) begin
        if (mreq_n)
            waited <= 1'b0;
        else if (cen_n)
            waited <= 1'b1;
    end

    assign wait_n = ~(rd & rom_sel & ~waited) & ~(~mreq_n & rfsh_n & vram_sel & ~blnk)
                    & ~(~mreq_n & rfsh_n & pcg_win & ~blnk_pcg);

    /////////////////  I/O  /////////////////

    wire qd_rom_sel = addr[15:11] == 5'b11101 & high_io & high_on & qd_on & ~mz1500; // E800 - EFFF
    wire fd_rom_sel = addr[15:12] == 4'hf & high_io & high_on & fd_on & ~mz1500; // F000 - FFFF
    wire fd_cs = ~iorq_n & m1_n & addr[7:3] == 5'b11011 & fd_on & ~mz1500; // ports D8 - DF
    wire qd_cs = ~iorq_n & m1_n & addr[7:2] == 6'b111101 & (qd_on | mz1500); // ports F4 - F7
    wire pio_cs = ~iorq_n & m1_n & addr[7:2] == 6'b111111 & mz1500; // ports FC - FF
    wire ppi_cs = io_sel & addr[4:2] == 3'd0;
    wire pit_cs = io_sel & addr[4:2] == 3'd1;
    wire joy_cs = io_sel & addr[4:2] == 3'd2;
    wire pcg_cs = io_sel & addr[4:2] == 3'd4 & pcg_on & ~mz1500;
    reg [7:0] qd_rom_q;
    reg [7:0] fd_rom_q;
    wire [7:0] fd_dout;
    wire fd_int_n;
    wire [7:0] pio_dout;
    wire [7:0] pio_vector;
    wire pio_vector_on;
    wire pio_int_n;
    wire [7:0] pcg_cpu_q;
    wire [7:0] qd_dout;
    wire [7:0] ppi_dout;
    wire [7:0] pit_dout;
    wire [7:0] pa;
    wire [7:0] pc;
    wire hblk;
    wire vblk;
    wire cursor;
    wire tempo;
    wire [1:0] joy_a_lines;
    wire [1:0] joy_b_lines;

    always @(*) begin
        if (mreq_n)
            din = pio_vector_on ? pio_vector :
                  qd_cs & ~rd_n ? qd_dout :
                  fd_cs & ~rd_n ? fd_dout :
                  pio_cs & ~rd_n ? pio_dout : 8'hff;
        else if (rom_sel)
            din = rom_q;
        else if (pcg_win)
            din = pcg_cpu_q;
        else if (ext_sel)
            din = ext_rom_q;
        else if (vram_sel)
            din = addr[11] ? attrs_q : chars_q;
        else if (qd_rom_sel)
            din = qd_rom_q;
        else if (fd_rom_sel)
            din = fd_rom_q;
        else if (ppi_cs)
            din = ppi_dout;
        else if (pit_cs)
            din = pit_dout;
        else if (joy_cs)
            din = {~hblk, 2'b11, joy_on ? {joy_b_lines, joy_a_lines} : 4'hf, tempo};
        else if (ram_sel)
            din = mem_dout;
        else
            din = 8'hff;
    end

    ppi ppi(
        .clk(clk),
        .reset(reset),
        .cs(ppi_cs),
        .wr(wr_stb),
        .addr(addr[1:0]),
        .din(dout),
        .dout(ppi_dout),
        .pa(pa),
        .pb_in(kb_keys),
        .pc_in({~vblk, cursor, tape_in, motor, 4'hf}),
        .pc(pc)
    );

    assign kb_row = pa[3:0];
    assign tape_out = pc[1];

    /////////////////  QUICK DISK  /////////////////

    // MZ-1E14: the ROM of the interface, 9Z-503M, and the SIO of the drive
    // It is made of logic, as the memory blocks are all in use
    (* romstyle = "logic" *) reg [7:0] qd_rom[2048];
    wire qd_drive2_rd;
    wire qd_drive2_wr;

    initial $readmemh("rom/mz1e14.hex", qd_rom);

    always @(posedge clk)
        qd_rom_q <= qd_rom[addr[10:0]];

    quickdisk #(
        .CLK_HZ(35_454_545),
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

    // MZ-1E05, with its ROM, also of logic
    (* romstyle = "logic" *) reg [7:0] fd_rom[4096];

    initial $readmemh("rom/mz1e05.hex", fd_rom);

    always @(posedge clk)
        fd_rom_q <= fd_rom[addr[11:0]];

    floppy #(
        .CLK_HZ(35_454_545))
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

    /////////////////  JOYSTICKS  /////////////////

    joystick joystick_a(
        .clk(clk),
        .vblk(vblk),
        .pad(joy_a),
        .lines(joy_a_lines)
    );

    joystick joystick_b(
        .clk(clk),
        .vblk(vblk),
        .pad(joy_b),
        .lines(joy_b_lines)
    );

    /////////////////  TIMERS  /////////////////

    // The two halves of the 556: the tempo always runs, the cursor starts with PA7
    localparam CLK_KHZ = 35_455;
    localparam TEMPO_HIGH = CLK_KHZ*1372/100;
    localparam TEMPO_LOW = CLK_KHZ*1247/100;
    localparam CURSOR_FIRST = CLK_KHZ*533;
    localparam CURSOR_HIGH = CLK_KHZ*336;
    localparam CURSOR_LOW = CLK_KHZ*326;

    reg [18:0] tempo_cnt;
    reg tempo_out;
    reg [24:0] cursor_cnt;
    reg cursor_out;
    reg cursor_first;

    assign tempo = tempo_out;
    assign cursor = cursor_out;

    initial begin
        tempo_cnt = 19'd0;
        tempo_out = 1'b0;
    end

    always @(posedge clk) begin
        if (tempo_cnt == 19'd0) begin
            tempo_out <= ~tempo_out;
            tempo_cnt <= tempo_out ? TEMPO_LOW : TEMPO_HIGH;
        end else begin
            tempo_cnt <= tempo_cnt - 19'd1;
        end

        if (~pa[7]) begin
            cursor_out <= 1'b0;
            cursor_first <= 1'b1;
            cursor_cnt <= 25'd0;
        end else if (cursor_cnt == 25'd0) begin
            cursor_out <= ~cursor_out;
            cursor_first <= 1'b0;
            cursor_cnt <= cursor_out ? CURSOR_LOW : cursor_first ? CURSOR_FIRST : CURSOR_HIGH;
        end else begin
            cursor_cnt <= cursor_cnt - 25'd1;
        end
    end

    reg sound_gate;
    wire char_clk;
    wire [2:0] pit_out;

    always @(posedge clk) begin
        if (reset)
            sound_gate <= 1'b0;
        else if (wr_stb & joy_cs)
            sound_gate <= dout[0];
    end

    pit pit(
        .clk(clk),
        .reset(reset),
        .cs(pit_cs),
        .wr(wr_stb),
        .rd(rd_end),
        .addr(addr[1:0]),
        .din(dout),
        .dout(pit_dout),
        .count_clk({pit_out[1], blnk, char_clk}),
        .gate({2'b11, sound_gate}),
        .out(pit_out)
    );

    assign sound = ~pit_out[0] & (pc[0] | ~mz1500);
    assign int_n = ~(pit_out[2] & pc[2]) & (pio_int_n | ~mz1500) & fd_int_n;

    // only the timers, there is no printer
    z80pio pio(
        .clk(clk),
        .reset(reset | ~mz1500),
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
        .pa_in({2'b11, pit_out[1], pit_out[0], 4'b0010}),
        .pb_in(8'hff)
    );

    /////////////////  SOUND CHIPS  /////////////////

    // port E9 writes to both
    wire psg_wr = out_stb & mz1500;

    sn76489 left(
        .clk(clk),
        .cen(cen_p),
        .reset(reset | ~mz1500),
        .wr(psg_wr & (addr[7:0] == 8'hf2 | addr[7:0] == 8'he9)),
        .din(dout),
        .sound(psg_l)
    );

    sn76489 right(
        .clk(clk),
        .cen(cen_p),
        .reset(reset | ~mz1500),
        .wr(psg_wr & (addr[7:0] == 8'hf3 | addr[7:0] == 8'he9)),
        .din(dout),
        .sound(psg_r)
    );

    /////////////////  RECORDER  /////////////////

    // PC3 toggles the motor while PLAY is pressed. It is half a second after the reset, as the
    // monitor also moves PC3 when it starts.
    reg [24:0] play_cnt;
    reg old_pc3;
    wire play = play_cnt == CLK_KHZ*500;

    always @(posedge clk) begin
        old_pc3 <= pc[3];
        if (reset)
            play_cnt <= 25'd0;
        else if (~play)
            play_cnt <= play_cnt + 25'd1;
        if (reset | ~play)
            motor <= 1'b0;
        else if (pc[3] & ~old_pc3)
            motor <= ~motor;
    end

    /////////////////  PCG-700  /////////////////

    // RAM for the dots of the characters 80 to FF of both sets
    reg [7:0] cgrom[4096];
    reg [7:0] cgrom_e_q;
    reg [7:0] cgrom_e_copy;
    reg [7:0] cgrom_j[4096];
    reg [7:0] cgrom_j_q;
    reg [7:0] cgrom_j_copy;
    wire [7:0] cgrom_q = japan ? cgrom_j_q : cgrom_e_q;
    wire [7:0] cgrom_copy = japan ? cgrom_j_copy : cgrom_e_copy;
    wire [11:0] copy_addr;
    reg [7:0] pcg[2048];
    reg [7:0] pcg_q;
    reg [7:0] pcg_data;
    reg [10:0] pcg_addr;
    reg [7:3] pcg_control;
    reg [1:0] pcg_wr;
    reg pcg_char;
    wire [2:0] row;

    initial begin
        $readmemh("rom/cgrom.hex", cgrom);
        $readmemh("rom/cgrom_j.hex", cgrom_j);
    end

    always @(posedge clk) begin
        pcg_wr <= {pcg_wr[0], 1'b0};
        if (reset) begin
            pcg_control <= 5'b00001;
        end else if (wr_stb & pcg_cs) begin
            case (addr[1:0])
                2'd0: pcg_data <= dout;
                2'd1: pcg_addr[7:0] <= dout;
                2'd2: begin
                    {pcg_control, pcg_addr[10:8]} <= dout;
                    // at the falling edge of the write bit
                    pcg_wr[0] <= pcg_control[4] & ~dout[4];
                end
                default: ;
            endcase
        end
    end

    always @(posedge clk) begin
        cgrom_e_q <= cgrom[{attr[7], char, row}];
        cgrom_j_q <= cgrom_j[{attr[7], char, row}];
    end

    // the CPU of the MZ-1500 can read it
    assign copy_addr = mz1500 ? addr[11:0] : {pcg_addr[10], 1'b1, pcg_addr[9:0]};

    always @(posedge clk) begin
        cgrom_e_copy <= cgrom[copy_addr];
        cgrom_j_copy <= cgrom_j[copy_addr];
    end

    always @(posedge clk) begin
        if (pcg_wr[1])
            pcg[pcg_addr] <= pcg_control[5] ? cgrom_copy : pcg_data;
    end

    always @(posedge clk) begin
        pcg_q <= pcg[{attr[7], char[6:0], row}];
        pcg_char <= char[7] & pcg_on & ~pcg_control[3] & ~mz1500;
    end

    /////////////////  PCG OF THE MZ-1500  /////////////////

    // 1024 characters in three planes: blue, red and green
    wire [7:0] plane_cpu_q[3];
    wire [7:0] plane_q[3];
    wire [12:0] plane_addr = {~addr[12], addr[11:0]};

    assign pcg_cpu_q = pcg_bank == 2'd0 ? cgrom_copy : plane_cpu_q[pcg_bank - 2'd1];

    genvar i;
    generate
        for (i = 0; i < 3; i = i + 1) begin : planes
            pcg_plane plane(
                .clk(clk),
                .cpu_wr(wr_stb & pcg_win & pcg_bank == i + 1),
                .cpu_addr(plane_addr),
                .cpu_din(dout),
                .cpu_dout(plane_cpu_q[i]),
                .addr({attr[7:6], char, row}),
                .dout(plane_q[i])
            );
        end
    endgenerate

    // the palette is also for the characters
    reg [1:0] priority_reg;
    reg [2:0] palette[8];
    wire [2:0] code;
    integer j;

    always @(posedge clk) begin
        if (reset | ~mz1500) begin
            priority_reg <= 2'd0;
            for (j = 0; j < 8; j = j + 1)
                palette[j] <= j[2:0];
        end else if (out_stb & addr[7:0] == 8'hf0) begin
            priority_reg <= dout[1:0];
        end else if (out_stb & addr[7:0] == 8'hf1) begin
            palette[dout[6:4]] <= dout[2:0];
        end
    end

    /////////////////  VIDEO  /////////////////

    video video(
        .clk(clk),
        .ntsc(japan),
        .char_addr(char_addr),
        .attr(attr),
        .row(row),
        .font(pcg_char ? pcg_q : cgrom_q),
        .pcg_on(priority_reg[0]),
        .pcg_first(priority_reg[1]),
        .pcg({plane_q[2], plane_q[1], plane_q[0]}),
        .code(code),
        .color(palette[code]),
        .char_clk(char_clk),
        .blnk(blnk),
        .blnk_pcg(blnk_pcg),
        .hblk(hblk),
        .vblk(vblk),
        .hs(hs),
        .vs(vs),
        .hb(hb),
        .vb(vb),
        .r(r),
        .g(g),
        .b(b)
    );

endmodule

module pcg_plane(
    input clk,

    input cpu_wr,
    input [12:0] cpu_addr,
    input [7:0] cpu_din,
    output reg [7:0] cpu_dout,

    input [12:0] addr,
    output reg [7:0] dout
);

    reg [7:0] mem[8192];

    always @(posedge clk) begin
        if (cpu_wr)
            mem[cpu_addr] <= cpu_din;
        cpu_dout <= mem[cpu_addr];
    end

    always @(posedge clk)
        dout <= mem[addr];

endmodule
