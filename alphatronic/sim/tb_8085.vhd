-- Testbench for T8085se: a unit program for the 8085 extensions (MOS = false)
-- or the alphatronic MOS ROM booting to its prompt (MOS = true). See run.sh.
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
use std.textio.all;
use IEEE.std_logic_textio.all;

entity tb_8085 is
	generic(
		ROMFILE : string := "unit.hex";
		MOS     : boolean := false;
		CYCLES  : integer := 2000000;   -- simulation clocks (the CPU runs on every 2nd)
		RAMTOP  : integer := 16#8000#;  -- writes from here up are dropped (the MOS sizes RAM by writing)
		TRACE   : boolean := false      -- log VRAM / CRTC writes and sampled PCs
	);
end tb_8085;

architecture sim of tb_8085 is
	type mem_t is array(0 to 65535) of std_logic_vector(7 downto 0);

	impure function load(name : string) return mem_t is
		file f : text open read_mode is name;
		variable l : line;
		variable b : std_logic_vector(7 downto 0);
		variable m : mem_t := (others => x"00");
		variable i : integer := 0;
	begin
		while not endfile(f) loop
			readline(f, l);
			hread(l, b);
			m(i) := b;
			i := i + 1;
		end loop;
		return m;
	end function;

	signal mem : mem_t := load(ROMFILE);
	signal clk : std_logic := '0';
	signal reset_n : std_logic := '0';
	signal cen : std_logic := '0';
	signal cnt : unsigned(3 downto 0) := (others => '0');
	signal m1_n, mreq_n, iorq_n, rd_n, wr_n, halt_n, inte, inta_n, sod : std_logic;
	signal a : std_logic_vector(15 downto 0);
	signal di, do : std_logic_vector(7 downto 0);
	signal rst55, rst65, rst75, trap, sid : std_logic := '0';
	signal wr_d : std_logic := '1';
	signal rd_d : std_logic := '1';
	signal ncyc : integer := 0;
	signal hc : integer := 0;
	signal vc : integer := 0;
	signal delay : integer := 0;
