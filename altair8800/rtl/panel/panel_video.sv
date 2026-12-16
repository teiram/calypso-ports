// Draws the front panel. The artwork is a list of runs of one color (artwork/make_panel.py),
// with boxes in the places of the LEDs and the switches, numbered from left to right.

module panel_video(
    input clk,

    input [10:0] col,
    input [9:0] row,
    input [9:0] first_row,

    // INTE PROT MEMR INP M1 OUT HLTA STACK WO INT, D7-D0, WAIT, HLDA, A15-A0
    input [35:0] leds,
    // A15-A0
    input [15:0] switches,
    // STOP RUN, STEP, EXAMINE, NEXT, DEPOSIT, NEXT, RESET, CLR, PROTECT, UNPROTECT (up, down)
    input [11:0] controls,

    output reg [11:0] rgb
);

    localparam HEIGHT = 10'd300;
    localparam WIDTH = 11'd800;
    localparam LAST_COL = 11'd1023;
    localparam LAST_ROW = 10'd624;

    // top of the boxes
    localparam LED_ROW_1 = 10'd41;
    localparam LED_ROW_2 = 10'd101;
    localparam SW_ROW_1 = 10'd158;
    localparam SW_ROW_2 = 10'd214;

    localparam LED_BOX = 4'd14;
    localparam SW_BOX = 4'd15;

    /////////////////  BRIGHTNESS  /////////////////

    // The LEDs are sampled one by one during each frame, to show for how long they are on as
    // the eye does. 37 turns: not a multiple of the clocks of the CPU cycle
    reg [5:0] turn;
    reg [14:0] on_time[37];
    reg [3:0] level[36];
    reg [5:0] clear;
    reg [35:0] sampled;
    wire frame = row == LAST_ROW & col == 11'd0;

    always @(posedge clk) begin
        sampled <= leds;
        turn <= turn == 6'd36 ? 6'd0 : turn + 6'd1;
        if (frame)
            clear <= 6'd36;
        if (|clear) begin
            clear <= clear - 6'd1;
            level[clear - 6'd1] <= on_time[clear - 6'd1][14] ? 4'd15 : on_time[clear - 6'd1][13:10];
            on_time[clear - 6'd1] <= 15'd0;
        end else if (turn != 6'd36 & sampled[6'd35 - turn] & ~on_time[turn][14]) begin
            on_time[turn] <= on_time[turn] + 15'd1;
        end
    end

    /////////////////  RUNS  /////////////////

    (* ramstyle = "M9K" *) reg [11:0] runs[16384];
    initial $readmemh("rom/panel/panel.mem", runs);

    reg [13:0] addr;
    reg [11:0] run;

    // Each pixel is prepared two clocks ahead
    wire ahead = col >= LAST_COL - 11'd1;
    wire [9:0] next_row = row == LAST_ROW ? 10'd0 : row + 10'd1;
    wire [9:0] y = (ahead ? next_row : row) - first_row;
    wire in_panel = y < HEIGHT;
    wire start = in_panel & col == LAST_COL - 11'd1;
    wire going = in_panel & (col == LAST_COL | col < WIDTH - 11'd2);

    reg [3:0] color;
    reg [7:0] left;
    reg [4:0] box_x;
    reg [4:0] box;
    reg visible;

    wire take = start | (going & ~|left);
    wire [13:0] next_addr = row == LAST_ROW & col == 11'd1 | row == first_row + HEIGHT ? 14'd0 : take ? addr + 14'd1 : addr;

    always @(posedge clk) begin
        addr <= next_addr;
        run <= runs[next_addr];

        visible <= start | going;
        if (take) begin
            color <= run[11:8];
            left <= run[7:0];
            box_x <= 5'd0;
        end else begin
            left <= left - 8'd1;
            box_x <= box_x + 5'd1;
        end

        if (start)
            box <= 5'd31;
        else if (take & run[11:9] == 3'b111)
            box <= box + 5'd1;
    end

    /////////////////  SPRITES  /////////////////

    (* ramstyle = "M9K" *) reg [3:0] sprites[4096];
    initial $readmemh("rom/panel/switches.mem", sprites);

    wire led_2 = y >= LED_ROW_2;
    wire sw_2 = y >= SW_ROW_2;
    wire [9:0] led_y = y - (led_2 ? LED_ROW_2 : LED_ROW_1);
    wire [9:0] sw_y = y - (sw_2 ? SW_ROW_2 : SW_ROW_1);

    // 0 middle, 1 down, 2 up
    reg [1:0] position;
    always @(*)
        if (~sw_2)
            position = switches[4'd15 - box[3:0]] ? 2'd2 : 2'd1;
        else
            case (box[3:0])
                4'd0: position = 2'd1;
                4'd1: position = controls[11:10];
                4'd2: position = controls[9:8];
                4'd3: position = controls[7:6];
                4'd4: position = controls[5:4];
                4'd5: position = controls[3:2];
                4'd6: position = controls[1:0];
                default: position = 2'd0;
            endcase

    // A round LED with a light spot: distances to the centre, in half dots
    wire signed [5:0] dx = $signed({box_x, 1'b0}) - 6'sd13;
    wire signed [5:0] dy = $signed({led_y[4:0], 1'b0}) - 6'sd13;
    wire [10:0] far = dx * dx + dy * dy;
    wire signed [5:0] sx = dx + 6'sd5;
    wire signed [5:0] sy = dy + 6'sd5;
    wire [10:0] spot = sx * sx + sy * sy;

    reg [3:0] sprite;
    reg [3:0] color_2;
    reg visible_2;
    reg [1:0] shade; // 0 outside, 1 border, 2 body, 3 light spot
    reg [3:0] light;

    always @(posedge clk) begin
        sprite <= sprites[{position, sw_y[4:0], box_x}];
        color_2 <= color;
        visible_2 <= visible;
        shade <= far > 11'd185 ? 2'd0 : far > 11'd130 ? 2'd1 : spot < 11'd12 ? 2'd3 : 2'd2;
        light <= level[{1'b0, box} + (led_2 ? 6'd18 : 6'd0)];
    end

    /////////////////  COLORS  /////////////////

    reg [11:0] art;
    always @(*)
        case (color_2)
            4'd1: art = 12'h555;
            4'd2: art = 12'h888;
            4'd3: art = 12'hbbb;
            4'd4: art = 12'heee;
            4'd5: art = 12'h567;
            4'd6: art = 12'h677;
            4'd7: art = 12'h678;
            4'd8: art = 12'h789;
            4'd9: art = 12'h455;
            4'd10: art = 12'h223;
            4'd11: art = 12'h000;
            4'd12: art = 12'h47b;
            4'd13: art = 12'h222;
            default: art = 12'h333;
        endcase

    reg [11:0] lever;
    always @(*)
        case (sprite[2:0])
            3'd1: lever = 12'hccd;
            3'd2: lever = 12'h222;
            3'd3: lever = 12'h664;
            3'd4: lever = 12'h432;
            3'd5: lever = 12'hbaa;
            3'd6: lever = 12'h886;
            3'd7: lever = 12'h543;
            default: lever = 12'h333;
        endcase

    reg [11:0] led;
    always @(*)
        case (shade)
            2'd0: led = 12'h333;
            2'd1: led = {4'd4 + {1'b0, light[3:1]}, 8'h11};
            2'd2: led = {4'd6 + {1'b0, light[3:1]} + {3'd0, light[3]} + {3'd0, &light}, 8'h22};
            default: led = {4'd9 + {2'b00, light[3:2]} + {2'b00, light[3:2]}, {2{4'd5 + {1'b0, light[3:1]}}}};
        endcase

    always @(posedge clk)
        rgb <= ~visible_2 ? 12'h000 : color_2 == LED_BOX ? led : color_2 == SW_BOX ? lever : art;

endmodule
