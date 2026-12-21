//
// cpm_video.sv
//
// 80x25 text screen of the CP/M cartridge, 640x200. It uses the counters of the
// video of the computer, with two pixels in each of its pixels.
//
// Each line has 128 bytes: 80 characters from the start and the attributes from
// the end backwards, 4 bits per character, the even one in the high bits:
// bit 3 reverse, bit 2 underline, bit 1 underline that blinks and bit 0 reverse that
// blinks, for the cursor.
//

module cpm_video(
    input clk,
    input ce_pix,               // pixels of the 40 column screen, 1 of 8 clocks
    input [8:0] hc,
    input [8:0] vc,

    output [11:0] vram_addr,
    input [7:0] vram_data,

    output reg pixel
);

reg [7:0] font[0:2047];
initial $readmemh("cpm/font.hex", font);

wire [6:0] col = hc[8:2];
reg [2:0] cnt;                  // clocks in this pixel
reg [7:0] font_data;
reg [7:0] char_bits;
reg [3:0] attr;
reg [7:0] shift;
reg [4:0] frames = 0;
reg vc_last;

wire on = ~frames[4];           // 16 frames on, 16 off
wire underline = (attr[2] | (attr[1] & on)) & (&vc[2:0]);
wire reverse = attr[3] ^ (attr[0] & on);

assign vram_addr = {vc[7:3], cnt[2] ? 7'd127 - {1'b0, col[6:1]} : col};

always @(posedge clk) begin
    cnt <= ce_pix ? 3'd0 : cnt + 1'd1;
    font_data <= font[{vram_data, vc[2:0]}];

    vc_last <= vc[8];
    if (vc_last & ~vc[8]) frames <= frames + 1'd1;

    // The character is read in the first of its four pixels
    if (hc[1:0] == 0) begin
        if (cnt == 3) char_bits <= font_data;
        if (cnt == 6) attr <= col[0] ? vram_data[3:0] : vram_data[7:4];
    end

    if (ce_pix && hc[1:0] == 0)
        {pixel, shift} <= {(char_bits | {8{underline}}) ^ {8{reverse}}, 1'b0};
    else if (ce_pix || cnt == 3)
        {pixel, shift} <= {shift, 1'b0};
end

endmodule
