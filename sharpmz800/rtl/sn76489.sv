// SN76489AN

module sn76489(
    input clk,
    input cen, // the clock of the chip
    input reset,

    input wr, // one clock
    input [7:0] din,

    output reg [13:0] sound
);

    reg [2:0] sel;
    reg [9:0] tone[3];
    reg [3:0] vol[4];
    reg [2:0] noise;
    reg noise_start;

    integer i;
    wire [2:0] target = din[7] ? din[6:4] : sel;

    always @(posedge clk) begin
        noise_start <= 1'b0;
        if (reset) begin
            sel <= 3'd0;
            noise <= 3'd0;
            for (i = 0; i < 3; i = i + 1)
                tone[i] <= 10'd0;
            for (i = 0; i < 4; i = i + 1)
                vol[i] <= 4'hf;
        end else if (wr) begin
            if (din[7])
                sel <= din[6:4];
            if (target[0]) begin
                vol[target[2:1]] <= din[3:0];
            end else if (target == 3'd6) begin
                noise <= din[2:0];
                noise_start <= 1'b1;
            end else if (din[7]) begin
                tone[target[2:1]][3:0] <= din[3:0];
            end else begin
                tone[target[2:1]][9:4] <= din[5:0];
            end
        end
    end

    reg [3:0] div;
    reg [9:0] cnt[3];
    reg [2:0] square;
    reg [5:0] noise_cnt;
    reg noise_clk;
    reg old_noise_clk;
    reg [16:0] lfsr;
    wire tick = cen & div == 4'd0;
    wire feedback = noise[2] ? lfsr[2] ^ lfsr[3] : lfsr[2];

    always @(posedge clk) begin
        if (reset) begin
            div <= 4'd0;
            square <= 3'd0;
            noise_cnt <= 6'd0;
            for (i = 0; i < 3; i = i + 1)
                cnt[i] <= 10'd1;
        end else if (cen) begin
            div <= div + 4'd1;
            if (tick) begin
                for (i = 0; i < 3; i = i + 1) begin
                    // 0 is 1024
                    if (cnt[i] == 10'd1) begin
                        cnt[i] <= tone[i];
                        square[i] <= ~square[i];
                    end else begin
                        cnt[i] <= cnt[i] - 10'd1;
                    end
                end
                noise_cnt <= noise_cnt + 6'd1;
            end
        end

        case (noise[1:0])
            2'd0: noise_clk <= noise_cnt[4];
            2'd1: noise_clk <= noise_cnt[5];
            2'd2: noise_clk <= noise_half;
            default: noise_clk <= square[2];
        endcase
        old_noise_clk <= noise_clk;

        if (reset | noise_start)
            lfsr <= 17'h10000;
        else if (noise_clk & ~old_noise_clk)
            lfsr <= {feedback, lfsr[16:1]};
    end

    reg noise_half;
    reg old_cnt5;

    always @(posedge clk) begin
        old_cnt5 <= noise_cnt[5];
        if (reset)
            noise_half <= 1'b0;
        else if (~noise_cnt[5] & old_cnt5)
            noise_half <= ~noise_half;
    end

    // 2 dB for each step
    function [11:0] level(input on, input [3:0] v);
        if (~on)
            level = 12'd0;
        else case (v)
            4'd0: level = 12'd4095;
            4'd1: level = 12'd3253;
            4'd2: level = 12'd2584;
            4'd3: level = 12'd2052;
            4'd4: level = 12'd1630;
            4'd5: level = 12'd1295;
            4'd6: level = 12'd1029;
            4'd7: level = 12'd817;
            4'd8: level = 12'd649;
            4'd9: level = 12'd516;
            4'd10: level = 12'd410;
            4'd11: level = 12'd325;
            4'd12: level = 12'd258;
            4'd13: level = 12'd205;
            4'd14: level = 12'd163;
            default: level = 12'd0;
        endcase
    endfunction

    reg [11:0] out[4];

    always @(posedge clk) begin
        for (i = 0; i < 3; i = i + 1)
            out[i] <= level(square[i], vol[i]);
        out[3] <= level(lfsr[0], vol[3]);
        sound <= {2'd0, out[0]} + {2'd0, out[1]} + {2'd0, out[2]} + {2'd0, out[3]};
    end

endmodule
