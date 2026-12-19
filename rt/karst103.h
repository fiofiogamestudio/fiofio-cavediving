// Extra on-demand geometric levels for the closest part of a VGP cell.
// Only paired incidences can be split. Cell edges stay
// exactly where the shared foundation placed them. Displacement is in metres.
#pragma once
namespace VGeo35 {
struct Arc103 {
 U i,j;
 float rank,offset;
};
inline float solution103(Vec p) {
 using namespace Spar;
 // Smaller dissolution bands across the same dipping beds as jointHeight35.
 float a=.80f*p.x+.60f*p.z, b=.18f*p.x+.9539392f*p.y-.24f*p.z;
 float c=-.572364f*p.x+.30f*p.y+.763151f*p.z;
 float bed=joint35(22.f*a-3.f*b,51.f*b,28.f*c);
 float pore=joint35(67.f*c+6.f*b,73.f*a-8.f*c,89.f*b+4.f*a);
 float lip=1.f-band(.018f,.31f,fabsf(.73f*bed+.27f*pore-.075f));
 return .0027f*bed+.00105f*pore-.00135f*lip;
}
inline U arcs103(Surface34& m,const View& v,U budget,U level) {
 using namespace Spar;
 const U ni=U(m.idx.size()),nv=U(m.p.size());
 budget=min({budget,2000000u-nv,(12000000u-ni)/6});
 if(!budget||ni<6||v.focus<1.f)return 0;
 const auto& t=m.idx;
 // The signed distance criterion is axisymmetric: the worker doesn't have
 // the camera roll. Pad the cone for the next few frames of handheld motion.
 const float slope=.5f*sqrtf(float(v.width)*v.width+float(v.height)*v.height)/v.focus;
 const Vec dir=v.front.unit();
 vector<float> demand(nv);
 U count=0;
 for(U i=0;i<nv;i++){
  Vec r=m.p[i]-v.pos;
  float d2=r.sq(),axis=dot(r,dir);
  if(axis<.05f||d2>26.f)continue;
  float d=sqrtf(d2),lat=sqrtf(max(0.f,d2-axis*axis));
  float margin=lat-axis*slope;
  if(margin>.47f+.19f*d)continue;
  float grazing=1.f-band(.02f,.57f,fabsf(dot(m.n[i],r))/max(.1f,d));
  float wall=1.f-band(.52f,.95f,m.n[i].y);
  float rim=.95f+grazing*1.1f;
  float guard=1.f-band(.05f,.47f+.19f*d,margin);
  float aperture=1.f-band(2.9f,5.05f,d);
  demand[i]=guard*aperture*(.48f+.52f*wall)*rim*v.focus/max({axis,.63f*d,.18f});
  count+=demand[i]>.0f;
 }
 if(count<3)return 0;
 // Build a sparse two-sided edge map. The key and the demand depend only
 // on endpoints, so an incident face cannot be dropped independently.
 vector<Arc103> candidates;
 {
  struct Pair{Q key;U i,j;};
  U size=1;
  while(size<min(ni,8*count+256u))size*=2;
  vector<U> tab(size,~0u);
  vector<Pair> pairs;pairs.reserve(min(ni/2,4*count));
  for(U i=0;i<ni;i++){
   U a=t[i],b=t[next(i)];
   float px=.5f*(demand[a]+demand[b]);
   if(px<=0.f)continue;
   Vec chord=m.p[b]-m.p[a];
   if(chord.sq()*px*px<(level==2?96.f:(level?30.25f:18.49f)))continue;
   Q key=(Q(min(a,b))<<32)|max(a,b);
   U k=U(((key^(key>>27))*0x9e3779b97f4a7c15ull)>>32)&(size-1);
   while(tab[k]!=~0u && pairs[tab[k]].key!=key)k=(k+1)&(size-1);
   if(tab[k]==~0u){
    if(pairs.size()+1>=size)return 0;
    tab[k]=U(pairs.size());pairs.push_back({key,i,~0u});
   }else{
    auto& e=pairs[tab[k]];
    e.j=e.j!=~0u||t[e.i]==a?~1u:i;
   }
  }
  candidates.reserve(min(U(pairs.size()),2*budget));
  for(auto& e:pairs){
   if(e.j>=ni)continue;
   U i=e.i,j=e.j,a=t[i],b=t[j];
   Vec u=m.p[a],w=m.p[b],chord=w-u;
   float span=sqrtf(chord.sq());
   if(span<.00135f)continue;
   Vec f=fn(m.p,a,b,t[third(i)]),g=fn(m.p,b,a,t[third(j)]);
   float altitude=sqrtf(min(f.sq(),g.sq()))/span;
   if(altitude<.00023f)continue;
   Vec left=f.unit(),right=g.unit(),n=(m.n[a]+m.n[b]).unit();
   if(dot(left,right)<-.80f||min(dot(left,n),dot(right,n))<.025f)continue;
   float bend=band(.002f,.31f,(left-right).sq());
   // A cubic interpolating both tangent planes plus the residual of a
   // spatially fixed height field. No screen coordinate enters the height.
   float arc=dot(chord,m.n[b]-m.n[a])*.125f;
   float pixels=.5f*(demand[a]+demand[b])*span;
   float rank=pixels*(1.f+.65f*bend+min(.72f,7.f*abs(arc)/span));
   candidates.push_back({i,j,rank,min(.205f*altitude,.156f*span)});
  }
 }
 if(candidates.empty())return 0;
 if(candidates.size()>budget){
  nth_element(candidates.begin(),candidates.begin()+budget,candidates.end(),
   [](const Arc103& a,const Arc103& b){return a.rank!=b.rank?a.rank>b.rank:a.i<b.i;});
  candidates.resize(budget);
  sort(candidates.begin(),candidates.end(),[](const Arc103& a,const Arc103& b){return a.i<b.i;});
 }
 vector<Record> cuts;cuts.reserve(candidates.size());
 vector<float> field(nv);
 vector<B> computed(nv);
 auto val=[&](U i){if(!computed[i]){field[i]=solution103(m.p[i]);computed[i]=1;}return field[i];};
 for(const Arc103& c:candidates){
  U a=t[c.i],b=t[c.j];
  Vec u=m.p[a],w=m.p[b],chord=w-u;
  Vec n=(m.n[a]+m.n[b]).unit();
  float span=sqrtf(chord.sq());
  float arc=.125f*dot(chord,m.n[b]-m.n[a]);
  float residue=solution103((u+w)*.5f)-.5f*(val(a)+val(b));
  float exposed=1.f-band(.44f,.91f,n.y);
  float h=arc+exposed*band(.002f,.012f,span)*residue;
  float limit=min(c.offset,level?.0016f:.0032f);
  U code=U(int(roundf(clamp(h,-limit,limit)*500000.f)))&65535u;
  cuts.push_back({c.i|(code<<24),c.j|((code&65280u)<<16)});
 }
 // Test actual rounded float32 positions on every affected child. Reduce
 // incident proposals together to preserve the shared manifold on slivers.
 vector<U> mid(ni,~0u);
 for(U k=0;k<cuts.size();k++){
  auto c=cuts[k];mid[head(c.i)]=mid[head(c.j)]=nv+k;
 }
 m.p.resize(nv+cuts.size());
 bool ok=false;
 for(int it=0;it<=9;it++){
  for(U k=0;k<cuts.size();k++){
   auto c=cuts[k];
   m.p[nv+k]=midpoint(m,t[head(c.i)],t[head(c.j)],height(c));
  }
  ok=true;
  for(U i=0;i<ni;i+=3){
   if((mid[i]&mid[i+1]&mid[i+2])==~0u)continue;
   Vec normal=fn(m.p,t[i],t[i+1],t[i+2]);
   if(!children(m.p,&t[i],&mid[i],[&](U a,U b,U c){
    Vec f=fn(m.p,a,b,c);
    float s=dot(f,normal);
    return s>.065f*normal.sq()&&s*s>.62f*f.sq()*normal.sq();
   })){
    ok=false;
    for(U j=i;j<i+3;j++)if(mid[j]!=~0u){
     auto& c=cuts[mid[j]-nv];
     U code=it>=6?0u:U(int(height(c)*250000.f))&65535u;
     c.i=head(c.i)|(code<<24);c.j=head(c.j)|((code&65280u)<<16);
    }
   }
  }
  if(ok)break;
 }
 m.p.resize(nv);
 if(!ok)return 0;
 if(!decode(m,cuts))throw runtime_error("bad arc topology");
 return U(cuts.size());
}

// Displace in object space, including older interior samples. Use the
// oriented one-ring boundary to protect pinned foundation seams. Derive a
// normal correction from the displaced mesh so the material and DXR agree.
inline void relief103(Surface34& m){
 using namespace Spar;
 const U ni=U(m.idx.size()),nv=U(m.p.size());
 const auto& t=m.idx;
 vector<U> border(nv);
 vector<Vec> prior(nv);
 for(U i=0;i<ni;i+=3){
  Vec f=fn(m.p,t[i],t[i+1],t[i+2]);
  for(U j=i;j<i+3;j++){
   U a=t[j];border[a]^=t[next(j)]^t[third(j)];prior[a]=prior[a]+f;
  }
 }
 vector<float> scale(nv,1.f);
 for(U i=0;i<nv;i++)if(border[i]||(m.mineral[i]>>24)<240u)scale[i]=0.f;
 for(U i=0;i<ni;i++){
  U a=t[i],b=t[next(i)];
  if(!scale[a]||!scale[b]){
   float weight=band(.0f,.034f,sqrtf((m.p[a]-m.p[b]).sq()));
   scale[a]=min(scale[a],weight);
   scale[b]=min(scale[b],weight);
  }
 }
 vector<Vec> q(nv);
 for(U i=0;i<nv;i++){
  Vec p=m.p[i],n=m.n[i];
  float w=scale[i]*(1.f-band(.41f,.92f,n.y));
  if(w==0.f){q[i]=p;continue;}
  float a=.8f*p.x+.6f*p.z,b=.18f*p.x+.9539392f*p.y-.24f*p.z,c=-.572364f*p.x+.30f*p.y+.763151f*p.z;
  float seam=joint35(6.8f*a+2.7f*b,14.6f*b-2.2f*c,8.4f*c);
  float flute=joint35(13.6f*c+3.3f*b,18.7f*a-3.5f*c,27.2f*b+4.6f*a);
  float trough=1.f-band(.024f,.357f,fabsf(.77f*seam+.23f*flute-.083f));
  float h=.0102f*seam+.0047f*flute-.0049f*(trough-.29f)+.41f*solution103(p);
  q[i]=p+n*(w*clamp(h,-.013f,.013f));
 }
 // Operate on the actual uploaded float positions, never a perturbed
 // normal texture. A sliver that cannot tolerate the change stays fixed.
 vector<B> retry(nv);
 bool valid=false;
 for(int it=0;it<14;it++){
  valid=true;
  for(U i=0;i<ni;i+=3){
   U a=t[i],b=t[i+1],c=t[i+2];
   Vec f=fn(m.p,a,b,c),g=fn(q,a,b,c);
   float d=dot(f,g);
   if(f.sq()>1.e-22f&&(d<.39f*f.sq()||d*d<.54f*f.sq()*g.sq())){
    valid=false;
    retry[a]=retry[b]=retry[c]=1;
   }
  }
  if(valid)break;
  for(U i=0;i<nv;i++)if(retry[i]){
   q[i]=it>=6?m.p[i]:m.p[i]+(q[i]-m.p[i])*.48f;
   retry[i]=0;
  }
 }
 if(!valid)return;
 vector<Vec> after(nv);
 for(U i=0;i<ni;i+=3){
  Vec f=fn(q,t[i],t[i+1],t[i+2]);
  for(U j=i;j<i+3;j++)after[t[j]]=after[t[j]]+f;
 }
 for(U i=0;i<nv;i++)if(scale[i]>0.f){
  Vec delta=after[i].unit()-prior[i].unit();
  Vec n=(m.n[i]+delta*.86f).unit();
  if(dot(m.n[i],n)>.48f)m.n[i]=n;
 }
 m.p.swap(q);
}
}
