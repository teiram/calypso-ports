----------------------------------------------------------------------------------
-- Galaksija keyboard emulator
-- The io controller gives the PS2 codes of the keys
-- but the KR (row select) and KS (column out) emulate the original Galaksija keyboard
-- LINE_IN (when '0') pulls the KS0 line low in row 0, where the tape input is.
-- If not used, it can be left open since the default value is '1'.
----------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

entity galaksija_keyboard_v2 is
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
end galaksija_keyboard_v2;

architecture rtl of galaksija_keyboard_v2 is
    -- Galaksija keyboard array, row * 8 + column. '0' is pressed
    signal key_array : std_logic_vector(63 downto 0) := (others => '1');
    -- 63 is not a key
    signal KEY : integer range 0 to 63 := 63;
    signal STROBE_D : std_logic := '0';
    signal PRESSED_D : std_logic := '0';

    signal CODE : std_logic_vector(8 downto 0);
    signal CTRL, ALT, DEL, SHIFT_RIGHT : std_logic := '0';
begin
    CODE <= KEY_EXTENDED & KEY_CODE;

    process (CLK)
    begin
        if rising_edge(CLK) then
            STROBE_D <= KEY_STROBE;
            PRESSED_D <= KEY_PRESSED;
            if KEY_STROBE = '1' then
                case CODE is
                    when "0" & X"1C" => KEY <= 1; -- A
                    when "0" & X"32" => KEY <= 2; -- B
                    when "0" & X"21" => KEY <= 3; -- C
                    when "0" & X"23" => KEY <= 4; -- D
                    when "0" & X"24" => KEY <= 5; -- E
                    when "0" & X"2B" => KEY <= 6; -- F
                    when "0" & X"34" => KEY <= 7; -- G
                    when "0" & X"33" => KEY <= 8; -- H
                    when "0" & X"43" => KEY <= 9; -- I
                    when "0" & X"3B" => KEY <= 10; -- J
                    when "0" & X"42" => KEY <= 11; -- K
                    when "0" & X"4B" => KEY <= 12; -- L
                    when "0" & X"3A" => KEY <= 13; -- M
                    when "0" & X"31" => KEY <= 14; -- N
                    when "0" & X"44" => KEY <= 15; -- O
                    when "0" & X"4D" => KEY <= 16; -- P
                    when "0" & X"15" => KEY <= 17; -- Q
                    when "0" & X"2D" => KEY <= 18; -- R
                    when "0" & X"1B" => KEY <= 19; -- S
                    when "0" & X"2C" => KEY <= 20; -- T
                    when "0" & X"3C" => KEY <= 21; -- U
                    when "0" & X"2A" => KEY <= 22; -- V
                    when "0" & X"1D" => KEY <= 23; -- W
                    when "0" & X"22" => KEY <= 24; -- X
                    when "0" & X"35" => KEY <= 25; -- Y
                    when "0" & X"1A" => KEY <= 26; -- Z
                    when "0" & X"29" => KEY <= 31; -- SPACE
                    when "0" & X"45" => KEY <= 32; -- 0
                    when "0" & X"16" => KEY <= 33; -- 1
                    when "0" & X"1E" => KEY <= 34; -- 2
                    when "0" & X"26" => KEY <= 35; -- 3
                    when "0" & X"25" => KEY <= 36; -- 4
                    when "0" & X"2E" => KEY <= 37; -- 5
                    when "0" & X"36" => KEY <= 38; -- 6
                    when "0" & X"3D" => KEY <= 39; -- 7
                    when "0" & X"3E" => KEY <= 40; -- 8
                    when "0" & X"46" => KEY <= 41; -- 9
                    when "0" & X"4C" => KEY <= 42; -- ;
                    when "0" & X"54" => KEY <= 43; -- : (PS2 equ = [)
                    when "0" & X"41" => KEY <= 44; -- ,
                    when "0" & X"55" => KEY <= 45; -- =
                    when "0" & X"71" => KEY <= 46; -- .
                    when "0" & X"49" => KEY <= 46; -- .
                    when "0" & X"5A" => KEY <= 48; -- ret
                    when "0" & X"12" => KEY <= 53; -- shift (left)
                    when "0" & X"59" => KEY <= 53; -- shift (right)
                    when "0" & X"4A" => KEY <= 47; -- /
                    when "0" & X"66" => KEY <= 29; -- left = backspace
                    when "0" & X"76" => KEY <= 49; -- brk = esc
                    when "1" & X"75" => KEY <= 27; -- UP
                    when "1" & X"72" => KEY <= 28; -- DOWN
                    when "1" & X"6B" => KEY <= 29; -- LEFT
                    when "1" & X"74" => KEY <= 30; -- RIGHT
                    when "1" & X"4A" => KEY <= 47; -- /
                    when "1" & X"69" => KEY <= 49; -- brk = end
                    when "1" & X"6C" => KEY <= 50; -- rpt = home
                    when "1" & X"71" => KEY <= 51; -- del
                    when "1" & X"7D" => KEY <= 52; -- lst = page up
                    when others => KEY <= 63;
                end case;

                case KEY_CODE is
                    when X"14" => CTRL <= KEY_PRESSED;
                    when X"11" => ALT <= KEY_PRESSED;
                    when X"71" => DEL <= KEY_PRESSED;
                    when X"59" => SHIFT_RIGHT <= KEY_PRESSED;
                    when others => null;
                end case;
            end if;
            if STROBE_D = '1' then
                key_array(KEY) <= not PRESSED_D;
            end if;

            NMI_n <= not (CTRL and ALT and SHIFT_RIGHT);
            RST_n <= not (CTRL and ALT and DEL);
        end if;
    end process;

    process (KR, key_array, LINE_IN)
    begin
        KS <= "11111111";
        for row in 0 to 7 loop
            if KR(row) = '0' then
                KS <= key_array(row * 8 + 7 downto row * 8);
            end if;
        end loop;
        if KR(0) = '0' then
            KS(0) <= LINE_IN;
        end if;
    end process;
end rtl;
