//
// quickdisk.sv
//
// Quick Disk: Mitsumi drive of 2.8 inches with only one spiral track, and the Z80 SIO
// of its interface, that the software uses as a synchronous serial port.
//
//  Sharp MZ-1E14 (MZ-700)          F4 - F7
//  Radofin Quick Disk (Aquarius)   E4 - E7 drive 1, E8 - EB drive 2
//
//  addr  01xx drive 1, 10xx drive 2
//        xx00 data, channel A
//        xx10 control, channel A: DCD disk in the drive, CTS not protected, RTS write
//        xx11 control, channel B: DCD head over the data, DTR motor
//
// Only what these programs use of the SIO: synchronous mode with two sync characters
// and CRC-16, by polling. They use one drive at a time, so there is one SIO for both.
// The image is the sequence of bytes of the track, 80 KB, always aligned.
//

module quickdisk #(
    parameter CLK_HZ = 57_272_727,
    parameter BIT_RATE = 101_600,
    parameter LEAD_MS = 1940            // from the start of the motor to the data
) (
    input clk,
    input cen,
    input reset,

    input sel,
    input [3:0] addr,
    input rd,
    input wr,
    input [7:0] din,
    output reg [7:0] dout,

    input [1:0] img_mounted,
    input [63:0] img_size,

    output reg [31:0] sd_lba,
    output reg [1:0] sd_rd,
    output reg [1:0] sd_wr,
    input sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_buff_dout,
    output reg [7:0] sd_buff_din,
    input sd_buff_wr
);

localparam BLOCKS = 160;
localparam BYTE_CLKS = (CLK_HZ / 100) * 8 / (BIT_RATE / 100);
localparam LEAD_CLKS = (CLK_HZ / 1000) * LEAD_MS;

///////////////////   DISKS   ///////////////////

reg [1:0] mounted = 0;
reg [1:0] mounted_last = 0;
wire [1:0] mount = img_mounted & ~mounted_last;

always @(posedge clk) begin
    mounted_last <= img_mounted;
    if (mount[0]) mounted[0] <= img_size >= BLOCKS * 512;
    if (mount[1]) mounted[1] <= img_size >= BLOCKS * 512;
end

///////////////////   REGISTERS OF THE SIO   ///////////////////

