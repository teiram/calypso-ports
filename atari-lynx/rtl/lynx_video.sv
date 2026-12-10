// Frame buffer (160x102, written as the Lynx scans its display) and VGA raster: 640x480 in
// 800x525 at 25.6 MHz. Horizontal games are shown x4 (640x408), vertical ones x3 (306x480).

module lynx_video (
    input clk_sys,
    input clk_vid,

    input pixel_we,
    input [13:0] pixel_addr,
    input [11:0] pixel_data,

    // 0 horizontal, 1 vertical, 2 vertical rotated 180 degrees (quasi-static)
    input [1:0] orientation,

    output reg [3:0] r,
    output reg [3:0] g,
    output reg [3:0] b,
    output reg hsync_n,
    output reg vsync_n,
    output reg hblank,
    output reg vblank
);

    localparam H_ACT = 640;
    localparam H_SYNC_BEG = 656;
    localparam H_SYNC_END = 752;
    localparam H_TOTAL = 800;
    localparam V_ACT = 480;
    localparam V_SYNC_BEG = 490;
    localparam V_SYNC_END = 492;
    localparam V_TOTAL = 525;

    (* ramstyle = "M9K, no_rw_check" *) reg [11:0] vram[16319:0];

    always @(posedge clk_sys) begin
        if (pixel_we) begin
            vram[pixel_addr] <= pixel_data;
        end
    end

    reg [1:0] orient_s;
    reg [1:0] orient;
    wire vertical = orient != 2'd0;

    reg [9:0] hc = 10'd0;
    reg [9:0] vc = 10'd0;
    wire h_last = hc == H_TOTAL - 1;
    wire v_last = vc == V_TOTAL - 1;

    always @(posedge clk_vid) begin
        orient_s <= orientation;
        hc <= h_last ? 10'd0 : hc + 10'd1;
        if (h_last) begin
            vc <= v_last ? 10'd0 : vc + 10'd1;
            if (vc == V_SYNC_BEG) begin
                orient <= orient_s;
            end
        end
    end

    // position in the picture, without dividers: sx/sy source pixel, px/py repeat count
    wire [9:0] x_beg = vertical ? 10'd167 : 10'd0;
    wire [9:0] y_beg = vertical ? 10'd0 : 10'd36;
    wire [7:0] w_last = vertical ? 8'd101 : 8'd159;
    wire [7:0] h_lines_last = vertical ? 8'd159 : 8'd101;
    wire [1:0] rep_last = vertical ? 2'd2 : 2'd3;

    reg [7:0] sx;
    reg [7:0] sy;
    reg [1:0] px;
    reg [1:0] py;
    reg x_on = 1'b0;
    reg y_on = 1'b0;

    always @(posedge clk_vid) begin
        if (hc == x_beg) begin
            x_on <= 1'b1;
            sx <= 8'd0;
            px <= 2'd0;
        end else if (x_on) begin
            px <= px + 2'd1;
            if (px == rep_last) begin
                px <= 2'd0;
                sx <= sx + 8'd1;
                if (sx == w_last) begin
                    x_on <= 1'b0;
                end
            end
        end

        // before the line starts
        if (h_last) begin
            if ((v_last ? 10'd0 : vc + 10'd1) == y_beg) begin
                y_on <= 1'b1;
                sy <= 8'd0;
                py <= 2'd0;
            end else if (y_on) begin
                py <= py + 2'd1;
                if (py == rep_last) begin
                    py <= 2'd0;
                    sy <= sy + 8'd1;
                    if (sy == h_lines_last) begin
                        y_on <= 1'b0;
                    end
                end
            end
        end
    end

    // row and column in the Lynx's frame
    reg [6:0] row;
    reg [7:0] col;
    reg [13:0] addr;
    reg [11:0] rgb;
    reg [2:0] on_d;
    reg [3:0] hs_d;
    reg [3:0] vs_d;
    reg [3:0] hb_d;
    reg [3:0] vb_d;

    always @(posedge clk_vid) begin
        case (orient)
            2'd1: begin
                row <= 7'd101 - sx[6:0];
                col <= sy;
            end
            2'd2: begin
                row <= sx[6:0];
                col <= 8'd159 - sy;
            end
            default: begin
                row <= sy[6:0];
                col <= sx;
            end
        endcase
        addr <= {row, 7'd0} + {2'd0, row, 5'd0} + {6'd0, col};
        rgb <= vram[addr];

        on_d <= {on_d[1:0], x_on & y_on};
        {r, g, b} <= on_d[2] ? rgb : 12'd0;

        // the picture is 5 clocks behind hc
        hs_d <= {hs_d[2:0], hc >= H_SYNC_BEG && hc < H_SYNC_END};
        vs_d <= {vs_d[2:0], vc >= V_SYNC_BEG && vc < V_SYNC_END};
        hb_d <= {hb_d[2:0], hc >= H_ACT};
        vb_d <= {vb_d[2:0], vc >= V_ACT};
        hsync_n <= ~hs_d[3];
        vsync_n <= ~vs_d[3];
        hblank <= hb_d[3];
        vblank <= vb_d[3];
    end

endmodule
