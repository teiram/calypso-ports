// Whole-system testbench: the CoCo3 core with the Calypso SDRAM controller, the aux
// port loader and the cassette player, as wired in coco3_calypso.sv, plus an SDRAM chip
// model. sim_main.cpp drives the PLL clocks, the ROM download (data_io), PS/2 lines and
// captures the video.

module tb_sys (
    input CLK_114,
    input CLK_57,
    input CLK_28,
    input CLK_14,
    input SDRAM_CLK,
    input reset,

    input ioctl_download,
    input ioctl_wr,
    input [7:0] ioctl_index,
    input [24:0] ioctl_addr,
    input [7:0] ioctl_dout,

    input ps2_clk,
    input ps2_data,
    input [2:0] turbo_speed,
    input [1:0] mpi_sel,

    output [7:0] r,
    output [7:0] g,
    output [7:0] b,
    output hs,
    output vs,
    output hblank,
    output vblank,
    output pix_clk,
    output [15:0] audio,

    output [15:0] dbg_addr,
    output dbg_rw,
    output dbg_step,
    output [7:0] dbg_data,
    output [24:0] dbg_sdaddr,
    output [7:0] dbg_rom
);

    wire clk_sys = CLK_57;

    wire [12:0] SDRAM_A;
    wire [15:0] SDRAM_DQ;
    wire SDRAM_DQML, SDRAM_DQMH, SDRAM_nWE, SDRAM_nCAS, SDRAM_nRAS, SDRAM_nCS, SDRAM_CKE;
    wire [1:0] SDRAM_BA;

    sdr_model sdr(
        .clk(SDRAM_CLK), .A(SDRAM_A), .BA(SDRAM_BA), .DQ(SDRAM_DQ),
        .DQML(SDRAM_DQML), .DQMH(SDRAM_DQMH), .nWE(SDRAM_nWE), .nCAS(SDRAM_nCAS),
        .nRAS(SDRAM_nRAS), .nCS(SDRAM_nCS), .CKE(SDRAM_CKE)
    );

    wire [24:0] sdram_cpu_addr;
    wire [15:0] sdram_dout;
    wire [7:0] sdram_cpu_din;
    wire sdram_cpu_req, sdram_cpu_rnw, sdram_cpu_ack, sdram_cpu_ready;
    wire [24:0] sdram_vid_addr;
    wire sdram_vid_req, sdram_vid_ack, sdram_vid_ready;
    wire sdram_busy;
    wire [24:0] sdram_aux_addr;
    wire [7:0] sdram_aux_din;
    wire sdram_aux_req, sdram_aux_rnw, sdram_aux_ack, sdram_aux_ready;

    sdram_32r8w sdram(
        .init(reset_pll),
        .clk(CLK_114),
        .SDRAM_DQ(SDRAM_DQ), .SDRAM_A(SDRAM_A), .SDRAM_DQML(SDRAM_DQML), .SDRAM_DQMH(SDRAM_DQMH),
        .SDRAM_BA(SDRAM_BA), .SDRAM_nCS(SDRAM_nCS), .SDRAM_nWE(SDRAM_nWE), .SDRAM_nRAS(SDRAM_nRAS),
        .SDRAM_nCAS(SDRAM_nCAS), .SDRAM_CKE(SDRAM_CKE),
        .sdram_cpu_addr(sdram_cpu_addr), .sdram_dout(sdram_dout), .sdram_cpu_din(sdram_cpu_din),
        .sdram_cpu_req(sdram_cpu_req), .sdram_cpu_rnw(sdram_cpu_rnw), .sdram_cpu_ack(sdram_cpu_ack),
        .sdram_cpu_ready(sdram_cpu_ready),
        .sdram_vid_addr(sdram_vid_addr), .sdram_vid_req(sdram_vid_req), .sdram_vid_ack(sdram_vid_ack),
        .sdram_vid_ready(sdram_vid_ready),
        .sdram_aux_addr(sdram_aux_addr), .sdram_aux_din(sdram_aux_din), .sdram_aux_req(sdram_aux_req),
        .sdram_aux_rnw(sdram_aux_rnw), .sdram_aux_ack(sdram_aux_ack), .sdram_aux_ready(sdram_aux_ready),
        .sdram_busy(sdram_busy)
    );

    // the PLL "locks" a little after power up, as in the top level
    reg [7:0] lock_cnt = 0;
    always @(posedge clk_sys) if (lock_cnt != 8'hFF) lock_cnt <= lock_cnt + 1'd1;
    wire reset_pll = lock_cnt != 8'hFF;

    wire [15:0] tape_addr;
    wire [7:0] tape_data;

    sdram_aux sdram_aux(
        .clk(CLK_114),
        .ioctl_download(ioctl_download), .ioctl_wr(ioctl_wr), .ioctl_index(ioctl_index),
        .ioctl_addr(ioctl_addr), .ioctl_dout(ioctl_dout),
        .tape_addr(tape_addr), .tape_data(tape_data),
        .aux_addr(sdram_aux_addr), .aux_din(sdram_aux_din), .aux_req(sdram_aux_req),
        .aux_rnw(sdram_aux_rnw), .aux_ack(sdram_aux_ack), .aux_ready(sdram_aux_ready),
        .sdram_dout(sdram_dout)
    );

    wire programmed_reset_n, programmed_ee, amw_ack;

    EE_Cold_Bt ee_cold_bt(
        .CLK(CLK_14), .RESET(1'b0), .Display_EE(1'b0), .Cold_Boot(amw_ack),
        .RESET_to_COCO_N(programmed_reset_n), .EE_to_COCO(programmed_ee)
    );

    wire [31:0] core_sd_lba[7];
    wire [5:0] core_sd_blk_cnt[7];
    wire [6:0] core_sd_rd, core_sd_wr;
    wire [7:0] core_sd_buff_din[7];
    wire clk_q, cas_relay, casdout;
    wire [15:0] audio_right;

    wire [1:0] mpi = mpi_sel + 1'b1;
    wire [9:0] switch = {2'b00, 2'b00, 1'b0, 1'b0, 1'b0, mpi, 1'b0};

    coco3fpga coco3(
        .CLK_50M(1'b0), .CLK_114(CLK_114), .CLK_57(CLK_57), .CLK_28(CLK_28), .CLK_14(CLK_14),
        .COCO_RESET_N(~(reset | reset_pll) & programmed_reset_n),
        .RED_O(r), .GREEN_O(g), .BLUE_O(b), .H_SYNC(hs), .V_SYNC(vs),
        .HBLANK(hblank), .VBLANK(vblank), .PIX_CLK(pix_clk),
        .EE_N(programmed_ee), .PHASE(1'b0),
        .ps2_clk(ps2_clk), .ps2_data(ps2_data), .ps2_mouse(25'd0),
        .joy_use_dpad(1'b0), .joy1(16'd0), .joy2(16'd0), .joya1(16'h8080), .joya2(16'h8080),
        .SWAP_M_J(1'b0), .P_SWITCH(4'hF), .SWITCH(switch),
        .SOUND_LEFT(audio), .SOUND_RIGHT(audio_right),
        .ioctl_addr(ioctl_addr), .ioctl_data(ioctl_dout), .ioctl_download(ioctl_download),
        .ioctl_index({8'd0, ioctl_index}), .ioctl_wr(ioctl_wr),
        .sdram_sz(16'h8000),
        .img_mounted(7'd0), .img_readonly(1'b0), .img_size(64'd0),
        .sd_lba(core_sd_lba), .sd_blk_cnt(core_sd_blk_cnt), .sd_rd(core_sd_rd), .sd_wr(core_sd_wr),
        .sd_ack(7'd0), .sd_buff_addr(9'd0), .sd_buff_dout(8'd0), .sd_buff_din(core_sd_buff_din),
        .sd_buff_wr(1'b0),
        .GPIO(), .PROBE_O(), .PROBE_I(7'd0),
        .clk_Q_out(clk_q), .cas_relay(cas_relay), .casdout(casdout),
        .sdram_cpu_addr(sdram_cpu_addr), .sdram_dout(sdram_dout), .sdram_cpu_din(sdram_cpu_din),
        .sdram_cpu_req(sdram_cpu_req), .sdram_cpu_rnw(sdram_cpu_rnw), .sdram_cpu_ack(sdram_cpu_ack),
        .sdram_cpu_ready(sdram_cpu_ready),
        .sdram_vid_addr(sdram_vid_addr), .sdram_vid_req(sdram_vid_req), .sdram_vid_ack(sdram_vid_ack),
        .sdram_vid_ready(sdram_vid_ready), .sdram_busy(sdram_busy),
        .AMW_Trigger(1'b0), .AMW_ACK(amw_ack),
        .RTC(65'd0), .F_Turbo(1'b0), .turbo_speed(turbo_speed), .assigned_turbo_speed(),
        .Mem_Size(3'd0), .AUTO_MODE(2'd0), .Config_Data(72'd0), .Display_Debug(1'b0),
        .UART_TXD(), .UART_RXD(1'b1), .UART_RTS(), .UART_CTS(1'b0), .UART_DTR(), .UART_DSR(1'b0)
    );

    cassette cassette(
        .clk(clk_sys), .Q(clk_q), .rewind(ioctl_download && ioctl_index == 8'd2), .en(cas_relay),
        .sdram_addr(tape_addr), .sdram_data(tape_data), .data(casdout)
    );

    assign dbg_addr = coco3.ADDRESS;
    assign dbg_rw = coco3.RW_N;
    assign dbg_step = coco3.cpu_e;
    assign dbg_data = coco3.RW_N ? coco3.cpu_d : coco3.DATA_OUT;
    assign dbg_sdaddr = coco3.sdram_cpu_addr;
    assign dbg_rom = {coco3.ROM, coco3.RAM, coco3.ROM_SEL, coco3.CART_SEL, coco3.ENA_PAK, coco3.ENA_DSK, coco3.ENA_DISK2};

endmodule
