// Track RAM of the 3.5" WOZ controller in the SDRAM (64 KB per side).
//
// The drive reads a byte every 16 us and wants it one clock after the address, as from
// a BRAM: two 16-byte lines are kept in a block RAM, the current one and the next
// (line 0 after the last line of the track), filled with SDRAM burst reads. A drive
// write goes to its line at once (the drive does read-modify-write per bit) and to the
// SDRAM through a FIFO. Track loads go through the same FIFO and update a held line
// when written. A block to be saved is copied to a block RAM before its sd_wr is passed
// on; sd_buff_din is then a registered read of it.
//
// One engine does all SDRAM accesses in turn (FIFO first, so a read never passes a
// write): ch2 single-byte writes, ch1 16-byte line reads. A line read keeps the SDRAM
// busy for 19 clk_mem and would delay a native CPU read past its deadline: it only
// starts on rd_slot, just after the CPU read of the cycle.

module woz_track_sdram (
    input             clk,
    input             flush,         // reset, mount: forget the held lines

    // drive (flux_drive through the controller ports)
    input      [15:0] rd_addr,
    input             rd_side,
    output     [7:0]  rd_q,
    input             wr_we,
    input      [15:0] wr_addr,
    input             wr_side,
    input      [7:0]  wr_data,
    input      [15:0] last_byte,     // of the track being read, for the prefetch wrap
    input             rd_slot,       // a line read may start

    // track loads
    input             ld_we,
    input      [15:0] ld_addr,
    input             ld_side,
    input      [7:0]  ld_data,

    // block saves
    input             sv_active,
    input             sv_side,
    input      [6:0]  sv_blk,
    input      [8:0]  sv_addr,
    output reg [7:0]  sv_q,
    output            sv_ready,

    // SDRAM, byte address {BASE, side, addr}
    output reg        mem_wr_req = 1'b0, // toggle
    input             mem_wr_busy,
    output reg [24:1] mem_wr_addr,
    output reg        mem_wr_l,
    output reg        mem_wr_h,
    output reg [15:0] mem_wr_din,
    output reg        mem_rd_req = 1'b0, // toggle
    input             mem_rd_ack,
    output reg [24:1] mem_rd_addr,
    input     [127:0] mem_rd_line
);

parameter [5:0] BASE = 6'b100000;    // byte address bits 22:17 ($400000)

/////////////////  WRITE FIFO  ////////////////////

// {from load, side, addr, data}
reg [25:0] fifo [0:255];
reg [7:0] fifo_wp = 8'd0;
reg [7:0] fifo_rp = 8'd0;
reg [25:0] fifo_q;
wire fifo_empty = fifo_wp == fifo_rp;

