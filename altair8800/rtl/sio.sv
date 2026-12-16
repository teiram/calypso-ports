// Serial card, with the terminal at the other side. It answers at ports 00h-01h, as the 88-SIO,
// and 10h-11h, as the first port of the 88-2SIO. Status: bits 0 and 5 input ready, 1 output ready.

module sio(
    input clk,
    input reset,

    input [7:0] bus_cpu_sysctl,
    input bus_cpu_rd,
    input bus_cpu_wr_n,
    input [15:0] bus_addr,
    input [7:0] bus_data_in,
    output [7:0] bus_data_out,

    input cts, // the terminal takes a character
    input rts, // there is a key
    input [7:0] serial_in,
    output reg serial_in_strobe,
    output reg [7:0] serial_out,
    output reg serial_out_strobe
);

    wire selected = {bus_addr[7:5], bus_addr[3:1]} == 6'd0;
    wire rd = selected & bus_cpu_sysctl[6] & bus_cpu_rd;
    wire we = selected & bus_cpu_sysctl[4] & ~bus_cpu_wr_n;

    reg old_rd;
    reg old_we;
    reg [7:0] value;

    assign bus_data_out = rd ? value : 8'd0;

    always @(posedge clk) begin
        old_rd <= rd;
        old_we <= we;
        serial_in_strobe <= 1'b0;
        serial_out_strobe <= 1'b0;

        if (reset) begin
            serial_out <= 8'd0;
            value <= 8'd0;
        end else if (rd & ~old_rd) begin
            if (bus_addr[0]) begin
                value <= serial_in;
                serial_in_strobe <= rts;
            end else begin
                value <= {2'b00, rts, 3'b000, cts, rts};
            end
        end else if (we & ~old_we & bus_addr[0]) begin
            // the programs send the parity too
            serial_out <= {1'b0, bus_data_in[6:0]};
            serial_out_strobe <= 1'b1;
        end
    end

endmodule
