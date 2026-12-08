--------------------------------------------------------------------------------
-- 8085A on the T80 core (Mode 2), with a Z80 style bus as T80se.
--
-- Added to the 8080 mode of T80:
--   RIM / SIM (opcodes 20h / 30h), the RST 5.5 / 6.5 / 7.5 masks, the RST 7.5
--   edge latch, TRAP (non maskable, vector 0024h), SID / SOD.
-- Priority: TRAP, RST 7.5 (3Ch), RST 6.5 (34h), RST 5.5 (2Ch), INTR.
-- RST 5.5 / 6.5 / TRAP are sampled on CLK: drive them synchronous to CLK.
--
-- Interrupt acknowledge: T80 runs an M1 cycle with IORQ_n low for every
-- maskable interrupt. INTA_n is low only for INTR, whose opcode is read from DI.
-- For RST 5.5 / 6.5 / 7.5 the wrapper feeds RST 5 / 6 / 7 itself and T80 adds 4
-- to the vector: decode I/O with M1_n high and nothing is read from the bus.
-- T-state counts are the 8080 ones of T80, not the 8085 ones.
--------------------------------------------------------------------------------
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;

entity T8085se is
	port(
		RESET_n : in  std_logic;
		CLK     : in  std_logic;
		CLKEN   : in  std_logic;
		READY   : in  std_logic;
		INTR    : in  std_logic;
		INTA_n  : out std_logic;
		RST55   : in  std_logic;
		RST65   : in  std_logic;
		RST75   : in  std_logic;
		TRAP    : in  std_logic;
		SID     : in  std_logic;
		SOD     : out std_logic;
		M1_n    : out std_logic;
		MREQ_n  : out std_logic;
		IORQ_n  : out std_logic;
		RD_n    : out std_logic;
		WR_n    : out std_logic;
		HALT_n  : out std_logic;
		INTE    : out std_logic;
		A       : out std_logic_vector(15 downto 0);
		DI      : in  std_logic_vector(7 downto 0);
		DO      : out std_logic_vector(7 downto 0)
	);
end T8085se;

architecture rtl of T8085se is

	component T80
		generic(
			Mode   : integer := 0;
			IOWait : integer := 0
		);
		port(
			RESET_n    : in  std_logic;
			CLK_n      : in  std_logic;
			CEN        : in  std_logic;
			WAIT_n     : in  std_logic;
			INT_n      : in  std_logic;
			NMI_n      : in  std_logic;
			BUSRQ_n    : in  std_logic;
			M1_n       : out std_logic;
			IORQ       : out std_logic;
			NoRead     : out std_logic;
			Write      : out std_logic;
			RFSH_n     : out std_logic;
			HALT_n     : out std_logic;
			BUSAK_n    : out std_logic;
			A          : out std_logic_vector(15 downto 0);
			DInst      : in  std_logic_vector(7 downto 0);
			DI         : in  std_logic_vector(7 downto 0);
			DO         : out std_logic_vector(7 downto 0);
			MC         : out std_logic_vector(2 downto 0);
			TS         : out std_logic_vector(2 downto 0);
			IntCycle_n : out std_logic;
			IntE       : out std_logic;
			Stop       : out std_logic;
			REG        : out std_logic_vector(211 downto 0);
			RIM_DI     : in  std_logic_vector(7 downto 0);
			SIM_Stb    : out std_logic;
			RstHalf    : in  std_logic
		);
	end component;

	signal IntCycle_n : std_logic;
	signal NoRead     : std_logic;
	signal Write      : std_logic;
	signal IORQ       : std_logic;
	signal DI_Reg     : std_logic_vector(7 downto 0);
	signal DInst      : std_logic_vector(7 downto 0);
	signal MCycle     : std_logic_vector(2 downto 0);
	signal TState     : std_logic_vector(2 downto 0);
	signal REG        : std_logic_vector(211 downto 0);
	signal IntE_i     : std_logic;
	signal SIM_Stb    : std_logic;
	signal RIM_DI     : std_logic_vector(7 downto 0);

	signal mask       : std_logic_vector(2 downto 0);  -- M7.5, M6.5, M5.5
	signal i75        : std_logic;                     -- RST 7.5 latch
	signal rst75_d    : std_logic;
	signal sod_r      : std_logic;
	signal req        : std_logic_vector(3 downto 0);  -- 7.5, 6.5, 5.5, INTR
	signal sel        : std_logic_vector(1 downto 0);  -- 3: 7.5, 2: 6.5, 1: 5.5, 0: INTR
	signal sel_q      : std_logic_vector(1 downto 0);
	signal intcyc_d   : std_logic;
	signal INT_n      : std_logic;
	signal NMI_n      : std_logic;
	signal RstHalf    : std_logic;

