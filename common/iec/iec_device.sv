//============================================================================
//  IEC serial bus device with the disk drive in the io controller
//
//  This module does what needs exact timing: the answer to ATN, the bits, EOI
//  and the turnaround. The firmware is the drive: it gets the commands and the
//  data as messages and answers with the contents of the files. The bus allows a
//  device to wait between bytes, so the firmware can be slow.
//
//  Messages to the firmware, two bytes (type, value):
//    A  command received under ATN for this device (TALK, LISTEN, secondary...)
//    D  data byte, E  last data byte (EOI)
//    R  more data needed to talk, the value identifies the talk
//    I  the core was reset
//    L, H  low and high byte of the count of bytes the computer took, at the end
//
//  Frames from the firmware (rx_start marks the first byte):
//    01 mask         devices present, bit 0 is device 8
//    02 n            n more data bytes can be received
//    03 id last data..  data to talk, last = 1 if it ends with EOI. Between 64 and
//                    128 bytes, only the last one can be shorter
//    04 id           nothing to send (file not found)
//  The frames for other talk are late answers and they are ignored
//============================================================================

module iec_device #(
    parameter CLK_HZ = 32_000_000
)(
    input clk,
    input reset,

    // Bus, 1 is released. The inputs are the lines as driven by the computer
    input atn_i,
    input clk_i,
    input data_i,
    output clk_o,
    output data_o,

    // To the firmware
    output reg [7:0] tx_data,
    output reg tx_strobe,

    // From the firmware
    input rx_start,
    input rx_strobe,
    input [7:0] rx_data
);

/////////////////  Time  //////////////////

localparam US_DIV = CLK_HZ / 1_000_000;

reg [5:0] us_cnt = 6'd0;
reg us;

always @(posedge clk)
begin
    us <= (us_cnt == US_DIV - 1);
    us_cnt <= (us_cnt == US_DIV - 1) ? 6'd0 : us_cnt + 6'd1;
end

// A change has to last 1 us: with real cables the lines rise slowly and bounce
reg [2:0] line_s1 = 3'b111;
reg [2:0] line_s2 = 3'b111;
reg [2:0] lines = 3'b111;
reg [2:0] line_wait = 3'b000;
wire atn = lines[2];
wire clk_in = lines[1];
wire data_in = lines[0];

integer i;
always @(posedge clk)
begin
    line_s1 <= {atn_i, clk_i, data_i};
    line_s2 <= line_s1;
    for (i = 0; i < 3; i = i + 1)
    begin
        if (line_s2[i] == lines[i]) line_wait[i] <= 1'b0;
        else if (us)
        begin
            line_wait[i] <= 1'b1;
            if (line_wait[i]) lines[i] <= line_s2[i];
        end
    end
end

/////////////////  Frames from the firmware  //////////////////

reg [3:0] devices = 4'd0;
reg [7:0] frame;
reg [1:0] frame_pos;
reg [7:0] credit;
reg frame_ok;
reg no_data;
reg [7:0] talk_id;
reg last_chunk;

(* ramstyle = "M9K, no_rw_check" *) reg [7:0] buffer[256];
reg [7:0] wr_ptr;
reg [7:0] rd_ptr;
reg [7:0] talk_byte;
wire empty = (wr_ptr == rd_ptr);
wire [7:0] level = wr_ptr - rd_ptr;
wire buffer_wr = rx_strobe && !rx_start && (frame == 8'h03) && (frame_pos == 2'd3) && frame_ok;
reg flush;
reg talking;
reg take_credit;

always @(posedge clk)
begin
    if (buffer_wr) buffer[wr_ptr] <= rx_data;
    talk_byte <= buffer[rd_ptr];
end

