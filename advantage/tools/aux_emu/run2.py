from emu48 import M48
import sys
rom=open('/mnt/user-data/uploads/kbd_eprom.bin','rb').read()
m=M48(rom); CY=3.75e-6
ci={'v':0}
def setci(v):
    ci['v']=v; m.pin_int=(v>>2)&1; m.pin_t1=(v>>1)&1
setci(0)
m.p2_pins=lambda latch:(latch&0xEF)|((ci['v']&1)<<4)
ev=[]
m.on_movx=lambda addr,a,p2: ev.append((round(m.cycles*CY*1e3,2),'ST2=%02X'%a,'AUX=%X'%(p2&0xF)))
p2log=[]
m.on_p2=lambda v: p2log.append((round(m.cycles*CY*1e3,2),'P2=%02X'%v))
def run(ms):
    end=m.cycles+ms*1e-3/CY
    while m.cycles<end: m.step()
def cmd(v,hold=4):
    n0=len(ev); setci(v); run(hold); print('cmd',v,'->',ev[n0:])
run(10)
print('boot:',ev)
for c in [0,5,0,1,2,3,0,3,0,4,0,6,7,0,7,0]:
    cmd(c)
print('pc',hex(m.pc))
