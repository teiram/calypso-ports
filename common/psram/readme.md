# PSRAM controller for the Calypso powerpack

`psram.sv` drives the 8 MB QPI PSRAM of the powerpack (ESP-PSRAM64H, an
APS6404L) with a simple 16-bit interface. It needs no extra PLL outputs and
no calibration. It works from about 25 to 144 MHz with the same settings, and
it holds up under long random-data runs, not only under simple test patterns.

Every timing choice below comes from measurements on the board with
[psram-explorer](../../psram-explorer), which scans the read window and runs a
whole-chip random-data test at clocks from 72 to 144 MHz.

## Using it

### Files

In the port's `files.qip`:

    set_global_assignment -name SYSTEMVERILOG_FILE ../common/psram/psram.sv

The module uses `altddio_out` from Quartus' `altera_mf` library.

### Pins

The pins are in `common/template/machine.qsf`. Add 8 mA drive (the default
is weaker; 16 mA and series termination aren't available on these 3.3 V pins,
and 4 mA made reads worse):

    set_instance_assignment -name CURRENT_STRENGTH_NEW 8MA -to PSRAM_SIO[*]
    set_instance_assignment -name CURRENT_STRENGTH_NEW 8MA -to PSRAM_CE
    set_instance_assignment -name CURRENT_STRENGTH_NEW 8MA -to PSRAM_CLK

There's no need to add `FAST_INPUT_REGISTER` or `FAST_OUTPUT_REGISTER`
assignments: the RTL asks for them, and the fitter report ("Register Packing")
shows `sio_o`, `sio_oe`, `ce_q` and `sio_i` packed into the I/O cells.

### Timing constraints

In the port's `.sdc`, with `$clk_psram` the PLL output that feeds the
controller's `clk`:

    # PSRAM_CLK = clk inverted, through an ALTDDIO_OUT (common/psram/psram.sv)
    create_generated_clock -name psram_clk -source [get_pins $clk_psram] -invert [get_ports PSRAM_CLK]
    # the chip samples SIO and CE# on the rising edge of PSRAM_CLK (tSP, tHD 2 ns)
    set_output_delay -clock psram_clk -max  2.0 [get_ports {PSRAM_SIO[*] PSRAM_CE}]
    set_output_delay -clock psram_clk -min -2.0 [get_ports {PSRAM_SIO[*] PSRAM_CE}]
    # reads: fixed capture checked on the board (common/psram/readme.md)
    set_false_path -from [get_ports {PSRAM_SIO[*]}]

At 144 MHz this has about 1.1 ns of slack on the outputs in every corner. The
read path is excluded on purpose (see "Read capture" below). It runs from the
pin straight into the I/O cell register, so placement can't change it.

### Instance

    psram #(.MHZ(108)) psram (
        .clk(clk_psram),
        .init(~pll_locked),

        .PSRAM_CLK(PSRAM_CLK),
        .PSRAM_SIO(PSRAM_SIO),
        .PSRAM_CE(PSRAM_CE),

        .addr(psram_addr),          // byte address [22:0]
        .din(psram_din),
        .dout(psram_dout),
        .wtbt(psram_wtbt),
        .rd(psram_rd),
        .we(psram_we),
        .ready(psram_ready)
    );

| Parameter | Default | Meaning |
|-----------|---------|---------|
| `MHZ`     | 108     | Frequency of `clk`, for the 150 µs start-up wait and the CE# high time. Round up. |
| `CE_HIGH` | 0       | CE# high clocks between operations. 0: from `MHZ`, 18 ns and never less than 3. |
| `CAPTURE` | 0       | Read capture: 0 one period after the launching edge (right for this board), 1 one and a half periods (for a slower board or experiments). |
| `MAX_BURST` | 1     | Longest read in words. 1: single words, `rlen` ignored. Up to 64: burst reads (see below). |
| `WR_WORDS` | 1      | Words per write, 1 to 8. `din` has 16 bits for each, the first word in the low ones. |
| `STOP_CLK` | 0       | 1: PSRAM_CLK stops while CE# is high. A clock that never stops shows as vertical stripes on the picture when it's a multiple of the pixel clock. |

