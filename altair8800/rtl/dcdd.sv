// MITS 88-DCDD floppy controller with four Pertec FD-400 drives. The disks have 77 tracks of 32
// hard sectors with 137 bytes; the CPU moves the head and takes each byte as it passes.
// Figures from the manual, "Altair Disk Controller I/O Information" (pages 133 to 136).
//
// The image is read by tracks while the head settles, and written as soon as a sector ends.

module dcdd #(
    parameter CLK_MHZ = 36
) (
    input clk,
    input por,
    input reset,

    // CPU, ports 08h to 0Ah
    input [1:0] addr,
    input [7:0] din,
    input rd,
    input wr,
    output reg [7:0] dout,
    input inte,
    output irq,

    input write_protect,
    input [3:0] img_mounted,
    input [31:0] img_size,

    output [31:0] sd_lba,
    output reg [3:0] sd_rd,
    output reg [3:0] sd_wr,
    input sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_buff_dout,
    output [7:0] sd_buff_din,
    input sd_buff_wr,

    // for the sounds
    output reg [3:0] mounted,
    output [3:0] loaded,
    output [27:0] tracks
);

    localparam SECTOR_US = 13'd5208; // 360 rpm
    localparam SECTOR_TRUE_US = 13'd30;
    localparam WRITE_US = 13'd280;
    localparam READ_US = 13'd344; // the sync byte, written at 280 us, has passed
    localparam SECTOR_LEN = 8'd137;
    localparam LAST_TRACK = 7'd76;

    /////////////////  TIME  /////////////////

    reg [5:0] clk_cnt;
    reg [12:0] pos; // in the sector
    reg [4:0] sector;
    wire us = clk_cnt == CLK_MHZ - 1;
    wire last_us = pos == SECTOR_US - 13'd1;

    always @(posedge clk)
        if (por) begin
            clk_cnt <= 6'd0;
            pos <= 13'd0;
            sector <= 5'd0;
        end else begin
            clk_cnt <= us ? 6'd0 : clk_cnt + 6'd1;
            if (us) begin
                pos <= last_us ? 13'd0 : pos + 13'd1;
                if (last_us)
                    sector <= sector + 5'd1;
            end
        end

    /////////////////  DRIVES  /////////////////

    reg enabled;
    reg [1:0] drive;
    reg [6:0] track[4];
    reg head; // down, in the selected drive
    reg unload; // when the write ends
    reg int_on;
    reg [16:0] settle; // us until the head reads
    reg [16:0] no_move; // us until it can move again
    reg [16:0] step_us; // since the last step
    reg writing;
    reg [9:0] trim;

    assign tracks = {track[3], track[2], track[1], track[0]};
    assign loaded = head ? 4'd1 << drive : 4'd0;

    wire online = enabled & mounted[drive];
    wire head_ok = online & head & ~|settle & buf_ok;
    wire step_ok = step_us >= 17'd31_000 | (step_us >= 17'd10_000 & step_us < 17'd11_000);
    wire move_ok = online & step_ok & ~|no_move & ~writing & ~|trim;
    wire sector_true = head_ok & pos < SECTOR_TRUE_US;

    reg old_rd;
    reg old_wr;
    wire wr_stb = wr & ~old_wr;
    wire rd_end = ~rd & old_rd;
    reg [1:0] rd_addr;

    reg enwd;
    reg nrda;
    reg [7:0] rd_data;

    // Flags are true at 0
    always @(posedge clk)
        case (addr)
            2'd0: dout <= ~online ? 8'hff : {~nrda, |track[drive], ~inte, 2'b00, ~head_ok, ~move_ok, ~enwd};
            2'd1: dout <= ~head_ok ? 8'hff : {2'b11, sector, ~sector_true};
            2'd2: dout <= rd_data;
            default: dout <= 8'hff;
        endcase

    assign irq = int_on & sector_true;

    /////////////////  TRACK BUFFER  /////////////////

    // Ten blocks of the image have any track
    reg buf_ok_r;
    reg [1:0] buf_drive;
    reg [6:0] buf_track;
    reg [9:0] dirty;
    reg [3:0] block;

    wire [18:0] track_pos = buf_track * 13'd4384;
    wire buf_ok = buf_ok_r & buf_drive == drive & buf_track == track[drive];
    assign sd_lba = {22'd0, track_pos[18:9]} + {28'd0, block};

    wire [12:0] sector_base = {4'd0, track_pos[8:0]} + {1'b0, sector, 7'd0} + {5'd0, sector, 3'd0} + {8'd0, sector};
    reg [7:0] idx;
    wire [12:0] buf_addr = sector_base + {5'd0, idx};

    reg [7:0] wr_data;
    reg buf_we;
    wire [7:0] buf_q;

    dcdd_ram buffer(
        .clk(clk),

        .addr_a({block, sd_buff_addr}),
        .din_a(sd_buff_dout),
        .we_a(sd_buff_wr & sd_ack & loading),
        .q_a(sd_buff_din),

        .addr_b(buf_addr),
        .din_b(wr_data),
        .we_b(buf_we),
        .q_b(buf_q)
    );

    /////////////////  IMAGE  /////////////////

    localparam S_IDLE = 2'd0;
    localparam S_REQUEST = 2'd1;
    localparam S_TRANSFER = 2'd2;

    reg [1:0] state;
    reg loading;
    reg [3:0] old_mounted;
    reg written; // a sector has ended, its blocks have to be saved
    reg [12:0] written_from;
    reg [12:0] written_to;

    integer i;
    always @(posedge clk) begin
        old_mounted <= img_mounted;

        case (state)
            S_IDLE:
                if (|dirty) begin
                    block <= dirty[0] ? 4'd0 : dirty[1] ? 4'd1 : dirty[2] ? 4'd2 : dirty[3] ? 4'd3 : dirty[4] ? 4'd4 :
                        dirty[5] ? 4'd5 : dirty[6] ? 4'd6 : dirty[7] ? 4'd7 : dirty[8] ? 4'd8 : 4'd9;
                    loading <= 1'b0;
                    state <= S_REQUEST;
                end else if (online & head & ~buf_ok & ~writing & ~written) begin
                    buf_ok_r <= 1'b0;
                    buf_drive <= drive;
                    buf_track <= track[drive];
                    block <= 4'd0;
                    loading <= 1'b1;
                    state <= S_REQUEST;
                end

            // sd_lba is ready one clock after the track
            S_REQUEST:
                if (~sd_ack) begin
                    if (loading)
                        sd_rd[buf_drive] <= 1'b1;
                    else
                        sd_wr[buf_drive] <= 1'b1;
                    if (~loading)
                        dirty[block] <= 1'b0;
                    state <= S_TRANSFER;
                end

            S_TRANSFER:
                if (sd_ack) begin
                    sd_rd <= 4'd0;
                    sd_wr <= 4'd0;
                end else if (~|{sd_rd, sd_wr}) begin
                    if (~loading) begin
                        state <= S_IDLE;
                    end else if (block == 4'd9) begin
                        buf_ok_r <= 1'b1;
                        state <= S_IDLE;
                    end else begin
                        block <= block + 4'd1;
                        state <= S_REQUEST;
                    end
                end

            default:
                state <= S_IDLE;
        endcase

        if (written)
            for (i = 0; i < 10; i = i + 1)
                if (i >= written_from[12:9] & i <= written_to[12:9])
                    dirty[i] <= 1'b1;

        for (i = 0; i < 4; i = i + 1)
            if (img_mounted[i] & ~old_mounted[i]) begin
                mounted[i] <= |img_size;
                if (buf_drive == i) begin
                    // what was there belongs to the former disk
                    buf_ok_r <= 1'b0;
                    dirty <= 10'd0;
                    sd_rd <= 4'd0;
                    sd_wr <= 4'd0;
                    state <= S_IDLE;
                end
            end

        if (por) begin
            state <= S_IDLE;
            mounted <= 4'd0;
            buf_ok_r <= 1'b0;
            buf_drive <= 2'd0;
            buf_track <= 7'd0;
            dirty <= 10'd0;
            loading <= 1'b0;
            sd_rd <= 4'd0;
            sd_wr <= 4'd0;
        end
    end

    /////////////////  READ AND WRITE  /////////////////

    reg started; // the first byte has been asked
    wire [12:0] read_pos = pos - READ_US;
    wire [12:0] write_pos = pos - WRITE_US;
    wire read_byte = pos >= READ_US & ~|read_pos[4:0];
    wire write_byte = pos >= WRITE_US & ~|write_pos[4:0];

    always @(posedge clk) begin
        old_rd <= rd;
        old_wr <= wr;
        if (rd)
            rd_addr <= addr;
        buf_we <= 1'b0;
        written <= 1'b0;
        if (buf_we)
            idx <= idx + 8'd1;

        if (us) begin
            if (|settle)
                settle <= settle - 17'd1;
            if (|no_move)
                no_move <= no_move - 17'd1;
            if (|trim)
                trim <= trim - 10'd1;
            if (step_us < 17'd31_000)
                step_us <= step_us + 17'd1;

            if (writing) begin
                // each byte is written 32 us after it is asked, the last one until the end
                if (write_byte) begin
                    started <= 1'b1;
                    enwd <= 1'b1;
                    buf_we <= started & idx < SECTOR_LEN;
                end
            end else if (read_byte & head_ok) begin
                rd_data <= idx < SECTOR_LEN ? buf_q : 8'd0;
                nrda <= 1'b1;
                if (idx < SECTOR_LEN)
                    idx <= idx + 8'd1;
            end

            if (last_us) begin
                idx <= 8'd0;
                nrda <= 1'b0;
                enwd <= 1'b0;
                if (writing) begin
                    writing <= 1'b0;
                    trim <= 10'd475;
                    written <= |idx;
                    written_from <= sector_base;
                    written_to <= buf_addr - 13'd1;
                end
            end
        end

        if (unload & ~writing & ~|trim) begin
            unload <= 1'b0;
            head <= 1'b0;
        end

        if (rd_end & rd_addr == 2'd2)
            nrda <= 1'b0;

        if (wr_stb)
            case (addr)
                2'd0: begin
                    enabled <= ~din[7];
                    if (din[7]) begin
                        unload <= head;
                        int_on <= 1'b0;
                    end else if (din[1:0] != drive | |din[3:2]) begin
                        // the other drive has its head up
                        head <= 1'b0;
                        unload <= 1'b0;
                        drive <= din[1:0];
                        enabled <= ~|din[3:2];
                    end
                end

                2'd1:
                    if (online) begin
                        if ((din[0] & track[drive] != LAST_TRACK) | (din[1] & |track[drive]))
                            track[drive] <= din[0] ? track[drive] + 7'd1 : track[drive] - 7'd1;
                        if (|din[1:0]) begin
                            step_us <= 17'd0;
                            if (head)
                                settle <= 17'd40_000;
                        end
                        if (din[2]) begin
                            unload <= 1'b0;
                            if (~head) begin
                                head <= 1'b1;
                                settle <= 17'd40_000;
                                no_move <= 17'd40_000;
                            end
                        end else if (din[3]) begin
                            unload <= 1'b1;
                        end
                        if (din[4])
                            int_on <= 1'b1;
                        if (din[5])
                            int_on <= 1'b0;
                        if (din[7] & head_ok & ~write_protect) begin
                            writing <= 1'b1;
                            started <= 1'b0;
                            idx <= 8'd0;
                        end
                    end

                2'd2: begin
                    wr_data <= din;
                    enwd <= 1'b0;
                end

                default: ;
            endcase

        if (reset) begin
            enabled <= 1'b0;
            drive <= 2'd0;
            head <= 1'b0;
            unload <= 1'b0;
            int_on <= 1'b0;
            writing <= 1'b0;
            enwd <= 1'b0;
            nrda <= 1'b0;
            settle <= 17'd0;
            no_move <= 17'd0;
            trim <= 10'd0;
            step_us <= 17'd31_000;
        end
        if (por) begin
            track[0] <= 7'd0;
            track[1] <= 7'd0;
            track[2] <= 7'd0;
            track[3] <= 7'd0;
        end
    end

endmodule

module dcdd_ram(
    input clk,

    input [12:0] addr_a,
    input [7:0] din_a,
    input we_a,
    output reg [7:0] q_a,

    input [12:0] addr_b,
    input [7:0] din_b,
    input we_b,
    output reg [7:0] q_b
);

    (* ramstyle = "M9K, no_rw_check" *) reg [7:0] mem[5120];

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
