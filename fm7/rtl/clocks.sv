// Clock enables of both CPUs and the 2 ms timer interrupt (FM-7 clock control page).
//
// FM-7: both CPUs on 8 MHz (E = 2 MHz). The main CPU stops 10.5 of every 104 periods
// for the DRAM refresh, 1.798 MHz on average, which the cassette routines count on.
// FM-8: main on 4.8 MHz, sub on 4 MHz, no refresh stop.
// Tape turbo: the main CPU on 16 MHz. The tape runs from tape_tick, which counts periods
// of the same clock, so both keep their ratio even when the memory holds the CPU.

module clocks(
    input clk,
    input resetn,
    input fm8,

    input turbo,
    output reg turbo_on,
    input main_held,
    output reg main_cen,
    output reg sub_cen,
    output reg tape_tick,
    output reg timer_cen,

    // $fd03
    input IRQCLRn,
    input RFD03n,
    input KEYINn,
    input LPINTn,
    input TMMASK,
    output [7:0] dout,
    output IRQn
);

    // ---- main CPU ----
    reg [3:0] m_cnt;
    reg [7:0] rf_cnt;
    reg leg;
    wire [3:0] m_last = fm8 ? 4'd9 : turbo_on ? 4'd2 : 4'd5;
    // two refreshes: 10 + 11 periods out of 208
    wire rf_stop = ~fm8 & ((rf_cnt >= 8'd94 && rf_cnt < 8'd104) || rf_cnt >= 8'd197);

    always @(posedge clk) begin
        main_cen <= 1'b0;
        leg <= 1'b0;
        if (!main_held) begin
            if (m_cnt >= m_last) begin
                m_cnt <= 4'd0;
                leg <= 1'b1;
                main_cen <= ~rf_stop;
                rf_cnt <= rf_cnt == 8'd207 ? 8'd0 : rf_cnt + 8'd1;
                turbo_on <= turbo & ~fm8;
            end else begin
                m_cnt <= m_cnt + 4'd1;
            end
        end
    end

    // ---- sub CPU ----
    reg [3:0] s_cnt;
    always @(posedge clk) begin
        sub_cen <= 1'b0;
        if (s_cnt >= (fm8 ? 4'd11 : 4'd5)) begin
            s_cnt <= 4'd0;
            sub_cen <= 1'b1;
        end else begin
            s_cnt <= s_cnt + 4'd1;
        end
    end

    // ---- T77 unit, 9 us: 72 periods of 8 MHz, 432 clocks ----
    reg [8:0] t_cnt;
    always @(posedge clk) begin
        tape_tick <= 1'b0;
        if (fm8 | leg) begin
            if (t_cnt >= (fm8 ? 9'd431 : 9'd71)) begin
                t_cnt <= 9'd0;
                tape_tick <= 1'b1;
            end else begin
                t_cnt <= t_cnt + 9'd1;
            end
        end
    end

    // ---- 300 kHz for the buzzer and the sub NMI ----
    reg [7:0] d_cnt;
    always @(posedge clk) begin
        timer_cen <= 1'b0;
        if (d_cnt == 8'd159) begin
            d_cnt <= 8'd0;
            timer_cen <= 1'b1;
        end else begin
            d_cnt <= d_cnt + 8'd1;
        end
    end

    // ---- timer interrupt, 2.0345 ms ----
    reg [16:0] ms_cnt;
    reg ms_tick;
    always @(posedge clk) begin
        ms_tick <= 1'b0;
        if (!resetn) begin
            ms_cnt <= 17'd0;
        end else if (ms_cnt == 17'd97655) begin
            ms_cnt <= 17'd0;
            ms_tick <= 1'b1;
        end else begin
            ms_cnt <= ms_cnt + 17'd1;
        end
    end

    // reading $fd03 clears the flag, once the CPU has taken the value
    reg timer_n;
    reg clr_d;
    always @(posedge clk) begin
        clr_d <= IRQCLRn;
        if (!resetn) begin
            timer_n <= 1'b1;
        end else begin
            if (ms_tick)
                timer_n <= TMMASK;
            if (~clr_d & IRQCLRn)
                timer_n <= 1'b1;
        end
    end

    // all sources active low; no external interrupt source on the FM-7
    assign dout = RFD03n ? 8'd0 : {4'hf, 1'b1, timer_n, LPINTn, KEYINn};
    assign IRQn = timer_n & KEYINn & LPINTn;

endmodule
