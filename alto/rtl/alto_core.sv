// Xerox Alto II without its memories: processor, display, disk, keyboard and
// mouse, and an Ethernet interface with nobody at the other side.

module alto_core(
    input clk,
    input reset,
    input ram3k,

    // Main memory. A read returns the words addr and addr^1 and has 28 clocks
    output mem_rd,
    output mem_wr,
    output [17:0] mem_addr,
    output [15:0] mem_din,
    input [15:0] mem_dout0,
    input [15:0] mem_dout1,

    // Disk images, in words
    input [1:0] disk_loaded,
    output img_rd,
    output img_wr,
    output img_drive,
    output [20:0] img_addr,
    output [15:0] img_din,
    input [15:0] img_dout,

    // Frame buffer, 1 = white
    output fb_we,
    output [9:0] fb_line,
    output [5:0] fb_col,
    output [15:0] fb_data,

    // 1 = pressed
    input [63:0] keys,
    input [2:0] mouse_buttons,
    input mouse_strobe,
    input signed [8:0] mouse_dx,
    input signed [8:0] mouse_dy
);

    reg [2:0] ph;
    always @(posedge clk) begin
        if (reset) ph <= 3'd0;
        else ph <= ph + 3'd1;
    end

    wire exec;
    wire [3:0] task_cur;
    wire [3:0] task_next;
    wire task_change;
    wire [3:0] f1;
    wire [3:0] f2;
    wire [2:0] bs;
    wire use_const;
    wire [15:0] bus;
    wire soft_reset;

    wire [15:0] disk_bus;
    wire [15:0] mouse_bus;
    wire [9:0] disk_next;
    wire [9:0] display_next;
    wire [15:0] ether_bus;
    wire [9:0] ether_next;
    wire [15:0] ether_wakeup;
    wire line_tick;
    wire [15:0] disk_wakeup;
    wire [15:0] display_wakeup;

    alto_cpu alto_cpu(
        .clk(clk),
        .reset(reset),
        .ph(ph),
        .ram3k(ram3k),

        .wakeup(disk_wakeup | display_wakeup | ether_wakeup),

        .exec(exec),
        .task_cur(task_cur),
        .task_next(task_next),
        .task_change(task_change),
        .f1(f1),
        .f2(f2),
        .bs(bs),
        .use_const(use_const),
        .bus(bus),
        .dev_bus(disk_bus & mouse_bus & ether_bus),
        .dev_next(disk_next | display_next | ether_next),
        .soft_reset(soft_reset),

        .mem_rd(mem_rd),
        .mem_wr(mem_wr),
        .mem_addr(mem_addr),
        .mem_din(mem_din),
        .mem_dout0(mem_dout0),
        .mem_dout1(mem_dout1),

        .keys(keys),
        .utilin({13'h1FFF, ~mouse_buttons})
    );

    alto_display alto_display(
        .clk(clk),
        .reset(reset),
        .ph(ph),

        .exec(exec),
        .task_cur(task_cur),
        .task_next(task_next),
        .task_change(task_change),
        .f1(f1),
        .f2(f2),
        .bus(bus),
        .next_mod(display_next),
        .wakeup(display_wakeup),
        .line_tick(line_tick),

        .fb_we(fb_we),
        .fb_line(fb_line),
        .fb_col(fb_col),
        .fb_data(fb_data)
    );

    alto_disk alto_disk(
        .clk(clk),
        .reset(reset),
        .ph(ph),

        .exec(exec),
        .task_cur(task_cur),
        .task_next(task_next),
        .task_change(task_change),
        .f1(f1),
        .f2(f2),
        .bs(bs),
        .use_const(use_const),
        .bus(bus),
        .soft_reset(soft_reset),
        .bus_out(disk_bus),
        .next_mod(disk_next),
        .wakeup(disk_wakeup),

        .loaded(disk_loaded),
        .img_rd(img_rd),
        .img_wr(img_wr),
        .img_drive(img_drive),
        .img_addr(img_addr),
        .img_din(img_din),
        .img_dout(img_dout)
    );

    alto_ethernet alto_ethernet(
        .clk(clk),
        .reset(reset),
        .ph(ph),

        .exec(exec),
        .task_cur(task_cur),
        .f1(f1),
        .f2(f2),
        .bs(bs),
        .use_const(use_const),
        .bus(bus),
        .bus_out(ether_bus),
        .next_mod(ether_next),
        .wakeup(ether_wakeup),

        .line_tick(line_tick)
    );

    alto_mouse alto_mouse(
        .clk(clk),
        .reset(reset),
        .poll(exec & ~use_const & bs == 3'd6),
        .selected(~use_const & bs == 3'd6),
        .bus_out(mouse_bus),
        .strobe(mouse_strobe),
        .dx(mouse_dx),
        .dy(mouse_dy)
    );

endmodule
