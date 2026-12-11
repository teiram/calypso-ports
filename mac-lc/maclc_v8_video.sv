// Mac LC V8 Video Controller - FIXED
// Supports 1, 2, 4, 8, and 16 bpp modes correctly
//
// CLOCKING: `clk_sys` (historic name) is the SCANOUT clock. On the FPGA it is
// the dedicated per-monitor pixel clock from pll_video (25.175 / 15.664 /
// 58.742 MHz, muxed by monitor_id in MacLC.sv) with pix_ce tied 1. In
// the Verilator sim it stays the true 32.5 MHz clk_sys with pix_ce = /2
// toggle (the historic 16.25 MHz behavior — keeps sim frame counts
// unchanged). NB: no comment line here may START with the word "Verilator"
// after the slashes — that parses as a Verilator metacomment and errors.
// Config inputs (video_mode/monitor_id/test_*) originate in the real clk_sys
// domain and are 2FF-synced below; the *_meta stages are false-pathed in
// MacLC.sdc.

module maclc_v8_video(
    input clk_sys,
    input clk8_en_p,
    input pix_ce,     // pixel advance enable: FPGA 1'b1, sim /2 toggle
    input reset,

    input [2:0] video_mode,
    input [3:0] monitor_id,

    // Test/diagnostic controls
    input        test_bypass_vram,  // 1 = ignore VRAM, generate synthetic pattern
    input [1:0]  test_pattern_sel,  // 0=hbar, 1=vbar, 2=checker, 3=h^v xor

    output reg hsync,
    output reg vsync,
    output reg hblank,
    output reg vblank,

    output reg [7:0] vga_r,
    output reg [7:0] vga_g,
    output reg [7:0] vga_b,
    output reg de,
    output reg ce_pix,

    output [7:0] palette_addr,
    input [23:0] palette_data,

    // Active words per scanline (= h_active*bpp/16). Exported so addrController
    // can pack CPU VRAM writes into the on-chip framebuffer (stride-gap removed).
    output [10:0] words_per_line,

    // Scanline request to the external frame buffer: line_t toggles once per
    // line, with the buffer half, packed base and words already stable.
    output reg        line_t,
    output reg        line_buf,
    output reg [17:0] line_base,
    output reg  [9:0] line_words,

    // Line buffer read ({half, word}): registered, so the address is the one
    // of the next clock
    output      [9:0] linebuf_addr,
    input      [15:0] linebuf_q
);

reg [10:0] h_total, h_active, h_sync_start, h_sync_end;
reg [9:0] v_total, v_active, v_sync_start, v_sync_end;

// --- Config CDC: 2FF sync into the scanout clock domain --------------------
// video_mode/monitor_id/test_* are clk_sys-domain, quasi-static (OSD / guest
// mode set). Worst case on change = one mis-rendered frame. In sim (same
// clock) this only adds two cycles of latency.
reg [2:0] vmode_meta, vmode_v;
reg [3:0] monid_meta, monid_v;
reg       tbyp_meta,  tbyp_v;
reg [1:0] tsel_meta,  tsel_v;
always @(posedge clk_sys) begin
    vmode_meta <= video_mode;       vmode_v <= vmode_meta;
    monid_meta <= monitor_id;       monid_v <= monid_meta;
    tbyp_meta  <= test_bypass_vram; tbyp_v  <= tbyp_meta;
    tsel_meta  <= test_pattern_sel; tsel_v  <= tsel_meta;
end

// Bits per pixel and fetch mask configuration
reg [4:0] bits_per_pixel; // 1, 2, 4, 8, 16
reg [3:0] fetch_mask;     // When to fetch new word

