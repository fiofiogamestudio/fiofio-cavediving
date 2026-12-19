// Shader Model 6.5, DirectX Raytracing Tier 1.1 inline traversal.
// Primary visibility locates the receiving patch in the unwarped viewport.
// Sample indirect diffuse irradiance divided by pi, including explicit
// connections to the lamp and video light at every secondary intersection.
cbuffer View : register(b0) {
 float3 eye;float tanH;
 float3 right;float tanV;
 float3 up;float mode;
 float3 front;float haze;
 float3 bulb;float paired;
 float3 aim;float timeCode;
 float3 lamp2;float sampleCode;
 float3 axis2;float bounces;
 float3 lampRight;float spare;
 float4 capPlane;float4 capInfo;
 float4 first75;float4 second75;
};
RaytracingAccelerationStructure world : register(t0);
StructuredBuffer<uint> materials : register(t1);
struct Result {float3 E;float z;float3 N;float range;};
RWStructuredBuffer<Result> raw : register(u0);
RWStructuredBuffer<uint2> image : register(u1);
uint2 dimensions(){return uint2(uint(timeCode)>>10,uint(sampleCode)>>8);}
uint hash(uint key){
 key^=key>>16;key*=0x7feb352d;key^=key>>15;key*=0x846ca68b;key^=key>>16;return key;
}
float two(uint x){return float(hash(x)&0xffffff)*5.96046447754e-8;}
float3 unpackNormal(uint m){
 float2 q=float2(m&1023,(m>>10)&1023)*(2./1023.)-1.;
 float3 n=float3(q,1.-abs(q.x)-abs(q.y));
 if(n.z<0.) n.xy=(1.-abs(n.yx))*float2(q.x>0.?1.:-1.,q.y>0.?1.:-1.);
 return normalize(n);
}
float3 unpackFacet(uint bits){
 float2 uv=float2(bits&255,(bits>>8)&255)*(2./255.)-1.;
 float3 n=float3(uv,1.-abs(uv.x)-abs(uv.y));
 if(n.z<0.)n.xy=(1.-abs(n.yx))*float2(n.x>0.?1.:-1.,n.y>0.?1.:-1.);
 return normalize(n);
}
struct Hit{float3 pos;float t;float3 n;float3 color;float3 geom;float rough;float spec;};
Texture3D<float4> bedTexture91 : register(t3);
SamplerState bedSampler91 : register(s0);
// Insoluble crust left behind by dissolution on the soffit.
// Coordinate and handedness are shared between direct, reflected
// and refracted hits. Evaluate in 3D, never on the viewing plane.
// Returns covered area and the fractional area of the bleached edge.
float2 remnant90(float3 p,float3 face,float diameter){
 float ceiling=smoothstep(.012,.58,-face.y);
 if(ceiling<.0001 || diameter>.064)return float2(0.,0.);
 float3x3 frame90=float3x3(float3(2.,14.,-5.),float3(-10.,5.,10.),float3(11.,2.,10.))*(1./15.);
 float3 q=mul(p,frame90); // GLSL columns become HLSL rows.
 float lod=log2(max(1.e-5,192.*diameter));
 float4 bed=bedTexture91.SampleLevel(bedSampler91,q*float3(.264,.312,.283),clamp(lod-1.85,0.,7.));
 float3 path=q.zxy*float3(.853,.945,.804)+.109*(bed.zxy-.47);
 float4 joint=bedTexture91.SampleLevel(bedSampler91,path,clamp(lod-.08,0.,7.));
 float4 pits=bedTexture91.SampleLevel(bedSampler91,q.yzx*3.5+.083*joint.abr,clamp(lod+1.87,0.,7.));
 // Preserve coherent areas within a bed. Break their margins at
 // branch fractures down to grains. Filter the uncertain boundary
 // as coverage before mixing reflectance or differentiating relief.
 float load91=.61*bed.r+.13*bed.a+.26*joint.r+.082*(pits.b-.47)
             +.038*(joint.g-.23)-.18*(1.-ceiling);
 float spread=clamp(.010+diameter*7.9,.010,.214);
 float seal=smoothstep(.649-spread,.669+spread,load91);
 float rim=max(0.,smoothstep(.605-spread,.635+spread,load91)-seal);
 // Friable crust flakes along the finer perforations. Preserve
 // islands of host limestone in thick, dark regions and remnants
 // of the old deposit on the exposed side. Both use the same joint.
 float resolve=1.-smoothstep(.0015,.009,diameter);
 float chipped=smoothstep(.795-spread,.874+spread,.62*pits.a+.26*pits.r+.12*joint.b);
 float clusters=smoothstep(.755-spread,.825+spread,.55*pits.b+.32*pits.r+.13*joint.a);
 float chips=seal*(.79*chipped)*resolve;
 float grains=(1.-seal)*.94*clusters*resolve*smoothstep(.34,.62,load91);
 seal+=grains-chips;
 rim=min(1.-seal,rim+.74*chips);
 return float2(seal,rim)*ceiling*(1.-smoothstep(.019,.064,diameter));
}
// Old deposits occupy projected surface area. A covered pore cannot
// occlude a second time. Ratios are relative to the adjacent matrix.
// Disjoint fractions: intact, pale rim, iron-rich core.
float3 surface94(float2 mask,float3 host94){
 float3 exposed94=float3(1.,1.,1.)-mask.x+mask.y*float3(.064,.121,.293);
 return host94*exposed94+mask.x*float3(.238,.262,.311);
}

// Differential weathering of compact pale grains and soft inclusions.
// The two rotated lobes are a coarse connected pore network and
// individual grain sites. The film can sample the same coordinates at
// several shutter positions. Match the texture mip to a world footprint.
float3 rind91(float3 p,float3 face,float diameter){
 float roof91=smoothstep(.018,.54,-face.y);
 if(roof91<.0001 || diameter>=.033)return float3(1.,1.,1.);
 float3 t=float3(.80*p.x+.60*p.z,.48*p.x+.60*p.y-.64*p.z,-.36*p.x+.80*p.y+.48*p.z);
 float lod=log2(max(1.e-5,192.*diameter));
 float4 site=bedTexture91.SampleLevel(bedSampler91,t*float3(1.22,1.54,1.27),clamp(lod+.48,0.,7.));
 float4 dot91=bedTexture91.SampleLevel(bedSampler91,t.zxy*2.93+.013*site.abr,clamp(lod+1.64,0.,7.));
 float aa=clamp(diameter*23.,.006,.24);
 float fine=1.-smoothstep(.0025,.011,diameter);
 float eroded=smoothstep(.41,.79,site.r+.19*(site.b-.47));
 float access=smoothstep(.58-aa,.764+aa,.42*site.g+.30*dot91.g+.28*dot91.b);
 float pore=access*(.42+.58*fine);
 float chip=smoothstep(.47-aa,.81+aa,.49*dot91.a+.27*site.a+.24*dot91.r);
 float split=smoothstep(.44,.78,1.-site.r+.44*(dot91.a-.47));
 // Pore mouths obscure the diffuse matrix. On freshly broken
 // patches a thinner oxide path reveals cooler calcite underneath.
 float crack=eroded*smoothstep(.44-aa,.74+aa,.68*dot91.g+.32*site.a)*fine;
 float hole=1.-(1.-.97*pore)*(1.-.85*crack);
 float clean=clamp(.76*split+.88*chip*fine,.0,1.);
 float3 rock91=lerp(float3(.96,.891,.79),float3(1.04,1.13,1.52),clean);
 rock91*=1.+(.94*dot91.a-.447)*fine;
 // Diffuse escape from an unresolved pocket. Cavity aperture divided
 // by interior area is the mean escape probability by reciprocity.
 // Sum successive wall returns for a porous carbonate matrix.
 float escape94=1./(1.+2.*(1.54+1.24*crack+.83*access));
 float3 rho94=float3(.246,.192,.126);
 float3 pore94=escape94/(float3(1.,1.,1.)-(1.-escape94)*rho94);
 rock91=lerp(rock91,pore94,hole);
 return lerp(float3(1.,1.,1.),rock91,roof91*(1.-smoothstep(.009,.033,diameter)));
}


