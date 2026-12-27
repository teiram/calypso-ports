// The dual port RAM of the tape player, for Verilator
module altsyncram #(
    parameter numwords_a = 0, widthad_a = 11, width_a = 8, numwords_b = 0, widthad_b = 11, width_b = 8, intended_device_family = "",
    lpm_type = "", operation_mode = "", outdata_aclr_a = "", outdata_aclr_b = "", outdata_reg_a = "", outdata_reg_b = "", power_up_uninitialized = "",
    read_during_write_mode_port_a = "", read_during_write_mode_port_b = "", width_byteena_a = 1, width_byteena_b = 1,
    clock_enable_input_a = "", clock_enable_input_b = "", clock_enable_output_a = "", clock_enable_output_b = ""
) (
    input clock0, clock1, wren_a, wren_b, aclr0, aclr1, addressstall_a, addressstall_b, byteena_a, byteena_b, clocken0, clocken1, clocken2, clocken3, rden_a, rden_b,
    input [widthad_a-1:0] address_a, address_b, input [7:0] data_a, data_b, output reg [7:0] q_a, q_b, output [2:0] eccstatus);
    reg [7:0] mem [0:(1<<widthad_a)-1];
    always @(posedge clock0) begin if (wren_a) mem[address_a] <= data_a; q_a <= wren_a ? data_a : mem[address_a]; end
    always @(posedge clock1) begin if (wren_b) mem[address_b] <= data_b; q_b <= wren_b ? data_b : mem[address_b]; end
endmodule
