// 288x256 pixels, 48 bytes of 6 pixels and 2 bits of attributes per line of 64

module video(
    input clk,
    input load, // every 36 clocks

    output [13:0] addr,
    input [7:0] data,

    input [1:0] mode, // 0 = green, 1 = TV, 2 = RGB, 3 = ColorACE
    output [14:0] count,

    output hs,
    output vs,
    output hb,
    output vb,
    output reg [7:0] r,
    output reg [7:0] g,
    output reg [7:0] b
);

    reg [14:0] cnt;
    reg [5:0] clocks;
    reg [2:0] dot;
    reg [5:0] pixels;
    reg [1:0] attr;
    reg [1:0] ace_next;
    reg [1:0] ace;
    reg [9:0] blink;
    wire [14:0] cnt_next = cnt == 15'd20479 ? 15'd0 : cnt + 15'd1;

    initial begin
        cnt = 15'd0;
        blink = 10'd0;
    end

    // ColorACE also takes the attributes of the neighbour line
    wire other = clocks < 6'd28;
    assign addr = {cnt[13:7], cnt[6] ^ other, cnt[5:0]};
    assign count = cnt;

    always @(posedge clk) begin
        clocks <= clocks + 6'd1;
        if (clocks == 6'd27)
            ace_next <= data[7:6];
        if (load) begin
            clocks <= 6'd0;
            dot <= 3'd0;
            cnt <= cnt_next;
            pixels <= data[5:0];
            attr <= data[7:6];
            ace <= ace_next;
            if (cnt_next[9] & ~cnt[9])
                blink <= blink + 10'd1;
        end else if (dot == 3'd5) begin
            dot <= 3'd0;
            pixels <= {1'b0, pixels[5:1]};
        end else begin
            dot <= dot + 3'd1;
        end
    end

    wire active = cnt[5:0] != 6'd0 & cnt[5:0] < 6'd49;
    wire pixel = pixels[0] & active & ~cnt[14];

    assign hb = ~active;
    assign vb = cnt[14];
    assign hs = ~(cnt[5:2] == 4'b1101);
    assign vs = ~(cnt[14:8] == 7'b1001000);

    always @(*) begin
        {r, g, b} = 24'd0;
        if (pixel) begin
            case (mode)
                2'd0:
                    g = attr[1] & ~blink[9] ? 8'h00 : attr[0] ? 8'h80 : 8'hff;
                2'd1:
                    {r, g, b} = {3{attr == 2'd0 ? 8'hff : attr == 2'd1 ? 8'hdf : attr == 2'd2 ? 8'hbf : 8'h9f}};
                2'd2: begin
                    r = {8{attr[0]}};
                    g = attr == 2'd0 ? 8'h80 : 8'h00;
                    b = {8{attr[1]}};
                end
                default: begin
                    r = {8{attr[0] | ace[0]}};
                    g = {8{attr == 2'd0 | ace == 2'd0}};
                    b = {8{attr[1] | ace[1]}};
                end
            endcase
        end
    end

endmodule