// Only shade secondary surfaces not already textured in Godot.
// Angular quadrature at the grip/bubbles has a larger footprint than
// the stochastic diffuse paths. Keep their sharpest interactions
// at the millimetre scale of the grain field. Never modify incidence,
// visibility, water extinction or the launch normal of the next ray.
Hit coated91(Hit h,float distance91,float spread91){
 if(paired<5.5 || h.n.y>=-.012 || h.t<=0.)return h;
 float radius=clamp(distance91*spread91,.0012,.017);
 float2 coat91=remnant90(h.pos,h.n,radius);
 h.color=saturate(h.color*surface94(coat91,rind91(h.pos,h.n,radius)));
 h.rough=lerp(h.rough,.78,coat91.x);
 h.spec=lerp(h.spec,.094,coat91.x);
 return h;
}
// The camera still shades the line itself on the raster path. Camera/GI
// receivers must look through subpixel cords to the rock behind them.
// Shadow rays at both the primary and secondary hits use both masks.
Hit firstStone56(float3 start,float3 dir,float extent,float tMin56){
 Hit h=(Hit)0;
 RayDesc ray={start,tMin56,dir,extent};
 RayQuery<RAY_FLAG_FORCE_OPAQUE> query;
 query.TraceRayInline(world,RAY_FLAG_NONE,1,ray);
 while(query.Proceed()){}
 if(query.CommittedStatus()==COMMITTED_TRIANGLE_HIT){
  // Painted data uses four-word aligned offsets to cover the dynamic tag pool.
  uint index=query.CommittedInstanceID()*(paired>4.5?4:2)+query.CommittedPrimitiveIndex()*(paired>4.5?2:1);
  uint tag=materials[index];
  if(paired>4.5){
   h.geom=unpackFacet(tag>>16);
   h.n=unpackFacet(tag);
   if(dot(h.geom,dir)>0.){h.geom=-h.geom;h.n=-h.n;}
   // Fade to the geometric normal at the visible horizon.
   h.n=normalize(lerp(h.geom,h.n,smoothstep(0.,.18,-dot(dir,h.n))));
   uint dye=materials[index+1];
   float3 sr=float3(dye&255,(dye>>8)&255,(dye>>16)&255)/255.;
   h.color=sr*sr;
   h.rough=float((dye>>24)&31)/31.;
   h.spec=float(dye>>29)/14.;
  }else{
   h.n=unpackNormal(tag);
   if(dot(h.n,dir)>0.)h.n=-h.n;
   h.geom=h.n;
  }
  h.t=query.CommittedRayT();
  h.pos=start+dir*h.t;
  if(paired<=4.5)h.color=float3((tag>>20)&15,(tag>>24)&15,tag>>28)/30.;
 }
 return h;
}
Hit nearest(float3 start,float3 dir,float extent){
 return firstStone56(start,dir,extent,.002);
}
float obstacle(float3 start,float3 dir,float extent,uint mask){
 RayDesc ray={start,.002,dir,extent};
 RayQuery<RAY_FLAG_FORCE_OPAQUE> query;
 query.TraceRayInline(world,RAY_FLAG_NONE,mask,ray);
 while(query.Proceed()){}
 return query.CommittedStatus()==COMMITTED_TRIANGLE_HIT?query.CommittedRayT():0.;
}
bool clearPath(float3 start,float3 dir,float extent){
 RayDesc ray={start,.002,dir,max(.004,extent-(paired>4.5?.0014:.012))};
 RayQuery<RAY_FLAG_FORCE_OPAQUE|RAY_FLAG_ACCEPT_FIRST_HIT_AND_END_SEARCH> query;
 query.TraceRayInline(world,RAY_FLAG_NONE,3,ray);
 while(query.Proceed()){}
 return query.CommittedStatus()==COMMITTED_NOTHING;
}
float3 hemisphere(float3 n,float2 u){
 float3 t=normalize(cross(n,abs(n.y)<.87?float3(0,1,0):float3(1,0,0)));
 float s,c;sincos(6.283185307*u.y,s,c);
 return sqrt(1.-u.x)*n+sqrt(u.x)*(c*t+s*cross(n,t));
}
// Smooth the cutoff of the two broad dishes, leaving the measured
// core field untouched. In cosine space a compact parabolic spread
// has variance width^2/5. A uniformly emitting disk of radius R adds
// (R cos(theta) sin(theta) / distance)^2/4. Use the latter only when
// the sample represents the entire pupil. A single sampled ray has
// distance = 0 here. Both sources have an estimated diffuser spread.
// A fraction of the axial power is spread towards the shoulder
// of the broad lamp. Subtract the mean under the solid-angle
// measure of dish_weight. Spot and bracket optics are independent.
float flood_gain(float cosine){
 float c=clamp(cosine,0.,1.);
 float c2=c*c;
 float c4=c2*c2;
 float q=min(.67,1.-c);
 float q4=q*q*q*q;
 return .79*(.62+1.401762*c4*c4*c2)+.21+400.*(q4*q4-.00021303905334);
}
float dish_weight(float c,float distance_m,bool video){
 float rim=video?.32557:.46947;
 float dish_spread_exponent=video?.72:.79;
 float spread=video?.087:.106;
 float radius_m=video?.034:.0325;
 float pupil=distance_m>0.?radius_m*rim/max(.19,distance_m):0.;
 float width=sqrt(spread*spread+1.25*pupil*pupil*(1.-rim*rim));
 float x=c-rim;
 float t=clamp(.5+.5*x/width,0.,1.);
 // Integral of max(0, x+u) against the normalised parabolic kernel.
 // Equal to x for x >= width, zero for x <= -width, C2 at both joins.
 float h=max(0.,x-width)+width*t*t*t*(2.-t);
 float inv=1./(1.-rim);
 float lobe=1.-pow(max(.00001,1.-h*inv),1./dish_spread_exponent);
 // Leading correction to the integral in solid angle, 2pi dcos.
 float area=width*width*inv*inv*(1.+dish_spread_exponent)/dish_spread_exponent;
 return lobe/(1.+.1*area);
}
float cone(float ca,float cosine,float shape){
 return 1.-pow(clamp((1.-ca)/(1.-cosine),.0001,1.),1./shape);
}
float falloff(float d,float powerLaw,float extent){
 float edge=saturate(1.-pow(d/extent,4.));
 return edge*edge/pow(max(.19,d),powerLaw);
}
float3 texel(uint2 xy,uint plane){
 uint s=materials[plane*65536u+min(xy.x,255u)+256*min(xy.y,255u)];
 float3 c=float3(s&255,(s>>8)&255,(s>>16)&255)/255.;
 return float3(c.r<=.04045?c.r/12.92:pow((c.r+.055)/1.055,2.4),
               c.g<=.04045?c.g/12.92:pow((c.g+.055)/1.055,2.4),
               c.b<=.04045?c.b/12.92:pow((c.b+.055)/1.055,2.4));
}
float3 samplePattern(float3 L,float a,uint plane){
 float3 ex=paired>2.5?lampRight:normalize(cross(aim,up));
 float3 ey=cross(ex,aim);
 float2 uv=float2(-dot(ex,L),dot(ey,L))/((paired>2.5?1.32:.708237)*a)+.5;
 float2 p=clamp(uv*256.-.5,0.,255.);
 uint2 t=uint2(p);
 float2 f=frac(p);
 return lerp(lerp(texel(t,plane),texel(t+uint2(1,0),plane),f.x),lerp(texel(t+uint2(0,1),plane),texel(t+1,plane),f.x),f.y);
}
float column_level(float d){
 float inv=1./max(.15,d);
 if(d<.25)return (1./.15-inv)/(1./.15-1./.25);
 if(d<.48)return 1.+(1./.25-inv)/(1./.25-1./.48);
 if(d<1.4)return 2.+(1./.48-inv)/(1./.48-1./1.4);
 if(d<3.)return 3.+(d-1.4)/1.6;
 if(d<5.)return 4.+(d-3.)*.5;
 if(d<8.)return 5.+(d-5.)/3.;
 return min(7.,6.+(d-8.)*.25);
}
// The axial distance, not total path length, selects the two irradiance
// planes. Keep the colour interpolation after sRGB decoding.
float3 cookie(float3 L,float a,float dist){
 if(paired<1.5)return samplePattern(L,a,0);
 if(paired>2.5){
  float slice=column_level(dist*a);
  uint idx=min(6u,(uint)slice);
  return lerp(samplePattern(L,a,idx),samplePattern(L,a,idx+1),slice-float(idx));
 }
 float z=max(.15,a*dist);
 uint i=z>=1.4?0u:(z>=.48?1u:(z>=.25?2u:3u));
 float lo=i==0?0.:(i==1?1./1.4:(i==2?1./.48:1./.25));
 float hi=i==0?1./1.4:(i==1?1./.48:(i==2?1./.25:1./.15));
 float blend=saturate((1./z-lo)/(hi-lo));
 return lerp(samplePattern(L,a,i),samplePattern(L,a,i+1),blend);
}
// Energy-preserving rough diffuse return (Portsmouth, Kutz & Hill).
// Evaluate pi*f / rho, also the path weight per unit albedo for
// cosine-distributed continuation rays. Single-bounce loss is factored
// as B * deficit(mu). The constrained fit in sqrt(1-mu) matches both
// endpoints and keeps the Lambert limit well-defined at zero roughness.
float angular_deficit(float mu){
 float x=sqrt(max(0.,1.-mu));
 float y=.28749193+x*(-.29442024+x*(.24536921+x*(-.35624632+x*(.21733012-.06898643*x))));
 return mu*(.287793409+(1.-mu)*y);
}
float3 diffuse_weight(float3 rho,float nv,float nl,float vl,float rough){
 nv=clamp(nv,0.,1.);
 nl=clamp(nl,0.,1.);
 float s=clamp(vl-nv*nl,-1.,1.);
 float lobe=s/max(.00001,s>0.?max(nv,nl):1.);
 float sigma=clamp(.316*rough*rough,0.,1.);
 float single=1./(1.+.287793409*sigma);
 float b=single*sigma;
 float lost=.215305197*b;
 float angular=b*angular_deficit(nv)*angular_deficit(nl)*(1./.215305197);
 float3 recovery=rho*(1.-lost)/(1.-lost*rho);
 return (single+b*lobe)+angular*recovery;
}
// Direct lighting at a secondary hit. Jitter the finite aperture with
// the same disk point for all lobes sharing a lamp housing.
// One explicit lamp connection with energy-preserving diffuse and
// a GGX glint. Higher bounces continue to sample the diffuse path.
float3 lobes89(Hit h,float3 view,float3 L,out float spec89){
 float nl=max(.001,dot(h.n,L)),nv=max(.015,dot(h.n,view));
 float3 H=normalize(view+L);
 float nh=saturate(dot(h.n,H));
 float lh=saturate(dot(L,H));
 float r=max(.26,h.rough);
 float a2=max(.0064,r*r*r*r);
 float den=nh*nh*(a2-1.)+1.;
 float smith=.5/(nl*sqrt(nv*nv*(1.-a2)+a2)+nv*sqrt(nl*nl*(1.-a2)+a2));
 float f0=.16*h.spec*h.spec;
 float f=f0+(1.-f0)*pow(1.-lh,5.);
 float3 coating=diffuse_weight(h.color,nv,nl,dot(L,view),h.rough);
 spec89=min(.86,smith*a2*f/(den*den));
 return h.color*(1.-f)*coating+spec89;
}
// Cosine sampling has already cancelled cos(theta)/pi. Keep only
// diffuse continuation, including the same (1 - F) as lobes89.
// Do not multiply the terminal highlight by this transmission.
float3 continuation94(Hit h,float3 wo,float3 wi){
 float vl=dot(wo,wi);
 float lh=sqrt(saturate(.5+.5*vl));
 float f0=.16*h.spec*h.spec;
 float pass94=(1.-f0)*(1.-pow(1.-lh,5.));
 return pass94*diffuse_weight(h.color,dot(h.n,wo),dot(h.n,wi),vl,h.rough);
}
// Limit the peak of the whole source, not its individual primaries.
// Use the same short-range guard on direct and reconnected paths.
float3 lamp94(float3 e){
 return e*(345./max(345.,max(e.r,max(e.g,e.b))));
}
float3 wetReturn(Hit h,float3 view,float3 L){
 float unused89;
 return lobes89(h,view,L,unused89);
}
// The measured reflector field already contains its own pupil. Only
// the separate V6 broad primary uses this inferred exit distribution.
// A flux fraction in a smaller uniformly bright disk shares the same
// centre and axis as the full diffuser. Neither lobe changes the angular
// profile. Keep the outer radius for the conservative guide AABBs.
static const float floodCorePower=.35;
static const float floodCoreRadius=.30;
bool floodPupil(bool fill){return paired>4.5 && mode==1. && !fill;}
// Inverse radial CDF of the two normalized disks. A sample drawn in
// uniform area u has inside-area s satisfying
// u=(1-power)*s + power*min(1,s/coreRadius^2).
float floodArea(float u){
 float a=floodCoreRadius*floodCoreRadius;
 return max(u*a/(floodCorePower+(1.-floodCorePower)*a),
            (u-floodCorePower)/(1.-floodCorePower));
}
// Precomputed area coverage of each finite, concave air/water boundary.
// Four adjacent R8 texels share one word in the immutable upload buffer.
StructuredBuffer<uint> waterline38 : register(t2);
// Same signed distance atlas and bilinear footprint as gap55() on the
// primary surface. This is used only by cast79; the 96x96 coverage map
// remains the authority for whether the specular ray finds an aperture.
float rimTexel79(int2 p){
 uint id=uint(capInfo.z);
 uint2 pixel=uint2(id%16u,id/16u)*512u+uint2(clamp(p,int2(0,0),int2(511,511)));
 uint b=uint(capInfo.x)+pixel.x+8192u*pixel.y;
 return float((waterline38[b>>2u]>>(8u*(b&3u)))&255u);
}
float rimDistance79(float3 pos){
 float2 uv=clamp((pos.xz-capPlane.xz)/(capPlane.w+.096)+.5,.0011,.9989)*512.-.5;
 int2 p=int2(uv);float2 a=frac(uv);
 float lo=lerp(rimTexel79(p),rimTexel79(p+int2(1,0)),a.x);
 float hi=lerp(rimTexel79(p+int2(0,1)),rimTexel79(p+int2(1,1)),a.x);
 return length(float2(.0004*(lerp(lo,hi,a.y)-128.),pos.y-capPlane.y));
}
float coverage38(int2 p){
 uint i=uint(capInfo.z)*36864u+96u*uint(p.y)+uint(p.x);
 return float((waterline38[i>>2u]>>(8u*(i&3u)))&255u)/255.;
}
float mask51(float3 pos){
 float2 st=((pos.xz-capPlane.xz)/capPlane.w+.5)*96.-.5;
 if(any(st<0.)||any(st>=95.))return 0.;
 int2 p=int2(st);float2 f=frac(st);
 float a=lerp(coverage38(p),coverage38(p+int2(1,0)),f.x);
 float b=lerp(coverage38(p+int2(0,1)),coverage38(p+int2(1,1)),f.x);
 return lerp(a,b,f.y);
}
float read58(int2 p,int id){
 p=clamp(p,int2(0,0),int2(95,95));
 uint j=96u*uint(p.y)+uint(p.x);
 uint bits=waterline38[uint(id)*9216u+2304u+(j>>1u)];
 return float((bits>>(16u*(j&1u)))&65535u)*(1./65535.);
}
// C2 cubic B-spline reconstruction. Pinned surface height is A(x,z)*h.
// Use the derivatives of the same interpolant for the ray, both light
// connections and the reflected beam divergence.
struct Envelope58 {
 float a;
 float2 g;
 float3 c;
};
void weights58(float x,out float4 v,out float4 d,out float4 dd){
 float y=1.-x;
 v=float4(y*y*y,4.-6.*x*x+3.*x*x*x,4.-6.*y*y+3.*y*y*y,x*x*x)/6.;
 d=float4(-.5*y*y,-2.*x+1.5*x*x,2.*y-1.5*y*y,.5*x*x);
 dd=float4(y,3.*x-2.,3.*y-2.,x);
}
Envelope58 envelope58(float2 q,int id){
 float4 plane=capPlane;
 float r=96./plane.w;
 float2 u=(q-plane.xz)*r+47.5;
 int2 p=int2(floor(u))-int2(1,1);
 float4 x,y,dx,dy,xx,yy;
 weights58(frac(u.x),x,dx,xx);
 weights58(frac(u.y),y,dy,yy);
 float4 v,d,h;
 [unroll] for(int j=0;j<4;j++){
  int2 ij=p+int2(0,j);
  float4 row=float4(read58(ij,id),read58(ij+int2(1,0),id),
                read58(ij+int2(2,0),id),read58(ij+int2(3,0),id));
  v[j]=dot(x,row);
  d[j]=dot(dx,row);
  h[j]=dot(xx,row);
 }
 Envelope58 e;
 e.a=dot(y,v);
 e.g=float2(dot(y,d),dot(dy,v))*r;
 e.c=float3(dot(y,h),dot(dy,d),dot(yy,v))*(r*r);
 return e;
}
// Transport of a finite lamp reflected into the water. With f and b
// the two leg lengths, D=fb/(f+b), the displacement of a pencil is
// 2 D c (I + u u^t/c^2) grad(h). The first variation of energy per
// area is minus its divergence. A Gaussian represents unresolved
// slopes, aperture sampling and shutter time on the projected pupil.
// A short gravity-capillary wave train radiated when gas joins a
// pocket. Packed inputs are world xz, age in seconds and displaced
// height in metres. The two branches disperse at their own group speeds.
struct Packet75 {
 float z;
 float2 g;
 float3 h;
 float speed;
 float2 rate;
};
void radial75(inout Packet75 acc,float2 u,float d,float age,float a,float da,
              float k,float omega,float groupV,float iw,float blur){
 float r=d-.012;
 float x=(r-groupV*age)*iw;
 if(abs(x)>=1.)return;
 // C2 compact support and the first two spatial derivatives.
 float rem75=1.-x*x;
 float value75=rem75*rem75*rem75;
 float pr=-6.*x*rem75*rem75*iw;
 float prr=6.*rem75*(5.*x*x-1.)*iw*iw;
 float theta=k*r-omega*age;
 float cs=cos(theta),sn=sin(theta);
 float f=value75*cs;
 float fr=pr*cs-k*value75*sn;
 float frr=(prr-k*k*value75)*cs-2.*k*pr*sn;
 float ft=omega*value75*sn-groupV*pr*cs;
 float frt=(omega*k*value75-groupV*prr)*cs+(omega+k*groupV)*pr*sn;
 float area75=1.;
 if(blur>0.)area75=exp(-.5*blur*(k*k+6.*iw*iw));
 float gain75=a*area75;
 float tangent75=fr/d;
 acc.z+=gain75*f;
 acc.g+=gain75*fr*u;
 acc.h+=gain75*((frr-tangent75)*u.xxy*u.xyy+tangent75*float3(1.,0.,1.));
 acc.speed+=area75*(da*f+a*ft);
 acc.rate+=area75*(da*fr+a*frt)*u;
}
void pulse75(inout Packet75 acc,float2 q,float4 event75,float3 lens75){
 float age=event75.z;
 if(event75.w<=0. || age<=0. || age>=1.20)return;
 float2 delta75=q-event75.xy;
 float ss75=dot(delta75,delta75);
 if(ss75>.171)return;
 float d=sqrt(ss75+.000144);
 float2 u=delta75/d;
 float start75=min(1.,age/.085);
 float end75=1.-age/1.20;
 float attack=start75*start75*(3.-2.*start75);
 float height75=event75.w*end75*end75;
 float a=height75*attack*end75;
 float da=height75*(6.*start75*(1.-start75)*end75/.085-2.5*attack);
 // Project a finite lamp pupil through the tangent plane. At the
 // regularised centre, average the missing radial direction.
 float v=dot(u,lens75.xy);
 float blur=lens75.z*(1.+v*v+.5*(1.-dot(u,u))*dot(lens75.xy,lens75.xy));
 radial75(acc,u,d,age,.65*a,.65*da,48.,21.884494,.235628,9.523810,blur);
 radial75(acc,u,d,age,.35*a,.35*da,136.,38.952345,.177775,17.241379,blur);
}
Packet75 impact75(float2 q,int id75,float3 lens75){
 Packet75 res75;
 res75.z=0.;res75.g=float2(0.,0.);res75.h=float3(0.,0.,0.);
 res75.speed=0.;res75.rate=float2(0.,0.);
 pulse75(res75,q,first75,lens75);
 pulse75(res75,q,second75,lens75);
 return res75;
}
void focusBand57(inout float4 phi,float2 q,float3 ratio,float span,float2 k,
                 float omega,float theta,float offset,float amp,float scale2){
 float k2=dot(k,k);
 float aligned=dot(k,ratio.xy);
 float metric=k2+aligned*aligned;
 float phase=dot(q,k)-omega*capInfo.y+theta+offset*capInfo.z;
 float filter57=exp(-.5*ratio.z*metric);
 float a=amp*span*rsqrt(span*span+scale2)*filter57;
 float sn,cs;sincos(phase,sn,cs);
 phi.xy+=a*cs*k;
 phi.z+=a*sn*metric;
 phi.w+=a*sn;
}
// Locate the specular connection on the tangent of the band-limited
// surface. Return both water segments, so visibility, the lamp pupil,
// Fresnel and the medium use one and the same optical path.
float reflected57(inout float3 pivot,inout float3 L,inout float f,inout float total,
                  float aperture,inout float3 back,inout float3 normal71){
 // The wave envelope is pinned outside the pool. Leave room for the
 // footprint of its cubic spline before rejecting off-aperture rays.
 if(any(abs(pivot.xz-capPlane.xz)>.53*capPlane.w))return 0.;
 float fac=saturate(f/total);
 float D=f*(1.-fac);
 float cosine=max(.095,L.y);
 float sigma=.27*fac*aperture;
 float3 ratio=float3(L.xz/cosine,sigma*sigma+.000182*D*D+.0000025);
 float span=max(.015,(capPlane.w-.001)/1.053);
 float4 phi=0.;
 // Split long-wave elevation power across opposing directions within
 // each fetch band. Each companion uses its own capillary dispersion.
 focusBand57(phi,pivot.xz,ratio,span,float2(7.80000,3.40000),9.138729,0.830000,1.010000,0.000727374639,1.48453028);
 focusBand57(phi,pivot.xz,ratio,span,float2(2.40000,-11.80000),10.874519,1.930000,2.664000,0.000517560560,0.74124132);
 focusBand57(phi,pivot.xz,ratio,span,float2(-13.60000,-6.40000),12.153096,5.230000,1.318000,0.000496013168,0.47574359);
 focusBand57(phi,pivot.xz,ratio,span,float2(-6.30000,18.80000),13.966936,4.446815,2.972000,0.00036891132,0.27339555);
 focusBand57(phi,pivot.xz,ratio,span,float2(27.40000,10.70000),17.041576,5.863630,1.626000,0.00023949675,0.12421842);
 focusBand57(phi,pivot.xz,ratio,span,float2(16.80000,-34.10000),19.414287,3.197260,3.280000,0.00016397601,0.07437804);
 focusBand57(phi,pivot.xz,ratio,span,float2(-50.40000,25.75000),23.841453,2.730890,1.934000,0.00005971179,0.03355371);
 focusBand57(phi,pivot.xz,ratio,span,float2(-12.50000,-62.80000),25.441424,4.464520,3.588000,0.00004420664,0.02621406);
 focusBand57(phi,pivot.xz,ratio,span,float2(83.80000,28.60000),30.317932,2.114965,2.242000,0.00002282370,0.01370848);
 focusBand57(phi,pivot.xz,ratio,span,float2(-64.80000,108.00000),37.161869,1.965410,3.896000,0.00001343349,0.00677550);
 focusBand57(phi,pivot.xz,ratio,span,float2(9.80000,-164.00000),43.983498,4.015855,2.550000,0.00000723660,0.00398191);
 focusBand57(phi,pivot.xz,ratio,span,float2(216.00000,-38.00000),54.032207,1.983115,1.204000,0.00000285795,0.00223451);
 focusBand57(phi,pivot.xz,ratio,span,float2(-5.75000,-1.70000),7.670518,2.472000,2.852000,0.000551464708,1.48453028);
 focusBand57(phi,pivot.xz,ratio,span,float2(-1.70000,8.95000),9.456445,4.950000,1.281000,0.000363229190,0.74124132);
 focusBand57(phi,pivot.xz,ratio,span,float2(9.18000,6.43000),10.490573,3.167000,2.131000,0.000317002751,0.47574359);
 // Projected negative Laplacian of each transient packet. Apply the
 // same aperture product rule as the stationary spectrum only once.
 Packet75 rain75=impact75(pivot.xz,int(capInfo.z),ratio);
 phi.w+=rain75.z;
 phi.xy+=rain75.g;
 phi.z-=rain75.h.x+rain75.h.z+dot(rain75.h,ratio.xxy*ratio.xyy*float3(1.,2.,1.));
 // Include the two gradient cross terms and the aperture curvature.
 Envelope58 e58=envelope58(pivot.xz,int(capInfo.z));
 float2 u58=ratio.xy;
 float2 M58=e58.g+u58*dot(u58,e58.g);
 float trace58=e58.c.x+e58.c.z+dot(e58.c,u58.xxy*u58.xyy*float3(1.,2.,1.));
 phi.z=phi.z*e58.a-2.*dot(phi.xy,M58)-phi.w*trace58;
 phi.xy=phi.xy*e58.a+phi.w*e58.g;
 float convergence=2.*D*cosine*phi.z;
 // The linearized density becomes singular at a caustic fold. Keep the
 // first derivative at zero, finite power and a symmetric mean response.
 float gain=1.+convergence*rsqrt(1.+1.09*convergence*convergence);
 // Work about the flat crossing to retain precision in deep passages.
 // Endpoints are in the water, below the tangent. Positive heights
 // measure distance down from the surface along its normal.
 normal71=normalize(float3(-phi.x,1.,-phi.y));
 float z71=phi.w*e58.a;
 float3 x71=-f*L;
 float3 lamp71=(total-f)*back;
 float hr71=z71*normal71.y-dot(x71,normal71);
 float hs71=z71*normal71.y-dot(lamp71,normal71);
 if(min(hr71,hs71)<=0.)return 0.;
 float3 image71=lamp71+2.*hs71*normal71-x71;
 total=length(image71);
 L=image71/max(1.e-7,total);
 float incidence=saturate(dot(L,normal71));
 if(incidence<=.00001)return 0.;
 f=hr71/incidence;
 pivot+=x71+L*f;
 back=reflect(L,normal71);
 float mask=mask51(pivot);
 if(mask<.0001)return 0.;
 float k=1.-1.333*1.333*(1.-incidence*incidence);
 float ct=sqrt(max(0.,k));
 float rs=(1.333*incidence-ct)/max(.001,1.333*incidence+ct);
 float rp=(incidence-1.333*ct)/max(.001,incidence+1.333*ct);
 return gain*mask*lerp(1.,.5*(rs*rs+rp*rp),smoothstep(-.018,.018,k));
}
// Secondary materials must multiply as spectra. In particular the
// product of two RGB triplets does not represent their spectral product.
// Intersections, angular factors and finite source samples are unchanged.
#include "bands42.hlsli"
struct SurfacePath42 {
 float3 a,b,c;
 float lens;
};
float3 connect89(float3 power, float3 endResponse, SurfacePath42 layers,
                 float lampDist, float travel, float baseline, float3 ext, bool bracket, bool spot,float spec89,out float3 gloss89){
 gloss89=0.;
 float path=layers.lens+travel+lampDist;
 float3 response=0.;
 // The aperture and hemisphere domains are sampled by DXR. All 57
 // wavelengths use exactly the same visibility event (no RGB fireflies
 // from choosing a different random wavelength in each pixel).
 [loop] for(int k=0;k<57;k++){
  float4 band=reflect42[k];
  float terminal=max(0.,dot(endResponse,band.xyz));
  float prior=max(0.,dot(layers.a,band.xyz))*max(0.,dot(layers.b,band.xyz))*max(0.,dot(layers.c,band.xyz));
  float throughput89=prior*exp(-band.w*path);
  float3 lamp89=bracket?fill42[k]:key42[k];
  response+=terminal*throughput89*lamp89;
  // Evaluate the white microfacet lobe with identical spectral support.
  // Non-roof calls do not use this output and compile the extra work out.
  float s89=min(terminal,max(0.,spec89*dot(band.xyz,float3(1.,1.,1.))));
  gloss89+=s89*throughput89*lamp89;
 }
 // 'power' already has RGB emitter tints. Replace their mean, keeping
 // lens variations and nominal source luminance. Undo just the pure-water
 // proxy embedded in the RGB compositor. The residual includes suspended
 // particles and depth-dependent coefficients. Include the signed excess
 // because a bracket-to-surface path can be shorter than the torch path.
 float3 reference=bracket?(spot?float3(.69,.886,1.):float3(.753,.847,1.)):float3(1.,.895,.797);
 float3 normalised=power/reference*dot(reference,float3(.2126,.7152,.0722));
 float3 adjust=exp(float3(.193,.046,.010)*path-ext*(travel+lampDist-baseline));
 gloss89=clamp(gloss89,0.,max(0.,response))*normalised*adjust;
 return max(0.,response)*normalised*adjust;
}
float3 connect42(float3 power, float3 endResponse, SurfacePath42 layers,
                 float lampDist, float travel, float baseline, float3 ext, bool bracket, bool spot){
 float3 unused89;
 return connect89(power,endResponse,layers,lampDist,travel,baseline,ext,bracket,spot,0.,unused89);
}
// Match the finite support of each profile, including a narrow
// lamp's central lobe. Reject a path only after its last lobe ends.
float emitterEnd70(bool fill){
 return fill?12.:(mode==0.?21.:14.);
}
// Keep finite pupil samples attached to the emitter as the diver
// pitches through vertical. Reproject to remove quantization drift.
float3 pupilFrame72(float3 axis, bool fill){
 float3 u=(!fill && paired>2.5)?lampRight:cross(axis,up);
 u-=axis*dot(u,axis);
 if(dot(u,u)<1.e-6)u=cross(axis,right);
 if(dot(u,u)<1.e-6)u=cross(axis,abs(axis.y)<.75?float3(0,1,0):float3(1,0,0));
 return normalize(u);
}
float3 connectLamp79(Hit h,float3 view,float travelled,float baseline,float2 disk,bool fill,float3 extinction,bool mirror, SurfacePath42 layers,bool receiver79){
 float3 dir=fill?axis2:aim;
 float3 u=pupilFrame72(dir,fill);
 float3 target=fill?lamp2:bulb;
 if(floodPupil(fill)){
  float u=dot(disk,disk);
  disk*=sqrt(floodArea(u)/max(1.e-10,u));
 }
 target+=(fill?.034:(paired>2.5?.0325:.014))*(disk.x*u+disk.y*cross(dir,u));
 float3 toImage=target;
 if(mirror){
  // Reflect the virtual emitter about the local plane. A path exists only
  // if it crosses the actual waterline polygon and both segments are clear.
  if(max(target.y,h.pos.y)>capPlane.y-.001)return 0.;
  toImage.y=2.*capPlane.y-target.y;
 }
 float3 d=toImage-h.pos;
 float dist=max(.001,length(d));d/=dist;
 float3 lampSide=mirror?d*float3(1.,-1.,1.):d;
 float3 up71=float3(0.,1.,0.);
 float ratio38=1.,span=0.;
 float3 pivot=h.pos;
 if(mirror){
  span=(capPlane.y-h.pos.y)/max(1.e-6,d.y);
  pivot=h.pos+span*d;
  ratio38=reflected57(pivot,d,span,dist,fill?.034:.0325,lampSide,up71);
  // Complement the raster contact calculation over its final 4 cm.
  if(receiver79 && span<.110 && capPlane.y-h.pos.y<.044){
   float seam=1.-smoothstep(.024,.044,rimDistance79(h.pos));
   seam*=smoothstep(.0003,.0025,capPlane.y-h.pos.y);
   ratio38*=1.-seam*(1.-smoothstep(.070,.110,span));
  }
  if(ratio38<.001 || dot(h.geom,d)<=0.)return 0.;
 }
 float cosLight=dot(h.n,d);
 float a=-dot(dir,lampSide);
 if(cosLight<.001 || a<.203 || dist>=emitterEnd70(fill))return 0;
 float3 irradiance=0;
 bool narrow=paired>.5 && mode==0.;
 if(paired>2.5 && narrow){
  if(fill){
   irradiance=float3(.69,.886,1.)*2.14*dish_weight(a,0.,true)*falloff(dist,1.51,12.);
  }else{
   irradiance=float3(1.,.895,.797)*1.07*dish_weight(a,0.,false)*falloff(dist,1.82,14.);
   if(paired>4.5){
    float3 centre=bulb-h.pos;
    if(mirror)centre-=2.*dot(pivot-h.pos,up71)*up71;
    float path=max(.001,length(centre));
    centre/=path;
    float cosine=-dot(aim,centre);
    if(cosine>.8345)irradiance+=float3(1.093,.897,.722)*69.*cookie(centre,cosine,path)*falloff(path,1.82,21.);
   }else if(a>.8345)irradiance+=float3(1.093,.897,.722)*69.*cookie(lampSide,a,dist)*falloff(dist,1.82,21.);
  }
 }else if(fill){
  irradiance=float3(.753,.847,1.)*(mode==0.?(narrow?.72:1.62):(paired>.5?5.787376:4.22))*dish_weight(a,0.,true)*falloff(dist,narrow?1.82:1.19,12.);
 }else{
  irradiance=float3(1.,.895,.797)*(mode==0.?(narrow?.85:1.28):(paired>.5?7.60000*flood_gain(a):12.25))*dish_weight(a,0.,false)*falloff(dist,narrow?1.82:1.42,14.);
  if(mode==0. && a>.94264)
   irradiance+=(narrow?float3(1.093,.897,.722):float3(1.,.91,.824))*93.*cookie(lampSide,a,dist)*cone(a,.94264,.34)*falloff(dist,narrow?1.82:1.62,21.);
 }
 // Empty angular support. Avoid connecting a zero-power source.
 if(all(irradiance==0.))return 0.;
 if(mirror){
  if(!clearPath(h.pos+h.geom*.00095,d,span)||!clearPath(pivot,lampSide,dist-span))return 0.;
 }
 if(paired>4.5){
  if(!mirror && (dot(h.geom,d)<0.||!clearPath(h.pos+h.geom*.00095,d,dist)))return 0;
 }else if(!clearPath(h.pos+h.n*.0045,d,dist))return 0;
 // A bubble-centred direct ray has no preceding camera segment.
 // The path still contains lamp and terminal travel. Spectral transport
 // is a property of the material protocol, not of the first segment.
 if(paired>4.5){
  float3 end79=receiver79?continuation94(h,view,d):wetReturn(h,view,d);
  return ratio38*cosLight*connect42(lamp94(irradiance),end79,layers,dist,travelled,baseline,extinction,fill,narrow);
 }
 // The water pass applies the camera leg and the direct lamp path.
 float distExtra=max(0.,dist+travelled-baseline);
 return ratio38*min(irradiance,190.)*(paired>4.5?wetReturn(h,view,d):h.color)*exp(-extinction*distExtra)*cosLight;
}
float3 solveLight42(Hit h,float3 view,float travelled,float baseline,float2 disk,bool fill,float3 extinction,bool mirror, SurfacePath42 layers){
 return connectLamp79(h,view,travelled,baseline,disk,fill,extinction,mirror,layers,false);
}
SurfacePath42 receiver42(float distance42){
 SurfacePath42 r;
 r.a=r.b=r.c=float3(1.,1.,1.);
 r.lens=distance42;
 return r;
}

