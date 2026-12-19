// Build streaming pages from the exact CPU foundation triangle order.
#include <cstdio>
#include <cmath>
#include <cstdint>
#include <algorithm>
#include <array>
#include <vector>
#include <cstdlib>
#include <stdexcept>
#include <memory>
#include <string>
#include <cstring>
#include <chrono>
#include <numeric>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <iomanip>
using namespace std;
using U=uint32_t; using B=uint8_t; using Q=uint64_t;
struct Vec{
 float x,y,z;
 Vec operator+(Vec b)const{return {x+b.x,y+b.y,z+b.z};}
 Vec operator-(Vec b)const{return {x-b.x,y-b.y,z-b.z};}
 Vec operator*(float k)const{return {x*k,y*k,z*k};}
 float sq()const{return x*x+y*y+z*z;}
 Vec unit()const{return *this*(1.f/sqrtf(max(1.e-15f,sq())));}
};
struct Surface34 {vector<Vec> p,n; vector<U> mineral,chart,horizon,settle,paint,idx;};
#include "subdivide.h"
static_assert(sizeof(Vec)==12 && sizeof(U)==4);
using Mesh=Surface34;
namespace fs=std::filesystem;
using Clock=chrono::steady_clock;
double ms(Clock::time_point t){return chrono::duration<double,milli>(Clock::now()-t).count();}
static void check(bool ok,const char* why){if(!ok)throw runtime_error(why);}
struct Read{
 ifstream s;
 Read(fs::path path,const char* tag):s(path,ios::binary){
  char b[4];s.read(b,4);check(s.good()&&!memcmp(b,tag,4),"bad file signature");
 }
 U u(){U v;s.read((char*)&v,4);check(bool(s),"early eof");return v;}
 template<class T>void get(vector<T>& v,U n){v.resize(n);s.read((char*)v.data(),sizeof(T)*n);check(bool(s),"short array");}
 void end(){check(s.peek()==EOF,"trailing data");}
};
template<class T>void put(ofstream& s,const T& v){s.write((const char*)&v,sizeof(v));}
template<class T>void putv(ofstream& s,const vector<T>& v){s.write((const char*)v.data(),sizeof(T)*v.size());}

