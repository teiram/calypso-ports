// Shares the user_io sd_* block interface between N drives (CoCo SDC 0/1, floppy 0/1).
// One transfer at a time: a drive is granted while it requests, and the grant is
// released once its request has dropped and sd_ack has fallen. The other drives keep
// their requests pending and see no ack meanwhile. The drives qualify sd_buff_wr with
// their own ack, so sd_buff_addr, sd_buff_dout and sd_buff_wr are shared directly.

module sd_mux #(parameter N = 4) (
    input clk,
    input reset,

    // drives
    input [31:0] lba[N],
    input [N-1:0] rd,
    input [N-1:0] wr,
    input [7:0] din[N],
    output [N-1:0] ack,

    // user_io
    output [31:0] sd_lba,
    output [N-1:0] sd_rd,
    output [N-1:0] sd_wr,
    output [7:0] sd_din,
    input sd_ack
);

    reg busy;
    reg [$clog2(N)-1:0] gnt;

    wire [N-1:0] req = rd | wr;

    always @(posedge clk) begin
        if (reset) begin
            busy <= 1'b0;
            gnt <= 0;
        end else if (!busy) begin
            if (!sd_ack && req != 0) begin
                busy <= 1'b1;
                for (int i = N - 1; i >= 0; i = i - 1)
                    if (req[i]) gnt <= i[$clog2(N)-1:0];
            end
        end else if (!req[gnt] && !sd_ack) begin
            busy <= 1'b0;
        end
    end

    wire [N-1:0] sel = busy ? (1'b1 << gnt) : {N{1'b0}};

    assign sd_lba = lba[gnt];
    assign sd_rd = rd & sel;
    assign sd_wr = wr & sel;
    assign sd_din = din[gnt];
    assign ack = sd_ack ? sel : {N{1'b0}};

endmodule
