// The D88 images of the two floppy drives, a byte at a time for the uPD765. It has a cache of 16 blocks
// of 512 bytes, enough for the headers and the data of a track. What the computer writes goes to the SD
// card when the drives are quiet for some milliseconds, or when another block needs the place.

module d88_disks #(
    parameter CLK_HZ = 57_000_000
) (
    input clk,

    input [1:0] img_mounted,
    input [63:0] img_size,
    output reg [31:0] sd_lba,
    output reg [1:0] sd_rd,
    output reg [1:0] sd_wr,
    input sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_buff_dout,
    output [7:0] sd_buff_din,
    input sd_buff_wr,

    // rd or we for a clock, and then done
    input drive,
    input [19:0] addr,
    input rd,
    input we,
    input [7:0] d,
    output reg [7:0] q,
    output reg done,
    output reg [1:0] ready,
    output reg [1:0] protect
);

    localparam IDLE = 3'd0;
    localparam CHECK = 3'd1;
    localparam ACCESS = 3'd2;
    localparam FLUSH = 3'd3;
    localparam FILL = 3'd4;

    localparam QUIET = CLK_HZ/200; // 5 ms

    reg [2:0] state;
    reg [1:0] step;
    reg [1:0] new_disk;
    reg [1:0] old_mounted;
    reg asked;
    reg header; // reads the protection of a new disk
    reg unit;
    reg [19:0] a;
    reg write;
    reg [7:0] data;
    reg old_ack;
    reg stale; // the disk changed while its block was coming
    reg [18:0] quiet;
    reg [3:0] scan;

    // the block of each line of the cache: drive and number, without the bits of the line
    reg [7:0] tags[16];
    reg [15:0] valid;
    reg [15:0] dirty;
    reg [15:0] of_drive_1;
    reg [3:0] line;
    wire [7:0] tag = tags[line];
    wire hit = valid[a[12:9]] & tags[a[12:9]] == {unit, a[19:13]};
    wire [1:0] mount = img_mounted & ~old_mounted;

    initial begin
        state = IDLE;
        {sd_rd, sd_wr, new_disk, old_mounted, ready, protect} = 12'd0;
        {asked, header, old_ack, stale, done} = 5'd0;
        valid = 16'd0;
        dirty = 16'd0;
        quiet = 19'd0;
        scan = 4'd0;
    end

    /////////////////  CACHE  /////////////////

    (* ramstyle = "no_rw_check" *) reg [7:0] mem[8192];
    reg [7:0] mem_q;
    reg [7:0] sd_q;
    reg mem_wr;

    always @(posedge clk) begin
        if (mem_wr)
            mem[a[12:0]] <= data;
        mem_q <= mem[a[12:0]];
    end

    always @(posedge clk) begin
        if (sd_buff_wr & sd_ack & state == FILL)
            mem[{line, sd_buff_addr}] <= sd_buff_dout;
        sd_q <= mem[{line, sd_buff_addr}];
    end

    assign sd_buff_din = sd_q;

    /////////////////  CONTROL  /////////////////

    always @(posedge clk) begin
        old_mounted <= img_mounted;
        old_ack <= sd_ack;
        done <= 1'b0;
        mem_wr <= 1'b0;

        if (rd | we) begin
            asked <= 1'b1;
            quiet <= QUIET;
        end else if (quiet != 19'd0 & state == IDLE) begin
            quiet <= quiet - 19'd1;
        end

        case (state)
            IDLE: begin
                step <= 2'd0;
                header <= 1'b0;
                if (|new_disk) begin
                    unit <= ~new_disk[0];
                    a <= 20'h1a;
                    write <= 1'b0;
                    header <= 1'b1;
                    state <= CHECK;
                end else if (asked) begin
                    asked <= 1'b0;
                    unit <= drive;
                    a <= addr;
                    write <= we_kept;
                    data <= d_kept;
                    if (ready[drive]) begin
                        state <= CHECK;
                    end else begin
                        q <= 8'hff;
                        done <= 1'b1;
                    end
                end else if (quiet == 19'd0 & |dirty) begin
                    scan <= scan + 4'd1;
                    if (dirty[scan]) begin
                        line <= scan;
                        state <= FLUSH;
                    end
                end
            end

            CHECK: begin
                line <= a[12:9];
                step <= 2'd0;
                if (hit)
                    state <= ACCESS;
                else if (step == 2'd1)
                    state <= valid[line] & dirty[line] ? FLUSH : FILL;
                else
                    step <= 2'd1;
            end

            ACCESS: begin
                step <= step + 2'd1;
                if (step == 2'd0 & write & ~protect[unit]) begin
                    mem_wr <= 1'b1;
                    dirty[line] <= 1'b1;
                end
                if (step == 2'd2) begin
                    q <= mem_q;
                    state <= IDLE;
                    if (header) begin
                        new_disk[unit] <= 1'b0;
                        ready[unit] <= 1'b1;
                        protect[unit] <= |mem_q;
                    end else begin
                        done <= 1'b1;
                    end
                end
            end

            FLUSH: begin
                step <= 2'd0;
                if (step == 2'd0) begin
                    step <= 2'd1;
                    sd_lba <= {21'd0, tag[6:0], line};
                    sd_wr <= tag[7] ? 2'b10 : 2'b01;
                    dirty[line] <= 1'b0;
                end else begin
                    step <= 2'd1;
                    if (sd_ack)
                        sd_wr <= 2'd0;
                    if (old_ack & ~sd_ack) begin
                        step <= 2'd0;
                        state <= asked_now ? CHECK : IDLE;
                    end
                end
            end

            FILL: begin
                if (step == 2'd1) begin
                    if (sd_ack)
                        sd_rd <= 2'd0;
                    if (old_ack & ~sd_ack) begin
                        valid[line] <= ~stale;
                        step <= 2'd0;
                        state <= stale & ~header ? IDLE : CHECK;
                        if (stale & ~header)
                            done <= 1'b1;
                    end
                end else begin
                    step <= 2'd1;
                    stale <= 1'b0;
                    tags[line] <= {unit, a[19:13]};
                    of_drive_1[line] <= unit;
                    valid[line] <= 1'b0;
                    dirty[line] <= 1'b0;
                    sd_lba <= {21'd0, a[19:9]};
                    sd_rd <= unit ? 2'b10 : 2'b01;
                end
            end

            default: state <= IDLE;
        endcase

        // another disk: its blocks are not good any more
        if (mount[0]) begin
            {ready[0], new_disk[0]} <= {1'b0, |img_size & img_size < 64'h100000};
            valid <= valid & of_drive_1;
            dirty <= dirty & of_drive_1;
        end
        if (mount[1]) begin
            {ready[1], new_disk[1]} <= {1'b0, |img_size & img_size < 64'h100000};
            valid <= valid & ~of_drive_1;
            dirty <= dirty & ~of_drive_1;
        end
        if (mount[unit] & state != IDLE)
            stale <= 1'b1;
    end

    // the request, until it is served
    reg we_kept;
    reg [7:0] d_kept;
    reg serving;
    wire asked_now = serving;

    initial serving = 1'b0;

    always @(posedge clk) begin
        if (rd | we) begin
            we_kept <= we;
            d_kept <= d;
        end
        if (state == CHECK)
            serving <= 1'b1;
        else if (state == IDLE)
            serving <= 1'b0;
    end

endmodule