// Compile-time controls for transport only. No root signature or buffer changes.
// 0 = V41 all-path compression, 1 = isolated-tail limit, 2 = plain mean.
#ifndef GI42_MODE
#define GI42_MODE 1
#endif
// Set to 1 to separate the sampled emitter pupil from the outgoing hemisphere.
#ifndef GI42_PUPIL
#define GI42_PUPIL 1
#endif
[numthreads(8,8,1)]
void transport(uint3 thread:SV_DispatchThreadID){
 uint2 dim=dimensions();
 uint i=thread.y*dim.x+thread.x;
 float2 uv=(float2(thread.xy)+.5)/float2(dim)*2.-1.;
 float3 view=normalize(front+uv.x*tanH*right-uv.y*tanV*up);
 Hit primary=nearest(eye,view,11.9);
 Result data=(Result)0;
 data.N=primary.n; data.z=primary.t*dot(front,view);data.range=primary.t;
 if(primary.t>0. && mode<2.){
  uint samples=uint(sampleCode)&255,frame=uint(timeCode)&1023;
  float2 rot=float2(two(i),two(i+7919u));
  // Rotating a low-discrepancy set by a small amount avoids stationary grain.
  rot+=float(frame%64u)*float2(.015625,.01186);
  float baseline=length(bulb-primary.pos);
  // Keep the primary water volume in sync with the raster water pass.
  float mixDepth=smoothstep(2.,15.,-.5*(eye.y+primary.pos.y));
  float3 extinction=lerp(float3(.267,.128,.093),float3(.303,.145,.087),mixDepth)+haze*float3(.68,.6392,.5644);
  float3 sum=0;
#if GI42_MODE==1
  float3 strongest=0;
  float high=0.,mass=0.;
#endif
#if GI42_PUPIL
  // A separate randomized rotation preserves the per-pixel pupil distribution.
  // The temporal cycle closes exactly after 1024 frames. Reuse each point
  // between lobes on a physical source, as before.
  float2 pupilShift=float2(two(i^0x8197ae31u),two(i^0xba9c470bu));
  pupilShift+=float(frame)*float2(5./1024.,7./1024.);
#endif
  for(uint s=0;s<samples;++s){
   float2 xi=frac(rot+float2(float(s)/float(samples),float(reversebits(s))*2.3283064365e-10));
   float3 d=hemisphere(primary.n,xi);
   float3 pos=primary.pos+primary.geom*(paired>4.5?.0011:.0045);
   if(paired>4.5 && dot(primary.geom,d)<=0.)continue;
   float travel=0.;
   // The denoiser and the raster pass still apply primary albedo
   // after reconstruction. Fold only the angular factor into the ray.
   SurfacePath42 layers;
   layers.a=layers.b=layers.c=float3(1.,1.,1.);
   layers.lens=primary.t;
   float3 throughput=1.;
   if(paired>4.5)throughput=continuation94(primary,-view,d);
   float3 value=0;
   for(uint j=0;j<(uint)bounces;j++){
    Hit h=nearest(pos,d,6.7);
    if(h.t==0.)break;
    travel+=h.t;
    h=coated91(h,travel,.00167);
#if GI42_PUPIL
    // Independent dimensions for aperture azimuth and squared radius. Using
    // xi.x here would fix the first pupil radius to sin(theta) of the path.
    float2 disk=frac(pupilShift+float(s)*float2(.754877666,.569840296)
                       +float(j)*float2(.381966011,.414213562));
#else
    float2 disk=frac(xi.yx+float2(s*.71353,j*.551));
#endif
    float a=6.283185307*disk.x;
    disk=sqrt(disk.y)*float2(cos(a),sin(a));
    value+=throughput*(solveLight42(h,-d,travel,baseline,disk,false,extinction,false,layers)
                      +solveLight42(h,-d,travel,baseline,disk,true,extinction,false,layers));
    if(j+1>=(uint)bounces||travel>7.)break;
    uint id=i+s*22347+j*4337;
    xi=float2(two(id+2149),two(id+273517));
    pos=h.pos+(paired>4.5?.0011:.005)*h.geom;
    float3 back=-d;
    d=hemisphere(h.n,xi);
    if(paired>4.5 && dot(h.geom,d)<=0.)break;
    if(paired>4.5 && j<3){
     float3 layer=h.color*continuation94(h,back,d);
     if(j==0)layers.a=layer;
     if(j==1)layers.b=layer;
     if(j==2)layers.c=layer;
    }else{
     throughput*=h.color;
     if(paired>4.5)throughput*=continuation94(h,back,d);
    }
   }
#if GI42_MODE==0
   sum+=value*(4./(4.+max(value.r,max(value.g,value.b))));
#else
   sum+=value;
#if GI42_MODE==1
   float power=max(value.r,max(value.g,value.b));
   strongest=power>high?value:strongest;
   high=max(high,power);
   mass+=power;
#endif
#endif
  }
#if GI42_MODE==1
  // Keep the mean in linear radiance unless one path exceeds all others
  // together plus 4 (the previous knee). Only that path can be affected.
  // Let base = sum(other peaks)+4 and t = max(0,high-base). Above base
  // the peak becomes base+4*t/(4+t). The join has unit slope. Equal
  // maxima cannot enter the knee, even when their hues differ.
  float excess=max(0.,2.*high-mass-4.);
  float loss=excess*excess/((4.+excess)*max(high,1.e-6));
  sum=max(float3(0.,0.,0.),sum-strongest*loss);
#endif
  data.E=sum/samples;
 }
 raw[i]=data;
}
// V5. Solid angle is constant per texel since dy = cos(elevation) d(elevation).
// This is sampled from the grip, not reprojected from the camera. A wall
// behind the arm or outside the image can still be seen in a reflection.
uint2 probeReturn(uint index){
 float3 origin=bulb-.110*aim;
 float4 sum=0.;
 [loop] for(uint k=0;k<4;k++){
  float2 subpixel=.25+.5*float2(k&1u,k>>1u);
  float2 uv=(float2(index&127u,index>>7u)+subpixel)/float2(128.,64.);
  float height=2.*uv.y-1.;
  float s,c;sincos(6.283185307*(uv.x-.5),s,c);
  float3 d=(right*s+front*c)*sqrt(max(0.,1.-height*height))+up*height;
  Hit h=nearest(origin,d,11.9);
  if(h.t<=0.)continue;
  sum.w+=h.t;
  if(mode>=2.)continue;
  h=coated91(h,h.t,.011);
  float mixDepth=smoothstep(2.,15.,-.5*(origin.y+h.pos.y));
  float3 beta=lerp(float3(.267,.128,.093),float3(.303,.145,.087),mixDepth)+haze*float3(.68,.6392,.5644);
  float2 disk=float2(k==1u||k==2u?-.5:.5,k>=2u?-.5:.5);
  // Opposite probe rays use opposite points. Pair area quantiles
  // 1/4 and 3/4 for the primary while preserving the video samples.
  float2 keyDisk=disk;
  if(floodPupil(false))keyDisk*=k==0u||k==3u?.707106781:1.224744871;
  // Include both water legs here. The camera post pass accounts for the
  // short remaining distance to the housing, not the out-and-back trip.
  SurfacePath42 grip42=receiver42(length(origin-eye));
  sum.rgb+=solveLight42(h,-d,h.t,0.,keyDisk,false,beta,false,grip42)
          +solveLight42(h,-d,h.t,0.,disk,true,beta,false,grip42);
 }
 sum*=.25;
 return uint2(f32tof16(sum.x)|(f32tof16(sum.y)<<16),f32tof16(sum.z)|(f32tof16(sum.w)<<16));
}
[numthreads(8,8,1)]
void filterGI(uint3 thread:SV_DispatchThreadID){
 uint2 dim=dimensions();
 uint i=thread.y*dim.x+thread.x;
 if(paired>3.5 && i<8192u){
  uint scale=dim.x>=512u?3u:2u;
  uint base=dim.x*dim.y+32768u+(dim.x*dim.y/2u)*scale*scale;
  image[base+i]=probeReturn(i);
 }
 Result mid=raw[i];
 float3 rgb=0;
 if(mid.z>0.){
  float total=0;
  [loop] for(int y=-3;y<=3;y++){
   [loop] for(int x=-3;x<=3;x++){
    int2 xy=clamp(int2(thread.xy)+int2(x,y),int2(0,0),int2(dim)-1);
    Result t=raw[xy.y*dim.x+xy.x];
    float nd=saturate(dot(mid.N,t.N));
    float dd=(mid.range-t.range)/(.032+.031*mid.range);
    float w=exp2(-(.16*(x*x+y*y)+dd*dd+6.0*(1.-nd)));
    rgb+=w*t.E;total+=w;
   }
  }
  rgb*=rcp(max(total,.0001));
 }
 // The lamp samples a different viewpoint from the camera. Trace an
 // independent 256 x 256 depth buffer, sampling densely in the narrow
 // beam and extending coverage to the edge of the 62 degree flood.
 [loop] for(uint j=i;j<32768u;j+=dim.x*dim.y){
  float3 lX=paired>2.5?lampRight:normalize(cross(aim,up));
  float3 lY=cross(lX,aim);
  float3 fX=normalize(cross(axis2,up));
  float3 fY=cross(fX,axis2);
  uint2 depths;
  [unroll] for(uint k=0;k<2;k++){
   uint h=j*2+k;
   float2 q=(float2(h&255,h>>8)+.5)/128.-1.;
   float2 plane=.36*q/(1.-.887*abs(q));
   float3 dir=normalize(aim+plane.x*lX+plane.y*lY);
   float depth=obstacle(bulb,dir,11.,3);
   float keyZ=depth>0.?depth*dot(dir,aim):15.;
   depths[k]=asuint(keyZ);
   if(paired>.5){
    // Cover the whole diffuser shoulder, including its near-field support.
    float2 fp=.88*q/(1.-.836*abs(q));
    float3 fd=normalize(axis2+fp.x*fX+fp.y*fY);
    float range=obstacle(lamp2,fd,11.,3);
    float fillZ=range>0.?range*dot(fd,axis2):15.;
    depths[k]=f32tof16(keyZ)|(f32tof16(fillZ)<<16);
   }
  }
  image[dim.x*dim.y+j]=depths;
 }
 image[i]=uint2(f32tof16(rgb.x)|(f32tof16(rgb.y)<<16),f32tof16(rgb.z)|(f32tof16(mid.z)<<16));
}


