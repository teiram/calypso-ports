// SDRAM controller and arbiter for the memories of the computer: 16 bit accesses in the clock of the
// machine (57 MHz). A read takes 5 clocks of the bus and a write 6. The order is the ROM download, the
// picture, the CPU and the refresh.
//
// At the start it leaves the two RAM PACs formatted and empty, as the BASIC does it.

module sdram #(
    parameter STARTUP = 14'd12000, // over 200 us
    parameter [21:0] PAC_ADDR = 22'h030000 // in words
) (
    input clk,
    input init,
    output reg ready,

    // download, bytes
    input load_wr,
    input [22:0] load_addr,
    input [7:0] load_din,

    // picture: the word follows the address
    input [21:0] video_addr,
    output reg [15:0] video_dout,

    // CPU: a clock of rd or wr
    input cpu_rd,
    input cpu_wr,
    input [21:0] cpu_addr, // in words
    input [15:0] cpu_din,
    input [1:0] cpu_mask, // bytes to write
    output reg [15:0] cpu_dout,
    output cpu_busy, // the data is not ready, or a write did not start

    // bytes for the file of the RAM PAC: a clock of rd, and then valid
    input file_rd,
    input [22:0] file_addr,
    output reg [7:0] file_dout,
    output reg file_valid,

    inout [15:0] SDRAM_DQ,
    output reg [12:0] SDRAM_A,
    output reg [1:0] SDRAM_BA,
    output reg SDRAM_DQML,
    output reg SDRAM_DQMH,
    output SDRAM_nCS,
    output SDRAM_nRAS,
    output SDRAM_nCAS,
    output SDRAM_nWE,
    output SDRAM_CKE
);

    localparam CMD_NOP = 4'b0111;
    localparam CMD_ACTIVE = 4'b0011;
    localparam CMD_READ = 4'b0101;
    localparam CMD_WRITE = 4'b0100;
    localparam CMD_PRECHARGE = 4'b0010;
    localparam CMD_REFRESH = 4'b0001;
    localparam CMD_MODE = 4'b0000;

    // one word, CAS latency 2
    localparam MODE = 13'h220;

    // 4096 rows in 64 ms are 890 clocks for each one
    localparam REFRESH = 10'd400;
    localparam REFRESH_LATE = 10'd800;

    reg [3:0] cmd = CMD_NOP;
    reg [15:0] dq_out;
    reg dq_oe = 1'b0;
    reg [15:0] dq_in;

    assign {SDRAM_nCS, SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} = cmd;
    assign SDRAM_CKE = 1'b1;
    assign SDRAM_DQ = dq_oe ? dq_out : 16'hzzzz;

    reg [13:0] startup = 14'd0;
    reg started = 1'b0;
    reg [2:0] step = 3'd0;
    reg [9:0] refresh = 10'd0;

    // the access in the bus
    reg we;
    reg [7:0] col;
    reg [1:0] mask;
    reg [15:0] din;
    reg is_cpu;
    reg [3:0] cpu_take = 4'd0;
    reg [3:0] video_take = 4'd0;
    reg [3:0] file_take = 4'd0;
    reg is_file;
    reg file_req = 1'b0;

    // requests
    reg load_req = 1'b0;
    reg [22:0] load_a;
    reg [7:0] load_d;
    reg [21:0] video_last = 22'h3fffff;
    reg cpu_req = 1'b0;
    reg cpu_we;
    reg cpu_reading = 1'b0;
    reg [21:0] cpu_a;
    reg [15:0] cpu_d;
    reg [1:0] cpu_m;
    reg [15:0] pac = 16'd0; // byte of the two RAM PACs

    assign cpu_busy = cpu_rd | cpu_wr | cpu_req | cpu_reading;

    // the format of an empty RAM PAC
    function [7:0] pac_byte(input [14:0] a);
        pac_byte = 8'h00;
        if (a >= 15'h20 & a < 15'h220)
            pac_byte = 8'hff;
        else if (a >= 15'h300 & a < 15'h400)
            pac_byte = a < 15'h304 ? 8'hfe : 8'hff;
        else
            case (a)
                15'd0: pac_byte = 8'haa;
                15'd1: pac_byte = 8'h1f;
                15'd2, 15'd4, 15'd8, 15'd9: pac_byte = 8'h04;
                15'd5: pac_byte = 8'h80;
                15'd7, 15'd10: pac_byte = 8'h01;
                15'd11: pac_byte = 8'h03;
                15'd12: pac_byte = 8'h08;
                default: ;
            endcase
    endfunction

    reg start;
    reg [21:0] a;

    always @(posedge clk) begin
        dq_in <= SDRAM_DQ;
        cmd <= CMD_NOP;
        dq_oe <= 1'b0;
        refresh <= refresh + {9'd0, ~&refresh};
        cpu_take <= {cpu_take[2:0], 1'b0};
        video_take <= {video_take[2:0], 1'b0};
        file_take <= {file_take[2:0], 1'b0};
        file_valid <= file_take[3];
        if (file_take[3])
            file_dout <= file_addr[0] ? dq_in[15:8] : dq_in[7:0];

        if (cpu_take[3]) begin
            cpu_dout <= dq_in;
            cpu_reading <= 1'b0;
        end
        if (video_take[3])
            video_dout <= dq_in;

        start = 1'b0;
        a = cpu_a;

        if (~started) begin
            startup <= startup + 14'd1;
            SDRAM_DQML <= 1'b1;
            SDRAM_DQMH <= 1'b1;
            SDRAM_BA <= 2'd0;
            SDRAM_A <= 13'h400;
            if (startup == STARTUP)
                cmd <= CMD_PRECHARGE;
            else if (startup > STARTUP & startup < STARTUP + 14'd72 & startup[2:0] == STARTUP[2:0])
                cmd <= CMD_REFRESH;
            else if (startup == STARTUP + 14'd80) begin
                cmd <= CMD_MODE;
                SDRAM_A <= MODE;
            end else if (startup == STARTUP + 14'd88)
                started <= 1'b1;
        end else case (step)
            3'd0: begin
                we <= 1'b0;
                is_cpu <= 1'b0;
                is_file <= 1'b0;
                if (refresh >= REFRESH_LATE) begin
                    cmd <= CMD_REFRESH;
                    refresh <= 10'd0;
                    step <= 3'd6;
                end else if (load_req) begin
                    start = 1'b1;
                    a = load_a[22:1];
                    we <= 1'b1;
                    mask <= {load_a[0], ~load_a[0]};
                    din <= {load_d, load_d};
                    load_req <= 1'b0;
                end else if (~ready) begin
                    start = 1'b1;
                    a = PAC_ADDR + {7'd0, pac[15:1]};
                    we <= 1'b1;
                    mask <= {pac[0], ~pac[0]};
                    din <= {2{pac_byte(pac[14:0])}};
                    pac <= pac + 16'd1;
                    ready <= &pac;
                end else if (video_addr != video_last) begin
                    start = 1'b1;
                    a = video_addr;
                    video_last <= video_addr;
                end else if (cpu_req) begin
                    start = 1'b1;
                    is_cpu <= 1'b1;
                    we <= cpu_we;
                    mask <= cpu_m;
                    din <= cpu_d;
                    cpu_req <= 1'b0;
                end else if (file_req) begin
                    start = 1'b1;
                    a = file_addr[22:1];
                    is_file <= 1'b1;
                    file_req <= 1'b0;
                end else if (refresh >= REFRESH) begin
                    cmd <= CMD_REFRESH;
                    refresh <= 10'd0;
                    step <= 3'd6;
                end
                if (start) begin
                    cmd <= CMD_ACTIVE;
                    {SDRAM_BA, col, SDRAM_A[11:0]} <= a;
                    SDRAM_A[12] <= 1'b0;
                    step <= 3'd1;
                end
            end
            3'd1: step <= 3'd2;
            3'd2: begin
                // with the precharge
                SDRAM_A <= {5'b00100, col};
                {SDRAM_DQMH, SDRAM_DQML} <= we ? ~mask : 2'b00;
                cmd <= we ? CMD_WRITE : CMD_READ;
                dq_out <= din;
                dq_oe <= we;
                cpu_take[0] <= is_cpu & ~we;
                video_take[0] <= ~is_cpu & ~is_file & ~we;
                file_take[0] <= is_file;
                step <= 3'd3;
            end
            3'd3: step <= 3'd4;
            3'd4: step <= we ? 3'd5 : 3'd0;
            3'd5: step <= 3'd0;
            // refresh: five clocks
            3'd6: step <= 3'd7;
            3'd7: step <= 3'd3;
        endcase

        if (load_wr) begin
            load_req <= 1'b1;
            load_a <= load_addr;
            load_d <= load_din;
        end

        if (file_rd)
            file_req <= 1'b1;

        if (cpu_rd | cpu_wr) begin
            cpu_req <= 1'b1;
            cpu_we <= cpu_wr;
            cpu_reading <= cpu_rd;
            cpu_a <= cpu_addr;
            cpu_d <= cpu_din;
            cpu_m <= cpu_mask;
        end

        if (init) begin
            started <= 1'b0;
            startup <= 14'd0;
            step <= 3'd0;
            ready <= 1'b0;
            pac <= 16'd0;
            load_req <= 1'b0;
            cpu_req <= 1'b0;
            cpu_reading <= 1'b0;
        end
    end

endmodule