begin

	-- the edge counts in the clock it is seen, so 7.5 keeps priority over a level rising with it
	req(3) <= (i75 or (RST75 and not rst75_d)) and not mask(2);
	req(2) <= RST65 and not mask(1);
	req(1) <= RST55 and not mask(0);
	req(0) <= INTR;

	sel <= "11" when req(3) = '1' else
	       "10" when req(2) = '1' else
	       "01" when req(1) = '1' else
	       "00";

	INT_n <= not (req(3) or req(2) or req(1) or req(0));
	NMI_n <= not TRAP;

	RIM_DI <= SID & i75 & RST65 & RST55 & IntE_i & mask;

	-- RST 5 / 6 / 7 for the half vectors, the bus for INTR
	DInst <= "111" & sel_q & "111" when IntCycle_n = '0' and sel_q /= "00" else DI;
	INTA_n <= '0' when IntCycle_n = '0' and sel_q = "00" and MCycle = "001" and (TState = "001" or TState = "010") else '1';

	RstHalf <= '1' when IntCycle_n = '0' and sel_q /= "00" else '0';

	SOD <= sod_r;
	INTE <= IntE_i;

	process (RESET_n, CLK)
	begin
		if RESET_n = '0' then
			mask <= "111";
			i75 <= '0';
			rst75_d <= '0';
			sod_r <= '0';
			sel_q <= "00";
			intcyc_d <= '1';
		elsif rising_edge(CLK) then
			rst75_d <= RST75;
			intcyc_d <= IntCycle_n;
			-- the source is fixed at the edge T80 starts the interrupt cycle
			if IntCycle_n = '1' then
				sel_q <= sel;
			end if;

			if RST75 = '1' and rst75_d = '0' then
				i75 <= '1';
			elsif IntCycle_n = '0' and intcyc_d = '1' and sel_q = "11" then
				i75 <= '0';
			end if;

			if SIM_Stb = '1' then
				if REG(3) = '1' then
					mask <= REG(2 downto 0);
				end if;
				if REG(4) = '1' then
					i75 <= '0';
				end if;
				if REG(6) = '1' then
					sod_r <= REG(7);
				end if;
			end if;
		end if;
	end process;

	u0 : T80
		generic map(
			Mode   => 2,
			IOWait => 0)
		port map(
			CEN        => CLKEN,
			M1_n       => M1_n,
			IORQ       => IORQ,
			NoRead     => NoRead,
			Write      => Write,
			RFSH_n     => open,
			HALT_n     => HALT_n,
			WAIT_n     => READY,
			INT_n      => INT_n,
			NMI_n      => NMI_n,
			RESET_n    => RESET_n,
			BUSRQ_n    => '1',
			BUSAK_n    => open,
			CLK_n      => CLK,
			A          => A,
			DInst      => DInst,
			DI         => DI_Reg,
			DO         => DO,
			MC         => MCycle,
			TS         => TState,
			IntCycle_n => IntCycle_n,
			IntE       => IntE_i,
			Stop       => open,
			REG        => REG,
			RIM_DI     => RIM_DI,
			SIM_Stb    => SIM_Stb,
			RstHalf    => RstHalf
		);

	-- bus strobes as T80se (WR_n in T3)
	process (RESET_n, CLK)
	begin
		if RESET_n = '0' then
			RD_n <= '1';
			WR_n <= '1';
			IORQ_n <= '1';
			MREQ_n <= '1';
			DI_Reg <= "00000000";
		elsif rising_edge(CLK) then
			if CLKEN = '1' then
				RD_n <= '1';
				WR_n <= '1';
				IORQ_n <= '1';
				MREQ_n <= '1';
				if MCycle = "001" then
					if TState = "001" or (TState = "010" and READY = '0') then
						RD_n <= not IntCycle_n;
						MREQ_n <= not IntCycle_n;
						IORQ_n <= IntCycle_n;
					end if;
				else
					if (TState = "001" or (TState = "010" and READY = '0')) and NoRead = '0' and Write = '0' then
						RD_n <= '0';
						IORQ_n <= not IORQ;
						MREQ_n <= IORQ;
					end if;
					if TState = "010" and Write = '1' then
						WR_n <= '0';
						IORQ_n <= not IORQ;
						MREQ_n <= IORQ;
					end if;
				end if;
				if TState = "010" and READY = '1' then
					DI_Reg <= DI;
				end if;
			end if;
		end if;
	end process;

end;