// The direct-light buffer is separate from diffuse irradiance. Trace one
// primary intersection for every receiver, then sample both physical disks.
// Start on the light side to avoid displacing small ridges at grazing angles.
// A line can fit between all four rays used by the fast rock test. A
// conservative query along the centre segment tells us when this is possible.
// AABB candidates only select a denser quadrature. Even a false positive
// cannot cast a shadow, because only actual triangles contribute below.
bool guideNear(float3 origin,float3 axis,float len){
 RayDesc ray={origin,.0,axis,len};
 RayQuery<RAY_FLAG_SKIP_TRIANGLES|RAY_FLAG_FORCE_NON_OPAQUE> query;
 query.TraceRayInline(world,RAY_FLAG_NONE,4,ray);
 return query.Proceed();
}
float guideTransmission(float3 pos,float3 source,float3 x,float3 y,uint taps,bool partial,bool core){
 float visible=0.,exposed=0.;
 [loop] for(uint i=0;i<taps;i++){
  float s,c;sincos(float(i)*2.39996323+.18,s,c);
  float u=(float(i)+.5)/float(taps);
  float3 origin=source+(c*x+s*y)*sqrt(core?floodArea(u):u);
  float3 ray=pos-origin;
  float d=length(ray);
  RayDesc test={origin,.002,ray/d,max(.003,d-.00065-.00009*d)};
  // Where rock already obscures part of the emitter, only rays on the
  // remaining exposed portion can be intercepted by the cord.
  if(partial){
   RayQuery<RAY_FLAG_FORCE_OPAQUE|RAY_FLAG_ACCEPT_FIRST_HIT_AND_END_SEARCH> stone;
   stone.TraceRayInline(world,RAY_FLAG_NONE,1,test);
   while(stone.Proceed()){}
   if(stone.CommittedStatus()!=COMMITTED_NOTHING)continue;
  }
  exposed+=1.;
  RayQuery<RAY_FLAG_FORCE_OPAQUE|RAY_FLAG_ACCEPT_FIRST_HIT_AND_END_SEARCH> query;
  query.TraceRayInline(world,RAY_FLAG_NONE,2,test);
  while(query.Proceed()){}
  visible+=query.CommittedStatus()==COMMITTED_NOTHING?1.:0.;
 }
 return exposed>0.?visible/exposed:1.;
}
float apertureVisibility(Hit h, float3 source, float3 axis, float radius, uint count, bool fill) {
 float3 delta=h.pos-source;
 float len=length(delta);
 float cosine=dot(axis,delta)/max(len,.001);
 if(cosine<.203 || len<.012)return 0.;
 float3 x=normalize(cross(axis,up))*radius;
 float3 y=cross(x,axis);
 // Live rendering retains both 4-way orbits and the flood centre check.
 // In capture the annuli have equal flux (inverse CDF for the flood).
 // az=.1472621556+k*.97080551936; u=(k+.5)/16. Each seed generates
 // four quarter turns. xy=unit*sqrt(u), zw=unit*sqrt(floodArea(u)).
 // Test k=15,11 before the centre probe. Continue through sector 63
 // if any of the first two orbits or the central ray disagree.
 const float4 samples44[16]={
  float4(-0.5329368999,0.8274830879,-0.5282881403,0.8202650290),
  float4(-0.1429729154,-0.8356486974,-0.1270206060,-0.7424105724),
  float4(-0.3342527141,-0.4117342870,-0.1568917715,-0.1932601261),
  float4(0.1748633545,0.0259385284,0.0820774830,0.0121750445),
  float4(0.1339322566,0.2753400636,0.0628652158,0.1292393106),
  float4(-0.1957490542,0.3434127368,-0.0918808272,0.1611913093),
  float4(-0.4661389179,0.0382689071,-0.2187966095,0.0179626862),
  float4(0.1670366832,-0.5620042228,0.0784037945,-0.2637939331),
  float4(0.6067836277,-0.1950990239,0.2848125213,-0.0915757156),
  float4(0.5409901169,0.4196185094,0.3377371402,0.2619655164),
  float4(-0.0435055893,0.7275694219,-0.0315193980,0.5271173317),
  float4(-0.6608034697,0.3963442626,-0.5251533463,0.3149824802),
  float4(-0.7361641552,-0.3381010745,-0.6237655414,-0.2864793108),
  float4(0.6348924792,-0.6149484043,0.5850770232,-0.5666978167),
  float4(0.8999990131,0.1837165656,0.8539491612,0.1743164213),
  float4(0.3695114404,0.8773319186,0.3590725558,0.8525468494)
 };
 bool nearGuide=guideNear(source,delta/len,len);
 bool core=floodPupil(fill);
 bool high=count==16u;
 uint cap44=high?64u:8u;
 float mass=0.;
 float visible=0.;
 [loop] for(uint k=0;k<cap44;k++){
  float2 q;
  float weight=1.;
  if(high){
   float4 ray44=samples44[k>>2u];
   q=core?ray44.zw:ray44.xy;
  }else{
   bool inner=(k&4u)!=0u;
   q=inner?float2(.179861213,.434223380):float2(.831491579,.344415089);
   if(core){
    float2 unit=inner?float2(.382683432,.923879533):float2(.923879533,.382683432);
    q=unit*.707106781*(inner?floodCoreRadius:1.);
    weight=inner?floodCorePower:1.-floodCorePower;
   }
  }
  if(k&1u)q=float2(-q.y,q.x);
  if(k&2u)q=-q;
  float3 p=source+q.x*x+q.y*y;
  float3 ray=h.pos-p;
  float d=length(ray);
  // Stop just ahead of the receiver. Bias scales with depth in metres.
  RayDesc test={p,.002,ray/d,max(.003,d-.00065-.00009*d)};
  RayQuery<RAY_FLAG_FORCE_OPAQUE|RAY_FLAG_ACCEPT_FIRST_HIT_AND_END_SEARCH> query;
  query.TraceRayInline(world,RAY_FLAG_NONE,1,test);
  while(query.Proceed()){}
  visible+=query.CommittedStatus()==COMMITTED_NOTHING?weight:0.;
  mass+=weight;
  if(k==(high?7u:3u) && (visible==0. || visible==mass)){
   // A fully exposed rim can still enclose an obscured core and vice
   // versa. The centre is a gate only; it carries no additional energy.
   bool homogeneous=true;
   if(high || core){
    RayDesc centre={source,.002,delta/len,max(.003,len-.00065-.00009*len)};
    RayQuery<RAY_FLAG_FORCE_OPAQUE|RAY_FLAG_ACCEPT_FIRST_HIT_AND_END_SEARCH> middle;
    middle.TraceRayInline(world,RAY_FLAG_NONE,1,centre);
    while(middle.Proceed()){}
    homogeneous=(middle.CommittedStatus()==COMMITTED_NOTHING)==(visible==mass);
   }
   if(homogeneous){
    if(visible==0.)return 0.;
    break;
   }
  }
 }
 float transmission=visible/mass;
 if(nearGuide && visible>0.)transmission*=guideTransmission(h.pos,source,x,y,dimensions().x>=512?64:32,visible<mass,core);
 return transmission;
}

// V5 opt-in using the last camera word. Only the incident visibility
// changes. The eight irradiance planes already include water transport.
// Model a scattered photon as two clear segments joined at one event.
// A path of length L with bend b at fraction u has midpoint offset
// u*(1-u)*L*b relative to the straight chord (small-angle solution).
// Both endpoints are fixed; the shadow contracts at physical contact.
bool scatteredPath(float3 source,float3 turn,float3 patch){
 float3 d=turn-source;
 float t=max(.0001,length(d));
 RayDesc first={source,.002,d/t,max(.0021,t)};
 RayQuery<RAY_FLAG_FORCE_OPAQUE|RAY_FLAG_ACCEPT_FIRST_HIT_AND_END_SEARCH> q;
 q.TraceRayInline(world,RAY_FLAG_NONE,3,first);
 while(q.Proceed()){}
 if(q.CommittedStatus()!=COMMITTED_NOTHING)return false;
 d=patch-turn;
 t=max(.0001,length(d));
 // Do not leave a blind spot on either side of the scattering event.
 RayDesc last={turn,0.,d/t,max(.0001,t-.00065-.00009*t)};
 RayQuery<RAY_FLAG_FORCE_OPAQUE|RAY_FLAG_ACCEPT_FIRST_HIT_AND_END_SEARCH> r;
 r.TraceRayInline(world,RAY_FLAG_NONE,3,last);
 while(r.Proceed()){}
 return r.CommittedStatus()==COMMITTED_NOTHING;
}
// Relative strength for conditioning visibility on the emergent angle.
// A compact envelope stands in for the textured spot in this ratio only.
float directionalPower(float a,bool fill){
 if(fill)return dish_weight(a,0.,true);
 float power=dish_weight(a,0.,false);
 if(mode==1. && paired>.5)power*=flood_gain(a);
 if(mode==0.)power+=42.*exp2(-96.*max(0.,1.-a));
 return power;
}
// V6 samples the unscattered column, in the same frame as the lamp.
// Tables 0..7 contain the total, 8..15 the pre-scatter distribution.
// 'v' points from the source to the receiver (cookie takes the opposite).
float3 angularField(float3 v,float a,float len,uint base){
 float level=column_level(len*a);
 uint i=min(6u,(uint)level);
 return lerp(samplePattern(-v,a,base+i),samplePattern(-v,a,base+i+1),level-float(i));
}
float3 keyIrradiance(float3 v,float a,float len,uint base){
 float3 wide=float3(1.,.895,.797)*1.07*dish_weight(a,0.,false)*falloff(len,1.82,14.);
 if(a<=.8345)return wide;
 return wide+float3(1.093,.897,.722)*69.*angularField(v,a,len,base)*falloff(len,1.82,21.);
}
static const float3 response=float3(.2126,.7152,.0722);
// Condition the ratio on the viewing chord. At the core, more of the
// energy arrives directly. At the outer shoulder more has scattered.
float bentFraction(float3 receiver,float oldFraction){
 float3 v=receiver-bulb;
 float len=max(.001,length(v));v/=len;
 float a=dot(aim,v);
 if(a<=.8345 || len<.15)return oldFraction;
 float3 total=keyIrradiance(v,a,len,0u);
 float3 ballistic=keyIrradiance(v,a,len,8u)*exp(-len*float3(.125,.157,.183));
 float energy=dot(response,total);
 return saturate(1.-(dot(response,ballistic)+(1.-oldFraction)*1.e-6)/(energy+1.e-6));
}
// Lambda is the luma average of the RGB rates in tools/current/scatter.py.
// Conditional on N>=1, the mean event count is tau/(1-exp(-tau)).
float opticalDepth(float d){return .1521*d;}
float2 forwardPaths(float3 pos,float3 source,float3 axis,float radius,
                    uint rank,bool fill,uint pairs){
 float3 chord=pos-source;
 float len=length(chord);
 if(len<.052 || dot(axis,chord)<.203*len)return 0.;
 float3 v=chord/len;
 float3 x=normalize(cross(axis,up));
 float3 y=cross(x,axis);
 float3 a=normalize(cross(v,y)),b=cross(a,v);
 float tau=opticalDepth(len);
 float gain=sqrt(tau/(1.-exp(-tau)));
 // Inverse CDF at (rank+1/2)/16 for the radial Gaussian mixture.
 // P(R>r)=.74 exp(-r^2/(2*.083^2))+.26 exp(-r^2/(2*.248^2)).
 const float bends[16]={
  .023898,.042270,.055814,.067670,.078796,.089694,.100728,.112243,
  .124648,.138527,.154862,.175614,.205634,.259169,.354374,.510502};
 float2 flux=0.;
 [loop]for(uint j=0;j<pairs;j++){
  uint k=(rank+7u*j)&15u;
  float u=(float((k*7u+2u+j*5u)&15u)+.5)/16.;
  float s,c;sincos((float((k*5u+j*3u)&15u)+.5)*.196349541+.267*float(fill),s,c);
  float3 offset=(c*a+s*b)*(len*bends[k]*gain*u*(1.-u));
  sincos(2.39996323*float(k)+1.31*j,s,c);
  float area=(float((k*11u+j*3u)&15u)+.5)/16.;
  float3 aperture=(x*c+y*s)*(radius*sqrt(floodPupil(fill)?floodArea(area):area));
  // Antithetic pairs cancel first moments. Do not animate this sequence.
  [loop] for(int i=0;i<2;i++){
   float signum=i==0?1.:-1.;
   float3 start=source+signum*aperture;
   float3 turn=lerp(start,pos,u)+signum*offset;
   float weight;
   if(paired>4.5 && mode==0. && !fill){
    // The finite aperture is integrated in the field. Do not broaden
    // it a second time by projecting the jittered sample from the rim.
    float3 e=normalize(chord+signum*offset/u);
    float a0=dot(axis,e);
    weight=dot(response,keyIrradiance(e,a0,len,8u));
   }else weight=directionalPower(dot(axis,normalize(turn-start)),fill);
   if(weight<=.00001)continue;
   flux.y+=weight;
   if(scatteredPath(start,turn,pos))flux.x+=weight;
  }
 }
 return flux;
}
float normalCode(float3 n){
 n/=max(1.e-6,dot(abs(n),float3(1.,1.,1.)));
 float2 v=n.xy;
 if(n.z<0.)v=(1.-abs(v.yx))*float2(v.x>0.?1.:-1.,v.y>0.?1.:-1.);
 return dot(round((v*.5+.5)*1023.),float2(1.,1024.));
}
uint scatterRank(uint2 xy){
 // 4x4 interleaving. The two lamps use different permutations.
 uint2 p=xy&3u;
 return ((p.x^p.y)&1u)*8u+(p.y&1u)*4u+((p.x^p.y)&2u)+(p.y>>1u);
}
bool bentShadows(){return paired>3.5 && spare>.5 && mode<2.;}

uint receiver(uint2 pixel,uint2 extent,uint count){
 float2 uv=(float2(pixel)+.5)/float2(extent)*2.-1.;
 float3 d=normalize(front+uv.x*tanH*right-uv.y*tanV*up);
 Hit h=nearest(eye,d,11.95);
 uint z=uint(round(h.t*dot(front,d)*4096.));
 uint packed=z<<16;
 if(bentShadows()){
  Result state=(Result)0;
  if(z>0){
   state.z=h.t*dot(front,d);
   state.E=float3(apertureVisibility(h,bulb,aim,.0325,count,false),
                  apertureVisibility(h,lamp2,axis2,.034,count,true),normalCode(h.n));
   uint rank=scatterRank(pixel);
   uint pairs=count==16u?2u:1u;
   float2 key=forwardPaths(h.pos,bulb,aim,.0325,rank,false,pairs);
   float2 fill=forwardPaths(h.pos,lamp2,axis2,.034,rank^11u,true,pairs);
   state.N=float3(key.x,fill.x,key.y);
   state.range=fill.y;
  }
  raw[pixel.y*extent.x+pixel.x]=state;
  return packed;
 }

 if(z>0 && mode<2.){
  float key=apertureVisibility(h,bulb,aim,paired>2.5?.0325:.014,count,false);
  float fill=apertureVisibility(h,lamp2,axis2,.034,count,true);
  packed|=uint(round(255.*key))|(uint(round(255.*fill))<<8);
 }
 return packed;
}
// The command list still dispatches blocks of 16 x 8 receivers.
// Work on one path per lane. Only the legacy non-forward path
// needs the packed 2-pixel result before the next dispatch.
groupshared uint odd55[64];
[numthreads(16,8,1)]
void visibility(uint3 t:SV_DispatchThreadID,uint lane:SV_GroupIndex){
 uint2 dim=dimensions();
 uint scale=dim.x>=512?3:2;
 uint2 extent=dim*scale;
 uint n=scale==3?16:8;
 uint z=0;
 if(t.x<extent.x)z=receiver(t.xy,extent,n);
 if(bentShadows())return;  // resolveForward will write every output pair.
 if((lane&1u)!=0u)odd55[lane>>1]=z;
 GroupMemoryBarrierWithGroupSync();
 if((lane&1u)==0u && t.x<extent.x){
  uint offset=dim.x*dim.y+32768u;
  image[offset+(t.y*extent.x+t.x)/2]=uint2(z,odd55[lane>>1]);
 }
}

