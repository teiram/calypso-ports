// Sounds of two Shugart SA800 drives. The emulated heads move at once, here they follow at the
// pace of the real ones. Steps and head solenoids strike eight resonances, computed one after
// the other for each sample; the disk brushes its jacket while it turns.

module drive_sound #(
    parameter CLK_HZ = 36_000_000
) (
    input clk,
    input reset,
    input enable,
    input motor,

    input [1:0] ready,
    input [1:0] busy,
    input [7:0] track_0,
    input [7:0] track_1,

    output reg signed [15:0] audio
);

    localparam RATE = 48_000;
    localparam STEP_TIME = 9'd384; // 8 ms
    localparam UNLOAD_TIME = 17'd120_000; // 15 turns, as the WD1793

    /////////////////  SAMPLES  /////////////////

    reg [9:0] cnt;
    wire tick = cnt == CLK_HZ/RATE - 1;

    always @(posedge clk)
        cnt <= reset | tick ? 10'd0 : cnt + 10'd1;

    /////////////////  MECHANICS  /////////////////

    reg [7:0] head[2];
    reg [8:0] step_cnt[2];
    reg [1:0] settle;
    reg [1:0] loaded;
    reg [16:0] idle[2];
    reg [1:0] active;

    reg strike_step;
    reg strike_settle;
    reg strike_load;
    reg strike_unload;
    wire [1:0] moving = {head[1] != track_1, head[0] != track_0};

    integer d;
    always @(posedge clk) begin
        active <= active | busy;
        if (tick) begin
            strike_step <= 1'b0;
            strike_settle <= 1'b0;
            strike_load <= 1'b0;
            strike_unload <= 1'b0;
            active <= busy;

            for (d = 0; d < 2; d = d + 1) begin
                if (|step_cnt[d]) begin
                    step_cnt[d] <= step_cnt[d] - 9'd1;
                end else if (moving[d]) begin
                    head[d] <= head[d] < (d == 1 ? track_1 : track_0) ? head[d] + 8'd1 : head[d] - 8'd1;
                    step_cnt[d] <= STEP_TIME;
                    settle[d] <= 1'b1;
                    strike_step <= 1'b1;
                end else if (settle[d]) begin
                    settle[d] <= 1'b0;
                    strike_settle <= 1'b1;
                end

                if (active[d] & ready[d]) begin
                    idle[d] <= UNLOAD_TIME;
                    if (~loaded[d])
                        strike_load <= 1'b1;
                    loaded[d] <= 1'b1;
                end else if (|idle[d]) begin
                    idle[d] <= idle[d] - 17'd1;
                end else if (loaded[d]) begin
                    loaded[d] <= 1'b0;
                    strike_unload <= 1'b1;
                end
            end
        end

        if (reset) begin
            settle <= 2'b00;
            loaded <= 2'b00;
            active <= 2'b00;
            {strike_step, strike_settle, strike_load, strike_unload} <= 4'd0;
            for (d = 0; d < 2; d = d + 1) begin
                head[d] <= 8'd0;
                step_cnt[d] <= 9'd0;
                idle[d] <= 17'd0;
            end
        end
    end

    /////////////////  RESONANCES  /////////////////

    reg [2:0] mode;
    reg signed [21:0] coef_a;
    reg signed [21:0] coef_b;
    reg signed [25:0] hit_step;
    reg signed [25:0] hit_load;
    reg signed [25:0] hit_unload;

    // y = a y1 - b y2 + strike, with 20 bits of fraction in the coefficients
    always @(*)
        case (mode)
            3'd0: begin // 58 Hz, 80 ms
                coef_a = 22'd2096546;
                coef_b = 22'd1048030;
                hit_step = 26'd5095;
                hit_load = 26'd127374;
                hit_unload = 26'd95531;
            end
            3'd1: begin // 105 Hz, 55 ms
                coef_a = 22'd2096160;
                coef_b = 22'd1047782;
                hit_step = 26'd27670;
                hit_load = 26'd219057;
                hit_unload = 26'd161411;
            end
            3'd2: begin // 190 Hz, 32 ms
                coef_a = 22'd2095139;
                coef_b = 22'd1047212;
                hit_step = 26'd146028;
                hit_load = 26'd250333;
                hit_unload = 26'd187750;
            end
            3'd3: begin // 430 Hz, 18 ms
                coef_a = 22'd2091409;
                coef_b = 22'd1046152;
                hit_step = 26'd755071;
                hit_load = 26'd283152;
                hit_unload = 26'd188768;
            end
            3'd4: begin // 880 Hz, 10 ms
                coef_a = 22'd2078918;
                coef_b = 22'd1044216;
                hit_step = 26'd1928325;
                hit_load = 26'd424232;
                hit_unload = 26'd231399;
            end
            3'd5: begin // 1650 Hz, 6 ms
                coef_a = 22'd2041326;
                coef_b = 22'd1041319;
                hit_step = 26'd2516858;
                hit_load = 26'd791012;
                hit_unload = 26'd287641;
            end
            3'd6: begin // 2900 Hz, 4 ms
                coef_a = 22'd1937736;
                coef_b = 22'd1037710;
                hit_step = 26'd2797615;
                hit_load = 26'd932538;
                hit_unload = 26'd248677;
            end
            3'd7: begin // 4600 Hz, 2.5 ms
                coef_a = 22'd1713975;
                coef_b = 22'd1031245;
                hit_step = 26'd2375680;
                hit_load = 26'd570163;
                hit_unload = 26'd190054;
            end
        endcase

    reg signed [29:0] y1[8];
    reg signed [29:0] y2[8];
    reg signed [29:0] op_y;
    reg signed [21:0] op_c;
    reg signed [51:0] product;
    reg signed [51:0] acc;
    reg signed [29:0] sum;
    reg signed [25:0] strike;
    reg [3:0] phase;
    reg running;

    wire signed [51:0] rounded = acc + 52'sd524288;
    wire signed [29:0] y = rounded[49:20] + {{4{strike[25]}}, strike};

    integer m;
    always @(posedge clk) begin
        product <= op_y * op_c;
        if (tick) begin
            running <= 1'b1;
            mode <= 3'd0;
            phase <= 4'd0;
            sum <= 30'sd0;
        end else if (running) begin
            phase <= phase + 4'd1;
            case (phase)
                4'd0: begin
                    op_y <= y1[mode];
                    op_c <= coef_a;
                end
                4'd4: begin
                    acc <= product;
                    op_y <= y2[mode];
                    op_c <= coef_b;
                end
                4'd8: begin
                    acc <= acc - product;
                    strike <= (strike_load ? hit_load : 26'sd0) + (strike_unload ? hit_unload : 26'sd0) +
                        (strike_step ? hit_step : strike_settle ? hit_step >>> 1 : 26'sd0);
                end
                4'd12: begin
                    y2[mode] <= y1[mode];
                    y1[mode] <= y;
                    sum <= sum + y;
                end
                4'd15: begin
                    mode <= mode + 3'd1;
                    if (&mode)
                        running <= 1'b0;
                end
                default: ;
            endcase
        end
        if (reset)
            for (m = 0; m < 8; m = m + 1) begin
                y1[m] <= 30'sd0;
                y2[m] <= 30'sd0;
            end
    end

    /////////////////  NOISE  /////////////////

    reg [22:0] lfsr;
    reg signed [17:0] slow_1;
    reg signed [17:0] slow_2;
    reg [13:0] burst;
    reg [12:0] turn; // 8000 samples, 360 rpm
    reg [8:0] hum_cnt; // 120 Hz
    reg signed [8:0] gain;
    reg signed [17:0] brush;

    wire signed [17:0] noise = {{2{lfsr[22]}}, lfsr[22:7]};
    wire [11:0] half_turn = turn < 13'd4000 ? turn[11:0] : 12'd4000 - (turn - 13'd4000);
    wire signed [9:0] hum = hum_cnt < 9'd200 ? $signed({1'b0, hum_cnt}) - 10'sd100 : 10'sd300 - $signed({1'b0, hum_cnt});
    wire signed [17:0] band = slow_1 - slow_2;
    reg signed [26:0] brushed;
    reg signed [32:0] crackle;

    always @(posedge clk) begin
        gain <= 9'sd150 + {2'b00, half_turn[11:5]};
        brushed <= band * gain;
        crackle <= noise * $signed({1'b0, burst});
        if (tick) begin
            // 8 new bits at each sample
            lfsr <= {lfsr[14:0], lfsr[22:15] ^ lfsr[17:10]};
            slow_1 <= slow_1 + ((noise - slow_1) >>> 3);
            slow_2 <= slow_2 + ((slow_1 - slow_2) >>> 6);
            turn <= turn == 13'd7999 ? 13'd0 : turn + 13'd1;
            hum_cnt <= hum_cnt == 9'd399 ? 9'd0 : hum_cnt + 9'd1;
            if (strike_load)
                burst <= 14'd9000;
            else if (strike_step | strike_unload)
                burst <= 14'd6000;
            else
                burst <= burst - (burst >> 6);
        end
        if (reset) begin
            lfsr <= 23'h2aaaaa;
            slow_1 <= 18'sd0;
            slow_2 <= 18'sd0;
            burst <= 14'd0;
            turn <= 13'd0;
            hum_cnt <= 9'd0;
        end
    end

    /////////////////  MIX  /////////////////

    wire signed [17:0] struck = sum[29:12];
    wire signed [17:0] hiss = crackle[32:15];
    wire signed [17:0] spin = motor & |ready ? (brushed >>> 12) + (hum >>> 1) : 18'sd0;

    reg signed [19:0] mix;

    always @(posedge clk) begin
        mix <= struck + (struck >>> 1) + (hiss >>> 2) + spin;
        if (tick)
            audio <= ~enable ? 16'sd0 : mix > 20'sd32767 ? 16'sd32767 : mix < -20'sd32768 ? -16'sd32768 : mix[15:0];
    end

endmodule
