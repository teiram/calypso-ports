//============================================================================
//  SN76477 sound generator, as wired in the Interact Home Computer
//
//  The chip is analog, its resistors and capacitors are switched by the upper
//  bits of the registers at 2000H-2003H and 2800H-2803H. The frequencies and
//  times come from the Interact technical documentation and the sound test in
//  the service manual. All the timings are for a clock of 14.382 MHz.
//
//  2000H  D7 attack/decay capacitor (0.5, 1.5 uF)  D6 attack resistor (3.9K, 180K)
//  2001H  D7 SLF capacitor (0.1, 1.1 uF)           D6 SLF resistor (37K, 180K)
//  2002H  D7 not used                              D6 VCO resistor (12K, 330K)
//  2003H  D7 noise filter cap. (390 pF, 10 nF)     D6 decay resistor (142K, 680K)
//  2800H  D7 noise filter resistor (77K, 330K)     D6 VCO control (external, SLF)
//  2801H  D7 half volume                           D6 begin decay of the one shot
//  2802H  D7 envelope select 1                     D6 inhibit
//  2803H  D7 envelope select 2                     D6 VCO external control (f+, f-)
//  3000H  D2-D0 mixer
//============================================================================

module sn76477(
    input clk,
    input reset,
    input [1:0] reg_a[4],
    input [1:0] reg_b[4],
    input [2:0] mixer_ctl,
    output reg signed [15:0] audio
);

wire attack_cap = reg_a[0][1];
wire attack_res = reg_a[0][0];
wire slf_cap = reg_a[1][1];
wire slf_res = reg_a[1][0];
wire vco_res = reg_a[2][0];
wire noise_cap = reg_a[3][1];
wire decay_res = reg_a[3][0];
wire noise_res = reg_b[0][1];
wire vco_slf = reg_b[0][0];
wire half_volume = reg_b[1][1];
wire begin_decay = reg_b[1][0];
wire inhibit = reg_b[2][0];
wire [1:0] envelope_sel = {reg_b[3][1], reg_b[2][1]};
wire vco_low = reg_b[3][0];

/////////////////  Super low frequency oscillator  //////////////////
// A triangle of 2046 steps, its direction is the square output

reg [11:0] slf_step;
reg [11:0] slf_cnt;
reg [9:0] slf_tri;
reg slf;

always @(*)
begin
    case ({slf_cap, slf_res})
        2'b00: slf_step = 12'd41;      // 173 Hz
        2'b01: slf_step = 12'd198;     // 35 Hz
        2'b10: slf_step = 12'd447;     // 16 Hz
        2'b11: slf_step = 12'd2176;    // 3.2 Hz
    endcase
end

