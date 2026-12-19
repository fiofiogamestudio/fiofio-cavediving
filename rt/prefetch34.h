// Painted commands 5/6/7. One worker prepares an isolated candidate
// using its own queue, fence, geometry and staging buffers.
// Main thread publishes geometry only on explicit commit after the last byte.
struct Staged34{
 unique_ptr<Cell> mesh;
 Buf privateTags;
 vector<B> payload;
 void assemble(Original34 src,U level,U available,vector<U> h,vector<U> t){
  Surface34 s;
  s.horizon=move(h);s.settle=move(t);
  if(!available||!refineInput34(src,level,s))return;
  U words=(U(s.idx.size()/3)*2+3u)&~3u;
  if(words>available)return;
  auto next=make_unique<Cell>();
  makeCell34(*next,s,level);
  const size_t total=40ull*next->nv+4ull*s.idx.size();
  payload.reserve(total);
  auto append=[&](auto& v){
   const B* p=(const B*)v.data();
   payload.insert(payload.end(),p,p+v.size()*sizeof(v[0]));
  };
  append(s.p);append(s.n);append(s.mineral);append(s.chart);
  append(s.horizon);append(s.settle);append(s.idx);
  if(payload.size()!=total)throw runtime_error("detail payload");
  mesh=move(next);
 }
};
struct Prefetch34{
 static constexpr U chunk=786432;
 thread job;
 atomic<bool> ready{false};
 bool busy=false;
 U id=0,offset=0;
 Staged34 staged;
#ifdef BELOW_CPU_TEST
 DWORD testDelay=0;
 bool testReject=false;
#else
 Background34 background;
#endif
 ~Prefetch34(){if(job.joinable())job.join();}
 void release(){
  if(job.joinable())job.join();
  staged.mesh.reset();staged.privateTags.Reset();
  staged.payload.clear();offset=0;busy=false;
  ready.store(false,memory_order_relaxed);
 }
 void begin(){
  U target=readWord(),level=readWord(),nv=readWord();
  if(!painted||target>=scene.size()||scene[target].mask!=1||!level||level>2||
     nv!=scene[target].nv)throw runtime_error("prefetch command");
  horizon34.resize(nv);settle34.resize(nv);
  stream(horizon34.data(),4ull*nv);stream(settle34.data(),4ull*nv);
  // A second start is a protocol error. Consume its input without destroying
  // a pending result (including one the client has not yet committed).
  if(busy){send(0);return;}
  busy=true;id=target;offset=0;
  U available=poolWords34;
  for(auto& src:scene)if(&src!=&scene[id]&&src.detail){
   available-=min(available,U(src.detail->tags.size()));
  }
  try{
   // Copy the two wire fields before releasing the main thread. Command 3
   // and repeated requests can safely reuse the pre-reserved input arrays.
   job=thread([this,source=Original34(scene[id]),level,available,
               h=horizon34,t=settle34]()mutable{
    try{
     SetThreadPriority(GetCurrentThread(),THREAD_PRIORITY_BELOW_NORMAL);
#ifdef BELOW_CPU_TEST
     if(testDelay)Sleep(testDelay);
#endif
     staged.assemble(source,level,available,move(h),move(t));
#ifdef BELOW_CPU_TEST
     if(testReject)staged=Staged34{};
#else
     if(staged.mesh&&!background.prepare(*staged.mesh,staged.privateTags))
      staged=Staged34{};
#endif
    }catch(...){staged=Staged34{};}
    ready.store(true,memory_order_release);
   });
  }catch(const exception&){
   // A thread or input allocation failed; status 2 on the next poll.
   ready.store(true,memory_order_release);
  }
  send(ok34);
 }
 void poll(){
  if(!busy){send(ok34);send(2);return;}
  if(!ready.load(memory_order_acquire)){send(ok34);send(0);return;}
  if(!staged.mesh){release();send(ok34);send(2);return;}
  if(offset>=staged.payload.size()){send(ok34);send(0);return;}
  U len=min(chunk,U(staged.payload.size())-offset);
  U header[]={ok34,1,staged.mesh->nv,staged.mesh->nt*3,offset,len};
  stream(header,sizeof(header),true);
  stream(staged.payload.data()+offset,len,true);
  offset+=len;
 }
 void commit(){
  if(!busy||!ready.load(memory_order_acquire)||!staged.mesh||offset!=staged.payload.size()){
   send(ok34);send(0);return;
  }
  bool accepted=false;
  try{
   Plan34 plan;
   // The plan must reflect current allocations, not the start-of-job snapshot.
   if(plan.place(scene[id],U(staged.mesh->tags.size())))
    accepted=commit34(scene[id],plan,move(staged.mesh),move(staged.privateTags));
  }catch(const bad_alloc&){}catch(const length_error&){}
  release();
  send(ok34);send(accepted?1u:0u);
 }
 bool dispatch(U command){
  if(!painted)return false;
  if(command==5){begin();return true;}
  if(command==6){poll();return true;}
  if(command==7){commit();return true;}
  return false;
 }
};


