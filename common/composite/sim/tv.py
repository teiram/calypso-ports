# A television: tv.py pins.bin clock ntsc out.png [reference.png]
import sys, numpy as np
from scipy.signal import firwin, fftconvolve
from PIL import Image
pins = np.fromfile(sys.argv[1], np.uint8); fs = float(sys.argv[2]); ntsc = int(sys.argv[3])
G = np.array([1/10., 1/4.7, 1/2.2, 1/1.2, 1/.81])                     # the resistors, in mS
base = 3.3*sum(((pins >> i) & 1)*g for i, g in enumerate(G))/G.sum()
v = np.maximum(0, base - .68)*75/(75 + 36)                            # the transistor, 33 ohm and the 75 of the television
def lp(x, f, n): h = firwin(n | 1, f, fs=fs); return fftconvolve(x, h, 'same')
v = lp(v, 5.5e6, int(fs/7e5))                                         # the cable and the input
fsc = 3579545.45 if ntsc else 4433618.75
w = lp(v, .8e6, int(fs/4e5)); tip = np.percentile(w, 1); s = w < tip + .15    # the sync, without the carrier
e = np.flatnonzero(~s[:-1] & s[1:]); L = int(fs*(63.5e-6 if ntsc else 64e-6))
good = [i for i in e if i + L < len(v) and s[i+5:i+int(fs*4e-6)].mean() > .95 and s[i+int(fs*5.5e-6):i+int(fs*30e-6)].mean() < .01]
black = np.median([np.median(v[i+int(fs*8.6e-6):i+int(fs*10e-6)]) for i in good]); sync = black - tip
white = np.percentile(lp(v, 1e6, int(fs/3e5)), 99.5) - black
print('at the television: sync %.2f V (0.30), brightest %.2f V' % (sync, white))
v = (v - black)*.3/sync                                               # levels as the automatic gain does: sync = 0.3 V
n = np.arange(len(v)); osc = np.exp(-2j*np.pi*fsc*n/fs)
z = lp((2*v*osc).real, 1.0e6, int(fs/3e5)) + 1j*lp((2*v*osc).imag, 1.0e6, int(fs/3e5))
chroma = (z*np.conj(osc)).real; y = v - chroma                        # a notch filter
B = np.array([z[i+int(fs*6.2e-6):i+int(fs*7.4e-6)].mean() for i in good]); amp = np.median(abs(B))
print('sync %.0f mV, burst %.0f mV peak, lines %d, samples from %.2f to %.2f V' % (1000*sync, 1000*amp, len(good), v.min(), v.max()))
if not ntsc and amp > .03:                                            # a tube counts the lines by itself
    side = np.array([np.sign((B[k]*np.conj(B[k]/abs(B[k]) + B[k-1]/abs(B[k-1]))).imag) for k in range(1, len(B))])
    num = np.round((np.array(good[1:]) - good[1])/(fs*64e-6)).astype(int); want = side[0]*(-1.)**num
    bad = [n for n in range(1, len(side)) if num[n] == num[n-1] + 1 and side[n]*want[n] != side[n-1]*want[n-1]]
    print('PAL alternation: %d lines, wrong for %d, breaks at lines' % (len(side), (side != want).sum()), bad[:6])
W = 700; rows = []; prev = None; ph = 0
mono = amp < .03
for k, i in enumerate(good):
    a, b = i + int(fs*10.6e-6), i + int(fs*61.9e-6); q = np.linspace(a, b, W).astype(int); Y = y[q]
    if mono: rows.append(np.stack([v[q]]*3, 1)); continue
    if ntsc: d = z[q]*np.exp(-1j*(np.angle(B[k]) - np.pi))
    else:                                                             # the burst swings 45 degrees each side of -U
        o = B[k-1] if k else B[k+1]; mid = np.angle(B[k]/abs(B[k]) + o/abs(o)*np.exp(0j)); 
        off = np.angle(o/B[k]); 
        d = z[q]*np.exp(-1j*(np.angle(B[k]) - np.pi))
    rows.append((Y, d, B[k], i))
if not mono:
    out = []
    if ntsc:
        for Y, d, _, _ in rows: out.append((Y, d))
        # carrier sin for U: z of sin is -j
    else:
        # phase of each line against the carrier of the television, from two lines: the mean of both bursts is -U
        t = [np.angle(r[2]) for r in rows]; out = []
        for k, (Y, d, Bk, i) in enumerate(rows):
            o = rows[k-1][2] if k else rows[1][2]; u = Bk/abs(Bk) + o/abs(o); ax = -u/abs(u)
            side = np.sign((Bk*np.conj(u)).imag); zz = d*np.exp(1j*(np.angle(Bk) - np.pi))*np.conj(ax)
            out.append((Y, zz.real + 1j*zz.imag*side*-1))
        out = [(Y, (d + (out[k-1][1] if k else d))/2) for k, (Y, d) in enumerate(out)]   # the delay line
    rows = []
    for Y, d in out:
        U, V = d.real, d.imag; rows.append(np.stack([Y + V/.877, Y - .395*U - .581*V, Y + U/.492], 1))
im = np.array(rows)/.7; im = im[len(im)//2 - 4:] if len(im) > 400 else im
Image.fromarray((np.clip(im, 0, 1)*255).astype(np.uint8)).resize((W, 2*len(im)), 0).save(sys.argv[4])
