// SDRAM aux port client, on the SDRAM controller clock (CLK_114).
//
// Downloads (data_io, clk_sys domain, ioctl_wr lasts one clk_sys = two CLK_114
// cycles) are queued in a small FIFO and written to SDRAM:
//   index 0  COCO3.ROM: 32K internal ROM + 8K disk ROM   -> 400000
//   index 1  cartridge (up to 128K)                       -> 420000
//   index 2  cassette (up to 64K)                         -> 440000
// The aux port has the lowest priority, so a write can wait for CPU, video and
// refresh cycles, and the SDRAM start-up takes about 106 us (some 300 download bytes);
// the 512 entry FIFO (block RAM) covers both.
//
// When idle, the byte at tape_addr is read for the cassette player (cassette.v
// changes the address once per byte and samples the data a Q period later).

module sdram_aux (
    input clk,

    input ioctl_download,
    input ioctl_wr,
    input [7:0] ioctl_index,
    input [24:0] ioctl_addr,
    input [7:0] ioctl_dout,

    input [15:0] tape_addr,
    output reg [7:0] tape_data,

    output reg [24:0] aux_addr,
    output reg [7:0] aux_din,
    output reg aux_req,
    output reg aux_rnw,
    input aux_ack,
    input aux_ready,
    input [15:0] sdram_dout
);

    // download write FIFO: {address, data}; the block RAM read is registered, so an
    // entry is used a cycle after it is written (wp_d) or the read pointer moved (settle)
    reg [30:0] fifo[0:511];
    reg [30:0] fifo_q;
    reg [8:0] wp = 9'd0, wp_d = 9'd0, rp = 9'd0;
    wire fifo_empty = (wp_d == rp);

    reg wr_d;
    wire [5:0] idx = ioctl_index[5:0];
    wire to_sdram = (idx == 6'd0) | (idx == 6'd1) | (idx == 6'd2);
    wire [22:0] dl_addr = (idx == 6'd0) ? {7'h40, ioctl_addr[15:0]} :
                          (idx == 6'd1) ? {6'h21, ioctl_addr[16:0]} :
                                          {7'h44, ioctl_addr[15:0]};

    always @(posedge clk) begin
        wr_d <= ioctl_wr;
        wp_d <= wp;
        if (ioctl_wr & ~wr_d & ioctl_download & to_sdram) begin
            fifo[wp] <= {dl_addr, ioctl_dout};
            wp <= wp + 1'd1;
        end
        fifo_q <= fifo[rp];
    end

    // tape byte cache
    reg [15:0] tape_last;
    reg tape_valid = 1'b0;

    localparam IDLE = 2'd0, ACK = 2'd1, READY = 2'd2, SETTLE = 2'd3;
    reg [1:0] state = IDLE;
    reg is_read;

    always @(posedge clk) begin
        if (ioctl_download && idx == 6'd2)
            tape_valid <= 1'b0;

        case (state)
        IDLE:
            if (!fifo_empty) begin
                aux_addr <= {2'b00, fifo_q[30:8]};
                aux_din <= fifo_q[7:0];
                aux_rnw <= 1'b0;
                aux_req <= 1'b1;
                is_read <= 1'b0;
                state <= ACK;
            end else if (!ioctl_download && (!tape_valid || tape_last != tape_addr)) begin
                aux_addr <= {9'h044, tape_addr};
                aux_rnw <= 1'b1;
                aux_req <= 1'b1;
                is_read <= 1'b1;
                state <= ACK;
            end
        ACK:
            if (aux_ack) begin
                aux_req <= 1'b0;
                // a write reports ready together with ack
                if (aux_ready && !is_read) begin
                    rp <= rp + 1'd1;
                    state <= SETTLE;
                end else
                    state <= READY;
            end
        READY:
            if (aux_ready) begin
                if (is_read) begin
                    tape_data <= aux_addr[0] ? sdram_dout[15:8] : sdram_dout[7:0];
                    tape_last <= aux_addr[15:0];
                    tape_valid <= 1'b1;
                    state <= IDLE;
                end else begin
                    rp <= rp + 1'd1;
                    state <= SETTLE;
                end
            end
        SETTLE:
            state <= IDLE;
        endcase
    end

endmodule
