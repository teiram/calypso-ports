// Shares the SDRAM between the computer, the ROM pack and the tape. A request lasts one clock.

module memory(
    input clk,
    input reset,

    input cpu_rd,
    input cpu_wr,
    input [15:0] cpu_addr,
    input [7:0] cpu_din,
    output reg [7:0] cpu_dout,

    input rom_rd,
    input [15:0] rom_addr,
    output reg [7:0] rom_dout,

    input tape_rd,
    input [22:0] tape_addr,
    output reg [7:0] tape_dout,
    output reg tape_valid,

    input load_wr,
    input [22:0] load_addr,
    input [7:0] load_din,

    output reg [22:0] sdram_addr,
    output reg [7:0] sdram_din,
    input [7:0] sdram_dout,
    output reg sdram_rd,
    output reg sdram_we,
    input sdram_ready
);

    localparam CPU = 2'd0;
    localparam ROM = 2'd1;
    localparam TAPE = 2'd2;
    localparam LOAD = 2'd3;

    reg [15:0] rd_addr;
    reg [15:0] wr_addr;
    reg [7:0] wr_din;
    reg [22:0] ld_addr;
    reg [7:0] ld_din;
    reg want_cpu_rd;
    reg want_cpu_wr;
    reg want_rom;
    reg want_tape;
    reg want_load;
    reg [1:0] owner;
    reg [2:0] busy;

    always @(posedge clk) begin
        tape_valid <= 1'b0;

        if (reset) begin
            {want_cpu_rd, want_cpu_wr, want_rom, want_tape, want_load} <= 5'd0;
            {sdram_rd, sdram_we} <= 2'd0;
            busy <= 3'd0;
        end else begin
            if (busy == 3'd0) begin
                if (want_cpu_wr | want_cpu_rd) begin
                    owner <= CPU;
                    sdram_addr <= {7'd0, want_cpu_wr ? wr_addr : rd_addr};
                    sdram_din <= wr_din;
                    sdram_we <= want_cpu_wr;
                    sdram_rd <= ~want_cpu_wr;
                    if (want_cpu_wr)
                        want_cpu_wr <= 1'b0;
                    else
                        want_cpu_rd <= 1'b0;
                    busy <= 3'd1;
                end else if (want_load) begin
                    owner <= LOAD;
                    sdram_addr <= ld_addr;
                    sdram_din <= ld_din;
                    sdram_we <= 1'b1;
                    want_load <= 1'b0;
                    busy <= 3'd1;
                end else if (want_rom) begin
                    owner <= ROM;
                    sdram_addr <= {7'd1, rom_addr};
                    sdram_rd <= 1'b1;
                    want_rom <= 1'b0;
                    busy <= 3'd1;
                end else if (want_tape) begin
                    owner <= TAPE;
                    sdram_addr <= tape_addr;
                    sdram_rd <= 1'b1;
                    want_tape <= 1'b0;
                    busy <= 3'd1;
                end
            end else if (busy < 3'd4) begin
                busy <= busy + 3'd1;
            end else if (busy == 3'd4) begin
                if (sdram_ready)
                    busy <= 3'd5;
            end else begin
                busy <= 3'd0;
                {sdram_rd, sdram_we} <= 2'd0;
                if (sdram_rd) begin
                    case (owner)
                        CPU: cpu_dout <= sdram_dout;
                        ROM: rom_dout <= sdram_dout;
                        TAPE: begin
                            tape_dout <= sdram_dout;
                            tape_valid <= 1'b1;
                        end
                        default: ;
                    endcase
                end
            end

            if (cpu_rd) begin
                want_cpu_rd <= 1'b1;
                rd_addr <= cpu_addr;
            end
            if (cpu_wr) begin
                want_cpu_wr <= 1'b1;
                wr_addr <= cpu_addr;
                wr_din <= cpu_din;
            end
            if (rom_rd)
                want_rom <= 1'b1;
            if (tape_rd)
                want_tape <= 1'b1;
            if (load_wr) begin
                want_load <= 1'b1;
                ld_addr <= load_addr;
                ld_din <= load_din;
            end
        end
    end

endmodule
