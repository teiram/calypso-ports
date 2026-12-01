from emu48 import M48
rom=open('/mnt/user-data/uploads/kbd_eprom.bin','rb').read()
CY=3.75e-6
def mk(pressed_fn=None, log=None):
    m=M48(rom); st={'ci':0,'addr':0,'last2':0xFF}
    def setci(v): st['ci']=v; m.pin_int=(v>>2)&1; m.pin_t1=(v>>1)&1
    setci(0); m.p2_pins=lambda l:(l&0xEF)|((st['ci']&1)<<4)
    def onp2(v):
        if (st['last2']&0x80) and not (v&0x80): st['addr']=m.p1
        st['last2']=v
    m.on_p2=onp2
    def p1in():
        a=st['addr']; 
        if log is not None: log.append('%02X'%a)
        return pressed_fn(a) if pressed_fn else 0xFF
    m.p1_in=p1in
    return m,st,setci
def run(m,ms):
    e=m.cycles+ms*1e-3/CY
    while m.cycles<e: m.step()
if __name__=='__main__':
    log=[]; m,st,setci=mk(None,log); run(m,30)
    from collections import Counter
    print(Counter(log))
