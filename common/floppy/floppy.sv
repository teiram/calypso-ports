//
// floppy.sv
//
// Floppy interface of the Sharp MZ family, with one MB8876A (WD1793) for two drives:
//   MZ-1E05 (MZ-700, MZ-800) and the ones of the MZ-80A, MZ-80B and MZ-2000
//
//   0-3  controller: status and command, track, sector, data. The bus is inverted
//   4    bit 7 motor, bits 1-0 drive, with bit 2 set
//   5    bit 0 side
//   6    density, not used
//   7    bit 0: interrupt for each byte
//
// The images are DSK, extended DSK and D88 (or D77), that can have a different format in each
// track. The controller finds each sector when it passes under the head, in the order of the image, so the
// interleave has its real effect. It keeps in memory the size of the tracks of each disk, the
// table of the sectors of the track in use and one block of 512 bytes of the image: two M9K.
// D88 has the data of each sector after its header: the table is made with all of them when the
// head gets to the track. It does not format disks.
//
// Other computers with the same controller, by parameters:
//   INVERTED      the data bus of the controller is inverted
//   ONE_DRIVE_BIT 4: bit 0 drive. The motor is always on and there is one side
//   CYLINDERS     D88 images with one entry for each cylinder. The ones of 40 tracks and two
//                 sides (2D) are read in a drive of 80: the odd cylinders have nothing
//   CRC_ERRORS    the sectors with a bad CRC in the image give the error
//   READ_TRACK    the command that reads a whole track, for copy protections. The track is made
//                 from the sectors of the image, with the usual gaps
//

