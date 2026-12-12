`timescale 1ps/1ps
// rtl/slowram_psram.sv against the PSRAM model: random CPU reads and writes at 1 MHz
// (half of them in the video areas) and a VGC-like reader in SHR and Apple II modes,
// both checked against a shadow memory. A video byte may lag a CPU write by up to
// LAG ps (the write reaches the line buffer when the PSRAM write is done; 600 ns passes).
// Sound: a DOC read every 16 clk_sys checked at the DOC's deadline (14 clocks later), and
// GLU reads and writes through its cache.
// 600 lines (two frames) take ~25 s.
//   cd apple2gs/sim
//   iverilog -g2012 -P tb_slowram.LINES=600 -o tb -s tb_slowram tb_slowram.sv ../rtl/slowram_psram.sv \
//       ../../common/psram/psram.sv ../../common/psram/sim/psram_model.v \
//       ../../common/psram/sim/altddio_out.v && vvp -n tb
module tb_slowram;
parameter integer LINES = 40;
parameter integer LATE_WE = 1;              // write cycles raise cpu_we a few clocks late
parameter real LAG = 1000000.0;
parameter real TOUT = 1200.0, TIN = 600.0, TACLK = 3500.0, TKOH = 1600.0;
localparam real T = 8730.0;                 // 114.55 MHz

reg clk_mem = 0;
reg clk_vid = 0;
reg clk_sys = 0;
integer div = 0;
always begin
    #(T / 2) clk_mem = 1;
    if (div % 2 == 0) clk_vid = ~clk_vid;
    if (div % 4 == 0) clk_sys = ~clk_sys;
    div = div + 1;
    #(T / 2) clk_mem = 0;
end

reg ce_pix = 0;
always @(posedge clk_vid) ce_pix <= ~ce_pix;

// PSRAM pins with board delays (as common/psram/sim/tb_psram.sv)
wire [3:0] sio_f;
wire [3:0] sio_c;
wire ce_f;
wire pclk_f;
wire ce_c;
wire pclk_c;
assign #(TOUT) ce_c = ce_f;
assign #(TOUT) pclk_c = pclk_f;
genvar gi;
generate for (gi = 0; gi < 4; gi = gi + 1) begin : b
    assign #(TOUT) sio_c[gi] = dut.psram.sio_oe[gi] ? dut.psram.sio_o[gi] : 1'bz;
    assign #(TIN) sio_f[gi] = chip.oe && chip.o[gi] !== 1'bx ? chip.o[gi] :
        dut.psram.sio_oe[gi] ? dut.psram.sio_o[gi] : 1'b0;
end endgenerate
psram_model #(.TACLK(TACLK), .TKOH(TKOH)) chip(.clk(pclk_c), .ce_n(ce_c), .sio(sio_c));

reg init = 1;
reg reset = 1;
reg phi2 = 0;
reg [16:0] cpu_addr = 0;
reg [7:0] cpu_din = 0;
wire [7:0] cpu_dout;
reg cpu_cs = 0;
reg cpu_we = 0;
wire cpu_stall;
reg [16:0] vid_addr = 0;
wire [7:0] vid_data;
reg [9:0] vid_h = 0;
reg [8:0] vid_v = 9'd250;
reg shrg = 0;

slowram_psram dut(
    .clk_mem(clk_mem),
    .clk_sys(clk_sys),
    .clk_vid(clk_vid),
    .ce_pix(ce_pix),
    .init(init),
    .reset(reset),
    .phi2(phi2),
    .cpu_addr(cpu_addr),
    .cpu_din(cpu_din),
    .cpu_dout(cpu_dout),
    .cpu_cs(cpu_cs),
    .cpu_we(cpu_we),
    .cpu_stall(cpu_stall),
    .snd_doc_rd(snd_doc_rd),
    .snd_doc_addr(snd_doc_addr),
    .snd_doc_q(snd_doc_q),
    .snd_glu_addr(snd_glu_addr),
    .snd_glu_wr(snd_glu_wr),
    .snd_glu_din(snd_glu_din),
    .snd_glu_q(snd_glu_q),
    .snd_glu_ready(snd_glu_ready),
    .vid_addr(vid_addr),
    .vid_data(vid_data),
    .vid_h(vid_h),
    .vid_v(vid_v),
    .shrg(shrg),
    .PSRAM_CLK(pclk_f),
    .PSRAM_SIO(sio_f),
    .PSRAM_CE(ce_f)
);

reg snd_doc_rd = 0;
reg [15:0] snd_doc_addr = 0;
wire [7:0] snd_doc_q;
reg [15:0] snd_glu_addr = 0;
reg snd_glu_wr = 0;
reg [7:0] snd_glu_din = 0;
wire [7:0] snd_glu_q;
wire snd_glu_ready;

reg [7:0] shadow [0:131071];
reg [7:0] snd_shadow [0:65535];
realtime t_wr [0:131071];
integer i;
initial begin
    for (i = 0; i < 131072; i = i + 1) begin
        shadow[i] = $random;
        chip.mem[i] = shadow[i];
        if (i < 65536) begin
            snd_shadow[i] = $random;
            chip.mem[32'h20000 + i] = snd_shadow[i];
        end
        t_wr[i] = -1.0e12;
    end
end

///////////////////////////////////////////////////////////////////
// VGC-like reader: address on a ce_pix edge, data checked two ce_pix edges later

localparam HTOTAL = 911;
localparam BL = 44;
localparam BR = 684;
localparam BLE = 84;

function automatic [15:0] lineaddr(input [7:0] y, input hires, input page2);
    reg [6:0] o;
    begin
        o = y[7:6] == 2'd0 ? 7'd0 : y[7:6] == 2'd1 ? 7'd40 : 7'd80;
        lineaddr = hires ? {1'b0, page2, ~page2, y[2:0], y[5:3], o} :
            {4'b0, page2, ~page2, y[5:3], o};
    end
endfunction

reg [7:0] scb;
reg hires = 0;
reg page2 = 0;
// chk_set marks the address set on this edge; p_* hold it for the check one edge later
reg chk_set = 0;
reg [16:0] p_addr;
reg p_chk = 0;
realtime p_t;
integer vreads = 0;
integer verrs = 0;
integer lines = 0;
reg checking = 0;

wire [7:0] y = vid_v[8] ? vid_v[7:0] : 8'd0;

always @(posedge clk_vid) if (ce_pix) begin
    // data for the address set two ce_pix edges ago (p_* took it one edge ago)
    if (p_chk && checking) begin
        vreads = vreads + 1;
        if (vid_data !== shadow[p_addr] && t_wr[p_addr] < p_t - LAG) begin
            verrs = verrs + 1;
            if (verrs < 10)
                $display("%t video %s V=%0d H=%0d %h: got %h want %h", $realtime, shrg ? "SHR" : "II",
                    vid_v, vid_h, p_addr, vid_data, shadow[p_addr]);
        end
    end
    p_addr <= vid_addr;
    p_chk <= chk_set;
    p_t <= $realtime;

    // beam
    if (vid_h == HTOTAL) begin
        vid_h <= 0;
        vid_v <= vid_v == 9'd511 ? 9'd250 : vid_v + 9'd1;
        lines = lines + 1;
        if (lines == 4)
            checking = 1;
        if (lines % 5 == 0) begin
            shrg <= ~shrg;
            hires <= $random;
            page2 <= $random;
        end
    end else begin
        vid_h <= vid_h + 10'd1;
    end

    // address for this pixel
    chk_set <= 1'b0;
    if (shrg) begin
        if (vid_h == HTOTAL - 4) begin
            vid_addr <= {9'h19d, 8'(vid_v[7:0] + 8'd1)};
            chk_set <= 1'b1;
        end else if (vid_h == HTOTAL - 1 || vid_h < 31) begin
            vid_addr <= 17'h19e00 + {8'd0, shadow[{9'h19d, 8'(vid_v[7:0] + (vid_h < 31 ? 8'd0 : 8'd1))}][3:0], 5'd0}
                + (vid_h == HTOTAL - 1 ? 17'd0 : vid_h + 17'd1);
            chk_set <= 1'b1;
        end else if (vid_h >= BL && vid_h < BR) begin
            vid_addr <= 17'h12000 + vid_v[7:0] * 17'd160 + (vid_h - BL) / 4;
            chk_set <= 1'b1;
        end
    end else if (vid_h >= BLE - 2 && vid_h < BLE + 560) begin
        // 80 columns: main and aux alternate every 7 pixels
        vid_addr <= {((vid_h - BLE + 2) / 7) % 2 == 1, 16'(lineaddr(y, hires, page2) + (vid_h - BLE + 2) / 14)};
        chk_set <= 1'b1;
    end
end

///////////////////////////////////////////////////////////////////
// CPU: one access per 1 MHz cycle (14 clk_sys), phi2 at its end; stalls stretch it

integer cyc = 0;
integer cerrs = 0;
integer creads = 0;
integer cwrites = 0;
integer stalls = 0;
reg [3:0] sub = 0;

reg cyc_we = 0;
task automatic new_cycle;
    reg [16:0] a;
    begin
        case ($urandom % 5)
            4: a = cpu_addr;                // again, often a write after a read
            0: a = {1'b0, 5'b00001, 11'($urandom)} & 17'h007ff | 17'h00400;
            1: a = {1'b1, 16'h2000 + 16'($urandom % 16'h7e00)};
            2: a = {1'b0, 16'h2000 + 16'($urandom % 16'h4000)};
            default: a = 17'($urandom);
        endcase
        cpu_addr <= a;
        cyc_we = $urandom % 3 == 0;
        cpu_we <= LATE_WE ? 1'b0 : cyc_we;
        cpu_din <= $urandom;
        cpu_cs <= $urandom % 8 != 0;
    end
endtask

always @(posedge clk_sys) begin
    phi2 <= 1'b0;
    if (LATE_WE && sub == 4'd5 && cyc_we)
        cpu_we <= 1'b1;
    if (!reset) begin
        sub <= sub == 4'd13 ? 4'd0 : sub + 4'd1;
        if (sub == 4'd12)
            phi2 <= 1'b1;
    end
end

// at phi2 the cycle ends unless stalled
always @(posedge clk_sys) if (phi2 && !reset) begin
    if (cpu_stall) begin
        stalls = stalls + 1;
    end else begin
        if (cpu_cs && cpu_we) begin
            shadow[cpu_addr] = cpu_din;
            t_wr[cpu_addr] = $realtime;
            cwrites = cwrites + 1;
        end else if (cpu_cs) begin
            creads = creads + 1;
            if (cpu_dout !== shadow[cpu_addr]) begin
                cerrs = cerrs + 1;
                if (cerrs < 10)
                    $display("%t CPU read %h: got %h want %h", $realtime, cpu_addr, cpu_dout,
                        shadow[cpu_addr]);
            end
        end
        cyc = cyc + 1;
        new_cycle();
    end
end

///////////////////////////////////////////////////////////////////
// sound: DOC slot of 16 clk_sys; the read request is sampled at slot clock 3 and the byte
// taken at clock 17 (the next slot's clock 1). The GLU acts at slot clock 0 when ready.

integer slot = 0;
integer derrs = 0;
integer dreads = 0;
integer gerrs = 0;
integer greads = 0;
integer gwrites = 0;
integer gwaits = 0;
reg [15:0] doc_pend;
reg doc_pend_v = 0;
reg glu_rd_pend = 0;

always @(posedge clk_sys) if (!reset) begin
    slot <= (slot + 1) % 16;
    snd_doc_rd <= 1'b0;
    snd_glu_wr <= 1'b0;
    if (slot == 1 && doc_pend_v) begin
        dreads = dreads + 1;
        if (snd_doc_q !== snd_shadow[doc_pend]) begin
            derrs = derrs + 1;
            if (derrs < 10)
                $display("%t DOC read %h: got %h want %h", $realtime, doc_pend, snd_doc_q,
                    snd_shadow[doc_pend]);
        end
    end
    if (slot == 2) begin
        snd_doc_addr <= $urandom;
        snd_doc_rd <= 1'b1;
    end
    if (slot == 3) begin
        doc_pend <= snd_doc_addr;
        doc_pend_v <= 1'b1;
    end
    if (slot == 0) begin
        if (glu_rd_pend) begin
            if (snd_glu_ready) begin
                greads = greads + 1;
                glu_rd_pend <= 1'b0;
                if (snd_glu_q !== snd_shadow[snd_glu_addr]) begin
                    gerrs = gerrs + 1;
                    if (gerrs < 10)
                        $display("%t GLU read %h: got %h want %h", $realtime, snd_glu_addr,
                            snd_glu_q, snd_shadow[snd_glu_addr]);
                end
            end else begin
                gwaits = gwaits + 1;
            end
        end else begin
            case ($urandom % 4)
                0: begin
                    // write, often to the address read before
                    snd_glu_din <= $urandom;
                    snd_glu_wr <= 1'b1;
                    gwrites = gwrites + 1;
                end
                1: begin
                    snd_glu_addr <= $urandom % 64;
                    glu_rd_pend <= 1'b1;
                end
                2: begin
                    snd_glu_addr <= snd_glu_addr + 16'd1;
                    glu_rd_pend <= 1'b1;
                end
                default: ;
            endcase
        end
    end
end
always @(posedge clk_sys) if (snd_glu_wr)
    snd_shadow[snd_glu_addr] = snd_glu_din;
// the DOC address may be one just written by the GLU
always @(posedge clk_sys) if (snd_glu_wr && snd_glu_addr == doc_pend)
    doc_pend_v <= 1'b0;

initial begin
    #(T * 20);
    init = 0;
    // PSRAM start-up: 150 us
    #160000000;
    reset = 0;
    wait (lines == LINES);
    $display("lines %0d, video reads %0d errors %0d; CPU cycles %0d reads %0d writes %0d stalls %0d errors %0d; PSRAM model errors %0d",
        lines, vreads, verrs, cyc, creads, cwrites, stalls, cerrs, chip.errs);
    $display("DOC reads %0d errors %0d; GLU reads %0d writes %0d waiting slots %0d errors %0d",
        dreads, derrs, greads, gwrites, gwaits, gerrs);
    if (verrs == 0 && cerrs == 0 && derrs == 0 && gerrs == 0 && chip.errs == 0)
        $display("PASS");
    else
        $display("FAIL");
    $finish;
end

endmodule
