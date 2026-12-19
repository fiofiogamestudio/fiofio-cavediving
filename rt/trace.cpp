// DirectX Raytracing 1.1. Windowless, stdin and stdout only.
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <d3d12.h>
#include <dxgi1_6.h>
#include <wrl/client.h>
#include <cstdio>
#include <cmath>
#include <cstdint>
#include <algorithm>
#include <array>
#include <atomic>
#include <vector>
#include <cstdlib>
#include <stdexcept>
#include <memory>
#include <thread>
using namespace Microsoft::WRL;
using namespace std;
using U=uint32_t;
using B=uint8_t;
using Q=uint64_t;
using Buf=ComPtr<ID3D12Resource>;

// Bound stalls, not total scene upload time. The clock excludes system sleep.
// An idle player may leave DXR switched off for any length of time.
#ifndef BELOW_STALL_MS
#define BELOW_STALL_MS 60000
#define BELOW_PSO_MS 180000
#else
#define BELOW_PSO_MS BELOW_STALL_MS
#endif
static atomic<Q> deadline{0};
static Q awake_ms(){
 ULONGLONG t=0;QueryUnbiasedInterruptTime(&t);return t/10000;
}
static void progress(){deadline=awake_ms()+BELOW_STALL_MS;}
static DWORD WINAPI watch(void* stop){
 while(WaitForSingleObject(stop,250)==WAIT_TIMEOUT){
  Q limit=deadline.load();
  if(limit && awake_ms()>=limit && deadline.compare_exchange_strong(limit,0))
   TerminateProcess(GetCurrentProcess(),ERROR_TIMEOUT);
 }
 return 0;
}
struct Watchdog{
 HANDLE stop=CreateEvent(nullptr,TRUE,FALSE,nullptr);
 HANDLE worker=stop?CreateThread(nullptr,0,watch,stop,0,nullptr):nullptr;
 ~Watchdog(){
  if(worker){SetEvent(stop);WaitForSingleObject(worker,INFINITE);CloseHandle(worker);}
  if(stop)CloseHandle(stop);
 }
};

static void check(HRESULT code){ if(FAILED(code))throw code; }
static void stream(void* data,Q count,bool out=false,DWORD limit=1024*1024){
 auto f=GetStdHandle(out?STD_OUTPUT_HANDLE:STD_INPUT_HANDLE);
 while(count){
  DWORD n=0, sz=DWORD(min<Q>(count,limit));
  if(!(out ? WriteFile(f,data,sz,&n,nullptr) : ReadFile(f,data,sz,&n,nullptr)) || !n)throw runtime_error("pipe closed");
  progress();
  data=(B*)data+n;count-=n;
 }
}
void send(U x){stream(&x,4,true);}
U readWord(){U x;stream(&x,4);return x;}
ComPtr<ID3D12Device5> gpu;
void select_device(){
 ComPtr<IDXGIFactory6> factory;check(CreateDXGIFactory1(IID_PPV_ARGS(&factory)));
 for(U i=0;;++i){
  ComPtr<IDXGIAdapter1> a;
  if(FAILED(factory->EnumAdapterByGpuPreference(i,DXGI_GPU_PREFERENCE_HIGH_PERFORMANCE,IID_PPV_ARGS(&a))))break;
  ComPtr<ID3D12Device5> device;
  if(FAILED(D3D12CreateDevice(a.Get(),D3D_FEATURE_LEVEL_12_0,IID_PPV_ARGS(&device)))) continue;
  D3D12_FEATURE_DATA_D3D12_OPTIONS5 f={};
  D3D12_FEATURE_DATA_SHADER_MODEL m={D3D_SHADER_MODEL_6_5};
  if(FAILED(device->CheckFeatureSupport(D3D12_FEATURE_D3D12_OPTIONS5,&f,sizeof(f)))||f.RaytracingTier<D3D12_RAYTRACING_TIER_1_1) continue;
  if(FAILED(device->CheckFeatureSupport(D3D12_FEATURE_SHADER_MODEL,&m,sizeof(m)))||m.HighestShaderModel<D3D_SHADER_MODEL_6_5)continue;
  DXGI_ADAPTER_DESC1 info={};a->GetDesc1(&info);
  gpu=device;send(0x41584c42);send(info.VendorId);send(info.DeviceId);send(U(f.RaytracingTier));send(U(m.HighestShaderModel));return;
 }
 throw HRESULT(DXGI_ERROR_UNSUPPORTED);
}
#include "transport.h"
#include "blur.h"
#include "cast79.h"
#include "direct.h"
#include "forward.h"
#include "meniscus.h"
#include "resolvePools.h"
#include "bubble76.h"
using State=D3D12_RESOURCE_STATES;
constexpr State common=D3D12_RESOURCE_STATE_COMMON, uav=D3D12_RESOURCE_STATE_UNORDERED_ACCESS,
   read_only=D3D12_RESOURCE_STATE_GENERIC_READ,accel=D3D12_RESOURCE_STATE_RAYTRACING_ACCELERATION_STRUCTURE;
