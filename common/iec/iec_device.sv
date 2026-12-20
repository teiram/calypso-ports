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
//    B  the command is complete and the bus free, the value identifies a burst
//    I  the core was reset
//    L, H  low and high byte of the count of bytes the computer took, at the end
//
//  Frames from the firmware (rx_start marks the first byte):
//    01 mask         devices present, bit 0 is device 8. Bit 7 if the firmware has
//                    the burst commands, without it there is no fast serial
//    02 n            n more data bytes can be received
//    03 id last data..  data to talk, last = 1 if it ends with EOI. Between 64 and
//                    128 bytes, only the last one can be shorter
//    04 id           nothing to send (file not found)
//    05 id           burst to the computer, the data goes in frames 03
//    06 id n         burst of n * 256 bytes from the computer (messages D), then
//                    data to the computer like in 05
//  The frames for other talk are late answers and they are ignored
//
//  Fast serial (C128 with a 1571 or a 1581): SRQ is the clock of the bytes, DATA
//  has the bits. A computer that can use it sends a byte before ATN, the device
//  answers with another. In a burst there is no ATN, the computer asks for each
//  byte with a change of CLK, and the device does it to ask for data.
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
    input srq_i,
    output clk_o,
    output data_o,
    output srq_o,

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
reg [3:0] line_s1 = 4'b1111;
reg [3:0] line_s2 = 4'b1111;
reg [3:0] lines = 4'b1111;
reg [3:0] line_wait = 4'b0000;
wire srq_in = lines[3];
wire atn = lines[2];
wire clk_in = lines[1];
wire data_in = lines[0];

integer i;
always @(posedge clk)
begin
    line_s1 <= {srq_i, atn_i, clk_i, data_i};
    line_s2 <= line_s1;
    for (i = 0; i < 4; i = i + 1)
    begin
        if (line_s2[i] == lines[i]) line_wait[i] <= 1'b0;
        else if (us)
        begin
            line_wait[i] <= 1'b1;
            if (line_wait[i]) lines[i] <= line_s2[i];
        end
    end
end

/////////////////  Fast serial  //////////////////

// From the computer
reg srq_last;
reg [7:0] fast_rx;
reg [2:0] fast_rx_bits;
reg fast_rx_done;
reg fast_rx_clear;

