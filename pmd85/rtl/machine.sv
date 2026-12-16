// Tesla PMD 85-2A

module machine(
    input clk, // 36.864 MHz
    input ce_8m,
    input reset,

    // SDRAM, through the arbiter
    output mem_rd,
    output mem_wr,
    output [15:0] addr,
    output [7:0] mem_din,
    input [7:0] mem_dout,

    output reg pack_rd,
    output reg [15:0] pack_addr,
    input [7:0] pack_dout,

    output [3:0] kb_column,
    output kb_scan,
    input [7:0] kb_keys,

    input tape_in,
    output tape_poll,
    output tape_out,

    input joy_k3,
    input joy_k4,
    input [4:0] joy_a, // fire, up, down, left, right
    input [4:0] joy_b,

    input mouse_on,
    input mouse_strobe,
    input [8:0] mouse_x,
    input [8:0] mouse_y,
    input [1:0] mouse_buttons,

    input mif85_on,
    output beeper,
    output [7:0] mif85_l,
    output [7:0] mif85_r,
    output red_led,

    input [1:0] color_mode,
    output hs,
    output vs,
    output hb,
    output vb,
    output [7:0] r,
    output [7:0] g,
    output [7:0] b
);

    /////////////////  CPU  /////////////////

    wire video_turn;
    wire video_load;
    wire start;
    wire phi2;
    wire dbin;
    wire [7:0] status;
    wire io_rd;
    wire io_wr;
    wire cpu_wr;
    wire [7:0] dout;
    reg [7:0] din;
    wire irq;

    cpu cpu(
        .clk(clk),
        .reset(reset),
        .video(video_turn),
        .load(video_load),
        .addr(addr),
        .dout(dout),
        .din(din),
        .start(start),
        .phi2(phi2),
        .dbin(dbin),
        .status(status),
        .io_rd(io_rd),
        .io_wr(io_wr),
        .mem_rd(),
        .mem_wr(cpu_wr),
        .irq(irq)
    );

    /////////////////  MEMORY  /////////////////

    // The monitor is at 8000 and A000, and also from 0000 until the first OUT
    reg post_reset;
    wire [7:0] kb_pc;
    wire rom_on = kb_pc[4];
    wire rom_sel = rom_on & ~addr[12] & ~addr[14] & (addr[15] | post_reset);
    wire vram_sel = &addr[15:14];

    reg [7:0] rom[4096];
    reg [7:0] rom_q;
    initial $readmemh("rom/monit2A.hex", rom);

    reg [7:0] vram[16384];
    reg [7:0] vram_q;
    reg [7:0] video_q;
    wire [13:0] video_addr;

    always @(posedge clk) begin
        rom_q <= rom[addr[11:0]];
        if (cpu_wr & vram_sel)
            vram[addr[13:0]] <= dout;
        vram_q <= vram[addr[13:0]];
    end

    always @(posedge clk)
        video_q <= vram[video_addr];

    always @(posedge clk) begin
        if (reset)
            post_reset <= 1'b1;
        else if (io_wr)
            post_reset <= 1'b0;
    end

    assign mem_rd = start & ~vram_sel;
    assign mem_wr = cpu_wr & ~vram_sel;
    assign mem_din = dout;

    /////////////////  I/O  /////////////////

    wire [7:0] port = addr[7:0];
    wire kb_cs = ~port[3];
    wire pack_cs = ~port[2];
    wire k2_cs = port[7] & port[3] & port[2];
    wire usart_cs = port[7:4] == 4'h1;
    wire gpio_cs = port[7:4] == 4'h4;
    wire timer_cs = port[7:4] == 4'h5;

    wire [7:0] kb_dout;
    wire [7:0] pack_ppi_dout;
    wire [7:0] usart_dout;
    wire [7:0] gpio_dout;
    wire [7:0] timer_dout;
    wire [7:0] mouse_data;

    // the chips that are selected together are wired to the same bus
    wire [7:0] io_dout = (kb_cs ? kb_dout : 8'hff) &
                         (pack_cs ? pack_ppi_dout : 8'hff) &
                         (usart_cs ? usart_dout : 8'hff) &
                         (gpio_cs ? gpio_dout : 8'hff) &
                         (timer_cs ? timer_dout : 8'hff) &
                         (k2_cs & mouse_on ? mouse_data : 8'hff);

    always @(*) begin
        if (status[0])
            din = 8'hff; // RST 7
        else if (status[6])
            din = io_dout;
        else if (rom_sel)
            din = rom_q;
        else if (vram_sel)
            din = vram_q;
        else
            din = mem_dout;
    end

    /////////////////  KEYBOARD AND BEEPER  /////////////////

    wire [7:0] kb_pa;
    wire [14:0] count;

    ppi kb_ppi(
        .clk(clk),
        .reset(reset),
        .cs(kb_cs),
        .wr(io_wr),
        .addr(port[1:0]),
        .din(dout),
        .dout(kb_dout),
        .pa_in(8'hff),
        .pa(kb_pa),
        .pb_in(kb_keys),
        .pb(),
        .pc(kb_pc)
    );

    assign kb_column = kb_pa[3:0];
    assign kb_scan = io_wr & kb_cs & port[1:0] == 2'd0;
    assign beeper = (kb_pc[0] & count[9]) | (kb_pc[1] & count[7]) | kb_pc[2];
    assign red_led = kb_pc[3];

    /////////////////  ROM PACK  /////////////////

    wire [7:0] pack_pb;
    wire [7:0] pack_pc;

    ppi pack_ppi(
        .clk(clk),
        .reset(reset),
        .cs(pack_cs),
        .wr(io_wr),
        .addr(port[1:0]),
        .din(dout),
        .dout(pack_ppi_dout),
        .pa_in(pack_dout),
        .pa(),
        .pb_in(8'hff),
        .pb(pack_pb),
        .pc(pack_pc)
    );

    always @(posedge clk) begin
        pack_rd <= pack_addr != {pack_pc, pack_pb};
        pack_addr <= {pack_pc, pack_pb};
    end

    /////////////////  TIMER  /////////////////

    reg second;
    reg [24:0] second_cnt;
    wire [2:0] timer_out;
    wire [7:0] timer_q[3];
    wire timer_wr = io_wr & timer_cs;
    wire timer_rd = io_rd & timer_cs;
    wire [2:0] timer_clk = {second, phi2, mouse_on ? timer_out[1] : mif85_on ? ~phi2 : 1'b1};

    initial second_cnt = 25'd0;

    always @(posedge clk) begin
        second_cnt <= second_cnt == 25'd18_428_570 ? 25'd0 : second_cnt + 25'd1;
        if (second_cnt == 25'd0)
            second <= ~second;
    end

    genvar i;
    generate
        for (i = 0; i < 3; i = i + 1) begin : timers
            timer timer(
                .reset(reset),
                .clk_sys(clk),
                .clk_timer(timer_clk[i]),
                .din(dout),
                .dout(timer_q[i]),
                .wr_cw(timer_wr & port[1:0] == 2'd3 & dout[7:6] == i),
                .wr(timer_wr & port[1:0] == i),
                .rd(timer_rd & port[1:0] == i),
                .gate(1'b1),
                .out(timer_out[i]),
                .sound_active()
            );
        end
    endgenerate

    assign timer_dout = timer_q[0] & timer_q[1] & timer_q[2];

    /////////////////  TAPE  /////////////////

    wire txd;
    reg old_dbin;
    reg old_txc;
    reg [11:0] txc_width;
    reg tape_speed;

    usart usart(
        .clk(clk),
        .reset(reset),
        .cs(usart_cs),
        .wr(io_wr),
        .addr(port[0]),
        .din(dout),
        .dout(usart_dout),
        .txc(timer_out[1]),
        .txd(txd),
        .dsr(tape_in)
    );

    // the monitor leaves the clock at 64 kHz when the tape is not in use
    always @(posedge clk) begin
        old_dbin <= dbin;
        old_txc <= timer_out[1];
        if (old_txc != timer_out[1]) begin
            txc_width <= 12'd0;
            tape_speed <= &txc_width;
        end else if (~&txc_width) begin
            txc_width <= txc_width + 12'd1;
        end
    end

    assign tape_poll = dbin & ~old_dbin & status[6] & usart_cs & port[0];
    assign tape_out = tape_speed & ~(txd ^ old_txc);

    /////////////////  JOYSTICKS  /////////////////

    wire [7:0] gpio_pc;

    // each port has its own common line
    ppi gpio_ppi(
        .clk(clk),
        .reset(reset),
        .cs(gpio_cs),
        .wr(io_wr),
        .addr(port[1:0]),
        .din(dout),
        .dout(gpio_dout),
        .pa_in(joy_k3 & gpio_pc[4] ? {3'b111, ~joy_a[4], ~joy_a[1], ~joy_a[0], ~joy_a[3], ~joy_a[2]} : 8'hff),
        .pa(),
        .pb_in(joy_k4 & gpio_pc[0] ? {3'b111, ~joy_b[4], ~joy_b[1], ~joy_b[0], ~joy_b[3], ~joy_b[2]} : 8'hff),
        .pb(),
        .pc(gpio_pc)
    );

    /////////////////  MOUSE  /////////////////

    reg old_out0;

    always @(posedge clk)
        old_out0 <= timer_out[0];

    mouse mouse(
        .clk(clk),
        .reset(reset),
        .strobe(mouse_strobe),
        .x(mouse_x),
        .y(mouse_y),
        .buttons(mouse_buttons),
        .step(old_out0 & ~timer_out[0]),
        .data(mouse_data)
    );

    /////////////////  MIF85  /////////////////

    reg int_on;
    reg [6:0] int_cnt;
    reg [2:0] saa_wr;

    // pulses of 12 us while the output of the timer is low
    always @(posedge clk) begin
        if (reset) begin
            int_on <= 1'b1;
            int_cnt <= 7'd0;
        end else begin
            if (io_wr & port == 8'hec)
                int_on <= dout[0];
            if (ce_8m) begin
                if (int_cnt != 7'd0)
                    int_cnt <= int_cnt - 7'd1;
                else if (~timer_out[0] & int_on)
                    int_cnt <= 7'd100;
            end
        end
        saa_wr <= {saa_wr[1:0], io_wr & port[7:1] == 7'b1110111};
    end

    assign irq = mouse_on ? ~timer_out[0] : mif85_on & int_on & int_cnt != 7'd0;

    saa1099 saa1099(
        .clk_sys(clk),
        .ce(ce_8m),
        .rst_n(~reset),
        .cs_n(port[7:1] != 7'b1110111),
        .a0(port[0]),
        .wr_n(~|saa_wr),
        .din(dout),
        .out_l(mif85_l),
        .out_r(mif85_r)
    );

    /////////////////  VIDEO  /////////////////

    video video(
        .clk(clk),
        .load(video_load),
        .addr(video_addr),
        .data(video_q),
        .mode(color_mode),
        .count(count),
        .hs(hs),
        .vs(vs),
        .hb(hb),
        .vb(vb),
        .r(r),
        .g(g),
        .b(b)
    );

endmodule
