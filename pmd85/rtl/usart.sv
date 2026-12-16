// 8251, asynchronous transmitter. Nothing is connected to the receiver: the tape comes in
// through DSR.

module usart(
    input clk,
    input reset,

    input cs,
    input wr,
    input addr,
    input [7:0] din,
    output [7:0] dout,

    input txc,
    output reg txd,
    input dsr
);

    localparam S_MODE = 2'd0;
    localparam S_SYNC1 = 2'd1;
    localparam S_SYNC2 = 2'd2;
    localparam S_COMMAND = 2'd3;

    reg [1:0] state;
    reg [7:0] mode;
    reg [7:0] command;

    reg old_txc;
    reg [7:0] hold;
    reg full;
    reg busy;
    reg [11:0] shift;
    reg [3:0] bits;
    reg [5:0] div;

    wire async = mode[1:0] != 2'd0;
    wire [5:0] div_last = mode[1:0] == 2'd1 ? 6'd0 : mode[1:0] == 2'd2 ? 6'd15 : 6'd63;
    // CTS is wired to RTS
    wire tx_on = command[0] & command[5] & async & state == S_COMMAND;

    wire [7:0] mask = mode[3:2] == 2'd0 ? 8'h1f : mode[3:2] == 2'd1 ? 8'h3f : mode[3:2] == 2'd2 ? 8'h7f : 8'hff;
    wire [7:0] char = hold & mask;
    wire parity = ^char ^ ~mode[5];
    wire [3:0] len = 4'd5 + {2'd0, mode[3:2]};
    wire [3:0] total = 4'd2 + len + {3'd0, mode[4]} + {3'd0, mode[7]};
    wire [11:0] ones = 12'hfff << (len + 4'd1);
    wire [11:0] frame = {3'b111, char, 1'b0} | ones;
    wire [11:0] frame_par = mode[4] & ~parity ? frame & ~(12'd1 << (len + 4'd1)) : frame;

    assign dout = addr ? {dsr, 4'd0, ~busy & ~full, 1'b0, ~full} : 8'hff;

    always @(posedge clk) begin
        old_txc <= txc;

        if (reset) begin
            state <= S_MODE;
            mode <= 8'd0;
            command <= 8'd0;
            full <= 1'b0;
            busy <= 1'b0;
            txd <= 1'b1;
        end else begin
            // the bits change when the clock falls
            if (old_txc & ~txc) begin
                if (busy & div != div_last) begin
                    div <= div + 6'd1;
                end else if (busy & bits != 4'd0) begin
                    div <= 6'd0;
                    bits <= bits - 4'd1;
                    txd <= shift[0];
                    shift <= {1'b1, shift[11:1]};
                end else if (full & tx_on) begin
                    div <= 6'd0;
                    busy <= 1'b1;
                    full <= 1'b0;
                    bits <= total - 4'd1;
                    txd <= 1'b0;
                    shift <= {1'b1, frame_par[11:1]};
                end else begin
                    busy <= 1'b0;
                    txd <= ~(command[3] & tx_on);
                end
            end

            if (cs & wr & ~addr) begin
                hold <= din;
                full <= 1'b1;
            end

            if (cs & wr & addr) begin
                case (state)
                    S_MODE: begin
                        mode <= din;
                        command <= 8'd0;
                        state <= din[1:0] != 2'd0 ? S_COMMAND : din[7] ? S_SYNC2 : S_SYNC1;
                    end
                    S_SYNC1: state <= S_SYNC2;
                    S_SYNC2: state <= S_COMMAND;
                    default: begin
                        command <= din;
                        if (din[6]) begin
                            state <= S_MODE;
                            full <= 1'b0;
                            busy <= 1'b0;
                            txd <= 1'b1;
                        end
                    end
                endcase
            end
        end
    end

endmodule
