--
-- Calypso
-- Copyright (c) 2025 - Manuel Teira
-- Copyright (c) 2017-2020 - Victor Trucco
-- Copyright (c) 2015 Fabio Belavenuto

--
-- All rights reserved
--
-- Redistribution and use in source and synthezised forms, with or without
-- modification, are permitted provided that the following conditions are met:
--
-- Redistributions of source code must retain the above copyright notice,
-- this list of conditions and the following disclaimer.
--
-- Redistributions in synthesized form must reproduce the above copyright
-- notice, this list of conditions and the following disclaimer in the
-- documentation and/or other materials provided with the distribution.
--
-- Neither the name of the author nor the names of other contributors may
-- be used to endorse or promote products derived from this software without
-- specific prior written permission.
--
-- THIS CODE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
-- AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO,
-- THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR
-- PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE AUTHOR OR CONTRIBUTORS BE
-- LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR
-- CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF
-- SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS
-- INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN
-- CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE)
-- ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
-- POSSIBILITY OF SUCH DAMAGE.
--
-- You are responsible for any legal issues arising from your use of this code.

-- This program is free software: you can redistribute it and/or modify
-- it under the terms of the GNU General Public License as published by
-- the Free Software Foundation, either version 3 of the License, or
-- (at your option) any later version.
--
-- This program is distributed in the hope that it will be useful,
-- but WITHOUT ANY WARRANTY; without even the implied warranty of
-- MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
-- GNU General Public License for more details.
--
-- You should have received a copy of the GNU General Public License
-- along with this program.  If not, see <http://www.gnu.org/licenses/>.
--

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity trs80 is
    port (
        clock_i : in std_logic;
        por_i : in std_logic;
        reset_i : in std_logic;
        
        -- RAM
        ram_addr_o : out std_logic_vector(15 downto 0);
        ram_data_out_i : in std_logic_vector(7 downto 0);
        ram_data_in_o : out std_logic_vector(7 downto 0);
        ram_rd_o : out std_logic;
        ram_wr_o : out std_logic;
        
        -- ROM
        rom_addr_o : out std_logic_vector(13 downto 0);
        rom_data_out_i : in std_logic_vector(7 downto 0);
        rom_rd_o : out std_logic;
        
        -- Video
        video_bit_o : out std_logic;
        video_hs_n_o : out std_logic;
        video_vs_n_o : out std_logic;
        pix_hcnt_o : out std_logic_vector(9 downto 0);
        pix_vcnt_o : out std_logic_vector(8 downto 0);
        
        -- Audio
        sound_o : out std_logic_vector(1 downto 0);
        
        -- Cassete
        cas500_i : in std_logic;
        cas1500_i : in std_logic;
        
        -- Keyboard
        kb_rows_o : out std_logic_vector(7 downto 0);
        kb_columns_i : in std_logic_vector(7 downto 0);
        
        -- Bus
        bus_a_o : out std_logic_vector(7 downto 0);
        bus_d_io : inout std_logic_vector(7 downto 0);
        bus_in_n_o : out std_logic;
        bus_out_n_o : out std_logic;
        bus_reset_n_o : out std_logic;
        bus_int_n_i : in std_logic;
        bus_wait_n_i : in std_logic;
        bus_extiosel_n_i : in std_logic;
        bus_m1_n_o : out std_logic;
        bus_iorq_n_o : out std_logic;
        bus_enextio_n_o : out std_logic;
        
        img_mounted : in std_logic_vector(3 downto 0);
        img_size : in std_logic_vector(31 downto 0);

        sd_lba : out std_logic_vector(31 downto 0);
        sd_rd : out std_logic_vector(3 downto 0);
        sd_wr : out std_logic_vector(3 downto 0);
        sd_ack : in std_logic;
        sd_buff_addr : in std_logic_vector(8 downto 0);
        sd_buff_dout : in std_logic_vector(7 downto 0);
        sd_buff_din : out std_logic_vector(7 downto 0);
        sd_dout_strobe : in std_logic;
        disk_active_o : out std_logic;

        -- Debug
        D_cpu_a_o : out std_logic_vector(15 downto 0);
        D_track_num_o : out std_logic_vector(5 downto 0);
        D_track_ram_addr_o: out std_logic_vector(12 downto 0);
        D_track_ram_we_o : out std_logic;
        D_error_o : out   std_logic
    );
