// Basic Master Jr: 6800 at 754.3 kHz, 64 KB of RAM, 18 KB of ROM and the color adapter.
// The low 16 KB of RAM, where the screen is, are block RAM. The rest is in the SDRAM, which
// the CPU uses in the first half of its cycle and the tape in the second.

module machine(
    input clk,
    input reset,
    output ce_pix,

    output [22:0] sdram_addr,
    output reg sdram_rd,
    output reg sdram_we,
    output [7:0] sdram_din,
    input [7:0] sdram_dout,

    input [22:0] tape_addr,
    input tape_rd,
    input tape_wr,
    input [7:0] tape_din,
    output tape_slot,
    input tape_data,
    output reg motor,
    output reg tape_out,

    output [3:0] kb_column,
    input [7:0] kb_keys,
    input break_key,

    output reg [4:0] dac,

    output hs,
    output vs,
    output hb,
    output vb,
    output r,
    output g,
    output b
);

    /////////////////  CLOCKS  /////////////////

    reg [5:0] phase;
    wire cen = &phase;
    wire cpu_cen;
    assign ce_pix = &phase[2:0];

    always @(posedge clk)
        phase <= phase + 6'd1;

    /////////////////  CPU  /////////////////

    wire [15:0] addr;
    wire [7:0] dout;
    reg [7:0] din;
    wire rw;
    wire vma;
    wire fetch;
    reg irq;
    wire nmi;

    m6800 cpu(
        .clk(clk),
        .rst(reset),
        .cen(cpu_cen | reset),
        .rw(rw),
        .vma(vma),
        .fetch(fetch),
        .address(addr),
        .data_in(din),
        .data_out(dout),
        .halt(1'b0),
        .halted(),
        .irq(irq),
        .nmi(nmi),
        .irq_icf(1'b0),
        .irq_ocf(1'b0),
        .irq_tof(1'b0),
        .irq_sci(1'b0)
    );

    cpu_wait cpu_wait(
        .clk(clk),
        .reset(reset),
        .cen(cen),
        .fetch(fetch),
        .opcode(din),
        .cpu_cen(cpu_cen)
    );

    /////////////////  DECODER  /////////////////

    reg [7:0] bank;

    wire rom_bc = addr[15:12] == 4'hb | addr[15:12] == 4'hc;
    wire rom_basic = (rom_bc | addr[15:12] == 4'hd) & ~bank[0];
    wire rom_printer = addr[15:11] == 5'b11100 & ~bank[1];
    wire rom_monitor = &addr[15:12] & ~bank[2];
    wire io_expansion = addr[15:11] == 5'b11101 & addr[10:9] != 2'b11 & ~bank[1];
    wire io_system = addr[15:9] == 7'b1110111;
    wire io = io_expansion | io_system;
    wire ram = ~(rom_basic | rom_printer | rom_monitor | io);

    wire io_cen = cpu_cen & vma & io;

    /////////////////  ROM  /////////////////

    wire [7:0] basic_dout;
    wire [7:0] upper_dout;
    wire [7:0] printer_dout;
    wire [7:0] font_dout;
    wire [10:0] font_addr;

    rom #(
        .MEMFILE("romb.mem"),
        .DW(8),
        .AW(13))
    rom_b(
        .clk(clk),
        .addr({~addr[12], addr[11:0]}),
        .dout(basic_dout),
        .ce(1'b1)
    );

    rom #(
        .MEMFILE("romdf.mem"),
        .DW(8),
        .AW(13))
    rom_df(
        .clk(clk),
        .addr({addr[13], addr[11:0]}),
        .dout(upper_dout),
        .ce(1'b1)
    );

    rom #(
        .MEMFILE("rome.mem"),
        .DW(8),
        .AW(11))
    rom_e(
        .clk(clk),
        .addr(addr[10:0]),
        .dout(printer_dout),
        .ce(1'b1)
    );

    rom #(
        .MEMFILE("rom0.mem"),
        .DW(8),
        .AW(11))
    rom_font(
        .clk(clk),
        .addr(font_addr),
        .dout(font_dout),
        .ce(1'b1)
    );

    /////////////////  RAM  /////////////////

    (* ramstyle = "M9K, no_rw_check" *) reg [7:0] low_ram[16384];
    (* ramstyle = "M9K, no_rw_check" *) reg [7:0] color_ram[1024];
    reg [7:0] low_dout;
    reg [7:0] high_dout;
    reg [7:0] screen_dout;
    reg [7:0] color_dout;
    wire [13:0] screen_addr;
    wire [9:0] color_addr;

    reg [7:0] color;
    reg [7:0] color_mode;

    wire low = ~|addr[15:14];
    wire ram_wr = cpu_cen & vma & ~rw & ram;
    wire screen_wr = ram_wr & addr[15:10] == 6'd0 & |addr[9:8];
    wire [9:0] cell_addr = addr[9:0] - 10'h100;

    always @(posedge clk) begin
        if (ram_wr & low)
            low_ram[addr[13:0]] <= dout;
        low_dout <= low_ram[addr[13:0]];
    end

    always @(posedge clk)
        screen_dout <= low_ram[screen_addr];

    // writing a character gives it the current color
    always @(posedge clk) begin
        if (screen_wr)
            color_ram[cell_addr] <= color;
        color_dout <= color_ram[color_addr];
    end

    // CPU in clocks 2 to 30, tape in 34 to 62
    reg tape_turn;
    reg tape_we;

    assign sdram_addr = tape_turn ? tape_addr : {7'd0, addr};
    assign sdram_din = tape_turn ? tape_din : dout;
    assign tape_slot = phase == 6'd62 & (tape_we | sdram_rd) & tape_turn;

    always @(posedge clk) begin
        if (phase == 6'd0)
            tape_turn <= 1'b0;
        if (phase == 6'd2) begin
            sdram_rd <= vma & rw & ram & ~low & ~reset;
            sdram_we <= vma & ~rw & ram & ~low & ~reset;
        end
        if (phase == 6'd30) begin
            high_dout <= sdram_dout;
            sdram_rd <= 1'b0;
            sdram_we <= 1'b0;
        end
        if (phase == 6'd32)
            tape_turn <= 1'b1;
        if (phase == 6'd34) begin
            sdram_rd <= tape_rd & ~tape_wr;
            sdram_we <= tape_wr;
            tape_we <= tape_wr;
        end
        if (phase == 6'd62) begin
            sdram_rd <= 1'b0;
            sdram_we <= 1'b0;
            tape_we <= 1'b0;
        end
    end

    /////////////////  IO  /////////////////

    reg reverse;
    reg [7:0] screen_mode;
    reg nmi_on;
    reg [3:0] column;
    reg [7:0] io_dout;

    assign kb_column = column;
    assign nmi = nmi_on & break_key;

    always @(*)
        case (addr)
            16'he890: io_dout = color;
            16'he892: io_dout = color_mode;
            16'hee00, 16'hee20: io_dout = 8'h01;
            16'hee80: io_dout = {8{tape_data}};
            16'heec0: io_dout = kb_keys;
            16'hef80: io_dout = {break_key, 7'd0};
            16'hefd0: io_dout = bank;
            default: io_dout = 8'hff;
        endcase

    always @(*)
        if (io)
            din = io_dout;
        else if (rom_basic)
            din = rom_bc ? basic_dout : upper_dout;
        else if (rom_monitor)
            din = upper_dout;
        else if (rom_printer)
            din = printer_dout;
        else
            din = low ? low_dout : high_dout;

    always @(posedge clk)
        if (reset) begin
            bank <= 8'd0;
            color <= 8'h07;
            color_mode <= 8'd0;
            reverse <= 1'b0;
            screen_mode <= 8'd0;
            motor <= 1'b0;
            tape_out <= 1'b0;
            dac <= 5'd0;
            nmi_on <= 1'b0;
            column <= 4'd0;
        end else if (io_cen) begin
            if (rw) begin
                if (addr == 16'hee00)
                    motor <= 1'b0;
                if (addr == 16'hee20)
                    motor <= 1'b1;
            end else begin
                case (addr)
                    16'he890: color <= dout;
                    16'he892: color_mode <= dout;
                    16'hee40: reverse <= dout[7];
                    16'hee80:
                        if (motor)
                            tape_out <= dout[0];
                        else
                            dac <= dout[5:1];
                    16'heec0: {nmi_on, column} <= {dout[7], dout[3:0]};
                    16'hefd0: bank <= dout;
                    16'hefe0: screen_mode <= dout;
                    default: ;
                endcase
            end
        end

    // Clock interrupt, until the CPU takes it
    reg old_vb;

    always @(posedge clk) begin
        old_vb <= vb;
        if (reset | (cpu_cen & vma & rw & addr == 16'hfff8))
            irq <= 1'b0;
        else if (vb & ~old_vb)
            irq <= 1'b1;
    end

    /////////////////  VIDEO  /////////////////

    video video(
        .clk(clk),
        .ce(ce_pix),

        .color_on(color_mode[0]),
        .reverse(reverse),
        .bitmap(screen_mode[7]),
        .bitmap_bank(screen_mode[3:0]),

        .ram_addr(screen_addr),
        .ram_data(screen_dout),
        .color_addr(color_addr),
        .color_data(color_dout),
        .font_addr(font_addr),
        .font_data(font_dout),

        .hs(hs),
        .vs(vs),
        .hb(hb),
        .vb(vb),
        .r(r),
        .g(g),
        .b(b)
    );

endmodule