module floppy #(
    parameter CLK_HZ = 35_468_950,
    parameter INVERTED = 1,
    parameter ONE_DRIVE_BIT = 0,
    parameter CYLINDERS = 0,
    parameter CRC_ERRORS = 0,
    parameter READ_TRACK = 0
) (
    input clk,
    input reset,
    input fast, // the disk turns and moves 8 times faster

    input sel,
    input [2:0] addr,
    input rd,
    input wr,
    input [7:0] din,
    output [7:0] dout,
    output int_n,
    output reg drq,
    output reg intrq,
    output reg motor,

    input [1:0] img_mounted,
    input [63:0] img_size,

    output reg [31:0] sd_lba,
    output reg [1:0] sd_rd,
    output reg [1:0] sd_wr,
    input sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_buff_dout,
    output [7:0] sd_buff_din,
    input sd_buff_wr
);

    /////////////////  BUS  /////////////////

    reg [1:0] drive;
    reg side;
    reg int_on;
    reg old_rd;
    reg old_wr;
    reg [1:0] old_addr;
    wire chip = sel & ~addr[2];
    wire wr_stb = sel & wr & ~old_wr;
    wire rd_end = old_rd & ~(chip & rd); // the controller goes on when the read ends
    wire cmd_wr = wr_stb & ~addr[2] & addr[1:0] == 2'd0;
    wire data_wr = wr_stb & ~addr[2] & addr[1:0] == 2'd3;
    wire data_rd = rd_end & old_addr == 2'd3;
    wire status_rd = rd_end & old_addr == 2'd0;
    wire [7:0] cmd = INVERTED ? ~din : din;

    always @(posedge clk) begin
        old_rd <= chip & rd;
        old_wr <= sel & wr;
        if (chip & rd)
            old_addr <= addr[1:0];
        if (reset) begin
            {motor, drive, side, int_on} <= 5'd0;
            if (ONE_DRIVE_BIT)
                motor <= 1'b1;
        end else if (ONE_DRIVE_BIT) begin
            if (wr_stb & addr == 3'd4)
                drive <= {1'b0, din[0]};
        end else if (wr_stb & addr[2]) begin
            case (addr[1:0])
                2'd0: begin
                    motor <= din[7];
                    if (din[2])
                        drive <= din[1:0];
                end
                2'd1: side <= din[0];
                2'd3: int_on <= din[0];
                default: ;
            endcase
        end
    end

    /////////////////  DISKS  /////////////////

    reg [1:0] old_mounted;
    reg [1:0] mounted; // with its table of tracks
    reg [1:0] new_disk;
    reg [1:0] extended;
    reg [1:0] d88;
    reg [1:0] half; // D88 of 40 tracks in a drive of 80
    reg [1:0] read_only;
    reg [1:0] two_sides;
    reg [7:0] track_size[2]; // of the images that are not extended
    wire unit = drive[0];
    wire ready = motor & ~drive[1] & mounted[unit];

    /////////////////  MEMORY  /////////////////

    // 0: header of the image of drive 1, 256: of drive 2, 512: table of the track
    reg [7:0] tables[1024];
    reg [7:0] table_q;
    reg [9:0] table_addr;
    reg [9:0] table_waddr;
    reg [7:0] table_din;
    reg table_wr;

    always @(posedge clk) begin
        if (table_wr)
            tables[table_waddr] <= table_din;
        table_q <= tables[table_addr];
    end

    reg [7:0] block[512];
    reg [7:0] block_q;
    reg [7:0] block_sd_q;
    reg [8:0] block_addr;
    reg [7:0] block_din;
    reg block_wr;
    reg to_block;

    always @(posedge clk) begin
        if (block_wr)
            block[block_addr] <= block_din;
        block_q <= block[block_addr];
    end

    always @(posedge clk) begin
        if (sd_buff_wr & sd_ack & to_block)
            block[sd_buff_addr] <= sd_buff_dout;
        block_sd_q <= block[sd_buff_addr];
    end

    assign sd_buff_din = block_sd_q;

    /////////////////  ROTATION  /////////////////

    // 200 ms and 6250 bytes in each turn, with the sectors at the same distance
    localparam BYTE_CLKS = CLK_HZ/31250;
    localparam MS_CLKS = CLK_HZ/1000;
    localparam TURN = 13'd6250;

    reg [15:0] byte_cnt;
    reg byte_tick;
    reg [15:0] ms_cnt;
    reg ms_tick;
    reg [12:0] turn;
    reg [12:0] part;
    reg [4:0] slot; // sector under the head
    reg slot_start;
    reg index;
    reg [4:0] sectors; // in the track
    wire [13:0] part_next = {1'b0, part} + {9'd0, sectors};

    initial begin
        byte_cnt = 16'd0;
        ms_cnt = 16'd0;
        turn = 13'd0;
        part = 13'd0;
        slot = 5'd0;
    end

    always @(posedge clk) begin
        byte_tick <= byte_cnt == 16'd0;
        byte_cnt <= byte_cnt != 16'd0 ? byte_cnt - 16'd1 : fast ? BYTE_CLKS/8 - 1 : BYTE_CLKS - 1;
        ms_tick <= ms_cnt == 16'd0;
        ms_cnt <= ms_cnt != 16'd0 ? ms_cnt - 16'd1 : fast ? MS_CLKS/8 - 1 : MS_CLKS - 1;

        slot_start <= 1'b0;
        index <= 1'b0;
        if (byte_tick) begin
            if (turn == TURN - 13'd1) begin
                turn <= 13'd0;
                part <= 13'd0;
                slot <= 5'd0;
                slot_start <= 1'b1;
                index <= 1'b1;
            end else begin
                turn <= turn + 13'd1;
                if (part_next >= TURN) begin
                    part <= part_next - TURN;
                    slot <= slot + 5'd1;
                    slot_start <= 1'b1;
                end else begin
                    part <= part_next[12:0];
                end
            end
        end
    end

    wire index_hole = ready & turn < 13'd125; // 4 ms

    /////////////////  CONTROLLER  /////////////////

    localparam IDLE = 5'd0;
    localparam MOUNT = 5'd1;
    localparam MOUNT_CHECK = 5'd2;
    localparam STEP = 5'd3;
    localparam TRACK = 5'd4; // read the table of the track, if it is not the one in memory
    localparam TRACK_SUM = 5'd5;
    localparam TRACK_READ = 5'd6;
    localparam TRACK_COUNT = 5'd7;
    localparam WAIT_SECTOR = 5'd8;
    localparam SCAN = 5'd9; // the table up to the sector under the head
    localparam CHECK = 5'd10;
    localparam BLOCK = 5'd11; // read the block of the image, if it is not the one in memory
    localparam FLUSH = 5'd12;
    localparam FETCH = 5'd13;
    localparam SEND = 5'd14;
    localparam TAKE = 5'd15;
    localparam NEXT = 5'd16;
    localparam FINISH = 5'd17;
    localparam SD = 5'd18;
    localparam SD_END = 5'd19;
    localparam D88_BYTE = 5'd20;
    localparam WHOLE = 5'd21;

    reg [4:0] state;
    reg [4:0] after; // the state after the block or the SD card
    reg [4:0] resume;
    reg [7:0] track;
    reg [7:0] sector;
    reg [7:0] data;
    reg [7:0] command;
    reg busy;
    reg type_1; // the status is the one of the commands of the type I
    reg not_found; // or seek error
    reg deleted;
    reg protect;
    reg step_in;
    reg moved;
    reg start; // there is a new command
    reg to_track; // the data of the SD card is the table of the track
    reg lost;
    reg [2:0] late;
    reg [6:0] cylinder[2];
    reg [7:0] ms;
    reg [2:0] turns;

    // the track in memory
    reg track_ok;
    reg track_unit;
    reg track_side;
    reg [6:0] track_cyl;
    reg [23:0] track_base;
    reg [7:0] entry;

    // the block in memory
    reg block_ok;
    reg block_unit;
    reg block_dirty;
    reg [14:0] block_lba;

    reg [5:0] item;
    reg d88_list; // the position of the track, or the header of a sector
    reg [3:0] d88_byte;
    reg [4:0] d88_count;
    reg [3:0] step;
    reg [7:0] id_c;
    reg [7:0] id_h;
    reg [7:0] id_r;
    reg [1:0] id_n;
    reg id_deleted;
    reg id_crc;
    reg crc_error;
    reg [7:0] len_low;
    reg [15:0] sum; // bytes before the sector
    reg [23:0] at; // in the image
    reg [10:0] left;
    reg taken;
    wire [6:0] cyl = cylinder[unit];
    wire [7:0] track_entry = CYLINDERS != 0 & d88[unit] & ~half[unit] ? {1'b0, cyl} :
                             CYLINDERS != 0 & half[unit] ? (cyl[0] ? 8'hff : {1'b0, cyl[6:1], 1'b0}) :
                             two_sides[unit] | d88[unit] ? {cyl, side} : {1'b0, cyl};
    wire read = command[7:5] == 3'b100;
    wire write = command[7:5] == 3'b101;
    wire read_id = command[7:4] == 4'hc;
    wire whole = READ_TRACK != 0 & command[7:4] == 4'he;
    wire [15:0] n_size = 16'd128 << id_n;
    wire [15:0] item_size = d88[unit] ? {table_q, len_low} + 16'd16 : extended[unit] ? {table_q, len_low} : n_size;

    // reading a whole track: what there is before the sectors, in each sector and at the end
    localparam GAP_1 = 5'd0;
    localparam INDEX_SYNC = 5'd1;
    localparam INDEX_MARK = 5'd2;
    localparam INDEX_ID = 5'd3;
    localparam GAP_2 = 5'd4;
    localparam ID_SYNC = 5'd5;
    localparam ID_MARK = 5'd6;
    localparam ID_ID = 5'd7;
    localparam ID = 5'd8;
    localparam ID_CRC = 5'd9;
    localparam GAP_3 = 5'd10;
    localparam DATA_SYNC = 5'd11;
    localparam DATA_MARK = 5'd12;
    localparam DATA_ID = 5'd13;
    localparam DATA = 5'd14;
    localparam DATA_CRC = 5'd15;
    localparam GAP_4 = 5'd16;
    localparam GAP_5 = 5'd17;
    localparam END = 5'd18;

    reg [4:0] field;
    reg [10:0] field_left;
    reg [4:0] whole_item;
    reg [15:0] crc;
    reg [7:0] whole_byte;
    reg [10:0] field_size; // of the next one
    wire [15:0] field_crc = field == DATA_CRC & id_crc ? ~crc : crc;

    always @(*) begin
        case (field)
            INDEX_SYNC, ID_SYNC, DATA_SYNC: whole_byte = 8'h00;
            INDEX_MARK: whole_byte = 8'hc2;
            INDEX_ID: whole_byte = 8'hfc;
            ID_MARK, DATA_MARK: whole_byte = 8'ha1;
            ID_ID: whole_byte = 8'hfe;
            ID: whole_byte = field_left[2:0] == 3'd4 ? id_c : field_left[2:0] == 3'd3 ? id_h :
                             field_left[2:0] == 3'd2 ? id_r : {6'd0, id_n};
            ID_CRC, DATA_CRC: whole_byte = field_left[1] ? field_crc[15:8] : field_crc[7:0];
            DATA_ID: whole_byte = id_deleted ? 8'hf8 : 8'hfb;
            DATA: whole_byte = block_q;
            default: whole_byte = 8'h4e;
        endcase
        case (field)
            GAP_1, GAP_3: field_size = 11'd12;
            INDEX_SYNC, ID_SYNC, DATA_SYNC: field_size = 11'd3;
            INDEX_MARK, ID_MARK, DATA_MARK: field_size = 11'd1;
            INDEX_ID: field_size = 11'd50;
            ID_ID: field_size = 11'd4;
            ID, DATA: field_size = 11'd2;
            ID_CRC: field_size = 11'd22;
            DATA_ID: field_size = n_size[10:0];
            DATA_CRC: field_size = 11'd54;
            default: field_size = 11'd100;
        endcase
    end

    function [15:0] next_crc(input [15:0] old, input [7:0] value);
        integer i;
        begin
            next_crc = old ^ {value, 8'd0};
            for (i = 0; i < 8; i = i + 1)
                next_crc = next_crc[15] ? {next_crc[14:0], 1'b0} ^ 16'h1021 : {next_crc[14:0], 1'b0};
        end
    endfunction

    wire go_in = command[7:4] == 4'd0 ? 1'b0 : command[7:4] == 4'd1 ? data > track :
                 command[7:5] == 3'b010 ? 1'b1 : command[7:5] == 3'b011 ? 1'b0 : step_in;

    // the stepping motor: 6, 12, 20 or 30 ms
    wire [7:0] step_ms = command[1:0] == 2'd0 ? 8'd6 : command[1:0] == 2'd1 ? 8'd12 :
                         command[1:0] == 2'd2 ? 8'd20 : 8'd30;

    wire [7:0] status = type_1 ? {~ready, protect, 1'b1, not_found, 1'b0, cyl == 7'd0, index_hole, busy} :
                                 {~ready, protect, deleted, not_found, crc_error, lost, drq, busy};

    wire [7:0] q = addr[1:0] == 2'd0 ? status :
                   addr[1:0] == 2'd1 ? track :
                   addr[1:0] == 2'd2 ? sector : data;

    assign dout = addr[2] ? 8'hff : INVERTED ? ~q : q;
    assign int_n = ~(int_on & drq);

    initial begin
        state = IDLE;
        {mounted, new_disk, track_ok, block_ok, block_dirty} = 7'd0;
        {sd_rd, sd_wr, table_wr, block_wr} = 6'd0;
        cylinder[0] = 7'd0;
        cylinder[1] = 7'd0;
        sectors = 5'd0;
    end

    always @(posedge clk) begin
        table_wr <= 1'b0;
        block_wr <= 1'b0;
        old_mounted <= img_mounted;

        if (img_mounted[0] & ~old_mounted[0])
            {new_disk[0], mounted[0]} <= {|img_size, 1'b0};
        if (img_mounted[1] & ~old_mounted[1])
            {new_disk[1], mounted[1]} <= {|img_size, 1'b0};
        if (|(img_mounted & ~old_mounted)) begin
            track_ok <= 1'b0;
            if (img_mounted[block_unit])
                {block_ok, block_dirty} <= 2'b00;
        end

        if (data_rd)
            drq <= 1'b0;
        if (status_rd)
            intrq <= 1'b0;

        case (state)
            IDLE:
                if (|new_disk) begin
                    to_block <= 1'b0;
                    entry <= new_disk[0] ? 8'd0 : 8'd1;
                    sd_lba <= 32'd0;
                    sd_rd <= new_disk[0] ? 2'b01 : 2'b10;
                    to_track <= 1'b0;
                    after <= MOUNT;
                    state <= SD;
                end else if (start) begin
                    start <= 1'b0;
                    ms <= 8'd0;
                    moved <= 1'b0;
                    if (~command[7]) begin
                        state <= STEP;
                    end else if (command[7:5] == 3'b111 & ~whole) begin
                        // read or format a track
                        protect <= command[4];
                        state <= FINISH;
                    end else if (write & read_only[unit]) begin
                        protect <= 1'b1;
                        state <= FINISH;
                    end else begin
                        state <= TRACK;
                    end
                end

            MOUNT: begin
                new_disk[entry[0]] <= 1'b0;
                step <= 4'd0;
                table_addr <= {1'b0, entry[0], 8'h00};
                state <= MOUNT_CHECK;
            end

            MOUNT_CHECK: begin
                step <= step + 4'd1;
                case (step)
                    4'd0: table_addr[7:0] <= 8'h31;
                    4'd1: begin
                        // "EXTENDED" or "MV - CPC"
                        extended[entry[0]] <= table_q == "E";
                        mounted[entry[0]] <= table_q == "E" | table_q == "M";
                        table_addr[7:0] <= 8'h33;
                    end
                    4'd2: begin
                        two_sides[entry[0]] <= table_q == 8'd2;
                        table_addr[7:0] <= 8'h1f;
                    end
                    4'd3: begin
                        track_size[entry[0]] <= table_q;
                        table_addr[7:0] <= 8'h1a;
                    end
                    4'd4: begin
                        // the high byte of the size in a D88, text in a DSK. The name of a D88 can be anything
                        d88[entry[0]] <= table_q == 8'd0;
                        if (table_q == 8'd0)
                            mounted[entry[0]] <= 1'b1;
                    end
                    4'd5: begin
                        read_only[entry[0]] <= d88[entry[0]] & table_q != 8'd0;
                        table_addr[7:0] <= 8'h1b;
                    end
                    4'd7: begin
                        // the media: 0 for 2D
                        half[entry[0]] <= d88[entry[0]] & table_q == 8'd0;
                        state <= IDLE;
                    end
                    default: ;
                endcase
            end

            /////////////////  TYPE I  /////////////////

            STEP:
                if (ms_tick) begin
                    ms <= step_ms - 8'd1;
                    if (ms != 8'd0) begin
                        ms <= ms - 8'd1;
                    end else if (command[7:4] == 4'd0 ? cyl == 7'd0 : command[7:5] == 3'd0 ? track == data : moved) begin
                        if (command[7:4] == 4'd0)
                            track <= 8'd0;
                        state <= command[2] ? TRACK : FINISH;
                    end else begin
                        moved <= 1'b1;
                        if (command[7:5] == 3'd0 | command[4])
                            track <= go_in ? track + 8'd1 : track - 8'd1;
                        if (go_in & cyl != 7'd84)
                            cylinder[unit] <= cyl + 7'd1;
                        else if (~go_in & cyl != 7'd0)
                            cylinder[unit] <= cyl - 7'd1;
                        step_in <= go_in;
                    end
                end

            /////////////////  TABLE OF THE TRACK  /////////////////

            TRACK:
                if (~ready) begin
                    state <= FINISH;
                end else if (track_ok & track_unit == unit & track_side == side & track_cyl == cyl) begin
                    turns <= 3'd0;
                    state <= WAIT_SECTOR;
                end else begin
                    track_ok <= 1'b0;
                    sectors <= 5'd0;
                    track_unit <= unit;
                    track_side <= side;
                    track_cyl <= cyl;
                    track_base <= 24'h000100;
                    entry <= 8'd0;
                    item <= 6'd0;
                    step <= 4'd0;
                    table_addr <= {1'b0, unit, 8'h34};
                    d88_list <= 1'b1;
                    d88_byte <= 4'd0;
                    at <= 24'h20 + {14'd0, track_entry, 2'b00};
                    if (~d88[unit]) begin
                        state <= TRACK_SUM;
                    end else if (track_entry >= 8'd164) begin
                        track_ok <= 1'b1;
                        turns <= 3'd0;
                        state <= WAIT_SECTOR;
                    end else begin
                        after <= FETCH;
                        state <= BLOCK;
                    end
                end

            TRACK_SUM: begin
                step <= {3'd0, ~step[0]};
                if (step[0]) begin
                    if (entry == track_entry) begin
                        if (extended[unit] ? table_q == 8'd0 : track_entry >= 8'd168) begin
                            // it is not in the image
                            track_ok <= 1'b1;
                            turns <= 3'd0;
                            state <= WAIT_SECTOR;
                        end else begin
                            to_block <= 1'b0;
                            sd_lba <= {17'd0, track_base[23:9]};
                            sd_rd <= unit ? 2'b10 : 2'b01;
                            to_track <= 1'b1;
                            after <= TRACK_READ;
                            state <= SD;
                        end
                    end else begin
                        track_base[23:8] <= track_base[23:8] + {8'd0, extended[unit] ? table_q : track_size[unit]};
                        entry <= entry + 8'd1;
                        table_addr[7:0] <= table_addr[7:0] + 8'd1;
                    end
                end
            end

            TRACK_READ: begin
                step <= 4'd0;
                table_addr <= 10'h200;
                state <= TRACK_COUNT;
            end

            TRACK_COUNT: begin
                step <= step + 4'd1;
                case (step)
                    4'd0: table_addr <= 10'h215;
                    4'd1: begin
                        track_ok <= table_q == "T"; // "Track-Info"
                    end
                    4'd2: sectors <= ~track_ok ? 5'd0 : table_q > 8'd29 ? 5'd29 : table_q[4:0];
                    4'd3: begin
                        track_ok <= 1'b1;
                        turns <= 3'd0;
                        state <= WAIT_SECTOR;
                    end
                    default: ;
                endcase
            end

            D88_BYTE: begin
                d88_byte <= d88_byte + 4'd1;
                at <= at + 24'd1;
                after <= FETCH;
                state <= BLOCK;
                if (d88_list) begin
                    track_base <= {block_q, track_base[23:8]};
                    if (d88_byte == 4'd2) begin
                        d88_list <= 1'b0;
                        d88_byte <= 4'd0;
                        at <= {block_q, track_base[23:8]};
                        if ({block_q, track_base[23:8]} == 24'd0) begin
                            // it is not in the image
                            track_ok <= 1'b1;
                            turns <= 3'd0;
                            state <= WAIT_SECTOR;
                        end
                    end
                end else begin
                    // the same places as in the table of a DSK
                    table_waddr <= {2'b10, 8'h18 + {item[4:0], 3'd0} + {5'd0, d88_byte[2:0]}};
                    table_din <= block_q;
                    case (d88_byte)
                        4'd0, 4'd1, 4'd2, 4'd3: table_wr <= 1'b1;
                        4'd4:
                            if (item == 6'd0)
                                d88_count <= block_q > 8'd29 ? 5'd29 : block_q[4:0];
                        4'd7: begin
                            table_waddr[2:0] <= 3'd5;
                            table_din <= {1'b0, |block_q, 6'd0}; // deleted
                            table_wr <= 1'b1;
                        end
                        4'd8: begin
                            // the status 1 of a DSK: CRC error in the data
                            table_waddr[2:0] <= 3'd4;
                            table_din <= {2'b00, block_q == 8'hb0, 5'd0};
                            table_wr <= 1'b1;
                        end
                        4'd14: begin
                            len_low <= block_q;
                            table_wr <= 1'b1;
                        end
                        4'd15: begin
                            table_wr <= 1'b1;
                            item <= item + 6'd1;
                            at <= at + 24'd1 + {8'd0, block_q, len_low};
                            if (item + 6'd1 >= {1'b0, d88_count}) begin
                                sectors <= d88_count;
                                track_ok <= 1'b1;
                                turns <= 3'd0;
                                state <= WAIT_SECTOR;
                            end
                        end
                        default: ;
                    endcase
                end
            end

            /////////////////  LOOK FOR THE SECTOR  /////////////////

            WAIT_SECTOR:
                if (~ready) begin
                    state <= FINISH;
                end else if (index & turns == 3'd4) begin
                    not_found <= 1'b1;
                    state <= FINISH;
                end else begin
                    if (index)
                        turns <= turns + 3'd1;
                    if (whole) begin
                        // from the index hole
                        if (index) begin
                            field <= GAP_1;
                            field_left <= 11'd80;
                            whole_item <= 5'd0;
                            state <= WHOLE;
                        end
                    end else if (slot_start & slot < sectors) begin
                        item <= 6'd0;
                        step <= 4'd0;
                        sum <= d88[unit] ? 16'd16 : 16'd256;
                        table_addr <= 10'h218;
                        state <= SCAN;
                    end
                end

            SCAN: begin
                // C, H, R, N, status 1, status 2, size
                step <= step + 4'd1;
                table_addr <= table_addr + 10'd1;
                case (step)
                    4'd1: id_c <= table_q;
                    4'd2: id_h <= table_q;
                    4'd3: id_r <= table_q;
                    4'd4: id_n <= table_q[1:0];
                    4'd5: id_crc <= CRC_ERRORS != 0 & table_q[5];
                    4'd6: id_deleted <= table_q[6];
                    4'd7: len_low <= table_q;
                    4'd8: begin
                        step <= 4'd1;
                        item <= item + 6'd1;
                        if (item[4:0] == (whole ? whole_item : slot))
                            state <= CHECK;
                        else
                            sum <= sum + item_size;
                    end
                    default: ;
                endcase
            end

            CHECK: begin
                at <= track_base + {8'd0, sum};
                left <= n_size[10:0];
                step <= 4'd0;
                if (whole) begin
                    state <= WHOLE;
                end else if (type_1) begin
                    // verify
                    state <= id_c == track ? FINISH : WAIT_SECTOR;
                end else if (read_id) begin
                    sector <= id_c;
                    left <= 11'd6;
                    state <= SEND;
                end else if (id_c == track & id_r == sector & (~command[1] | id_h[0] == command[3])) begin
                    deleted <= read & id_deleted;
                    after <= read ? FETCH : TAKE;
                    drq <= write;
                    taken <= 1'b0;
                    state <= BLOCK;
                end else begin
                    state <= WAIT_SECTOR;
                end
            end

            /////////////////  BLOCK OF THE IMAGE  /////////////////

            BLOCK: begin
                if (data_wr)
                    {taken, drq} <= 2'b10;
                block_addr <= at[8:0];
                step <= 4'd0;
                if (block_ok & block_unit == unit & block_lba == at[23:9]) begin
                    state <= after;
                end else begin
                    {to_block, to_track} <= 2'b10;
                    resume <= after;
                    if (block_dirty) begin
                        // write the other one before
                        block_dirty <= 1'b0;
                        sd_lba <= {17'd0, block_lba};
                        sd_wr <= block_unit ? 2'b10 : 2'b01;
                        after <= BLOCK;
                    end else begin
                        block_ok <= 1'b1;
                        block_unit <= unit;
                        block_lba <= at[23:9];
                        sd_lba <= {17'd0, at[23:9]};
                        sd_rd <= unit ? 2'b10 : 2'b01;
                        after <= BLOCK;
                    end
                    state <= SD;
                end
            end

            SD: begin
                if (data_wr)
                    {taken, drq} <= 2'b10;
                if (sd_ack) begin
                    sd_rd <= 2'd0;
                    sd_wr <= 2'd0;
                    state <= SD_END;
                end
            end

            SD_END: begin
                if (data_wr)
                    {taken, drq} <= 2'b10;
                // the header or the table of the track
                if (sd_buff_wr & ~to_block) begin
                    table_din <= sd_buff_dout;
                    table_waddr <= {to_track, ~to_track & entry[0], sd_buff_addr[7:0]};
                    table_wr <= sd_buff_addr[8] == (to_track & track_base[8]);
                end
                if (~sd_ack) begin
                    state <= after;
                    if (after == BLOCK)
                        after <= resume;
                end
            end

            /////////////////  DATA  /////////////////

            FETCH: begin
                step <= step + 4'd1;
                if (step == 4'd2)
                    state <= ~track_ok ? D88_BYTE : whole ? WHOLE : SEND;
            end

            SEND: // to the computer, a byte in each turn of the byte clock
                if (byte_tick & ~drq) begin
                    if (left == 11'd0) begin
                        state <= NEXT;
                    end else begin
                        drq <= 1'b1;
                        left <= left - 11'd1;
                        if (read_id) begin
                            case (left[2:0])
                                3'd6: data <= id_c;
                                3'd5: data <= id_h;
                                3'd4: data <= id_r;
                                3'd3: data <= {6'd0, id_n};
                                default: data <= 8'd0;
                            endcase
                        end else begin
                            data <= block_q;
                            at <= at + 24'd1;
                            if (left != 11'd1) begin
                                after <= FETCH;
                                state <= BLOCK;
                            end
                        end
                    end
                end

            WHOLE: // a whole track to the computer
                if (byte_tick & ~drq) begin
                    if (field == END) begin
                        state <= FINISH;
                    end else begin
                        drq <= 1'b1;
                        data <= whole_byte;
                        field_left <= field_left - 11'd1;
                        if (field == ID_SYNC | field == DATA_SYNC)
                            crc <= 16'hffff;
                        else if (field != ID_CRC & field != DATA_CRC)
                            crc <= next_crc(crc, whole_byte);
                        if (field == DATA)
                            at <= at + 24'd1;
                        if (field_left == 11'd1) begin
                            field <= field + 5'd1;
                            field_left <= field_size;
                        end
                        if (field_left == 11'd1 ? field == DATA_ID : field == DATA) begin
                            after <= FETCH;
                            state <= BLOCK;
                        end
                        if (field_left == 11'd1 & (field == GAP_2 ? |sectors : field == GAP_4 & whole_item + 5'd1 < sectors)) begin
                            // the next sector
                            field <= ID_SYNC;
                            field_left <= 11'd12;
                            if (field == GAP_4)
                                whole_item <= whole_item + 5'd1;
                            item <= 6'd0;
                            step <= 4'd0;
                            sum <= d88[unit] ? 16'd16 : 16'd256;
                            table_addr <= 10'h218;
                            state <= SCAN;
                        end else if (field_left == 11'd1 & field == GAP_2) begin
                            field <= GAP_5;
                            field_left <= 11'd100;
                        end
                    end
                end

            TAKE: begin // from the computer
                if (data_wr)
                    {taken, drq} <= 2'b10;
                if (byte_tick & taken) begin
                    block_din <= data;
                    block_wr <= 1'b1;
                    block_dirty <= 1'b1;
                    taken <= data_wr;
                    left <= left - 11'd1;
                    at <= at + 24'd1;
                    if (left == 11'd1) begin
                        state <= NEXT;
                    end else begin
                        drq <= 1'b1;
                        after <= TAKE;
                        state <= BLOCK;
                    end
                end
            end

            NEXT:
                if (read & id_crc) begin
                    crc_error <= 1'b1;
                    state <= FINISH;
                end else if (command[4] & ~read_id) begin
                    // several sectors
                    sector <= sector + 8'd1;
                    turns <= 3'd0;
                    state <= WAIT_SECTOR;
                end else begin
                    state <= FINISH;
                end

            FINISH: begin
                step <= 4'd0;
                drq <= 1'b0;
                if (block_dirty) begin
                    block_dirty <= 1'b0;
                    {to_block, to_track} <= 2'b10;
                    sd_lba <= {17'd0, block_lba};
                    sd_wr <= block_unit ? 2'b10 : 2'b01;
                    after <= FINISH;
                    state <= SD;
                end else begin
                    busy <= 1'b0;
                    intrq <= busy;
                    state <= IDLE;
                end
            end

            default: state <= IDLE;
        endcase

        /////////////////  REGISTERS  /////////////////

        if (wr_stb & ~addr[2]) begin
            case (addr[1:0])
                2'd1: track <= cmd;
                2'd2: sector <= cmd;
                2'd3: data <= cmd;
                default: ;
            endcase
        end

        if (cmd_wr & cmd[7:4] == 4'hd) begin
            // force interrupt: the transfers with the card end before
            drq <= 1'b0;
            intrq <= |cmd[3:0];
            start <= 1'b0;
            if (busy) begin
                case (state)
                    SD, SD_END:
                        if (to_block | to_track)
                            after <= FINISH;
                        else
                            busy <= 1'b0;
                    IDLE, MOUNT, MOUNT_CHECK: busy <= 1'b0;
                    default: state <= FINISH;
                endcase
            end else begin
                type_1 <= 1'b1;
                {protect, not_found, deleted, crc_error} <= 4'd0;
            end
        end else if (cmd_wr & ~busy) begin
            command <= cmd;
            {busy, start} <= 2'b11;
            {drq, intrq, protect, not_found, deleted, lost, crc_error} <= 7'd0;
            type_1 <= ~cmd[7];
        end

        // the computer does not take or give the bytes
        if (~drq)
            late <= 3'd0;
        else if (ms_tick & (state == SEND | state == TAKE | state == WHOLE)) begin
            late <= late + 3'd1;
            if (&late) begin
                lost <= 1'b1;
                state <= FINISH;
            end
        end

        if (reset) begin
            {busy, start, drq, intrq, not_found, protect, deleted, lost, crc_error} <= 9'd0;
            type_1 <= 1'b1;
            step_in <= 1'b1;
            sector <= 8'd1;
            track <= 8'd0;
            // the new disks are read also during a reset
            if (state == SD | state == SD_END) begin
                if (to_block | to_track)
                    after <= FINISH;
            end else if (state != IDLE & state != MOUNT & state != MOUNT_CHECK) begin
                state <= block_dirty ? FINISH : IDLE;
            end
        end
    end

endmodule
