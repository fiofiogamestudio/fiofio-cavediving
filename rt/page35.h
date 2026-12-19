// Compact per-edge residuals above the two conforming foundation levels.
// Neither a vertex nor an edge on a cell boundary is owned by a page.
#pragma once
namespace VGeo35 {
struct Cluster{float x,y,z,radius,error;U offset,count;};
struct View{Vec pos,front;float focus;U width,height;};
struct Record{U i,j;}; // opposite directed incidences (u24), signed normal offset in 2 um steps (s16).
struct Header{U magic,version,cells,clusters;Q records;};
struct Entry{U nv,ni,first,groups;Q signature;};
static_assert(sizeof(Record)==8&&sizeof(Header)==24&&sizeof(Entry)==24&&sizeof(Cluster)==28);
constexpr U MAGIC=0x35304756;
inline Q signature(const Surface34& m){
 Q h=14695981039346656037ull;
 for(U x:m.idx)h=(h^x)*1099511628211ull;
 return h;
}
inline U head(U i){return i&0xffffffu;}
inline float height(Record r){return float(int16_t((r.i>>24)|((r.j>>16)&65280u)))*.000002f;}
inline Vec midpoint(const Surface34& m, U a,U b,float h){
 return (m.p[a]+m.p[b])*.5f+(m.n[a]+m.n[b]).unit()*h;
}
// Same fixed diagonal for baking and decoding. One split always owns
// both half-edges, even if only one of two adjacent clusters is resident.
template<class Emit> inline bool children(const vector<Vec>& p,const U* t, const U* cut, Emit emit){
 U n=0,j=0;for(U i=0;i<3;i++)n+=(cut[i]!=~0u);
 if(!n)return emit(t[0],t[1],t[2]);
 for(U i=0;i<3;i++){
  if(n==1&&cut[i]!=~0u)j=i;
  if(n==2&&cut[i]==~0u)j=(i+1)%3;
 }
 U k=(j+1)%3,l=(j+2)%3,a=t[j],b=t[k],c=t[l],x=cut[j],y=cut[k],z=cut[l];
 if(n==1)return emit(a,x,c)&&emit(x,b,c);
 if(n==2){
  if(!emit(x,b,y))return false;
  if((p[a]-p[y]).sq()<(p[x]-p[c]).sq())return emit(a,x,y)&&emit(a,y,c);
  return emit(a,x,c)&&emit(x,y,c);
 }
 return emit(a,x,z)&&emit(x,b,y)&&emit(z,y,c)&&emit(x,y,z);
}
inline bool decode(Surface34& m,const vector<Record>& records){
 if(records.empty())return true;
 size_t nn=m.p.size()+records.size(),ni=m.idx.size()+6*records.size();
 if(nn>2000000||ni>12000000)return false;
 auto& src=m.idx;
 vector<U> out;out.reserve(ni);
 vector<U> cuts(src.size(),~0u);
 m.p.reserve(nn);m.n.reserve(nn);m.paint.reserve(nn);
 for(auto* a:{&m.chart,&m.mineral,&m.horizon,&m.settle})a->reserve(nn);
 for(Record r:records){
  U i=head(r.i),j=head(r.j);
  if(i>=src.size()||j>=src.size()||i==j||cuts[i]!=~0u||cuts[j]!=~0u)return false;
  U a=src[i],b=src[Spar::next(i)];
  if(a!=src[Spar::next(j)]||b!=src[j])return false;
  cuts[i]=cuts[j]=U(m.p.size());
  m.p.push_back(midpoint(m,a,b,height(r)));
  m.n.push_back((m.n[a]+m.n[b]).unit());
  for(auto* x:{&m.mineral,&m.chart,&m.horizon,&m.settle})x->push_back(Spar::mean((*x)[a],(*x)[b]));
  m.paint.push_back(Spar::mixpaint(m.paint[a],m.paint[b]));
 }
 const U old=U(nn-records.size());
 vector<Vec> normal(records.size());
 for(U i=0;i<src.size();i+=3){
  if((cuts[i]&cuts[i+1]&cuts[i+2])==~0u){
   out.push_back(src[i]);out.push_back(src[i+1]);out.push_back(src[i+2]);continue;
  }
  Vec parent=Spar::fn(m.p,src[i],src[i+1],src[i+2]);
  if(!children(m.p,&src[i],&cuts[i],[&](U a,U b,U c){
   Vec f=Spar::fn(m.p,a,b,c);
   if(!(Spar::dot(parent,f)>0.f))return false;
   out.push_back(a);out.push_back(b);out.push_back(c);
   if(a>=old)normal[a-old]=normal[a-old]+f;
   if(b>=old)normal[b-old]=normal[b-old]+f;
   if(c>=old)normal[c-old]=normal[c-old]+f;
   return true;
  }))return false;
 }
 for(U j=old;j<nn;j++){
  Vec n=normal[j-old].unit();
  if(Spar::dot(n,m.n[j])>.3f)m.n[j]=(m.n[j]*.42f+n*.58f).unit();
 }
 m.idx.swap(out);
 return m.idx.size()==ni;
}
}

