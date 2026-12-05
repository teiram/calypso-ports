#!/usr/bin/env python3
"""Generate the font and screen ROMs of the Calypso PSRAM explorer (rtl/font_rom.sv,
rtl/screen_rom.sv, rtl/screen_map.vh) and a PNG preview (tools/preview.png).
Based on the generator of PSRAMTest_MiSTer_ch96 (Shaeon).

Screen template encoding (one byte per character cell):
    0x20..0x7E  literal character
    0x01..0x1F  dynamic character slot n-1 (dch[] in screen.sv)
    0x100..0x1FF hexadecimal nibble n-0x100 (vals[] in screen.sv)
The codes are 9 bits wide (bit 8 = nibble).

In the templates below:
    {name:N}  -> N hex nibbles of field `name` (most significant first)
    [name:N]  -> N dynamic characters of field `name`
"""
import re, sys, os

COLS, ROWS = 53, 30
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)

# ----------------------------------------------------------------- font 5x7
FONT = {
' ': ["     "]*7,
'0': [" ### ","#   #","#  ##","# # #","##  #","#   #"," ### "],
'1': ["  #  "," ##  ","  #  ","  #  ","  #  ","  #  "," ### "],
'2': [" ### ","#   #","    #","   # ","  #  "," #   ","#####"],
'3': ["#####","   # ","  #  ","   # ","    #","#   #"," ### "],
'4': ["   # ","  ## "," # # ","#  # ","#####","   # ","   # "],
'5': ["#####","#    ","#### ","    #","    #","#   #"," ### "],
'6': ["  ## "," #   ","#    ","#### ","#   #","#   #"," ### "],
'7': ["#####","    #","   # ","  #  "," #   "," #   "," #   "],
'8': [" ### ","#   #","#   #"," ### ","#   #","#   #"," ### "],
'9': [" ### ","#   #","#   #"," ####","    #","   # "," ##  "],
'A': [" ### ","#   #","#   #","#####","#   #","#   #","#   #"],
'B': ["#### ","#   #","#   #","#### ","#   #","#   #","#### "],
'C': [" ### ","#   #","#    ","#    ","#    ","#   #"," ### "],
'D': ["#### ","#   #","#   #","#   #","#   #","#   #","#### "],
'E': ["#####","#    ","#    ","#### ","#    ","#    ","#####"],
'F': ["#####","#    ","#    ","#### ","#    ","#    ","#    "],
'G': [" ### ","#   #","#    ","# ###","#   #","#   #"," ####"],
'H': ["#   #","#   #","#   #","#####","#   #","#   #","#   #"],
'I': [" ### ","  #  ","  #  ","  #  ","  #  ","  #  "," ### "],
'J': ["  ###","   # ","   # ","   # ","   # ","#  # "," ##  "],
'K': ["#   #","#  # ","# #  ","##   ","# #  ","#  # ","#   #"],
'L': ["#    ","#    ","#    ","#    ","#    ","#    ","#####"],
'M': ["#   #","## ##","# # #","# # #","#   #","#   #","#   #"],
'N': ["#   #","#   #","##  #","# # #","#  ##","#   #","#   #"],
'O': [" ### ","#   #","#   #","#   #","#   #","#   #"," ### "],
'P': ["#### ","#   #","#   #","#### ","#    ","#    ","#    "],
'Q': [" ### ","#   #","#   #","#   #","# # #","#  # "," ## #"],
'R': ["#### ","#   #","#   #","#### ","# #  ","#  # ","#   #"],
'S': [" ####","#    ","#    "," ### ","    #","    #","#### "],
'T': ["#####","  #  ","  #  ","  #  ","  #  ","  #  ","  #  "],
'U': ["#   #","#   #","#   #","#   #","#   #","#   #"," ### "],
'V': ["#   #","#   #","#   #","#   #","#   #"," # # ","  #  "],
'W': ["#   #","#   #","#   #","# # #","# # #","# # #"," # # "],
'X': ["#   #","#   #"," # # ","  #  "," # # ","#   #","#   #"],
'Y': ["#   #","#   #"," # # ","  #  ","  #  ","  #  ","  #  "],
'Z': ["#####","    #","   # ","  #  "," #   ","#    ","#####"],
':': ["     ","  #  ","  #  ","     ","  #  ","  #  ","     "],
'.': ["     ","     ","     ","     ","     "," ##  "," ##  "],
',': ["     ","     ","     ","     "," ##  ","  #  "," #   "],
'-': ["     ","     ","     ","#####","     ","     ","     "],
'/': ["     ","    #","   # ","  #  "," #   ","#    ","     "],
'(': ["   # ","  #  "," #   "," #   "," #   ","  #  ","   # "],
')': [" #   ","  #  ","   # ","   # ","   # ","  #  "," #   "],
'=': ["     ","     ","#####","     ","#####","     ","     "],
'%': ["##   ","##  #","   # ","  #  "," #   ","#  ##","   ##"],
'>': [" #   ","  #  ","   # ","    #","   # ","  #  "," #   "],
'*': ["     ","  #  ","# # #"," ### ","# # #","  #  ","     "],
'_': ["     ","     ","     ","     ","     ","     ","#####"],
'#': [" # # "," # # ","#####"," # # ","#####"," # # "," # # "],
'+': ["     ","  #  ","  #  ","#####","  #  ","  #  ","     "],
}
for k, v in FONT.items():
    assert len(v) == 7 and all(len(r) == 5 for r in v), k

