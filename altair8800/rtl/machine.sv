// Altair 8800: CPU board, 63 KB of RAM, the ROM of the Turnkey monitor at FD00h, serial card
// with its terminal, and the front panel. 800 x 600 picture, clock of 36 MHz.

module machine(
    input clk,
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

    output hsync,
    output vsync,
    output hblank,
    output vblank,
    output [11:0] rgb,

    output [15:0] audio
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

    // Control-F1 gives it to the panel or the terminal, Control-F2 swaps their places
    reg terminal_active;
    reg swapped;
    reg ctrl;

    always @(posedge clk)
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
        end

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
    reg [7:0] rom_dout;
    reg [7:0] ram_q;

    wire mem_rd = cpu_rd & ~sysctl[6];
    wire mem_we = (~cpu_wr_n & ~sysctl[4]) | panel_we;
    wire rom = &bus_addr[15:10];

    wire [7:0] mem_dout = ~mem_rd ? 8'h00 : rom ? (bus_addr[9:8] == 2'b01 ? rom_dout : 8'hff) : ram_q;
    wire [7:0] cpu_din = panel_ce ? panel_dout : terminal_dout | mem_dout;

    assign ram_addr = bus_addr;
    // Reads again after a deposit, the CPU is waiting with the read in course
    reg [4:0] deposited;
    always @(posedge clk)
        deposited <= panel_we ? 5'd31 : |deposited ? deposited - 5'd1 : 5'd0;

    assign ram_rd = mem_rd & ~rom & ~panel_we & ~|deposited;
    assign ram_we = mem_we & ~rom;
    assign ram_din = panel_we ? panel_dout : cpu_dout;

    reg [7:0] turnmon[256];
    initial $readmemh("Altair8800_Mister/rtl/roms/altair/turnmon.bin.mem", turnmon);

    always @(posedge clk) begin
        rom_dout <= turnmon[bus_addr[7:0]];
        ram_q <= ram_dout;
    end

    cpu cpu_board(
        .clk(clk),
        .f1(f1),
        .f2(f2),
        .reset(reset | cpu_reset),

        .bus_cpu_xrdy(xrdy),
        .bus_cpu_intr(1'b0),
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
        .key_strobe(key_strobe & ~key_extended & ~terminal_active),

        .audio(panel_audio)
    );

    wire terminal_dot;
    wire [15:0] terminal_audio;

    terminal terminal(
        .clk(clk),
        .reset(reset),

        .xpos(col),
        .ypos(swapped ? row : row - PANEL_HEIGHT),
        .hblank(hblank),
        .vblank(vblank),

        .key_pressed(key_pressed),
        .key_code(key_code),
        .key_strobe(key_strobe & terminal_active),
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
        if (~terminal_active)
            dot_color = 12'h777;
        else
            case (terminal_color)
                2'd0: dot_color = 12'heee;
                2'd1: dot_color = 12'h0e0;
                2'd2: dot_color = 12'hfb0;
                2'd3: dot_color = 12'h7ee;
            endcase

    assign rgb = (row < PANEL_HEIGHT) ^ swapped ? panel_rgb : terminal_dot ? dot_color : 12'h111;
    assign audio = panel_audio + terminal_audio;

endmodule