ComPtr<ID3D12CommandQueue> queueRT;
ComPtr<ID3D12CommandAllocator> alloc;
ComPtr<ID3D12GraphicsCommandList4> listRT;
ComPtr<ID3D12Fence> fence;
ComPtr<ID3D12RootSignature> root;
ComPtr<ID3D12PipelineState> tracePSO, filterPSO, lightPSO, forwardPSO, capPSO, poolResolvePSO, bubblePSO76, castPSO79;
HANDLE signalDone;
Q done=0;
// A prepared private SRV copy must survive until the next main queue
// submission completes. Bounded to one even if several commits precede draw.
Buf pendingCopy34;
void init(){
 D3D12_COMMAND_QUEUE_DESC q={};
 check(gpu->CreateCommandQueue(&q,IID_PPV_ARGS(&queueRT)));
 check(gpu->CreateCommandAllocator(q.Type,IID_PPV_ARGS(&alloc)));
 check(gpu->CreateCommandList(0,q.Type,alloc.Get(),nullptr,IID_PPV_ARGS(&listRT)));
 check(gpu->CreateFence(0,D3D12_FENCE_FLAG_NONE,IID_PPV_ARGS(&fence)));
 signalDone=CreateEvent(nullptr,FALSE,FALSE,nullptr);
 if(!signalDone)throw runtime_error("no sync");
 D3D12_ROOT_PARAMETER r[7]={};
 r[0].ParameterType=D3D12_ROOT_PARAMETER_TYPE_32BIT_CONSTANTS;
 r[0].Constants={0,0,52}; // 52 constants + five root descriptors + one table = 63 DWORDs
 for(int i=1;i<5;i++){
  r[i].ParameterType=i<3?D3D12_ROOT_PARAMETER_TYPE_SRV:D3D12_ROOT_PARAMETER_TYPE_UAV;
  r[i].Descriptor.ShaderRegister=(i-1)%2;
 }
 r[5].ParameterType=D3D12_ROOT_PARAMETER_TYPE_SRV;
 r[5].Descriptor.ShaderRegister=2;
 // One descriptor table and a static, repeat-addressed 3-D sampler.
 D3D12_DESCRIPTOR_RANGE mineral={D3D12_DESCRIPTOR_RANGE_TYPE_SRV,1,3,0,0};
 r[6].ParameterType=D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE;
 r[6].DescriptorTable={1,&mineral};
 D3D12_STATIC_SAMPLER_DESC tap={};
 tap.Filter=D3D12_FILTER_MIN_MAG_MIP_LINEAR;
 tap.AddressU=tap.AddressV=tap.AddressW=D3D12_TEXTURE_ADDRESS_MODE_WRAP;
 tap.ComparisonFunc=D3D12_COMPARISON_FUNC_ALWAYS;
 tap.MaxAnisotropy=1;tap.MaxLOD=7.f;
 D3D12_ROOT_SIGNATURE_DESC d={7,r,1,&tap,D3D12_ROOT_SIGNATURE_FLAG_NONE};
 ComPtr<ID3DBlob> b,errors;
 check(D3D12SerializeRootSignature(&d,D3D_ROOT_SIGNATURE_VERSION_1,&b,&errors));
 check(gpu->CreateRootSignature(0,b->GetBufferPointer(),b->GetBufferSize(),IID_PPV_ARGS(&root)));
 // A cold driver can spend tens of seconds optimizing each ray query
 // kernel. Bound each successful compilation independently. Restore the
 // usual pipe watchdog before reading any game data.
 D3D12_COMPUTE_PIPELINE_STATE_DESC c={};c.pRootSignature=root.Get();
 auto compile=[&](ID3D12PipelineState** out){
  deadline=awake_ms()+BELOW_PSO_MS;
  check(gpu->CreateComputePipelineState(&c,IID_PPV_ARGS(out)));
  progress();
 };
 c.CS={transport,sizeof(transport)};compile(tracePSO.ReleaseAndGetAddressOf());
 c.CS={direct,sizeof(direct)};compile(lightPSO.ReleaseAndGetAddressOf());
 c.CS={forwardMask,sizeof(forwardMask)};compile(forwardPSO.ReleaseAndGetAddressOf());
 c.CS={poolRays,sizeof(poolRays)};compile(capPSO.ReleaseAndGetAddressOf());
 c.CS={poolResolve,sizeof(poolResolve)};compile(poolResolvePSO.ReleaseAndGetAddressOf());
 c.CS={bubbleRays76,sizeof(bubbleRays76)};compile(bubblePSO76.ReleaseAndGetAddressOf());
 c.CS={castRays79,sizeof(castRays79)};compile(castPSO79.ReleaseAndGetAddressOf());
 c.CS={blur,sizeof(blur)};compile(filterPSO.ReleaseAndGetAddressOf());
}
void flush(){
 check(listRT->Close());ID3D12CommandList* lists[]={listRT.Get()};
 queueRT->ExecuteCommandLists(1,lists);
 check(queueRT->Signal(fence.Get(),++done));
 check(fence->SetEventOnCompletion(done,signalDone));
 if(WaitForSingleObject(signalDone,30000)!=WAIT_OBJECT_0)throw runtime_error("timeout");
 check(gpu->GetDeviceRemovedReason());
 pendingCopy34.Reset();
 check(alloc->Reset());check(listRT->Reset(alloc.Get(),nullptr));
}
Buf buffer(Q size,State state=common,D3D12_HEAP_TYPE heap=D3D12_HEAP_TYPE_DEFAULT){
 D3D12_HEAP_PROPERTIES h={};h.Type=heap;h.CreationNodeMask=h.VisibleNodeMask=1;
 D3D12_RESOURCE_DESC d={};d.Dimension=D3D12_RESOURCE_DIMENSION_BUFFER;d.Layout=D3D12_TEXTURE_LAYOUT_ROW_MAJOR;
 d.Width=size;d.Height=d.DepthOrArraySize=d.MipLevels=d.SampleDesc.Count=1;
 if(state==uav||state==accel)d.Flags=D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS;
 Buf out;check(gpu->CreateCommittedResource(&h,D3D12_HEAP_FLAG_NONE,&d,state,nullptr,IID_PPV_ARGS(&out)));return out;
}
void push(Buf& buf,const void* data,Q size){
 D3D12_RANGE read={0,0};void* p=nullptr;check(buf->Map(0,&read,&p));memcpy(p,data,size);
 D3D12_RANGE wrote={0,size};buf->Unmap(0,&wrote);
}
void barrier(ID3D12Resource* buf=nullptr){
 D3D12_RESOURCE_BARRIER b={};b.Type=D3D12_RESOURCE_BARRIER_TYPE_UAV;b.UAV={buf};listRT->ResourceBarrier(1,&b);
}
void change(Buf& buf,State from,State to){
 D3D12_RESOURCE_BARRIER b={};b.Type=D3D12_RESOURCE_BARRIER_TYPE_TRANSITION;b.Transition={buf.Get(),0,from,to};listRT->ResourceBarrier(1,&b);
}
// V14 borrows the exact 192^3 RGBA8 mip pyramid from the project.
// No loose assets or camera-sized copies. Old clients get a null SRV.
static bool front91=false;
static Buf field91;
static ComPtr<ID3D12DescriptorHeap> down91;
static void upload91(){
 D3D12_DESCRIPTOR_HEAP_DESC heap={};
 heap.Type=D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV;
 heap.NumDescriptors=1;
 heap.Flags=D3D12_DESCRIPTOR_HEAP_FLAG_SHADER_VISIBLE;
 check(gpu->CreateDescriptorHeap(&heap,IID_PPV_ARGS(&down91)));
 constexpr U levels=8;
 constexpr U count=8089012*4;
 if(front91){
  if(readWord()!=count)throw runtime_error("invalid mineral pyramid");
  D3D12_RESOURCE_DESC tex={};
  tex.Dimension=D3D12_RESOURCE_DIMENSION_TEXTURE3D;
  tex.Width=tex.Height=tex.DepthOrArraySize=192;
  tex.Format=DXGI_FORMAT_R8G8B8A8_UNORM;
  tex.MipLevels=levels;tex.SampleDesc.Count=1;
  D3D12_HEAP_PROPERTIES props={};
  props.Type=D3D12_HEAP_TYPE_DEFAULT;props.CreationNodeMask=props.VisibleNodeMask=1;
  check(gpu->CreateCommittedResource(&props,D3D12_HEAP_FLAG_NONE,&tex,D3D12_RESOURCE_STATE_COPY_DEST,
                                      nullptr,IID_PPV_ARGS(&field91)));
  D3D12_PLACED_SUBRESOURCE_FOOTPRINT fp[levels]={};
  Q bytes=0;
  gpu->GetCopyableFootprints(&tex,0,levels,0,fp,nullptr,nullptr,&bytes);
  if(bytes<count||bytes>2*count)throw runtime_error("bad mineral pitch");
  // Godot serializes x, then y, then z at each mip. D3D12 pads
  // rows and subresource boundaries, including the 3 and 1 voxel mips.
  Buf staging=buffer(bytes,read_only,D3D12_HEAP_TYPE_UPLOAD);
  vector<B> block(count);
  stream(block.data(),count);
  D3D12_RANGE none={0,0};void* mem=nullptr;
  check(staging->Map(0,&none,&mem));
  size_t offset=0;
  for(U m=0;m<levels;m++){
   const auto& row=fp[m].Footprint;
   const size_t pitch=size_t(row.Width)*4,n=size_t(row.Height)*row.Depth;
   if(offset+n*pitch>count||row.RowPitch<pitch||fp[m].Offset+(n-1)*row.RowPitch+pitch>bytes)
    throw runtime_error("bad mineral subresource");
   B* dest=static_cast<B*>(mem)+fp[m].Offset;
   if(pitch==row.RowPitch)memcpy(dest,block.data()+offset,pitch*n);
   else for(size_t j=0;j<n;j++)memcpy(dest+j*row.RowPitch,block.data()+offset+j*pitch,pitch);
   offset+=n*pitch;
  }
  D3D12_RANGE written={0,size_t(bytes)};
  staging->Unmap(0,&written);
  if(offset!=count)throw runtime_error("truncated mineral pyramid");
  for(U m=0;m<levels;m++){
   D3D12_TEXTURE_COPY_LOCATION src={},dst={};
   src.pResource=staging.Get();src.Type=D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT;src.PlacedFootprint=fp[m];
   dst.pResource=field91.Get();dst.Type=D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX;dst.SubresourceIndex=m;
   listRT->CopyTextureRegion(&dst,0,0,0,&src,nullptr);
  }
  D3D12_RESOURCE_BARRIER ready={};ready.Type=D3D12_RESOURCE_BARRIER_TYPE_TRANSITION;
  ready.Transition={field91.Get(),D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES,D3D12_RESOURCE_STATE_COPY_DEST,
                     D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE};
  listRT->ResourceBarrier(1,&ready);
  flush();
 }
 D3D12_SHADER_RESOURCE_VIEW_DESC view={};
 view.Format=DXGI_FORMAT_R8G8B8A8_UNORM;
 view.Shader4ComponentMapping=D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING;
 view.ViewDimension=D3D12_SRV_DIMENSION_TEXTURE3D;
 view.Texture3D.MipLevels=front91?levels:1;
 gpu->CreateShaderResourceView(field91.Get(),&view,down91->GetCPUDescriptorHandleForHeapStart());
}
static void bind91(){
 ID3D12DescriptorHeap* sets[]={down91.Get()};
 listRT->SetDescriptorHeaps(1,sets);
 listRT->SetComputeRootDescriptorTable(6,down91->GetGPUDescriptorHandleForHeapStart());
}