# ----------------------------------------------------------------- screen
# (row, text). Hex fields {name:N}, dynamic char fields [name:N].
SCREEN = [
 (1,  "  PSRAM EXPLORER  -  CALYPSO POWERPACK"),
 (2,  "  ------------------------------------------------"),
 (3,  "  CLOCK {rq:3}.{rqd:1} MHZ  MEASURED {mhz:3}.{mhzd:1} MHZ  K={k:2}"),
 (4,  "  CE# HIGH {gap:2} CLK = {gns:3}.{gnsd:1} NS   BURST {bl:2} WORDS"),
 (7,  "  READ CAPTURE EYE   [calst:8]"),
 (11, None),
 (12, "  EYE {es:2}.{esd:2} - {ee:2}.{eed:2} NS    WIDTH {ew:2}.{ewd:2} NS"),
 (13, "  CAPTURE AT {cp:2}.{cpd:2} NS   OFFSET [offs:1]{off:3} X 0.{st:3} NS"),
 (15, "  TEST [tst:5] {prog:2}/FF"),
 (16, "  PASSES      {pass:10}"),
 (17, "  ERRORS      {err:10}   LAST PASS {lerr:10}"),
 (18, "  BAD BITS    {bad:4}"),
 (19, "  FIRST ERROR ADDR {fa:6}  EXP {fe:4}  READ {fg:4}"),
 (20, "  FIRST ERROR PASS {fp:10}"),
 (22, "  WRITE CE# LOW {wl:4}.{wld:1}  CYCLE {wc:4}.{wcd:1} NS {wm:3}.{wmd:1} MB/S"),
 (23, "  READ  CE# LOW {rl:4}.{rld:1}  CYCLE {rc:4}.{rcd:1} NS {rm:3}.{rmd:1} MB/S"),
 (24, "  READ  FIRST WORD IN {rf:3}.{rfd:1} NS FROM CE# LOW"),
 (26, "  TIME {tmin:4}:{tsec:2}       RESULT [res:5]"),
 (28, "  UP/DOWN: CLOCK   LEFT/RIGHT: CAPTURE   R: RESCAN"),
]

def axis_labels():
    # graph x0 = pixel 32 (cell 2), 96.45 ps per pixel: a label every 10 ns
    row = [" "] * COLS
    for ns in range(0, 60, 10):
        x = 32 + ns * 1000 / 96.45
        txt = str(ns)
        c = int(round((x - 8) / 12 - (len(txt) - 1) / 2))
        for i, ch in enumerate(txt):
            row[c + i] = ch
    row[49:51] = list("NS")
    return "".join(row).rstrip()

SCREEN = [(r, t if t is not None else axis_labels()) for r, t in SCREEN]

def build():
    rom = [[0x20] * COLS for _ in range(ROWS)]
    hexmap, dynmap = {}, {}
    nib, dyn = 0, 0
    for row, text in SCREEN:
        col, i = 0, 0
        while i < len(text):
            m = re.match(r"\{(\w+):(\d+)\}|\[(\w+):(\d+)\]", text[i:])
            if m and m.group(1):
                name, n = m.group(1), int(m.group(2))
                hexmap[name] = (nib, n)
                for k in range(n):
                    rom[row][col] = 0x100 + nib; nib += 1; col += 1
                i += m.end()
            elif m and m.group(3):
                name, n = m.group(3), int(m.group(4))
                dynmap[name] = (dyn, n)
                for k in range(n):
                    rom[row][col] = 0x01 + dyn; dyn += 1; col += 1
                i += m.end()
            else:
                ch = text[i]
                assert ch in FONT, repr(ch)
                rom[row][col] = ord(ch); col += 1; i += 1
        assert col <= COLS, (row, col)
    assert nib <= 256 and dyn <= 31, (nib, dyn)
    return rom, hexmap, dynmap, nib, dyn

