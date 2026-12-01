import sys
d=open(sys.argv[1],'rb').read()
def dis(pc):
    op=d[pc]; n=1; hi=op&0xF8; r=op&7; i=op&1
    nb=lambda: d[pc+1]
    s=None
    simple={0x00:'NOP',0x02:'OUTL BUS,A',0x05:'EN I',0x07:'DEC A',0x08:'INS A,BUS',0x09:'IN A,P1',0x0A:'IN A,P2',0x15:'DIS I',0x17:'INC A',
    0x25:'EN TCNTI',0x27:'CLR A',0x35:'DIS TCNTI',0x37:'CPL A',0x39:'OUTL P1,A',0x3A:'OUTL P2,A',0x42:'MOV A,T',0x45:'STRT CNT',0x47:'SWAP A',
    0x55:'STRT T',0x57:'DA A',0x62:'MOV T,A',0x65:'STOP TCNT',0x67:'RRC A',0x75:'ENT0 CLK',0x77:'RR A',0x83:'RET',0x85:'CLR F0',0x93:'RETR',
    0x95:'CPL F0',0x97:'CLR C',0xA3:'MOVP A,@A',0xA5:'CLR F1',0xA7:'CPL C',0xB3:'JMPP @A',0xB5:'CPL F1',0xC5:'SEL RB0',0xC7:'MOV A,PSW',
    0xD5:'SEL RB1',0xD7:'MOV PSW,A',0xE3:'MOVP3 A,@A',0xE5:'SEL MB0',0xE7:'RL A',0xF5:'SEL MB1',0xF7:'RLC A'}
    if op in simple: return 1,simple[op]
    if op&0x1F==0x04: return 2,'JMP %03X'%(((op>>5)<<8)|nb())
    if op&0x1F==0x14: return 2,'CALL %03X'%(((op>>5)<<8)|nb())
    if op&0x1F==0x12: return 2,'JB%d %03X'%(op>>5,(pc&0x700)|nb())
    cj={0x16:'JTF',0x26:'JNT0',0x36:'JT0',0x46:'JNT1',0x56:'JT1',0x76:'JF1',0x86:'JNI',0x96:'JNZ',0xB6:'JF0',0xC6:'JZ',0xE6:'JNC',0xF6:'JC'}
    if op in cj: return 2,'%s %03X'%(cj[op],(pc&0xF00)|nb())
    imm={0x03:'ADD A,#',0x13:'ADDC A,#',0x23:'MOV A,#',0x43:'ORL A,#',0x53:'ANL A,#',0xD3:'XRL A,#',0x88:'ORL BUS,#',0x89:'ORL P1,#',0x8A:'ORL P2,#',0x98:'ANL BUS,#',0x99:'ANL P1,#',0x9A:'ANL P2,#'}
    if op in imm: return 2,'%s%02X'%(imm[op],nb())
    if op in (0xB0,0xB1): return 2,'MOV @R%d,#%02X'%(i,nb())
    if hi==0xB8: return 2,'MOV R%d,#%02X'%(r,nb())
    if hi==0xE8: return 2,'DJNZ R%d,%03X'%(r,(pc&0xF00)|nb())
    t2={0x10:'INC @R',0x20:'XCH A,@R',0x30:'XCHD A,@R',0x40:'ORL A,@R',0x50:'ANL A,@R',0x60:'ADD A,@R',0x70:'ADDC A,@R',0x80:'MOVX A,@R',0x90:'MOVX @R,A',0xA0:'MOV @R,A',0xD0:'XRL A,@R',0xF0:'MOV A,@R'}
    if op&0xFE in t2: return 1,(t2[op&0xFE].replace('@R','@R%d'%i))
    t8={0x18:'INC R',0x28:'XCH A,R',0x48:'ORL A,R',0x58:'ANL A,R',0x68:'ADD A,R',0x78:'ADDC A,R',0xA8:'MOV R,A',0xC8:'DEC R',0xD8:'XRL A,R',0xF8:'MOV A,R'}
    if hi in t8: return 1,t8[hi]+'%d'%r
    pd={0x0C:'MOVD A,P',0x3C:'MOVD P,A',0x8C:'ORLD P,A',0x9C:'ANLD P,A'}
    if op&0xFC in pd: return 1,pd[op&0xFC].replace('P','P%d'%(4+(op&3)),1) if 'A,P' in pd[op&0xFC] or True else ''
    return 1,'DB %02X'%op
pc=0
out=[]
while pc<len(d):
    n,s=dis(pc) if pc<len(d) else (1,'')
    if pc+n>len(d): n=1
    out.append('%03X: %-14s %s'%(pc,' '.join('%02X'%b for b in d[pc:pc+n]),s)); pc+=n
open(sys.argv[2],'w').write('\n'.join(out))
