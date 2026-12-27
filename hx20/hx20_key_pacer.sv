// hx20_key_pacer.sv of the MiSTer core, with the queue in block RAM
//
// PS/2 key event pacer.
//
// The HX-20 ROM scans the keyboard from the OCF timer interrupt (about
// every 20 ms, later when it is busy, e.g. redrawing the line after a
// delete), only registers a key that is down in two consecutive scans, and
// handles one new key per scan.  Key events from a fast typist (short
// taps, overlapping keys, double letters) can fall between scans and are
// lost.  This queues the hps_io ps2_key events and hands them on one at a
// time: after a press it waits until the ROM has completed PRESS_SCANS
// keyboard scans (the first scan seen may have started before the event).
// A release waits for one full scan that started after it.  Once no key is
// down the ROM does two more scans, one timer tick apart, then stops and
// waits for the key interrupt; a key that was down in the scan before
// counts as held until the second of them.  So a press of the key just
// released waits for two scans after the release (other keys need not).
// A fixed wait is not enough: while the ROM echoes a character or redraws
// the line after Backspace it does not scan.  MIN_CLKS and TIMEOUT_CLKS (RELEASE_MAX_CLKS for a release) bound
// the waits, so the queue keeps moving when the ROM is not scanning at all.
//
// scan_done: one-clock pulse when the ROM finishes a full matrix scan
// (column strobe KSC going from $FE to $00 after a stable scan).
// scan_start: one-clock pulse when the ROM starts one (KSC $00 to $FE).
//
// Input and output use the hps_io ps2_key format:
// [10] strobe (toggles per event), [9] pressed, [8] extended, [7:0] code.
// The ROM takes about 80 ms a key (three scans for a press, one for a
// release), so a pasted or scripted burst is held here: 64 keys deep.
// Typematic repeats (a press of a key that is already down) are dropped;
// the ROM does its own auto-repeat while a key is held.

module hx20_key_pacer #(
    parameter integer MIN_CLKS      = 250_000,     // 5 ms at 50 MHz
    parameter integer TIMEOUT_CLKS  = 12_500_000,  // 250 ms at 50 MHz
    parameter integer RELEASE_MAX_CLKS = 5_000_000, // 100 ms at 50 MHz
    parameter integer PRESS_SCANS   = 3,
    parameter integer DEPTH_LOG2    = 7            // 128-event queue (64 keys)
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        scan_done,
    input  wire        scan_start,
    input  wire [10:0] ps2_key_in,
    output reg  [10:0] ps2_key_out = 11'd0
);
    localparam integer DEPTH = 1 << DEPTH_LOG2;

    (* ramstyle = "M9K, no_rw_check" *) reg  [9:0]  fifo [0:DEPTH-1];
    reg  [9:0]  head;
    reg         ready = 1'b0;        // head is the event at rd_ptr
    reg  [DEPTH_LOG2:0] wr_ptr = 0;
    reg  [DEPTH_LOG2:0] rd_ptr = 0;
    wire [DEPTH_LOG2:0] used = wr_ptr - rd_ptr;

    reg         strobe_d = 1'b0;
    reg  [8:0]  last_key = 9'h1FF;   // {ext, code} of the last queued event
    reg         last_pressed = 1'b0;

    reg         busy = 1'b0;         // waiting for the ROM to see the last event
    reg         busy_release = 1'b0; // the event being waited on is a release
    reg         rel_scan = 1'b0;     // a scan started after the release
    reg         rel_seen = 1'b0;     // ... and finished
    reg  [1:0]  scans_left = 2'd0;
    reg  [23:0] wait_ctr = 24'd0;

    // The last release handed on, and the scans the ROM completed after it.
    reg  [8:0]  rel_key = 9'h1FF;
    reg         rel_started = 1'b0;  // a scan started after that release
    reg  [1:0]  rel_cnt = 2'd0;      // ... and how many finished (max 2)
    reg  [23:0] rel_ctr = 24'd0;     // time since that release
    wire        head_wait = head[9] && (head[8:0] == rel_key) &&
                            (rel_cnt != 2'd2) && (rel_ctr < RELEASE_MAX_CLKS[23:0]);

    wire        in_event   = (ps2_key_in[10] != strobe_d);
    wire        in_pressed = ps2_key_in[9];
    wire        in_repeat  = in_pressed && last_pressed &&
                             (ps2_key_in[8:0] == last_key);
    // Keep a few slots for releases so a full queue never leaves a key stuck.
    wire        accept = in_event && !in_repeat &&
                         (in_pressed ? (used < DEPTH[DEPTH_LOG2:0] - 4)
                                     : (used != DEPTH[DEPTH_LOG2:0]));
    wire        seen   = busy_release ?
                         ((rel_seen && (wait_ctr >= MIN_CLKS[23:0])) ||
                          (wait_ctr >= RELEASE_MAX_CLKS[23:0])) :
                         (((scans_left == 2'd0) && (wait_ctr >= MIN_CLKS[23:0])) ||
                          (wait_ctr >= TIMEOUT_CLKS[23:0]));

    always @(posedge clk) begin
        if (accept) fifo[wr_ptr[DEPTH_LOG2-1:0]] <= ps2_key_in[9:0];
        head  <= fifo[rd_ptr[DEPTH_LOG2-1:0]];
        ready <= (used != 0);
    end

    always @(posedge clk) begin
        if (reset) begin
            wr_ptr       <= 0;
            rd_ptr       <= 0;
            strobe_d     <= ps2_key_in[10];
            last_key     <= 9'h1FF;
            last_pressed <= 1'b0;
            busy         <= 1'b0;
            busy_release <= 1'b0;
            rel_scan     <= 1'b0;
            rel_seen     <= 1'b0;
            scans_left   <= 2'd0;
            wait_ctr     <= 24'd0;
            rel_key      <= 9'h1FF;
            rel_started  <= 1'b0;
            rel_cnt      <= 2'd0;
            rel_ctr      <= 24'd0;
            ps2_key_out[9:0] <= 10'd0;
        end else begin
            strobe_d <= ps2_key_in[10];
            if (accept) begin
                wr_ptr       <= wr_ptr + 1'b1;
                last_key     <= ps2_key_in[8:0];
                last_pressed <= in_pressed;
            end

            if (rel_ctr != 24'hFFFFFF) rel_ctr <= rel_ctr + 24'd1;
            if (scan_start) rel_started <= 1'b1;
            if (scan_done && rel_started && (rel_cnt != 2'd2)) rel_cnt <= rel_cnt + 2'd1;

            if (busy) begin
                if (wait_ctr != 24'hFFFFFF) wait_ctr <= wait_ctr + 24'd1;
                if (scan_done && (scans_left != 2'd0)) scans_left <= scans_left - 2'd1;
                if (scan_start) rel_scan <= 1'b1;
                if (scan_done && rel_scan) rel_seen <= 1'b1;
                if (seen) busy <= 1'b0;
            end else if (ready && (used != 0) && !head_wait) begin
                ps2_key_out <= {~ps2_key_out[10], head};
                if (!head[9]) begin
                    rel_key     <= head[8:0];
                    rel_started <= 1'b0;
                    rel_cnt     <= 2'd0;
                    rel_ctr     <= 24'd0;
                end
                rd_ptr      <= rd_ptr + 1'b1;
                busy        <= 1'b1;
                busy_release <= !head[9];
                rel_scan    <= 1'b0;
                rel_seen    <= 1'b0;
                wait_ctr    <= 24'd0;
                scans_left  <= PRESS_SCANS[1:0];
            end
        end
    end
endmodule
