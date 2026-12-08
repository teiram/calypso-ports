// 24x80 text display: screen RAM (3 KB, CPU port on clk_sys), character ROMs (2 KB per ROM
// set, loaded on clk_sys) and the dot generator on clk_vid, following video_timing's hc / vc.
// Cell 8x12, glyph bit 0 = leftmost dot, code bit 7 = inverse, the cursor inverts the cell.
// Hardware scroll as the CRT 5027: the top row is screen RAM row (R6 + 1) mod 24.

module video_gen (
    input clk_sys,

    input vram_we,
    input [11:0] vram_addr,
    input [7:0] vram_din,
    output reg [7:0] vram_dout,

    input crom_wr,
    input [12:0] crom_addr,
    input [7:0] crom_din,
    input [1:0] rom_set,

    input [4:0] crt_last_row,
    input [6:0] crt_cur_col,
    input [4:0] crt_cur_row,

    input clk_vid,
    input ce_pix,
    input [9:0] hc,
    input [8:0] vc,
    output reg pix
);

    ///////////////////   MEMORIES   ///////////////////

    reg [7:0] vram[0:3071];
    reg [11:0] vid_addr;
    reg [7:0] vid_code;

    always @(posedge clk_sys) begin
        if (vram_we) vram[vram_addr] <= vram_din;
        vram_dout <= vram[vram_addr];
    end

    always @(posedge clk_vid) begin
        vid_code <= vram[vid_addr];
    end

    reg [7:0] crom[0:6143];
    reg [10:0] glyph_addr;
    reg [7:0] glyph_q;

    always @(posedge clk_sys) begin
        if (crom_wr) crom[crom_addr] <= crom_din;
    end

    // quasi-static: the ROM set only changes while the machine is in reset
    reg [1:0] rom_set_s1;
    reg [1:0] rom_set_s;

    always @(posedge clk_vid) begin
        rom_set_s1 <= rom_set;
        rom_set_s <= rom_set_s1;
        glyph_q <= crom[{rom_set_s, glyph_addr}];
    end

    ///////////////////   CRT REGISTERS   ///////////////////

    // quasi-static: resynchronised once per line
    reg [4:0] last_row_s;
    reg [4:0] last_row;
    reg [6:0] cur_col_s;
    reg [6:0] cur_col;
    reg [4:0] cur_row_s;
    reg [4:0] cur_row;

    always @(posedge clk_vid) begin
        last_row_s <= crt_last_row;
        cur_col_s <= crt_cur_col;
        cur_row_s <= crt_cur_row;
        if (ce_pix && hc == 10'd640) begin
            last_row <= last_row_s;
            cur_col <= cur_col_s;
            cur_row <= cur_row_s;
        end
    end

    ///////////////////   ROW / LINE   ///////////////////

    // set at the start of the horizontal blank for the line that follows
    reg [4:0] row;
    reg [3:0] line;

    always @(posedge clk_vid) begin
        if (ce_pix && hc == 10'd640) begin
            if (vc == 9'd311) begin
                row <= 5'd0;
                line <= 4'd0;
            end else if (line == 4'd11) begin
                row <= row + 5'd1;
                line <= 4'd0;
            end else begin
                line <= line + 4'd1;
            end
        end
    end

    wire [5:0] row_sum = {1'b0, last_row} + 6'd1 + {1'b0, row};
    wire [5:0] row_m = (row_sum >= 6'd48) ? row_sum - 6'd48 : (row_sum >= 6'd24) ? row_sum - 6'd24 : row_sum;
    wire [4:0] vram_row = row_m[4:0];

    ///////////////////   DOTS   ///////////////////

    // the next cell is fetched during the current one; the last cell of the line fetches column 0
    wire [6:0] col_next = (hc[9:3] == 7'd99) ? 7'd0 : hc[9:3] + 7'd1;

    reg [6:0] fetch_col;
    reg inv_next;
    reg [7:0] glyph_next;
    reg [7:0] shift;

    always @(posedge clk_vid) begin
        if (ce_pix) begin
            case (hc[2:0])
                3'd0: begin
                    fetch_col <= col_next;
                    vid_addr <= {vram_row, col_next};
                end
                3'd2: begin
                    glyph_addr <= {vid_code[6:0], line};
                    inv_next <= vid_code[7] ^ (vram_row == cur_row && fetch_col == cur_col);
                end
                3'd4: begin
                    glyph_next <= (row < 5'd24 && fetch_col < 7'd80) ? glyph_q ^ {8{inv_next}} : 8'd0;
                end
                default: ;
            endcase

            if (hc[2:0] == 3'd7) begin
                shift <= glyph_next;
                pix <= glyph_next[0];
            end else begin
                shift <= {1'b0, shift[7:1]};
                pix <= shift[1];
            end
        end
    end

endmodule
