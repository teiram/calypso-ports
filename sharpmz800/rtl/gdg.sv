// The custom chip of the MZ-800: raster, video RAM of 32 KB in four planes, its write and read
// formats, scroll, palette and the wait states of the CPU. The dot clock is 17.75 MHz.

module gdg(
    input clk, // 35.5 MHz
    input ce, // dot clock, it includes the rising edges of the clock of the CPU
    input cen_p, // rising edge of the clock of the CPU
    input reset,

    input io_wr, // one clock
    input [15:0] addr,
    input [7:0] din,

    // video RAM
    input vram_sel,
    input mreq_n,
    input rfsh_n,
    input rd_n,
    input wr_stb, // one clock
    output reg [7:0] dout,
    output wait_n,
    output io_busy, // a write to the video RAM is not finished

    output reg [3:0] dmd,

    // status
    output reg hbln,
    output reg vbln,
    output reg sts_hs,
    output reg sts_vs,
    output reg tempo,
    output pit_clk, // dot clock / 16

    output reg hs,
    output reg vs,
    output reg hb,
    output reg vb,
    output reg [3:0] color, // I, G, R, B
    output reg [10:0] h, // from the left border
    output reg [8:0] v
);

    wire mode700 = dmd[3];
    wire wide = dmd[2] & ~mode700; // 640 dots
    wire more_colors = dmd[1];
    wire frame_b = dmd[0];

    /////////////////  RASTER  /////////////////

    // From the left border: 154 dots of border, 640 of picture and 134 of border
    localparam H_LAST = 11'd1135;
    localparam H_SYNC = 11'd950;
    localparam H_PICTURE = 11'd154;
    localparam H_BORDER = 11'd928;
    localparam V_LAST = 9'd311;
    localparam V_PICTURE = 9'd46;
    localparam V_BORDER = 9'd288;

    reg [10:0] pos; // from the sync
    reg [7:0] tempo_lines;

    initial begin
        h = 11'd0;
        v = 9'd0;
        pos = 11'd186;
        tempo_lines = 8'd0;
        tempo = 1'b0;
    end

    wire h_end = h == H_LAST;
    wire [10:0] pos_next = pos == H_LAST ? 11'd0 : pos + 11'd1;

    always @(posedge clk) begin
        if (ce) begin
            h <= h_end ? 11'd0 : h + 11'd1;
            pos <= pos_next;
            if (h_end) begin
                v <= v == V_LAST ? 9'd0 : v + 9'd1;
                tempo_lines <= tempo_lines == 8'd227 ? 8'd0 : tempo_lines + 8'd1;
                if (tempo_lines == 8'd227)
                    tempo <= ~tempo;
            end

            hbln <= h >= H_PICTURE - 11'd4 & h < 11'd790;
            sts_hs <= h < H_BORDER;
            sts_vs <= v < 9'd270;
            if (h == 11'd790)
                vbln <= v >= V_PICTURE - 9'd1 & v < V_PICTURE + 9'd199;
        end
    end

    assign pit_clk = h[3];

    /////////////////  REGISTERS  /////////////////

    reg [3:0] wf_planes;
    reg [2:0] wf_mode;
    reg [3:0] rf_planes;
    reg rf_search;
    reg frame;
    reg [9:0] sof;
    reg [6:0] sw;
    reg [6:0] ssa;
    reg [6:0] sea;
    reg [3:0] border;
    reg [1:0] group;
    reg [3:0] palette[4];
    reg [7:0] attr;

    // in the MZ-700 mode the palette has the colors of the character
    wire [3:0] ink = {|attr[6:4], attr[6:4]};
    wire [3:0] paper = {|attr[2:0], attr[2:0]};

    always @(posedge clk) begin
        if (reset) begin
            dmd <= 4'd0;
            wf_planes <= 4'd1;
            wf_mode <= 3'd0;
            rf_planes <= 4'd1;
            {rf_search, frame} <= 2'd0;
            sof <= 10'd0;
            sw <= 7'd125;
            ssa <= 7'd0;
            sea <= 7'd125;
            border <= 4'd0;
            group <= 2'd0;
            palette[0] <= 4'd0;
            palette[1] <= 4'd0;
            palette[2] <= 4'd0;
            palette[3] <= 4'd0;
        end else if (io_wr) begin
            case (addr[7:0])
                8'hcc: begin
                    wf_planes <= din[3:0];
                    frame <= din[4];
                    wf_mode <= {din[7:6], din[5] & ~din[7]};
                end
                8'hcd: begin
                    rf_planes <= din[3:0];
                    frame <= din[4];
                    rf_search <= din[7];
                end
                8'hce: begin
                    dmd <= din[3:0];
                    if (mode700 & ~din[3]) begin
                        palette[0] <= paper;
                        palette[1] <= ink;
                        palette[2] <= paper;
                        palette[3] <= ink;
                    end
                end
                8'hcf: begin
                    case (addr[10:8])
                        3'd1: sof[7:0] <= din;
                        3'd2: sof[9:8] <= din[1:0];
                        3'd3: sw <= din[6:0];
                        3'd4: ssa <= din[6:0];
                        3'd5: sea <= din[6:0];
                        3'd6: border <= din[3:0];
                        default: ;
                    endcase
                end
                8'hf0: begin
                    if (din[6])
                        group <= din[1:0];
                    else
                        palette[din[5:4]] <= din[3:0];
                end
                default: ;
            endcase
        end
    end

    /////////////////  SCROLL  /////////////////

    // the addresses from SSA to SEA move SOF and turn around with the width SW
    wire [12:0] offset = {sof, 3'd0};
    wire [12:0] width = {sw, 6'd0};
    reg scroll_on;
    reg [12:0] turn;

    always @(posedge clk) begin
        scroll_on <= |sof & ssa <= 7'h78 & sea >= 7'd5 & width > offset & sea > ssa;
        turn <= {sea, 6'd0} - offset;
    end

    function [12:0] scroll(input [12:0] a);
        scroll = scroll_on & a[12:6] >= ssa & a[12:6] < sea ?
                 a + offset - (a >= turn ? width : 13'd0) : a;
    endfunction

    /////////////////  VIDEO RAM  /////////////////

    wire cpu_scroll = more_colors | frame_b == frame;
    wire odd = wide & addr[0];
    wire [12:0] cpu_linear = wide ? addr[13:1] : addr[12:0];
    reg [12:0] cpu_addr;
    reg [12:0] video_addr;
    wire [7:0] cpu_q[4];
    wire [7:0] video_q[4];
    wire [3:0] we;
    wire [7:0] new_data[4];

    always @(posedge clk)
        cpu_addr <= ~mode700 & cpu_scroll ? scroll(cpu_linear) : cpu_linear;

    genvar i;
    generate
        for (i = 0; i < 4; i = i + 1) begin : planes
            gdg_plane plane(
                .clk(clk),
                .cpu_wr(wr_stb & vram_sel & we[i]),
                .cpu_addr(cpu_addr),
                .cpu_din(new_data[i]),
                .cpu_dout(cpu_q[i]),
                .addr(video_addr),
                .dout(video_q[i])
            );
        end
    endgenerate

    // With 640 dots the even bytes are in I and III, and the odd ones in II and IV. The bits of
    // the registers are always the ones of I and III.
    wire [3:0] used = mode700 ? 4'b0101 : ~wide ? 4'b1111 : odd ? 4'b1010 : 4'b0101;
    wire [3:0] wf_sel = wide ? {wf_planes[2], wf_planes[2], wf_planes[0], wf_planes[0]} : wf_planes;
    wire [3:0] rf_sel = wide ? {rf_planes[2], rf_planes[2], rf_planes[0], rf_planes[0]} : rf_planes;
    // of the frame that WF and RF select
    wire [3:0] in_frame = more_colors & ~mode700 ? 4'b1111 : frame ? 4'b1100 : 4'b0011;

    assign we = used & (wf_mode[2] ? in_frame : wf_sel);

    generate
        for (i = 0; i < 4; i = i + 1) begin : writes
            reg [7:0] value;
            assign new_data[i] = value;
            always @(*) begin
                case (wf_mode)
                    3'd0: value = din;
                    3'd1: value = cpu_q[i] ^ din;
                    3'd2: value = cpu_q[i] | din;
                    3'd3: value = cpu_q[i] & ~din;
                    3'd4, 3'd5: value = wf_sel[i] ? din : 8'd0;
                    default: value = wf_sel[i] ? cpu_q[i] | din : cpu_q[i] & ~din;
                endcase
            end
        end
    endgenerate

    integer k;
    always @(*) begin
        dout = 8'hff;
        for (k = 0; k < 4; k = k + 1) begin
            if (used[k]) begin
                if (rf_search) begin
                    if (in_frame[k])
                        dout = dout & (rf_sel[k] ? cpu_q[k] : ~cpu_q[k]);
                end else if (rf_sel[k]) begin
                    dout = dout & cpu_q[k];
                end
            end
        end
    end

    /////////////////  WAIT  /////////////////

    // The memory works in slots of 8 dots. All are for the CPU out of the picture; in it, one of
    // each two in the graphics modes and none in the MZ-700 mode. A read waits for its slot. A
    // write goes to a buffer and waits only if the buffer is not free. With 320 dots it takes two
    // slots.
    wire in_picture = mode700 ? pos_next > 11'd312 & pos_next < 11'd960
                              : pos_next > 11'd320 & pos_next < 11'd960;
    wire slot = pos_next[2:0] == 3'd0 & (~in_picture | (~mode700 & ~pos_next[3]));

    wire access = ~mreq_n & rfsh_n & vram_sel;
    reg old_access;
    reg rd_want;
    reg [1:0] rd_lead;
    reg [3:0] rd_end;
    reg wr_ask;
    reg [1:0] wr_want; // slots
    reg [3:0] wr_lead;
    reg [3:0] wr_end;
    reg stop;
    wire wr_busy = |wr_want | wr_end > 4'd1;

    assign wait_n = ~stop;
    assign io_busy = |wr_want | |wr_end;

    always @(posedge clk) begin
        if (reset) begin
            {old_access, rd_want, wr_ask, stop} <= 4'd0;
            wr_want <= 2'd0;
            rd_end <= 4'd0;
            wr_end <= 4'd0;
        end else if (ce) begin
            old_access <= access;

            if (|rd_lead)
                rd_lead <= rd_lead - 2'd1;
            if (|rd_end)
                rd_end <= rd_end - 4'd1;
            if (|wr_lead)
                wr_lead <= wr_lead - 4'd1;
            if (|wr_end)
                wr_end <= wr_end - 4'd1;

            if (slot & |wr_want & wr_lead <= 4'd1) begin
                wr_want <= wr_want - 2'd1;
                if (wr_want == 2'd1)
                    wr_end <= 4'd9;
            end
            if (slot & rd_want & rd_lead <= 2'd1 & ~|wr_want & ~|wr_end) begin
                rd_want <= 1'b0;
                rd_end <= 4'd9;
            end

            // 3 dots after the start of the cycle
            if (access & ~old_access) begin
                if (rd_n) begin
                    wr_ask <= 1'b1;
                end else begin
                    rd_want <= 1'b1;
                    rd_lead <= 2'd2;
                end
            end

            if (cen_p) begin
                stop <= access & (rd_want | rd_end > 4'd1 | (wr_ask & wr_busy));
                if (wr_ask & ~wr_busy) begin
                    wr_ask <= 1'b0;
                    wr_want <= mode700 | wide ? 2'd1 : 2'd2;
                    wr_lead <= 4'd8;
                end
            end
        end
    end

    /////////////////  PICTURE  /////////////////

    // Each cell of 16 dots is read during the one before
    wire [8:0] line = v - V_PICTURE;
    wire [10:0] fetch = h - (H_PICTURE - 11'd16);
    wire [5:0] cell_x = fetch[9:4];
    wire [3:0] step = fetch[3:0];
    reg [12:0] graphics;
    reg [9:0] text;
    reg [7:0] char;
    reg [7:0] next_attr;
    reg [7:0] next_data[4];
    reg [7:0] data[4];
    integer j;

    always @(posedge clk) begin
        graphics <= {line[7:0], 5'd0} + {2'd0, line[7:0], 3'd0} + {7'd0, cell_x};
        text <= {line[7:3], 5'd0} + {2'd0, line[7:3], 3'd0} + {4'd0, cell_x};
        video_addr <= ~mode700 ? scroll(graphics) :
                      step[3] ? {1'b0, next_attr[7], char, line[2:0]} : {1'b1, step[2], 1'b0, text};

        if (ce) begin
            if (step == 4'd3)
                char <= video_q[0];
            if (step == 4'd7)
                next_attr <= video_q[0];
            if (step == 4'd13)
                for (j = 0; j < 4; j = j + 1)
                    next_data[j] <= video_q[j];
            if (&step) begin
                attr <= next_attr;
                for (j = 0; j < 4; j = j + 1)
                    data[j] <= next_data[j];
            end
        end
    end

    wire [2:0] dot = wide ? step[2:0] : step[3:1];
    wire [3:0] bits = {data[3][dot], data[2][dot], data[1][dot], data[0][dot]};
    wire low = step[3] ? bits[1] : bits[0];
    wire high = step[3] ? bits[3] : bits[2];
    reg [3:0] picture;

    always @(*) begin
        if (mode700)
            picture = bits[0] ? ink : paper;
        else if (wide)
            picture = more_colors ? palette[{high, low}] : palette[{1'b0, frame_b ? high : low}];
        else if (more_colors)
            picture = bits[3:2] == group ? palette[bits[1:0]] : bits;
        else
            picture = palette[frame_b ? bits[3:2] : bits[1:0]];
    end

    wire in_canvas = h >= H_PICTURE & h < H_PICTURE + 11'd640 & v >= V_PICTURE & v < V_PICTURE + 9'd200;

    always @(posedge clk) begin
        if (ce) begin
            hb <= h >= H_BORDER;
            vb <= v >= V_BORDER;
            hs <= ~(h >= H_SYNC & h < H_SYNC + 11'd80);
            vs <= ~(v >= 9'd291 & v < 9'd294);
            color <= h >= H_BORDER | v >= V_BORDER ? 4'd0 : in_canvas ? picture : border;
        end
    end

endmodule

module gdg_plane(
    input clk,

    input cpu_wr,
    input [12:0] cpu_addr,
    input [7:0] cpu_din,
    output reg [7:0] cpu_dout,

    input [12:0] addr,
    output reg [7:0] dout
);

    reg [7:0] mem[8192];

    always @(posedge clk) begin
        if (cpu_wr)
            mem[cpu_addr] <= cpu_din;
        cpu_dout <= mem[cpu_addr];
    end

    always @(posedge clk)
        dout <= mem[addr];

endmodule
