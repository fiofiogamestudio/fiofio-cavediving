// Runtime surface refinement for shared camera and DXR geometry.
// The two incident faces share an edge record. Edges leaving a chunk
// remain straight, unsplit and immobile, including at mixed LOD seams.
#pragma once
namespace Spar {
inline float dot(Vec a,Vec b){return a.x*b.x+a.y*b.y+a.z*b.z;}
inline Vec cross(Vec a,Vec b){
 return {a.y*b.z-a.z*b.y,a.z*b.x-a.x*b.z,a.x*b.y-a.y*b.x};
}
inline float saturate(float x){return clamp(x,0.f,1.f);}
inline float band(float a,float b,float x){float t=saturate((x-a)/(b-a));return t*t*(3.f-2.f*t);}
inline Vec shortVec(Vec a,float limit){
 return a.sq()>limit*limit?a*(limit/sqrtf(a.sq())):a;
}
inline Vec fn(const vector<Vec>& p,U a,U b,U c){
 return cross(p[c]-p[a],p[b]-p[a]);
}
inline U mean(U a,U b){
 return (a&b)+(((a^b)&0xfefefefeu)>>1)+((a^b)&0x01010101u);
}
inline U mixpaint(U a,U b){
 U rgb=0;
 for(int i=0;i<24;i+=8){
  U x=(a>>i)&255u,y=(b>>i)&255u;
  rgb|=U(sqrtf(.5f*float(x*x+y*y))+.5f)<<i;
 }
 U rough=(((a>>24)&31u)+((b>>24)&31u)+1)/2;
 return rgb|(rough<<24)|((((a>>29)+(b>>29)+1)/2)<<29);
}
struct Corner{
 Vec ring{},oldN{},newN{};
 float length=0.f, bend=0.f;
 U degree=0;
 bool pin=false;
};
struct Side{
 uint64_t key;
 U first,second=~0u,mid=~0u;
};
inline U next(U i){return i%3==2?i-2:i+1;}
inline U third(U i){return i%3==0?i+2:i-1;}
// Multi-directional variation in dissolution rate. Midpoint displacements
// are residuals of the finer octave, never functions of the camera.
inline float flute(Vec p){
 return .55f*sinf(97.8f*p.x+77.4f*p.y-42.9f*p.z+1.28f*sinf(36.f*p.z+23.f*p.y))
       +.31f*sinf(127.9f*p.z-93.4f*p.x+63.1f*p.y+.76f*sinf(43.f*p.x+26.f*p.z))
       +.21f*sinf(178.1f*p.y+121.5f*p.z+63.2f*p.x);
}
// Additional dissolution between measured samples. Cubic interpolation in
// a tilted joint frame; the two fields have unrelated lattices. No camera
// or LOD seed enters the definition of a point on the rock.
inline float crystalSeed(U key){
 key^=key>>16;key*=0x7feb352d;key^=key>>15;key*=0x846ca68b;key^=key>>16;
 return float(key>>8)*(1.f/8388608.f)-1.f;
}
inline float joint35(float x,float y,float z){
 int i=int(floorf(x)),j=int(floorf(y)),k=int(floorf(z));
 float a=band(0,1,x-i),b=band(0,1,y-j),c=band(0,1,z-k);
 constexpr U X=0x34b29a1du,Y=0x55e7af25u,Z=0xb37d65f3u;
 U root=U(i)*X+U(j)*Y+U(k)*Z;
 auto line=[&](U r){return crystalSeed(r)*(1-a)+crystalSeed(r+X)*a;};
 return ((1-b)*line(root)+b*line(root+Y))*(1-c)+c*((1-b)*line(root+Z)+b*line(root+Z+Y));
}
inline float jointHeight35(Vec p){
 float x=.8f*p.x+.6f*p.z,y=.18f*p.x+.9539392f*p.y-.24f*p.z,z=-.572364f*p.x+.30f*p.y+.763151f*p.z;
 float a=joint35(13.2f*x,24.1f*y,16.3f*z);
 float b=joint35(29.6f*z-7.8f*y,36.1f*x+3.2f*z,41.5f*y+6.2f*x);
 float split=1.f-band(.018f,.238f,fabsf(.81f*a+.19f*b-.103f));
 return .0067f*a+.0031f*b-.00325f*(split-.24f);
}
inline bool pass(Surface34& m,U depth){
 const U nv=U(m.p.size()),ni=U(m.idx.size());
 if(!ni||nv>2000000||ni>12000000)return false;
 vector<Corner> corners(nv);
 vector<Vec> planes(ni/3);
 vector<float> area(ni/3);
 vector<Side> edges;edges.reserve(ni/2+1024);
 vector<U> table;
 // Fixed scan order, including the choice of diagonals and summation.
 U size=1;while(size<ni)size<<=1;
 table.resize(size,~0u);
 auto& t=m.idx;
 for(U i=0;i<ni;i+=3){
  Vec f=fn(m.p,t[i],t[i+1],t[i+2]);
  float len=sqrtf(f.sq());
  planes[i/3]=f.unit();area[i/3]=len;
  for(U j=i;j<i+3;j++){
   U a=t[j],b=t[next(j)];
   if((m.mineral[a]>>24)<240u)corners[a].pin=true;
   corners[a].oldN=corners[a].oldN+f;
   uint64_t id=(uint64_t(min(a,b))<<32)|max(a,b);
   U k=U(((id^(id>>27))*0x9e3779b97f4a7c15ull)>>32)&(size-1);
   while(table[k]!=~0u&&edges[table[k]].key!=id)k=(k+1)&(size-1);
   if(table[k]==~0u){
    table[k]=U(edges.size());edges.push_back(Side{id,j});
   }else{
    Side& edge=edges[table[k]];
    if(edge.second!=~0u||t[edge.first]==a){
     corners[a].pin=corners[b].pin=true;
     edge.second=~1u;
    }else edge.second=j;
   }
  }
 }
 vector<U> selected;selected.reserve(edges.size()/2);
 for(U r=0;r<edges.size();++r){
  auto& e=edges[r];U ia=e.first,ib=e.second;
  U a=t[ia],b=t[next(ia)];
  auto& l=corners[a];auto& h=corners[b];
  if(ib>=ni){l.pin=h.pin=true;continue;}
  Vec d=m.p[b]-m.p[a];float span=sqrtf(d.sq());
  l.ring=l.ring+d;h.ring=h.ring-d;
  l.degree++;h.degree++;h.length+=span;l.length+=span;
  float bend=sqrtf(max(0.f,2.f-2.f*dot(planes[ia/3],planes[ib/3])));
  l.bend=max(l.bend,bend);h.bend=max(h.bend,bend);
  if(min(area[ia/3],area[ib/3])<.00024f*span||span<.003f||bend>1.95f){
   l.pin=h.pin=true;continue;
  }
 }
 for(U r=0;r<edges.size();++r){
  Side& e=edges[r];
  if(e.second>=ni)continue;
  U a=t[e.first],b=t[next(e.first)];
  const Corner& l=corners[a];const Corner& h=corners[b];
  if(l.pin||h.pin||l.degree<3||h.degree<3)continue;
  Vec d=m.p[b]-m.p[a];
  float span=sqrtf(d.sq());
  float bend=max(l.bend,h.bend);
  float delta=(m.n[b]-m.n[a]).sq();
  float turn=max(bend,sqrtf(delta));
  // Sediment tolerates larger chords than exposed limestone.
  float bank=1.f-band(.47f,.92f,.5f*(m.n[a].y+m.n[b].y));
  float demand=band(.075f,.56f,turn)*(.6f+.4f*bank);
  float threshold=(depth?.048f:.057f)-demand*(depth?.040f:.044f);
  threshold+=(1.f-bank)*.039f;
  // Sample the weathering front more densely on uncovered limestone.
  // The two LOD steps retain the same conservative maximum face counts.
  if(depth)threshold-=.0098f*bank*(1.f-.78f*demand);
  if(span<threshold)continue;
  e.mid=nv+U(selected.size());
  selected.push_back(r);
 }
 const U added=U(selected.size()),nn=nv+added;
 if(!added||nn>2000000u||ni+6*added>12000000u)return false;
 vector<U> cut(ni,~0u);
 vector<Vec> shift(nn);
 for(U i=0;i<nv;i++){
  const Corner& c=corners[i];
  if(c.pin||c.degree<3)continue;
  float L=c.length/float(c.degree);
  float face=1.f-band(.58f,.96f,m.n[i].y);
  float r=band(.135f,.66f,c.bend)*(.45f+.55f*face);
  // Bounded Loop relaxation. Preserve edge placement on sloped planes.
  Vec lap=c.ring*(1.f/c.degree),normal=c.oldN.unit();
  float shiftN=dot(lap,normal);
  Vec delta=(normal*(.84f*shiftN)+lap*.16f)*(r*(c.degree==3?.51f:.377f));
  if(!depth)delta=delta+normal*(face*band(.008f,.025f,L)*jointHeight35(m.p[i]));
  shift[i]=shortVec(delta,min(.205f*L,depth?.0047f:.0094f));
 }
 m.p.reserve(nn);m.n.reserve(nn);m.mineral.reserve(nn);m.chart.reserve(nn);
 m.horizon.reserve(nn);m.settle.reserve(nn);m.paint.reserve(nn);
 for(U r:selected){
  const Side& edge=edges[r];
  U i=edge.first,j=edge.second,a=t[i],b=t[next(i)],c=t[third(i)],d=t[third(j)];
  cut[i]=cut[j]=edge.mid;
  Vec u=m.p[a],v=m.p[b],mid=(u+v)*.5f;
  Vec n=(m.n[a]+m.n[b]).unit();
  if(n.sq()<.94f)n=m.n[a];
  float L=sqrtf((v-u).sq());
  float bend=(planes[i/3]-planes[j/3]).sq();
  // Opposite vertices set the Loop edge mask. Take its normal component
  // and blend in a cubic Hermite arc on coherent low-curvature faces.
  Vec g=(planes[i/3]+planes[j/3]).unit();
  Vec opp=((m.p[c]-mid)+(m.p[d]-mid))*.125f;
  Vec loop=g*dot(opp,g);
  Vec curve=n*(.114f*dot(v-u,m.n[b]-m.n[a]));
  float w=.14f+.8f*band(.024f,.37f,bend);
  Vec movement=loop*w+curve*(1.f-w)+(shift[a]+shift[b])*(.36f*(1.f-w));
  float flank=1.f-band(.32f,.89f,n.y);
  float amp=(depth?.0014f:.00235f)*flank*band(.009f,.039f,L);
  Vec phase=mid*(depth?1.79f:1.f);
  float ripple=flute(phase)-.5f*(flute(u*(depth?1.79f:1.f))+flute(v*(depth?1.79f:1.f)));
  movement=movement+n*(amp*clamp(ripple,-1.f,1.f));
  if(!depth)movement=movement+n*(flank*band(.008f,.023f,L)*jointHeight35(mid));
  shift[edge.mid]=shortVec(movement,min(.201f*L,depth?.0056f:.010f));
  m.p.push_back(mid);m.n.push_back(n);
  for(auto* x:{&m.mineral,&m.chart,&m.horizon,&m.settle})x->push_back(mean((*x)[a],(*x)[b]));
  m.paint.push_back(mixpaint(m.paint[a],m.paint[b]));
 }
 vector<U> fine;fine.reserve(ni+6*added);
 vector<Vec> ref;ref.reserve(ni/3+2*added);
 for(U i=0;i<ni;i+=3){
  int count=0;U odd=0;
  for(U j=i;j<i+3;j++)count+=(cut[j]!=~0u);
  Vec parent=fn(m.p,t[i],t[i+1],t[i+2]);
  auto emit=[&](U a,U b,U c){
   fine.push_back(a);fine.push_back(b);fine.push_back(c);
   U oldCount=(a<nv)+(b<nv)+(c<nv);
   ref.push_back(parent*(oldCount==3?1.f:(oldCount==2?.5f:.25f)));
  };
  if(!count){emit(t[i],t[i+1],t[i+2]);continue;}
  for(U j=i;j<i+3;j++){
   if(count==1&&cut[j]!=~0u)odd=j;
   if(count==2&&cut[j]==~0u)odd=next(j);
  }
  if(count==3)odd=i;
  U a=t[odd],b=t[next(odd)],c=t[third(odd)],x=cut[odd],y=cut[next(odd)],z=cut[third(odd)];
  if(count==1){emit(a,x,c);emit(x,b,c);}
  else if(count==2){
   emit(x,b,y);
   if((m.p[a]-m.p[y]).sq()<(m.p[x]-m.p[c]).sq()){emit(a,x,y);emit(a,y,c);}
   else{emit(a,x,c);emit(x,y,c);}
  }else{
   emit(a,x,z);emit(x,b,y);emit(z,y,c);emit(x,y,z);
  }
  for(size_t k=ref.size()-count-1;k<ref.size();k++){
   if(dot(fn(m.p,fine[3*k],fine[3*k+1],fine[3*k+2]),planes[i/3])<=0.f){
    m.p.resize(nv);m.n.resize(nv);m.mineral.resize(nv);m.chart.resize(nv);
    m.horizon.resize(nv);m.settle.resize(nv);m.paint.resize(nv);
    return false;
   }
  }
 }
 // Test the stored float32 triangles and retreat only incident proposals
 // when a child would flip, collapse, or turn more than 41 degrees.
 vector<Vec> q(nn);
 vector<B> retry(nn);
 for(U it=0;;it++){
  for(U i=0;i<nn;i++)q[i]=m.p[i]+shift[i];
  bool clear=true;
  fill(retry.begin(),retry.end(),B(0));
  for(U j=0;j<fine.size();j+=3){
   U a=fine[j],b=fine[j+1],c=fine[j+2];
   Vec base=ref[j/3],f=fn(q,a,b,c);
   float t0=dot(f,base);
   if(t0<.44f*base.sq()||t0*t0<.571f*base.sq()*f.sq()){
    clear=false;
    retry[a]=retry[b]=retry[c]=1;
   }
  }
  if(clear)break;
  if(it>11){
   // Stored midpoint already failed the bound, even with zero shift.
   m.p.resize(nv);m.n.resize(nv);m.mineral.resize(nv);m.chart.resize(nv);
   m.horizon.resize(nv);m.settle.resize(nv);m.paint.resize(nv);
   return false;
  }
  for(U i=0;i<nn;i++)if(retry[i])shift[i]=shift[i]*(it>=8?0.f:.5f);
 }
 vector<Vec> norm(nn);
 for(U j=0;j<fine.size();j+=3){
  U a=fine[j],b=fine[j+1],c=fine[j+2];Vec f=fn(q,a,b,c);
  // Down-weight slivers without attenuating small curved triangles.
  f=f*(1.f/sqrtf(max(1.e-12f,sqrtf(f.sq()))));
  norm[a]=norm[a]+f;norm[b]=norm[b]+f;norm[c]=norm[c]+f;
 }
 for(U i=0;i<nn;i++){
  if(i<nv&&corners[i].pin)continue;
  Vec n=norm[i].unit();
  if(dot(n,m.n[i])<.05f)continue;
  float w=i>=nv?.68f:.34f+.31f*band(.145f,.64f,corners[i].bend);
  m.n[i]=(m.n[i]*(1.f-w)+n*w).unit();
 }
 m.p.swap(q);m.idx.swap(fine);
 return true;
}
}
inline void refine34(Surface34& mesh,U level){
 for(U j=0;j<min(level,2u);++j)if(!Spar::pass(mesh,j))break;
}
