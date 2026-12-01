from emu48 import M48
import sys
rom=open('/mnt/user-data/uploads/kbd_eprom.bin','rb').read()
m=M48(rom); CY=3.75e-6
ci={'v':0}
def setci(v):
    ci['v']=v; m.pin_int=(v>>2)&1; m.pin_t1=(v>>1)&1
setci(0)
m.p2_pins=lambda latch:(latch&0xEF)|((ci['v']&1)<<4)
HW=float(sys.argv[1]) if len(sys.argv)>1 else 2.0
IDX_OFF=float(sys.argv[2]) if len(sys.argv)>2 else 10.0
ev=[]
def t(): return m.cycles*CY*1e3
m.on_movx=lambda addr,a,p2: ev.append((round(t(),2),'ST2=%02X'%a))
lastp2=[0xFF]
def onp2(v):
    for b in (2,3,1,0):
        if (v^lastp2[0])>>b&1: ev.append((round(t(),2),'P2.%d->%d'%(b,(v>>b)&1)))
    lastp2[0]=v
m.on_p2=onp2
def hole(tm):   # T0 level as function of time (ms)
    ph=tm%200.0
    for k in range(10):
        s=k*20.0
        if s<=ph<s+HW: return 1
    # index hole between sector 9 and 0
    if 190.0<=ph<190.0+HW: return 1
    return 0
def run(ms,holes=True):
    end=m.cycles+ms*1e-3/CY
    while m.cycles<end:
        if holes: m.pin_t0=hole(t())
        m.step()
run(10,False)
setci(5); n0=len(ev); run(700)

prev=None
for e in ev[n0:]:
    if e[1].startswith('ST2'):
        if e[1]!=prev: print(e); prev=e[1]
    else: print(e)

