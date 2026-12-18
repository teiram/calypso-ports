// uPD7201, asynchronous mode only. The lines are bytes: one takes the time of its bits.

module sio(
    input clk,
    input reset,

    input cs,
    input wr, // one clock
    input rd, // one clock, when the read ends
    input [1:0] addr, // control, channel B
    input [7:0] din,
    output [7:0] dout,

    input [1:0] bit_clk,
    output int_req,

    input [1:0] rx_stb,
    input [7:0] rx_data, // of the channel A
    output [1:0] tx_stb,
    output [7:0] tx_data // of the channel A
);

    wire [7:0] dout_a;
    wire [7:0] dout_b;
    wire [2:0] pend_a; // received, sent, 0
    wire [2:0] pend_b;
    wire [1:0] eoi;
    wire [7:0] vector;
    reg [3:0] gap;

    // its interrupt goes to an input of the 8259 that sees edges: after an end of interrupt there
    // is another one if something is still pending
    assign int_req = (|pend_a | |pend_b) & gap == 4'd0;
    assign dout = addr[0] ? dout_b : dout_a;

    always @(posedge clk) begin
        if (reset)
            gap <= 4'd0;
        else if (|eoi)
            gap <= 4'd15;
        else if (gap != 4'd0)
            gap <= gap - 4'd1;
    end

    // the cause goes in the bits 4 to 2, or 2 to 0 in the 8086 mode
    wire [2:0] cause = pend_a[2] ? 3'b110 : pend_a[1] ? 3'b100 : pend_b[2] ? 3'b010 : pend_b[1] ? 3'b000 : 3'b111;

    sio_channel channel_a(
        .clk(clk),
        .reset(reset),
        .cs(cs & ~addr[0]),
        .wr(wr),
        .rd(rd),
        .control(addr[1]),
        .din(din),
        .dout(dout_a),
        .bit_clk(bit_clk[0]),
        .any(|pend_a | |pend_b),
        .cause(3'd0),
        .pend(pend_a),
        .eoi(eoi[0]),
        .rx_stb(rx_stb[0]),
        .rx_data(rx_data),
        .tx_stb(tx_stb[0]),
        .tx_data(tx_data)
    );

    sio_channel #(
        .CHANNEL_B(1))
    channel_b(
        .clk(clk),
        .reset(reset),
        .cs(cs & addr[0]),
        .wr(wr),
        .rd(rd),
        .control(addr[1]),
        .din(din),
        .dout(dout_b),
        .bit_clk(bit_clk[1]),
        .any(1'b0),
        .cause(cause),
        .pend(pend_b),
        .eoi(eoi[1]),
        .rx_stb(rx_stb[1]),
        .rx_data(8'd0),
        .tx_stb(tx_stb[1]),
        .tx_data()
    );

endmodule

module sio_channel #(
    parameter CHANNEL_B = 0
) (
    input clk,
    input reset,

    input cs,
    input wr,
    input rd,
    input control,
    input [7:0] din,
    output [7:0] dout,

    input bit_clk,
    input any,
    input [2:0] cause,
    output [2:0] pend,
    output reg eoi,

    input rx_stb,
    input [7:0] rx_data,
    output reg tx_stb,
    output reg [7:0] tx_data
);

    reg [2:0] ptr;
    reg [7:0] wr1;
    reg [7:0] vector;
    reg rx_on;
    reg tx_on;
    reg [1:0] rate;
    reg [7:0] fifo[4];
    reg [7:0] last; // what was read stays there: WordStar reads it again
    reg [2:0] rx_cnt;
    reg [1:0] rx_rp;
    reg [1:0] rx_wp;
    reg overrun;
    reg first; // the interrupt of the first character is armed
    reg rx_first;
    reg tx_full;
    reg [7:0] tx_buf;
    reg tx_pend;
    reg sending;
    reg [9:0] tx_cnt;
    reg old_clk;

    wire rx_any = rx_cnt != 3'd0;
    wire rx_pend = wr1[4:3] == 2'b01 ? rx_first : |wr1[4:3] & rx_any;
    assign pend = {rx_pend, tx_pend & wr1[1], 1'b0};

    // 11 bits of 1, 16, 32 or 64 clocks
    reg [9:0] frame;

    always @(*) begin
        case (rate)
            2'd0: frame = 10'd10;
            2'd1: frame = 10'd175;
            2'd2: frame = 10'd351;
            2'd3: frame = 10'd703;
        endcase
    end

    wire [7:0] rr0 = {1'b0, 1'b1, 1'b1, 1'b0, 1'b1, ~tx_full, any, rx_any};
    wire [7:0] rr1 = {2'b00, overrun, 4'b0011, ~tx_full & ~sending};
    wire [7:0] rr2 = wr1[2] ? {vector[7:5], cause, vector[1:0]} : vector;

    assign dout = ~control ? (rx_any ? fifo[rx_rp] : last) : ptr == 3'd1 ? rr1 : ptr == 3'd2 & CHANNEL_B ? rr2 : rr0;

    always @(posedge clk) begin
        old_clk <= bit_clk;
        tx_stb <= 1'b0;
        eoi <= 1'b0;

        if (cs & rd & ~control & rx_any)
            last <= fifo[rx_rp];

        if (rx_stb & rx_on) begin
            if (rx_cnt == 3'd3) begin
                overrun <= 1'b1;
            end else begin
                fifo[rx_wp] <= rx_data;
                rx_wp <= rx_wp + 2'd1;
                rx_cnt <= rx_cnt + 3'd1;
            end
            if (first) begin
                first <= 1'b0;
                rx_first <= 1'b1;
            end
        end else if (cs & rd & ~control & rx_any) begin
            rx_rp <= rx_rp + 2'd1;
            rx_cnt <= rx_cnt - 3'd1;
            rx_first <= 1'b0;
        end

        if (tx_full & ~sending & tx_on) begin
            tx_data <= tx_buf;
            tx_full <= 1'b0;
            tx_pend <= 1'b1;
            sending <= 1'b1;
            tx_cnt <= 10'd0;
        end else if (sending & old_clk & ~bit_clk) begin
            tx_cnt <= tx_cnt + 10'd1;
            if (tx_cnt == frame) begin
                sending <= 1'b0;
                tx_stb <= 1'b1;
            end
        end

        if (cs & rd & control)
            ptr <= 3'd0;

        if (cs & wr & ~control) begin
            tx_buf <= din;
            tx_full <= 1'b1;
            tx_pend <= 1'b0;
        end

        if (cs & wr & control) begin
            ptr <= 3'd0;
            case (ptr)
                3'd0: begin
                    ptr <= din[2:0];
                    case (din[5:3])
                        3'd3: begin
                            {wr1, rx_on, tx_on, rx_cnt, rx_rp, rx_wp, overrun, rx_first, tx_full, tx_pend, sending} <= 22'd0;
                            first <= 1'b1;
                        end
                        3'd4: first <= 1'b1;
                        3'd5: tx_pend <= 1'b0;
                        3'd6: overrun <= 1'b0;
                        3'd7: eoi <= 1'b1;
                        default: ;
                    endcase
                end
                3'd1: wr1 <= din;
                3'd2: vector <= din;
                3'd3: rx_on <= din[0];
                3'd4: rate <= din[7:6];
                3'd5: tx_on <= din[3];
                default: ;
            endcase
        end

        if (reset) begin
            {wr1, rx_on, tx_on, rx_cnt, rx_rp, rx_wp, overrun, rx_first, tx_full, tx_pend, sending, ptr} <= 25'd0;
            first <= 1'b1;
            vector <= 8'd0;
            rate <= 2'd0;
            last <= 8'd0;
        end
    end

endmodule
