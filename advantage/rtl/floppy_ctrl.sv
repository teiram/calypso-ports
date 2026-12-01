// Northstar Advantage floppy drive + data separator, as seen through ports 80h-83h
// and status 1. Sector data lives in track_buf; this module owns rotation, the
// hole train, the read/write sequences and their WAIT handshakes.
// Protocol details: doc/disk_protocol_findings.md.
//
// One 20 ms slot (300 rpm, 10 hard sectors), slot k starts at hole k:
//   pos 0..32 preamble, 33 FBh sync (2.21 ms), 34 address byte,
//   35..546 data, 547 check byte c = rol(c ^ b); 32 us per byte.

module floppy_ctrl #(
    parameter CLK_HZ = 48_000_000,
    parameter STEP_INWARD_IS_1 = 1
) (
    input clk,
    input reset,

    // OUT 81: drive control
    input dc_wr,
    input [7:0] dc_din,

    // OUT 82 / IN 82: read flag (IN 82 also ends a write)
    input rdflag_set,
    input rdflag_clr,

    // OUT 83 / OUT 80: write flag and write data
    input wrflag_set,
    input wr_taken,
    input [7:0] wr_val,
    output wr_ready,
    output reg wr_en,
    output reg [3:0] wr_sec,
    output reg [8:0] wr_off,
    output reg [7:0] wr_data,
    output reg wr_drv,
    output reg wr_commit,
    output reg [3:0] wr_commit_sec,
    output reg wr_commit_drv,

    input motors_on,
    input [1:0] mounted,
    input [1:0] two_sided,

    // status 1 bits
    output hole,
    output serial_data,
    output wp,
    output track0,

    // IN 81 / IN 80 handshake
    input sync_taken,
    output sync_ready,
    input data_taken,
    input [7:0] data_val,
    input buf_ok,
    output reg [3:0] rd_sec,
    output data_ready,
    output data_from_buf,
    output [7:0] data_const,

    // track_buf addressing, one buffer per drive
    output drv,                         // selected drive: 0 = drive 1, 1 = drive 2
    output [6:0] ltrk0,
    output [6:0] ltrk1,
    output reg [9:0] rd_ptr,
    output sel_mounted
);

    localparam SLOT_CLKS = CLK_HZ/50;           // 20 ms
    localparam HOLE_CLKS = CLK_HZ/500;          // 2 ms hole
    localparam IDX_START = CLK_HZ/100;          // index hole 10 ms into slot 9
    localparam STREAM_START = CLK_HZ/870;       // 1.149 ms: FBh at 2.21 ms
    localparam SYNC_POS = 10'd33;
    localparam BYTE_CLKS = CLK_HZ/31250;        // 32 us
    localparam CELL_CLKS = CLK_HZ/250000;       // 4 us bit cell
    localparam PULSE_CLKS = CLK_HZ/1000000;     // 1 us data pulse

    ///////////////////   DRIVE CONTROL   ///////////////////

    reg [1:0] drv_sel;
    reg side;
    reg step_q;
    reg [5:0] trk0_r;
    reg [5:0] trk1_r;
    reg motors_d;

    assign sel_mounted = (drv_sel[0] & mounted[0]) | (drv_sel[1] & mounted[1]);

    assign drv = drv_sel[1];

    wire [5:0] cur_trk = drv ? trk1_r : trk0_r;
    // side 1 of a single sided image folds to side 0
    wire side_eff = side & two_sided[drv];
    wire step_inward = STEP_INWARD_IS_1 ? dc_din[5] : ~dc_din[5];
    // the CP/M BIOS steps without repeating the select bits
    wire [1:0] step_sel = (dc_din[1:0] != 2'b00) ? dc_din[1:0] : drv_sel;

    always @(posedge clk) begin
        if (reset) begin
            drv_sel <= 2'b00;
            side <= 1'b0;
            step_q <= 1'b0;
            trk0_r <= 6'd0;
            trk1_r <= 6'd0;
        end else if (dc_wr) begin
            // selection is sticky, also across motor-off (warm boot T4 errors, §14)
            if (dc_din[1:0] != 2'b00) drv_sel <= dc_din[1:0];
            side <= dc_din[6];
            step_q <= dc_din[4];
            if (dc_din[4] & ~step_q) begin
                if (step_sel[0]) begin
                    if (step_inward) begin
                        if (trk0_r != 6'd34) trk0_r <= trk0_r + 6'd1;
                    end else begin
                        if (trk0_r != 6'd0) trk0_r <= trk0_r - 6'd1;
                    end
                end else if (step_sel[1]) begin
                    if (step_inward) begin
                        if (trk1_r != 6'd34) trk1_r <= trk1_r + 6'd1;
                    end else begin
                        if (trk1_r != 6'd0) trk1_r <= trk1_r - 6'd1;
                    end
                end
            end
        end
        if (motors_d & ~motors_on) step_q <= 1'b0;
        motors_d <= motors_on;
    end

    // logical track (= image order): side 1 runs backwards, cylinder c is
    // logical track 69 - c, as the loader's converter at ED72h computes (§27)
    assign ltrk0 = (side & two_sided[0]) ? (7'd69 - {1'b0, trk0_r}) : {1'b0, trk0_r};
    assign ltrk1 = (side & two_sided[1]) ? (7'd69 - {1'b0, trk1_r}) : {1'b0, trk1_r};
    assign track0 = (cur_trk == 6'd0);
    assign wp = 1'b0;

    ///////////////////   ROTATION   ///////////////////

    reg [19:0] slot_cnt;
    reg [3:0] sec_idx;
    reg streaming;
    reg sync_seen;
    reg [11:0] byte_cnt;
    reg [9:0] pos;
    reg rd_flag;
    reg [7:0] crc;

    // an armed OUT 82..IN 82 sequence survives the slot boundary
    wire read_in_flight = rd_flag & (rd_ptr >= 10'd34) & (rd_ptr <= 10'd547);

    always @(posedge clk) begin
        if (reset || !motors_on) begin
            slot_cnt <= 20'd0;
            sec_idx <= 4'd0;
            streaming <= 1'b0;
            sync_seen <= 1'b0;
            byte_cnt <= 12'd0;
            pos <= 10'd0;
            rd_flag <= 1'b0;
        end else begin
            if (rdflag_set) begin
                rd_flag <= 1'b1;
                sync_seen <= 1'b0;
            end
            if (rdflag_clr) begin
                rd_flag <= 1'b0;
                sync_seen <= 1'b0;
            end

            if (slot_cnt == SLOT_CLKS-1) begin
                slot_cnt <= 20'd0;
                sec_idx <= (sec_idx == 4'd9) ? 4'd0 : sec_idx + 4'd1;
                streaming <= 1'b0;
                sync_seen <= 1'b0;
                if (!read_in_flight) rd_flag <= 1'b0;
            end else begin
                slot_cnt <= slot_cnt + 20'd1;
            end

            if (slot_cnt == STREAM_START) begin
                streaming <= 1'b1;
                sync_seen <= 1'b0;
                byte_cnt <= 12'd0;
                pos <= 10'd0;
            end else if (streaming) begin
                if (byte_cnt == BYTE_CLKS-1) begin
                    byte_cnt <= 12'd0;
                    if (pos != 10'h3FF) pos <= pos + 10'd1;
                end else begin
                    byte_cnt <= byte_cnt + 12'd1;
                end
                // FBh is only latched while armed and when the field can be
                // delivered without stalling on a track fill (§21)
                if (rd_flag && buf_ok && pos == SYNC_POS) sync_seen <= 1'b1;
            end
        end
    end

    // sector whose sync was accepted: address byte and data come from it
    always @(posedge clk) begin
        if (reset || !motors_on) rd_sec <= 4'd0;
        else if (sync_taken) rd_sec <= sec_idx;
    end

    // hole train for the 8035: 10 sector holes plus the index hole in slot 9
    assign hole = motors_on & sel_mounted &
                  ((slot_cnt < HOLE_CLKS) |
                   ((sec_idx == 4'd9) & (slot_cnt >= IDX_START) & (slot_cnt < IDX_START + HOLE_CLKS)));

    // READ DATA pulses at every phase of the slot while armed (status 1 bit 7)
    reg [7:0] cell_cnt;

    always @(posedge clk) begin
        if (reset || !motors_on) cell_cnt <= 8'd0;
        else cell_cnt <= (cell_cnt == CELL_CLKS-1) ? 8'd0 : cell_cnt + 8'd1;
    end

    assign serial_data = rd_flag & sel_mounted & (cell_cnt < PULSE_CLKS);

    ///////////////////   READ   ///////////////////

    // IN 81 waits for the latched FBh, IN 80 for each byte at 32 us/byte
    assign sync_ready = rd_flag & sel_mounted & sync_seen;
    assign data_ready = rd_flag & sel_mounted & streaming & buf_ok & sync_seen & (pos >= rd_ptr);

    // address byte, as the loader's converter at ED3Ch computes it (§1)
    wire [7:0] addr_byte = {cur_trk[1:0], 6'b0} + {3'b0, side_eff, 4'b0} + {4'b0, rd_sec};

    assign data_from_buf = (rd_ptr >= 10'd35) && (rd_ptr <= 10'd546);
    assign data_const = (rd_ptr == 10'd34) ? addr_byte :
                        (rd_ptr == 10'd547) ? crc :
                        8'h00;

    always @(posedge clk) begin
        if (reset || !motors_on || rdflag_set) begin
            rd_ptr <= 10'd34;
            crc <= 8'h00;
        end else begin
            if (sync_taken) begin
                rd_ptr <= 10'd34;
                crc <= 8'h00;
            end else if (data_taken) begin
                if (rd_ptr < 10'd1023) rd_ptr <= rd_ptr + 10'd1;
                if (rd_ptr >= 10'd35 && rd_ptr <= 10'd546) crc <= {data_val[6:0] ^ crc[6:0], data_val[7] ^ crc[7]};
            end
            if (slot_cnt == STREAM_START && !read_in_flight) begin
                rd_ptr <= 10'd34;
                crc <= 8'h00;
            end
        end
    end

    ///////////////////   WRITE   ///////////////////

    // OUT 83, then OUT 80 x (34 x 00, FBh, address, 512 data, check byte), IN 82 (§24).
    // OUT 80 waits 32 us per byte and while the track buffer is not ready. The
    // sector is the one under the head at OUT 83; only the data bytes are stored.
    localparam W_PRE = 2'd0;
    localparam W_ADDR = 2'd1;
    localparam W_DATA = 2'd2;
    localparam W_DONE = 2'd3;

    reg wr_flag;
    reg [1:0] wr_st;
    reg [11:0] wr_tmr;
    reg [9:0] wr_cnt;
    reg wr_any;

    assign wr_ready = wr_flag & sel_mounted & buf_ok & (wr_tmr == 12'd0);

    always @(posedge clk) begin
        wr_en <= 1'b0;
        wr_commit <= 1'b0;
        if (reset) begin
            wr_flag <= 1'b0;
            wr_st <= W_PRE;
            wr_tmr <= 12'd0;
            wr_cnt <= 10'd0;
            wr_any <= 1'b0;
            wr_sec <= 4'd0;
            wr_drv <= 1'b0;
            wr_off <= 9'd0;
            wr_data <= 8'h00;
            wr_commit_sec <= 4'd0;
            wr_commit_drv <= 1'b0;
        end else begin
            if (wr_tmr != 12'd0) wr_tmr <= wr_tmr - 12'd1;

            // a write cut short still changed the sector
            if ((rdflag_clr | wrflag_set | ~motors_on) & wr_any) begin
                wr_commit <= 1'b1;
                wr_commit_sec <= wr_sec;
                wr_commit_drv <= wr_drv;
                wr_any <= 1'b0;
            end
            if (rdflag_clr | ~motors_on) wr_flag <= 1'b0;

            if (wrflag_set & motors_on) begin
                wr_flag <= 1'b1;
                wr_sec <= sec_idx;
                wr_drv <= drv;
                wr_st <= W_PRE;
                wr_tmr <= 12'd0;
                wr_cnt <= 10'd0;
            end else if (wr_taken & wr_flag) begin
                wr_tmr <= BYTE_CLKS - 1;
                case (wr_st)
                    W_PRE: if (wr_val == 8'hFB) wr_st <= W_ADDR;
                    W_ADDR: wr_st <= W_DATA;
                    W_DATA: begin
                        wr_en <= 1'b1;
                        wr_off <= wr_cnt[8:0];
                        wr_data <= wr_val;
                        wr_any <= 1'b1;
                        wr_cnt <= wr_cnt + 10'd1;
                        if (wr_cnt == 10'd511) wr_st <= W_DONE;
                    end
                    W_DONE: begin
                        // check byte (first byte after the data), later bytes ignored
                        if (wr_any) begin
                            wr_commit <= 1'b1;
                            wr_commit_sec <= wr_sec;
                            wr_commit_drv <= wr_drv;
                            wr_any <= 1'b0;
                        end
                    end
                endcase
            end
        end
    end

endmodule
