//============================================================================
//  PSRAM detection at start-up: writes 16 bytes at 0x7FFFF0 and reads them
//  back through the loader port of snes_psram_bus.sv. With psram64 the
//  timing is fixed (no calibration), so this only tells whether there is a
//  PSRAM: without the powerpack the reads give back whatever the floating
//  pins say. Shaeon (Carlos Palmero), 2026
//============================================================================

module psram_detect (
    input             clk,             // clk_sys
    input             start,           // level: PSRAM controller ready, PSRAM enabled
    input             restart,

    output reg        ld_req = 1'b0,
    output reg        ld_we,
    output reg [22:0] ld_addr,
    output reg  [7:0] ld_din,
    input       [7:0] ld_q,
    input             ld_done,

    output reg        done = 1'b0,
    output reg        found = 1'b0
);

localparam [22:0] BASE = 23'h7FFFF0;

function automatic [7:0] pat(input [3:0] a);
    pat = {a, ~a} ^ 8'h5A ^ (a[0] ? 8'hFF : 8'h00);
endfunction

reg [2:0] st = 3'd0;
reg [3:0] k;
reg       fail;

always @(posedge clk) begin
    ld_req <= 1'b0;
    if (!start || restart) begin
        st <= 3'd0; done <= 1'b0; found <= 1'b0;
    end else case (st)
    3'd0: begin k <= 0; fail <= 1'b0; st <= 3'd1; end
    3'd1: begin ld_req <= 1'b1; ld_we <= 1'b1; ld_addr <= BASE + k; ld_din <= pat(k); st <= 3'd2; end
    3'd2: if (ld_done) begin k <= k + 1'd1; st <= (k == 4'd15) ? 3'd3 : 3'd1; end
    3'd3: begin ld_req <= 1'b1; ld_we <= 1'b0; ld_addr <= BASE + k; st <= 3'd4; end
    3'd4: if (ld_done) begin
            if (ld_q != pat(k)) fail <= 1'b1;
            k <= k + 1'd1;
            if (k == 4'd15) begin
                found <= !(fail || ld_q != pat(k));
                done  <= 1'b1;
                st    <= 3'd5;
            end else st <= 3'd3;
          end
    default: ;
    endcase
end

endmodule
