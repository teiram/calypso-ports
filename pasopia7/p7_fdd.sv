// Pasopia 7 floppy: the uPD765 of the core, without disks yet.
//   E0h write   TC off          E2h write   TC on (the end of a transfer)
//   E4h/E5h     uPD765 main status / data
//   E6h write   bit 7 resets the uPD765, bit 6 motor (on)
//   E6h read    bit 7 the uPD765's INT, the rest 0

module p7_fdd #(
    parameter CLK_HZ = 57_000_000
) (
    input clk,
    input reset,

    // the I/O of the CPU: wr at the start of a write, rd_end at the end of a read
    input [7:0] port,
    input wr,
    input rd_end,
    input [7:0] din,
    output reg [7:0] dout,

    output reg motor,
    output busy
);

    wire sel_fdc = port[7:1] == 7'b1110010;
    reg fdc_reset;
    reg tc;
    wire fdc_int;
    wire [7:0] fdc_dout;

    always @(posedge clk) begin
        fdc_reset <= 1'b0;
        tc <= 1'b0;
        if (reset) begin
            motor <= 1'b0;
        end else if (wr) begin
            if (port == 8'he2)
                tc <= 1'b1;
            if (port == 8'he6) begin
                fdc_reset <= din[7];
                motor <= din[6];
            end
        end
    end

    always @(*) begin
        dout = 8'hff;
        if (sel_fdc)
            dout = fdc_dout;
        else if (port == 8'he6)
            dout = {fdc_int, 7'd0};
    end

    upd765_lite #(
        .CLK_HZ(CLK_HZ))
    fdc(
        .clk(clk),
        .reset(reset | fdc_reset),
        .a0(port[0]),
        .rd(rd_end & sel_fdc),
        .wr(wr & sel_fdc),
        .din(din),
        .dout(fdc_dout),
        .tc(tc),
        .int_o(fdc_int),
        .exec(busy),
        .drq_o(),
        .msr_o(),
        .res_int(),

        .m_drv(),
        .m_addr(),
        .m_rd(),
        .m_q(8'hff),
        .m_done(1'b1),
        .m_we(),
        .m_d(),
        .m_ready(2'b00),
        .m_wprot(2'b00)
    );

endmodule
