----------------------------------------------------------------------------------
-- Galaksija
--
-- The circuit of the original computer: the Z80 draws the screen, its refresh
-- cycles read the video RAM. Everything runs on SYS_CLK, eight times the pixel
-- clock, and the pixel and CPU clocks are enables. The memories are synchronous
-- but answer in a fraction of a pixel, as the asynchronous chips did.
----------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.STD_LOGIC_ARITH.ALL;
use IEEE.STD_LOGIC_UNSIGNED.ALL;

entity galaksija is port(
    SYS_CLK : in std_logic;
    RESET_IN_n: in std_logic;
    KEY_STROBE : in std_logic;
    KEY_PRESSED : in std_logic;
    KEY_EXTENDED : in std_logic;
    KEY_CODE : in std_logic_vector(7 downto 0);
    BREAK : in std_logic;

    VIDEO_DATA : out std_logic;
    VIDEO_HSYNC: out std_logic;
    VIDEO_VSYNC: out std_logic;

    LINE_IN : in std_logic;
    -- Both bits drive the tape output, which is also the sound
    LINE_OUT : out std_logic_vector(1 downto 0);
    KBD_RD : out std_logic;
    TAPE_RD : out std_logic
);
end galaksija;

architecture rtl of galaksija is
    --
    -- Z80A signals
    --
    signal A : std_logic_vector(15 downto 0);
    signal DI : std_logic_vector(7 downto 0);
    signal DO : std_logic_vector(7 downto 0);

    signal RESET1_n : std_logic;
    signal RESET2_n : std_logic;
    signal RESET_n : std_logic := '0';

    signal RFSH_n : std_logic;
    signal MREQ_n : std_logic;
    signal IORQ_n : std_logic;
    signal M1_n : std_logic;
    signal WAIT_n : std_logic := '1';
    signal INT_n : std_logic;
    signal KBD_NMI_n : std_logic;
    signal NMI_n : std_logic;
    signal WR_n : std_logic;
    signal RD_n : std_logic;

    --
    -- Clock enables
    --
    signal PHASE : std_logic_vector(2 downto 0) := "000";
    signal PIX_RISE : std_logic;
    signal PIX_FALL : std_logic;
    signal CPU_CLK : std_logic;
    signal CPU_RISE : std_logic;
    signal CPU_FALL : std_logic;

    --
    -- Video timing
    --
    signal PDIV : std_logic_vector(3 downto 0) := "0000";
    signal HSYNC_DIV : std_logic_vector(9 downto 0) := "0000000000";
    signal VSYNC_DIV : std_logic_vector(9 downto 0) := "0000000001";

    signal HSYNC_Q_n : std_logic;
    signal VSYNC_Q_n : std_logic;

    signal INTACK : std_logic;
    signal INTACK_D : std_logic := '0';

    --
    -- Address decoder
    --
    signal DECODER_EN : std_logic;
    signal ROM_CS : std_logic;
    signal LATCH_KBD_CS : std_logic;
    signal RAM_CS1, RAM_CS2, RAM_CS3, RAM_CS4, RAM_CS : std_logic;
    signal RAM_BANK : std_logic_vector(1 downto 0);
    signal RAM_A7 : std_logic;
    signal RAM_A : std_logic_vector(12 downto 0);
    signal RAM_WR : std_logic;
    signal RAM_DATA: std_logic_vector(7 downto 0);
    signal ROM_DATA: std_logic_vector(7 downto 0);

    --
    -- Keyboard
    --
    signal KR : std_logic_vector(7 downto 0);   -- row select for keyboard
    signal KS : std_logic_vector(7 downto 0);   -- scanline for keyboard
    signal KSout : std_logic;

    --
    -- Character generator
    --
    signal LATCH_DATA : std_logic_vector(5 downto 0) := "111111";
    signal CHROM_A : std_logic_vector(10 downto 0);
    signal CHROM_D : std_logic_vector(7 downto 0);
    signal LOAD_SCAN_LINE : std_logic;
    signal SHREG : std_logic_vector(7 downto 0) := "11111111";

    --
    -- Components
    --
    component MMV is
        generic(Period : integer := 1000);
        port(
            CLK : in std_logic;
            CEN : in std_logic;
            TRIG : in std_logic;
            Q_n : out std_logic
        );
    end component MMV;

    component reset_gen is
        generic(CycleCount : integer := 1000000);
        port(
            RESET_n : out std_logic;
            CLK : in std_logic
        );
    end component reset_gen;

    component rom is
        port(
            address: in std_logic_vector(12 downto 0);
            clock: in std_logic;
            q: out std_logic_vector(7 downto 0)
        );
    end component rom;

    component charrom is
        port(
            address: in std_logic_vector(10 downto 0);
            clock: in std_logic;
            q: out std_logic_vector(7 downto 0)
        );
    end component charrom;

    component ram is
        port(
            address: in std_logic_vector(12 downto 0);
            clock: in std_logic;
            data: in std_logic_vector(7 downto 0);
            wren: in std_logic;
            q: out std_logic_vector(7 downto 0)
        );
    end component ram;

    component galaksija_keyboard_v2 is
        port(
            CLK : in std_logic;
            KEY_STROBE : in std_logic;
            KEY_PRESSED : in std_logic;
            KEY_EXTENDED : in std_logic;
            KEY_CODE : in std_logic_vector(7 downto 0);
            LINE_IN : in std_logic := '1';
            KR : in std_logic_vector(7 downto 0);
            KS : out std_logic_vector(7 downto 0);
            NMI_n : out std_logic;
            RST_n : out std_logic
        );
    end component galaksija_keyboard_v2;

