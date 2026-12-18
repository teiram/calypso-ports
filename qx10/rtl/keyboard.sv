// The keyboard, with the commands of its 8049. It sends a byte in the time of 11 bits.

module keyboard(
    input clk, // 32 MHz
    input reset,
    input hasci,

    input key_strobe,
    input key_pressed,
    input key_extended,
    input [7:0] key_code,

    input bit_clk, // 1200 Hz
    input rx_stb,
    input [7:0] rx_data,
    output reg tx_stb,
    output reg [7:0] tx_data,
    output reg [7:0] leds
);

    // codes of the technical manual, pages 7-9 and 7-10; from 80 the shift keys
    reg [7:0] keys[512];
    reg [7:0] code;
    initial $readmemh("rom/keys.hex", keys);

    reg look;
    reg look_2;
    reg pressed;
    reg [8:0] index;

    always @(posedge clk)
        code <= keys[index];

    reg [7:0] buffer[32];
    reg [7:0] buffer_q;
    reg [4:0] rp;
    reg [4:0] wp;
    reg push;
    reg [7:0] push_data;

    always @(posedge clk) begin
        if (push)
            buffer[wp] <= push_data;
        buffer_q <= buffer[rp];
    end

    reg [14:0] ms_cnt;
    wire ms = ms_cnt == 15'd31999;
    reg [7:0] held; // the key that repeats, 0 for none
    reg [10:0] wait_ms;
    reg [4:0] start;
    reg [4:0] interval;
    reg repeat_on;
    reg send_on;
    reg [7:0] shifts;
    // ms to the answer of the diagnostics. It blinks the LEDs one by one, and the programs measure
    // the time: Valdocs wants from 2.9 to 6.6 s, and for CP/M 2.27 from 4.75 s it is an ASCII one.
    reg [12:0] diag;
    reg [3:0] report; // the status of the 8 shift keys or LEDs
    reg report_leds;
    reg sending;
    reg [3:0] bits;
    reg old_bit;
    reg [1:0] settle; // of the buffer output

    always @(posedge clk) begin
        ms_cnt <= ms ? 15'd0 : ms_cnt + 15'd1;
        old_bit <= bit_clk;
        tx_stb <= 1'b0;
        push <= 1'b0;
        look <= 1'b0;
        look_2 <= look;
        if (settle != 2'd0)
            settle <= settle - 2'd1;
        if (push) begin
            settle <= 2'd2;
            if (wp + 5'd1 != rp)
                wp <= wp + 5'd1;
        end

        // F7 is 83, out of the table
        if (key_strobe) begin
            index <= {hasci, key_extended, key_code == 8'h83 ? 7'h02 : key_code[7] ? 7'h00 : key_code[6:0]};
            pressed <= key_pressed;
            look <= 1'b1;
        end

        if (look_2 & code[7]) begin
            if (shifts[code[3:1]] != pressed) begin
                shifts[code[3:1]] <= pressed;
                push <= diag == 13'd0;
                push_data <= {code[7:1], pressed};
            end
        end else if (look_2 & code != 8'd0) begin
            if (pressed & held != code) begin
                held <= code;
                wait_ms <= 11'd300 + 11'd25 * start;
                push <= diag == 13'd0;
                push_data <= code;
            end else if (~pressed & held == code) begin
                held <= 8'd0;
            end
        end else if (ms & held != 8'd0 & repeat_on) begin
            wait_ms <= wait_ms - 11'd1;
            if (wait_ms == 11'd1) begin
                wait_ms <= 11'd30 + 11'd5 * interval;
                push <= diag == 13'd0;
                push_data <= held;
            end
        end

        if (ms & diag != 13'd0) begin
            diag <= diag - 13'd1;
            if (diag == 13'd1) begin
                push <= 1'b1;
                push_data <= held == 8'd0 & shifts == 8'd0 ? 8'h00 : 8'hff;
            end
        end

        if (sending) begin
            if (old_bit & ~bit_clk) begin
                bits <= bits + 4'd1;
                if (bits == 4'd10) begin
                    sending <= 1'b0;
                    tx_stb <= 1'b1;
                end
            end
        end else if (send_on & ~tx_stb) begin
            bits <= 4'd0;
            if (report[3]) begin
                sending <= 1'b1;
                tx_data <= report_leds ? {4'b1100, report[2:0], leds[report[2:0]]} :
                           {4'b1000, report[2:0], shifts[report[2:0]]};
                report <= report[2:0] == 3'd7 ? 4'd0 : report + 4'd1;
            end else if (rp != wp & settle == 2'd0) begin
                sending <= 1'b1;
                tx_data <= buffer_q;
                rp <= rp + 5'd1;
                settle <= 2'd2;
            end
        end

        if (rx_stb) begin
            case (rx_data[7:5])
                3'd0: start <= rx_data[4:0];
                3'd1: interval <= rx_data[4:0];
                3'd2: leds[rx_data[3:1]] <= rx_data[0];
                3'd3: {report, report_leds} <= {4'd8, 1'b1};
                3'd4: {report, report_leds} <= {4'd8, 1'b0};
                3'd5: repeat_on <= rx_data[0];
                3'd6: send_on <= rx_data[0];
                3'd7: diag <= rx_data[0] ? 13'd0 : hasci ? 13'd4300 : 13'd5700;
            endcase
        end

        if (reset | (rx_stb & rx_data[7:5] == 3'd7)) begin
            rp <= 5'd0;
            wp <= 5'd0;
            push <= 1'b0;
            start <= 5'd8; // 500 ms
            interval <= 5'd4; // 50 ms
            repeat_on <= 1'b1;
            send_on <= 1'b1;
            leds <= 8'd0;
            report <= 4'd0;
            settle <= 2'd0;
        end
        if (reset) begin
            ms_cnt <= 15'd0;
            held <= 8'd0;
            shifts <= 8'd0;
            diag <= 13'd0;
            sending <= 1'b0;
            report_leds <= 1'b0;
            wait_ms <= 11'd0;
        end
    end

endmodule