always @(*) begin
    case (vmode_v)
        3'd0: begin bits_per_pixel = 1;  fetch_mask = 4'hF; end // 1bpp: Fetch every 16
        3'd1: begin bits_per_pixel = 2;  fetch_mask = 4'h7; end // 2bpp: Fetch every 8
        3'd2: begin bits_per_pixel = 4;  fetch_mask = 4'h3; end // 4bpp: Fetch every 4
        3'd3: begin bits_per_pixel = 8;  fetch_mask = 4'h1; end // 8bpp: Fetch every 2
        3'd4: begin bits_per_pixel = 16; fetch_mask = 4'h0; end // 16bpp: Fetch every 1
        default: begin bits_per_pixel = 1; fetch_mask = 4'hF; end
    endcase
end

always @(*) begin
    // Standard V8 monitor timings
    case (monid_v)
        4'h1: begin // 12" RGB (512x384)
             h_total = 11'd832; h_active = 11'd640; // Note: MAME maps active to 512, but V8 uses 640 timing
             h_sync_start = 11'd656; h_sync_end = 11'd752;
             v_total = 10'd918; v_active = 10'd870;
             v_sync_start = 10'd871; v_sync_end = 10'd877;
        end
        4'h2: begin // 12" RGB Alternate
            h_total = 11'd640; h_active = 11'd512;
            h_sync_start = 11'd528; h_sync_end = 11'd576;
            v_total = 10'd407; v_active = 10'd384;
            v_sync_start = 10'd385; v_sync_end = 10'd388;
        end
        default: begin // VGA 640x480 (Monitor ID 6)
            h_total = 11'd800; h_active = 11'd640;
            h_sync_start = 11'd656; h_sync_end = 11'd752;
            v_total = 10'd525; v_active = 10'd480;
            v_sync_start = 10'd490; v_sync_end = 10'd492;
        end
    endcase
end

reg [10:0] h_count;
reg [9:0] v_count;

// Pixel advance enable — now an INPUT (pix_ce). FPGA: this module runs on the
// dedicated pll_video pixel clock with pix_ce=1 (every edge = one pixel).
// Sim: clk_sys with an external /2 toggle = the historic 16.25 MHz cadence.
// HISTORY: a fractional (Bresenham) pix_en for a 25.175MHz VGA dot clock was
// tried and REVERTED — with CLK_VIDEO fixed at clk_sys, a non-uniform CE_PIXEL
// makes the clk_sys-cycles-per-line jitter, which the scaler renders as a
// shaky image. Hence the real PLL clock (pll_video.v), not a fractional enable.
wire pix_en = pix_ce;

always @(posedge clk_sys) begin
    ce_pix <= pix_en;
    if (reset) begin
        h_count <= 0;
        v_count <= 0;
    end else if (pix_en) begin
        if (h_count == h_total - 1) begin
            h_count <= 0;
            v_count <= (v_count == v_total - 1) ? 10'd0 : v_count + 10'd1;
        end else
            h_count <= h_count + 11'd1;
    end
end

// de_raw must be COMBINATIONAL (aligned with pixel_index, which is combinational
// from h_count via pix_word): the de_d1/de registers below then add exactly the
// same +1(palette)+1(output) clk_sys latency as the RGB data path, so DE opens
// with pixel 0's color in vga_rgb. When de_raw was registered on the pix_en grid
// it entered the chain one full pixel late — the output stage blanked (sim: col0
// BLACK) or the scaler sampled the primed index's color (FPGA: col0 WHITE in
// 1bpp, dark 0x0F in 4bpp) and the visible line shifted one pixel. The
// pix_en-registered hsync/hblank/vblank OUTPUTS below are already +2 clk_sys
// from the h_count grid = the same total delay as the fixed RGB path, so they
// stay as-is.
wire de_raw = (h_count < h_active) && (v_count < v_active);

// Sync/blank outputs: TWO ungated register stages = +2 clk from the h_count
// grid — the same total delay as the RGB path (de_raw -> de_d1 -> de), in BOTH
// clocking configurations. (The previous single pix_en-gated stage equalled
// +2 clk only when pix_en was a /2 enable; with pix_ce=1 it would lead the
// RGB path by one pixel.)
reg hsync_p1, vsync_p1, hblank_p1, vblank_p1;
always @(posedge clk_sys) begin
    hsync_p1  <= (h_count >= h_sync_start && h_count < h_sync_end);
    vsync_p1  <= (v_count >= v_sync_start && v_count < v_sync_end);
    hblank_p1 <= (h_count >= h_active);
    vblank_p1 <= (v_count >= v_active);
    hsync  <= hsync_p1;
    vsync  <= vsync_p1;
    hblank <= hblank_p1;
    vblank <= vblank_p1;
