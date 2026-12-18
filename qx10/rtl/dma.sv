// 8237, without transfers from memory to memory

module dma(
    input clk,
    input reset,

    input cs,
    input wr, // one clock
    input rd, // one clock, when the read ends
    input [3:0] addr,
    input [7:0] din,
    output reg [7:0] dout,

    input [3:0] dreq, // the pins
    output hrq,
    input hlda, // a transfer can start
    input next, // one clock, the byte is done
    output reg active,
    output reg [1:0] ch,
    output [15:0] mem_addr,
    output to_mem,
    output from_mem,
    output last // with the byte that is being transferred, the count ends
);

    reg [15:0] base_addr[4];
    reg [15:0] base_count[4];
    reg [15:0] cur_addr[4];
    reg [15:0] cur_count[4];
    reg [7:2] mode[4];
    reg [7:0] command;
    reg [3:0] mask;
    reg [3:0] request;
    reg [3:0] done;
    reg [1:0] top; // the first in the order of priority
    reg high;
    reg release_bus;

    wire [3:0] asked = dreq ^ {4{command[6]}};
    wire [3:0] want = command[2] ? 4'd0 : (asked & ~mask) | request;

    reg [1:0] pick;

    always @(*) begin
        pick = top + 2'd3;
        if (want[top + 2'd2])
            pick = top + 2'd2;
        if (want[top + 2'd1])
            pick = top + 2'd1;
        if (want[top])
            pick = top;
    end

    assign hrq = active | (|want & ~release_bus);
    assign mem_addr = cur_addr[ch];
    assign to_mem = mode[ch][3:2] == 2'b01;
    assign from_mem = mode[ch][3:2] == 2'b10;
    assign last = cur_count[ch] == 16'd0;

    wire [1:0] sel = addr[2:1];

    always @(*) begin
        case (addr)
            4'h8: dout = {asked, done};
            4'h0, 4'h2, 4'h4, 4'h6: dout = high ? cur_addr[sel][15:8] : cur_addr[sel][7:0];
            4'h1, 4'h3, 4'h5, 4'h7: dout = high ? cur_count[sel][15:8] : cur_count[sel][7:0];
            4'hd: dout = 8'd0;
            default: dout = 8'hff;
        endcase
    end

    always @(posedge clk) begin
        if (~hlda)
            release_bus <= 1'b0;

        if (~active & hlda & |want & ~release_bus) begin
            active <= 1'b1;
            ch <= pick;
        end

        if (active & next) begin
            cur_addr[ch] <= mode[ch][5] ? cur_addr[ch] - 16'd1 : cur_addr[ch] + 16'd1;
            cur_count[ch] <= cur_count[ch] - 16'd1;
            if (last) begin
                done[ch] <= 1'b1;
                request[ch] <= 1'b0;
                if (mode[ch][4]) begin
                    cur_addr[ch] <= base_addr[ch];
                    cur_count[ch] <= base_count[ch];
                end else begin
                    mask[ch] <= 1'b1;
                end
            end
            // a block goes on, and the demand mode does while there is a request
            if (last | ~(mode[ch][7:6] == 2'b10 | (mode[ch][7:6] == 2'b00 & asked[ch]))) begin
                active <= 1'b0;
                release_bus <= 1'b1;
                if (command[4])
                    top <= ch + 2'd1;
            end
        end

        if (cs & rd) begin
            if (~addr[3])
                high <= ~high;
            if (addr == 4'h8)
                done <= 4'd0;
        end

        if (cs & wr) begin
            if (~addr[3]) begin
                high <= ~high;
                if (~addr[0]) begin
                    if (high) begin
                        base_addr[sel][15:8] <= din;
                        cur_addr[sel][15:8] <= din;
                    end else begin
                        base_addr[sel][7:0] <= din;
                        cur_addr[sel][7:0] <= din;
                    end
                end else begin
                    if (high) begin
                        base_count[sel][15:8] <= din;
                        cur_count[sel][15:8] <= din;
                    end else begin
                        base_count[sel][7:0] <= din;
                        cur_count[sel][7:0] <= din;
                    end
                end
            end else begin
                case (addr[2:0])
                    3'd0: command <= din;
                    3'd1: request[din[1:0]] <= din[2];
                    3'd2: mask[din[1:0]] <= din[2];
                    3'd3: mode[din[1:0]] <= din[7:2];
                    3'd4: high <= 1'b0;
                    3'd5: begin
                        {command, request, done, high, top} <= 19'd0;
                        mask <= 4'hf;
                    end
                    3'd6: mask <= 4'd0;
                    3'd7: mask <= din[3:0];
                endcase
            end
        end

        if (reset) begin
            {command, request, done, high, top, active, release_bus} <= 21'd0;
            mask <= 4'hf;
            ch <= 2'd0;
        end
    end

endmodule
