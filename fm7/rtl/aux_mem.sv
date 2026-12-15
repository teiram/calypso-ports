// The slow SDRAM clients (downloads, tape, kanji ROM, ROM sets) on one controller port.
// Downloads go through a small FIFO: bytes come every ~16 clocks, and a write may have to
// wait for three other ports and a refresh. The readers see the rd/ready/dout interface
// of the MiSTer sdram.sv, which SDRAM_MUX expects.

module aux_mem(
    input clk,
    input reset,

    input dl_wr,
    input [22:0] dl_addr,
    input [7:0] dl_data,

    input [24:0] tape_addr,
    input tape_rd,

    input [24:0] kanji_addr,
    input kanji_rd,
    output kanji_gnt,
    output kanji_ready,

    input [24:0] romset_addr,
    input romset_rd,
    output romset_gnt,
    output romset_ready,

    output reg ready,
    output reg [15:0] dout,

    // controller port
    output reg req = 1'b0,
    input ack,
    output reg we,
    output reg [22:0] addr,
    output reg [7:0] din,
    input [31:0] q
);

    reg [30:0] fifo [0:7];
    reg [2:0] wp;
    reg [2:0] rp;
    reg popped;
    wire [30:0] head = fifo[rp];
    wire pop = (wp != rp) && ready && !popped;

    always @(posedge clk) begin
        popped <= pop;
        if (reset) begin
            wp <= 3'd0;
            rp <= 3'd0;
        end else begin
            if (dl_wr) begin
                fifo[wp] <= {dl_addr, dl_data};
                wp <= wp + 3'd1;
            end
            if (pop)
                rp <= rp + 3'd1;
        end
    end

    wire [24:0] mux_addr;
    wire [7:0] mux_din;
    wire mux_we;
    wire mux_rd;
    SDRAM_MUX SDRAM_MUX(
        .CLKSYS(clk),
        .DL_WR(pop),
        .DL_ADDR({2'b00, head[30:8]}),
        .DL_DATA(head[7:0]),
        .TAPE_ADDR(tape_addr),
        .TAPE_RD(tape_rd),
        .TAPE_READY(),
        .KANJI_ADDR(kanji_addr),
        .KANJI_RD(kanji_rd),
        .KANJI_GNT(kanji_gnt),
        .KANJI_READY(kanji_ready),
        .ROMSET_ADDR(romset_addr),
        .ROMSET_RD(romset_rd),
        .ROMSET_GNT(romset_gnt),
        .ROMSET_READY(romset_ready),
        .SD_ADDR(mux_addr),
        .SD_DIN(mux_din),
        .SD_WE(mux_we),
        .SD_RD(mux_rd),
        .SD_READY(ready),
        .SD_DOUT(dout),
        .SD_DOUT_OUT()
    );

    wire [15:0] word = addr[1] ? q[31:16] : q[15:0];
    reg old_we;
    reg old_rd;
    reg ack_s;
    always @(posedge clk) begin
        ack_s <= ack;
        old_we <= mux_we;
        old_rd <= mux_rd;
        if (reset) begin
            ready <= 1'b1;
        end else if (!ready) begin
            if (req == ack_s) begin
                ready <= 1'b1;
                // the addressed byte comes first
                if (!we)
                    dout <= addr[0] ? {word[7:0], word[15:8]} : word;
            end
        end else if ((mux_we & ~old_we) | (mux_rd & ~old_rd)) begin
            ready <= 1'b0;
            req <= ~req;
            we <= mux_we;
            addr <= mux_addr[22:0];
            din <= mux_din;
        end
    end

endmodule