begin

    --
    -- Clock management
    --
    process (SYS_CLK)
    begin
        if rising_edge(SYS_CLK) then
            PHASE <= PHASE + 1;
        end if;
    end process;

    PIX_RISE <= '1' when PHASE = "011" else '0';
    PIX_FALL <= '1' when PHASE = "111" else '0';

    -- This process implements the counters for frequency division in galaksija
    -- PDIV is a counter to 12 on the pixel clock giving 512Khz (6144khz -> 512Khz)
    -- HSYNC_DIV is a 10 bit counter up to 1024 giving divisors down to 500hz
    -- VSYNC_DIV is a ring counter to provide 10 states on HSYNC_DIV 500hz
    -- providing 10 50hz enablers on different phases
    process (SYS_CLK)
    begin
        if rising_edge(SYS_CLK) then
            if PIX_FALL = '1' then
                if PDIV = "1011" then
                    PDIV <= "0000";
                    HSYNC_DIV <= HSYNC_DIV + 1;
                    if HSYNC_DIV = "1111111111" then
                        VSYNC_DIV <= VSYNC_DIV(8 downto 0) & VSYNC_DIV(9);
                    end if;
                else
                    PDIV <= PDIV + 1;
                end if;
            end if;
        end if;
    end process;

    -- The CPU clock is half the pixel clock
    CPU_CLK <= PDIV(0);
    CPU_RISE <= PIX_FALL and not PDIV(0);
    CPU_FALL <= PIX_FALL and PDIV(0);

    --
    -- Reset generator
    --
    RST_GEN: reset_gen
    generic map(CycleCount => 1600)
    port map(
        RESET_n => RESET1_n,
        CLK => SYS_CLK
    );

    process (SYS_CLK)
    begin
        if rising_edge(SYS_CLK) then
            RESET_n <= RESET1_n and RESET2_n and RESET_IN_n;
        end if;
    end process;

    NMI_n <= KBD_NMI_n and not BREAK;

    --
    -- CPU instantation
    --
    CPU: entity work.T80pa
    generic map(Mode => 0)
    port map(
        RESET_n => RESET_n,
        CLK => SYS_CLK,
        CEN_p => CPU_RISE,
        CEN_n => CPU_FALL,
        WAIT_n => WAIT_n,
        INT_n => INT_n,
        NMI_n => NMI_n,
        BUSRQ_n => '1',
        M1_n => M1_n,
        MREQ_n => MREQ_n,
        IORQ_n => IORQ_n,
        RD_n => RD_n,
        WR_n => WR_n,
        RFSH_n => RFSH_n,
        A => A,
        DI => DI,
        DO => DO
    );

    --
    -- WAIT_n signal generator
    -- The interrupt ack leaves the Z80 waiting until the next HSYNC,
    -- to synchronize the video driver with the beam
    --
    INTACK <= not M1_n and not IORQ_n;

    process (SYS_CLK)
    begin
        if rising_edge(SYS_CLK) then
            INTACK_D <= INTACK;
            if HSYNC_Q_n = '0' then
                WAIT_n <= '1';
            elsif INTACK_D = '1' and INTACK = '0' then
                WAIT_n <= '0';
            end if;
        end if;
    end process;

    -- The interrupt happens 2/500 s after the vsync start (4 ms after)
    INT_n <= not VSYNC_DIV(1);

    -- Video sync signal generation
    -- These components just stretch the vsync and hsync signals as needed
    -- Simulating a monostable multivibrator (74HC123)
    -- HSYNC on the 5th divisor of 512khz -> 512 / 32 = 16khz
    -- HSYNC MMV C3 = 5 nF R12 = 390 T=1.95 us. 11,98 cycles at 6,144 Mhz
    HSYNC_MMV: MMV
    generic map(Period => 12)
    port map(
        CLK => SYS_CLK,
        CEN => PIX_RISE,
        TRIG => HSYNC_DIV(4),
        Q_n => HSYNC_Q_n
    );

    -- VSYNC on the shift register: 50hz
    -- VSYNC MMV C4 = 100 nF R13 = 27 K, T = 2.7 mS. 16588 cycles at 6,144 Mhz
    VSYNC_MMV: MMV
    generic map(Period => 16588)
    port map(
        CLK => SYS_CLK,
        CEN => PIX_RISE,
        TRIG => VSYNC_DIV(9),
        Q_n => VSYNC_Q_n
    );

    VIDEO_HSYNC <= HSYNC_Q_n;
    VIDEO_VSYNC <= VSYNC_Q_n;

    --
    -- Address decoder
    --
    DECODER_EN <= '1' when MREQ_n = '0' and RFSH_n = '1' and A(15 downto 14) = "00" else '0';

    ROM_CS <= '1' when DECODER_EN = '1' and A(13) = '0' else '0';
    -- Keyboard and latch address decoding
    LATCH_KBD_CS <= '1' when DECODER_EN = '1' and A(13 downto 11) = "100" else '0';

    -- The refresh reads the video RAM
    RAM_CS1 <= '1' when (DECODER_EN = '1' and A(13 downto 11) = "101") or RFSH_n = '0' else '0';
    RAM_CS2 <= '1' when DECODER_EN = '1' and A(13 downto 11) = "110" else '0';
    RAM_CS3 <= '1' when DECODER_EN = '1' and A(13 downto 11) = "111" else '0';
    -- Extended RAM (+2k)
    RAM_CS4 <= '1' when MREQ_n = '0' and RFSH_n = '1' and A(15 downto 11) = "01000" else '0';
    RAM_CS <= RAM_CS1 or RAM_CS2 or RAM_CS3 or RAM_CS4;

    RAM_BANK <= "00" when RAM_CS1 = '1' else
                "01" when RAM_CS2 = '1' else
                "10" when RAM_CS3 = '1' else
                "11";
    -- The refresh counter has 7 bits, the latch gives the eighth
    RAM_A7 <= A(7) or not LATCH_DATA(5);
    RAM_A <= RAM_BANK & A(10 downto 8) & RAM_A7 & A(6 downto 0);
    RAM_WR <= RAM_CS and not WR_n;

    --
    -- RAM and ROM
    --
    MRAM: ram
    port map(
        clock => SYS_CLK,
        address => RAM_A,
        data => DO,
        wren => RAM_WR,
        q => RAM_DATA
    );

    MROM: rom
    port map(
        clock => SYS_CLK,
        address => A(12 downto 0),
        q => ROM_DATA
    );

    DI <= RAM_DATA when RAM_CS = '1' else
          ROM_DATA when ROM_CS = '1' else
          "1111111" & KSout when LATCH_KBD_CS = '1' else
          "11111111";

    --
    -- Keyboard.
    --
    -- Select keyboard row
    process (A, LATCH_KBD_CS)
    begin
        KR <= "11111111";
        if LATCH_KBD_CS = '1' then
            KR(conv_integer(A(5 downto 3))) <= '0';
        end if;
    end process;

    KBD_RD <= LATCH_KBD_CS and not RD_n;
    TAPE_RD <= '1' when LATCH_KBD_CS = '1' and RD_n = '0' and A(5 downto 0) = "000000" else '0';

    -- Multiplex the keyboard scanlines
    KSout <= KS(conv_integer(A(2 downto 0)));

    --
    -- PC Keyboard
    --
    PS2_KBD: galaksija_keyboard_v2
    port map(
        CLK => SYS_CLK,
        NMI_n => KBD_NMI_n,
        KEY_STROBE => KEY_STROBE,
        KEY_PRESSED => KEY_PRESSED,
        KEY_EXTENDED => KEY_EXTENDED,
        KEY_CODE => KEY_CODE,
        LINE_IN => LINE_IN,
        KR => KR,
        KS => KS,
        RST_n => RESET2_n
    );

    --
    -- Character generator
    --
    -- Latch: scan line of the character and the eighth bit of the refresh address
    process (SYS_CLK)
    begin
        if rising_edge(SYS_CLK) then
            if KR(7) = '0' and WR_n = '0' then
                LATCH_DATA <= DO(7 downto 2);
            end if;
        end if;
    end process;

    -- The video driver changes both bits in opposition, and the output stays at the middle
    LINE_OUT <= LATCH_DATA(4) & LATCH_DATA(0);

    -- Character generator address
    CHROM_A <= LATCH_DATA(3 downto 0) & RAM_DATA(7) & RAM_DATA(5 downto 0);

    MCHARROM: charrom
    port map(
        clock => SYS_CLK,
        address => CHROM_A,
        q => CHROM_D
    );

    -- Video shift register. It is loaded once per refresh, in T4
    LOAD_SCAN_LINE <= not RFSH_n and not MREQ_n and CPU_CLK;

    process (SYS_CLK)
    begin
        if rising_edge(SYS_CLK) then
            if PIX_RISE = '1' then
                if LOAD_SCAN_LINE = '1' then
                    SHREG <= CHROM_D;
                else
                    SHREG <= '1' & SHREG(7 downto 1);
                end if;
            end if;
        end if;
    end process;

    VIDEO_DATA <= not SHREG(0) and HSYNC_Q_n and VSYNC_Q_n;

end rtl;
