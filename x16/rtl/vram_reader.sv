// Read port of a VERA renderer: it keeps the last 64 bits read, so the next word is
// there at once most of the times. With AHEAD it keeps two of them and reads the next
// ones before they are needed: always (1, the tile maps) or after two in a row, up
// or down (2, the sprites). The renderer runs at half the clock, en is its edge.

module vram_reader #(
    parameter AHEAD = 0
) (
    input clk,
    input en,
    input new_line,             // forget the data, the CPU could have changed it

    input [14:0] bus_addr,
    input bus_strobe,
    output reg bus_ack,
    output reg [31:0] bus_data,

    output reg req,
    output reg [14:0] req_addr,
    input gnt,
    input dv,
    input second,
    input [31:0] data
);

    // The place of a pair of words is its lowest bit of address
    reg [13:0] tag[2];
    reg [1:0] valid[2];
    reg [63:0] pair0;
    reg [63:0] pair1;
    reg busy = 1'b0;
    reg old = 1'b0;             // what is coming is of the line before

    wire place = AHEAD ? bus_addr[1] : 1'b0;
    wire req_place = AHEAD ? req_addr[1] : 1'b0;
    wire index = req_addr[0] ^ second;
    wire hit = (tag[place] == bus_addr[14:1]) && valid[place][bus_addr[0]];
    wire coming = busy && !old && (req_addr[14:1] == bus_addr[14:1]);
    wire [63:0] pair = place ? pair1 : pair0;

    reg [13:0] next_pair;
    reg [13:0] last_pair;
    reg down = 1'b0;
    wire [13:0] pair_addr = bus_addr[14:1];
    wire goes_up = (pair_addr == last_pair + 14'd1);
    wire goes_down = (pair_addr == last_pair - 14'd1);
    reg ahead = 1'b0;

    initial begin
        req = 1'b0;
        bus_ack = 1'b0;
        valid[0] = 2'b00;
        valid[1] = 2'b00;
    end

    always @(posedge clk) begin
        if (gnt) req <= 1'b0;

        if (dv) begin
            if (req_place) pair1[index*32 +: 32] <= data;
            else pair0[index*32 +: 32] <= data;
            if (!old) valid[req_place][index] <= 1'b1;
            if (second) begin
                busy <= 1'b0;
                old <= 1'b0;
            end
        end

        if (en) begin
            bus_ack <= 1'b0;
            if (new_line) begin
                valid[0] <= 2'b00;
                valid[1] <= 2'b00;
                ahead <= 1'b0;
                last_pair <= 14'h3fff;
                if (busy && !(dv && second)) old <= 1'b1;
            end else if (bus_strobe && !bus_ack) begin
                if (hit) begin
                    bus_ack <= 1'b1;
                    bus_data <= bus_addr[0] ? pair[63:32] : pair[31:0];
                    last_pair <= pair_addr;
                    if (pair_addr != last_pair) begin
                        ahead <= (AHEAD == 1) || (AHEAD == 2 && (goes_up || goes_down));
                        down <= (AHEAD == 2) && goes_down;
                        next_pair <= (AHEAD == 2 && goes_down) ? pair_addr - 14'd1 : pair_addr + 14'd1;
                    end
                end else if (!busy && !coming) begin
                    busy <= 1'b1;
                    valid[place] <= 2'b00;
                    tag[place] <= bus_addr[14:1];
                    req_addr <= bus_addr;
                    req <= 1'b1;
                end
            end else if (ahead && !busy) begin
                ahead <= 1'b0;
                if (tag[next_pair[0]] != next_pair || valid[next_pair[0]] == 2'b00) begin
                    busy <= 1'b1;
                    valid[next_pair[0]] <= 2'b00;
                    tag[next_pair[0]] <= next_pair;
                    req_addr <= {next_pair, down};
                    req <= 1'b1;
                end
            end
        end
    end

endmodule