always @(posedge clk)
begin
    if (reset)
    begin
        slf_cnt <= 12'd0;
        slf_tri <= 10'd0;
        slf <= 1'b1;
    end
    else if (slf_cnt >= slf_step - 12'd1)
    begin
        slf_cnt <= 12'd0;
        slf_tri <= slf ? slf_tri + 10'd1 : slf_tri - 10'd1;
        if (slf && slf_tri == 10'd1022) slf <= 1'b0;
        if (!slf && slf_tri == 10'd1) slf <= 1'b1;
    end
    else slf_cnt <= slf_cnt + 12'd1;
end

/////////////////  Voltage controlled oscillator  //////////////////
// Half period from 674 clocks (10667 Hz) to 8989 (800 Hz, the tone of the sound
// test). With the 330K resistor everything is 27.5 times slower.

reg [5:0] vco_div;
reg vco_ce;
reg [13:0] vco_half;
reg [13:0] vco_cnt;
reg [1:0] vco;
wire [23:0] vco_sweep = slf_tri * 14'd8323;

always @(posedge clk)
begin
    vco_ce <= !vco_res;
    vco_div <= vco_div + 6'd2;
    if (vco_div >= 6'd53)
    begin
        vco_div <= vco_div - 6'd53;
        vco_ce <= 1'b1;
    end

    if (vco_slf) vco_half <= 14'd674 + vco_sweep[23:10];
    else vco_half <= vco_low ? 14'd8989 : 14'd674;

    if (reset)
    begin
        vco_cnt <= 14'd0;
        vco <= 2'd0;
    end
    else if (vco_ce)
    begin
        if (vco_cnt >= vco_half - 14'd1)
        begin
            vco_cnt <= 14'd0;
            vco <= vco + 2'd1;
        end
        else vco_cnt <= vco_cnt + 14'd1;
    end
end

/////////////////  Noise  //////////////////
// Pseudo random bits at 25 kHz through the RC filter: a ramp that follows the bits
// and a comparator with hysteresis

reg [9:0] noise_cnt;
reg [16:0] lfsr;
reg [8:0] ramp_step;
reg [8:0] ramp_cnt;
reg [5:0] ramp;
reg noise;

always @(*)
begin
    case ({noise_cap, noise_res})
        2'b00: ramp_step = 9'd3;       // 42.6 kHz, white noise
        2'b01: ramp_step = 9'd11;      // 9.9 kHz
        2'b10: ramp_step = 9'd68;      // 1.7 kHz
        2'b11: ramp_step = 9'd290;     // 390 Hz
    endcase
end

always @(posedge clk)
begin
    if (reset)
    begin
        noise_cnt <= 10'd0;
        lfsr <= 17'd1;
        ramp_cnt <= 9'd0;
        ramp <= 6'd0;
        noise <= 1'b0;
    end
    else
    begin
        noise_cnt <= noise_cnt + 10'd1;
        if (noise_cnt == 10'd574)
        begin
            noise_cnt <= 10'd0;
            lfsr <= {lfsr[15:0], lfsr[16] ^ lfsr[13]};
        end

        ramp_cnt <= ramp_cnt + 9'd1;
        if (ramp_cnt >= ramp_step - 9'd1)
        begin
            ramp_cnt <= 9'd0;
            if (lfsr[0] && ramp != 6'd63) ramp <= ramp + 6'd1;
            if (!lfsr[0] && ramp != 6'd0) ramp <= ramp - 6'd1;
        end

        if (ramp > 6'd40) noise <= 1'b1;
        if (ramp < 6'd23) noise <= 1'b0;
    end
end

/////////////////  Mixer  //////////////////

reg mix;

always @(*)
begin
    case (mixer_ctl)
        3'b000: mix = vco[0];
        3'b001: mix = noise;
        3'b010: mix = slf & noise;
        3'b011: mix = slf & vco[0];
        3'b100: mix = slf;
        3'b101: mix = vco[0] & noise;
        3'b110: mix = slf & vco[0] & noise;
        3'b111: mix = 1'b0;            // Tape audio
    endcase
end

/////////////////  Envelope  //////////////////
// The one shot starts when the inhibit is released and lasts until the program
// asks for the decay, 10 seconds at most

reg inhibit_last;
reg [27:0] shot_cnt;
wire one_shot = (shot_cnt != 28'd0);
reg gate;

always @(posedge clk)
begin
    inhibit_last <= inhibit;
    if (reset || inhibit || begin_decay) shot_cnt <= 28'd0;
    else if (inhibit_last) shot_cnt <= 28'd143_823_530;
    else if (one_shot) shot_cnt <= shot_cnt - 28'd1;
end

always @(*)
begin
    case (envelope_sel)
        2'b00: gate = vco[0];
        2'b01: gate = one_shot;
        2'b10: gate = 1'b1;            // Mixer only
        2'b11: gate = &vco;            // VCO with alternating cycles
    endcase
end

// Clocks for each of the 1023 steps of the envelope
reg [13:0] attack_step;
reg [13:0] decay_step;
reg [13:0] env_cnt;
reg [9:0] env;

always @(*)
begin
    case ({attack_cap, attack_res})
        2'b00: attack_step = 14'd27;        // 1.95 ms
        2'b01: attack_step = 14'd1265;      // 90 ms
        2'b10: attack_step = 14'd82;        // 5.85 ms
        2'b11: attack_step = 14'd3796;      // 270 ms
    endcase
    case ({attack_cap, decay_res})
        2'b00: decay_step = 14'd998;       // 71 ms
        2'b01: decay_step = 14'd4780;      // 340 ms
        2'b10: decay_step = 14'd2995;      // 213 ms
        2'b11: decay_step = 14'd14340;     // 1020 ms
    endcase
end

always @(posedge clk)
begin
    env_cnt <= env_cnt + 14'd1;
    if (reset)
    begin
        env_cnt <= 14'd0;
        env <= 10'd0;
    end
    else if (gate && env_cnt >= attack_step - 14'd1)
    begin
        env_cnt <= 14'd0;
        if (env != 10'd1023) env <= env + 10'd1;
    end
    else if (!gate && env_cnt >= decay_step - 14'd1)
    begin
        env_cnt <= 14'd0;
        if (env != 10'd0) env <= env - 10'd1;
    end
end

/////////////////  Output  //////////////////

wire [15:0] level = half_volume ? {3'd0, env, 3'd0} : {2'd0, env, 4'd0};

always @(posedge clk)
begin
    if (inhibit || mixer_ctl == 3'b111) audio <= 16'd0;
    else audio <= mix ? level : -level;
end

endmodule