Q address(Buf& buf){return buf->GetGPUVirtualAddress();}
struct Vec{
 float x,y,z;
 Vec operator+(Vec b)const{return {x+b.x,y+b.y,z+b.z};}
 Vec operator-(Vec b)const{return {x-b.x,y-b.y,z-b.z};}
 Vec operator*(float k)const{return {x*k,y*k,z*k};}
 float sq()const{return x*x+y*y+z*z;}
 Vec unit()const{return *this*(1.f/sqrtf(max(1.e-15f,sq())));}
};
struct Surface34 {vector<Vec> p,n; vector<U> mineral,chart,horizon,settle,paint,idx;U clusterCount=0,edgeCount=0,arcs=0;};
static bool ultra103=false;
#include "subdivide.h"
static_assert(sizeof(Vec)==12&&sizeof(U)==4);
// This worker is built with /fp:fast. Input validation
// must not assume finite floats. Strip the sign and compare IEEE-754
// encodings, whose order equals magnitude for all finite binary32 values.
static U magnitude(float x){
 U bits;memcpy(&bits,&x,sizeof(bits));return bits&0x7fffffffu;
}
static bool invalid_geometry(Vec p){
 // 0x461c4000 is 10000.0f. Reject values beyond the cave's coordinate
 // envelope and all infinities and NaNs before computing bounds/normals.
 return max({magnitude(p.x),magnitude(p.y),magnitude(p.z)})>=0x461c4000u;
}
struct Cell{
 U nv,nt,base;
 U mask=1; // 1: rock, 2: guide triangles, 4: conservative guide bounds.
 Vec pmin,pmax;
 vector<B> raw;
 Buf bottom;
 vector<Vec> normals;
 vector<U> mineral,chart,paint,tags;
 unique_ptr<Cell> detail;
 U level=0;
 U clusterCount=0,edgeCount=0;
 bool near34=false;
 float distance2(Vec p)const{
  Vec d={clamp(p.x,pmin.x,pmax.x),clamp(p.y,pmin.y,pmax.y),clamp(p.z,pmin.z,pmax.z)};
  return (p-d).sq();
 }
};
struct Camera{
 Vec center;float tanH;
 Vec x;float tanV;
 Vec y;float mode;
 Vec forward;float density;
 Vec emitter;float power;
 Vec spot;float frame;
 Vec fill;float spp;
 Vec flood;float bounce;
 Vec lampRight;float spare; // V4 lamp basis. V5 spare > .5 opts into forward-scattered shadows.
};
static_assert(sizeof(Camera)==144);
vector<Cell> scene;
Buf meta,asScratch,buildInput,instances,top,intermediate,outImage,copyImage;
U W=0,H=0,active=0,visible_tris=0;
U directScale(){return W>=512?3:2;}
bool gripMap=false, painted=false;
// Keep the wire layout shared with the readback allocation. The client
// reads each plane directly into the byte array used for that texture.
static array<Q,4> imagePlanes60(){
 return {8ull*W*H,262144ull,4ull*directScale()*directScale()*W*H,gripMap?65536ull:0ull};
}
Q imageBytes(){Q bytes=0;for(Q n:imagePlanes60())bytes+=n;return bytes;}
// Anonymous pipes preserve bytes, not message boundaries. Align writes to
// the reader to avoid splitting most planes into temporary buffers. Bound
// each request and keep stream's short-write loop and progress watchdog.
static void writeFrame60(void* src,Q bytes){
 constexpr DWORD chunk=20u*1024u*1024u;
 auto data=static_cast<B*>(src);
 for(Q n:imagePlanes60()){
  if(n>bytes)throw runtime_error("frame length");
  if(n)stream(data,n,true,chunk);
  data+=n;bytes-=n;
 }
 if(bytes)stream(data,bytes,true,chunk); // Optional reflection atlas.
}
// Keep the immutable VO7C data. Rebuild each requested level from this
// source, even if the previous level was higher or CUSTOM2/3 changed.
static constexpr U ok34=0x34334b4fu;
static constexpr U goalTriangles34=12000000u;
static U poolStart34=0,poolWords34=0;
static vector<U> horizon34,settle34;
#ifdef BELOW_CPU_TEST
static vector<U> simulated34;
#endif
static void paintFace34(vector<U>& tags,const Vec* p,const U* paint,U a,U b,U d,Vec f){
 // Store a unit face normal for path offsets and an independent
 // interpolated normal for rough shading. Face geometry is shared
 // by direct shadows, grip radiance and all diffuse connections.
 Vec e=p[b]-p[a],v=p[d]-p[a];
 Vec g=Vec{e.y*v.z-e.z*v.y,e.z*v.x-e.x*v.z,e.x*v.y-e.y*v.x}.unit();
 if(g.sq()<.25f)g=f;
 if(g.x*f.x+g.y*f.y+g.z*f.z<0.f)g=g*(-1.f);
 auto oct=[](Vec q){
  float sum=max(1.e-6f,abs(q.x)+abs(q.y)+abs(q.z));
  float x=q.x/sum,y=q.y/sum;
  if(q.z<0.f){float u=x;x=copysignf(1-abs(y),u);y=copysignf(1-abs(u),y);}
  return U(x*127.5f+128.f)|(U(y*127.5f+128.f)<<8);
 };
 tags.push_back(oct(f)|(oct(g)<<16));
 U A=paint[a],B=paint[b],D=paint[d];
 U ctag=0;
 for(U q=0;q<24;q+=8){
  auto square=[&](U w){U z=(w>>q)&255u;return z*z;};
  float rgb=(square(A)+square(B)+square(D))*(1.f/3.f);
  ctag|=U(sqrtf(rgb)+.5f)<<q;
 }
 auto quant=[&](U q,U mask){return (((A>>q)&mask)+((B>>q)&mask)+((D>>q)&mask)+1)/3;};
 tags.push_back(ctag|(quant(24,31)<<24)|(quant(29,7)<<29));
}
static void initializeMeta34(vector<U>& tags){
 const Q length=tags.size()*4ull;
 poolStart34=(U(tags.size())+3u)&~3u;
#ifdef BELOW_CPU_TEST
 simulated34=tags;
 poolWords34=painted?2u*goalTriangles34:0;
 simulated34.resize(poolStart34+poolWords34);
#else
 // A 24-bit painted instance offset addresses 4 words, or 2 triangles.
 // Reserve 12M triangles, with 9.05M on tighter heaps (22k possible pads).
 // If neither allocation fits, retain the original rendering path.
 if(painted){
  for(U tris:{ultra103?20000000u:goalTriangles34,goalTriangles34,9050000u}){
   Q words=Q(poolStart34)+2ull*tris;
   if(words>(1ull<<26))continue;
   try{
    meta=buffer(words*4,D3D12_RESOURCE_STATE_COPY_DEST);
    poolWords34=2*tris;
    break;
   }catch(HRESULT e){if(e!=E_OUTOFMEMORY)throw;}
  }
 }
 if(!meta)meta=buffer(length,D3D12_RESOURCE_STATE_COPY_DEST);
 Buf temp=buffer(length,read_only,D3D12_HEAP_TYPE_UPLOAD);
 push(temp,tags.data(),length);
 listRT->CopyBufferRegion(meta.Get(),0,temp.Get(),0,length);
 change(meta,D3D12_RESOURCE_STATE_COPY_DEST,D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE);
 instances=buffer(64*scene.size(),read_only,D3D12_HEAP_TYPE_UPLOAD);
 flush();
#endif
}
void read_cells(U planes){
 // One legacy, five finite-range or eight scattering RGBA8 projectors. All geometry tags
 // and BLAS material offsets follow the projector in the same SRV.
 vector<U> tags(planes*65536u);stream(tags.data(),tags.size()*4);
 // V6 has a second optical field without forward scattering, and a
 // sampled linear reflectance + roughness field aligned with the cells.
 vector<U> order,paint;
 U cellNumber=0,first=0,alignmentWords34=0,maxInput34=0;
 if(painted){
  if(readWord()!=0x43343252u)throw runtime_error("material signature");
  U nv=readWord(),parts=readWord();
  if(nv==0||nv>16000000u||!parts||parts>22000u)throw runtime_error("surface size");
  order.resize(2*parts);
  stream(order.data(),order.size()*4);
  paint.resize(nv);
  stream(paint.data(),paint.size()*4);
 }
 const U count=readWord();
 if(count!=0x43374f56)throw runtime_error("VO7C");
 tags.reserve(painted?28000000:22000000);
 vector<B> ignore(65536);
 auto skip=[&](size_t bytes){while(bytes){size_t len=min(bytes,ignore.size());stream(ignore.data(),len);bytes-=len;}};
 for(int slab=0;slab<22;++slab){
  U parts=readWord();if(!parts||parts>1000)throw runtime_error("parts");
  for(U j=0;j<parts;j++){
   Cell c={};c.nv=readWord();U ni=readWord();c.nt=ni/3;
   if(!c.nv||!ni||ni%3||ni>12000000||c.nv>2000000||tags.size()-alignmentWords34+(painted?2u:1u)*c.nt>33000000)throw runtime_error("geometry");
   if(painted){
    if(cellNumber>=order.size()/2||order[cellNumber*2]!=c.nv||order[cellNumber*2+1]!=ni
       ||first+c.nv>paint.size())throw runtime_error("unaligned material");
    cellNumber++;
   }
   c.raw.resize(12*c.nv+4*ni);
   auto p=(Vec*)c.raw.data();auto idx=(U*)(p+c.nv);
   vector<Vec> n(c.nv);vector<U> mineral(c.nv); auto minerals=(B*)mineral.data();
   stream(p,12*c.nv);stream(n.data(),12*c.nv);stream(minerals,4*c.nv);
   if(painted){
    c.chart.resize(c.nv);stream(c.chart.data(),4*c.nv);
    c.paint.assign(paint.begin()+first,paint.begin()+first+c.nv);
    maxInput34=max(maxInput34,c.nv);
   }else skip(4*c.nv);
   stream(idx,4*ni);
   c.pmin=c.pmax=*p;
   for(U k=0;k<c.nv;k++){
    if(invalid_geometry(p[k])||invalid_geometry(n[k]))throw runtime_error("cell geometry");
    c.pmin={min(c.pmin.x,p[k].x),min(c.pmin.y,p[k].y),min(c.pmin.z,p[k].z)};
    c.pmax={max(c.pmax.x,p[k].x),max(c.pmax.y,p[k].y),max(c.pmax.z,p[k].z)};
   }
   // Keep the original 33M-word geometry cap, excluding only new padding.
   if(tags.size()&1)tags.push_back(0);
   if(painted&&(tags.size()&2)){tags.resize(tags.size()+2);alignmentWords34+=2;}
   c.base=U(tags.size()/(painted?4:2));
   if(c.base>=1u<<24)throw runtime_error("instance overflow");
   for(U i=0;i<ni;i+=3){
    U a=idx[i],b=idx[i+1],d=idx[i+2];
    if(max({a,b,d})>=c.nv)throw runtime_error("index");
    Vec f=(n[a]+n[b]+n[d]).unit();
    float sum=max(1.e-6f,abs(f.x)+abs(f.y)+abs(f.z));
    float x=f.x/sum,y=f.y/sum;
    if(f.z<0.f){float u=x;x=copysignf(1-abs(y),u);y=copysignf(1-abs(u),y);}
    if(painted){
     paintFace34(tags,p,c.paint.data(),a,b,d,f);
     continue;
    }
    auto mean=[&](int q){return (minerals[4*a+q]+minerals[4*b+q]+minerals[4*d+q])/765.f;};
    // Diffuse transport uses a low-frequency reflectance proxy.
    float wet=mean(1),sand=clamp((f.y-.32f)*1.85f,0.f,1.f)*mean(2);
    float grey=(mean(3)>.5f? .68f+.37f*wet:.52f+.47f*wet)*(.69f+.31f*mean(0));
    Vec color=Vec{.319f,.252f,.145f}*grey*(1-sand)+Vec{.27f,.25f,.218f}*sand;
    auto enc=[](float a){return U(clamp(a*30.f+.5f,0.f,15.f));};
    tags.push_back(U(x*511.5f+512.f)|(U(y*511.5f+512.f)<<10)|(enc(color.x)<<20)|(enc(color.y)<<24)|(enc(color.z)<<28));
   }
   if(painted){first+=c.nv;c.normals=move(n);c.mineral=move(mineral);}
   scene.push_back(move(c));
  }
  U v=readWord(),k=readWord();if(v>3000000||k>24000000)throw runtime_error("physics");
  skip(12*v+4*k);
 }
 if(painted&&(cellNumber!=order.size()/2||first!=paint.size()))throw runtime_error("excess material");
 horizon34.reserve(maxInput34);settle34.reserve(maxInput34);
 initializeMeta34(tags);
}
// Optional one-time command, after the V10 scene and before a frame. The game
// sends the actual drawn meshes in world metres, including bowed spans, arrows,
// steel eyes, and knots. No second geometry source or additional material tags.
void read_linework(){
 if(scene.empty()||scene.back().mask!=1)throw runtime_error("duplicate guide");
 send(0x31524957); // WIR1
 U pieces=readWord();
 if(!pieces||pieces>10000)throw runtime_error("guide pieces");
 vector<D3D12_RAYTRACING_AABB> boxes;
 vector<Vec> pos;
 vector<U> idx;
 for(U piece=0;piece<pieces;piece++){
  U nv=readWord(),ni=readWord(),base=U(pos.size()),start=U(idx.size());
  if(!nv||ni%3||(!ni&&nv%3)||nv>2000000-base||(ni?ni:nv)>12000000-start)
   throw runtime_error("guide geometry");
  pos.resize(base+nv);stream(pos.data()+base,nv*12);
  for(U k=base;k<pos.size();++k)
   if(invalid_geometry(pos[k]))throw runtime_error("guide coordinate");
  idx.resize(start+(ni?ni:nv));
  if(ni)stream(idx.data()+start,ni*4);
  for(U j=start;j<idx.size();j++){
   U k=ni?idx[j]:j-start;
   if(k>=nv)throw runtime_error("guide index");
   idx[j]=base+k;
  }
  // Only a tiny fraction of lamp-to-rock segments can intersect thread.
  // Inflate per-group bounds by the maximum emitter radius, plus 0.1 mm
  // for rounding. A hit is only a broad-phase test, never an occluder.
  for(U j=start;j<idx.size();j+=60){
   Vec lo=pos[idx[j]],hi=lo;
   for(U k=j+1;k<min<size_t>(j+60,idx.size());k++){
    Vec p=pos[idx[k]];
    lo={min(lo.x,p.x),min(lo.y,p.y),min(lo.z,p.z)};
    hi={max(hi.x,p.x),max(hi.y,p.y),max(hi.z,p.z)};
   }
   constexpr float r=.0341f;
   boxes.push_back({lo.x-r,lo.y-r,lo.z-r,hi.x+r,hi.y+r,hi.z+r});
  }
 }
 Cell c={};c.mask=2;c.nv=U(pos.size());c.nt=U(idx.size()/3);
 c.pmin=c.pmax=pos.front();
 for(Vec p:pos){
  c.pmin={min(c.pmin.x,p.x),min(c.pmin.y,p.y),min(c.pmin.z,p.z)};
  c.pmax={max(c.pmax.x,p.x),max(c.pmax.y,p.y),max(c.pmax.z,p.z)};
 }
 c.raw.resize(c.nv*12+idx.size()*4);
 memcpy(c.raw.data(),pos.data(),c.nv*12);memcpy(c.raw.data()+c.nv*12,idx.data(),idx.size()*4);
 Cell bounds={};bounds.mask=4;bounds.nv=U(boxes.size());
 bounds.pmin=c.pmin;bounds.pmax=c.pmax;
 bounds.raw.resize(boxes.size()*sizeof(boxes[0]));
 memcpy(bounds.raw.data(),boxes.data(),bounds.raw.size());
 scene.push_back(move(bounds));
 scene.push_back(move(c));
#ifndef BELOW_CPU_TEST
 instances=buffer(64*scene.size(),read_only,D3D12_HEAP_TYPE_UPLOAD);
#endif
 send(scene.back().nt);
}
bool build(Buf& dest,D3D12_BUILD_RAYTRACING_ACCELERATION_STRUCTURE_INPUTS in,bool optional=false){
 D3D12_RAYTRACING_ACCELERATION_STRUCTURE_PREBUILD_INFO memory={};
 gpu->GetRaytracingAccelerationStructurePrebuildInfo(&in,&memory);
 if(!memory.ResultDataMaxSizeInBytes){if(optional)return false;throw runtime_error("bad geometry");}
 try{
 if(!dest||dest->GetDesc().Width<memory.ResultDataMaxSizeInBytes)dest=buffer(memory.ResultDataMaxSizeInBytes,accel);
 if(!asScratch||asScratch->GetDesc().Width<memory.ScratchDataSizeInBytes)asScratch=buffer(memory.ScratchDataSizeInBytes,uav);
 }catch(HRESULT e){if(optional&&e==E_OUTOFMEMORY)return false;throw;}
 D3D12_BUILD_RAYTRACING_ACCELERATION_STRUCTURE_DESC d={};d.Inputs=in;
 d.DestAccelerationStructureData=address(dest);d.ScratchAccelerationStructureData=address(asScratch);
 listRT->BuildRaytracingAccelerationStructure(&d,0,nullptr);barrier();flush();return true;
}
static bool buildBottom34(Cell& c){
 try{
  if(!buildInput||buildInput->GetDesc().Width<c.raw.size())buildInput=buffer(c.raw.size(),read_only,D3D12_HEAP_TYPE_UPLOAD);
  push(buildInput,c.raw.data(),c.raw.size());
 }catch(HRESULT e){if(c.level&&e==E_OUTOFMEMORY)return false;throw;}
  D3D12_RAYTRACING_GEOMETRY_DESC g={};
  if(c.mask==4){
   g.Type=D3D12_RAYTRACING_GEOMETRY_TYPE_PROCEDURAL_PRIMITIVE_AABBS;
   g.AABBs.AABBCount=c.nv;
   g.AABBs.AABBs={address(buildInput),sizeof(D3D12_RAYTRACING_AABB)};
  }else{
  g.Type=D3D12_RAYTRACING_GEOMETRY_TYPE_TRIANGLES;g.Flags=D3D12_RAYTRACING_GEOMETRY_FLAG_OPAQUE;
  auto& mesh=g.Triangles;mesh.VertexFormat=DXGI_FORMAT_R32G32B32_FLOAT;mesh.IndexFormat=DXGI_FORMAT_R32_UINT;
  mesh.VertexCount=c.nv;mesh.IndexCount=c.nt*3;mesh.VertexBuffer={address(buildInput),12};mesh.IndexBuffer=address(buildInput)+c.nv*12;
  }
  D3D12_BUILD_RAYTRACING_ACCELERATION_STRUCTURE_INPUTS in={};
  in.Type=D3D12_RAYTRACING_ACCELERATION_STRUCTURE_TYPE_BOTTOM_LEVEL;in.NumDescs=1;in.pGeometryDescs=&g;
  in.Flags=D3D12_RAYTRACING_ACCELERATION_STRUCTURE_BUILD_FLAG_PREFER_FAST_TRACE;
  return build(c.bottom,in,c.level!=0);
}
#include "virtual35.h"
#include "detail34.h"
#include "background34.h"
#include "prefetch34.h"
// The incoming power slot is redundant in all protocol versions.
// Decode it before main replaces it with the protocol's shader value.
// The viewer sends a state per frame (not a toggle), including replay.
static bool wireVisible47(const Camera& cam){return cam.power!=-1.f;}
struct GuideState47{
 bool visible=true;
 bool set(bool next){
  bool changed=visible!=next;
  visible=next;
  return changed;
 }
 bool accepts(U mask)const{return visible||(mask!=2&&mask!=4);}
};
void prepare(Vec center,bool showGuide=true){
 static GuideState47 guide;
 bool dirty=guide.set(showGuide)||!top;
 for(auto& original:scene){
  Cell& c=original.detail?*original.detail:original;
  bool nearNow=c.distance2(center)<=(c.near34?14.f*14.f:12.f*12.f);
  if(nearNow!=c.near34){c.near34=nearNow;dirty=true;}
  // Only dynamically requested BLAS stay resident until an explicit
  // downgrade. Do not silently change the accepted raster geometry.
  if(!c.level&&!c.near34&&c.bottom)c.bottom.Reset();
 }
 for(auto& original:scene){
  Cell& c=original.detail?*original.detail:original;
  // A hidden guide needs no first BLAS build. Existing nearby BLAS
  // survive toggles, just like the rock cells. Keep the CPU mesh.
  if(!c.near34||c.bottom||!guide.accepts(c.mask))continue;
  dirty=true;buildBottom34(c);
 }
 if(!dirty)return;
 vector<D3D12_RAYTRACING_INSTANCE_DESC> desc;visible_tris=0;
 for(auto& source:scene){
  Cell& c=source.detail?*source.detail:source;
  // Drop both the triangles and broad-phase bounds from the shared
  // TLAS, so camera shadows, GI, fog and cap reflections stay in sync.
  if(!c.bottom||!c.near34||!guide.accepts(c.mask))continue;
  D3D12_RAYTRACING_INSTANCE_DESC a={};a.Transform[0][0]=a.Transform[1][1]=a.Transform[2][2]=1;
  a.InstanceMask=c.mask;a.InstanceID=c.base;a.AccelerationStructure=address(c.bottom);
  desc.push_back(a);visible_tris+=c.nt;
 }
 if(desc.empty())throw runtime_error("outside mesh");
 active=U(desc.size());push(instances,desc.data(),desc.size()*64);
 D3D12_BUILD_RAYTRACING_ACCELERATION_STRUCTURE_INPUTS in={};
 in.Type=D3D12_RAYTRACING_ACCELERATION_STRUCTURE_TYPE_TOP_LEVEL;in.NumDescs=active;in.InstanceDescs=address(instances);
 build(top,in);
}
struct WaterTile38 {Vec p;float side;};
static_assert(sizeof(WaterTile38)==16);
static WaterTile38 caps38[16];
static Buf masks38;
static U nMasks38=0,indices38[16];
static bool bounceLamp38=true;
static U capCount38=0;
static float capTime38=0;
struct Ripples75 {float packet[2][4];};
static Ripples75 events75[16]={};
// The camera atlas and the lamp list have different visibility.
struct Reflector79 { WaterTile38 tile; U id; float weight; Ripples75 events; };
static_assert(sizeof(Reflector79)==56);
static Reflector79 reflectors79[32];
static bool rim79=false;
static U count79=0;
static float clock79=0.f;
static bool dry51=false;
static bool distinct53=false,normal54=false,separateAir88=false,rock89=false;
static U capGroups53(){return W>=512?14:(distinct53?9:6);}
static Q tileBytes38(){U side=8*capGroups53();if(distinct53&&W>=512)side*=2;return Q(side)*side*(separateAir88?32:normal54?24:dry51?16:8);}
// Optional bubble-centred incident radiance, packed after all water tiles.
// Each probe reuses the camera origin and at most one existing cap slot.
struct Probe76 {Vec p;float slot;};
static_assert(sizeof(Probe76)==16);
static constexpr U maxProbes76=32;
static Probe76 probes76[maxProbes76];
static U probeCount76=0;
static U probeWidth76(){return W>=512?96u:64u;}
static Q probeBytes76(){U w=probeWidth76();return Q(w)*(w/2)*8;}
static Q probeStart76(){return imageBytes()+capCount38*tileBytes38();}
static Q frameBytes76(){return probeStart76()+probeCount76*probeBytes76();}
void render(Camera& cam,bool showGuide=true){
 prepare(cam.center,showGuide);
 listRT->SetComputeRootSignature(root.Get());
 bind91();
 listRT->SetComputeRoot32BitConstants(0,36,&cam,0);
 listRT->SetComputeRootShaderResourceView(1,address(top));listRT->SetComputeRootShaderResourceView(2,address(meta));
 listRT->SetComputeRootUnorderedAccessView(3,address(intermediate));listRT->SetComputeRootUnorderedAccessView(4,address(outImage));
 listRT->SetPipelineState(tracePSO.Get());listRT->Dispatch(W/8,H/8,1);barrier(intermediate.Get());
 // Accumulate only irradiance, before filterGI consumes the primary
 // buffer and before that workspace is reused for forward scatter.
 if(count79 && bounceLamp38 && normal54 && cam.mode<2.f){
  listRT->SetPipelineState(castPSO79.Get());
  listRT->SetComputeRootShaderResourceView(5,address(masks38));
  for(U j=0;j<count79;j++){
   const auto& x=reflectors79[j];
   const float info[4]={float(nMasks38*36864u),clock79,float(x.id),x.weight};
   listRT->SetComputeRoot32BitConstants(0,4,&x.tile,36);
   listRT->SetComputeRoot32BitConstants(0,4,info,40);
   listRT->SetComputeRoot32BitConstants(0,8,&x.events,44);
   listRT->Dispatch(W/8,H/8,1);barrier(intermediate.Get());
  }
 }
 listRT->SetPipelineState(filterPSO.Get());listRT->Dispatch(W/8,H/8,1);
 // V5 optional scattered transfer. Reuse raw only after filterGI.
 bool forward=gripMap&&cam.spare>.5f&&cam.mode<2.f;
 if(forward)barrier(intermediate.Get());
 listRT->SetPipelineState(lightPSO.Get());listRT->Dispatch((W*directScale()+15)/16,H*directScale()/8,1);
 if(forward){
  barrier();
  listRT->SetPipelineState(forwardPSO.Get());listRT->Dispatch((W*directScale()+15)/16,H*directScale()/8,1);
 }
 if(capCount38){
  // Reuse the GI / forward scatter workspace only after all reads.
  if(dry51)barrier(intermediate.Get());
  // Disjoint writes in the tail of outImage. Keep all V6 regions intact.
  listRT->SetComputeRootShaderResourceView(5,address(masks38));
  listRT->SetPipelineState(capPSO.Get());
  const U groups=capGroups53();
  for(U i=0;i<capCount38;i++){
   float info[4]={float(i),capTime38,float(indices38[i]),(rock89?60.f:separateAir88?28.f:normal54?12.f:distinct53?4.f:0.f)+(dry51?2.f:0.f)+(bounceLamp38?1.f:0.f)};
   listRT->SetComputeRoot32BitConstants(0,4,&caps38[i],36);
   listRT->SetComputeRoot32BitConstants(0,4,info,40);
   listRT->SetComputeRoot32BitConstants(0,8,&events75[i],44);
   listRT->Dispatch(groups,groups,1);
  }
  if(dry51){
   barrier();
   listRT->SetPipelineState(poolResolvePSO.Get());
   listRT->Dispatch(groups,groups,capCount38);
  }
 }
 if(probeCount76){
  const WaterTile38 noTile={};
  const Ripples75 noWaves={};
  const U w=probeWidth76();
  barrier();
  listRT->SetComputeRootShaderResourceView(5,address(masks38));
  listRT->SetPipelineState(bubblePSO76.Get());
  for(U j=0;j<probeCount76;j++){
   const auto& probe=probes76[j];
   const int slot=int(probe.slot);
   const bool valid=slot>=0;
   // Absolute uint2 index, exact in binary32 for the largest allowed frame.
   const Q base=(probeStart76()+j*probeBytes76())/8u;
   const float info[4]={float(base),valid?capTime38:0.f,valid?float(indices38[slot]):0.f,valid?1.f:0.f};
   listRT->SetComputeRoot32BitConstants(0,3,&probe.p,0);
   listRT->SetComputeRoot32BitConstants(0,4,valid?&caps38[slot]:&noTile,36);
   listRT->SetComputeRoot32BitConstants(0,4,info,40);
   listRT->SetComputeRoot32BitConstants(0,8,valid?&events75[slot]:&noWaves,44);
   listRT->Dispatch(w/8,w/16,1);
  }
 }
 change(outImage,uav,D3D12_RESOURCE_STATE_COPY_SOURCE);listRT->CopyBufferRegion(copyImage.Get(),0,outImage.Get(),0,frameBytes76());
 change(outImage,D3D12_RESOURCE_STATE_COPY_SOURCE,uav);flush();
}
#ifndef BELOW_CPU_TEST
int main(int argc,char** argv){
 ultra103=argc==2&&!strcmp(argv[1],"--ultra");
 Watchdog guard;
 if(!guard.worker)return 6;
 progress();
 try{
  select_device();init();
  W=readWord();H=readWord();
  // V2 multiplexes two half-float shadow fields into the old R32 allocation.
  const bool paired=(W&0x80000000u)!=0;
  // V3 negotiates inverse-range profiles only in paired visibility mode.
  // Retain V1 and V2 packet lengths and triangle indices.
  const bool finite_lamp=paired&&(W&0x40000000u);
  // V4 includes eight transmitted distributions and the physical window basis.
  const bool underwater=finite_lamp&&(W&0x20000000u);
  // V5 appends a 128 x 64 equal-solid-angle RGBA16F return at the grip.
  // Keep the camera packet and first three image regions identical to V4.
  gripMap=underwater&&(W&0x10000000u);
  painted=gripMap&&(W&0x08000000u);
  const bool pools38=painted&&(W&0x04000000u);
  dry51=pools38&&(W&0x02000000u);
  // V10 keeps each film subray in its own texel in the paired atlas.
  distinct53=dry51&&(W&0x01000000u);
  // V11 returns a signed, per-ray world normal and the water-only
  // luminance as a third half-float surface. Retain the V10 layout.
  normal54=distinct53&&(W&0x00800000u);
  // V12 adds a fourth plane for the lamp return scattered before the
 // ray enters air. Match only the negotiated stride. V11 is unchanged.
 separateAir88=normal54&&(W&0x00400000u);
 // V13 preserves the four-plane byte count and negotiates octahedral
 // receiver normals and per-light diffuse fractions on the dry return.
 rock89=separateAir88&&(W&0x00200000u);
 // V14 retains V13 water payloads. A painted survey without water
 // tiles can also negotiate the material field, after the V6 header.
 front91=painted&&(rock89||!pools38)&&(W&0x00100000u);
 if(front91)W&=~0x00100000u;
 W&=rock89?0x001fffffu:separateAir88?0x003fffffu:normal54?0x007fffffu:distinct53?0x00ffffffu:dry51?0x01ffffffu:pools38?0x03ffffffu:painted?0x07ffffffu:gripMap?0x0fffffffu:underwater?0x1fffffffu:(finite_lamp?0x3fffffffu:0x7fffffffu);
  if(W<16||H<16||W*H<8192||W%8||H%8||W>1600||H>900)return 2;
  const Q allocation38=imageBytes()+(pools38?16*tileBytes38():0)+(normal54?maxProbes76*probeBytes76():0);
  const Q slots52=dry51?16ull*64*capGroups53()*capGroups53():0ull;
  intermediate=buffer(32*max<Q>(slots52,Q(W)*H*(gripMap?directScale()*directScale():1)),uav);outImage=buffer(allocation38,uav);
  copyImage=buffer(allocation38,D3D12_RESOURCE_STATE_COPY_DEST,D3D12_HEAP_TYPE_READBACK);
  send(front91?0x454b4f:rock89?0x444b4f:separateAir88?0x434b4f:normal54?0x424b4f:distinct53?0x414b4f:dry51?0x394b4f:pools38?0x384b4f:painted?0x364b4f:gripMap?0x354b4f:underwater?0x344b4f:(finite_lamp?0x334b4f:(paired?0x324b4f:0x314b4f)));
  if(pools38){
   nMasks38=readWord();
   const bool envelope58=(nMasks38&0x80000000u)!=0;
   rim79=(nMasks38&0x40000000u)!=0;
   nMasks38&=0x3fffffffu;
   if(rim79 && (nMasks38!=160u||!envelope58||!normal54))return 3;
   if(!nMasks38||nMasks38>512)return 3;
   // Each resident tile begins with R8 aperture coverage, then UNORM16
   // amplitude coefficients. Versioned legacy input has an unbounded sheet.
   constexpr U area58=96u*96u;
   vector<B> outlines(nMasks38*area58);
   stream(outlines.data(),outlines.size());
   vector<B> sheets58(nMasks38*area58*4u,255);
   for(U k=0;k<nMasks38;++k){
    B* tile58=sheets58.data()+4u*k*area58;
    memcpy(tile58,outlines.data()+k*area58,area58);
    if(envelope58)stream(tile58+area58,area58*2u);
    // Dilate the actual aperture. Include the four subrays, bilinear
    // reconstruction and the neighbour stencil of the GI resolve.
    // Keep legacy tiles and any unrecognised layout conservative.
    if(envelope58){
     B* hull=tile58+3u*area58;
     memset(hull,0,area58);
     for(int y=0;y<96;y++)for(int x=0;x<96;x++)if(tile58[96*y+x]){
      const int lo=x>6?x-6:0,hi=x<89?x+6:95;
      for(int v=y-6;v<=y+6;v++)if((unsigned)v<96)
       memset(hull+96*v+lo,255,hi+1-lo);
     }
    }
   }
   if(rim79){
    // 16 x 10 tiles, each 512^2 packed unsigned distance samples.
    const size_t start=sheets58.size();
    constexpr U bytes=8192u*5120u;
    sheets58.resize(start+bytes);
    stream(sheets58.data()+start,bytes);
   }
   masks38=buffer(sheets58.size(),read_only,D3D12_HEAP_TYPE_UPLOAD);
   push(masks38,sheets58.data(),sheets58.size());
  }
  upload91();
  read_cells(painted?16u:underwater?8u:(finite_lamp?5u:1u));send(U(scene.size()));
  Prefetch34 pending;
  for(;;){
   deadline=0; // The first byte of the next command rearms the timer in stream().
   U command=readWord();
   if(command==2){read_linework();continue;}
   if(painted&&command==8&&!pending.busy){VGeo35::library.update_view();continue;}
   if(painted&&command==9&&!pending.busy){VGeo35::library.stats();continue;}
   if(painted&&command==3){readDetail34();continue;}
   if(painted&&command==4){stats34();continue;}
   if(pending.dispatch(command))continue;
   if(command!=1)break;
   Camera c={};stream(&c,underwater?sizeof(c):128u);
   U packet[36];memcpy(packet,&c,sizeof(packet));
   for(U bits:packet)if((bits&0x7fffffffu)>=0x7f800000u)return 3;
   // Width and height are recovered from the frame and sample fields.
   c.frame=float(W*1024+U(clamp(c.frame,0.f,1023.f)));
   c.spp=float(H*256+U(clamp(c.spp,1.f,96.f)));
   c.bounce=clamp(c.bounce,1.f,painted?4.f:3.f);
   const bool showGuide=wireVisible47(c);
   // The intensity in the renderer is fully specified by mode.
   c.power=front91?6.f:painted?5.f:gripMap?4.f:underwater?3.f:(finite_lamp?2.f:(paired?1.f:0.f));
   if(underwater){
    if(invalid_geometry(c.lampRight)||invalid_geometry(c.spot))return 3;
    float alignment=c.lampRight.x*c.spot.x+c.lampRight.y*c.spot.y+c.lampRight.z*c.spot.z;
    if(abs(c.lampRight.sq()-1.f)>.005f || abs(c.spot.sq()-1.f)>.005f || abs(alignment)>.005f)return 3;
   }
   probeCount76=0;count79=0;
   if(pools38){
    capCount38=readWord();
    bounceLamp38=(capCount38&0x80000000u)==0;
    const bool waves75=(capCount38&0x40000000u)!=0;
    const bool local76=(capCount38&0x20000000u)!=0;
    if(local76&&!normal54)return 3;
    const bool reflect79=(capCount38&0x10000000u)!=0;
    if(reflect79&&(!normal54||!rim79))return 3;
    capCount38&=0x0fffffffu;
    if(capCount38>16)return 3;
    if(capCount38){
     stream(&capTime38,4);
     if(magnitude(capTime38)>=0x7f800000u)return 3;
     stream(caps38,capCount38*sizeof(WaterTile38));
     stream(indices38,capCount38*sizeof(U));
     // Older recordings and dry frames have no appended events.
     if(waves75)stream(events75,capCount38*sizeof(Ripples75));
     else memset(events75,0,sizeof(events75));
     for(U j=0;j<capCount38;j++){
      for(auto& pulse:events75[j].packet){
       for(float q:pulse)if(magnitude(q)>=0x7f800000u)return 3;
       if(pulse[3]<0.f || pulse[3]>.003f || pulse[2]<0.f || pulse[2]>1.21f)return 3;
       if(pulse[3]>0.f && (abs(pulse[0]-caps38[j].p.x)>5.f || abs(pulse[1]-caps38[j].p.z)>5.f))return 3;
      }
     }
     for(U j=0;j<capCount38;j++){
      auto& tile=caps38[j];
      if(indices38[j]>=nMasks38||invalid_geometry(tile.p)||magnitude(tile.side)>0x41000000u||tile.side<.005f)return 3;
     }
    }
    if(reflect79){
     count79=readWord();
     if(!count79||count79>32u)return 3;
     stream(&clock79,4);
     if(magnitude(clock79)>=0x7f800000u)return 3;
     stream(reflectors79,count79*sizeof(Reflector79));
     for(U j=0;j<count79;j++){
      const auto& x=reflectors79[j];
      const auto& t=x.tile;
      if(x.id>=nMasks38||invalid_geometry(t.p)||magnitude(t.side)>0x41000000u||t.side<.005f)return 3;
      if(magnitude(x.weight)>0x3f800000u||x.weight<0.f)return 3;
      for(const auto& pulse:x.events.packet){
       for(float q:pulse)if(magnitude(q)>=0x7f800000u)return 3;
       if(pulse[3]<0.f||pulse[3]>.003f||pulse[2]<0.f||pulse[2]>1.21f)return 3;
       if(pulse[3]>0.f&&(abs(pulse[0]-t.p.x)>5.f||abs(pulse[1]-t.p.z)>5.f))return 3;
      }
     }
    }
    // This extension is present even when the current frame has no tiles.
    if(local76){
     probeCount76=readWord();
     if(probeCount76>maxProbes76)return 3;
     if(probeCount76)stream(probes76,probeCount76*sizeof(Probe76));
     for(U j=0;j<probeCount76;j++){
      const auto& probe=probes76[j];
      const Vec p=probe.p;
      if(max({magnitude(p.x),magnitude(p.y),magnitude(p.z),magnitude(probe.slot)})>=0x7f800000u)return 3;
      if((p-c.center).sq()>100.f)return 3;
      if(probe.slot!=-1.f && (probe.slot<0.f || probe.slot>=float(capCount38) || floorf(probe.slot)!=probe.slot))return 3;
     }
    }
   }
   render(c,showGuide);void* data=nullptr;D3D12_RANGE read={0,frameBytes76()};
   check(copyImage->Map(0,&read,&data));send(visible_tris);send(active);
   writeFrame60(data,read.End);D3D12_RANGE wrote={};copyImage->Unmap(0,&wrote);
  }
  CloseHandle(signalDone);return 0;
 }catch(HRESULT code){try{send(0);send(U(code));}catch(...){}return 4;}
 catch(...){return 5;}
}



#endif
