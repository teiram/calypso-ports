class M48:
    def __init__(s, rom):
        s.rom=rom; s.ram=[0]*64; s.pc=0; s.a=0; s.c=0; s.ac=0; s.f0=0; s.f1=0; s.bs=0; s.sp=0
        s.t=0; s.tf=0; s.tcnti=0; s.eint=0; s.in_int=0; s.prescale=0; s.timer_run=0; s.cnt_mode=0
        s.p1=0xFF; s.p2=0xFF; s.bus=0xFF; s.exp=[0xF]*4
        s.pin_t0=0; s.pin_t1=0; s.pin_int=1       # INT is active low
        s.p1_in=lambda: 0xFF; s.p2_in_mask=0       # callbacks
        s.p2_pins=lambda latch: latch
        s.movx_w=[]; s.cycles=0; s.log=None
        s.on_p1=None; s.on_p2=None; s.on_movx=None; s.movx_read=lambda addr: 0xFF
    def r(s,n): return s.ram[(24 if s.bs else 0)+(n&7)]
    def wr(s,n,v): s.ram[(24 if s.bs else 0)+(n&7)]=v&0xFF
    def psw(s): return (s.c<<7)|(s.ac<<6)|(s.f0<<5)|(s.bs<<4)|8|s.sp
    def setpsw(s,v): s.c=(v>>7)&1; s.ac=(v>>6)&1; s.f0=(v>>5)&1; s.bs=(v>>4)&1; s.sp=v&7
    def push(s):
        a=8+2*s.sp; s.ram[a]=s.pc&0xFF; s.ram[a+1]=((s.pc>>8)&0xF)|(s.psw()&0xF0); s.sp=(s.sp+1)&7
    def pop(s,psw):
        s.sp=(s.sp-1)&7; a=8+2*s.sp; pc=s.ram[a]|((s.ram[a+1]&0xF)<<8)
        if psw: s.setpsw((s.ram[a+1]&0xF0)|(s.psw()&0x0F)); 
        return pc
    def rd_ind(s,i): return s.ram[s.r(i)&0x3F]
    def wr_ind(s,i,v): s.ram[s.r(i)&0x3F]=v&0xFF
    def fetch(s): 
        b=s.rom[s.pc&0x7FF]; s.pc=(s.pc+1)&0x7FF; return b
    def tick(s,n):
        s.cycles+=n
        if s.timer_run:
            s.prescale+=n
            while s.prescale>=32:
                s.prescale-=32; s.t=(s.t+1)&0xFF
                if s.t==0: s.tf=1
    def step(s):
        # interrupts
        if not s.in_int:
            if s.eint and s.pin_int==0:
                s.push(); s.pc=3; s.in_int=1; s.tick(2); return
            if s.tcnti and s.tf:
                s.tf=0; s.push(); s.pc=7; s.in_int=1; s.tick(2); return
        op=s.fetch(); s.cyc=1
        pg=lambda: (s.pc&0xF00)
        def jc(cond):
            n=s.fetch(); s.cyc=2
            if cond: s.pc=((s.pc-1)&0xF00)|n
        i=op&1; r=op&7
        if op==0x00: pass
        elif op==0x02: s.bus=s.a
        elif op==0x03: s.add(s.fetch(),0); s.cyc=2
        elif op&0x1F==0x04: n=s.fetch(); s.pc=((op>>5)<<8)|n; s.cyc=2
        elif op==0x05: s.eint=1
        elif op==0x07: s.a=(s.a-1)&0xFF
        elif op==0x08: s.a=s.bus; s.cyc=2
        elif op==0x09: s.a=s.p1_in(); s.cyc=2
        elif op==0x0A: s.a=s.p2_pins(s.p2); s.cyc=2
        elif op in(0x0C,0x0D,0x0E,0x0F): s.a=s.exp[op&3]&0xF; s.cyc=2
        elif op in(0x10,0x11): v=(s.rd_ind(i)+1)&0xFF; s.wr_ind(i,v)
        elif op&0x1F==0x12: jc((s.a>>(op>>5))&1)
        elif op==0x13: s.add(s.fetch(),s.c); s.cyc=2
        elif op&0x1F==0x14: n=s.fetch(); s.push(); s.pc=((op>>5)<<8)|n; s.cyc=2
        elif op==0x15: s.eint=0
        elif op==0x16: jc(s.tf); s.tf=0 if s.tf else s.tf
        elif op==0x17: s.a=(s.a+1)&0xFF
        elif 0x18<=op<=0x1F: s.wr(r,(s.r(r)+1)&0xFF)
        elif op in(0x20,0x21): v=s.rd_ind(i); s.wr_ind(i,s.a); s.a=v
        elif op==0x23: s.a=s.fetch(); s.cyc=2
        elif op==0x25: s.tcnti=1
        elif op==0x26: jc(s.pin_t0==0)
        elif op==0x27: s.a=0; s.c=0 if False else s.c
        elif 0x28<=op<=0x2F: v=s.r(r); s.wr(r,s.a); s.a=v
        elif op in(0x30,0x31): v=s.rd_ind(i); s.wr_ind(i,(v&0xF0)|(s.a&0x0F)); s.a=(s.a&0xF0)|(v&0x0F)
        elif op==0x35: s.tcnti=0
        elif op==0x36: jc(s.pin_t0==1)
        elif op==0x37: s.a^=0xFF
        elif op==0x39: s.p1=s.a; s.cyc=2; s.on_p1 and s.on_p1(s.p1)
        elif op==0x3A: s.p2=s.a; s.cyc=2; s.on_p2 and s.on_p2(s.p2)
        elif op in(0x3C,0x3D,0x3E,0x3F): s.exp[op&3]=s.a&0xF; s.cyc=2
        elif op in(0x40,0x41): s.a|=s.rd_ind(i)
        elif op==0x42: s.a=s.t
        elif op==0x43: s.a|=s.fetch(); s.cyc=2
        elif op==0x45: s.timer_run=1; s.cnt_mode=1
        elif op==0x46: jc(s.pin_t1==0)
        elif op==0x47: s.a=((s.a<<4)|(s.a>>4))&0xFF
        elif 0x48<=op<=0x4F: s.a|=s.r(r)
        elif op in(0x50,0x51): s.a&=s.rd_ind(i)
        elif op==0x53: s.a&=s.fetch(); s.cyc=2
        elif op==0x55: s.timer_run=1; s.cnt_mode=0
        elif op==0x56: jc(s.pin_t1==1)
        elif op==0x57:
            a=s.a
            if (a&0xF)>9 or s.ac: a+=6
            if a>0xFF or (a&0xF0)>0x90 or s.c:
                a+=0x60
            s.c=1 if a>0xFF else s.c
            s.a=a&0xFF
        elif 0x58<=op<=0x5F: s.a&=s.r(r)
        elif op in(0x60,0x61): s.add(s.rd_ind(i),0)
        elif op==0x62: s.t=s.a
        elif op==0x65: s.timer_run=0
        elif op==0x67: n=s.a&1; s.a=(s.a>>1)|(s.c<<7); s.c=n
        elif 0x68<=op<=0x6F: s.add(s.r(r),0)
        elif op in(0x70,0x71): s.add(s.rd_ind(i),s.c)
        elif op==0x75: pass
        elif op==0x76: jc(s.f1)
        elif op==0x77: s.a=((s.a>>1)|(s.a<<7))&0xFF
        elif 0x78<=op<=0x7F: s.add(s.r(r),s.c)
        elif op in(0x80,0x81): s.a=s.movx_read(s.r(i)); s.cyc=2
        elif op==0x83: s.pc=s.pop(False); s.cyc=2
        elif op==0x85: s.f0=0
        elif op==0x86: jc(s.pin_int==0)
        elif op==0x88: s.bus|=s.fetch(); s.cyc=2
        elif op==0x89: s.p1|=s.fetch(); s.cyc=2; s.on_p1 and s.on_p1(s.p1)
        elif op==0x8A: s.p2|=s.fetch(); s.cyc=2; s.on_p2 and s.on_p2(s.p2)
        elif op in(0x8C,0x8D,0x8E,0x8F): s.exp[op&3]|=s.a&0xF; s.cyc=2
        elif op in(0x90,0x91): s.cyc=2; s.on_movx and s.on_movx(s.r(i),s.a,s.p2)
        elif op==0x93: s.pc=s.pop(True); s.in_int=0; s.cyc=2
        elif op==0x95: s.f0^=1
        elif op==0x96: jc(s.a!=0)
        elif op==0x97: s.c=0
        elif op==0x98: s.bus&=s.fetch(); s.cyc=2
        elif op==0x99: s.p1&=s.fetch(); s.cyc=2; s.on_p1 and s.on_p1(s.p1)
        elif op==0x9A: s.p2&=s.fetch(); s.cyc=2; s.on_p2 and s.on_p2(s.p2)
        elif op in(0x9C,0x9D,0x9E,0x9F): s.exp[op&3]&=s.a&0xF; s.cyc=2
        elif op in(0xA0,0xA1): s.wr_ind(i,s.a)
        elif op==0xA3: s.a=s.rom[(((s.pc-1)&0x700)|s.a)]; s.cyc=2
        elif op==0xA5: s.f1=0
        elif op==0xA7: s.c^=1
        elif 0xA8<=op<=0xAF: s.wr(r,s.a)
        elif op in(0xB0,0xB1): s.wr_ind(i,s.fetch()); s.cyc=2
        elif op==0xB3: s.pc=((s.pc-1)&0xF00)|s.rom[((s.pc-1)&0xF00)|s.a]; s.cyc=2
        elif op==0xB5: s.f1^=1
        elif op==0xB6: jc(s.f0)
        elif 0xB8<=op<=0xBF: s.wr(r,s.fetch()); s.cyc=2
        elif op==0xC5: s.bs=0
        elif op==0xC6: jc(s.a==0)
        elif op==0xC7: s.a=s.psw()
        elif 0xC8<=op<=0xCF: s.wr(r,(s.r(r)-1)&0xFF)
        elif op in(0xD0,0xD1): s.a^=s.rd_ind(i)
        elif op==0xD3: s.a^=s.fetch(); s.cyc=2
        elif op==0xD5: s.bs=1
        elif op==0xD7: s.setpsw(s.a)
        elif 0xD8<=op<=0xDF: s.a^=s.r(r)
        elif op==0xE3: s.a=s.rom[0x300|s.a]; s.cyc=2
        elif op==0xE5: pass
        elif op==0xE6: jc(s.c==0)
        elif op==0xE7: s.a=((s.a<<1)|(s.a>>7))&0xFF
        elif 0xE8<=op<=0xEF:
            v=(s.r(r)-1)&0xFF; s.wr(r,v); jc(v!=0)
        elif op in(0xF0,0xF1): s.a=s.rd_ind(i)
        elif op==0xF5: pass
        elif op==0xF6: jc(s.c)
        elif op==0xF7: n=s.a>>7; s.a=((s.a<<1)|s.c)&0xFF; s.c=n
        elif 0xF8<=op<=0xFF: s.a=s.r(r)
        else: raise Exception('bad op %02X at %03X'%(op,s.pc-1))
        s.tick(s.cyc)
    def add(s,v,c):
        t=s.a+v+c; s.ac=1 if ((s.a&0xF)+(v&0xF)+c)>0xF else 0; s.c=1 if t>0xFF else 0; s.a=t&0xFF
