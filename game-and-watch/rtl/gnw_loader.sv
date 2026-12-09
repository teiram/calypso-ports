// Splits a game file (GnW_MiSTer tools/generator.html format) as it is downloaded:
//   mcu id (1), conf size N (1), conf (N), image size - 1 (4, big endian),
//   image (720x480 x {mask, colour if on, colour if off}), palette (256 x RGB), SM510 ROM (4096).
// The image goes to the SDRAM from word 0, two bytes per word (first byte in the low half).

module gnw_loader (
    input clk,

    input ioctl_download,
    input ioctl_wr,
    input [24:0] ioctl_addr,
    input [7:0] ioctl_dout,

    output reg [7:0] mcu_id,

    output reg conf_wr,
    output reg [6:0] conf_addr,
    output reg [7:0] conf_data,

    output reg sdram_wr,
    output reg [21:0] sdram_addr,
    output reg [15:0] sdram_data,

    output reg pal_wr,
    output reg [7:0] pal_addr,
    output reg [23:0] pal_data,

    output reg rom_wr,
    output reg [11:0] rom_addr,
    output reg [7:0] rom_data
);

    reg wr;
    reg [24:0] addr;
    reg [7:0] data;

    reg [7:0] conf_size;
    reg [31:0] img_size;
    reg [24:0] img_base;
    reg [24:0] pal_base;
    reg [24:0] rom_base;
    reg [24:0] rom_end;

    wire [24:0] img_off = addr - img_base;
    wire [24:0] rom_off = addr - rom_base;

    reg [7:0] low_byte;
    reg [1:0] pal_cnt;
    reg [7:0] pal_idx;
    reg [15:0] pal_rg;

    always @(posedge clk) begin
        wr <= ioctl_wr & ioctl_download;
        addr <= ioctl_addr;
        data <= ioctl_dout;

        conf_wr <= 1'b0;
        sdram_wr <= 1'b0;
        pal_wr <= 1'b0;
        rom_wr <= 1'b0;

        // boundaries, settled long before the bytes they separate arrive
        img_base <= 25'd6 + conf_size;
        pal_base <= img_base + img_size[24:0] + 25'd1;
        rom_base <= pal_base + 25'd768;
        rom_end <= rom_base + 25'd4096;

        if (wr) begin
            if (addr == 25'd0) begin
                mcu_id <= data;
            end else if (addr == 25'd1) begin
                conf_size <= data;
            end else if (addr < img_base - 25'd4) begin
                conf_wr <= 1'b1;
                conf_addr <= addr[6:0] - 7'd2;
                conf_data <= data;
            end else if (addr < img_base) begin
                img_size <= {img_size[23:0], data};
            end else if (addr < pal_base) begin
                if (img_off[0]) begin
                    sdram_wr <= 1'b1;
                    sdram_addr <= img_off[22:1];
                    sdram_data <= {data, low_byte};
                end else begin
                    low_byte <= data;
                end
                pal_cnt <= 2'd0;
                pal_idx <= 8'd0;
            end else if (addr < rom_base) begin
                pal_rg <= {pal_rg[7:0], data};
                pal_cnt <= pal_cnt + 2'd1;
                if (pal_cnt == 2'd2) begin
                    pal_cnt <= 2'd0;
                    pal_wr <= 1'b1;
                    pal_addr <= pal_idx;
                    pal_idx <= pal_idx + 8'd1;
                    pal_data <= {pal_rg, data};
                end
            end else if (addr < rom_end) begin
                rom_wr <= 1'b1;
                rom_addr <= rom_off[11:0];
                rom_data <= data;
            end
        end
    end

endmodule
