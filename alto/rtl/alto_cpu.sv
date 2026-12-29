// Xerox Alto II microprocessor: 16 tasks, and microcode in 2K of ROM and 1K of
// RAM, or in 1K of ROM and 3K of RAM.
// Section numbers refer to the Alto Hardware Manual.
//
// A microcycle (170 ns) takes 8 clocks, numbered by ph:
//   0-3  fetch the microinstruction and read the registers
//   4-5  bus, ALU and shifter
//   6    commit (exec), or wait for the memory
//   7    left to the devices for their own events

module alto_cpu(
    input clk,
    input reset,
    input [2:0] ph,

    // 3K of control RAM and 8 banks of S registers. Only changes in reset
    input ram3k,

    // Wakeup requests of the tasks
    input [15:0] wakeup,

    // Devices
    output exec,
    output [3:0] task_cur,
    output [3:0] task_next,
    output task_change,
    output [3:0] f1,
    output [3:0] f2,
    output [2:0] bs,
    output use_const,
    output [15:0] bus,
    input [15:0] dev_bus,
    input [9:0] dev_next,
    output soft_reset,

    // Memory. A read returns the words addr and addr^1
    output mem_rd,
    output mem_wr,
    output [17:0] mem_addr,
    output [15:0] mem_din,
    input [15:0] mem_dout0,
    input [15:0] mem_dout1,

    // Memory mapped devices
    input [63:0] keys,
    input [15:0] utilin
);

    localparam [3:0] F1_MAR = 4'd1;
    localparam [3:0] F1_TASK = 4'd2;
    localparam [3:0] F1_LSH = 4'd4;
    localparam [3:0] F1_RSH = 4'd5;
    localparam [3:0] F1_LCY8 = 4'd6;
    localparam [3:0] F1_CONST = 4'd7;
    localparam [3:0] F1_SWMODE = 4'd8;
    localparam [3:0] F1_WRTRAM = 4'd9;
    localparam [3:0] F1_RDRAM = 4'd10;
    localparam [3:0] F1_RMR = 4'd11;
    localparam [3:0] F1_SRB = 4'd13;
    localparam [3:0] F1_STARTF = 4'd15;

    localparam [3:0] F2_BUSEQ0 = 4'd1;
    localparam [3:0] F2_SHLT0 = 4'd2;
    localparam [3:0] F2_SHEQ0 = 4'd3;
    localparam [3:0] F2_BUS = 4'd4;
    localparam [3:0] F2_ALUCY = 4'd5;
    localparam [3:0] F2_MD = 4'd6;
    localparam [3:0] F2_CONST = 4'd7;
    localparam [3:0] F2_BUSODD = 4'd8;
    localparam [3:0] F2_MAGIC = 4'd9;
    localparam [3:0] F2_DNS = 4'd10;
    localparam [3:0] F2_ACDEST = 4'd11;
    localparam [3:0] F2_IR = 4'd12;
    localparam [3:0] F2_IDISP = 4'd13;
    localparam [3:0] F2_ACSOURCE = 4'd14;

    localparam [2:0] BS_READ_R = 3'd0;
    localparam [2:0] BS_LOAD_R = 3'd1;
    localparam [2:0] BS_READ_S = 3'd3;
    localparam [2:0] BS_LOAD_S = 3'd4;
    localparam [2:0] BS_MD = 3'd5;
    localparam [2:0] BS_DISP = 3'd7;

    // Microcode banks. ROM1 and RAM1 are never together
    localparam [1:0] ROM0 = 2'd0;
    localparam [1:0] ROM1 = 2'd1;
    localparam [1:0] RAM1 = 2'd1;
    localparam [1:0] RAM0 = 2'd2;
    localparam [1:0] RAM2 = 2'd3;

    // These bits have the opposite polarity when the RAM is accessed as data
    localparam [31:0] RAM_INVERT = 32'h00088400;

    /////////////////  STATE  /////////////////////////

    reg [31:0] mir;
    reg [11:0] mpc;
    reg [11:0] task_mpc[16];
    reg [3:0] ctask;
    reg [3:0] ntask;
    reg task_switched;
    reg fetch;
    reg [9:0] next_or;
    reg swmode;

    reg [15:0] t;
    reg [15:0] l;
    reg [15:0] m;
    reg [15:0] ir;
    reg alu_c0;
    reg skip;
    reg carry;

    reg [15:0] cram_addr;
    reg rdram;
    reg wrtram;
    reg [15:0] rmr;
    reg boot;

    /////////////////  FETCH  /////////////////////////

    reg [31:0] ucode_rom[2048];
    initial $readmemh("rtl/ucode_rom.hex", ucode_rom);
    (* ramstyle = "no_rw_check" *) reg [31:0] ucode_ram[3072];

    reg [31:0] rom_q;
    reg [31:0] ram_q;
    reg [31:0] ram_data_q;
    wire ram_we;
    reg [15:0] alu_r;

    always @(posedge clk) rom_q <= ucode_rom[mpc[10:0]];
    // As data the banks are in order: RAM0, RAM1 and RAM2
    wire [11:0] ram_fetch = {mpc[11:10] == RAM2, mpc[11:10] == RAM1, mpc[9:0]};
    wire [1:0] cram_bank = ram3k ? cram_addr[13:12] : 2'd0;
    wire [11:0] cram_word = {cram_bank, cram_addr[9:0]};
    wire cram_ok = ~cram_addr[11] & cram_bank != 2'd3;

    always @(posedge clk) ram_q <= ucode_ram[ram_fetch];
    always @(posedge clk) begin
        if (ram_we) ucode_ram[cram_word] <= {m, alu_r} ^ RAM_INVERT;
        ram_data_q <= ucode_ram[cram_word];
    end

    wire [9:0] next_addr = mir[9:0] | next_or;
    reg [1:0] next_bank;

    // Tables of section 8.4
    always @(*) begin
        next_bank = mpc[11:10];
        if (swmode & ram3k) begin
            case (mpc[11:10])
                ROM0: next_bank = next_addr[8] ? (next_addr[7] ? RAM0 : RAM1) : (next_addr[7] ? RAM2 : RAM0);
                RAM0: next_bank = next_addr[8] ? RAM1 : (next_addr[7] ? RAM2 : ROM0);
                RAM1: next_bank = next_addr[8] ? RAM0 : (next_addr[7] ? RAM2 : ROM0);
                RAM2: next_bank = next_addr[8] ? RAM0 : (next_addr[7] ? RAM1 : ROM0);
            endcase
        end else if (swmode) begin
            case (mpc[11:10])
                ROM0: next_bank = next_addr[8] ? ROM1 : RAM0;
                ROM1: next_bank = next_addr[8] ? RAM0 : ROM0;
                default: next_bank = next_addr[8] ? ROM1 : ROM0;
            endcase
        end
    end

    /////////////////  DECODE  ////////////////////////

    wire [4:0] rsel = mir[31:27];
    wire [3:0] aluf = mir[26:23];
    assign bs = mir[22:20];
    assign f1 = mir[19:16];
    assign f2 = mir[15:12];
    wire load_t = mir[11];
    wire load_l = mir[10];

    wire emu = ctask == 4'd0;
    assign use_const = f1 == F1_CONST | f2 == F2_CONST;
    wire dns = emu & f2 == F2_DNS;

    // The emulator takes the accumulator number from the instruction
    reg [4:0] rsel_mod;
    always @(*) begin
        rsel_mod = rsel;
        if (emu & (f2 == F2_ACSOURCE | f2 == 4'd15)) rsel_mod[1:0] = rsel[1:0] | ~ir[14:13];
        if (emu & (f2 == F2_ACDEST | f2 == F2_DNS)) rsel_mod[1:0] = rsel[1:0] | ~ir[12:11];
    end

    (* ramstyle = "M9K, no_rw_check" *) reg [15:0] r_file[32];
    (* ramstyle = "M9K, no_rw_check" *) reg [15:0] s_file[256];
    reg [2:0] s_bank;
    reg [15:0] const_rom[256];
    reg [3:0] acs_rom[256];
    initial $readmemh("rtl/const_rom.hex", const_rom);
    initial $readmemh("rtl/acs_rom.hex", acs_rom);

    reg [15:0] r_q;
    reg [15:0] s_q;
    reg [15:0] const_q;
    reg [3:0] acs_q;
    wire r_we;
    wire s_we;
    reg [15:0] shift_r;

    always @(posedge clk) begin
        if (r_we) r_file[rsel_mod] <= shift_r;
        r_q <= r_file[rsel_mod];
    end

    always @(posedge clk) begin
        if (s_we) s_file[{s_bank, rsel}] <= m;
        s_q <= s_file[{s_bank, rsel}];
    end

    always @(posedge clk) const_q <= const_rom[{rsel, bs}];
    always @(posedge clk) acs_q <= acs_rom[{f2 == F2_IDISP, ir[14:8]}];

    /////////////////  MEMORY  ////////////////////////

    // Section 2.3. The cycle that loads MAR is number 1
    reg [3:0] mem_cycle;
    reg [15:0] mar;
    reg [1:0] mar_bank;
    reg second_word;
    reg mem_io;
    reg [15:0] io_dout0;
    reg [15:0] io_dout1;
    reg [3:0] bank_reg[16];

    wire read_md = ~use_const & bs == BS_MD;
    wire load_mar = f1 == F1_MAR;
    wire store_md = f2 == F2_MD & ~load_mar;
    wire stall = (read_md & mem_cycle < 4'd5) |
                 (load_mar & mem_cycle < 4'd6) |
                 (store_md & mem_cycle < 4'd3);

    wire [15:0] mem_word0 = mem_io ? io_dout0 : mem_dout0;
    wire [15:0] mem_word1 = mem_io ? io_dout1 : mem_dout1;
    wire [15:0] md = second_word ? mem_word1 : mem_word0;

    function [15:0] io_read;
        input [15:0] a;
        input [3:0] bank;
        begin
            io_read = 16'd0;
            if (a[15:2] == 14'h3F86) io_read = utilin;
            if (a[15:2] == 14'h3F87) begin
                case (a[1:0])
                    2'd0: io_read = ~keys[15:0];
                    2'd1: io_read = ~keys[31:16];
                    2'd2: io_read = ~keys[47:32];
                    2'd3: io_read = ~keys[63:48];
                endcase
            end
            if (a[15:4] == 12'hFFE) io_read = {12'hFFF, bank};
        end
    endfunction

    // The word written in cycle 4 after another one in cycle 3 is the other
    // half of the double word. There is no memory cycle for later ones
    wire [15:0] store_addr = {mar[15:1], mar[0] ^ (second_word & mem_cycle == 4'd4)};
    wire store_ok = exec & store_md & mem_cycle < 4'd5;
    wire [3:0] task_bank = bank_reg[ctask];
    wire [1:0] ref_bank = f2 == F2_MD ? task_bank[1:0] : task_bank[3:2];

    assign mem_rd = exec & load_mar & ~&alu_r[15:9];
    assign mem_wr = store_ok & ~&store_addr[15:9];
    assign mem_addr = load_mar ? {ref_bank, alu_r} : {mar_bank, store_addr};
    assign mem_din = bus;

    /////////////////  BUS  ///////////////////////////

    // Every source that is not selected gives ones: the bus is a wired AND
    reg [15:0] bus_mux;
    always @(*) begin
        bus_mux = 16'hFFFF;
        if (~use_const) begin
            case (bs)
                BS_READ_R: bus_mux = r_q;
                BS_LOAD_R: bus_mux = 16'h0000;
                BS_READ_S: if (emu) bus_mux = rsel == 5'd0 ? m : s_q;
                BS_MD: bus_mux = md;
                BS_DISP: bus_mux = {{8{ir[7] & |ir[9:8]}}, ir[7:0]};
                default: ;
            endcase
        end
        if (use_const | bs[2]) bus_mux = bus_mux & const_q;
        if (rdram & cram_ok)
            bus_mux = bus_mux & (cram_addr[10] ? ram_data_q[31:16] ^ RAM_INVERT[31:16] :
                                                 ram_data_q[15:0] ^ RAM_INVERT[15:0]);
        bus_mux = bus_mux & dev_bus;
    end

    reg [15:0] bus_r;
    assign bus = bus_r;

    /////////////////  ALU  ///////////////////////////

    reg [16:0] alu;
    wire [16:0] a = {1'b0, bus_r};
    wire [16:0] b = {1'b0, t};
    wire [16:0] nb = {1'b0, ~t};

    always @(*) begin
        case (aluf)
            4'd1: alu = b;
            4'd2: alu = a | b;
            4'd3: alu = a & b;
            4'd4: alu = a ^ b;
            4'd5: alu = a + 17'd1;
            4'd6: alu = a + 17'h0FFFF;
            4'd7: alu = a + b;
            4'd8: alu = a + nb + 17'd1;
            4'd9: alu = a + nb;
            4'd10: alu = a + b + 17'd1;
            4'd11: alu = a + {16'd0, skip};
            4'd12: alu = a & b;
            4'd13: alu = a & nb;
            default: alu = a;
        endcase
    end

    // Functions with a * in the table of section 2.1
    localparam [15:0] T_FROM_ALU = 16'h1C65;

    reg alu_c;

    /////////////////  SHIFTER  ///////////////////////

    // Nova carry before the shift: function of the instruction and of the
    // carry of the ALU
    reg carry_in;
    always @(*) begin
        case (ir[5:4])
            2'd0: carry_in = carry;
            2'd1: carry_in = 1'b0;
            2'd2: carry_in = 1'b1;
            2'd3: carry_in = ~carry;
        endcase
    end
    wire dns_carry = carry_in ^ alu_c0;

    reg [15:0] shift;
    reg shift_carry;
    wire magic = emu & f2 == F2_MAGIC;

    always @(*) begin
        shift = l;
        shift_carry = dns_carry;
        case (f1)
            F1_LSH: begin
                shift = {l[14:0], dns ? dns_carry : magic & t[15]};
                shift_carry = l[15];
            end
            F1_RSH: begin
                shift = {dns ? dns_carry : magic & t[0], l[15:1]};
                shift_carry = l[0];
            end
            F1_LCY8: shift = {l[7:0], l[15:8]};
            default: ;
        endcase
    end

    reg shift_c;
    reg shift_zero;

    /////////////////  COMMIT  ////////////////////////

    assign exec = ph == 3'd6 & ~stall & ~reset;
    assign r_we = exec & ~use_const & bs == BS_LOAD_R & ~(dns & ir[3]);
    assign s_we = exec & ~use_const & emu & bs == BS_LOAD_S;
    assign ram_we = exec & wrtram & cram_ok;

    reg [9:0] next_mod;
    always @(*) begin
        next_mod = dev_next;
        case (f2)
            F2_BUSEQ0: next_mod[0] = bus_r == 16'd0;
            F2_SHLT0: next_mod[0] = shift_r[15];
            F2_SHEQ0: next_mod[0] = shift_zero;
            F2_BUS: next_mod = bus_r[9:0];
            F2_ALUCY: next_mod[0] = alu_c0;
            default: ;
        endcase
        if (emu) begin
            case (f2)
                F2_BUSODD: next_mod[0] = bus_r[0];
                F2_IR: next_mod[3:0] = {bus_r[15], bus_r[10:8]};
                F2_IDISP, F2_ACSOURCE: next_mod[3:0] = ir[15] ? {2'b00, ~ir[7:6]} : acs_q;
                default: ;
            endcase
        end
    end

    reg skip_next;
    always @(*) begin
        case (ir[2:0])
            3'd0: skip_next = 1'b0;
            3'd1: skip_next = 1'b1;
            3'd2: skip_next = ~shift_c;
            3'd3: skip_next = shift_c;
            3'd4: skip_next = shift_zero;
            3'd5: skip_next = ~shift_zero;
            3'd6: skip_next = shift_zero | ~shift_c;
            3'd7: skip_next = ~shift_zero & shift_c;
        endcase
    end

    // Section 2.4. The switch takes effect after one more instruction. TASK
    // does nothing in the first instruction after a switch
    reg [3:0] best_task;
    integer i;
    always @(*) begin
        best_task = 4'd0;
        for (i = 1; i < 16; i = i + 1)
            if (wakeup[i]) best_task = i[3:0];
    end

    assign task_cur = ctask;
    assign task_next = ntask;
    assign task_change = ctask != ntask;
    assign soft_reset = exec & boot;

    always @(posedge clk) begin
        case (ph)
            3'd0: begin
                if (fetch) mpc <= task_mpc[ctask];
                if (mem_cycle != 4'd15) mem_cycle <= mem_cycle + 4'd1;
            end
            3'd2: if (fetch) mir <= mpc[11] | (ram3k & mpc[10]) ? ram_q : rom_q;
            3'd3: if (fetch) task_mpc[ctask] <= {next_bank, next_addr};
            3'd4: bus_r <= bus_mux;
            3'd5: begin
                alu_r <= alu[15:0];
                alu_c <= alu[16];
                shift_r <= shift;
                shift_c <= shift_carry;
                shift_zero <= shift == 16'd0;
            end
            default: ;
        endcase

        if (ph == 3'd6) fetch <= ~stall;

        if (exec) begin
            rdram <= 1'b0;
            wrtram <= 1'b0;
            boot <= 1'b0;
            swmode <= 1'b0;
            next_or <= next_mod;

            // Memory
            if (load_mar) begin
                mem_cycle <= 4'd1;
                mar <= alu_r;
                mar_bank <= ref_bank;
                second_word <= 1'b0;
                mem_io <= &alu_r[15:9];
                io_dout0 <= io_read(alu_r, bank_reg[alu_r[3:0]]);
                io_dout1 <= io_read(alu_r ^ 16'd1, bank_reg[alu_r[3:0] ^ 4'd1]);
            end else if ((store_md & mem_cycle < 4'd5) | read_md) begin
                second_word <= ~second_word;
            end
            if (store_ok & store_addr[15:4] == 12'hFFE) bank_reg[store_addr[3:0]] <= bus_r[3:0];

            // Registers
            if (load_l) begin
                l <= alu_r;
                if (emu) m <= alu_r;
                alu_c0 <= alu_c;
            end
            if (load_t) begin
                t <= T_FROM_ALU[aluf] ? alu_r : bus_r;
                cram_addr <= alu_r;
            end

            // Emulator functions
            if (emu) begin
                case (f1)
                    F1_SWMODE: swmode <= 1'b1;
                    F1_WRTRAM: wrtram <= 1'b1;
                    F1_RDRAM: rdram <= 1'b1;
                    F1_RMR: rmr <= bus_r;
                    F1_SRB: s_bank <= ram3k ? bus_r[3:1] : 3'd0;
                    F1_STARTF: boot <= bus_r[15];
                    default: ;
                endcase
                if (f2 == F2_IR) begin
                    ir <= bus_r;
                    skip <= 1'b0;
                end
                if (dns) begin
                    skip <= skip_next;
                    if (~ir[3]) carry <= shift_c;
                end
            end

            // Tasks
            ctask <= ntask;
            task_switched <= task_change;
            if (f1 == F1_TASK & ~task_switched) ntask <= best_task;

            // Section 8.4: the tasks restart in the bank selected by RMR
            if (boot) begin
                for (i = 0; i < 16; i = i + 1) begin
                    task_mpc[i] <= {rmr[i] ? ROM0 : RAM0, 6'd0, i[3:0]};
                    bank_reg[i] <= 4'd0;
                end
                ctask <= 4'd0;
                ntask <= 4'd0;
                next_or <= 10'd0;
                swmode <= 1'b0;
                rmr <= 16'hFFFF;
            end
        end

        if (reset) begin
            for (i = 0; i < 16; i = i + 1) begin
                task_mpc[i] <= {ROM0, 6'd0, i[3:0]};
                bank_reg[i] <= 4'd0;
            end
            mir <= 32'd0;
            mpc <= 12'd0;
            ctask <= 4'd0;
            ntask <= 4'd0;
            task_switched <= 1'b1;
            fetch <= 1'b0;
            next_or <= 10'd0;
            swmode <= 1'b0;
            s_bank <= 3'd0;
            t <= 16'd0;
            l <= 16'd0;
            m <= 16'd0;
            ir <= 16'd0;
            alu_c0 <= 1'b0;
            skip <= 1'b0;
            carry <= 1'b0;
            cram_addr <= 16'd0;
            rdram <= 1'b0;
            wrtram <= 1'b0;
            rmr <= 16'hFFFF;
            boot <= 1'b0;
            mem_cycle <= 4'd15;
            mar <= 16'd0;
            mar_bank <= 2'd0;
            second_word <= 1'b0;
            mem_io <= 1'b1;
            io_dout0 <= 16'hFFFF;
            io_dout1 <= 16'hFFFF;
        end
    end

endmodule
