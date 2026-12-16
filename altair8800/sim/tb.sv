// The machine with a plain memory

module tb(
    input clk,
    input por,
    input reset,
    input [3:0] img_mounted,
    input [31:0] img_size,
    output [31:0] sd_lba,
    output [3:0] sd_rd,
    output [3:0] sd_wr,
    input sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_buff_dout,
    output [7:0] sd_buff_din,
    input sd_buff_wr,
    input load_we,
    input [15:0] load_addr,
    input [7:0] load_data,
    input key_strobe,
    input key_pressed,
    input key_extended,
    input [7:0] key_code,
    output hsync,
    output vsync,
    output hblank,
    output vblank,
    output [11:0] rgb,
    output [7:0] serial_out,
    output serial_strobe
);

    reg [7:0] mem[65536];
    reg [7:0] q;
    reg old_rd;
    wire [15:0] ram_addr;
    wire ram_rd;
    wire ram_we;
    wire [7:0] ram_din;

    // as the controller, it reads when the request rises
    always @(posedge clk) begin
        old_rd <= ram_rd;
        if (load_we)
            mem[load_addr] <= load_data;
        else if (ram_we)
            mem[ram_addr] <= ram_din;
        if (ram_rd & ~old_rd)
            q <= mem[ram_addr];
    end

    machine machine(
        .clk(clk),
        .por(por),
        .reset(reset),
        .write_protect(1'b0),
        .sound_enable(1'b1),
        .sound_motor(1'b1),
        .img_mounted(img_mounted),
        .img_size(img_size),
        .sd_lba(sd_lba),
        .sd_rd(sd_rd),
        .sd_wr(sd_wr),
        .sd_ack(sd_ack),
        .sd_buff_addr(sd_buff_addr),
        .sd_buff_dout(sd_buff_dout),
        .sd_buff_din(sd_buff_din),
        .sd_buff_wr(sd_buff_wr),
        .ram_addr(ram_addr),
        .ram_rd(ram_rd),
        .ram_we(ram_we),
        .ram_din(ram_din),
        .ram_dout(q),
        .key_strobe(key_strobe),
        .key_pressed(key_pressed),
        .key_extended(key_extended),
        .key_code(key_code),
        .terminal_color(2'd0),
        .flashing_cursor(1'b0),
        .hsync(hsync),
        .vsync(vsync),
        .hblank(hblank),
        .vblank(vblank),
        .rgb(rgb),
        .audio()
    );

    assign serial_out = machine.terminal.serial_out;
    assign serial_strobe = machine.terminal.serial_out_strobe;

endmodule
