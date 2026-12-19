// Used only by the single prefetch thread. No references to the scene,
// main command list/allocator, global staging, live material SRV or TLAS.
// The main thread does not read the result until the private queue has
// signaled its fence AND the CPU publishes Prefetch34::ready.
#ifndef BELOW_CPU_TEST
struct Background34{
 ComPtr<ID3D12CommandQueue> queue;
 ComPtr<ID3D12CommandAllocator> allocator;
 ComPtr<ID3D12GraphicsCommandList4> commands;
 ComPtr<ID3D12Fence> completed;
 HANDLE eventHandle=nullptr;
 Buf upload,geometry,scratch;
 // Keep submitted resources alive if a driver fails to signal its fence.
 Buf activeBottom,activeTags;
 Q serial=0;
 bool initialized=false,poisoned=false;
 ~Background34(){
  if(eventHandle)CloseHandle(eventHandle);
 }
 void init(){
  D3D12_COMMAND_QUEUE_DESC q={};
  q.Type=D3D12_COMMAND_LIST_TYPE_COMPUTE;
  q.Priority=D3D12_COMMAND_QUEUE_PRIORITY_NORMAL;
  check(gpu->CreateCommandQueue(&q,IID_PPV_ARGS(&queue)));
  check(gpu->CreateCommandAllocator(q.Type,IID_PPV_ARGS(&allocator)));
  check(gpu->CreateCommandList1(0,q.Type,D3D12_COMMAND_LIST_FLAG_NONE,IID_PPV_ARGS(&commands)));
  check(gpu->CreateFence(0,D3D12_FENCE_FLAG_NONE,IID_PPV_ARGS(&completed)));
  eventHandle=CreateEvent(nullptr,FALSE,FALSE,nullptr);
  if(!eventHandle)throw runtime_error("prefetch event");
  initialized=true;
 }
 bool prepare(Cell& c,Buf& resultTags){
  if(poisoned)return false;
  if(!initialized)init();
  const Q vb=c.raw.size(),tb=c.tags.size()*4ull;
  if(!vb||!tb||vb!=12ull*(c.nv+c.nt))return false;
  if(!upload||upload->GetDesc().Width<vb+tb)
   upload=buffer(vb+tb,read_only,D3D12_HEAP_TYPE_UPLOAD);
  if(!geometry||geometry->GetDesc().Width<vb)
   geometry=buffer(vb,common);
  D3D12_RANGE empty{0,0},written{0,vb+tb};void* dst=nullptr;
  check(upload->Map(0,&empty,&dst));
  memcpy(dst,c.raw.data(),vb);memcpy((B*)dst+vb,c.tags.data(),tb);
  upload->Unmap(0,&written);

  D3D12_RAYTRACING_GEOMETRY_DESC geo={};
  geo.Type=D3D12_RAYTRACING_GEOMETRY_TYPE_TRIANGLES;
  geo.Flags=D3D12_RAYTRACING_GEOMETRY_FLAG_OPAQUE;
  auto& mesh=geo.Triangles;
  mesh.VertexFormat=DXGI_FORMAT_R32G32B32_FLOAT;
  mesh.IndexFormat=DXGI_FORMAT_R32_UINT;
  mesh.VertexCount=c.nv;mesh.IndexCount=3*c.nt;
  mesh.VertexBuffer={address(geometry),12};
  mesh.IndexBuffer=address(geometry)+12ull*c.nv;
  D3D12_BUILD_RAYTRACING_ACCELERATION_STRUCTURE_DESC desc={};
  auto& in=desc.Inputs;
  in.Type=D3D12_RAYTRACING_ACCELERATION_STRUCTURE_TYPE_BOTTOM_LEVEL;
  in.NumDescs=1;in.pGeometryDescs=&geo;
  // Interactive replacement only. The synchronous/offline path retains
  // its original PREFER_FAST_TRACE, geometry, tag packing and upload.
  in.Flags=D3D12_RAYTRACING_ACCELERATION_STRUCTURE_BUILD_FLAG_PREFER_FAST_BUILD;
  D3D12_RAYTRACING_ACCELERATION_STRUCTURE_PREBUILD_INFO sizes={};
  gpu->GetRaytracingAccelerationStructurePrebuildInfo(&in,&sizes);
  if(!sizes.ResultDataMaxSizeInBytes||!sizes.ScratchDataSizeInBytes)return false;
  if(!scratch||scratch->GetDesc().Width<sizes.ScratchDataSizeInBytes)
   scratch=buffer(sizes.ScratchDataSizeInBytes,uav);
  Buf bottom=buffer(sizes.ResultDataMaxSizeInBytes,accel);
  Buf tags=buffer(tb,common);
  desc.DestAccelerationStructureData=address(bottom);
  desc.ScratchAccelerationStructureData=address(scratch);
  check(allocator->Reset());
  check(commands->Reset(allocator.Get(),nullptr));
  // COMMON buffers promote on copy and decay after the private queue
  // finishes. Only geometry needs an explicit barrier within this list.
  commands->CopyBufferRegion(geometry.Get(),0,upload.Get(),0,vb);
  commands->CopyBufferRegion(tags.Get(),0,upload.Get(),vb,tb);
  D3D12_RESOURCE_BARRIER transition={};
  transition.Type=D3D12_RESOURCE_BARRIER_TYPE_TRANSITION;
  transition.Transition={geometry.Get(),0,D3D12_RESOURCE_STATE_COPY_DEST,
                         D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE};
  commands->ResourceBarrier(1,&transition);
  commands->BuildRaytracingAccelerationStructure(&desc,0,nullptr);
  D3D12_RESOURCE_BARRIER u={};u.Type=D3D12_RESOURCE_BARRIER_TYPE_UAV;
  commands->ResourceBarrier(1,&u);
  check(commands->Close());
  ID3D12CommandList* list[]={commands.Get()};
  activeBottom=move(bottom);activeTags=move(tags);
  poisoned=true;
  queue->ExecuteCommandLists(1,list);
  check(queue->Signal(completed.Get(),++serial));
  check(completed->SetEventOnCompletion(serial,eventHandle));
  if(WaitForSingleObject(eventHandle,30000)!=WAIT_OBJECT_0)return false;
  check(gpu->GetDeviceRemovedReason());
  if(completed->GetCompletedValue()!=serial)return false;
  c.bottom=move(activeBottom);resultTags=move(activeTags);
  poisoned=false;
  return true;
 }
};
#endif