wire port_drive = addr[3];
wire ctl_a = sel & (addr[1:0] == 2'd2);
wire ctl_b = sel & (addr[1:0] == 2'd3);
wire data_a = sel & (addr[1:0] == 2'd0);

reg [2:0] ptr_a, ptr_b;
reg [7:0] wr2_b, wr3, wr5, wr5_b, sync1, sync2;
reg wr_last, rd_ctl_a_last, rd_ctl_b_last, rd_data_last;

wire wr_start = wr & ~wr_last;
wire motor = wr5_b[7];
wire write_gate = wr5[1] & wr5[3];

// Commands for the serial part, one clock
reg chan_reset, tx_crc_reset, rx_crc_reset, eom_reset, hunt_start, tx_load, rx_pop;
reg [7:0] tx_data;
reg drive;

always @(posedge clk) begin
    {chan_reset, tx_crc_reset, rx_crc_reset, eom_reset, hunt_start, tx_load, rx_pop} <= 0;

    if (reset) begin
        {ptr_a, ptr_b} <= 0;
        {wr3, wr5, wr5_b} <= 0;
        {wr_last, rd_ctl_a_last, rd_ctl_b_last, rd_data_last} <= 0;
        chan_reset <= 1;
    end else if (cen) begin
        wr_last <= wr & sel;
        rd_ctl_a_last <= rd & ctl_a;
        rd_ctl_b_last <= rd & ctl_b;
        rd_data_last <= rd & data_a;

        // The pointer goes back to 0 after each access, the data after reading it
        if (rd_ctl_a_last & ~(rd & ctl_a)) ptr_a <= 0;
        if (rd_ctl_b_last & ~(rd & ctl_b)) ptr_b <= 0;
        if (rd_data_last & ~(rd & data_a)) rx_pop <= 1;

        if (wr_start & data_a) begin
            tx_data <= din;
            tx_load <= 1;
        end

        if (wr_start & ctl_a) begin
            if (~motor) drive <= port_drive;
            ptr_a <= 0;
            case (ptr_a)
                0: begin
                    ptr_a <= din[2:0];
                    if (din[5:3] == 3'd3) begin
                        chan_reset <= 1;
                        ptr_a <= 0;
                        wr3 <= 0;
                        wr5 <= 0;
                    end
                    if (din[7:6] == 2'd1) rx_crc_reset <= 1;
                    if (din[7:6] == 2'd2) tx_crc_reset <= 1;
                    if (din[7:6] == 2'd3) eom_reset <= 1;
                end
                3: begin
                    wr3 <= din;
                    if (din[4]) hunt_start <= 1;
                end
                5: wr5 <= din;
                6: sync1 <= din;
                7: sync2 <= din;
                default: ;
            endcase
        end

        if (wr_start & ctl_b) begin
            if (~motor) drive <= port_drive;
            ptr_b <= ptr_b == 0 ? din[2:0] : 3'd0;
            if (ptr_b == 2) wr2_b <= din;
            if (ptr_b == 5) wr5_b <= din;
        end
    end
end

///////////////////   DRIVE   ///////////////////

// Without the motor the head goes back to the start
reg [27:0] lead;
reg [16:0] pos;                         // byte of the track
reg over_data;
reg [12:0] byte_cnt;
wire ready;                             // the byte is in the buffer
wire tick = byte_cnt == BYTE_CLKS - 1 && (ready | ~over_data);

always @(posedge clk) begin
    if (~motor | ~mounted[drive]) begin
        over_data <= 0;
        lead <= 0;
        pos <= 0;
    end else if (~over_data) begin
        if (lead != LEAD_CLKS) lead <= lead + 1'd1;
        else if (ready) over_data <= 1;
    end else if (tick) begin
        pos <= pos + 1'd1;
        if (pos == BLOCKS * 512 - 1) begin
            over_data <= 0;
            lead <= 0;
            pos <= 0;
        end
    end

    if (tick | reset) byte_cnt <= 0;
    else if (byte_cnt != BYTE_CLKS - 1) byte_cnt <= byte_cnt + 1'd1;
end

///////////////////   SERIAL PART   ///////////////////

function [15:0] crc16(input [15:0] crc, input [7:0] data);
    integer i;
    begin
        crc16 = crc;
        for (i = 0; i < 8; i = i + 1)
            crc16 = {1'b0, crc16[15:1]} ^ ((crc16[0] ^ data[i]) ? 16'hA001 : 16'h0000);
    end
endfunction

// Transmitter: break, sync characters in pairs, data, and the CRC when the data ends
reg tx_full;
reg [7:0] tx_buffer;
reg tx_eom;                             // the CRC has gone, or it is not wanted
reg tx_sent;                            // some data has gone: only then the CRC follows
reg [15:0] tx_crc;
reg tx_crc2;                            // second byte of the CRC pending
reg tx_sync2;                           // second sync character pending
reg [7:0] tx_byte;

always @(*) begin
    if (wr5[4]) tx_byte = 8'h00;
    else if (tx_crc2) tx_byte = tx_crc[15:8];
    else if (tx_sync2) tx_byte = sync2;
    else if (tx_full) tx_byte = tx_buffer;
    else if (~tx_eom & tx_sent) tx_byte = tx_crc[7:0];
    else tx_byte = sync1;
end

always @(posedge clk) begin
    if (chan_reset) begin
        tx_full <= 0;
        tx_eom <= 1;
        tx_sent <= 0;
        tx_crc2 <= 0;
        tx_sync2 <= 0;
    end else if (tick & wr5[3]) begin
        if (wr5[4]) {tx_crc2, tx_sync2} <= 0;
        else if (tx_crc2) tx_crc2 <= 0;
        else if (tx_sync2) tx_sync2 <= 0;
        else if (tx_full) begin
            tx_full <= 0;
            tx_sent <= 1;
            if (wr5[0]) tx_crc <= crc16(tx_crc, tx_buffer);
        end else if (~tx_eom & tx_sent) begin
            tx_eom <= 1;
            tx_sent <= 0;
            tx_crc2 <= 1;
        end else tx_sync2 <= 1;
    end

    if (tx_crc_reset) tx_crc <= 0;
    if (eom_reset) tx_eom <= 0;
    if (tx_load) begin
        tx_buffer <= tx_data;
        tx_full <= 1;
    end
end

// Receiver: after the two sync characters everything goes to the buffer of 3 bytes
wire [7:0] disk_byte;
reg hunt;
reg [7:0] rx_prev;
reg [7:0] rx_fifo[0:2];
reg [1:0] rx_count;
reg rx_overrun;
reg [15:0] rx_crc;                      // without the last byte, like the SIO
reg [7:0] rx_late;
reg rx_crc_error;                       // ready 16 bits after the CRC, until the next byte
wire rx_on = tick & over_data & wr3[0] & ~write_gate;
wire rx_push = rx_on & ~hunt & ~(wr3[1] & disk_byte == sync1); // without sync characters

always @(posedge clk) begin
    // One byte can arrive while the CPU takes another one
    if (rx_pop & |rx_count) begin
        rx_fifo[0] <= rx_fifo[1];
        rx_fifo[1] <= rx_fifo[2];
        if (rx_push) rx_fifo[rx_count - 2'd1] <= disk_byte;
        else rx_count <= rx_count - 2'd1;
    end else if (rx_push) begin
        if (rx_count == 3) rx_overrun <= 1;
        else begin
            rx_fifo[rx_count] <= disk_byte;
            rx_count <= rx_count + 2'd1;
        end
    end

    if (rx_on) begin
        rx_prev <= disk_byte;
        rx_late <= disk_byte;
        if (wr3[3]) rx_crc <= crc16(rx_crc, rx_late);
        rx_crc_error <= rx_crc != 0;
        if (hunt & rx_prev == sync1 & disk_byte == sync2) hunt <= 0;
    end

    // The mark is still in rx_late, it goes in the CRC of both sides
    if (rx_crc_reset) rx_crc <= 0;
    if (hunt_start) begin
        hunt <= 1;
        rx_prev <= 0;
    end
    if (chan_reset) begin
        hunt <= 1;
        rx_prev <= 0;
        rx_count <= 0;
        rx_overrun <= 0;
    end
end

always @(*) begin
    if (addr[1:0] == 2'd0)
        dout = rx_fifo[0];
    else if (addr[1:0] == 2'd2)
        dout = ptr_a == 1 ? {1'b0, rx_crc_error, rx_overrun, 5'd1} :
               {1'b0, tx_eom, mounted[port_drive], hunt, mounted[port_drive], ~tx_full, 1'b0, rx_count != 0};
    else if (addr[1:0] == 2'd3)
        dout = ptr_b == 2 ? wr2_b : {4'd0, over_data & (drive == port_drive), 3'b100};
    else
        dout = 8'hFF;
end

///////////////////   BUFFER, 8 BLOCKS   ///////////////////

reg [7:0] buffer[0:4095];
reg [7:0] buffer_q;
reg [2:0] sd_slot;
reg reading;

always @(posedge clk) begin
    if (reading & sd_ack & sd_buff_wr) buffer[{sd_slot, sd_buff_addr}] <= sd_buff_dout;
    sd_buff_din <= buffer[{sd_slot, sd_buff_addr}];
end

wire head_write = tick & over_data & write_gate;

always @(posedge clk) begin
    if (head_write) buffer[pos[11:0]] <= tx_byte;
    buffer_q <= buffer[pos[11:0]];
end

assign disk_byte = buffer_q;

reg [7:0] slot_block[0:7];
reg [7:0] slot_valid = 0;
reg [7:0] slot_dirty = 0;
reg buf_drive = 0;

assign ready = buf_drive == drive & slot_valid[pos[11:9]] & slot_block[pos[11:9]] == pos[16:9];

// The blocks from the head on are read in advance. The changed ones are saved when the
// head has left them or the motor stops.
reg [2:0] scan;
reg [7:0] load_block;
reg remounted = 0;                      // while there is a transfer
wire [7:0] scan_block = pos[16:9] + scan;
wire [2:0] scan_slot = scan_block[2:0];
wire scan_hit = slot_valid[scan_slot] & slot_block[scan_slot] == scan_block;
wire running = motor & mounted[drive] & (buf_drive == drive);

reg [2:0] state = 0;
localparam S_SCAN = 0, S_SAVE = 1, S_LOAD = 2, S_ACK = 3, S_DONE = 4;

always @(posedge clk) begin
    if (head_write) slot_dirty[pos[11:9]] <= 1;

    case (state)
        S_SCAN: begin
            scan <= scan + 1'd1;
            sd_slot <= scan_slot;
            load_block <= scan_block;
            remounted <= 0;
            if (running) begin
                if (~scan_hit) begin
                    if (slot_dirty[scan_slot]) state <= S_SAVE;
                    else if (scan_block < BLOCKS) state <= S_LOAD;
                end
            end else if (slot_dirty[scan_slot]) begin
                state <= S_SAVE;
            end else if (motor & buf_drive != drive & slot_dirty == 0) begin
                buf_drive <= drive;
                slot_valid <= 0;
            end
        end
        S_SAVE: begin
            sd_lba <= slot_block[sd_slot];
            sd_wr[buf_drive] <= 1;
            slot_dirty[sd_slot] <= 0;
            reading <= 0;
            state <= S_ACK;
        end
        S_LOAD: begin
            slot_block[sd_slot] <= load_block;
            slot_valid[sd_slot] <= 0;
            sd_lba <= load_block;
            sd_rd[buf_drive] <= 1;
            reading <= 1;
            state <= S_ACK;
        end
        S_ACK: if (sd_ack) begin
            sd_rd <= 0;
            sd_wr <= 0;
            state <= S_DONE;
        end
        S_DONE: if (~sd_ack) begin
            if (reading & ~remounted) slot_valid[sd_slot] <= 1;
            reading <= 0;
            scan <= 0;
            state <= S_SCAN;
        end
        default: state <= S_SCAN;
    endcase

    if (mount[buf_drive]) begin
        slot_valid <= 0;
        slot_dirty <= 0;
        remounted <= 1;
    end
end

endmodule
