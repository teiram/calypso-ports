// Builds the picture one line ahead of the beam: reads line y (720 x {mask, on, off} bytes)
// from the SDRAM and writes the colour index of each pixel, picked by the state of its LCD
// segment, into the line buffer half y[0]. Segment capture and selection as in renderer.v;
// the segment state is frozen at the start of every frame.

module gnw_line_fetch (
    input clk,
    input enable,

    input [15:0] seg_a_in,
    input [15:0] seg_b_in,
    input seg_s_in,
    input [3:0] h_in,

    // from the video clock domain: toggles, line_y is stable when line_tgl changes
    input frame_tgl,
    input line_tgl,
    input [8:0] line_y,

    output reg rd_req,
    output reg [21:0] rd_addr,
    input rd_valid,
    input [15:0] rd_data,

    output reg lb_wr,
    output reg [10:0] lb_addr,
    output reg [7:0] lb_data
);

    // segment capture, one row per common H line
    reg [15:0] seg_a[3:0];
    reg [15:0] seg_b[3:0];
    reg [3:0] seg_s;
    reg [1:0] rh;
    reg [1:0] rh_c;

    always @(*) begin
        case (h_in)
            4'b0001: rh_c = 2'd0;
            4'b0010: rh_c = 2'd1;
            4'b0100: rh_c = 2'd2;
            4'b1000: rh_c = 2'd3;
            default: rh_c = rh;
        endcase
    end

    always @(posedge clk) begin
        rh <= rh_c;
        seg_a[rh_c] <= seg_a_in;
        seg_b[rh_c] <= seg_b_in;
        seg_s[rh_c] <= seg_s_in;
    end

    // toggles from the video domain
    reg [2:0] frame_sync;
    reg [2:0] line_sync;
    always @(posedge clk) begin
        frame_sync <= {frame_sync[1:0], frame_tgl};
        line_sync <= {line_sync[1:0], line_tgl};
    end
    wire frame_start = frame_sync[2] ^ frame_sync[1];
    wire line_start = line_sync[2] ^ line_sync[1];

    reg [15:0] snap_a[3:0];
    reg [15:0] snap_b[3:0];
    reg [3:0] snap_s;

    always @(posedge clk) begin
        if (frame_start) begin
            snap_a[0] <= seg_a[0];
            snap_a[1] <= seg_a[1];
            snap_a[2] <= seg_a[2];
            snap_a[3] <= seg_a[3];
            snap_b[0] <= seg_b[0];
            snap_b[1] <= seg_b[1];
            snap_b[2] <= seg_b[2];
            snap_b[3] <= seg_b[3];
            snap_s <= seg_s;
        end
    end

    function seg_on(input [7:0] mask);
        case (mask[7:6])
            2'd0: seg_on = snap_a[mask[1:0]][mask[5:2]];
            2'd1: seg_on = snap_b[mask[1:0]][mask[5:2]];
            2'd2: seg_on = snap_s[mask[1:0]];
            default: seg_on = 1'b0;
        endcase
    endfunction

    // three words carry two pixels: {on0, mask0} {mask1, off0} {off1, on1}
    reg [1:0] phase;
    reg [7:0] mask0;
    reg [7:0] on0;
    reg [7:0] mask1;
    reg ybit;
    reg [9:0] x;

    always @(posedge clk) begin
        rd_req <= 1'b0;
        lb_wr <= 1'b0;

        if (line_start & enable) begin
            rd_req <= 1'b1;
            // y * 1080 words
            rd_addr <= {3'd0, line_y, 10'd0} + {8'd0, line_y, 5'd0} + {9'd0, line_y, 4'd0} + {10'd0, line_y, 3'd0};
            ybit <= line_y[0];
            phase <= 2'd0;
            x <= 10'd0;
        end

        if (rd_valid) begin
            case (phase)
                2'd0: begin
                    mask0 <= rd_data[7:0];
                    on0 <= rd_data[15:8];
                    phase <= 2'd1;
                end
                2'd1: begin
                    lb_wr <= 1'b1;
                    lb_addr <= {ybit, x};
                    lb_data <= seg_on(mask0) ? on0 : rd_data[7:0];
                    x <= x + 10'd1;
                    mask1 <= rd_data[15:8];
                    phase <= 2'd2;
                end
                default: begin
                    lb_wr <= 1'b1;
                    lb_addr <= {ybit, x};
                    lb_data <= seg_on(mask1) ? rd_data[7:0] : rd_data[15:8];
                    x <= x + 10'd1;
                    phase <= 2'd0;
                end
            endcase
        end
    end

endmodule
