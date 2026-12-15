// 6809 with its own E/Q generation, on clock enables.
// cen is one clock per cycle of the 8 MHz (CLK4) clock. hold keeps E high: the cycle
// ends, and the data bus is latched, once the memory has answered.

module mc6809s(
    input clk,
    input cen,
    input hold,
    input [7:0] D,
    output [7:0] DOut,
    output [15:0] ADDR,
    output RnW,
    output BS,
    output BA,
    input nIRQ,
    input nFIRQ,
    input nNMI,
    input nRESET,
    input nHALT,
    input nDMABREQ,
    output reg E,
    output reg Q,
    output addr_stb,
    output write_stb,
    output reg owed,
    output [111:0] RegData
);

    // Each step of E/Q starts two clocks ahead with the data bus latched, so the CPU
    // always sees one settled value.
    reg [1:0] cnt;
    reg [1:0] go;
    reg [7:0] d_lat;
    reg core_nreset;

    wire start = (cen | owed) & ~|go & ~(cnt == 2'd2 & hold & nRESET);
    wire step = go[1];
    wire e_fall = step & (cnt == 2'd2) & E;
    wire q_fall = step & (cnt == 2'd3) & Q;

    // the address has been stable for a quarter of a cycle
    assign addr_stb = q_fall & nRESET;
    // E and Q are both high from the next clock on: write data is valid
    assign write_stb = step & (cnt == 2'd1) & E & ~RnW & nRESET;

    always @(posedge clk) begin
        owed <= (cen | owed) & ~start;
        go <= {go[0], start};
        if (start)
            d_lat <= D;
        if (step) begin
            cnt <= nRESET ? cnt + 2'd1 : 2'd0;
            case (cnt)
                2'd0: E <= 1'b1;
                2'd1: Q <= 1'b1;
                2'd2: E <= 1'b0;
                2'd3: Q <= 1'b0;
            endcase
            if (!nRESET)
                core_nreset <= 1'b0;
            else if (cnt == 2'd3)
                core_nreset <= 1'b1;
        end
    end

    mc6809i corecpu(
        .clk(clk),
        .e_fall(e_fall),
        .q_fall(q_fall),
        .D(d_lat),
        .DOut(DOut),
        .ADDR(ADDR),
        .RnW(RnW),
        .BS(BS),
        .BA(BA),
        .nIRQ(nIRQ),
        .nFIRQ(nFIRQ),
        .nNMI(nNMI),
        .AVMA(),
        .BUSY(),
        .LIC(),
        .nRESET(core_nreset),
        .nDMABREQ(nDMABREQ),
        .nHALT(nHALT),
        .RegData(RegData)
    );

endmodule
