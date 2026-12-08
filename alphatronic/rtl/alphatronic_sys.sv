// alphatronic P2 / P2U CPU board: 8085A at 3 MHz, MOS ROM, work RAM, user RAM in SDRAM,
// the CPU side of the screen RAM and the CRT 5027 registers, beeper and memory paging.
// Page 0: 0000-17FF ROM, 1800-1BFF work RAM, 3000-3BFF screen RAM, 3FF0-3FFF CRT 5027,
// 4000-FFFF user RAM. Page 1 (port 78h bit 6): 0000-3FFF is RAM too.
// Ports: 10h/11h keyboard (8278), 12h bit 0 beeper, 50h-54h floppy, 78h paging.

module alphatronic_sys #(
    parameter CLK_HZ = 48_000_000
) (
    input clk,
    input reset,

    // MOS ROM download: 6 KB per ROM set (P2 German, P2 Spanish, P2U German)
    input rom_wr,
    input [14:0] rom_addr,
    input [7:0] rom_din,
    input [1:0] rom_set,

    // keyboard 8041 ROM download (1 KB)
    input kbd_rom_wr,
    input [9:0] kbd_rom_addr,
    input [7:0] kbd_rom_din,

    // PS/2 keys from user_io
    input key_strobe,
    input key_pressed,
    input key_extended,
    input [7:0] key_code,

    // floppy images (user_io SD slots 0 / 1)
    input [1:0] img_mounted,
    input [63:0] img_size,
    output [31:0] sd_lba,
    output [1:0] sd_rd,
    output [1:0] sd_wr,
    input sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_buff_dout,
    output [7:0] sd_buff_din,
    input sd_buff_wr,
    output [1:0] motor,

    // user RAM, toggle handshake (sdram_adapter)
    output reg ram_req_t,
    input ram_ack_t,
    output reg ram_we,
    output reg [16:0] ram_addr,
    output reg [7:0] ram_din,
    input [7:0] ram_dout,

    // screen RAM, 3000-3BFF
    output vram_we,
    output [11:0] vram_addr,
    output [7:0] vram_din,
    input [7:0] vram_dout,

    // CRT 5027 registers the display uses
    output reg [4:0] crt_last_row,
    output reg [6:0] crt_cur_col,
    output reg [4:0] crt_cur_row,

    // from the video clock domain
    input hsync,
    input vsync,

    output beep
);

    ///////////////////   CPU   ///////////////////

    reg [3:0] cen_cnt;
    wire cen = (cen_cnt == 4'd15);

    always @(posedge clk) begin
        cen_cnt <= cen_cnt + 4'd1;
    end

    // HSYN -> RST5.5, inverted VSYN -> RST6.5: each screen access waits for one of them
    reg [1:0] hsync_s;
    reg [1:0] vsync_s;

    always @(posedge clk) begin
        hsync_s <= {hsync_s[0], hsync};
        vsync_s <= {vsync_s[0], vsync};
    end

    wire [15:0] A;
    wire [7:0] DO;
    reg [7:0] DI;
    wire m1_n;
    wire mreq_n;
    wire iorq_n;
    wire rd_n;
    wire wr_n;
    wire ready;

    T8085se cpu(
        .RESET_n(~reset),
        .CLK(clk),
        .CLKEN(cen),
        .READY(ready),
        .INTR(1'b0),
        .INTA_n(),
        .RST55(hsync_s[1]),
        .RST65(~vsync_s[1]),
        .RST75(1'b0),
        .TRAP(1'b0),
        .SID(1'b0),
        .SOD(),
        .M1_n(m1_n),
        .MREQ_n(mreq_n),
        .IORQ_n(iorq_n),
        .RD_n(rd_n),
        .WR_n(wr_n),
        .HALT_n(),
        .INTE(),
        .A(A),
        .DI(DI),
        .DO(DO)
    );

    wire mem_rd = ~mreq_n & ~rd_n;
    wire mem_wr = ~mreq_n & ~wr_n;
    // the interrupt acknowledge is an M1 cycle with IORQ_n low: not an I/O access
    wire io_rd = ~iorq_n & ~rd_n & m1_n;
    wire io_wr = ~iorq_n & ~wr_n & m1_n;

    ///////////////////   DECODE   ///////////////////

    // port 78h bit 6: 0000-3FFF is the system (page 0) or 16 KB of RAM (page 1, P2U)
    reg page1;

    wire sys_area = ~page1 & (A[15:14] == 2'b00);
    wire is_rom = sys_area & (A[13:11] < 3'd3);
    wire is_wram = sys_area & (A[13:10] == 4'b0110);
    wire is_vram = sys_area & (A[13:12] == 2'b11) & (A[11:10] != 2'b11);
    wire is_crt = sys_area & (A[13:4] == 10'h3FF);
    wire is_ram = ~sys_area;

    ///////////////////   ROM / WORK RAM   ///////////////////

    reg [7:0] rom[0:18431];
    reg [7:0] rom_q;

    // set * 6144 + A
    wire [14:0] rom_rd_addr = {rom_set, 13'd0} - {2'b00, rom_set, 11'd0} + {2'b00, A[12:0]};

    always @(posedge clk) begin
        if (rom_wr && rom_addr < 15'd18432) rom[rom_addr] <= rom_din;
        rom_q <= rom[rom_rd_addr];
    end

    reg [7:0] wram[0:1023];
    reg [7:0] wram_q;

    always @(posedge clk) begin
        if (mem_wr && is_wram) wram[A[9:0]] <= DO;
        wram_q <= wram[A[9:0]];
    end

    assign vram_we = mem_wr & is_vram;
    assign vram_addr = A[11:0];
    assign vram_din = DO;

    ///////////////////   CRT 5027   ///////////////////

    // only R6 (last displayed row: the hardware scroll) and the cursor matter for the display
    always @(posedge clk) begin
        if (reset) begin
            crt_last_row <= 5'd23;
            crt_cur_col <= 7'd0;
            crt_cur_row <= 5'd0;
        end else if (mem_wr && is_crt) begin
            case (A[3:0])
                4'h6: crt_last_row <= DO[4:0];
                4'hC: crt_cur_col <= DO[6:0];
                4'hD: crt_cur_row <= DO[4:0];
                default: ;
            endcase
        end
    end

    ///////////////////   USER RAM   ///////////////////

    wire ram_cyc = (mem_rd | mem_wr) & is_ram;

    reg req_pend;
    reg ram_issued;

    wire req_done = (ram_ack_t == ram_req_t);
    wire ram_done = ram_cyc & ram_issued & ~req_pend;

    // one SDRAM access per CPU bus cycle, READY low until it completes
    always @(posedge clk) begin
        if (reset) begin
            req_pend <= 1'b0;
            ram_issued <= 1'b0;
        end else begin
            if (req_pend) begin
                if (req_done) req_pend <= 1'b0;
            end else if (ram_cyc && !ram_issued) begin
                ram_req_t <= ~ram_req_t;
                ram_we <= mem_wr;
                // page 1 RAM at 0000-3FFF lives above the 64 KB
                ram_addr <= (A[15:14] == 2'b00) ? {3'b100, A[13:0]} : {1'b0, A};
                ram_din <= DO;
                req_pend <= 1'b1;
                ram_issued <= 1'b1;
            end
            if (!ram_cyc) ram_issued <= 1'b0;
        end
    end

    wire fdc_wait_n;

    assign ready = ~(ram_cyc & ~ram_done) & fdc_wait_n;

    ///////////////////   I/O   ///////////////////

    reg beep_on;

    always @(posedge clk) begin
        if (reset) begin
            page1 <= 1'b0;
            beep_on <= 1'b0;
        end else if (io_wr) begin
            case (A[7:0])
                8'h12: beep_on <= DO[0];
                8'h78: page1 <= DO[6];
                default: ;
            endcase
        end
    end

    ///////////////////   KEYBOARD   ///////////////////

    wire kbd_cs = (io_rd | io_wr) & (A[7:1] == 7'b0001000);
    wire [7:0] kbd_dout;

    keyboard #(
        .CLK_HZ(CLK_HZ))
    keyboard(
        .clk(clk),
        .reset(reset),

        .rom_wr(kbd_rom_wr),
        .rom_addr(kbd_rom_addr),
        .rom_din(kbd_rom_din),

        .cs(kbd_cs),
        .a0(A[0]),
        .rd(io_rd),
        .wr(io_wr),
        .din(DO),
        .dout(kbd_dout),

        .key_strobe(key_strobe),
        .key_pressed(key_pressed),
        .key_extended(key_extended),
        .key_code(key_code)
    );

    ///////////////////   FLOPPY   ///////////////////

    wire fdc_cs = (io_rd | io_wr) & (A[7:3] == 5'b01010);
    wire [7:0] fdc_dout;

    floppy #(
        .CLK_HZ(CLK_HZ))
    floppy(
        .clk(clk),
        .reset(reset),
        .ce(cen),

        .sel(fdc_cs),
        .addr(A[2:0]),
        .rd(io_rd),
        .wr(io_wr),
        .din(DO),
        .dout(fdc_dout),
        .wait_n(fdc_wait_n),

        .img_mounted(img_mounted),
        .img_size(img_size),
        .wp(1'b0),

        .sd_lba(sd_lba),
        .sd_rd(sd_rd),
        .sd_wr(sd_wr),
        .sd_ack(sd_ack),
        .sd_buff_addr(sd_buff_addr),
        .sd_buff_dout(sd_buff_dout),
        .sd_buff_din(sd_buff_din),
        .sd_buff_wr(sd_buff_wr),

        .motor(motor)
    );

    wire [7:0] io_q = kbd_cs ? kbd_dout : fdc_cs ? fdc_dout : 8'h00;

    always @(*) begin
        if (io_rd)
            DI = io_q;
        else if (is_rom)
            DI = rom_q;
        else if (is_wram)
            DI = wram_q;
        else if (is_vram)
            DI = vram_dout;
        else if (is_crt)
            DI = (A[3:0] == 4'h8) ? {3'd0, crt_cur_row} : (A[3:0] == 4'h9) ? {1'b0, crt_cur_col} : 8'hFF;
        else if (is_ram)
            DI = ram_dout;
        else
            DI = 8'hFF;
    end

    ///////////////////   BEEPER   ///////////////////

    // 1060 Hz while port 12h bit 0 is set (MAME)
    localparam TONE_HALF = CLK_HZ / 2120;

    reg [15:0] tone_cnt;
    reg tone;

    always @(posedge clk) begin
        if (tone_cnt == TONE_HALF - 1) begin
            tone_cnt <= 16'd0;
            tone <= ~tone;
        end else begin
            tone_cnt <= tone_cnt + 16'd1;
        end
    end

    assign beep = beep_on & tone;

endmodule
