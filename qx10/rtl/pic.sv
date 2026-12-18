// 8259 in the 8080 mode: it answers with a CALL of three bytes

module pic(
    input clk,
    input reset,

    input cs,
    input wr, // one clock
    input rd, // one clock, when the read ends
    input a0,
    input [7:0] din,
    output [7:0] dout,

    input [7:0] ir,
    output int_req,

    // acknowledge, one clock when the CPU takes the first byte, and when it ends with the third
    input ack,
    input ack_end,
    output reg [2:0] level,
    output cascade, // the address comes from the slave
    output [7:0] vector_lo,
    output [7:0] vector_hi
);

    reg [7:0] imr;
    reg [7:0] isr;
    reg [7:0] edges;
    reg [7:0] old_ir;
    reg [7:5] base_lo;
    reg [7:0] base_hi;
    reg [7:0] slaves;
    reg level_mode;
    reg interval4;
    reg single;
    reg need4;
    reg auto_eoi;
    reg auto_rotate;
    reg nested; // special fully nested mode
    reg special_mask;
    reg read_isr;
    reg poll;
    reg serving;
    reg [1:0] step; // next ICW, or none
    reg [2:0] lowest;

    wire [7:0] irr = level_mode ? ir : ir & edges;
    wire [2:0] first = lowest + 3'd1;

    function [7:0] rotate(input [7:0] v, input [2:0] n);
        rotate = (v >> n) | (v << (4'd8 - n));
    endfunction

    // the highest, with 8 for none
    function [3:0] highest(input [7:0] v);
        casez (v)
            8'b???????1: highest = 4'd0;
            8'b??????10: highest = 4'd1;
            8'b?????100: highest = 4'd2;
            8'b????1000: highest = 4'd3;
            8'b???10000: highest = 4'd4;
            8'b??100000: highest = 4'd5;
            8'b?1000000: highest = 4'd6;
            8'b10000000: highest = 4'd7;
            default: highest = 4'd8;
        endcase
    endfunction

    wire [3:0] want = highest(rotate(irr & ~imr & ~(special_mask ? isr : 8'd0), first));
    wire [3:0] busy = highest(rotate(special_mask ? 8'd0 : nested ? isr & ~slaves : isr, first));
    wire [3:0] in_service = highest(rotate(isr, first));
    wire [2:0] want_level = want[2:0] + first;
    wire [2:0] service_level = in_service[2:0] + first;

    assign int_req = want < busy;
    assign cascade = ~single & slaves[level];
    assign vector_lo = interval4 ? {base_lo, level, 2'b00} : {base_lo[7:6], level, 3'b000};
    assign vector_hi = base_hi;
    assign dout = poll ? {int_req, 4'd0, want_level} : a0 ? imr : read_isr ? isr : irr;

    always @(posedge clk) begin
        old_ir <= ir;
        edges <= (edges | (ir & ~old_ir)) & ir;

        if (ack | (poll & cs & rd)) begin
            poll <= 1'b0;
            serving <= int_req;
            level <= int_req ? want_level : 3'd7;
            if (int_req) begin
                isr[want_level] <= 1'b1;
                edges[want_level] <= 1'b0;
            end
        end
        if (ack_end & serving) begin
            serving <= 1'b0;
            if (auto_eoi) begin
                isr[level] <= 1'b0;
                if (auto_rotate)
                    lowest <= level;
            end
        end

        if (cs & wr) begin
            if (~a0 & din[4]) begin // ICW1
                base_lo <= din[7:5];
                level_mode <= din[3];
                interval4 <= din[2];
                single <= din[1];
                need4 <= din[0];
                step <= 2'd1;
                imr <= 8'd0;
                isr <= 8'd0;
                edges <= 8'd0;
                lowest <= 3'd7;
                {auto_eoi, auto_rotate, nested, special_mask, read_isr, poll} <= 6'd0;
            end else if (~a0 & ~din[3]) begin // OCW2
                case (din[7:5])
                    3'b001, 3'b101:
                        if (~in_service[3]) begin
                            isr[service_level] <= 1'b0;
                            if (din[7])
                                lowest <= service_level;
                        end
                    3'b011, 3'b111: begin
                        isr[din[2:0]] <= 1'b0;
                        if (din[7])
                            lowest <= din[2:0];
                    end
                    3'b110: lowest <= din[2:0];
                    3'b100: auto_rotate <= 1'b1;
                    3'b000: auto_rotate <= 1'b0;
                    default: ;
                endcase
            end else if (~a0) begin // OCW3
                if (din[6])
                    special_mask <= din[5];
                if (din[1])
                    read_isr <= din[0];
                poll <= din[2];
            end else begin
                case (step)
                    2'd1: begin
                        base_hi <= din;
                        step <= ~single ? 2'd2 : need4 ? 2'd3 : 2'd0;
                    end
                    2'd2: begin
                        slaves <= din;
                        step <= need4 ? 2'd3 : 2'd0;
                    end
                    2'd3: begin
                        auto_eoi <= din[1];
                        nested <= din[4];
                        step <= 2'd0;
                    end
                    default: imr <= din;
                endcase
            end
        end

        if (reset) begin
            {imr, isr, edges, slaves, base_hi} <= 40'd0;
            imr <= 8'hff;
            base_lo <= 3'd0;
            {level_mode, interval4, need4, auto_eoi, auto_rotate, nested, special_mask, read_isr, poll, serving} <= 10'd0;
            single <= 1'b1;
            step <= 2'd0;
            lowest <= 3'd7;
            level <= 3'd0;
        end
    end

endmodule
