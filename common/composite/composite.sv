// Composite video for the RCA output, in PAL, NTSC or monochrome, from a picture of 15 kHz. It works
// with any clock from about 25 MHz: the color carrier comes from a phase accumulator.
//
// It goes after mist_video, with scandoubler_disable = 1, no_csync = 0 and ypbpr = 0, so the OSD is
// also in the picture. The pins are the ones of the VGA output:
//   csync VGA_HS, lum[0] VGA_G[0], lum[1] VGA_G[1], lum[2] VGA_B[0], lum[3] VGA_B[1]
//
// The five pins go through resistors to the base of a transistor, and from it through 33 ohm to the
// television, that gets 0.08 V for each step of lum[0]. The others are 2.13, 4.55, 8.33 and 12.35
// (csync) steps. The sync is with all of them at 0, black at 9.75 steps (the transistor needs almost
// 6 to start) and white 8.75 over it: 0.3 V and 0.7 V. The error of each step goes to the next one,
// so that the television, that filters it, sees many more levels.

module composite #(
    parameter CLK_HZ = 28_000_000,
    parameter BITS = 4 // of each color
) (
    input clk,
    input ntsc,
    input mono,
    input trap, // less false colors in the text, and a bit less sharp

    input [BITS-1:0] r,
    input [BITS-1:0] g,
    input [BITS-1:0] b,
    input cs_n, // composite sync
    input hs, // horizontal sync of the core, in any polarity, also during the vertical one

    output reg csync,
    output reg [3:0] lum
);

    localparam real STEP = 4294967296.0/CLK_HZ;
    localparam [31:0] PAL_STEP = 4433618.75*STEP;
    localparam [31:0] NTSC_STEP = 3579545.45*STEP;
    // the burst, from the start of the sync
    localparam [12:0] PAL_BURST = CLK_HZ/1000*56/10000;
    localparam [12:0] PAL_BURST_END = CLK_HZ/1000*785/100000;
    localparam [12:0] NTSC_BURST = CLK_HZ/1000*53/10000;
    localparam [12:0] NTSC_BURST_END = CLK_HZ/1000*781/100000;
    // the colors have about 1.3 MHz: a filter of 2^SMOOTH clocks, the brightness waits for it
    localparam SMOOTH = CLK_HZ > 90_000_000 ? 4 : CLK_HZ > 45_000_000 ? 3 : 2;
    localparam DELAY = (1 << SMOOTH) + 3;
    // The trap: the brightness with itself half a turn of the carrier later, so what there is at that
    // frequency disappears, and a bit less of the ones before and after, to keep the detail
    localparam PAL_HALF = (CLK_HZ + 4_433_619)/8_867_238;
    localparam NTSC_HALF = (CLK_HZ + 3_579_545)/7_159_091;
    // the center in the line of delays, and what the color has to wait for it
    localparam CENTER = NTSC_HALF + NTSC_HALF/2 > DELAY - 4 ? NTSC_HALF + NTSC_HALF/2 : DELAY - 4;
    localparam MORE = CENTER - (DELAY - 4);
    localparam WAIT = CENTER + 2*NTSC_HALF + 1;

    /////////////////  BRIGHTNESS AND COLOR  /////////////////

    function [7:0] full(input [BITS-1:0] c);
        integer i;
        for (i = 0; i < 8; i = i + 1)
            full[7-i] = c[BITS-1-i%BITS];
    endfunction

    reg [7:0] r_1;
    reg [7:0] g_1;
    reg [7:0] b_1;
    reg [7:0] r_2;
    reg [7:0] b_2;
    reg [7:0] r_3;
    reg [7:0] b_3;
    reg [7:0] r_4;
    reg [7:0] b_4;
    (* multstyle = "dsp" *) reg [15:0] y_r;
    (* multstyle = "dsp" *) reg [15:0] y_g;
    (* multstyle = "dsp" *) reg [15:0] y_b;
    reg [15:0] y_rb;
    reg [15:0] y_g2;
    reg [7:0] y;
    reg signed [8:0] by;
    reg signed [8:0] ry;
    reg signed [8:0] u;
    reg signed [8:0] v;

    always @(posedge clk) begin
        r_1 <= full(r);
        g_1 <= full(g);
        b_1 <= full(b);

        // Y = 0.299 R + 0.587 G + 0.114 B
        {r_2, b_2} <= {r_1, b_1};
        y_r <= r_1*8'd77;
        y_g <= g_1*8'd150;
        y_b <= b_1*8'd29;

        {r_3, b_3} <= {r_2, b_2};
        y_rb <= y_r + y_b;
        y_g2 <= y_g + 16'd128;

        {r_4, b_4} <= {r_3, b_3};
        y <= (y_rb + y_g2) >> 8;

        by <= $signed({1'b0, b_4}) - $signed({1'b0, y});
        ry <= $signed({1'b0, r_4}) - $signed({1'b0, y});

        // U = 0.492 (B - Y), V = 0.877 (R - Y)
        u <= by >>> 1;
        v <= ry - (ry >>> 3);
    end

    /////////////////  SYNC AND BURST  /////////////////

    reg cs_1;
    reg cs_2;
    reg [12:0] h; // from the start of the sync
    reg burst;
    // V has the other sign in the odd lines of PAL. It has to change in every line, also in the
    // vertical sync, where cs_n gives one time more or less: a television with a tube counts the
    // lines by itself and needs some of them to find the right ones again
    reg odd;
    reg [2:0] hs_1;
    wire [12:0] burst_start = ntsc ? NTSC_BURST : PAL_BURST;
    wire [12:0] burst_end = ntsc ? NTSC_BURST_END : PAL_BURST_END;

    initial odd = 1'b0;

    always @(posedge clk) begin
        cs_1 <= cs_n;
        cs_2 <= cs_1;
        if (cs_2 & ~cs_1 & h[12:4] > (PAL_BURST_END >> 4)) begin
            h <= 13'd0;
        end else if (~&h) begin
            h <= h + 13'd1;
        end
        hs_1 <= {hs_1[1:0], hs};
        if (hs_1[1] & ~hs_1[2])
            odd <= ~odd;
        // not in the vertical sync
        burst <= h >= burst_start & h < burst_end & cs_2;
    end

    /////////////////  FILTER OF THE COLOR  /////////////////

    reg signed [8+SMOOTH:0] u_sum;
    reg signed [8+SMOOTH:0] v_sum;
    wire signed [8:0] u_low = u_sum[8+SMOOTH:SMOOTH];
    wire signed [8:0] v_low = v_sum[8+SMOOTH:SMOOTH];
    // 0.15 V each way: with U and V in PAL, only U in NTSC
    wire signed [8:0] u_new = burst ? (ntsc ? -9'sd52 : -9'sd37) : u;
    wire signed [8:0] v_new = burst ? (ntsc ? 9'sd0 : 9'sd37) : v;

    (* altera_attribute = "-name AUTO_SHIFT_REGISTER_RECOGNITION OFF" *) reg signed [17:0] uv_late[MORE+3];
    wire signed [8:0] u_in = uv_late[MORE+2][17:9];
    wire signed [8:0] v_in = uv_late[MORE+2][8:0];
    integer j;

    always @(posedge clk) begin
        uv_late[0] <= {u_new, v_new};
        for (j = 1; j < MORE + 3; j = j + 1)
            uv_late[j] <= uv_late[j-1];
    end

    initial {u_sum, v_sum} = 0;

    always @(posedge clk) begin
        u_sum <= u_sum + u_in - u_low;
        v_sum <= v_sum + v_in - v_low;
    end

    // sync and brightness, late as the color
    (* altera_attribute = "-name AUTO_SHIFT_REGISTER_RECOGNITION OFF" *) reg [8:0] late[WAIT];
    reg [7:0] tap_1;
    reg [7:0] tap_2;
    reg [7:0] tap_3;
    reg [7:0] tap_4;
    reg [8:0] inner;
    reg [8:0] outer;
    reg signed [12:0] y_sum;
    reg signed [9:0] y_late; // a bit over white and under black in the edges
    reg [2:0] sync_late;
    wire on = trap & ~mono;
    integer k;

    localparam PAL_1 = CENTER - PAL_HALF/2 - PAL_HALF;
    localparam NTSC_1 = CENTER - NTSC_HALF/2 - NTSC_HALF;

    always @(posedge clk) begin
        late[0] <= {cs_2, y};
        for (k = 1; k < WAIT; k = k + 1)
            late[k] <= late[k-1];

        tap_1 <= ~on ? late[CENTER][7:0] : ntsc ? late[NTSC_1][7:0] : late[PAL_1][7:0];
        tap_2 <= ~on ? late[CENTER][7:0] : ntsc ? late[NTSC_1+NTSC_HALF][7:0] : late[PAL_1+PAL_HALF][7:0];
        tap_3 <= ~on ? late[CENTER][7:0] : ntsc ? late[NTSC_1+2*NTSC_HALF][7:0] : late[PAL_1+2*PAL_HALF][7:0];
        tap_4 <= ~on ? late[CENTER][7:0] : ntsc ? late[NTSC_1+3*NTSC_HALF][7:0] : late[PAL_1+3*PAL_HALF][7:0];
        inner <= {1'b0, tap_2} + {1'b0, tap_3};
        outer <= {1'b0, tap_1} + {1'b0, tap_4};
        // 5/8 of the inner ones less 1/8 of the outer ones
        y_sum <= $signed({1'b0, inner, 2'b00}) + $signed({3'b000, inner}) - $signed({3'b000, outer});
        y_late <= (y_sum + 13'sd4) >>> 3;
        sync_late <= {sync_late[1:0], ~late[CENTER][8]};
    end

    /////////////////  CARRIER  /////////////////

    // a quarter of a sine, 0 to 127
    function [6:0] quarter(input [4:0] i);
        case (i)
            5'd0: quarter = 7'd3;
            5'd1: quarter = 7'd9;
            5'd2: quarter = 7'd16;
            5'd3: quarter = 7'd22;
            5'd4: quarter = 7'd28;
            5'd5: quarter = 7'd34;
            5'd6: quarter = 7'd40;
            5'd7: quarter = 7'd46;
            5'd8: quarter = 7'd51;
            5'd9: quarter = 7'd57;
            5'd10: quarter = 7'd63;
            5'd11: quarter = 7'd68;
            5'd12: quarter = 7'd73;
            5'd13: quarter = 7'd78;
            5'd14: quarter = 7'd83;
            5'd15: quarter = 7'd88;
            5'd16: quarter = 7'd92;
            5'd17: quarter = 7'd96;
            5'd18: quarter = 7'd100;
            5'd19: quarter = 7'd104;
            5'd20: quarter = 7'd107;
            5'd21: quarter = 7'd110;
            5'd22: quarter = 7'd113;
            5'd23: quarter = 7'd116;
            5'd24: quarter = 7'd118;
            5'd25: quarter = 7'd120;
            5'd26: quarter = 7'd122;
            5'd27: quarter = 7'd124;
            5'd28: quarter = 7'd125;
            5'd29: quarter = 7'd126;
            5'd30: quarter = 7'd127;
            default: quarter = 7'd127;
        endcase
    endfunction

    reg [31:0] phase;
    reg [6:0] sin_size;
    reg [6:0] cos_size;
    reg sin_neg;
    reg cos_neg;
    reg signed [7:0] sin;
    reg signed [7:0] cos;
    reg signed [8:0] u_1;
    reg signed [8:0] v_1;
    reg signed [16:0] u_out;
    reg signed [16:0] v_out;
    reg signed [9:0] c;

    initial phase = 32'd0;

    always @(posedge clk) begin
        phase <= phase + (ntsc ? NTSC_STEP : PAL_STEP);
        sin_size <= quarter(phase[30] ? ~phase[29:25] : phase[29:25]);
        cos_size <= quarter(phase[30] ? phase[29:25] : ~phase[29:25]);
        sin_neg <= phase[31];
        cos_neg <= phase[31] ^ phase[30] ^ (odd & ~ntsc);
        sin <= sin_neg ? -$signed({1'b0, sin_size}) : $signed({1'b0, sin_size});
        cos <= cos_neg ? -$signed({1'b0, cos_size}) : $signed({1'b0, cos_size});
        u_1 <= u_low;
        v_1 <= v_low;
        u_out <= u_1*sin;
        v_out <= v_1*cos;
        c <= mono ? 10'sd0 : (u_out >>> 7) + (v_out >>> 7);
    end

    /////////////////  LEVELS  /////////////////

    // In steps of lum[0], with 5 more bits
    localparam signed [11:0] BLACK = 12'sd312;
    localparam [9:0] CSYNC_STEPS = 10'd395;

    // What the resistors give over 1, 2, 4 and 8 steps, for each quarter of a step
    (* ramstyle = "logic" *) reg [5:0] excess[64];
    integer q;
    integer n;

    function integer steps(input integer i); // 32 for each one
        steps = (i & 1)*32 + ((i >> 1) & 1)*68 + ((i >> 2) & 1)*145 + ((i >> 3) & 1)*267;
    endfunction

    initial begin
        for (q = 0; q < 64; q = q + 1) begin
            excess[q] = 6'd0;
            for (n = 0; n < 15; n = n + 1)
                if (q*8 + 4 >= steps(n) && q*8 + 4 < steps(n + 1))
                    excess[q] = q*8 + 4 - n*32 - (q*8 + 4 - steps(n))*32/(steps(n + 1) - steps(n));
        end
    end

    reg [3:0] sync;
    reg signed [10:0] video;
    reg signed [11:0] level;
    reg signed [11:0] total;
    reg [8:0] part;
    reg [8:0] rest;
    reg [4:0] error;
    reg csync_1;
    reg csync_2;
    wire high = total[9] | (&total[8:7] & |total[6:5]); // from 13 steps, with csync
    wire [9:0] over = total[9:0] - CSYNC_STEPS;
    wire [9:0] sum = {1'b0, rest} + {5'd0, error};

    initial error = 5'd0;

    always @(posedge clk) begin
        video <= y_late + c;
        sync <= {sync[2:0], sync_late[2]};

        // 8.75*32/256
        level <= video + (video >>> 4) + (video >>> 5);
        total <= level + BLACK;

        csync_1 <= ~sync[2] & ~total[11] & high;
        if (sync[2] | total[11])
            part <= 9'd0;
        else if (high)
            part <= over > 10'd479 ? 9'd479 : over[8:0];
        else
            part <= total[8:0];

        csync_2 <= csync_1;
        rest <= part - excess[part[8:3]];

        csync <= csync_2;
        error <= sync[3] ? 5'd0 : sum[4:0];
        lum <= sum[9] ? 4'd15 : sum[8:5];
    end

endmodule
