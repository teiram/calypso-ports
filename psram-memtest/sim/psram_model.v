`timescale 1ps/1ps
// QPI PSRAM model (APS6404L / ESP-PSRAM64H subset): SPI 0x35 enters QPI,
// 0x38 quad write, 0xEB quad read (6 wait clocks). Inputs sampled on the
// rising edge of CLK; read data changes after the falling edge: invalid
// (x) from TKOH, valid from TACLK. Checks tCPH and setup/hold of the inputs.
module psram_model #(
    parameter real TACLK = 5500.0,
    parameter real TKOH  = 1500.0,
    parameter real TCPH  = 18000.0,
    parameter real TSU   = 2000.0,
    parameter real THD   = 2000.0
)(input clk, input ce_n, inout [3:0] sio);
reg [7:0] mem [0:8388607];
reg [3:0] o; reg oe = 0;
assign sio = oe ? o : 4'bz;
integer n, sn, errs = 0;
reg [7:0] cmd; reg [23:0] a; reg qpi = 0; reg [7:0] spi;
realtime t_ceh = -1.0e9, t_sio = 0, t_rise = 0;
always @(sio) if (!oe) t_sio = $realtime;
always @(posedge ce_n) begin oe <= #(TKOH) 0; t_ceh = $realtime; end
always @(negedge ce_n) begin
    n = 0; sn = 0;
    if ($realtime - t_ceh < TCPH) begin
        errs = errs + 1;
        if (errs < 10) $display("%t PSRAM: tCPH %0.0f ps", $realtime, $realtime - t_ceh);
    end
end
always @(posedge clk) t_rise = $realtime;
always @(sio) if (!oe && !ce_n && $realtime - t_rise < THD && $realtime > t_rise) begin
    errs = errs + 1;
    if (errs < 10) $display("%t PSRAM: hold %0.0f ps", $realtime, $realtime - t_rise);
end
always @(posedge clk) if (!ce_n) begin
    if ($realtime - t_sio < TSU && !(qpi && cmd == 8'heb && n >= 8)) begin
        errs = errs + 1;
        if (errs < 10) $display("%t PSRAM: setup %0.0f ps", $realtime, $realtime - t_sio);
    end
    if (!qpi) begin
        spi = {spi[6:0], sio[0]}; sn = sn + 1;
        if (sn == 8 && spi == 8'h35) qpi = 1;
    end else begin
        if (n < 2) cmd = {cmd[3:0], sio};
        else if (n < 8) a = {a[19:0], sio};
        else if (cmd == 8'h38) begin
            if ((n - 8) % 2 == 0) mem[a[22:0]][7:4] = sio;
            else begin mem[a[22:0]][3:0] = sio; a = a + 1; end
        end
        n = n + 1;
    end
end
reg [3:0] nx;
always @(negedge clk) begin #1; if (!ce_n && qpi && cmd == 8'heb && n >= 14) begin
    if ((n - 14) % 2 == 0) nx = mem[a[22:0]][7:4];
    else begin nx = mem[a[22:0]][3:0]; a = a + 1; end
    oe <= #(TKOH - 1) 1'b1;
    o  <= #(TKOH - 1) 4'bxxxx;
    o  <= #(TACLK - 1) nx;
end end
endmodule
