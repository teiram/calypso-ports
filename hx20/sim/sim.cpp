// sim rom ram|- tape|- seconds prefix t1,t2.. [time:key ...]
// A key is a PS/2 code in hex (15a: with E0), "s" before it adds Shift and "c" Ctrl, or =text to type it.
// The pictures are prefixN.ppm. env MICRO=1: microcassette, A=image B=image: disks of the TF-20, OPT=file: option ROM, EXT=32|80: external display, SAVE=prefix: writes the images at the end, COUNTRY=n, NOEXP=1
#include "Vtb.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>
#include <deque>
#include <string>
typedef std::vector<unsigned char> V;
static V rd(const char *n){V d;if(!strcmp(n,"-"))return d;FILE *f=fopen(n,"rb");if(!f){perror(n);exit(1);}fseek(f,0,SEEK_END);d.resize(ftell(f));rewind(f);if(fread(d.data(),1,d.size(),f)!=d.size())exit(1);fclose(f);return d;}
static void wr(std::string n,V&d){FILE*f=fopen(n.c_str(),"wb");fwrite(d.data(),1,d.size(),f);fclose(f);}
// US keyboard
static int ascii(char c){static const char *k="0\x45""1\x16""2\x1e""3\x26""4\x25""5\x2e""6\x36""7\x3d""8\x3e""9\x46""a\x1c""b\x32""c\x21""d\x23""e\x24""f\x2b""g\x34""h\x33""i\x43""j\x3b""k\x42""l\x4b""m\x3a""n\x31""o\x44""p\x4d""q\x15""r\x2d""s\x1b""t\x2c""u\x3c""v\x2a""w\x1d""x\x22""y\x35""z\x1a"" \x29""~\x5a"";\x4c"",\x41""-\x4e"".\x49""/\x4a""'\x52""=\x55""[\x54""]\x5b""\\\x5d""`\x0e";
 static const char *s=")0!1@2#3$4%5^6&7*8(9:;<,_->.?/\"'+={[}]|\\"; int sh=0; if(c>='A'&&c<='Z'){sh=0x1000;c+=32;} for(const char*p=s;*p;p+=2)if(*p==c){c=p[1];sh=0x1000;break;} for(const char*p=k;*p;p+=2)if(*p==c)return sh|(unsigned char)p[1]; fprintf(stderr,"no key for %c\n",c);exit(1);}