always @(posedge clk) begin
    if (ld_we) begin
        fifo[fifo_wp] <= {1'b1, ld_side, ld_addr, ld_data};
        fifo_wp <= fifo_wp + 8'd1;
    end else if (wr_we) begin
        fifo[fifo_wp] <= {1'b0, wr_side, wr_addr, wr_data};
        fifo_wp <= fifo_wp + 8'd1;
    end
    fifo_q <= fifo[fifo_rp];
end

/////////////////  DRIVE LINES  ////////////////////

reg [1:0] line_valid = 2'b00;
reg [12:0] line_tag [0:1];           // {side, addr[15:4]}

wire [12:0] rd_key = {rd_side, rd_addr[15:4]};
wire [11:0] next_line = rd_addr[15:4] == last_byte[15:4] ? 12'd0 : rd_addr[15:4] + 12'd1;
wire [12:0] next_key = {rd_side, next_line};
wire [12:0] wr_key = {wr_side, wr_addr[15:4]};

wire rd_hit0 = line_valid[0] && line_tag[0] == rd_key;
wire rd_hit1 = line_valid[1] && line_tag[1] == rd_key;
wire next_hit = (line_valid[0] && line_tag[0] == next_key) || (line_valid[1] && line_tag[1] == next_key);
wire wr_hit0 = line_valid[0] && line_tag[0] == wr_key;
wire wr_hit1 = line_valid[1] && line_tag[1] == wr_key;
wire wr_q_hit0 = line_valid[0] && line_tag[0] == fifo_q[24:12];
wire wr_q_hit1 = line_valid[1] && line_tag[1] == fifo_q[24:12];

// port A: engine (fills, load writes); port B: drive (as the original track BRAM)
reg  [4:0] lb_addr_a;
reg  [7:0] lb_din_a;
reg        lb_we_a;
wire       lb_we_b = wr_we && (wr_hit0 || wr_hit1);
wire [4:0] lb_addr_b = lb_we_b ? {wr_hit1, wr_addr[3:0]} : {rd_hit1, rd_addr[3:0]};

bram #(.width_a(8), .widthad_a(5)) lines (
    .clock_a(clk),
    .wren_a(lb_we_a),
    .address_a(lb_addr_a),
    .data_a(lb_din_a),
    .q_a(),
    .clock_b(clk),
    .wren_b(lb_we_b),
    .address_b(lb_addr_b),
    .data_b(wr_data),
    .q_b(rd_q)
);

/////////////////  SAVE BLOCK  ////////////////////

reg [7:0] blk [0:511];
reg [8:0] blk_waddr;
reg [7:0] blk_din;
reg blk_we;

always @(posedge clk) begin
    if (blk_we)
        blk[blk_waddr] <= blk_din;
    sv_q <= blk[sv_addr];
end

reg stage_valid = 1'b0;
reg [7:0] stage_key = 8'hFF;         // {side, blk}
assign sv_ready = stage_valid && stage_key == {sv_side, sv_blk};

/////////////////  ENGINE  ////////////////////

localparam E_IDLE  = 2'd0;
localparam E_POP   = 2'd1;
localparam E_READ  = 2'd2;
localparam E_COPY  = 2'd3;

reg [1:0] state = E_IDLE;
reg fill_stage;                      // filling the save block (else a drive line)
reg fill_slot;
reg [12:0] fill_key;
reg fill_bad;                        // a drive write to the line being filled
reg [4:0] stage_line = 5'd0;
reg [3:0] copy_cnt;
reg rd_wait;

wire [7:0] line_byte = mem_rd_line[{copy_cnt, 3'b000} +: 8];
wire [7:0] sv_key = {sv_side, sv_blk};
// slot 0 holds the next line: the current one goes to slot 1
wire miss_slot = line_valid[0] && line_tag[0] == next_key;

always @(posedge clk) begin
    lb_we_a <= 1'b0;
    blk_we <= 1'b0;

    if (!fill_stage && wr_we && wr_key == fill_key)
        fill_bad <= 1'b1;

    case (state)
        E_IDLE: begin
            // mem_wr_busy is high from the clock after a write toggle
            if (!mem_wr_busy) begin
                if (!fifo_empty) begin
                    // fifo_q follows fifo_rp one clock late
                    state <= E_POP;
                end else if (!(rd_hit0 || rd_hit1)) begin
                    fill_stage <= 1'b0;
                    fill_slot <= miss_slot;
                    line_valid[miss_slot] <= 1'b0;
                    fill_key <= rd_key;
                    state <= E_READ;
                end else if (!next_hit) begin
                    fill_stage <= 1'b0;
                    fill_slot <= ~rd_hit1;
                    line_valid[~rd_hit1] <= 1'b0;
                    fill_key <= next_key;
                    state <= E_READ;
                end else if (sv_active && !sv_ready) begin
                    if (stage_key != sv_key) begin
                        stage_key <= sv_key;
                        stage_line <= 5'd0;
                        stage_valid <= 1'b0;
                    end else begin
                        fill_stage <= 1'b1;
                        fill_key <= {sv_key, stage_line};
                        state <= E_READ;
                    end
                end
            end
            // a write in this clock may miss the fill's SDRAM read
            fill_bad <= wr_we;
            rd_wait <= 1'b1;
        end

        E_POP: begin
            mem_wr_addr <= {2'b00, BASE, fifo_q[24:9]};
            mem_wr_din <= {fifo_q[7:0], fifo_q[7:0]};
            mem_wr_l <= ~fifo_q[8];
            mem_wr_h <= fifo_q[8];
            mem_wr_req <= ~mem_wr_req;
            fifo_rp <= fifo_rp + 8'd1;
            // a load updates a held line (a drive write is there already)
            if (fifo_q[25] && (wr_q_hit0 || wr_q_hit1)) begin
                lb_addr_a <= {wr_q_hit1, fifo_q[11:8]};
                lb_din_a <= fifo_q[7:0];
                lb_we_a <= 1'b1;
            end
            state <= E_IDLE;
        end

        E_READ: begin
            if (rd_wait) begin
                if (rd_slot) begin
                    mem_rd_addr <= {2'b00, BASE, fill_key, 3'b000};
                    mem_rd_req <= ~mem_rd_req;
                    rd_wait <= 1'b0;
                end
            end else if (mem_rd_ack == mem_rd_req) begin
                copy_cnt <= 4'd0;
                state <= E_COPY;
            end
        end

        E_COPY: begin
            if (fill_stage) begin
                blk_waddr <= {stage_line, copy_cnt};
                blk_din <= line_byte;
                blk_we <= 1'b1;
            end else begin
                lb_addr_a <= {fill_slot, copy_cnt};
                lb_din_a <= line_byte;
                lb_we_a <= 1'b1;
            end
            copy_cnt <= copy_cnt + 4'd1;
            if (copy_cnt == 4'd15) begin
                if (fill_stage) begin
                    stage_line <= stage_line + 5'd1;
                    if (stage_line == 5'd31)
                        stage_valid <= 1'b1;
                end else begin
                    line_tag[fill_slot] <= fill_key;
                    line_valid[fill_slot] <= !(fill_bad || (wr_we && wr_key == fill_key));
                end
                state <= E_IDLE;
            end
        end
    endcase

    // a staged block is only good for the save it was made for
    if (flush || !sv_active) begin
        stage_valid <= 1'b0;
        stage_line <= 5'd0;
    end
    if (flush)
        line_valid <= 2'b00;
end

endmodule
