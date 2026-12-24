// Receives the serial MIDI output of the core (8N1) and gives its bytes to user_io.
module serial_packer(
    input wire clock,
    input wire serial_in,

    output reg [7:0] serial_out = 8'd0,
    output reg serial_strobe_out = 1'b0
);

parameter CLK_SYS_HZ = 84000000;
parameter CLK_SERIAL_HZ = 31250;
localparam BIT_TICKS = CLK_SYS_HZ / CLK_SERIAL_HZ;

localparam
    WAIT_START   = 2'd0,
    GET_BITS     = 2'd1,
    WAIT_STOP    = 2'd2;

reg [1:0] serial_status = WAIT_START;
reg serial_in_last = 1'b0;
reg [2:0] serial_bitcnt;
reg [13:0] serial_cnt;

always @(posedge clock) begin
    serial_in_last <= serial_in;
    serial_strobe_out <= 1'b0;
    serial_cnt <= serial_cnt - 1'd1;

    case (serial_status)
        WAIT_START: begin
            // The bits are sampled in their middle: the first one, 1.5 bits after the edge
            serial_cnt <= BIT_TICKS + BIT_TICKS / 2 - 1;
            serial_bitcnt <= 3'd7;
            if (serial_in_last & ~serial_in) serial_status <= GET_BITS;
        end
        GET_BITS: if (~|serial_cnt) begin
            serial_out <= {serial_in, serial_out[7:1]};
            serial_cnt <= BIT_TICKS - 1;
            serial_bitcnt <= serial_bitcnt - 1'd1;
            if (~|serial_bitcnt) serial_status <= WAIT_STOP;
        end
        WAIT_STOP: if (~|serial_cnt) begin
            // Without a stop bit it is not a byte
            serial_strobe_out <= serial_in;
            serial_status <= WAIT_START;
        end
        default: serial_status <= WAIT_START;
    endcase
end

endmodule
