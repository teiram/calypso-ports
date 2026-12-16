// Front panel of the Altair 8800: switches, LEDs and the circuits that take the bus to examine
// and deposit. The logic is the one of imsai8080, a machine with the same bus.

module panel(
    input clk,
    input reset,
    input ready_in,

    input [10:0] col,
    input [9:0] row,
    input [9:0] first_row,
    output [11:0] rgb,

    input [15:0] bus_addr,
    input [7:0] bus_cpu_data_in,
    output reg [7:0] bus_data_out,
    input [7:0] bus_cpu_sysctl,
    input bus_cpu_sync,
    input bus_cpu_wait,
    input bus_cpu_inte,
    input bus_cpu_hlda,
    input bus_cpu_rd,

    output reg bus_xrdy,
    output panel_ce,
    output panel_we,
    output cpu_reset,

    input key_pressed,
    input [7:0] key_code,
    input key_strobe,

    output [15:0] audio
);

    /////////////////  SWITCHES  /////////////////

    reg [15:0] switches;
    // up and down of: single step, examine and next, deposit and next, reset and clear, protect
    reg [11:0] controls;
    reg stop_key;
    reg run_key;

    always @(posedge clk)
        if (reset) begin
            switches <= 16'd0;
            controls <= 12'd0;
            stop_key <= 1'b0;
            run_key <= 1'b0;
        end else if (key_strobe) begin
            // the keys are in the order of the switches, the upper row moves them up
            case (key_code)
                8'h1c: stop_key <= key_pressed; // A
                8'h1a: run_key <= key_pressed; // Z
                8'h1b, 8'h22: controls[10] <= key_pressed; // S, X
                8'h23: controls[9] <= key_pressed; // D
                8'h21: controls[8] <= key_pressed; // C
                8'h2b: controls[7] <= key_pressed; // F
                8'h2a: controls[6] <= key_pressed; // V
                8'h34: controls[5] <= key_pressed; // G
                8'h32: controls[4] <= key_pressed; // B
                8'h33: controls[3] <= key_pressed; // H
                8'h31: controls[2] <= key_pressed; // N
                default: ;
            endcase
            if (key_pressed)
                case (key_code)
                    8'h16: switches[15] <= ~switches[15]; // 1
                    8'h1e: switches[14] <= ~switches[14]; // 2
                    8'h26: switches[13] <= ~switches[13]; // 3
                    8'h25: switches[12] <= ~switches[12]; // 4
                    8'h2e: switches[11] <= ~switches[11]; // 5
                    8'h36: switches[10] <= ~switches[10]; // 6
                    8'h3d: switches[9] <= ~switches[9]; // 7
                    8'h3e: switches[8] <= ~switches[8]; // 8
                    8'h15: switches[7] <= ~switches[7]; // Q
                    8'h1d: switches[6] <= ~switches[6]; // W
                    8'h24: switches[5] <= ~switches[5]; // E
                    8'h2d: switches[4] <= ~switches[4]; // R
                    8'h2c: switches[3] <= ~switches[3]; // T
                    8'h35: switches[2] <= ~switches[2]; // Y
                    8'h3c: switches[1] <= ~switches[1]; // U
                    8'h43: switches[0] <= ~switches[0]; // I
                    default: ;
                endcase
        end

    reg [29:0] old_switches;
    reg moved;

    always @(posedge clk) begin
        old_switches <= {switches, controls, stop_key, run_key};
        moved <= ~reset & old_switches != {switches, controls, stop_key, run_key};
    end

    clicker clicker(
        .clk(clk),
        .trigger(moved),
        .audio(audio)
    );

    /////////////////  VIDEO  /////////////////

    // 0 middle, 1 down, 2 up
    panel_video panel_video(
        .clk(clk),

        .col(col),
        .row(row),
        .first_row(first_row),

        .leds({bus_cpu_inte, 1'b0, bus_cpu_sysctl[7], bus_cpu_sysctl[6], bus_cpu_sysctl[5], bus_cpu_sysctl[4],
            bus_cpu_sysctl[3], bus_cpu_sysctl[2], bus_cpu_sysctl[1], bus_cpu_sysctl[0],
            bus_cpu_data_in, bus_cpu_wait, bus_cpu_hlda, bus_addr}),
        .switches(switches),
        .controls({stop_key, run_key, controls[10], 1'b0, controls[9:2]}),

        .rgb(rgb)
    );

    /////////////////  CONTROL  /////////////////

    wire [7:0] data_addr_switches = switches[7:0];
    wire [7:0] addr_sense_switches = switches[15:8];

    wire step_switch = controls[10];
    wire step_switch_down;

    wire examine_switch = controls[9];
    wire examine_switch_down;
    wire examine_ce;
    wire [7:0] examine_out;

    wire examine_next_switch = controls[8];
    wire examine_next_switch_down;
    wire examine_next_ce;
    wire [7:0] examine_next_out;

    wire deposit_switch = controls[7];
    wire deposit_switch_down;
    wire [7:0] deposit_out;
    wire deposit_we;

    wire deposit_next_switch = controls[6];
    wire deposit_next_switch_down;
    wire deposit_next_ce;
    wire deposit_next_we;
    wire [7:0] deposit_next_out;

    // As in the original, it resets the CPU. To get out of HLT, press it while holding STOP
    assign cpu_reset = controls[5];

    wire [7:0] sense_sw_out;
    reg rd_sense;

    wire run_switch = run_key;
    wire stop_switch = stop_key;

    wire m1 = bus_cpu_sysctl[5];
    wire io_rd = bus_cpu_sysctl[6];

    // STOP works in the fetch of an instruction, so that EXAMINE finds the CPU ready for its jump.
    // The status is there one clock after the sync
    reg run;
    reg old_sync;
    reg new_cycle;

    always @(posedge clk) begin
        old_sync <= bus_cpu_sync;
        new_cycle <= bus_cpu_sync & ~old_sync;

        if (reset) begin
            run <= 1'b0;
            bus_xrdy <= 1'b0;
        end else if (run) begin
            bus_xrdy <= ready_in;
            if (new_cycle & m1 & stop_switch) begin
                run <= 1'b0;
                bus_xrdy <= 1'b0;
            end
        end else begin
            if (run_switch & ~stop_switch)
                run <= 1'b1;
            if (bus_xrdy) begin
                if (bus_cpu_sync & ~old_sync)
                    bus_xrdy <= 1'b0;
            end else if (deposit_next_ce | examine_ce | examine_next_ce | step_switch_down) begin
                bus_xrdy <= 1'b1;
            end
        end
    end

    debouncer step_debouncer(
        .clk(clk),
        .i_btn(step_switch & ~run),
        .o_state(),
        .o_ondn(step_switch_down),
        .o_onup()
    );

    debouncer deposit_debouncer(
        .clk(clk),
        .i_btn(deposit_switch & ~run),
        .o_state(),
        .o_ondn(deposit_switch_down),
        .o_onup()
    );

    deposit deposit_fsm(
        .clk(clk),
        .reset(reset),
        .deposit(deposit_switch_down),
        .data_sw(data_addr_switches),
        .data_out(deposit_out),
        .we(deposit_we)
    );

    debouncer deposit_next_debouncer(
        .clk(clk),
        .i_btn(deposit_next_switch & ~run),
        .o_state(),
        .o_ondn(deposit_next_switch_down),
        .o_onup()
    );

    deposit_next deposit_next_fsm(
        .clk(clk),
        .reset(reset),
        .sync(bus_cpu_sync),
        .deposit(deposit_next_switch_down),
        .data_sw(data_addr_switches),
        .ce(deposit_next_ce),
        .we(deposit_next_we),
        .data_out(deposit_next_out)
    );

    debouncer examine_debouncer(
        .clk(clk),
        .i_btn(examine_switch & ~run),
        .o_state(),
        .o_ondn(examine_switch_down),
        .o_onup()
    );

    examine examine_fsm(
        .clk(clk),
        .reset(reset),
        .sync(bus_cpu_sync),
        .examine(examine_switch_down),
        .data_out(examine_out),
        .lo_addr(data_addr_switches),
        .hi_addr(addr_sense_switches),
        .ce(examine_ce)
    );

    debouncer examine_next_debouncer(
        .clk(clk),
        .i_btn(examine_next_switch & ~run),
        .o_state(),
        .o_ondn(examine_next_switch_down),
        .o_onup()
    );

    examine_next examine_next_fsm(
        .clk(clk),
        .reset(reset),
        .sync(bus_cpu_sync),
        .examine(examine_next_switch_down),
        .data_out(examine_next_out),
        .ce(examine_next_ce)
    );

    sense_switch sense_sw(
        .clk(clk),
        .rd(rd_sense),
        .data_out(sense_sw_out),
        .switch_settings(addr_sense_switches)
    );

    // The panel takes over the data bus
    assign panel_ce = examine_ce | examine_next_ce | deposit_next_ce | rd_sense;
    // The panel asserts the bus write signal and takes over the data bus
    assign panel_we = deposit_we | deposit_next_we;

    always @(*) begin
        rd_sense = 1'b0;
        casex ({io_rd,
                examine_ce, examine_next_ce, deposit_next_ce,
                deposit_we, deposit_next_we,
                bus_addr[7:0]})
            // Deposit (Write memory stage)
            {14'bx_000_10_xxxxxxxx}: bus_data_out = deposit_out;
            // Deposit next (write memory stage)
            {14'bx_000_01_xxxxxxxx}: bus_data_out = deposit_next_out;
            // Deposit Next
            {14'bx_001_00_xxxxxxxx}: bus_data_out = deposit_next_out;
            // Examine
            {14'bx_100_00_xxxxxxxx}: bus_data_out = examine_out;
            // Examine Next
            {14'bx_010_00_xxxxxxxx}: bus_data_out = examine_next_out;
            // Sense switches in
            {14'b1_000_00_11111111}: begin
                bus_data_out = sense_sw_out;
                rd_sense = bus_cpu_rd;
            end
            default: bus_data_out = 8'h00;
        endcase
    end

endmodule
