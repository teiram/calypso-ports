// Dual port RAM, in block RAM. The one of the original core becomes registers in this FPGA
module dpram #(
    parameter address_width = 10,
    parameter data_width = 8
) (
    input clock_a,
    input enable_a,
    input wren_a,
    input [address_width-1:0] address_a,
    input [data_width-1:0] data_a,
    output [data_width-1:0] q_a,

    input clock_b,
    input enable_b,
    input wren_b,
    input [address_width-1:0] address_b,
    input [data_width-1:0] data_b,
    output [data_width-1:0] q_b
);

`ifdef VERILATOR
    reg [data_width-1:0] mem[1<<address_width];
    reg [data_width-1:0] a;
    reg [data_width-1:0] b;
    assign q_a = a;
    assign q_b = b;
    always @(posedge clock_a) begin
        if (wren_a)
            mem[address_a] <= data_a;
        a <= wren_a ? data_a : mem[address_a];
        b <= mem[address_b];
    end
`else
    altsyncram #(
        .operation_mode("BIDIR_DUAL_PORT"),
        .width_a(data_width),
        .width_b(data_width),
        .widthad_a(address_width),
        .widthad_b(address_width),
        .numwords_a(1<<address_width),
        .numwords_b(1<<address_width),
        .outdata_reg_a("UNREGISTERED"),
        .outdata_reg_b("UNREGISTERED"),
        .address_reg_b("CLOCK0"),
        .indata_reg_b("CLOCK0"),
        .wrcontrol_wraddress_reg_b("CLOCK0"),
        .ram_block_type("M9K"),
        .intended_device_family("Cyclone 10 LP"),
        .lpm_type("altsyncram")
    ) ram(
        .clock0(clock_a),
        .address_a(address_a),
        .data_a(data_a),
        .wren_a(wren_a),
        .q_a(q_a),
        .address_b(address_b),
        .data_b(data_b),
        .wren_b(wren_b),
        .q_b(q_b)
    );
`endif

endmodule
