// Shows the frame buffer in the middle of a VESA mode, with a dot for each
// pixel. It gives two pixels for each clock of 53.25 MHz, that is exact for
// 1440x900 and 1.4% slow for the others.
//   0: 1440x900, 1904 x 934 dots, 60 Hz
//   1: 1280x1024, 1688 x 1066 dots, 59 Hz
//   2: 1152x864, 1600 x 900 dots, 74 Hz
//   3: 1600x900, 1800 x 1000 dots, 59 Hz

module alto_video(
    input clk_vid,
    input enable,
    input [1:0] mode,
    // 0: gray, 1: a white frame at the edges of the screen, 2: black. Monitors
    // that look for the edges of the picture don't find them in a black border
    input [1:0] border,

    // Line to load in the buffer, for each change of line_req
    output reg line_req,
    output reg [9:0] line,

    input clk_sys,
    input line_we,
    input [6:0] line_addr,
    input [15:0] line_data,

    output reg [1:0] pixels,
    output reg [1:0] frame,
    output reg gray,
    output reg hsync,
    output reg vsync,
    output reg hblank,
    output reg vblank
);

    // Picture of the Alto: 606 x 808
    localparam [9:0] WIDTH = 10'd303;
    localparam [10:0] HEIGHT = 11'd808;

    // In clocks and lines. The mode changes at the end of a picture
    reg [1:0] mode_s;
    reg [1:0] mode_r;
    reg [9:0] h_sync;
    reg [9:0] h_sync_end;
    reg [9:0] h_total;
    reg [9:0] h_visible;
    reg [10:0] v_visible;
    reg [10:0] v_sync;
    reg [10:0] v_sync_end;
    reg [10:0] v_total;
    reg hs_neg;
    reg [9:0] left;
    reg [10:0] top;

    // Only the OSD uses the horizontal blanking. It doubles its width with
    // more than 768 clocks, so 1600x900 gives it a narrower line
    reg [9:0] h_start;
    reg [9:0] h_end;

    always @(posedge clk_vid) begin
        hs_neg <= 1'b0;
        // One line of front porch and 3 of sync
        v_sync <= v_visible + 11'd1;
        v_sync_end <= v_visible + 11'd4;
        case (mode_r)
            2'd2: begin
                h_start <= 10'd0;
                h_end <= 10'd576;
                h_visible <= 10'd576;
                h_sync <= 10'd608;
                h_sync_end <= 10'd672;
                h_total <= 10'd800;
                v_visible <= 11'd864;
                v_total <= 11'd900;
                left <= 10'd136;
                top <= 11'd28;
            end
            2'd0: begin
                h_start <= 10'd0;
                h_end <= 10'd720;
                h_visible <= 10'd720;
                h_sync <= 10'd760;
                h_sync_end <= 10'd836;
                h_total <= 10'd952;
                v_visible <= 11'd900;
                v_sync <= 11'd903;
                v_sync_end <= 11'd909;
                v_total <= 11'd934;
                left <= 10'd208;
                top <= 11'd46;
                hs_neg <= 1'b1;
            end
            2'd3: begin
                h_start <= 10'd20;
                h_end <= 10'd780;
                h_visible <= 10'd800;
                h_sync <= 10'd812;
                h_sync_end <= 10'd852;
                h_total <= 10'd900;
                v_visible <= 11'd900;
                v_total <= 11'd1000;
                left <= 10'd248;
                top <= 11'd46;
            end
            2'd1: begin
                h_start <= 10'd0;
                h_end <= 10'd640;
                h_visible <= 10'd640;
                h_sync <= 10'd664;
                h_sync_end <= 10'd720;
                h_total <= 10'd844;
                v_visible <= 11'd1024;
                v_total <= 11'd1066;
                left <= 10'd168;
                top <= 11'd108;
            end
        endcase
    end

    (* ramstyle = "M9K, no_rw_check" *) reg [15:0] buffer[128];
    always @(posedge clk_sys) if (line_we) buffer[line_addr] <= line_data;

    reg [9:0] h;
    reg [10:0] v;
    wire [9:0] x = h - left;
    wire [10:0] y = v - top;
    wire window = x < WIDTH & y < HEIGHT;
    // The next line is loaded while the current one is shown
    wire [10:0] y_next = y + 11'd1;

    reg [15:0] word;
    reg [2:0] pair;
    reg window_r;
    reg [1:0] border_s;
    reg [1:0] border_r;
    wire visible = h < h_visible & v < v_visible;
    wire edge_lr = h == 10'd0 | h == h_visible - 10'd1;
    wire edge_tb = v == 11'd0 | v == v_visible - 11'd1;
    reg [1:0] frame_r;
    reg gray_r;
    reg [3:0] sync_r;
    reg [1:0] enable_r;

    initial begin
        h = 10'd0;
        v = 11'd0;
        line_req = 1'b0;
        mode_s = 2'd0;
        mode_r = 2'd0;
        h_total = 10'd952;
        v_total = 11'd934;
    end

    always @(posedge clk_vid) begin
        h <= h + 10'd1;
        mode_s <= mode;
        if (h == h_total - 10'd1) begin
            h <= 10'd0;
            v <= v + 11'd1;
            if (v == v_total - 11'd1) begin
                v <= 11'd0;
                mode_r <= mode_s;
            end
        end
        if (h == 10'd0 & y_next < HEIGHT) begin
            line <= y_next[9:0];
        end
        if (h == 10'd4 & y_next < HEIGHT) line_req <= ~line_req;

        word <= buffer[{y[0], x[8:3]}];
        pair <= x[2:0];
        window_r <= window;
        sync_r <= {(h >= h_sync & h < h_sync_end) ^ hs_neg, v >= v_sync & v < v_sync_end,
                   h < h_start | h >= h_end, v >= v_visible};

        enable_r <= {enable_r[0], enable};
        border_s <= border;
        border_r <= border_s;
        gray_r <= border_r == 2'd0 & visible & ~window;
        // The outermost dot of each side
        frame_r <= {2{border_r == 2'd1 & visible}} &
                   (edge_tb ? 2'b11 : edge_lr ? {h == 10'd0, h != 10'd0} : 2'b00);
        gray <= gray_r;
        pixels <= window_r & enable_r[1] ? word[{~pair, 1'b0} +: 2] : 2'b00;
        frame <= frame_r;
        {hsync, vsync, hblank, vblank} <= sync_r;
    end

endmodule
