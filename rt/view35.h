#pragma once
#include <algorithm>
#include <cmath>
#include <vector>

// Include after VGeo35::Cluster and VGeo35::View. All distances in metres.
// The returned IDs and previous must be in ascending cluster order.
namespace VGeo35 {
inline std::vector<U> select35(const std::vector<Cluster>& groups,const View& view,
                               const std::vector<U>& previous,U budget){
 struct Choice { float priority; U id; };
 std::vector<U> ids;
 if(!budget||groups.empty()||!view.width||!view.height||
    !(view.focus>0.f)||!std::isfinite(view.focus))return ids;
 auto ramp=[](float x){
  x=std::clamp(x,0.f,1.f);
  return x*x*(3.f-2.f*x);
 };
 const float fx=view.front.x,fy=view.front.y,fz=view.front.z;
 const float length=std::sqrt(fx*fx+fy*fy+fz*fz);
 if(!(length>1.e-6f)||!std::isfinite(length))return ids;
 const float inv=1.f/length;
 // Roll is unknown. The cone circumscribing all four screen corners
 // conservatively contains the rectangular frustum at any roll angle.
 const float w=float(view.width),h=float(view.height);
 const float halfDiag=.5f*std::sqrt(w*w+h*h);
 const float scale=1.f/std::sqrt(view.focus*view.focus+halfDiag*halfDiag);
 const float cosine=view.focus*scale,sine=halfDiag*scale;
 std::vector<Choice> eligible;
 eligible.reserve((std::min)(groups.size(),std::size_t(512)));
 std::size_t old=0;
 for(std::size_t k=0;k<groups.size();k++){
  const Cluster& c=groups[k];
  if(!c.count||c.count>budget||!(c.error>0.f)||!(c.radius>=0.f)||
     !std::isfinite(c.error)||!std::isfinite(c.radius))continue;
  const float x=c.x-view.pos.x,y=c.y-view.pos.y,z=c.z-view.pos.z;
  const float axial=(x*fx+y*fy+z*fz)*inv;
  const float d2=x*x+y*y+z*z;
  if(!std::isfinite(d2)||!std::isfinite(axial))continue;
  const float r=c.radius;
  if(axial+r<=0.f)continue;
  while(old<previous.size()&&previous[old]<k)++old;
  const bool retained=old<previous.size()&&previous[old]==k;
  const float d=std::sqrt(d2);
  const float lateral=std::sqrt((std::max)(0.f,d2-axial*axial));
  // Signed distance to the cone wall, including the whole bounding sphere.
  // Keep recently visible clusters in a wider exit band. The new-entry
  // band stays narrow so a pan does not decode both sides speculatively.
  const float outside=lateral*cosine-axial*sine-r;
  const float guard=.035f+(retained?.38f:.20f)*d;
  if(outside>=guard)continue;
  const float coverage=1.f-ramp(outside/guard);
  // Approximate the projected chord at the near side of the cluster.
  // Bound the off-axis amplification for spheres grazing the camera plane.
  const float range=(std::max)(0.f,d-r);
  const float depth=(std::max)({.12f,axial-r,.68f*range});
  const float pixels=view.focus*c.error/depth;
  // Use a camera-aligned light proxy only for ranking. Keep peripheral
  // detail even where lamp direction and gaze temporarily diverge.
  const float nearLight=1.f-ramp((range-.45f)/2.35f);
  const float central=ramp((axial/(std::max)(d,.001f)-.55f)/.40f);
  const float gain=.86f+.18f*central+nearLight*(.28f+.36f*central);
  // Schmitt hysteresis both at the subpixel threshold and at a full budget.
  const float score=pixels*coverage*gain*(retained?1.32f:1.f);
  if(score>=.30f)eligible.push_back({score,U(k)});
 }
 std::sort(eligible.begin(),eligible.end(),[](const Choice& a,const Choice& b){
  return a.priority==b.priority?a.id<b.id:a.priority>b.priority;
 });
 ids.reserve((std::min)(eligible.size(),std::size_t(budget)));
 for(const Choice& pick:eligible){
  const U cost=groups[pick.id].count;
  if(cost>budget)continue;
  ids.push_back(pick.id);
  budget-=cost;
  if(!budget)break;
 }
 std::sort(ids.begin(),ids.end());
 return ids;
}
} // namespace VGeo35
