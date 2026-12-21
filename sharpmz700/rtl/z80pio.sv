// Z80 PIO without the handshake lines: they are only for the printer

module z80pio(
    input clk,
    input reset,

    input cs,
    input wr, // one clock
    input port_b,
    input control,
    input [7:0] din,
    output [7:0] dout,

    // interrupts
    input m1_n,
    input iorq_n,
    input rd, // memory read
    input [7:0] bus, // what the CPU reads
    output int_n,
    output vector_on,
    output [7:0] vector,

    input [7:0] pa_in,
    input [7:0] pb_in
);

    wire [7:0] dout_a;
    wire [7:0] dout_b;
    wire [7:0] vector_a;
    wire [7:0] vector_b;
    wire pend_a;
    wire pend_b;
    wire service_a;
    wire service_b;
    wire want_a = pend_a & ~service_a;
    wire want_b = pend_b & ~service_b & ~service_a;

    wire ack = ~m1_n & ~iorq_n;
    reg old_ack;
    reg ack_a;
    reg ack_b;

    // RETI
    reg [7:0] op;
    reg fetch;
    reg prefix;
    reg reti;

    always @(posedge clk) begin
        old_ack <= ack;
        reti <= 1'b0;

        if (reset) begin
            {ack_a, ack_b, fetch, prefix} <= 4'd0;
        end else begin
            if (ack & ~old_ack) begin
                ack_a <= want_a;
                ack_b <= want_b & ~want_a;
            end else if (~ack) begin
                {ack_a, ack_b} <= 2'd0;
            end

            if (~m1_n & rd) begin
                op <= bus;
                fetch <= 1'b1;
            end else if (m1_n & fetch) begin
                fetch <= 1'b0;
                prefix <= op == 8'hed;
                reti <= prefix & op == 8'h4d;
            end
        end
    end

    assign dout = port_b ? dout_b : dout_a;
    assign int_n = ~(want_a | want_b);
    assign vector_on = ack_a | ack_b;
    assign vector = ack_a ? vector_a : vector_b;

    z80pio_port port_a_i(
        .clk(clk),
        .reset(reset),
        .wr_data(cs & wr & ~port_b & ~control),
        .wr_control(cs & wr & ~port_b & control),
        .din(din),
        .dout(dout_a),
        .pins(pa_in),
        .ack(ack_a),
        .reti(reti),
        .pend(pend_a),
        .service(service_a),
        .vector(vector_a)
    );

    z80pio_port port_b_i(
        .clk(clk),
        .reset(reset),
        .wr_data(cs & wr & port_b & ~control),
        .wr_control(cs & wr & port_b & control),
        .din(din),
        .dout(dout_b),
        .pins(pb_in),
        .ack(ack_b),
        .reti(reti & ~service_a),
        .pend(pend_b),
        .service(service_b),
        .vector(vector_b)
    );

endmodule

module z80pio_port(
    input clk,
    input reset,

    input wr_data,
    input wr_control,
    input [7:0] din,
    output [7:0] dout,

    input [7:0] pins,

    input ack,
    input reti,
    output reg pend,
    output reg service,
    output reg [7:0] vector
);

    reg [7:0] data;
    reg [1:0] mode;
    reg [7:0] inputs;
    reg [7:0] mask;
    reg enable;
    reg all; // AND of the bits
    reg active_high;
    reg next_inputs;
    reg next_mask;
    reg old_match;

    wire [7:0] is_input = mode == 2'd3 ? inputs : mode == 2'd0 ? 8'h00 : 8'hff;
    wire [7:0] bits = (is_input & pins) | (~is_input & data);
    wire [7:0] active = active_high ? bits : ~bits;
    wire match = mode == 2'd3 & ~&mask & (all ? &(active | mask) : |(active & ~mask));

    assign dout = bits;

    always @(posedge clk) begin
        old_match <= match;

        if (reset) begin
            data <= 8'd0;
            mode <= 2'd1;
            inputs <= 8'hff;
            mask <= 8'hff;
            vector <= 8'd0;
            {enable, all, active_high, next_inputs, next_mask, pend, service} <= 7'd0;
        end else begin
            if (enable & match & ~old_match)
                pend <= 1'b1;
            if (ack) begin
                pend <= 1'b0;
                service <= 1'b1;
            end else if (reti) begin
                service <= 1'b0;
            end

            if (wr_data)
                data <= din;

            if (wr_control) begin
                if (next_inputs) begin
                    inputs <= din;
                    next_inputs <= 1'b0;
                end else if (next_mask) begin
                    mask <= din;
                    next_mask <= 1'b0;
                end else if (~din[0]) begin
                    vector <= din;
                end else if (din[3:0] == 4'hf) begin
                    mode <= din[7:6];
                    next_inputs <= &din[7:6];
                end else if (din[3:0] == 4'h7) begin
                    {enable, all, active_high, next_mask} <= din[7:4];
                    if (din[4])
                        pend <= 1'b0;
                end else if (din[3:0] == 4'h3) begin
                    enable <= din[7];
                end
                if (~next_inputs & ~next_mask & din[2:0] == 3'b011 & ~din[7])
                    pend <= 1'b0;
            end
        end
    end

endmodule