// A second dispatch reuses the GI scratch allocation after its UAV barrier.
// Keep the physical disk's transfer at full sampling resolution. Only the
// angularly dispersed light shares path samples between nearby receivers.
// Keep the full footprint of each 16 x 8 block plus its 2-pixel halo.
// An invalid depth contributes zero weight, even outside the viewport.
groupshared float4 face55[240];
groupshared float4 transfer55[240];
groupshared uint half55[64];
uint resolvePoint(uint2 xy,uint2 extent,int centre55){
 Result mid=raw[xy.y*extent.x+xy.x];
 if(mid.z==0.)return 0u;
 uint z=uint(round(mid.z*4096.));
 float3 n=face55[centre55].xyz;
 float2 uv=(float2(xy)+.5)/float2(extent)*2.-1.;
 float3 ray=front+uv.x*tanH*right-uv.y*tanV*up;
 float3 surfacePos=eye+ray*mid.z;
 float2 len=float2(length(surfacePos-bulb),length(surfacePos-lamp2));
 float2 p=1.-exp(-.1521*len);
 if(paired>4.5 && mode==0.)p.x=bentFraction(surfacePos,p.x);
 float2 live=0.,energy=0.;
 float2 spacing=2.*float2(tanH,tanV)/float2(extent);
 float width=.0015+.90*mid.z*spacing.y;
 [loop]for(int j=-2;j<=2;j++){
  [loop]for(int i=-2;i<=2;i++){
   int k=centre55+i+j*20;
   float4 face=face55[k];
   if(face.w<=0.)continue;
   float4 flux=transfer55[k];
   // Distance to the centre tangent plane rejects unrelated receivers
   // even where the wall is almost parallel to the viewing ray.
   float3 offset=(face.w-mid.z)*ray+face.w*(float(i)*spacing.x*right-float(j)*spacing.y*up);
   float dz=dot(offset,n)/width;
   float du=(face.w-mid.z)/(.005+mid.z*.013);
   float dn=1.-saturate(dot(n,face.xyz));
   float w=exp2(-(.34*float(i*i+j*j)+dz*dz+du*du+9.*dn));
   live+=flux.xy*w;
   energy+=flux.zw*w;
  }
 }
 // No emitted power in the sample set means no estimate for this lobe.
 float2 through=(live+mid.E.xy*.00001)/(energy+.00001);
 float2 transmission=saturate(lerp(mid.E.xy,through,p));
 uint2 level=uint2(round(transmission*255.));
 return (z<<16)|(level.y<<8)|level.x;
}
[numthreads(16,8,1)]
void resolveForward(uint3 t:SV_DispatchThreadID,uint lane:SV_GroupIndex,uint3 local:SV_GroupThreadID){
 uint2 dim=dimensions();
 uint2 extent=dim*(dim.x>=512?3:2);
 int2 base55=int2(t.xy-local.xy)-2;
 for(uint k=lane;k<240u;k+=128u){
  int2 q=base55+int2(k%20u,k/20u);
  Result r=(Result)0;
  if(all(q>=0)&&all(q<int2(extent)))r=raw[q.y*extent.x+q.x];
  face55[k]=float4(unpackNormal(uint(r.E.z)),r.z);
  transfer55[k]=float4(r.N,r.range);
 }
 GroupMemoryBarrierWithGroupSync();
 uint value=0;
 if(t.x<extent.x)value=resolvePoint(t.xy,extent,int(local.x+2u+(local.y+2u)*20u));
 if((lane&1u)!=0u)half55[lane>>1]=value;
 GroupMemoryBarrierWithGroupSync();
 if((lane&1u)==0u && t.x<extent.x){
  uint offset=dim.x*dim.y+32768u;
  image[offset+(t.y*extent.x+t.x)/2]=uint2(value,half55[lane>>1]);
 }
}

// Gradient of a gravity-capillary height field. Distances in metres,
// omega^2 = g |k| + sigma |k|^3 / rho. Short waves have less slope
// energy, with sub-pixel filtering over the housing shutter.
// Heights, metric slopes and symmetric Hessian (xx,xz,zz) of the same
// finite-fetch capillary field on the camera and emitter paths.
// Compact parabolic distribution on the Snell discriminant k. The
// normalization is 3/4*(1-x*x), var(x)=1/5. Integrate q=sqrt(k) so
// even a grazing sliver has a finite, continuous transmission moment.
float2 critical68(float ci,float eta,float radius68){
 float mid=1.-eta*eta*(1.-ci*ci);
 if(mid+radius68<=0.)return float2(0.,0.);
 float ct=sqrt(max(.0,mid));
 float rs68=(eta*ci-ct)/max(.00001,eta*ci+ct);
 float rp68=(ci-eta*ct)/max(.00001,ci+eta*ct);
 float direct68=1.-.5*(rs68*rs68+rp68*rp68);
 if(mid>=3.*radius68)return float2(direct68,ct);
 float lo=sqrt(max(.0,mid-radius68)),hi=sqrt(min(1.,mid+radius68));
 float4 q=.5*(lo+hi)+.5*(hi-lo)*float4(-.861136312,-.339981044,.339981044,.861136312);
 float4 aa=sqrt(1.-(1.-q*q)/(eta*eta));
 float4 s=(eta*aa-q)/(eta*aa+q);
 float4 p=(aa-eta*q)/(aa+eta*q);
 float4 x68=(q*q-mid)/radius68;
 float4 mass68=float4(.347854845,.652145155,.652145155,.347854845)*q*(.75*(hi-lo)/radius68);
 float4 w68=mass68*(1.-x68*x68)*(1.-.5*(s*s+p*p));
 float weight68=dot(w68,float4(1.,1.,1.,1.));
 float exit68=smoothstep(2.,3.,mid/radius68);
 float trans=lerp(weight68,direct68,exit68);
 float moment=lerp(dot(w68,q),direct68*ct,exit68);
 return float2(clamp(trans,.0,1.),moment/max(.00000001,trans));
}
struct Wave57 {
 float drive72;
 float speed68;
 float2 rate68;
 float fetch68;
 float z;
 float2 g;
 float3 c;
};
// The Fourier amplitude of a submerged disturbance decays as exp(-k*z).
// Average its energy over an exponential depth distribution (mean 2 cm)
// and a 9% surface contribution. Source energy is a model assumption.
// The coefficients below include sqrt(.09+.91/(1+.04*|k|)) once.
// See tools/lip/source62.py for the old spectrum and a numerical check.
void mode57(inout Wave57 s,float2 q,float t,float seed,float span,float2 k,
            float omega,float theta,float offset,float amp,float scale2){
 float phase=dot(q,k)-omega*t+theta+offset*seed;
 float a=amp*span*rsqrt(span*span+scale2);
 float h=a*sin(phase);
 s.z+=h;
 s.g+=a*cos(phase)*k;
 s.speed68-=omega*a*cos(phase);
 s.rate68+=omega*h*k;
 s.c-=h*k.xxy*k.xyy;
}
Wave57 surface57(float2 q,float t,float seed){
 float span=max(.015,(capPlane.w-.001)/1.053);
 Wave57 s;
 s.speed68=0.;
 s.rate68=float2(0.,0.);
 s.z=0.;
 s.g=float2(0.,0.);
 s.c=float3(0.,0.,0.);
 // Split long-wave elevation power across opposing directions within
 // each fetch band. Each companion uses its own capillary dispersion.
 mode57(s,q,t,seed,span,float2(7.80000,3.40000),9.138729,0.830000,1.010000,0.000727374639,1.48453028);
 mode57(s,q,t,seed,span,float2(2.40000,-11.80000),10.874519,1.930000,2.664000,0.000517560560,0.74124132);
 mode57(s,q,t,seed,span,float2(-13.60000,-6.40000),12.153096,5.230000,1.318000,0.000496013168,0.47574359);
 mode57(s,q,t,seed,span,float2(-6.30000,18.80000),13.966936,4.446815,2.972000,0.00036891132,0.27339555);
 mode57(s,q,t,seed,span,float2(27.40000,10.70000),17.041576,5.863630,1.626000,0.00023949675,0.12421842);
 mode57(s,q,t,seed,span,float2(16.80000,-34.10000),19.414287,3.197260,3.280000,0.00016397601,0.07437804);
 mode57(s,q,t,seed,span,float2(-50.40000,25.75000),23.841453,2.730890,1.934000,0.00005971179,0.03355371);
 mode57(s,q,t,seed,span,float2(-12.50000,-62.80000),25.441424,4.464520,3.588000,0.00004420664,0.02621406);
 mode57(s,q,t,seed,span,float2(83.80000,28.60000),30.317932,2.114965,2.242000,0.00002282370,0.01370848);
 mode57(s,q,t,seed,span,float2(-64.80000,108.00000),37.161869,1.965410,3.896000,0.00001343349,0.00677550);
 mode57(s,q,t,seed,span,float2(9.80000,-164.00000),43.983498,4.015855,2.550000,0.00000723660,0.00398191);
 mode57(s,q,t,seed,span,float2(216.00000,-38.00000),54.032207,1.983115,1.204000,0.00000285795,0.00223451);
 mode57(s,q,t,seed,span,float2(-5.75000,-1.70000),7.670518,2.472000,2.852000,0.000551464708,1.48453028);
 mode57(s,q,t,seed,span,float2(-1.70000,8.95000),9.456445,4.950000,1.281000,0.000363229190,0.74124132);
 mode57(s,q,t,seed,span,float2(9.18000,6.43000),10.490573,3.167000,2.131000,0.000317002751,0.47574359);
 Packet75 ripple75=impact75(q,int(seed),float3(0.,0.,0.));
 s.z+=ripple75.z;
 s.g+=ripple75.g;
 s.c+=ripple75.h;
 s.speed68+=ripple75.speed;
 s.rate68+=ripple75.rate;
 s.drive72=s.z;
 Envelope58 e= envelope58(q,int(seed));
 float3 cross58=s.g.xxy*e.g.xyy+s.g.xyy*e.g.xxy;
 s.c=s.c*e.a+e.c*s.z+cross58;
 s.g=s.g*e.a+e.g*s.z;
 s.rate68=s.rate68*e.a+e.g*s.speed68;
 s.speed68*=e.a;
 s.fetch68=e.a;
 s.z*=e.a;
 return s;
}
// Differential of the cosine at the displaced intersection. dx68 and
// dy68 are metres on the nominal horizontal plane for one sensor pixel.
// The time differential follows the SAME eye ray as the surface moves.
float footprint68(Wave57 surf,float3 V,float3 N,float ci,float dist68,float2 dx68,float2 dy68,float pin68){
 float2 jac68=(V.xz-ci*N.xz)*(-N.y);
 float2 bend68=float2(dot(surf.c.xy,jac68),dot(surf.c.yz,jac68));
 float slide68=dot(bend68,V.xz)/max(.08,-V.y+dot(surf.g,V.xz));
 float2 grad68=(ci*V.xz-N.xz)/max(.06,dist68)+pin68*(bend68-slide68*surf.g);
 float2 pixel68=float2(dot(grad68,dx68),dot(grad68,dy68));
 // The legacy forward-shadow flag is 1. New dual-lamp packets also
 // supply the shutter duration as its fractional part, in seconds.
 float duration74=(spare>1.0001 && spare<1.04)?(spare-1.):1./60.;
 float shutter68=pin68*(dot(jac68,surf.rate68)-slide68*surf.speed68)*duration74;
 // Convert reflected-direction variance to slope variance for a small
 // tilt in the plane of incidence. The 1/4 prior matches the emitter
 // image and fades with the squared water-height envelope.
 float micro68=pin68*surf.fetch68;
 float var68=(dot(pixel68,pixel68)+shutter68*shutter68)/12.
          +.000011*micro68*micro68*dot(jac68,jac68);
 return clamp(3.553778*ci*sqrt(5.*var68),.00025,.054);
}

