// Core with a simple SDRAM (the data is there 3 clocks after the command, like in the board), for tb_core.cpp. It checks the commands,
// the times in ns are checked in tb_sdram.sv
module tb_core (input clk25, clk50, clk100, sdram_clk, init, output [3:0] r, g, b, output hs, vs, de, input [10:0] key, output [6:0] leds, output [15:0] pc, output int chip_errors, output overflow);
    wire [15:0] dq; wire [11:0] a; wire ml, mh, cs, we, ras, cas, cke; wire [1:0] ba;
    parameter TEST = 0; x16_core #(.TEST(TEST)) core(.clk25(clk25), .clk50(clk50), .clk100(clk100), .reset(init), .SDRAM_DQ(dq), .SDRAM_A(a), .SDRAM_DQML(ml), .SDRAM_DQMH(mh), .SDRAM_BA(ba), .SDRAM_nCS(cs), .SDRAM_nWE(we), .SDRAM_nRAS(ras), .SDRAM_nCAS(cas), .SDRAM_CKE(cke),
        .sdram_init(init), .video_r(r), .video_g(g), .video_b(b), .video_hs(hs), .video_vs(vs), .video_de(de), .audio_l(), .audio_r(), .test_leds(leds), .overflow(overflow),
        .rom_download(1'b0), .rom_wr(1'b0), .rom_addr(19'd0), .rom_data(8'd0), .ps2_key(key), .ps2_mouse(25'd0), .ps2_wheel(8'd0), .joystick_0(12'd0), .joystick_1(12'd0), .rtc({1'b1, 64'h4000_2612_2012_3456}));
    assign pc = core.cpu_addr;
    reg [7:0] file[524288]; int fd; initial if (!TEST) begin fd = $fopen("rom.bin", "rb"); void'($fread(file, fd)); for (int i = 0; i < 262144; i++) mem[{4'b1100, i[17:0]}] = {file[i*2+1], file[i*2]}; end
    reg [15:0] mem[4194304]; reg [11:0] row[4]; reg [3:0] open = 0; int age[4]; reg [15:0] q1; reg [15:0] q2, q3; reg v1 = 0, v2 = 0, v3 = 0;
    assign dq = v3 ? q3 : 16'hzzzz;
    initial chip_errors = 0;
    // The chip takes the command after the edge that gave it
    always @(posedge sdram_clk) begin
        v3 <= v2; q3 <= q2; v2 <= v1; q2 <= q1; v1 <= 0;
        for (int i = 0; i < 4; i++) if (age[i] < 100) age[i] = age[i] + 1;
        if (!cs && cke) case ({ras, cas, we})
            3'b011: begin if (open[ba] || age[ba] < 2) chip_errors++; open[ba] = 1; row[ba] = a; age[ba] = 0; end
            3'b101: begin if (!open[ba] || age[ba] < 2) chip_errors++; v1 <= 1; q1 <= mem[{ba, row[ba], a[7:0]}]; if (a[10]) begin open[ba] = 0; age[ba] = -1; end end
            3'b100: begin if (!open[ba] || age[ba] < 2 || v3 || v2) chip_errors++; if (!ml) mem[{ba, row[ba], a[7:0]}][7:0] <= dq[7:0]; if (!mh) mem[{ba, row[ba], a[7:0]}][15:8] <= dq[15:8]; if (a[10]) begin open[ba] = 0; age[ba] = -2; end end
            3'b010: open = 0;
            3'b001: if (open != 0) chip_errors++;
            default: ; endcase
    end
endmodule
