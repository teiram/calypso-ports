// 720x480 picture in a 900x525 raster (31.5 kHz / 60 Hz, the VGA 720 pixel timing) from a
// two line buffer filled one line ahead in the system clock domain, palette lookup and an
// optional 2x2 ordered dither for the 4 bit VGA DAC.

module gnw_video (
    input clk_sys,
    input clk_vid,

    input lb_wr,
    input [10:0] lb_addr,
    input [7:0] lb_data,

    input pal_wr,
    input [7:0] pal_addr,
    input [23:0] pal_data,

    input enable,
    input dither,

    output reg frame_tgl = 1'b0,
    output reg line_tgl = 1'b0,
    output reg [8:0] line_y,

    output reg [7:0] r,
    output reg [7:0] g,
    output reg [7:0] b,
    output reg hsync_n,
    output reg vsync_n,
    output reg hblank,
    output reg vblank
);

    localparam H_ACT = 720;
    localparam H_SYNC_BEG = 738;
    localparam H_SYNC_END = 846;
    localparam H_TOTAL = 900;
    localparam V_ACT = 480;
    localparam V_SYNC_BEG = 490;
    localparam V_SYNC_END = 492;
    localparam V_TOTAL = 525;

    // line buffer and palette, written in clk_sys
    reg [7:0] lbuf[2047:0];
    reg [23:0] pal[255:0];

    always @(posedge clk_sys) begin
        if (lb_wr) begin
            lbuf[lb_addr] <= lb_data;
        end
        if (pal_wr) begin
            pal[pal_addr] <= pal_data;
        end
    end

    reg [9:0] hc = 10'd0;
    reg [9:0] vc = 10'd0;

    always @(posedge clk_vid) begin
        if (hc == H_TOTAL - 1) begin
            hc <= 10'd0;
            vc <= (vc == V_TOTAL - 1) ? 10'd0 : vc + 10'd1;
        end else begin
            hc <= hc + 10'd1;
        end

        // ask for the next line at the start of this one, line 0 in the last blank line
        if (hc == 10'd0) begin
            if (vc < V_ACT - 1) begin
                line_y <= vc[8:0] + 9'd1;
                line_tgl <= ~line_tgl;
            end else if (vc == V_TOTAL - 1) begin
                line_y <= 9'd0;
                line_tgl <= ~line_tgl;
            end
            if (vc == V_ACT) begin
                frame_tgl <= ~frame_tgl;
            end
        end
    end

    // pixel pipeline: line buffer, palette, dither (idx_d keeps the line buffer output
    // register out of the palette RAM's address register)
    reg [7:0] idx;
    reg [7:0] idx_d;
    reg [23:0] rgb;
    reg [2:0] act_d;
    reg [2:0] hs_d;
    reg [2:0] vs_d;
    reg [2:0] hb_d;
    reg [2:0] vb_d;
    reg [2:0] dx_d;
    reg [2:0] dy_d;

    wire active = hc < H_ACT && vc < V_ACT;

    always @(posedge clk_vid) begin
        idx <= lbuf[{vc[0], hc}];
        idx_d <= idx;
        rgb <= pal[idx_d];

        act_d <= {act_d[1:0], active & enable};
        hs_d <= {hs_d[1:0], hc >= H_SYNC_BEG && hc < H_SYNC_END};
        vs_d <= {vs_d[1:0], vc >= V_SYNC_BEG && vc < V_SYNC_END};
        hb_d <= {hb_d[1:0], hc >= H_ACT};
        vb_d <= {vb_d[1:0], vc >= V_ACT};
        dx_d <= {dx_d[1:0], hc[0]};
        dy_d <= {dy_d[1:0], vc[0]};

        r <= act_d[2] ? dith(rgb[23:16]) : 8'd0;
        g <= act_d[2] ? dith(rgb[15:8]) : 8'd0;
        b <= act_d[2] ? dith(rgb[7:0]) : 8'd0;
        hsync_n <= ~hs_d[2];
        vsync_n <= ~vs_d[2];
        hblank <= hb_d[2];
        vblank <= vb_d[2];
    end

    // Bayer 2x2 thresholds in steps of a 4 bit level
    wire [3:0] dith_ofs = !dither ? 4'd0 :
        (dy_d[2] ? (dx_d[2] ? 4'd4 : 4'd12) : (dx_d[2] ? 4'd8 : 4'd0));

    function [7:0] dith(input [7:0] c);
        reg [8:0] s;
        begin
            s = c + dith_ofs;
            dith = s[8] ? 8'hff : s[7:0];
        end
    endfunction

endmodule
