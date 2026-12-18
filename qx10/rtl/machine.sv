// Epson QX-10 with 256 KB of RAM, 128 KB of video RAM, the monochrome board and the MultiFont card

module machine(
    input clk, // 32 MHz, 8 times the CPU
    input clk_vid,
    input reset,
    input hasci,
    input fast_disk,
    input has_multifont,
    input [7:0] dip,
    input [63:0] host_time,
    input persistence,

    input font_wr,
    input [11:0] font_addr,
    input [7:0] font_din,

    // SDRAM, through the arbiter
    output mem_rd,
    output mem_wr,
    output [22:0] mem_addr,
    output [7:0] mem_din,
    input [7:0] mem_dout,
    output vid_rd,
    output [22:4] vid_addr,
    input [127:0] vid_dout,
    input vid_valid,
    output glow_rd,
    output [22:4] glow_raddr,
    input glow_valid,
    output glow_wr,
    output [22:3] glow_waddr,
    output [63:0] glow_din,
    input glow_done,
    output multifont_rd,
    output [22:0] multifont_addr,
    input [7:0] multifont_dout,
    output gdc_rd,
    output gdc_wr,
    output [22:1] gdc_addr,
    output [15:0] gdc_din,
    input [15:0] gdc_dout,
    input gdc_done,

    input key_strobe,
    input key_pressed,
    input key_extended,
    input [7:0] key_code,
    output [7:0] key_leds,

    input [1:0] img_mounted,
    input [31:0] img_size,
    output [31:0] sd_lba,
    output [1:0] sd_rd,
    output [1:0] sd_wr,
    input sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_buff_dout,
    output [7:0] sd_buff_din,
    input sd_buff_wr,

    output motor,
    output sound,

    output hs,
    output vs,
    output hb,
    output vb,
    output [3:0] level
);

    /////////////////  CPU  /////////////////

    reg [2:0] div;
    wire cen_p = div == 3'd0;
    wire cen_n = div == 3'd4;

    initial div = 3'd0;

    always @(posedge clk)
        div <= div + 3'd1;

    wire [15:0] cpu_addr;
    wire m1_n;
    wire mreq_n;
    wire iorq_n;
    wire rd_n;
    wire wr_n;
    wire rfsh_n;
    wire busak_n;
    wire int_req;
    wire hrq;
    wire [7:0] dout;
    reg [7:0] din;
    reg [1:0] m1_cnt;

    // a wait in each fetch, the jumper J6
    wire wait_n = m1_n | m1_cnt[1];

    always @(posedge clk) begin
        if (m1_n)
            m1_cnt <= 2'd0;
        else if (cen_p & ~m1_cnt[1])
            m1_cnt <= m1_cnt + 2'd1;
    end

    T80pa cpu(
        .RESET_n(~reset),
        .CLK(clk),
        .CEN_p(cen_p),
        .CEN_n(cen_n),
        .WAIT_n(wait_n),
        .INT_n(~int_req),
        .NMI_n(1'b1),
        .BUSRQ_n(~hrq),
        .M1_n(m1_n),
        .MREQ_n(mreq_n),
        .IORQ_n(iorq_n),
        .RD_n(rd_n),
        .WR_n(wr_n),
        .RFSH_n(rfsh_n),
        .HALT_n(),
        .BUSAK_n(busak_n),
        .A(cpu_addr),
        .DI(din),
        .DO(dout)
    );

    reg old_m1_n;
    reg old_rd;
    reg old_wr;
    reg old_io_rd;
    reg old_io_wr;
    reg old_inta;
    wire inta = ~m1_n & ~iorq_n & mreq_n;
    wire rd = ~mreq_n & ~rd_n;
    wire wr = ~mreq_n & ~wr_n;
    wire io = ~iorq_n & mreq_n & m1_n;
    wire io_rd = io & ~rd_n;
    wire io_wr = io & ~wr_n;
    wire rd_stb = rd & ~old_rd;
    wire rd_end = ~rd & old_rd;
    wire wr_stb = wr & ~old_wr;
    wire io_wr_stb = io_wr & ~old_io_wr;
    wire io_rd_end = ~io_rd & old_io_rd;
    reg [7:0] port; // it has changed when the read ends

    always @(posedge clk) begin
        old_rd <= rd;
        old_wr <= wr;
        old_io_rd <= io_rd;
        old_io_wr <= io_wr;
        old_inta <= inta & ~reset;
        if (io)
            port <= cpu_addr[7:0];
    end

    wire [7:0] io_addr = io ? cpu_addr[7:0] : port;

    /////////////////  INTERRUPTS  /////////////////

    // The 8259s put a CALL in the bus, and the CPU takes its two last bytes as reads of memory
    reg [1:0] vector_byte;
    wire from_pic = vector_byte != 2'd0 & ~rd_n & m1_n;

    always @(posedge clk) begin
        if (reset)
            vector_byte <= 2'd0;
        else if (~inta & old_inta)
            vector_byte <= 2'd1;
        else if (rd_end & vector_byte != 2'd0)
            vector_byte <= vector_byte == 2'd1 ? 2'd2 : 2'd0;
    end

    wire [7:0] master_dout;
    wire [7:0] slave_dout;
    wire slave_int;
    wire cascade;
    wire [7:0] master_lo;
    wire [7:0] master_hi;
    wire [7:0] slave_lo;
    wire [7:0] slave_hi;
    wire [7:0] vector = cascade ? (vector_byte[0] ? slave_lo : slave_hi) : (vector_byte[0] ? master_lo : master_hi);
    wire ack = inta & ~old_inta;
    wire ack_end = rd_end & vector_byte == 2'd2;
    reg ack_slave;

    always @(posedge clk)
        ack_slave <= ack;

    wire sio_int;
    wire fdc_int;
    wire rtc_int;
    wire printer_int;
    wire [2:0] timer_1;
    wire [2:0] timer_2;

    wire multifont_int;
    wire [7:0] slave_ir = {multifont_int, 1'b0, timer_1[1], 2'b00, rtc_int, 1'b0, printer_int};
    wire [7:0] master_ir = {slave_int, fdc_int, 1'b0, sio_int, 2'b00, timer_1[2], 1'b0};

    pic master(
        .clk(clk),
        .reset(reset),
        .cs(io_addr[7:2] == 6'h02),
        .wr(io_wr_stb),
        .rd(io_rd_end),
        .a0(io_addr[0]),
        .din(dout),
        .dout(master_dout),
        .ir(master_ir),
        .int_req(int_req),
        .ack(ack),
        .ack_end(ack_end),
        .level(),
        .cascade(cascade),
        .vector_lo(master_lo),
        .vector_hi(master_hi)
    );

    pic slave(
        .clk(clk),
        .reset(reset),
        .cs(io_addr[7:2] == 6'h03),
        .wr(io_wr_stb),
        .rd(io_rd_end),
        .a0(io_addr[0]),
        .din(dout),
        .dout(slave_dout),
        .ir(slave_ir),
        .int_req(slave_int),
        .ack(ack_slave & cascade),
        .ack_end(ack_end & cascade),
        .level(),
        .cascade(),
        .vector_lo(slave_lo),
        .vector_hi(slave_hi)
    );

    /////////////////  DMA  /////////////////

    // Floppy in the channel 0 and GDC in the 1. The second controller only serves the slots.
    wire fdc_drq;
    wire gdc_drq;
    wire dma_active;
    wire [1:0] dma_ch;
    wire [15:0] dma_addr;
    wire dma_to_mem;
    wire dma_from_mem;
    wire dma_last;
    wire [7:0] dma_dout;
    wire [7:0] dma_2_dout;
    wire [7:0] fdc_dout;
    wire [7:0] gdc_dma_dout;
    reg [4:0] dma_cnt; // 32 clocks, 4 of the CPU
    reg [7:0] dma_data;
    wire dma_next = &dma_cnt;
    wire dma_fdc = dma_active & dma_ch == 2'd0;
    wire dma_gdc = dma_active & dma_ch == 2'd1;
    wire fdc_dma_rd = dma_fdc & ~dma_from_mem & dma_cnt >= 5'd2 & dma_cnt < 5'd12;
    wire fdc_dma_wr = dma_fdc & dma_from_mem & dma_cnt >= 5'd22 & dma_cnt < 5'd30;

    always @(posedge clk) begin
        dma_cnt <= dma_active ? dma_cnt + 5'd1 : 5'd0;
        if (dma_cnt == 5'd11)
            dma_data <= dma_fdc ? fdc_dout : dma_gdc ? gdc_dma_dout : 8'hff;
    end

    dma dma_1(
        .clk(clk),
        .reset(reset),
        .cs(io_addr[7:4] == 4'h4),
        .wr(io_wr_stb),
        .rd(io_rd_end),
        .addr(io_addr[3:0]),
        .din(dout),
        .dout(dma_dout),
        .dreq({2'b11, ~gdc_drq, ~fdc_drq}),
        .hrq(hrq),
        .hlda(~busak_n),
        .next(dma_next),
        .active(dma_active),
        .ch(dma_ch),
        .mem_addr(dma_addr),
        .to_mem(dma_to_mem),
        .from_mem(dma_from_mem),
        .last(dma_last)
    );

    dma dma_2(
        .clk(clk),
        .reset(reset),
        .cs(io_addr[7:4] == 4'h5),
        .wr(io_wr_stb),
        .rd(io_rd_end),
        .addr(io_addr[3:0]),
        .din(dout),
        .dout(dma_2_dout),
        .dreq(4'b1111),
        .hrq(),
        .hlda(1'b0),
        .next(1'b0),
        .active(),
        .ch(),
        .mem_addr(),
        .to_mem(),
        .from_mem(),
        .last()
    );

    /////////////////  MEMORY  /////////////////

    reg [7:0] bank_reg;
    reg prom_off;
    reg cmos_on;

    wire [15:0] addr = dma_active ? dma_addr : cpu_addr;
    wire resident = &addr[15:13];
    wire rom_sel = ~prom_off & ~addr[15];
    wire cmos_sel = cmos_on & addr[15] & ~resident;
    wire [1:0] bank = bank_reg[4] ? 2'd0 : bank_reg[5] ? 2'd1 : bank_reg[6] ? 2'd2 : 2'd3;
    wire ram_sel = resident | (~rom_sel & ~cmos_sel & |bank_reg[7:4]);

    reg [7:0] rom[2048];
    reg [7:0] rom_q;
    reg [7:0] nvram[2048];
    reg [7:0] nvram_q;
    initial $readmemh("rom/ipl.hex", rom);

    wire wr_any = dma_active ? dma_to_mem & dma_cnt == 5'd14 : wr_stb;

    always @(posedge clk)
        rom_q <= rom[addr[10:0]];

    always @(posedge clk) begin
        if (wr_any & cmos_sel & addr[14:11] == 4'd0)
            nvram[addr[10:0]] <= mem_din;
        nvram_q <= nvram[addr[10:0]];
    end

    always @(posedge clk)
        old_m1_n <= m1_n | reset;

    // the first read comes with M1 and the address, the others with RD
    wire fetch = ~m1_n & old_m1_n;

    assign mem_rd = ram_sel & (dma_active ? dma_from_mem & dma_cnt == 5'd2 : fetch | (rd_stb & m1_n));
    assign mem_wr = ram_sel & wr_any;
    assign mem_addr = {5'd0, resident ? 2'd0 : bank, addr};
    assign mem_din = dma_active ? dma_data : dout;

    wire [7:0] mem_byte = rom_sel ? (addr[14:13] == 2'd0 ? rom_q : 8'hff) :
                          cmos_sel ? (addr[14:11] == 4'd0 ? nvram_q : 8'hff) :
                          ram_sel ? mem_dout : 8'hff;

    /////////////////  I/O  /////////////////

    wire [7:0] pit_1_dout;
    wire [7:0] pit_2_dout;
    wire [7:0] sio_dout;
    wire [7:0] rtc_dout;
    wire [7:0] gdc_dout_cpu;
    wire [7:0] multifont_q;
    wire fdc_cs = io_addr[7:2] == 6'h0d;
    wire gdc_cs = io_addr[7:1] == 7'h1c;
    reg [7:0] io_din;
    reg [7:0] printer_data;
    reg [7:0] printer_ctrl; // port C
    reg [3:0] zoom;

    always @(*) begin
        casez (io_addr)
            8'h00, 8'h01, 8'h02, 8'h03: io_din = pit_1_dout;
            8'h04, 8'h05, 8'h06, 8'h07: io_din = pit_2_dout;
            8'b000010??: io_din = master_dout;
            8'b000011??: io_din = slave_dout;
            8'b000100??: io_din = sio_dout;
            8'b00010100: io_din = printer_data;
            8'b00010101: io_din = 8'h90; // selected and ready, without paper errors
            8'b00010110: io_din = printer_ctrl;
            8'b000110??: io_din = dip;
            8'b001011??: io_din = 8'hfe; // monochrome board
            8'b001100??: io_din = {bank_reg[7:4], 1'b1, 1'b0, ~motor, fdc_int};
            8'b001101??: io_din = fdc_dout;
            8'b0011100?: io_din = gdc_dout_cpu;
            8'b001111??: io_din = rtc_dout;
            8'b0100????: io_din = dma_dout;
            8'b0101????: io_din = dma_2_dout;
            8'b1111110?: io_din = has_multifont ? multifont_q : 8'hff;
            default: io_din = 8'hff;
        endcase
    end

    always @(*) begin
        if (inta)
            din = 8'hcd;
        else if (from_pic)
            din = vector;
        else if (io)
            din = io_din;
        else
            din = mem_byte;
    end


    assign printer_int = printer_ctrl[3];

    always @(posedge clk) begin
        if (reset) begin
            bank_reg <= 8'd0;
            prom_off <= 1'b0;
            cmos_on <= 1'b0;
            zoom <= 4'd0;
            printer_data <= 8'd0;
            printer_ctrl <= 8'd0;
        end else if (io_wr_stb) begin
            casez (io_addr)
                8'b00010100: printer_data <= dout;
                8'b00010110: printer_ctrl <= dout;
                8'b00010111: if (~dout[7]) printer_ctrl[dout[3:1]] <= dout[0];
                8'b000110??: bank_reg <= dout;
                8'b000111??: prom_off <= dout[0];
                8'b001000??: cmos_on <= dout[0];
                8'b00111010: zoom <= dout[3:0];
                default: ;
            endcase
        end
    end

    /////////////////  MULTIFONT CARD  /////////////////

    // in the slot 5, as it came from the factory
    wire [16:0] font_offset;

    assign multifont_addr = {6'b001010, font_offset}; // after the glow

    multifont multifont(
        .clk(clk),
        .reset(reset | ~has_multifont),
        .cs(io_addr[7:1] == 7'h7e),
        .wr(io_wr_stb),
        .rd(io_rd_end),
        .a0(io_addr[0]),
        .din(dout),
        .dout(multifont_q),
        .irq(multifont_int),
        .font_rd(multifont_rd),
        .font_addr(font_offset),
        .font_dout(multifont_dout)
    );

    /////////////////  TIMERS AND SOUND  /////////////////

    reg clk_2m;

    initial clk_2m = 1'b0;

    always @(posedge clk)
        if (cen_p)
            clk_2m <= ~clk_2m;

    pit pit_1(
        .clk(clk),
        .reset(reset),
        .cs(io_addr[7:2] == 6'h00),
        .wr(io_wr_stb),
        .rd(io_rd_end),
        .addr(io_addr[1:0]),
        .din(dout),
        .dout(pit_1_dout),
        .count_clk({clk_2m, timer_2[1], timer_2[1]}),
        .gate({bank_reg[1], 1'b1, bank_reg[0]}),
        .out(timer_1)
    );

    pit pit_2(
        .clk(clk),
        .reset(reset),
        .cs(io_addr[7:2] == 6'h01),
        .wr(io_wr_stb),
        .rd(io_rd_end),
        .addr(io_addr[1:0]),
        .din(dout),
        .dout(pit_2_dout),
        .count_clk({3{clk_2m}}),
        .gate(3'b111),
        .out(timer_2)
    );

    // for the time of the timer, or continuous
    assign sound = timer_2[0] & (bank_reg[2] | ~timer_1[0]);

    /////////////////  KEYBOARD AND SERIAL PORT  /////////////////

    wire kb_stb;
    wire [7:0] kb_data;
    wire [1:0] sio_tx_stb;
    wire [7:0] sio_tx_data;

    sio sio(
        .clk(clk),
        .reset(reset),
        .cs(io_addr[7:2] == 6'h04),
        .wr(io_wr_stb),
        .rd(io_rd_end),
        .addr(io_addr[1:0]),
        .din(dout),
        .dout(sio_dout),
        .bit_clk({timer_2[2], timer_2[1]}),
        .int_req(sio_int),
        .rx_stb({1'b0, kb_stb}),
        .rx_data(kb_data),
        .tx_stb(sio_tx_stb),
        .tx_data(sio_tx_data)
    );

    keyboard keyboard(
        .clk(clk),
        .reset(reset),
        .hasci(hasci),
        .key_strobe(key_strobe),
        .key_pressed(key_pressed),
        .key_extended(key_extended),
        .key_code(key_code),
        .bit_clk(timer_2[1]),
        .rx_stb(sio_tx_stb[0]),
        .rx_data(sio_tx_data),
        .tx_stb(kb_stb),
        .tx_data(kb_data),
        .leds(key_leds)
    );

    /////////////////  CLOCK AND FLOPPY  /////////////////

    wire sqw;
    reg old_sqw;
    reg [11:0] motor_cnt;

    assign motor = ~motor_cnt[11];

    always @(posedge clk) begin
        old_sqw <= sqw;
        if (reset)
            motor_cnt <= 12'h800;
        else if (io_wr_stb & io_addr[7:2] == 6'h0c)
            motor_cnt <= 12'd0;
        else if (motor & old_sqw & ~sqw)
            motor_cnt <= motor_cnt + 12'd1;
    end

    rtc rtc(
        .clk(clk),
        .reset(reset),
        .host(host_time),
        .cs(io_addr[7:2] == 6'h0f),
        .wr(io_wr_stb),
        .rd(io_rd_end),
        .address(io_addr[0]),
        .din(dout),
        .dout(rtc_dout),
        .irq(rtc_int),
        .sqw(sqw)
    );

    reg [1:0] inserted;

    initial inserted = 2'd0;

    always @(posedge clk) begin
        if (img_mounted[0])
            inserted[0] <= |img_size;
        if (img_mounted[1])
            inserted[1] <= |img_size;
    end

    u765 #(
        .CYCLES(20'd4000))
    fdc(
        .clk_sys(clk),
        .ce(div[1:0] == 2'd1), // 8 MHz
        .reset(reset),
        .ready(inserted),
        .motor({2{motor}}),
        .available(2'b11),
        .fast(fast_disk),
        .a0(dma_fdc | io_addr[0]),
        .nRD(~((fdc_cs & io_rd) | fdc_dma_rd)),
        .nWR(~((fdc_cs & io_wr) | fdc_dma_wr)),
        .din(dma_fdc ? mem_byte : dout),
        .dout(fdc_dout),
        .int_o(fdc_int),
        .drq(fdc_drq),
        .tc(dma_last & (fdc_dma_rd | fdc_dma_wr)),
        .img_mounted(img_mounted),
        .img_wp(1'b0),
        .img_size(img_size),
        .sd_lba(sd_lba),
        .sd_rd(sd_rd),
        .sd_wr(sd_wr),
        .sd_ack(sd_ack),
        .sd_buff_addr(sd_buff_addr),
        .sd_buff_dout(sd_buff_dout),
        .sd_buff_din(sd_buff_din),
        .sd_buff_wr(sd_buff_wr)
    );

    /////////////////  VIDEO  /////////////////

    reg [8:0] ce_acc;
    reg ce_gdc; // 4.167 MHz = 32 * 25 / 192

    always @(posedge clk) begin
        ce_gdc <= 1'b0;
        if (ce_acc >= 9'd167) begin
            ce_acc <= ce_acc - 9'd167;
            ce_gdc <= 1'b1;
        end else begin
            ce_acc <= ce_acc + 9'd25;
        end
        if (reset)
            ce_acc <= 9'd0;
    end

    wire [12:0] glow_rgroup;
    wire [13:0] glow_wgroup;
    wire [17:0] gdc_word;
    wire [15:3] vid_word;
    wire [127:0] areas;
    wire graph_mode;
    wire mixed_mode;
    wire display;
    wire [7:0] words;
    wire [7:0] pitch;
    wire [3:0] zoom_v;
    wire [4:0] row_lines;
    wire [17:0] cursor_addr;
    wire cursor_on;
    wire [4:0] cursor_top;
    wire [4:0] cursor_bottom;
    wire blink_off;

    // the video RAM is at 256 KB
    assign gdc_addr = {3'd0, 3'd2, gdc_word[15:0]};
    assign vid_addr = {3'd0, 3'd2, vid_word};
    // and the glow at 1 MB
    assign glow_raddr = {6'b001000, glow_rgroup};
    assign glow_waddr = {6'b001000, glow_wgroup};

    gdc gdc(
        .clk(clk),
        .ce(ce_gdc),
        .reset(reset),
        .cs(gdc_cs),
        .wr(io_wr_stb),
        .rd(io_rd_end),
        .a0(io_addr[0]),
        .din(dout),
        .dout(gdc_dout_cpu),
        .drq(gdc_drq),
        .dack(dma_gdc & dma_cnt == 5'd24),
        .dma_din(mem_byte),
        .dma_dout(gdc_dma_dout),
        .mem_rd(gdc_rd),
        .mem_wr(gdc_wr),
        .mem_addr(gdc_word),
        .mem_din(gdc_din),
        .mem_dout(gdc_dout),
        .mem_done(gdc_done),
        .areas(areas),
        .graph_mode(graph_mode),
        .mixed_mode(mixed_mode),
        .display(display),
        .words(words),
        .pitch(pitch),
        .zoom_v(zoom_v),
        .row_lines(row_lines),
        .cursor_addr(cursor_addr),
        .cursor_on(cursor_on),
        .cursor_top(cursor_top),
        .cursor_bottom(cursor_bottom),
        .blink_off(blink_off)
    );

    video video(
        .clk(clk),
        .clk_vid(clk_vid),
        .reset(reset),
        .areas(areas),
        .graph_mode(graph_mode),
        .mixed_mode(mixed_mode),
        .display(display),
        .words(words),
        .pitch(pitch),
        .zoom_v(zoom_v),
        .zoom_h(zoom),
        .row_lines(row_lines),
        .cursor_addr(cursor_addr),
        .cursor_on(cursor_on),
        .cursor_top(cursor_top),
        .cursor_bottom(cursor_bottom),
        .blink_off(blink_off),
        .font_wr(font_wr),
        .font_addr(font_addr),
        .font_din(font_din),
        .mem_rd(vid_rd),
        .mem_addr(vid_word),
        .mem_dout(vid_dout),
        .mem_valid(vid_valid),
        .persistence(persistence),
        .glow_rd(glow_rd),
        .glow_raddr(glow_rgroup),
        .glow_valid(glow_valid),
        .glow_wr(glow_wr),
        .glow_waddr(glow_wgroup),
        .glow_dout(glow_din),
        .glow_done(glow_done),
        .hs(hs),
        .vs(vs),
        .hb(hb),
        .vb(vb),
        .level(level)
    );

endmodule
