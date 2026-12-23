// Amstrad Plus sprites, one pipeline for the 16 of them.
//
// 64 MHz clock and 16 MHz dots: a group of 4 dots takes 16 clocks, one for each
// sprite. Each clock tests a sprite against the 4 dots of a group, reads its 4
// pixels from 4 banks of RAM and merges them, sprite 0 first.
//
// The attributes of a sprite are sampled 5 to 20 clocks before its group.
// The first character after the seam never shows sprites, X = 0 is the next dot.

module sprites_tdm
(
    input             clk,
    input             reset,
    input             pixen,    // 16 MHz, on clocks 3, 7, 11 and 15 of a group
    input             clken,    // character edge, with pixen
    input             hwrap,    // with clken: a new line starts

    input       [6:0] line,
    input       [4:0] row,

    input     [159:0] spr_x,
    input     [143:0] spr_y,
    input      [63:0] spr_mag,
    input             attr_wr,  // the CPU writes an attribute
    input     [179:0] spr_pal,  // {G,R,B}, colours 1 to 15

    // pixel RAM, CPU side
    input             acc_en,   // hides the sprite acc_idx
    input       [3:0] acc_idx,
    input             host_wr,
    input      [11:0] host_addr,
    input       [3:0] host_wdata,
    output      [3:0] host_rdata,

    output            spr_en,
    output     [11:0] spr_rgb   // {R,G,B}
);

