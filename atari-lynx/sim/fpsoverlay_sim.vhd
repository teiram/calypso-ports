-- Simulation stand-in: no overlay (ghdl cannot synthesise the original's port ranges).
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity fpsoverlay is
   port
   (
      clk            : in  std_logic;
      overlay_on     : in  std_logic;
      pixel_out_addr : out integer range 0 to 16319;
      pixel_out_data : out std_logic_vector(11 downto 0);
      pixel_out_we   : out std_logic;
      pixel_in_addr  : in  integer range 0 to 16319;
      pixel_in_data  : in  std_logic_vector(11 downto 0);
      pixel_in_we    : in  std_logic;
      pixel_x        : in  integer range 0 to 159;
      pixel_y        : in  integer range 0 to 101;
      HzcountBCD     : in  unsigned(7 downto 0);
      FPScountBCD    : in  unsigned(7 downto 0)
   );
end entity;

architecture sim of fpsoverlay is
begin
   pixel_out_addr <= pixel_in_addr;
   pixel_out_data <= pixel_in_data;
   pixel_out_we   <= pixel_in_we;
end architecture;
