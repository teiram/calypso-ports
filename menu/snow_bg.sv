// Christmas night for the Calypso Menu core: moon, stars, snowy hills with pines, a cabin,
// a tree with blinking lights, the ship Calypso in the bay, the sleigh of Santa Claus now and then, and falling snow in
// four depths. Everything is computed per pixel, in three stages. A line is two pixels tall.

`default_nettype none

module snow_bg(
    input wire clk,
    input wire [9:0] hc,
    input wire [8:0] vc,
    input wire [8:0] line_max,
    input wire [15:0] frame,

    output reg [7:0] r,
    output reg [7:0] g,
    output reg [7:0] b
);

localparam [9:0] TREE_X = 10'd104;
localparam [8:0] TREE_TOP = 9'd168;     // from the bottom of the screen
localparam [9:0] HOUSE_X = 10'd440;
localparam [9:0] SHIP_X = 10'd242;      // left end
localparam [8:0] SEA = 9'd94;
localparam [9:0] BOARD_X = 10'd188;
localparam [9:0] MOON_X = 10'd540;
localparam [8:0] MOON_Y = 9'd50;

// ---- helpers ----

// parabolic sine, -64 to 64
function automatic signed [7:0] wave(input [7:0] ph);
    reg [13:0] m;
    begin
        m = ph[6:0] * (8'd128 - {1'b0, ph[6:0]});
        wave = ph[7] ? -$signed({1'b0, m[12:6]}) : $signed({1'b0, m[12:6]});
    end
endfunction

function automatic [9:0] distance(input [9:0] a, input [9:0] c);
    distance = a > c ? a - c : c - a;
endfunction

function automatic [15:0] hash(input [6:0] x, input [6:0] y, input [1:0] seed);
    reg [15:0] h;
    begin
        h = {x, y, seed} ^ 16'h5a3c;
        h = h ^ (h << 7);
        h = h ^ (h >> 9);
        h = h + (h << 3);
        h = h ^ (h >> 5);
        h = h ^ (h << 8);
        hash = h;
    end
endfunction

function automatic [23:0] mix(input [23:0] bg, input [23:0] fg, input [2:0] a);  // a / 4
    reg [10:0] mr, mg, mb;
    begin
        mr = bg[23:16] * (3'd4 - a) + fg[23:16] * a;
        mg = bg[15:8] * (3'd4 - a) + fg[15:8] * a;
        mb = bg[7:0] * (3'd4 - a) + fg[7:0] * a;
        mix = {mr[9:2], mg[9:2], mb[9:2]};
    end
endfunction

function automatic [23:0] add(input [23:0] c, input [7:0] v);
    reg [8:0] ar, ag, ab;
    begin
        ar = c[23:16] + v;
        ag = c[15:8] + v;
        ab = c[7:0] + v;
        add = {ar[8] ? 8'hff : ar[7:0], ag[8] ? 8'hff : ag[7:0], ab[8] ? 8'hff : ab[7:0]};
    end
endfunction

function automatic [65:0] sleigh_row(input [3:0] row);
    case (row)
        4'd0: sleigh_row = 66'h000000000000000c0;
        4'd1: sleigh_row = 66'h0a0000a00000001e0;
        4'd2: sleigh_row = 66'h060000600000003e0;
        4'd3: sleigh_row = 66'h0e0000e00000003c0;
        4'd4: sleigh_row = 66'h1f8001f800000cfe0;
        4'd5: sleigh_row = 66'h07ffd57ff85513fd0;
        4'd6: sleigh_row = 66'h03fff03fff0009fe8;
        4'd7: sleigh_row = 66'h03ff803ff80007ffe;
        4'd8: sleigh_row = 66'h04fd804fd80003ffc;
        4'd9: sleigh_row = 66'h08848088480003ff8;
        4'd10: sleigh_row = 66'h04444044440002024;
        4'd11: sleigh_row = 66'h000000000000007fc;
        default: sleigh_row = 66'd0;
    endcase
endfunction

// the Calypso, 3 pixels per column, 3 lines every 2 rows and 3 bits per column: 1 mast, 2 cabin, 3 window, 4 funnel,
// 5 hull, 6 red, 7 light
function automatic [149:0] ship_row(input [3:0] row);
    case (row)
        4'd0: ship_row = 150'h00000000000000000008000000000000000000;
        4'd1: ship_row = 150'h00000000000000000008000000000000000000;
        4'd2: ship_row = 150'h00000000000000000e08e00000000000000000;
        4'd3: ship_row = 150'h00000000000000038008038000000000000000;
        4'd4: ship_row = 150'h00000000000000e00008000e00000000000000;
        4'd5: ship_row = 150'h00000000000038001249000038000000000000;
        4'd6: ship_row = 150'h00000000000e00092492400000e00000000000;
        4'd7: ship_row = 150'h0000000003800009a69a404900038000000000;
        4'd8: ship_row = 150'h00000000e00000092492406d80000e00000000;
        4'd9: ship_row = 150'h00000038000092492492494910000038000000;
        4'd10: ship_row = 150'h00000e0000009a69a69a69a690000000e00000;
        4'd11: ship_row = 150'h00038000000092492492492490000000038000;
        4'd12: ship_row = 150'h2db40005b6db6db6db6db6db6db6db6db6db68;
        4'd13: ship_row = 150'h05b6db6db6db6db6db6db6db6db6db6db6db68;
        4'd14: ship_row = 150'h00b6db6db6db6db6db6db6db6db6db6db6db40;
        4'd15: ship_row = 150'h001b6db6db6db6db6db6db6db6db6db6db6d80;
        default: ship_row = 150'd0;
    endcase
endfunction

// a snow crystal, one quarter: 11 columns by 6 lines from the centre
function automatic [10:0] crystal_row(input [2:0] row);
    case (row)
        3'd0: crystal_row = 11'b11111111111;
        3'd1: crystal_row = 11'b01100001111;
        3'd2: crystal_row = 11'b00001110001;
        3'd3: crystal_row = 11'b00011110001;
        3'd4: crystal_row = 11'b00000000111;
        3'd5: crystal_row = 11'b00000000001;
        default: crystal_row = 11'd0;
    endcase
endfunction

// ---- position, two pixels ahead because of the pipeline ----
wire wrap = hc >= 10'd798;
wire [9:0] x = wrap ? hc - 10'd798 : hc + 10'd2;
wire [8:0] y = !wrap ? vc : (vc == line_max - 9'd1) ? 9'd0 : vc + 9'd1;
wire [8:0] yb = line_max - y;           // from the bottom

// ---- falling snow: a grid of cells moves down, with one flake at a random place of each ----
// returns the opacity, 0 to 4
function automatic [2:0] flake(input [9:0] fx, input [8:0] fy, input [15:0] t, input [1:0] layer);
    reg [9:0] sx, sy;
    reg [15:0] h;
    reg [6:0] cx, cy, dx, dy, px, py;
    reg signed [7:0] sway;
    reg [10:0] bits;
    begin
        // each row of cells sways on its own, so that a flake moves in one piece
        case (layer)
            2'd0: sy = {1'b0, fy} - t[11:2];
            2'd1: sy = {1'b0, fy} - t[10:1];
            2'd2: sy = {1'b0, fy} - (t[9:0] - t[11:2]);
            default: sy = {1'b0, fy} - t[9:0] - t[11:2] + 10'd20;
        endcase
        case (layer)
            2'd0: sway = wave(t[8:1] + {sy[7:4], 4'd0});
            2'd1, 2'd2: sway = wave(t[8:1] + {sy[7:5], 5'd0} + {layer, 6'd0});
            default: sway = wave(t[8:1] + {sy[9:6], 4'd0} * 8'd5);
        endcase
        flake = 3'd0;
        dx = 7'd0;
        dy = 7'd0;
        px = 7'd0;
        py = 7'd0;
        bits = 11'd0;
        case (layer)
            2'd0: begin     // far, 32 x 16
                sx = fx + {{5{sway[7]}}, sway[7:3]};
                cx = {2'd0, sx[9:5]};
                cy = {1'b0, sy[9:4]};
                h = hash(cx, cy, layer);
                px = {2'd0, h[4:0]};
                py = {3'd0, h[8:5]};
                if (sx[4:1] == px[4:1] && sy[3:0] == py[3:0]) flake = h[9] ? 3'd2 : 3'd1;
            end
            2'd1: begin     // middle, 32 x 32
                sx = fx + {{4{sway[7]}}, sway[7:2]};
                cx = {2'd0, sx[9:5]};
                cy = {2'd0, sy[9:5]};
                h = hash(cx, cy, layer);
                px = {2'd0, sx[4:0]} - {3'd0, h[3:0]};
                py = {2'd0, sy[4:0]} - {3'd0, h[7:4]} - 7'd3;
                if (px < 7'd4 && py < 7'd2 && h[9:8] != 2'd0) flake = 3'd3;
            end
            2'd2: begin     // near, 64 x 32
                sx = fx + {{3{sway[7]}}, sway[7:1]};
                cx = {3'd0, sx[9:6]};
                cy = {2'd0, sy[9:5]};
                h = hash(cx, cy, layer);
                dx = distance({4'd0, sx[5:0]}, {4'd0, 6'd8 + {1'b0, h[4:0]}});
                dy = distance({5'd0, sy[4:0]}, {5'd0, 5'd6 + {1'b0, h[8:5]}});
                if (h[9]) begin
                    if (dx[6:1] + dy <= 7'd2) flake = 3'd4;
                    else if (dx[6:1] + dy == 7'd3 && dy < 7'd3) flake = 3'd2;
                end
            end
            default: begin  // crystals, 128 x 64
                sx = fx + {{2{sway[7]}}, sway};
                cx = {4'd0, sx[9:7]};
                cy = {3'd0, sy[9:6]};
                h = hash(cx, cy, layer);
                dx = distance({3'd0, sx[6:0]}, {3'd0, 7'd16 + {1'b0, h[5:0]}});
                dy = distance({4'd0, sy[5:0]}, {4'd0, 6'd10 + {1'b0, h[10:6]}});
                bits = crystal_row(dy[2:0]);
                if (h[12:11] != 2'd0 && dx <= 7'd10 && dy <= 7'd5 && bits[dx[3:0]]) flake = 3'd4;
            end
        endcase
    end
endfunction

// ---- stage 1: shapes of the landscape ----
reg [9:0] x1;
reg [8:0] y1, yb1;
reg [8:0] mountain, hill, ground;       // heights
reg [8:0] snow_line;
reg [15:0] cell_hash;
reg [15:0] star_hash;
reg [9:0] moon_dx;
reg [8:0] moon_dy;
reg [2:0] snow_a, snow_b, snow_c, snow_d;
reg [9:0] sleigh_x;
reg [149:0] ship_bits;
reg [5:0] ship_col;
reg [15:0] ripple;
reg [8:0] sleigh_y;

always @(posedge clk) begin
    reg [9:0] ta, tb;
    reg signed [7:0] w1, w2, w3, w4, w5;
    reg [10:0] pos;
    reg [8:0] sy;
    reg [16:0] third;
    x1 <= x;
    y1 <= y;
    yb1 <= yb;

    // two ranges of peaks, the higher one of both at each place
    ta = 10'd84 + (distance({2'd0, x[7:0] + 8'd90}, 10'd128) >> 1) + {8'd0, x[4] ^ x[2], x[3]};
    tb = 10'd92 + (distance({3'd0, x[6:0] + 7'd118}, 10'd64) >> 1) + {8'd0, x[3] ^ x[2], x[4]};
    mountain <= ta > tb ? ta[8:0] : tb[8:0];
    snow_line <= 9'd112 + {5'd0, x[3:0] ^ {4{x[4]}}} - {6'd0, x[7], x[5], x[2]};
    w1 = wave(x[8:1] + 8'd30);
    w2 = wave(x[7:0] + 8'd100);
    hill <= 9'd76 + {{3{w1[7]}}, w1[7:2]} + {{5{w2[7]}}, w2[7:4]};
    w3 = wave(x[9:2] + 8'd200);
    w4 = wave(x[8:1] + 8'd90);
    ground <= 9'd46 + {{4{w3[7]}}, w3[7:3]} + {{4{w4[7]}}, w4[7:3]};

    cell_hash <= hash({2'd0, x[9:5]}, 7'd77, 2'd1);
    star_hash <= hash({2'd0, x[9:5]}, {3'd0, y[7:4]}, 2'd2);

    moon_dx <= distance(x, MOON_X);
    moon_dy <= distance({1'b0, y}, {1'b0, MOON_Y});

    snow_a <= flake(x, y, frame, 2'd0);
    snow_b <= flake(x, y, frame, 2'd1);
    snow_c <= flake(x, y, frame, 2'd2);
    snow_d <= flake(x, y, frame, 2'd3);

    // the ship rides on the waves, one line up and down
    w5 = wave(frame[8:1]);
    sy = 9'd95 + {8'd0, w5[7]} - yb;
    third = sy[4:0] * 8'd171;
    ship_bits <= sy < 9'd24 ? ship_row(third[11:8]) : 150'd0;
    third = (x - SHIP_X) * 8'd171;
    ship_col <= (x >= SHIP_X && x < SHIP_X + 10'd150) ? third[14:9] : 6'd63;
    ripple <= hash(x[9:3] + (yb[0] ? frame[11:5] : -frame[11:5]), yb[6:0], 2'd3);

    // the sleigh crosses the sky from right to left and is out of the screen half of the time
    pos = 11'd800 - frame[10:0];
    sleigh_x <= (frame[10:0] < 11'd960) ? x - pos[9:0] : 10'h3ff;
    w5 = wave(frame[8:1]);
    sleigh_y <= y - 9'd44 - {{4{w5[7]}}, w5[7:3]};
end

// ---- stage 2: the scene ----
reg [23:0] scene;
reg [7:0] glow;
reg [1:0] fine;
reg [2:0] snow_a2, snow_b2, snow_c2, snow_d2;

always @(posedge clk) begin
    reg [23:0] c;
    reg [17:0] d2;
    reg [8:0] t, w, depth;
    reg [9:0] dx;
    reg [65:0] bits;
    reg [15:0] lh;
    reg [9:0] lx;
    reg [8:0] ly;
    reg [2:0] on;
    reg [8:0] smoke_h;
    reg signed [7:0] sw;
    reg [7:0] shine;
    reg [2:0] part;
    reg [9:0] bx;

    shine = 8'd0;
    snow_a2 <= snow_a;
    snow_b2 <= snow_b;
    snow_c2 <= snow_c;
    snow_d2 <= snow_d;

    // sky
    c = {8'd8 + {1'b0, y1[8:2]}, 8'd12 + {1'b0, y1[8:2]} + {2'd0, y1[8:3]},
         8'd42 + {1'b0, y1[8:2]} + {1'b0, y1[8:2]}};

    // stars
    if (x1[4:0] == star_hash[4:0] && y1[3:0] == star_hash[8:5] && star_hash[9]) begin
        c = (star_hash[15:13] == frame[7:5]) ? 24'h8088a0 : star_hash[10] ? 24'hffffff : 24'hb0b8d8;
    end

    // moon, with a halo
    d2 = moon_dx[9:1] * moon_dx[9:1] + moon_dy * moon_dy;
    if (d2 < 18'd400) begin
        c = 24'hfff6d8;
        if ((moon_dx[9:1] * moon_dx[9:1] < 18'd12 && moon_dy > 9'd5 && moon_dy < 9'd9) ||
            (d2 > 18'd90 && d2 < 18'd150 && x1[4] && y1[2])) c = 24'hece0bc;
    end else if (d2 < 18'd4096) begin
        shine = (18'd4096 - d2) >> 6;
    end

    // sleigh
    if (sleigh_x < 10'd132 && sleigh_y < 9'd12) begin
        bits = sleigh_row(sleigh_y[3:0]);
        if (bits[7'd65 - sleigh_x[7:1]]) begin
            c = 24'h000008;
            shine = 8'd0;
        end
        if (sleigh_y == 9'd4 && sleigh_x[7:1] == 7'd0) c = 24'hff2010;
    end

    // mountains, with snow at the top
    if (yb1 < mountain) begin
        depth = mountain - yb1;
        c = (yb1 > snow_line || depth < 9'd2) ? 24'ha8b8e0 : 24'h3c4c80;
        shine = 8'd0;
    end

    // the bay, with the moonlight on the water
    if (yb1 < SEA) begin
        depth = SEA - yb1;
        c = {8'd10, 8'd62 - {2'd0, depth[5:0]}, 8'd104 - {1'b0, depth[5:0], 1'b0}};
        if (ripple[3:0] < 4'd2) c = ripple[4] ? 24'h3c88a8 : 24'h1c6488;
        if (depth < 9'd2) c = 24'h5890b8;
        shine = 8'd0;
    end

    // the Calypso
    part = ship_col < 6'd50 ? ship_bits[(8'd49 - {2'd0, ship_col}) * 8'd3 +: 3] : 3'd0;
    if (part != 3'd0) shine = 8'd0;
    case (part)
        3'd1: c = 24'h8890a0;
        3'd2: c = 24'he8f0fa;
        3'd3: c = 24'hffc840;
        3'd4: c = 24'hf0b020;
        3'd5: c = 24'hd4def0;
        3'd6: c = 24'he20011;
        3'd7: case ({ship_col[1], ship_col[2]} + frame[6:5])
            2'd0: c = 24'hff4030;
            2'd1: c = 24'hffd840;
            2'd2: c = 24'h40e070;
            default: c = 24'h50b0ff;
        endcase
        default: ;
    endcase

    // pines on the hill
    if (cell_hash[9:8] != 2'd0 && hill > 9'd72) begin
        t = hill + 9'd12 + {5'd0, cell_hash[7:4]} - yb1;
        dx = distance({5'd0, x1[4:0]}, 10'd12 + {7'd0, cell_hash[2:0]});
        w = {1'b0, t[8:1]} - {3'd0, t[8:3]} + {7'd0, t[2:1]};
        if (!t[8] && t < 9'd40 && dx <= {1'b0, w} && yb1 + 9'd3 > hill) begin
            c = (t[2:0] == 3'd7) ? 24'h90a8cc : 24'h12304a;
            shine = 8'd0;
        end
    end

    // hill
    if (yb1 < hill) begin
        depth = hill - yb1;
        c = {8'd136 - depth[7:0], 8'd160 - depth[7:0], 8'd210 - depth[7:0]};
        shine = 8'd0;
    end

    // cabin
    dx = distance(x1, HOUSE_X);
    if (yb1 >= 9'd84 && yb1 < 9'd112 && dx < 10'd64 - {(yb1 - 9'd84), 1'b0}) begin
        c = (yb1 < 9'd87) ? 24'hb8c8e8 : 24'hf0f4ff;            // roof
        shine = 8'd0;
    end else if (x1 >= HOUSE_X + 10'd22 && x1 < HOUSE_X + 10'd36 && yb1 >= 9'd94 && yb1 < 9'd116) begin
        c = (yb1 >= 9'd113) ? 24'hf0f4ff : 24'h6c3428;           // chimney
        shine = 8'd0;
    end else if (yb1 < 9'd84 && yb1 > 9'd44 && dx < 10'd52) begin
        c = (yb1[1:0] == 2'd0) ? 24'h482418 : 24'h6c3a24;
        if (dx >= 10'd18 && dx < 10'd40 && yb1 >= 9'd66 && yb1 < 9'd78) begin
            c = (dx[9:1] == 9'd14 || yb1 == 9'd72) ? 24'h482418 :
                (frame[6:3] == 4'd5) ? 24'hffc048 : 24'hffd060; // windows
        end else if (dx < 10'd10 && yb1 < 9'd76) begin
            c = (dx == 10'd6 && yb1 == 9'd66) ? 24'hffe080 : 24'h902018;    // door
        end
        shine = 8'd0;
    end
    // smoke
    if (yb1 >= 9'd116 && yb1 < 9'd164) begin
        smoke_h = yb1 - 9'd116;
        sw = wave({yb1[5:0], 2'd0} - frame[7:0]);
        lx = HOUSE_X + 10'd29 + {{5{sw[7]}}, sw[7:3]} + {4'd0, smoke_h[8:3]};
        if (distance(x1, lx) < 10'd4 + {4'd0, smoke_h[8:3]}) begin
            c = mix(c, 24'ha0a8c0, smoke_h < 9'd24 ? 3'd2 : 3'd1);
        end
    end

    // ground
    if (yb1 < ground) begin
        depth = ground - yb1;
        c = {8'd226 - {depth[6:0], 1'b0}, 8'd234 - {depth[6:0], 1'b0} + {2'd0, depth[7:2]}, 8'd250 - depth[7:0]};
        lh = hash(x1[9:3], y1[6:0], 2'd3);
        if (lh[5:0] == 6'd9 && x1[2:1] == lh[7:6] && lh[10:8] == frame[6:4]) c = 24'hffffff;
        shine = 8'd0;
    end

    // Christmas tree, four tiers of 32 lines
    dx = distance(x1, TREE_X);
    t = TREE_TOP - yb1;
    if (yb1 <= TREE_TOP && t < 9'd140) begin
        if (t >= 9'd128) begin
            if (dx < 10'd9) begin
                c = x1[2] ? 24'h5a3018 : 24'h482410;
                shine = 8'd0;
            end
        end else begin
            w = 9'd3 + {5'd0, t[6:5], 2'd0} + {4'd0, t[6:5], 3'd0} + {4'd0, t[4:0]} + {6'd0, t[4:2]};
            if (dx < {1'b0, w}) begin
                shine = 8'd0;
                c = (x1 < TREE_X) ? 24'h1c7038 : 24'h145428;
                if (t[4:0] < 5'd5 && t[6:5] != 2'd0) c = 24'h0c3820;
                else if (x1[2] ^ t[1] ^ t[3]) c = c - 24'h041008;
                // snow on the end of the branches
                if (t[4:0] >= 5'd28 + {3'd0, x1[4:3]} || dx + 10'd5 >= {1'b0, w}) c = 24'hdce8fa;
                // lights, in rows of 10 or 11 lines
                ly = {4'd0, t[4:0]};
                on = (ly < 9'd16) ? 3'd0 : 3'd1;
                lx = x1 + (on[0] ? 10'd12 : 10'd0) + {5'd0, t[6:5], 3'd0};
                ly = distance({6'd0, t[3:0]}, 10'd9);
                lh = hash({2'd0, lx[9:5], 1'b0} >> 1, {3'd0, t[6:4], 1'b1}, 2'd1);
                dx = distance({5'd0, lx[4:0]}, 10'd16);
                w = 9'd3 + {5'd0, t[6:5], 2'd0} + {4'd0, t[6:5], 3'd0} + (on[0] ? 9'd31 : 9'd11);
                if (dx[9:1] + ly < 9'd4 && !(on[0] && t[3:0] > 4'd11) &&
                    distance(x1 + 10'd16 - {5'd0, lx[4:0]}, TREE_X) + 10'd9 < {1'b0, w}) begin
                    case (lh[3:2])
                        2'd0: c = 24'hff3020;
                        2'd1: c = 24'hffc820;
                        2'd2: c = 24'h40a0ff;
                        default: c = 24'hff60d0;
                    endcase
                    if (lh[7:5] == frame[7:5] || lh[7:5] == frame[7:5] + 3'd4) c = mix(c, 24'h101820, 3'd2);
                    else if (dx[9:1] + ly < 9'd2) c = mix(c, 24'hffffff, 3'd2);
                end
            end
        end
    end
    // star at the top
    dx = distance(x1, TREE_X);
    ly = distance({1'b0, yb1}, {1'b0, TREE_TOP});
    if (dx < 10'd22 && ly < 9'd11 && dx[9:1] * ly < 18'd8 + {17'd0, frame[4]}) begin
        c = (dx[9:1] + ly < 9'd4) ? 24'hfffce0 : 24'hffd030;
        shine = 8'd0;
    end

    // presents
    if (yb1 >= 9'd26 && yb1 < 9'd42 && x1 >= 10'd126 && x1 < 10'd156) begin
        c = (distance(x1, 10'd141) < 10'd3 || yb1 == 9'd34) ? 24'hffd040 : 24'hc81828;
        shine = 8'd0;
    end
    if (yb1 >= 9'd22 && yb1 < 9'd33 && x1 >= 10'd152 && x1 < 10'd178) begin
        c = (distance(x1, 10'd165) < 10'd3 || yb1 == 9'd27) ? 24'hf0f0ff : 24'h2050c0;
        shine = 8'd0;
    end

    // a Calypso board: pins, FPGA and the row of LEDs
    bx = x1 - BOARD_X;
    if (yb1 >= 9'd18 && yb1 < 9'd40 && bx < 10'd64) begin
        c = 24'h087868;
        if (yb1 < 9'd20 || yb1 >= 9'd38) c = bx[1] ? 24'he8c050 : 24'h065c50;
        else if (bx >= 10'd22 && bx < 10'd46 && yb1 >= 9'd22 && yb1 < 9'd33) begin
            c = 24'h181c24;
            if (bx >= 10'd30 && bx < 10'd38 && yb1 >= 9'd25 && yb1 < 9'd30 &&
                (bx < 10'd33 || yb1 == 9'd25 || yb1 == 9'd29)) c = 24'he20011;
        end else if (yb1 >= 9'd34 && yb1 < 9'd37 && bx >= 10'd16 && bx < 10'd48 && bx[1:0] != 2'd0) begin
            c = (bx[4:2] - 3'd4 == (frame[6] ? ~frame[5:3] : frame[5:3])) ? 24'hff4030 : 24'h501818;
        end else if (bx < 10'd12 && yb1 >= 9'd25 && yb1 < 9'd31) c = 24'hb8c0cc;
        else if (bx >= 10'd51 && bx < 10'd59 && yb1 >= 9'd23 && yb1 < 9'd31) c = 24'h202830;
        else if (bx[3:0] == 4'd13 || (yb1 == 9'd21 && bx[5:4] != 2'd1)) c = 24'h18a088;
        shine = 8'd0;
    end

    scene <= c;
    glow <= shine;
    fine <= {x1[1] ^ y1[0], y1[0]};
end

// ---- stage 3: the snow in front ----
always @(posedge clk) begin
    reg [23:0] c;
    c = add(scene, glow + {6'd0, fine});    // a finer pattern below the 2x2 dither of the output
    c = mix(c, 24'hd8e0f8, snow_a2);
    c = mix(c, 24'he8f0ff, snow_b2);
    c = mix(c, 24'hffffff, snow_c2);
    c = mix(c, 24'hffffff, snow_d2);
    {r, g, b} <= c;
end

endmodule