wire unused = &{row[4:3], 1'b0};

function [3:0] source_index;
    input [5:0] offset;
    input [1:0] mag;
    case (mag)
        2'd1: source_index = offset[3:0];
        2'd2: source_index = offset[4:1];
        default: source_index = offset[5:2];
    endcase
endfunction

/////////////////  TIMING  ////////////////////////

reg [3:0] ph;           // clock inside the group
reg [7:0] group;        // hp / 4 of the dots on the screen
reg       pre;          // first character of the line
reg [7:0] base;         // hp / 4 of the dots in the pipeline
reg       base_off;

always @(posedge clk) begin
    if (reset) begin
        ph <= 4'd0;
        group <= 8'd252;
        pre <= 1'b1;
        base <= 8'd0;
        base_off <= 1'b1;
    end
    else begin
        ph <= clken ? 4'd0 : ph + 4'd1;
        if (clken) pre <= hwrap;
        if (clken && hwrap) group <= 8'd252;
        else if (ph == 4'd15) group <= group + 8'd1;
        if (ph == 4'd12) begin
            base <= group + 8'd2;
            base_off <= pre && !group[1];
        end
    end
end

// Position of the beam in the last write: an X ahead of it still opens the
// window when its group was already in the pipeline.
reg [9:0] beam_wr;

always @(posedge clk) if (attr_wr) beam_wr <= {group, ph[3:2]};

/////////////////  ACCESS BLANKING  ///////////////

reg [3:0] hide_idx;
reg [1:0] hide_cnt;
wire      hide = acc_en || (hide_cnt != 2'd0);
wire [3:0] hide_s = acc_en ? acc_idx : hide_idx;

always @(posedge clk) begin
    if (reset) begin
        hide_cnt <= 2'd0;
        hide_idx <= 4'd0;
    end
    else if (acc_en) begin
        hide_cnt <= 2'd2;
        hide_idx <= acc_idx;
    end
    else if (pixen && hide_cnt != 2'd0) hide_cnt <= hide_cnt - 2'd1;
end

/////////////////  STAGE 1: ATTRIBUTES  ///////////

wire [3:0] s0 = ph + 4'd4;

reg [3:0] s1;
reg [9:0] x1;
reg [8:0] y1;
reg [3:0] mag1;

always @(posedge clk) begin
    s1 <= s0;
    x1 <= spr_x[s0*10 +: 10];
    y1 <= spr_y[s0*9 +: 9];
    mag1 <= spr_mag[s0*4 +: 4];
end

/////////////////  STAGE 2: DISTANCES  ////////////

reg [3:0] s2;
reg [9:0] x2;
reg [9:0] xoff2;        // first dot of the group - X
reg [9:0] yoff2;
reg [3:0] mag2;
reg       pos2;         // X is in the group
reg       left2;        // negative X and first group of the line
reg       off2;
reg [9:0] ahead2;       // first dot of the group - beam in the last write

always @(posedge clk) begin
    s2 <= s1;
    x2 <= x1;
    mag2 <= mag1;
    xoff2 <= {base, 2'b00} - x1;
    yoff2 <= {line, row[2:0]} - {{2{y1[8]}}, y1[7:0]};
    pos2 <= !(&x1[9:8]) && (x1[9:2] == base);
    left2 <= (&x1[9:8]) && (base == 8'd0);
    off2 <= base_off;
    ahead2 <= {base, 2'b00} - beam_wr;
end

/////////////////  STAGE 3: WINDOW, RAM ADDRESS  //

// A window only opens at its first dot, and a new X closes it.
(* ramstyle = "M9K, no_rw_check" *) reg [10:0] state[16];
reg [10:0] state_q;

wire [6:0] width = (mag2[3:2] == 2'd1) ? 7'd16 : (mag2[3:2] == 2'd2) ? 7'd32 : 7'd64;
wire [6:0] height = (mag2[1:0] == 2'd1) ? 7'd16 : (mag2[1:0] == 2'd2) ? 7'd32 : 7'd64;
wire       running = state_q[10] && (state_q[9:0] == x2) && (xoff2 < {3'd0, width});
wire       late = (state_q[9:0] != x2) && !(&x2[9:8]) && (xoff2 <= ahead2) && (ahead2 < 10'd16);
wire       open = !off2 && (running || pos2 || late || (left2 && (xoff2 < {3'd0, width})));
wire       yhit = (mag2[3:2] != 2'd0) && (mag2[1:0] != 2'd0) && (yoff2 < {3'd0, height});

initial for (int i = 0; i < 16; i++) state[i] = 11'd0;

always @(posedge clk) begin
    state_q <= state[s1];
    state[s2] <= {open, x2};
end

wire [3:0] yrow = source_index(yoff2[5:0], mag2[1:0]);
wire [3:0] first = source_index(xoff2[5:0], mag2[3:2]);

reg [3:0] s3;
reg [3:0] show3;
reg [1:0] sel3[4];

always @(posedge clk) begin
    s3 <= s2;
    for (int d = 0; d < 4; d++) begin
        logic [9:0] o;
        logic [3:0] p;
        o = xoff2 + d[9:0];
        p = source_index(o[5:0], mag2[3:2]);
        show3[d] <= open && yhit && (o < {3'd0, width}) && !(hide && (hide_s == s2));
        sel3[d] <= p[1:0];
    end
end

wire [3:0] q3[4];
wire [3:0] host_q[4];
reg  [1:0] host_bank;

always @(posedge clk) host_bank <= host_addr[1:0];
assign host_rdata = host_q[host_bank];

genvar b;
generate
    for (b = 0; b < 4; b = b + 1) begin : bank
        sprites_tdm_ram ram(
            .clk(clk),
            .wr(host_wr && (host_addr[1:0] == b)),
            .addr_a(host_addr[11:2]),
            .d(host_wdata),
            .q_a(host_q[b]),
            .addr_b({s2, yrow, first[3:2] + {1'b0, (b < first[1:0])}}),
            .q_b(q3[b])
        );
    end
endgenerate

/////////////////  STAGE 4: PIXELS  ///////////////

reg [3:0] s4;
reg [3:0] pix4[4];

always @(posedge clk) begin
    s4 <= s3;
    for (int d = 0; d < 4; d++) pix4[d] <= show3[d] ? q3[sel3[d]] : 4'd0;
end

/////////////////  MERGE AND OUTPUT  //////////////

reg [3:0] acc[4];
reg [3:0] merged[4];
reg [3:0] shown[4];

always @(*)
    for (int d = 0; d < 4; d++)
        merged[d] = (s4 == 4'd0 || acc[d] == 4'd0) ? pix4[d] : acc[d];

always @(posedge clk)
    for (int d = 0; d < 4; d++) begin
        acc[d] <= merged[d];
        if (ph == 4'd15) shown[d] <= merged[d];
    end

wire [3:0] nib = shown[ph[3:2]];
wire [191:0] pal = {spr_pal, 12'd0};
wire [11:0] grb = pal[nib*12 +: 12];

assign spr_en = !pre && (nib != 4'd0);
assign spr_rgb = {grb[7:4], grb[11:8], grb[3:0]};

endmodule

module sprites_tdm_ram
(
    input            clk,
    input            wr,
    input      [9:0] addr_a,
    input      [3:0] d,
    output reg [3:0] q_a,
    input      [9:0] addr_b,
    output reg [3:0] q_b
);

(* ramstyle = "M9K, no_rw_check" *) reg [3:0] mem[1024];

initial for (int i = 0; i < 1024; i++) mem[i] = 4'd0;

always @(posedge clk) begin
    if (wr) mem[addr_a] <= d;
    q_a <= mem[addr_a];
end

always @(posedge clk) q_b <= mem[addr_b];

endmodule
