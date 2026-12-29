// Fast RAM in the PSRAM of the powerpack. Sits next to the SDRAM controller, behind the
// CPU cache: line reads of 8 words and writes of one or two words.

module psram_fastram(
    input clk,
    input init,
    // the CPU is in reset: the time to look for the powerpack
    input cpu_reset,
    output reg present = 1'b0,

    output PSRAM_CLK,
    inout [3:0] PSRAM_SIO,
    output PSRAM_CE,

    // line read, addr is the word that goes first. fill is high for 8 clocks in a row
    input rd_req,
    input [22:1] rd_addr,
    output reg fill = 1'b0,
    output reg [15:0] fill_data = 16'd0,

    // wr_take is high for one clock when the write has been taken
    input wr_req,
    input [22:1] wr_addr,
    input [31:0] wr_data,
    input [3:0] wr_mask,
    output reg wr_take = 1'b0
);

typedef enum bit [3:0] {
    ST_TEST_W1,
    ST_TEST_W2,
    ST_TEST_R,
    ST_TEST_CHECK,
    ST_IDLE,
    ST_WRITE,
    ST_READ,
    ST_FILL,
    ST_FILL_END,
    ST_EMPTY,
    ST_EMPTY_END,
    ST_START,
    ST_WAIT
} state_t;

state_t state = ST_TEST_W1;
state_t next = ST_TEST_W1;

reg rd = 1'b0;
reg we = 1'b0;
reg [22:1] addr;
reg [15:0] din;
reg [1:0] lanes;
wire [15:0] dout;
wire ready;
wire dvalid;

reg [15:0] line[0:7];
reg [2:0] word;
reg [2:0] first;
reg [2:0] sent;
reg [3:0] got;
reg [22:1] wr_addr2;
reg [15:0] wr_data2;
reg [1:0] wr_mask2;
reg [1:0] settle;

// the last two words of the chip
localparam [22:1] TEST_ADDR = 22'h3ffffe;
localparam [15:0] TEST_1 = 16'ha5c3;
localparam [15:0] TEST_2 = 16'h3c5a;

always @(posedge clk) begin
    wr_take <= 1'b0;
    fill <= 1'b0;
    fill_data <= 16'd0;

    if (dvalid) begin
        line[got[2:0]] <= dout;
        got <= got + 4'd1;
    end

    case (state)
    // before the first answer the test is repeated for as long as the reset lasts
    ST_TEST_W1: if (ready & cpu_reset) begin
        addr <= TEST_ADDR;
        din <= TEST_1;
        lanes <= 2'b11;
        we <= 1'b1;
        next <= ST_TEST_W2;
        state <= ST_START;
    end else if (~cpu_reset) begin
        // no powerpack: writes go nowhere and reads give FFFF
        wr_take <= wr_req;
        sent <= 3'd0;
        if (rd_req) state <= ST_EMPTY;
    end
    ST_TEST_W2: begin
        addr[1] <= 1'b1;
        din <= TEST_2;
        we <= 1'b1;
        next <= ST_TEST_R;
        state <= ST_START;
    end
    ST_TEST_R: begin
        addr <= {TEST_ADDR[22:4], 3'd0};
        got <= 4'd0;
        rd <= 1'b1;
        next <= ST_TEST_CHECK;
        state <= ST_START;
    end
    ST_TEST_CHECK: begin
        present <= line[6] == TEST_1 && line[7] == TEST_2;
        state <= line[6] == TEST_1 && line[7] == TEST_2 ? ST_IDLE : ST_TEST_W1;
    end

    // a write goes before a read that came later
    ST_IDLE: if (wr_req) begin
        addr <= wr_addr;
        din <= wr_data[15:0];
        lanes <= ~wr_mask[1:0];
        wr_addr2 <= wr_addr + 22'd1;
        wr_data2 <= wr_data[31:16];
        wr_mask2 <= wr_mask[3:2];
        wr_take <= 1'b1;
        we <= wr_mask[1:0] != 2'b11;
        next <= ST_WRITE;
        state <= wr_mask[1:0] != 2'b11 ? ST_START : ST_WRITE;
    end else if (rd_req) begin
        addr <= {rd_addr[22:4], 3'd0};
        first <= rd_addr[3:1];
        lanes <= 2'b11;
        got <= 4'd0;
        sent <= 3'd0;
        rd <= 1'b1;
        next <= ST_READ;
        state <= ST_START;
    end
    ST_WRITE: begin
        addr <= wr_addr2;
        din <= wr_data2;
        lanes <= ~wr_mask2;
        we <= wr_mask2 != 2'b11;
        next <= ST_IDLE;
        state <= wr_mask2 != 2'b11 ? ST_START : ST_IDLE;
    end
    ST_READ: begin
        word <= first;
        state <= ST_FILL;
    end
    ST_FILL: begin
        fill <= 1'b1;
        fill_data <= line[word];
        word <= word + 3'd1;
        sent <= sent + 3'd1;
        if (sent == 3'd7) state <= ST_FILL_END;
    end
    ST_EMPTY: begin
        fill <= 1'b1;
        fill_data <= 16'hffff;
        sent <= sent + 3'd1;
        if (sent == 3'd7) state <= ST_EMPTY_END;
    end
    ST_EMPTY_END: state <= ST_TEST_W1;
    // the request falls after the first word
    ST_FILL_END: state <= ST_IDLE;

    // the controller takes up to 3 clocks to lower ready
    ST_START: begin
        rd <= 1'b0;
        we <= 1'b0;
        settle <= settle + 2'd1;
        if (settle == 2'd3) state <= ST_WAIT;
    end
    ST_WAIT: if (ready) state <= next;
    default: state <= ST_TEST_W1;
    endcase

    if (init) begin
        state <= ST_TEST_W1;
        present <= 1'b0;
        rd <= 1'b0;
        we <= 1'b0;
        settle <= 2'd0;
    end
end

psram #(
    .MHZ(112),
    .MAX_BURST(8),
    .STOP_CLK(1)
) psram(
    .clk(clk),
    .init(init),
    .PSRAM_CLK(PSRAM_CLK),
    .PSRAM_SIO(PSRAM_SIO),
    .PSRAM_CE(PSRAM_CE),
    .addr({addr, 1'b0}),
    .din(din),
    .dout(dout),
    .wtbt(lanes),
    .rd(rd),
    .we(we),
    .ready(ready),
    .rlen(6'd8),
    .dvalid(dvalid)
);

endmodule
