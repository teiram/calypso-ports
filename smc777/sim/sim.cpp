// sim boot.rom a.d88 b.d88|- seconds prefix t1,t2.. [time:ps2code(hex) ...]     env FAST=1, IO=1
#include "Vtb.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>
#include <string>
typedef std::vector<unsigned char> V; static V rd(const char*n){V d;if(!strcmp(n,"-"))return d;FILE*f=fopen(n,"rb");if(!f){perror(n);exit(1);}d.resize(8<<20);d.resize(fread(d.data(),1,d.size(),f));fclose(f);return d;}
int main(int c,char**v){ Vtb t; V rom=rd(v[1]),img[2]={rd(v[2]),rd(v[3])}; double S=atof(v[4]); std::vector<double> ts; for(char*p=strtok(strdup(v[6]),",");p;p=strtok(0,","))ts.push_back(atof(p)); size_t ti=0;
 struct K{double t;int c,m;}; std::vector<K> ks; for(int i=7;i<c;i++){char*q=strchr(v[i],':')+1; int m=*q=='+'?1:*q=='-'?2:0; ks.push_back({atof(v[i]),(int)strtol(q+(m!=0),0,16),m});} size_t ki=0; int key=0; double up=0;
 bool io=getenv("IO"); t.fast=getenv("FAST")!=0; t.reset=1;t.init=1; const double HZ=32160000; long n=0; long start=0; size_t rp=0; int sdst=0,sdcnt=0,unit=0; bool sw=false; unsigned lba=0; int mount=0;
 std::vector<unsigned char> fb(800*600*3); int px=0,py=0; bool phs=true,pvs=true; int shots=0; bool want=false,cap=false; long pn=0; int w=0; long blocks=0; int rowhas=0;
 auto pix=[&]{ if(!t.hs&&phs){px=0; if(rowhas)py++; rowhas=0;} if(!t.vs&&pvs){ if(cap){char nm[300];snprintf(nm,300,"%s%d.ppm",v[5],++shots);FILE*f=fopen(nm,"wb");fprintf(f,"P6 640 %d 255\n",py);fwrite(fb.data(),1,640*py*3,f);fclose(f);cap=false;} py=0; if(want){want=false;cap=true;} } phs=t.hs;pvs=t.vs; if(!t.hb&&!t.vb){rowhas=1; if(px<640&&py<600){int i=(py*640+px)*3;fb[i]=t.r*17;fb[i+1]=t.g*17;fb[i+2]=t.b*17;}px++;} };
 double T0=0; int acc=0;
 while(true){ // 25 pixels for each 32 clocks
  t.clk=0;t.cpu_clk=0;t.clk_pixel=0;t.eval();
  t.load_wr=0; t.sd_buff_wr=0;
  if(n==5)t.init=0;
  if(n>9000&&rp<rom.size()&&n%11==0){t.load_wr=1;t.load_addr=rp;t.load_din=rom[rp++];}
  if(rp==rom.size()&&!start&&mount==0){mount=1;start=n;}
  if(start&&n==start+10&&img[0].size()){t.img_mounted=1;t.img_size=img[0].size();} if(start&&n==start+20)t.img_mounted=0;
  if(start&&n==start+30&&img[1].size()){t.img_mounted=2;t.img_size=img[1].size();} if(start&&n==start+40)t.img_mounted=0;
  if(start&&n==start+40000){t.reset=0;T0=n/HZ;}
  double tm=n/HZ-T0;
  // SD card: 1 ms for each block, 16 clocks per byte
  if(sdst==0){ if(t.sd_rd||t.sd_wr){sw=t.sd_wr;unit=((t.sd_rd|t.sd_wr)&1)?0:1;lba=t.sd_lba;sdst=1;sdcnt=32000;blocks++;} }
  else if(sdst==1){ if(!--sdcnt){t.sd_ack=1;sdst=2;sdcnt=0;t.sd_buff_addr=0;} }
  else if(sdst==2){ int b=sdcnt>>4,p=sdcnt&15; if(b<512){ if(p==0)t.sd_buff_addr=b; size_t o=(size_t)lba*512+b; if(!sw&&p==4){t.sd_buff_dout=o<img[unit].size()?img[unit][o]:0;} if(!sw&&p==6)t.sd_buff_wr=1; if(sw&&p==8&&o<img[unit].size())img[unit][o]=t.sd_buff_din; sdcnt++; } else {t.sd_ack=0;sdst=0;} }
  if(ki<ks.size()&&tm>=ks[ki].t&&!key&&ks[ki].m){t.ps2_key=((t.ps2_key^0x400)&0x400)|(ks[ki].m==1?0x200:0)|ks[ki].c;ki++;}
  else if(ki<ks.size()&&tm>=ks[ki].t&&!key){key=ks[ki++].c;t.ps2_key=(t.ps2_key^0x400)&0x400|0x200|key;up=tm+0.08;} if(key&&tm>=up){t.ps2_key=(t.ps2_key^0x400)&0x400|key;key=0;}
  bool pp=false; acc+=25; if(acc>=32){acc-=32;pp=true;t.clk_pixel=1;}
  t.cpu_clk=t.cpu_ce; t.clk=1;t.eval(); n++; if(pp){pix();}
  if(io&&!t.reset&&(t.io_port&0xf8)==0x30&&(t.io_wr||(t.io_rd&&(t.io_port&7)!=3&&(t.io_port&7)!=4)))printf("%.4f %s %02X %02X\n",tm,t.io_wr?"W":"R",t.io_port&255,t.io_data);
  if(!t.reset&&ti<ts.size()&&tm>=ts[ti]){ti++;want=true;}
  if(!t.reset&&tm>=S)break; }
 printf("PC %04X blocks %ld\n",t.pc,blocks); if(getenv("SAVE")){FILE*f=fopen(getenv("SAVE"),"wb");fwrite(img[0].data(),1,img[0].size(),f);fclose(f);} }
