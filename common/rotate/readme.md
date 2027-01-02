# Screen rotation in the powerpack PSRAM

`rotate_psram.sv` holds the picture for `scandoubler_rotate`, in place of
`scandoubler_sdram`, so cores whose SDRAM is taken can rotate the screen.

The PSRAM is only used in the blanking of the output, because its activity
shows as noise on the analog video. The lines are collected in blocks of
`LINES` and written in bursts of as many pixels.

- `clk` is the clock of the scandoubler, 96 MHz, 16 x the pixel clock. Use
  `../psram/psram.sv` with its pins and constraints, and register the VGA pins
  on a PLL output 6.5 ns late.
- `hb` and `vb` are the blankings of the output of the scandoubler.
- Colours are stored in 8 bits (3-3-2). With `INDEXED` they are palette
  indexes: `pal_addr` is {frame, index} and `pal_data` the colour (565) one
  clock later. `jtframe_rotate_psram.sv` in jtcores makes that palette.
- `LINES`: 8 (4 M9K) is enough for pictures 256 pixels wide with 384 pixels per
  line. 16 (10 M9K with `ROWS` 320) is for 280 pixels. Wider ones don't fit.
- `START` is the time from HBlank to the first access: 100 for 256 pixels, 40
  for 280, where data is late from about 80 on.
- `present`: the powerpack answers. Don't rotate without it.
- `late`: data not ready in time. Expect one when the rotation is switched on.

jtcores has a copy of `rotate_psram.sv` and `psram.sv` in
`modules/jtframe/hdl/video/rotate`: keep them the same.

`sim/run.sh` compares it with an ideal memory (40 s, "run.sh full" for whole
pictures). In the run with `break 1` the differences are expected.

# ROMs and rotated picture in the SDRAM

`rotate_sdram.sv` is for cores that keep ROMs in the SDRAM and don't need the
powerpack: `PORTS` readers of 16 bits and the picture, with
`mist_rotate_video.v` (`mist_dual_video` with the memory outside). The clock is
16 x the pixel clock, up to 100 MHz. A reader waits 31 clocks at most on port 0
and 45 on port 2 in the simulation (256x224). Example: `gyurco/nintendo-dkong`.

`sim/sdram/run.sh` compares it with an ideal memory.
