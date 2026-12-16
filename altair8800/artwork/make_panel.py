#!/usr/bin/env python3
"""Draws the front panel at 800 x 300 and writes rom/panel/*.mem and a preview.

panel.mem     runs of {color (4), length - 1 (8)}, each line starts a new one. Color 14 is the
              box of a LED and 15 the one of a switch, drawn by rtl/panel_video.sv
switches.mem  middle, down and up, 32 x 32 each, one sprite palette index per pixel
The positions of the rows are also in rtl/panel_video.sv.
"""
import os
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
PORT = os.path.dirname(HERE)
ORIG = PORT + '/Altair8800_Mister/graphics/'
W, H = 800, 300
LED, SW = 14, 20  # size of the boxes

# row: center of the LEDs or switches
Y_STATUS, Y_ADDR, Y_SW, Y_CTRL, Y_STRIP = 48, 108, 168, 224, 266

PALETTE = [(0x33, 0x33, 0x33), (0x55, 0x55, 0x55), (0x88, 0x88, 0x88), (0xbb, 0xbb, 0xbb), (0xee, 0xee, 0xee),
           (0x55, 0x66, 0x77), (0x66, 0x77, 0x77), (0x66, 0x77, 0x88), (0x77, 0x88, 0x99),
           (0x44, 0x55, 0x55), (0x22, 0x22, 0x33), (0x00, 0x00, 0x00), (0x44, 0x77, 0xbb), (0x22, 0x22, 0x22)]
BG, LED_BOX, SW_BOX = 0, 14, 15

ADDR = [180, 225, 255, 285, 330, 360, 390, 435, 465, 495, 540, 570, 600, 645, 675, 705]
STATUS = [46 + 39 * i for i in range(10)]
CTRL = [46, 180, 240, 300, 360, 420, 480, 540, 600]

img = Image.new('L', (W, H), BG)


def font(size, name='NimbusSansNarrow-Bold.otf'):
    return ImageFont.truetype('/usr/share/fonts/opentype/urw-base35/' + name, size)


def blend(x, y, a, ramp):
    """a, 0 to 255, chooses a color of the ramp, the first is transparent"""
    i = (a * (len(ramp) - 1) + 127) // 255
    if i:
        img.putpixel((x, y), ramp[i])


def text(cx, cy, s, size=11, ramp=(0, 1, 2, 3, 4)):
    f = font(size)
    l, t, r, b = f.getbbox(s)
    m = Image.new('L', (r - l + 2, b - t + 2), 0)
    ImageDraw.Draw(m).text((1 - l, 1 - t), s, 255, font=f)
    x0, y0 = cx - m.width // 2, cy - m.height // 2
    for y in range(m.height):
        for x in range(m.width):
            blend(x0 + x, y0 + y, m.getpixel((x, y)), ramp)


d = ImageDraw.Draw(img)


