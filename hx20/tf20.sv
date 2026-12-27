// tf20.sv of the MiSTer core, with the 64 KB of RAM in the SDRAM and single blocks from the SD card
//
// Epson TF-20 terminal floppy: the unit with its own computer that connects
// to the HX-20's high-speed serial port.
//
// This is the machine, not its protocol: a Z80A at 4 MHz with 64 KB RAM and
// a 2 KB boot ROM, a uPD765A floppy controller, a uPD7201 serial controller
// at 38400 baud and two SD-320 drives. The ROM boots TFDOS and the program
// that answers the HX-20 from the disk in drive A, as on the real unit.
// From the schematics (TFX and FDHC boards) and the TF-20 Technical Manual.
//
//   I/O   F0/F1  uPD7201 channel A data/control: the HX-20
//         F2/F3  uPD7201 channel B: not connected, its input is high
//         F6 rd  boot ROM off, RAM everywhere (until the next reset)
//         F7 rd  DIP switches in D0-D3, 0 = ON; all ON: drives A: and B:
//         F8     read or write: terminal count to the uPD765;
//                write: D0 = drive motors on
//         FA/FB  uPD765 main status/data
//   Memory: the ROM is read at 0000-07FF after reset; writes go to the RAM
//   Interrupt: the uPD765's. The board drives only D7 (low) during the
//         acknowledge, so in mode 0 the Z80 takes 7F, LD A,A: the interrupt
//         just ends a HALT.
//   One wait state in every M1 cycle.
module tf20 #(
    parameter integer CLK_KHZ = 50_000
) (
    input  wire        clk,
    input  wire        reset,        // power off
    input  wire        ce_16x,       // 614.4 kHz, the baud clock x 16

    input  wire        rxd,          // from the HX-20
    output wire        txd,

    // boot ROM, 2 KB
    input  wire        rom_wr,
    input  wire [10:0] rom_addr,
    input  wire [7:0]  rom_data,

    // RAM, 64 KB outside: a pulse asks, and mem_done answers
    output reg         mem_rd,
    output reg         mem_wr,
    output reg  [15:0] mem_addr,
    output reg  [7:0]  mem_din,
    input  wire [7:0]  mem_dout,
    input  wire        mem_done,

    // drives A: (0) and B: (1), hps_io virtual drives
    input  wire  [1:0] img_mounted,
    input  wire        img_readonly,
    input  wire [63:0] img_size,
    output wire [31:0] sd_lba      [0:1],
    output wire  [1:0] sd_rd,
    output wire  [1:0] sd_wr,
    input  wire  [1:0] sd_ack,
    input  wire [8:0]  sd_buff_addr,
    input  wire  [7:0] sd_buff_dout,
    output wire  [7:0] sd_buff_din [0:1],
    input  wire        sd_buff_wr,

    output wire        busy          // writing to the SD card
);
    // ------------------------------------------------------------- clock
    // Two enables per Z80 clock.
    localparam integer CPU_KHZ = 4_000;
    reg [16:0] phi_acc = 17'd0;
    reg        phi = 1'b0, cen_p = 1'b0, cen_n = 1'b0;
    wire [16:0] phi_next = phi_acc + 17'(2 * CPU_KHZ);
    always @(posedge clk) begin
        cen_p <= 1'b0;
        cen_n <= 1'b0;
        if (phi_next >= 17'(CLK_KHZ)) begin
            phi_acc <= phi_next - 17'(CLK_KHZ);
            phi     <= ~phi;
            cen_p   <= ~phi;
            cen_n   <= phi;
        end else phi_acc <= phi_next;
    end

    // --------------------------------------------------------------- Z80
    wire [15:0] a;
    wire [7:0]  cpu_do;
    reg  [7:0]  cpu_di;
    wire        m1_n, mreq_n, iorq_n, rd_n, wr_n;
    wire        fdc_irq;

    reg [1:0] m1_cnt;
    always @(posedge clk) begin
        if (reset || m1_n)              m1_cnt <= 2'd0;
        else if (cen_n && !(&m1_cnt))   m1_cnt <= m1_cnt + 2'd1;
    end
    wire mem_wait;
    wire wait_n = !(!m1_n && m1_cnt == 2'd1) && !mem_wait;

    T80pa
`ifndef VERILATOR
        #(.Mode(0), .R800_MULU(0))
`endif
    cpu (
        .RESET_n(~reset), .R800_mode(1'b0), .CLK(clk), .CEN_p(cen_p), .CEN_n(cen_n),
        .WAIT_n(wait_n), .INT_n(~fdc_irq), .NMI_n(1'b1), .BUSRQ_n(1'b1),
        .M1_n(m1_n), .MREQ_n(mreq_n), .IORQ_n(iorq_n), .RD_n(rd_n), .WR_n(wr_n),
        .RFSH_n(), .HALT_n(), .BUSAK_n(), .OUT0(1'b0),
        .A(a), .DI(cpu_di), .DO(cpu_do), .REG(), .DIRSet(1'b0), .DIR(212'd0)
    );

    // Bus strobes, one clock each: a write as soon as the cycle starts, the
    // side effect of a read when it ends.
    wire io_rd = !iorq_n && !rd_n;
    wire io_wr = !iorq_n && !wr_n && m1_n;
    reg  io_rd_q, io_wr_q;
    reg  [7:0] io_a_q;
    always @(posedge clk) begin
        io_rd_q <= io_rd & ~reset;
        io_wr_q <= io_wr & ~reset;
        if (io_rd || io_wr) io_a_q <= a[7:0];
    end
    wire io_rd_end = io_rd_q && !io_rd;
    wire io_wr_beg = io_wr && !io_wr_q;

    wire sel_sio = (a[7:2] == 6'b1111_00);
    wire sel_dip = (a[7:0] == 8'hF7);
    wire sel_fdc = (a[7:1] == 7'b1111_101);

    // ------------------------------------------------------------ memory
    // A write ends by itself before the next access; a read holds the Z80.
    wire ram_ask = !mreq_n && (!rd_n || !wr_n);
    reg  ram_ask_q, ram_ready;
    assign mem_wait = !mreq_n && !rd_n && !ram_ready;
    always @(posedge clk) begin
        mem_rd    <= 1'b0;
        mem_wr    <= 1'b0;
        ram_ask_q <= ram_ask & ~reset;
        if (reset || !ram_ask) ram_ready <= 1'b0;
        else if (mem_done)     ram_ready <= 1'b1;
        if (ram_ask && !ram_ask_q && !reset) begin
            mem_rd   <= !rd_n;
            mem_wr   <= !wr_n;
            mem_addr <= a;
            mem_din  <= cpu_do;
        end
    end
    (* ramstyle = "M9K, no_rw_check" *) reg  [7:0] rom [0:2047];
    reg  [7:0] rom_q;
    always @(posedge clk) begin
        if (rom_wr) rom[rom_addr] <= rom_data;
        rom_q <= rom[a[10:0]];
    end
    reg rom_on;
    always @(posedge clk) begin
        if (reset) rom_on <= 1'b1;
        else if (io_rd_end && io_a_q == 8'hF6) rom_on <= 1'b0;
    end

    wire [7:0] sio_a_q, sio_b_q, fdc_q;
    always @(*) begin
        if (!iorq_n && !m1_n)  cpu_di = 8'h7F;
        else if (!iorq_n) begin
            if (sel_sio)       cpu_di = a[1] ? sio_b_q : sio_a_q;
            else if (sel_dip)  cpu_di = 8'hF0;
            else if (sel_fdc)  cpu_di = fdc_q;
            else               cpu_di = 8'hFF;
        end else if (rom_on && a[15:11] == 5'd0) cpu_di = rom_q;
        else                   cpu_di = mem_dout;
    end

    // ------------------------------------------------------------ serial
    upd7201_channel sio_a (
        .clk(clk), .reset(reset), .ce_16x(ce_16x), .cd(io_rd_end ? io_a_q[0] : a[0]),
        .rd(io_rd_end && io_a_q[7:1] == 7'b1111_000),
        .wr(io_wr_beg && a[7:1] == 7'b1111_000),
        .din(cpu_do), .dout(sio_a_q), .rxd(rxd), .txd(txd)
    );
    upd7201_channel sio_b (
        .clk(clk), .reset(reset), .ce_16x(ce_16x), .cd(io_rd_end ? io_a_q[0] : a[0]),
        .rd(io_rd_end && io_a_q[7:1] == 7'b1111_001),
        .wr(io_wr_beg && a[7:1] == 7'b1111_001),
        .din(cpu_do), .dout(sio_b_q), .rxd(1'b1), .txd()
    );

    // ------------------------------------------------------------ floppy
    reg  motor;
    wire tc = (io_rd_end && io_a_q == 8'hF8) || (io_wr_beg && a[7:0] == 8'hF8);
    always @(posedge clk) begin
        if (reset) motor <= 1'b0;
        else if (io_wr_beg && a[7:0] == 8'hF8) motor <= cpu_do[0];
    end

    wire [3:0] step;
    wire       step_in;
    wire [1:0] us;
    wire       hd, we, wdone;
    wire [3:0] wsec;
    wire [7:0] waddr, wdata;
    wire [1:0] d_trk0, d_wp, d_cell, d_index, d_insec, d_busy;
    wire [3:0] d_sec [0:1];
    wire [8:0] d_off [0:1];
    wire [5:0] d_cyl [0:1];
    wire [7:0] d_q   [0:1];
    // Units 2 and 3 are not there: no answer on any line.
    wire       here = !us[1];
    wire       s    = us[0];
    assign busy = |d_busy;

    upd765 #(.CLK_KHZ(CLK_KHZ)) fdc (
        .clk(clk), .reset(reset), .a0(io_rd_end ? io_a_q[0] : a[0]),
        .rd(io_rd_end && io_a_q[7:1] == 7'b1111_101),
        .wr(io_wr_beg && sel_fdc),
        .din(cpu_do), .dout(fdc_q), .irq(fdc_irq), .tc(tc),
        .step(step), .step_in(step_in), .trk0({2'b00, d_trk0}),
        .us(us), .hd(hd),
        .wprot(here && d_wp[s]),
        .cell_end(here && d_cell[s]), .index(here && d_index[s]), .in_sector(here && d_insec[s]),
        .sec(d_sec[s]), .off(d_off[s]), .cyl(d_cyl[s]), .rdata(d_q[s]),
        .we(we), .wsec(wsec), .waddr(waddr), .wdata(wdata), .wdone(wdone)
    );

    genvar g;
    generate for (g = 0; g < 2; g = g + 1) begin : drv
        tf20_drive #(
            .CELL_CLKS(CLK_KHZ * 32 / 1000),
            .SPINUP_CLKS(CLK_KHZ * 500),
            .SETTLE_CLKS(CLK_KHZ * 15)
        ) drive (
            .clk(clk),
            .img_mounted(img_mounted[g]), .img_readonly(img_readonly), .img_size(img_size),
            .sd_lba(sd_lba[g]), .sd_rd(sd_rd[g]), .sd_wr(sd_wr[g]),
            .sd_ack(sd_ack[g]), .sd_buff_addr(sd_buff_addr), .sd_buff_dout(sd_buff_dout),
            .sd_buff_din(sd_buff_din[g]), .sd_buff_wr(sd_buff_wr),
            .motor(motor), .step(step[g]), .step_in(step_in), .head(hd),
            .trk0(d_trk0[g]), .wprot(d_wp[g]),
            .cell_end(d_cell[g]), .index(d_index[g]), .in_sector(d_insec[g]),
            .sec(d_sec[g]), .off(d_off[g]), .cyl(d_cyl[g]), .rdata(d_q[g]),
            .we(we && here && s == g[0]), .wsec(wsec), .waddr(waddr), .wdata(wdata),
            .wdone(wdone && here && s == g[0]), .busy(d_busy[g])
        );
    end endgenerate

`ifdef TF20_TRACE
    // Simulation: every I/O access.
    reg [7:0] din_q;
    always @(posedge clk) begin
        if (io_rd) din_q <= cpu_di;
        if (io_rd_end) $display("%0d R %02X %02X", $time, io_a_q, din_q);
        if (io_wr_beg) $display("%0d W %02X %02X", $time, a[7:0], cpu_do);
    end
`endif
endmodule
