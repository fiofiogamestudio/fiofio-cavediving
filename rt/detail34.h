// Command 3. Offsets are uint words except Cell::base, in units of four.
// Commands 5/6 prepare private resources. Only 7 publishes them to the scene.
// Never expose a partially built replacement to the TLAS or to the client.
static bool fits34(const Surface34& s,U oldTris,U level){
 const size_t nv=s.p.size(),ni=s.idx.size();
 if(!nv||nv>2000000||!ni||ni%3||ni>12000000||s.edgeCount>240000u||s.arcs>475000u||ni/3>Q(oldTris)*(1u<<(2*level))+2ull*(s.edgeCount+s.arcs))return false;
 if(s.n.size()!=nv||s.paint.size()!=nv||s.mineral.size()!=nv||s.chart.size()!=nv||
    s.horizon.size()!=nv||s.settle.size()!=nv)return false;
 for(size_t i=0;i<nv;i++)if(invalid_geometry(s.p[i])||invalid_geometry(s.n[i]))return false;
 for(U k:s.idx)if(k>=nv)return false;
 return true;
}
static void makeCell34(Cell& c,const Surface34& s,U level){
 c.clusterCount=s.clusterCount;c.edgeCount=s.edgeCount;
 c.nv=U(s.p.size());c.nt=U(s.idx.size()/3);c.level=level;
 c.pmin=c.pmax=s.p.front();
 for(Vec p:s.p){
  c.pmin={min(c.pmin.x,p.x),min(c.pmin.y,p.y),min(c.pmin.z,p.z)};
  c.pmax={max(c.pmax.x,p.x),max(c.pmax.y,p.y),max(c.pmax.z,p.z)};
 }
 c.raw.resize(12ull*c.nv+4ull*s.idx.size());
 memcpy(c.raw.data(),s.p.data(),12ull*c.nv);
 memcpy(c.raw.data()+12ull*c.nv,s.idx.data(),4ull*s.idx.size());
 c.tags.reserve((c.nt*2+3u)&~3u);
 for(size_t i=0;i<s.idx.size();i+=3){
  U a=s.idx[i],b=s.idx[i+1],d=s.idx[i+2];
  Vec f=(s.n[a]+s.n[b]+s.n[d]).unit();
  paintFace34(c.tags,s.p.data(),s.paint.data(),a,b,d,f);
 }
 while(c.tags.size()&3)c.tags.push_back(0);
}

