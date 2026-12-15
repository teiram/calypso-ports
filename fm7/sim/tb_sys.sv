// fm7_sys with a model of the SDRAM chip, for sim_main.cpp
module tb_sys(
    input clk,
    input clk_ram,
    input locked,
    input reset,
    input fm8,
    input romset,
    input [1:0] bootrom_sel,
    input tape_turbo,
    input rom_download,
    input tape_download,
    input ioctl_wr,
    input [24:0] ioctl_addr,
    input [7:0] ioctl_dout,
    input [10:0] ps2_key,
    input [1:0] img_mounted,
    input [63:0] img_size,
    output [31:0] sd_lba0,
    output [31:0] sd_lba1,
    output [1:0] sd_rd,
    output [1:0] sd_wr,
    input [1:0] sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_buff_dout,
    output [7:0] sd_buff_din0,
    output [7:0] sd_buff_din1,
    input sd_buff_wr,
    output ce_pix,
    output [2:0] grb,
    output hblank,
    output vblank,
    output signed [15:0] audio,
    output tape_playing,
    output tape_out,
    output tape_motor,
    output [31:0] held_main,
    output [31:0] late_fetch
);
    wire [11:0] sd_a;
    wire [1:0] sd_ba, sd_dqm;
    wire ncs, nras, ncas, nwe, oe;
    wire [15:0] dq_o;
    reg [15:0] dq_i;
    wire [31:0] lba [2];
    wire [7:0] din [2];
    wire [2:0] di [2];
    assign di[0] = 0;
    assign di[1] = 0;
    assign sd_lba0 = lba[0];
    assign sd_lba1 = lba[1];
    assign sd_buff_din0 = din[0];
    assign sd_buff_din1 = din[1];

    fm7_sys dut(
        .sd_a(sd_a), .sd_ba(sd_ba), .sd_dqm(sd_dqm), .sd_ncs(ncs), .sd_nras(nras), .sd_ncas(ncas),
        .sd_nwe(nwe), .sd_dq_o(dq_o), .sd_dq_oe(oe), .sd_dq_i(dq_i),
        .tape_rewind(1'b0), .tape_audio(1'b0), .joykey_en(1'b0),
        .joystick_0(12'd0), .joystick_1(12'd0), .img_readonly(1'b0), .disk_index(di),
        .sd_lba(lba), .sd_buff_din(din), .hsync_n(), .vsync_n(), .no_rom(), .*);

    // chip: commands sampled half a clock after they leave, CL2. Random contents at power on.
    reg [15:0] mem [0:4194303];
    reg [11:0] row [0:3];
    reg [3:0] open = 0;
    reg [15:0] p0, p1;
    reg v0 = 0, v1 = 0;
    integer i;
    initial for (i = 0; i < 4194304; i = i + 1) mem[i] = $urandom;
    wire [21:0] ma = {sd_ba, row[sd_ba], sd_a[7:0]};
    always @(negedge clk_ram) begin
        dq_i <= v1 ? p1 : 16'hdead;
        {v1, p1} <= {v0, p0};
        v0 <= 0;
        if (!ncs) case ({nras, ncas, nwe})
            3'b011: begin
                if (open[sd_ba]) $display("ACTIVE on an open bank");
                row[sd_ba] <= sd_a; open[sd_ba] <= 1;
            end
            3'b101: begin
                if (!open[sd_ba]) $display("READ on a closed bank");
                {v0, p0} <= {1'b1, mem[ma]};
                if (sd_a[10]) open[sd_ba] <= 0;
            end
            3'b100: begin
                if (!open[sd_ba] || !oe) $display("bad WRITE");
                if (!sd_dqm[0]) mem[ma][7:0] <= dq_o[7:0];
                if (!sd_dqm[1]) mem[ma][15:8] <= dq_o[15:8];
                if (sd_a[10]) open[sd_ba] <= 0;
            end
            3'b010: open <= 0;
            3'b001: if (open != 0) $display("REFRESH with open banks");
            default: ;
        endcase
    end

    // clocks the main CPU was held, and cells that were not in on time
    reg [31:0] hm = 0, lf = 0;
    always @(posedge clk) begin
        if (dut.core.main_held) hm <= hm + 1;
        if (dut.core.video.ce_pix && dut.core.video.xx[2:0] == 3'd7 && dut.req[0] != dut.ack[0]) lf <= lf + 1;
    end
    assign tape_out = dut.core.PERIPHERAL.m10[0];
    assign tape_motor = dut.motor;
    assign held_main = hm;
    assign late_fetch = lf;
endmodule
