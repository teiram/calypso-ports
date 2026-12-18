// 8253, binary counters only

module pit(
    input clk,
    input reset,

    input cs,
    input wr, // one clock
    input rd, // one clock, when the read ends
    input [1:0] addr,
    input [7:0] din,
    output [7:0] dout,

    input [2:0] count_clk,
    input [2:0] gate,
    output [2:0] out
);

    wire [7:0] q[3];
    assign dout = addr == 2'd3 ? 8'hff : q[addr];

    genvar i;
    generate
        for (i = 0; i < 3; i = i + 1) begin : counters
            pit_counter counter(
                .clk(clk),
                .reset(reset),
                .control(cs & wr & addr == 2'd3 & din[7:6] == i),
                .wr(cs & wr & addr == i),
                .rd(cs & rd & addr == i),
                .din(din),
                .dout(q[i]),
                .count_clk(count_clk[i]),
                .gate(gate[i]),
                .out(out[i])
            );
        end
    endgenerate

endmodule

module pit_counter(
    input clk,
    input reset,

    input control,
    input wr,
    input rd,
    input [7:0] din,
    output [7:0] dout,

    input count_clk,
    input gate,
    output reg out
);

    reg [1:0] access;
    reg [2:0] mode;
    reg [15:0] value; // written
    reg [15:0] cnt;
    reg [15:0] latch;
    reg latched;
    reg wr_high;
    reg rd_high;
    reg ready; // a whole value has been written
    reg load; // at the next clock
    reg odd; // extra clock of the high half in mode 3
    reg armed; // the output has not changed yet
    reg old_clk;
    reg old_gate;
    reg trigger;

    wire high = access == 2'd2 | (access == 2'd3 & rd_high);
    wire [15:0] shown = latched ? latch : cnt;
    assign dout = high ? shown[15:8] : shown[7:0];

    wire square = mode[1:0] == 2'd3;
    wire rate = mode[1:0] == 2'd2;
    wire oneshot = mode == 3'd1 | mode == 3'd5;
    wire tick = old_clk & ~count_clk;

    always @(posedge clk) begin
        old_clk <= count_clk;
        old_gate <= gate;

        if (reset) begin
            access <= 2'd3;
            mode <= 3'd0;
            out <= 1'b1;
            {latched, wr_high, rd_high, ready, load, odd, armed, trigger} <= 8'd0;
            value <= 16'd0;
            cnt <= 16'd0;
        end else begin
            if (gate & ~old_gate)
                trigger <= 1'b1;

            if (tick) begin
                trigger <= 1'b0;
                if (ready) begin
                    if (load | (trigger & mode != 3'd0 & mode != 3'd4)) begin
                        load <= 1'b0;
                        armed <= 1'b1;
                        cnt <= square ? {value[15:1], 1'b0} : value;
                        odd <= square & value[0];
                        out <= mode == 3'd0 | mode == 3'd1 ? 1'b0 : 1'b1;
                        if (oneshot & ~trigger) begin
                            armed <= 1'b0;
                            out <= 1'b1;
                        end
                    end else if (square) begin
                        if (gate) begin
                            if (odd) begin
                                odd <= 1'b0;
                            end else if (cnt == 16'd2) begin
                                out <= ~out;
                                cnt <= {value[15:1], 1'b0};
                                odd <= value[0] & ~out;
                            end else begin
                                cnt <= cnt - 16'd2;
                            end
                        end
                    end else if (rate) begin
                        if (gate) begin
                            out <= cnt != 16'd2;
                            cnt <= cnt == 16'd1 ? value : cnt - 16'd1;
                        end
                    end else if (gate | oneshot) begin
                        cnt <= cnt - 16'd1;
                        if (mode[2])
                            out <= 1'b1;
                        if (cnt == 16'd1 & armed) begin
                            armed <= 1'b0;
                            out <= ~mode[2];
                        end
                    end
                end
            end

            if (~gate & (square | rate))
                out <= 1'b1;

            if (rd) begin
                if (access == 2'd3)
                    rd_high <= ~rd_high;
                if (access != 2'd3 | rd_high)
                    latched <= 1'b0;
            end

            if (wr) begin
                if (access == 2'd3) begin
                    wr_high <= ~wr_high;
                    if (wr_high)
                        value[15:8] <= din;
                    else
                        value[7:0] <= din;
                end else begin
                    value <= access == 2'd2 ? {din, 8'd0} : {8'd0, din};
                end
                if (access != 2'd3 | wr_high) begin
                    ready <= 1'b1;
                    // modes 2 and 3 take the new value when the period ends
                    if (~ready | mode == 3'd0 | mode == 3'd4)
                        load <= 1'b1;
                end
                if (mode == 3'd0)
                    out <= 1'b0;
            end

            if (control) begin
                if (din[5:4] == 2'd0) begin
                    if (~latched)
                        latch <= cnt;
                    latched <= 1'b1;
                end else begin
                    access <= din[5:4];
                    mode <= din[3:1];
                    out <= din[3:1] != 3'd0;
                    {latched, wr_high, rd_high, ready, load, armed} <= 6'd0;
                end
            end
        end
    end

endmodule