end

// COMBINATIONAL blanks (aligned to h_count/v_count), used by the fetch and display
// FSMs. The registered hblank/vblank OUTPUTS above lag h_count/v_count by one
// pix_en, so gating internal logic on them slipped the first-pixel / first-line
// work one step late — a white col 0 (display FSM) and a corrupted first scanline
// at the left edge (fetch side). Use these non-lagged versions internally.
wire hblank_c = (h_count >= h_active);
wire vblank_c = (v_count >= v_active);

`ifdef SIMULATION
reg [3:0] monitor_id_prev;
always @(posedge clk_sys) begin
    if (monitor_id != monitor_id_prev) begin
        `ifdef VERBOSE_TRACE
        $display("V8: monitor_id changed to %h @%0t", monitor_id, $time);
        `endif
        monitor_id_prev <= monitor_id;
    end
end
`endif

// --- Video Address Generation (packed on-chip framebuffer) ---
// vram_bram stores each scanline as words_per_line CONTIGUOUS words (the V8's
// 1024-byte stride gap is removed by the packing in addrController). Display
// line L therefore lives at packed word offset L*words_per_line, which we
// accumulate per scanline to avoid a per-pixel multiply.

// Words (16-bit) per displayed scanline = h_active*bpp/16.
// 640-wide: 1bpp=40, 2bpp=80, 4bpp=160, 8bpp=320. 512-wide 16bpp=512.
//
// The product MUST be computed at full width before the >>4. words_per_line is
// only 11 bits, and `(h_active * bits_per_pixel) >> 4` evaluates the multiply in
// that 11-bit context, so it wraps mod 2048 for any mode whose product reaches
// 2048 — corrupting exactly the high-bpp modes: 4bpp@640 (640*4=2560 -> 512 ->
// /16 = 32 not 160), 8bpp@640 (5120 -> 1024 -> 64 not 320), 4bpp@512 (2048 -> 0
// -> ALL WHITE), 16bpp@512 (8192 -> 0). 1/2bpp (<=1280) stayed under 2048, which
// is why they always rendered full-width. This single truncation was the
// long-hunted "bpp-dependent video cut" (NOT memory bandwidth/backend).
wire [15:0] wpl_product = h_active * bits_per_pixel;   // full width (max 640*16=10240)
assign words_per_line = wpl_product[14:4];             // /16; max 640 fits 11 bits

// Packed word base of the current (display) scanline.
reg [17:0] packed_row_start;
always @(posedge clk_sys) begin
    if (reset || (pix_en && h_count == h_total - 1 && v_count == v_total - 1))
        packed_row_start <= 18'd0;
    else if (pix_en && h_count == h_total - 1 && v_count < v_active)
        packed_row_start <= packed_row_start + {7'd0, words_per_line};
end

// ============================================================
// Scanline line-buffer (ping-pong), outside this module. While line L
// displays from one half, the next line is fetched into the other. The half
// is chosen by scanline PARITY (no explicit swap): even lines -> 0, odd
// lines -> 1. In vertical blanking line 0 is fetched.
// ============================================================
reg line_start;
reg line_start_d;
initial line_t = 1'b0;

always @(posedge clk_sys) begin
    line_start <= !reset && pix_en && h_count == h_total - 1;
    if (line_start) begin
        line_buf   <= vblank_c ? 1'b0 : ~v_count[0];
        line_base  <= vblank_c ? 18'd0 : packed_row_start + {7'd0, words_per_line};
        line_words <= words_per_line[9:0];
    end
    line_start_d <= line_start;
    if (line_start_d) line_t <= ~line_t;
end

