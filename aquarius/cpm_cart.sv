//
// cpm_cart.sv
//
// CP/M cartridge for the Aquarius: 60 KB of RAM, boot ROM and the RAM of the
// 80 column screen. The PLA of the computer already has the CP/M mode, port FD.
//
//  address      BASIC mode               CP/M mode
//  0000 - 1FFF  BASIC                    RAM
//  2000 - 2FFF  RAM                      RAM
//  3000 - 3FFF  RAM of the computer      RAM
//  4000 - 7FFF  RAM                      RAM
//  8000 - 9FFF  RAM or video RAM, port 0
//  A000 - BFFF  RAM                      RAM
//  C000 - FFFF  RAM, boot ROM at E000    BASIC, RAM and RAM of the computer
//

module cpm_cart(
    input clk,
    input cen,
    input reset,
    input enable,

    // CPU
    input [15:0] cpu_addr,
    input [7:0] cpu_dout,
    input mem_rd,
    input mem_wr,
    input io_wr,

    // Memory
    output [15:0] addr,         // address after the CP/M mode of the PLA
    output bank,                // video RAM bank at 8000 - 9FFF
    output rom_sel,
    output reg [7:0] rom_data,
    output reg cpm_mode,
    output beep,

    // 80 column screen
    input [11:0] vram_addr,
    output reg [7:0] vram_data
);

reg video_bank;
reg io_wr_last;

always @(posedge clk) begin
    if (reset) begin
        cpm_mode <= 0;
        video_bank <= 0;
        io_wr_last <= 0;
    end else if (cen) begin
        io_wr_last <= io_wr;
        if (io_wr & ~io_wr_last) begin
            if (cpu_addr[7:0] == 8'hFD) cpm_mode <= cpu_dout[0];
            if (cpu_addr[7:0] == 8'h00) video_bank <= |cpu_dout;
        end
    end
end

// 0000 - 3FFF and C000 - FFFF change places
assign addr = {cpu_addr[15:14] ^ {2{cpm_mode & (cpu_addr[15] == cpu_addr[14])}}, cpu_addr[13:0]};
assign bank = enable & video_bank & (addr[15:13] == 3'b100);

// Boot ROM, 2 KB, only for reading in BASIC mode
reg [7:0] rom[0:2047];
initial $readmemh("cpm/boot.hex", rom);

assign rom_sel = enable & ~cpm_mode & mem_rd & (addr[15:13] == 3'b111);
always @(posedge clk) rom_data <= rom[addr[10:0]];

// Copy of 8000 - 8FFF of the video bank for the screen, the CPU reads the SDRAM
reg [7:0] vram[0:4095];

always @(posedge clk) begin
    if (cen & bank & mem_wr & ~addr[12]) vram[addr[11:0]] <= cpu_dout;
    vram_data <= vram[vram_addr];
end

// Beep, a write to port 6: 1 kHz, 0.2 s
reg [14:0] tone_cnt;
reg [8:0] tone_left = 0;            // half periods

assign beep = tone_left[0];

always @(posedge clk) begin
    if (reset) begin
        tone_left <= 0;
    end else if (enable & io_wr & cpu_addr[7:0] == 8'h06) begin
        tone_left <= 9'd400;
        tone_cnt <= 0;
    end else if (|tone_left) begin
        tone_cnt <= tone_cnt + 1'd1;
        if (tone_cnt == 28635) begin
            tone_cnt <= 0;
            tone_left <= tone_left - 1'd1;
        end
    end
end

endmodule
