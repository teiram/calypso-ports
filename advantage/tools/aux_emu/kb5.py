from kb3 import *
import json
def trial(keys, hold=120, probe=None):
    pr={'on':False}
    def pf(a):
        if pr['on'] and a<0x20:
            v=0xFF
            for (c,r) in keys:
                if (a&0xF)==c: v&=~(1<<r)
            return v
        return 0xFF
    m,st,setci=mk(pf); last=[]
    m.on_movx=lambda a,v,p2: last.append(v)
    run(m,15); pr['on']=True; run(m,hold); pr['on']=False; run(m,30)
    res=[]
    for c in (1,2):
        setci(c); run(m,8); res.append(last[-1]); setci(0); run(m,8)
    if res[0]&0x40: return ((res[1]&0xF)<<4)|(res[0]&0xF)
    return None
if __name__!="__main__": raise SystemExit
tbl={}
for col in range(12):
    for row in range(8):
        v=trial([(col,row)])
        tbl['%d,%d'%(col,row)]=v
json.dump(tbl,open('keymap_plain.json','w'))
for col in range(12):
    print(col,' '.join(('%02X'%tbl['%d,%d'%(col,r)] if tbl['%d,%d'%(col,r)] is not None else '--') for r in range(8)))