always @(posedge clk)
begin
    if (take_credit && credit != 8'd0) credit <= credit - 8'd1;

    if (rx_strobe)
    begin
        if (rx_start)
        begin
            frame <= rx_data;
            frame_pos <= 2'd1;
        end
        else if (frame_pos == 2'd1)
        begin
            frame_pos <= 2'd2;
            frame_ok <= (rx_data == talk_id) && talking;
            case (frame)
                8'h01: devices <= rx_data[3:0];
                8'h02: credit <= credit + rx_data;
                8'h04: if (rx_data == talk_id) no_data <= 1'b1;
                default: ;
            endcase
        end
        else if (frame_pos == 2'd2)
        begin
            frame_pos <= 2'd3;
            if (frame == 8'h03 && frame_ok) last_chunk <= rx_data[0];
        end
        else if (buffer_wr) wr_ptr <= wr_ptr + 8'd1;
    end

    if (reset || flush)
    begin
        wr_ptr <= 8'd0;
        no_data <= 1'b0;
        last_chunk <= 1'b0;
    end
    if (reset)
    begin
        credit <= 8'd32;
        frame <= 8'd0;
        frame_pos <= 2'd0;
    end
end

/////////////////  Messages to the firmware  //////////////////

(* ramstyle = "M9K, no_rw_check" *) reg [15:0] msg[8];
reg [15:0] msg_q;
reg [2:0] msg_wr;
reg [2:0] msg_avail;           // msg_wr when msg_q already has the message
reg [2:0] msg_rd;
reg [1:0] msg_state;
reg [2:0] msg_gap;
reg push;
reg [15:0] push_msg;

always @(posedge clk)
begin
    tx_strobe <= 1'b0;
    msg_gap <= msg_gap + 3'd1;
    msg_q <= msg[msg_rd];
    msg_avail <= msg_wr;
    if (push) msg[msg_wr] <= push_msg;
    if (push) msg_wr <= msg_wr + 3'd1;

    // The strobe is a clock in user_io, the data has to be there before
    if (msg_gap == 3'd0)
    begin
        case (msg_state)
            2'd0: if (msg_avail != msg_rd) begin tx_data <= msg_q[15:8]; msg_state <= 2'd1; end
            2'd1: begin tx_strobe <= 1'b1; msg_state <= 2'd2; end
            2'd2: begin tx_data <= msg_q[7:0]; msg_rd <= msg_rd + 3'd1; msg_state <= 2'd3; end
            2'd3: begin tx_strobe <= 1'b1; msg_state <= 2'd0; end
        endcase
    end

    if (reset)
    begin
        msg_wr <= 3'd0;
        msg_avail <= 3'd0;
        msg_rd <= 3'd0;
        msg_state <= 2'd0;
    end
end

/////////////////  Bus  //////////////////

localparam [4:0]
    IDLE = 5'd0,
    RX_READY = 5'd1,        // Wait for the talker to be ready (CLK released)
    RX_START = 5'd2,        // DATA released, wait for the first bit or EOI
    RX_EOI = 5'd3,
    RX_EOI_END = 5'd4,
    RX_BIT_HIGH = 5'd5,
    RX_BIT_LOW = 5'd6,
    RX_DONE = 5'd7,
    ATN_END = 5'd8,
    TURN = 5'd9,
    TURN_HOLD = 5'd10,
    TX_WAIT = 5'd11,        // CLK low until there is a byte
    TX_READY = 5'd12,       // CLK released, wait for the listener
    TX_EOI = 5'd13,
    TX_EOI_END = 5'd14,
    TX_LEAD = 5'd15,
    TX_BIT_LOW = 5'd16,
    TX_BIT_HIGH = 5'd17,
    TX_ACK = 5'd18,
    TX_GAP = 5'd19,
    SILENT = 5'd20,
    REPORT = 5'd21,
    DEAF = 5'd22;

reg [4:0] state;
reg [9:0] timer;
reg clk_out;
reg data_out;
reg [7:0] shift;
reg [2:0] bits;
reg eoi;
reg listening;
reg requested;
reg [15:0] taken;
reg atn_last;
reg in_atn;
reg clk_taken;             // CLK was low since ATN, the C128 takes it 40 us later
reg reset_last = 1'b1;

wire [4:0] address = shift[4:0];
wire ours = (address[4:2] == 3'b010) && devices[address[1:0]];
wire present = (devices != 4'd0);
wire last_byte = last_chunk && (level == 8'd1);

// ATN is answered at once, the state machine takes the line afterwards
assign data_o = data_out && !(present && !atn && !in_atn);
assign clk_o = clk_out;

always @(posedge clk)
begin
    push <= 1'b0;
    flush <= 1'b0;
    take_credit <= 1'b0;
    atn_last <= atn;
    if (us && timer != 10'd1023) timer <= timer + 10'd1;

    case (state)
        IDLE:
        begin
            clk_out <= 1'b1;
            data_out <= 1'b1;
        end

        RX_READY:
        begin
            data_out <= 1'b0;
            if (!in_atn && atn && !listening) state <= IDLE;
            else if (clk_in && timer >= 10'd20 && (in_atn ? clk_taken : credit != 8'd0))
            begin
                data_out <= 1'b1;
                timer <= 10'd0;
                eoi <= 1'b0;
                bits <= 3'd0;
                state <= RX_START;
            end
            if (in_atn && atn) state <= ATN_END;
        end

        RX_START:
        begin
            if (!clk_in) state <= RX_BIT_HIGH;
            else if (timer >= 10'd220 && !in_atn)
            begin
                eoi <= 1'b1;
                data_out <= 1'b0;
                timer <= 10'd0;
                state <= RX_EOI;
            end
            if (in_atn && atn) state <= ATN_END;
        end

        RX_EOI:
            if (timer >= 10'd80)
            begin
                data_out <= 1'b1;
                state <= RX_EOI_END;
            end

        RX_EOI_END:
            if (!clk_in) state <= RX_BIT_HIGH;

        RX_BIT_HIGH:
            if (clk_in)
            begin
                shift <= {data_in, shift[7:1]};
                state <= RX_BIT_LOW;
            end

        RX_BIT_LOW:
            if (!clk_in)
            begin
                bits <= bits + 3'd1;
                state <= (bits == 3'd7) ? RX_DONE : RX_BIT_HIGH;
            end

        RX_DONE:
        begin
            data_out <= 1'b0;
            timer <= 10'd0;
            state <= RX_READY;
            if (in_atn)
            begin
                // 20 + n listen, 3F unlisten, 40 + n talk, 5F untalk, the rest
                // are secondary addresses for the device already addressed
                push_msg <= {8'h41, shift};
                case (shift[7:5])
                    3'b001:
                    begin
                        if (address == 5'h1f)
                        begin
                            push <= listening;
                            listening <= 1'b0;
                        end
                        else if (ours)
                        begin
                            push <= 1'b1;
                            listening <= 1'b1;
                        end
                        else if (!listening && !talking) state <= DEAF;
                    end
                    3'b010:
                    begin
                        push <= ours || (talking && address == 5'h1f);
                        talking <= ours;
                        if (!ours && address != 5'h1f && !listening) state <= DEAF;
                    end
                    default: push <= listening || talking;
                endcase
            end
            else
            begin
                push_msg <= {eoi ? 8'h45 : 8'h44, shift};
                push <= 1'b1;
                take_credit <= 1'b1;
            end
        end

        ATN_END:
        begin
            in_atn <= 1'b0;
            timer <= 10'd0;
            if (talking) state <= TURN;
            else if (listening) state <= RX_READY;
            else state <= IDLE;
            taken <= 16'd0;
            requested <= 1'b0;
        end

        // The computer releases CLK and holds DATA, the device takes CLK
        TURN:
            if (clk_in && timer >= 10'd80)
            begin
                data_out <= 1'b1;
                clk_out <= 1'b0;
                timer <= 10'd0;
                state <= TURN_HOLD;
            end

        TURN_HOLD:
            if (timer >= 10'd100) state <= TX_WAIT;

        TX_WAIT:
            if (!empty)
            begin
                // One more chunk in advance, the byte has to be known as last
                // or not before sending it
                if (level != 8'd1 || last_chunk)
                begin
                    clk_out <= 1'b1;
                    timer <= 10'd0;
                    state <= TX_READY;
                end
            end
            else if (no_data)
            begin
                clk_out <= 1'b1;
                state <= SILENT;
            end

        TX_READY:
            if (data_in && timer >= 10'd10)
            begin
                timer <= 10'd0;
                shift <= talk_byte;
                eoi <= last_byte;
                bits <= 3'd0;
                state <= last_byte ? TX_EOI : TX_LEAD;
            end

        // No CLK until the listener answers, that is EOI
        TX_EOI:
            if (!data_in) state <= TX_EOI_END;

        TX_EOI_END:
            if (data_in)
            begin
                timer <= 10'd0;
                state <= TX_LEAD;
            end

        TX_LEAD:
            if (timer >= 10'd40)
            begin
                clk_out <= 1'b0;
                timer <= 10'd0;
                state <= TX_BIT_LOW;
            end

        // DATA is stable for 78 us: the KERNAL reads the port twice, starts again if
        // it changes and a bad line of the VIC can stop it for 43 us in between
        TX_BIT_LOW:
        begin
            if (timer >= 10'd2) data_out <= shift[0];
            if (timer >= 10'd80)
            begin
                clk_out <= 1'b1;
                timer <= 10'd0;
                state <= TX_BIT_HIGH;
            end
        end

        TX_BIT_HIGH:
            if (timer >= 10'd75)
            begin
                clk_out <= 1'b0;
                data_out <= 1'b1;
                shift <= {1'b0, shift[7:1]};
                bits <= bits + 3'd1;
                timer <= 10'd0;
                state <= (bits == 3'd7) ? TX_ACK : TX_BIT_LOW;
            end

        TX_ACK:
        begin
            if (timer >= 10'd5 && !data_in)
            begin
                rd_ptr <= rd_ptr + 8'd1;
                taken <= taken + 16'd1;
                timer <= 10'd0;
                state <= eoi ? SILENT : TX_GAP;
            end
            else if (timer == 10'd1023) state <= SILENT;
        end

        TX_GAP:
            if (timer >= 10'd100) state <= TX_WAIT;

        // Nothing more to say, the computer ends with ATN
        SILENT:
        begin
            clk_out <= 1'b1;
            data_out <= 1'b1;
        end

        REPORT:
        begin
            push <= 1'b1;
            push_msg <= {8'h48, taken[15:8]};
            state <= RX_READY;
        end

        // The command is for other device. Nobody answers the rest if it does not
        // exist and the computer gives the error
        DEAF:
        begin
            data_out <= 1'b1;
            if (atn) state <= ATN_END;
        end

        default: state <= IDLE;
    endcase

    // Ask for data in advance, half a buffer before running out
    if (talking && !in_atn && !requested && !last_chunk && !no_data && level < 8'd64 && !push)
    begin
        requested <= 1'b1;
        push <= 1'b1;
        push_msg <= {8'h52, talk_id};
    end
    if (level >= 8'd64) requested <= 1'b0;

    if (!clk_in) clk_taken <= 1'b1;

    // ATN stops whatever was going on
    if (atn_last && !atn && present)
    begin
        in_atn <= 1'b1;
        clk_taken <= !clk_in;
        clk_out <= 1'b1;
        data_out <= 1'b0;
        timer <= 10'd0;
        rd_ptr <= 8'd0;
        flush <= 1'b1;
        state <= RX_READY;
        if (talking)
        begin
            push <= 1'b1;
            push_msg <= {8'h4c, taken[7:0]};
            state <= REPORT;
        end
        talking <= 1'b0;
        requested <= 1'b1;
        talk_id <= talk_id + 8'd1;
    end

    reset_last <= reset;
    if (reset_last && !reset)
    begin
        push <= 1'b1;
        push_msg <= {8'h49, 8'd0};
    end

    if (reset)
    begin
        state <= IDLE;
        clk_out <= 1'b1;
        data_out <= 1'b1;
        listening <= 1'b0;
        talking <= 1'b0;
        in_atn <= 1'b0;
        requested <= 1'b1;
        rd_ptr <= 8'd0;
        push <= 1'b0;
        atn_last <= 1'b1;
        talk_id <= 8'd0;
    end
end

endmodule
