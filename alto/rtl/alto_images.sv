// Disk images: copies them from the SD card to the SDRAM when they are
// mounted, and the changed blocks back to the card.

module alto_images(
    input clk,
    input reset,

    input [1:0] img_mounted,
    input [63:0] img_size,
    output reg [1:0] loaded,
    output loading,
    output unsaved,

    output reg [31:0] sd_lba,
    output reg [1:0] sd_rd,
    output reg [1:0] sd_wr,
    input sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_dout,
    input sd_dout_strobe,
    output [7:0] sd_din,

    // Words written by the disk controller
    input disk_wr,
    input disk_drive,
    input [20:0] disk_addr,

    // SDRAM
    output reg ram_req,
    output reg ram_we,
    output ram_drive,
    output [20:0] ram_addr,
    output [15:0] ram_din,
    input [15:0] ram_dout,
    input ram_ack
);

    // 4872 sectors of 267 words, the last block is not full
    localparam [63:0] SIZE_MIN = 64'd2601648;
    localparam [63:0] SIZE_MAX = 64'd2601984;
    localparam [12:0] LAST_BLOCK = 13'd5081;
    localparam [21:0] SAVE_DELAY = 22'd2400000;

    localparam [3:0] IDLE = 4'd0;
    localparam [3:0] LOAD_WAIT = 4'd1;
    localparam [3:0] LOAD_DATA = 4'd2;
    localparam [3:0] LOAD_LOW = 4'd3;
    localparam [3:0] LOAD_HIGH = 4'd4;
    localparam [3:0] LOAD_RAM = 4'd5;
    localparam [3:0] SCAN = 4'd6;
    localparam [3:0] SCAN_READ = 4'd7;
    localparam [3:0] SCAN_TEST = 4'd8;
    localparam [3:0] SAVE_RAM = 4'd9;
    localparam [3:0] SAVE_HIGH = 4'd10;
    localparam [3:0] SAVE_WAIT = 4'd11;
    localparam [3:0] SAVE_DATA = 4'd12;

    reg [3:0] state;
    reg drive;
    reg [12:0] block;
    reg [7:0] word;
    reg [1:0] load_req;
    reg [1:0] old_mounted;
    reg [1:0] changed;
    reg [21:0] save_timer;

    assign loading = |load_req | state == LOAD_WAIT | state == LOAD_DATA | state == LOAD_LOW |
                     state == LOAD_HIGH | state == LOAD_RAM;
    assign unsaved = |changed | state >= SCAN;

    /////////////////  BUFFER  ////////////////////////

    (* ramstyle = "no_rw_check" *) reg [7:0] buffer[512];
    reg [7:0] buffer_q;
    reg buffer_we;
    reg [8:0] buffer_wa;
    reg [7:0] buffer_d;
    wire [8:0] buffer_ra = state == SAVE_WAIT | state == SAVE_DATA ? sd_buff_addr : {word, state == LOAD_HIGH | state == LOAD_RAM};

    always @(posedge clk) begin
        if (buffer_we) buffer[buffer_wa] <= buffer_d;
        buffer_q <= buffer[buffer_ra];
    end
    assign sd_din = buffer_q;

    /////////////////  CHANGED BLOCKS  ////////////////

    (* ramstyle = "no_rw_check" *) reg dirty[16384];
    reg dirty_q;
    reg clear;
    reg mark;
    reg [13:0] mark_addr;

    always @(posedge clk) begin
        if (mark | clear) dirty[mark ? mark_addr : {drive, block}] <= mark;
        dirty_q <= dirty[{drive, block}];
    end

    integer i;

    /////////////////  COPY  //////////////////////////

    reg [7:0] low;
    assign ram_drive = drive;
    assign ram_addr = {block, word};
    assign ram_din = {buffer_q, low};

    wire [1:0] mount = img_mounted & ~old_mounted;
    wire size_ok = img_size >= SIZE_MIN & img_size <= SIZE_MAX;

    always @(posedge clk) begin
        old_mounted <= img_mounted;
        buffer_we <= 1'b0;
        mark <= disk_wr;
        mark_addr <= {disk_drive, disk_addr[20:8]};
        if (clear & ~mark) clear <= 1'b0;

        if (save_timer != 22'd0) save_timer <= save_timer - 22'd1;
        if (mark) begin
            if (~|changed) save_timer <= SAVE_DELAY;
            changed[mark_addr[13]] <= 1'b1;
        end

        case (state)
            IDLE: begin
                block <= 13'd0;
                word <= 8'd0;
                if (|load_req) begin
                    drive <= ~load_req[0];
                    load_req[~load_req[0]] <= 1'b0;
                    state <= LOAD_WAIT;
                end else if (|changed & save_timer == 22'd0) begin
                    drive <= ~changed[0];
                    changed[~changed[0]] <= mark & mark_addr[13] == ~changed[0];
                    state <= SCAN;
                end
            end

            LOAD_WAIT: begin
                sd_rd[drive] <= 1'b1;
                sd_lba <= {19'd0, block};
                if (sd_ack) begin
                    sd_rd <= 2'd0;
                    clear <= 1'b1;
                    state <= LOAD_DATA;
                end
            end
            LOAD_DATA: begin
                if (sd_dout_strobe) begin
                    buffer_we <= 1'b1;
                    buffer_wa <= sd_buff_addr;
                    buffer_d <= sd_dout;
                end
                if (~sd_ack) state <= LOAD_LOW;
            end
            LOAD_LOW: state <= LOAD_HIGH;
            LOAD_HIGH: begin
                low <= buffer_q;
                state <= LOAD_RAM;
            end
            LOAD_RAM: begin
                ram_req <= 1'b1;
                ram_we <= 1'b1;
                if (ram_ack) begin
                    ram_req <= 1'b0;
                    word <= word + 8'd1;
                    state <= LOAD_LOW;
                    if (word == 8'hFF) begin
                        block <= block + 13'd1;
                        state <= LOAD_WAIT;
                        if (block == LAST_BLOCK) begin
                            loaded[drive] <= 1'b1;
                            state <= IDLE;
                        end
                    end
                end
            end

            SCAN: state <= SCAN_READ;
            SCAN_READ: state <= SCAN_TEST;
            SCAN_TEST: begin
                word <= 8'd0;
                if (dirty_q) begin
                    clear <= 1'b1;
                    state <= SAVE_RAM;
                end else begin
                    block <= block + 13'd1;
                    state <= block == LAST_BLOCK ? IDLE : SCAN;
                end
            end
            SAVE_RAM: begin
                if (~clear) begin
                    ram_req <= 1'b1;
                    ram_we <= 1'b0;
                end
                if (ram_ack) begin
                    ram_req <= 1'b0;
                    buffer_we <= 1'b1;
                    buffer_wa <= {word, 1'b0};
                    buffer_d <= ram_dout[7:0];
                    state <= SAVE_HIGH;
                end
            end
            SAVE_HIGH: begin
                buffer_we <= 1'b1;
                buffer_wa <= {word, 1'b1};
                buffer_d <= ram_dout[15:8];
                word <= word + 8'd1;
                state <= word == 8'hFF ? SAVE_WAIT : SAVE_RAM;
            end
            SAVE_WAIT: begin
                sd_wr[drive] <= 1'b1;
                sd_lba <= {19'd0, block};
                if (sd_ack) begin
                    sd_wr <= 2'd0;
                    state <= SAVE_DATA;
                end
            end
            SAVE_DATA: begin
                if (~sd_ack) begin
                    block <= block + 13'd1;
                    state <= block == LAST_BLOCK ? IDLE : SCAN;
                end
            end
            default: state <= IDLE;
        endcase

        // A new image: nothing of the old one can be written to its file
        for (i = 0; i < 2; i = i + 1) begin
            if (mount[i]) begin
                loaded[i] <= 1'b0;
                load_req[i] <= size_ok;
                changed[i] <= 1'b0;
                if (drive == i[0] & state != IDLE) begin
                    sd_rd <= 2'd0;
                    sd_wr <= 2'd0;
                    ram_req <= 1'b0;
                    clear <= 1'b0;
                    state <= IDLE;
                end
            end
        end

        if (reset) begin
            state <= IDLE;
            loaded <= 2'd0;
            load_req <= 2'd0;
            changed <= 2'd0;
            sd_rd <= 2'd0;
            sd_wr <= 2'd0;
            ram_req <= 1'b0;
            clear <= 1'b0;
            save_timer <= 22'd0;
        end
    end

endmodule