// The aperture-to-ceiling path first solves for a flat initial estimate.
// The metric, normal and curvature all come from the same wave spectrum.
// The water-only distance sets attenuation. Visibility is per subaperture.
// Trace toward the dry ceiling, excluding only an endpoint shell sized
// for float precision and the local angle. Never search past the receiver.
bool drySegment56(float3 pivot,float3 toRoof,float distance56,float normalCos56){
 float exit56=distance56-.00012/max(.20,normalCos56);
 if(exit56<=.00013)return true;
 RayDesc ray={pivot,.00012,toRoof,exit56};
 RayQuery<RAY_FLAG_FORCE_OPAQUE|RAY_FLAG_ACCEPT_FIRST_HIT_AND_END_SEARCH> query;
 query.TraceRayInline(world,RAY_FLAG_NONE,3,ray);
 while(query.Proceed()){}
 return query.CommittedStatus()==COMMITTED_NOTHING;
}
Hit damp79(Hit h,float ha){
 // Moisture retained close to the free surface. Preserve the
 // variation of the encoded rock. A water skin has F0 ~ .0204
 // against air. Exposed mineral grains reflect more at the surface.
 float wet71=(1.-smoothstep(.005,.155,ha))*(.77+.23*saturate(-h.geom.y));
 float stone71=.035+.021*saturate(4.8*(h.spec-.094));
 // The interface suppresses diffuse backscatter from saturated pores.
 // Fold the porosity model into the refracted connection only once.
 float3 rho71=saturate(h.color);
 float3 a71=.5*(1.-rho71)*(1.-rho71);
 float3 s71=rho71*(1.-wet71*lerp(.32,.64,saturate(2.*h.rough-.55)));
 h.color=s71/max(.00001,s71+a71+sqrt(a71*(a71+2.*s71)));
 h.spec=sqrt(lerp(stone71,.0204,wet71)/.16);
 h.rough=clamp(lerp(h.rough,.71*h.rough,wet71),.278,.875);
 return h;
}
float y89(float3 c){return dot(c,float3(.2126,.7152,.0722));}
float4 source89(Hit h,float3 view,float2 disk,bool fill,float3 beta, SurfacePath42 layers){
 const float eta=1.333;
 float3 dir=fill?axis2:aim;
 float3 u=pupilFrame72(dir,fill);
 if(floodPupil(fill)){
  float norm2=dot(disk,disk);
  disk*=sqrt(floodArea(norm2)/max(1.e-10,norm2));
 }
 float3 source=(fill?lamp2:bulb)+(fill?.034:.0325)*(disk.x*u+disk.y*cross(dir,u));
 float hw=capPlane.y-source.y, ha=h.pos.y-capPlane.y;
 if(hw<.001||ha<.0001)return 0.;
 float2 delta=h.pos.xz-source.xz;
 float D=length(delta);
 float lo=0., hi=min(1.,hw*1.135/max(1.e-6,D));
 // Monotone residual n_w sin(theta_w) - n_a sin(theta_a).
 // At sub-millimetre separations the last horizontal interval in
 // air matters. A metre-wide bracket now ends below a few micrometres.
 [unroll]for(uint it=0;it<20;it++){
  float mid=.5*(lo+hi);
  float x=D*mid,y=D-x;
  if(eta*x*rsqrt(hw*hw+x*x) > y*rsqrt(ha*ha+y*y))hi=mid;else lo=mid;
 }
 // Stationary optical length on a curved graph. Use a receiver-relative
 // coordinate so that millimetre air legs keep their precision at 100 m.
 float2 offset57=(.5*(lo+hi)-1.)*delta;
 float2 center57=h.pos.xz+offset57;
 Wave57 wave57=surface57(center57,capInfo.y,capInfo.z);
 float2 delta57=0.;
 float3 Q57=0.,S57=0.,G57=0.;
 float cw=0.,ca=0.,lw=0.,la=0.,area=0.;
 float2 slope57=0.;
 float3 normal57=0.;
 float z57=0.;
 // Each Newton step starts with the local quadratic, then re-samples
 // the field after the long first step. Neither leg may pass the wall.
 [loop] for(uint pass57=0;pass57<5;pass57++){
  if(pass57==1u||pass57>=3u){
   offset57+=delta57;
   center57=h.pos.xz+offset57;
   wave57=surface57(center57,capInfo.y,capInfo.z);
   delta57=0.;
  }
  float2 bend57=float2(dot(wave57.c.xy,delta57),dot(wave57.c.yz,delta57));
  slope57=wave57.g+bend57;
  z57=wave57.z+dot(delta57,wave57.g+.5*bend57);
  float2 p57=offset57+delta57;
  Q57=float3(p57.x,z57-ha,p57.y);
  S57=float3(delta.x+p57.x,z57+hw,delta.y+p57.y);
  lw=max(.00001,length(S57));la=max(.00001,length(Q57));
  Q57/=la;S57/=lw;
  normal57=float3(-slope57.x,1.,-slope57.y);
  float inv57=rsqrt(dot(normal57,normal57));
  cw=dot(normal57,S57)*inv57;ca=-dot(normal57,Q57)*inv57;
  if(min(cw,ca)<.001)return 0.;
  float2 A57=S57.xz+S57.y*slope57;
  float2 B57=Q57.xz+Q57.y*slope57;
  float2 J57=eta*A57+B57;
  float3 metric57=float3(1.,0.,1.)+slope57.xxy*slope57.xyy;
  float3 flat57=(eta/lw)*(metric57-A57.xxy*A57.xyy)+(1./la)*(metric57-B57.xxy*B57.xyy);
  // Bound the concentration at a fold. The finite emitter, shutter
  // and pixel footprints smooth unresolved secondary stationary paths.
  float3 curv57=(eta*S57.y+Q57.y)*wave57.c;
  float flatDet=max(1.e-8,flat57.x*flat57.z-flat57.y*flat57.y);
  float tr57=(curv57.x*flat57.z+curv57.z*flat57.x-2.*curv57.y*flat57.y)/flatDet;
  float det57=(curv57.x*curv57.z-curv57.y*curv57.y)/flatDet;
  float strength57=sqrt(max(0.,tr57*tr57-2.*det57));
  G57=flat57+curv57*rsqrt(1.+2.40*strength57*strength57);
  float hess57=max(.2*flatDet,G57.x*G57.z-G57.y*G57.y);
  // A finite Newton step sometimes stops at a non-stationary crossing
  // beside the critical angle. Retry on the true wave before rejection.
  float k89=1.-eta*eta*max(0.,1.-cw*cw);
  float residual89=dot(J57,J57);
  if(pass57>=2u && ((k89>0. && residual89<1.e-6)||pass57==4u)){
   if(k89<=0. || residual89>.0001)return 0.;
   // dOmega_source / dA_air from the determinant of the optical
   // Hessian. Reduce exactly to the planar beam law when g and H vanish.
   float scale57=(lw+la)/(lw*la);
   area=scale57*scale57*cw*ca*dot(normal57,normal57)/hess57;
   break;
  }
  float2 step57=float2(G57.z*J57.x-G57.y*J57.y,G57.x*J57.y-G57.y*J57.x)/hess57;
  delta57-=step57*min(1.,.021/max(.00001,length(step57)));
 }
 float3 pivot=float3(h.pos.x+offset57.x+delta57.x,capPlane.y+z57,h.pos.z+offset57.y+delta57.y);
 float aperture=mask51(pivot);
 if(aperture<.001)return 0.;
 float3 L=Q57, water=-S57;
 float dist=lw+la;
 float cosLight=dot(h.n,L),a=-dot(dir,water);
 if(cosLight<=.001||dot(h.geom,L)<=0.||a<=.203||dist>=emitterEnd70(fill))return 0.;
 float ct89=sqrt(max(0.,1.-eta*eta*max(0.,1.-cw*cw)));
 float rs=(eta*cw-ct89)/(eta*cw+ct89),rp=(cw-eta*ct89)/(cw+eta*ct89);
 float transmit=1.-.5*(rs*rs+rp*rp);
 float3 power=0.;
 bool spot=mode==0.;
 if(spot){
  if(fill){
   power=float3(.69,.886,1.)*2.14*dish_weight(a,0.,true)*falloff(dist,1.51,12.);
  }else{
   power=float3(1.,.895,.797)*1.07*dish_weight(a,0.,false)*falloff(dist,1.82,14.);
   if(a>.8345)power+=float3(1.093,.897,.722)*69.*cookie(water,a,dist)*falloff(dist,1.82,21.);
  }
 }else{
  power=fill?float3(.753,.847,1.)*5.787376*dish_weight(a,0.,true)*falloff(dist,1.19,12.):
             float3(1.,.895,.797)*7.60000*flood_gain(a)*dish_weight(a,0.,false)*falloff(dist,1.42,14.);
 }
 if(all(power==0.))return 0.;
 if(!drySegment56(pivot,-L,la,dot(h.geom,L))||!clearPath(pivot,water,lw))return 0.;
 // Rough, damp air/stone surface. L/n^2 is invariant through
 // refraction. The eye-side (1-F) is resolved once per display pixel.
 h=damp79(h,ha);
 float lobe89;
 float3 material89=lobes89(h,view,L,lobe89),gloss89;
 float3 total89=connect89(lamp94(power),material89,layers,lw,0.,0.,beta,fill,spot,lobe89,gloss89);
 return cosLight*(eta*eta*aperture*transmit*area)*float4(total89,y89(gloss89));
}
float3 drySource51(Hit h,float3 view,float2 disk,bool fill,float3 beta, SurfacePath42 layers){
 return source89(h,view,disk,fill,beta,layers).xyz;
}
uint2 halves51(float4 r){
 return uint2(f32tof16(r.x)|(f32tof16(r.y)<<16),f32tof16(r.z)|(f32tof16(r.w)<<16));
}
// Sample the reflected rock with the same spectral product as the main
// diffuse integrator. Keep this term separate from the lamp image and
// the sharp shadow test. No screen-space rays enter this estimate.
// Symmetric equal-area pupil. Do not tie the light position to a
// subray index: a projected penumbra would repeat on a 2x2 lattice.
float2 aperture53(uint i){
 float ss,cc;
 sincos(float(i&3u)*2.39996323+.316,ss,cc);
 return float2(cc,ss)*sqrt(.125+.25*float(i&3u))*(i<4u?1.:-1.);
}
// A lamp reflected from a finite air pocket lights the visible submerged
// rock even if the camera is looking away from that pocket. Reject at
// the flat crossing with an aperture margin *before* evaluating waves.
bool possible79(float3 p,float3 port){
 float a=capPlane.y-p.y, b=capPlane.y-port.y;
 if(a<=0. || b<=-.034)return false;
 float2 delta=port.xz-p.xz;
 float z=max(.0001,a+max(0.,b));
 float2 offset=(p.xz-capPlane.xz)+(a/z)*delta;
 float margin=.035*(1.+length(delta)/max(.04,z-.034));
 return all(abs(offset)<.53*capPlane.w+margin);
}
[numthreads(8,8,1)]
void cast79(uint3 tid:SV_DispatchThreadID){
 uint2 dim=dimensions();
 uint i=tid.y*dim.x+tid.x;
 Result surface=raw[i];
 if(surface.range<=0. || mode>=2. || paired<=4.5)return;
 float2 uv=(float2(tid.xy)+.5)/float2(dim)*2.-1.;
 float3 V=normalize(front+uv.x*tanH*right-uv.y*tanV*up);
 float3 pos=eye+V*surface.range;
 bool key=possible79(pos,bulb),fill=possible79(pos,lamp2);
 if(!(key||fill))return;
 // Recover the actual facet for sidedness, the shadow bias and
 // rough diffuse response. Same ray as transport(), same TLAS.
 Hit h=nearest(eye,V,11.9);
 if(h.t<=0.)return;
 float baseline=length(bulb-h.pos);
 float depth=smoothstep(2.,15.,-.5*(eye.y+h.pos.y));
 float3 beta=lerp(float3(.267,.128,.093),float3(.303,.145,.087),depth)+haze*float3(.68,.6392,.5644);
 SurfacePath42 media=receiver42(h.t);
 uint count=dim.x>=512u?8u:2u;
 float3 sum=0.;
 // Opposite samples on the same disc. Spatial stratification for live
 // rendering, resolved by the existing normal/depth-aware GI filter.
 uint phase=hash(i)&3u;
 [loop]for(uint j=0u;j<count;j++){
  float2 disk=aperture53(count==8u?j:phase+4u*j);
  if(key)sum+=connectLamp79(h,-V,0.,baseline,disk,false,beta,true,media,true);
  if(fill)sum+=connectLamp79(h,-V,0.,baseline,disk.yx,true,beta,true,media,true);
 }
 surface.E+=sum*(capInfo.w/float(count));
 raw[i]=surface;
}
// One diffuse air-space bounce between the ceiling and the side wall.
// Only the submerged source leg and the final lens leg absorb water.
// Do not cross the moving boundary or continue through an opaque lip.
float3 roofReturn79(Hit roof,float3 view,float3 beta,SurfacePath42 path,bool cinema){
 float high=roof.pos.y-capPlane.y;
 if(high<=.002)return 0.;
 roof=damp79(roof,high);
 float3 total=0.;
 uint count=cinema?8u:4u;
 float3 start=roof.pos+roof.geom*.00032;
 // Fixed cosine quadrature, symmetric and independent of the tile ID.
 [loop]for(uint k=0u;k<count;k++){
  uint s=cinema?k:((k&1u)*2u+((k>>1u)*4u));
  float2 disk=aperture53(s);
  float u=cinema?dot(disk,disk):(.25+.5*(k&1u));
  // Parallel-transport the two disc axes from -Y to the actual roof
  // normal. Continuous across sloping facets near |n.y| = .87.
  float3 n=roof.n;
  float r=rcp(max(.00001,1.-n.y));
  float3 ex=float3(1.-r*n.x*n.x,n.x,-r*n.x*n.z);
  float3 ez=float3(-r*n.x*n.z,n.z,1.-r*n.z*n.z);
  if(n.y>.99998){ex=normalize(cross(n,float3(0,0,1)));ez=cross(n,ex);}
  float ss,cc;
  sincos(6.283185307*(.137+.381966*float(s&3u)+(s<4u?0.:.5)),ss,cc);
  float3 wi=normalize(sqrt(1.-u)*n+sqrt(u)*(cc*ex+ss*ez));
  if(dot(wi,roof.geom)<=.0)continue;
  float limit=min(6.,1.5*capPlane.w);
  if(wi.y<-.0001)limit=min(limit,(start.y-capPlane.y-.001)/(-wi.y));
  if(limit<=.0003)continue;
  Hit other=firstStone56(start,wi,limit,.00015);
  if(other.t<=.0)continue;
  // The analytical surface is millimetric. Test all shallow segments
  // against its actual height; higher segments clear the entire field.
  float bottom=min(start.y,other.pos.y)-capPlane.y;
  if(bottom<=.001)continue;
  if(bottom<.014){
   bool submerged=false;
   // Sample only the part within 14 mm of mean water level. Use a
   // finer grid for long grazing segments. Above 32 probes, reject
   // unresolved grazing rays rather than leaking light through water.
   float3 low=start.y<other.pos.y?start:other.pos;
   float3 upDir=start.y<other.pos.y?wi:-wi;
   float len=min(other.t,(.014-bottom)/max(1.e-7,upDir.y));
   uint steps=max(2u,uint(ceil(len/.011)));
   if(steps>32u)continue;
   [loop]for(uint step79=0;step79<=steps;step79++){
    float3 p=low+upDir*(len*(float(step79)/float(steps)));
    if(p.y<=capPlane.y+surface57(p.xz,capInfo.y,capInfo.z).z+.00015){submerged=true;break;}
   }
   if(submerged)continue;
  }
  other=coated91(other,roof.t+other.t,.00215);
  path.a=roof.color*continuation94(roof,view,wi);
  float2 pupil=aperture53((s*3u+1u)&7u);
  float3 a=drySource51(other,-wi,pupil,false,beta,path)+drySource51(other,-wi,pupil.yx,true,beta,path);
  total+=a;
 }
 return total*smoothstep(.002,.009,high)/float(count);
}
// Virtual-source connection at a scattering point in water. In the
// unfolded frame the lamp to pivot to sample path is a straight line.
// Its two true segments must pass separate visibility tests. Use
// absolute exposure units identical to the raster volume integral.
// BEGIN CIE derived 57-band coefficients (CC BY-SA 4.0).
// Same fits as game/water_path.gdshaderinc. Sources in win/试玩说明.md.
float3 beam_torch41(float u){
 return float3(0.930669873,0.892441854,0.808213779)+u*(float3(-0.307300765,-0.059234323,0.038072165)+u*(float3(-0.030235669,0.000581453,-0.009218210)+u*(float3(-0.058924409,0.002726872,0.002907288)+u*(float3(-0.008565517,-0.001875851,-0.001028178)+u*(float3(-0.003001148,0.000685582,0.000299461))))));
}
float3 beam_fill41(float u){
 return float3(0.698266736,0.922768592,1.143416043)+u*(float3(-0.359623569,-0.060721707,0.038499290)+u*(float3(-0.083088386,0.001205118,-0.008386841)+u*(float3(-0.066659679,0.001888728,0.002529900)+u*(float3(-0.011732212,-0.001437786,-0.000867859)+u*(float3(-0.003238592,0.000527783,0.000249025))))));
}
// END CIE derived coefficients
// A scatterer and its reflection see the same spectrum for equal path
// lengths. The matrix fits are shared with the primary camera column.
float3 particle_tint53(float span,bool video,float narrow){
 float u41=clamp(span/6.-1.,-1.,1.);
 float3 c41=video?beam_fill41(u41)*float3(.60,.952,1.293):beam_torch41(u41)*float3(1.052,1.014,1.106);
 float3 old41=video?(narrow>.5?float3(.69,.886,1.):float3(.753,.847,1.)):float3(1.,.895,.797);
 const float3 y53=float3(.2126,.7152,.0722);
 float3 gain41=c41/old41*(dot(old41,y53)/max(.001,dot(c41,y53)));
 return lerp(float3(1.,1.,1.),gain41,video?.78:.87);
}
float3 phase_colour53(bool video,float narrow,float fines){
 float3 tint=video?float3(.90,1.05,1.21):lerp(float3(.96,1.,1.09),float3(.889,.942,1.014),narrow);
 return lerp(tint,float3(1.,1.,1.),fines);
}
float3 poolSource53(float3 x,float3 dir,float distanceFromPlane,float3 beta,float eyeLeg,
                    bool video,float2 disk,float aperture){
 float3 axis=video?axis2:aim;
 float3 U=pupilFrame72(axis,video);
 float3 port=(video?lamp2:bulb)+aperture*(disk.x*U+disk.y*cross(axis,U));
 float above=capPlane.y-port.y;
 float level=capPlane.y-x.y;
 if(min(above,level)<.0001)return 0.;
 float3 L=port-x;
 L.y=above+level;
 float s=length(L);
 L/=s;
 float3 back=L*float3(1.,-1.,1.);
 float h=level/L.y;
 float3 pivot=x+h*L;
 float3 normal71=float3(0.,1.,0.);
 float mirror=reflected57(pivot,L,h,s,aperture,back,normal71);
 float a=-dot(back,axis);
 if(a<(video?.212:.336)||s>=emitterEnd70(video))return 0.;
 if(mirror<.0002)return 0.;
 bool spot=mode==0.;
 float3 power;
 if(video){
  power=spot?float3(.69,.886,1.)*2.14*falloff(s,1.51,12.):float3(.753,.847,1.)*5.787376*falloff(s,1.19,12.);
  power*=dish_weight(a,s,true);
 }else if(spot){
  power=float3(1.,.895,.797)*1.07*dish_weight(a,s,false)*falloff(s,1.82,14.);
  if(a>.8345)power+=float3(1.093,.897,.722)*69.*cookie(back,a,s)*falloff(s,1.82,21.);
 }else{
  power=float3(1.,.895,.797)*7.60000*flood_gain(a)*dish_weight(a,s,false)*falloff(s,1.42,14.);
 }
 if(all(power==0.))return 0.;
 if(!clearPath(x,L,h)||!clearPath(pivot,back,s-h))return 0.;
 // Mean cosine broadens with the subtended area of the emitter.
 float mu=clamp(dot(L,dir),-1.,1.);
 float g=.91*rsqrt(1.+.5*aperture*aperture/(s*s));
 float2 gg=float2(g,-.39);
 float2 m=1.+gg*gg-2.*gg*mu;
 float2 hg=(1.-gg*gg)*rsqrt(m)/m;
 float phase=dot(float2(.953,.017),hg)+.0225*(1.+mu*mu);
 // Distances before the surface on the eye leg have negative sign.
 // The compositor will attenuate by the whole eye leg after sampling.
 float3 excess=float3(.008,.017,.019)+haze*float3(.32,.36,.43);
 // The compositor still supplies beta*eyeLeg. The extra particulate
 // attenuation must include only the distance actually covered from
 // the source to the event and from that event to the eye.
 float3 tau=beta*(s+distanceFromPlane)+excess*(s+distanceFromPlane+eyeLeg);
 // Colour the scattered light once. The signed sample offset shortens
 // the eye leg before the interface and lengthens it beyond the mirror.
 float path70=max(0.,s+distanceFromPlane+eyeLeg);
 float narrow70=spot?1.:0.;
 float3 spectral70=particle_tint53(path70,video,narrow70)*phase_colour53(video,narrow70,haze);
 return exp(-tau)*phase*min(190.,power)*mirror*spectral70;
}
float3 foldedColumn53(float3 start,float3 w,float span,bool nearLeg,uint count){
 float3 sum=0.;
 float3 beta=lerp(float3(.267,.128,.093),float3(.303,.145,.087),smoothstep(2.,15.,-start.y))
             +haze*float3(.68,.6392,.5644);
 float eyeLeg=nearLeg?span:length(start-eye);
 // Cluster nodes at the interface where the image of the emitter
 // subtends the largest angle. Alternate antipodal pupil samples.
 [loop] for(uint k=0;k<count;k++){
  float u=(float(k)+.5)/float(count);
  float s=u*u*span;
  float dt=2.*u*span/float(count);
  float3 x=start+w*s;
  float3 dir=nearLeg?-w:w;
  float d=nearLeg?-s:s;
  float q=.25+.5*float((k>>1)&1u);
  float2 disk=(k&2u)?float2(.3826834,.9238795):float2(.9238795,-.3826834);
  if(k&1u)disk=-disk;
  float3 col=poolSource53(x,dir,d,beta,eyeLeg,false,disk*sqrt(floodPupil(false)?floodArea(q):q),.0325);
  col+=poolSource53(x,dir,d,beta,eyeLeg,true,disk.yx*sqrt(q),.034);
  sum+=col*dt;
 }
 return sum*(.925*.25)*(float3(.010,.016,.020)+haze*float3(.105,.085,.064));
}
float3 poolIndirect52(Hit first,float3 view,float3 beta,float lensDistance,
                      uint id,uint sub,uint paths,uint turns){
 float3 sum=0.,peak=0.;
 float mass=0.,high=0.;
 uint seed=hash(id+uint(capInfo.z)*153407u);
 float2 rot=float2(two(seed),two(seed^0xa6312f45u));
 float2 lightRot=float2(two(seed^0xb027a2f9u),two(seed^0x6a58c275u));
 [loop] for(uint s=0;s<paths;s++){
  // Across four subpixels, interleave a single 16-direction stratum.
  // The random shift is tied to the cap, never to a frame or atlas slot.
  uint sampleIndex=(turns==3u)?(4u*s+sub):s;
  float2 xi=frac(rot+float2((float(s)+.25*float(sub))/float(paths),
                       float(reversebits(s))*2.3283064365e-10+.0625*float(sub)));
  Hit prev=first;
  SurfacePath42 layers=receiver42(lensDistance);
  float3 wo=view,value=0.;
  float travelled=first.t;
  [loop] for(uint k=0;k<turns;k++){
   float3 w=hemisphere(prev.n,xi);
   if(dot(prev.geom,w)<.001)break;
   Hit secondary=nearest(prev.pos+prev.geom*.0011,w,6.7);
   if(secondary.t<=0.)break;
   secondary=coated91(secondary,travelled+secondary.t,.00215);
   float3 tint=prev.color*continuation94(prev,wo,w);
   if(k==0)layers.a=tint;else if(k==1)layers.b=tint;else layers.c=tint;
   travelled+=secondary.t;
   float2 pupil=frac(lightRot+float(sampleIndex)*float2(.754877666,.569840296)
                        +float(k)*float2(.381966011,.414213562));
   float si,co;sincos(6.283185307*pupil.x,si,co);
   float2 disk=sqrt(pupil.y)*float2(co,si);
   value+=solveLight42(secondary,-w,travelled,0.,disk,false,beta,false,layers)
         +solveLight42(secondary,-w,travelled,0.,disk,true,beta,false,layers);
   if(travelled>7.)break;
   uint next=seed+sampleIndex*22347u+k*4337u;
   xi=float2(two(next+2149u),two(next+273517u));
   prev=secondary;wo=-w;
  }
  float m=max(max(value.r,value.g),value.b);
  peak=m>high?value:peak;
  high=max(high,m);mass+=m;sum+=value;
 }
 // A very small specular hit should not light an entire patch. As in
 // transport(), keep a linear mean when several paths agree.
 float tail=max(0.,2.*high-mass-1.);
 return max(float3(0.,0.,0.),sum-peak*(tail*tail/((1.+tail)*max(high,1.e-6))))/float(paths);
}
// One scattering event between a broad lamp and the actual reflected
// limestone receiver. This is surface light: neither the visible column
// nor the lamp image is part of the estimator. In spot mode the measured
// cookie already contains its own angular redistribution.
float3 relight64(Hit h,float3 wo,float3 beta,SurfacePath42 layers,bool video,bool film){
 float3 lamp=video?lamp2:bulb;
 float3 axis=video?axis2:aim;
 float3 chord=h.pos-lamp;
 float len=length(chord);
 if(len<.08 || len>=(video?12.:14.) || max(h.pos.y,lamp.y)>capPlane.y)return 0.;
 float3 w=chord/len;
 if(dot(w,axis)<-.25 || dot(w,h.geom)>.6)return 0.;
 // Transport a lamp tangent to the chord by the shortest rotation.
 // The backward rejection above keeps 1+dot(axis,w) >= .75.
 float3 tangent=(!video && paired>2.5)?lampRight:cross(axis,up);
 if(dot(tangent,tangent)<1.e-6)tangent=cross(axis,right);
 float3 e=normalize(tangent-axis*dot(tangent,axis));
 float3 X=e-(axis+w)*(dot(e,w)/(1.+dot(axis,w))),Y=cross(w,X);
 float3 sum=0.;
 uint pairs=film?5u:2u;
 // Sample longitudinal distance u and HG probability, with each
 // azimuth paired to its opposite. Do not rotate this set per frame.
 [loop]for(uint i=0u;i<pairs;i++){
  float u=(float(i)+.5)/float(pairs);
  uint rank=film?(i*3u+1u)%5u:1u-i;
  float prob=.90*(float(rank)+.5)/float(pairs);
  float k=.1719/(1.91-1.82*prob);
  float c=(1.8281-k*k)/1.82;
  float s=sqrt(saturate(1.-c*c));
  float disc=sqrt(c*c+4.*u*(1.-u)*s*s);
  // q is radial distance in chord lengths. 1/disc is the solid-angle
  // Jacobian after factoring out the direct inverse-square falloff.
  float q=2.*u*(1.-u)*s/(c+disc);
  float r1=sqrt(u*u+q*q);
  float r2=sqrt((1.-u)*(1.-u)+q*q);
  float3 excess=exp(-beta*(len*max(0.,r1+r2-1.)));
  float sn,cs;sincos(1.199981615*float(i)+(video?.61:.0),sn,cs);
  float3 offset=q*(cs*X+sn*Y);
  [loop]for(uint j=0u;j<2u;j++){
   float3 lateral=j==0u?offset:-offset;
   float3 turn=lamp+len*(u*w+lateral);
   if(turn.y>capPlane.y)continue;
   float3 L=(lateral-(1.-u)*w)/r2;
   float nl=dot(h.n,L);
   if(nl<=0. || dot(h.geom,L)<=0.)continue;
   float a=dot(axis,u*w+lateral)/r1;
   if(a<(video?.23:.36))continue;
   float weight=dish_weight(a,0.,video)*(video?1.:flood_gain(a));
   if(weight<=.00001 || !scatteredPath(lamp,turn,h.pos+h.geom*.00095))continue;
   sum+=wetReturn(h,wo,L)*(nl*weight/disc)*excess;
  }
 }
 if(!any(sum>0.))return 0.;
 // Bound scattering by residual extinction after the clear-water
 // spectrum. Leave the estimated molecular and wide-lobe losses out.
 float3 residual=max(0.,beta-float3(.193,.046,.010));
 float3 b=min(.86*residual,float3(.092,.086,.067)+haze*float3(.25,.21,.17));
 float3 beam=video?float3(.753,.847,1.)*5.787376*falloff(len,1.19,12.)
                  :float3(1.,.895,.797)*7.60000*falloff(len,1.42,14.);
 // The common chord uses the full spectral path. Only the small
 // extra length above uses an RGB approximation.
 float3 power=min(190.,beam)*b*(len*(.90*.953)/(2.*float(pairs)));
 return connect42(power,sum,layers,len,h.t,0.,beta,video,false);
}
// V62. Fractional reflected visibility at a wet texel. The origin,
// gradient and Hessian are the same local quadratic patch as in V61.
// q62 is in cell widths and ranges over [-.5,.5]^2.
bool open62(float3 start,float2 slope,float3 curve58,float cell58,float2 q62){
 float2 u58=q62*cell58;
 float2 dg58=float2(dot(curve58.xy,u58),dot(curve58.yz,u58));
 float3 p58=start+float3(u58.x,dot(u58,slope+.5*dg58),u58.y);
 float2 g58=slope+dg58;
 float3 r58=reflect(normalize(p58-eye),normalize(float3(g58.x,-1.,g58.y)));
 // A water sample starts in clear water. The sub-rays and centre
 // need the same near limit, stone mask and half-open depth test.
 RayDesc ray={p58,.00015,r58,.65};
 RayQuery<RAY_FLAG_FORCE_OPAQUE|RAY_FLAG_ACCEPT_FIRST_HIT_AND_END_SEARCH> query;
 query.TraceRayInline(world,RAY_FLAG_NONE,1,ray);
 while(query.Proceed()){}
 return query.CommittedStatus()==COMMITTED_NOTHING;

}
float2 corner62(uint i62){
 // Ordered square, bottom-left to bottom-right to top-right to top-left.
 return float2(((i62+1u)>>1u)&1u,(i62>>1u)&1u)-.5;
}
// Retain the live four-point pattern. At cinema quality the conservative
// variant first checks all eight original positions. This preserves thin
// islands detected only by the old stencil and unambiguous full cells.
#ifndef COARSE_FIRST62
#define COARSE_FIRST62 1
#endif
float cover62(float3 start,float2 slope,float3 curve58,float cell58,bool split53,bool middle62){
 uint coarse62=middle62?1u:0u;
 uint nr62=split53?8u:4u;
 if(!split53 || COARSE_FIRST62!=0){
  [loop]for(uint k58=0u;k58<nr62;k58++){
   float2 step58=float2(k58&1u,(k58>>1u)&1u)*2.-1.;
   if(k58>=4u)step58=float2(step58.x+step58.y,step58.x-step58.y)*.5;
   coarse62+=open62(start,slope,curve58,cell58,step58*(1./3.))?1u:0u;
  }
  if(!split53 || coarse62==0u || coarse62==9u)return float(coarse62)/float(nr62+1u);
 }
 uint mask62=0u;
 [loop]for(uint k62=0u;k62<4u;k62++){
  if(open62(start,slope,curve58,cell58,corner62(k62)))mask62|=1u<<k62;
 }
 uint count62=countbits(mask62);
#if COARSE_FIRST62 == 0
 // Probe the cardinal points as well: a grazing fold can be missed at
 // all four corners and the centre. Check the original diagonals if a
 // cardinal disagrees, or when the centre/diagonal topology is suspect.
 if(count62==0u || count62==4u || mask62==5u || mask62==10u ||
   (count62==1u && middle62) || (count62==3u && !middle62)){
  [loop]for(uint i62=0u;i62<4u;i62++){
   float2 p62=(corner62(i62)+corner62(i62+1u))*(1./3.);
   coarse62+=open62(start,slope,curve58,cell58,p62)?1u:0u;
  }
  if((coarse62==0u && count62==0u) || (coarse62==5u && count62==4u))return middle62?1.:0.;
  [loop]for(uint j62=0u;j62<4u;j62++)
   coarse62+=open62(start,slope,curve58,cell58,corner62(j62)*(2./3.))?1u:0u;
  return float(coarse62)/9.;
 }
#else
 if(count62==0u || count62==4u || mask62==5u || mask62==10u ||
   (count62==1u && middle62) || (count62==3u && !middle62))return float(coarse62)/9.;
#endif
 // Exactly two edges change sign. Parameterize each from open to closed.
 uint edges62=mask62^((mask62>>1u)|((mask62&1u)<<3u));
 float2 length62=float2(0.,0.);
 [loop]for(uint j62=0u;j62<2u;j62++){
  uint e62=firstbitlow(edges62);
  edges62&=edges62-1u;
  uint a62=(mask62>>e62)&1u;
  float2 lo62=corner62(e62+1u-a62);
  float2 hi62=corner62(e62+a62);
  float f62=.03125;
  [loop]for(uint it62=0u;it62<4u;it62++){
   float2 mid62=.5*(lo62+hi62);
   if(open62(start,slope,curve58,cell58,mid62)){
    lo62=mid62;
    f62+=.5/float(1u<<it62);
   }else hi62=mid62;
  }
  length62[j62]=f62;
 }
 // Open triangle, open trapezoid or the complement of a triangle.
 float area62=count62==1u?.5*length62.x*length62.y:
     count62==2u?.5*(length62.x+length62.y):1.-.5*(1.-length62.x)*(1.-length62.y);
#if COARSE_FIRST62 != 0
 // If the centre disagrees by more than the bisection radius the
 // contour is not a single line through this cell. Keep the 3x3 result.
 if((middle62 && area62<.46875) || (!middle62 && area62>.53125))return float(coarse62)/9.;
#endif
 // The half-float sentinel -(1+coverage) needs one ulp above 1.
 return clamp(area62,.0009765625,.9990234375);
}
// V13: two spare scalars, no extra transfer. All bit containers are
// finite, normal IEEE binary16 numbers. Zero is reserved for a missing hit.
float encode89(uint bits){
 return f16tof32(0x2000u+(bits&0x3fffu)+((bits&0x4000u)<<1u));
}
float2 oct89(float3 n){
 float2 p=n.xy/max(.00001,dot(abs(n),float3(1.,1.,1.)));
 if(n.z<0.)p=(1.-abs(p.yx))*float2(p.x<0.?-1.:1.,p.y<0.?-1.:1.);
 return p;
}
float dryAxis89(float3 n){
 uint2 q=uint2(round(saturate(.5+.5*oct89(n))*127.));
 return encode89(q.x+128u*q.y);
}
float shares89(float4 key,float4 fill,float3 complete){
 float y=max(1.e-8,y89(complete));
 // xyz fractions of total Y: primary diffuse, fill diffuse, direct GGX.
 // The unassigned fraction is diffuse illumination via the other wall.
 float3 w=float3(y89(key.rgb)-key.w,y89(fill.rgb)-fill.w,key.w+fill.w)/y;
 uint3 q=uint3(round(31.*saturate(w)));
 return encode89(q.x+(q.y<<5u)+(q.z<<10u));
}
float4 attributes89(float3 n,float3 column,float weights89,bool enabled89){
 if(!enabled89)return float4(n,y89(column));
 return float4(dot(n,n)>.1?oct89(n):float2(2.,2.),weights89,y89(column));
}
// V7. A tile covers a horizontal water/air interface in metres. Trace from
// every sample on that interface; never fold a miss onto the edge of the
// camera image. The water pass handles the final leg back to the mask.
[numthreads(8,8,1)]
void meniscus38(uint3 t:SV_DispatchThreadID){
 uint2 dim=dimensions();
 uint scale=dim.x>=512u?3u:2u;
 bool separateAir88=capInfo.w>=28.;
 bool normal54=capInfo.w>=12.;
 bool atlas53=capInfo.w>=4.;
 uint side=dim.x>=512u?112u:(atlas53?72u:48u);
 bool split53=atlas53 && side==112u;
 uint base=dim.x*dim.y+32768u+(dim.x*dim.y/2u)*scale*scale+8192u;
 uint i=side*t.y+t.x;
 uint slot=uint(capInfo.x);
 bool stone89=capInfo.w>=60.;
 float flags53=capInfo.w-(stone89?60.:separateAir88?28.:normal54?12.:atlas53?4.:0.);
 bool pairedCap=flags53>=2.;
 float4 sampleRay53[4];
 float4 sampleRoof53[4];
 float3 normalRay54[4];
 float4 direction54[4]; // xyz reflected direction, w actual wave height in world space
 float2 dryInfo89[4];
 float3 indirect88[4];
 uint receivers88=0u;
 bool separate88=false;
 uint index=base+(separateAir88?4u:normal54?3u:pairedCap?2u:1u)*slot*side*side+i;
 Result bounce=(Result)0;
 // The lightmap stores a rectangular domain around a finite opening.
 // A sample six mask cells away from all liquid cannot reach a reflecting
 // fragment even through the 72-wide reconstruction and GI stencils.
 if(normal54 && pairedCap){
  uint2 at59=((2u*t.xy+1u)*48u)/side;
  uint b59=uint(capInfo.z)*36864u+27648u+96u*at59.y+at59.x;
  bool valid59=((waterline38[b59>>2u]>>(8u*(b59&3u)))&255u)!=0u;
  if(!valid59){
   raw[slot*side*side+i]=bounce;
   uint scale59=split53?2u:1u;
   uint pitch59=side*scale59;
   uint page59=pitch59*pitch59;
   uint at0=base+(separateAir88?4u:3u)*slot*page59+scale59*(t.y*pitch59+t.x);
   [loop] for(uint k=0u;k<scale59*scale59;k++){
    uint dst59=at0+(k&1u)+(k>>1u)*pitch59;
    image[dst59]=halves51(float4(0.,0.,0.,11.9));
    image[dst59+page59]=uint2(0,0);
    image[dst59+2u*page59]=stone89?halves51(float4(2.,2.,0.,0.)):uint2(0,0);
    if(separateAir88)image[dst59+3u*page59]=uint2(0,0);
   }
   return;
  }
 }
 float4 roof=0.;
 float weight=0.;
 float4 result=0.;
 // Spatially stratified coverage, stable across frames and atlas slots.
 uint n=side==112u?4u:1u;
 [loop] for(uint j=0;j<n;j++){
  float2 ss=n>1?.25+.5*float2(j&1u,j>>1u):float2(.5,.5);
  float2 uv=(t.xy+ss)/float(side)-.5;
  float3 start=capPlane.xyz+capPlane.w*float3(uv.x,0.,uv.y);
  float3 v=normalize(start-eye);
  bool resolve53=split53 && mask51(start)>.00001;
  // The millimetre-scale contact lip is evaluated at display resolution.
  sampleRay53[j]=float4(0.,0.,0.,11.9);
  indirect88[j]=0.;
  sampleRoof53[j]=0.;
  dryInfo89[j]=0.;
  float2 wave=start.xz;
  float2 slope=.012*sin(wave*float2(58.,40.)+wave.yx*21.+capInfo.y*float2(1.17,-2.11));
  slope+=.0056*cos(wave.yx*152.+wave*73.+capInfo.y*.56);
  float3 curve58=0.;
  Wave57 hit57=(Wave57)0;
  if(pairedCap){
   hit57=surface57(wave,capInfo.y,capInfo.z);
   curve58=hit57.c;
   start.y+=hit57.z;
   v=normalize(start-eye);
   slope=hit57.g;
  }
  float3 normal51=normalize(float3(slope.x,-1.,slope.y));
  if(pairedCap && mode<2. && dot(v,normal51)<0.){
   // Conditional transmission must survive even when the central
   // green ray is in TIR. Leave the RGB split to the final surface.
   float ci68=saturate(dot(-v,normal51));
   float k68=1.-1.333*1.333*(1.-ci68*ci68);
   float3 air=refract(v,normal51,1.333);
   if(k68>-.060 && k68<.175 && v.y>.035){
    float metres68=2.*tanV*max(.001,dot(front,start-eye))/(dim.x>=512u?900.:450.);
    float2 dx68=(right.xz-v.xz*(right.y/v.y))*metres68;
    float2 dy68=(up.xz-v.xz*(up.y/v.y))*metres68;
    float span68=footprint68(hit57,-v,normal51,ci68,length(start-eye),dx68,dy68,1.);
    float2 tr68=critical68(ci68,1.331,span68);
    float2 tg68=critical68(ci68,1.333,span68);
    float2 tb68=critical68(ci68,1.339,span68);
    float3 weights68=float3(tr68.x,tg68.x,tb68.x)*float3(.2126,.7152,.0722);
    float power68=dot(weights68,float3(1.,1.,1.));
    if(power68>.0001){
     float ct68=dot(weights68,float3(tr68.y,tg68.y,tb68.y))/power68;
     float3 tangent68=normalize(v+normal51*ci68);
     air=tangent68*sqrt(saturate(1.-ct68*ct68))-normal51*ct68;
    }else air=0.;
   }
   if(air.y>.0001){
    // No self-intersection with water. A 2 mm offset would skip the
    // first rock on shallow, completely sealed patches.
    Hit dry=firstStone56(start,air,min(6.,1.5*capPlane.w),.00015);
    if(dry.t>.0){
     float3 absorb=lerp(float3(.267,.128,.093),float3(.303,.145,.087),smoothstep(2.,15.,-start.y))+haze*float3(.68,.6392,.5644);
     float2 disc=n>1?ss*2.-1.:float2(0.,0.);
     float2 port=disc;
     if(floodPupil(false))port*=j==0u||j==3u?.707106781:1.224744871;
     SurfacePath42 path=receiver42(length(start-eye));
     float4 main89=0.,fill89=0.;
     if(resolve53){
      [loop]for(uint ap=0u;ap<8u;ap++){
       float2 dp=aperture53(ap);
       main89+=source89(dry,-air,dp,false,absorb,path);
       fill89+=source89(dry,-air,dp.yx,true,absorb,path);
      }
      main89*=.125;
      fill89*=.125;
     }else{
      main89=source89(dry,-air,port,false,absorb,path);
      fill89=source89(dry,-air,disc,true,absorb,path);
     }
     float3 a=main89.rgb+fill89.rgb;
     if(normal54 && flags53>2.5 && mask51(start)>.0001)
      a+=roofReturn79(dry,-air,absorb,path,split53);
     if(stone89)dryInfo89[j]=float2(dryAxis89(dry.n),shares89(main89,fill89,a));
     sampleRoof53[j]=float4(min(a,64.),dry.t);
     roof+=sampleRoof53[j];
     weight+=1.;
    }
   }
  }
  float3 d=reflect(v,normal51);
  Hit h=firstStone56(start,d,11.9,.00015);
  // Resolve lip occlusion over the footprint of the reflected ray. The
  // protected TIR band cannot contain a transmitted ray. With .w == 0
  // reserve negative red there for -(1 + distant coverage).
  if(normal54 && mode<2. && abs(dot(v,normal51))<.634 && v.y>.035 && mask51(start)>.0001){
   float cell58=capPlane.w/float(split53?side*2u:side);
   // firstStone56 returns zero on a miss. This is an open centre,
   // just like a sub-ray that sees no rock within the first 65 cm.
   float area62=cover62(start,slope,curve58,cell58,split53,h.t<=0.||h.t>=.65);
   if(area62>.0 && area62<1.){
    sampleRoof53[j].x=-1.-area62;
    if(n==1u)roof.x=sampleRoof53[j].x;
   }
  }
  normalRay54[j]=h.n;
  direction54[j]=float4(d,start.y);
  result.w+=h.t>0.?h.t:11.9;
  if(h.t<=0.||mode>=2.)continue;
  float depth=smoothstep(2.,15.,-.5*(start.y+h.pos.y));
  float3 beta=lerp(float3(.267,.128,.093),float3(.303,.145,.087),depth)+haze*float3(.68,.6392,.5644);
  float2 disk=n>1?ss*2.-1.:float2(0.,0.);
  float2 key=disk;
  if(floodPupil(false))key*=j==0u||j==3u?.707106781:1.224744871;
  // The interface-to-camera leg is still attenuated by meniscus.gdshader.
  // Only replace its clear-water proxy and include it in the spectral sum.
  SurfacePath42 surface42=receiver42(length(start-eye));
  float3 c=0.;
  if(resolve53){
   [loop]for(uint ap=0u;ap<8u;ap++){
    float2 dp=aperture53(ap);
    c+=solveLight42(h,-d,h.t,0.,dp,false,beta,false,surface42)
      +solveLight42(h,-d,h.t,0.,dp.yx,true,beta,false,surface42);
    if(flags53>2.5)c+=solveLight42(h,-d,h.t,0.,dp,false,beta,true,surface42)
                        +solveLight42(h,-d,h.t,0.,dp.yx,true,beta,true,surface42);
   }
   c*=.125;
  }else{
  c=solveLight42(h,-d,h.t,0.,key,false,beta,false,surface42)
          +solveLight42(h,-d,h.t,0.,disk,true,beta,false,surface42);
  // Complete the double-specular path. The sensor sees a wall via
  // the interface, and the lamp may light it via the same finite cap.
  if(flags53-(pairedCap?2.:0.)>.5)c+=solveLight42(h,-d,h.t,0.,key,false,beta,true,surface42)
                    +solveLight42(h,-d,h.t,0.,disk,true,beta,true,surface42);
  }
  if(pairedCap && mask51(start)>.001 && dot(v,normal51)<0.){
   float3 gi88=poolIndirect52(h,-d,beta,length(start-eye),i,j,n>1u?4u:6u,n>1u?3u:2u);
   if(split53){
    receivers88|=1u<<j;
    indirect88[j]=gi88;
   }
   bounce.E+=gi88;
   bounce.N+=h.n;bounce.z+=h.t;bounce.range+=1.;
  }
  if(normal54 && mode==1. && pairedCap){
   c+=relight64(h,-d,beta,surface42,false,split53)+relight64(h,-d,beta,surface42,true,split53);
  }
  result.rgb+=min(c,64.);
  sampleRay53[j]=float4(min(c,64.),h.t);
 }
 float3 fall53=0.,rise53=0.;
 float3 returns54[4];
 [unroll]for(uint q=0u;q<4u;q++)returns54[q]=0.;
 if(pairedCap && flags53>2.5 && mode<2.){
  float2 uv53=(float2(t.xy)+.5)/float(side)-.5;
  float3 p53=capPlane.xyz+capPlane.w*float3(uv53.x,0.,uv53.y);
  float f53=mask51(p53);
  if(f53>.001 && p53.y>eye.y){
   Wave57 col57=surface57(p53.xz,capInfo.y,capInfo.z);
   p53.y+=col57.z;
   float3 v53=normalize(p53-eye);
   float2 w53=col57.g;
   float3 n53=normalize(float3(w53.x,-1.,w53.y));
   float3 r53=reflect(v53,n53);
   float3 front53=f53*foldedColumn53(p53,-v53,length(p53-eye),true,n>1?8u:4u);
   float3 far53=0.;
   if(r53.y<0.)far53=f53*foldedColumn53(p53,r53,result.w/float(n),false,n>1?12u:6u);
   fall53=front53+far53;rise53=front53;
   if(normal54){
    // Integrate to the first surface, not a fictitious wall behind a lip.
    // A short shared segment is cheap. Re-shoot only at a discontinuity.
    [loop]for(uint s=0u;s<n;s++){
     float reach=sampleRay53[s].w;
     float3 fog=far53;
     if(split53 && abs(reach-.25*result.w)>.023+.047*reach){
      float2 shift=(float2(s&1u,s>>1u)-.5)*(.5*capPlane.w/float(side));
      float3 x=float3(p53.x+shift.x,direction54[s].w,p53.z+shift.y);
      float3 w=direction54[s].xyz;
      fog=w.y<0.?mask51(x)*foldedColumn53(x,w,reach,false,12u):float3(0.,0.,0.);
     }
     returns54[s]=front53+fog;
    }
   }
   result.rgb+=fall53*float(n);
   if(!separateAir88)roof.rgb+=front53*weight;
  }
 }
 if(pairedCap){
  float hits88=max(1.,bounce.range);
  bounce.z/=hits88;
  bounce.N*=rsqrt(max(.000001,dot(bounce.N,bounce.N)));
  if(split53){
   // Each sub-ray gets its own pixel. Average only the eligible hits.
   // The private scratch field stores their four-bit mask until resolve.
   // A miss also carries column light and rounds 11.9 to 11.8984375 in
   // the half-float atlas. Neither RGB nor packed depth identifies a hit.
   bounce.E/=hits88;
   bounce.range=float(receivers88);
   if(hits88>1.){
    float radius88=.023+.047*bounce.z;
    [unroll]for(uint k88=0u;k88<4u;k88++){
     if((receivers88&(1u<<k88))!=0u){
      if(abs(sampleRay53[k88].w-bounce.z)>radius88 ||
         dot(normalRay54[k88],bounce.N)<.54)separate88=true;
     }
    }
    // A mixed cell has no single surface that can filter its neighbours.
    // Keep each already evaluated integral on its original sub-ray.
    if(separate88)bounce=(Result)0;
   }
  }else{
   bounce.range/=float(n);
   bounce.E/=float(n);
  }
  raw[slot*side*side+i]=bounce;
 }
 if(split53){
  // Keep the four existing subrays spatially distinct. Averaging
  // intersections across a silhouette puts the resulting point in
  // empty water and loses the highlight from the very near ledge.
  uint pitch=2u*side;
  uint out0=base+(separateAir88?4u:normal54?3u:2u)*slot*pitch*pitch+2u*(pitch*t.y+t.x);
  [unroll] for(uint k=0u;k<4u;k++){
   uint out53=out0+(k&1u)+(k>>1u)*pitch;
   float4 ray=sampleRay53[k],roof53=sampleRoof53[k];
   ray.rgb+=normal54?returns54[k]:fall53;
   if(separate88 && (receivers88&(1u<<k))!=0u)ray.rgb=min(ray.rgb+indirect88[k],64.);
   if(normal54)image[out53+2u*pitch*pitch]=halves51(attributes89(normalRay54[k],returns54[k],dryInfo89[k].y,stone89));
   // Separately filter the untextured near column. The dry RGB
   // now carries only the light returned by the ceiling.
   if(separateAir88)image[out53+3u*pitch*pitch]=halves51(float4(rise53,dryInfo89[k].x));
   else if(roof53.w>0.)roof53.rgb+=rise53;
   image[out53]=halves51(ray);
   image[out53+pitch*pitch]=halves51(roof53);
  }
  return;
 }
 image[index]=halves51(result/float(n));
 if(pairedCap)image[index+side*side]=halves51(roof/max(1.,weight));
 if(separateAir88)image[index+3u*side*side]=halves51(float4(rise53,dryInfo89[0].x));
 if(normal54)image[index+2u*side*side]=halves51(attributes89(normalRay54[0],fall53,dryInfo89[0].y,stone89));
}
// One disjoint block per cap. At a depth edge do not import indirect
// irradiance from an unrelated face. Direct light, normals, distances
// and the entire refracted image never go through this filter.
[numthreads(8,8,1)]
void resolvePools52(uint3 t:SV_DispatchThreadID){
 uint2 dim=dimensions();
 bool separateAir88=capInfo.w>=28.;
 bool normal54=capInfo.w>=12.;
 bool atlas53=capInfo.w>=4.;
 uint side=dim.x>=512u?112u:(atlas53?72u:48u);
 bool split53=atlas53 && side==112u;
 uint scale=dim.x>=512u?3u:2u;
 uint base=dim.x*dim.y+32768u+(dim.x*dim.y/2u)*scale*scale+8192u;
 uint tile=t.z*side*side;
 uint id=t.y*side+t.x;
 Result a=raw[tile+id];
 if(a.range<.001)return;
 float3 irr=a.E;float total=1.;
 float radius=.023+.047*a.z;
 [unroll] for(int y=-2;y<=2;y++){
  [unroll] for(int x=-2;x<=2;x++){
   if(x==0&&y==0)continue;
   int2 q=int2(t.xy)+int2(x,y);
   if(any(q<0)||any(q>=int(side)))continue;
   Result b=raw[tile+uint(q.y)*side+uint(q.x)];
   float dz=(b.z-a.z)/radius;
   float coverage88=split53?.25*float(countbits(uint(b.range))):saturate(b.range);
   float w=exp(-.38*float(x*x+y*y)-dz*dz)*coverage88*smoothstep(.54,.985,dot(a.N,b.N));
   irr+=w*b.E;total+=w;
  }
 }
 if(split53){
  uint pitch=2u*side;
  uint out0=base+(separateAir88?16u:normal54?12u:8u)*tile+2u*(pitch*t.y+t.x);
  [unroll] for(uint k=0u;k<4u;k++){
   if((uint(a.range)&(1u<<k))==0u)continue;
   uint out53=out0+(k&1u)+(k>>1u)*pitch;
   uint2 bits=image[out53];
   float4 d=float4(f16tof32(bits.x&65535u),f16tof32(bits.x>>16u),f16tof32(bits.y&65535u),f16tof32(bits.y>>16u));
   // The low-frequency GI is shared. Suppress cross-silhouette
   // leakage where the four subrays straddle two separate surfaces.
   float mismatch=abs(d.w-a.z)/radius;
   float confidence=1./(1.+.11*mismatch*mismatch);
   image[out53]=halves51(float4(min(d.rgb+confidence*irr/total,64.),d.w));
  }
  return;
 }
 uint out52=base+(separateAir88?4u:normal54?3u:2u)*tile+id;
 uint2 both=image[out52];
 float4 direct=float4(f16tof32(both.x&65535u),f16tof32(both.x>>16u),
                      f16tof32(both.y&65535u),f16tof32(both.y>>16u));
 image[out52]=halves51(float4(min(direct.xyz+irr/total,64.),direct.w));
}

