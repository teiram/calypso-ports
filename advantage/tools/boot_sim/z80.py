class Z80:
    def __init__(s, rd, wr, inp, out):
        s.rd, s.wr, s.inp, s.out = rd, wr, inp, out
        s.A=s.F=s.B=s.C=s.D=s.E=s.H=s.L=0
        s.A_=s.F_=s.B_=s.C_=s.D_=s.E_=s.H_=s.L_=0
        s.IX=s.IY=0; s.SP=0xFFFF; s.PC=0; s.I=0; s.R=0; s.iff1=s.iff2=0; s.im=0; s.halt=False
        s.T=0
    # flags
    def fl(s,S=None): pass
    @property
    def BC(s): return (s.B<<8)|s.C
    @BC.setter
    def BC(s,v): s.B=(v>>8)&255; s.C=v&255
    @property
    def DE(s): return (s.D<<8)|s.E
    @DE.setter
    def DE(s,v): s.D=(v>>8)&255; s.E=v&255
    @property
    def HL(s): return (s.H<<8)|s.L
    @HL.setter
    def HL(s,v): s.H=(v>>8)&255; s.L=v&255
    @property
    def AF(s): return (s.A<<8)|s.F
    @AF.setter
    def AF(s,v): s.A=(v>>8)&255; s.F=v&255
    def f8(s): v=s.rd(s.PC); s.PC=(s.PC+1)&0xFFFF; return v
    def f16(s): l=s.f8(); h=s.f8(); return l|(h<<8)
    def push(s,v): s.SP=(s.SP-1)&0xFFFF; s.wr(s.SP,v>>8); s.SP=(s.SP-1)&0xFFFF; s.wr(s.SP,v&255)
    def pop(s): l=s.rd(s.SP); s.SP=(s.SP+1)&0xFFFF; h=s.rd(s.SP); s.SP=(s.SP+1)&0xFFFF; return l|(h<<8)
    # flag helpers
    def setf(s,S,Z,H,PV,N,C): s.F=(S<<7)|(Z<<6)|(H<<4)|(PV<<2)|(N<<1)|C
    def par(s,v): return 1 if bin(v&255).count('1')%2==0 else 0
    def getr(s,r,ix=None):
        if r==0: return s.B
        if r==1: return s.C
        if r==2: return s.D
        if r==3: return s.E
        if r==4: return (ix>>8)&255 if ix is not None else s.H
        if r==5: return ix&255 if ix is not None else s.L
        if r==7: return s.A
    def setr(s,r,v,ix=None):
        v&=255
        if r==0: s.B=v
        elif r==1: s.C=v
        elif r==2: s.D=v
        elif r==3: s.E=v
        elif r==4:
            if ix is not None: return ('ixh',v)
            s.H=v
        elif r==5:
            if ix is not None: return ('ixl',v)
            s.L=v
        elif r==7: s.A=v
    def alu(s,op,v):
        a=s.A; c=s.F&1
        if op in(0,1,2,3,7):
            cin=c if op in(1,3) else 0
            if op in(2,3,7): r=a-v-cin
            else: r=a+v+cin
            res=r&255
            if op in(2,3,7):
                H=1 if ((a&15)-(v&15)-cin)<0 else 0
                PV=1 if ((a^v)&(a^res)&0x80) else 0
                s.setf(res>>7,1 if res==0 else 0,H,PV,1,1 if r<0 else 0)
            else:
                H=1 if ((a&15)+(v&15)+cin)>15 else 0
                PV=1 if (~(a^v)&(a^res)&0x80) else 0
                s.setf(res>>7,1 if res==0 else 0,H,PV,0,1 if r>255 else 0)
            if op!=7: s.A=res
        elif op==4: s.A=a&v; r=s.A; s.setf(r>>7,r==0,1,s.par(r),0,0)
        elif op==5: s.A=a^v; r=s.A; s.setf(r>>7,r==0,0,s.par(r),0,0)
        elif op==6: s.A=a|v; r=s.A; s.setf(r>>7,r==0,0,s.par(r),0,0)
    def cc(s,n):
        f=s.F
        return [not f&0x40, bool(f&0x40), not f&1, bool(f&1), not f&4, bool(f&4), not f&0x80, bool(f&0x80)][n]
    def incdec(s,v,dec):
        c=s.F&1
        r=(v-1 if dec else v+1)&255
        H=1 if ((v&15)==0 if dec else (v&15)==15) else 0
        PV=1 if (v==0x80 if dec else v==0x7F) else 0
        s.setf(r>>7,r==0,H,PV,1 if dec else 0,c); return r
    def rot(s,op,v):
        c=s.F&1
        if op==0: n=v>>7; r=((v<<1)|n)&255
        elif op==1: n=v&1; r=(v>>1)|(n<<7)
        elif op==2: n=v>>7; r=((v<<1)|c)&255
        elif op==3: n=v&1; r=(v>>1)|(c<<7)
        elif op==4: n=v>>7; r=(v<<1)&255
        elif op==5: n=v&1; r=(v>>1)|(v&0x80)
        elif op==6: n=v>>7; r=((v<<1)|1)&255
        else: n=v&1; r=v>>1
        s.setf(r>>7,r==0,0,s.par(r),0,n); return r
    def add16(s,a,b):
        r=a+b; H=1 if ((a&0xFFF)+(b&0xFFF))>0xFFF else 0
        s.F=(s.F&0xC4)|(H<<4)|(1 if r>0xFFFF else 0); return r&0xFFFF
    def rp(s,p,ix=None):
        return [s.BC,s.DE,(ix if ix is not None else s.HL),s.SP][p]
    def setrp(s,p,v,ix=None):
        v&=0xFFFF
        if p==0: s.BC=v
        elif p==1: s.DE=v
        elif p==2:
            if ix is None: s.HL=v
            else: return v
        else: s.SP=v
    def step(s):
        s.T0=s.T
        op=s.f8(); s.R=(s.R+1)&127
        ix=None; reg=None
        if op in(0xDD,0xFD):
            reg='IX' if op==0xDD else 'IY'; ix=s.IX if op==0xDD else s.IY
            op=s.f8()
        def sethl(v):
            if reg=='IX': s.IX=v
            elif reg=='IY': s.IY=v
            else: s.HL=v
        def hlv(): return ix if ix is not None else s.HL
        def addr_hl():
            if ix is not None:
                d=s.f8(); d=d-256 if d>127 else d; s.T+=8; return (ix+d)&0xFFFF
            return s.HL
        x=op>>6; y=(op>>3)&7; z=op&7; p=y>>1; q=y&1
        s.T+=4
        if op==0xCB:
            if ix is not None:
                d=s.f8(); d=d-256 if d>127 else d; a=(ix+d)&0xFFFF; o2=s.f8(); v=s.rd(a); s.T+=15
                x2=o2>>6; y2=(o2>>3)&7
                if x2==0: r=s.rot(y2,v); s.wr(a,r)
                elif x2==1: s.bit(y2,v)
                elif x2==2: s.wr(a,v&~(1<<y2))
                else: s.wr(a,v|(1<<y2))
                return
            o2=s.f8(); x2=o2>>6; y2=(o2>>3)&7; z2=o2&7
            v=s.rd(s.HL) if z2==6 else s.getr(z2)
            if z2==6: s.T+=4
            if x2==0: r=s.rot(y2,v)
            elif x2==1: s.bit(y2,v); return
            elif x2==2: r=v&~(1<<y2)
            else: r=v|(1<<y2)
            if z2==6: s.wr(s.HL,r)
            else: s.setr(z2,r)
            return
        if op==0xED:
            o=s.f8(); s.edop(o); return
        if x==0:
            if z==0:
                if y==0: pass
                elif y==1: s.AF,s.A_,s.F_=(s.A_<<8)|s.F_,s.A,s.F
                elif y==2:
                    e=s.f8(); e=e-256 if e>127 else e; s.B=(s.B-1)&255; s.T+=4
                    if s.B: s.PC=(s.PC+e)&0xFFFF; s.T+=5
                elif y==3: e=s.f8(); e=e-256 if e>127 else e; s.PC=(s.PC+e)&0xFFFF; s.T+=8
                else:
                    e=s.f8(); e=e-256 if e>127 else e; s.T+=3
                    if s.cc(y-4): s.PC=(s.PC+e)&0xFFFF; s.T+=5
            elif z==1:
                if q==0:
                    n=s.f16(); s.T+=6
                    if p==2: sethl(n)
                    else: s.setrp(p,n)
                else: 
                    r=s.add16(hlv(),s.rp(p,hlv() if p==2 else None)); sethl(r); s.T+=7
            elif z==2:
                if p==0:
                    if q==0: s.wr(s.BC,s.A)
                    else: s.A=s.rd(s.BC)
                elif p==1:
                    if q==0: s.wr(s.DE,s.A)
                    else: s.A=s.rd(s.DE)
                elif p==2:
                    n=s.f16()
                    if q==0: s.wr(n,hlv()&255); s.wr(n+1,hlv()>>8)
                    else: sethl(s.rd(n)|(s.rd(n+1)<<8))
                else:
                    n=s.f16()
                    if q==0: s.wr(n,s.A)
                    else: s.A=s.rd(n)
                s.T+=6
            elif z==3:
                if p==2:
                    v=(hlv()+(1 if q==0 else -1))&0xFFFF; sethl(v)
                else:
                    v=(s.rp(p)+(1 if q==0 else -1))&0xFFFF; s.setrp(p,v)
                s.T+=2
            elif z in(4,5):
                dec=(z==5)
                if y==6:
                    a=addr_hl(); v=s.rd(a); s.wr(a,s.incdec(v,dec)); s.T+=7
                else:
                    v=s.getr(y,ix); r=s.incdec(v,dec); s.setr_ix(y,r,reg)
            elif z==6:
                if y==6:
                    a=addr_hl(); n=s.f8(); s.wr(a,n); s.T+=3
                else:
                    n=s.f8(); s.setr_ix(y,n,reg); s.T+=3
            else:
                if y<4:
                    f0=s.F; r=s.rot(y,s.A); c=s.F&1; s.A=r; s.F=(f0&0xC4)|c
                elif y==4: s.daa()
                elif y==5: s.A^=255; s.F|=0x12
                elif y==6: s.F=(s.F&0xC4)|1
                else: s.F=(s.F&0xC4)|((s.F&1)^1)|(0x10 if s.F&1 else 0)
        elif x==1:
            if op==0x76: s.halt=True; s.PC=(s.PC-1)&0xFFFF
            else:
                if y==6:
                    a=addr_hl(); v=s.getr(z) if True else 0; 
                    if z in(4,5) and ix is not None: v=s.getr(z)  # H/L real regs
                    s.wr(a,v); s.T+=3
                elif z==6:
                    a=addr_hl(); v=s.rd(a); 
                    s.setr(y,v); s.T+=3
                else:
                    v=s.getr(z,ix); s.setr_ix(y,v,reg)
        elif x==2:
            if z==6: a=addr_hl(); v=s.rd(a); s.T+=3
            else: v=s.getr(z,ix)
            s.alu(y,v)
        else:
            if z==0:
                s.T+=1
                if s.cc(y): s.PC=s.pop(); s.T+=6
            elif z==1:
                if q==0:
                    v=s.pop(); s.T+=6
                    if p==0: s.BC=v
                    elif p==1: s.DE=v
                    elif p==2: sethl(v)
                    else: s.AF=v
                else:
                    if p==0: s.PC=s.pop(); s.T+=6
                    elif p==1:
                        s.B,s.B_=s.B_,s.B; s.C,s.C_=s.C_,s.C; s.D,s.D_=s.D_,s.D; s.E,s.E_=s.E_,s.E; s.H,s.H_=s.H_,s.H; s.L,s.L_=s.L_,s.L
                    elif p==2: s.PC=hlv()
                    else: s.SP=hlv(); s.T+=2
            elif z==2:
                n=s.f16(); s.T+=6
                if s.cc(y): s.PC=n
            elif z==3:
                if y==0: s.PC=s.f16(); s.T+=6
                elif y==2: n=s.f8(); s.out((s.A<<8)|n,s.A); s.T+=7
                elif y==3: n=s.f8(); s.A=s.inp((s.A<<8)|n); s.T+=7
                elif y==4:
                    l=s.rd(s.SP); h=s.rd(s.SP+1); s.wr(s.SP,hlv()&255); s.wr(s.SP+1,hlv()>>8); sethl(l|(h<<8)); s.T+=15
                elif y==5: s.DE,s.HL=s.HL,s.DE
                elif y==6: s.iff1=s.iff2=0
                elif y==7: s.iff1=s.iff2=1
            elif z==4:
                n=s.f16(); s.T+=6
                if s.cc(y): s.push(s.PC); s.PC=n; s.T+=7
            elif z==5:
                s.T+=1
                if q==0:
                    v=[s.BC,s.DE,hlv(),s.AF][p]; s.push(v); s.T+=6
                else:
                    n=s.f16(); s.push(s.PC); s.PC=n; s.T+=13
            elif z==6: n=s.f8(); s.alu(y,n); s.T+=3
            else: s.push(s.PC); s.PC=y*8; s.T+=7
    def setr_ix(s,r,v,reg):
        v&=255
        if reg and r in(4,5):
            ix=s.IX if reg=='IX' else s.IY
            ix=(ix&0x00FF)|(v<<8) if r==4 else (ix&0xFF00)|v
            if reg=='IX': s.IX=ix
            else: s.IY=ix
        else: s.setr(r,v)
    def bit(s,b,v):
        z=0 if (v>>b)&1 else 1
        s.F=(s.F&1)|0x10|(z<<6)|(z<<2)|((v&0x80) if b==7 and not z else 0)
    def daa(s):
        a=s.A; c=s.F&1; n=(s.F>>1)&1; h=(s.F>>4)&1
        adj=0
        if h or (a&15)>9: adj|=6
        if c or a>0x99: adj|=0x60; c=1
        a=(a-adj)&255 if n else (a+adj)&255
        s.A=a; s.setf(a>>7,a==0,0,s.par(a),n,c)
    def edop(s,o):
        x=o>>6;y=(o>>3)&7;z=o&7;p=y>>1;q=y&1
        s.T+=4
        if x==1:
            if z==0:
                v=s.inp(s.BC); 
                if y!=6: s.setr(y,v)
                s.setf(v>>7,v==0,0,s.par(v),0,s.F&1); s.T+=4
            elif z==1:
                v=0 if y==6 else s.getr(y); s.out(s.BC,v); s.T+=4
            elif z==2:
                hl=s.HL; r=s.rp(p); c=s.F&1
                if q==0: t=hl-r-c; H=1 if ((hl&0xFFF)-(r&0xFFF)-c)<0 else 0; res=t&0xFFFF; PV=1 if ((hl^r)&(hl^res)&0x8000) else 0; N=1; C=1 if t<0 else 0
                else: t=hl+r+c; H=1 if ((hl&0xFFF)+(r&0xFFF)+c)>0xFFF else 0; res=t&0xFFFF; PV=1 if (~(hl^r)&(hl^res)&0x8000) else 0; N=0; C=1 if t>0xFFFF else 0
                s.HL=res; s.setf(res>>15,res==0,H,PV,N,C); s.T+=7
            elif z==3:
                n=s.f16()
                if q==0: v=s.rp(p); s.wr(n,v&255); s.wr(n+1,v>>8)
                else: s.setrp(p,s.rd(n)|(s.rd(n+1)<<8))
                s.T+=12
            elif z==4: r=(-s.A)&255; s.setf(r>>7,r==0,1 if (s.A&15) else 0,1 if s.A==0x80 else 0,1,1 if s.A else 0); s.A=r
            elif z==5: s.PC=s.pop(); s.iff1=s.iff2; s.T+=6
            elif z==6: s.im=[0,0,1,2][y&3]
            else:
                if y==0: s.I=s.A
                elif y==1: s.R=s.A
                elif y==2: s.A=s.I
                elif y==3: s.A=s.R
                else: pass
                s.T+=1
        elif x==2 and z<4 and y>=4:
            inc=(y&1)==0; rep=y>=6
            while True:
                if z==0:   # LDI/LDD
                    s.wr(s.DE,s.rd(s.HL)); d=1 if inc else -1
                    s.HL=(s.HL+d)&0xFFFF; s.DE=(s.DE+d)&0xFFFF; s.BC=(s.BC-1)&0xFFFF
                    s.F=(s.F&0xC1)|(4 if s.BC else 0); s.T+=12
                elif z==1:
                    v=s.rd(s.HL); r=(s.A-v)&255; d=1 if inc else -1; s.HL=(s.HL+d)&0xFFFF; s.BC=(s.BC-1)&0xFFFF
                    s.F=(s.F&1)|2|(0x80 if r&0x80 else 0)|(0x40 if r==0 else 0)|(4 if s.BC else 0); s.T+=12
                elif z==2:
                    v=s.inp(s.BC); s.wr(s.HL,v); s.B=(s.B-1)&255; d=1 if inc else -1; s.HL=(s.HL+d)&0xFFFF
                    s.F=(s.F&0xBF)|(0x40 if s.B==0 else 0)|2; s.T+=12
                else:
                    v=s.rd(s.HL); s.B=(s.B-1)&255; s.out(s.BC,v); d=1 if inc else -1; s.HL=(s.HL+d)&0xFFFF
                    s.F=(s.F&0xBF)|(0x40 if s.B==0 else 0)|2; s.T+=12
                if not rep: break
                if (z in(0,1) and s.BC==0) or (z in(2,3) and s.B==0) or (z==1 and s.F&0x40): break
                s.T+=5
                if hasattr(s,'tick_cb'): s.tick_cb()
        else:
            pass
