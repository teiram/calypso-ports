// The CPU core does not have the cycles of the 6800, and the delay loops of the ROM, with the
// tape among them, need those. The fetch of an opcode waits until the ones before have taken
// their time; the few instructions that are slower in the core are made up for in the next ones.

module cpu_wait(
    input clk,
    input reset,
    input cen,
    input fetch,
    input [7:0] opcode,
    output cpu_cen
);

    // cycles the CPU still has to spend
    reg signed [5:0] left;
    reg [3:0] cycles;

    assign cpu_cen = cen & ~(fetch & left > 6'sd1);

    always @(posedge clk)
        if (reset)
            left <= 6'sd0;
        else if (cen) begin
            if (~cpu_cen | ~fetch)
                left <= left == -6'sd32 ? left : left - 6'sd1;
            else if (left < -6'sd3)
                // an interrupt, it takes the same in both
                left <= $signed({2'd0, cycles});
            else
                left <= left - 6'sd1 + $signed({2'd0, cycles});
        end

    always @(*)
        case (opcode)
            8'h7e, 8'h8c, 8'h8e, 8'h90, 8'h91, 8'h92, 8'h94, 8'h95, 8'h96, 8'h98, 8'h99, 8'h9a,
            8'h9b, 8'hce, 8'hd0, 8'hd1, 8'hd2, 8'hd4, 8'hd5, 8'hd6, 8'hd8, 8'hd9, 8'hda, 8'hdb: cycles = 4'd3;
            8'h08, 8'h09, 8'h20, 8'h22, 8'h23, 8'h24, 8'h25, 8'h26, 8'h27, 8'h28, 8'h29, 8'h2a,
            8'h2b, 8'h2c, 8'h2d, 8'h2e, 8'h2f, 8'h30, 8'h31, 8'h32, 8'h33, 8'h34, 8'h35, 8'h36,
            8'h37, 8'h6e, 8'h97, 8'h9c, 8'h9e, 8'hb0, 8'hb1, 8'hb2, 8'hb4, 8'hb5, 8'hb6, 8'hb8,
            8'hb9, 8'hba, 8'hbb, 8'hd7, 8'hde, 8'hf0, 8'hf1, 8'hf2, 8'hf4, 8'hf5, 8'hf6, 8'hf8,
            8'hf9, 8'hfa, 8'hfb: cycles = 4'd4;
            8'h39, 8'h9f, 8'ha0, 8'ha1, 8'ha2, 8'ha4, 8'ha5, 8'ha6, 8'ha8, 8'ha9, 8'haa, 8'hab,
            8'hb7, 8'hbc, 8'hbe, 8'hdf, 8'he0, 8'he1, 8'he2, 8'he4, 8'he5, 8'he6, 8'he8, 8'he9,
            8'hea, 8'heb, 8'hf7, 8'hfe: cycles = 4'd5;
            8'h70, 8'h73, 8'h74, 8'h76, 8'h77, 8'h78, 8'h79, 8'h7a, 8'h7c, 8'h7d, 8'h7f, 8'ha7,
            8'hac, 8'hae, 8'hbf, 8'he7, 8'hee, 8'hff: cycles = 4'd6;
            8'h60, 8'h63, 8'h64, 8'h66, 8'h67, 8'h68, 8'h69, 8'h6a, 8'h6c, 8'h6d, 8'h6f, 8'haf,
            8'hef: cycles = 4'd7;
            8'h8d, 8'had: cycles = 4'd8;
            8'h3e, 8'hbd: cycles = 4'd9;
            8'h3b: cycles = 4'd10;
            8'h3f: cycles = 4'd12;
            default: cycles = 4'd2;
        endcase

endmodule
