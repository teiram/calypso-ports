// The Lynx core on lynx_sdram and the SDRAM model, or (REF) on ideal memories. Driven by
// tb_lynx.cpp, which downloads the files and writes the frames.
module tb_lynx (
    input clk,
    input init,
    input reset_in,

    input bios_wr,
    input [8:0] bios_addr,
    input [7:0] bios_data,

    input cart_wr,
    input [19:0] cart_addr,
    input [15:0] cart_data,
    input [19:0] cart_size,

    input [8:0] joy,

    output pixel_we,
    output [13:0] pixel_addr,
    output [11:0] pixel_data,
    output [15:0] audio_l,

    output int errors,
    output int refreshes,
    output int stalls
);
    wire [19:0] rom_addr;
    wire [15:0] rom_data;
    wire rom_req;
    wire rom_ack;
    wire ram_slot;
    wire ram_en;
    wire [15:0] ram_addr;
    wire [7:0] ram_din;
    wire ram_we;
    wire [7:0] ram_dout;
    wire ram_stall;
    wire [15:0] ramb_addr;
    wire [7:0] ramb_din;
    wire ramb_we;
    wire ready;

    LynxTop LynxTop(
        .clk(clk),
        .reset_in(reset_in | ~ready),
        .pause_in(1'b0),
        .rom_addr(rom_addr),
        .rom_byte(rom_addr[0] ? rom_data[15:8] : rom_data[7:0]),
        .rom_req(rom_req),
        .rom_ack(rom_ack),
        .romsize(cart_size),
        .romwrite_data(cart_data),
        .romwrite_addr(cart_addr),
        .romwrite_wren(cart_wr),
        .bios_wraddr(bios_addr),
        .bios_wrdata(bios_data),
        .bios_wr(bios_wr),
        .pixel_out_addr(pixel_addr),
        .pixel_out_data(pixel_data),
        .pixel_out_we(pixel_we),
        .audio_l(audio_l),
        .audio_r(),
        .ram_slot(ram_slot),
        .ram_en(ram_en),
        .ram_addr(ram_addr),
        .ram_dataWrite(ram_din),
        .ram_wren(ram_we),
        .ram_dataIn(ram_dout),
        .ram_stall(ram_stall),
        .ramb_addr(ramb_addr),
        .ramb_dataOut(ramb_din),
        .ramb_wren(ramb_we),
        .fastforward(1'b0),
        .turbo(1'b0),
        .speedselect(2'b00),
        .fpsoverlay_on(1'b0),
        .JoyUP(joy[3]),
        .JoyDown(joy[2]),
        .JoyLeft(joy[1]),
        .JoyRight(joy[0]),
        .KeyA(joy[4]),
        .KeyB(joy[5]),
        .Option1(joy[6]),
        .Option2(joy[7]),
        .KeyPause(joy[8]),
        .increaseSSHeaderCount(1'b0),
        .save_state(1'b0),
        .load_state(1'b0),
        .savestate_number(2'd0),
        .state_loaded(),
        .SAVE_out_Din(),
        .SAVE_out_Dout(64'd0),
        .SAVE_out_Adr(),
        .SAVE_out_rnw(),
        .SAVE_out_ena(),
        .SAVE_out_be(),
        .SAVE_out_done(1'b0),
        .rewind_on(1'b0),
        .rewind_active(1'b0),
        .cheat_clear(1'b0),
        .cheats_enabled(1'b0),
        .cheat_on(1'b0),
        .cheat_in(128'd0),
        .cheats_active()
    );

    // ce as the core sees it: 2 clocks after the slot starts
    reg [1:0] slot_d = 2'd0;
    always @(posedge clk) begin
        slot_d <= {slot_d[0], ram_slot};
    end
    wire ce_time = slot_d[1];

    // the SDRAM takes the access at the slot, it must not change until ce
    reg [24:0] acc_slot;
    int unstable = 0;
    always @(posedge clk) begin
        if (ram_slot) begin
            acc_slot <= {ram_we, ram_we ? ram_din : 8'd0, ram_addr};
        end
        if (ce_time && ram_en && acc_slot != {ram_we, ram_we ? ram_din : 8'd0, ram_addr}) begin
            unstable <= unstable + 1;
            if (unstable < 10) $display("access changed between slot and ce");
        end
        if (ram_slot && ram_en && ram_stall) begin
            stalls <= stalls + 1;
        end
    end

`ifdef REF
    // ideal memories: a block RAM enabled by ce, cartridge data the next clock
    reg [7:0] ram[65535:0];
    reg [15:0] cart[524287:0];
    reg [7:0] q;
    reg [15:0] cart_q;
    reg cart_ack;
    assign ram_dout = q;
    assign rom_data = cart_q;
    assign rom_ack = cart_ack;
    assign ram_stall = 1'b0;
    assign ready = ~init;
    assign errors = unstable;
    assign refreshes = 0;

    always @(posedge clk) begin
        if (ce_time & ram_en) begin
            q <= ram[ram_addr];
            if (ram_we) begin
                ram[ram_addr] <= ram_din;
                q <= ram_din;
            end
        end
        if (ramb_we) begin
            ram[ramb_addr] <= ramb_din;
        end
        if (cart_wr) begin
            cart[cart_addr[19:1]] <= cart_data;
        end
        cart_q <= cart[rom_addr[19:1]];
        cart_ack <= rom_req;
    end
`else
    wire [15:0] dq;
    wire [11:0] a;
    wire [1:0] ba;
    wire dqml;
    wire dqmh;
    wire ncs;
    wire nras;
    wire ncas;
    wire nwe;
    int model_errors;
    assign errors = unstable + model_errors;

    lynx_sdram lynx_sdram(
        .clk(clk),
        .init(init),
        .ready(ready),
        .SDRAM_DQ(dq),
        .SDRAM_A(a),
        .SDRAM_BA(ba),
        .SDRAM_DQML(dqml),
        .SDRAM_DQMH(dqmh),
        .SDRAM_nCS(ncs),
        .SDRAM_nRAS(nras),
        .SDRAM_nCAS(ncas),
        .SDRAM_nWE(nwe),
        .SDRAM_CKE(),
        .slot(ram_slot),
        .ram_en(ram_en),
        .ram_addr(ram_addr),
        .ram_we(ram_we),
        .ram_din(ram_din),
        .ram_dout(ram_dout),
        .ram_stall(ram_stall),
        .ramb_we(ramb_we),
        .ramb_addr(ramb_addr),
        .ramb_din(ramb_din),
        .cart_we(cart_wr),
        .cart_waddr(cart_addr[19:1]),
        .cart_din(cart_data),
        .cart_rd(rom_req),
        .cart_raddr(rom_addr[19:1]),
        .cart_dout(rom_data),
        .cart_ack(rom_ack)
    );

    sdram_model sdram_model(
        .clk(clk),
        .dq(dq),
        .a(a),
        .ba(ba),
        .dqml(dqml),
        .dqmh(dqmh),
        .ncs(ncs),
        .nras(nras),
        .ncas(ncas),
        .nwe(nwe),
        .errors(model_errors),
        .refreshes(refreshes)
    );
`endif
endmodule
