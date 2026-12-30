# Screen rotation in the powerpack PSRAM

`rotate_psram.sv` holds the picture for `scandoubler_rotate`, in place of
`scandoubler_sdram`, so cores whose SDRAM is taken can rotate the screen.

The PSRAM is only used in the blanking of the output, because its activity
shows as noise on the analog video. The lines are collected in blocks of 8 and
written in bursts of 8 pixels. It takes 4 M9K.

- `clk` is the clock of the scandoubler, 96 MHz, 16 x the pixel clock. Use
  `../psram/psram.sv` with its pins and constraints, and register the VGA pins
  on a PLL output 6.5 ns late.
- `hb` and `vb` are the blankings of the output of the scandoubler.
- Colours are stored in 8 bits (3-3-2). With `INDEXED` they are palette
  indexes: `pal_addr` is {frame, index} and `pal_data` the colour (565) one
  clock later. `jtframe_rotate_psram.sv` in jtcores makes that palette.
- `START` is the time from HBlank to the first access. 100 works for 256x224
  with 384 clocks per line. 288 pixels wide with the same line don't fit.
- `present`: the powerpack answers. Don't rotate without it.
- `late`: data not ready in time. Expect one when the rotation is switched on.

jtcores has a copy of `rotate_psram.sv` and `psram.sv` in
`modules/jtframe/hdl/video/rotate`: keep them the same.

`sim/run.sh` compares it with an ideal memory (40 s, "run.sh full" for whole
pictures). In the run with `break 1` the differences are expected.