### VGA pins

Reads (not writes) can fail when many VGA pins switch at once close to the moment the data is
sampled, as in a dithered grey picture. psram-test shows it with `VGA pins: Toggling`, also
with 4 mA on the VGA pins.

When the PSRAM feeds the picture, take both clocks from the same PLL, with `clk` an exact
multiple of the pixel clock, register the VGA pins in the I/O cells on the pixel clock, and
choose the phase of the pixel clock. With any other ratio the switching sweeps over the
sampling point. In mac-lc (100.8 and 25.2 MHz) a pixel clock 5.0 to 7.4 ns late is clean,
with errors at 3.7 and 8.7 ns, so it uses 6.2 ns. Check the range on the board in other
ports: it depends on the clock and on the output delays.

### Interface

- **Start-up.** `init` high resets the controller. After it goes low (and at
  power-up, even with no `init` pulse) it waits 150 µs, resets the chip and
  puts it in QPI mode, then raises `ready`.
- **Requests.** A rising edge on `rd` or `we` starts an operation. `addr`,
  `din` and `wtbt` are sampled at the same `clk` edge that first sees `rd` or
  `we` high; keep them stable from then until `ready` falls. `we` wins if both
  rise together.
- **`ready`.** It falls within 3 clocks of the request and rises when the
  operation is over. After a read, `dout` holds the data from then until the
  next read ends. `ready` may rise before the CE# high time is over; a
  request made then waits for it inside the controller.
- **One request while busy.** A request made while `ready` is low is kept and
  served next, and `ready` stays low until it's done. Only one is kept: wait
  for `ready` before making another.
- **Byte lanes.** The chip is byte-addressed and little-endian: the even byte
  of a word is `din[7:0]` / `dout[7:0]`.

  | `wtbt` | Write | Read |
  |--------|-------|------|
  | `11`   | word at `addr[22:1]` | word at `addr[22:1]` |
  | `01`   | `din[7:0]` to the even byte | word |
  | `10`   | `din[15:8]` to the odd byte | word |
  | `00`   | `din[7:0]` to byte `addr` (8-bit ports) | byte `addr` on both `dout[7:0]` and `dout[15:8]` |

- **Burst reads** (`MAX_BURST` > 1). A read with `wtbt` `11` returns `rlen`
  words (1 to `MAX_BURST`) from `addr` on. `dvalid` is high for one clock with
  each word on `dout`, one every 4 clocks, and `ready` rises with the last one.
  Keep `rlen` stable like `addr`. The burst must not cross a 1 KB page of the
  chip (`addr[9:0]`): split it there. Reads of less than a word need
  `wtbt = 2'b00`. A 32 word burst takes about 145 clocks, against 21 per word
  one by one, and holds CE# low for 1.3 µs at 108 MHz (the chip allows 8 µs).
  `rlen` has 7 bits.
  Writes have `WR_WORDS` words, all of them with `wtbt` `11`, and must not cross
  a page either. With `MAX_BURST = 1` the logic is the same as
  without the option, and `rlen` and `dvalid` can stay unconnected.
- **Clock domains.** Everything is sampled on `clk`. If the port runs from a
  slower clock of the same PLL whose edges line up with `clk` edges (for
  example `clk / 4`), it can drive `rd`/`we` directly and read `ready`/`dout`
  on its own edges. Anything else needs a proper synchronizer, with `addr`,
  `din` and `wtbt` held stable until `ready` falls.
- **Latency** (clocks of `clk`, request edge to `ready` high): about 21 for a
  word read and 13 for a word write; the CE# high time follows. That's 146 ns
  for a read at 144 MHz and 194 ns at 108 MHz.

## Why it does what it does

