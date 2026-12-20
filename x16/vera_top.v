//`default_nettype none

// Changes for the Calypso port:
// - The video memory is in the SDRAM. The renderers run at 50 MHz to make up for it
// - Synchronous bus for the CPU
// - Without composite video
module vera_top(
    input  wire        clk25,
    input  wire        clk50,
    input  wire        clk100,
    input  wire        clk50_en,        // edges of clk100 that are also of clk50
    input  wire        mem_ready,

    // Readers of the SDRAM: tiles and maps of the layers, sprites and CPU
    output wire  [5:0] mem_rd_req,
    output wire [89:0] mem_rd_addr,
    input  wire  [5:0] mem_rd_gnt,
    input  wire  [5:0] mem_rd_dv,
    input  wire        mem_rd_second,
    input  wire [31:0] mem_rd_data,
    output wire        mem_wr_req,
    output wire [14:0] mem_wr_addr,
    output wire [31:0] mem_wr_data,
    output wire  [3:0] mem_wr_mask,
    input  wire        mem_wr_gnt,
    output wire        mem_overflow,
    output wire        data_busy,       // DATA0 and DATA1 do not have their data yet
    output wire        fx_busy,         // in the modes of FX nothing can be done meanwhile
    output wire        queue_full,

    // CPU, with a pulse of clk25 at the end of each access
    input  wire  [4:0] bus_addr,
    input  wire        bus_rd,
    input  wire        bus_wr,
    input  wire  [7:0] bus_wrdata,
    output wire  [7:0] bus_rddata,
    output wire        irq_n,

    // VGA interface
    output reg  [3:0] vga_r,
    output reg  [3:0] vga_g,
    output reg  [3:0] vga_b,
    output reg        vga_hsync,
    output reg        vga_vsync,
    // 2026-06-21: added vga_de for HDMI sinks (ADV7513 needs DE).  Aligned
    // with vga_r/g/b through the same posedge-clk register stage in top.v.
    output reg        vga_de,
    // Opacity bit for the external MiSTer bitmap compositor: 1 = this pixel is
    // a VERA sprite/layer pixel (show VERA), 0 = transparent (show bitmap).
    // Aligned with vga_r/g/b through every register stage.
    output reg        vga_opaque,

    // SPI interface
    output wire       spi_sck,
    output wire       spi_mosi,
    input  wire       spi_miso,
    output wire       spi_ssel_n_sd,

    // Audio output
    output wire       audio_lrck,
    output wire       audio_bck,
    output wire       audio_data);

    localparam [7:0] VERA_VERSION_MAJOR = 8'd47;
    localparam [7:0] VERA_VERSION_MINOR = 8'd0;
    localparam [7:0] VERA_VERSION_PATCH = 8'd2;

    //////////////////////////////////////////////////////////////////////////
    // Synchronize external asynchronous reset signal to clk25 domain
    //////////////////////////////////////////////////////////////////////////
    reg [7:0] por_cnt_r = 0;
    always @(posedge clk25) if (!por_cnt_r[7]) por_cnt_r <= por_cnt_r + 8'd1;

    wire reset;
    reset_sync reset_sync_clk25(
        .async_rst_in(!por_cnt_r[7]),
        .clk(clk25),
        .reset_out(reset));

    wire clk = clk25;

    //////////////////////////////////////////////////////////////////////////
    // Bus accessible registers
    //////////////////////////////////////////////////////////////////////////
    // jyv 2026-07-07 (VERA FX): ADDR0/ADDR1, DATA0/DATA1, the increment
    // decoders and the internal-bus (ib_*) registers moved into the new
    // addr_data module (ported from vera-module v47.0.2), which also
    // implements the FX helpers.  They surface here as wires.
    wire [16:0] vram_addr_0_r;
    wire [16:0] vram_addr_1_r;
    wire        vram_addr_nib_0_r;
    wire        vram_addr_nib_1_r;
    wire  [3:0] vram_addr_incr_0_r;
    wire  [3:0] vram_addr_incr_1_r;
    wire        vram_addr_nib_incr_0_r;
    wire        vram_addr_nib_incr_1_r;
    wire        vram_addr_decr_0_r;
    wire        vram_addr_decr_1_r;
    wire  [7:0] vram_data0_r;
    wire  [7:0] vram_data1_r;

    wire [16:0] ib_addr_r;
    wire        ib_addr_nibble_r;
    wire        ib_4bit_mode_r;
    wire        ib_cache_write_enabled_r;
    wire        ib_transparency_enabled_r;
    wire        ib_one_byte_cache_cycling_r;
    wire [31:0] ib_mult_accum_cache32_r;
    wire  [7:0] ib_cache8_r;
    wire  [7:0] ib_wrdata_r;
    wire        ib_write_r;
    wire        ib_do_access_r;

    wire  [7:0] fx_fill_length_low;
    wire  [7:0] fx_fill_length_high;

    wire        fx_transparency_enabled;
    wire        fx_cache_write_enabled;
    wire        fx_cache_fill_enabled;
    wire        fx_one_byte_cache_cycling;
    wire        fx_16bit_hop;
    wire        fx_4bit_mode;
    wire  [1:0] fx_addr1_mode;

    reg        vram_addr_select_r,            vram_addr_select_next;
    // jyv 2026-06-28: widened from 1 bit to capture DCSEL so the X16 R49
    // KERNAL's screen_save_state can use DCSEL=2 to access FX_CTRL without
    // aliasing to DCSEL=0's DC_VIDEO.
    // jyv 2026-07-07 (VERA FX): widened again to the full 6 bits (CTRL bits
    // [6:1]) -- DCSEL 2-6 now select the real FX registers (addr_data) and
    // DCSEL 7-63 read back the VERA version, exactly like vera-module 47.x.
    reg  [5:0] dc_select_r,                   dc_select_next;
    reg        fpga_reconfigure_r,            fpga_reconfigure_next;
    reg        irq_enable_vsync_r,            irq_enable_vsync_next;
    reg        irq_enable_line_r,             irq_enable_line_next;
    reg        irq_enable_sprite_collision_r, irq_enable_sprite_collision_next;
    reg        irq_enable_audio_fifo_low_r,   irq_enable_audio_fifo_low_next;
    reg        irq_status_vsync_r,            irq_status_vsync_next;
    reg        irq_status_line_r,             irq_status_line_next;
    reg        irq_status_sprite_collision_r, irq_status_sprite_collision_next;
    reg  [8:0] irq_line_r,                    irq_line_next;
    reg        sprites_enabled_r,             sprites_enabled_next;
    reg        l0_enabled_r,                  l0_enabled_next;
    reg        l1_enabled_r,                  l1_enabled_next;

    reg        chroma_disable_r,              chroma_disable_next;
    // jyv 2026-07-07: DC_VIDEO bit 3 ("NTSC/RGB: 240p progressive", 47.x).
    // Register fidelity only -- the MiSTer scan-out is always VGA timing.
    reg        dc_progressive_r,              dc_progressive_next;
    reg  [7:0] dc_hscale_r,                   dc_hscale_next;
    reg  [7:0] dc_vscale_r,                   dc_vscale_next;
    reg  [7:0] dc_border_color_r,             dc_border_color_next;
    reg  [9:0] dc_active_hstart_r,            dc_active_hstart_next;
    reg  [9:0] dc_active_hstop_r,             dc_active_hstop_next;
    reg  [8:0] dc_active_vstart_r,            dc_active_vstart_next;
    reg  [8:0] dc_active_vstop_r,             dc_active_vstop_next;

    reg  [1:0] l0_color_depth_r,              l0_color_depth_next;
    reg        l0_bitmap_mode_r,              l0_bitmap_mode_next;
    reg        l0_attr_mode_r,                l0_attr_mode_next;
    reg        l0_tile_height_r,              l0_tile_height_next;
    reg        l0_tile_width_r,               l0_tile_width_next;
    reg  [1:0] l0_map_height_r,               l0_map_height_next;
    reg  [1:0] l0_map_width_r,                l0_map_width_next;
    reg  [7:0] l0_map_baseaddr_r,             l0_map_baseaddr_next;
    reg  [7:0] l0_tile_baseaddr_r,            l0_tile_baseaddr_next;
    reg [11:0] l0_hscroll_r,                  l0_hscroll_next;
    reg [11:0] l0_vscroll_r,                  l0_vscroll_next;

    reg  [1:0] l1_color_depth_r,              l1_color_depth_next;
    reg        l1_bitmap_mode_r,              l1_bitmap_mode_next;
    reg        l1_attr_mode_r,                l1_attr_mode_next;
    reg        l1_tile_height_r,              l1_tile_height_next;
    reg        l1_tile_width_r,               l1_tile_width_next;
    reg  [1:0] l1_map_height_r,               l1_map_height_next;
    reg  [1:0] l1_map_width_r,                l1_map_width_next;
    reg  [7:0] l1_map_baseaddr_r,             l1_map_baseaddr_next;
    reg  [7:0] l1_tile_baseaddr_r,            l1_tile_baseaddr_next;
    reg [11:0] l1_hscroll_r,                  l1_hscroll_next;
    reg [11:0] l1_vscroll_r,                  l1_vscroll_next;

    reg  [1:0] video_output_mode_r,           video_output_mode_next;

    reg  [7:0] audio_pcm_sample_rate_r,       audio_pcm_sample_rate_next;
    reg        audio_mode_stereo_r,           audio_mode_stereo_next;
    reg        audio_mode_16bit_r,            audio_mode_16bit_next;
    reg        audio_fifo_reset_r,            audio_fifo_reset_next;
    wire       audio_fifo_full;
    reg  [3:0] audio_pcm_volume_r,            audio_pcm_volume_next;
    reg  [7:0] audio_fifo_wrdata_r,           audio_fifo_wrdata_next;
    reg        audio_fifo_write_r,            audio_fifo_write_next;

    wire [3:0] sprite_collisions50;
    reg  [3:0] sprite_collisions;
    always @(posedge clk) sprite_collisions <= sprite_collisions50;
    wire       current_field;
    wire [7:0] vram_rddata;

    wire       audio_fifo_low;
    wire       audio_fifo_empty;
    wire       sprcol_irq;
    wire       vblank_pulse;
    wire       line_irq;
    wire [8:0] scanline;

    reg        spi_select_r,                  spi_select_next;
    reg        spi_slow_r,                    spi_slow_next;
    reg        spi_autotx_r,                  spi_autotx_next;
    // jyv 2026-07-07 (VERA FX): the old version_mode_r $7E-compat shim is
    // gone -- DCSEL is 6 bits now, so the ROM's VERA_CTRL=$7E lands on
    // DCSEL=63 which reads back the version bytes natively (like real 47.x).
    reg  [7:0] spi_txdata;
    reg        spi_txstart;
    wire       spi_busy;
    wire [7:0] spi_rxdata;
    reg        tx_pending;   // declared before first use (rddata $1F) -- ModelSim
                             // needs declare-before-use; updater logic is below.

    reg [7:0] rddata;
    always @* case (bus_addr)
        5'h00: rddata = vram_addr_select_r ? vram_addr_1_r[7:0] : vram_addr_0_r[7:0];
        5'h01: rddata = vram_addr_select_r ? vram_addr_1_r[15:8] : vram_addr_0_r[15:8];
        5'h02: rddata = vram_addr_select_r
                            ? {vram_addr_incr_1_r, vram_addr_decr_1_r, vram_addr_nib_incr_1_r, vram_addr_nib_1_r, vram_addr_1_r[16]}
                            : {vram_addr_incr_0_r, vram_addr_decr_0_r, vram_addr_nib_incr_0_r, vram_addr_nib_0_r, vram_addr_0_r[16]};
        5'h03: rddata = vram_data0_r;
        5'h04: rddata = vram_data1_r;
        5'h05: rddata = {1'b0, dc_select_r, vram_addr_select_r};

        5'h06: rddata = {irq_line_r[8], scanline[8], 2'b0, irq_enable_audio_fifo_low_r, irq_enable_sprite_collision_r, irq_enable_line_r, irq_enable_vsync_r};
        5'h07: rddata = {sprite_collisions,   audio_fifo_low,              irq_status_sprite_collision_r, irq_status_line_r, irq_status_vsync_r};
        5'h08: rddata = scanline[7:0];

        // jyv 2026-07-07 (VERA FX): $9F29-$9F2C bank by the full 6-bit DCSEL,
        // exactly like vera-module 47.x: 0 = DC_VIDEO etc., 1 = display
        // geometry, 2 = FX_CTRL readback, 5 = polygon fill length (read-only),
        // everything else (incl. 63) = version bytes 'V', major, minor, patch.
        5'h09: begin
            case (dc_select_r)
                6'd0: rddata = {current_field, sprites_enabled_r, l1_enabled_r, l0_enabled_r, dc_progressive_r, chroma_disable_r, video_output_mode_r};
                6'd1: rddata = dc_active_hstart_r[9:2];
                6'd2: rddata = {fx_transparency_enabled, fx_cache_write_enabled, fx_cache_fill_enabled, fx_one_byte_cache_cycling, fx_16bit_hop, fx_4bit_mode, fx_addr1_mode};
                default: rddata = 8'h56; // 'V'
            endcase
        end
        5'h0A: begin
            case (dc_select_r)
                6'd0: rddata = dc_hscale_r;
                6'd1: rddata = dc_active_hstop_r[9:2];
                default: rddata = VERA_VERSION_MAJOR;
            endcase
        end
        5'h0B: begin
            case (dc_select_r)
                6'd0: rddata = dc_vscale_r;
                6'd1: rddata = dc_active_vstart_r[8:1];
                6'd5: rddata = fx_fill_length_low;
                default: rddata = VERA_VERSION_MINOR;
            endcase
        end
        5'h0C: begin
            case (dc_select_r)
                6'd0: rddata = dc_border_color_r;
                6'd1: rddata = dc_active_vstop_r[8:1];
                6'd5: rddata = fx_fill_length_high;
                default: rddata = VERA_VERSION_PATCH;
            endcase
        end

        5'h0D: rddata = {l0_map_height_r, l0_map_width_r, l0_attr_mode_r, l0_bitmap_mode_r, l0_color_depth_r};
        5'h0E: rddata = l0_map_baseaddr_r;
        5'h0F: rddata = {l0_tile_baseaddr_r[7:2], l0_tile_height_r, l0_tile_width_r};
        5'h10: rddata = l0_hscroll_r[7:0];
        5'h11: rddata = {4'b0, l0_hscroll_r[11:8]};
        5'h12: rddata = l0_vscroll_r[7:0];
        5'h13: rddata = {4'b0, l0_vscroll_r[11:8]};

        5'h14: rddata = {l1_map_height_r, l1_map_width_r, l1_attr_mode_r, l1_bitmap_mode_r, l1_color_depth_r};
        5'h15: rddata = l1_map_baseaddr_r;
        5'h16: rddata = {l1_tile_baseaddr_r[7:2], l1_tile_height_r, l1_tile_width_r};
        5'h17: rddata = l1_hscroll_r[7:0];
        5'h18: rddata = {4'b0, l1_hscroll_r[11:8]};
        5'h19: rddata = l1_vscroll_r[7:0];
        5'h1A: rddata = {4'b0, l1_vscroll_r[11:8]};

        5'h1B: rddata = {audio_fifo_full, audio_fifo_empty, audio_mode_16bit_r, audio_mode_stereo_r, audio_pcm_volume_r};
        5'h1C: rddata = audio_pcm_sample_rate_r;
        5'h1D: rddata = 8'h00;

        5'h1E: rddata = spi_rxdata;
        // Report busy = spi_busy | tx_pending.  tx_pending covers the gap between the
        // CPU writing $9F3E (starting a transfer) and VERA's pipelined do_write
        // actually asserting spi_busy -- without it, R49's slow read polls busy too
        // early, sees "not busy", and reads the STALE previous byte (e.g. sector byte
        // 510 comes back 0x00).  On real HW busy asserts immediately; this restores
        // that behaviour on the MiSTer's pipelined bus.
        5'h1F: rddata = {spi_busy | tx_pending, 4'b0, spi_autotx_r, spi_slow_r, spi_select_r};
    endcase

    assign bus_rddata = rddata;

    // The busy bit has to be there in the next cycle of the CPU
    always @(posedge clk or posedge reset) begin
        if (reset)
            tx_pending <= 1'b0;
        else if ((bus_wr && bus_addr == 5'h1E) || (bus_rd && bus_addr == 5'h1E && spi_autotx_r))
            tx_pending <= 1'b1;
        else if (spi_busy)
            tx_pending <= 1'b0;
    end

    wire [3:0] irq_enable = {irq_enable_audio_fifo_low_r, irq_enable_sprite_collision_r, irq_enable_line_r, irq_enable_vsync_r};
    wire [3:0] irq_status = {audio_fifo_low,              irq_status_sprite_collision_r, irq_status_line_r, irq_status_vsync_r};

    assign irq_n = (irq_status & irq_enable) == 0;

    reg        do_read, do_write;
    reg  [4:0] access_addr;
    reg  [7:0] wrdata_r;
    always @(posedge clk) begin
        do_read     <= bus_rd;
        do_write    <= bus_wr;
        access_addr <= bus_addr;
        wrdata_r    <= bus_wrdata;
    end

    wire [7:0] write_data  = wrdata_r;

    always @* begin
        vram_addr_select_next            = vram_addr_select_r;
        dc_select_next                   = dc_select_r;
        fpga_reconfigure_next            = fpga_reconfigure_r;
        irq_enable_audio_fifo_low_next   = irq_enable_audio_fifo_low_r;
        irq_enable_vsync_next            = irq_enable_vsync_r;
        irq_enable_line_next             = irq_enable_line_r;
        irq_enable_sprite_collision_next = irq_enable_sprite_collision_r;
        irq_status_vsync_next            = irq_status_vsync_r;
        irq_status_line_next             = irq_status_line_r;
        irq_status_sprite_collision_next = irq_status_sprite_collision_r;
        irq_line_next                    = irq_line_r;
        sprites_enabled_next             = sprites_enabled_r;
        l0_enabled_next                  = l0_enabled_r;
        l1_enabled_next                  = l1_enabled_r;
        chroma_disable_next              = chroma_disable_r;
        dc_progressive_next              = dc_progressive_r;
        dc_hscale_next                   = dc_hscale_r;
        dc_vscale_next                   = dc_vscale_r;
        dc_border_color_next             = dc_border_color_r;
        dc_active_hstart_next            = dc_active_hstart_r;
        dc_active_hstop_next             = dc_active_hstop_r;
        dc_active_vstart_next            = dc_active_vstart_r;
        dc_active_vstop_next             = dc_active_vstop_r;
        l0_color_depth_next              = l0_color_depth_r;
        l0_bitmap_mode_next              = l0_bitmap_mode_r;
        l0_attr_mode_next                = l0_attr_mode_r;
        l0_tile_height_next              = l0_tile_height_r;
        l0_tile_width_next               = l0_tile_width_r;
        l0_map_height_next               = l0_map_height_r;
        l0_map_width_next                = l0_map_width_r;
        l0_map_baseaddr_next             = l0_map_baseaddr_r;
        l0_tile_baseaddr_next            = l0_tile_baseaddr_r;
        l0_hscroll_next                  = l0_hscroll_r;
        l0_vscroll_next                  = l0_vscroll_r;
        l1_color_depth_next              = l1_color_depth_r;
        l1_bitmap_mode_next              = l1_bitmap_mode_r;
        l1_attr_mode_next                = l1_attr_mode_r;
        l1_tile_height_next              = l1_tile_height_r;
        l1_tile_width_next               = l1_tile_width_r;
        l1_map_height_next               = l1_map_height_r;
        l1_map_width_next                = l1_map_width_r;
        l1_map_baseaddr_next             = l1_map_baseaddr_r;
        l1_tile_baseaddr_next            = l1_tile_baseaddr_r;
        l1_hscroll_next                  = l1_hscroll_r;
        l1_vscroll_next                  = l1_vscroll_r;
        video_output_mode_next           = video_output_mode_r;

        audio_pcm_sample_rate_next       = audio_pcm_sample_rate_r;
        audio_mode_stereo_next           = audio_mode_stereo_r;
        audio_mode_16bit_next            = audio_mode_16bit_r;
        audio_fifo_reset_next            = 0;
        audio_pcm_volume_next            = audio_pcm_volume_r;
        audio_fifo_wrdata_next           = audio_fifo_wrdata_r;
        audio_fifo_write_next            = 0;

        spi_select_next                  = spi_select_r;
        spi_slow_next                    = spi_slow_r;
        spi_autotx_next                  = spi_autotx_r;

        spi_txdata                       = write_data;
        spi_txstart                      = 0;

        // jyv 2026-07-07 (VERA FX): addresses 00-04 (ADDRx, DATA0/1) and the
        // DCSEL 2-6 banks of 09-0C are handled inside addr_data now.
        if (do_write) begin
            case (access_addr)
                5'h05: begin
                    fpga_reconfigure_next = write_data[7];
                    dc_select_next        = write_data[6:1];
                    vram_addr_select_next = write_data[0];
                end

                5'h06: begin
                    irq_line_next[8]                 = write_data[7];
                    irq_enable_audio_fifo_low_next   = write_data[3];
                    irq_enable_sprite_collision_next = write_data[2];
                    irq_enable_line_next             = write_data[1];
                    irq_enable_vsync_next            = write_data[0];
                end
                5'h07: begin
                    // Clear status bits
                    irq_status_sprite_collision_next = irq_status_sprite_collision_r & !write_data[2];
                    irq_status_line_next             = irq_status_line_r             & !write_data[1];
                    irq_status_vsync_next            = irq_status_vsync_r            & !write_data[0];
                end
                5'h08: irq_line_next[7:0] = write_data;

                // jyv 2026-06-28: $9F29-$9F2C writes are DCSEL-banked.
                // DCSEL=0 -> DC_VIDEO etc.  DCSEL=1 -> display geometry.
                // jyv 2026-07-07 (VERA FX): DCSEL 2-6 are the FX registers,
                // decoded inside addr_data (this case ignores them here, so
                // the X16 R49 KERNAL's `stz $9F29` under DCSEL=2 still can't
                // fall through and zero DC_VIDEO).
                5'h09: begin
                    if (dc_select_r == 6'd0) begin
                        sprites_enabled_next   = write_data[6];
                        l1_enabled_next        = write_data[5];
                        l0_enabled_next        = write_data[4];
                        dc_progressive_next    = write_data[3];
                        chroma_disable_next    = write_data[2];
                        video_output_mode_next = write_data[1:0];
                    end else if (dc_select_r == 3'd1) begin
                        dc_active_hstart_next[9:2] = write_data;
                        dc_active_hstart_next[1:0] = 0;
                    end
                    // else: ignore (no-op for DCSEL>=2)
                end
                5'h0A: begin
                    if (dc_select_r == 3'd0) begin
                        dc_hscale_next            = write_data;
                    end else if (dc_select_r == 3'd1) begin
                        dc_active_hstop_next[9:2] = write_data;
                        dc_active_hstop_next[1:0] = 0;
                    end
                    // else: ignore (no-op for DCSEL>=2)
                end
                5'h0B: begin
                    if (dc_select_r == 3'd0) begin
                        dc_vscale_next             = write_data;
                    end else if (dc_select_r == 3'd1) begin
                        dc_active_vstart_next[8:1] = write_data;
                        dc_active_vstart_next[0]   = 0;
                    end
                    // else: ignore (no-op for DCSEL>=2)
                end
                5'h0C: begin
                    if (dc_select_r == 3'd0) begin
                        dc_border_color_next      = write_data;
                    end else if (dc_select_r == 3'd1) begin
                        dc_active_vstop_next[8:1] = write_data;
                        dc_active_vstop_next[0]   = 0;
                    end
                    // else: ignore (no-op for DCSEL>=2)
                end

                5'h0D: begin
                    l0_map_height_next  = write_data[7:6];
                    l0_map_width_next   = write_data[5:4];
                    l0_attr_mode_next   = write_data[3];
                    l0_bitmap_mode_next = write_data[2];
                    l0_color_depth_next = write_data[1:0];
                end
                5'h0E: l0_map_baseaddr_next = write_data;
                5'h0F: begin
                    l0_tile_baseaddr_next[7:2] = write_data[7:2];
                    l0_tile_baseaddr_next[1:0] = 0;

                    l0_tile_height_next = write_data[1];
                    l0_tile_width_next  = write_data[0];
                end
                5'h10: l0_hscroll_next[7:0]  = write_data;
                5'h11: l0_hscroll_next[11:8] = write_data[3:0];
                5'h12: l0_vscroll_next[7:0]  = write_data;
                5'h13: l0_vscroll_next[11:8] = write_data[3:0];

                5'h14: begin
                    l1_map_height_next  = write_data[7:6];
                    l1_map_width_next   = write_data[5:4];
                    l1_attr_mode_next   = write_data[3];
                    l1_bitmap_mode_next = write_data[2];
                    l1_color_depth_next = write_data[1:0];
                end
                5'h15: l1_map_baseaddr_next = write_data;
                5'h16: begin
                    l1_tile_baseaddr_next[7:2] = write_data[7:2];
                    l1_tile_baseaddr_next[1:0] = 0;

                    l1_tile_height_next = write_data[1];
                    l1_tile_width_next  = write_data[0];
                end
                5'h17: l1_hscroll_next[7:0]  = write_data;
                5'h18: l1_hscroll_next[11:8] = write_data[3:0];
                5'h19: l1_vscroll_next[7:0]  = write_data;
                5'h1A: l1_vscroll_next[11:8] = write_data[3:0];

                5'h1B: begin
                    audio_fifo_reset_next       = write_data[7];
                    audio_mode_16bit_next       = write_data[5];
                    audio_mode_stereo_next      = write_data[4];
                    audio_pcm_volume_next       = write_data[3:0];
                end
                5'h1C: audio_pcm_sample_rate_next = write_data;
                5'h1D: begin
                    audio_fifo_wrdata_next = write_data;
                    audio_fifo_write_next  = 1;
                end

                5'h1E: spi_txstart = 1;
                5'h1F: begin
                    spi_autotx_next = write_data[2];
                    spi_slow_next   = write_data[1];
                    spi_select_next = write_data[0];
                end
            endcase
        end

        // SPI auto-tx function
        if (spi_autotx_r && access_addr == 5'h1E && do_read) begin
            spi_txdata = 8'hFF;
            spi_txstart = 1;
        end

        if (sprcol_irq) begin
            irq_status_sprite_collision_next = 1;
        end
        if (line_irq) begin
            irq_status_line_next = 1;
        end
        if (vblank_pulse) begin
            irq_status_vsync_next = 1;
        end
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            vram_addr_select_r            <= 0;
            dc_select_r                   <= 0;
            fpga_reconfigure_r            <= 0;
            irq_enable_audio_fifo_low_r   <= 0;
            irq_enable_vsync_r            <= 0;
            irq_enable_line_r             <= 0;
            irq_enable_sprite_collision_r <= 0;
            irq_status_vsync_r            <= 0;
            irq_status_line_r             <= 0;
            irq_status_sprite_collision_r <= 0;
            irq_line_r                    <= 0;
            sprites_enabled_r             <= 0;
            l0_enabled_r                  <= 0;
            l1_enabled_r                  <= 0;
            chroma_disable_r              <= 0;
            dc_progressive_r              <= 0;
            dc_hscale_r                   <= 8'd128;
            dc_vscale_r                   <= 8'd128;
            dc_border_color_r             <= 0;
            dc_active_hstart_r            <= 10'd0;
            dc_active_hstop_r             <= 10'd640;
            dc_active_vstart_r            <= 9'd0;
            dc_active_vstop_r             <= 9'd480;
            l0_color_depth_r              <= 0;
            l0_bitmap_mode_r              <= 0;
            l0_attr_mode_r                <= 0;
            l0_tile_height_r              <= 0;
            l0_tile_width_r               <= 0;
            l0_map_height_r               <= 0;
            l0_map_width_r                <= 0;
            l0_map_baseaddr_r             <= 0;
            l0_tile_baseaddr_r            <= 0;
            l0_hscroll_r                  <= 0;
            l0_vscroll_r                  <= 0;
            l1_color_depth_r              <= 0;
            l1_bitmap_mode_r              <= 0;
            l1_attr_mode_r                <= 0;
            l1_tile_height_r              <= 0;
            l1_tile_width_r               <= 0;
            l1_map_height_r               <= 0;
            l1_map_width_r                <= 0;
            l1_map_baseaddr_r             <= 0;
            l1_tile_baseaddr_r            <= 0;
            l1_hscroll_r                  <= 0;
            l1_vscroll_r                  <= 0;
            video_output_mode_r           <= 0;
            audio_pcm_sample_rate_r       <= 0;
            audio_mode_stereo_r           <= 0;
            audio_mode_16bit_r            <= 0;
            audio_fifo_reset_r            <= 0;
            audio_pcm_volume_r            <= 0;
            audio_fifo_wrdata_r           <= 0;
            audio_fifo_write_r            <= 0;
            spi_select_r                  <= 0;
            spi_slow_r                    <= 0;
            spi_autotx_r                  <= 0;

        end else begin
            vram_addr_select_r            <= vram_addr_select_next;
            dc_select_r                   <= dc_select_next;
            fpga_reconfigure_r            <= fpga_reconfigure_next;
            irq_enable_audio_fifo_low_r   <= irq_enable_audio_fifo_low_next;
            irq_enable_vsync_r            <= irq_enable_vsync_next;
            irq_enable_line_r             <= irq_enable_line_next;
            irq_enable_sprite_collision_r <= irq_enable_sprite_collision_next;
            irq_status_vsync_r            <= irq_status_vsync_next;
            irq_status_line_r             <= irq_status_line_next;
            irq_status_sprite_collision_r <= irq_status_sprite_collision_next;
            irq_line_r                    <= irq_line_next;
            sprites_enabled_r             <= sprites_enabled_next;
            l0_enabled_r                  <= l0_enabled_next;
            l1_enabled_r                  <= l1_enabled_next;
            chroma_disable_r              <= chroma_disable_next;
            dc_progressive_r              <= dc_progressive_next;
            dc_hscale_r                   <= dc_hscale_next;
            dc_vscale_r                   <= dc_vscale_next;
            dc_border_color_r             <= dc_border_color_next;
            dc_active_hstart_r            <= dc_active_hstart_next;
            dc_active_hstop_r             <= dc_active_hstop_next;
            dc_active_vstart_r            <= dc_active_vstart_next;
            dc_active_vstop_r             <= dc_active_vstop_next;
            l0_color_depth_r              <= l0_color_depth_next;
            l0_bitmap_mode_r              <= l0_bitmap_mode_next;
            l0_attr_mode_r                <= l0_attr_mode_next;
            l0_tile_height_r              <= l0_tile_height_next;
            l0_tile_width_r               <= l0_tile_width_next;
            l0_map_height_r               <= l0_map_height_next;
            l0_map_width_r                <= l0_map_width_next;
            l0_map_baseaddr_r             <= l0_map_baseaddr_next;
            l0_tile_baseaddr_r            <= l0_tile_baseaddr_next;
            l0_hscroll_r                  <= l0_hscroll_next;
            l0_vscroll_r                  <= l0_vscroll_next;
            l1_color_depth_r              <= l1_color_depth_next;
            l1_bitmap_mode_r              <= l1_bitmap_mode_next;
            l1_attr_mode_r                <= l1_attr_mode_next;
            l1_tile_height_r              <= l1_tile_height_next;
            l1_tile_width_r               <= l1_tile_width_next;
            l1_map_height_r               <= l1_map_height_next;
            l1_map_width_r                <= l1_map_width_next;
            l1_map_baseaddr_r             <= l1_map_baseaddr_next;
            l1_tile_baseaddr_r            <= l1_tile_baseaddr_next;
            l1_hscroll_r                  <= l1_hscroll_next;
            l1_vscroll_r                  <= l1_vscroll_next;
            video_output_mode_r           <= video_output_mode_next;
            audio_pcm_sample_rate_r       <= audio_pcm_sample_rate_next;
            audio_mode_stereo_r           <= audio_mode_stereo_next;
            audio_mode_16bit_r            <= audio_mode_16bit_next;
            audio_fifo_reset_r            <= audio_fifo_reset_next;
            audio_pcm_volume_r            <= audio_pcm_volume_next;
            audio_fifo_wrdata_r           <= audio_fifo_wrdata_next;
            audio_fifo_write_r            <= audio_fifo_write_next;
            spi_select_r                  <= spi_select_next;
            spi_slow_r                    <= spi_slow_next;
            spi_autotx_r                  <= spi_autotx_next;
        end
    end

    //////////////////////////////////////////////////////////////////////////
    // Address/data engine (ADDR0/1, DATA0/1, FX helpers, 32-bit cache,
    // multiplier/accumulator) -- jyv 2026-07-07, ported from vera-module
    // v47.0.2.  See addr_data.v.
    //////////////////////////////////////////////////////////////////////////
    addr_data addr_data(
        .reset(reset),
        .clk(clk),

        .do_read(do_read),
        .do_write(do_write),
        .access_addr(access_addr),
        .write_data(write_data),
        .vram_rddata(vram_rddata),
        .vram_done(vram_done),
        .vram_done_port(vram_done_port),

        .vram_addr_select(vram_addr_select_r),
        .dc_select(dc_select_r),

        .vram_addr_0(vram_addr_0_r),
        .vram_addr_1(vram_addr_1_r),
        .vram_addr_nib_0(vram_addr_nib_0_r),
        .vram_addr_nib_1(vram_addr_nib_1_r),
        .vram_addr_incr_0(vram_addr_incr_0_r),
        .vram_addr_incr_1(vram_addr_incr_1_r),
        .vram_addr_nib_incr_0(vram_addr_nib_incr_0_r),
        .vram_addr_nib_incr_1(vram_addr_nib_incr_1_r),
        .vram_addr_decr_0(vram_addr_decr_0_r),
        .vram_addr_decr_1(vram_addr_decr_1_r),
        .vram_data0(vram_data0_r),
        .vram_data1(vram_data1_r),

        .ib_addr(ib_addr_r),
        .ib_addr_nibble(ib_addr_nibble_r),
        .ib_4bit_mode(ib_4bit_mode_r),
        .ib_cache_write_enabled(ib_cache_write_enabled_r),
        .ib_transparency_enabled(ib_transparency_enabled_r),
        .ib_one_byte_cache_cycling(ib_one_byte_cache_cycling_r),
        .ib_mult_accum_cache32(ib_mult_accum_cache32_r),
        .ib_cache8(ib_cache8_r),
        .ib_wrdata(ib_wrdata_r),
        .ib_write(ib_write_r),
        .ib_do_access(ib_do_access_r),
        .ib_port(ib_port_r),
        .ib_pending(ib_pending),

        .fx_transparency_enabled(fx_transparency_enabled),
        .fx_cache_write_enabled(fx_cache_write_enabled),
        .fx_cache_fill_enabled(fx_cache_fill_enabled),
        .fx_one_byte_cache_cycling(fx_one_byte_cache_cycling),
        .fx_16bit_hop(fx_16bit_hop),
        .fx_4bit_mode(fx_4bit_mode),
        .fx_addr1_mode(fx_addr1_mode),

        .fx_fill_length_low(fx_fill_length_low),
        .fx_fill_length_high(fx_fill_length_high));

    //////////////////////////////////////////////////////////////////////////
    // Video RAM
    //////////////////////////////////////////////////////////////////////////
    wire [14:0] l0_addr;
    wire [31:0] l0_rddata;
    wire        l0_strobe;
    wire        l0_ack;

    wire [14:0] l1_addr;
    wire [31:0] l1_rddata;
    wire        l1_strobe;
    wire        l1_ack;

    wire [14:0] spr_addr;
    wire [31:0] spr_rddata;
    wire        spr_strobe;
    wire        spr_ack;

    // What to write, as in vram_if.v
    reg  [31:0] ib_wrword;
    reg   [7:0] ib_wrnibbles;
    reg   [7:0] ib_wrbyte;
    reg   [1:0] ib_bytenibbles;
    integer n;
    always @* begin
        ib_wrbyte = ib_one_byte_cache_cycling_r ? ib_cache8_r : ib_wrdata_r;
        ib_wrword = (ib_cache_write_enabled_r && !ib_one_byte_cache_cycling_r) ? ib_mult_accum_cache32_r : {4{ib_wrbyte}};
        ib_bytenibbles = 2'b11;
        if (ib_cache_write_enabled_r) begin
            if (ib_transparency_enabled_r) begin
                for (n = 0; n < 8; n = n + 1)
                    ib_wrnibbles[n] = ib_4bit_mode_r ? (ib_wrword[n*4 +: 4] != 4'd0) : (ib_wrword[(n/2)*8 +: 8] != 8'd0);
            end else begin
                ib_wrnibbles = ~ib_wrdata_r;
            end
        end else begin
            if (ib_4bit_mode_r)
                ib_bytenibbles = {!ib_addr_nibble_r && (!ib_transparency_enabled_r || ib_wrbyte[7:4] != 4'd0),
                                   ib_addr_nibble_r && (!ib_transparency_enabled_r || ib_wrbyte[3:0] != 4'd0)};
            else if (ib_transparency_enabled_r && ib_wrbyte == 8'd0)
                ib_bytenibbles = 2'b00;
            ib_wrnibbles = {6'd0, ib_bytenibbles} << {ib_addr_r[1:0], 1'b0};
        end
    end

    wire ib_port_r;
    wire vram_done, vram_done_port;
    wire ib_pending;

    vram_cpu vram_cpu(
        .clk_vera(clk),
        .clk(clk100),
        .reset(!mem_ready),

        .access(ib_do_access_r),
        .write(ib_write_r),
        .port(ib_port_r),
        .addr(ib_addr_r),
        .wrdata(ib_wrword),
        .wrnibbles(ib_wrnibbles),

        .done(vram_done),
        .done_port(vram_done_port),
        .rddata(vram_rddata),

        .rd_req(mem_rd_req[5]),
        .rd_addr(mem_rd_addr[89:75]),
        .rd_gnt(mem_rd_gnt[5]),
        .rd_dv(mem_rd_dv[5]),
        .rd_second(mem_rd_second),
        .rd_data(mem_rd_data),
        .wr_req(mem_wr_req),
        .wr_addr(mem_wr_addr),
        .wr_data(mem_wr_data),
        .wr_mask(mem_wr_mask),
        .wr_gnt(mem_wr_gnt),

        .nearly_full(queue_full),
        .overflow(mem_overflow));

    reg [3:0] reads_r;
    always @(posedge clk or posedge reset) begin
        if (reset) reads_r <= 4'd0;
        else       reads_r <= reads_r + {3'd0, ib_do_access_r && !ib_write_r} - {3'd0, vram_done};
    end
    assign fx_busy = data_busy && (fx_addr1_mode != 2'b00);
    assign data_busy = do_read | do_write | ib_pending | ib_do_access_r | (reads_r != 4'd0);

    wire        l0_map, l1_map;
    wire        l0_tile_ack, l0_map_ack, l1_tile_ack, l1_map_ack;
    wire [31:0] l0_tile_data, l0_map_data, l1_tile_data, l1_map_data;
    wire        line_start50;

    vram_reader l0_tiles(
        .clk(clk100), .en(clk50_en), .new_line(line_start50),
        .bus_addr(l0_addr), .bus_strobe(l0_strobe & l0_enabled_r & ~l0_map), .bus_ack(l0_tile_ack), .bus_data(l0_tile_data),
        .req(mem_rd_req[0]), .req_addr(mem_rd_addr[14:0]), .gnt(mem_rd_gnt[0]), .dv(mem_rd_dv[0]), .second(mem_rd_second), .data(mem_rd_data));

    vram_reader l1_tiles(
        .clk(clk100), .en(clk50_en), .new_line(line_start50),
        .bus_addr(l1_addr), .bus_strobe(l1_strobe & l1_enabled_r & ~l1_map), .bus_ack(l1_tile_ack), .bus_data(l1_tile_data),
        .req(mem_rd_req[1]), .req_addr(mem_rd_addr[29:15]), .gnt(mem_rd_gnt[1]), .dv(mem_rd_dv[1]), .second(mem_rd_second), .data(mem_rd_data));

    vram_reader #(.AHEAD(1)) l0_maps(
        .clk(clk100), .en(clk50_en), .new_line(line_start50),
        .bus_addr(l0_addr), .bus_strobe(l0_strobe & l0_enabled_r & l0_map), .bus_ack(l0_map_ack), .bus_data(l0_map_data),
        .req(mem_rd_req[2]), .req_addr(mem_rd_addr[44:30]), .gnt(mem_rd_gnt[2]), .dv(mem_rd_dv[2]), .second(mem_rd_second), .data(mem_rd_data));

    vram_reader #(.AHEAD(1)) l1_maps(
        .clk(clk100), .en(clk50_en), .new_line(line_start50),
        .bus_addr(l1_addr), .bus_strobe(l1_strobe & l1_enabled_r & l1_map), .bus_ack(l1_map_ack), .bus_data(l1_map_data),
        .req(mem_rd_req[3]), .req_addr(mem_rd_addr[59:45]), .gnt(mem_rd_gnt[3]), .dv(mem_rd_dv[3]), .second(mem_rd_second), .data(mem_rd_data));

    vram_reader #(.AHEAD(2)) sprites(
        .clk(clk100), .en(clk50_en), .new_line(line_start50),
        .bus_addr(spr_addr), .bus_strobe(spr_strobe), .bus_ack(spr_ack), .bus_data(spr_rddata),
        .req(mem_rd_req[4]), .req_addr(mem_rd_addr[74:60]), .gnt(mem_rd_gnt[4]), .dv(mem_rd_dv[4]), .second(mem_rd_second), .data(mem_rd_data));

    assign l0_ack    = l0_tile_ack | l0_map_ack;
    assign l0_rddata = l0_map_ack ? l0_map_data : l0_tile_data;
    assign l1_ack    = l1_tile_ack | l1_map_ack;
    assign l1_rddata = l1_map_ack ? l1_map_data : l1_tile_data;


    //////////////////////////////////////////////////////////////////////////
    // Renderers
    //////////////////////////////////////////////////////////////////////////
    wire        next_line;

    wire  [9:0] lb_rdidx;
    wire  [7:0] l0_lb_rddata;
    wire  [7:0] l1_lb_rddata;
    wire [15:0] spr_lb_rddata50;
    reg  [15:0] spr_lb_rddata;
    always @(posedge clk) spr_lb_rddata <= spr_lb_rddata50;
    wire        spr_lb_erase_start;

    wire  [8:0] line_idx;
    wire        line_render_start;

    // Pulses of a clock of 50 MHz
    reg line_start_d, frame_done_d, sprcol_irq_d;
    wire frame_done50 = vblank_pulse & ~frame_done_d;
    wire sprcol_irq50;
    assign line_start50 = line_render_start & ~line_start_d;
    assign sprcol_irq = sprcol_irq50 | sprcol_irq_d;
    always @(posedge clk50) begin
        line_start_d <= line_render_start;
        frame_done_d <= vblank_pulse;
        sprcol_irq_d <= sprcol_irq50;
    end

    reg active_line_buf_r;
    always @(posedge clk or posedge reset) begin
        if (reset) begin
            active_line_buf_r <= 0;
        end else begin
            if (next_line) begin
                active_line_buf_r <= !active_line_buf_r;
            end
        end
    end

    //////////////////////////////////////////////////////////////////////////
    // Layer 0 renderer
    //////////////////////////////////////////////////////////////////////////
    wire  [9:0] l0_linebuf_wridx;
    wire  [7:0] l0_linebuf_wrdata;
    wire        l0_linebuf_wren;

    layer_renderer l0_renderer(
        .rst(reset),
        .clk(clk50),

        // Composer interface
        .line_idx(line_idx),
        .line_render_start(line_start50),

        // Register interface
        .color_depth(l0_color_depth_r),
        .bitmap_mode(l0_bitmap_mode_r),
        .attr_mode(l0_attr_mode_r),
        .tile_height(l0_tile_height_r),
        .tile_width(l0_tile_width_r),
        .map_height(l0_map_height_r),
        .map_width(l0_map_width_r),
        .map_baseaddr(l0_map_baseaddr_r),
        .tile_baseaddr(l0_tile_baseaddr_r),
        .hscroll(l0_hscroll_r),
        .vscroll(l0_vscroll_r),

        // Bus master interface
        .bus_addr(l0_addr),
        .bus_rddata(l0_rddata),
        .bus_strobe(l0_strobe),
        .bus_map(l0_map),
        .bus_ack(l0_ack),

        // Line buffer interface
        .linebuf_wridx(l0_linebuf_wridx),
        .linebuf_wrdata(l0_linebuf_wrdata),
        .linebuf_wren(l0_linebuf_wren));

    // Layer 0 line buffer
    layer_line_buffer l0_line_buffer(
        .rst(reset),
        .clk(clk),
        .wr_clk(clk50),

        .active_render_buffer(active_line_buf_r),

        // Renderer interface
        .renderer_wr_idx(l0_linebuf_wridx),
        .renderer_wr_data(l0_linebuf_wrdata),
        .renderer_wr_en(l0_linebuf_wren),

        // Composer interface
        .composer_rd_idx(lb_rdidx),
        .composer_rd_data(l0_lb_rddata));

    //////////////////////////////////////////////////////////////////////////
    // Layer 1 renderer
    //////////////////////////////////////////////////////////////////////////
    wire  [9:0] l1_linebuf_wridx;
    wire  [7:0] l1_linebuf_wrdata;
    wire        l1_linebuf_wren;

    layer_renderer l1_renderer(
        .rst(reset),
        .clk(clk50),

        // Composer interface
        .line_idx(line_idx),
        .line_render_start(line_start50),

        // Register interface
        .color_depth(l1_color_depth_r),
        .bitmap_mode(l1_bitmap_mode_r),
        .attr_mode(l1_attr_mode_r),
        .tile_height(l1_tile_height_r),
        .tile_width(l1_tile_width_r),
        .map_height(l1_map_height_r),
        .map_width(l1_map_width_r),
        .map_baseaddr(l1_map_baseaddr_r),
        .tile_baseaddr(l1_tile_baseaddr_r),
        .hscroll(l1_hscroll_r),
        .vscroll(l1_vscroll_r),

        // Bus master interface
        .bus_addr(l1_addr),
        .bus_rddata(l1_rddata),
        .bus_strobe(l1_strobe),
        .bus_map(l1_map),
        .bus_ack(l1_ack),

        // Line buffer interface
        .linebuf_wridx(l1_linebuf_wridx),
        .linebuf_wrdata(l1_linebuf_wrdata),
        .linebuf_wren(l1_linebuf_wren));

    // Layer 1 line buffer
    layer_line_buffer l1_line_buffer(
        .rst(reset),
        .clk(clk),
        .wr_clk(clk50),

        .active_render_buffer(active_line_buf_r),

        // Renderer interface
        .renderer_wr_idx(l1_linebuf_wridx),
        .renderer_wr_data(l1_linebuf_wrdata),
        .renderer_wr_en(l1_linebuf_wren),

        // Composer interface
        .composer_rd_idx(lb_rdidx),
        .composer_rd_data(l1_lb_rddata));

    //////////////////////////////////////////////////////////////////////////
    // Sprite renderer
    //////////////////////////////////////////////////////////////////////////
    wire  [7:0] sprite_idx;
    wire [31:0] sprite_attr;
    wire  [9:0] sprite_lb_renderer_rd_idx;
    wire [15:0] sprite_lb_renderer_rd_data;
    wire  [9:0] sprite_lb_renderer_wr_idx;
    wire [15:0] sprite_lb_renderer_wr_data;
    wire        sprite_lb_renderer_wr_en;

    sprite_renderer sprite_renderer(
        .rst(reset),
        .clk(clk50),

        // Register interface
        .collisions(sprite_collisions50),
        .sprcol_irq(sprcol_irq50),

        // Composer interface
        .line_idx(line_idx),
        .line_render_start(line_start50),
        .frame_done(frame_done50),

        // Bus master interface
        .bus_addr(spr_addr),
        .bus_rddata(spr_rddata),
        .bus_strobe(spr_strobe),
        .bus_ack(spr_ack),

        // Sprite attribute RAM interface
        .sprite_idx(sprite_idx),
        .sprite_attr(sprite_attr),

        // Line buffer interface
        .linebuf_rdidx(sprite_lb_renderer_rd_idx),
        .linebuf_rddata(sprite_lb_renderer_rd_data),

        .linebuf_wridx(sprite_lb_renderer_wr_idx),
        .linebuf_wrdata(sprite_lb_renderer_wr_data),
        .linebuf_wren(sprite_lb_renderer_wr_en));

    // Sprite line buffer
    sprite_line_buffer sprite_line_buffer(
        .rst(reset),
        .clk(clk50),

        .active_render_buffer(active_line_buf_r),

        // Renderer interface
        .renderer_rd_idx(sprite_lb_renderer_rd_idx),
        .renderer_rd_data(sprite_lb_renderer_rd_data),
        .renderer_wr_idx(sprite_lb_renderer_wr_idx),
        .renderer_wr_data(sprite_lb_renderer_wr_data),
        .renderer_wr_en(sprite_lb_renderer_wr_en),

        // Composer interface
        .composer_rd_idx(lb_rdidx),
        .composer_rd_data(spr_lb_rddata50),
        .composer_erase_start(spr_lb_erase_start));

    // Sprite attribute RAM
    wire        sprite_attr_write  = (ib_addr_r[16:10] == 'b1111111) && ib_do_access_r && ib_write_r;
    wire  [7:0] sprite_attr_wraddr = ib_addr_r[9:2];
    wire [31:0] sprite_attr_wrdata = {4{ib_wrdata_r}};

    reg [3:0] sprite_attr_bytesel;
    always @* case (ib_addr_r[1:0])
        3'd0: sprite_attr_bytesel = 4'b0001;
        3'd1: sprite_attr_bytesel = 4'b0010;
        3'd2: sprite_attr_bytesel = 4'b0100;
        3'd3: sprite_attr_bytesel = 4'b1000;
    endcase

    sprite_ram sprite_attr_ram(
        // 2026-06-21: sim/sprite_ram.v doesn't have rst_i either.
        .wr_clk_i(clk),
        .rd_clk_i(clk50),
        .wr_clk_en_i(1'b1),
        .rd_en_i(1'b1),
        .rd_clk_en_i(1'b1),
        .wr_en_i(sprite_attr_write),
        .wr_data_i(sprite_attr_wrdata),
        .ben_i(sprite_attr_bytesel),
        .wr_addr_i(sprite_attr_wraddr),
        .rd_addr_i(sprite_idx),
        .rd_data_o(sprite_attr));

    //////////////////////////////////////////////////////////////////////////
    // Composer
    //////////////////////////////////////////////////////////////////////////
    wire [7:0] composer_display_data;
    wire       composer_display_opaque;
    wire       next_pixel;
    wire       next_frame;
    wire       composer_display_current_field;

    wire       dc_interlaced = video_output_mode_r[1];

    composer composer(
        .rst(reset),
        .clk(clk),

        // Register interface
        .interlaced(dc_interlaced),
        .frac_x_incr(dc_hscale_r),
        .frac_y_incr(dc_vscale_r),
        .border_color(dc_border_color_r),
        .active_hstart(dc_active_hstart_r),
        .active_hstop(dc_active_hstop_r),
        .active_vstart(dc_active_vstart_r),
        .active_vstop(dc_active_vstop_r),
        .irqline(irq_line_r),
        .layer0_enabled(l0_enabled_r),
        .layer1_enabled(l1_enabled_r),
        .sprites_enabled(sprites_enabled_r),

        .current_field(current_field),
        .line_irq(line_irq),
        .scanline(scanline),

        // Render interface
        .line_idx(line_idx),
        .line_render_start(line_render_start),
        .lb_rdidx(lb_rdidx),
        .layer0_lb_rddata(l0_lb_rddata),
        .layer1_lb_rddata(l1_lb_rddata),
        .sprite_lb_rddata(spr_lb_rddata),
        .sprite_lb_erase_start(spr_lb_erase_start),

        // Display interface
        .display_next_frame(next_frame),
        .display_next_line(next_line),
        .display_next_pixel(next_pixel),
        .display_current_field(composer_display_current_field),
        .display_data(composer_display_data),
        .display_opaque(composer_display_opaque));

    // Delay the opacity bit by one clock to align with palette_rgb_data (the
    // palette read stage), then it rides video_vga's and top's output
    // registers alongside vga_r/g/b -- see video_vga.opaque_in / vga_opaque.
    reg composer_display_opaque_r;
    always @(posedge clk) composer_display_opaque_r <= composer_display_opaque;

    //////////////////////////////////////////////////////////////////////////
    // Palette
    //////////////////////////////////////////////////////////////////////////
    wire [15:0] palette_rgb_data;

    wire        palette_write   = (ib_addr_r[16:9] == 'b11111101) && ib_do_access_r && ib_write_r;
    wire  [1:0] palette_bytesel = ib_addr_r[0] ? 2'b10 : 2'b01;
    wire  [7:0] palette_wridx   = ib_addr_r[8:1];
    wire [15:0] palette_wrdata  = {2{ib_wrdata_r}};

    palette_ram palette_ram(
        // 2026-06-21: sim/palette_ram.v doesn't have rst_i (Quartus inferable
        // version vs. Lattice IP), so drop the unused reset connection.
        .wr_clk_i(clk),
        .rd_clk_i(clk),
        .wr_clk_en_i(1'b1),
        .rd_en_i(1'b1),
        .rd_clk_en_i(1'b1),
        .wr_en_i(palette_write),
        .wr_data_i(palette_wrdata),
        .ben_i(palette_bytesel),
        .wr_addr_i(palette_wridx),
        .rd_addr_i(composer_display_data),
        .rd_data_o(palette_rgb_data));

    assign composer_display_current_field = 1'b0;

    //////////////////////////////////////////////////////////////////////////
    // VGA video
    //////////////////////////////////////////////////////////////////////////
    wire       video_vga_next_frame;
    wire       video_vga_next_line;
    wire       video_vga_display_next_pixel;
    wire       video_vga_vblank_pulse;

    wire [3:0] video_vga_r, video_vga_g, video_vga_b;
    wire       video_vga_hsync, video_vga_vsync, video_vga_de;
    wire       video_vga_opaque;

    video_vga video_vga(
        .rst(reset),
        .clk(clk),

        // Palette interface
        .palette_rgb_data(palette_rgb_data[11:0]),

        .next_frame(video_vga_next_frame),
        .next_line(video_vga_next_line),
        .next_pixel(video_vga_display_next_pixel),
        .vblank_pulse(video_vga_vblank_pulse),

        // VGA interface
        .vga_r(video_vga_r),
        .vga_g(video_vga_g),
        .vga_b(video_vga_b),
        .vga_hsync(video_vga_hsync),
        .vga_vsync(video_vga_vsync),
        .vga_de(video_vga_de),
        .opaque_in(composer_display_opaque_r),
        .vga_opaque(video_vga_opaque));

    //////////////////////////////////////////////////////////////////////////
    // Video output selection
    //
    // jyv 2026-07-07 (MiSTer fallback): the MiSTer scan-out is HDMI/VGA
    // only -- there is no NTSC composite or 15 kHz RGB sink, and the old
    // faithful mux killed hsync/vsync/DE the instant a program selected
    // output mode 2 (NTSC) or 3 (RGB), dropping the HDMI link until reset
    // (mode 0 "off" did the same).  Instead the whole render + scan-out
    // pipeline now ALWAYS runs the VGA timing:
    //   mode 0 (off)        -> black screen, but sync/DE keep running so
    //                          the scaler never loses lock
    //   mode 1 (VGA)        -> normal picture
    //   modes 2/3 (NTSC/RGB)-> the same picture on VGA timing (content
    //                          stays visible instead of a dead display;
    //                          geometry authored for 240p NTSC will simply
    //                          show as the equivalent VGA frame)
    // The register value itself is preserved (readback + chroma_disable
    // semantics untouched), and the composite encoder still runs for the
    // luma/chroma debug taps.
    //////////////////////////////////////////////////////////////////////////
    assign next_frame   = video_vga_next_frame;
    assign next_line    = video_vga_next_line;
    assign next_pixel   = video_vga_display_next_pixel;
    assign vblank_pulse = video_vga_vblank_pulse;

    wire display_on = (video_output_mode_r != 2'b00);

    always @(posedge clk) begin
        vga_r      <= display_on ? video_vga_r : 4'd0;
        vga_g      <= display_on ? video_vga_g : 4'd0;
        vga_b      <= display_on ? video_vga_b : 4'd0;
        vga_hsync  <= video_vga_hsync;
        vga_vsync  <= video_vga_vsync;
        vga_de     <= video_vga_de;
        vga_opaque <= display_on & video_vga_opaque;   // no VERA output -> no sprites
    end

    //////////////////////////////////////////////////////////////////////////
    // FPGA reconfiguration
    //////////////////////////////////////////////////////////////////////////
    // 2026-06-21: Phase 1 strip -- WARMBOOT is a Lattice iCE40 primitive used
    // to trigger FPGA self-reconfiguration.  No equivalent on Cyclone V, and
    // the X16 doesn't actually depend on it for normal operation.  Drop it.

    //////////////////////////////////////////////////////////////////////////
    // SPI interface
    //////////////////////////////////////////////////////////////////////////
    assign spi_ssel_n_sd = !spi_select_r;

    // 2026-06-22: SPI controller restored (was Phase-1 stripped).  Drives
    // the on-board uSD slot via SD_CLK/SD_CMD/SD_DAT[0,3] from C5G_min.
    spictrl spictrl(
        .rst(reset),
        .clk(clk),

        // Register interface
        .txdata(spi_txdata),
        .txstart(spi_txstart),
        .rxdata(spi_rxdata),
        .busy(spi_busy),

        .slow(spi_slow_r),

        // SPI interface
        .spi_sck(spi_sck),
        .spi_mosi(spi_mosi),
        .spi_miso(spi_miso));

    //////////////////////////////////////////////////////////////////////////
    // Audio  (2026-06-21: restored after stub-out for the "Hello X16" build.)
    //////////////////////////////////////////////////////////////////////////
    wire audio_write = (ib_addr_r[16:6] == 'b11111100111) && ib_do_access_r && ib_write_r;

    audio audio(
        .rst(reset),
        .clk(clk),

        // PSG interface
        .attr_addr(ib_addr_r[5:0]),
        .attr_wrdata(ib_wrdata_r),
        .attr_write(audio_write),

        // Register interface
        .sample_rate(audio_pcm_sample_rate_r),
        .mode_stereo(audio_mode_stereo_r),
        .mode_16bit(audio_mode_16bit_r),
        .volume(audio_pcm_volume_r),

        // Audio FIFO interface
        .fifo_reset(audio_fifo_reset_r),
        .fifo_wrdata(audio_fifo_wrdata_r),
        .fifo_write(audio_fifo_write_r),
        .fifo_full(audio_fifo_full),
        .fifo_almost_empty(audio_fifo_low),
        .fifo_empty(audio_fifo_empty),

        // I2S audio output
        .i2s_lrck(audio_lrck),
        .i2s_bck(audio_bck),
        .i2s_data(audio_data));

endmodule