// --- Display side: read the current line from buffer v_count[0] at
// the pixel rate. px_in_word counts down the pixels left in the word. ---
reg [15:0] pixel_shift;
reg [15:0] video_data;     // current word (for 16bpp direct color)
reg [8:0]  disp_idx;       // next word to load from the line buffer
reg [3:0]  px_in_word;     // pixels remaining in the loaded word

// linebuf_q is linebuf[{v_count[0], disp_idx}]: the address goes out one clock
// ahead with the values both registers are about to take
wire        line_end   = pix_en && h_count == h_total - 1;
wire        v_lsb_next = reset ? 1'b0 : !line_end ? v_count[0] :
                         v_count == v_total - 1 ? 1'b0 : ~v_count[0];
wire  [8:0] disp_idx_next = reset ? 9'd0 : !pix_en ? disp_idx :
                            (hblank_c || vblank_c) ? 9'd0 :
                            px_in_word == 0 ? disp_idx + 9'd1 : disp_idx;
assign linebuf_addr = {v_lsb_next, disp_idx_next};
wire [15:0] disp_word = linebuf_q;

wire [3:0] px_per_word =
    (bits_per_pixel == 5'd1)  ? 4'd15 :   // 16 px/word
    (bits_per_pixel == 5'd2)  ? 4'd7  :   //  8
    (bits_per_pixel == 5'd4)  ? 4'd3  :   //  4
    (bits_per_pixel == 5'd8)  ? 4'd1  :   //  2
                                4'd0;     // 16bpp: 1 px/word

// Display side gates on hblank_c/vblank_c (declared up top): the registered blanks
// lag one pix_en, which left col 0 showing the primed pixel_shift (=0 -> 0x7F white
// in 1bpp) and shifted each line right by one. At h_count==0 v_count has already
// advanced to this line, so the word-0 read linebuf[{v_count[0],0}] is correct.
//
// pixel_shift is a REGISTERED shift register, so even with the load at h_count==0
// its output lags the load by one pixel: col 0 still displayed the primed value
// (0x7F = WHITE in 1bpp on the ROM checkerboard; 0x0F in 4bpp, dark, which is why
// the System desktop masked it) and the whole line still rendered one pixel right.
// Fix: on a LOAD cycle present the freshly-read word COMBINATIONALLY (pix_word
// below) and load pixel_shift PRE-SHIFTED by one pixel, so the shift-register
// cycles line up with h_count from col 0 onward. px_per_word (= pixels-1) is
// unchanged: the first pixel comes from disp_word, the remaining px_per_word
// pixels from the pre-shifted register.
always @(posedge clk_sys) begin
    disp_idx <= disp_idx_next;
    if (reset) begin
        px_in_word  <= 0;
        pixel_shift <= 16'h0000;
        video_data  <= 16'h0000;
    end else if (pix_en) begin
        if (hblank_c || vblank_c) begin
            // Prime for the first pixel of the next line.
            px_in_word  <= 0;
            pixel_shift <= 16'h0000;
            video_data  <= 16'h0000;
        end else if (px_in_word == 0) begin
            // Load a fresh word (async read of word disp_idx), advance pointer.
            // The word's FIRST pixel is displayed THIS cycle via pix_word; store
            // the register pre-shifted so pixel 2 of the word is at the MSB next
            // cycle.
            case (bits_per_pixel)
                5'd1:  pixel_shift <= {disp_word[14:0], 1'b0};
                5'd2:  pixel_shift <= {disp_word[13:0], 2'b0};
                5'd4:  pixel_shift <= {disp_word[11:0], 4'b0};
                5'd8:  pixel_shift <= {disp_word[7:0],  8'b0};
                default: pixel_shift <= disp_word;
            endcase
            video_data  <= disp_word;
            px_in_word  <= px_per_word;
        end else begin
            px_in_word <= px_in_word - 1'b1;
            case (bits_per_pixel)
                5'd1:  pixel_shift <= {pixel_shift[14:0], 1'b0};
                5'd2:  pixel_shift <= {pixel_shift[13:0], 2'b0};
                5'd4:  pixel_shift <= {pixel_shift[11:0], 4'b0};
                5'd8:  pixel_shift <= {pixel_shift[7:0],  8'b0};
                5'd16: ;
            endcase
        end
    end