### SIO driven low in the read wait cycles

A quad read (`EBh`) has 6 wait cycles between the address and the data. The
controller drives SIO to `0000` during the first 5 and releases the bus one
cycle before the chip drives the first data nibble. **This is the fix that
made random-data reads reliable.**

What psram-explorer found on the board:

- With SIO left floating in the wait cycles (what most QPI controllers do,
  and what every earlier Calypso controller did), random-data reads failed
  between 86 and 117 MHz: about 20,000–30,000 wrong words per 4M-word pass at
  108 MHz, with the read window clean and the capture point in its middle.
- The wrong words were data dependent. They were shifted by one nibble, early
  or late, as if the chip had miscounted PSRAM_CLK edges, and the first nibble
  of the failing word usually had its high bits set.
- Writes were fine: re-reading the failing word, or writing it again and
  reading it, returned the right value.
- A longer CE# high time, another capture point or another drive strength
  didn't fix it.
- Driving the wait cycles to `1111` made **every** read fail. Driving them to
  `0000` gave 40+ clean passes at 108 MHz, and every clock from 72 to 144 MHz
  passes.

So the chip seems to read SIO during the wait cycles, like the mode byte of a
SPI flash, and a floating bus gives it random values. This also explains why
earlier simple tests passed. psram-test writes a pattern whose low byte, sent
first, always has the nibble `5`. With that exact pattern, psram-explorer also
passes at 108 MHz; random data fails in the first pass.

The bus is driven whenever the chip isn't driving it: also while idle, and
again from one clock after CE# rises at the end of a read.

### PSRAM_CLK is clk inverted, through the I/O cell

PSRAM_CLK comes from an `ALTDDIO_OUT` clocked by `clk` itself, so it has the
same output path as the data. The chip samples SIO and CE# on its rising edge,
half a period after the FPGA changes them. That gives T/2 of setup and T/2 of
hold at any clock, with no PLL phase to pick and nothing to retune when the
clock changes. Older controllers used a separate PLL output at -90° or
-1880 ps; that only works at the frequency it was tuned for.

PSRAM_CLK runs all the time. The chip ignores it while CE# is high.

### Read capture

The chip launches read nibble *j* after the PSRAM_CLK falling edge of cycle
14 + *j* (a `clk` rising edge). On the powerpack, psram-explorer measured the
read window at the FPGA from about **5.3 ns to T + 3.4 ns** after that `clk`
edge: 7.5–7.9 ns wide at 108 MHz.

The controller captures every nibble in the I/O cell register on the next
rising edge of `clk`, one period after it was launched. That leaves T − 5.3 ns
of setup and about 3.4 ns of hold:

| Clock     | Setup margin | Hold margin |
|-----------|--------------|-------------|
| 144 MHz   | 1.6 ns       | 3.4 ns      |
| 133.3 MHz | 2.2 ns       | 3.4 ns      |
| 108 MHz   | 4.0 ns       | 3.4 ns      |
| 72 MHz    | 8.6 ns       | 3.4 ns      |

The other edges are worse: half a period after launch is too early above
~95 MHz (T/2 < 5.3 ns), and one and a half periods is too late below
~147 MHz (1.5 T > T + 3.4 ns). One period is best from 25 to 144 MHz, so
there's no read delay to tune. Two working
controllers sample in the same window: psram-test at T + 1.9 ns (108 and
133 MHz) and the SNES port at 1.25 T (86.4 MHz).

The chip on the board is much faster than its datasheet. With datasheet worst
cases (tACLK 5.5 ns plus FPGA and board delays) the window would start near
9.5 ns, and the timing analyzer would reject a capture that works on the board
at 108 MHz and up. That's why the read path has a false path, not an input
delay. Above ~144 MHz the capture point gets close to the window start;
`CAPTURE = 1` moves it half a period later, which suits clocks above
~147 MHz on this board, or a board with longer delays.

### SIO and CE# registers in the I/O cells, built a clock earlier

