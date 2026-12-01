// Shares the user_io sd_* block interface between the two drives' track buffers.
// One transfer at a time: a buffer is granted while it requests, and the grant is
// released once its request has dropped and sd_ack has fallen. The other buffer
// keeps its request pending and sees no ack, strobes or buffer address meanwhile
// (track_buf finishes a fill block on &sd_buff_addr).

module sd_mux (
    input clk,
    input reset,

    // drive 1 / drive 2 track buffers
    input [31:0] lba0,
    input rd0,
    input wr0,
    input [7:0] din0,
    output ack0,
    output strobe0,
    output [8:0] addr0,

    input [31:0] lba1,
    input rd1,
    input wr1,
    input [7:0] din1,
    output ack1,
    output strobe1,
    output [8:0] addr1,

    // user_io (slot 0 = drive 1, slot 1 = drive 2)
    output [31:0] sd_lba,
    output [1:0] sd_rd,
    output [1:0] sd_wr,
    output [7:0] sd_din,
    input sd_ack,
    input sd_dout_strobe,
    input [8:0] sd_buff_addr
);

    reg busy;
    reg gnt;

    wire req0 = rd0 | wr0;
    wire req1 = rd1 | wr1;
    wire req_gnt = gnt ? req1 : req0;

    always @(posedge clk) begin
        if (reset) begin
            busy <= 1'b0;
            gnt <= 1'b0;
        end else if (!busy) begin
            if (!sd_ack) begin
                if (req0) begin
                    gnt <= 1'b0;
                    busy <= 1'b1;
                end else if (req1) begin
                    gnt <= 1'b1;
                    busy <= 1'b1;
                end
            end
        end else if (!req_gnt && !sd_ack) begin
            busy <= 1'b0;
        end
    end

    assign sd_lba = gnt ? lba1 : lba0;
    assign sd_rd = {busy & gnt & rd1, busy & ~gnt & rd0};
    assign sd_wr = {busy & gnt & wr1, busy & ~gnt & wr0};
    assign sd_din = gnt ? din1 : din0;

    assign ack0 = busy & ~gnt & sd_ack;
    assign ack1 = busy & gnt & sd_ack;
    assign strobe0 = busy & ~gnt & sd_dout_strobe;
    assign strobe1 = busy & gnt & sd_dout_strobe;
    assign addr0 = (busy & ~gnt) ? sd_buff_addr : 9'd0;
    assign addr1 = (busy & gnt) ? sd_buff_addr : 9'd0;

endmodule