def box(cx, cy, size, color):
    d.rectangle((cx - size // 2, cy - size // 2, cx - size // 2 + size - 1, cy - size // 2 + size - 1), fill=color)


# LEDs
for x, s in zip(STATUS, 'INTE PROT MEMR INP M1 OUT HLTA STACK WO INT'.split()):
    text(x, Y_STATUS - 16, s)
    box(x, Y_STATUS, LED, LED_BOX)
text((STATUS[2] + STATUS[9]) // 2, Y_STATUS + 20, 'STATUS')
d.line((STATUS[2] - 12, Y_STATUS + 12, STATUS[9] + 12, Y_STATUS + 12), fill=3)
for i, x in enumerate(ADDR[8:]):
    text(x, Y_STATUS - 16, 'D%d' % (7 - i))
    box(x, Y_STATUS, LED, LED_BOX)
    for y in range(Y_STATUS + 14, Y_ADDR - 24, 9):
        d.line((x, y, x, y + 4), fill=2)
for x, s in zip(STATUS[:2], ('WAIT', 'HLDA')):
    text(x, Y_ADDR - 16, s)
    box(x, Y_ADDR, LED, LED_BOX)
for i, x in enumerate(ADDR):
    text(x, Y_ADDR - 16, 'A%d' % (15 - i))
    box(x, Y_ADDR, LED, LED_BOX)
    for y in range(Y_ADDR + 13, Y_SW - 24, 9):
        d.line((x, y, x, y + 4), fill=2)
    # switches
    text(x, Y_SW - 17, '%d' % (15 - i))
    box(x, Y_SW, SW, SW_BOX)

# groups of three, the sense switches and the two meanings of the low ones
y = Y_SW + 14
for a, b in ((0, 0), (1, 3), (4, 6), (7, 9), (10, 12), (13, 15)):
    d.line((ADDR[a] - 11, y + 4, ADDR[b] + 11, y + 4), fill=3)
text(110, Y_SW - 17, 'SENSE SW.')
d.line((140, Y_SW - 17, 150, Y_SW - 17), fill=3)
d.line((150, Y_SW - 17, 166, y), fill=3)
d.line((166, y, ADDR[7] + 11, y), fill=3)
d.line((ADDR[7] + 11, y, ADDR[7] + 11, y - 8), fill=3)
d.line((ADDR[8] - 11, y, ADDR[15] + 16, y), fill=3)
text(744, y - 5, 'DATA')
text(752, y + 7, 'ADDRESS')

# control switches
for x, up, down in zip(CTRL, ('OFF', 'STOP', 'SINGLE STEP', 'EXAMINE', 'DEPOSIT', 'RESET', 'PROTECT', 'AUX', 'AUX'),
                       ('ON', 'RUN', '', 'EX. NEXT', 'DEP. NEXT', 'CLR', 'UNPROTECT', '', '')):
    text(x, Y_CTRL - 16, up)
    if down:
        text(x, Y_CTRL + 17, down)
    box(x, Y_CTRL, SW, SW_BOX)

# brushed metal: a shade for each line
seed = 7
d.line((0, Y_STRIP - 1, W - 1, Y_STRIP - 1), fill=8)
for y in range(Y_STRIP, H):
    seed = (seed * 1103515245 + 12345) & 0x7fffffff
    d.line((0, y, W - 1, y), fill=(5, 6, 7, 5)[seed >> 16 & 3])
# the letters and the mark, from the original artwork
src = Image.open(ORIG + 'background.png').convert('RGB').crop((70, 448, 730, 498))
dark = Image.new('L', src.size)
blue = Image.new('L', src.size)
for y in range(src.height):
    for x in range(src.width):
        r, g, b = src.getpixel((x, y))
        dark.putpixel((x, y), max(0, min(255, (75 - max(r, g, b)) * 5)))
        blue.putpixel((x, y), 255 if x < 75 and b > r + 45 else 0)
size = (int(src.width * 0.66), int(src.height * 0.66))
dark, blue = dark.resize(size, Image.LANCZOS), blue.resize(size, Image.LANCZOS)
for y in range(size[1]):
    for x in range(size[0]):
        if blue.getpixel((x, y)) > 110:
            img.putpixel((46 + x, Y_STRIP + 1 + y), 12)
        blend(46 + x, Y_STRIP + 1 + y, dark.getpixel((x, y)), (0, 9, 10, 11))

# runs
runs = []
for y in range(H):
    line = [img.getpixel((x, y)) for x in range(W)]
    x = 0
    while x < W:
        n = 1
        while x + n < W and line[x + n] == line[x] and n < 256:
            n += 1
        runs.append(line[x] << 8 | n - 1)
        x += n
os.makedirs(PORT + '/rom/panel', exist_ok=True)
with open(PORT + '/rom/panel/panel.mem', 'w') as f:
    f.write('\n'.join('%03x' % r for r in runs) + '\n')
print(len(runs), 'runs, %.1f M9K' % (len(runs) * 12 / 9216))

# switches: middle, down and up of the original artwork, in seven colors, the first transparent
spr = Image.open(ORIG + 'sprites.png').convert('RGB')
sw = Image.new('RGB', (SW, SW * 3), (0x33, 0x33, 0x33))
for i in range(3):
    s = spr.crop((2, 32 * i, 30, 32 * i + 32))
    for y in range(32):
        for x in range(28):
            r, g, b = s.getpixel((x, y))
            if b > 150 and b > r + 60:  # the mark of the cursor
                s.putpixel((x, y), (0x33, 0x33, 0x33))
    s = s.resize((SW - 2, SW), Image.LANCZOS)
    sw.paste(s, (1, SW * i))
solid = [c for c in sw.getdata() if sum(abs(v - 0x33) for v in c) > 24]
strip = Image.new('RGB', (len(solid), 1))
strip.putdata(solid)
q7 = strip.quantize(7, method=Image.Quantize.MAXCOVERAGE, kmeans=8)
pal = [(0x33, 0x33, 0x33)] + [tuple(q7.getpalette()[3 * i:3 * i + 3]) for i in range(7)]


def index(c):
    return min(range(8), key=lambda i: sum((v - w) ** 2 for v, w in zip(c, pal[i])))


with open(PORT + '/rom/panel/switches.mem', 'w') as f:
    for i in range(4):
        for y in range(32):
            f.write(' '.join(str(index(sw.getpixel((x, y + SW * i))) if i < 3 and x < SW and y < SW else 0) for x in range(32)) + '\n')
print('switch palette', ' '.join('%x%x%x' % tuple((c + 8) // 17 for c in p) for p in pal))
print('panel palette', ' '.join('%x%x%x' % tuple(c // 17 for c in p) for p in PALETTE))

# preview
out = Image.new('RGB', (W, H))
for y in range(H):
    for x in range(W):
        c = img.getpixel((x, y))
        out.putpixel((x, y), PALETTE[c] if c < 14 else (120, 20, 20) if c == LED_BOX else (0x33, 0x33, 0x33))
for x, y, i in [(x, Y_SW, 1) for x in ADDR] + [(x, Y_CTRL, 1 if x == 46 else 0) for x in CTRL]:
    out.paste(sw.crop((0, SW * i, SW, SW * i + SW)), (x - SW // 2, y - SW // 2))
out.save(HERE + '/preview.png')