int main(int c,char **v){
 static Vtb t; V rom=rd(v[1]), opt=rd(getenv("OPT")?getenv("OPT"):"-"); size_t op=0; V img[4]={rd(v[2]),rd(v[3]),rd(getenv("A")?getenv("A"):"-"),rd(getenv("B")?getenv("B"):"-")}; double S=atof(v[4]); std::vector<double> ts; for(char*p=strtok(strdup(v[6]),",");p;p=strtok(0,","))ts.push_back(atof(p)); size_t ti=0;
 struct K{double t;int code;bool down;}; std::deque<K> ks; auto press=[&](double T,int k){ if(k&0x1000)ks.push_back({T,0x12,true}); if(k&0x2000)ks.push_back({T,0x14,true}); ks.push_back({T+.01,k&0x1ff,true}); ks.push_back({T+.06,k&0x1ff,false}); if(k&0x1000)ks.push_back({T+.07,0x12,false}); if(k&0x2000)ks.push_back({T+.07,0x14,false}); };
 for(int i=7;i<c;i++){char*q=strchr(v[i],':')+1; double T=atof(v[i]); if(*q=='='){for(q++;*q;q++,T+=.1)press(T,ascii(*q));} else {int m=0;for(;*q=='s'||*q=='C';q++)m|=*q=='s'?0x1000:0x2000; press(T,m|(int)strtol(q,0,16));}}
 t.tf20_on=getenv("A")!=0; t.ext_on=getenv("EXT")!=0; t.ext_wide=getenv("EXT")&&atoi(getenv("EXT"))==80; t.expansion_ram=!getenv("NOEXP"); t.country=getenv("COUNTRY")?atoi(getenv("COUNTRY")):0; t.tape_micro=getenv("MICRO")!=0; t.rtc=getenv("RTC")?strtoull(getenv("RTC"),0,16):0x40'05'26'12'27'18'30'45ull;
 t.init=1; long n=0,e=0; size_t rp=0; int phase=0; long mark=0; int sdst=0,sdcnt=0,unit=0; bool sw=false; unsigned lba=0; long blocks[4][2]={};
 std::vector<unsigned char> fb(640*480*3); int px=0,py=0; bool ph=true,want=false,cap=false,pv=false; int shots=0,half=0,lines=0,clocks=0; long pz=0; bool opz=false;
 while(true){
  t.clk=0; t.eval(); t.ioctl_wr=0; t.sd_buff_wr=0; if(n==20)t.init=0;
  if(n==20000)t.rom_download=1;
  if(n>20100&&rp<rom.size()&&n%17==0){t.ioctl_wr=1;t.ioctl_addr=rp;t.ioctl_dout=rom[rp++];}
  if(phase==0&&rp==rom.size()&&n%17==16){phase=1;mark=n;t.rom_download=0;}
  // the option ROM arrives while the RAM is still clearing (OPTT: at that second)
  { static double ot=getenv("OPTT")?atof(getenv("OPTT")):0; if(phase==1&&!opt.empty()&&op<=opt.size()&&n>mark+3000&&e/614400.0>=ot){ t.option_download=1; if(n%31==0){ if(op<opt.size()){t.ioctl_wr=1;t.ioctl_addr=op;t.ioctl_dout=opt[op];} else t.option_download=0; op++; } } }
  // the images arrive soon after the ROM
  if(phase==1){ long d=n-mark; for(int i=0;i<4;i++){if(d==1000+100*i){t.img_size=img[i].size();t.img_mounted=img[i].size()?1<<i:0;} if(d==1010+100*i)t.img_mounted=0;} }
  double tm=e/614400.0;
  // SD card: 0.2 ms for each block, 20 clocks per byte, the address moves after the strobe
  if(sdst==0){ if(t.sd_rd||t.sd_wr){sw=t.sd_wr;unit=__builtin_ctz(t.sd_rd|t.sd_wr);if(__builtin_popcount(t.sd_rd|t.sd_wr)!=1)puts("two requests");lba=t.sd_lba;sdst=1;sdcnt=10000;blocks[unit][sw]++;} }
  else if(sdst==1){ if(!--sdcnt){t.sd_ack=1;sdst=2;t.sd_buff_addr=0;} }
  else { int b=sdcnt/20,p=sdcnt%20; size_t o=(size_t)lba*512+b; if(b<512){ if(p==2)t.sd_buff_addr=b; if(!sw&&p==4)t.sd_buff_dout=o<img[unit].size()?img[unit][o]:0; if(!sw&&p==6)t.sd_buff_wr=1; if(sw&&p==16&&o<img[unit].size())img[unit][o]=t.sd_buff_din; sdcnt++; } else {t.sd_ack=0;sdst=0;sdcnt=0;} }
  if(!ks.empty()&&tm>=ks[0].t){t.ps2_key=((t.ps2_key^0x400)&0x400)|(ks[0].down?0x200:0)|ks[0].code;ks.pop_front();}
  t.clk=1; t.eval(); n++; e+=t.e_ce;
  if(t.piezo&&!opz)pz++; opz=t.piezo;
  // picture: one of each two clocks
  half^=1; clocks++; if(!t.hs&&ph)lines++; if(!t.vs&&pv){ static bool once=false; if(!once&&n>2000000){once=true;printf("frame: %d clocks, %d lines\n",clocks,lines);} clocks=lines=0; if(cap){char nm[300];snprintf(nm,300,"%s%d.ppm",v[5],++shots);FILE*f=fopen(nm,"wb");fprintf(f,"P6 640 480 255\n");fwrite(fb.data(),1,fb.size(),f);fclose(f);cap=false;} if(want){want=false;cap=true;} py=-1; }
  ph=t.hs; pv=t.vs; static bool ohb=true; if(cap){ if(!t.hb&&!t.vb){ if(ohb){py++;px=0;} int i=(py*640+px/2)*3; if(px<1280&&py>=0&&py<480&&!(px&1)){fb[i]=t.r;fb[i+1]=t.g;fb[i+2]=t.b;} px++; } } ohb=t.hb||t.vb;
  if(ti<ts.size()&&tm>=ts[ti]){ti++;want=true;}
  if(tm>=S&&!want&&!cap)break; if(n>20000000000L)break;
 }
 printf("PC %04X %04X, blocks: RAM %ld read %ld written, tape %ld read %ld written, A %ld read %ld written, B %ld read %ld written, %ld clocks, piezo %ld\n",t.pc0,t.pc1,blocks[0][0],blocks[0][1],blocks[1][0],blocks[1][1],blocks[2][0],blocks[2][1],blocks[3][0],blocks[3][1],n,pz);
 if(getenv("SAVE")){wr(std::string(getenv("SAVE"))+".ram",img[0]);wr(std::string(getenv("SAVE"))+".wav",img[1]);wr(std::string(getenv("SAVE"))+".a",img[2]);wr(std::string(getenv("SAVE"))+".b",img[3]);} }
