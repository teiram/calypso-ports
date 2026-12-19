# Information
Recreation of the Votrax Type 'N Talk, a text to speech synthesizer of the early 80s. A 6800 family CPU runs the original ROM, that converts English text to phonemes for the SC-01A speech chip.

The speech chip is [votrax-sc01a-vhdl](https://github.com/teiram/votrax-sc01a-vhdl)

# How to run
The unit says "system ready" when it starts. Use Load text to select a TXT file (plain ASCII, up to 32 KB) and it will be spoken. Speak repeats it from the beginning and Stop interrupts it.

Each line of the file is spoken as a phrase. Text after a ~ character is taken as phonemes instead of words, as in the original unit.

# Changelog
- 0.1. Initial release
