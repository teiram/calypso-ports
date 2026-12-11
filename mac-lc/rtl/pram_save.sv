// Keeps the Egret's 256 bytes of PRAM in the first sector of a mounted image: loaded
// when the image is mounted, saved when the PRAM has changed (every 30 s and on a
// machine reset), or zeroed on request.

module pram_save #(
    parameter CLK_HZ = 32_500_000
) (
    input clk,
    input reset,

    input machine_reset,
    input clear,
    output reg restart,

    // block device, 16-bit words
    input img_mounted,
    input img_present,
    output reg sd_rd,
    output reg sd_wr,
    input sd_ack,
    input [7:0] sd_buff_addr,
    input [15:0] sd_buff_dout,
    output [15:0] sd_buff_din,
    input sd_buff_wr,

    // Egret
    output reg load_wr,
    output reg [7:0] load_addr,
    output [7:0] load_data,
    output reg [7:0] save_addr,
    input [7:0] save_data,
    input pram_wr,
    output reg ready
);

    localparam S_IDLE = 4'd0;
    localparam S_LOAD_REQ = 4'd1;
    localparam S_LOAD_RETRY = 4'd2;
    localparam S_LOAD_DATA = 4'd3;
    localparam S_LOAD_COPY = 4'd4;
    localparam S_SAVE_FILL = 4'd5;
    localparam S_SAVE_REQ = 4'd6;
    localparam S_SAVE_DATA = 4'd7;
    localparam S_CLEAR = 4'd8;
    localparam S_RESTART = 4'd9;

    localparam [31:0] SAVE_PERIOD = CLK_HZ * 30;
    localparam [31:0] LOAD_TIMEOUT = CLK_HZ * 2;

    reg [3:0] state = S_IDLE;
    reg [8:0] cnt;
    reg [31:0] save_timer;
    reg [31:0] load_timer;
    reg [1:0] load_try;
    reg [6:0] restart_cnt;
    reg present;
    reg dirty;
    reg clearing;
    reg load_pending;
    reg save_pending;
    reg clear_pending;
    reg old_ack;
    reg old_mounted;
    reg old_clear;
    reg old_reset;

    // ---- Sector buffer: even and odd bytes ----
    (* ramstyle = "M9K, no_rw_check" *) reg [7:0] buf_even [0:127];
    (* ramstyle = "M9K, no_rw_check" *) reg [7:0] buf_odd [0:127];
    reg [7:0] q_even;
    reg [7:0] q_odd;
    reg pad;

    wire [7:0] fill_addr = cnt[7:0] - 8'd1;
    wire sector_wr = sd_ack && sd_buff_wr && !sd_buff_addr[7] &&
                     (state == S_LOAD_REQ || state == S_LOAD_DATA);
    wire fill_wr = state == S_SAVE_FILL && cnt != 9'd0;
    wire clear_wr = state == S_CLEAR;
    wire [7:0] byte_addr = clear_wr ? cnt[7:0] : fill_addr;
    wire [6:0] wr_addr = sector_wr ? sd_buff_addr[6:0] : byte_addr[7:1];
    wire [7:0] wr_byte = clear_wr ? 8'h00 : save_data;
    wire [6:0] rd_addr = state == S_LOAD_COPY ? cnt[7:1] : sd_buff_addr[6:0];

    always @(posedge clk) begin
        if (sector_wr || ((fill_wr || clear_wr) && !byte_addr[0]))
            buf_even[wr_addr] <= sector_wr ? sd_buff_dout[7:0] : wr_byte;
        if (sector_wr || ((fill_wr || clear_wr) && byte_addr[0]))
            buf_odd[wr_addr] <= sector_wr ? sd_buff_dout[15:8] : wr_byte;
        q_even <= buf_even[rd_addr];
        q_odd <= buf_odd[rd_addr];
        pad <= sd_buff_addr[7];
    end

    assign sd_buff_din = pad ? 16'h0000 : {q_odd, q_even};
    assign load_data = clearing ? 8'h00 : load_addr[0] ? q_odd : q_even;

    // ---- Control ----
    always @(posedge clk) begin
        if (reset) begin
            state <= S_IDLE;
            sd_rd <= 1'b0;
            sd_wr <= 1'b0;
            load_wr <= 1'b0;
            ready <= 1'b0;
            restart <= 1'b0;
            present <= 1'b0;
            dirty <= 1'b0;
            clearing <= 1'b0;
            load_pending <= 1'b0;
            save_pending <= 1'b0;
            clear_pending <= 1'b0;
            save_timer <= 32'd0;
            old_ack <= 1'b0;
            old_mounted <= 1'b0;
            old_clear <= 1'b0;
            old_reset <= 1'b1;
        end else begin
            old_ack <= sd_ack;
            old_mounted <= img_mounted;
            old_clear <= clear;
            old_reset <= machine_reset;
            load_wr <= 1'b0;

            case (state)
                S_IDLE: begin
                    cnt <= 9'd0;
                    load_timer <= 32'd0;
                    load_try <= 2'd0;
                    if (clear_pending) begin
                        clear_pending <= 1'b0;
                        clearing <= 1'b1;
                        state <= S_CLEAR;
                    end else if (load_pending) begin
                        load_pending <= 1'b0;
                        sd_rd <= 1'b1;
                        state <= S_LOAD_REQ;
                    end else if (save_pending) begin
                        save_pending <= 1'b0;
                        dirty <= 1'b0;
                        state <= S_SAVE_FILL;
                    end else if (!machine_reset) begin
                        // the images are mounted before the reset is released
                        ready <= 1'b1;
                    end
                end

                S_LOAD_REQ: begin
                    load_timer <= load_timer + 32'd1;
                    if (sd_ack) begin
                        sd_rd <= 1'b0;
                        load_timer <= 32'd0;
                        state <= S_LOAD_DATA;
                    end else if (load_timer == LOAD_TIMEOUT) begin
                        sd_rd <= 1'b0;
                        load_timer <= 32'd0;
                        load_try <= load_try + 2'd1;
                        state <= load_try == 2'd3 ? S_IDLE : S_LOAD_RETRY;
                    end
                end

                S_LOAD_RETRY: begin
                    sd_rd <= 1'b1;
                    state <= S_LOAD_REQ;
                end

                S_LOAD_DATA: begin
                    load_timer <= load_timer + 32'd1;
                    if (old_ack && !sd_ack)
                        state <= S_LOAD_COPY;
                    else if (load_timer == LOAD_TIMEOUT)
                        state <= S_IDLE;
                end

                S_LOAD_COPY: begin
                    load_wr <= 1'b1;
                    load_addr <= cnt[7:0];
                    cnt <= cnt + 9'd1;
                    if (cnt == 9'd255) begin
                        dirty <= 1'b0;
                        // the Egret has already taken the old contents
                        state <= ready ? S_RESTART : S_IDLE;
                    end
                end

                S_SAVE_FILL: begin
                    save_addr <= cnt[7:0];
                    cnt <= cnt + 9'd1;
                    if (cnt == 9'd256)
                        state <= S_SAVE_REQ;
                end

                S_SAVE_REQ: begin
                    sd_wr <= 1'b1;
                    if (sd_ack) begin
                        sd_wr <= 1'b0;
                        state <= S_SAVE_DATA;
                    end
                end

                S_SAVE_DATA:
                    if (old_ack && !sd_ack)
                        state <= clearing ? S_RESTART : S_IDLE;

                S_CLEAR: begin
                    load_wr <= 1'b1;
                    load_addr <= cnt[7:0];
                    cnt <= cnt + 9'd1;
                    if (cnt == 9'd255)
                        state <= present ? S_SAVE_REQ : S_RESTART;
                end

                S_RESTART: begin
                    clearing <= 1'b0;
                    dirty <= 1'b0;
                    restart <= 1'b1;
                    restart_cnt <= 7'd127;
                    state <= S_IDLE;
                end

                default:
                    state <= S_IDLE;
            endcase

            // long enough for the reset logic, which runs at 8 MHz
            if (restart) begin
                restart_cnt <= restart_cnt - 7'd1;
                if (restart_cnt == 7'd0)
                    restart <= 1'b0;
            end

            if (pram_wr)
                dirty <= 1'b1;

            save_timer <= save_timer == SAVE_PERIOD ? 32'd0 : save_timer + 32'd1;
            if (dirty && present && (save_timer == SAVE_PERIOD || (machine_reset && !old_reset)))
                save_pending <= 1'b1;

            if (clear && !old_clear)
                clear_pending <= 1'b1;

            if (img_mounted && !old_mounted) begin
                present <= img_present;
                load_pending <= img_present;
                save_pending <= 1'b0;
            end
        end
    end

endmodule
