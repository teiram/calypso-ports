// Sharp MZ-80K and MZ-80A. The MZ-80C is as the MZ-80K.

module machine(
    input clk, // 32 MHz, 16 times the CPU and 4 times the dot clock
    input reset,
    input model_a,
    input pause,

    // SDRAM, through the arbiter
    output mem_rd,
    output mem_wr,
    output [15:0] mem_addr,
    output [7:0] mem_din,
    input [7:0] mem_dout,
    output mem_free, // the CPU will not use the memory for a while

    output [3:0] kb_row,
    input [7:0] kb_keys,

    input tape_in,
    output reg motor,
    output tape_out,

    input pcg_on,

    output reg sound,
    output led,

    output hs,
    output vs,
    output hb,
    output vb,
    output pixel
);

    /////////////////  CPU  /////////////////

    reg [3:0] div;
    wire cen_p = div == 4'd0 & ~pause;
    wire cen_n = div == 4'd8 & ~pause;

    initial div = 4'd0;

    always @(posedge clk)
        if (~pause)
            div <= div + 4'd1;

    wire [15:0] addr;
    wire m1_n;
    wire mreq_n;
    wire iorq_n;
    wire rd_n;
    wire wr_n;
    wire rfsh_n;
    wire wait_n;
    wire int_n;
    wire [7:0] dout;
    reg [7:0] din;

    T80pa cpu(
        .RESET_n(~reset),
        .CLK(clk),
        .CEN_p(cen_p),
        .CEN_n(cen_n),
        .WAIT_n(wait_n),
        .INT_n(int_n),
        .NMI_n(1'b1),
        .BUSRQ_n(1'b1),
        .M1_n(m1_n),
        .MREQ_n(mreq_n),
        .IORQ_n(iorq_n),
        .RD_n(rd_n),
        .WR_n(wr_n),
        .RFSH_n(rfsh_n),
        .HALT_n(),
        .BUSAK_n(),
        .A(addr),
        .DI(din),
        .DO(dout)
    );

    reg old_m1_n;
    reg old_rd;
    reg old_wr;
    reg old_rfsh_n;
    wire rd = ~mreq_n & ~rd_n;
    wire wr = ~mreq_n & ~wr_n;
    wire wr_stb = wr & ~old_wr;
    wire rd_end = ~rd & old_rd;

    always @(posedge clk) begin
        old_m1_n <= m1_n;
        old_rd <= rd;
        old_wr <= wr;
        old_rfsh_n <= rfsh_n;
    end

    /////////////////  BANKS  /////////////////

    // MZ-80A: the ROM moves to C000 and the RAM that was there to 0000
    reg swap;
    reg reverse;
    reg [7:0] scroll;
    wire ctrl_sel = model_a & addr[15:11] == 5'b11100;

    always @(posedge clk) begin
        if (reset) begin
            swap <= 1'b0;
            reverse <= 1'b0;
            scroll <= 8'd0;
        end else if (rd & ~old_rd & ctrl_sel) begin
            if (addr[10:8] == 3'd2)
                scroll <= addr[7:0];
            else if (addr[10:8] == 3'd0) begin
                case (addr[7:0])
                    8'h0c, 8'h0d, 8'h0e, 8'h0f: swap <= 1'b1;
                    8'h10, 8'h11, 8'h12, 8'h13: swap <= 1'b0;
                    8'h14: reverse <= 1'b1;
                    8'h15: reverse <= 1'b0;
                    default: ;
                endcase
            end
        end
    end

    wire rom_sel = addr[15:12] == (swap ? 4'hc : 4'h0);
    wire ram_sel = addr[15:12] <= 4'hc & ~rom_sel;
    wire vram_sel = addr[15:12] == 4'hd & (~model_a | ~addr[11]);
    // the MZ-80K does not look at the rest of the address
    wire io_sel = addr[15:12] == 4'he & (~model_a | addr[11:5] == 7'd0);
    wire [15:0] ram_addr = swap & addr[15:12] == 4'h0 ? {4'hc, addr[11:0]} : addr;

    /////////////////  MEMORY  /////////////////

    reg [7:0] rom[8192];
    reg [7:0] rom_q;
    reg [7:0] chars[2048];
    reg [7:0] chars_q;
    reg [7:0] char;
    wire [10:0] char_addr;
    // the MZ-80K has 1 KB
    wire [10:0] cpu_char_addr = {model_a & addr[10], addr[9:0]};

    initial $readmemh("rom/monitor.hex", rom);

    always @(posedge clk)
        rom_q <= rom[{model_a, addr[11:0]}];

    always @(posedge clk) begin
        if (wr_stb & vram_sel)
            chars[cpu_char_addr] <= dout;
        chars_q <= chars[cpu_char_addr];
    end

    // In the MZ-80K the CPU takes the video RAM at any time, and the picture shows what it
    // reads or writes
    wire snow = ~model_a & ~mreq_n & rfsh_n & vram_sel;

    always @(posedge clk)
        char <= chars[snow ? cpu_char_addr : {model_a & char_addr[10], char_addr[9:0]}];

    assign mem_rd = (~m1_n & old_m1_n) | (rd & ~old_rd & m1_n & ram_sel);
    assign mem_wr = wr_stb & ram_sel;
    assign mem_addr = ram_addr;
    assign mem_din = dout;
    assign mem_free = ~rfsh_n & old_rfsh_n;

    // In the MZ-80A it waits for the blanking
    wire hblk;
    wire vblk;

    assign wait_n = ~(model_a & ~mreq_n & rfsh_n & vram_sel & ~hblk & ~vblk);

    /////////////////  I/O  /////////////////

    wire ppi_cs = io_sel & addr[4:2] == 3'd0;
    wire pit_cs = io_sel & addr[4:2] == 3'd1;
    wire joy_cs = io_sel & addr[4:2] == 3'd2;
    wire pcg_cs = io_sel & addr[4:2] == 3'd4 & pcg_on;
    wire [7:0] ppi_dout;
    wire [7:0] pit_dout;
    wire [7:0] pa;
    wire [7:0] pc;
    wire cursor;
    wire tempo;

    always @(*) begin
        if (mreq_n)
            din = 8'hff;
        else if (rom_sel)
            din = rom_q;
        else if (vram_sel)
            din = chars_q;
        else if (ppi_cs)
            din = ppi_dout;
        else if (pit_cs)
            din = pit_dout;
        else if (joy_cs)
            din = {7'h7f, tempo};
        else if (ram_sel)
            din = mem_dout;
        else
            din = 8'hff;
    end

    ppi ppi(
        .clk(clk),
        .reset(reset),
        .cs(ppi_cs),
        .wr(wr_stb),
        .addr(addr[1:0]),
        .din(dout),
        .dout(ppi_dout),
        .pa(pa),
        .pb_in(kb_keys),
        .pc_in({~vblk, cursor, tape_in, motor, 4'hf}),
        .pc(pc)
    );

    assign kb_row = pa[3:0];
    assign tape_out = pc[1];

    /////////////////  TIMERS  /////////////////

    // The two halves of the 556: the tempo always runs, the cursor starts with PA7
    localparam CLK_KHZ = 32_000;
    localparam TEMPO_HIGH = CLK_KHZ*1372/100;
    localparam TEMPO_LOW = CLK_KHZ*1247/100;
    localparam CURSOR_FIRST = CLK_KHZ*533;
    localparam CURSOR_HIGH = CLK_KHZ*336;
    localparam CURSOR_LOW = CLK_KHZ*326;

    reg [18:0] tempo_cnt;
    reg tempo_out;
    reg [24:0] cursor_cnt;
    reg cursor_out;
    reg cursor_first;

    assign tempo = tempo_out;
    assign cursor = cursor_out;

    initial begin
        tempo_cnt = 19'd0;
        tempo_out = 1'b0;
    end

    always @(posedge clk) begin
        if (tempo_cnt == 19'd0) begin
            tempo_out <= ~tempo_out;
            tempo_cnt <= tempo_out ? TEMPO_LOW : TEMPO_HIGH;
        end else begin
            tempo_cnt <= tempo_cnt - 19'd1;
        end

        if (~pa[7]) begin
            cursor_out <= 1'b0;
            cursor_first <= 1'b1;
            cursor_cnt <= 25'd0;
        end else if (cursor_cnt == 25'd0) begin
            cursor_out <= ~cursor_out;
            cursor_first <= 1'b0;
            cursor_cnt <= cursor_out ? CURSOR_LOW : cursor_first ? CURSOR_FIRST : CURSOR_HIGH;
        end else begin
            cursor_cnt <= cursor_cnt - 25'd1;
        end
    end

    reg sound_gate;
    wire [7:0] divider;
    wire [2:0] pit_out;

    always @(posedge clk) begin
        if (reset)
            sound_gate <= 1'b0;
        else if (wr_stb & joy_cs)
            sound_gate <= dout[0];
    end

    pit pit(
        .clk(clk),
        .reset(reset),
        .cs(pit_cs),
        .wr(wr_stb),
        .rd(rd_end),
        .addr(addr[1:0]),
        .din(dout),
        .dout(pit_dout),
        .count_clk({pit_out[1], divider[7], divider[1]}),
        .gate({2'b11, sound_gate}),
        .out(pit_out)
    );

    // a flip-flop makes a square wave of half the frequency
    reg old_out0;

    always @(posedge clk) begin
        old_out0 <= pit_out[0];
        if (reset)
            sound <= 1'b0;
        else if (pit_out[0] & ~old_out0)
            sound <= ~sound;
    end

    // PC2 only masks it in the MZ-80A, in the MZ-80K it changes the colour of the light
    assign int_n = ~(pit_out[2] & (pc[2] | ~model_a));
    assign led = pc[2];

    /////////////////  RECORDER  /////////////////

    // PC3 toggles the motor while PLAY is pressed. It is half a second after the reset, as the
    // monitor also moves PC3 when it starts.
    reg [24:0] play_cnt;
    reg old_pc3;
    wire play = play_cnt == CLK_KHZ*500;

    always @(posedge clk) begin
        old_pc3 <= pc[3];
        if (reset)
            play_cnt <= 25'd0;
        else if (~play)
            play_cnt <= play_cnt + 25'd1;
        if (reset | ~play)
            motor <= 1'b0;
        else if (pc[3] & ~old_pc3)
            motor <= ~motor;
    end

    /////////////////  PCG-8000  /////////////////

    // RAM for the dots of the characters 80 to FF
    reg [7:0] cgrom[4096];
    reg [7:0] cgrom_q;
    reg [7:0] cgrom_copy;
    reg [7:0] pcg[1024];
    reg [7:0] pcg_q;
    reg [7:0] pcg_data;
    reg [9:0] pcg_addr;
    reg [7:3] pcg_control;
    reg [1:0] pcg_wr;
    reg pcg_char;
    wire [2:0] row;

    initial $readmemh("rom/cgrom.hex", cgrom);

    always @(posedge clk) begin
        pcg_wr <= {pcg_wr[0], 1'b0};
        if (reset) begin
            pcg_control <= 5'b00001;
        end else if (wr_stb & pcg_cs) begin
            case (addr[1:0])
                2'd0: pcg_data <= dout;
                2'd1: pcg_addr[7:0] <= dout;
                2'd2: begin
                    {pcg_control, pcg_addr[9:8]} <= {dout[7:3], dout[1:0]};
                    // at the falling edge of the write bit
                    pcg_wr[0] <= pcg_control[4] & ~dout[4];
                end
                default: ;
            endcase
        end
    end

    always @(posedge clk)
        cgrom_q <= cgrom[{model_a, char, row}];

    always @(posedge clk)
        cgrom_copy <= cgrom[{model_a, 1'b1, pcg_addr}];

    always @(posedge clk) begin
        if (pcg_wr[1])
            pcg[pcg_addr] <= pcg_control[5] ? cgrom_copy : pcg_data;
    end

    always @(posedge clk) begin
        pcg_q <= pcg[{char[6:0], row}];
        pcg_char <= char[7] & pcg_on & ~pcg_control[3];
    end

    /////////////////  VIDEO  /////////////////

    video video(
        .clk(clk),
        .scroll(scroll),
        .char_addr(char_addr),
        .row(row),
        .font(pcg_char ? pcg_q : cgrom_q),
        .enable(pc[0]),
        .reverse(reverse),
        .divider(divider),
        .hblk(hblk),
        .vblk(vblk),
        .hs(hs),
        .vs(vs),
        .hb(hb),
        .vb(vb),
        .pixel(pixel)
    );

endmodule