end

// First pixel of every word comes combinationally from the line buffer (the
// registered pixel_shift only becomes valid one pixel later — the residual
// left-edge line / one-pixel line shift).
wire        pix_load  = (px_in_word == 0) && !(hblank_c || vblank_c);
wire [15:0] pix_word  = pix_load ? disp_word : pixel_shift;

reg [7:0] pixel_index_real;
reg [7:0] pixel_index_test;
wire [7:0] pixel_index;

// --- Pixel Extraction ---
// We extract from the MSB (Big Endian Mac format)
// MAME uses specific palette index patterns (see v8.cpp:530, 554, 575, 593):
// 1bpp: 0x7F | (bit ? 0x80 : 0) → 0x7F (white) or 0xFF (black)
// 2bpp: 0x3F | (2-bit << 6) → 0x3F, 0x7F, 0xBF, 0xFF
// 4bpp: 0x0F | (4-bit << 4) → 0x0F, 0x1F, 0x2F, ..., 0xFF
// 8bpp: direct 0x00-0xFF
always @(*) begin
    case (vmode_v)
        3'd0: pixel_index_real = {pix_word[15], 7'b1111111};               // 1bpp: 0x7F or 0xFF
        3'd1: pixel_index_real = {pix_word[15:14], 6'b111111};             // 2bpp: 0x3F, 0x7F, 0xBF, 0xFF
        3'd2: pixel_index_real = {pix_word[15:12], 4'b1111};               // 4bpp: 0x0F-0xFF
        3'd3: pixel_index_real = pix_word[15:8];                           // 8bpp: direct
        default: pixel_index_real = 8'd0;
    endcase
end

// Synthetic test patterns (don't need VRAM data to render):
//   0 = horizontal color bars  (vertical stripes shown by h_count[8:1])
//   1 = vertical color bars    (horizontal stripes shown by v_count[7:0])
//   2 = 8x8 checker            (h_count[3] XOR v_count[3] selects two extreme indices)
//   3 = h XOR v gradient       (classic XOR pattern, exercises all 256 entries)
always @(*) begin
    case (tsel_v)
        2'd0: pixel_index_test = h_count[8:1];
        2'd1: pixel_index_test = v_count[7:0];
        2'd2: pixel_index_test = (h_count[3] ^ v_count[3]) ? 8'h00 : 8'hFF;
        2'd3: pixel_index_test = h_count[7:0] ^ v_count[7:0];
        default: pixel_index_test = 8'd0;
    endcase
end

assign pixel_index = tbyp_v ? pixel_index_test : pixel_index_real;
assign palette_addr = pixel_index;

// Pipeline delay: palette RAM read is synchronous (1-cycle latency),
// so delay de, video_mode, and video_data to align with palette_data output.
reg        de_d1;
reg [2:0]  video_mode_d1;
reg [15:0] video_data_d1;

always @(posedge clk_sys) begin
    de_d1         <= de_raw;
    video_mode_d1 <= vmode_v;
    video_data_d1 <= video_data;
end

always @(posedge clk_sys) begin
    de <= de_d1;  // Align DE output with RGB (1-cycle palette latency)
    if (de_d1) begin
        if (video_mode_d1 == 3'd4) begin
            // 16bpp Direct Color (X-5-5-5)
            vga_r <= {video_data_d1[14:10], 3'b000};
            vga_g <= {video_data_d1[9:5],   3'b000};
            vga_b <= {video_data_d1[4:0],   3'b000};
        end else begin
            // Palette Lookup
            vga_r <= palette_data[23:16];
            vga_g <= palette_data[15:8];
            vga_b <= palette_data[7:0];
        end
    end else begin
        vga_r <= 8'd0;
        vga_g <= 8'd0;
        vga_b <= 8'd0;
    end
end

endmodule