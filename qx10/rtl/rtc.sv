// 146818: clock, alarm and 50 bytes of RAM. It takes the time of the io controller.

module rtc(
    input clk, // 32 MHz
    input reset,
    input [63:0] host, // BCD: seconds, minutes, hours, date, month, year

    input cs,
    input wr, // one clock
    input rd, // one clock, when the read ends
    input address, // the address or the data
    input [7:0] din,
    output [7:0] dout,

    output irq,
    output sqw
);

    reg [7:0] ram[64];
    reg [7:0] ram_q;
    reg [5:0] index;
    reg [6:0] reg_a;
    reg [7:0] reg_b;
    reg pf;
    reg af;
    reg uf;

    // side of the CPU
    always @(posedge clk) begin
        if (cs & wr & ~address)
            ram[index] <= din;
        ram_q <= ram[index];
    end

    assign irq = (pf & reg_b[6]) | (af & reg_b[5]) | (uf & reg_b[4]);

    reg [3:0] state;
    wire busy = state != 4'd0;

    assign dout = index == 6'd10 ? {busy, reg_a} :
                  index == 6'd11 ? reg_b :
                  index == 6'd12 ? {irq, pf, af, uf, 4'd0} :
                  index == 6'd13 ? 8'h80 : ram_q;

    /////////////////  DIVIDER  /////////////////

    reg [13:0] acc; // 32768 Hz = 32 MHz * 16 / 15625
    reg [14:0] div;
    reg tick;
    reg old_tap;
    wire [3:0] rate = reg_a[3:0];
    wire [3:0] tap_bit = rate < 4'd3 ? rate + 4'd5 : rate - 4'd2;
    wire tap = rate != 4'd0 & div[tap_bit];
    wire second = tick & &div;

    assign sqw = reg_b[3] & tap;

    always @(posedge clk) begin
        tick <= 1'b0;
        if (acc >= 14'd15609) begin
            acc <= acc - 14'd15609;
            tick <= 1'b1;
        end else begin
            acc <= acc + 14'd16;
        end
        if (reg_a[6:5] == 2'b11)
            div <= 15'd0;
        else if (tick)
            div <= div + 15'd1;
        if (reset)
            {acc, div, tick} <= 30'd0;
    end

    /////////////////  TIME  /////////////////

    // seconds, minutes, hours, day of the week, date, month and year; then the alarm
    reg [2:0] item;
    reg [5:0] addr;
    reg [7:0] q;
    reg we;
    reg [7:0] data;
    reg load; // a new time of the host
    reg loading;
    reg [63:0] old_host;
    reg carry;
    reg match;
    reg [4:0] month;
    reg leap;

    always @(posedge clk) begin
        if (we)
            ram[addr] <= data;
        q <= ram[addr];
    end

    always @(*) begin
        case (item)
            3'd0: addr = {5'd0, state == 4'd6};
            3'd1: addr = {5'd1, state == 4'd6};
            3'd2: addr = {5'd2, state == 4'd6};
            3'd3: addr = 6'd6;
            3'd4: addr = 6'd7;
            3'd5: addr = 6'd8;
            default: addr = 6'd9;
        endcase
    end

    wire binary = reg_b[2];
    wire h24 = reg_b[1];

    function [7:0] to_bin(input [7:0] v);
        to_bin = {1'b0, v[7:4], 3'd0} + {3'd0, v[7:4], 1'b0} + {4'd0, v[3:0]};
    endfunction

    wire pm = item == 3'd2 & ~h24 & q[7];
    wire [7:0] digits = item == 3'd2 & ~h24 ? {1'b0, q[6:0]} : q;
    wire [7:0] now = binary ? digits : to_bin(digits);
    reg [7:0] final_value;
    reg [4:0] days;

    always @(*) begin
        case (month)
            5'd4, 5'd6, 5'd9, 5'd11: days = 5'd30;
            5'd2: days = leap ? 5'd29 : 5'd28;
            default: days = 5'd31;
        endcase
        case (item)
            3'd0, 3'd1: final_value = 8'd59;
            3'd2: final_value = h24 ? 8'd23 : 8'd12;
            3'd3: final_value = 8'd7;
            3'd4: final_value = {3'd0, days};
            3'd5: final_value = 8'd12;
            default: final_value = 8'd99;
        endcase
    end

    wire wrap = now == final_value;
    wire starts_at_1 = item == 3'd3 | item == 3'd4 | item == 3'd5 | (item == 3'd2 & ~h24);
    wire [7:0] plus = q + 8'd1;
    wire [7:0] stepped = wrap ? {7'd0, starts_at_1} :
                         ~binary & digits[3:0] == 4'd9 ? {digits[7:4] + 4'd1, 4'd0} : digits + 8'd1;
    // at 11 PM the day ends
    wire at_11 = now == 8'd11;

    reg [7:0] host_byte;
    always @(*) begin
        case (item)
            3'd0: host_byte = old_host[7:0];
            3'd1: host_byte = old_host[15:8];
            3'd2: host_byte = old_host[23:16];
            3'd3: host_byte = {5'd0, old_host[50:48]} + 8'd1;
            3'd4: host_byte = old_host[31:24];
            3'd5: host_byte = old_host[39:32];
            default: host_byte = old_host[47:40];
        endcase
    end
    wire [7:0] host_hour = to_bin(host_byte);
    wire [7:0] host_h12 = host_hour == 8'd0 ? 8'd12 : host_hour > 8'd12 ? host_hour - 8'd12 : host_hour;
    wire [7:0] host_h12_bcd = host_h12 > 8'd9 ? host_h12 + 8'd6 : host_h12;
    wire [7:0] host_value = item == 3'd2 & ~h24 ? {host_hour >= 8'd12, binary ? host_h12[6:0] : host_h12_bcd[6:0]} :
                            binary & item != 3'd3 ? host_hour : host_byte;

    always @(posedge clk) begin
        we <= 1'b0;
        old_tap <= tap;
        if (old_tap & ~tap)
            pf <= 1'b1;

        old_host <= host;
        if (host != old_host)
            load <= 1'b1;

        case (state)
            4'd0: begin
                item <= 3'd0;
                carry <= 1'b1;
                match <= 1'b1;
                loading <= 1'b0;
                if (load & host == old_host & host != 64'd0) begin
                    load <= 1'b0;
                    loading <= 1'b1;
                    state <= 4'd1;
                end else if (second & ~reg_b[7]) begin
                    state <= 4'd8;
                end
            end
            // the month and the year come first, for the last day
            4'd8: begin
                item <= 3'd5;
                state <= 4'd9;
            end
            4'd9: state <= 4'd10;
            4'd10: begin
                month <= now[4:0];
                item <= 3'd6;
                state <= 4'd11;
            end
            4'd11: state <= 4'd12;
            4'd12: begin
                leap <= now[1:0] == 2'd0;
                item <= 3'd0;
                state <= 4'd1;
            end
            4'd1: state <= 4'd2;
            4'd2: state <= 4'd3;
            4'd3: begin
                if (loading) begin
                    we <= 1'b1;
                    data <= host_value;
                end else if (carry) begin
                    we <= 1'b1;
                    if (item == 3'd2 & ~h24) begin
                        data <= {pm ^ at_11, stepped[6:0]};
                        carry <= pm & at_11;
                    end else begin
                        data <= stepped;
                        // the day of the week does not take the carry of the date
                        if (item != 3'd3)
                            carry <= wrap;
                    end
                end else begin
                    data <= q;
                end
                state <= 4'd4;
            end
            4'd4: state <= item < 3'd3 ? 4'd5 : 4'd7;
            4'd5: state <= 4'd6;
            4'd6: state <= 4'd13;
            4'd13: begin // the alarm, read in the state 6
                if (q[7:6] != 2'b11 & q != data)
                    match <= 1'b0;
                state <= 4'd7;
            end
            4'd7: begin
                if (item == 3'd6) begin
                    state <= 4'd0;
                    if (~loading) begin
                        uf <= 1'b1;
                        if (match)
                            af <= 1'b1;
                    end
                end else begin
                    item <= item + 3'd1;
                    state <= 4'd1;
                end
            end
            default: state <= 4'd0;
        endcase

        if (cs & rd & ~address & index == 6'd12)
            {pf, af, uf} <= 3'd0;

        if (cs & wr) begin
            if (address)
                index <= din[5:0];
            else if (index == 6'd10)
                reg_a <= din[6:0];
            else if (index == 6'd11) begin
                reg_b <= din;
                // the time is kept in the format of the host until the program chooses one
                if (din[2:1] != reg_b[2:1])
                    load <= 1'b1;
            end
        end

        if (reset) begin
            {pf, af, uf, state, we} <= 8'd0;
            reg_b[6:3] <= 4'd0;
            load <= 1'b1;
        end
    end

    initial begin
        reg_a = 7'h26;
        reg_b = 8'h02;
        old_host = 64'd0;
        load = 1'b0;
        state = 4'd0;
    end

endmodule
