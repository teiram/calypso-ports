// YM2151 of the X16. The bus of the CPU is faster than the chip: the writes wait here
// until it takes them, and the busy bit is on meanwhile.
// After the YM2151 section of x16.sv of the MiSTer core.

module ym_x16 (
    input clk,                  // 25 MHz
    input reset,

    input wr,                   // a clock for each write
    input addr,
    input [7:0] din,
    output [7:0] dout,
    output irq_n,

    output signed [15:0] left,
    output signed [15:0] right
);

    localparam [1:0] IDLE = 2'd0;
    localparam [1:0] WRITE = 2'd1;
    localparam [1:0] BUSY_ON = 2'd2;    // of the chip, after a data write
    localparam [1:0] BUSY_OFF = 2'd3;

    // 3.579545 MHz from 25.1667: 65536 * 3.579545 / 25.1667
    reg [15:0] phase = 16'd0;
    reg ce = 1'b0;
    always @(posedge clk) {ce, phase} <= {1'b0, phase} + 17'd9321;

    reg pending = 1'b0;
    reg pending_addr;
    reg [7:0] pending_data;
    reg [1:0] state = IDLE;
    reg [8:0] timer;
    reg bus_wr = 1'b0;
    reg bus_addr;
    reg [7:0] bus_data;
    wire [7:0] chip_dout;

    assign dout = {chip_dout[7] | pending | (state != IDLE), chip_dout[6:0]};

    always @(posedge clk) begin
        timer <= timer - 9'd1;

        case (state)
            IDLE: if (pending) begin
                pending <= 1'b0;
                bus_addr <= pending_addr;
                bus_data <= pending_data;
                bus_wr <= 1'b1;
                timer <= 9'd15;         // 640 ns, more than two clocks of the chip
                state <= WRITE;
            end
            WRITE: if (timer == 9'd0) begin
                bus_wr <= 1'b0;
                timer <= 9'd200;
                state <= bus_addr ? BUSY_ON : IDLE;
            end
            BUSY_ON: begin
                if (chip_dout[7]) begin
                    timer <= 9'd500;
                    state <= BUSY_OFF;
                end else if (timer == 9'd0) begin
                    state <= IDLE;
                end
            end
            BUSY_OFF: if (!chip_dout[7] || timer == 9'd0) state <= IDLE;
        endcase

        if (wr) begin
            pending <= 1'b1;
            pending_addr <= addr;
            pending_data <= din;
        end

        if (reset) begin
            pending <= 1'b0;
            bus_wr <= 1'b0;
            state <= IDLE;
        end
    end

    IKAOPM #(
        .FULLY_SYNCHRONOUS(1),
        .FAST_RESET(1),
        .USE_BRAM(0))
    opm(
        .i_EMUCLK(clk),
        .i_phiM_PCEN_n(~ce),
        .i_IC_n(~reset),
        .i_CS_n(1'b0),
        .i_RD_n(bus_wr),
        .i_WR_n(~bus_wr),
        .i_A0(bus_wr & bus_addr),
        .i_D(bus_data),
        .o_D(chip_dout),
        .o_IRQ_n(irq_n),
        .o_EMU_R(right),
        .o_EMU_L(left)
    );

endmodule
