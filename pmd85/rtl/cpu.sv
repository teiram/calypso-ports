// 8080 with the 8224 clock generator and the status latch of the 8228.
// The memory is shared in turns with the video, one clock period of the CPU each, and the
// turns stretch the machine cycles with READY.

module cpu(
    input clk, // 36.864 MHz, twice the crystal
    input reset,

    output reg video, // the turn of the video
    output reg load, // the video takes its byte

    output [15:0] addr,
    output [7:0] dout,
    input [7:0] din,

    output start, // of a machine cycle, with the address already there
    output reg phi2,
    output dbin,
    output reg [7:0] status,
    output io_rd,
    output io_wr, // one clock
    output mem_rd,
    output mem_wr, // one clock

    input irq
);

    /////////////////  CLOCKS  /////////////////

    reg ce;
    reg [3:0] tick;
    reg phi1;
    reg [7:0] shift;
    wire [7:0] shift_next = {shift[6:0], phi2};
    wire cas = ~(shift[1] & shift[7]);
    wire cas_next = ~(shift_next[1] & shift_next[7]);
    wire stb = shift[4] & shift[7];
    wire stb_next = shift_next[4] & shift_next[7];

    initial begin
        ce = 1'b0;
        tick = 4'd1;
        phi1 = 1'b0;
        phi2 = 1'b0;
        shift = 8'd0;
        video = 1'b0;
    end

    always @(posedge clk) begin
        ce <= ~ce;
        load <= 1'b0;
        if (ce) begin
            tick <= tick == 4'd9 ? 4'd1 : tick + 4'd1;
            if (tick == 4'd1)
                phi1 <= 1'b1;
            if (tick == 4'd3) begin
                phi1 <= 1'b0;
                phi2 <= 1'b1;
            end
            if (tick == 4'd8)
                phi2 <= 1'b0;
            shift <= shift_next;
            if (cas_next & ~cas)
                video <= ~video;
            load <= video & stb & ~stb_next;
        end
    end

    /////////////////  8080  /////////////////

    wire sync;
    wire wr_n;

    vm80a_core vm80a(
        .pin_clk(clk),
        .pin_f1(phi1),
        .pin_f2(phi2),
        .pin_reset(reset),
        .pin_a(addr),
        .pin_dout(dout),
        .pin_din(din),
        .pin_aena(),
        .pin_dena(),
        .pin_hold(1'b0),
        .pin_hlda(),
        .pin_ready(status[1] ^ video),
        .pin_wait(),
        .pin_int(irq),
        .pin_inte(),
        .pin_sync(sync),
        .pin_dbin(dbin),
        .pin_wr_n(wr_n)
    );

    /////////////////  BUS  /////////////////

    reg [2:0] sync_d;
    reg old_wr_n;
    reg old_iow;
    wire iow = status[4] & ~wr_n & ~video;

    always @(posedge clk) begin
        sync_d <= {sync_d[1:0], sync};
        old_wr_n <= wr_n;
        old_iow <= iow;
        if (reset)
            status <= 8'd0;
        else if (phi1 & sync)
            status <= dout;
    end

    assign start = sync_d[1] & ~sync_d[2];
    assign io_rd = dbin & status[6];
    assign io_wr = iow & ~old_iow;
    assign mem_rd = dbin & status[7];
    assign mem_wr = ~wr_n & old_wr_n & ~status[4];

endmodule
