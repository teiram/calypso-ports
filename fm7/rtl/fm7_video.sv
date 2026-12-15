// FM-7 raster, scroll registers, plane fetch and digital palette (MB60H010 and PAL pages).
// 1024 x 262 at 16 MHz, 640 x 200 visible. A cell is 8 pixels of the three planes; it is
// fetched from the SDRAM while the previous one is on screen.

module fm7_video(
    input clk,
    input resetn,
    output reg ce_pix,

    // sub CPU side
    input [15:0] saddr,
    input [7:0] sdata,
    input SREGLn,
    input SREGHn,
    output [13:0] vram_addr,
    output raster_slot,
    output SVDHALT,

    // cell fetch
    output reg fetch_req = 1'b0,
    output reg [13:0] fetch_addr,
    input [23:0] fetch_data,

    // display control
    input SVDOFFn,
    input [2:0] plane_off,
    input [15:0] maddr,
    input [7:0] mdata,
    input PLTREGn,
    input WTQEn,
    output [7:0] pal_dout,

    output reg [2:0] grb,
    output hsync_n,
    output vsync_n,
    output hblank,
    output vblank
);

    reg [1:0] pix_cnt;
    always @(posedge clk) begin
        ce_pix <= pix_cnt == 2'd1;
        pix_cnt <= pix_cnt == 2'd2 ? 2'd0 : pix_cnt + 2'd1;
    end

    // ---- Scroll offset, in steps of 32 bytes ----
    reg [7:0] off_lo;
    reg [5:0] off_hi;
    reg [1:0] lo_sr;
    reg [1:0] hi_sr;
    always @(posedge clk) begin
        lo_sr <= {lo_sr[0], SREGLn};
        hi_sr <= {hi_sr[0], SREGHn};
        if (!resetn) begin
            off_lo <= 8'd0;
            off_hi <= 6'd0;
        end else begin
            if (~SREGLn & ~lo_sr[0] & lo_sr[1])
                off_lo <= {sdata[7:5], 5'd0};
            if (~SREGHn & ~hi_sr[0] & hi_sr[1])
                off_hi <= sdata[5:0];
        end
    end
    wire [13:0] offset = {off_hi, off_lo};
    assign vram_addr = saddr[13:0] + offset;

    // ---- Raster ----
    reg [9:0] xx;
    reg [8:0] yy;
    reg [13:0] line_base;
    wire last_line = yy == 9'd261;

    always @(posedge clk) begin
        if (!resetn) begin
            xx <= 10'd0;
            yy <= 9'd0;
            line_base <= 14'd0;
        end else if (ce_pix) begin
            xx <= xx + 10'd1;
            if (xx == 10'd1023) begin
                yy <= last_line ? 9'd0 : yy + 9'd1;
                line_base <= last_line ? 14'd0 : line_base + 14'd80;
            end
        end
    end

    wire hactive = xx < 10'd640;
    wire vactive = yy < 9'd200;
    // placed to centre the picture on a VGA monitor once doubled
    assign hsync_n = ~(xx >= 10'd752 && xx < 10'd848);
    assign vsync_n = ~(yy >= 9'd224 && yy < 9'd233);
    assign vblank = ~vactive;
    assign SVDHALT = vactive ? (xx < 10'd639 || xx > 10'd930) : last_line && xx > 10'd930;

    // the sub CPU waits two pixels of every cell for the video RAM
    assign raster_slot = hactive && vactive && xx[2:1] == 2'b00;

    // ---- Cell fetch ----
    wire first = xx[9:3] == 7'd127;
    wire [13:0] next_base = last_line ? 14'd0 : line_base + 14'd80;
    reg [23:0] cell_data;
    always @(posedge clk)
        if (ce_pix) begin
            if (xx[2:0] == 3'd0 && (first || xx < 10'd632)) begin
                fetch_addr <= first ? offset + next_base : offset + line_base + {7'd0, xx[9:3]} + 14'd1;
                fetch_req <= ~fetch_req;
            end
            if (xx[2:0] == 3'd7)
                cell_data <= fetch_data;
        end

    // ---- Palette ----
    reg [2:0] pal [0:7];
    reg [2:0] rst_idx;
    always @(posedge clk)
        if (!resetn) begin
            pal[rst_idx] <= rst_idx;
            rst_idx <= rst_idx + 3'd1;
        end else if (~PLTREGn & ~WTQEn) begin
            pal[maddr[2:0]] <= mdata[2:0];
        end
    assign pal_dout = {5'b11111, pal[maddr[2:0]]};

    // ---- Pixels ----
    reg [7:0] sft_b;
    reg [7:0] sft_r;
    reg [7:0] sft_g;
    reg [2:0] color;
    wire off = ~(SVDOFFn & hactive & vactive);
    always @(posedge clk)
        if (ce_pix) begin
            sft_b <= off | plane_off[0] ? 8'd0 : xx[2:0] == 3'd0 ? cell_data[7:0] : {sft_b[6:0], 1'b0};
            sft_r <= off | plane_off[1] ? 8'd0 : xx[2:0] == 3'd0 ? cell_data[15:8] : {sft_r[6:0], 1'b0};
            sft_g <= off | plane_off[2] ? 8'd0 : xx[2:0] == 3'd0 ? cell_data[23:16] : {sft_g[6:0], 1'b0};
            color <= {sft_g[7], sft_r[7], sft_b[7]};
            grb <= pal[color];
        end

    // the pixels leave three pixel clocks behind the raster
    reg [2:0] hblank_sr;
    always @(posedge clk)
        if (ce_pix)
            hblank_sr <= {hblank_sr[1:0], ~hactive};
    assign hblank = hblank_sr[2];

endmodule
