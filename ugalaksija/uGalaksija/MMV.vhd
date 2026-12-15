----------------------------------------------------------------------------------
-- Monostable multivibrator emulation
-- The output is active for a time specified in CEN ticks
----------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

entity MMV is
    generic(Period : integer := 1000);
    port(
        CLK : in std_logic;
        CEN : in std_logic;
        TRIG : in std_logic;
        Q_n : out std_logic
    );
end MMV;

architecture rtl of MMV is
    signal dTRIG : std_logic := '1';
    signal Counter : integer range 0 to Period := 0;
begin
    process (CLK)
    begin
        if rising_edge(CLK) then
            if CEN = '1' then
                dTRIG <= TRIG;
                if dTRIG = '0' and TRIG = '1' then
                    Counter <= Period;
                elsif Counter > 0 then
                    Counter <= Counter - 1;
                end if;
            end if;
        end if;
    end process;

    Q_n <= '0' when Counter > 0 else '1';
end rtl;
