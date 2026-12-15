import glob,sys
d=sys.argv[1]
def ed(p,*r):
    f=glob.glob(d+'/src/*'+p)[0]; t=open(f,encoding='latin-1').read()
    for a,b in r:
        assert t.count(a)==1,(p,a,t.count(a)); t=t.replace(a,b)
    open(f,'w',encoding='latin-1').write(t)
ed('_INTCONTS.vhd',('when CNTADR =>','when x"e4" =>'),('when MSKADR =>','when x"e6" =>'))
ed('_CRTCREGS.vhd',('when CMDADR =>','when x"51" =>'),('when DATADR=>','when x"50" =>'))
ed('_KANJIROM.vhd',('				case ADR is\n				when BASEADR =>\n','				if ADR=BASEADR then\n'),('				when BASEADR+x"01" =>\n','				elsif ADR=BASEADR+x"01" then\n'),('					KNJADR(16 downto 9)<=WDAT;\n				when others=>\n				end case;','					KNJADR(16 downto 9)<=WDAT;\n				end if;'))
# every case gets a default: GHDL wants all nine values of std_logic covered
import re
for f in glob.glob(d+'/src/*.vhd'):
    L=open(f,encoding='latin-1').read().split('\n'); st=[]; out=[]
    for l in L:
        c=l.split('--')[0].lower()
        if re.search(r'\bend\s+case\b',c):
            if st and not st.pop(): out.append('when others => null;')
        elif re.search(r'\bcase\b.*\bis\b',c): st.append(False)
        if re.search(r'\bwhen\s+others\s*=>',c) and st and 'end case' not in c: st[-1]=True
        out.append(l)
    open(f,'w',encoding='latin-1').write('\n'.join(out))
# one range for every integer signal and port: GHDL wants formal and actual alike
for f in glob.glob(d+'/src/*.vhd'):
    if 'T80' in f: continue
    t=open(f,encoding='latin-1').read()
    t=re.sub(r'(?i)(:\s*(?:in|out|inout|buffer)?\s*)integer\s+range\s+0\s+to\s+[^;:\n]*?(?=\s*(:=|;|\n))',r'\1integer range 0 to 134217727',t)
    open(f,'w',encoding='latin-1').write(t)
# GHDL loses inout ports between modules: split them
def rs(p,*r):
    f=glob.glob(d+'/src/*'+p)[0]; t=open(f,encoding='latin-1').read()
    for a,b,n in r:
        t,k=re.subn(a,b,t); assert k==n,(p,a,k)
    open(f,'w',encoding='latin-1').write(t)
D3=lambda n:n
rs('_T80a_ce.vhd',(r'(?m)^(\s*)D(\s*): inout ',r'\1D\2: in ',1),(r"(?m)^\s*D <= DO when.*$",'',1))
rs('_SUBunitsMiSTer.vhd',(r'(?m)^(\s*)D(\s*): inout ',r'\1D\2: in ',1))
split=r'\1PMEMDAT_I : in std_logic_vector(15 downto 0);\n\1PMEMDAT_O : out std_logic_vector(15 downto 0);\n\1PMEMDAT_OE : out std_logic;'
rs('_PC88MiSTer.vhd',(r'(?m)^(\s*)D(\s*): inout ',r'\1D\2: in ',1),(r'(?im)^([ \t]*)PMEMDAT\s*: INOUT[^;]*;',split,2),(r'PMEMDAT\s*=>pMemDat,','PMEMDAT_I=>PMEMDAT_I, PMEMDAT_O=>PMEMDAT_O, PMEMDAT_OE=>PMEMDAT_OE,',1),(r'(pJoy[AB]\s*): inout',r'\1: in',2))
rs('_sdramcde0cvDEMU2.vhd',(r'(?im)^([ \t]*)PMEMDAT\s*: INOUT[^;]*;',split,1),(r'PMEMDAT\s*<=MEMDAT;',"PMEMDAT_O<=MEMDAT; PMEMDAT_OE<='1';",1),(r"PMEMDAT\s*<=\(others=>'Z'\);","PMEMDAT_OE<='0';",1),(r'<=PMEMDAT\b','<=PMEMDAT_I',21))
rs('_PC88MiSTer.vhd',(r"pJoy[AB]<=\(others=>'Z'\);",'',2))
# GHDL names instance outputs label_port, which clashes with signals called the same
for f in glob.glob(d+'/src/*.vhd'):
    t=open(f,encoding='latin-1').read()
    t=re.sub(r'(?im)^(\s*)(\w+)(\s*:\s*(?:entity\s+)?[\w.]+\s+(?:port|generic)\s+map\b)',r'\1ux\2\3',t)
    t=re.sub(r'(?im)^(\s*)(\w+)(\s*:\s*(?!process|block|case|if|for)\w+[ \t]*\n\s*(?:port|generic)\s+map\b)',r'\1ux\2\3',t)
    open(f,'w',encoding='latin-1').write(t)