Every SIO, output enable and CE# change comes from an I/O cell register, so
the delay to the pin doesn't depend on placement. The state machine computes
each value one clock ahead into a fabric register (`_p`), so it has a whole
clock period at any speed. The output enables are kept as four separate
registers (`preserve`) so each one can go into its own I/O cell.

### CE# high time

The chip needs CE# high for 18 ns (tCPH) between operations. On the powerpack,
1 clock (9.3 ns at 108 MHz) passes random data for some passes and then fails;
3 clocks are clean. The controller uses 18 ns and never less than 3 clocks.

### Start-up

After 150 µs (the chip's power-up time), the controller sends:

1. Reset Enable and Reset **in QPI format**: a previous core may have left the
   chip in QPI mode, where SPI commands aren't understood. In SPI mode the
   chip ignores these.
2. Reset Enable and Reset in SPI format.
3. Enter Quad Mode (`35h`).

After that every operation is a QPI quad write (`38h`) or a quad read (`EBh`,
6 wait cycles) of one word, one byte or a burst read. They never cross the
chip's 1 KB page (bursts: the caller's job) and keep CE# low far below its 8 µs
limit.

## Board issues outside the controller

- **Right after a core is loaded**, the io controller's SPI traffic makes PSRAM
  reads fail for a while (psram-explorer's first read-window scan came out
  wrong at every point, and so did a scan started from the OSD). Waiting
  ~2.7 s fixed it. Keep calibrations and integrity checks away from that time,
  and check results for a core that loads data into the PSRAM while the OSD
  is busy.
- **Heavy PSRAM traffic can crash the io controller** (RP2040) when its
  firmware runs at 250 MHz: the OSD freezes. Under investigation in
  calypso-firmware; cores with lighter traffic (the SNES port) haven't shown
  it.

## Testing

`sim/tb_psram.sv` runs random word and byte writes and reads against a model
of the chip (`sim/psram_model.v`) and a shadow memory. It checks the chip's
setup, hold and tCPH, bus contention, and the wait-cycle drive. Board delays
default to the measured read window.

    cd common/psram/sim
    iverilog -g2012 -P tb_psram.MHZ=144 -P tb_psram.MHZ_R=144.0 -o tb -s tb_psram \
        tb_psram.sv psram_model.v altddio_out.v ../psram.sv && vvp -n tb

Parameters: `MHZ` and `MHZ_R` (the clock), `N` (operations), `SLOW=1`
(requests made while busy), `BURST=32` (some reads are bursts of random length), `CAPTURE`, and the delays `TOUT`, `TIN`, `TACLK`
and `TKOH`. It passes from 25 to 144 MHz, in fast and slow delay corners, and
with datasheet delays at 72 MHz. A copy without the wait-cycle drive, or with
the capture one clock late, fails.

On the board: psram-test uses this controller at 108 MHz with a whole-chip
random-data test (LEDs 2 to 4 light on errors); it ran 40 passes clean
(2026-12-05). psram-explorer tests the same design choices at 72-144 MHz.
For a port, run one of them for a few passes at the port's clock: it's the
random-data test that counts. psram-test 0.3 also
checks bursts of up to 32 words.

## Moving a port from psram64

- PSRAM_CLK now comes from the controller: remove the PLL output and the
  `ALTDDIO_OUT` that made it, and connect the port's `PSRAM_CLK` pin to the
  instance.
- Ports with the 8-bit psram64 interface: `wtbt = 2'b00`, data on
  `din[7:0]` / `dout[7:0]`.
- Ports with psram-test's 16-bit psram64: the interface is the same. Byte
  writes with `wtbt = 2'b10` now take `din[15:8]` (psram64 took `din[7:0]`),
  and byte-lane reads return the whole word.
- `rd`/`we` are edge-triggered as before. A request made while busy is now
  kept, not lost.
- Replace the port's PSRAM SDC lines with the ones above.
