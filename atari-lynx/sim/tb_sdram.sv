// lynx_sdram with random traffic: a new access in (nearly) every ce, so refreshes have to
// stall the core, with cartridge reads and BS93 writes alongside.
`timescale 1ns/1ps
module tb_sdram;
    reg clk = 1'b0;
    always #7.8125 clk = ~clk;

    reg init = 1'b1;
    wire ready;
    reg [1:0] ce_cnt = 2'd0;
    reg ce = 1'b0;
    wire slot = ce_cnt == 2'd2;

    reg ram_en = 1'b0;
    reg [15:0] ram_addr = 16'd0;
    reg ram_we = 1'b0;
    reg [7:0] ram_din = 8'd0;
    wire [7:0] ram_dout;
    wire ram_stall;
    reg ramb_we = 1'b0;
    reg [15:0] ramb_addr;
    reg [7:0] ramb_din;
    reg cart_we = 1'b0;
    reg [19:1] cart_waddr;
    reg [15:0] cart_din;
    reg cart_rd = 1'b0;
    reg [19:1] cart_raddr;
    wire [15:0] cart_dout;
    wire cart_ack;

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
    int refreshes;

    lynx_sdram dut(
        .clk(clk), .init(init), .ready(ready),
        .SDRAM_DQ(dq), .SDRAM_A(a), .SDRAM_BA(ba), .SDRAM_DQML(dqml), .SDRAM_DQMH(dqmh),
        .SDRAM_nCS(ncs), .SDRAM_nRAS(nras), .SDRAM_nCAS(ncas), .SDRAM_nWE(nwe), .SDRAM_CKE(),
        .slot(slot), .ram_en(ram_en), .ram_addr(ram_addr), .ram_we(ram_we), .ram_din(ram_din),
        .ram_dout(ram_dout), .ram_stall(ram_stall),
        .ramb_we(ramb_we), .ramb_addr(ramb_addr), .ramb_din(ramb_din),
        .cart_we(cart_we), .cart_waddr(cart_waddr), .cart_din(cart_din),
        .cart_rd(cart_rd), .cart_raddr(cart_raddr), .cart_dout(cart_dout), .cart_ack(cart_ack)
    );
    sdram_model model(
        .clk(clk), .dq(dq), .a(a), .ba(ba), .dqml(dqml), .dqmh(dqmh), .ncs(ncs), .nras(nras),
        .ncas(ncas), .nwe(nwe), .errors(model_errors), .refreshes(refreshes)
    );

    reg [7:0] ram_ref[65535:0];
    reg [15:0] cart_ref[1023:0];
    reg [7:0] q_ref;
    reg q_valid = 1'b0;
    reg run = 1'b0;
    int errors = 0;
    int stalls = 0;
    int checks = 0;
    int cart_checks = 0;
    int busy_pct = 100;
    reg cart_busy = 1'b0;

    // the core: ce every 4 clocks unless stalled, outputs change with ce
    always @(posedge clk) begin
        ce_cnt <= ce_cnt + 2'd1;
        ce <= ce_cnt == 2'd3 && !ram_stall && run;
        if (ce_cnt == 2'd3 && ram_stall && run) stalls <= stalls + 1;
        if (ce) begin
            if (q_valid) begin
                checks <= checks + 1;
                if (ram_dout !== q_ref) begin
                    errors <= errors + 1;
                    if (errors < 10) $display("%0t ram %h, expected %h", $time, ram_dout, q_ref);
                end
            end
            // block RAM behaviour: sample the access now, check it at the next ce
            if (ram_we) ram_ref[ram_addr] <= ram_din;
            q_ref <= ram_we ? ram_din : ram_ref[ram_addr];
            q_valid <= 1'b1;
            if ($urandom_range(99) < busy_pct) begin
                ram_addr <= {7'd0, 9'($urandom)} ^ ($urandom_range(1) ? 16'hc000 : 16'h0);
                ram_we <= $urandom_range(2) == 0;
                ram_din <= $urandom;
            end else begin
                ram_we <= 1'b0;
            end
        end

        cart_rd <= 1'b0;
        if (run && !cart_busy && $urandom_range(20) == 0) begin
            cart_rd <= 1'b1;
            cart_raddr <= $urandom_range(1023);
            cart_busy <= 1'b1;
        end
        if (cart_ack) begin
            cart_busy <= 1'b0;
            cart_checks <= cart_checks + 1;
            if (cart_dout !== cart_ref[cart_raddr[10:1]]) begin
                errors <= errors + 1;
                if (errors < 10) $display("%0t cart %h, expected %h", $time, cart_dout, cart_ref[cart_raddr[10:1]]);
            end
        end
    end

    initial begin
        repeat (20) @(posedge clk);
        init <= 1'b0;
        wait (ready);
        // pairs of bytes through the second port and words of the cartridge, as a download
        for (int i = 0; i < 65536; i += 2) begin
            for (int k = 0; k < 2; k++) begin
                ramb_we <= 1'b1;
                ramb_addr <= i + k;
                ramb_din <= $urandom;
                cart_we <= k == 0 && i < 2048;
                cart_waddr <= i/2;
                cart_din <= $urandom;
                @(posedge clk);
                #1;
                ram_ref[ramb_addr] = ramb_din;
                if (cart_we) cart_ref[cart_waddr[10:1]] = cart_din;
            end
            ramb_we <= 1'b0;
            cart_we <= 1'b0;
            repeat (38) @(posedge clk);
        end
        ram_en <= 1'b1;
        run <= 1'b1;
        repeat (2000000) @(posedge clk);
        busy_pct = 60;
        repeat (2000000) @(posedge clk);
        errors = errors + model_errors;
        $display("%0d ram and %0d cart checks, %0d refreshes, %0d stalls, %0d errors", checks, cart_checks, refreshes, stalls, errors);
        if (errors != 0 || stalls == 0 || cart_checks == 0) $fatal(1, "TB FAIL");
        $display("TB PASS");
        $finish;
    end
endmodule
