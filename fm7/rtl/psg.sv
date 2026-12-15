// The FM-7's PSG at $fd0d/$fd0e: commands 1 read, 2 write, 3 latch the register number.
// Port A reads the joystick port that port B selects.

module psg(
    input clk,
    input resetn,

    input WFD0Dn,
    input WFD0En,
    input [7:0] din,
    output [7:0] dout,

    input [5:0] joystick_0,
    input [5:0] joystick_1,
    output [9:0] snd
);

    // 1.2288 MHz PSG: 614.4 kHz for jt49 with CLKDIV = 2
    reg [9:0] acc;
    reg cen;
    always @(posedge clk) begin
        cen <= acc >= 10'd617;
        acc <= acc >= 10'd617 ? acc - 10'd617 : acc + 10'd8;
    end

    // strobes taken with the data settled
    reg [1:0] cmd_sr;
    reg [1:0] data_sr;
    wire cmd_stb = ~WFD0Dn & ~cmd_sr[0] & cmd_sr[1];
    wire data_stb = ~WFD0En & ~data_sr[0] & data_sr[1];

    reg [7:0] data;
    reg [3:0] addr;
    reg wr_n;

    always @(posedge clk) begin
        cmd_sr <= {cmd_sr[0], WFD0Dn};
        data_sr <= {data_sr[0], WFD0En};
        wr_n <= 1'b1;
        if (!resetn) begin
            data <= 8'd0;
            addr <= 4'd0;
        end else begin
            if (data_stb)
                data <= din;
            if (cmd_stb && din[1:0] == 2'd2)
                wr_n <= 1'b0;
            // an FM-7 decodes four address bits
            if (cmd_stb && din[1:0] == 2'd3)
                addr <= data[3:0];
        end
    end

    wire [7:0] port_b;
    wire joy0_sel = port_b[7:4] == 4'h2;
    wire joy1_sel = port_b[7:4] == 4'h5;
    wire [5:0] joy = joy0_sel ? joystick_0 : joystick_1;
    wire [7:0] port_a = joy0_sel | joy1_sel ?
                        {2'b11, ~joy[5], ~joy[4], ~joy[0], ~joy[1], ~joy[2], ~joy[3]} : 8'hff;

    jt49 #(
        .COMP(3'b01),
        .CLKDIV(2))
    jt49(
        .rst_n(resetn),
        .clk(clk),
        .clk_en(cen),
        .addr(addr),
        .cs_n(1'b0),
        .wr_n(wr_n),
        .din(data),
        .sel(1'b1),
        .dout(dout),
        .sound(snd),
        .A(),
        .B(),
        .C(),
        .sample(),

        .IOA_in(port_a),
        .IOA_out(),
        .IOA_oe(),
        .IOB_in(8'hff),
        .IOB_out(port_b),
        .IOB_oe()
    );

endmodule
