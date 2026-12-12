// woz_floppy_controller.sv (3.5") + rtl/woz_track_sdram.sv against a mock user_io and
// SDRAM channels with random latencies, on a WOZ2 image made here (tracks 0-2, both
// sides, random bits) or read with +woz=<file> (tracks 0-2 are used).
// A drive model streams the selected side byte by byte (BYTE_CLKS clocks a byte, 224 on
// the IIgs) and checks each byte two clocks after its address, as flux_drive uses it.
// The first byte after a jump (track load, side change, seek) may come late: counted as
// misses, not errors. It then writes bytes on track 1 (both sides), stops the motor and
// checks the blocks written back to the image. A reset in the middle of a block transfer
// (the io controller finishes it anyway) and a step back to the cached track in the
// middle of a load over it check that the half-written buffer isn't played.
//   cd apple2gs/sim
//   iverilog -g2012 -o tb_woz -s tb_woz tb_woz.sv ../rtl/woz_track_sdram.sv \
//       ../woz_floppy_controller.sv ../Apple-IIgs_MiSTer/rtl/bram.sv
//   vvp -n tb_woz [+woz=file.woz] | grep -v WOZ
// (~6 minutes)
`timescale 1ns/1ps

module tb_woz;

parameter BYTE_CLKS = 56;
parameter TRK_BLOCKS = 19;
parameter TRK_BITS = 76000;          // 9500 bytes

localparam TRK_BYTES = (TRK_BITS + 7) / 8;
localparam NTRK = 6;                 // tracks 0-2, two sides
localparam IMG_MAX = 1536 * 1024;

reg clk_mem = 1'b0;
always #4.365 clk_mem = ~clk_mem;
reg clk = 1'b0;
reg [1:0] div = 2'd0;
always @(posedge clk_mem) begin
    div <= div + 2'd1;
    if (div == 2'd3)
        clk <= ~clk;
end

/////////////////  IMAGE  ////////////////////

reg [7:0] img [0:IMG_MAX-1];
integer img_size = 1536 + NTRK * TRK_BLOCKS * 512;
reg [7:0] expect_trk [0:NTRK-1][0:65535];
integer trk_start [0:NTRK-1];        // byte offset in the image
integer trk_len [0:NTRK-1];          // bytes
reg [1023:0] woz_file;
integer fd;

task put32(input integer a, input [31:0] v);
    begin
        img[a] = v[7:0];
        img[a+1] = v[15:8];
        img[a+2] = v[23:16];
        img[a+3] = v[31:24];
    end
endtask

task put_id(input integer a, input [31:0] id);
    begin
        img[a] = id[31:24];
        img[a+1] = id[23:16];
        img[a+2] = id[15:8];
        img[a+3] = id[7:0];
    end
endtask

integer i;
integer t;
initial begin
    for (i = 0; i < IMG_MAX; i = i + 1)
        img[i] = 8'd0;
    if ($value$plusargs("woz=%s", woz_file)) begin
        // a real image (WOZ2, Applesauce layout: TMAP at 88, TRKS at 256)
        fd = $fopen(woz_file, "rb");
        img_size = $fread(img, fd);
        $fclose(fd);
        $display("%0s: %0d bytes", woz_file, img_size);
    end else begin
    put_id(0, "WOZ2");
    put32(4, 32'h0A0D0AFF);
    put_id(12, "INFO");
    put32(16, 60);
    img[20] = 8'd2;                  // version
    img[21] = 8'd2;                  // 3.5"
    img[22] = 8'd0;                  // not write protected
    img[57] = 8'd2;                  // sides
    img[59] = 8'd16;                 // bit timing
    put_id(80, "TMAP");
    put32(84, 160);
    for (i = 0; i < 160; i = i + 1)
        img[88 + i] = i < NTRK ? i : 8'hFF;
    put_id(248, "TRKS");
    put32(252, 1280 + NTRK * TRK_BLOCKS * 512);
    for (t = 0; t < NTRK; t = t + 1) begin
        img[256 + t*8] = 3 + t * TRK_BLOCKS;
        img[256 + t*8 + 1] = 0;
        img[256 + t*8 + 2] = TRK_BLOCKS;
        img[256 + t*8 + 3] = 0;
        put32(256 + t*8 + 4, TRK_BITS);
        for (i = 0; i < TRK_BLOCKS * 512; i = i + 1)
            img[(3 + t*TRK_BLOCKS)*512 + i] = $random;
    end
    end
    for (t = 0; t < NTRK; t = t + 1) begin
        i = img[88 + t];
        trk_start[t] = {img[256 + i*8 + 1], img[256 + i*8]} * 512;
        trk_len[t] = ({img[256 + i*8 + 7], img[256 + i*8 + 6], img[256 + i*8 + 5], img[256 + i*8 + 4]} + 7) / 8;
        for (i = 0; i < trk_len[t]; i = i + 1)
            expect_trk[t][i] = img[trk_start[t] + i];
        $display("track %0d side %0d: %0d bytes at %0d", t / 2, t % 2, trk_len[t], trk_start[t]);
    end
end

/////////////////  MOCK USER_IO  ////////////////////

wire [31:0] sd_lba;
wire sd_rd;
wire sd_wr_ctrl;
wire sd_wr = sd_wr_ctrl & save_ready;
reg sd_ack = 1'b0;
reg [8:0] sd_buff_addr = 9'd0;
reg [7:0] sd_buff_dout;
reg sd_buff_wr = 1'b0;
wire [7:0] sd_buff_din;
integer blocks_rd = 0;
integer blocks_wr = 0;

task wait_clks(input integer n);
    integer k;
    begin
        for (k = 0; k < n; k = k + 1)
            @(posedge clk);
    end
endtask

integer k;
integer lba;
reg is_wr;
reg committed = 1'b0;                // polled, the SD read has started
initial begin
    forever begin
        @(posedge clk);
        if (sd_rd | sd_wr) begin
            // the io controller polls, then answers
            wait_clks(20 + {$random} % 300);
            lba = sd_lba;
            is_wr = sd_wr;
            if (!(sd_rd | sd_wr)) begin
                // request withdrawn before the poll
            end else begin
                sd_buff_addr <= 9'd0;
                // the firmware reads the sector from the SD card, then acks
                committed = 1'b1;
                wait_clks(700 + {$random} % 3000);
                committed = 1'b0;
                sd_ack <= 1'b1;
                for (k = 0; k < 512; k = k + 1) begin
                    wait_clks(3 + {$random} % 6);
                    if (is_wr) begin
                        if (lba * 512 + k < img_size)
                            img[lba * 512 + k] = sd_buff_din;
                        if (k != 511)
                            sd_buff_addr <= sd_buff_addr + 9'd1;
                    end else begin
                        sd_buff_dout <= lba * 512 + k < img_size ? img[lba * 512 + k] : 8'd0;
                        sd_buff_wr <= 1'b1;
                        @(posedge clk);
                        sd_buff_wr <= 1'b0;
                        if (k != 511)
                            sd_buff_addr <= sd_buff_addr + 9'd1;
                    end
                end
                wait_clks(5);
                sd_ack <= 1'b0;
                sd_buff_addr <= 9'd0;
                if (is_wr)
                    blocks_wr = blocks_wr + 1;
                else
                    blocks_rd = blocks_rd + 1;
                wait_clks(2);
            end
        end
    end
end

/////////////////  MOCK SDRAM  ////////////////////

reg [7:0] sdram [0:131071];
wire wr_req;
reg wr_ack = 1'b0;
wire [24:1] wr_addr;
wire wr_l;
wire wr_h;
wire [15:0] wr_din;
wire rd_req;
reg rd_ack = 1'b0;
wire [24:1] rd_addr;
reg [127:0] rd_line;
integer j;

initial begin
    forever begin
        @(posedge clk_mem);
        if (rd_req != rd_ack) begin
            repeat (19 + {$random} % 40) @(posedge clk_mem);
            if (rd_addr[24:18] != 7'b0010000) begin
                $display("ERROR: line read outside the track area %h", rd_addr);
                $finish;
            end
            for (j = 0; j < 16; j = j + 1)
                rd_line[j*8 +: 8] <= sdram[{rd_addr[17:4], 4'd0} + j];
            rd_ack <= rd_req;
        end else if (wr_req != wr_ack) begin
            repeat (9 + {$random} % 30) @(posedge clk_mem);
            if (wr_addr[24:18] != 7'b0010000) begin
                $display("ERROR: write outside the track area %h", wr_addr);
                $finish;
            end
            if (wr_l)
                sdram[{wr_addr[17:1], 1'b0}] <= wr_din[7:0];
            if (wr_h)
                sdram[{wr_addr[17:1], 1'b1}] <= wr_din[15:8];
            wr_ack <= wr_req;
        end
    end
end

// line reads start once per native CPU cycle (5 clocks)
reg [2:0] slot_cnt = 3'd0;
always @(posedge clk)
    slot_cnt <= slot_cnt == 3'd4 ? 3'd0 : slot_cnt + 3'd1;

/////////////////  DUT  ////////////////////


reg reset = 1'b1;
reg mounted = 1'b0;
reg [7:0] track_id = 8'd0;
reg stable_side = 1'b0;
reg active = 1'b0;
reg [15:0] bit_addr = 16'd0;
reg bit_we = 1'b0;
reg [15:0] bit_wr_addr;
reg [7:0] bit_data_in;

wire [7:0] bit_data;
wire [31:0] bit_count;
wire data_valid;
wire is_flux;
wire [31:0] flux_size;
wire bit_we_mapped;
wire [15:0] load_addr;
wire load_side;
wire [7:0] load_data;
wire load_we;
wire save;
wire save_side;
wire [6:0] save_blk;
wire [7:0] save_q;
wire save_ready;

woz_floppy_controller #(
    .IS_35_INCH(1))
ctrl(
    .clk(clk),
    .reset(reset),
    .sd_lba(sd_lba),
    .sd_rd(sd_rd),
    .sd_wr(sd_wr_ctrl),
    .sd_ack(sd_ack),
    .sd_buff_addr(sd_buff_addr),
    .sd_buff_blk(5'd0),
    .sd_blk_cnt(),
    .sd_buff_dout(sd_buff_dout),
    .sd_buff_din(sd_buff_din),
    .sd_buff_wr(sd_buff_wr),
    .img_mounted(mounted),
    .img_readonly(1'b0),
    .img_size(64'(img_size)),
    .track_id(track_id),
    .ready(),
    .disk_mounted(),
    .busy(),
    .active(active),
    .bit_count(bit_count),
    .bit_addr(bit_addr),
    .stable_side(stable_side),
    .bit_data_in(bit_data_in),
    .bit_we(bit_we),
    .bit_wr_addr(bit_wr_addr),
    .bit_we_mapped(bit_we_mapped),
    .ram_load_addr(load_addr),
    .ram_load_side(load_side),
    .ram_load_data(load_data),
    .ram_load_we(load_we),
    .ram_save(save),
    .ram_save_side(save_side),
    .ram_save_blk(save_blk),
    .ram_save_q(save_q),
    .track_load_complete(),
    .is_flux_track(is_flux),
    .flux_data_size(flux_size),
    .flux_total_ticks(),
    .track_data_valid(data_valid),
    .disk_type_mismatch(),
    .disk_write_protected(),
    .optimal_bit_timing(),
    .dbg_load_sum(),
    .dbg_load_bytes(),
    .dbg_load_blocks()
);

wire [31:0] bit_bytes = (bit_count + 32'd7) >> 3;
wire [15:0] last_byte = is_flux ? flux_size[15:0] - 16'd1 : bit_bytes[15:0] - 16'd1;

woz_track_sdram track_ram(
    .clk(clk),
    .flush(reset),
    .rd_addr(bit_addr),
    .rd_side(stable_side),
    .rd_q(bit_data),
    .wr_we(bit_we_mapped),
    .wr_addr(bit_wr_addr),
    .wr_side(track_id[0]),
    .wr_data(bit_data_in),
    .last_byte(last_byte),
    .rd_slot(slot_cnt == 3'd0),
    .ld_we(load_we),
    .ld_addr(load_addr),
    .ld_side(load_side),
    .ld_data(load_data),
    .sv_active(save),
    .sv_side(save_side),
    .sv_blk(save_blk),
    .sv_addr(sd_buff_addr),
    .sv_q(save_q),
    .sv_ready(save_ready),
    .mem_wr_req(wr_req),
    .mem_wr_busy(wr_req != wr_ack),
    .mem_wr_addr(wr_addr),
    .mem_wr_l(wr_l),
    .mem_wr_h(wr_h),
    .mem_wr_din(wr_din),
    .mem_rd_req(rd_req),
    .mem_rd_ack(rd_ack),
    .mem_rd_addr(rd_addr),
    .mem_rd_line(rd_line)
);

// save path trace
reg save_d = 1'b0;
reg save_ready_d = 1'b0;
reg sd_wr_ctrl_d = 1'b0;
always @(posedge clk) begin
    save_d <= save;
    save_ready_d <= save_ready;
    sd_wr_ctrl_d <= sd_wr_ctrl;
    if (save != save_d)
        $display("%0t: save %0d side %0d", $time, save, save_side);
    if (sd_wr_ctrl & ~sd_wr_ctrl_d)
        $display("%0t: sd_wr blk %0d lba %0d ready %0d", $time, save_blk, sd_lba, save_ready);
    if (save_ready & ~save_ready_d)
        $display("%0t: staged blk %0d", $time, save_blk);
end

/////////////////  DRIVE  ////////////////////

integer checks = 0;
integer errors = 0;
integer misses = 0;
reg jumped = 1'b1;
reg writing = 1'b0;
integer wr_count = 0;

function integer tidx(input [7:0] tid);
    tidx = tid;                      // TMAP index = track_id here
endfunction

// stream the selected side; the side and track change at random byte boundaries
task stream(input integer nbytes);
    integer n;
    reg [7:0] exp;
    begin
        for (n = 0; n < nbytes; n = n + 1) begin
            @(posedge clk);
            bit_addr <= bit_addr + 16'd1 >= trk_len[track_id] ? 16'd0 : bit_addr + 16'd1;
            if (bit_addr + 16'd1 >= trk_len[track_id])
                jumped = 1'b1;
            @(posedge clk);
            @(posedge clk);
            // flux_drive uses the byte here, two clocks after the address
            if (data_valid && ctrl.state == 3) begin
                exp = expect_trk[tidx(track_id)][bit_addr];
                checks = checks + 1;
                if (bit_data !== exp) begin
                    if (jumped)
                        misses = misses + 1;
                    else begin
                        errors = errors + 1;
                        if (errors < 10)
                            $display("ERROR: track %0d byte %0d read %h expected %h", track_id, bit_addr, bit_data, exp);
                    end
                end
                jumped = 1'b0;
                if (writing && bit_addr[3:0] == 4'd7) begin
                    // read-modify-write one clock later, as flux_drive
                    @(posedge clk);
                    bit_wr_addr <= bit_addr;
                    bit_data_in <= bit_data ^ 8'h5A;
                    bit_we <= 1'b1;
                    expect_trk[tidx(track_id)][bit_addr] = bit_data ^ 8'h5A;
                    wr_count = wr_count + 1;
                    @(posedge clk);
                    bit_we <= 1'b0;
                end
            end else
                jumped = 1'b1;
            wait_clks(BYTE_CLKS - 4);
        end
    end
endtask

// keep the disk turning until both sides of the track are loaded
task stream_loaded(input [6:0] trk);
    integer tries;
    begin
        tries = 0;
        while (!(ctrl.state == 3 && ctrl.current_track_id_side0 == {trk, 1'b0} &&
                 ctrl.current_track_id_side1 == {trk, 1'b1})) begin
            stream(64);
            tries = tries + 1;
            if (tries == 2000) begin
                $display("ERROR: track %0d never loaded", trk);
                $display("FAIL");
                $finish;
            end
        end
        $display("%0t: track %0d loaded", $time, trk);
    end
endtask

task select(input [6:0] trk, input side);
    begin
        @(posedge clk);
        track_id <= {trk, side};
        stable_side <= side;
        jumped = 1'b1;
    end
endtask

integer errs_img;
initial begin
    wait_clks(20);
    reset <= 1'b0;
    wait_clks(20);
    mounted <= 1'b1;
    active <= 1'b1;
    select(0, 0);
    stream_loaded(0);
    stream(TRK_BYTES + 100);
    $display("track 0 side 0: checks %0d errors %0d misses %0d", checks, errors, misses);
    select(0, 1);
    stream(TRK_BYTES + 100);
    $display("track 0 side 1: checks %0d errors %0d misses %0d", checks, errors, misses);
    // SEL toggling as in status reads
    repeat (20) begin
        select(0, {$random} % 2);
        stream(50 + {$random} % 300);
    end
    $display("side toggles: checks %0d errors %0d misses %0d", checks, errors, misses);
    // reset in the middle of a block transfer: the io controller finishes it anyway
    select(2, 0);
    while (!(ctrl.state == 5 && committed && ctrl.blocks_processed >= 3))
        @(posedge clk);
    reset <= 1'b1;
    wait_clks(20);
    reset <= 1'b0;
    stream_loaded(2);
    stream(TRK_BYTES + 100);
    $display("reset during a transfer: checks %0d errors %0d misses %0d", checks, errors, misses);
    select(0, 0);
    stream_loaded(0);
    // step to track 2 and back to 0 while track 2 is half loaded over track 0
    select(2, 0);
    while (!(ctrl.state == 5 && ctrl.blocks_processed >= TRK_BLOCKS / 2))
        stream(16);
    select(0, 0);
    stream_loaded(0);
    stream(TRK_BYTES + 100);
    $display("step back during a load: checks %0d errors %0d misses %0d", checks, errors, misses);
    // seek to track 1, write both sides
    select(1, 0);
    stream_loaded(1);
    writing = 1'b1;
    stream(TRK_BYTES);
    select(1, 1);
    stream(TRK_BYTES / 2);
    writing = 1'b0;
    stream(TRK_BYTES);
    $display("track 1 written (%0d bytes): checks %0d errors %0d misses %0d", wr_count, checks, errors, misses);
    // motor off: the controller writes the dirty sides back
    active <= 1'b0;
    wait_clks(100);
    wait (ctrl.state == 3);
    $display("saved: blocks read %0d written %0d", blocks_rd, blocks_wr);
    errs_img = 0;
    for (t = 0; t < NTRK; t = t + 1)
        for (i = 0; i < trk_len[t]; i = i + 1)
            if (img[trk_start[t] + i] !== expect_trk[t][i]) begin
                errs_img = errs_img + 1;
                if (errs_img < 10)
                    $display("ERROR: image track %0d byte %0d is %h expected %h", t, i,
                             img[trk_start[t] + i], expect_trk[t][i]);
            end
    $display("image errors %0d", errs_img);
    // reload track 1 from the image and read it back
    active <= 1'b1;
    select(2, 0);
    stream_loaded(2);
    select(1, 1);
    stream_loaded(1);
    stream(TRK_BYTES + 100);
    select(1, 0);
    stream(TRK_BYTES + 100);
    $display("track 1 reloaded: checks %0d errors %0d misses %0d", checks, errors, misses);
    $display("%s", errors == 0 && errs_img == 0 && wr_count > 0 && blocks_wr == (trk_len[2] + 511) / 512 + (trk_len[3] + 511) / 512 ? "PASS" : "FAIL");
    $finish;
end

endmodule