// First fit, excluding the cell being replaced. Compact only when a request
// fits in aggregate but not contiguously. CPU mirrors permit a single upload
// with no GPU readback, no in-place overlapping copies and no stale offsets.
struct Plan34{
 vector<Cell*> live;
 U dst=0,total=0;
 bool compact=false;
 bool place(Cell& original,U words){
  if(!words||(words&3)||(poolStart34&3)||Q(poolStart34)+poolWords34>(1ull<<26))return false;
  if(words>poolWords34)return false;
  live.reserve(scene.size());
  total=words;
  for(Cell& src:scene)if(&src!=&original&&src.detail){
   Cell* c=src.detail.get();
   if(c->tags.size()>poolWords34-total)return false;
   total+=U(c->tags.size());live.push_back(c);
  }
  sort(live.begin(),live.end(),[](Cell* a,Cell* b){return a->base<b->base;});
  U next=poolStart34;
  for(Cell* c:live){
   U start=c->base*4;
   if(start>=next+words)break;
   next=start+U(c->tags.size());
  }
  compact=next+words>poolStart34+poolWords34;
  dst=compact?poolStart34+total-words:next;
  return dst+words<=poolStart34+poolWords34;
 }
 bool upload(Cell& replacement){
  U offset=compact?poolStart34:dst;
  U count=compact?total:U(replacement.tags.size());
  auto fill=[&](U* out){
   auto copyOne=[&](Cell& c){
    memcpy(out,c.tags.data(),4ull*c.tags.size());out+=c.tags.size();
   };
   if(compact)for(Cell* c:live)copyOne(*c);
   copyOne(replacement);
  };
#ifdef BELOW_CPU_TEST
  if(Q(offset)+count>simulated34.size())throw runtime_error("test metadata bounds");
  fill(simulated34.data()+offset);
#else
  // buildBottom34 has fenced its use of the same staging resource.
  Q bytes=4ull*count;
  try{
   if(!buildInput||buildInput->GetDesc().Width<bytes)
    buildInput=buffer(bytes,read_only,D3D12_HEAP_TYPE_UPLOAD);
   D3D12_RANGE empty={0,0};void* mapped=nullptr;
   check(buildInput->Map(0,&empty,&mapped));
   fill((U*)mapped);
   D3D12_RANGE wrote={0,bytes};buildInput->Unmap(0,&wrote);
  }catch(HRESULT e){if(e==E_OUTOFMEMORY)return false;throw;}
  change(meta,D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE,D3D12_RESOURCE_STATE_COPY_DEST);
  listRT->CopyBufferRegion(meta.Get(),4ull*offset,buildInput.Get(),0,bytes);
  change(meta,D3D12_RESOURCE_STATE_COPY_DEST,D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE);
  flush();
#endif
  if(compact){
   U start=poolStart34;
   for(Cell* c:live){c->base=start/4;start+=U(c->tags.size());}
  }
  replacement.base=dst/4;
  return true;
 }
};
// Borrow only immutable array storage, never a mutable Cell/scene handle.
// These arrays live for the whole scene. Even an optional linework append
// moves vector handles, not the allocations referred to here.
struct Original34{
 U nv,nt,tile=~0u;
 const Vec *p,*n;
 const U *idx,*mineral,*chart,*paint;
 explicit Original34(const Cell& src):
  nv(src.nv),nt(src.nt),p((const Vec*)src.raw.data()),n(src.normals.data()),
  idx((const U*)(p+nv)),mineral(src.mineral.data()),chart(src.chart.data()),paint(src.paint.data()){
#ifndef BELOW_CPU_TEST
   for(U i=0;i<scene.size();i++)if(&scene[i]==&src){tile=i;break;}
#endif
  }
};
static bool refineInput34(Original34 src,U level,Surface34& s){
 s.p.assign(src.p,src.p+src.nv);s.idx.assign(src.idx,src.idx+src.nt*3);
 s.n.assign(src.n,src.n+src.nv);s.mineral.assign(src.mineral,src.mineral+src.nv);
 s.chart.assign(src.chart,src.chart+src.nv);s.paint.assign(src.paint,src.paint+src.nv);
 try{
#ifndef BELOW_CPU_TEST
  if(level==2&&src.tile<VGeo35::library.slots.size()){
   if(!VGeo35::library.update(src.tile,s))return false;
  }else
#endif
  refine34(s,level);
 }catch(const exception&){return false;}
 if(!fits34(s,src.nt,level))return false;
 if(s.idx.size()==3ull*src.nt&&s.p.size()==src.nv&&
    !memcmp(src.p,s.p.data(),12ull*src.nv)&&!memcmp(src.idx,s.idx.data(),12ull*src.nt)&&
    !memcmp(src.n,s.n.data(),12ull*src.nv)&&
    !memcmp(src.paint,s.paint.data(),4ull*src.nv))return false;
 return true;
}
static bool commit34(Cell& src,Plan34& plan,unique_ptr<Cell> next,Buf privateTags={}){
 // Repeat commands still consume both vertex fields and return fresh arrays.
 // Reuse the committed GPU state only for byte-identical DXR geometry+tags.
 if(src.detail&&next->nv==src.detail->nv&&next->nt==src.detail->nt&&
    next->raw==src.detail->raw&&next->tags==src.detail->tags)return true;
 next->near34=src.detail?src.detail->near34:src.near34;
#ifndef BELOW_CPU_TEST
 if(privateTags){
  if(!next->bottom||privateTags->GetDesc().Width!=4ull*next->tags.size())return false;
  if(!plan.compact){
   // Queue a device-local copy on the same list as the next TLAS build.
   // Nothing can read the new instance before prepare() submits this list.
   // A second command 7 without a draw first retires the previous copy.
   if(pendingCopy34)flush();
   pendingCopy34=move(privateTags);
   change(meta,D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE,D3D12_RESOURCE_STATE_COPY_DEST);
   listRT->CopyBufferRegion(meta.Get(),4ull*plan.dst,pendingCopy34.Get(),0,4ull*next->tags.size());
   change(meta,D3D12_RESOURCE_STATE_COPY_DEST,D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE);
   next->base=plan.dst/4;
  }else if(!plan.upload(*next))return false;
 }else{
  if(!buildBottom34(*next)||!plan.upload(*next))return false;
 }
#else
 if(!plan.upload(*next))return false;
#endif
 top.Reset();src.bottom.Reset();
 src.detail=move(next);
 return true;
}
static bool tryDetail34(Cell& src,U level,Surface34& s){
 if(!poolWords34)return false;
 s.horizon=horizon34;s.settle=settle34;
 if(!refineInput34(Original34(src),level,s))return false;
 progress();
 Plan34 plan;
 if(!plan.place(src,(U(s.idx.size()/3)*2+3u)&~3u))return false;
 auto next=make_unique<Cell>();
 makeCell34(*next,s,level);
 return commit34(src,plan,move(next));
}
static void restore34(Cell& src){
 if(src.detail){
  top.Reset();src.near34=src.detail->near34;
  src.detail.reset();
 }
}
static void reply34(U nv,U ni,void* p,void* n,void* mineral,void* chart,
                    void* horizon,void* settle,void* idx){
 send(ok34);send(nv);send(ni);
 stream(p,12ull*nv,true);stream(n,12ull*nv,true);
 stream(mineral,4ull*nv,true);stream(chart,4ull*nv,true);
 stream(horizon,4ull*nv,true);stream(settle,4ull*nv,true);
 stream(idx,4ull*ni,true);
}
static void readDetail34(){
 U id=readWord(),level=readWord();
 if(!painted||id>=scene.size()||scene[id].mask!=1||level>2)throw runtime_error("detail command");
 Cell& src=scene[id];
 if(!level){restore34(src);send(ok34);return;}
 U nv=readWord();
 if(nv!=src.nv)throw runtime_error("detail vertex count");
 // Pre-reserved while reading cells so even a failed refinement can reply
 // with the immutable raw mesh and the exact requested vertex fields.
 horizon34.resize(nv);settle34.resize(nv);
 stream(horizon34.data(),4ull*nv);stream(settle34.data(),4ull*nv);
 for(U requested=level;requested;--requested){
  progress();
  Surface34 s;
  bool accepted=false;
  try{accepted=tryDetail34(src,requested,s);}
  catch(const bad_alloc&){continue;}
  catch(const length_error&){continue;}
  if(accepted){
   if(ultra103)send(requested);
   reply34(U(s.p.size()),U(s.idx.size()),s.p.data(),s.n.data(),s.mineral.data(),
           s.chart.data(),s.horizon.data(),s.settle.data(),s.idx.data());
   return;
  }
 }
 restore34(src);
 if(ultra103)send(0u);
 reply34(nv,3*src.nt,src.raw.data(),src.normals.data(),src.mineral.data(),src.chart.data(),
         horizon34.data(),settle34.data(),src.raw.data()+12ull*nv);
}
// Command 4 reports only live dynamic allocations. Reusable worker staging,
// scratch, TLAS, original geometry and driver overhead are excluded.
static void stats34(){
 U live=0,tris=0;Q tags=0,blas=0,cpu=0;
 for(auto& src:scene)if(src.detail){
  auto& d=*src.detail;
  ++live;tris+=d.nt;tags+=d.tags.size()*4ull;
  if(d.bottom)blas+=d.bottom->GetDesc().Width;
  cpu+=d.raw.capacity()+4ull*d.tags.capacity()+sizeof(Cell);
 }
 auto sat=[](Q n){return U(min<Q>(n,0xffffffffu));};
 send(ok34);send(live);send(tris);send(poolWords34/2);
 send(sat(tags));send(sat(blas));send(sat(cpu));send(4*poolWords34);
}
