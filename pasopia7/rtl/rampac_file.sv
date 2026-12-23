// The file of the RAM PAC 1: it goes to the SDRAM when it is mounted, and each block of 512 bytes that the
// computer changes goes back to the SD card when the RAM PAC is quiet for a tenth of a second.

module rampac_file #(
    parameter CLK_HZ = 57_000_000
) (
    input clk,
    input mem_ready,

    input we, // the computer writes
    input [14:0] addr,

    input img_mounted,
    input [63:0] img_size,
    output reg [31:0] sd_lba,
    output reg sd_rd,
    output reg sd_wr,
    input sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_buff_dout,
    output reg [7:0] sd_buff_din,
    input sd_buff_wr,

    // SDRAM
    output load_wr,
    output [14:0] load_addr,
    output [7:0] load_din,
    output reg mem_rd,
    output [14:0] mem_addr,
    input [7:0] mem_dout,
    input mem_valid
);

    localparam IDLE = 2'd0;
    localparam LOAD = 2'd1;
    localparam GET = 2'd2;
    localparam SAVE = 2'd3;

    localparam QUIET = CLK_HZ/10;

    reg [1:0] state;
    reg [5:0] block;
    reg [63:0] dirty;
    reg [22:0] quiet;
    reg loaded;
    reg pending; // a new file
    reg old_mounted;
    reg old_ack;
    reg [8:0] pos;
    reg [7:0] buffer[512];

    initial begin
        state = IDLE;
        {sd_rd, sd_wr, mem_rd, loaded, pending, old_mounted, old_ack} = 7'd0;
        dirty = 64'd0;
        quiet = 23'd0;
        block = 6'd0;
    end

    assign load_wr = state == LOAD & sd_ack & sd_buff_wr;
    assign load_addr = {block, sd_buff_addr};
    assign load_din = sd_buff_dout;
    assign mem_addr = {block, pos};

    always @(posedge clk) begin
        if (mem_valid)
            buffer[pos] <= mem_dout;
    end

    always @(posedge clk)
        sd_buff_din <= buffer[sd_buff_addr];

    always @(posedge clk) begin
        old_mounted <= img_mounted;
        old_ack <= sd_ack;
        mem_rd <= 1'b0;

        case (state)
            IDLE:
                if (pending) begin
                    if (mem_ready) begin
                        pending <= 1'b0;
                        block <= 6'd0;
                        sd_lba <= 32'd0;
                        sd_rd <= 1'b1;
                        state <= LOAD;
                    end
                end else if (loaded & quiet == 23'd0) begin
                    if (dirty[block]) begin
                        dirty[block] <= 1'b0;
                        pos <= 9'd0;
                        mem_rd <= 1'b1;
                        state <= GET;
                    end else begin
                        block <= block + 6'd1;
                    end
                end

            LOAD: begin
                if (sd_ack)
                    sd_rd <= 1'b0;
                if (old_ack & ~sd_ack) begin
                    block <= block + 6'd1;
                    sd_lba <= {26'd0, block + 6'd1};
                    if (pending | &block) begin
                        loaded <= ~pending;
                        state <= IDLE;
                    end else begin
                        sd_rd <= 1'b1;
                    end
                end
            end

            GET:
                if (mem_valid) begin
                    pos <= pos + 9'd1;
                    if (&pos) begin
                        sd_lba <= {26'd0, block};
                        sd_wr <= loaded;
                        state <= loaded ? SAVE : IDLE;
                    end else begin
                        mem_rd <= 1'b1;
                    end
                end

            SAVE: begin
                if (sd_ack)
                    sd_wr <= 1'b0;
                if (old_ack & ~sd_ack)
                    state <= IDLE;
            end
        endcase

        if (we) begin
            quiet <= QUIET;
            if (loaded)
                dirty[addr[14:9]] <= 1'b1;
        end else if (quiet != 23'd0) begin
            quiet <= quiet - 23'd1;
        end

        if (img_mounted & ~old_mounted) begin
            loaded <= 1'b0;
            dirty <= 64'd0;
            pending <= img_size == 64'd32768;
        end
    end

endmodule