#include "page35.h"
using namespace VGeo35;
struct Lane{Q key;U i,j;};
struct Sample{Q code; Vec p; Record r;};
Q spread(U x){
 Q a=x&0x1fffff;
 a=(a|(a<<32))&0x1f00000000ffffULL;
 a=(a|(a<<16))&0x1f0000ff0000ffULL;
 a=(a|(a<<8))&0x100f00f00f00f00fULL;
 a=(a|(a<<4))&0x10c30c30c30c30c3ULL;
 return (a|(a<<2))&0x1249249249249249ULL;
}
Q morton(Vec p){
 auto coord=[](float v){return spread(U(1048576+int(floor(v*250.f))));};
 return coord(p.x)|(coord(p.y)<<1)|(coord(p.z)<<2);
}
// The same sparse RG8 atlas as bank_conditions(wp) in strata.gdshader.
// Only the third split level reads this field. There is no page- or
// view-dependent seed, and no change to the two signed foundation passes.
struct Bank43 {
 struct Header43{Vec origin;float pitch;U dx,dy,dz,ax,ay,az,brick;} h;
 struct Page43{B x,y,z,active;};
 struct Pair43{B r,g;};
 struct Wet{float wash,shelter;};
 vector<Page43> pages;
 vector<Pair43> values;
 explicit Bank43(const fs::path& folder){
  Read src(folder/"bedding.bin","BW41");
  static_assert(sizeof(Header43)==44 && sizeof(Page43)==4 && sizeof(Pair43)==2);
  src.s.read((char*)&h,sizeof(h));
  check(src.s.good() && h.brick==8 && h.pitch==.09375f &&
        h.dx && h.dy && h.dz && max({h.dx,h.dy,h.dz})<1024 &&
        h.ax && h.ay && h.az && max({h.ax,h.ay,h.az})<1024 &&
        !(h.ax%9 || h.ay%9 || h.az%9),"invalid BW41 volume");
  src.get(pages,h.dx*h.dy*h.dz);src.get(values,h.ax*h.ay*h.az);src.end();
  for(auto p:pages) if(p.active)
   check(p.active==255 && p.x<h.ax/9 && p.y<h.ay/9 && p.z<h.az/9,"invalid BW41 page");
 }
 Wet sample(Vec pos)const{
  Vec q=(pos-h.origin)*(1.f/h.pitch);
  auto cell=[](float x){return int(floorf(x*.125f));};
  int i=cell(q.x),j=cell(q.y),k=cell(q.z);
  if(U(i)>=h.dx||U(j)>=h.dy||U(k)>=h.dz)return {.40f,.275f};
  Page43 p=pages[(k*h.dy+j)*h.dx+i];
  if(!p.active)return {.40f,.275f};
  float x=q.x-8*i,y=q.y-8*j,z=q.z-8*k;
  U stride=h.ax*h.ay;
  U a=(9*p.z+U(z))*stride+(9*p.y+U(y))*h.ax+9*p.x+U(x);
  x-=U(x);y-=U(y);z-=U(z);
  auto line=[&](U b){
   Pair43 lo=values[b],hi=values[b+1];
   return Wet{lo.r+x*(hi.r-lo.r),lo.g+x*(hi.g-lo.g)};
  };
  auto layer=[&](U b){
   Wet lo=line(b),hi=line(b+h.ax);
   return Wet{lo.wash+y*(hi.wash-lo.wash),lo.shelter+y*(hi.shelter-lo.shelter)};
  };
  Wet lo=layer(a),hi=layer(a+stride);
  return {(lo.wash+z*(hi.wash-lo.wash))*(1.f/255.f),
          (lo.shelter+z*(hi.shelter-lo.shelter))*(1.f/255.f)};
 }
};
// Reuse the curved joint traces of Spar::jointHeight35. Only a narrow
// undercut is added here. Its fine residual vanishes on a linear ramp.
inline float furrow43(Vec p){
 using namespace Spar;
 float x=.8f*p.x+.6f*p.z,y=.18f*p.x+.9539392f*p.y-.24f*p.z,z=-.572364f*p.x+.30f*p.y+.763151f*p.z;
 float a=joint35(13.2f*x,24.1f*y,16.3f*z);
 float b=joint35(29.6f*z-7.8f*y,36.1f*x+3.2f*z,41.5f*y+6.2f*x);
 return 1.f-band(.009f,.179f,fabsf(.81f*a+.19f*b-.103f));
}
// All eight possible incidence masks are tested, including the one-edge
// cases created when a neighbouring page is evicted. Drop unsafe proposals.
vector<Sample> bake(Mesh& m,Q& masks,Q& rejected,const Bank43& field){
 using namespace Spar;
 U ni=U(m.idx.size()),nv=U(m.p.size());
 vector<Lane> edges;edges.reserve(ni/2+32);
 U sz=1;while(sz<ni)sz*=2;
 vector<U> table(sz,~0u);
 vector<B> lock(nv);
 auto& t=m.idx;
 for(U i=0;i<ni;i++){
  U a=t[i],b=t[Spar::next(i)];
  if((m.mineral[a]>>24)<240)lock[a]=1;
  Q id=(Q(min(a,b))<<32)|max(a,b);
  U k=U((id^(id>>27))*0x9e3779b97f4a7c15ull>>32)&(sz-1);
  while(table[k]!=~0u&&edges[table[k]].key!=id)k=(k+1)&(sz-1);
  if(table[k]==~0u){
   table[k]=U(edges.size());edges.push_back({id,i,~0u});
  }else{
   auto& e=edges[table[k]];
   if(e.j!=~0u||a==t[e.i]){e.j=~1u;lock[a]=lock[b]=1;}
   else e.j=i;
  }
 }
 for(auto& e:edges)if(e.j>=ni)lock[t[e.i]]=lock[t[Spar::next(e.i)]]=1;
 vector<U> cut(ni,~0u);
 vector<Sample> choices;
 for(auto& e:edges){
  U i=e.i,j=e.j;
  if(j>=ni)continue;
  U a=t[i],b=t[j],c=t[third(i)],d=t[third(j)];
  if(lock[a]||lock[b])continue;
  Vec u=m.p[a],v=m.p[b],mid=(u+v)*.5f,n=(m.n[a]+m.n[b]).unit();
  float len=sqrtf((v-u).sq()),flank=1.f-band(.28f,.87f,n.y);
  if(len<.0063f||flank<.1f||n.sq()<.93f)continue;
  Vec l=fn(m.p,a,b,c),r=fn(m.p,b,a,d);
  float thin=sqrtf(min(l.sq(),r.sq()))/len;
  if(thin<.0039f||dot(l.unit(),r.unit())<.25f)continue;
  float bend=sqrtf((l.unit()-r.unit()).sq());
  float span=.0158f-.0082f*band(.045f,.41f,bend)+.014f*(1-flank);
  constexpr float extra=.00102f;
  if(len<span-extra)continue;
  auto wet=field.sample(mid);
  float polish=band(.32f,.71f,wet.wash-.32f*wet.shelter);
  float lee=band(.41f,.89f,wet.shelter)*(1.f-polish);
  // Give shorter chords to steep, pitted joints, not to every dark face.
  float incision=0.f;
  if(lee>0.f){
   float pit=furrow43(mid);
   float rims=.5f*(furrow43(u)+furrow43(v));
   float demand=lee*(.24f*band(.07f,.32f,bend)+.76f*max(pit,rims));
   if(len<span-extra*demand)continue;
   incision=lee*(pit-rims);
  }else if(len<span)continue;
  auto stone=[](Vec p){return joint35(68.f*p.x-26.f*p.z,88.f*p.y+20.f*p.x,57.f*p.z+25.f*p.y);};
  float ripple=stone(mid)-.5f*(stone(u)+stone(v));
  // The Hermite curvature term is left alone even on washed ridges.
  // Incision is negative going into a joint, positive at its shoulders.
  float offset=flank*(.00164f*(1.f-.89f*polish)*ripple-.00114f*incision
                     +.108f*dot(v-u,m.n[b]-m.n[a]));
  float limit=min({.00236f,.105f*len,.164f*thin});
  int dz=int(roundf(clamp(offset,-limit,limit)*500000.f));
  if(abs(dz)<72)continue;
  Record rec{i|(U(dz)<<24),j|((U(dz)<<16)&0xff000000u)};
  cut[i]=cut[j]=U(m.p.size());
  auto p=midpoint(m,a,b,height(rec));m.p.push_back(p);
  choices.push_back({morton(p),p,rec});
 }
 vector<B> ok(choices.size(),1);
 for(U i=0;i<ni;i+=3){
  U mask=0;for(U a=0;a<3;a++)if(cut[i+a]!=~0u)mask|=1<<a;
  if(!mask)continue;
  auto parent=fn(m.p,t[i],t[i+1],t[i+2]);
  for(U j=mask;j;j=(j-1)&mask){
   U marks[3];for(U a=0;a<3;a++)marks[a]=(j&(1u<<a))?cut[i+a]:~0u;
   masks++;
   bool safe=children(m.p,&t[i],marks,[&](U a,U b,U c){
    Vec f=fn(m.p,a,b,c);float proj=dot(parent,f);
    float weight=((a<nv)+(b<nv)+(c<nv)==2)?.5f:.25f;
    return proj>.61f*weight*parent.sq()&&proj*proj>.792f*parent.sq()*f.sq();
   });
   if(!safe){
    for(U a:marks)if(a!=~0u)ok[a-nv]=0;
   }
  }
 }
 m.p.resize(nv);
 size_t n=0;
 for(size_t i=0;i<choices.size();i++)if(ok[i])choices[n++]=choices[i];
 rejected+=choices.size()-n;choices.resize(n);
 sort(choices.begin(),choices.end(),[](const Sample& a,const Sample& b){
  return a.code!=b.code?a.code<b.code:a.r.i<b.r.i;
 });
 return choices;
}

