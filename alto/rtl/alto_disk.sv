// Alto disk controller with two Diablo 31 drives (section 6 of the Hardware
// Manual). The words of the image are read and written one at a time, as the
// disk turns: a word lasts 56 microcycles.
//
// A .dsk image has 267 words per sector: one that is not used, 2 of header,
// 8 of label and 256 of data, each record in the opposite order to the disk.
// The gaps, the sync words and the checksums are generated here.

module alto_disk(
    input clk,
    input reset,
    input [2:0] ph,

    input exec,
    input [3:0] task_cur,
    input [3:0] task_next,
    input task_change,
    input [3:0] f1,
    input [3:0] f2,
    input [2:0] bs,
    input use_const,
    input [15:0] bus,
    input soft_reset,
    output reg [15:0] bus_out,
    output reg [9:0] next_mod,
    output [15:0] wakeup,

    // Images
    input [1:0] loaded,
    output reg img_rd,
    output reg img_wr,
    output reg img_drive,
    output reg [20:0] img_addr,
    output reg [15:0] img_din,
    input [15:0] img_dout
);

    localparam [3:0] KSEC = 4'd4;
    localparam [3:0] KWD = 4'd14;

    localparam [14:0] SEEK_TIME = 15'd5882;
    localparam [14:0] SECTOR_TIME = 15'd19607;
    localparam [14:0] LATE_TIME = 15'd505;
    localparam [5:0] WORD_TIME = 6'd56;
    localparam [8:0] CYLINDERS = 9'd203;

    // Position of the records in a sector, in words
    localparam [8:0] HEADER = 9'd44;
    localparam [8:0] LABEL = 9'd58;
    localparam [8:0] DATA = 9'd78;
    localparam [8:0] SECTOR_END = 9'd347;

    reg sec_wake;
    reg word_wake;
    assign wakeup = {1'b0, word_wake, 9'd0, sec_wake, 4'd0};

    reg [3:0] sector;
    reg [1:0] status;
    reg seek_fail;
    reg seeking;
    reg not_ready;
    reg late;
    reg idle;
    reg checksum_error;

    reg [15:0] kdata;
    reg [15:0] kdata_in;
    reg kdata_full;
    reg [7:0] kadr;
    reg xfer_off;
    reg wd_inhibit;
    reg clk_source;
    reg wffo;
    reg send_adr;

    reg drive;
    reg head;
    reg [8:0] cylinder[2];
    reg [8:0] target;
    reg [1:0] rec_no;
    reg restore;
    reg sync_written;
    reg bitclk_enable;
    reg wd_init;
    reg late_enable;

    wire ready = loaded[drive];
    wire disk_task = task_cur == KSEC | task_cur == KWD;

    /////////////////  TASK FUNCTIONS  ////////////////

    always @(*) begin
        bus_out = 16'hFFFF;
        if (disk_task & ~use_const) begin
            if (bs == 3'd3)
                bus_out = {sector, 4'hF, seek_fail, seeking, not_ready, late, idle, checksum_error, status};
            if (bs == 3'd4) bus_out = kdata_in;
        end
    end

    // Operation of the current record: 0 read, 1 check, 2 and 3 write
    reg [1:0] oper;
    always @(*) begin
        case (rec_no)
            2'd0: oper = kadr[7:6];
            2'd1: oper = kadr[5:4];
            2'd2: oper = kadr[3:2];
            2'd3: oper = kadr[1:0];
        endcase
    end

    always @(*) begin
        next_mod = 10'd0;
        if (disk_task & f2[3] & f2 != 4'd15) begin
            if (task_cur == KWD & wd_init) next_mod = 10'h01F;
            case (f2)
                4'd9: next_mod[1:0] = next_mod[1:0] | {|oper, oper[1]};
                4'd10: next_mod[1:0] = next_mod[1:0] | {rec_no == 2'd1 | rec_no == 2'd2, rec_no[1]};
                4'd11: next_mod[0] = next_mod[0] | ~kadr[1];
                4'd12: next_mod[0] = next_mod[0] | ~ready | seeking;
                4'd13: next_mod[0] = next_mod[0] | (ready & ~seeking & ~late & ~seek_fail & ~not_ready);
                4'd14: next_mod[0] = next_mod[0] | seeking;
                default: ;
            endcase
        end
    end

    /////////////////  ROTATION  //////////////////////

    reg sec_run;
    reg [14:0] sec_timer;
    reg word_run;
    reg [5:0] word_timer;
    reg seek_run;
    reg [14:0] seek_timer;
    reg late_run;
    reg [14:0] late_timer;

    reg [8:0] sector_word;
    reg [15:0] checksum;

    wire in_header = sector_word >= HEADER & sector_word < HEADER + 9'd4;
    wire in_label = sector_word >= LABEL & sector_word < LABEL + 9'd10;
    wire in_data = sector_word >= DATA & sector_word < DATA + 9'd258;
    wire is_sync = sector_word == HEADER | sector_word == LABEL | sector_word == DATA;
    wire is_check = sector_word == HEADER + 9'd3 | sector_word == LABEL + 9'd9 | sector_word == DATA + 9'd257;
    wire is_data = (in_header | in_label | in_data) & ~is_sync & ~is_check;

    // Position of the word in the sector of the image
    reg [8:0] img_word;
    always @(*) begin
        img_word = DATA + 9'd256 + 9'd11 - sector_word;
        if (in_header) img_word = HEADER + 9'd2 + 9'd1 - sector_word;
        if (in_label) img_word = LABEL + 9'd8 + 9'd3 - sector_word;
    end

    // Address in the image: ((cylinder*2 + head)*12 + sector)*267 + word
    reg [9:0] track;
    reg [13:0] img_sector;
    reg [20:0] img_base;
    reg [20:0] word_addr;
    always @(posedge clk) begin
        track <= {cylinder[drive], head};
        img_sector <= {1'b0, track, 3'b000} + {2'b00, track, 2'b00} + {10'd0, sector};
        // 267 = 256 + 8 + 2 + 1
        img_base <= {img_sector[12:0], 8'd0} + {5'd0, img_sector[12:0], 3'd0}
                    + {7'd0, img_sector[12:0], 1'b0} + {8'd0, img_sector[12:0]};
        word_addr <= img_base + {12'd0, img_word};
    end

    wire [15:0] disk_word = is_sync ? 16'd1 : is_check ? checksum : is_data ? img_dout : 16'd0;
    wire writing = oper[1];
    wire word_ok = ~late & (wffo | bitclk_enable);

    integer i;

    always @(posedge clk) begin
        img_rd <= 1'b0;
        img_wr <= 1'b0;

        if (exec & disk_task) begin
            case (f1)
                4'd3: begin
                    if (task_cur == KWD) begin
                        wd_init <= 1'b0;
                        word_wake <= 1'b0;
                    end else begin
                        sec_wake <= 1'b0;
                    end
                end
                4'd9: begin
                    // STROBE
                    if (~ready | (~restore & kdata[11:3] >= CYLINDERS)) begin
                        seeking <= 1'b0;
                        seek_fail <= 1'b1;
                    end else begin
                        seek_fail <= 1'b0;
                        target <= restore ? 9'd0 : kdata[11:3];
                        if ((restore ? 9'd0 : kdata[11:3]) == cylinder[drive]) begin
                            seeking <= 1'b0;
                        end else begin
                            seeking <= 1'b1;
                            seek_run <= 1'b1;
                            seek_timer <= SEEK_TIME;
                        end
                    end
                end
                4'd10: begin
                    // Bus bit 13 comes inverted and only sets the error
                    status <= bus[1:0];
                    idle <= bus[3];
                    if (~bus[2]) checksum_error <= 1'b1;
                end
                4'd11: begin
                    rec_no <= rec_no + 2'd1;
                    sync_written <= 1'b0;
                end
                4'd12: begin
                    checksum_error <= 1'b0;
                    late <= 1'b0;
                    not_ready <= 1'b0;
                    seek_fail <= 1'b0;
                end
                4'd13: begin
                    xfer_off <= bus[14];
                    wd_inhibit <= bus[13];
                    clk_source <= bus[12];
                    wffo <= bus[11];
                    send_adr <= bus[10];
                    if (bus[13]) wd_init <= 1'b1;
                    bitclk_enable <= bus[11];
                    if (bus[10] & kdata[1]) seeking <= 1'b0;
                end
                4'd14: begin
                    kadr <= bus[7:0];
                    rec_no <= 2'd0;
                    sync_written <= 1'b0;
                    head <= kdata[2];
                    drive <= kdata[1];
                    if (kdata[0]) restore <= 1'b1;
                end
                4'd15: begin
                    kdata <= bus;
                    kdata_full <= 1'b1;
                end
                default: ;
            endcase
        end

        if (exec & task_change & task_next == KSEC) late_enable <= 1'b0;

        if (soft_reset) begin
            sec_wake <= 1'b1;
            word_wake <= 1'b0;
        end

        // The word is read in the middle of the previous one, when the drive
        // and the head are already set
        if (ph == 3'd1 & word_run & word_timer == 6'd28 & is_data) begin
            img_rd <= 1'b1;
            img_drive <= drive;
            img_addr <= word_addr;
        end

        if (ph == 3'd7) begin
            if (sec_run) sec_timer <= sec_timer - 15'd1;
            if (word_run) word_timer <= word_timer - 6'd1;
            if (seek_run) seek_timer <= seek_timer - 15'd1;
            if (late_run) late_timer <= late_timer - 15'd1;

            // Start of a sector
            if (sec_run & sec_timer == 15'd0) begin
                sector <= sector == 4'd11 ? 4'd0 : sector + 4'd1;
                not_ready <= ~ready;
                sector_word <= 9'd0;
                sync_written <= 1'b0;
                kdata_in <= 16'd0;
                if (~seeking) begin
                    sec_wake <= 1'b1;
                    late_enable <= 1'b1;
                    late <= 1'b0;
                    sec_run <= 1'b0;
                    word_run <= 1'b1;
                    word_timer <= WORD_TIME - 6'd1;
                    late_run <= 1'b1;
                    late_timer <= LATE_TIME - 15'd1;
                end else begin
                    sec_timer <= SECTOR_TIME - 15'd1;
                end
            end

            // A word
            if (word_run & word_timer == 6'd0) begin
                sector_word <= sector_word + 9'd1;
                word_timer <= WORD_TIME - 6'd1;
                if (sector_word == SECTOR_END - 9'd1) begin
                    word_run <= 1'b0;
                    sec_run <= 1'b1;
                    sec_timer <= 15'd0;
                end

                if (is_sync) checksum <= 16'h0151;
                if (is_data) checksum <= checksum ^ img_dout;

                if (word_ok & ~xfer_off) begin
                    if (~writing) begin
                        kdata_in <= disk_word;
                    end else begin
                        if (kdata_full) begin
                            kdata_in <= kdata;
                            kdata_full <= 1'b0;
                        end
                        if (sync_written & is_data) begin
                            img_wr <= 1'b1;
                            img_drive <= drive;
                            img_addr <= word_addr;
                            img_din <= kdata;
                        end
                    end
                end

                if (~wd_inhibit & ((word_ok) | (~late & ~clk_source))) word_wake <= 1'b1;

                // The record starts at the sync word: writing it puts the
                // position there, whatever the length of the gap was
                if (~writing & ~wffo & disk_word == 16'd1) begin
                    bitclk_enable <= 1'b1;
                end else if (writing & wffo & kdata == 16'd1 & ~sync_written) begin
                    sync_written <= 1'b1;
                    case (rec_no)
                        2'd0: sector_word <= HEADER + 9'd1;
                        2'd1: sector_word <= LABEL + 9'd1;
                        2'd2: sector_word <= DATA + 9'd1;
                        default: ;
                    endcase
                end
            end

            // One cylinder every millisecond
            if (seek_run & seek_timer == 15'd0) begin
                if (cylinder[drive] < target) cylinder[drive] <= cylinder[drive] + 9'd1;
                if (cylinder[drive] > target) cylinder[drive] <= cylinder[drive] - 9'd1;
                seek_timer <= SEEK_TIME - 15'd1;
                if (cylinder[drive] + 9'd1 == target | cylinder[drive] == target + 9'd1 | cylinder[drive] == target) begin
                    seeking <= 1'b0;
                    restore <= 1'b0;
                    seek_run <= 1'b0;
                end
            end

            if (late_run & late_timer == 15'd0) begin
                if (late_enable) late <= 1'b1;
                late_run <= 1'b0;
            end
        end

        if (reset) begin
            sec_wake <= 1'b0;
            word_wake <= 1'b0;
            sector <= 4'd0;
            status <= 2'd0;
            seek_fail <= 1'b0;
            seeking <= 1'b0;
            not_ready <= 1'b0;
            late <= 1'b0;
            idle <= 1'b0;
            checksum_error <= 1'b0;
            kdata <= 16'd0;
            kdata_in <= 16'd0;
            kdata_full <= 1'b0;
            kadr <= 8'd0;
            xfer_off <= 1'b0;
            wd_inhibit <= 1'b0;
            clk_source <= 1'b0;
            wffo <= 1'b0;
            send_adr <= 1'b0;
            drive <= 1'b0;
            head <= 1'b0;
            for (i = 0; i < 2; i = i + 1) cylinder[i] <= 9'd0;
            target <= 9'd0;
            rec_no <= 2'd0;
            restore <= 1'b0;
            sync_written <= 1'b0;
            bitclk_enable <= 1'b0;
            wd_init <= 1'b0;
            late_enable <= 1'b0;
            sector_word <= 9'd0;
            checksum <= 16'h0151;
            sec_run <= 1'b1;
            sec_timer <= 15'd0;
            word_run <= 1'b0;
            seek_run <= 1'b0;
            late_run <= 1'b0;
        end
    end

endmodule