begin
	clk <= not clk after 10.4 ns;

	cpu : entity work.T8085se
		port map(
			RESET_n => reset_n, CLK => clk, CLKEN => cen, READY => '1',
			INTR => '0', INTA_n => inta_n,
			RST55 => rst55, RST65 => rst65, RST75 => rst75, TRAP => trap,
			SID => sid, SOD => sod,
			M1_n => m1_n, MREQ_n => mreq_n, IORQ_n => iorq_n, RD_n => rd_n, WR_n => wr_n,
			HALT_n => halt_n, INTE => inte, A => a, DI => di, DO => do);

	di <= mem(to_integer(unsigned(a))) when mreq_n = '0' else
	      x"00" when iorq_n = '0' and m1_n = '1' else
	      x"FF";

	process(clk)
		variable l : line;
		variable stim : integer;
		variable row : string(1 to 80);
		variable c : integer;
		variable r : integer;
	begin
		if rising_edge(clk) then
			ncyc <= ncyc + 1;
			cnt <= cnt + 1;
			cen <= '1' when cnt(0) = '1' else '0';
			if ncyc = 100 then reset_n <= '1'; end if;
			wr_d <= wr_n;
			rd_d <= rd_n;
			rst75 <= '0';
			trap <= '0';

			-- memory writes, ROM below 1800h
			if wr_n = '0' and mreq_n = '0' and unsigned(a) >= x"1800" and to_integer(unsigned(a)) < RAMTOP then
				mem(to_integer(unsigned(a))) <= do;
			end if;

			if MOS then
				-- raster scaled to the 1-in-2 CPU enable: 381 clocks (190 CPU cycles, 64 us at 3 MHz) per line
				if hc = 380 then
					hc <= 0;
					vc <= 0 when vc = 311 else vc + 1;
				else
					hc <= hc + 1;
				end if;
				rst55 <= '1' when hc >= 312 and hc < 358 else '0';   -- HSYN
				rst65 <= '0' when vc >= 294 and vc < 297 else '1';     -- /VSYN
				if wr_n = '0' and wr_d = '1' and iorq_n = '0' then
					write(l, string'("OUT ")); hwrite(l, a(7 downto 0)); write(l, string'(",")); hwrite(l, do);
					write(l, string'(" t=")); write(l, ncyc); writeline(output, l);
				end if;
				if rd_n = '0' and rd_d = '1' and iorq_n = '0' and m1_n = '1' then
					write(l, string'("IN  ")); hwrite(l, a(7 downto 0)); write(l, string'(" t=")); write(l, ncyc); writeline(output, l);
				end if;
				if TRACE and wr_n = '0' and wr_d = '1' and mreq_n = '0' and a(15 downto 12) = x"3" and (do /= x"20" or a(11 downto 4) = x"FF") then
					write(l, string'("VW ")); hwrite(l, a); write(l, string'(" ")); hwrite(l, do);
					if unsigned(do) > 32 and unsigned(do) < 127 then write(l, string'(" '") & character'val(to_integer(unsigned(do))) & string'("'")); end if;
					writeline(output, l);
				end if;
				if TRACE and rd_n = '0' and rd_d = '1' and m1_n = '0' and (ncyc mod 1000000) < 4 then
					write(l, string'("PC ")); hwrite(l, a); write(l, string'(" SP ")); write(l, ncyc); writeline(output, l);
				end if;
				if ncyc = CYCLES - 1 then
					-- screen order as the 5027 shows it: top row = (R6 + 1) mod 24
					for y in 0 to 23 loop
						r := (to_integer(unsigned(mem(16#3FF6#)(5 downto 0))) + 1 + y) mod 24;
						for col in 0 to 79 loop
							c := to_integer(unsigned(mem(16#3000# + r * 128 + col)(6 downto 0)));
							if c < 32 or c = 127 then c := 46; end if;
							row(col + 1) := character'val(c);
						end loop;
						write(l, string'("|")); write(l, row); write(l, string'("|")); writeline(output, l);
					end loop;
					write(l, string'("5027 regs:"));
					for i in 0 to 15 loop write(l, string'(" ")); hwrite(l, mem(16#3FF0# + i)); end loop;
					writeline(output, l);
					write(l, string'("last PC=")); hwrite(l, a); writeline(output, l);
					std.env.stop;
				end if;
			else
				if rd_n = '0' and rd_d = '1' and m1_n = '0' and ncyc < 0 then
					write(l, string'("M1 ")); hwrite(l, a); write(l, string'(" ")); hwrite(l, di);
					write(l, string'(" iorq=")); write(l, iorq_n); write(l, string'(" halt=")); write(l, halt_n); write(l, string'(" t=")); write(l, ncyc); writeline(output, l);
				end if;
				if wr_n = '0' and wr_d = '1' and iorq_n = '0' then
					case a(7 downto 0) is
					when x"F0" =>
						write(l, string'("RIM ")); hwrite(l, do); write(l, string'(" SOD=")); write(l, sod); writeline(output, l);
					when x"F2" =>
						write(l, string'("ISR ")); hwrite(l, do); writeline(output, l);
						if do = x"34" then rst65 <= '0'; end if;
						if do = x"2C" then rst55 <= '0'; end if;
					when x"F1" =>
						stim := to_integer(unsigned(do));
						write(l, string'("STIM ")); write(l, stim); writeline(output, l);
						case stim is
						when 1 => delay <= 2000;
						when 2 => rst55 <= '1'; rst75 <= '1';
						when 3 =>
							write(l, string'("SOD=")); write(l, sod); writeline(output, l);
							sid <= '1'; rst55 <= '0'; trap <= '1';
						when others => std.env.stop;
						end case;
					when others => null;
					end case;
				end if;
				if delay > 0 then
					delay <= delay - 1;
					if delay = 1 then
						write(l, string'("halt_n=")); write(l, halt_n); writeline(output, l);
						rst55 <= '1'; rst65 <= '1'; rst75 <= '1';
					end if;
				end if;
				if ncyc = CYCLES - 1 then
					write(l, string'("TIMEOUT PC=")); hwrite(l, a); writeline(output, l);
					std.env.stop;
				end if;
			end if;
		end if;
	end process;
end sim;
