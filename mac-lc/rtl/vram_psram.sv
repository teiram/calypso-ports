// Frame buffer of the V8 video in the powerpack PSRAM: CPU writes go through a FIFO,
// and each scanline is read in bursts into one half of a two-line buffer.
//
// The contents are scrambled with a key from the address: a dithered picture would switch
// the four data lines together on every clock. The VGA pins need the phase of clk_vid as well.

module vram_psram #(
    parameter MHZ = 108
) (
    // PSRAM clock
    input clk,
    input init,

    // CPU writes (wr_clk): wr only while wr_hold is low, a few more are accepted
    input wr_clk,
    input wr,
    input [17:0] wr_addr,
    input [15:0] wr_data,
    input [1:0] wr_be,
    output reg wr_hold,

    // scanline request (vid_clk): line_t toggles with the rest already stable
    input vid_clk,
    input line_t,
    input line_buf,
    input [17:0] line_base,
    input [9:0] line_words,

    // line buffer read (vid_clk), registered
    input [9:0] rd_addr,
    output reg [15:0] rd_data,

    output PSRAM_CLK,
    inout [3:0] PSRAM_SIO,
    output PSRAM_CE
);

    // 32 words keep CE# low for 1.4 us of the 8 us allowed
    localparam [5:0] BURST = 6'd32;
    // writes served between two bursts of a pending line
    localparam [3:0] WR_SHARE = 4'd8;
    localparam [8:0] HOLD_LEVEL = 9'd240;

    function [8:0] gray2bin(input [8:0] g);
        integer i;
        for (i = 0; i < 9; i = i + 1)
            gray2bin[i] = ^(g >> i);
    endfunction

    // ---- Scrambler: a random word per column, and the rest of the address ----
    (* ramstyle = "M9K" *) reg [15:0] key_rom [0:255];
    reg [31:0] lfsr;
    integer n;
    integer m;
    initial begin
        lfsr = 32'h2545f491;
        for (n = 0; n < 256; n = n + 1) begin
            key_rom[n] = lfsr[15:0];
            for (m = 0; m < 32; m = m + 1)
                lfsr = {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
        end
    end

    function [15:0] row_key(input [17:0] a);
        row_key = {a[17:8], a[13:8]};
    endfunction

    // writes: one clock to look up the key
    reg wr_d = 1'b0;
    reg [17:0] wr_addr_d;
    reg [15:0] wr_data_d;
    reg [1:0] wr_be_d;
    reg [15:0] wr_key;
    always @(posedge wr_clk) begin
        wr_d <= wr;
        wr_addr_d <= wr_addr;
        wr_data_d <= wr_data ^ row_key(wr_addr);
        wr_be_d <= wr_be;
        wr_key <= key_rom[wr_addr[7:0]];
    end

    // reads: the address changes 4 clocks before the next word
    reg [17:0] key_addr;
    reg [15:0] rd_key_col;
    reg [15:0] rd_key;
    always @(posedge clk) begin
        rd_key_col <= key_rom[key_addr[7:0]];
        rd_key <= rd_key_col ^ row_key(key_addr);
    end

    // ---- Write FIFO, one M9K ----
    (* ramstyle = "M9K, no_rw_check" *) reg [35:0] fifo [0:255];
    reg [8:0] wptr = 9'd0;
    reg [8:0] wptr_g = 9'd0;
    reg [8:0] rptr = 9'd0;
    reg [8:0] rptr_g = 9'd0;
    reg [8:0] wptr_gs1 = 9'd0;
    reg [8:0] wptr_gs2 = 9'd0;
    reg [8:0] wptr_gs3 = 9'd0;
    reg [8:0] rptr_gs1 = 9'd0;
    reg [8:0] rptr_gs2 = 9'd0;
    reg [8:0] rptr_w = 9'd0;
    reg [35:0] fifo_q;
    wire [8:0] wptr_next = wptr + 9'd1;
    wire [8:0] rptr_next = rptr + 9'd1;
    wire [8:0] level = wptr - rptr_w;
    // Quartus moves rptr into the address register of the M9K, so fifo_q was read two
    // clocks ago: the third stage keeps that read away from the write it would collide with
    wire fifo_empty = wptr_gs3 == rptr_g;

    always @(posedge wr_clk) begin
        if (wr_d) begin
            fifo[wptr[7:0]] <= {wr_be_d, wr_addr_d, wr_data_d ^ wr_key};
            wptr <= wptr_next;
            wptr_g <= wptr_next ^ (wptr_next >> 1);
        end
        rptr_gs1 <= rptr_g;
        rptr_gs2 <= rptr_gs1;
        rptr_w <= gray2bin(rptr_gs2);
        wr_hold <= level >= HOLD_LEVEL;
    end

    // ---- Two-line buffer ----
    (* ramstyle = "M9K, no_rw_check" *) reg [15:0] linebuf [0:1023];
    reg fill_buf;
    reg [8:0] fill_idx;

    always @(posedge vid_clk)
        rd_data <= linebuf[rd_addr];

    // ---- PSRAM side ----
    localparam S_IDLE = 3'd0;
    localparam S_LEN = 3'd1;
    localparam S_REQ1 = 3'd2;
    localparam S_REQ2 = 3'd3;
    localparam S_WAIT = 3'd4;

    reg [2:0] state = S_IDLE;
    reg [2:0] line_ts = 3'd0;
    reg line_pend = 1'b0;
    reg [17:0] next_addr;
    reg [9:0] left = 10'd0;
    reg [5:0] len;
    reg [3:0] wr_left;
    reg is_read;

    reg [17:0] ram_addr;
    reg [15:0] ram_din;
    reg [1:0] ram_be;
    reg ram_rd = 1'b0;
    reg ram_we = 1'b0;
    wire [15:0] ram_dout;
    wire ram_dvalid;
    wire ram_ready;

    // bursts end at the 1 KB pages of the chip
    wire [9:0] page_left = 10'd512 - {1'b0, next_addr[8:0]};
    wire [9:0] run = left < page_left ? left : page_left;

    always @(posedge clk) begin
        wptr_gs1 <= wptr_g;
        wptr_gs2 <= wptr_gs1;
        wptr_gs3 <= wptr_gs2;
        fifo_q <= fifo[rptr[7:0]];

        line_ts <= {line_ts[1:0], line_t};
        if (line_ts[2] != line_ts[1])
            line_pend <= 1'b1;

        if (ram_dvalid && is_read) begin
            linebuf[{fill_buf, fill_idx}] <= ram_dout ^ rd_key;
            fill_idx <= fill_idx + 9'd1;
            key_addr <= key_addr + 18'd1;
        end

        case (state)
            S_IDLE: begin
                if (line_pend) begin
                    line_pend <= 1'b0;
                    next_addr <= line_base;
                    left <= line_words > 10'd512 ? 10'd512 : line_words;
                    fill_buf <= line_buf;
                    fill_idx <= 9'd0;
                    wr_left <= 4'd0;
                    state <= S_LEN;
                end else if (ram_ready) begin
                    if (left != 10'd0 && (fifo_empty || wr_left == 4'd0)) begin
                        ram_addr <= next_addr;
                        key_addr <= next_addr;
                        ram_be <= 2'b11;
                        ram_rd <= 1'b1;
                        is_read <= 1'b1;
                        next_addr <= next_addr + {12'd0, len};
                        left <= left - {4'd0, len};
                        wr_left <= WR_SHARE;
                        state <= S_REQ1;
                    end else if (!fifo_empty) begin
                        {ram_be, ram_addr, ram_din} <= fifo_q;
                        ram_we <= 1'b1;
                        is_read <= 1'b0;
                        rptr <= rptr_next;
                        rptr_g <= rptr_next ^ (rptr_next >> 1);
                        if (wr_left != 4'd0)
                            wr_left <= wr_left - 4'd1;
                        state <= S_REQ1;
                    end
                end
            end
            S_LEN: begin
                len <= run > {4'd0, BURST} ? BURST : run[5:0];
                state <= S_IDLE;
            end
            // ready falls two clocks after the request
            S_REQ1: begin
                ram_rd <= 1'b0;
                ram_we <= 1'b0;
                state <= S_REQ2;
            end
            S_REQ2:
                state <= S_WAIT;
            default:
                if (ram_ready)
                    state <= is_read ? S_LEN : S_IDLE;
        endcase
    end

    // len changes only after the burst, so it can feed rlen directly
    psram #(
        .MHZ(MHZ),
        .MAX_BURST(32))
    psram(
        .clk(clk),
        .init(init),

        .PSRAM_CLK(PSRAM_CLK),
        .PSRAM_SIO(PSRAM_SIO),
        .PSRAM_CE(PSRAM_CE),

        .addr({4'd0, ram_addr, 1'b0}),
        .din(ram_din),
        .dout(ram_dout),
        .wtbt(ram_be),
        .rd(ram_rd),
        .we(ram_we),
        .ready(ram_ready),
        .rlen(len),
        .dvalid(ram_dvalid)
    );

endmodule
