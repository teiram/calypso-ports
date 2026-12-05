//============================================================================
//  Toggle req/ack port of snes_psram_bus.sv on the common PSRAM controller
//  (common/psram/psram.sv), byte wide.
//
//  - req/we/addr/din come from the falling edge of clk_sys (clk / 4, same
//    PLL: each falling edge of clk_sys is a rising edge of clk); ack/dout go
//    back the same way, one clk period in each direction.
//  - Read latency is what matters: ack changes 21 clk after the request, 3
//    clk before the 6th clk_sys falling edge. At 24 clk (on that edge) the bus
//    saw the read a clk_sys cycle late and ExHiROM games crashed.
//  - Write data is taken with the request. snes_psram_bus.sv can send the
//    data of a DMA write one clk_sys cycle after the request, but only for
//    WRAM/BSRAM, which this port keeps in the SDRAM.
//  - init_done: the controller finished its start-up (its ready also drops
//    during every operation).
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 3 of the License, or (at your option)
//  any later version.
//============================================================================

module psram_toggle (
    input             clk,
    input             init,           // controller in reset

    input             req,            // toggle
    input             we,
    input      [22:0] addr,
    input       [7:0] din,
    output reg  [7:0] dout,
    output reg        ack = 1'b0,     // toggle: equals req when done
    output reg        init_done = 1'b0,

    output            p_rd,
    output            p_we,
    output     [22:0] p_addr,
    output      [7:0] p_din,
    input       [7:0] p_dout,
    input             p_ready
);

reg   [1:0] st = 2'd0;

// the request goes to the controller in the clk period after the toggle
// (no register here: every clock counts for the CPU's ROM reads)
wire start = st == 2'd0 && req != ack && p_ready && !init;
assign p_rd   = start & ~we;
assign p_we   = start & we;
assign p_addr = addr;
assign p_din  = din;

always @(posedge clk) begin
    if (init) begin
        st        <= 2'd0;
        init_done <= 1'b0;
    end else begin
        if (p_ready) init_done <= 1'b1;
        case (st)
        2'd0: if (start) st <= 2'd1;
        2'd1: if (!p_ready) st <= 2'd2;                       // taken
        2'd2: if (p_ready) begin
            dout <= p_dout;
            ack  <= req;
            st   <= 2'd0;
        end
        default: st <= 2'd0;
        endcase
    end
end

endmodule