end;

architecture Behavior of trs80 is

    component disk is
    port (
        clk : in std_logic;
        por : in std_logic;
        reset : in std_logic;

        addr : in std_logic_vector(1 downto 0);
        din : in std_logic_vector(7 downto 0);
        fdc_rd : in std_logic;
        fdc_wr : in std_logic;
        nmi_wr : in std_logic;
        drv_wr : in std_logic;
        fdc_dout : out std_logic_vector(7 downto 0);
        nmi_dout : out std_logic_vector(7 downto 0);
        wait_n : out std_logic;
        nmi_n : out std_logic;

        img_mounted : in std_logic_vector(3 downto 0);
        img_size : in std_logic_vector(31 downto 0);

        sd_lba : out std_logic_vector(31 downto 0);
        sd_rd : out std_logic_vector(3 downto 0);
        sd_wr : out std_logic_vector(3 downto 0);
        sd_ack : in std_logic;
        sd_buff_addr : in std_logic_vector(8 downto 0);
        sd_buff_dout : in std_logic_vector(7 downto 0);
        sd_buff_din : out std_logic_vector(7 downto 0);
        sd_buff_wr : in std_logic;

        active : out std_logic
    );
    end component;

    -- Clocks
    signal clock_video_s : std_logic;
    signal clock_cpu_s : std_logic;

    -- Reset
    signal reset_n_s : std_logic;

    -- CPU signals
    signal cpu_addr_s : std_logic_vector(15 downto 0);
    signal cpu_d_s : std_logic_vector(7 downto 0);
    signal cpu_data_in_s : std_logic_vector(7 downto 0);
    signal cpu_data_out_s : std_logic_vector(7 downto 0);
    signal cpu_wait_n_s : std_logic := '1';
    signal cpu_irq_n_s : std_logic;
    signal cpu_nmi_n_s : std_logic;
    signal cpu_busreq_n_s : std_logic;
    signal cpu_m1_n_s : std_logic;
    signal cpu_mreq_n_s : std_logic;
    signal cpu_iorq_n_s : std_logic;
    signal cpu_rd_n_s : std_logic;
    signal cpu_wr_n_s : std_logic;

    -- Memory buses
    signal vram_addr_s : std_logic_vector(9 downto 0);
    signal vram_dout_s : std_logic_vector(7 downto 0);
    signal vram_cpu_dout_s : std_logic_vector(7 downto 0);
    signal vram_we_s : std_logic;
    signal vram_en_s : std_logic;
    signal ram_en_s : std_logic;
    signal rom_en_s : std_logic;

    -- I/O selects
    signal io_en_s : std_logic;
    signal rd_intstatus_en_s : std_logic;
    signal rd_nmistatus_en_s : std_logic;
    signal rs232_in_en_s : std_logic;
    signal rtcin_en_s : std_logic;
    signal diskin_en_s : std_logic;
    signal ax04_en_s : std_logic;
    signal lp_in_en_s : std_logic;
    signal cas_in_en_s : std_logic;
    
    signal wr_int_maskreg_en_s : std_logic;
    signal wr_nmi_maskreg_en_s : std_logic;

    signal rs232_out_en_s : std_logic;
    signal mod_out_en_s : std_logic;
    signal diskout_en_s : std_logic;
    signal drv_sel_en_s : std_logic;
    signal lp_out_en_s : std_logic;
    signal cas_out_en_s : std_logic;

    -- I/O regs
    signal rd_intstatus_reg_s : std_logic_vector(7 downto 0);
    signal rs232_in_reg_s : std_logic_vector(7 downto 0);
    signal lp_in_reg_s : std_logic_vector(7 downto 0);
    signal cas_in_reg_s : std_logic_vector(7 downto 0);
    signal wr_intmask_reg_s : std_logic_vector(6 downto 0);
    alias enrtc_a : std_logic is wr_intmask_reg_s(2);

    
    signal rs232_out_reg_s : std_logic_vector(7 downto 0);
    signal mod_out_reg_s : std_logic_vector(5 downto 1);
    signal lp_out_reg_s : std_logic_vector(7 downto 0);
    signal cas_out_reg_s : std_logic_vector(1 downto 0);

    -- RTC tick
    signal rtc_vdrv_s : std_logic;
    signal rtc_int_status_s : std_logic;
    signal rtc_int_n_s : std_logic;

    -- Cassete
    signal cas500_bit_s : std_logic;
    signal casintf_s : std_logic;
    signal casintr_s : std_logic;
    signal cas_int_n_s : std_logic;

    -- Expansion bus
    signal bus_int_n_s  : std_logic;
    signal bus_wait_n_s : std_logic;

    -- Floppy
    signal fdc_data_out_s : std_logic_vector(7 downto 0);
    signal nmi_status_s : std_logic_vector(7 downto 0);
    signal fdc_wait_n_s : std_logic;

    -- Teclado
    signal kb_en_s : std_logic;

    -- Video
    signal video_bit_s : std_logic;
    signal video_hs_n_s : std_logic;
    signal video_vs_n_s : std_logic;

    -- AX04
    signal ax04_q : std_logic;

