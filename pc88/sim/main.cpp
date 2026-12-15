#include "Vtb.h"
#include "Vtb___024root.h"
#include "Vtb_tb.h"
#include "verilated.h"
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>
#include <map>
#include <set>
#include <deque>
#include <algorithm>
typedef std::vector<unsigned char> Buf;
static Buf load(const char*f){Buf b;FILE*p=fopen(f,"rb");if(!p){perror(f);exit(1);}int c;while((c=fgetc(p))!=EOF)b.push_back(c);fclose(p);return b;}
static Vtb*t; static unsigned long long n=0;
static std::deque<int> ps;
static bool ce;
static void rt(){ // one rclk
  bool s=(n&3)==0; if(s){t->clk21m=1;} if((n&3)==2)t->clk21m=0; t->emuclk=n&1;
  t->rclk=1;t->eval(); ce=t->ce&&true; t->rclk=0;t->eval(); n++; }
static Buf disk[2]; static int st=0,dr=0,wrt=0,cnt=0,tm_=0; static unsigned long lba=0,nrd=0,nwr=0;
static void sys(){ for(int i=0;i<4;i++)rt(); }
static std::map<char,std::pair<int,bool>> K;
static void mk(){const char*l="abcdefghijklmnopqrstuvwxyz0123456789 ,./-;";const unsigned char s[]={0x1c,0x32,0x21,0x23,0x24,0x2b,0x34,0x33,0x43,0x3b,0x42,0x4b,0x3a,0x31,0x44,0x4d,0x15,0x2d,0x1b,0x2c,0x3c,0x2a,0x1d,0x22,0x35,0x1a,0x45,0x16,0x1e,0x26,0x25,0x2e,0x36,0x3d,0x3e,0x46,0x29,0x41,0x49,0x4a,0x4e,0x4c};
 for(int i=0;l[i];i++)K[l[i]]={s[i],false}; K['"']={0x1e,true};K['?']={0x4a,true};K['~']={0x02,false};K['(']={0x3e,true};K[')']={0x46,true};K['+']={0x4c,true};K['=']={0x4e,true};K['|']={0x5a,false};K[':']={0x52,false};K['*']={0x52,true};K['$']={0x25,true};}
