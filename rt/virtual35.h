#pragma once
#include "page35.h"
#include "view35.h"
#include "keep10.h"
#include "karst103.h"
#include <string>
// Only the compact cell and cluster directories are resident at open.
// The transfer queue has one outstanding job. Its owner alone uses this
// cache between begin and commit, for both blocking and asynchronous paths.
namespace VGeo35 {
struct Library {
 struct Slot{
  Entry e{};
  vector<Cluster> groups;
  vector<U> resident;
  unique_ptr<Surface34> base;
  U stamp=0;
  View sampled{};
 };
 struct Page{
  U key=~0u;
  vector<Record> data;
 };
 static constexpr U PAGE=8192;
 vector<Slot> slots;
 array<Page,512> cache;
 FILE* file=nullptr;
 Q origin=0,records=0;
 View view{};
 U fail=0,hits=0,misses=0,rebuilt=0,prepared=0,serial=0,bad=0;
 Q bytes=0;
 bool tried=false;
 ~Library(){if(file)fclose(file);}
 bool open(bool scan){
  if(tried)return !slots.empty();
  tried=true;
  wchar_t module[4096];
  DWORD n=GetModuleFileNameW(nullptr,module,4096);
  if(!n||n>=4096)return false;
  wstring path(module,n);
  path.resize(path.find_last_of(L"\\/")+1);
  path+=scan?L"Sump9.vgp":L"Veliko.vgp";
  if(_wfopen_s(&file,path.c_str(),L"rb")||!file)return false;
  Header h;
  if(fread(&h,sizeof(h),1,file)!=1||h.magic!=MAGIC||h.version!=1||!h.cells||
    h.cells>scene.size()||h.cells>22000||h.clusters>4000000||h.records>400000000)return false;
  origin=sizeof(Header)+sizeof(Entry)*Q(h.cells)+sizeof(Cluster)*Q(h.clusters);
  if(_fseeki64(file,0,SEEK_END)||Q(_ftelli64(file))!=origin+h.records*sizeof(Record)||
     _fseeki64(file,sizeof(Header),SEEK_SET))return false;
  records=h.records;
  vector<Entry> dir(h.cells);
  if(fread(dir.data(),sizeof(Entry),h.cells,file)!=h.cells)return false;
  vector<Slot> tmp(h.cells);
  U first=0,offset=0;
  for(U i=0;i<h.cells;i++){
   auto& item=tmp[i];item.e=dir[i];
   const auto& e=item.e;
   if(e.first!=first||Q(first)+e.groups>h.clusters||!e.nv||e.nv>2000000||
      !e.ni||e.ni>12000000||e.ni%3||e.ni<scene[i].nt*3)return false;
   item.groups.resize(e.groups);
   if(e.groups&&fread(item.groups.data(),sizeof(Cluster),e.groups,file)!=e.groups)return false;
   for(auto& g:item.groups){
    if(g.offset!=offset||!g.count||g.count>192||Q(offset)+g.count>records||
       !(g.radius>0&&g.radius<.5f&&g.error>0&&g.error<.003f))return false;
    offset+=g.count;
   }
   first+=e.groups;
  }
  if(first!=h.clusters||offset!=records)return false;
  slots.swap(tmp);return true;
 }
 bool append(const Cluster& g,vector<Record>& cuts){
  U i=g.offset,end=i+g.count;
  while(i<end){
   U k=i/PAGE,lo=k*PAGE;
   auto& p=cache[k%cache.size()];
   if(p.key!=k){
    p.key=~0u;p.data.resize(min(PAGE,U(records)-lo));
    if(_fseeki64(file,origin+Q(lo)*8,SEEK_SET)||
       fread(p.data.data(),8,p.data.size(),file)!=p.data.size())return false;
    p.key=k;misses++;
   }else hits++;
   U hi=min(end,lo+PAGE);
   cuts.insert(cuts.end(),p.data.begin()+(i-lo),p.data.begin()+(hi-lo));i=hi;
  }
  return true;
 }
 static Q cost(const Surface34& m){return Q(m.p.size())*44+m.idx.size()*4;}
 void evict(U keep){
  while(bytes>256ull*1024*1024){
   Slot* old=nullptr;
   for(auto& s:slots)if(s.base && &s!=&slots[keep]&&(!old||s.stamp<old->stamp))old=&s;
   if(!old)break;
   bytes-=cost(*old->base);old->base.reset();
  }
 }
 U edge_limit(const Slot& s)const{
  return min({2000000u-s.e.nv,(12000000u-s.e.ni)/6,
     ultra103||view.height>=1200?240000u:(view.height>=800?163840u:92000u)});
 }
 vector<U> choose(const Slot& s){
  return select35(s.groups,view,s.resident,edge_limit(s));
 }
 bool update(U id,Surface34& m){
  Slot& s=slots[id];s.stamp=++serial;
  if(!s.base){
   refine34(m,2);
   if(s.e.nv!=m.p.size()||s.e.ni!=m.idx.size()||s.e.signature!=signature(m)){bad++;return false;}
   bytes+=cost(m);s.base=make_unique<Surface34>(m);evict(id);rebuilt++;
  }else m=*s.base;
  auto wanted=choose(s);
  // Refine inside this cell's ordered page set. Only the original
  // selection drives hysteresis, the dirty list and rebuild cadence.
  static_assert(PAGE==8192);
  const auto actual=keep10(s.groups,view,wanted,edge_limit(s));
  vector<Record> cuts;
  for(U p:actual)if(!append(s.groups[p],cuts)){fail++;return false;}
  if(!decode(m,cuts)){fail++;return false;}
  // Keep the on-disk signature and original page hierarchy intact.
  // Append subpixel curved edges to decoded, near-visible clusters.
  if(ultra103 && !cuts.empty()){
   const U first=arcs103(m,view,288000u,0);
   if(first)m.arcs=first+arcs103(m,view,min(192000u,475000u-first),1);
   if(first&&m.arcs<475000u)m.arcs+=arcs103(m,view,min(55000u,475000u-m.arcs),2);
   relief103(m);
  }
  m.clusterCount=U(actual.size());m.edgeCount=U(cuts.size());
  s.sampled=view;
  s.resident=move(wanted);prepared++;
  return true;
 }
 void update_view(){
  U scan=readWord();stream(&view,sizeof(view));
  if(scan>1||!view.width||view.width>16384||!view.height||view.height>16384||
    !(view.focus>0&&view.focus<50000))throw runtime_error("invalid VGP view");
  bool active=open(scan!=0);
  vector<U> dirty;
  if(active){
   for(U i=0;i<slots.size();i++){
    auto& s=slots[i];
    if(!scene[i].detail||scene[i].detail->level!=2){s.resident.clear();continue;}
    auto next=choose(s);
    U a=0,b=0,delta=0,weight=0;
    while(a<s.resident.size()||b<next.size()){
     U before=a<s.resident.size()?s.resident[a]:~0u,after=b<next.size()?next[b]:~0u;
     U cost=s.groups[min(before,after)].count;weight+=cost;
     if(before!=after)delta+=cost;
     a+=(before<=after);b+=(before>=after);
    }
    // Re-evaluate projected arc demand even if coarse pages did not change.
    const bool reframe=ultra103 && !next.empty() &&
     (Spar::dot(view.front,s.sampled.front)<.977f ||
      (view.pos-s.sampled.pos).sq()>.36f ||
      fabsf(view.focus-s.sampled.focus)>.02f*view.focus);
    if(reframe||(delta&&(delta*6>weight||delta>22400||next.empty())))dirty.push_back(i);
   }
  }
  send(ok34);send(U(slots.size()));send(U(dirty.size()));
  if(!dirty.empty())stream(dirty.data(),4ull*dirty.size(),true);
 }
 void stats(){
  U clusters=0,edges=0,cells=0,possible=0;
  for(U i=0;i<slots.size();i++){
   auto& d=scene[i].detail;
   if(d&&d->level==2){possible+=U(slots[i].groups.size());clusters+=d->clusterCount;edges+=d->edgeCount;cells+=(d->edgeCount!=0);}
  }
  for(U v:{ok34,cells,clusters,possible,edges,misses,hits,prepared,rebuilt,U(bytes),bad,fail})send(v);
 }
};
static Library library;
}