begin

    ---------
    -- CPU
    ---------
    cpu: entity work.T80a
    generic map (
        Mode => 0
    )
    port map (
        RESET_n => reset_n_s,
        CLK_n => clock_cpu_s,
        A => cpu_addr_s,
        DI => cpu_data_in_s,
        DO => cpu_data_out_s,
        WAIT_n => cpu_wait_n_s,
        INT_n => cpu_irq_n_s,
        NMI_n => cpu_nmi_n_s,
        M1_n => cpu_m1_n_s,
        MREQ_n => cpu_mreq_n_s,
        IORQ_n => cpu_iorq_n_s,
        RD_n => cpu_rd_n_s,
        WR_n => cpu_wr_n_s,
        RFSH_n => open,
        HALT_n => open,
        BUSRQ_n => '1',
        BUSAK_n => open
    );

    ----------------
    -- VRAM
    ----------------
    vram: entity work.dpram
    generic map (
        addr_width_g => 10
    )
    port map (
        clk_a_i => clock_i,
        we_i => vram_we_s,
        addr_a_i => cpu_addr_s(9 downto 0),
        data_a_i => cpu_data_out_s,
        data_a_o => vram_cpu_dout_s,

        clk_b_i => clock_video_s,
        addr_b_i => vram_addr_s,
        data_b_o => vram_dout_s
    );

    ----------------
    -- Video Generator
    ----------------
    gvideo: entity work.trs_video
    port map (
        clock_i => clock_video_s,
        reset_i => reset_i,
        modsel_i => mod_out_reg_s(2),
        enaltset_i => mod_out_reg_s(3),
        vram_d_i => vram_dout_s,
        vram_a_o => vram_addr_s,
        video_bit_o => video_bit_s,
        video_hs_n_o => video_hs_n_s,
        video_vs_n_o => video_vs_n_s,
        pix_hcnt_o => pix_hcnt_o,
        pix_vcnt_o => pix_vcnt_o
    );

    -- Disk interface
    disk_if : disk
    port map (
        clk => clock_i,
        por => por_i,
        reset => reset_i,

        addr => cpu_addr_s(1 downto 0),
        din => cpu_data_out_s,
        fdc_rd => diskin_en_s,
        fdc_wr => diskout_en_s,
        nmi_wr => wr_nmi_maskreg_en_s,
        drv_wr => drv_sel_en_s,
        fdc_dout => fdc_data_out_s,
        nmi_dout => nmi_status_s,
        wait_n => fdc_wait_n_s,
        nmi_n => cpu_nmi_n_s,

        img_mounted => img_mounted,
        img_size => img_size,

        sd_lba => sd_lba,
        sd_rd => sd_rd,
        sd_wr => sd_wr,
        sd_ack => sd_ack,
        sd_buff_addr => sd_buff_addr,
        sd_buff_dout => sd_buff_dout,
        sd_buff_din => sd_buff_din,
        sd_buff_wr => sd_dout_strobe,

        active => disk_active_o
    );

    -- Video clock (10 MHz)
    process (reset_i, clock_i)
    begin
        if reset_i = '1' then
            clock_video_s  <= '0';
        elsif rising_edge(clock_i) then
            clock_video_s <= not clock_video_s;
        end if;
    end process;

    -- CPU clock (2 MHz)
    process (clock_i)
        variable cnt : integer range 0 to 4 := 0;
    begin
        if rising_edge(clock_i) then
            if cnt = 4 then
                clock_cpu_s <= not clock_cpu_s;
                cnt := 0;
            else
                cnt := cnt + 1;
            end if;
        end if;
    end process;

    -- RTC int
    process(reset_i, video_vs_n_s)
    begin
        if reset_i = '1' then
            rtc_vdrv_s <= '0';
        elsif falling_edge(video_vs_n_s) then
            rtc_vdrv_s <= not rtc_vdrv_s;
        end if;
    end process;

    process(rtcin_en_s, rtc_vdrv_s, enrtc_a)
    begin
        if rtcin_en_s = '1' or enrtc_a = '0' then
            rtc_int_status_s <= '1';
        elsif falling_edge(rtc_vdrv_s) then
            rtc_int_status_s <= '0';
        end if;
    end process;

    -- Cassete 1500 baud
    process(cas_in_en_s, cas1500_i)
    begin
        if cas_in_en_s = '1' then
            casintf_s <= '1';
        elsif falling_edge(cas1500_i) then
            casintf_s <= not wr_intmask_reg_s(1);
        end if;
    end process;

    process(cas_in_en_s, cas1500_i)
    begin
        if cas_in_en_s = '1' then
            casintr_s <= '1';
        elsif rising_edge(cas1500_i) then
            casintr_s <= not wr_intmask_reg_s(0);
        end if;
    end process;

    -- Cassete 500 baud
    process(cas_out_en_s, cas500_i)
    begin
        if cas_out_en_s = '1' then
            cas500_bit_s <= '0'; 
        elsif falling_edge(cas500_i) then
            cas500_bit_s <= '1';
        end if;
    end process;

    -- CPU control
    reset_n_s <= not reset_i;
    cpu_irq_n_s <= rtc_int_n_s and cas_int_n_s and bus_int_n_s;
    cpu_wait_n_s <= bus_wait_n_s and fdc_wait_n_s;
    
    -- Memory selection
    rom_en_s <= '1' when cpu_mreq_n_s = '0' and cpu_rd_n_s = '0' and cpu_addr_s < X"3800" 
        else '0'; -- 0000 - 37FF (RO)
    kb_en_s <= '1' when cpu_mreq_n_s = '0' and cpu_rd_n_s = '0' and cpu_addr_s(15 downto 10) = "001110"
        else '0'; -- 3800 - 3BFF (RO)
    vram_en_s <= '1' when cpu_mreq_n_s = '0' and cpu_addr_s(15 downto 10) = "001111"
        else '0'; -- 3C00 a 3FFF (RW)
    ram_en_s <= '1' when cpu_mreq_n_s = '0' and cpu_addr_s(15 downto 14) /= "00"
        else '0'; -- 4000 - FFFF (RW)

    -- I/O selection
    io_en_s <= '1' when cpu_m1_n_s = '1' and cpu_iorq_n_s = '0' else '0';
    rd_intstatus_en_s <= '1' when io_en_s = '1' and cpu_rd_n_s = '0' and cpu_addr_s(7 downto 2) = X"E" & "00"
        else '0'; -- E0..E3
    rd_nmistatus_en_s <= '1' when io_en_s = '1' and cpu_rd_n_s = '0' and cpu_addr_s(7 downto 2) = X"E" & "01"
        else '0'; -- E4..E7
    rs232_in_en_s <= '1' when io_en_s = '1' and cpu_rd_n_s = '0' and cpu_addr_s(7 downto 2) = X"E" & "10"
        else '0'; -- E8..EB
    rtcin_en_s <= '1' when io_en_s = '1' and cpu_rd_n_s = '0' and cpu_addr_s(7 downto 2) = X"E" & "11"
        else '0'; -- EC..EF
    diskin_en_s <= '1' when io_en_s = '1' and cpu_rd_n_s = '0' and cpu_addr_s(7 downto 2) = X"F" & "00"
        else '0'; -- F0..F3
    ax04_en_s <= '1' when io_en_s = '1' and cpu_rd_n_s = '0' and cpu_addr_s(7 downto 2) = X"F" & "01"
        else '0'; -- F4..F7
    lp_in_en_s <= '1' when io_en_s = '1' and cpu_rd_n_s = '0' and cpu_addr_s(7 downto 2) = X"F" & "10"
        else '0'; -- F8..FB
    cas_in_en_s <= '1' when io_en_s = '1' and cpu_rd_n_s = '0' and cpu_addr_s(7 downto 2) = X"F" & "11"
        else '0'; -- FC..FF

    wr_int_maskreg_en_s <= '1' when io_en_s = '1' and cpu_wr_n_s = '0' and cpu_addr_s(7 downto 2) = X"E" & "00"
        else '0'; -- E0..E3
    wr_nmi_maskreg_en_s <= '1' when io_en_s = '1' and cpu_wr_n_s = '0' and cpu_addr_s(7 downto 2) = X"E" & "01"
        else '0'; -- E4..E7
    rs232_out_en_s <= '1' when io_en_s = '1' and cpu_wr_n_s = '0' and cpu_addr_s(7 downto 2) = X"E" & "10"
        else '0'; -- E8..EB
    mod_out_en_s <= '1' when io_en_s = '1' and cpu_wr_n_s = '0' and cpu_addr_s(7 downto 2) = X"E" & "11"
        else '0'; -- EC..EF
    diskout_en_s <= '1' when io_en_s = '1' and cpu_wr_n_s = '0' and cpu_addr_s(7 downto 2) = X"F" & "00"
        else '0'; -- F0..F3
    drv_sel_en_s <= '1' when io_en_s = '1' and cpu_wr_n_s = '0' and cpu_addr_s(7 downto 2) = X"F" & "01"
        else '0'; -- F4..F7
    lp_out_en_s <= '1' when io_en_s = '1' and cpu_wr_n_s = '0' and cpu_addr_s(7 downto 2) = X"F" & "10"
        else '0'; -- F8..FB
    cas_out_en_s <= '1' when io_en_s = '1' and cpu_wr_n_s = '0' and cpu_addr_s(7 downto 2) = X"F" & "11"
        else '0'; -- FC..FF

    -- I/O registers
    rd_intstatus_reg_s <= "1111" & bus_int_n_i & rtc_int_status_s & casintf_s & casintr_s; -- 0 = IRQ ongoing
    rs232_in_reg_s <= (others => '1');
    lp_in_reg_s <= (others => '1');
    cas_in_reg_s <= cas500_bit_s & '1' & mod_out_reg_s & cas1500_i;

    -- I/O writing
    process(reset_i, clock_i, cpu_data_out_s, wr_int_maskreg_en_s, rs232_out_en_s,
                mod_out_en_s, lp_out_en_s, cas_out_en_s)
    begin
        if reset_i = '1' then
            wr_intmask_reg_s <= (others => '0');
            rs232_out_reg_s <= (others => '0');
            mod_out_reg_s <= (others => '0');
            lp_out_reg_s <= (others => '0');
            cas_out_reg_s <= (others => '0');
        elsif rising_edge(clock_i) then
            if wr_int_maskreg_en_s = '1' then
                wr_intmask_reg_s <= cpu_data_out_s(6 downto 0);
            elsif rs232_out_en_s = '1' then
                rs232_out_reg_s <= cpu_data_out_s;
            elsif mod_out_en_s = '1' then
                mod_out_reg_s <= cpu_data_out_s(5 downto 1);
            elsif lp_out_en_s = '1' then
                lp_out_reg_s <= cpu_data_out_s;
            elsif cas_out_en_s = '1' then
                cas_out_reg_s <= cpu_data_out_s(1 downto 0);
            end if;
        end if;
    end process;

    -- AX04
    process (reset_i, ax04_en_s)
    begin
        if reset_i = '1' then
            ax04_q <= '0';
        elsif falling_edge(ax04_en_s) then
            ax04_q <= not ax04_q;
        end if;
    end process;

    ram_data_in_o <= cpu_data_out_s;
    cpu_data_in_s <=
        -- Memory
        rom_data_out_i when rom_en_s = '1' else
        kb_columns_i when kb_en_s = '1' else
        vram_cpu_dout_s when vram_en_s = '1' else
        ram_data_out_i when ram_en_s = '1' else
        -- I/O
        rd_intstatus_reg_s when rd_intstatus_en_s = '1' else
        rs232_in_reg_s when rs232_in_en_s = '1' else
        nmi_status_s when rd_nmistatus_en_s = '1' else
        fdc_data_out_s when diskin_en_s = '1' else
        lp_in_reg_s when lp_in_en_s = '1' else
        cas_in_reg_s when cas_in_en_s = '1' else
        bus_d_io when bus_extiosel_n_i = '0' else
        (others => '1');

    -- ROM
    rom_addr_o <= cpu_addr_s(13 downto 0) when cpu_addr_s < X"3000" else
        cpu_addr_s(13 downto 12) & ax04_q & cpu_addr_s(10 downto 0);
    rom_rd_o <= '1' when rom_en_s = '1' and cpu_rd_n_s = '0' else '0';

    -- VRAM
    vram_we_s <= '1' when vram_en_s = '1' and cpu_wr_n_s = '0' else '0';

    -- RAM
    ram_addr_o <= cpu_addr_s(15 downto 0);
    ram_rd_o <= '1' when ram_en_s = '1' and cpu_rd_n_s = '0' else '0';
    ram_wr_o <= '1' when ram_en_s = '1' and cpu_wr_n_s = '0' else '0';

    -- Audio
    sound_o <= cas_out_reg_s;

    -- Teclado
    kb_rows_o <= cpu_addr_s(7 downto 0);

    -- RTC int
    rtc_int_n_s <= '0' when rtc_int_status_s = '0' and enrtc_a = '1' else '1';

    -- Cassete
    cas_int_n_s <= casintr_s and casintf_s;
    
    bus_a_o <= cpu_addr_s(7 downto 0);
    bus_d_io <= cpu_data_out_s when bus_extiosel_n_i = '1' else (others => 'Z');
    bus_reset_n_o <= reset_n_s;
    bus_m1_n_o <= cpu_m1_n_s;
    bus_iorq_n_o <= cpu_iorq_n_s;
    bus_enextio_n_o <= not mod_out_reg_s(4);
    bus_in_n_o <= cpu_iorq_n_s or cpu_rd_n_s;
    bus_out_n_o <= cpu_iorq_n_s or cpu_wr_n_s;
    bus_int_n_s <= '0' when wr_intmask_reg_s(3) = '1' and bus_int_n_i = '0' else '1';
    bus_wait_n_s <= '0' when mod_out_reg_s(4) = '1' and bus_wait_n_i = '0' else '1';

    -- Video
    video_bit_o <= video_bit_s;
    video_hs_n_o <= video_hs_n_s;
    video_vs_n_o <= video_vs_n_s;

    -- Debug
    D_cpu_a_o <= cpu_addr_s;

end architecture;