def write_verilog(rom, hexmap, dynmap, nnib, ndyn):
    # font ROM: 128 chars x 8 rows (7 used), 5 bits wide
    with open(os.path.join(ROOT, "rtl", "font_rom.sv"), "w") as f:
        f.write("// Generated by tools/gen_rom.py -- do not edit.\n")
        f.write("// 5x7 font, rows 0..6 of each glyph, bit 4 = leftmost pixel.\n")
        f.write("module font_rom (input wire clk, input wire [6:0] ch, input wire [2:0] row, output reg [4:0] bits);\n")
        f.write("    always @(posedge clk) begin\n        case ({ch, row})\n")
        for c in sorted(FONT, key=ord):
            for r, line in enumerate(FONT[c]):
                v = int(line.replace('#', '1').replace(' ', '0'), 2)
                if v:
                    f.write(f"            10'h{(ord(c) << 3) | r:03x}: bits <= 5'h{v:02x};\n")
        f.write("            default: bits <= 5'h00;\n        endcase\n    end\nendmodule\n")
    with open(os.path.join(ROOT, "rtl", "screen_rom.sv"), "w") as f:
        f.write("// Generated by tools/gen_rom.py -- do not edit.\n")
        f.write("// Screen template, 64 x 32 cells (53 x 30 used). See the encoding in gen_rom.py.\n")
        f.write("module screen_rom (input wire clk, input wire [4:0] row, input wire [5:0] col, output reg [8:0] code);\n")
        f.write("    always @(posedge clk) begin\n        case ({row, col})\n")
        for r in range(ROWS):
            for c in range(COLS):
                v = rom[r][c]
                if v != 0x20:
                    f.write(f"            11'h{(r << 6) | c:03x}: code <= 9'h{v:03x};\n")
        f.write("            default: code <= 9'h020;\n        endcase\n    end\nendmodule\n")
    with open(os.path.join(ROOT, "rtl", "screen_map.vh"), "w") as f:
        f.write("// Generated by tools/gen_rom.py -- do not edit.\n")
        f.write("// Field positions in vals[] (hex nibbles, MS nibble first) and dch[] (dynamic chars).\n")
        f.write(f"localparam integer NNIB = {nnib};\nlocalparam integer NDYN = {ndyn};\n")
        for name, (pos, n) in hexmap.items():
            f.write(f"localparam integer H_{name.upper()} = {pos}; // {n} nibbles\n")
        for name, (pos, n) in dynmap.items():
            f.write(f"localparam integer D_{name.upper()} = {pos}; // {n} chars\n")

def preview(rom, hexmap, dynmap, path, sample=None):
    from PIL import Image
    sample = sample or {}
    W, H = 640, 480
    img = Image.new("RGB", (W, H), (0, 0, 40))
    px = img.load()
    inv_hex = {}
    for name, (pos, n) in hexmap.items():
        val = sample.get(name, 0)
        for k in range(n):
            inv_hex[pos + k] = "0123456789ABCDEF"[(val >> (4 * (n - 1 - k))) & 15]
    inv_dyn = {}
    for name, (pos, n) in dynmap.items():
        s = sample.get(name, "?" * n).ljust(n)[:n]
        for k in range(n):
            inv_dyn[pos + k] = s[k]
    for r in range(ROWS):
        for c in range(COLS):
            v = rom[r][c]
            if v >= 0x100:
                ch, col = inv_hex[v - 0x100], (255, 255, 0)
            elif v < 0x20:
                ch, col = inv_dyn[v - 1], (0, 255, 0)
            else:
                ch, col = chr(v), (200, 200, 200)
            if ch not in FONT:
                ch = ' '
            g = FONT[ch]
            for y in range(14):
                for x in range(10):
                    if g[y // 2][x // 2] == '#':
                        px[8 + c * 12 + x, r * 16 + 1 + y] = col
    img.save(path)

if __name__ == "__main__":
    rom, hexmap, dynmap, nnib, ndyn = build()
    write_verilog(rom, hexmap, dynmap, nnib, ndyn)
    print(f"nibbles={nnib} dyn={ndyn}")
    if "--preview" in sys.argv:
        preview(rom, hexmap, dynmap, os.path.join(HERE, "preview.png"), {
            "rq": 0x108, "rqd": 0, "mhz": 0x108, "mhzd": 0, "k": 0x12, "gap": 0x03, "gns": 0x027, "gnsd": 7,
            "bl": 0x01, "pat": "RANDOM", "calst": "OK",
            "es": 0x09, "esd": 0x55, "ee": 0x14, "eed": 0x56, "ew": 0x05, "ewd": 0x01, "cp": 0x12, "cpd": 0x05,
            "offs": "+", "off": 0x000, "tst": "READ", "prog": 0x5A, "pass": 0x12, "err": 0, "lerr": 0,
            "bad": 0, "fa": 0, "fe": 0, "fg": 0, "tmin": 0x0012, "tsec": 0x34, "res": "OK"})
