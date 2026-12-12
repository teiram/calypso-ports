// Stands in for the In-System Sources and Probes instances the MiSTer core uses for
// debugging: sources stay at 0 (their initial value) and the probes are dropped.

module altsource_probe #(
    parameter sld_auto_instance_index = "YES",
    parameter sld_instance_index = 0,
    parameter instance_id = "NONE",
    parameter probe_width = 1,
    parameter source_width = 1,
    parameter source_initial_value = "0",
    parameter enable_metastability = "NO"
) (
    input [probe_width-1:0] probe,
    output [source_width-1:0] source,
    input source_clk,
    input source_ena
);

    assign source = {source_width{1'b0}};

endmodule
