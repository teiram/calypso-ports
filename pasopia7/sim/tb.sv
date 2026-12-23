// The computer with the SDRAM controller, a model of the memory and the picture for the monitor

module tb #(
    parameter TURBO = 3,
    parameter MAX_BPS = 150000
) (
    input clk,
    input clk_pixel,
    input reset,
    input init,

    input [10:0] ps2_key,
    input lcd,
    input orig,
    input turbo, // always
    input tape_fast,
    input shape,

    input [3:0] img_mounted,
    input [63:0] img_size,
    output [31:0] sd_lba,
    output [3:0] sd_rd,
    output [3:0] sd_wr,
    input sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_buff_dout,
    output [7:0] sd_buff_din,
    input sd_buff_wr,
    output tape_turbo,
    output tape_underflow,
    output tape_loaded,
    output disk_motor,
    output deck,
    output [7:0] peek, // SDRAM
    input [22:0] peek_addr,

    input download,
    input [7:0] index,
    input wr,
    input [24:0] addr,
    input [7:0] data,

    output ready,
    output hs,
    output vs,
    output hb,
    output vb,
    output [11:0] rgb,
    output [15:0] audio,
    output motor,
    output fetch,
    output [15:0] pc,
    output lost, // the CPU had no time to make up for the waits
    output late, // a character without its B and R planes
    output io_wr,
    output io_rd,
    output [15:0] io_port,
    output [7:0] io_data
);

    wire [15:0] DQ;
    wire [12:0] SA;
    wire [1:0] BA;
    wire DQML, DQMH, nCS, nRAS, nCAS, nWE;

    wire [21:0] video_addr, ram_addr;
    wire [15:0] video_dout, ram_din, ram_dout;
    wire [1:0] ram_mask;
    wire ram_rd, ram_wr, ram_busy;

    sdram #(
        .STARTUP(14'd100))
    sdram(
        .clk(clk),
        .init(init),
        .ready(ready),
        .load_wr(download ? wr : pac_load_wr),
        .load_addr(download ? 23'h020000 + (index == 1 ? 23'h010000 : index == 2 ? 23'h020000 : 23'd0) + addr[22:0] : {8'h0c, pac_load_addr}),
        .load_din(download ? data : pac_load_din),
        .file_rd(file_rd),
        .file_addr({8'h0c, file_addr}),
        .file_dout(file_dout),
        .file_valid(file_valid),
        .video_addr(video_addr),
        .video_dout(video_dout),
        .cpu_rd(ram_rd),
        .cpu_wr(ram_wr),
        .cpu_addr(ram_addr),
        .cpu_din(ram_din),
        .cpu_mask(ram_mask),
        .cpu_dout(ram_dout),
        .cpu_busy(ram_busy),
        .SDRAM_DQ(DQ),
        .SDRAM_A(SA),
        .SDRAM_BA(BA),
        .SDRAM_DQML(DQML),
        .SDRAM_DQMH(DQMH),
        .SDRAM_nCS(nCS),
        .SDRAM_nRAS(nRAS),
        .SDRAM_nCAS(nCAS),
        .SDRAM_nWE(nWE),
        .SDRAM_CKE()
    );

    wire mem_ready = ready;
    wire [31:0] fd_lba;
    wire [1:0] fd_rd;
    wire [1:0] fd_wr;
    wire [7:0] fd_din;
    wire fd_ack;
    wire [31:0] tape_lba;
    wire tape_rd;
    wire tape_ack;
    wire [31:0] pac_lba;
    wire pac_rd;
    wire pac_wr;
    wire [7:0] pac_din;
    wire pac_ack;

    sd_mux sd_mux(
        .clk(clk),

        .fd_lba(fd_lba),
        .fd_rd(fd_rd),
        .fd_wr(fd_wr),
        .fd_din(fd_din),
        .fd_ack(fd_ack),

        .tape_lba(tape_lba),
        .tape_rd(tape_rd),
        .tape_ack(tape_ack),

        .pac_lba(pac_lba),
        .pac_rd(pac_rd),
        .pac_wr(pac_wr),
        .pac_din(pac_din),
        .pac_ack(pac_ack),

        .sd_lba(sd_lba),
        .sd_rd(sd_rd),
        .sd_wr(sd_wr),
        .sd_din(sd_buff_din),
        .sd_ack(sd_ack)
    );

    wire rampac_we;
    wire [14:0] rampac_addr;
    wire pac_load_wr;
    wire [14:0] pac_load_addr;
    wire [7:0] pac_load_din;
    wire file_rd;
    wire [14:0] file_addr;
    wire [7:0] file_dout;
    wire file_valid;

    rampac_file rampac_file(
        .clk(clk),
        .mem_ready(mem_ready),

        .we(rampac_we),
        .addr(rampac_addr),

        .img_mounted(img_mounted[3]),
        .img_size(img_size),
        .sd_lba(pac_lba),
        .sd_rd(pac_rd),
        .sd_wr(pac_wr),
        .sd_ack(pac_ack),
        .sd_buff_addr(sd_buff_addr),
        .sd_buff_dout(sd_buff_dout),
        .sd_buff_din(pac_din),
        .sd_buff_wr(sd_buff_wr),

        .load_wr(pac_load_wr),
        .load_addr(pac_load_addr),
        .load_din(pac_load_din),
        .mem_rd(file_rd),
        .mem_addr(file_addr),
        .mem_dout(file_dout),
        .mem_valid(file_valid)
    );

    wire tape_motor = motor;
    wire tape_level;
    wire tape_playing;

    // Programs can leave the motor on when they start. The deck stops when nobody reads the tape for half a
    // second, or the computer would be fast until the end of it.
    localparam TAPE_IDLE = 25'd28_500_000;

    wire tape_read;
    wire deck_motor = tape_motor & tape_idle != TAPE_IDLE;
    reg [24:0] tape_idle = 25'd0;
    reg old_motor = 1'b0;

    always @(posedge clk) begin
        old_motor <= tape_motor;
        if (tape_read | (tape_motor & ~old_motor))
            tape_idle <= 25'd0;
        else if (tape_idle != TAPE_IDLE)
            tape_idle <= tape_idle + 25'd1;
    end

    p7_tape #(
        .CLK_HZ(57_000_000),
        .TURBO(TURBO),
        .MAX_BPS(MAX_BPS))
    p7_tape(
        .clk(clk),
        .rewind(1'b0),
        .motor(deck_motor),
        .turbo_req(tape_fast),
        .shape(shape),

        .img_mounted(img_mounted[2]),
        .img_size(img_size),
        .sd_lba(tape_lba),
        .sd_rd(tape_rd),
        .sd_ack(tape_ack),
        .sd_buff_addr(sd_buff_addr),
        .sd_buff_dout(sd_buff_dout),
        .sd_buff_wr(sd_buff_wr),

        .level(tape_level),
        .loaded(tape_loaded),
        .playing(tape_playing),
        .turbo(tape_turbo),
        .ready(),
        .bad(),
        .underflow(tape_underflow),
        .rate(),
        .position(),
        .length(),
        .cas()
    );

    // the memory: CAS latency 2, one word, always with the automatic precharge
    reg [15:0] mem[4194304];
    reg [11:0] row;
    reg [15:0] q1, q2;
    reg v1 = 0, v2 = 0;
    reg [7:0] age = 0;
    reg open = 0;
    wire [21:0] a = {BA, SA[7:0], row};
    assign DQ = v2 ? q2 : 16'hzzzz;
    always @(posedge clk) begin
        v1 <= 0; v2 <= v1; q2 <= q1;
        if (~&age) age <= age + 1;
        case ({nCS, nRAS, nCAS, nWE})
            4'b0011: begin
                row <= SA[11:0]; age <= 0; open <= 1;
                if (open || (age < 3)) begin $display("SDRAM: active too soon"); $finish; end
            end
            4'b0101: begin
                q1 <= mem[a]; v1 <= 1; open <= 0;
                if (!open || age < 1 || !SA[10]) begin $display("SDRAM: bad read"); $finish; end
            end
            4'b0100: begin
                if (!DQML) mem[a][7:0] <= DQ[7:0];
                if (!DQMH) mem[a][15:8] <= DQ[15:8];
                open <= 0;
                if (!open || age < 1 || !SA[10]) begin $display("SDRAM: bad write"); $finish; end
            end
            4'b0001: begin
                age <= 0;
                if (open) begin $display("SDRAM: bad refresh"); $finish; end
            end
            default: ;
        endcase
    end

    wire ce_pix, HBlank, VBlank;
    wire [2:0] color;

    pasopia7 #(
        .TURBO(TURBO))
    pasopia7(
        .clk_sys(clk),
        .reset(reset),
        .ps2_key(ps2_key),
        .joy0(6'd0),
        .joy1(6'd0),
        .ioctl_download(download),
        .ioctl_index(index),
        .ioctl_wr(wr),
        .ioctl_addr(addr),
        .ioctl_dout(data),
        .ce_pix(ce_pix),
        .color(color),
        .HSync(),
        .VSync(),
        .HBlank(HBlank),
        .VBlank(VBlank),
        .audio(audio),
        .tape_in(tape_level),
        .tape_motor(motor),
        .tape_read(tape_read),
        .tape_out(),
        .turbo(tape_turbo | turbo),
        .tape_audio(1'b0),
        .lcd(lcd),
        .orig(orig),
        .kbd_us(1'b1),
        .img_mounted(img_mounted[1:0]),
        .img_size(img_size),
        .sd_lba(fd_lba),
        .sd_rd(fd_rd),
        .sd_wr(fd_wr),
        .sd_ack(fd_ack),
        .sd_buff_addr(sd_buff_addr),
        .sd_buff_dout(sd_buff_dout),
        .sd_buff_din(fd_din),
        .sd_buff_wr(sd_buff_wr),
        .disk_motor(disk_motor),

        .rampac_we(rampac_we),
        .rampac_addr(rampac_addr),

        .mem_ready(ready),
        .video_addr(video_addr),
        .video_dout(video_dout),
        .ram_rd(ram_rd),
        .ram_wr(ram_wr),
        .ram_addr(ram_addr),
        .ram_din(ram_din),
        .ram_mask(ram_mask),
        .ram_dout(ram_dout),
        .ram_busy(ram_busy),
        .cpu_addr(pc),
        .cpu_ce(),
        .cpu_m1_n(),
        .dbg_io_wr(io_wr),
        .dbg_io_rd(io_rd),
        .dbg_io_port(io_port),
        .dbg_io_data(io_data),
        .dbg_op()
    );

    wire [15:0] peek_word = mem[{peek_addr[22:21], peek_addr[20:13], peek_addr[12:1]}];
    assign peek = peek_addr[0] ? peek_word[15:8] : peek_word[7:0];
    assign deck = deck_motor;
    assign fetch = pasopia7.fetch & ~pasopia7.fetch_d;
    assign lost = pasopia7.cpu_tick & ~pasopia7.cpu_go & (&pasopia7.owed);
    // the word in the output has to be the one of the address when the character is taken
    reg [21:0] served;
    always @(posedge clk)
        if (sdram.video_take[3]) served <= sdram.video_last;
    assign late = pasopia7.ce_char & ~lcd & ~orig & (served != {8'h02, pasopia7.v_gfx_addr});

    vga_lines vga_lines(
        .clk(clk),
        .ce(ce_pix),
        .hblank(HBlank),
        .vblank(VBlank),
        .color(color),
        .clk_pixel(clk_pixel),
        .tv(1'b0),
        .lcd(lcd),
        .display(2'd0),
        .scanlines(2'd0),
        .hs(hs),
        .vs(vs),
        .hb(hb),
        .vb(vb),
        .r(rgb[11:8]),
        .g(rgb[7:4]),
        .b(rgb[3:0])
    );

endmodule

// the CPU, with a clock only for each enable
module T80s(
    input RESET_n, CLK, CEN, OUT0, WAIT_n, INT_n, NMI_n, BUSRQ_n,
    output M1_n, MREQ_n, IORQ_n, RD_n, WR_n, RFSH_n, HALT_n, BUSAK_n,
    output [15:0] A,
    input [7:0] DI,
    output [7:0] DO
);

    reg on;
    wire gated = CLK & on;

    always @(negedge CLK)
        on <= CEN | ~RESET_n;

    T80s_core core(
        .CLK(gated),
        .*
    );

endmodule