int main(int argc,char** argv){
 try{
  check(argc==3,"generate.exe game-or-scan target.vgp");
  fs::path base=argv[1],target=argv[2];
  Read geo(base/"cells.bin","VO7C");
  const Bank43 field(base);
  Header header{MAGIC,1};
  vector<Entry> entries;vector<Cluster> groups;
  vector<Record> bank;
  Q tris=0,masks=0,rejected=0;
  cout<<"cell,l2_triangles,clusters,records,total_masks_checked,rejected"<<endl;
  for(U slab=0;slab<22;slab++){
   U count=geo.u();
   for(U k=0;k<count;k++){
    Mesh m;U n=geo.u(),ni=geo.u();
    geo.get(m.p,n);geo.get(m.n,n);geo.get(m.mineral,n);geo.get(m.chart,n);geo.get(m.idx,ni);
    m.paint.resize(n);m.horizon.resize(n);m.settle.resize(n);
    refine34(m,2);
    Entry e{U(m.p.size()),U(m.idx.size()),U(groups.size()),0,signature(m)};
    tris+=e.ni/3;
    Q old=masks,drop=rejected;
    auto choices=bake(m,masks,rejected,field);
    for(size_t a=0;a<choices.size();){
     size_t b=a+1;
     while(b<choices.size()&&b-a<192&&(choices[b].code>>18)==(choices[a].code>>18))b++;
     Vec p={};float err=0,rad=0;
     U start=U(bank.size());
     for(size_t i=a;i<b;i++){
      const auto& c=choices[i];
      p=p+c.p;
      err=max(err,abs(height(c.r)));
      bank.push_back(c.r);
     }
     p=p*(1.f/float(b-a));
     for(size_t i=a;i<b;i++)rad=max(rad,sqrtf((choices[i].p-p).sq()));
     groups.push_back({p.x,p.y,p.z,rad+.00001f,err,start,U(b-a)});
     a=b;
    }
    check(choices.size()+e.nv<=2000000 && choices.size()*6+e.ni<=12000000,"decoder capacity");
    e.groups=U(groups.size())-e.first;
    cout<<entries.size()<<","<<e.ni/3<<","<<e.groups<<","<<choices.size()<<","<<masks-old<<","<<rejected-drop<<endl;
    entries.push_back(e);
   }
   U nv=geo.u(),ni=geo.u();geo.s.seekg(12ull*nv+4ull*ni,ios::cur);
  }
  geo.end();
  header.cells=U(entries.size());header.clusters=U(groups.size());header.records=bank.size();
  ofstream out(target,ios::binary);put(out,header);putv(out,entries);putv(out,groups);putv(out,bank);
  out.close();check(out.good(),"disk");
  cerr<<"VGP "<<entries.size()<<" cells / "<<tris<<" L2 / "<<groups.size()<<" groups / "<<bank.size()<<" splits / "<<masks<<" cases / "<<rejected<<" rejected"<<endl;
  return 0;
 }catch(const exception& e){cerr<<e.what()<<endl;return 1;}
}