always @(posedge clk)
begin
    srq_last <= srq_in;
    fast_rx_done <= 1'b0;
    if (srq_in && !srq_last)
    begin
        fast_rx <= {fast_rx[6:0], data_in};
        fast_rx_bits <= fast_rx_bits + 3'd1;
        fast_rx_done <= (fast_rx_bits == 3'd7);
    end
    if (reset || fast_rx_clear) fast_rx_bits <= 3'd0;
end

// To the computer, 2 us low and 2 us high for each bit (count 35 to 4). The CIA
// takes the bit up to 2 us after the edge, so DATA changes 1 us after SRQ goes low
reg fast_start;
reg [7:0] fast_byte;
reg [7:0] fast_tx;
reg [5:0] fast_cnt;
wire fast_busy = (fast_cnt != 6'd0) || fast_start;

always @(posedge clk)
begin
    if (fast_start)
    begin
        fast_tx <= fast_byte;
        fast_cnt <= 6'd36;
    end
    else if (us && fast_cnt != 6'd0)
    begin
        fast_cnt <= fast_cnt - 6'd1;
        if (fast_cnt[1:0] == 2'd3 && fast_cnt > 6'd3 && fast_cnt != 6'd35) fast_tx <= {fast_tx[6:0], 1'b1};
    end
    if (reset) fast_cnt <= 6'd0;
end

wire fast_active = (fast_cnt != 6'd0) && (fast_cnt != 6'd36);
assign srq_o = !(fast_active && fast_cnt[1] && fast_cnt > 6'd3);

/////////////////  Frames from the firmware  //////////////////

reg [3:0] devices = 4'd0;
reg fast_drive = 1'b0;
reg [7:0] frame;
reg [1:0] frame_pos;
reg [7:0] credit;
reg frame_ok;
reg no_data;
reg [7:0] talk_id;
reg last_chunk;
reg frame_last;
reg [6:0] frame_bytes;
reg chunk_half;             // 64 bytes of the chunk are here, the next can be requested

(* ramstyle = "M9K, no_rw_check" *) reg [7:0] buffer[256];
reg [7:0] wr_ptr;
reg [7:0] rd_ptr;
reg [7:0] talk_byte;
reg talk_ready;             // talk_byte is the next one, the memory takes a clock
wire empty = (wr_ptr == rd_ptr);
wire [7:0] level = wr_ptr - rd_ptr;
wire buffer_wr = rx_strobe && !rx_start && (frame == 8'h03) && (frame_pos == 2'd3) && frame_ok;
reg flush;
reg talking;
reg bursting;
reg take_credit;
reg burst_tx;
reg burst_rx;               // Waits until the status of the block before is sent
reg burst_take;
reg [7:0] burst_blocks;

always @(posedge clk)
begin
    if (buffer_wr) buffer[wr_ptr] <= rx_data;
    talk_byte <= buffer[rd_ptr];
    talk_ready <= !empty && (level != 8'd1 || last_chunk);
end

always @(posedge clk)
begin
    if (take_credit && credit != 8'd0) credit <= credit - 8'd1;
    burst_tx <= 1'b0;
    chunk_half <= 1'b0;
    if (burst_take)
    begin
        burst_rx <= 1'b0;
        last_chunk <= 1'b0;
    end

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
            frame_ok <= (rx_data == talk_id) && (talking || bursting || frame == 8'h06);
            case (frame)
                8'h01: {fast_drive, devices} <= {rx_data[7], rx_data[3:0]};
                8'h02: credit <= credit + rx_data;
                8'h04: if (rx_data == talk_id) no_data <= 1'b1;
                8'h05: burst_tx <= (rx_data == talk_id);
                default: ;
            endcase
        end
        else if (frame_pos == 2'd2)
        begin
            frame_pos <= 2'd3;
            frame_last <= rx_data[0];
            frame_bytes <= 7'd0;
            if (frame == 8'h06 && frame_ok)
            begin
                burst_rx <= 1'b1;
                burst_blocks <= rx_data;
            end
        end
        else if (buffer_wr)
        begin
            // Not before the data, the byte in the buffer would look like the last one
            last_chunk <= frame_last;
            wr_ptr <= wr_ptr + 8'd1;
            if (!frame_bytes[6]) frame_bytes <= frame_bytes + 7'd1;
            chunk_half <= (frame_bytes == 7'd63);
        end
    end

    if (reset || flush)
    begin
        wr_ptr <= 8'd0;
        no_data <= 1'b0;
        last_chunk <= 1'b0;
        burst_rx <= 1'b0;
        frame_ok <= 1'b0;       // the rest of a frame for the talk before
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
    DEAF = 5'd22,
    RX_HELLO = 5'd23,       // This drive is fast too
    TX_FAST = 5'd24,
    BURST = 5'd25,          // A byte for each change of CLK
    BURST_SEND = 5'd26,
    BURST_ASK = 5'd27,      // Change CLK to ask for a byte
    BURST_WAIT = 5'd28,
    BURST_GAP = 5'd29;      // The next byte of the buffer takes some clocks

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
reg fast_seen;             // the computer sent a fast byte before ATN
reg fast;                  // and this is the transfer after it
reg hello;
reg unlisten;
reg clk_armed;             // changes of CLK after the end of the command
reg clk_prev;
reg clk_change;
reg [15:0] burst_count;

wire [4:0] address = shift[4:0];
wire ours = (address[4:2] == 3'b010) && devices[address[1:0]];
wire present = (devices != 4'd0);
wire last_byte = last_chunk && (level == 8'd1);

// ATN is answered at once, the state machine takes the line afterwards
assign data_o = data_out && !(present && !atn && !in_atn) && !(fast_active && !fast_tx[7]);
assign clk_o = clk_out;

always @(posedge clk)
begin
    push <= 1'b0;
    flush <= 1'b0;
    take_credit <= 1'b0;
    fast_start <= 1'b0;
    fast_rx_clear <= 1'b0;
    burst_take <= 1'b0;
    atn_last <= atn;

    // The first CLK released after ATN is the end of the command
    if (!atn) {clk_armed, clk_change} <= 2'b00;
    else if (!clk_armed) {clk_armed, clk_prev} <= {clk_in, 1'b1};
    else if (clk_in != clk_prev)
    begin
        clk_prev <= clk_in;
        clk_change <= 1'b1;
    end
    if (fast_rx_done) fast_seen <= 1'b1;

    if (us && timer != 10'd1023) timer <= timer + 10'd1;

    case (state)
        IDLE:
        begin
            clk_out <= 1'b1;
            data_out <= 1'b1;
            requested <= 1'b0;
            if (burst_tx) state <= BURST;
            if (burst_rx) state <= BURST_ASK;
            burst_take <= burst_rx;
            bursting <= burst_tx || burst_rx;
            burst_count <= burst_rx ? {burst_blocks, 8'd0} : 16'd0;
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
                fast_rx_clear <= 1'b1;
                if (!in_atn && fast && !hello)
                begin
                    // With DATA low until the end, the computer is waiting for it
                    data_out <= 1'b0;
                    hello <= 1'b1;
                    fast_byte <= 8'd0;
                    fast_start <= 1'b1;
                    state <= RX_HELLO;
                end
            end
            if (in_atn && atn) state <= ATN_END;
        end

        RX_HELLO:
            if (!fast_busy)
            begin
                data_out <= 1'b1;
                timer <= 10'd0;
                state <= RX_START;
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
            else if (fast_rx_done && !in_atn)
            begin
                shift <= fast_rx;
                state <= RX_DONE;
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
                            unlisten <= listening;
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
            hello <= 1'b0;
            unlisten <= 1'b0;
            push <= unlisten;
            push_msg <= {8'h42, talk_id};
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
                if (fast)
                begin
                    fast_byte <= shift;
                    state <= TX_FAST;
                end
            end

        // The computer looks for CLK first and then for the byte or the bits
        TX_FAST:
        begin
            if (timer == 10'd20 && us) fast_start <= 1'b1;
            if (timer >= 10'd24 && !fast_busy)
            begin
                timer <= 10'd0;
                state <= TX_ACK;
            end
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

        BURST:
            if (clk_change && talk_ready)
            begin
                clk_change <= 1'b0;
                fast_byte <= talk_byte;
                fast_start <= 1'b1;
                state <= BURST_SEND;
            end
            else if (burst_rx && empty && !burst_take)
            begin
                burst_take <= 1'b1;
                burst_count <= {burst_blocks, 8'd0};
                requested <= 1'b0;
                state <= BURST_ASK;
            end

        BURST_SEND:
            if (!fast_busy)
            begin
                rd_ptr <= rd_ptr + 8'd1;
                taken <= taken + 16'd1;
                timer <= 10'd0;
                state <= BURST_GAP;
            end

        BURST_GAP:
            if (timer >= 10'd2) state <= BURST;

        BURST_ASK:
            if (burst_count == 16'd0)
            begin
                clk_change <= 1'b0;     // From the status of the block before
                state <= BURST;
            end
            else if (credit != 8'd0)
            begin
                clk_out <= !clk_out;
                fast_rx_clear <= 1'b1;
                state <= BURST_WAIT;
            end

        BURST_WAIT:
            if (fast_rx_done)
            begin
                push <= 1'b1;
                push_msg <= {8'h44, fast_rx};
                take_credit <= 1'b1;
                burst_count <= burst_count - 16'd1;
                state <= BURST_ASK;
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
    if ((talking || bursting) && !in_atn && !requested && !last_chunk && !no_data && level < 8'd64 && !push &&
        (!bursting || burst_count == 16'd0))
    begin
        requested <= 1'b1;
        push <= 1'b1;
        push_msg <= {8'h52, talk_id};
    end
    // Not with the level: it can go down again while the chunk comes, and a second
    // request does not fit in the buffer
    if (chunk_half) requested <= 1'b0;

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
        if (talking || bursting)
        begin
            push <= 1'b1;
            push_msg <= {8'h4c, taken[7:0]};
            state <= REPORT;
        end
        talking <= 1'b0;
        bursting <= 1'b0;
        fast <= fast_seen && fast_drive;
        fast_seen <= 1'b0;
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
        bursting <= 1'b0;
        unlisten <= 1'b0;
        fast <= 1'b0;
        fast_seen <= 1'b0;
        in_atn <= 1'b0;
        requested <= 1'b1;
        rd_ptr <= 8'd0;
        push <= 1'b0;
        atn_last <= 1'b1;
        talk_id <= 8'd0;
    end
end

endmodule
