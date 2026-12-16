// Disk interface of the Model III: WD1793, drive select, motor, wait states and NMI.
// Four drives with JV1, JV3 or DMK images, recognised by their contents. The sectors
// under the head are listed in a table, rebuilt when a command finds the head elsewhere.

module disk #(
    parameter CLK_KHZ = 20_000
) (
    input clk,
    input por,
    input reset,

    // CPU, active high selects
    input [1:0] addr,
    input [7:0] din,
    input fdc_rd,
    input fdc_wr,
    input nmi_wr,
    input drv_wr,
    output reg [7:0] fdc_dout,
    output [7:0] nmi_dout,
    output wait_n,
    output nmi_n,

    input [3:0] img_mounted,
    input [31:0] img_size,

    output reg [31:0] sd_lba,
    output reg [3:0] sd_rd,
    output reg [3:0] sd_wr,
    input sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_buff_dout,
    output [7:0] sd_buff_din,
    input sd_buff_wr,

    output active
);

    localparam FMT_NONE = 2'd0;
    localparam FMT_JV1 = 2'd1;
    localparam FMT_JV3 = 2'd2;
    localparam FMT_DMK = 2'd3;

    localparam BYTE_DD = CLK_KHZ*32/1000;
    localparam JV3_ENTRIES = 12'd2901;

    function [15:0] crc_next(input [15:0] crc, input [7:0] data);
        integer i;
        begin
            crc_next = crc ^ {data, 8'd0};
            for (i = 0; i < 8; i = i + 1)
                crc_next = crc_next[15] ? {crc_next[14:0], 1'b0} ^ 16'h1021 : {crc_next[14:0], 1'b0};
        end
    endfunction

    /////////////////  TIME  /////////////////

    reg [15:0] ms_cnt;
    wire ms_tick = ms_cnt == CLK_KHZ - 1;

    always @(posedge clk)
        ms_cnt <= ms_tick ? 16'd0 : ms_cnt + 16'd1;

    /////////////////  CPU STROBES  /////////////////

    reg old_fdc_rd;
    reg old_fdc_wr;
    reg old_nmi_wr;
    reg old_drv_wr;
    reg [1:0] rd_addr;

    always @(posedge clk) begin
        old_fdc_rd <= fdc_rd;
        old_fdc_wr <= fdc_wr;
        old_nmi_wr <= nmi_wr;
        old_drv_wr <= drv_wr;
        if (fdc_rd)
            rd_addr <= addr;
    end

    wire wr_stb = fdc_wr & ~old_fdc_wr;
    // The flags change after the CPU has taken the value
    wire rd_end = ~fdc_rd & old_fdc_rd;
    wire drv_stb = drv_wr & ~old_drv_wr;
    // The next byte waits for an access in course to the data register
    wire data_busy = (&addr & (fdc_rd | fdc_wr & ~old_fdc_wr)) | (rd_end & &rd_addr);

    /////////////////  DRIVE SELECT, MOTOR, WAIT, NMI  /////////////////

    reg [3:0] sel;
    reg sel_side;
    reg sel_dd;
    reg [11:0] motor_ms;
    reg [7:0] nmi_mask;
    reg waiting;
    reg [10:0] wait_us;
    reg [5:0] us_cnt;
    reg intrq;
    reg drq;

    wire motor = |motor_ms;
    wire us_tick = us_cnt == CLK_KHZ/1000 - 1;

    always @(posedge clk) begin
        us_cnt <= us_tick ? 6'd0 : us_cnt + 6'd1;
        if (reset) begin
            sel <= 4'd0;
            sel_side <= 1'b0;
            sel_dd <= 1'b0;
            motor_ms <= 12'd0;
            nmi_mask <= 8'd0;
            waiting <= 1'b0;
            wait_us <= 11'd0;
        end else begin
            if (motor & ms_tick)
                motor_ms <= motor_ms - 12'd1;
            if (nmi_wr & ~old_nmi_wr)
                nmi_mask <= din;

            if (waiting & us_tick)
                wait_us <= wait_us + 11'd1;
            if (drq | intrq | wait_us[10])
                waiting <= 1'b0;

            if (drv_stb) begin
                sel <= din[3:0];
                sel_side <= din[4];
                sel_dd <= din[7];
                motor_ms <= 12'd2500;
                waiting <= din[6] & ~drq & ~intrq;
                wait_us <= 11'd0;
            end
        end
    end

    assign wait_n = ~waiting;
    // Active low: command end, motor off and the reset button
    assign nmi_dout = {~intrq, motor, 6'b111111};
    assign nmi_n = ~((nmi_mask[7] & intrq) | (nmi_mask[6] & ~motor));

    wire [1:0] sel_num = sel[0] ? 2'd0 : sel[1] ? 2'd1 : sel[2] ? 2'd2 : 2'd3;
    wire ready = motor & |sel;

    /////////////////  IMAGES  /////////////////

    reg [3:0] old_mounted;
    reg [3:0] mount_req;
    reg [3:0] mount_done;
    reg [20:0] size[4];
    reg [1:0] fmt[4];
    reg [3:0] wp;
    reg [13:0] dmk_len[4];
    reg [3:0] dmk_one_side;
    reg [3:0] dmk_one_byte;
    reg present;
    reg detecting;
    reg sd_loading;

    integer d;
    always @(posedge clk) begin
        old_mounted <= img_mounted;
        mount_req <= mount_req & ~mount_done;
        for (d = 0; d < 4; d = d + 1)
            if (img_mounted[d] & ~old_mounted[d]) begin
                size[d] <= |img_size[31:21] ? 21'h1fffff : img_size[20:0];
                mount_req[d] <= 1'b1;
            end
        if (por)
            mount_req <= 4'd0;
    end

    // Without a disk at reset the computer starts as one without drives, in BASIC
    always @(posedge clk)
        if (reset)
            present <= fmt[0] != FMT_NONE | mount_req[0];
        else if (fmt[0] != FMT_NONE)
            present <= 1'b1;

    /////////////////  INDEX  /////////////////

    reg [7:0] rot_ms;
    wire index = ready & fmt[sel_num] != FMT_NONE & rot_ms < 8'd4;
    reg old_index;

    always @(posedge clk) begin
        old_index <= index;
        if (ms_tick)
            rot_ms <= rot_ms == 8'd199 ? 8'd0 : rot_ms + 8'd1;
    end

    /////////////////  SECTOR BUFFER  /////////////////

    // Four blocks of the image
    reg [1:0] sd_slot;
    reg [10:0] buf_addr;
    reg [7:0] buf_din;
    reg buf_we;
    wire [7:0] buf_q;

    disk_ram #(
        .AW(11),
        .DW(8))
    buffer(
        .clk(clk),

        .addr_a({sd_slot, sd_buff_addr}),
        .din_a(sd_buff_dout),
        .we_a(sd_buff_wr & sd_ack & sd_loading),
        .q_a(sd_buff_din),

        .addr_b(buf_addr),
        .din_b(buf_din),
        .we_b(buf_we),
        .q_b(buf_q)
    );

    /////////////////  SECTOR TABLE  /////////////////

    // flags as in JV3: double density, DAM (2), side, CRC error, unused, size code ^ 1
    localparam TW = 60;
    reg [5:0] tbl_idx;
    reg [TW-1:0] tbl_din;
    reg tbl_we;
    wire [TW-1:0] tbl_q;
    reg [1:0] drv;

    disk_ram #(
        .AW(8),
        .DW(TW))
    sectors(
        .clk(clk),

        .addr_a({drv, tbl_idx}),
        .din_a(tbl_din),
        .we_a(tbl_we),
        .q_a(tbl_q),

        .addr_b(8'd0),
        .din_b({TW{1'b0}}),
        .we_b(1'b0),
        .q_b()
    );

    reg [7:0] e_track;
    reg [7:0] e_sector;
    reg e_head;
    reg e_no_data;
    reg e_double;
    reg [7:0] e_flags;
    reg [11:0] e_entry;
    reg [20:0] e_offset;
    wire [TW-1:0] e_pack = {e_track, e_sector, e_head, e_no_data, e_double, e_flags, e_entry, e_offset};

    wire [7:0] q_track = tbl_q[59:52];
    wire [7:0] q_sector = tbl_q[51:44];
    wire q_head = tbl_q[43];
    wire q_no_data = tbl_q[42];
    wire [7:0] q_flags = tbl_q[40:33];

    /////////////////  CONTROLLER  /////////////////

    localparam S_IDLE = 6'd0;
    localparam S_FINISH = 6'd1;
    localparam S_DELAY = 6'd2;
    localparam S_SD_REQ = 6'd3;
    localparam S_SD_ACK = 6'd4;
    localparam S_SD_END = 6'd5;
    localparam S_BYTE = 6'd6;
    localparam S_BYTE_1 = 6'd7;
    localparam S_BYTE_2 = 6'd8;
    localparam S_DET = 6'd9;
    localparam S_DET_JV3 = 6'd10;
    localparam S_STEP = 6'd11;
    localparam S_VERIFY = 6'd12;
    localparam S_TABLE = 6'd13;
    localparam S_JV1 = 6'd14;
    localparam S_JV3 = 6'd15;
    localparam S_JV3_ENTRY = 6'd16;
    localparam S_DMK_SIDE = 6'd17;
    localparam S_DMK_PTR = 6'd18;
    localparam S_DMK_ID = 6'd19;
    localparam S_DMK_DAM = 6'd20;
    localparam S_DMK_STORE = 6'd21;
    localparam S_TABLE_END = 6'd22;
    localparam S_FIND = 6'd23;
    localparam S_FIND_1 = 6'd24;
    localparam S_FIND_2 = 6'd25;
    localparam S_NOT_FOUND = 6'd26;
    localparam S_SECTOR = 6'd27;
    localparam S_LOAD = 6'd28;
    localparam S_START = 6'd29;
    localparam S_READ = 6'd30;
    localparam S_READ_CRC = 6'd31;
    localparam S_WRITE = 6'd32;
    localparam S_WRITE_CRC = 6'd33;
    localparam S_FLUSH = 6'd34;
    localparam S_FLAGS = 6'd35;
    localparam S_FLAGS_1 = 6'd36;
    localparam S_FLAGS_2 = 6'd37;
    localparam S_NEXT = 6'd38;
    localparam S_ADDRESS = 6'd39;
    localparam S_ID_CRC = 6'd40;
    localparam S_DET_SIZE = 6'd41;

    reg [5:0] state;
    reg [5:0] after_delay;
    reg [5:0] after_sd;
    reg [5:0] after_byte;
    reg [5:0] after_table;

    reg [7:0] cmd;
    reg cmd_go;
    reg cancel;
    reg busy;
    reg status_type1;
    reg [7:0] track;
    reg [7:0] sector;
    reg [7:0] data;
    reg s_seek_err;
    reg s_rnf;
    reg s_crc;
    reg s_lost;
    reg s_type;
    reg s_wp;
    reg head_loaded;
    reg irq_index;

    // The command in progress: the CPU can write another one while this one ends
    reg [7:0] op;
    reg side;
    reg dd;
    reg step_in;
    reg [7:0] head[4];
    reg [7:0] tbl_track[4];
    reg [3:0] tbl_ok;
    reg [6:0] tbl_cnt[4];
    reg [5:0] ra_idx;
    reg [5:0] tries;

    reg [7:0] delay_ms;
    reg sd_write;
    reg [11:0] sd_block;
    reg [11:0] tag[2];
    reg [1:0] tag_ok;

    reg [20:0] byte_addr;
    reg byte_slot;
    reg [7:0] byte_q;

    reg [11:0] cnt;
    reg [1:0] sub;
    reg [5:0] dam_cnt;
    reg [20:0] acc;
    reg [20:0] base;
    reg [20:0] ptr_addr;
    reg [7:0] ptr_lo;
    reg tbl_side;
    reg det_ok;
    reg [7:0] det_b0;
    reg [7:0] det_b1;

    reg [2:0] blk;
    reg [2:0] blk_last;
    reg [11:0] first_block;
    reg [10:0] bptr;
    reg [10:0] left;
    reg [15:0] crc;
    reg [11:0] byte_timer;
    reg [5:0] slack;
    reg [2:0] w;
    reg [7:0] wbyte;

    wire is_write = op[7:5] == 3'b101;
    wire is_address = op[7:4] == 4'b1100;
    wire [1:0] e_size = e_flags[1:0] ^ 2'd1;
    wire is_dmk = fmt[drv] == FMT_DMK;
    wire [11:0] byte_time = dd ? BYTE_DD : BYTE_DD*2;
    wire [1:0] bstep = e_double ? 2'd2 : 2'd1;
    wire first_byte = left == 11'd128 << e_size;
    // The second byte is asked 1.15 ms later, after the gap, the sync bytes and the mark: the DOS
    // wait 1 ms after the first one
    wire [5:0] write_gap = dd ? 6'd36 : 6'd18;
    wire [7:0] new_dam = op[0] ? 8'hf8 : 8'hfb;
    wire [7:0] new_flags = {e_flags[7], dd ? {1'b0, op[0]} : {2{op[0]}}, e_flags[4], 1'b0, e_flags[2:0]};
    // DAM and CRC are part of the file in DMK
    wire [12:0] span = is_dmk ? ((13'd128 << e_size) + 13'd3) << e_double : 13'd128 << e_size;
    wire [12:0] last_byte = {4'd0, e_offset[8:0]} + span - 13'd1;
    wire [7:0] dmk_track = dmk_one_side[drv] ? head[drv] : {head[drv][6:0], tbl_side};
    wire [13:0] dmk_ptr = {byte_q[5:0], ptr_lo};
    wire [20:0] jv1_offset = ({13'd0, head[drv]} * 21'd10 + {9'd0, cnt}) << 8;

    wire in_dir = cmd[7:5] == 3'b010 | (cmd[7:5] == 3'b001 & step_in);

    // An image block is never left half done
    wire can_cancel = ~(state == S_SD_REQ | state == S_SD_ACK | state == S_SD_END | 
        state == S_WRITE_CRC | state == S_FLUSH | state == S_FLAGS | state == S_FLAGS_1 | state == S_FLAGS_2 | detecting);

    assign active = |sd_rd | |sd_wr | sd_ack;

    wire [7:0] status = status_type1 ?
        {~ready, wp[sel_num] & fmt[sel_num] != FMT_NONE, head_loaded, s_seek_err, 1'b0, head[sel_num] == 8'd0, index, busy} :
        {~ready, s_wp, s_type, s_rnf, s_crc, s_lost, drq, busy};

    always @(posedge clk)
        if (~present)
            fdc_dout <= 8'hff;
        else
            case (addr)
                2'd0: fdc_dout <= status;
                2'd1: fdc_dout <= track;
                2'd2: fdc_dout <= sector;
                default: fdc_dout <= data;
            endcase

    reg [7:0] id_byte;
    always @(*)
        case (left[1:0])
            2'd0: id_byte = e_track;
            2'd1: id_byte = {7'd0, e_head};
            2'd2: id_byte = e_sector;
            default: id_byte = {6'd0, e_size};
        endcase

    integer i;
    always @(posedge clk) begin
        mount_done <= 4'd0;
        buf_we <= 1'b0;
        tbl_we <= 1'b0;

        if (|byte_timer)
            byte_timer <= byte_timer - 12'd1;

        if (cancel & can_cancel) begin
            cancel <= 1'b0;
            state <= S_IDLE;
        end else begin
            case (state)
                S_IDLE: begin
                    detecting <= 1'b0;
                    tag_ok <= 2'd0;
                    if (|mount_req & ~|mount_done) begin
                        drv <= mount_req[0] ? 2'd0 : mount_req[1] ? 2'd1 : mount_req[2] ? 2'd2 : 2'd3;
                        detecting <= 1'b1;
                        det_ok <= 1'b1;
                        cnt <= 12'd0;
                        byte_addr <= 21'd0;
                        byte_slot <= 1'b0;
                        after_byte <= S_DET;
                        state <= S_DET_SIZE;
                    end else if (cmd_go) begin
                        cmd_go <= 1'b0;
                        op <= cmd;
                        drv <= sel_num;
                        side <= sel_side;
                        dd <= sel_dd;
                        cnt <= 12'd0;
                        if (~cmd[7]) begin
                            head_loaded <= cmd[3];
                            if (|cmd[6:5])
                                step_in <= in_dir;
                            state <= S_STEP;
                        end else if (~ready | cmd[7:5] == 3'b111) begin
                            // formatting is not supported
                            s_type <= cmd[7:4] == 4'b1111;
                            s_lost <= cmd[7:4] == 4'b1110;
                            state <= S_FINISH;
                        end else if (cmd[7:5] == 3'b101 & wp[sel_num]) begin
                            s_wp <= 1'b1;
                            state <= S_FINISH;
                        end else begin
                            head_loaded <= 1'b1;
                            after_table <= S_FIND;
                            state <= S_TABLE;
                        end
                    end
                end

                S_FINISH: begin
                    busy <= 1'b0;
                    intrq <= 1'b1;
                    drq <= 1'b0;
                    state <= S_IDLE;
                end

                S_DELAY:
                    if (ms_tick) begin
                        delay_ms <= delay_ms - 8'd1;
                        if (delay_ms <= 8'd1)
                            state <= after_delay;
                    end

                /////////////////  IMAGE ACCESS  /////////////////

                // sd_block to or from sd_slot
                S_SD_REQ: begin
                    sd_lba <= {20'd0, sd_block};
                    if (~sd_ack) begin
                        sd_loading <= ~sd_write;
                        if (sd_write)
                            sd_wr[drv] <= 1'b1;
                        else
                            sd_rd[drv] <= 1'b1;
                        state <= S_SD_ACK;
                    end
                end

                S_SD_ACK:
                    if (mount_req[drv] & ~detecting) begin
                        // the block belonged to the former image
                        sd_rd <= 4'd0;
                        sd_wr <= 4'd0;
                        sd_loading <= 1'b0;
                        sd_write <= 1'b0;
                        s_rnf <= 1'b1;
                        state <= S_FINISH;
                    end else if (sd_ack) begin
                        sd_rd <= 4'd0;
                        sd_wr <= 4'd0;
                        state <= S_SD_END;
                    end

                S_SD_END:
                    if (~sd_ack) begin
                        sd_loading <= 1'b0;
                        sd_write <= 1'b0;
                        state <= after_sd;
                    end

                // byte_q from byte_addr, through one of two blocks
                S_BYTE:
                    state <= S_BYTE_1;

                S_BYTE_1: begin
                    byte_q <= buf_q;
                    byte_addr <= byte_addr + 21'd1;
                    state <= after_byte;
                end

                S_BYTE_2:
                    if (tag_ok[byte_slot] & tag[byte_slot] == byte_addr[20:9]) begin
                        buf_addr <= {1'b0, byte_slot, byte_addr[8:0]};
                        state <= S_BYTE;
                    end else begin
                        sd_slot <= {1'b0, byte_slot};
                        sd_block <= byte_addr[20:9];
                        tag[byte_slot] <= byte_addr[20:9];
                        tag_ok[byte_slot] <= 1'b1;
                        after_sd <= S_BYTE_2;
                        state <= S_SD_REQ;
                    end

                /////////////////  FORMAT  /////////////////

                // No image at all, or too short for any format
                S_DET_SIZE:
                    if (size[drv] < 21'h2200) begin
                        fmt[drv] <= FMT_NONE;
                        wp[drv] <= 1'b0;
                        tbl_ok[drv] <= 1'b0;
                        mount_done[drv] <= 1'b1;
                        state <= S_IDLE;
                    end else begin
                        state <= S_BYTE_2;
                    end

                S_DET: begin
                    cnt <= cnt + 12'd1;
                    state <= S_BYTE_2;
                    case (cnt)
                        12'd0: begin
                            det_b0 <= byte_q;
                            if (byte_q != 8'h00 & byte_q != 8'hff)
                                det_ok <= 1'b0;
                        end
                        12'd1: begin
                            det_b1 <= byte_q;
                            if (byte_q == 8'd0 | byte_q > 8'd96)
                                det_ok <= 1'b0;
                        end
                        12'd2: dmk_len[drv][7:0] <= byte_q;
                        12'd3: begin
                            dmk_len[drv][13:8] <= byte_q[5:0];
                            if (byte_q < 8'd2 | byte_q > 8'h29)
                                det_ok <= 1'b0;
                        end
                        12'd4: begin
                            dmk_one_side[drv] <= byte_q[4];
                            dmk_one_byte[drv] <= byte_q[6];
                        end
                        default:
                            if (|byte_q)
                                det_ok <= 1'b0;
                    endcase
                    if (cnt == 12'd11) begin
                        byte_addr <= 21'h21ff;
                        after_byte <= S_DET_JV3;
                    end
                end

                S_DET_JV3: begin
                    if (det_ok) begin
                        fmt[drv] <= FMT_DMK;
                        wp[drv] <= &det_b0;
                    end else if (size[drv] > 21'h2200 & (byte_q == 8'h00 | byte_q == 8'hff) & ~(det_b0 == 8'h00 & det_b1 == 8'hfe)) begin
                        fmt[drv] <= FMT_JV3;
                        wp[drv] <= ~byte_q[0];
                    end else begin
                        fmt[drv] <= FMT_JV1;
                        wp[drv] <= 1'b0;
                    end
                    tbl_ok[drv] <= 1'b0;
                    mount_done[drv] <= 1'b1;
                    state <= S_IDLE;
                end

                /////////////////  TYPE I  /////////////////

                S_STEP:
                    if (op[6:4] == 3'd0 & head[drv] == 8'd0) begin
                        track <= 8'd0;
                        state <= S_VERIFY;
                    end else if ((op[6:4] == 3'd1 & track == data) | (|op[6:5] & cnt[0])) begin
                        state <= S_VERIFY;
                    end else begin
                        if (op[6:4] == 3'd0 | (op[6:4] == 3'd1 & data < track) | (|op[6:5] & ~step_in)) begin
                            if (|sel & |head[drv])
                                head[drv] <= head[drv] - 8'd1;
                            if (op[6:4] == 3'd1 | op[4])
                                track <= track - 8'd1;
                        end else begin
                            if (|sel & head[drv] != 8'd95)
                                head[drv] <= head[drv] + 8'd1;
                            if (op[6:4] == 3'd1 | op[4])
                                track <= track + 8'd1;
                        end
                        cnt[0] <= 1'b1;
                        delay_ms <= op[1] ? (op[0] ? 8'd30 : 8'd20) : (op[0] ? 8'd12 : 8'd6);
                        after_delay <= S_STEP;
                        state <= S_DELAY;
                    end

                S_VERIFY:
                    if (op[2]) begin
                        after_table <= S_FIND;
                        state <= S_TABLE;
                    end else begin
                        state <= S_FINISH;
                    end

                /////////////////  SECTOR TABLE  /////////////////

                S_TABLE: begin
                    cnt <= 12'd0;
                    sub <= 2'd0;
                    tag_ok <= 2'd0;
                    tbl_side <= 1'b0;
                    if (fmt[drv] == FMT_NONE) begin
                        delay_ms <= 8'd100;
                        after_delay <= S_NOT_FOUND;
                        state <= S_DELAY;
                    end else if (tbl_ok[drv] & tbl_track[drv] == head[drv]) begin
                        state <= after_table;
                    end else begin
                        tbl_ok[drv] <= 1'b0;
                        tbl_cnt[drv] <= 7'd0;
                        e_head <= 1'b0;
                        e_no_data <= 1'b0;
                        e_double <= 1'b0;
                        acc <= 21'h2200;
                        byte_addr <= 21'd0;
                        byte_slot <= 1'b0;
                        after_byte <= S_JV3;
                        case (fmt[drv])
                            FMT_JV1: state <= S_JV1;
                            FMT_JV3: state <= S_BYTE_2;
                            default: state <= S_DMK_SIDE;
                        endcase
                    end
                end

                S_JV1:
                    if (cnt == 12'd10 | jv1_offset >= size[drv]) begin
                        state <= S_TABLE_END;
                    end else begin
                        cnt <= cnt + 12'd1;
                        // the directory has another mark
                        tbl_din <= {head[drv], cnt[7:0], 3'b000, head[drv] == 8'd17 ? 8'h60 : 8'h00, 12'd0, jv1_offset};
                        tbl_idx <= cnt[5:0];
                        tbl_we <= 1'b1;
                        tbl_cnt[drv] <= tbl_cnt[drv] + 7'd1;
                    end

                S_JV3: begin
                    sub <= sub + 2'd1;
                    state <= S_BYTE_2;
                    case (sub)
                        2'd0: e_track <= byte_q;
                        2'd1: e_sector <= byte_q;
                        default: begin
                            sub <= 2'd0;
                            e_flags <= byte_q;
                            e_head <= byte_q[4];
                            e_entry <= cnt;
                            e_offset <= acc;
                            state <= S_JV3_ENTRY;
                        end
                    endcase
                end

                S_JV3_ENTRY: begin
                    if (e_track != 8'hff & e_track == head[drv] & ~tbl_cnt[drv][6]) begin
                        tbl_din <= e_pack;
                        tbl_idx <= tbl_cnt[drv][5:0];
                        tbl_we <= 1'b1;
                        tbl_cnt[drv] <= tbl_cnt[drv] + 7'd1;
                    end
                    // free entries have the sizes in another order
                    acc <= acc + (21'd128 << (e_flags[1:0] ^ (&e_track ? 2'd2 : 2'd1)));
                    cnt <= cnt + 12'd1;
                    state <= cnt == JV3_ENTRIES - 12'd1 ? S_TABLE_END : S_BYTE_2;
                end

                S_DMK_SIDE: begin
                    base <= 21'd16 + dmk_track * dmk_len[drv];
                    ptr_addr <= 21'd16 + dmk_track * dmk_len[drv];
                    byte_addr <= 21'd16 + dmk_track * dmk_len[drv];
                    cnt <= 12'd0;
                    sub <= 2'd0;
                    byte_slot <= 1'b0;
                    after_byte <= S_DMK_PTR;
                    state <= head[drv] >= 8'd96 ? S_TABLE_END : S_BYTE_2;
                end

                // Up to 64 pointers to the ID marks
                S_DMK_PTR:
                    if (~sub[0]) begin
                        ptr_lo <= byte_q;
                        sub <= 2'd1;
                        state <= S_BYTE_2;
                    end else begin
                        sub <= 2'd0;
                        ptr_addr <= byte_addr;
                        if (dmk_ptr == 14'd0 | cnt[6] | base >= size[drv]) begin
                            tbl_side <= 1'b1;
                            state <= tbl_side | dmk_one_side[drv] ? S_TABLE_END : S_DMK_SIDE;
                        end else begin
                            e_flags <= {byte_q[7], 2'd0, tbl_side, 4'd0};
                            e_double <= ~byte_q[7] & ~dmk_one_byte[drv];
                            byte_addr <= base + dmk_ptr;
                            byte_slot <= 1'b1;
                            dam_cnt <= 6'd0;
                            after_byte <= S_DMK_ID;
                            state <= S_BYTE_2;
                        end
                    end

                // Mark, track, side, sector, size and CRC
                S_DMK_ID: begin
                    dam_cnt <= dam_cnt + 6'd1;
                    if (e_double)
                        byte_addr <= byte_addr + 21'd1;
                    case (dam_cnt)
                        6'd1: e_track <= byte_q;
                        6'd2: e_head <= byte_q[0];
                        6'd3: e_sector <= byte_q;
                        6'd4: e_flags[1:0] <= byte_q[1:0] ^ 2'd1;
                        6'd6: after_byte <= S_DMK_DAM;
                        default: ;
                    endcase
                    state <= S_BYTE_2;
                end

                S_DMK_DAM: begin
                    dam_cnt <= dam_cnt + 6'd1;
                    if (e_double)
                        byte_addr <= byte_addr + 21'd1;
                    e_offset <= byte_addr - 21'd1;
                    e_no_data <= 1'b0;
                    if (byte_q[7:2] == 6'b111110) begin
                        e_flags[6:5] <= {2{~byte_q[0]}};
                        state <= S_DMK_STORE;
                    end else if (dam_cnt == 6'd60) begin
                        e_no_data <= 1'b1;
                        state <= S_DMK_STORE;
                    end else begin
                        state <= S_BYTE_2;
                    end
                end

                S_DMK_STORE: begin
                    if (~tbl_cnt[drv][6]) begin
                        tbl_din <= e_pack;
                        tbl_idx <= tbl_cnt[drv][5:0];
                        tbl_we <= 1'b1;
                        tbl_cnt[drv] <= tbl_cnt[drv] + 7'd1;
                    end
                    cnt <= cnt + 12'd1;
                    byte_addr <= ptr_addr;
                    byte_slot <= 1'b0;
                    after_byte <= S_DMK_PTR;
                    state <= S_BYTE_2;
                end

                S_TABLE_END: begin
                    tbl_ok[drv] <= 1'b1;
                    tbl_track[drv] <= head[drv];
                    state <= after_table;
                end

                /////////////////  SEARCH  /////////////////

                S_FIND: begin
                    tries <= 6'd0;
                    // Read address goes on with the next sector of the track
                    tbl_idx <= is_address & {1'b0, ra_idx} + 7'd1 < tbl_cnt[drv] ? ra_idx + 6'd1 : 6'd0;
                    state <= tbl_cnt[drv] == 7'd0 ? S_FIND_2 : S_FIND_1;
                    if (tbl_cnt[drv] == 7'd0)
                        tries <= 6'd63;
                    sub <= 2'd0;
                end

                S_FIND_1: begin
                    sub <= 2'd1;
                    if (sub[0])
                        state <= S_FIND_2;
                end

                S_FIND_2: begin
                    sub <= 2'd0;
                    {e_track, e_sector, e_head, e_no_data, e_double, e_flags, e_entry, e_offset} <= tbl_q;
                    if (tbl_cnt[drv] != 7'd0 & q_flags[7] == dd & q_flags[4] == side &
                        (is_address | q_track == track) &
                        (~op[7] | is_address | (q_sector == sector & ~q_no_data & (~op[1] | q_head == op[3])))) begin
                        ra_idx <= tbl_idx;
                        if (~op[7]) begin
                            state <= S_FINISH;
                        end else if (is_address) begin
                            delay_ms <= 8'd8;
                            after_delay <= S_ADDRESS;
                            state <= S_DELAY;
                        end else begin
                            state <= S_SECTOR;
                        end
                    end else begin
                        tries <= tries + 6'd1;
                        tbl_idx <= {1'b0, tbl_idx} + 7'd1 >= tbl_cnt[drv] ? 6'd0 : tbl_idx + 6'd1;
                        state <= S_FIND_1;
                        if ({1'b0, tries} + 7'd1 >= tbl_cnt[drv]) begin
                            delay_ms <= 8'd100;
                            after_delay <= S_NOT_FOUND;
                            state <= S_DELAY;
                        end
                    end
                end

                S_NOT_FOUND: begin
                    if (op[7])
                        s_rnf <= 1'b1;
                    else
                        s_seek_err <= 1'b1;
                    state <= S_FINISH;
                end

                /////////////////  SECTORS  /////////////////

                S_SECTOR: begin
                    first_block <= e_offset[20:9];
                    blk <= 3'd0;
                    blk_last <= last_byte[11:9];
                    state <= S_LOAD;
                end

                // The whole sector before the first byte, the CPU does not wait between them
                S_LOAD:
                    if (blk > blk_last) begin
                        bptr <= {2'd0, e_offset[8:0]};
                        left <= 11'd128 << e_size;
                        crc <= dd ? 16'hcdb4 : 16'hffff;
                        w <= 3'd0;
                        state <= S_START;
                    end else begin
                        sd_slot <= blk[1:0];
                        sd_block <= first_block + {9'd0, blk};
                        blk <= blk + 3'd1;
                        after_sd <= S_LOAD;
                        state <= S_SD_REQ;
                    end

                // Data address mark
                S_START: begin
                    byte_timer <= byte_time;
                    slack <= 6'd0;
                    w <= w + 3'd1;
                    buf_addr <= bptr;
                    if (is_write) begin
                        buf_din <= new_dam;
                        if (is_dmk) begin
                            buf_we <= w < {1'b0, bstep};
                            buf_addr <= bptr + {8'd0, w};
                        end
                    end
                    if (w == 3'd3) begin
                        if (is_dmk) begin
                            bptr <= bptr + {9'd0, bstep};
                            crc <= crc_next(crc, is_write ? new_dam : buf_q);
                        end
                        buf_we <= 1'b0;
                        w <= 3'd0;
                        drq <= is_write;
                        if (~is_write)
                            s_type <= e_flags[5];
                        state <= is_write ? S_WRITE : S_READ;
                    end
                end

                S_READ: begin
                    buf_addr <= bptr;
                    if (~|byte_timer & ~data_busy) begin
                        byte_timer <= byte_time;
                        if (drq)
                            s_lost <= 1'b1;
                        if (left == 11'd0) begin
                            drq <= 1'b0;
                            w <= 3'd0;
                            state <= S_READ_CRC;
                        end else begin
                            data <= buf_q;
                            drq <= 1'b1;
                            crc <= crc_next(crc, buf_q);
                            bptr <= bptr + {9'd0, bstep};
                            left <= left - 11'd1;
                        end
                    end
                end

                S_READ_CRC: begin
                    w <= w + 3'd1;
                    buf_addr <= bptr;
                    if (~is_dmk) begin
                        s_crc <= e_flags[3];
                        state <= e_flags[3] ? S_FINISH : S_NEXT;
                    end else if (w == 3'd3) begin
                        crc <= crc_next(crc, buf_q);
                        bptr <= bptr + {9'd0, bstep};
                    end else if (w == 3'd7) begin
                        s_crc <= |crc_next(crc, buf_q);
                        state <= |crc_next(crc, buf_q) ? S_FINISH : S_NEXT;
                    end
                end

                S_WRITE: begin
                    if (|w) begin
                        // second copy of the byte
                        w <= 3'd0;
                        buf_addr <= buf_addr + 11'd1;
                        buf_we <= 1'b1;
                    end
                    if (~|byte_timer & ~data_busy) begin
                        byte_timer <= byte_time;
                        if (first_byte & (slack < write_gap | drq & ~&slack)) begin
                            slack <= slack + 6'd1;
                        end else if (first_byte & drq) begin
                            // nothing is written without the first byte
                            s_lost <= 1'b1;
                            state <= S_FINISH;
                        end else begin
                            if (drq)
                                s_lost <= 1'b1;
                            buf_addr <= bptr;
                            buf_din <= drq ? 8'd0 : data;
                            buf_we <= 1'b1;
                            w <= {2'd0, e_double};
                            crc <= crc_next(crc, drq ? 8'd0 : data);
                            bptr <= bptr + {9'd0, bstep};
                            left <= left - 11'd1;
                            drq <= left != 11'd1;
                            if (left == 11'd1) begin
                                cnt <= 12'd0;
                                state <= S_WRITE_CRC;
                            end
                        end
                    end
                end

                S_WRITE_CRC: begin
                    cnt <= cnt + 12'd1;
                    blk <= 3'd0;
                    if (cnt == 12'd0 & |w) begin
                        buf_addr <= buf_addr + 11'd1;
                        buf_we <= 1'b1;
                    end else if (is_dmk & cnt >= 12'd1 & cnt <= {10'd0, bstep} << 1) begin
                        buf_addr <= bptr;
                        bptr <= bptr + 11'd1;
                        buf_din <= cnt <= {10'd0, bstep} ? crc[15:8] : crc[7:0];
                        buf_we <= 1'b1;
                    end else if (cnt == 12'd6) begin
                        state <= S_FLUSH;
                    end
                end

                S_FLUSH:
                    if (blk > blk_last) begin
                        state <= S_FLAGS;
                    end else begin
                        sd_slot <= blk[1:0];
                        sd_block <= first_block + {9'd0, blk};
                        sd_write <= 1'b1;
                        blk <= blk + 3'd1;
                        after_sd <= S_FLUSH;
                        state <= S_SD_REQ;
                    end

                // The mark of a JV3 sector is in the header of the file
                S_FLAGS:
                    if (fmt[drv] == FMT_JV1 | e_flags == new_flags) begin
                        state <= S_NEXT;
                    end else begin
                        e_flags <= new_flags;
                        tbl_din <= {e_track, e_sector, e_head, e_no_data, e_double, new_flags, e_entry, e_offset};
                        tbl_we <= 1'b1;
                        sd_slot <= 2'd0;
                        acc <= {8'd0, e_entry, 1'b0} + {9'd0, e_entry} + 21'd2;
                        cnt <= 12'd0;
                        state <= is_dmk ? S_NEXT : S_FLAGS_1;
                    end

                S_FLAGS_1: begin
                    sd_block <= acc[20:9];
                    after_sd <= S_FLAGS_2;
                    state <= S_SD_REQ;
                end

                S_FLAGS_2: begin
                    cnt <= cnt + 12'd1;
                    buf_addr <= {2'd0, acc[8:0]};
                    buf_din <= e_flags;
                    buf_we <= cnt == 12'd0;
                    if (cnt == 12'd2) begin
                        sd_write <= 1'b1;
                        after_sd <= S_NEXT;
                        state <= S_SD_REQ;
                    end
                end

                S_NEXT:
                    if (op[4]) begin
                        sector <= sector + 8'd1;
                        state <= S_FIND;
                    end else begin
                        state <= S_FINISH;
                    end

                /////////////////  READ ADDRESS  /////////////////

                S_ADDRESS: begin
                    crc <= crc_next(dd ? 16'hcdb4 : 16'hffff, 8'hfe);
                    left <= 11'd0;
                    byte_timer <= byte_time;
                    sector <= e_track;
                    state <= S_ID_CRC;
                end

                S_ID_CRC:
                    if (~|byte_timer & ~data_busy) begin
                        byte_timer <= byte_time;
                        left <= left + 11'd1;
                        if (drq)
                            s_lost <= 1'b1;
                        drq <= 1'b1;
                        case (left[2:0])
                            3'd0, 3'd1, 3'd2, 3'd3: begin
                                data <= id_byte;
                                crc <= crc_next(crc, id_byte);
                            end
                            3'd4: data <= crc[15:8];
                            3'd5: data <= crc[7:0];
                            default: state <= S_FINISH;
                        endcase
                    end

                default:
                    state <= S_IDLE;
            endcase

            if (cancel & (state == S_IDLE))
                cancel <= 1'b0;
        end

        /////////////////  CPU ACCESS  /////////////////

        if (irq_index & index & ~old_index)
            intrq <= 1'b1;

        if (rd_end & rd_addr == 2'd0)
            intrq <= 1'b0;
        if (rd_end & rd_addr == 2'd3)
            drq <= 1'b0;

        if (wr_stb)
            case (addr)
                2'd0:
                    if (din[7:4] == 4'b1101) begin
                        status_type1 <= status_type1 | ~busy;
                        busy <= 1'b0;
                        drq <= 1'b0;
                        cmd_go <= 1'b0;
                        cancel <= state != S_IDLE;
                        intrq <= din[3];
                        irq_index <= din[2];
                    end else if (~busy) begin
                        cmd <= din;
                        cmd_go <= 1'b1;
                        busy <= 1'b1;
                        status_type1 <= ~din[7];
                        intrq <= 1'b0;
                        irq_index <= 1'b0;
                        drq <= 1'b0;
                        s_seek_err <= 1'b0;
                        s_rnf <= 1'b0;
                        s_crc <= 1'b0;
                        s_lost <= 1'b0;
                        s_type <= 1'b0;
                        s_wp <= 1'b0;
                    end
                2'd1: track <= din;
                2'd2: sector <= din;
                2'd3: begin
                    data <= din;
                    drq <= 1'b0;
                end
            endcase

        // The machine reset lets an image write end
        if (reset) begin
            cancel <= state != S_IDLE;
            cmd_go <= 1'b0;
            busy <= 1'b0;
            intrq <= 1'b0;
            irq_index <= 1'b0;
            drq <= 1'b0;
            status_type1 <= 1'b1;
            s_seek_err <= 1'b0;
            head_loaded <= 1'b0;
            track <= 8'd0;
            sector <= 8'd1;
            data <= 8'd0;
        end
        if (por) begin
            state <= S_IDLE;
            cancel <= 1'b0;
            detecting <= 1'b0;
            sd_rd <= 4'd0;
            sd_wr <= 4'd0;
            sd_loading <= 1'b0;
            sd_write <= 1'b0;
            tbl_ok <= 4'd0;
            wp <= 4'd0;
            ra_idx <= 6'd0;
            step_in <= 1'b0;
            for (i = 0; i < 4; i = i + 1) begin
                head[i] <= 8'd0;
                fmt[i] <= FMT_NONE;
            end
        end
    end

endmodule

module disk_ram #(
    parameter AW = 8,
    parameter DW = 8
) (
    input clk,

    input [AW-1:0] addr_a,
    input [DW-1:0] din_a,
    input we_a,
    output reg [DW-1:0] q_a,

    input [AW-1:0] addr_b,
    input [DW-1:0] din_b,
    input we_b,
    output reg [DW-1:0] q_b
);

    (* ramstyle = "M9K, no_rw_check" *) reg [DW-1:0] mem[2**AW];

    always @(posedge clk) begin
        if (we_a)
            mem[addr_a] <= din_a;
        q_a <= mem[addr_a];
    end

    always @(posedge clk) begin
        if (we_b)
            mem[addr_b] <= din_b;
        q_b <= mem[addr_b];
    end

endmodule
