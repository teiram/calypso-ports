// Altair 8800: CPU board, 63 KB of RAM, the ROMs of the Turnkey monitor (FD00h) and the disk
// boot loader (FF00h), serial card with its terminal, floppy drives and the front panel. 800 x 600 picture, clock of 36 MHz.

module machine(
    input clk,
    input por,
    input reset,

    output [15:0] ram_addr,
    output ram_rd,
    output ram_we,
    output [7:0] ram_din,
    input [7:0] ram_dout,

    input key_strobe,
    input key_pressed,
    input key_extended,
    input [7:0] key_code,

    input [1:0] terminal_color,
    input flashing_cursor,
    input full_screen,

    input write_protect,
    input sound_enable,
    input sound_motor,

    input [3:0] img_mounted,
    input [31:0] img_size,
    output [31:0] sd_lba,
    output [3:0] sd_rd,
    output [3:0] sd_wr,
    input sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_buff_dout,
    output [7:0] sd_buff_din,
    input sd_buff_wr,

    output hsync,
    output vsync,
    output hblank,
    output vblank,
    output [11:0] rgb,

    output reg signed [15:0] audio
);

    localparam PANEL_HEIGHT = 10'd300;

    /////////////////  CLOCKS  /////////////////

    // 2 MHz
    reg [4:0] cnt;
    wire f1 = cnt == 5'd0;
    wire f2 = cnt == 5'd9;

    always @(posedge clk)
        cnt <= cnt == 5'd17 ? 5'd0 : cnt + 5'd1;

    /////////////////  KEYBOARD  /////////////////

    // Control-F1 gives it to the panel or the terminal, Control-F2 swaps their places,
    // Control-F3 or the OSD show only the terminal, with doubled lines
    reg terminal_active;
    reg swapped;
    reg full_terminal = 1'b0;
    reg full_screen_last = 1'b0;
    reg ctrl;

    always @(posedge clk) begin
        full_screen_last <= full_screen;
        if (full_screen_last != full_screen)
            full_terminal <= full_screen;

        if (reset) begin
            terminal_active <= 1'b0;
            ctrl <= 1'b0;
        end else if (key_strobe) begin
            if (key_code == 8'h14)
                ctrl <= key_pressed;
            if (ctrl & key_pressed & key_code == 8'h05)
                terminal_active <= ~terminal_active;
            if (ctrl & key_pressed & key_code == 8'h06)
                swapped <= ~swapped;
            if (ctrl & key_pressed & key_code == 8'h04)
                full_terminal <= ~full_terminal;
        end
    end

    // In full screen the keyboard goes to the terminal
    wire keys_terminal = terminal_active | full_terminal;

    /////////////////  BUS  /////////////////

    wire [15:0] bus_addr;
    wire [7:0] cpu_dout;
    wire [7:0] sysctl;
    wire cpu_sync;
    wire cpu_wait;
    wire cpu_inte;
    wire cpu_hlda;
    wire cpu_rd;
    wire cpu_wr_n;
    wire xrdy;
    wire cpu_reset;

    wire [7:0] panel_dout;
    wire panel_ce;
    wire panel_we;
    wire [7:0] terminal_dout;
    wire [7:0] disk_dout;
    wire disk_irq;
    reg [7:0] turnmon_q;
    reg [7:0] dbl_q;
    wire [7:0] rom_dout = bus_addr[9] ? dbl_q : turnmon_q;
    reg [7:0] ram_q;

    wire mem_rd = cpu_rd & ~sysctl[6];
    wire mem_we = (~cpu_wr_n & ~sysctl[4]) | panel_we;
    wire rom = &bus_addr[15:10];

    // Nobody answers at the other ports, nor to the interrupts: they read FFh, RST 7
    wire serial_port = {bus_addr[7:5], bus_addr[3:1]} == 6'd0;
    wire disk_port = bus_addr[7:2] == 6'd2 & ~&bus_addr[1:0];

    reg [7:0] cpu_din;
    always @(*)
        if (panel_ce)
            cpu_din = panel_dout;
        else if (~cpu_rd)
            cpu_din = 8'h00;
        else if (sysctl[0])
            cpu_din = 8'hff;
        else if (sysctl[6])
            cpu_din = serial_port ? terminal_dout : disk_port ? disk_dout : 8'hff;
        else
            cpu_din = ~rom ? ram_q : bus_addr[8] ? rom_dout : 8'hff;

    assign ram_addr = bus_addr;
    // Reads again after a deposit, the CPU is waiting with the read in course
    reg [4:0] deposited;
    always @(posedge clk)
        deposited <= panel_we ? 5'd31 : |deposited ? deposited - 5'd1 : 5'd0;

    assign ram_rd = mem_rd & ~rom & ~panel_we & ~|deposited;
    assign ram_we = mem_we & ~rom;
    assign ram_din = panel_we ? panel_dout : cpu_dout;

    reg [7:0] turnmon[256];
    reg [7:0] dbl[256];
    initial $readmemh("Altair8800_Mister/rtl/roms/altair/turnmon.bin.mem", turnmon);
    initial $readmemh("rom/boot/dbl.mem", dbl);

    always @(posedge clk) begin
        turnmon_q <= turnmon[bus_addr[7:0]];
        dbl_q <= dbl[bus_addr[7:0]];
        ram_q <= ram_dout;
    end

    cpu cpu_board(
        .clk(clk),
        .f1(f1),
        .f2(f2),
        .reset(reset | cpu_reset),

        .bus_cpu_xrdy(xrdy),
        .bus_cpu_intr(disk_irq),
        .bus_cpu_hold(1'b0),

        .bus_cpu_sync(cpu_sync),
        .bus_cpu_wait(cpu_wait),
        .bus_cpu_inte(cpu_inte),
        .bus_cpu_hlda(cpu_hlda),
        .bus_cpu_rd(cpu_rd),
        .bus_cpu_wr_n(cpu_wr_n),

        .bus_cpu_sysctl(sysctl),
        .bus_addr(bus_addr),
        .bus_data_out(cpu_dout),
        .bus_data_in(cpu_din)
    );

    /////////////////  DISKS  /////////////////

    wire [3:0] disk_mounted;
    wire [3:0] disk_loaded;
    wire [27:0] disk_tracks;
    wire signed [15:0] disk_audio;

    dcdd dcdd(
        .clk(clk),
        .por(por),
        .reset(reset),

        .addr(bus_addr[1:0]),
        .din(cpu_dout),
        .rd(disk_port & sysctl[6] & cpu_rd),
        .wr(disk_port & sysctl[4] & ~cpu_wr_n),
        .dout(disk_dout),
        .inte(cpu_inte),
        .irq(disk_irq),

        .write_protect(write_protect),
        .img_mounted(img_mounted),
        .img_size(img_size),

        .sd_lba(sd_lba),
        .sd_rd(sd_rd),
        .sd_wr(sd_wr),
        .sd_ack(sd_ack),
        .sd_buff_addr(sd_buff_addr),
        .sd_buff_dout(sd_buff_dout),
        .sd_buff_din(sd_buff_din),
        .sd_buff_wr(sd_buff_wr),

        .mounted(disk_mounted),
        .loaded(disk_loaded),
        .tracks(disk_tracks)
    );

    drive_sound drive_sound(
        .clk(clk),
        .reset(reset),
        .enable(sound_enable),
        .motor(sound_motor),

        .ready(disk_mounted),
        .loaded(disk_loaded),
        .track(disk_tracks),

        .audio(disk_audio)
    );

    /////////////////  VIDEO  /////////////////

    wire [10:0] col;
    wire [9:0] row;

    vga vga(
        .clk(clk),
        .reset(reset),

        .col(col),
        .row(row),
        .hsync(hsync),
        .vsync(vsync),
        .hblank(hblank),
        .vblank(vblank)
    );

    wire [11:0] panel_rgb;
    wire [15:0] panel_audio;

    panel panel(
        .clk(clk),
        .reset(reset),
        .ready_in(1'b1),

        .col(col),
        .row(row),
        .first_row(swapped ? PANEL_HEIGHT : 10'd0),
        .rgb(panel_rgb),

        .bus_addr(bus_addr),
        .bus_cpu_data_in(cpu_din),
        .bus_data_out(panel_dout),
        .bus_cpu_sysctl(sysctl),
        .bus_cpu_sync(cpu_sync),
        .bus_cpu_wait(cpu_wait),
        .bus_cpu_inte(cpu_inte),
        .bus_cpu_hlda(cpu_hlda),
        .bus_cpu_rd(cpu_rd),

        .bus_xrdy(xrdy),
        .panel_ce(panel_ce),
        .panel_we(panel_we),
        .cpu_reset(cpu_reset),

        .key_pressed(key_pressed),
        .key_code(key_code),
        .key_strobe(key_strobe & ~key_extended & ~keys_terminal),

        .audio(panel_audio)
    );

    wire terminal_dot;
    wire [15:0] terminal_audio;

    terminal terminal(
        .clk(clk),
        .reset(reset),

        .xpos(col),
        .ypos(full_terminal ? {1'b0, row[9:1]} : swapped ? row : row - PANEL_HEIGHT),
        .advance(~full_terminal | row[0]),
        .hblank(hblank),
        .vblank(vblank),

        .key_pressed(key_pressed),
        .key_code(key_code),
        .key_strobe(key_strobe & keys_terminal),
        .key_extended(key_extended),

        .bus_addr(bus_addr),
        .bus_cpu_rd(cpu_rd),
        .bus_cpu_wr_n(cpu_wr_n),
        .bus_cpu_sysctl(sysctl),
        .bus_data_in(cpu_dout),
        .bus_data_out(terminal_dout),
        .flashing_cursor(flashing_cursor),

        .vout(terminal_dot),
        .audio_out(terminal_audio),

        .serial_echo(),
        .serial_echo_strobe()
    );

    // grey while the keyboard is for the panel
    reg [11:0] dot_color;
    always @(*)
        if (~keys_terminal)
            dot_color = 12'h777;
        else
            case (terminal_color)
                2'd0: dot_color = 12'heee;
                2'd1: dot_color = 12'h0e0;
                2'd2: dot_color = 12'hfb0;
                2'd3: dot_color = 12'h7ee;
            endcase

    assign rgb = ~full_terminal & ((row < PANEL_HEIGHT) ^ swapped) ? panel_rgb : terminal_dot ? dot_color : 12'h111;

    // Limited, all of them together can go over 16 bits
    wire signed [15:0] click = panel_audio;
    wire signed [15:0] beep = terminal_audio;
    reg signed [17:0] mix;

    always @(posedge clk) begin
        mix <= click + beep + (disk_audio >>> 1);
        audio <= mix > 18'sd32767 ? 16'sd32767 : mix < -18'sd32768 ? -16'sd32768 : mix[15:0];
    end

endmodule