// Each selected bubble sees the world from its own position. Camera eye
// words hold the origin only for this dispatch. capInfo.x addresses the
// first uint2 in this probe, .w marks a valid finite gas interface.
// The atlas consists of two overlapping stereographic hemispheres. Keep
// world Y at their poles so tiny camera rotations never rotate the grid.
float3 extinction76(float a,float b){
 return lerp(float3(.267,.128,.093),float3(.303,.145,.087),
             smoothstep(2.,15.,-.5*(a+b)))+haze*float3(.68,.6392,.5644);
}
float3 wet76(Hit h,float3 d,float path,float2 pupil,float2 lampSample){
 if(h.t<=0.)return 0.;
 h=coated91(h,h.t+path,.013);
 float3 beta=extinction76(eye.y,h.pos.y);
 SurfacePath42 layers=receiver42(path);
 return solveLight42(h,-d,h.t,0.,lampSample,false,beta,false,layers)
       +solveLight42(h,-d,h.t,0.,pupil,true,beta,false,layers);
}
float4 gather76(float3 d,float2 pupil,float2 lampSample){
 Hit wall=firstStone56(eye,d,11.9,.0002);
 float depth=wall.t>0.?wall.t:11.9;
 float3 normal=float3(0.,-1.,0.);
 float leg=0.,coverage=0.;
 float3 hit76=eye;
 if(capInfo.w>.5 && d.y>.012 && capPlane.y>eye.y){
  leg=(capPlane.y-eye.y)/d.y;
  if(leg<depth+.006){
   hit76=eye+leg*d;
   if(mask51(hit76)>.0001){
    // One Newton step on the same travelling surface used in the
    // visible water pass. Reject a solid lip before accepting a hit.
    Wave57 wave=surface57(hit76.xz,capInfo.y,capInfo.z);
    leg+=wave.z/max(.012,d.y-dot(d.xz,wave.g));
    hit76=eye+leg*d;
    if(leg>.00005 && leg<depth){
     normal=normalize(float3(wave.g.x,-1.,wave.g.y));
     coverage=dot(normal,d)<0.?saturate(mask51(hit76)):0.;
    }
   }
  }
 }
 float3 L=0.;
 if(coverage<.9999)L=(1.-coverage)*wet76(wall,d,0.,pupil,lampSample);
 if(coverage>.0001){
  float3 beta=extinction76(eye.y,hit76.y);
  float cosine=saturate(-dot(normal,d));
  float k=1.-1.333*1.333*(1.-cosine*cosine);
  float ct=sqrt(max(0.,k));
  float rs=(1.333*cosine-ct)/max(.00001,1.333*cosine+ct);
  float rp=(cosine-1.333*ct)/max(.00001,cosine+1.333*ct);
  float F=k<=0.?1.:.5*(rs*rs+rp*rp);
  float3 r=reflect(d,normal);
  Hit wet=firstStone56(hit76,r,11.9,.00015);
  float3 cap=F*wet76(wet,r,leg,pupil,lampSample);
  if(k>0.){
   float3 t=refract(d,normal,1.333);
   if(t.y>.0001){
    Hit roof=firstStone56(hit76,t,min(6.,1.5*capPlane.w),.00015);
    if(roof.t>0.){
     roof=coated91(roof,leg+roof.t,.013);
     SurfacePath42 layers=receiver42(leg);
     float3 transmitted=drySource51(roof,-t,lampSample,false,beta,layers)
                       +drySource51(roof,-t,pupil,true,beta,layers);
     cap+=(1.-F)*transmitted;
    }
   }
  }
  L+=coverage*cap*exp(-leg*beta);
 }
 // Alpha records the fraction of rays that saw water/air before rock.
 // It is auxiliary data, never opacity.
 return float4(clamp(L,0.,64.),coverage);
}
[numthreads(8,8,1)]
void bubble76(uint3 t:SV_DispatchThreadID){
 bool film=dimensions().x>=512u;
 uint halfSide=film?48u:32u;
 uint2 id=uint2(t.x%halfSide,t.y);
 float hemi=t.x>=halfSide?-1.:1.;
 uint n=film?4u:1u;
 float4 sum=0.;
 [loop] for(uint j=0u;j<n;j++){
  float2 f=film?.25+.5*float2(j&1u,j>>1u):float2(.5,.5);
  float2 q=(2.*(float2(id)+f)-float(halfSide))/float(halfSide-2u);
  float r2=dot(q,q);
  if(r2>1.48)continue;
  float3 d=float3(2.*q.x,hemi*(1.-r2),2.*q.y)/(1.+r2);
  float2 aperture=film?f*2.-1.:float2(0.,0.);
  float2 key=aperture;
  if(floodPupil(false))key*=j==0u||j==3u?.707106781:1.224744871;
  sum+=gather76(d,aperture,key);
 }
 image[uint(capInfo.x)+t.y*2u*halfSide+t.x]=halves51(sum/float(n));
}
