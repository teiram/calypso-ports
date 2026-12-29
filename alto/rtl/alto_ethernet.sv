// Ethernet interface with nobody else in the network: the packets go out and
// nothing comes in. Some programs, as Chess, wait forever without it.

module alto_ethernet #(
    parameter [7:0] ADDRESS = 8'o144
) (
    input clk,
    input reset,
    input [2:0] ph,

    input exec,
    input [3:0] task_cur,
    input [3:0] f1,
    input [3:0] f2,
    input [2:0] bs,
    input use_const,
    input [15:0] bus,
    output reg [15:0] bus_out,
    output reg [9:0] next_mod,
    output [15:0] wakeup,

    // Start of the horizontal blanking, for the timeouts of the microcode
    input line_tick
);

    localparam [3:0] ETHER = 4'd7;

    // Time to send 16 words, in microcycles
    localparam [9:0] SEND_TIME = 10'd512;

    reg wake;
    reg [1:0] command;
    reg in_busy;
    reg out_busy;
    reg countdown;
    reg last;
    reg [4:0] count;
    reg send_run;
    reg [9:0] send_timer;

    wire ether = task_cur == ETHER;
    assign wakeup = {8'd0, wake, 7'd0};

    always @(*) begin
        bus_out = 16'hFFFF;
        // Host address
        if (task_cur == 4'd0 & f1 == 4'd14) bus_out = {8'hFF, ADDRESS};
        // Input data, there is never any. The status has all ones: no errors
        if (ether & (f1 == 4'd11 | (bs == 3'd4 & ~use_const))) bus_out = 16'h0000;
    end

    always @(*) begin
        next_mod = 10'd0;
        if (ether) begin
            case (f2)
                4'd10: next_mod[3:2] = command;
                4'd12: next_mod[2] = |command | ~(in_busy | out_busy);
                4'd13: next_mod[2] = count != 5'd0;
                default: ;
            endcase
        end
    end

    always @(posedge clk) begin
        if (exec & ether) begin
            // The wakeup of the countdown lasts until the task runs
            if (countdown) begin
                countdown <= 1'b0;
                wake <= 1'b0;
            end

            case (f1)
                4'd3: wake <= 1'b0;
                4'd12: begin
                    // Read the status and reset
                    command <= 2'd0;
                    in_busy <= 1'b0;
                    out_busy <= 1'b0;
                    count <= 5'd0;
                    wake <= 1'b0;
                end
                4'd13: countdown <= 1'b1;
                default: ;
            endcase

            case (f2)
                4'd8: begin
                    // Output data
                    if (~count[4]) count <= count + 5'd1;
                    if (count >= 5'd14) begin
                        wake <= 1'b0;
                        if (out_busy) begin
                            send_run <= 1'b1;
                            send_timer <= SEND_TIME;
                            last <= 1'b0;
                        end
                    end
                end
                4'd9: begin
                    // Start of the output
                    out_busy <= 1'b1;
                    if (f1 != 4'd3) wake <= 1'b1;
                end
                4'd11: begin
                    // End of the packet
                    send_run <= 1'b1;
                    send_timer <= SEND_TIME;
                    last <= 1'b1;
                    wake <= 1'b0;
                end
                4'd14: begin
                    // Start of the input
                    in_busy <= 1'b1;
                    wake <= 1'b0;
                end
                default: ;
            endcase
        end

        // STARTF
        if (exec & task_cur == 4'd0 & f1 == 4'd15 & bus[15:2] == 14'd0 & bus[1:0] != 2'd0) begin
            command <= bus[1:0];
            wake <= 1'b1;
        end

        if (ph == 3'd7) begin
            if (line_tick & countdown) wake <= 1'b1;
            if (send_run) send_timer <= send_timer - 10'd1;
            if (send_run & send_timer == 10'd0) begin
                send_run <= 1'b0;
                if (out_busy) begin
                    count <= 5'd0;
                    wake <= 1'b1;
                    if (last) out_busy <= 1'b0;
                end
            end
        end

        if (reset) begin
            wake <= 1'b0;
            command <= 2'd0;
            in_busy <= 1'b0;
            out_busy <= 1'b0;
            countdown <= 1'b0;
            last <= 1'b0;
            count <= 5'd0;
            send_run <= 1'b0;
        end
    end

endmodule
