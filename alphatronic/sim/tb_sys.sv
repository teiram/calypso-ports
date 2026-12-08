// Whole-system test: alphatronic_sys + video_timing + video_gen with an SDRAM model.
// Built by sys.sh (Verilator, with the CPU converted to Verilog by GHDL).
// alphatronic_sys + video_gen with an SDRAM model, driven from sim_main.cpp
module tb_sys(
    input clk_sys,
    input clk_vid,
    input reset,
    input [1:0] rom_set,
    input rom_wr,
    input crom_wr,
    input kbd_rom_wr,
    input key_strobe,
    input key_pressed,
    input key_extended,
    input [7:0] key_code,
    input [1:0] img_mounted,
    input [31:0] img_size,
    output [31:0] sd_lba,
    output [1:0] sd_rd,
    output [1:0] sd_wr,
    input sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_buff_dout,
    output [7:0] sd_buff_din,
    input sd_buff_wr,
    input [14:0] dl_addr,
    input [7:0] dl_data,
    output pix,
    output hblank,
    output vblank,
    output ce_out,
    output beep,
    output [15:0] pc,
    output m1,
    output [4:0] r6
);
    assign pc = sys.A;
    assign m1 = ~sys.m1_n & ~sys.mreq_n & ~sys.rd_n;
    assign r6 = sys.crt_last_row;
    wire ram_req_t;
    reg ram_ack_t = 0;
    wire ram_we;
    wire [16:0] ram_addr;
    wire [7:0] ram_din;
    reg [7:0] ram_dout;
    reg [7:0] ram[0:131071];
    reg [3:0] lat = 0;

    always @(posedge clk_sys) begin
        if (ram_req_t != ram_ack_t) begin
            lat <= lat + 1;
            if (lat == 4'd9) begin
                if (ram_we) ram[ram_addr] <= ram_din;
                else ram_dout <= ram[ram_addr];
                ram_ack_t <= ram_req_t;
                lat <= 0;
            end
        end
    end

    wire vram_we;
    wire [11:0] vram_addr;
    wire [7:0] vram_din;
    wire [7:0] vram_dout;
    wire [4:0] crt_last_row;
    wire [6:0] crt_cur_col;
    wire [4:0] crt_cur_row;
    wire hsync;
    wire vsync;

    alphatronic_sys sys(
        .clk(clk_sys), .reset(reset),
        .rom_wr(rom_wr), .rom_addr(dl_addr), .rom_din(dl_data), .rom_set(rom_set),
        .kbd_rom_wr(kbd_rom_wr), .kbd_rom_addr(dl_addr[9:0]), .kbd_rom_din(dl_data),
        .key_strobe(key_strobe), .key_pressed(key_pressed), .key_extended(key_extended), .key_code(key_code),
        .img_mounted(img_mounted), .img_size({32'd0, img_size}),
        .sd_lba(sd_lba), .sd_rd(sd_rd), .sd_wr(sd_wr), .sd_ack(sd_ack), .sd_buff_addr(sd_buff_addr),
        .sd_buff_dout(sd_buff_dout), .sd_buff_din(sd_buff_din), .sd_buff_wr(sd_buff_wr), .motor(),
        .ram_req_t(ram_req_t), .ram_ack_t(ram_ack_t), .ram_we(ram_we), .ram_addr(ram_addr), .ram_din(ram_din), .ram_dout(ram_dout),
        .vram_we(vram_we), .vram_addr(vram_addr), .vram_din(vram_din), .vram_dout(vram_dout),
        .crt_last_row(crt_last_row), .crt_cur_col(crt_cur_col), .crt_cur_row(crt_cur_row),
        .hsync(hsync), .vsync(vsync), .beep(beep));

    reg ce_pix = 0;
    always @(posedge clk_vid) ce_pix <= ~ce_pix;
    assign ce_out = ce_pix;
    wire [9:0] hc;
    wire [8:0] vc;

    video_timing vt(.clk(clk_vid), .ce_pix(ce_pix), .hc(hc), .vc(vc), .hblank(hblank), .vblank(vblank), .hsync(hsync), .vsync(vsync));

    video_gen vg(
        .clk_sys(clk_sys),
        .vram_we(vram_we), .vram_addr(vram_addr), .vram_din(vram_din), .vram_dout(vram_dout),
        .crom_wr(crom_wr), .crom_addr(dl_addr[12:0]), .crom_din(dl_data), .rom_set(rom_set),
        .crt_last_row(crt_last_row), .crt_cur_col(crt_cur_col), .crt_cur_row(crt_cur_row),
        .clk_vid(clk_vid), .ce_pix(ce_pix), .hc(hc), .vc(vc), .pix(pix));
`ifdef FDCTRACE
    // FDC access trace: register writes, and status / track / sector reads when they change
    reg fdc_acc_d = 0;
    reg [7:0] last_rd[0:7];
    wire fdc_acc = sys.fdc_cs;
    always @(posedge clk_sys) begin
        fdc_acc_d <= fdc_acc;
        if (fdc_acc & ~fdc_acc_d) begin
            if (sys.io_wr)
                $display("%0d pc=%04x OUT %02x,%02x", $time, pc, sys.A[7:0], sys.DO);
            else if (sys.A[2:0] != 3 && last_rd[sys.A[2:0]] != sys.fdc_dout) begin
                last_rd[sys.A[2:0]] <= sys.fdc_dout;
                $display("%0d pc=%04x IN  %02x = %02x", $time, pc, sys.A[7:0], sys.fdc_dout);
            end
        end
    end
`endif
endmodule