int main(int c,char**v){ Verilated::commandArgs(c,v); mk(); t=new Vtb; Buf rom; int frames=60; std::set<int> sh; std::multimap<int,int> ev; const char*o="s"; t->dip=0x00b|0x08; int mode=3, sp=0; bool noboot=false; int sync=-1; bool fifo=false; int gap=4000; int step=8, trace=0,c40=0,l20=0;
 for(int i=1;i<c;i++){std::string a=v[i]; if(a=="--rom")rom=load(v[++i]); else if(a=="--disk")disk[0]=load(v[++i]); else if(a=="--disk1")disk[1]=load(v[++i]); else if(a=="--frames")frames=atoi(v[++i]); else if(a=="--out")o=v[++i]; else if(a=="--mode")mode=3^atoi(v[++i]); else if(a=="--8mhz")sp=1; else if(a=="--fifo")fifo=true; else if(a=="--trace")trace=atoi(v[++i]); else if(a=="--c40")c40=1; else if(a=="--l20")l20=1; else if(a=="--step")step=atoi(v[++i]); else if(a=="--gap")gap=atoi(v[++i]); else if(a=="--noboot")noboot=true; else if(a=="--sync")sync=atoi(v[++i]);
  else if(a=="--shot"){char*p=strtok(v[++i],",");while(p){sh.insert(atoi(p));p=strtok(0,",");}}
  else if(a=="--key"){char*p=v[++i];int f=strtol(p,&p,10);p++;for(;*p;p++,f+=step){auto k=K[*p];if(k.second)ev.insert({f,0x12});ev.insert({f+step/4,k.first});ev.insert({f+step*3/4,0xf000|k.first});if(k.second)ev.insert({f+step-1,0xf012});}} }
 // {clkmode,00,cDisk,c20L,c40C,MTSAVE,cBT,basicmode}
 t->dip=(sp<<9)|(l20<<5)|(c40<<4)|((noboot?1:0)<<6)|(1<<3)|(1<<2)|mode;
 for(int i=0;i<200;i++)sys(); t->plllocked=1; t->rstn=1; t->LOADER_OE=1; for(int i=0;i<20000;i++)sys();
 auto&m=t->tb->mem;
 if(fifo){ // the port's own path: bursts of 512 bytes, one byte every 8 clocks, a pause between them
  t->LOADER_OE=0; t->use_fifo=1; t->download=1; for(int i=0;i<10;i++)sys(); size_t top=0;
  for(size_t i=0;i<rom.size();i++){ t->iodata=rom[i]; t->iowr=1; sys(); t->iowr=0; for(int k=0;k<7;k++)sys(); if(i%512==511)for(int k=0;k<gap;k++)sys(); size_t lag=i-(t->fifo_addr==0x7ffff?0:t->fifo_addr); if(lag>top)top=lag; }
  printf("sent, next address %x, largest lag %zu\n",t->fifo_addr,top); t->download=0; int g=0; while(!t->fifo_loaded&&g++<200000)sys();
  size_t bad=0; for(size_t i=0;i<rom.size();i++)if((m[i]&255)!=rom[i])bad++; printf("loaded %d, bytes wrong in memory %zu\n",t->fifo_loaded,bad); if(!t->fifo_loaded)return 1;
 } else {
  for(size_t i=0;i<rom.size();i++)m[i]=rom[i];
  // only the fonts live outside the SDRAM. The ack is high when idle and low during a write
  for(size_t i=0x18000;i<0x22000;i++){ if(i==0x1c000)i=0x21000; t->LOADER_ADR=i;t->LOADER_WDAT=rom[i];t->LOADER_WR=1; int g=0; while(t->LOADER_ACK&&g++<200)sys(); while(!t->LOADER_ACK&&g++<200)sys(); if(g>=200){printf("loader stuck at %zx\n",i);return 1;} t->LOADER_WR=0; for(int k=0;k<3;k++)sys(); }
  t->LOADER_OE=0; sys(); t->LOADER_DONE=1; }
 printf("rom in, %llu clocks\n",n); fflush(stdout);
 std::vector<unsigned char> fb(800*480*3); int x=0,y=0,fr=0; bool ov=t->vs,od=false; int mount=0; long lit=0;
 while(fr<=frames){ 
  for(int i=0;i<4;i++){ rt(); if(ce){ bool de=t->de; if(de){ if(x<800&&y<480){unsigned char*p=&fb[(y*800+x)*3];p[0]=t->r;p[1]=t->g;p[2]=t->b;} x++; } else { if(od){y++;x=0;} } od=de; } }
  if(t->vs!=ov){ ov=t->vs; if(ov){ if(sh.count(fr)){char f[100];snprintf(f,100,"%s_%04d.ppm",o,fr);FILE*q=fopen(f,"wb");fprintf(q,"P6\n800 480\n255\n");fwrite(fb.data(),1,fb.size(),q);fclose(q);printf("frame %d lines %d rd %lu wr %lu\n",fr,y,nrd,nwr);fflush(stdout);} std::fill(fb.begin(),fb.end(),40); y=0;x=0;fr++; t->fdsync=fr==sync?1:0;
    for(auto r=ev.equal_range(fr);r.first!=r.second;++r.first){int k=r.first->second; if(k>>8)ps.push_back(0xf0); ps.push_back(k&255);} } }
  if(mount==0&&n>2000){ mount=1; if(disk[0].size()){t->imgsize=disk[0].size();t->mounted=1;} } else if(mount==1&&n>4000){t->mounted=0;mount=2;} else if(mount==2&&n>8000){ mount=3; if(disk[1].size()){t->imgsize=disk[1].size();t->mounted=2;} } else if(mount==3&&n>12000){t->mounted=0;mount=4;}
  // keyboard: the answers of the firmware (handle_ps2_kbd_commands), then the keys
  { static bool ors=false; static int kst=0,kw=0; t->kstb=0;
    if(t->krxs!=ors){ ors=t->krxs; int b=t->krx; if(trace){printf("frame %d keyboard command %02x\n",fr,b);fflush(stdout);} ps.push_front(0xfa); if(!kst){ if(b==0xff)ps.insert(ps.begin()+1,0xaa); else if(b==0xf2){ps.insert(ps.begin()+1,{0xab,0x83});} else if(b==0xed)kst=1; } else kst=0; kw=20000; }
    if(kw)kw--; else if(ps.size()&&t->kok){ t->kbyte=ps.front(); t->kstb=1; ps.pop_front(); kw=20000; } }
  if(trace){ static std::map<int,long> h; static int of=0; static bool om=false; if(t->m1&&!om)h[t->pc]++; om=t->m1; if(fr!=of){ of=fr; if(fr%trace==0){ std::vector<std::pair<long,int>> q; for(auto&e:h)q.push_back({e.second,e.first}); std::sort(q.rbegin(),q.rend()); printf("frame %d, dsp %02x, %zu addresses:",fr,t->dsp,h.size()); for(size_t i=0;i<q.size()&&i<10;i++)printf(" %04x*%ld",q[i].second,q[i].first); printf("\n"); fflush(stdout); h.clear(); } } }
  // block device
  if(st==0){int r=(t->srd|t->swr)&3; if(r){dr=-1; wrt=(t->swr&3)!=0; dr=(r&1)?0:1; lba=t->lba; st=1;tm_=4000;cnt=0;}}
  else if(st==1){if(--tm_==0){t->sack=3;t->baddr=0;tm_=20;st=2;(wrt?nwr:nrd)++;}}
  else if(st==2){t->bwr=0; if(--tm_==3&&cnt<512){size_t q=lba*512+cnt; if(wrt){if(q<disk[dr].size())disk[dr][q]=t->bdin;} else {t->bdout=q<disk[dr].size()?disk[dr][q]:0;t->bwr=1;}} else if(tm_==0){ if(++cnt>512){t->sack=0;st=3;tm_=50;} else {if(cnt<512)t->baddr=cnt;tm_=8;} } }
  else if(--tm_==0)st=0;
 }
 if(sync>=0){FILE*q=fopen("disk0_out.d88","wb");fwrite(disk[0].data(),1,disk[0].size(),q);fclose(q);}
 if(trace){ for(int pl=0;pl<4;pl++)for(int a=0xf300;a<0xf300+120*8;a+=120){ printf("%04x ",a); for(int i=0;i<120;i++){int b=(m[0x140000+((a+i)&0x3fff)*2+(pl>>1)]>>((pl&1)*8))&255; if(i<80)putchar(b>=32&&b<127?b:'.'); else printf(i%2?"%02x":" %02x",b);} printf("\n"); } }
 printf("done rd %lu wr %lu\n",nrd,nwr); return 0; }
