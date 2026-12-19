shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_back;
#include "res://diffuser.gdshaderinc"
#include "res://pore98.gdshaderinc"

uniform sampler2D tafoni:filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler2D karren:source_color,filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler2D karren_slope:filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler2D t_diff:source_color,filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler2D t_arm:filter_linear_mipmap,repeat_enable;
uniform sampler2D t_disp:filter_linear_mipmap,repeat_enable;
uniform sampler2D t_nor_gl:hint_normal,filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler2D s_Color:source_color,filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler2D s_NormalGL:hint_normal,filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler2D s_AmbientOcclusion:filter_linear_mipmap,repeat_enable;
uniform sampler2D s_Displacement:filter_linear_mipmap,repeat_enable;
uniform sampler2D b_arm:filter_linear_mipmap,repeat_enable;
uniform sampler2D b_diff:source_color,filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler2D b_nor_gl:hint_normal,filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler2D b_disp:filter_linear_mipmap,repeat_enable;
uniform sampler2D p_arm:filter_linear_mipmap,repeat_enable;
uniform sampler2D p_diff:source_color,filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler2D p_nor_gl:hint_normal,filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler2D p_disp:filter_linear_mipmap,repeat_enable;
uniform sampler2D seaside_rock_diff:source_color,filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler2D seaside_rock_nor_gl:hint_normal,filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler2D coast_sand_04_diff:source_color,filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler2D coast_sand_04_nor_gl:hint_normal,filter_linear_mipmap_anisotropic,repeat_enable;
// Sand patches from bedform.py. RG is the negative derivative in XZ,
// B height on [-24,36] mm and A relative diffuse reflectance times .42.
uniform sampler2D bedform:filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler2D gravelly_sand_diff:source_color,filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler2D gravelly_sand_nor_gl:hint_normal,filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler3D lithology:filter_linear,repeat_enable;
// Low-frequency diffuse transport arrives in linear RGB, camera depth in A.
// Interpolate only taps belonging to the receiving surface. The high-frequency
// normal, direct shadows and reflectance are evaluated at full raster resolution.
uniform sampler2D path_light:filter_nearest,repeat_disable;
uniform bool path_on=false;
uniform sampler2D tafoni_albedo:source_color,filter_linear_mipmap_anisotropic,repeat_enable;
varying vec4 horizon;
varying vec4 settling;
vec3 gather_return(vec2 uv,float z){
 ivec2 extent=textureSize(path_light,0);
 vec2 coord=uv*vec2(extent)-.5;
 ivec2 index=ivec2(floor(coord));
 vec2 frac=fract(coord);
 // Estimate receiver depth on the tangent plane in path texels. A
 // silhouette can corrupt derivatives, so limit the prediction to
 // one filter width. Reconstruct radiance, not missing black taps.
 float width85=.021+.019*z;
 vec2 gradient85=vec2(dFdx(z),dFdy(z))/max(vec2(1.e-5),vec2(dFdx(uv.x),dFdy(uv.y))*vec2(extent));
 gradient85=clamp(gradient85,vec2(-width85),vec2(width85));
 vec4 accum=vec4(0.);
 for(int j=0;j<2;j++){
  for(int i=0;i<2;i++){
   vec4 sample_rt=texelFetch(path_light,clamp(index+ivec2(i,j),ivec2(0),extent-1),0);
   float diff=(sample_rt.a-z-dot(gradient85,vec2(ivec2(i,j))-frac))/width85;
   float w=(i==0?1.-frac.x:frac.x)*(j==0?1.-frac.y:frac.y)*exp2(-diff*diff);
   accum+=w*vec4(sample_rt.rgb,1.);
  }
 }
 // Gather support on this surface only. Never put neighbouring
 // light onto a receiver absent from all sixteen samples.
 if(accum.w<.22){
  vec4 ring85=vec4(0.);
  for(int k85=0;k85<12;k85++){
   ivec2 off85=k85<8?ivec2((k85&3)-1,k85<4?-1:2):ivec2(k85<10?-1:2,k85&1);
   ivec2 pixel85=clamp(index+off85,ivec2(0),extent-1);
   vec4 src85=texelFetch(path_light,pixel85,0);
   vec2 dr85=vec2(pixel85)-coord;
   float dz85=abs(src85.a-z-dot(gradient85,dr85))/width85;
   float weight85=(1.-smoothstep(.28,.94,dz85))*step(.005,src85.a);
   ring85+=vec4(src85.rgb,1.)*weight85/(.15+dot(dr85,dr85));
  }
  accum+=ring85*(1.-smoothstep(.018,.22,accum.w));
 }
 return accum.rgb/max(.12,accum.w);
}
varying vec3 wp;
varying vec3 wn;
varying vec4 fabric;
varying vec4 mineral_data;
void vertex(){
 wp=VERTEX;
 wn=NORMAL;
 fabric=CUSTOM0;
 horizon=CUSTOM2;
 settling=CUSTOM3;
 mineral_data=CUSTOM1;
}

vec3 tri(sampler2D tex,vec3 p,vec3 w){
 vec3 dx=dFdx(p), dy=dFdy(p);
 vec3 value=vec3(0.);
 if(w.x>.0)value+=textureGrad(tex,p.zy,dx.zy,dy.zy).rgb*w.x;
 if(w.y>.0)value+=textureGrad(tex,p.xz,dx.xz,dy.xz).rgb*w.y;
 if(w.z>.0)value+=textureGrad(tex,p.xy,dx.xy,dy.xy).rgb*w.z;
 return value;
}
vec3 measure(sampler2D tex,vec3 p,vec3 w){
 vec3 dx=dFdx(p), dy=dFdy(p);
 vec3 value=vec3(0.);
 if(w.x>.0)value+=textureGrad(tex,p.zy,dx.zy,dy.zy).rgb*w.x;
 if(w.y>.0)value+=textureGrad(tex,p.xz,dx.xz,dy.xz).rgb*w.y;
 if(w.z>.0)value+=textureGrad(tex,p.xy,dx.xy,dy.xy).rgb*w.z;
 return value;
}
vec3 detail(sampler2D tex,vec3 p,vec3 w){
 vec3 dx=dFdx(p), dy=dFdy(p);
 vec2 a=vec2(0.),b=vec2(0.),c=vec2(0.);
 if(w.x>.0)a=textureGrad(tex,p.zy,dx.zy,dy.zy).rg*2.-1.;
 if(w.y>.0)b=textureGrad(tex,p.xz,dx.xz,dy.xz).rg*2.-1.;
 if(w.z>.0)c=textureGrad(tex,p.xy,dx.xy,dy.xy).rg*2.-1.;
 return vec3(0.,-a.y,a.x)*w.x+vec3(b.x,0.,-b.y)*w.y+vec3(c.x,-c.y,0.)*w.z;
}
// March toward the moving lamp across the measured height in the
// reconstructed pit field. At a grazing angle a nearby lip can block
// the light while a neighbouring high point remains illuminated.
uniform sampler3D micro_relief:filter_linear,repeat_enable;
uniform vec3 emitter;
// At each point along the tangent, estimate the fraction of a
// uniformly luminous circular window hidden by the local horizon.
// March in metres, then transform the offset into the relief volume.
float disk_edge(float a){
 a=clamp(a,-1.,1.);
 return .5+.31830989*(asin(a)+a*sqrt(max(.0,1.-a*a)));
}
float local_shadow(vec3 at, float height, vec3 light, vec3 n, float depth,
                   vec3 rate,float radius_over_range,float extent){
 float slope=dot(light,n);
 vec3 tangent=light-n*slope;
 vec3 dir=rate*tangent;
 float skyline=-1.;
 float t=extent*.068;
 for(int i=0;i<5;i++){
  float crest=textureLod(micro_relief,at+dir*t,.0).a;
  float rise=(crest-height)*depth-max(.0,slope)*t;
  // The scalar volume is trilinear, with a finite reconstruction
  // footprint. A small tolerance avoids shadowing its own texel.
  float blur=.00076+radius_over_range*t;
  skyline=max(skyline,(rise-.00071)/blur);
  t*=1.93;
 }
 return disk_edge(skyline)*smoothstep(.0,.25,1.-height);
}
float karst_shadow(vec3 a,float ha,vec3 b,float hb,vec3 ray,vec3 n,
                   float window,float flutes,float pits){
 float d=max(.085,length(ray));
 vec3 light=ray/d;
 float far_lip=local_shadow(a,ha,light,n,.041,vec3(.708,.899,.692),window/d,.052);
 float near_lip=local_shadow(b,hb,light,n,.023,vec3(2.31,2.86,2.12),window/d,.026);
 return 1.-(1.-flutes*far_lip)*(1.-pits*near_lip);
}

// The projection frame is shared with geology.py. Physical chips and the
// material fractures have the same strike rather than a separate UV unwrap.
#include "res://mineral87.gdshaderinc"
vec3 from_rock(vec3 n){
 return vec3(.916*n.x-.401*n.z+.124*n.y,n.y,.916*n.z+.401*n.x-.182*n.y);
}

// Linear key/fill visibility stored separately from the indirect pass.
// BA carries a 16-bit view depth, quantized at 1/4096 m. At a silhouette
// reject unrelated taps before interpolation, using a sloped depth plane.
uniform bool volume_optics=false;
uniform bool use_aperture=false;
uniform sampler2D direct_mask:filter_nearest,repeat_disable;
uniform sampler2D profile:source_color,filter_linear_mipmap,repeat_disable;
#include "res://finite_lamp.gdshaderinc"
uniform mat3 lamp_basis;
uniform int lamp_mode;
// The post pass reserves this fraction of the common incident path
// for daylight. Silt also extends the attenuation of each emitter.
uniform vec2 lamp_water39=vec2(0.);
// Match the second radial moment of trace.hlsl's two-disk flood
// emitter where a short local ray march has only one penumbra width.
// The outgoing angular profile, spot and video light are unchanged.
float key_shadow_radius(float other_radius){
 return use_aperture && volume_optics && lamp_mode==1
        ? .0325*sqrt(.65+.35*.30*.30) : other_radius;
}
vec2 sample_aperture(vec2 uv,float z){
 ivec2 grid=textureSize(direct_mask,0);
 vec2 coord=uv*vec2(grid)-.5;
 ivec2 base=ivec2(floor(coord));
 vec2 f=fract(coord);
 vec3 sum=vec3(0.);
 float width=.010+.007*z;
 vec2 gradient=vec2(dFdx(z),dFdy(z))/max(vec2(.0001),vec2(dFdx(uv.x),dFdy(uv.y))*vec2(grid));
 gradient=clamp(gradient,vec2(-width),vec2(width));
 for(int j=0;j<2;j++){
  for(int i=0;i<2;i++){
   ivec2 xy=base+ivec2(i,j);
   vec4 p=texelFetch(direct_mask,clamp(xy,ivec2(0),grid-1),0);
   float dz=dot(p.ba,vec2(255.,65280.)/4096.)-z-dot(gradient,vec2(xy)-coord);
   float w=(i==0?1.-f.x:f.x)*(j==0?1.-f.y:f.y)*exp2(-dz*dz/(width*width));
   sum+=w*vec3(p.rg,1.);
  }
 }
 // Along a depth break the four immediate taps can all land on
 // the opposite wall. Seek a compatible receiver in the next ring.
 if(sum.b<.005){
  vec3 next44=vec3(0.);
  for(int k=0;k<12;k++){
   ivec2 offset=k<8?ivec2((k&3)-1,k<4?-1:2):ivec2(k<10?-1:2,k&1);
   ivec2 p=base+offset;
   vec4 near44=texelFetch(direct_mask,clamp(p,ivec2(0),grid-1),0);
   vec2 dr=vec2(p)-coord;
   float dz44=dot(near44.ba,vec2(255.,65280.)/4096.)-z-dot(gradient,dr);
   float f44=1.-smoothstep(.58*width,1.25*width,abs(dz44));
   next44+=vec3(near44.rg,1.)*f44/(.15+dot(dr,dr));
  }
  float support44=smoothstep(.02,.23,next44.z)*(1.-smoothstep(.00005,.005,sum.b));
  sum+=next44*support44;
 }
 // A subpixel surface absent in all taps is not treated as a black hole.
 return mix(vec2(.78),sum.rg/max(.0001,sum.b),smoothstep(.00005,.005,sum.b));
}
// Christensen-Burley normalized diffusion of incident visibility.
// Integrate the radial measure of Eq. 5 from r to infinity, per
// channel. Each annulus takes the difference of two of these tails.
// Distances are in metres; lengths are estimates for the simulation.
vec3 tail43(vec3 r) {
 vec3 t=exp(-r*(1./3.));
 return t*(.75+.25*t*t);
}
// Sample the two aperture masks on the local tangent plane. Fetch
// all four neighbours explicitly: BA contains quantized receiver Z.
// Resolving across a discontinuity must not transfer light across it.
vec2 plane43(vec2 q,float depth43,vec2 slope43,float dz43,vec2 fallback43){
 ivec2 last=textureSize(direct_mask,0)-1;
 ivec2 base43=ivec2(floor(q));
 vec2 f=fract(q);
 vec2 result=vec2(0.);
 for(int i=0;i<4;i++){
  ivec2 off=ivec2(i&1,i>>1);
  ivec2 xy=base43+off;
  vec2 w=mix(1.-f,f,vec2(off));
  vec4 tap=texelFetch(direct_mask,clamp(xy,ivec2(0),last),0);
  float error43=dot(tap.ba,vec2(255.,65280.)/4096.)-depth43-dot(slope43,vec2(xy)-q);
  float keep=1.-smoothstep(dz43,2.2*dz43,abs(error43));
  result+=w.x*w.y*mix(fallback43,tap.rg,keep);
 }
 return result;
}
void mineral_spread43(vec2 uv,float z,vec3 dx,vec3 dy,vec3 local_n,
 vec2 pixel43,vec2 visible,float share,float grade,bool offline,
 out vec3 main43,out vec3 fill43,out vec3 weight97){
 weight97=vec3(.0);
 main43=vec3(visible.x);fill43=vec3(visible.y);
 if(share<.002)return;
 // Map an orthonormal frame in the surface onto the mask grid. Re-use
 // the same differential for depth prediction, including oblique incidence.
 vec3 tx=cross(dy,local_n),ty=cross(local_n,dx);
 float area=dot(dx,tx);
 if(abs(area)<1.e-10)return;
 vec3 a=normalize(dx);
 vec3 b=normalize(cross(local_n,a));
 vec2 grid=vec2(textureSize(direct_mask,0));
 vec2 scale=grid*pixel43;
 vec2 X=scale*vec2(dot(a,tx),dot(a,ty))/area;
 vec2 Y43=scale*vec2(dot(b,tx),dot(b,ty))/area;
 vec2 start=uv*grid-.5;
 vec2 slope43=vec2(dx.z,dy.z)/max(scale,vec2(.001));
 float dz43=clamp(.0021+.24*length(slope43),.0021,.014);
 vec3 d43=mix(vec3(.00071,.00056,.00040),vec3(.00263,.00191,.00129),grade);
 vec3 prev=tail43(.0014/d43);
 // The central disk has the unresolved visibility of the receiver.
 // Outside its 1.4 mm radius the annular weights telescope to prev.
 weight97=share*prev;
 vec2 axis43=vec2(.92387953,.38268343);
 // Concentrate the closest shell at the origin. Farther shells have
 // alternating azimuths. No temporal jitter in the quadrature.
 int rings=offline?3:2;
 for(int j=0;j<rings;j++){
  float r=j==0?.00285:(j==1?(offline?.0067:.0084):.015);
  vec3 tail=j+1==rings?vec3(0.):tail43((j==0?.0046:.0105)/d43);
  vec2 group=vec2(0.);
  int steps=offline?6:4;
  for(int k=0;k<steps;k++){
   vec2 shift=r*(X*axis43.x+Y43*axis43.y);
   float dep=z+dot(slope43,shift);
   group+=plane43(start+shift,dep,slope43,dz43,visible);
   axis43=offline?mat2(vec2(.5,.8660254),vec2(-.8660254,.5))*axis43:vec2(-axis43.y,axis43.x);
  }
  group=group/float(steps)-visible;
  main43+=share*(prev-tail)*group.x;
  fill43+=share*(prev-tail)*group.y;
  axis43=mat2(vec2(.8660254,.5),vec2(-.5,.8660254))*axis43;
  prev=tail;
 }
 main43=clamp(main43,vec3(0.),vec3(1.));
 fill43=clamp(fill43,vec3(0.),vec3(1.));
}
float spot_lobe(float a,float cosine,float shape){
 return 1.-pow(clamp((1.-a)/(1.-cosine),.0001,1.),1./shape);
}
// Finite two-flux layer on a diffuse backing. r is the limiting
// reflectance for an opaque coating, tau is b*S*thickness in each
// linear channel. The last denominator resums internal returns from
// the backing. A transparent layer returns the substrate exactly.
vec3 covered39(vec3 base,vec3 r,vec3 tau){
 vec3 e2=exp(-2.*tau);
 vec3 q=1.-r*r;
 vec3 inv=1./(1.-r*r*e2);
 vec3 R=r*(1.-e2)*inv;
 vec3 T2=q*q*e2*inv*inv;
 return R+T2*base/(1.-R*base);
}
// The mean of the two refracted secants is a directional approximation
// to the optical thickness. Interchanging source and eye preserves it.
float half_path39(float mu){
 mu=clamp(mu,.0,1.);
 return .5*inversesqrt(.255+.745*mu*mu);
}
vec3 dressed39(vec3 face,vec3 scale,vec3 bed,vec3 mud,float recess){
 vec3 raw=face*scale+bed;
 return mix(raw,min(mud,raw),recess);
}


#include "res://contact55.gdshaderinc"
// The submerged face receives a second image of each port in the
// water-air boundary.  Extend a short section of the rim as a cylinder.
// In its transverse plane a stationary ray minimizes |P-Q|+|Q-L|,
// Q=(x,h(x)).  Reintroduce the axial separation by the same ratio of
// distances.  The curved interface dilutes solid angle in one axis.
// Match the short-range DXR emitter without clipping colour channels.
vec3 lamp94(vec3 e){
 return e*(345./max(345.,max(e.r,max(e.g,e.b))));
}
vec3 seam_light56(vec3 p,vec3 delta,vec3 n,vec4 seam,vec2 inward,float pitch,
                  bool fill56,mat3 to_world,vec3 beta){
 float y=seam.y;
 float b=y+delta.y;
 if(y>=-.0003 || b>=-.008 || dot(inward,inward)<.96)return vec3(.0);
 float x0=seam.x-wall99(p.xz,int(seam.w),cut55[int(seam.w)],seam.x);
 float across=dot(delta.xz,inward);
 float x1=x0+across;
 float planar56=x0+across*y/(y+b);
 float x=max(.008,planar56);
 float m=.0;
 float h=.0;
 float r=.0;
 float l=.0;
 for(int j=0;j<5;j++){
  m=-.98*exp(-286.*x);
  h=-m/286.;
  vec2 a=vec2(x-x0,h-y);
  vec2 c=vec2(x-x1,h-b);
  r=max(.0001,length(a));
  l=max(.0001,length(c));
  if(j==4)break;
  a/=r;
  c/=l;
  float slope=a.x+c.x+m*(a.y+c.y);
  float u=a.y-m*a.x;
  float v=c.y-m*c.x;
  float curve=u*u/r+v*v/l-286.*m*(a.y+c.y);
  x=max(.0,x-clamp(slope/max(.00001,curve),-.010,.005));
 }
 vec2 dx=delta.xz*(r/(r+l));
 dx+=inward*(x-x0-dot(inward,dx));
 vec3 arm=vec3(dx.x,h-y,dx.y);
 float near56=length(arm);
 if(near56>=.11)return vec3(.0);
 vec3 path=delta-arm;
 float far56=length(path);
 vec3 from_port=path/far56;
 vec3 toward=arm/near56;
 float cosine=dot(n,toward);
 if(cosine<=.0)return vec3(.0);
 float inv=inversesqrt(1.+m*m);
 vec3 nadir=vec3(m*inward.x,-1.,m*inward.y)*inv;
 float ci=dot(nadir,from_port);
 float error56=length(toward-reflect(from_port,nadir));
 if(ci<=.001 || error56>.065)return vec3(.0);
 // The actual exit must still be in the same opening. Margin covers
 // the local-tangent assumption and the finite width of the lamp disk.
 int id=int(seam.w);
 float gap=gap55(p.xz+dx,id,cut55[id]);
 gap-=wall99(p.xz+dx,id,cut55[id],gap);
 float full=near56+far56;
 float pad=.001+.54*pitch+.034*near56/full;
 float area=smoothstep(.002-pad,.006+pad,gap);
 area*=1.-smoothstep(.018,.065,error56);
 area*=1.-smoothstep(.070,.110,near56);
 area*=1.-smoothstep(.024,.044,seam.z);
 area*=smoothstep(.0003,.0025,-y);
 if(area<=.0)return vec3(.0);
 float angle=(r+l)/full;
 float curvature=-286.*m*inv*inv*inv;
 float dilution=1./(1.+2.*curvature*angle*angle*(near56*far56/full)/ci);
 // Average the port's unresolved critical-angle transition.
 float blur=clamp(.034/full,.006,.095);
 float ct=sqrt(max(.0,1.-1.333*1.333*(1.-ci*ci)));
 float s=(1.333*ci-ct)/(1.333*ci+ct);
 float t=(ci-1.333*ct)/(ci+1.333*ct);
 float F=mix(1.,.5*(s*s+t*t),smoothstep(.6612-blur,.6612+blur,ci));
 bool narrow=lamp_mode==0;
 vec3 power56;
 if(fill56){
  float c=dot(-from_port,to_world*normalize(bracket85));
  power56=(narrow?vec3(.69,.886,1.)*2.14:vec3(.753,.847,1.)*5.787376)
          *dish_weight(c,full,true)*emitter_loss(full,narrow?1.51:1.19,12.);
 }else{
  vec3 cone=lamp_basis*from_port;
  power56=vec3(1.,.895,.797)*(narrow?1.07:7.60000*flood_gain(cone.z))
          *dish_weight(cone.z,full,false)*emitter_loss(full,narrow?1.82:1.42,14.);
  if(narrow && cone.z>.8345){
   vec2 uv=.5+vec2(-cone.x,cone.y)/(1.32*cone.z);
   power56+=vec3(1.093,.897,.722)*69.*finite_source(uv,full*cone.z,0.)*emitter_loss(full,1.82,21.);
  }
 }
 // The ordinary lamp attenuation is applied after this pass.
 return lamp94(power56)*exp(-beta*(full-length(delta)))*(cosine*area*F*dilution);
}


vec3 direct_light(vec3 xyz,vec3 n,vec3 view,vec2 mask,vec3 albedo,float rough,float spec,mat3 to_world,vec3 camera_pos,vec2 cavity_window,vec2 cavity_transfer,vec3 grain35,vec3 cov40,vec3 lamp_dye39,vec3 bracket_dye39,vec3 key_vis43,vec3 side_vis43,vec2 specCover48,vec4 seam56,vec2 inward56,float pitch56,vec3 plane97,vec3 mass97){
 bool narrow=volume_optics && lamp_mode==0;
 vec3 delta=emitter-xyz;
 float d=max(.001,length(delta));
 vec3 key=delta/d;
 vec3 cone=lamp_basis*key;
 vec3 flux=vec3(1.,.895,.797)*(lamp_mode==0?(narrow?1.07:1.28):(volume_optics?7.60000*flood_gain(cone.z):12.25))*dish_weight(cone.z,d,false)*emitter_loss(d,narrow?1.82:1.42,14.);
 if(narrow && cone.z>.8345){
  vec2 uv=.5+vec2(-cone.x,cone.y)/(1.32*cone.z);
  flux+=vec3(1.093,.897,.722)*69.*finite_source(uv,d*cone.z,0.)*emitter_loss(d,1.82,21.);
 }else if(!narrow && lamp_mode==0 && cone.z>.94264){
  vec2 uv=.5+vec2(-cone.x,cone.y)/(.708237*cone.z);
  flux+=vec3(1.,.91,.824)*93.*textureLod(profile,uv,0.).rgb*spot_lobe(cone.z,.94264,.34)*emitter_loss(d,1.62,21.);
 }

 vec3 local_color=albedo*mix(vec3(.38,.307,.22),clamp(albedo,vec3(.042),vec3(.52)),.49);
 // Evaluate each mineral response before applying the incident spectrum.
 // Split the two measured visibility integrals into nonnegative
 // inner and outer contributions. Retain cavity and contact terms
 // on both paths. No new radiance through a hidden aperture.
 vec3 farKey97=clamp(key_vis43-(1.-mass97)*mask.x,vec3(0.),key_vis43);
 vec3 farSide97=clamp(side_vis43-(1.-mass97)*mask.y,vec3(0.),side_vis43);
 vec3 key_response49=cavity_window.x*mineral_face97(lamp_dye39,key,view,n,rough,spec,grain35,cov40,
    (volume_optics && lamp_mode==1?.0268:.0325)/max(.12,d),key_vis43,mask.x*specCover48.x,plane97,farKey97)
    +mask.x*local_color*cavity_transfer.x;
 vec3 delta2=camera_pos+to_world*vec3(-.37,.13,-.13)-xyz;
 float dd=max(.001,length(delta2));
 vec3 second=delta2/dd;
 float c=dot(-second,to_world*normalize(bracket85));
 vec3 fill=(narrow?vec3(.69,.886,1.)*2.14:vec3(.753,.847,1.)*(lamp_mode==0?1.62:(volume_optics?5.787376:4.22)))
           *dish_weight(c,dd,true)*emitter_loss(dd,narrow?1.51:1.19,12.);
 float depth_factor=smoothstep(2.,15.,-.5*(xyz.y+camera_pos.y));
 vec3 beta=mix(vec3(.267,.128,.093),vec3(.303,.145,.087),depth_factor);
 vec3 side_ext39=beta+vec3(.68,.6392,.5644)*(volume_optics?lamp_water39.y:0.);
 // Common pass uses d. Only transfer the signed bracket distance difference.
 fill*=exp(side_ext39*(d-dd));
 vec3 side_response49=cavity_window.y*mineral_face97(bracket_dye39,second,view,n,rough,spec,grain35,cov40,
    .034/max(.12,dd),side_vis43,mask.y*specCover48.y,plane97,farSide97)+mask.y*local_color*cavity_transfer.y;
 if(volume_optics){
  // Same calibrated white response as rt/bands42.hlsli and connect42.
  // Factor = balance * luminance(nominal LED) /
  //           (nominal LED * luminance(balance * M(0) * white)).
  // No normalization based on the actual receiver or the emitter angle.
  float eye49=length(xyz-camera_pos);
  // Forward scattering on each lamp-to-stone leg. The visibility
  // pass estimates relative transmission, not the extra irradiance.
  // Use the short, nearly collinear limit of relight64 at the same
  // wavelength-dependent residual extinction. Keep only the first
  // event. No independent pedestal in deep shadow or in the spot.
  if(lamp_mode==1){
   vec3 beta85=max(vec3(0.),side_ext39-vec3(.193,.046,.010));
   vec3 b85=min(.86*beta85,vec3(.092,.086,.067)+lamp_water39.y*vec3(.25,.21,.17));
   vec3 k85=.90*.953*b85;
   key_response49*=1.+k85*min(d,4.)*smoothstep(.08,.16,d);
   side_response49*=1.+k85*min(dd,4.)*smoothstep(.08,.16,dd);
  }
  vec3 key_factor49=vec3(.93038626,1.00198788,1.22728197);
  vec3 side_factor49=narrow?vec3(.82225354,1.01603068,1.22264991)
                             :vec3(.74064579,1.04473903,1.20185703);
  key_response49=max(vec3(.0),torch41(d+eye49)*key_response49)*key_factor49;
  side_response49=max(vec3(.0),bracket41(dd+eye49)*side_response49)*side_factor49;
  if(seam56.w>=.0 && seam56.y<-.0003 && seam56.z<.044){
   // The specular leg conserves power, including the direct mask as
   // a local visibility estimate. Keep both ports and spectra separate.
   vec3 imageA=seam_light56(wp,emitter-wp,n,seam56,inward56,pitch56,false,to_world,side_ext39);
   vec3 imageB=seam_light56(wp,camera_pos+to_world*vec3(-.37,.13,-.13)-wp,n,seam56,inward56,pitch56,true,to_world,side_ext39);
   vec3 bounceA=lamp_dye39*cavity_window.x*key_vis43*imageA;
   vec3 bounceB=bracket_dye39*cavity_window.y*side_vis43*imageB*exp(side_ext39*(d-dd));
   vec3 secondary56=key_factor49*max(vec3(.0),torch41(d+eye49)*bounceA)
                   +side_factor49*max(vec3(.0),bracket41(dd+eye49)*bounceB);
   return lamp94(flux)*key_response49+lamp94(fill)*side_response49+secondary56;
  }
 }
 return lamp94(flux)*key_response49+lamp94(fill)*side_response49;
}

// Intersect the view ray with the upper sand layer. Use a fixed LOD
// through the search, then filter the final material with the original
// footprint to avoid derivatives across neighbouring disocclusions.
vec2 sand_intersection(vec2 uv,vec2 tangent,float lod){
 float previous=-.06;
 float span=.036;
 for(int i=0;i<=12;i++){
  float h=.036-.005*float(i);
  float dz=.06*(textureLod(bedform,uv+tangent*h,lod).b-.4)-h;
  if(dz>=0.){
   // Two bracketed secant estimates for a continuous hit on the lee face.
   float a=h+.005;
   float b=h;
   float da=previous;
   float db=dz;
   float candidate=mix(a,b,clamp(-da/max(.000001,db-da),.0,1.));
   float hit=.06*(textureLod(bedform,uv+tangent*candidate,lod).b-.4)-candidate;
   if(hit>=0.){b=candidate;db=hit;}else{a=candidate;da=hit;}
   span=mix(a,b,clamp(-da/max(.000001,db-da),.0,1.));
   break;
  }
  previous=dz;
  span=h;
 }
 return tangent*span;
}
// Visibility of the small ripples missing from the macro DXR mesh.
// March the shadow ray in metres on the same local tangent plane as the eye.
// Fade unresolved penumbrae and account for the lamp and fill independently.
float sand_visibility(vec2 uv,float center,float strength,float lod,vec3 dir,vec3 plane,float blur,mat2 flow){
 float rise=max(.0,dot(dir,plane));
 if(rise>.89 || strength<.01)return 1.;
 vec2 step_uv=flow*(dir.xz-plane.xz*rise)/6.144;
 float t=.0037;
 float blocked=.0;
 for(int j=0;j<6;j++){
  float near_h=textureLod(bedform,uv+t*step_uv,lod).b;
  float excess=(near_h-center)*strength*.060-rise*t;
  blocked=max(blocked,smoothstep(.00016,.00118+blur*t+.00043*lod,excess));
  t*=1.94;
 }
 return 1.-.88*blocked*strength;
}

// Exact mesh intersection lines baked by imprint.cpp. Each 96 mm square
// addresses a padded 24 x 24 texel tile. Pages and data share one linear
// texture. RG encodes the outward vector and a 26 mm distance ramp.
// Check the measured bed elevation as a separate guard against ledges.
uniform sampler2D seam_atlas:filter_linear,repeat_disable;
uniform bool seam_ready=false;
vec4 seam_field(vec3 p){
 vec2 tile_coord=p.xz/.096;
 ivec2 page=ivec2(floor(tile_coord))+ivec2(584,20);
 if(any(lessThan(page,ivec2(0))) || any(greaterThanEqual(page,ivec2(704,2400))))return vec4(0.);
 vec4 address=round(texelFetch(seam_atlas,page,0)*255.);
 if(address.x<.5)return vec4(0.);
 vec2 origin=vec2(704.,0.)+26.*vec2(address.x-1.,address.y)+1.;
 vec2 uv=(origin+24.*fract(tile_coord))/vec2(textureSize(seam_atlas,0));
 vec4 imprint=textureLod(seam_atlas,uv,0.);
 vec2 projected=imprint.rg*2.-1.;
 float radius=length(projected);
 float level=-.001*dot(address.ba,vec2(1.,256.))+1.02*(imprint.a-.5);
 float fit=1.-smoothstep(.013,.046,abs(p.y-level));
 return vec4(projected/max(.11,radius),imprint.b*2.-1.,fit*clamp(radius,.0,1.));
}

// A fitted scree face can see the displaced sand along a low ray even
// though the ray cleared the actual bed. Integrate only the extra height
// missing from the DXR mesh. Terms are lengths in metres along the bed
// normal; source radius is projected over the true source distance.
float sand_at_foot(vec2 uv,mat2 flow,vec3 ray,float radius,vec3 floor_n,
                   float lift,float depth_scale,float lod){
 float range_to_lamp=max(.1,length(ray));
 vec3 dir=ray/range_to_lamp;
 float up=dot(dir,floor_n);
 vec2 steps=flow*dir.xz/6.144;
 float t=.0026;
 float hidden=0.;
 for(int i=0;i<5;i++){
  float top=(textureLod(bedform,uv+t*steps,lod).b-.4)*depth_scale;
  float bare=lift+t*up;
  // Do not count rays below the mesh a second time, or shadow with
  // negative relief. Soften the first sub-texel crossing.
  float spread=.00066+.00031*lod+radius*t/range_to_lamp;
  float cover=smoothstep(-spread,spread,top-bare-.00039);
  hidden=max(hidden,cover*smoothstep(.0,spread,bare));
  t*=1.86;
 }
 return 1.-.87*hidden;
}

// A porous bed of thickness D occupies the first few centimetres
// behind the surveyed surface. The front can open into a chamber
// or interrupt a cavity several times along one ray.
uniform sampler3D vugs:filter_linear,repeat_enable;
uniform sampler3D mould_field:filter_linear,repeat_enable;
uniform sampler3D matrix_field:filter_linear,repeat_enable;
uniform sampler3D solution_field:filter_linear,repeat_enable;
uniform bool trace_septa=false;
uniform bool record_exchange=false;
uniform float solution_gain:hint_range(0.,1.,.01)=1.;
float pressure(vec3 p){
 return (textureLod(solution_field,p,0.).a*255.-128.)*(1./39.);
}
vec3 pressure_gradient(vec3 packed_slope){
 vec3 value=(packed_slope*255.-128.)*(1./126.);
 return 112.*value/max(vec3(.005),1.-abs(value));
}
float bank_resist(float z){
 float f=z*z;
 float r=f*f;
 return .535*z+.39*f*z+4.18*r*r;
}
float bank_slope(float z){
 float f=z*z;
 return .535+1.17*f+33.44*z*f*f*f;
}
// Test a chord from the displaced intersection toward the LED.
// Estimate penumbra with a finite angular radius using the field gradient
// perpendicular to the ray at each potential blocker.
float bank_transmission(vec3 at,mat3 frame,vec3 n,vec3 ray,float height,
                        float inv_depth,float bias,float radius){
 float dist=max(.06,length(ray));
 vec3 toward=ray/dist;
 float rise=dot(n,toward);
 float span=min(.116,height/max(.02,rise));
 vec3 delta=frame*toward;
 float score=-3.;
 int count_rays=trace_septa?48:12;
 for(int i=1;i<=count_rays;i++){
  float t=float(i)/float(count_rays);
  float s=span*t*(.51+.49*t);
  float u=max(0.,(height-rise*s)*inv_depth);
  vec4 rock=textureLod(solution_field,at+delta*s,0.);
  float margin=bias+bank_resist(u)-(rock.a*255.-128.)*(1./39.);
  if(margin>-.7){
   vec3 grad=transpose(frame)*pressure_gradient(rock.xyz)+n*(bank_slope(u)*inv_depth);
   float slope=length(grad-toward*dot(grad,toward));
   float radius_field=slope*(.00036+s*radius/dist);
   score=max(score,(margin-.041)/(.025+radius_field));
  }
  if(score>=1.)break;
 }
 return 1.-.975*disk_edge(score);
}

// Deterministic diffuse transfer at scales smaller than the DXR triangles.
// Resolve the two lamp paths independently. All intersections use the
// same local chart and threshold as the primary ray. Use fixed world
// directions to avoid swimming or stochastic sparkle while panning.
// Pair opposite directions before marching. The backfacing weight is
// identically zero. Each lane still evaluates the complete quadrature.
vec3 calcite_exchange(vec3 at,mat3 frame,vec3 n,vec3 wall,float height,
                      float inv_depth,float bias,vec3 key_ray,vec3 fill_ray){
 int pairs=record_exchange?13:(trace_septa?7:6);
 int steps=record_exchange?10:(trace_septa?8:6);
 int checks=record_exchange?6:(trace_septa?5:4);
 float projected=0.;
 float escape=0.;
 vec2 gathered=vec2(0.);
 vec3 dir0=normalize(key_ray);
 vec3 dir1=normalize(fill_ray);
 vec2 ups=vec2(dot(n,dir0),dot(n,dir1));
 vec2 day=smoothstep(vec2(0.),vec2(.14),ups);
 vec3 beam0=frame*dir0;
 vec3 beam1=frame*dir1;
 for(int i=0;i<pairs;i++){
  vec3 v;
  float quadrature=1.;
  if(!trace_septa || i>=7){
   int k=trace_septa?i-7:i;
   float x=((k&1)!=0?1.:-1.)*(trace_septa?.70710678:.52573111);
   float y=trace_septa?.70710678:.85065081;
   v=k<2?vec3(0.,x,y):(k<4?vec3(y,0.,x):vec3(x,y,0.));
   quadrature=trace_septa?.8:1.;
  }else if(i<3){
   v=i==0?vec3(1.,0.,0.):(i==1?vec3(0.,1.,0.):vec3(0.,0.,1.));
  }else{
   quadrature=record_exchange?.675:1.125;
   int b=i-3;
   v=.57735027*vec3((b&1)!=0?1.:-1.,(b&2)!=0?1.:-1.,1.);
  }
  float cosine=dot(v,wall);
  float w=abs(cosine)*quadrature;
  if(w<.0003)continue;
  v*=sign(cosine);
  projected+=w;
  float rise=dot(n,v);
  float distance_cap=rise>=0.?height/max(rise,.001):(1./inv_depth-height)/(-rise);
  float span=min(.127,distance_cap);
  vec3 uv_step=frame*v;
  float earlier=.0;
  float p0=.011;
  float remain=1.;
  int j=0;
  // Group by contact number instead of step number. Neighbouring
  // fragments often first see the same pore at different steps.
  // The state resumes at the next sample without re-marching.
  while(j<steps && remain>0.){
   float hit=0.;
   float coverage_delta=0.;
   while(j<steps){
    j++;
    float t=float(j)/float(steps);
    float s=span*t*(.45+.55*t);
    float depth_here=max(0.,(height-rise*s)*inv_depth);
    float h=pressure(at+uv_step*s)-bias-bank_resist(depth_here);
    float width=.09*min(1.,s/.005);
    float through=smoothstep(-.011-width,-.011+width,h);
    if(through<remain){
     hit=mix(earlier,s,clamp(p0/max(.00001,p0-h),.0,1.));
     coverage_delta=remain-through;
     remain=through;
    }
    p0=max(.0,h);
    earlier=s;
    if(coverage_delta>0.)break;
   }
   if(hit<=.00038)continue;
   float wet=smoothstep(.00038,.0022,hit);
   vec3 sample_uv=at+uv_step*hit;
   float z=max(.0,height-rise*hit);
   vec3 grad=transpose(frame)*pressure_gradient(textureLod(solution_field,sample_uv,0.).rgb);
   vec3 n2=normalize(grad+n*(bank_slope(z*inv_depth)*inv_depth));
   vec2 incidence=vec2(dot(n2,dir0),dot(n2,dir1));
   vec2 energy=vec2(0.);
   for(int lamp_index=0;lamp_index<2;lamp_index++){
    float up=ups[lamp_index];
    float inc=incidence[lamp_index];
    if(inc<=.001||up<=.001)continue;
    vec3 step_uv=lamp_index==0?beam0:beam1;
    float run=min(.127,z/up);
    float light=day[lamp_index]*smoothstep(.0,.13,inc);
    for(int k=1;k<=checks;k++){
     float a=float(k)/float(checks);
     float sl=a*run;
     float margin=pressure(sample_uv+sl*step_uv)-bias-bank_resist(max(.0,z-sl*up)*inv_depth);
     light=min(light,smoothstep(-.064-.14*a,.017+.14*a,margin));
     if(light<=.002)break;
    }
    energy[lamp_index]=inc*light;
   }
   gathered+=energy*(w*wet*coverage_delta);
  }
  escape+=w*remain*smoothstep(.0,.15,rise)*smoothstep(.63,1.0,span/max(.0001,distance_cap));
 }
 return vec3(gathered,escape)/max(.001,projected);
}

void solution_surface(vec3 pos,vec3 n,vec3 eye,float facing,float amount,
                      float bank,float stain,float footprint_m,
                      vec3 main_ray,vec3 side_ray,inout vec3 shading,
                      inout vec3 stone_rgb,inout vec3 cavity_gain,inout vec2 windows,inout vec4 pore_hit){
 mat3 axes=mat3(vec3(.60,.224,.768),vec3(0.,.96,-.28),vec3(-.80,.168,.576));
 vec3 bed_pos=axes*pos;
 vec3 rate=vec3(.676,.844,.708);
 vec3 freq=vec3(1.83,2.05,1.67);
 vec3 phase=bed_pos.yzx*freq+vec3(.93,1.89,.35);
 vec3 start=fract((bed_pos+.132*sin(phase))*rate);
 vec3 wave=.132*cos(phase)*freq;
 mat3 frame=mat3(rate*vec3(1.,0.,wave.z),rate*vec3(wave.x,1.,0.),rate*vec3(0.,wave.y,1.))*axes;
 vec4 raw=textureLod(solution_field,start,0.);
 float bias=mix(1.73,.524,bank)+.35*(1.-amount);
 float level=(raw.a*255.-128.)*(1./39.)-bias;
 if(level<-.93)return;
 vec3 slope=transpose(frame)*pressure_gradient(raw.rgb);
 float spread=length(slope-n*dot(slope,n));
 float blur=clamp(.39*footprint_m*spread,.051,.315);
 // A thin chipped rind. The iron skin grades into oxide retained at
 // sheltered lips. There is bare, smooth lime on scoured shelves.
 float peel=smoothstep(-.86,-.28,level)*(1.-smoothstep(-.29,.22,level));
 float chip=amount*peel*(.34+.42*bank);
 vec3 exposed=vec3(.423,.353,.248)*(.74+.71*stone_rgb.r);
 stone_rgb=mix(stone_rgb,exposed,chip*(.38+.49*stain));
 if(level<=0.)return;
 float depth=.103*mix(.49,1.,bank)*min(1.,1.93*facing);
 float inv_depth=1./depth;
 vec3 line=-(frame*eye)*(depth/max(.045,facing));
 // Keep the first wall, including thin septa. The rapid decay at
 // the back of the layer closes every pocket before z=1.
 float lo=0.,hi=1.,f_lo=level,f_hi=-.8;
 if(trace_septa){
 // Subdivide at every interpolation boundary. A segment inside
 // one trilinear cell can still have an interior minimum. Probe
 // that minimum only if a narrow partition could be in the way.
 vec3 grid=line*224.;
 vec3 tile=fract(start*224.-.5);
 vec3 pitch_t=1./max(abs(grid),vec3(1.e-9));
 vec3 edge=mix(tile,1.-tile,step(vec3(0.),grid))*pitch_t;
 float length_grid=length(grid);
 // Bound is 24 uniform intervals plus crossings. ||grid|| is
 // bounded by 224 * .103 * 1.93 * .844 * (1 + .132 * 2.05).
 for(int j=0;j<112;j++){
  float t=min(min(lo+1./24.,1.),min(edge.x,min(edge.y,edge.z)));
  edge+=step(edge,vec3(t))*pitch_t;
  float v=pressure(start+line*t)-bias-bank_resist(t);
  if(v<=0.){hi=t;f_hi=v;break;}
  if(min(f_lo,v)<.28 && (t-lo)*length_grid>.14){
   float m=.5*(lo+t);
   float q_mid=pressure(start+line*m)-bias-bank_resist(m);
   if(q_mid<=0.){hi=m;f_hi=q_mid;break;}
   float curve=2.*(f_lo+v-2.*q_mid);
   if(curve>abs(f_lo-v)){
    float x=mix(lo,t,.5+.5*(f_lo-v)/curve);
    float y=pressure(start+line*x)-bias-bank_resist(x);
    if(y<=0.){hi=x;f_hi=y;break;}
   }
  }
  lo=t;f_lo=v;
 }
 }else{
 for(int j=1;j<=24;j++){
  float t=float(j)/24.;
  float v=pressure(start+line*t)-bias-bank_resist(t);
  if(v<=0.){hi=t;f_hi=v;break;}
  lo=t;f_lo=v;
 }
 }
 for(int j=0;j<2;j++){
  float t=.5*(lo+hi);
  float v=pressure(start+line*t)-bias-bank_resist(t);
  if(v>0.){lo=t;f_lo=v;}else{hi=t;f_hi=v;}
 }
 float u=mix(lo,hi,f_lo/max(.000001,f_lo-f_hi));
 float cut=depth*u;
 vec3 uv=start+line*u;
 vec3 gn=transpose(frame)*pressure_gradient(textureLod(solution_field,uv,0.).rgb);
 vec3 shell=gn*depth+n*bank_slope(u);
 shell+=eye*max(0.,.072-dot(shell,eye));
 vec3 offset=eye*(cut/max(.045,facing));
 vec4 chip_map=textureLod(micro_relief,(pos-offset)*vec3(1.83,2.15,2.04),0.);
 vec3 coarse=normalize(shell);
 vec3 cavity_n=normalize(coarse+.296*(chip_map.rgb-.5));
 float mixin=amount*smoothstep(.0,blur,level);
 float deep=smoothstep(.003,.036,cut);
 float under=smoothstep(.003,.022,cut);
 float neck=smoothstep(0.,.006,cut);
 shading=normalize(mix(shading,cavity_n,mixin*mix(.63,1.,neck)));
 // Let fresh, broken faces keep their intrinsic reflectance. Iron
 // comes from the host and pores, not from the darkening effect of depth.
 float oxide=smoothstep(.32,.77,stain+.41*(chip_map.a-.5))*(.18+.55*deep);
 vec3 lime=mix(stone_rgb,vec3(.404,.328,.232),.31)*(.67+.56*chip_map.a);
 lime*=mix(vec3(1.),vec3(.44,.295,.156),oxide);
 stone_rgb=mix(stone_rgb,lime,mixin*neck);
 float openness=clamp((.28+.72*max(.0,dot(coarse,n)))*(1.-.18*under-.53*deep),.13,1.);
 vec2 transfer=vec2(.0);
 if(lamp_mode!=2 && use_aperture && cut>.00062){
  vec3 exchange=calcite_exchange(uv,frame,n,coarse,cut,inv_depth,bias,main_ray+offset,side_ray+offset);
  // Integrate a further diffuse return in a closed limestone pore
  // using the unoccluded solid angle estimated above.
  float rim=smoothstep(.00062,.004,cut);
  openness=mix(openness,.32*openness+.68*exchange.z,rim);
  transfer=exchange.xy*(rim/(1.-.29*(1.-openness)));
 }
 // Sheltered rock retains more oxide, but the exposed side of a pit
 // can stay bright, even when the seat is dark.
 float veil26=deep*smoothstep(.40,.96,1.-openness)*(.44+.56*stain);
 stone_rgb*=mix(vec3(1.),vec3(.30,.265,.234),veil26*mixin);
 cavity_gain=vec3(transfer*mixin,mix(1.,openness,mixin*neck));
 pore_hit=vec4(offset,mixin);
 if(lamp_mode!=2 && cut>.00062){
  float k=bank_transmission(uv,frame,n,main_ray+offset,cut,inv_depth,bias,key_shadow_radius(.0325));
  float factor=mixin*smoothstep(.00062,.002,cut);
  if(use_aperture){
   float f=bank_transmission(uv,frame,n,side_ray+offset,cut,inv_depth,bias,.034);
   windows*=mix(vec2(1.),vec2(k,f),factor);
  }else{
   stone_rgb*=mix(1.,k,factor*.78);
  }
 }
}

#include "res://spring.gdshaderinc"


// Trace the first interface of a weathered rind in world coordinates.
// Local zero surface is the registered wall. x and ray length are in m,
// the packed volume stores a signed slope and a nonnegative cut depth.
// A second family of nodules crosses both the wall and the little
// etched field. Its lattice is wider, with a non-integer period ratio.
uniform sampler3D inclusions_field:filter_linear,repeat_enable;
vec3 pocket_coord(vec3 tc){return tc*.4781+vec3(.659,.127,.293);}
vec3 matrix_coord(vec3 hit){
 mat3 turn=mat3(vec3(.60,.80,.0),vec3(-.64,.48,.60),vec3(.48,-.36,.80));
 vec3 p=turn*hit;
 vec3 phase=p.yzx*vec3(9.31,11.2,8.94);
 return (p+.034*sin(phase)+vec3(.09,.23,.04))/.398;
}
float merge_depth(float a,float b){
 float diff=max(0.,.001-abs(a-b));
 return max(a,b)+250.*diff*diff;
}
float rind_depth(vec3 tc) {
 float micro=textureLod(mould_field,tc,0.).a*.031875;
 float vug=textureLod(inclusions_field,pocket_coord(tc),0.).r*.02071875;
 return merge_depth(micro,vug);
}
// The derivative of the coarse field is evaluated in texture space,
// then pulled back through both the warp and the angular rotation.
vec3 pocket_slope(vec3 v){
 const vec3 da=vec3(.003125,0.,0.);
 vec3 p=vec3(textureLod(inclusions_field,v+da.xyz,0.).r-textureLod(inclusions_field,v-da.xyz,0.).r,
             textureLod(inclusions_field,v+da.yxz,0.).r-textureLod(inclusions_field,v-da.yxz,0.).r,
             textureLod(inclusions_field,v+da.yzx,0.).r-textureLod(inclusions_field,v-da.yzx,0.).r);
 return p*(.02071875*.4781/(.00625*.398));
}


float rind_light(vec3 tc,mat3 to_volume, vec3 towards, vec3 normal0,
                 float relief, float recess, float pen_width, float radius) {
 float r=length(towards);
 vec3 l=towards/max(.001,r);
 float rise=dot(l,normal0);
 if(rise<-.17){return 0.;}
 if(recess<.00072 && rise>.39){return 1.;}
 vec3 step_l=to_volume*l;
 float spread=radius/max(.32,r);
 float pass=1.;
 float span=.00155;
 int count=record_exchange?10:6;
 for(int j=0;j<count;j++){
  float s=span;
  float gap=rise*s-recess;
  if(gap>pen_width+.001){break;}
  float w=pen_width+spread*s;
  float test=gap+relief*rind_depth(tc+step_l*s);
  pass=min(pass,smoothstep(-w,w,test+.00041));
  if(pass<.003){break;}
  span=span*(record_exchange?1.38:1.76)+.00089;
 }
 return pass;
}

void etched_rind(vec3 position,vec3 north,vec3 gaze,float face,
                 vec3 key,vec3 softbox,float cover,float strength,
                 float pixel,inout vec3 shading,inout vec3 substrate,
                 inout vec2 trans,inout vec3 cavity,inout vec4 etch_hit){
 mat3 turn=mat3(vec3(.60,.80,.0),vec3(-.64,.48,.60),vec3(.48,-.36,.80));
 vec3 p=turn*position;
 vec3 phase=p.yzx*vec3(9.31,11.2,8.94);
 vec3 tc=(p+.034*sin(phase)+vec3(.09,.23,.04))/.398;
 vec3 wave=.034*vec3(9.31,11.2,8.94)*cos(phase);
 mat3 warp=mat3(vec3(1.,0.,wave.z),vec3(wave.x,1.,0.),vec3(0.,wave.y,1.))*turn;
 mat3 jacobian=warp*(1./.398);
 float f=max(.186,face);
 vec3 dir=jacobian*gaze;
 float start=strength*rind_depth(tc);
 float t0=0.,gap0=start;
 float t1=start/f,gap1=0.;
 // Seek the first hit. Use the incident slope to limit the
 // marching interval at near-tangent incidence.
 if(start>.000001){
  // Follow the first zero of the union of mould and inclusion relief.
  // A positive gap is still water. Always sample both ends of a
  // bracket before the secant iterations, including on a thin septum.
  float dt=mix(.0023,.0044,f)*(record_exchange?.76:1.);
  float limit=.032*strength/f;
  for(int j=0;j<64;j++){
   float ds=min(dt,.00056+gap0/(f+.43));
   if(gap0<.00028)ds=min(ds,max(.00015,gap0/f));
   t1=j==63?limit:min(limit,t0+ds);
   gap1=strength*rind_depth(tc-dir*t1)-f*t1;
   if(gap1<=.000001)break;
   t0=t1;gap0=gap1;
  }
  if(gap1<-.000001){
   for(int j=0;j<2;j++){
    float t=mix(t0,t1,clamp(gap0/(gap0-gap1),.05,.95));
    float h=strength*rind_depth(tc-dir*t)-f*t;
    if(h>0.){t0=t;gap0=h;}else{t1=t;gap1=h;}
   }
   t1=mix(t0,t1,gap0/max(.000001,gap0-gap1));
  }
 }
 tc-=dir*t1;
 vec4 packed_rind=textureLod(mould_field,tc,0.);
 vec3 u=(packed_rind.rgb*255.-128.)/126.;
 // The encoded step was 2.5 mm for 192 cells. Trace at 398 mm per
 // period: restore the same derivative as the height used for intersection.
 vec3 grad=transpose(warp)*((.48/.398)*1.2*u/max(vec3(.006),1.-abs(u)));
 vec3 vug_coord=pocket_coord(tc);
 vec4 sample_wall=textureLod(inclusions_field,vug_coord,0.);
 float old_depth=packed_rind.a*.031875;
 float new_depth=sample_wall.r*.02071875;
 float blend=clamp(.5+500.*(new_depth-old_depth),0.,1.);
 if(blend>.001){
  grad=mix(grad,transpose(warp)*pocket_slope(vug_coord),blend);
 }
 float depth=merge_depth(old_depth,new_depth);
 vec3 corrected=shading+grad*strength;
 corrected+=north*max(.0,.14-dot(north,corrected));
 vec3 ridge=normalize(corrected);

 float indent=t1*f;
 vec3 offset=gaze*t1;
 float pen=.00041+pixel*.26;
 vec2 view_lights=vec2(1.);
 if(trans.x>.002){view_lights.x=rind_light(tc,jacobian,key+offset,north,strength,indent,pen,key_shadow_radius(.032));}
 if(trans.y>.002){view_lights.y=rind_light(tc,jacobian,softbox+offset,north,strength,indent,pen,.032);}
 float throat=smoothstep(.0035,.0152,depth);
 float crust=1.-smoothstep(.00055,.0038,depth);
 float band=smoothstep(.13,.77,length(grad))*crust;
 float trapped=(.46+.54*smoothstep(.009,.019,depth))*throat*(1.-.24*smoothstep(.16,1.1,length(grad)));
 vec3 dye=mix(vec3(1.),vec3(.73,.60,.468),trapped);
 dye+=vec3(.35,.44,.56)*band;
 dye+=vec3(.025,.021,.017)*crust;
 dye*=1.-.51*smoothstep(.008,.016,depth);
 float dark_grain=smoothstep(.003,.010,new_depth)*blend*(.64+.36*sample_wall.b);
 dye*=mix(vec3(1.),vec3(.72,.55,.38),dark_grain);
 substrate*=mix(vec3(1.),dye,cover);
 cavity.z*=1.-cover*.39*throat;
 cavity.xy+=cover*(1.-view_lights)*(.039+.070*throat);
 trans*=mix(vec2(1.),view_lights,cover);
 etch_hit=vec4(offset,cover);
 shading=normalize(mix(shading,ridge,cover));
}

// Karst, Germany, Sara Carena (CC BY 4.0), see tools/chert.
// The two maps share a 1.152 m square in model space. Heights are
// signed millimetres divided into six codes; slopes are -dH/dx,-dH/dy.
// The chart is orthogonal and independent of the contorted bedding.
float scan_level(vec3 p,vec3 w,float lod){
 float a=0.;
 if(w.x>0.)a+=textureLod(karren,p.zy,lod).a*w.x;
 if(w.y>0.)a+=textureLod(karren,p.xz,lod).a*w.y;
 if(w.z>0.)a+=textureLod(karren,p.xy,lod).a*w.z;
 return (255.*a-128.)/6000.;
}
vec3 karst_intersect(vec3 start,vec3 delta,vec3 w,float lod,float height_scale,float top){
 float h0=top,gap0=top;
 float h1=0.,gap1=0.;
 // Bracket the nearest root at grazing incidence. The world-space
 // footprint is held constant when neighbouring rays cross a ridge.
 int count=record_exchange?12:7;
 float step_h=top*2./float(count);
 for(int k=1;k<=count;k++){
  h1=top-step_h*float(k);
  gap1=h1-height_scale*scan_level(start+h1*delta,w,lod);
  if(gap1<=0.)break;
  h0=h1;
  gap0=gap1;
 }
 for(int j=0;j<2;j++){
  float probe=mix(h0,h1,clamp(gap0/max(.0000001,gap0-gap1),.08,.92));
  float gap=probe-height_scale*scan_level(start+probe*delta,w,lod);
  if(gap>0.){h0=probe;gap0=gap;}else{h1=probe;gap1=gap;}
 }
 return start+mix(h0,h1,clamp(gap0/max(.0000001,gap0-gap1),0.,1.))*delta;
}
float karren_light(vec3 hit,vec3 w,mat3 grid,vec3 ray,vec3 plane,float radius,float lod,float scale,float base){
 float range_m=max(.11,length(ray));
 vec3 l=ray/range_m;
 float nl=dot(plane,l);
 if(nl>.936 || nl<-.19)return 1.;
 vec3 slope=grid*(l-nl*plane);
 float visible_disk=1.;
 int limit=record_exchange?8:5;
 float span=.0022;
 for(int i=0;i<limit;i++){
  float crest=scale*scan_level(hit+slope*span,w,lod)-base;
  float bias=.00028+.00034*lod;
  float pen=.00042+radius*span/range_m;
  float margin=span*nl+bias-crest;
  visible_disk=min(visible_disk,smoothstep(-pen,pen,margin));
  if(span*nl>.023-base || visible_disk<.004)break;
  span*=record_exchange?1.595:2.06;
 }
 return mix(visible_disk,1.,smoothstep(.71,.936,nl));
}
void karren_face(vec3 p,vec3 plane,vec3 v,vec3 key,vec3 fill,mat3 grid,vec3 w,
                  vec3 fd_x,vec3 fd_y,float footprint,float field_strength,float scan_scale,float iron,vec3 pigment,
                  inout vec3 colour,inout vec3 normal_ws,inout vec2 visibility,
                  inout float polish_mix){
 vec3 coord=p+vec3(.15,.734,.326);
 float lod=max(.0,log2(max(.00022,footprint)/.001125)-.28);
 vec3 chart_plane=normalize(cross(fd_x,fd_y));
 chart_plane*=sign(dot(chart_plane,v));
 vec3 intersection_plane=normalize(plane+chart_plane);
 vec3 tx=.824*grid*fd_x;
 vec3 ty=.824*grid*fd_y;
 float facing=dot(v,intersection_plane);
 // Registration is independent of the view-facing coverage, grain
 // and weathering masks. Only broad beds change the metric scale.
 float height_scale=scan_scale;
 vec3 hit=coord;
 if(lod<2.4 && facing<.997){
  vec3 tangent=grid*(v-intersection_plane*facing)/max(.24,facing);
  float factor=(1.-smoothstep(1.56,2.4,lod))*smoothstep(.045,.35,facing);
  if(factor>.001)hit=karst_intersect(coord,tangent*factor,w,lod,height_scale,.02134*height_scale);
 }
 vec4 dye=vec4(0.);
 vec2 details=vec2(0.);
 vec3 grad=vec3(0.);
 vec4 u;
 if(w.x>0.){
  dye+=textureGrad(karren,hit.zy,tx.zy,ty.zy)*w.x;
  u=textureGrad(karren_slope,hit.zy,tx.zy,ty.zy);
  details+=u.ba*w.x;
  grad.zy+=(u.xy*255.-128.)*(w.x/94.);
 }
 if(w.y>0.){
  dye+=textureGrad(karren,hit.xz,tx.xz,ty.xz)*w.y;
  u=textureGrad(karren_slope,hit.xz,tx.xz,ty.xz);
  details+=u.ba*w.y;
  grad.xz+=(u.xy*255.-128.)*(w.y/94.);
 }
 if(w.z>0.){
  dye+=textureGrad(karren,hit.xy,tx.xy,ty.xy)*w.z;
  u=textureGrad(karren_slope,hit.xy,tx.xy,ty.xy);
  details+=u.ba*w.z;
  grad.xy+=(u.xy*255.-128.)*(w.z/94.);
 }
 float h=height_scale*scan_level(hit,w,lod);
 vec3 slope=transpose(grid)*grad*1.152*height_scale;
 slope-=plane*dot(slope,plane);
 vec3 patch_normal=normalize(plane+slope);
 float eroded=smoothstep(.54,.97,details.y);
 // Account for the warmer source limestone when projecting the
 // de-lit reflectance into the light and ferric beds of this cave.
 vec3 mass=dye.rgb/vec3(.334,.2134,.1112);
 vec3 host=mix(vec3(.328,.302,.253),vec3(.379,.221,.073),iron);
 vec3 patch_colour=host*pow(clamp(mass,vec3(.067),vec3(2.6)),vec3(.84));
 patch_colour*=mix(vec3(1.),pigment,.21);
 patch_colour*=pow(max(.05,details.x),.85);
 float coat=field_strength*(.96-.22*eroded);
 normal_ws=normalize(mix(normal_ws,patch_normal,coat));
 colour=mix(colour,patch_colour,field_strength*.92);
 polish_mix=field_strength*(1.-eroded);
 if(lamp_mode!=2 && lod<2.42){
  float cover=field_strength*(1.-smoothstep(1.48,2.42,lod));
  float b=karren_light(hit,w,grid,key,plane,key_shadow_radius(.0325),lod,height_scale,h);
  if(use_aperture){
   float f=karren_light(hit,w,grid,fill,plane,.034,lod,height_scale,h);
   visibility*=mix(vec2(1.),vec2(b,f),cover);
  }else colour*=mix(1.,b,.74*cover);
 }
}


// Secondary dissolution at millimetre scale. Water is positive in the
// 224 mm tile. trace in a local affine chart and use its transpose for
// the flux normal, including the shear and bedding compression.
float vug_clearance(vec3 uv){
 return (textureLod(vugs,uv,0.).r*255.-128.)/12.;
}
// Segment to the aperture, independent for each emitter. The shadow
// softens with the solid angle of the source and the receiver footprint.
float throat_light(vec3 uv,mat3 stretch,vec3 lamp,vec3 plane,float depth,float radius,float offset,float px){
 float distance_m=max(.001,length(lamp));
 vec3 ray=lamp/distance_m;
 float exit_rate=dot(ray,plane);
 if(exit_rate<.028)return .0;
 vec3 direction=stretch*ray*(1./224.);
 float span=min(34.,depth/exit_rate);
 float gap=9.;
 float t=min(.38,span*.41);
 int steps=record_exchange?10:6;
 for(int j=0;j<steps;j++){
  float w=vug_clearance(uv+direction*t)-offset;
  float penumbra=.115+.116*px+t*radius/distance_m;
  gap=min(gap,(w+.075)/penumbra);
  if(gap<-1. || t>=span)break;
  t=min(span,t+max((span-t)/float(max(1,steps-j-1)),min(1.93,.32+.71*abs(w))));
 }
 return smoothstep(-.78,.59,gap);
}
// Diffuse aperture at a micro-cavity hit, in the actual 3D distance
// field. Integrate max(0,n dot omega) over the outward half-space.
// A reflected solid surface intercepts the remaining fraction. Keep
// the azimuth pattern fixed on the wall, with no per-frame hash.
vec3 aperture42(sampler3D field42, float unit42, vec3 hit, mat3 basis, vec3 axis, vec3 face,
                 float depth, float limit, float px, float voxel,
                 float mm, vec3 key95, vec3 fill95){
 vec3 tangent=cross(axis,vec3(.217,.964,.153));
 if(dot(tangent,tangent)<.006)tangent=cross(axis,vec3(1.,0.,0.));
 tangent=normalize(tangent);
 vec3 side=cross(axis,tangent);
 int samples42=record_exchange?18:8;
 int steps42=record_exchange?7:4;
 float permitted=.0, projected=.0;
 vec2 transfer95=vec2(0.);
 float traced95=.0;
 bool macro95=mm>5. && lamp_mode!=2;
 // Uniform hemispherical quadrature in antipodal pairs. Evaluate pairs
 // at the same height to avoid a false tilt under an overhang.
 vec2 pair42=vec2(1.,.0);
 for(int i42=0;i42<samples42;i42++){
  float mu=(float(2*(i42/2))+1.)/float(samples42);
  vec3 az=tangent*pair42.x+side*pair42.y;
  if(i42%2==1){
   az=-az;
   pair42=mat2(vec2(.36237489,.93203242),vec2(-.93203242,.36237489))*pair42;
  }
  vec3 omega=axis*mu+az*sqrt(max(.0,1.-mu*mu));
  float cosine=max(dot(omega,face),.0);
  projected+=cosine;
  if(cosine<.001)continue;
  float extent=min(42.*voxel,depth/mu);
  vec3 path=basis*omega;
  float open42=1.;
  float last95=0., cross95=0., gap95=0.;
  for(int j=1;j<=steps42;j++){
   float f=float(j)/float(steps42);
   float t=extent*f*(.42+.58*f);
   float a=textureLod(field42,hit+t*path,0.).r;
   float clearance=(a*255.-128.)*unit42-limit;
   float border=.106*voxel+.039*px;
   float next95=smoothstep(-border,.88*border,clearance+.103*voxel);
   // Keep the first bracket, in field voxels. A direction which
   // grazes but never enters a wall retains its aperture weight.
   if(macro95 && clearance<=0. && cross95==0.){
    cross95=mix(last95,t,clamp(gap95/max(1.e-6,gap95-clearance),0.,1.));
   }
   last95=t;
   gap95=clearance;
   open42=min(open42,next95);
   if(open42<.005)break;
  }
  permitted+=cosine*open42;
  if(cross95>.0){
   float captured95=cosine*(1.-open42)*smoothstep(.32,1.18,cross95);
   if(captured95>.0001){
    vec3 wall95=hit+cross95*path;
    vec3 step95=vec3(.56/224.,0.,0.);
    vec3 grad95=vec3(
     vug_clearance(wall95+step95.xyy)-vug_clearance(wall95-step95.xyy),
     vug_clearance(wall95+step95.yxy)-vug_clearance(wall95-step95.yxy),
     vug_clearance(wall95+step95.yyx)-vug_clearance(wall95-step95.yyx));
    vec3 inward95=transpose(basis)*grad95;
    inward95*=inversesqrt(max(dot(inward95,inward95),1.e-15));
    // An exit or a tangential contact cannot send light back
    // down this segment. Keep unresolved area in the diffuse bath.
    captured95*=smoothstep(.0,.25,-dot(inward95,omega));
    float left95=max(.0,depth-cross95*mu);
    vec3 delta95=(.001*mm*cross95)*omega;
    vec3 v95=key95-delta95;
    vec3 u95=fill95-delta95;
    float main95=dot(inward95,v95)/max(.001,length(v95));
    float side95=dot(inward95,u95)/max(.001,length(u95));
    // Ray segment visibility, finite pupil and world-space lamp
    // directions must be evaluated on the opposite side of the pore.
    if(main95>.001)transfer95.x+=captured95*main95*
     throat_light(wall95,basis*224.,v95,axis,left95,key_shadow_radius(.032),limit,px);
    if(side95>.001)transfer95.y+=captured95*side95*
     throat_light(wall95,basis*224.,u95,axis,left95,.034,limit,px);
    traced95+=captured95;
   }
  }
 }
 // Normalise by the analytic projected area of the open plane.
 float scale95=.5*(1.+dot(face,axis))/max(.001,projected);
 float sky95=clamp(scale95*permitted,.0,1.);
 float closed95=1.-sky95;
 vec2 incidence95=max(vec2(0.),vec2(dot(axis,key95)/max(.001,length(key95)),
                                     dot(axis,fill95)/max(.001,length(fill95))));
 // Resolve the measured solid angle only once. Approximate the
 // missing wall by the area-averaged irradiance of a spherical cap.
 // The first wall reflectance is already in local_color. Later
 // bounces use a neutral porous limestone with rho = 0.21.
 float seen95=min(closed95,scale95*traced95);
 vec2 mean95=sky95*incidence95;
 vec2 first95=scale95*transfer95+max(0.,closed95-seen95)*mean95;
 vec2 tail95=mean95*(.21*closed95*closed95/max(.79,1.-.21*closed95));
 return vec3(first95+tail95,sky95);
}
void microvug(vec3 position,vec3 axis,vec3 view,vec3 key,vec3 fill,
              float amount,float cutoff,float pixel,vec2 branch57,vec2 branch59,
              inout vec4 throat59,inout vec3 shading,
              inout vec3 colour,inout vec2 gate,inout vec3 exchange,inout vec3 shift){
 // V60. Evaluate the through-going bedding channel before the
 // fine porosity. A small pore, or even its raised rim, cannot leave
 // islands of intact stone suspended over an already open passage.
 // The fine population survives in the remaining carbonate.
 mat3 rot=mat3(vec3(.8,.0,.6),vec3(.36,.80,-.48),vec3(-.48,.60,.64));
 float mm57=5.85;
 vec3 p=(rot*position)/mm57+vec3(.073,.142,.188);
 vec3 wave=p.yzx*vec3(17.4,11.3,14.9);
 vec3 ratios=vec3(.747,1.193,.935);
 vec3 tc=ratios*(p+.018*sin(wave))*(1./.224);
 float level=-12.;
 if(branch59.x>.01)level=vug_clearance(tc)-branch59.y;
 // Both charts meet on the uncut parent surface. Fade the fine
 // relief out before the rolled edge of the large mouth takes over.
 // At the handoff both displacements and both relief weights are zero.
 float seat60=smoothstep(.01,.28,branch59.x)*smoothstep(-2.72,-.62,level);
 if(seat60>.5){
  cutoff=branch59.y;
  amount=branch59.x*smoothstep(.5,.94,seat60);
 }else{
  float intact60=1.-smoothstep(.02,.5,seat60);
  mm57=1.;
  rot=mat3(vec3(.36,.48,.8),vec3(-.8,.6,0.),vec3(-.48,-.64,.60));
  p=rot*position;
  wave=p.yzx*vec3(17.4,11.3,14.9);
  ratios=vec3(.926,1.164,1.037);
  tc=ratios*(p+.018*sin(wave))*(1./.224);
  level=vug_clearance(tc)-cutoff;
  if(level<-2.8){
   amount=branch57.x*smoothstep(2.8,4.1,-level);
   if(amount*intact60<=.01)return;
   mm57=1.76;
   rot=mat3(vec3(.8,-.60,0.),vec3(.36,.48,-.8),vec3(.48,.64,.60));
   p=(rot*position)/mm57+vec3(.079,.037,.114);
   wave=p.yzx*vec3(17.4,11.3,14.9);
   ratios=vec3(.877,1.107,1.163);
   tc=ratios*(p+.018*sin(wave))*(1./.224);
   cutoff=branch57.y;
   level=vug_clearance(tc)-cutoff;
  }
  amount*=intact60;
 }
 if(amount<=.01 || level<-2.8)return;
 // All distances in the SDF marcher are in chart units. Source angular
 // radii are unchanged. Convert back to metres only for physical paths.
 float px=clamp(1000.*pixel/mm57,.13,6.);
 float edge=clamp(.29*px,.15,1.35);
 // The opening has a small roll toward the cavity. Its colour is
 // that of the parent rock; the two lamps see separate cosines.
 float lip=smoothstep(-1.83-edge,-.32,level)*(1.-smoothstep(.0,edge,level));
 vec3 g=.018*vec3(17.4,11.3,14.9)*cos(wave);
 mat3 stretch=mat3(ratios*vec3(1.,0.,g.z),ratios*vec3(g.x,1.,0.),ratios*vec3(0.,g.y,1.))*rot;
 if(lip>.001){
  vec3 step41=vec3(.60/224.,0.,0.);
  vec3 dg41=vec3(vug_clearance(tc+step41.xyy)-vug_clearance(tc-step41.xyy),
                 vug_clearance(tc+step41.yxy)-vug_clearance(tc-step41.yxy),
                 vug_clearance(tc+step41.yyx)-vug_clearance(tc-step41.yyx));
  vec3 inward41=transpose(stretch)*dg41;
  inward41-=axis*dot(inward41,axis);
  float bevel41=.56*amount*lip/(1.+.31*px*px);
  shading=normalize(shading+bevel41*inward41);
 }
 if(level<=.0)return;
 vec3 dir=stretch*view*(1./224.);
 float t=0.,dt=.0,a=level,b=level;
 // Distances are conservative at a long axis. Search for the first
 // zero and refine its bracket. Never expose an unbounded open cell.
 // Fine substeps across thin septa in capture mode. Most rays
 // leave the loop within 13 steps. Live coverage has a separate cap.
 int limit=record_exchange?96:36;
 for(int j=0;j<limit;j++){
  dt=record_exchange?clamp(.03+.50*a,.05,1.10):clamp(.14+.683*a,.249,1.91);
  b=vug_clearance(tc-dir*(t+dt))-cutoff;
  if(b<=.0)break;
  t+=dt;a=b;
 }
 if(b<=.0)t+=dt*a/max(.00001,a-b);
 vec3 hit=tc-dir*t;
 vec3 h=vec3(.56/224.,0.,0.);
 vec3 gradient=vec3(vug_clearance(hit+h.xyy)-vug_clearance(hit-h.xyy),
                    vug_clearance(hit+h.yxy)-vug_clearance(hit-h.yxy),
                    vug_clearance(hit+h.yyx)-vug_clearance(hit-h.yyx));
 // The positive half-space is water. At the first exit of the
 // view march the SDF gradient points back toward the aperture.
 vec3 local=transpose(stretch)*gradient;
 local+=view*max(.0,.015-dot(local,view));
 local=normalize(local);
 vec3 delta=(.001*mm57*t)*view;
 float depth=t*max(.085,dot(axis,view));
 vec2 holes=vec2(0.);
 if(b<=.0){
  holes.x=throat_light(hit,stretch,key+delta,axis,depth,key_shadow_radius(.032),cutoff,px);
  holes.y=throat_light(hit,stretch,fill+delta,axis,depth,.032,cutoff,px);
 }
 float mass=amount*smoothstep(.0,edge,level);
 float deep=smoothstep(.21,6.7,depth*mm57);
 float patina=smoothstep(.46,3.87,depth*mm57);
 vec3 return95=vec3(0.,0.,.006);
 if(b<=0.)return95=aperture42(vugs,1./12.,hit,stretch*(1./224.),axis,local,depth,cutoff,px,1.,
                               mm57,key+delta,fill+delta);
 float sky=return95.z;
 // Partial coverage at the entrance; opaque walls behind a resolved hole.
 mass*=1.+.19*(1.-amount)*deep;
 vec3 dye=mix(vec3(.87,.74,.57),vec3(.28,.196,.108),patina);
 // The new transfer already accounts for the missing sky. The
 // entrances and compact mineral walls retain different reflectance.
 if(b>.0)dye*=mix(1.,.51+.49*sky,deep);
 // On a deep wall the exposed mineral is behind the outer glaze.
 // Carry the surveyed hit and its stain through the later surface
 // layers instead of overwriting it with the colour at the entry.
 // Split the existing attenuation exactly, so a transparent glaze
 // does not darken either population twice.
 float wall59=smoothstep(1.16,4.75,depth*mm57)*(1.-smoothstep(1.63,3.36,px));
 vec3 pigment59=mix(vec3(1.),dye,mass);
 throat59=vec4(mix(vec3(1.),pigment59,wall59),wall59*mass);
 colour*=pigment59/throat59.rgb;
 float k=mass*(1.-smoothstep(.0019,.005,pixel/mm57)*.48);
 shading=normalize(mix(shading,local,k));
 exchange.xy=mix(exchange.xy,return95.xy,mass);
 exchange.z*=mix(1.,sky,mass);
 gate*=mix(vec2(1.),holes,mass);
 shift+=mass*delta;
}

// Fossil casts and resistant laminae in one signed 3D height volume.
// The datum is the exposed surface, in metres along the local rock normal.
uniform sampler3D lamina:filter_linear,repeat_enable;
float shell_depth(vec3 p){
 return (textureLod(lamina,p,0.).a*255.-128.)*.0000625;
}
vec3 shell_slope(vec3 v){
 vec3 g=(v*255.-128.)/126.;
 return .52*g/max(vec3(.008),1.-abs(g));
}
float shell_gate(vec3 hit,mat3 frame,vec3 pole,vec3 ray,float h,float scale,float texel,float radius){
 float dist=max(.001,length(ray));
 vec3 l=ray/dist;
 float up=dot(pole,l);
 if(up<.018)return 0.;
 float span=min(.024,(h+.00391*scale)/up);
 if(span<.00015)return 1.;
 int taps=record_exchange?8:4;
 float margin=1.;
 vec3 line=frame*l;
 for(int k=0;k<taps;k++){
  float f=(float(k)+.62)/float(taps);
  float along=span*f*(.56+.44*f);
  float gap=along*up+shell_depth(hit+line*along)*scale-h;
  float pen=.000093+texel*.147+radius*along/dist;
  margin=min(margin,(gap+.000043)/pen);
  if(margin<-.94)break;
 }
 return smoothstep(-.96,.76,margin);
}
void shell_relief(vec3 start,vec3 pole,vec3 view,vec3 key,vec3 fill,float weight,
                  float bank,float iron,float pixel,inout vec3 shading,inout vec3 pigment,
                  inout vec2 transfer,inout vec3 room,out vec3 drift,out float glitter){
 // Orthonormal material frame, tipped bedding. Limit the slow drift to a
 // few per cent of the cell dimension so short streaks cross large folds.
 mat3 axes=mat3(vec3(.80,.18,-.57236352),vec3(.0,.9539392,.30),vec3(.60,-.24,.76315136));
 vec3 b=axes*start;
 vec3 phase=b.yzx*vec3(2.93,2.16,1.65)+vec3(2.11,1.48,.83);
 vec3 tc=(b+.042*sin(phase))*(1./.512);
 vec3 k=.042*vec3(2.93,2.16,1.65)*cos(phase);
 mat3 warp=mat3(vec3(1.,0.,k.z),vec3(k.x,1.,0.),vec3(0.,k.y,1.))*axes;
 mat3 frame=warp*(1./.512);
 float scale=mix(.87,1.58,bank);
 float v=max(.215,dot(pole,view));
 vec3 line=frame*view;
 // Search from the camera side, including protrusions. Track the
 // nearest change of sign, refine in its bracket and use the same point
 // for the relief normal, both aperture rays and the fine crystal layers.
 float a=-.0039*scale/v,bound=.0076*scale/v;
 float q=shell_depth(tc-line*a)*scale-a*v;
 float c=a,r=q;
 int steps=record_exchange?17:9;
 for(int i=0;i<steps;i++){
  float left=float(steps-i);
  float step_m=clamp(.66*q/(v+.18),.00043,.00252);
  c=min(bound,a+max(step_m,(bound-a)/left));
  r=shell_depth(tc-line*c)*scale-c*v;
  if(r<=0. || c>=bound)break;
  q=r;a=c;
 }
 for(int j=0;j<2;j++){
  float s=mix(a,c,clamp(q/max(.0000001,q-r),.06,.94));
  float t=shell_depth(tc-line*s)*scale-s*v;
  if(t>0.){a=s;q=t;}else{c=s;r=t;}
 }
 float d=mix(a,c,clamp(q/max(.0000001,q-r),0.,1.));
 vec3 offset=d*view;
 vec3 hit=tc-line*d;
 vec4 face=textureLod(lamina,hit,0.);
 float h=(face.a*255.-128.)*.0000625*scale;
 vec3 slope=scale*(transpose(warp)*shell_slope(face.rgb));
 vec3 facet=pole+slope;
 facet+=view*max(0.,.063-dot(facet,view));
 vec3 local=normalize(facet);
 float spec=smoothstep(.12,.68,length(slope));
 float level=h*1000.;
 float back=smoothstep(.26,3.40,level);
 float bleach=smoothstep(.22,1.76,-level);
 float scarp=smoothstep(.18,.70,length(slope))*(1.-smoothstep(.0006,.0019,abs(h)));
 float nonflat=clamp(.73*spec+bleach+back,.0,1.);
 // Selective retention in the troughs, clean freshly exposed facets.
 float wet=weight*nonflat;
 vec2 visibility=vec2(1.);
 if(lamp_mode!=2 && wet>.024){
  visibility.x=shell_gate(hit,frame,pole,key+offset,h,scale,pixel,key_shadow_radius(.0325));
  if(use_aperture)visibility.y=shell_gate(hit,frame,pole,fill+offset,h,scale,pixel,.034);
 }
 vec3 film=exp(-vec3(.92,1.16,1.44)*back*(.87+.42*iron));
 vec3 clean=exp(vec3(.475,.486,.497)*bleach+.308*scarp);
 pigment*=mix(vec3(1.),film*clean,weight);
 transfer*=mix(vec2(1.),visibility,wet);
 room.xy+=wet*(vec2(1.)-visibility)*(.136-.071*back);
 room.z*=1.-.41*weight*back;
 vec3 slotted=normalize(local+.75*(shading-pole));
 shading=normalize(mix(shading,slotted,weight*(.176+.824*nonflat)));
 drift=offset*weight;
 glitter=weight*clamp(.63*bleach+.73*scarp,0.,1.);
}

float directional_pitch(vec3 gradient,vec3 face,vec3 x,vec3 y,float base){
 // For a grating, the projected wavelength is set by the two projections
 // of its scalar-field gradient. Do not blur both axes by the longest.
 vec3 t=gradient-face*dot(face,gradient);
 float mag=length(t);
 vec3 a=t/max(.00001,mag);
 float pitch=length(vec2(dot(x,a),dot(y,a)));
 return mix(base,clamp(pitch,.47*base,1.32*base),.89*smoothstep(.008,.075,mag));
}
// Negative volume through exposed bedding. Positive distances lie in
// water. March *inside* the pore, then test both emitters up to the lip.
uniform sampler3D growth : filter_linear,repeat_enable;
uniform sampler3D cups : filter_linear,repeat_enable;
float cup_sdf(vec3 uv){
 return (textureLod(cups,uv,0.).r*255.-128.)*(1./7.);
}
float cup_gate(vec3 hit,vec3 ray,mat3 grid,vec3 axis,float h,float limit,float px,float radius){
 float d=max(.08,length(ray));
 vec3 along=ray/d;
 float tilt=dot(along,axis);
 if(tilt<.017)return 0.;
 float span=min(68.,h/tilt);
 vec3 u=grid*along;
 int nsteps=record_exchange?15:8;
 float t=min(.59,.36*span),nearest=1.;
 for(int k=0;k<nsteps;k++){
  float med=cup_sdf(hit+u*t)-limit;
  // Near the receiver the ray cone has not yet grown to the
  // projected footprint of the aperture. Keep self-contact off the lip.
  float spread46=min(1.,t/max(.45,span));
  float penumbra=.076+.137*px*spread46+radius*t/d;
  nearest=min(nearest,(med+.153)/penumbra);
  if(nearest<-.88 || t>=span)break;
  t=min(span,t+max((span-t)/float(max(1,nsteps-k-1)),clamp(.52*abs(med),.416,3.34)));
 }
 return smoothstep(-.78,.75,nearest);
}
// Integrate the illumination intercepted inside a connected mould.
// In this chart distances are mm and grid maps a world mm to volume UVW.
// Each world direction is paired with its opposite. The single front
// side of the pair receives the cosine weight; no varying frame seed.
vec3 mould46(vec3 start,mat3 grid,vec3 axis,vec3 face,float h,float threshold,
             float footprint,vec3 key,vec3 fill){
 int pairs=record_exchange?22:9;
 int steps=record_exchange?15:9;
 vec2 transfer=vec2(0.);
 float escaped=0.;
 float total=0.;
 vec2 radial=vec2(.686,.727589);
 float border=clamp(.14+.094*footprint,.17,.59);
 for(int i=0;i<pairs;i++){
  float y=(float(i)+.5)/float(pairs);
  vec3 toward=vec3(radial.x*sqrt(1.-y*y),y,radial.y*sqrt(1.-y*y));
  radial=mat2(vec2(-.73736888,.67549029),vec2(-.67549029,-.73736888))*radial;
  float w=dot(toward,face);
  if(w<0.){toward=-toward;w=-w;}
  total+=w;
  if(w<.018)continue;
  float up=dot(axis,toward);
  float plane=h/max(.0001,up);
  float extent=min(67.,plane);
  vec3 dv=grid*toward;
  float t0=0.,b0=.0;
  float pass46=1.;
  for(int j=0;j<steps;j++){
   // Always sample the first 0.55 mm. A long first advance can
   // cross the facing wall and incorrectly return a zero-length path.
   float ds=max((extent-t0)*min(1.,(.22+.91*float(j)/float(steps))/float(steps-j)),clamp(.59*b0,.451,3.12));
   if(j==0)ds=.55;
   if(j==steps-1)ds=extent-t0;
   float t1=min(extent,t0+ds);
   vec3 x=start+t1*dv;
   float b1=cup_sdf(x)-threshold;
   float can=smoothstep(-border,.83*border,b1+.126);
   pass46=min(pass46,can);
   if(b1<.0){
    float t=mix(t0,t1,clamp(b0/max(.00001,b0-b1),0.,1.));
    float weight=w*smoothstep(.29,1.64,t);
    if(weight>.002){
     vec3 at=start+t*dv;
     vec3 step46=vec3(.61/256.,0.,0.);
     vec3 grad=vec3(cup_sdf(at+step46.xyy)-cup_sdf(at-step46.xyy),
                    cup_sdf(at+step46.yxy)-cup_sdf(at-step46.yxy),
                    cup_sdf(at+step46.yyx)-cup_sdf(at-step46.yyx));
     vec3 wall=transpose(grid)*grad;
     wall*=inversesqrt(max(.000000000001,dot(wall,wall)));
     float run=max(.0,h-up*t);
     vec3 k=key-.001*t*toward;
     vec3 f=fill-.001*t*toward;
     // This path has one additional wall intersection. Test the
     // secondary light paths against the *same* thresholded field.
     float c0=dot(wall,normalize(k));
     float c1=dot(wall,normalize(f));
     if(c0>.001)transfer.x+=weight*c0*cup_gate(at,k,grid,axis,run,threshold,footprint,key_shadow_radius(.0325));
     if(c1>.001)transfer.y+=weight*c1*cup_gate(at,f,grid,axis,run,threshold,footprint,.034);
    }
    pass46=.0;
    break;
   }
   if(t1>=extent)break;
   t0=t1;b0=b1;
  }
  escaped+=w*pass46*smoothstep(.0,.048,up)*(1.-smoothstep(58.,67.,plane));
 }
 return vec3(transfer,escaped)/max(.001,total);
}

float cup_exchange(vec3 where,vec3 axis,vec3 v,vec3 key,vec3 fill,
                   float footprint,float threshold,float exposure,inout vec3 dye,
                   inout vec3 shading,inout vec3 shift,inout vec2 gate,inout vec3 scatter,vec3 base48,inout float deposit48,inout vec3 splitN48,inout vec2 glint48){
 mat3 tilt=mat3(vec3(.8,-.36,.48),vec3(0.,.80,.60),vec3(-.6,-.48,.64));
 vec3 r=tilt*where;
 vec3 w=r.zxy*vec3(4.6,4.1,6.4);
 vec3 uv=(r+.023*sin(w))*(1./.608);
 float gap=cup_sdf(uv)-threshold;
 if(gap< -4.9)return 0.;
 float px=clamp(1000.*footprint,.14,7.8);
 float aa=clamp(.23*px,.16,1.49);
 // The outer lip is a bevel, resolved before marching the interior.
 // A discontinuous scuff crosses it; there is no radial light source.
 float far_band=smoothstep(-4.83,-2.62,gap)*(1.-smoothstep(-2.62,-1.35,gap));
 float lip=smoothstep(-2.73-aa,-.98,gap)*(1.-smoothstep(-.46,.63+aa,gap));

 vec3 k=vec3(4.6,4.1,6.4)*.023*cos(w);
 mat3 grid=mat3(vec3(1.,k.y,0.),vec3(0.,1.,k.z),vec3(k.x,0.,1.))*tilt*(1./608.);
 float scuff41=0.;
 if(lip>.001 || far_band>.001){
  vec3 e41=vec3(.55/256.,0.,0.);
  vec3 grad41=vec3(cup_sdf(uv+e41.xyy)-cup_sdf(uv-e41.xyy),
                   cup_sdf(uv+e41.yxy)-cup_sdf(uv-e41.yxy),
                   cup_sdf(uv+e41.yyx)-cup_sdf(uv-e41.yyx));
  vec3 towards41=transpose(grid)*grad41*(608./2.6125);
  towards41-=axis*dot(axis,towards41);
  float wear41=textureLod(inclusions_field,r.zxy*vec3(3.5,1.7,2.93),0.).g;
  float face41=.64*lip*exposure/(1.+.089*px*px);
  shading=normalize(shading+towards41*face41);
  scuff41=smoothstep(.44,.77,wear41+.20*towards41.y);
  dye*=exp(exposure*(vec3(.045,.068,.079)*scuff41*lip-
                     vec3(.049,.123,.19)*(1.-scuff41)*far_band));
 }
 if(gap<=0.)return scuff41*lip*exposure;
 vec3 march=grid*v;
 float t=.0,inside=gap,outside=gap,delta=.0;
 int count=record_exchange?82:38;
 for(int i=0;i<count;i++){
  delta=record_exchange?clamp(.50*inside,.121,1.85):clamp(.72*inside,.25,2.83);
  outside=cup_sdf(uv-march*(t+delta))-threshold;
  if(outside<=.0)break;
  t+=delta;inside=outside;
 }
 if(outside<=.0){
  if(record_exchange){
   float m=.5*delta;
   float middle=cup_sdf(uv-march*(t+m))-threshold;
   if(middle>0.){inside=middle;t+=m;}else{outside=middle;}
   delta=m;
  }
  t+=delta*inside/max(.00001,inside-outside);
 }
 vec3 hit=uv-march*t;
 vec3 s=vec3(.68/256.,0.,0.);
 vec3 g=vec3(cup_sdf(hit+s.xyy)-cup_sdf(hit-s.xyy),
             cup_sdf(hit+s.yxy)-cup_sdf(hit-s.yxy),
             cup_sdf(hit+s.yyx)-cup_sdf(hit-s.yyx));
 vec3 inward=transpose(grid)*g*608.;
 inward+=v*max(.0,.075-dot(inward,v));
 vec3 offset=.001*v*t;
 float h=t*max(.083,dot(axis,v));
 vec3 exchange46=vec3(.0);
 if(outside<=0.){
  exchange46=mould46(hit,grid,axis,normalize(inward),h,threshold,px,key+offset,fill+offset);
 }
 float available=clamp(exchange46.z,.002,1.);
 float depth=smoothstep(.53,9.1,h);
 float mass=exposure*smoothstep(.0,aa,gap);
 mass*=1.+.62*(1.-exposure)*depth;
 vec2 visible=vec2(0.);
 if(outside<=0.){
  visible.x=cup_gate(hit,key+offset,grid,axis,h,threshold,px,key_shadow_radius(.0325));
  if(use_aperture)visible.y=cup_gate(hit,fill+offset,grid,axis,h,threshold,px,.034);
 }
 // A thin calcite contact overlies an oxide-bearing recess. Interpolate
 // absorption in optical density; do not darken the lip a second time.
 float recess46=smoothstep(1.68,14.,h);
 float shelter46=recess46*(.47+.53*(1.-available));
 vec3 cast=exp(-vec3(1.76,2.02,2.32)*shelter46);
 vec3 wall46=mix(dye,vec3(.191,.166,.126),.58*shelter46);
 vec3 inner47=wall46*cast;
 vec3 meter47=vec3(.2126,.7152,.0722);
 float outerFlux47=(1.-mass)*max(0.,dot(dye,meter47));
 float innerFlux47=mass*max(0.,dot(inner47,meter47));
 float sum47=innerFlux47+outerFlux47;
 float share47=sum47>1.e-7?innerFlux47/sum47:mass;
 vec3 face=normalize(inward);
 vec3 outerN47=shading;
 // Within-footprint covariance of the two illuminated normals.
 // The directional derivative of the mean alone misses this term.
 splitN48=(outerN47-face)*sqrt(max(.0,share47*(1.-share47)));
 vec3 meanN47=mix(outerN47,face,share47);
 shading=dot(meanN47,meanN47)>1.e-8?normalize(meanN47):outerN47;
 dye=mix(dye,inner47,mass);
 // Separate lamp directions and the two projected areas. Keep the
 // correction bounded at silhouettes and below the mixed terminator.
 vec3 k47=normalize(key+mass*offset);
 vec3 f47=normalize(fill+mass*offset);
 vec2 co47=max(vec2(0.),vec2(dot(outerN47,k47),dot(outerN47,f47)));
 vec2 ci47=max(vec2(0.),vec2(dot(face,k47),dot(face,f47)));
 vec2 cm47=max(vec2(0.),vec2(dot(shading,k47),dot(shading,f47)));
 vec2 projected47=mix(gate*co47,visible*ci47,share47);
 // Diffuse flux favours the brighter side of a pore. Uncoloured
 // highlights cannot cover more than the visible projected area.
 vec2 specArea48=mix(gate*co47,visible*ci47,mass);
 glint48=mix(vec2(1.),clamp(specArea48/max(projected47,vec2(.015)),vec2(0.),vec2(1.)),
             smoothstep(vec2(.015),vec2(.10),projected47));
 vec2 window47=clamp(projected47/max(cm47,vec2(.015)),vec2(0.),vec2(1.));
 gate=mix(mix(gate,visible,share47),window47,smoothstep(vec2(.015),vec2(.10),cm47));
 vec2 indirect46=exchange46.xy/max(.78,1.-.21*(1.-available));
 scatter.xy=mix(scatter.xy,indirect46,share47);
 // Resolve absorption on each side of the aperture before the
 // nonlinear coverage test. Keep the geometric depth for parallax,
 // scattering and the pale mineral which replaces the substrate.
 deposit48=mix(deposit48,smoothstep(.001,.009,dot(shift+offset,base48)),share47);
 scatter.z=mix(scatter.z,available,mass);
 shift+=mass*offset;
 return scuff41*lip*exposure*(1.-mass);
}
// Three-dimensional, periodically continued mineral structure. Each mip
// is the average of all four mineral channels, including recessed depth.
uniform sampler3D nuclei49:filter_linear_mipmap,repeat_enable;
uniform sampler3D front45:filter_linear_mipmap,repeat_enable;
uniform sampler3D parting44:filter_linear_mipmap,repeat_enable;
float flake_depth44(vec3 p,float m){
 return textureLod(parting44,p,m).r;
}
// March from the unbroken surface towards the viewer's first contact.
// x is depth below that plane, in units of maximum local relief.
float flake_contact44(vec3 q,vec3 side,float m,bool film){
 int steps=film?9:5;
 float prev=.0;
 float left=flake_depth44(q,m);
 for(int i=1;i<=steps;i++){
  float x=float(i)/float(steps);
  float right=flake_depth44(q-side*x,m)-x;
  if(right<=.0){
   float h=prev+(x-prev)*left/max(.000001,left-right);
   if(!film)return h;
   float f=flake_depth44(q-side*h,m)-h;
   if(f>.0)return h+(x-h)*f/max(.000001,f-right);
   return prev+(h-prev)*left/max(.000001,left-f);
  }
  prev=x;left=right;
 }
 return 1.;
}
// Compare the highest slope to the emitter over a finite contact path.
// A growing footprint under a finite light avoids a zero-width terminator.
float flake_gate44(vec3 hit,mat3 basis,vec3 axis,vec3 lamp,float rad,float depth,
                   float m,float mm,bool film){
 float r=length(lamp);
 vec3 l=lamp/max(.0001,r);
 float up=dot(l,axis);
 float height=depth*mm;
 if(up>.86||height<.15)return 1.;
 vec3 du=basis*(l-axis*up)*(1./268.8);
 float tmax=clamp(height/max(.01,up),1.35,8.6);
 float worst=-2.;
 int steps=film?6:3;
 for(int k=0;k<steps;k++){
  float u=(float(k)+.59)/float(steps);
  float s=tmax*u*(.53+.47*u);
  float drop=height-mm*flake_depth44(hit+du*s,m);
  worst=max(worst,(drop-.053)/max(s,.15));
 }
 float blur=.033+rad/max(.1,r);
 return smoothstep(worst-blur,worst+blur,up);
}
void carbonate44(vec3 pos,vec3 axis,vec3 eye44,mat3 rock_axes,vec3 lamp,vec3 side,
 float strength,float hardness,float mm,float pixel,float view_factor,bool film,
 out vec4 ore,out vec3 slope,out vec2 light){
 light=vec2(1.);slope=vec3(0.);
 ore=vec4(.473,.232,.181,.095);
 if(strength<.004)return;
 // A low-frequency warp preserves parallel beds, with the same local
 // Jacobian for the viewing ray, surface normal and both light vectors.
 vec3 loc=rock_axes*pos;
 vec3 freq=vec3(6.7,8.1,4.2);
 vec3 phase=loc.yzx*freq+vec3(.17,1.72,.86);
 vec3 strain=vec3(.964,1.17,.932);
 vec3 q=(loc+.038*sin(phase))*strain/.2688;
 vec3 w=.038*freq*cos(phase);
 mat3 basis=mat3(strain*vec3(1.,0.,w.z),strain*vec3(w.x,1.,0.),strain*vec3(0.,w.y,1.))*rock_axes;
 float m=clamp(log2(max(.12,pixel)*(.77+.17*hardness)),.0,7.);
 float facing44=dot(eye44,axis);
 vec3 tangent44=(eye44-axis*facing44)/max(.30,facing44);
 float resolve44=view_factor*(1.-smoothstep(1.,2.36,m));
 vec3 drift=basis*tangent44*(mm/268.8)*resolve44;
 float h=.0;
 if(dot(drift,drift)>.000000025)h=flake_contact44(q,drift,m,film);
 vec3 hit=q-drift*h;
 ore=textureLod(parting44,hit,m);
 if(resolve44<.002)return;
 float dx=.68*exp2(m);
 vec3 t=vec3(dx/192.,0.,0.);
 vec3 gradient=vec3(flake_depth44(hit+t.xyy,m)-flake_depth44(hit-t.xyy,m),
                    flake_depth44(hit+t.yxy,m)-flake_depth44(hit-t.yxy,m),
                    flake_depth44(hit+t.yyx,m)-flake_depth44(hit-t.yyx,m));
 vec3 g=transpose(basis)*gradient*(mm/(2.8*dx));
 g-=axis*dot(g,axis);
 slope=resolve44*g*inversesqrt(1.+1.67*dot(g,g));
 vec3 delta=.001*mm*ore.r*(axis+resolve44*tangent44);
 if(use_aperture && lamp_mode!=2){
  light.x=flake_gate44(hit,basis,axis,lamp+delta,key_shadow_radius(.0325),ore.r,m,mm,film);
  light.y=flake_gate44(hit,basis,axis,side+delta,.034,ore.r,m,mm,film);
  light=mix(vec2(1.),light,resolve44);
 }
}
uniform bool has_water55=false;
uniform vec4 slab55[256];

// The saturated weathering zone belongs to the rock around a free
// surface. Use a coarse radial envelope for this broad deposit only.
// The actual millimetre contact is still resolved with the signed atlas.
// Reach is under one metre beyond a cap, so adjacent slabs suffice.
// A repeated entry across two slabs must not increase the wet fraction.
float washZone71(vec3 p,out float depth72,out float contact73){
 contact73=0.;
 depth72=1.;
 if(!has_water55 || p.z<.0 || p.z>=256.)return 0.;
 float best71=1.;
 for(int k=-1;k<=1;k++){
  uvec4 ids71=uvec4(slab55[clamp(int(p.z)+k,0,255)]);
  for(int j=0;j<12;j++){
   int id=int((ids71[j/3]>>uint((j%3)*8))&255u)-1;
   if(id<0)break;
   vec4 cap71=cut55[id];
   vec3 q71=p-cap71.xyz;
   if(abs(q71.y)>.31)continue;
   float fringe71=max(0.,length(q71.xz)-.38*cap71.w);
   float cost72=fringe71*fringe71+3.24*q71.y*q71.y; if(cost72<best71){best71=cost72;depth72=-q71.y;}
  }
 }
 contact73=reach73(best71);
 return 1.-smoothstep(.061,.292,sqrt(best71));
}
// Look up the nearest actual air-rock seam, including the outside of
// the water polygon. The lookup and the material are view independent.
vec4 bedding55(vec3 p){
 if(!has_water55 || p.z<.0 || p.z>=256.)return vec4(0.,0.,.3,-1.);
 uvec4 list=uvec4(slab55[int(p.z)]);
 float best=.045*.045;
 vec4 rim=vec4(0.,0.,.3,-1.);
 for(int j=0;j<12;j++){
  int id=int((list[j/3]>>uint((j%3)*8))&255u)-1;
  if(id<0)break;
  vec4 plane=cut55[id];
  vec3 d=p-plane.xyz;
  if(abs(d.y)>.045 || max(abs(d.x),abs(d.z))>.5*plane.w+.045)continue;
  float s=gap55(p.xz,id,plane);
  float q=s*s+d.y*d.y;
  if(q<best){best=q;rim=vec4(s,d.y,sqrt(q),float(id));}
 }
 return rim;
}
// Test a ray from wet stone to the lamp against the curved edge of the
// water. h(x)=.98/286 exp(-286x). Its maximum clearance along the path
// is either at the first admissible point or where h' equals ray slope.
// Only a short ray grazing this concavity can be totally reflected.
// The lamp disk and rock pixel give a finite penumbra even at a tangent.
float wet_shadow55(vec4 lip,vec2 inward,vec3 to_light,float footprint,float pupil,float shift99){
 float L=max(.02,length(to_light));
 vec3 w=to_light/L;
 float e=dot(w.xz,inward);
 if(e<.025 || w.y>=-.001 || lip.y<-.002)return 1.;
 float s=lip.x-shift99;
 float floor_x=max(.0,s);
 float tangent=log(max(.001,.98*e/(-w.y)))/286.;
 float x=max(floor_x,tangent);
 float t=(x-s)/e;
 float slope=.98*exp(-286.*x);
 float clearance=lip.y+w.y*t-slope/286.;
 float sigma=.00018+.36*footprint+pupil*t/L;
 float cosine=clamp((-w.y-slope*e)*inversesqrt(1.+slope*slope),.0,1.);
 float tir=1.-smoothstep(.621,.692,cosine);
 float submerged=1.-smoothstep(.0,.0035,lip.y-.98*exp(-286.*floor_x)/286.);
 float cover=smoothstep(-sigma,sigma,clearance)*submerged*(1.-smoothstep(.016,.033,t));
 return 1.-cover*tir;
}
void fragment(){
 vec3 n=normalize(wn);
 vec3 nr=vec3(.916*n.x+.401*n.z,n.y,.916*n.z-.401*n.x);
 // The vertex attributes are filtered log scores in this same frame.
 // Interpolate them before normalizing to avoid rapid per-face switches.
 vec3 planar=rock_space(wp);
 vec3 facets=normalize(cross(dFdx(planar),dFdy(planar)));
 vec3 area=facets*facets;
 vec3 surface=normalize(vec3(nr.x-.040602*n.y,.999857*nr.y,nr.z+.216436*n.y));
 vec3 visible_area=surface*surface;
 vec3 local_weight=visible_area*visible_area;
 vec3 baked=exp2((fabric.xyz-vec3(.5))*40.);
 vec3 weights=mix(baked/dot(baked,vec3(1.)),local_weight/dot(local_weight,vec3(1.)),.10);
 weights*=mix(vec3(.65),vec3(1.),smoothstep(vec3(.001),vec3(.18),area));
 weights+=.002*area*area;
 weights/=max(.0001,dot(weights,vec3(1.)));
 weights=max(weights-.027,vec3(0.));
 weights/=max(.0001,dot(weights,vec3(1.)));
 vec3 q=rock_space(wp);
 vec4 broad=texture(lithology,vec3(.079,.133,.067)*q);
 vec4 cluster=texture(lithology,vec3(.34,.58,.31)*q+broad.rgb*.064);
 vec4 tint=texture(lithology,q*1.14+broad.rgb*.032);
 float d=length(CAMERA_POSITION_WORLD-wp);
 float resolved=1.-smoothstep(2.8,6.65,d);
 float bulk=mineral_data.a;
 // Keep displacement phase and scale on the four bedrock scans. Near a
 // return the logarithmic vertex scores can still favour a grazing chart.
 // Use projected triangle area for the lower cutoff, interpolated normal
 // for most of the transition, and a small area^2 floor on the best chart.
 // Leave loose chips and the upward faces collecting sediment untouched.
 float wall=bulk*(1.-smoothstep(.32,.72,n.y));
 vec3 chart=.80*baked/dot(baked,vec3(1.))+.20*local_weight/dot(local_weight,vec3(1.));
 chart*=smoothstep(vec3(.060),vec3(.180),area);
 chart*=.10+.90*smoothstep(vec3(.086),vec3(.390),visible_area);
 chart+=.017*area*area;
 chart=max(chart/dot(chart,vec3(1.))-.026,vec3(.0));
 weights=mix(weights,chart/dot(chart,vec3(1.)),wall);
 vec3 a=q/vec3(4.32,3.17,4.32);
 vec3 b=(q+.21)/1.32;
 // Rock 3 supplies the colour, normal and occlusion of each pinhole.
 // Warp centimetres over metres, without using the normal as a UV offset.
 vec3 e=q/vec3(2.48,2.17,2.48)+vec3(.224,.093,.351)+.011*broad.gbr;
 vec3 seam=tri(b_diff,a,weights);
 vec2 grain=measure(b_arm,a,weights).rg;
 float ah=measure(b_disp,a,weights).r;
 vec3 layers=q/1.50+vec3(.177,.393,.513);
 vec3 grain_color=tri(t_diff,layers,weights);
 vec2 pore_scan=measure(t_arm,layers,weights).rg;
 float scan_height=measure(t_disp,layers,weights).r;
 vec3 sharp=tri(s_Color,b,weights);
 float wash=measure(s_AmbientOcclusion,b,weights).r;
 float bh=measure(s_Displacement,b,weights).r;
 vec3 coral=tri(p_diff,e,weights);
 vec2 worn=measure(p_arm,e,weights).rg;
 float eh=measure(p_disp,e,weights).r;
 // Bedrock shows large regions of consistent colouring. Preserve the
 // contrast within one scan instead of superimposing unrelated dark spots.
 float exposed=smoothstep(.29,.74,.42*cluster.r+.38*broad.b+.23*tint.g+.12*(fabric.a-.5));
 float joint=smoothstep(.45,.83,.58*mineral_data.g+.32*broad.r+.21*cluster.b+.14*(.52-ah));
 float cleft=1.-smoothstep(.077,.41,grain.r*.65+.35*seam.r);
 float fracture=joint*(.14+.82*cleft);
 float broken=smoothstep(.31,.77,.76*exposed+.19*wash+.12*bh);
 float mortar=1.-smoothstep(.075,.17,coral.r+.13*(worn.r-.60));
 float mineral=smoothstep(.31,.83,.49*broad.g+.41*cluster.b+.16*tint.g-.073*n.y);
 // The warm residue has a lower blue reflectance. Bright grains retain
 // their own colour, and eroded ridges reveal the paler material underneath.
 vec3 pale=sharp*vec3(.99,1.04,1.115);
 vec3 amber=coral*vec3(1.62,1.64,1.46);
 vec3 stone=mix(amber,pale,.19+.48*broken);
 float bare=1.-smoothstep(.20,.67,mortar);
 float rind=clamp(mineral*.78+.14*(1.-fabric.a),0.,1.);
 vec3 substrate=mix(vec3(.317,.274,.197),vec3(.312,.210,.093),rind);
 stone=mix(stone,substrate,.37*bare+.117);
 stone*=mix(vec3(1.05,1.078,1.13),vec3(1.08,.94,.76),mineral);
 stone=mix(stone,seam*vec3(.94,1.005,1.08),fracture);
 stone*=mix(.79,1.065,smoothstep(.29,.92,wash));
 stone*=mix(.91,1.085,fabric.a);
 // A small fraction of the surface is deeply undermined. Use the actual
 // pore scan for the rim shape, and a volume for overprinting pockets.
 float cavity=1.-smoothstep(.036,.091,coral.r+.126*(worn.r-.55));
 float seep=smoothstep(.34,.72,.62*broad.g+.43*cluster.b-.12*n.y+.19*tint.r-.098);
 float stain=clamp(cavity*(.88+.12*mineral)+.14*mortar,0.,1.)*(.067+.835*seep);
 // Sheltered low rock is covered in pale deposits. On exposed banks an
 // orange-brown iron film is stripped back to clean mineral at the lips.
 float scoured=smoothstep(.34,.67,.54*cluster.r+.44*broad.b+.28*tint.b-.105*bulk);
 vec3 veneer=mix(vec3(.255,.155,.055),vec3(.325,.292,.204),smoothstep(.238,.706,scoured+.18*wash));
 float retention=smoothstep(.08,.84,wash)*(.71-.51*seep);
 stone=mix(stone,veneer*(.57+.45*bh+.19*grain.r),retention);
 stone*=mix(vec3(1.055,.919,.523),vec3(1.025,1.024,.974),scoured);
 stone=mix(stone,vec3(.013,.013,.009)+coral*.105,stain*.955);
 stone*=mix(1.,.77,cleft*joint);
 vec3 local=wp*vec3(.708,.899,.692)+.0215+.016*(cluster.rgb-.5);
 vec3 cell=wp*vec3(2.31,2.86,2.12)+.039*cluster.gra;
 // Trace into the stone where dissolution has opened a recess. The
 // coordinates are in a stationary 3D field. Never shift a flat face.
 vec3 eye=normalize(CAMERA_POSITION_WORLD-wp);
 float facing=clamp(dot(n,eye),.0,1.);
 vec4 erosion=texture(micro_relief,local);
 // Keep the mineral frontier at the pre-parallax height. The view ray
 // can enter a recess but must never move its deposit across the lip.
 float intact_height=erosion.a;
 float visible=resolved*bulk*smoothstep(.065,.45,facing);
 vec3 step_ray=(eye-n*facing)*vec3(.708,.899,.692)*(.044*visible/max(.34,facing));
 if(visible>.04 && erosion.a<.985){
  float upper=0.;
  float lower=1.;
  float prev=erosion.a-1.;
  for(int i=1;i<=8;i++){
   float t=float(i)*.125;
   float delta=texture(micro_relief,local-t*step_ray).a+t-1.;
   if(delta>=0.){
    lower=t;
    upper=t-.125;
    lower=mix(upper,lower,clamp(-prev/max(.00001,delta-prev),0.,1.));
    break;
   }
   prev=delta;
  }
  local-=step_ray*lower;
  erosion=texture(micro_relief,local);
 }
 vec4 pore=texture(micro_relief,cell);
 vec3 li=normalize(emitter-wp);
 // Smooth, uninterrupted faces alternate with pitted banks. Only deep
 // cavities go black. The narrower shoulders catch raking illumination.
 float colony=smoothstep(.4,.755,.55*broad.g+.41*cluster.r+.21*tint.b-.087*n.y);
 float flutes=(.034+.448*colony)*(.33+.67*bulk);
 float pits=(.067+.457*mineral)*(.18+.82*resolved);
 float recess=1.-smoothstep(.16,.53,erosion.a);
 float aperture=1.-smoothstep(.11,.42,pore.a);
 vec2 lip_vis=vec2(1.);
 float shadow=.0;
 float resolve_lip=(1.-smoothstep(3.,7.,d))*(1.-.89*bulk*smoothstep(.50,.94,mineral_data.b)*smoothstep(.49,.96,n.y));
 if(resolve_lip>.02 && lamp_mode!=2){
  shadow=karst_shadow(local,erosion.a,cell,pore.a,emitter-wp,n,key_shadow_radius(.0325),flutes,pits)*resolve_lip;
  if(use_aperture){
   vec3 fill_ray=CAMERA_POSITION_WORLD+mat3(INV_VIEW_MATRIX)*vec3(-.37,.13,-.13)-wp;
   float fill_shadow=karst_shadow(local,erosion.a,cell,pore.a,fill_ray,n,.034,flutes,pits)*resolve_lip;
   lip_vis=1.-.87*vec2(shadow,fill_shadow);
   shadow=0.;
  }
 }
 float blackout=max(flutes*recess,pits*aperture);
 float opening=smoothstep(.04,.24,erosion.a)*(1.-smoothstep(.35,.76,erosion.a));
 stone*=1.+opening*.20*colony*max(0.,dot(li,n));
 float pocket=clamp(.73*blackout+.70*shadow,0.,1.);
 stone=mix(stone,vec3(.009,.009,.008)+.06*stone,pocket);
 stone*=1.-.185*flutes*(1.-erosion.a);
 stone*=1.-.084*pits*(1.-pore.a);
 // A fractured ledge catches the lamp on its cut face. Oxides remain
 // on the recessed lip while the exposed shell loses its soft coating.
 float lap=clamp(mix(fabric.a,horizon.a,.68*bulk),.03,.97);
 float washout=smoothstep(.46,.91,lap);
 float recess_film=1.-smoothstep(.08,.50,lap);
 float precipitate=smoothstep(.35,.72,.64*broad.r+.3*cluster.r+.19*tint.g-.12*n.y);
 float cover=clamp(.12+.92*precipitate+.31*recess_film-.42*washout,0.,1.);
 float lamina_y=wp.y+.117*wp.z+.245*wp.x+.063*cluster.r+.017*tint.g;
 float bedmark=texture(lithology,vec3(.051*wp.x,lamina_y*.395,.069*wp.z)).r;
 float oxide=smoothstep(.35,.66,.26*bedmark+.59*cluster.b+.35*broad.g-.08);
 vec3 earth=mix(vec3(1.,.91,.82),vec3(1.135,.906,.54),oxide);
 vec3 uncoated=vec3(.36,.318,.222)*(.52+.56*grain.r+.16*bh);
 vec3 split=mix(stone,uncoated,clamp(.08+.39*washout-.13*stain,0.,.85));
 split*=mix(vec3(.985,1.,1.),earth,cover);
 split*=1.+.082*washout-.276*recess_film;
 split*=mix(.89,1.08,smoothstep(.22,.78,bedmark));
 stone=mix(stone,split,bulk);
 // Bare rubble has a distinct colour signature. Silt settles on its top.
 float albedo=smoothstep(.08,.87,mineral_data.g);
 vec3 rock_dye=mix(vec3(.39,.375,.36),vec3(1.09,.928,.77),albedo);
 stone*=mix(rock_dye,vec3(1.),bulk);
 float footing=smoothstep(.29,.87,n.y+cluster.b*.21-.06*pore.a);
 float powder=smoothstep(.23,.84,mineral_data.b+.25*cluster.b+.17*tint.r-.32*coral.r);
 float loess=smoothstep(.22,.68,horizon.b);
 // Map a continuous shallow coating into pools of settled fines.
 // Support considers both the rim at 10 cm and the water column beyond it.
 // On scree CUSTOM3 contains bed distance, confidence and floor slope,
 // not the down-slope probes of the adjacent solid bank.
 float drop=bulk*smoothstep(.038,.368,.40*settling.r+.60*settling.g);
 float well=bulk*smoothstep(.17,.69,settling.b);
 float channel=bulk*smoothstep(.22,.78,settling.a);
 float base_load=smoothstep(.061,.535,mineral_data.b);
 float supply=mix(.07+.55*base_load,.60+.43*base_load,channel);
 float bank_hold=(.68+.26*loess+.29*well)*(1.-drop*(.71-.24*channel));
 float streak=.27*(cluster.b-.5)+.19*(tint.r-.5)-.24*(coral.r-.105)+.14*(.5-horizon.a);
 float settled=smoothstep(.20,.74,supply*bank_hold+streak);
 // Fine sediment can adhere to the lee side of an otherwise bare rim.
 float sheltered_fines=well*(1.-drop)*smoothstep(.18,.67,.59*powder+.57*loess+.19*tint.b);
 float puddle=smoothstep(.29,.81,base_load+.33*channel)*smoothstep(.28,.82,loess+.27*well);
 float dusting=.056+.137*well+.41*sheltered_fines;
 // Cohesive patches survive on lower, level shelves if they are fed by
 // the bed. Keep the bare overhang and unsupported lip sediment-free.
 settled+=(1.-settled)*.76*puddle*(1.-.73*drop)*smoothstep(.53,.93,n.y);
 float blanket=footing*mix(dusting,.989,settled);

 // Exposed tops on loose stones see open water even when their source
 // coating is thin. Use the stored amount of sediment and the local cut
 // to distinguish a clean chip from a pocket that can hold fines.
 float spall=1.-bulk;
 float chip_edge=smoothstep(.52,.79,.84*fabric.a+.16*horizon.a);
 float chip_scar=smoothstep(.29,.71,.50*cluster.g+.29*tint.r+.21*grain.r);
 float retained=clamp(mineral_data.b+.097*(1.-wash)+.075*(1.-chip_edge)+
                      .085*(.68-pore.a)-.054*chip_edge-.063*(.53-tint.g),0.,1.);
 // A film of clay can dull the upper facets without erasing their cut.
 float mantle=footing*mix(.012,.72,smoothstep(.105,.49,retained))*(.52+.48*loess);
 mantle*=1.-.58*chip_edge*(1.-smoothstep(.32,.62,retained));
 blanket=mix(mantle,blanket,bulk);
 float mud=smoothstep(.28,.76,.31*broad.g+.69*cluster.r+.12*tint.r-.05);
 // Gentle meanders change direction over metres. The sum of absolute
 // coefficients for the derivative of either displacement is below .45,
 // so even the steepest combination of phases cannot fold this mapping.
 // Apply the same Jacobian to view and light rays and its transpose to slopes.
 vec2 bend=vec2(.28*wp.x+.81*wp.z,.67*wp.x-.49*wp.z);
 vec2 eddy=vec2(1.14*wp.z-.62*wp.x,.73*wp.x+.94*wp.z);
 vec2 bend_d=.237*cos(bend),eddy_d=.082*cos(eddy);
 vec2 bed_pos=wp.xz+.237*sin(bend)+.082*sin(eddy);
 mat2 flow=mat2(vec2(1.,0.)+bend_d*vec2(.28,.67)+eddy_d*vec2(-.62,.73),
                vec2(0.,1.)+bend_d*vec2(.81,-.49)+eddy_d*vec2(1.14,.94));
 vec2 sand_uv=bed_pos/6.144;
 vec2 du=dFdx(sand_uv),dv=dFdy(sand_uv);
 vec2 footprint=6.144*vec2(length(du),length(dv));
 float lod_sand=max(.0,log2(max(.003,max(footprint.x,footprint.y))/.003)-.52);
 float underlay=bulk*smoothstep(.55,.951,n.y)*smoothstep(.155,.79,blanket);
 float drift=.45+.53*smoothstep(.23,.72,.57*broad.b+.43*cluster.g+.08*(channel-.5));
 float pile=underlay*drift*(1.-smoothstep(.045,.16,max(footprint.x,footprint.y)));
 // Pin only the last few millimetres of parallax at an actual seam.
 // Its world position cannot slide with the observer or camera zoom.
 float bed_pixel=max(footprint.x,footprint.y);
 float seam_sampling=bulk*footing*smoothstep(.19,.74,blanket)*
                     (1.-smoothstep(.012,.036,bed_pixel));
 vec4 cross_cut=vec4(0.);
 if(seam_ready && seam_sampling>.005)cross_cut=seam_field(wp);
 float cut_fade=smoothstep(.08,.47,cross_cut.a)*seam_sampling;
 float march_sand=(1.-.93*cut_fade)*pile*smoothstep(.06,.285,facing)*(1.-smoothstep(5.5,10.5,d));
 vec2 slide=vec2(.0);
 if(march_sand>.009){
  vec2 along=(eye.xz-facing*n.xz)/max(.25,facing);
  slide=sand_intersection(sand_uv,flow*along*(march_sand/6.144),lod_sand);
 }
 sand_uv+=slide;
 vec4 packet=textureGrad(bedform,sand_uv,du,dv);
 // Relative elevation within a train of ripples, not world elevation.
 // The two low passes span about 37 and 153 mm on the same 3 mm bed.
 // Follow the displaced hit and suppress variation below the pixel.
 float bed_bank42=underlay*(1.-smoothstep(.018,.056,bed_pixel));
 float bed_resolved42=1.-smoothstep(.005,.023,bed_pixel);
 vec4 bed_lip42=packet;
 vec4 bed_mean42=packet;
 if(bed_bank42>.001){
  bed_lip42=textureLod(bedform,sand_uv,max(3.61,lod_sand+.35));
  bed_mean42=textureLod(bedform,sand_uv,max(5.67,lod_sand+.35));
 }
 // A pale cluster adds relief of its own. Partially remove its positive
 // bias before testing whether the surrounding bed is a local trap.
 float bed_crest42=60.*(bed_lip42.b-bed_mean42.b)-7.2*max(.0,bed_lip42.a-bed_mean42.a);
 float bed_hollow42=1.-smoothstep(-1.95,1.19,bed_crest42);
 float bed_lag42=mix(1.,.21+.72*bed_hollow42,bed_bank42);
 float bed_fines42=bed_bank42*(1.-.81*bed_hollow42);
 // The scan drifts with the same current as the loose grains. Its
 // shorter wavelength used to repeat on the unwarped x,z axes.
 vec2 bed=sand_uv*(6.144/2.25);
 vec2 bdx=du*(6.144/2.25),bdy=dv*(6.144/2.25);
 vec3 gravel=textureGrad(gravelly_sand_diff,bed,bdx,bdy).rgb*vec3(1.05,1.31,1.53);
 vec3 fines=textureGrad(coast_sand_04_diff,bed*.81,bdx*.81,bdy*.81).rgb*vec3(2.24,2.02,1.82);
 // A coarser fraction of the same scan, rotated in the bed plane.
 // Use the transpose of the UV rotation to bring the slope back to XZ.
 vec2 shingle_uv=vec2(.8*bed.x+.6*bed.y,-.6*bed.x+.8*bed.y)*.436+vec2(.24,.53);
 mat2 shingle_turn=mat2(vec2(.8,-.6),vec2(.6,.8));
 vec2 sdx=shingle_turn*bdx*.436,sdy=shingle_turn*bdy*.436;
 vec3 shingle=textureGrad(gravelly_sand_diff,shingle_uv,sdx,sdy).rgb*vec3(1.05,1.31,1.53);
 vec2 face_xy=textureGrad(gravelly_sand_nor_gl,shingle_uv,sdx,sdy).rg*2.-1.;
 face_xy=vec2(.8*face_xy.x+.6*face_xy.y,-.6*face_xy.x+.8*face_xy.y);
 float grit=clamp((gravel.g-.215)*2.8,-.38,.55);
 float shoal=smoothstep(.25,.73,.31*broad.b+.39*cluster.g+.30*tint.g);
 // The packed sediment channel stores simulated silt patches on the
 // ground. On individual stones it contains only a surface coating.
 float deep_silt=bulk*smoothstep(.10,.56,mineral_data.b);
 mud=smoothstep(.11,.89,mud+.37*(tint.g-.5)-.26*grit+.44*deep_silt+.29*(shoal-.5));
 float coarse=smoothstep(.36,.74,.52*shoal+.29*tint.b+.35*cluster.r-.24*mud);
 // Winnowed sand on the shoulder hides the same grains whose normal
 // detail is reduced below. Leave buried seams and loose blocks separate.
 coarse*=bed_lag42;
 mud+=(1.-mud)*.44*bed_fines42;
 float sand_pixel=max(length(bdx),length(bdy));
 float grain_visible=1.-smoothstep(.003,.012,sand_pixel);
 float large_visible=1.-smoothstep(.006,.023,sand_pixel);
 float flake_core=smoothstep(.251,.430,shingle.g);
 float coarse_mask=coarse*(.26+.71*flake_core)*large_visible;
 // Reserve the strongest returns for individual grains in the gravel.
 // Quiet silty patches retain a lower-contrast diffuse sand texture.
 float sand_grain=mix(gravel.g,fines.g,mud);
 float flint=max(smoothstep(.283,.465,sand_grain)*(.22+.78*shoal)*grain_visible,
                 coarse_mask*flake_core);
 float grains_dark=1.-smoothstep(.062,.148,sand_grain);
 float fine_bank=mud*(1.-coarse);
 vec3 sand=mix(gravel,fines,mud);
 sand=mix(sand,vec3(.275,.214,.143),.38*fine_bank);
 sand=mix(sand,shingle,coarse_mask);
 sand*=mix(vec3(.966,1.,1.055),vec3(.96,1.075,1.249),mud);
 sand*=1.-grains_dark*(.18+.38*shoal)*grain_visible*(1.-.76*fine_bank);
 sand=mix(sand,vec3(.565,.521,.437),flint*.68);
 vec2 sediment=mix(textureGrad(gravelly_sand_nor_gl,bed,bdx,bdy).rg,textureGrad(coast_sand_04_nor_gl,bed*.81,bdx*.81,bdy*.81).rg,mud)*2.-1.;
 sediment=mix(sediment,face_xy,coarse_mask);
 // Signed height above the local channel in metres. Exclude vertical
 // lips and unsupported facets, then let fine sediment creep into the
 // eroded grain boundary on the bank. No radius or instance AO proxy.
 float rise_above=(settling.r*255.-102.)*.00075;
 float bed_fit=spall*smoothstep(.25,.825,settling.g);
 vec3 bed_normal=normalize(vec3((settling.b-.5)/.35,1.,(settling.a-.5)/.35));
 float lean=dot(n,bed_normal);
 float fringe=(packet.b-.4)*.060*drift;
 float threshold=rise_above-fringe-.003*(tint.b-.5)-.006*grit;
 float feather=clamp(.56*fwidth(threshold),.001,.005);
 float low_cut=bed_fit*(1.-smoothstep(.001-feather,.014+feather,threshold));
 // Preserve the slope of near-vertical stone. Gravity cannot hold a
 // broad film of pale, upward-facing sand against the underside of a lip.
 float skirt=low_cut*smoothstep(-.04,.66,lean);
 float grain_edge=clamp(.002*grit+.0018*(tint.b-.5)+.002*(packet.a-.42),-.002,.002);
 float mineral_height=rise_above-.48*fringe-grain_edge;
 float base_band=bed_fit*(1.-smoothstep(.0002-feather,.011+feather,mineral_height));
 float crease=base_band*(1.-smoothstep(.19,.83,lean));
 float trapped_silt=crease*(.60+.40*smoothstep(.25,.82,.57*tint.b+.43*cluster.g));
 float receiver_fit=bed_fit*(1.-smoothstep(.012,.029,rise_above))*
                    (1.-smoothstep(1.55,3.3,lod_sand));
 if(receiver_fit>.003 && lamp_mode!=2){
  float height_fit=rise_above*bed_normal.y;
  float depth_fit=.060*drift*bed_normal.y;
  float shade=sand_at_foot(sand_uv,flow,emitter-wp,key_shadow_radius(.0325),bed_normal,height_fit,depth_fit,lod_sand);
  if(use_aperture){
   vec3 side_light=CAMERA_POSITION_WORLD+mat3(INV_VIEW_MATRIX)*vec3(-.37,.13,-.13)-wp;
   float side_shade=sand_at_foot(sand_uv,flow,side_light,.034,bed_normal,height_fit,depth_fit,lod_sand);
   lip_vis*=mix(vec2(1.),vec2(shade,side_shade),receiver_fit);
  }else{
   stone*=mix(1.,shade,.68*receiver_fit);
  }
 }
 float apron=bulk*footing*smoothstep(.07,.43,mineral_data.b)*well;
 blanket+=(1.-blanket)*(.76*skirt+.24*apron*(.28+.72*channel)*(1.-.8*drop));
 underlay+=skirt*.88;
 sand*=mix(.69,1.08,mix(albedo,broad.g,bulk+skirt));

 // The floor can bury the foot of a block. Its top retains the
 // underlying scan even on pale, sediment-coloured specimens.
 float spall_exposed=spall*(1.-blanket);
 float chip_return=chip_edge*chip_scar*spall_exposed;
 vec3 chip_lime=vec3(.349,.306,.208)*(.66+.56*albedo);
 chip_lime*=clamp(.26+.74*grain.r+.39*(scan_height-.5)+.25*(wash-.53),.29,1.28);
 stone=mix(stone,chip_lime,.54*chip_return);
 stone*=1.-.39*spall_exposed*(1.-smoothstep(.40,.75,worn.r));
 stone*=mix(vec3(1.),mix(vec3(.73,.732,.745),vec3(1.17,1.09,.97),albedo),.68*spall_exposed);
 // Darker laminae follow the scan's own height and occlusion
 // on detached blocks. The mask varies across mineral patches.
 float chip_line=.56*grain.r+.29*ah+.15*wash;
 float chip_aa=min(.13,.55*fwidth(chip_line));
 float rift=1.-smoothstep(.342-chip_aa,.479+chip_aa,chip_line);
 float scarp=smoothstep(.439-chip_aa,.49+chip_aa,chip_line)*
             (1.-smoothstep(.49+chip_aa,.567+chip_aa,chip_line));
 float chip_seam=spall_exposed*(.27+.68*chip_scar);
 stone*=1.+chip_seam*(.36*scarp-.71*rift);
 // A fractured edge exposes the core of a chip. Couple the size of
 // the exposed patches to local curvature and the scanned stone tint.
 float core_cut=smoothstep(.46,.74,.50*chip_edge+.24*albedo+.21*chip_scar+.16*scan_height);
 float rind_cut=spall_exposed*core_cut;
 float fleck_dark=1.-smoothstep(.22,.64,.49*worn.r+.27*wash+.24*albedo);
 stone*=1.-.44*spall_exposed*fleck_dark;
 stone=mix(stone,chip_lime*vec3(1.,1.067,1.146),.48*rind_cut*(1.-rift));
 // Scanned coarse relief and local oxide exposure are carried by the
 // green mineral channel on detached debris only. Reveal the light
 // carbonate beneath a dark crust where fresh edges were uncovered.
 float pebble_rind=smoothstep(.18,.66,.52*(1.-albedo)+.31*(1.-chip_edge)+.17*rift);
 float pebble_bare=smoothstep(.52,.87,.49*albedo+.27*wash+.24*chip_edge);
 vec3 pebble_wet=mix(vec3(.97,1.03,1.094),vec3(.65,.585,.475),pebble_rind);
 vec3 pebble_core=chip_lime*vec3(1.064,1.14,1.29);
 stone=mix(stone,mix(stone*pebble_wet,pebble_core,.46*pebble_bare),spall_exposed);

 // Preserve broad undulations in the normal. High frequency roughness
 // follows the chosen colour layer, so pits and flakes shade coherently.
 vec3 micro=(q+vec3(.033,.181,.076))/.643;
 vec3 fleck=tri(seaside_rock_diff,micro,weights);
 float weathered=bulk*(.12+.65*smoothstep(.215,.785,.62*cluster.b+.49*broad.r+.15*tint.b-.045));
 vec3 dr=mix(detail(p_nor_gl,e,weights)*1.51,detail(s_NormalGL,b,weights)*1.31,.28+.44*broken);
 dr=mix(dr,detail(b_nor_gl,a,weights)*.86,fracture);
 dr+=detail(seaside_rock_nor_gl,micro,weights)*(.28+.43*resolved);
 dr=mix(dr,1.72*detail(t_nor_gl,layers,weights)+.59*dr,weathered);
 // Same 1.92 m frame as chisel.cpp. The normal residual corresponds
 // to the part of the survey which fits between the mesh vertices.
 vec3 uvw=q/1.92+vec3(.419,.513,.152);
 vec4 tx=texture(tafoni,uvw.zy);
 vec4 ty=texture(tafoni,uvw.xz);
 vec4 tz=texture(tafoni,uvw.xy);
 vec2 tilted=tx.ba*weights.x+ty.ba*weights.y+tz.ba*weights.z;
 float shelter=1.-smoothstep(.465,.916,tilted.r);
 float pit=1.-smoothstep(.213,.53,tilted.g);
 vec3 gradient=vec3(0.,tx.g-.5,tx.r-.5)*weights.x+
  vec3(ty.r-.5,0.,ty.g-.5)*weights.y+vec3(tz.r-.5,tz.g-.5,0.)*weights.z;
 // The scanned patina and its micro-normal share the projection of the
 // displaced wall. Never sharpen a silhouette using a colour threshold.
 vec3 carbonate=tri(tafoni_albedo,uvw,weights);
 vec3 pigment=carbonate/vec3(.312,.254,.169);
 float rainshadow=smoothstep(.114,.774,horizon.g);
 float shell=smoothstep(.17,.83,.45*washout+.28*exposed+.36*rainshadow+.16*scoured);
 vec3 relief=from_rock(dr)*(.91+.14*mineral)*(1.-(.22+.28*shell)*bulk);
 float layer_force=clamp(mineral_data.g*1.09,.14,1.);
 float scanGain98=bulk*(.51+1.28*resolved)*layer_force+
                  spall*(.23+.71*resolved)*(.43+.57*chip_scar);
 vec3 scanBase98=from_rock(gradient)*scanGain98;
 relief+=scanBase98;
 relief-=(erosion.rgb-.5)*4.85*flutes;
 relief-=(pore.rgb-.5)*2.56*pits;
 // Quieter pale carbonate banks alternate with sorted dark grains and
 // calcite chips. Opposite faces of one ripple share the same pigment.
 // Damping the older high-contrast scan in the fines leaves single shell
 // fragments in relief rather than a noisy continuous layer of sparkle.
 // The bed atlas already carries bright shell fragments, dark inclusions
 // and inter-grain attenuation. Compress the extreme values in the
 // detail only. Preserve broad changes in mineral colour.
 float bed_chip42=mix(1.,(.44+.46*bed_resolved42)*(.47+.53*bed_lag42),bed_bank42);
 // The thickest shell fragments remain proud of the sand, even when
 // individual fine grains are too small to resolve. Use actual height.
 float bed_relief42=60.*(packet.b-bed_lip42.b);
 float bed_proud42=smoothstep(3.1,9.2,bed_relief42)*(.44+.56*bed_lag42)*bed_resolved42;
 bed_chip42+=(1.-bed_chip42)*.77*bed_proud42;
 float bed_dye42=mix(bed_lip42.a,packet.a,bed_chip42);
 float lime_fraction=smoothstep(.515,.87,bed_dye42);
 float inclusion=1.-smoothstep(.22,.389,bed_dye42);
 float chip_cover=max(lime_fraction,inclusion)*underlay;
 float quiet=underlay*clamp(.52+.19*mud-.34*coarse-.18*chip_cover+.077*bed_fines42,.0,.87);
 vec3 flour=vec3(.245,.205,.161)*(.91+.17*cluster.g);
 sand=mix(sand,flour,quiet);
 sand*=mix(vec3(1.),vec3(1.069,1.043,.917),underlay);
 sand=mix(sand,vec3(.372,.347,.297),.58*underlay*lime_fraction);
 // Dark heavy minerals settle in the same low points where the light
 // fraction has been winnowed. Daylit banks and fresh fines stay pale.
 float dark_tail=underlay*smoothstep(.53,.92,.46*shoal+.28*cluster.r+.26*tint.b);
 sand*=mix(vec3(1.),vec3(.54,.59,.64),inclusion*underlay);
 sand*=mix(vec3(1.),vec3(.67,.71,.70),dark_tail*(1.-lime_fraction));
 float exposure_sand=mix(.61,1.,drift);
 sand*=1.+underlay*exposure_sand*(bed_dye42/.42-1.);
 // The broad light and dark bands share their phase with the filtered
 // slope. No screen-space or time-varying noise enters the material.
 sand*=1.+bed_bank42*(.026-.199*bed_hollow42);
 sand*=mix(vec3(1.),vec3(1.015,.988,.946),bed_bank42*(1.-.76*lime_fraction));
 sand*=mix(.87,1.08,smoothstep(.23,.79,.47*broad.b+.22*tint.r+.31*cluster.b));
 flint=max(flint*(1.-quiet),underlay*lime_fraction);
 flint*=mix(1.,(.39+.61*bed_resolved42)*(.49+.51*bed_lag42),bed_bank42);
 vec2 slope=transpose(flow)*vec2(sediment.x,-sediment.y)*(mix(.81,.285,fine_bank)+.42*flint)*(1.-quiet*.73);
 // Keep the low-frequency slope of the displaced terrain, reducing
 // the unresolvable grain normals while retaining coarser ripple detail.
 vec2 bed_dune42=mix(bed_lip42.rg,packet.rg,bed_chip42);
 bed_dune42+=bed_bank42*(bed_lip42.rg-bed_mean42.rg)*(1.19+.46*bed_fines42);
 slope+=(pile+.78*skirt)*transpose(flow)*(bed_dune42*2.-1.);
 // A concave joint traps dark grains and scours a shallow trough
 // towards the edge. Keep the scoured gradient in world XZ, independent
 // of bed-flow warping. The BRDF projects it onto each lamp separately.
 float fit_steep=1.-smoothstep(-.04,.83,cross_cut.z);
 float cut_width=clamp(.54+.21*grit+.19*(tint.g-.5)+.13*(packet.b-.4),.31,.77);
 float edge_aa=clamp(.44*bed_pixel/.026,.03,.28);
 float joint_bank=cut_fade*smoothstep(cut_width-edge_aa,.98+edge_aa,cross_cut.a);
 float recess_width=cut_fade*smoothstep(.18,.91,cross_cut.a);
 float scour_mask=(.32+.68*fit_steep)*(.76+.24*shoal)*(1.-.53*lime_fraction);
 float scour=joint_bank*scour_mask;
 slope-=cross_cut.xy*scour_mask*(.34*recess_width+.19*joint_bank);
 vec3 lag_dye=vec3(.057,.042,.026)*(.57+.53*packet.a+.44*cluster.g);
 float lag_coverage=scour*(.87-.24*flint);
 sand=mix(sand,min(sand,lag_dye),lag_coverage);
 flint*=1.-lag_coverage;
 vec2 sand_vis=vec2(1.);
 if(pile>.01 && lamp_mode!=2 && lod_sand<4.5){
  float shade_h=textureLod(bedform,sand_uv,lod_sand).b;
  float shade_hold=pile*(1.-smoothstep(2.7,4.5,lod_sand));
  sand_vis.x=sand_visibility(sand_uv,shade_h,shade_hold,lod_sand,li,n,key_shadow_radius(.0325),flow);
  if(use_aperture){
   vec3 fill_dir=normalize(CAMERA_POSITION_WORLD+mat3(INV_VIEW_MATRIX)*vec3(-.37,.13,-.13)-wp);
   sand_vis.y=sand_visibility(sand_uv,shade_h,shade_hold,lod_sand,fill_dir,n,.034,flow);
  }else{
   sand*=mix(1.,sand_vis.x,.54);
  }
 }
 relief=mix(relief,vec3(slope.x,0.,slope.y),blanket);
 // Fine material banks up against the foot of a stone. Turn the normal
 // gradually upward there while keeping overhangs and exposed tops intact.
 vec3 support=normalize(mix(n,bed_normal,.34*skirt*smoothstep(.05,.57,lean)));
 // Reconstruct face normals in the non-sheared world frame. Retain a
 // fraction of each scanned planar chip; taper off near thin silhouettes
 // or large deviations from the interpolated normal to avoid black facets.
 vec3 shard_normal=normalize(from_rock(facets));
 shard_normal*=sign(dot(shard_normal,n));
 float hinge=smoothstep(.755,.964,dot(shard_normal,n));
 float shard=spall_exposed*hinge*(.28+.26*chip_edge+.19*core_cut)*smoothstep(.05,.43,facing);
 support=normalize(mix(support,shard_normal,shard));
 vec3 normal=normalize(support+relief-support*dot(support,relief));

 NORMAL=normalize((VIEW_MATRIX*vec4(normal,0.)).xyz);
 float ao=clamp(mineral_data.r,.10,1.);
 // Let the centimetre-range visibility anchor stone bases. A low
 // underside facing open water should not acquire a dark outline.
 float sheltered=1.-smoothstep(.43,.94,horizon.r);
 float joint_shadow=spall*low_cut*(1.-.37*skirt)+.56*bulk*blanket;
 ao*=1.-.55*joint_shadow*sheltered;
 // Mineral facets with a finite lobe on an otherwise matte substrate.
 // Fade the isolated glints as the grains drop below a pixel.
 float sparkle=smoothstep(.095,.203,fleck.r)*smoothstep(.62,.91,wash)*(1.-blanket)*resolved;
 // Dark coatings are preserved on sheltered facets. Chipping exposes
 // a ragged strip of brighter carbonate at the boundary of the film.
 float bank_sample=.49*broad.g+.32*cluster.r+.21*cluster.b+.15*tint.g;
 float film=bank_sample+.10*(1.-lap)-.185*lap-.10*n.y;
 float bloom=smoothstep(.43,.78,film);
 float gash=(.73-worn.r)*.33+(.48-bh)*.19+(.48-eh)*.11;
 float corrosion=.51*cluster.g+.12*broad.r+.22*tint.r+.27*(1.-erosion.a)+
      .079*(1.-pore.a)+.18*(1.-lap)+.074*(.32-fleck.r);
 float rim=corrosion+gash+.24*bloom-.155;
 float oxide_band=smoothstep(.719,.774,rim);
 float open_lip=smoothstep(.637,.738,rim)*(1.-oxide_band);
 // Follow the dip and strike of beds() in bake.py. The red channel
 // varies over metres along the ledge and half a metre across it.
 // Green tracks iron-rich beds and blue the patches retaining a rind.
 float strike=.828*wp.x+.561*wp.z;
 float across=.828*wp.z-.561*wp.x;
 float bedding=wp.y+.187*wp.x+.094*wp.z+.08*strike-.03*across;
 bedding+=.23*(broad.r-.5)+.018*(cluster.r-.5);
 vec3 facies=texture(lithology,vec3(.040*strike,.134*bedding,.035*across)+vec3(.125,.655,.201)).rgb;
 float compactness=smoothstep(.365,.635,facies.r+.187*n.y+.14*(broad.r-.5)+.10*(horizon.a-.5));
 float ferric=smoothstep(.32,.645,facies.g-.105*n.y+.13*(broad.g-.5));
 float sheltered_bed=smoothstep(.44,.73,facies.b-.10*n.y+.145*(.5-horizon.a)
                      +.165*(.79-horizon.g)+.11*(cluster.g-.5));
 float polish=compactness*(1.-.38*ferric)*(1.-.44*sheltered_bed);
 float oxide_skin=oxide_band*(.053+.69*bloom)*(1.-.7*shell);
 vec3 oxides=mix(vec3(.021,.012,.005),vec3(.0061,.0057,.0043),smoothstep(.61,.825,rim));
 vec3 deposit=mix(stone*(1.+.40*open_lip*bloom),oxides+.04*stone,oxide_skin);
 deposit*=mix(vec3(1.015,1.,1.),vec3(1.16,.984,.67),clamp(.41*bloom+.56*oxide,0.,1.));
 stone=mix(stone,deposit,bulk);
 // At the weathering front use the very same scan and scale as the
 // offline relief. Deep perforations keep their own mineral tint.
 vec3 chips=grain_color*vec3(1.17,1.35,1.74);
 chips*=mix(vec3(.91,.93,.92),vec3(1.14,.95,.57),mineral);
 float aperture05=1.-smoothstep(.18,.46,pore_scan.r*.56+.44*scan_height);
 chips*=mix(.43,1.17,smoothstep(.12,.82,pore_scan.r));
 chips*=mix(.86,1.09,smoothstep(.26,.8,scan_height));
 stone=mix(stone,chips,(.475*weathered+.23*aperture05)*(1.-.94*oxide_skin)*(1.-.95*pocket));
 stone*=1.-.56*aperture05*weathered;
 float protected_pore=bulk*(.36+.64*resolved)*shelter*layer_force;
 stone*=1.-(.48+.32*pit)*protected_pore;
 stone*=1.+.12*(1.-shelter)*bulk*smoothstep(.46,.76,tilted.g);
 // Superpose the centimetre layers on the same dipping bed as facies.
 // This volume crosses all projection boundaries, even on an overhang.
 // Dampen the high-frequency coordinate derivatives while retaining
 // the mean phase. In particular the bedding coordinate must not
 // double back at each crossing of an unrelated small fracture.
 vec3 fissures=texture(lithology,q*vec3(1.91,2.77,1.87)+.043+.021*(tint.gbr-.5)).rgb;
 vec3 silica=texture(lithology,q*vec3(6.3,7.3,5.8)+.065+.032*(fissures.brg-.5)).rgb;
 float stratum=bedding*.63+.0555+.013*(cluster.r-.5)+.0014*(fissures.g-.5);
 vec3 seams=texture(lithology,vec3(.226*q.x,stratum,.219*q.z)).rgb;
 float loss=bulk*(1.-blanket);
 // A separate grain fabric crosses the surveyed fractures. Rotate the
 // crystal bed in 3D so the microstructure and measured large relief do
 // not repeat along the same dip. Rows are mutually perpendicular.
 mat3 grain_axes=mat3(vec3(2.,14.,-5.),vec3(-10.,5.,10.),vec3(11.,2.,10.))*(1./15.);
 vec3 grain_p=grain_axes*wp;
 vec3 freq_a=vec3(1.29,1.07,1.44);
 vec3 freq_b=vec3(2.17,2.73,2.41);
 vec3 arg_a=grain_p.yzx*freq_a+vec3(.4,1.8,2.1);
 vec3 arg_b=grain_p.zxy*freq_b+vec3(.7,.3,1.1);
 // Both oscillatory derivatives are scaled permutations. Their combined
 // operator norm is bounded by .14*1.44+.062*2.73 < .371 everywhere.
 // This breaks regular spacing without folding a layer back on itself.
 vec3 crustp=(grain_p+.14*sin(arg_a)+.062*sin(arg_b))/.773+vec3(.185,.063,.828);
 vec3 da=.14*cos(arg_a)*freq_a;
 vec3 db=.062*cos(arg_b)*freq_b;
 mat3 jac=mat3(vec3(1.,db.y,da.z),vec3(da.x,1.,db.z),vec3(db.x,da.y,1.))*grain_axes;
 // Cofactor transports the smooth area normal into the grain frame.
 // Its face counterpart comes from the footprint on this triangle.
 vec3 grain_surface=normalize(cross(jac[1],jac[2])*n.x+
                    cross(jac[2],jac[0])*n.y+cross(jac[0],jac[1])*n.z);
 vec3 grain_face=normalize(cross(dFdx(crustp),dFdy(crustp)));
 vec3 fixed_area=grain_face*grain_face;
 vec3 grain_area=grain_surface*grain_surface;
 vec3 fine_weight=grain_area*grain_area;
 fine_weight*=smoothstep(vec3(.019),vec3(.234),fixed_area);
 fine_weight+=.064*fixed_area*fixed_area;
 fine_weight=max(fine_weight/dot(fine_weight,vec3(1.))-.023,vec3(.0));
 fine_weight/=dot(fine_weight,vec3(1.));
 vec3 crust_scan=tri(p_diff,crustp,fine_weight);
 vec3 grains=detail(p_nor_gl,crustp,fine_weight);
 float interstice=measure(p_arm,crustp,fine_weight).r;
 float grit_luma=dot(crust_scan,vec3(.54,.33,.13));
 float finescale=smoothstep(.052,.255,.63*grit_luma+.27*grain_color.g+.19*coral.g);
 float crystal=smoothstep(.234,.43,grit_luma)*resolved;
 // Measured recesses in the carbonate retain grains under a scraped rim.
 // Use the occlusion inside a pore to distinguish dark pigment from pits.
 float grain_pit=1.-smoothstep(.367,.634,interstice+.27*(grit_luma-.141));
 float fresh_grain=smoothstep(.653,.837,interstice+.22*(grit_luma-.146));
 // A single weathering front. Broad deposits follow bedding and
 // 12 cm curvature. Scan height and occlusion determine where alkaline
 // limestone breaks through; only the boundary sees the grain imprint.
 float reservoir=.41*facies.b+.22*seams.b+.33*cluster.g+.16*broad.r-.060;
 reservoir+=.12*(.88-horizon.g)+.12*(.5-lap)-.04*n.y;
 float ledge_depth=.28*(.65-dot(tilted,vec2(.39,.61)))+
                    .088*(.78-intact_height)+.065*(.77-pore.a);
 float abrasion=.102*(.80-grain.r)+.088*(.52-fissures.b)+.046*(.50-silica.r)+.132*(.143-grit_luma);
 // Deposit extent varies over broad sheltered faces. Only the fine
 // broken edge tracks individual pore walls. Avoid tracing every fold
 // in the displaced surface with an equally strong painted outline.
 float deposit_bed=.17*(facies.b-.5)+.094*(seams.g-.5)+.12*(cluster.g-.5);
 float granulation=.074*(.675-interstice)+.033*(grain_pit-.22)-.019*(fresh_grain-.37);
 float mantle_depth=reservoir+.88*ledge_depth+abrasion+
                    -.003+.35*deposit_bed+.69*granulation;
 float front_width=clamp(.67*fwidth(mantle_depth),.017,.121);
 float patina=smoothstep(.629-front_width,.641+front_width,mantle_depth);
 float strength=.45+.52*smoothstep(.449,.64,reservoir+.19*deposit_bed);
 // Break up the thick film along exposed pale grains and washed faces.
 float breaks=smoothstep(.36,.69,.37*finescale+.33*grain.r+.21*washout+.19*tilted.g-.16*pit);
 float dark_coat=loss*patina*strength*(1.-.235*breaks);
 float margin=smoothstep(.553-front_width,.614+front_width,mantle_depth)*(1.-patina);
 float border=smoothstep(.593-front_width,.624+front_width,mantle_depth)*(1.-patina);

 // Scouring exposes carbonate. Ferric beds retain a warm, broken band
 // under the dark layer. Use measured albedo and pore depth in both
 // regions, leaving the centre of an open solution pit unfilled.
 float vein_width=clamp(.55*fwidth(seams.r),.009,.083);
 float seam_edge=smoothstep(.52-vein_width,.575+vein_width,seams.r)*
                 (1.-smoothstep(.58-vein_width,.654+vein_width,seams.r));
 float veins=seam_edge*smoothstep(.29,.64,.55*compactness+.45*seams.g);
 float brown=smoothstep(.292,.791,.29*oxide+.34*ferric+.29*seams.g+.18*broad.r-.19*washout);
 float bank_wash=clamp(.14+.33*washout+.27*compactness+.17*scoured-.28*sheltered_bed,0.,1.);
 float cut_iron=clamp(.70*brown+.36*margin*strength+.16*(1.-rainshadow)-.43*bank_wash,0.,1.);
 vec3 limestone=mix(vec3(.333,.287,.194),vec3(.416,.391,.322),bank_wash);
 vec3 amber_bed=mix(vec3(.331,.232,.099),vec3(.337,.17,.049),brown);
 vec3 lime=mix(limestone,amber_bed,cut_iron);
 float trough=clamp(.27*(1.-grain.r)+.28*pit+.25*shelter+.20*(1.-finescale),0.,1.);
 lime*=clamp(pigment,vec3(.44),vec3(1.63));
 lime*=clamp(.85+.22*(grit_luma-.13)+.20*finescale+.11*washout-.69*trough,.32,1.16);
 lime*=mix(.79,1.09,smoothstep(.28,.71,.54*bedmark+.29*seams.g+.17*cluster.r));
 float open_rock=clamp(1.-.93*pocket-.60*oxide_skin-.58*protected_pore,0.,1.);
 stone=mix(stone,lime,loss*(.48+.20*bank_wash+.11*shell)*open_rock);
 stone*=1.+loss*(.153*veins+.164*border-.096*margin);
 float crack_aa=min(.091,.60*fwidth(grain.r));
 float narrow_crack=1.-smoothstep(.17-crack_aa,.35+crack_aa,grain.r+.112*(silica.g-.50));
 float joint_mask=smoothstep(.29,.72,.52*joint+.31*seams.r+.22*bedmark);
 float pinhole=1.-smoothstep(.023,.087,grit_luma+.053*(pore_scan.r-.8));
 stone*=1.-loss*(.54*narrow_crack*joint_mask+.33*pinhole);
 stone+=vec3(.065,.065,.064)*crystal*loss*open_rock;
 // This tempering is in linear reflectance. A retained film absorbs
 // more in its thicker, untorn centre, with pale grains still exposed.
 float burden=smoothstep(.607,.805,mantle_depth);
 vec3 mineral_film=mix(vec3(.041,.026,.015),vec3(.015,.017,.016),burden);
 mineral_film*=(.55+.38*grain.r+.33*finescale)*(1.-.5*trough);
 mineral_film+=stone*(.116-.079*burden)+vec3(.014,.013,.009)*crystal;
 stone=mix(stone,mineral_film,dark_coat);
 // Exposed shells are warmer, with individual coarse, pale chips. Keep
 // deep cavities dark only where the normal map also resolves a pore.
 float pitted=loss*(.32+.68*smoothstep(.21,.74,.57*weathered+.43*ferric+.17*shelter));
 float rind_edge=loss*margin*strength*(1.-.78*breaks);
 stone*=mix(vec3(1.),vec3(1.019,1.004,.979),loss*(.54+.46*brown)*(1.-dark_coat));
 stone*=1.+pitted*(.26*(grit_luma-.153)+.057*fresh_grain-.23*grain_pit);
 stone*=mix(vec3(1.),vec3(1.061,.987,.939),rind_edge);
 // Mineral colour follows the permeability of the bed. Rust is sparse on
 // exposed rims. Flow over the neighbouring limestone wears the finest
 // grains down and reveals lighter, less saturated carbonate in patches.
 // These are optical estimates. The surveyed surface stays unchanged.
 float iron_supply=.39*ferric+.21*seams.g+.25*facies.g+.15*cluster.g;
 float iron_edge=smoothstep(.55,.79,iron_supply+.10*(bedmark-.5)-.14*bank_wash)
                *(.11+.47*border+.25*margin+.17*veins);
 float ochre_layer=iron_edge*loss*(.62+.38*finescale)
             *clamp(1.-.95*dark_coat-.66*protected_pore-.63*pocket,0.,1.);
 vec3 film_trans=exp(-vec3(.50,.26,.54)*ochre_layer);
 vec3 pigment_return=mix(vec3(.415,.201,.064),vec3(.51,.31,.093),washout);
 stone=stone*film_trans+pigment_return*(1.-film_trans)*
       clamp(.51+1.62*stone.g-.30*trough-.44*pit,.13,1.18);
 float limestone_flow=.34*scoured+.23*washout+.18*exposed+.17*seams.r+.08*tilted.g;
 float fresh_face=smoothstep(.417,.692,limestone_flow)*loss*(1.-dark_coat)
            *clamp(1.-.78*protected_pore-.90*pocket-.55*oxide_skin-.22*veins,0.,1.);
 vec3 flow_carbonate=vec3(.365,.33,.282)*(.674+.334*broad.r+.17*bedmark);
 flow_carbonate*=clamp(1.05-.43*trough-.53*pinhole-.69*narrow_crack*joint_mask,.17,1.);
 stone=mix(stone,flow_carbonate,fresh_face*.32);
 // Erosion follows the same bedding as the iron film. Retain the
 // coarse relief and vary the grain roughness at a larger scale.
 float cut_bank=.34*scoured+.29*cluster.r+.22*broad.b+.15*compactness;
 float ledge_wear=spring_ready?loss*smoothstep(.445,.735,cut_bank)
                     *clamp(1.-.82*dark_coat-.86*pocket-.73*protected_pore,0.,1.):0.;
 float eroded=ledge_wear*(.41+.59*max(polish,washout));
 float oxide_film=spring_ready?loss*smoothstep(.415,.733,.48*ferric+.32*facies.g+.20*broad.g)
                       *(.35+.65*weathered)*(1.-.86*dark_coat)*(1.-ledge_wear):0.;
 // Keep exposed yellow crust on the spring ledges. In the interior
 // protect a much thinner residue in torn seams and sheltered pores.
 float outlet=1.-smoothstep(6.25,11.45,wp.z+.88*(broad.g-.5));
 float in_joint=smoothstep(.34,.88,.52*joint_mask+.32*grain_pit+.32*margin+.36*border+.33*pit);
 float flake=smoothstep(.49,.71,.43*cluster.r+.25*seams.g+.15*facies.g+.17*tilted.g);
 oxide_film*=mix(.018+.19*in_joint+.12*flake*(.2+.8*in_joint),.83,outlet);
 // Thin yellow-brown mineral film preferentially absorbs blue. Warm
 // high albedo grains remain visible under the edge of the film.
 vec3 coating=exp(-vec3(.112,.54,1.41)*oxide_film);
 stone=stone*coating+vec3(.84,.104,.028)*(1.-coating)*smoothstep(.03,.22,stone.g);
 vec3 cut_face=vec3(.388,.351,.29)*(.69+.34*broad.r+.148*bedmark);
 cut_face*=clamp(.98-.38*trough-.56*pinhole-.74*narrow_crack*joint_mask,.135,1.04);
 stone=mix(stone,cut_face,.58*eroded);


 // Flow leaves broad scoured fields with independent mineral islands.
 // Let the relief set the edge of each chip instead of accumulating a
 // black band in every scan mixed into the underlying rock.
 float scour25=clamp(.43*washout+.26*compactness+.20*fresh_grain+.15*scoured,0.,1.);
 float iron25=clamp(.57*ferric+.25*seams.g+.31*(1.-scour25)+.25*outlet-.158,0.,1.);
 float veil=smoothstep(.366,.841,iron25+.147*(silica.b-.5));
 vec3 bank_light=mix(vec3(.392,.366,.309),vec3(.458,.283,.107),veil);
 float grain25=clamp(.71+.28*grit_luma+.24*interstice+.126*silica.g,.49,1.25);
 float etched=smoothstep(.24,.51,pore_scan.r+(.43-pit)*.19);
 vec3 fresh_lime=bank_light*grain25*(.82+.29*etched)*clamp(.68+.45*pigment.g,.65,1.34);
 // Fine tracks are preserved only where adjacent pores hold mineral.
 float clean25=loss*(1.-.86*pocket)*(1.-.68*dark_coat);
 float wash25=.24+.37*scour25+.18*eroded;
 stone=mix(stone,fresh_lime,clean25*wash25);
 float split25=.44*seams.r+.18*cluster.r+.21*bank_sample+.17*broad.r;
 float plating=smoothstep(.632,.692,split25+.087*(.52-silica.r)-.089*n.y);
 float remnant=loss*plating*(1.-.72*scour25);
 vec3 dark_lime=vec3(.029,.022,.015)*(.43+.77*crust_scan.r+.49*grain.r);
 stone=mix(stone,dark_lime,remnant);

 // The host carbonate, an iron-enriched exterior and the exposed cores
 // of individual grains occupy different parts of the same solid.
 vec3 domain_hit=matrix_coord(wp);
 vec3 mineral_coord=pocket_coord(domain_hit);
 vec4 host_stone=textureLod(inclusions_field,mineral_coord,0.);
 vec4 wall_domain=textureLod(inclusions_field,wp.yzx*.547+vec3(.41,.37,.18)+.025*cluster.rgb,0.);
 vec4 stone_grains=textureLod(inclusions_field,3.296*mineral_coord+.025*wall_domain.rgb,0.);
 float host_weight=loss*(1.-smoothstep(.69,.94,n.y));
 float resistant=clamp(.65*wall_domain.g+.33*host_stone.g+.15*facies.r-.042,0.,1.);
 float matrix_hard=smoothstep(.336,.707,resistant);
 float bleach=matrix_hard*(1.-.47*sheltered_bed);
 float ferruginous=smoothstep(.315,.768,.53*wall_domain.b+.36*host_stone.b+.23*facies.g-.145*bleach);
 float granular=.50*(stone_grains.g-.5)+.24*(silica.g-.5)+.12*(grain.r-.75);
 vec3 matrix_colour=mix(vec3(.364,.331,.269),vec3(.452,.239,.065),ferruginous);
 matrix_colour=mix(matrix_colour,vec3(.416,.400,.342),.43*bleach);
 matrix_colour*=clamp(.966+.368*granular+.14*(wall_domain.g-.54)+.13*(host_stone.g-.50),.69,1.19);
 float halo=host_stone.a*(1.-smoothstep(.01,.28,host_stone.r));
 float skin_density=.37*wall_domain.r+.20*wall_domain.a+.23*stone_grains.r+.22*host_stone.b+.18*host_stone.a;
 float oxide_cover=smoothstep(.641,.775,skin_density+.071*ferruginous+.14*(stone_grains.b-.5)-.076*bleach);
 float oxidised_rim=smoothstep(.489,.677,skin_density)*(1.-oxide_cover);
 vec3 matrix_dye=matrix_colour*exp(-oxidised_rim*vec3(.036,.13,.27));
 float discolouration=smoothstep(.50,.89,.49*wall_domain.a+.22*wall_domain.b+.25*ferric+.21*host_stone.a);
 float skin_area=host_weight*clamp(.108+.084*bleach+.072*discolouration+.062*matrix_hard-.10*dark_coat,0.,.34);
 stone=mix(stone,matrix_dye,skin_area);
 vec3 old_film=mix(vec3(.064,.035,.012),vec3(.012,.011,.009),discolouration);
 stone=mix(stone,old_film*(.68+.41*stone_grains.g+.36*silica.r),oxide_cover*host_weight*(.060+.152*discolouration));
 stone*=1.+host_weight*halo*.10*(1.-oxide_cover);
 float chalk_weight=1.-host_weight*(.019+.126*bleach+.046*matrix_hard);

 // Clean calcite, exposed iron-rich laminae and dark accretions share
 // the same contact front. Absorption is multiplicative in the grain
 // layer; the exposed side of the contact stays visibly less saturated.
 float irregularity=.18*(wall_domain.b-.5)+.09*(stone_grains.g-.5)+.10*(silica.b-.5);
 float age_layer=.29*host_stone.b+.34*wall_domain.b+.21*facies.g+.16*broad.g;
 float relative_age=age_layer+irregularity-.075*polish-.045*n.y;
 float iron_vein=smoothstep(.463,.639,relative_age);
 float wash_face=host_weight*(1.-smoothstep(.31,.49,relative_age))*(1.-.7*dark_coat);
 float old_face=host_weight*smoothstep(.640,.763,relative_age+.16*(mantle_depth-.52));
 float iron_layer=host_weight*iron_vein*(.625+.37*grain_pit)*(1.-.5*old_face);
 stone*=exp(iron_layer*vec3(-.04,-.184,-.448)+wash_face*vec3(-.108,.005,.079));
 stone*=exp(-old_face*vec3(.52,.49,.43));
 chalk_weight*=1.-.43*wash_face-.16*iron_layer;

 // Preserve a recognisable relief signal in the pale cuts, damping it
 // on compact and coated beds. Let the grain scale vary with exposure.
 vec3 geon=normalize(mix(n,shard_normal,.09*hinge));
 // The gradient pulls back with J^T. Restore the Z slope of the
 // tangent-space samples conservatively at chipped, steep crests.
 vec3 fine_slope=transpose(jac)*grains*inversesqrt(max(.46,1.-dot(grains,grains)));
 fine_slope*=(.72+.4*pitted+.133*grain_pit)*(1.-.58*fresh_face);
 float chalk98=(.506+.137*(1.-brown))*(1.-.24*polish);
 float shell98=(1.-.28*dark_coat-.15*bank_wash)*(1.-.26*fresh_face)*(1.-.59*eroded)*chalk_weight;
 vec3 chalk_slope=(relief*chalk98+fine_slope*(.546+.21*cut_iron-.155*polish))*shell98;
 // Estimate the surviving same-chart slope amplitude, not the total
 // normal. Grain and erosion directions are independent fields.
 float left98=(1.-blanket)*mix(1.,chalk98*shell98,loss*.956);
 vec3 chalk_n=normalize(geon+chalk_slope-geon*dot(geon,chalk_slope));
 normal=normalize(mix(normal,chalk_n,loss*.956));
 // The aperture follows geological permeability. Protect the support
 // layer under the loose stones and the upward-facing sediment apron.
 float void_bank=.38*cluster.g+.20*broad.g+.24*seams.b+.18*facies.b-.175*n.y;
 float open_bed=smoothstep(.376,.687,void_bank);
 vec3 fd_x=dFdx(wp), fd_y=dFdy(wp);
 float footprint_m=length(vec2(length(fd_x),length(fd_y)))*.7071;
 // Flat or compacted faces keep longer spans of the parent rock.
 // The washed bed and the oxidised rim are separate exposures of
 // the same stone. Retain the measured relief on the eroded banks.
 float dense_bed=smoothstep(.19,.77,.29*wall_domain.g+.34*facies.g+.37*host_stone.b+.12*(cluster.g-.5));
 float bleached_bed=host_weight*(1.-.13*dark_coat)*(1.-.108*pocket)*(1.-smoothstep(.025,.36,blanket));
 float intact=bleached_bed*(.98+.02*dense_bed);
 float rind_iron=smoothstep(.340,.581,.48*relative_age+.38*broad.g+.14*facies.g-.058*(wall_domain.g-.5)-.055*n.y);
 vec3 fresh_matrix=mix(vec3(.271,.254,.223),vec3(.366,.252,.109),rind_iron);
 fresh_matrix*=exp(.30*(broad.g-.5)+.145*(host_stone.b-.5)+.078*(stone_grains.r-.5)-.62*old_face);
 stone=mix(stone,fresh_matrix,intact);
 normal=normalize(mix(normal,geon,intact*.872));
 // Micritic host, with a fine sediment wash that survives in broad
 // lenses of homogeneous limestone. Map in world space, not screen UV.
 vec3 bedding36=mat3(vec3(.77,.16,-.615),vec3(.0,.968,.25),vec3(.638,-.193,.745))*wp;
 vec3 chalk_uv36=bedding36+vec3(.052,.026,.039)*sin(4.23*bedding36.zxy+.92*wall_domain.gbr);
 vec4 chalk36=textureLod(inclusions_field,chalk_uv36*vec3(.83,1.56,.99)+vec3(.41,.36,.17),0.);
 vec4 speck36=textureLod(inclusions_field,chalk_uv36.yzx*vec3(4.56,3.26,2.42)+vec3(.05,.19,.38),0.);
 float lens36=.039+.37*wall_domain.g+.27*chalk36.a+.18*host_stone.r+.11*chalk36.b+.07*speck36.g;
 float lamination36=smoothstep(.434,.566,lens36);
 float plaster36=host_weight*(1.-.55*dark_coat)*(1.-.35*pocket);
 // A patch of open calcareous fabric abrades more readily. Adjacent
 // bright, slower-dissolving fins remain exposed between the channels.
 float patches36=.28*chalk36.g+.24*wall_domain.g+.21*host_stone.b+.14*speck36.a+.13*stone_grains.g;
 float coral36=1.-smoothstep(.312,.49,patches36);
 // On broad convexities the sediment and oxide have been removed
 // together. Keep recesses independent of incidence or viewing angles.
 float scab36=plaster36*coral36*(1.-smoothstep(.46,.74,lens36));
 vec4 support43;
 vec2 site41=bank_conditions(wp,support43);
 float reach41=site41.r+.14*(wall_domain.g-.5)+.093*(chalk36.a-.5);
 float lee41=site41.g+.13*(wall_domain.b-.5);
 float broad41=smoothstep(.34,.71,reach41);
 float still41=smoothstep(.32,.88,lee41);
 // Separate thinning of a patina from removal of the host relief.
 // The harder bands retain their darker chips on a scoured ledge.
 float band41=.37*host_stone.r+.28*chalk36.g+.21*speck36.b+.14*stone_grains.r;
 float dense41=smoothstep(.36,.64,band41-.12*scab36);
 float abrasion41=host_weight*broad41*(1.-.67*pocket)*(.32+.49*dense41);
 float hardpan41=smoothstep(.47,.77,reach41+.18*(host_stone.r-.5))*host_weight*(.18+.49*dense41);
 float smooth36=plaster36*(.19+.807*lamination36);
 smooth36*=1.-.89*scab36;
 smooth36+=.65*abrasion41*(1.-smooth36);
 scab36*=1.-.86*abrasion41;
 float pore_body36=(.41+.59*lamination36)*plaster36;
 float iron36=smoothstep(.316,.669,.43*wall_domain.b+.18*chalk36.g+.26*host_stone.b+.13*broad.g);
 // The footprint of a smoothed bank follows the connected host, not
 // the direction of the lamp. A low mean vector also occurs if two
 // sides of a thin fin fall in one volume cell. Keep those edges sharp.
 vec3 orient43=support43.xyz*2.-1.;
 float confidence43=length(orient43);
 orient43/=max(confidence43,.001);
 float agree43=smoothstep(.57,.88,confidence43)*smoothstep(.63,.925,dot(n,orient43));
 float grainline43=.47*wall_domain.g+.37*chalk36.a+.16*chalk36.b;
 float channel43=.72*support43.a+.19*site41.x-.032*site41.y+.071+.57*(grainline43-.5);
 float wear43=host_weight*(1.-smoothstep(.035,.33,blanket))*smoothstep(.524,.889,channel43);
 float caught43=smoothstep(.29,.885,pocket);
 float satin43=wear43*(.948-.554*caught43)*(.74+.26*agree43);
 // Broad, dense banks resist dissolution. Even the oldest patches
 // retain occluded chips on either side of a hard vein.
 float marbling43=smoothstep(.491,.692,.53*chalk36.g+.33*wall_domain.b+.14*speck36.a);
 satin43*=1.-.53*marbling43;
 // Thin, dark mineral varnish on chalk over a coherent backing.
 // It lines the sheltered sides of broad ribs, away from the sharp
 // cuts at the top and bottom of the deposit.
 float back43=1.-smoothstep(.29,.716,site41.x-.17*site41.y);
 float patina43=smoothstep(.465,.702,.78*support43.a+.22*grainline43+.245*(wall_domain.b-.5));
 float lacquer43=back43*patina43*host_weight*(1.-smoothstep(.08,.46,blanket));
 lacquer43*=smoothstep(.39,.82,confidence43)*(.71+.29*agree43)*(1.-.67*caught43);
 // A continuous hard ground remains between distinct varnished pockets.
 // Soft metal-rich seams either survive the wash or leave a bare chip.
 float front43=.51*chalk36.g+.31*wall_domain.b+.18*host_stone.r;
 float resistant43=smoothstep(.534,.715,front43);
 lacquer43=smoothstep(.36,.88,lacquer43-.39*resistant43);
 // Fragments of the harder stratum break through a locally thin
 // deposit. Re-use the surface's three-dimensional inclusion field.
 float exhumed43=.35*speck36.b+.26*stone_grains.r+.26*speck36.g+.13*chalk36.b;
 float chip43=smoothstep(.48,.647,exhumed43)*(.52+.48*resistant43);
 lacquer43*=1.-.92*chip43;
 satin43*=(1.-.28*resistant43)*(1.-.91*chip43);
 // A porous shelf keeps its speckled cross section when abraded.
 // The sheltered film carries through where the substrate is dense.
 float open43=smoothstep(.245,.67,.67*coral36+.49*scab36+.21*speck36.r);
 satin43*=.77-.43*open43;
 lacquer43*=1.-.61*open43;
 satin43=mix(satin43,.916,lacquer43);
 // Two intergrown fabrics. Large provinces are shared by neighbouring
 // pockets, with a second cut on a sub-centimetre scale at the contact.
 // These fields control the incidence of holes before tracing the rays.
 vec3 zone45=bedding36+.037*sin(bedding36.zxy*vec3(3.8,5.4,6.1)+vec3(.7,-.8,1.7));
 vec3 coord45=zone45*vec3(.868,1.039,.838);
 float mip45=clamp(log2(max(.08,footprint_m*191.)),.0,7.);
 vec4 province45=textureLod(front45,coord45,mip45);
 vec3 broken45=grain_axes*wp;
 vec3 channel45=broken45.zxy*vec3(4.36,4.81,4.093)+.079*sin(18.7*broken45.yzx);
 float scale45=clamp(log2(max(.08,footprint_m*909.)),.0,7.);
 vec4 rock45=textureLod(front45,channel45,scale45);
 float flux45=.798*province45.r+.202*wall_domain.b+.057*(host_stone.g-.5)
             +.086*(site41.g-site41.r)-.162*(support43.a-.43);
 float banks45=host_weight*(1.-smoothstep(.03,.30,blanket));
 float wear45=(1.-smoothstep(.222,.524,flux45+.042*(province45.b-.5)))*banks45;
 wear45*=(.733+.159*agree43)*(1.-.42*caught43);
 float dense45=smoothstep(.49,.77,flux45+.139*(province45.b-.5));
 float islet45=smoothstep(.388,.757,.48*province45.b+.245*province45.a+.275*rock45.r);
 float lace45=dense45*islet45;
 // Keep some carbonate between the veins, even inside a porous colony.
 float laceEdge45=clamp(.42*rock45.b+.258*rock45.a+.221*province45.g+.236*rock45.g,0.,1.);
 float pock45=lace45*smoothstep(.348,.661,laceEdge45);
 satin43=mix(satin43,.895,.832*wear45);
 smooth36=mix(smooth36,.925,.785*wear45);
 scab36*=1.-.966*wear45;
 vec3 shell43=mix(vec3(.226,.213,.199),vec3(.317,.245,.173),iron36);
 shell43*=exp(.218*(chalk36.r-.5)+.182*(wall_domain.g-.5)+.101*(host_stone.b-.5)-.36*old_face);
 // Preserve the lower reflectance of the layer and its warmer seams.
 vec3 ferric43=mix(vec3(.123,.137,.139),vec3(.211,.153,.075),.72*iron36+.28*marbling43);
 shell43=mix(shell43,ferric43*exp(.245*(wall_domain.g-.5)+.153*(chalk36.a-.5)),lacquer43);
 smooth36+=(1.-smooth36)*satin43*.74;
 scab36*=1.-.45*satin43;
 vec3 carbonate36=mix(vec3(.182,.183,.173),vec3(.293,.209,.094),iron36)
                 *exp(.39*(chalk36.r-.5)+.20*(host_stone.b-.5)+.08*(speck36.r-.5)-.38*old_face);
 vec3 ground41=mix(vec3(.305,.282,.239),vec3(.436,.346,.259),.43*iron36+.33*chalk36.g);
 ground41*=exp(.39*(chalk36.r-.5)+.23*(wall_domain.g-.5)-.33*old_face);
 carbonate36=mix(carbonate36,ground41,.94*abrasion41);
 carbonate36=mix(carbonate36,shell43,satin43);
 stone=mix(stone,carbonate36,smooth36*.943);
 normal=normalize(mix(normal,geon,smooth36*.965));
 float scan_polish=0.;
 float exposure_zone=.45*compactness+.26*washout+.19*scoured+.10*facies.g;
 float scan_presence=host_weight*(.325+.674*smoothstep(.215,.58,exposure_zone+.124*(stone_grains.g-.5)));
 scan_presence*=(1.-.52*dark_coat)*(1.-.29*pocket)*(1.-smoothstep(.16,.57,blanket));
 scan_presence*=(1.-.978*intact)*(1.-.91*smooth36);
 if(scan_presence>.012){
  // Offset each material column at a different rate. The derivative
  // off the diagonal is at most .221, so this map cannot fold back.
  vec3 axial=grain_axes*wp;
  vec3 cycles=axial.yzx*vec3(1.83,1.55,1.98)+vec3(.32,1.74,.42);
  vec3 ratios=vec3(.929,1.032,1.078)*(1./1.152);
  vec3 anchor=ratios*(axial+.111*sin(cycles));
  vec3 ripple=.111*vec3(1.83,1.55,1.98)*cos(cycles);
  mat3 grid=mat3(ratios*vec3(1.,0.,ripple.z),ratios*vec3(ripple.x,1.,0.),ratios*vec3(0.,ripple.y,1.))*grain_axes;
  vec3 oriented=normalize(cross(grid[1],grid[2])*n.x+cross(grid[2],grid[0])*n.y+cross(grid[0],grid[1])*n.z);
  // Fade a chart when the real triangle projects edge-on, even
  // where vertex interpolation gives it an apparently good normal.
  vec3 support=normalize(cross(grid*fd_x,grid*fd_y));
  vec3 projected=support*support;
  vec3 charts=oriented*oriented;
  charts=charts*charts*charts*smoothstep(vec3(.075),vec3(.30),projected)+.034*projected*projected;
  charts=max(vec3(0.),charts/dot(charts,vec3(1.))-.012);
  charts/=dot(charts,vec3(1.));

  vec3 fill_l=CAMERA_POSITION_WORLD+mat3(INV_VIEW_MATRIX)*vec3(-.37,.13,-.13)-wp;
  karren_face(anchor,n,eye,emitter-wp,fill_l,grid,charts,fd_x,fd_y,footprint_m,scan_presence,.825*(.73+.199*facies.g),
              .86*smoothstep(.184,.706,.67*iron25+.33*iron_vein+.13*(seams.b-.5))+.07*iron25,pigment,stone,normal,lip_vis,scan_polish);
 }
 float exposure_relief=(1.-.35*wash_face)*(.812+.188*open_bed)*(1.-smoothstep(.32,.72,n.y));
 float cavity_amount=solution_gain*min(1.,exposure_relief*(1.+.72*intact))*loss*(1.-smoothstep(.02,.39,blanket))
                      *smoothstep(.036,.243,facing)*(1.-smoothstep(4.65,8.62,d))
                      *(1.-smoothstep(.013,.043,footprint_m));
 cavity_amount*=(1.-.12*satin43)*(1.-.27*lacquer43);
 vec3 cavity_gain=vec3(.0,.0,1.);
 // Separate physical ray hits from the fractional area of three
 // surface populations: matrix, recessed bank and etched outer rind.
 // Both light rays should see the same short section of rock as the
 // view ray. Suppress excessive parallax on rapidly turning patches.
 vec3 section_n=normalize(mix(n,shard_normal,.25));
 float section_v=clamp(dot(section_n,eye),0.,1.);
 vec4 bank_hit=vec4(0.), etch_hit=vec4(0.);
 cavity_amount*=1.-.38*wear45;
 if(cavity_amount>.009){
  vec3 auxiliary=CAMERA_POSITION_WORLD+mat3(INV_VIEW_MATRIX)*vec3(-.37,.13,-.13)-wp;
  solution_surface(wp,section_n,eye,section_v,cavity_amount,open_bed,
                   clamp(.34+.39*iron_supply+.36*sheltered_bed,0.,1.),footprint_m,
                   emitter-wp,auxiliary,normal,stone,cavity_gain,lip_vis,bank_hit);
 }

 // The larger pockets cut deeper along connected beds. Do not apply
 // the stain of a deep opening to each of the smaller surface pits.
 float minor_bed=.43*seams.b+.25*scour25+.23*broad.r+.215*facies.g;
 float active_bank=smoothstep(.535,.658,minor_bed-.048*abs(n.y));
 // The same exposure mask affects pores and exposed oxide. Establish
 // connected beds before reducing relief on intact faces and dark crust.
 float dissolution=smoothstep(.38,.75,.36*host_stone.a+.34*discolouration+.28*open_bed+.26*(1.-matrix_hard));
 active_bank=max(active_bank,(.108+.748*dissolution)*(.78+.22*open_bed));
 active_bank*=1.-.52*pocket;
 active_bank*=1.-.46*wash_face;
 active_bank*=1.-.6*dark_coat;

 float rind_base=loss*min(1.,(.965+1.076*intact)*active_bank)*(1.-smoothstep(.008,.36,blanket))*smoothstep(.055,.26,facing)
                *(1.-smoothstep(.0024,.0066,footprint_m))*(1.-smoothstep(1.9,4.6,d));
 rind_base*=1.-.904*smooth36+.075*scab36;
 float rind_mix=rind_base*(1.-bank_hit.w*smoothstep(.0028,.021,length(bank_hit.xyz)));
 if(rind_mix>.012){
  vec3 panel=CAMERA_POSITION_WORLD+mat3(INV_VIEW_MATRIX)*vec3(-.37,.13,-.13)-wp;
  float depth_scale=(.31+.12*open_bed+.082*discolouration)*mix(.68,1.,rind_base);
  etched_rind(wp,section_n,eye,section_v,emitter-wp,panel,rind_mix,depth_scale,
              footprint_m,normal,stone,lip_vis,cavity_gain,etch_hit);
 }
 // Fine inclusions are seated on the material revealed by the view ray.
 // Filter the variation back to its local mean beyond the grain scale.
 // The irradiance of a distant source can use an average depth, but
 // fine inclusions must be filtered after sampling at the actual hits.
 vec3 area_weights=vec3((1.-bank_hit.w)*(1.-etch_hit.w),bank_hit.w*(1.-etch_hit.w),etch_hit.w);
 vec3 cavity_shift=bank_hit.xyz*area_weights.y+etch_hit.xyz*area_weights.z;
 float shell_exposure=host_weight*(1.-smoothstep(.13,.64,blanket))*(1.-.53*dark_coat);
 shell_exposure*=1.02-.956*smooth36+.34*scab36;
 float short_px=max(min(length(fd_x),length(fd_y)),.00002);
 float relief_px=mix(footprint_m,short_px,.38);
 float shell_weight=shell_exposure*smoothstep(.095,.34,section_v)*(1.-smoothstep(.0035,.0085,relief_px));
 shell_weight*=1.-.81*smoothstep(.0025,.018,dot(n,cavity_shift));
 vec3 chip_shift=vec3(0.);
 float chip_lustre=0.;
 float shell_bank=smoothstep(.19,.79,.34*open_bed+.27*wall_domain.a+.26*host_stone.g+.24*seams.r);
 if(shell_weight>.006){
  vec3 fill35=CAMERA_POSITION_WORLD+mat3(INV_VIEW_MATRIX)*vec3(-.37,.13,-.13);
  vec3 base35=wp-cavity_shift;
  shell_relief(base35,section_n,eye,emitter-base35,fill35-base35,shell_weight,
               shell_bank,rind_iron,footprint_m,normal,stone,lip_vis,cavity_gain,chip_shift,chip_lustre);
  cavity_shift+=chip_shift;
 }
 float seating=host_weight*(1.-smoothstep(.14,.75,blanket));
 seating*=1.-.92*smooth36;
 float seat_resolved=1.-smoothstep(.0016,.0062,footprint_m);
 if(seating>.001){
  vec4 seat_bed_grain=vec4(0.);
  for(int i=0;i<3;i++){
   if(area_weights[i]<=0.)continue;
   vec3 sample_pos=wp-chip_shift-(i==0?vec3(0.):(i==1?bank_hit.xyz:etch_hit.xyz));
   vec3 seat_coord=pocket_coord(matrix_coord(sample_pos));
   seat_bed_grain+=area_weights[i]*textureLod(inclusions_field,seat_coord*2.567+.008*stone_grains.bgr+vec3(.004,.004,.00078)+vec3(.47,.31,.18),0.);
  }
  float seat_edge=seat_bed_grain.r+.193*(seat_bed_grain.g-.5)+.071*(silica.r-.5);
  float seat_fleck=smoothstep(.289,.621,seat_edge);
  float seat_reach=smoothstep(.25,.71,.57*wall_domain.g+.16*discolouration+.42*host_stone.b);
  float pore_beds=smoothstep(.274,.725,.50*wall_domain.r+.44*host_stone.g+.22*wall_domain.g+.15*open_bed);
  float seat_stony=(.045+.23*pore_beds+.19*active_bank)*seat_reach;
  // The soluble bed is interleaved with dense, darker seams. Apply the
  // extinction to reflectance before either the direct or the GI pass.
  float rind_oxide=smoothstep(.314,.761,.59*wall_domain.b+.34*wall_domain.a+.34*host_stone.b+.16*discolouration);
  float grey_loss=1.16*seating*(1.-.64*bleach)*(.018+.126*rind_oxide+.14*pore_beds);
  stone*=exp(-grey_loss*vec3(.802,1.,1.19));
  float seat_stain=seating*seat_stony*mix(.053,seat_fleck,seat_resolved);
  float seat_grit=seating*seat_resolved*(seat_bed_grain.g-.52);
  stone*=exp(seat_stain*vec3(-1.41,-1.58,-1.74)+seat_grit*.39);
 }
// The 256 mm grain field has signed height in mm and dH/dX in the
// object frame. Sample the matrix on the displaced wall, not at its mouth.
 float fine_cover=min(1.,chalk_weight*(1.25+.23*washout))*(1.-smoothstep(.28,.9,blanket))*(1.-smoothstep(.0055,.010,footprint_m));
 fine_cover*=1.03-.995*smooth36+.14*scab36;
 fine_cover=clamp(fine_cover*(1.-.60*hardpan41)*(1.-.606*wear45),0.,1.);
 float grain_rough=0.;
 float cleavage=chip_lustre*.52;
 if(fine_cover>.01){
  mat3 lathe=mat3(vec3(.80,.36,.48),vec3(0.,.80,-.60),vec3(-.60,.48,.64));
  vec3 slope_sum=vec3(0.),tint_sum=vec3(0.);
  float pore_sum=0.;
  for(int hit=0;hit<3;hit++){
  if(area_weights[hit]<=0.)continue;
  vec3 voxel_pos=wp-chip_shift-(hit==0?vec3(0.):(hit==1?bank_hit.xyz:etch_hit.xyz));
  vec3 xyz_l=lathe*voxel_pos;
  // Add a low spatial frequency drift to avoid tiling with depth.
  vec3 wave_l=xyz_l.yzx*11.7;
  vec3 grain_uv=(xyz_l+.016*sin(wave_l))*3.90625;

  vec4 coarse_grain=textureLod(matrix_field,grain_uv*.561+vec3(.26,.14,.51),.0);
  vec4 detail_grain=textureLod(matrix_field,grain_uv,.0);
  vec3 coarse_rgb=(coarse_grain.rgb*255.-128.)/125.;
  vec3 detail_rgb=(detail_grain.rgb*255.-128.)/125.;
  vec3 rough_gradient=.66*coarse_rgb/max(vec3(.01),1.-abs(coarse_rgb));
  vec3 fine_gradient=.66*detail_rgb/max(vec3(.01),1.-abs(detail_rgb));
  // Pull back the height derivative through exactly the same warp as
  // the height. Both the projected sample width and the tangent normal
  // use this derivative. RGB slopes are packed for a 256 mm period.
  vec3 warp98=.1872*cos(wave_l);
  vec3 fine98=transpose(lathe)*(fine_gradient+(warp98*fine_gradient).zxy);
  float grain_pitch=directional_pitch(fine98,section_n,fd_x,fd_y,footprint_m);
  float fine_filter=1.-smoothstep(.00185,.00536,grain_pitch);
  // The coarse component covers 0.561 cycles at 0.749 height.
  vec3 coarse98=transpose(lathe)*(rough_gradient+(warp98*rough_gradient).zxy);
  vec3 dn=.42*coarse98+fine_filter*fine98;
  vec3 tangent_dn=dn-normal*dot(dn,normal);
  slope_sum+=area_weights[hit]*tangent_dn;
  float relief_mm=(coarse_grain.a*255.-128.)/32.;
  float pit_mm=(detail_grain.a*255.-128.)/32.;
  float voided=.58*smoothstep(.46,1.66,-relief_mm)+fine_filter*.95*smoothstep(.39,1.54,-pit_mm);
  float surround=clamp(.48+(.31*relief_mm+.54*fine_filter*pit_mm),0.,1.);
  float wash_mix=clamp(.86+.33*surround-.30*voided,.39,1.18);
  vec3 print_rgb=vec3(wash_mix)*exp(-voided*vec3(.06,.185,.31));
  // Fine ferruginous flecks and clean carbonate chips follow a second
  // discontinuous population in dense limestone, under the thick oxide.
  vec3 silt=grain_axes*voxel_pos;
  vec3 fissile=(silt+.023*sin(silt.zxy*10.23))*(1./.139);
  float flecks=vug_clearance(fissile);
  float chert=1.-smoothstep(.00093,.00397,footprint_m);
  float iron_fleck=smoothstep(-.84,1.67,flecks);
  float white_rim=smoothstep(-2.13,-1.26,flecks)*(1.-smoothstep(-1.27,-.44,flecks));
  float clumps=smoothstep(.184,.76,.36*wall_domain.r+.5*discolouration+.24*active_bank);
  float sharpness=chert*host_weight*(.31+.68*clumps);
  print_rgb*=mix(vec3(1.),exp(-vec3(1.34,1.73,2.02)*iron_fleck+.085*white_rim),sharpness);
  // A second mineral band cuts the original lamination. Local slopes
  // and brightness at the same 1 mm sample identify clear facets.
  mat3 twins=mat3(vec3(.36,.8,-.48),vec3(-.48,.6,.64),vec3(.8,.0,.6));
  vec3 calcite=twins*voxel_pos;

  vec3 uv=calcite*(1./.174)+vec3(.15,.68,.32);
  vec4 facets34=textureLod(matrix_field,uv,0.);
  vec3 planes34=(facets34.rgb*255.-128.)/125.;
  // Same grain heights on a shorter 174 mm crystal domain.
  vec3 slopes=transpose(twins)*((.66*256./174.)*planes34/max(vec3(.01),1.-abs(planes34)));
  float fragment_mm=(facets34.a*255.-128.)/32.;
  float crystal_pitch=directional_pitch(slopes,section_n,fd_x,fd_y,footprint_m);
  float cutoff=1.-smoothstep(.0012,.00379,crystal_pitch);
  float spark34=cutoff*(1.-.56*dark_coat);
  vec3 tangent=slopes-dot(slopes,normal)*normal;
  slope_sum+=area_weights[hit]*spark34*tangent;
  float chip=smoothstep(.046,.563,fragment_mm);
  float hole=smoothstep(.162,.898,-fragment_mm);
  print_rgb*=exp(spark34*(.315*chip-.74*hole+.06));
  cleavage+=area_weights[hit]*fine_cover*spark34*smoothstep(.122,.432,fragment_mm+.09*slopes.z);
  tint_sum+=area_weights[hit]*print_rgb;
  pore_sum+=area_weights[hit]*min(1.,voided);
  }
  normal=normalize(normal-fine_cover*slope_sum*mix(.90,1.25,scour25));
  stone*=mix(vec3(1.),tint_sum,fine_cover);
  grain_rough=fine_cover*pore_sum;
 }

 // Trace from the outer face. Larger openings occupy part of this
 // footprint and are already solved by the bank and rind rays.
 float etch_mask=1.-smoothstep(.0013,.0065,max(.0,dot(n,cavity_shift)));
 float vug_layer=loss*(1.-smoothstep(.013,.278,blanket))*smoothstep(.091,.29,facing)
                 *(.15+.85*etch_mask)*(1.-.88*bank_hit.w*smoothstep(.004,.022,length(bank_hit.xyz)))*(1.-smoothstep(.00157,.00528,footprint_m));
 // The indirect diffuse bake spans many sub-millimetre flecks.
 // Preserve their average extinction when individual mouths disappear.
 float small_mean=loss*(1.-smoothstep(.013,.278,blanket))*smoothstep(.00157,.00528,footprint_m);
 stone*=exp(-vec3(.021,.024,.026)*small_mean);
 vug_layer*=(1.-.60*lacquer43)*(1.-.14*abrasion41)*(1.-.28*satin43);
 // Larger dissolution channels remain visible after the finer
 // openings become subpixel. Only cut exposed, downward-facing rock.
 float leach57=loss*(1.-smoothstep(.012,.24,blanket))*smoothstep(.072,.32,section_v)
               *smoothstep(.015,.55,-n.y)*(1.-smoothstep(.0035,.0076,relief_px))
               *(1.-smoothstep(.0018,.0095,max(.0,dot(n,cavity_shift))));
 leach57=clamp(leach57*(1.-.36*lacquer43)*(1.-.17*abrasion41),0.,1.);
 // Resolved centimetre channels survive at an angle where the
 // sub-mm matrix is filtered. Reject filled beds and deep bank cuts.
 float open59=loss*(1.-smoothstep(.012,.24,blanket))*smoothstep(.065,.265,section_v)
             *smoothstep(-.19,.54,-n.y)*(1.-smoothstep(.0068,.014,relief_px))
             *(1.-smoothstep(.0022,.012,max(.0,dot(n,cavity_shift))));
 open59=clamp(open59*(1.-.48*lacquer43)*(1.-.22*abrasion41),0.,1.);
 vec4 throat59=vec4(1.,1.,1.,0.);
 if(max(max(vug_layer,leach57),open59)>.01){
  vec3 secondary=CAMERA_POSITION_WORLD+mat3(INV_VIEW_MATRIX)*vec3(-.37,.13,-.13)-wp;
  float permeability=clamp(.31*active_bank+.18*open_bed+.24*discolouration+
                           .31*wall_domain.g+.26*host_stone.b-.10*n.y,0.,1.);
  float neck_mm=mix(1.42,-.71,smoothstep(.205,.842,permeability+.067*pore_body36));
  neck_mm+=.78*lacquer43+.92*satin43+.62*hardpan41-.32*still41;
  neck_mm+=1.175*wear45+.98-.811*pock45;
  // An exposed, leached roof opens the narrow connections already in the
  // volume. A polished face, a floor or a sediment cap keeps its old neck.
  float exposed56=(1.-smoothstep(.01,.26,blanket))*smoothstep(.05,.75,-n.y)
                  *smoothstep(.28,.72,.48*chalk36.g+.33*host_stone.b+.29*open_bed+.22*still41);
  neck_mm=mix(neck_mm,min(neck_mm,.29-.81*pock45+.38*wear45),.92*exposed56);
  vug_layer=mix(vug_layer,min(1.,vug_layer*1.88),.87*exposed56);
  float neck57=-1.16+.61*wear45+.41*hardpan41+.19*satin43-.38*lace45+.22*(1.-exposed56);
  float neck59=-1.52+.46*wear45+.33*hardpan41+.13*satin43-.42*lace45+.26*(1.-exposed56);
  // The most exposed calcite on the roof dissolves along the existing
  // channels. Reduce each radius threshold in that channel's local units.
  float etch66=exposed56*(1.-.72*wear45)*(1.-.56*lacquer43);
  neck_mm-=.28*etch66;
  neck57-=.44*etch66;
  neck59-=.12*etch66;
  // In dense beds, a persistent calcite rind bridges the wider throats.
  // A lace of connected pores still erodes at the exposed rate.
  float closed69=etch66*(1.-smoothstep(.14,.67,lace45));
  neck59+=.59*closed69;
  neck57+=.39*closed69;
  microvug(wp-chip_shift,section_n,eye,emitter-wp+chip_shift,secondary+chip_shift,
           vug_layer,neck_mm,footprint_m,vec2(leach57,neck57),vec2(open59,neck59),throat59,
           normal,stone,lip_vis,cavity_gain,cavity_shift);
 }
 vec3 wall_normal59=normal;
 float cup_cover36=plaster36*(1.-smoothstep(.03,.43,blanket))*
                   smoothstep(.109,.36,section_v)*(1.-smoothstep(.0038,.0096,footprint_m));
 cup_cover36*=1.-smoothstep(.0054,.023,length(cavity_shift));
 cup_cover36*=(1.-.15*lacquer43)*(1.-.107*hardpan41)*(1.-.11*satin43);
 vec3 split48=vec3(.0);
 vec2 facet48=vec2(1.);
 float stain_depth48=smoothstep(.001,.009,dot(cavity_shift,n));
 if(cup_cover36>.008){
  float cutoff36=mix(2.86,-.27,smoothstep(.31,.70,.45*chalk36.b+.24*host_stone.g+.17*open_bed+.17*speck36.g));
  cutoff36+=1.37*lacquer43+.86*satin43+1.52*abrasion41+.41*hardpan41-1.28*still41;
   cutoff36+=1.19*wear45+.107-1.94*lace45-.548*pock45;
   vec3 site36=wp-cavity_shift;
  vec3 other36=CAMERA_POSITION_WORLD+mat3(INV_VIEW_MATRIX)*vec3(-.37,.13,-.13);
  cleavage+=.72*cup_exchange(site36,section_n,eye,emitter-site36,other36-site36,footprint_m,cutoff36,cup_cover36,stone,normal,cavity_shift,lip_vis,cavity_gain,n,stain_depth48,split48,facet48);
 }

 NORMAL=normalize((VIEW_MATRIX*vec4(normal,0.)).xyz);
 // The centimetre and arm-length horizons are separate. The same
 // attenuator also anchors loose scree to the fine sediment underneath.
 cleavage=min(cleavage,1.);
 float contact=smoothstep(.11,.97,horizon.r);
 float hollow=smoothstep(.03,.78,horizon.g);
 float occ=mix(.34,1.,contact)*mix(.58,1.,hollow);
 // The ray-traced pupil already resolves longer shadowing. The
 // centimetre-scale pores and unresolved bank coverage remain.
 float pore85=mix(ao,clamp(ao*mix(.34,1.,contact),.034,1.),.89);
 ao=mix(ao,clamp(ao*occ,.034,1.),.89);
 stone*=mix(vec3(.87,.88,.89),vec3(1.08,1.043,.973),rainshadow);
 // Split faces keep a subtle scan tint outside the main exposed patch.
 stone*=mix(vec3(1.),clamp(pigment,vec3(.64),vec3(1.36)),.19*loss*(1.-patina));

 // An oxide skin survives in sheltered beds. Its growth front tracks
 // sheltered pockets and the mineral layer in object coordinates.
 // A thin translucent stained band lies outside denser oxide.
 // Projected pore depth here is an estimate on the local wall plane.
 float sheltered_depth=max(.0,dot(cavity_shift,n));
 float bed_recess=smoothstep(.001,.009,sheltered_depth);
 float mouth43=max(bed_recess,1.-smoothstep(.22,.91,cavity_gain.z));
 // Insoluble micrite survives between fractures. Keep the colour
 // of its dolomitic matrix locally coherent, even at the rim.
 float micrite46=smoothstep(.307,.593,.57*province45.r+.35*chalk36.r+.188*wall_domain.g
                 -.124*(site41.y-.54));
 float body46=(1.-micrite46)*banks45*(1.-.91*mouth43);
 float spared46=smoothstep(.541,.692,.55*province45.b+.34*host_stone.g+.16*wall_domain.g);
 body46=max(body46,.912*spared46*banks45*(1.-.97*mouth43));
 float crust_level=.71*mantle_depth+.29*reservoir+.236*(wall_domain.b-.5)
                    +.134*(host_stone.a-.5)+.129*(stone_grains.g-.5)
                    -.07*n.y+.056*(wall_domain.r-.5)+.041*pocket+.082*(1.-contact)+.034*(1.-hollow);
 // V58. The wet cement spreads over several adjacent grains. Integrate
 // the pigment front over both this interval and the projected pixel.
 float crust_blur=clamp(length(vec2(.68*fwidth(crust_level),.021)),.021,.117);
 float protected_soffit=smoothstep(.34,.94,-n.y+.17*(1.-hollow)+.25*pocket);
 float crust_edge=crust_level-.923+.118*protected_soffit+.023*bed_recess+.065*grain_rough;
 crust_edge+=-.048*satin43+.055*still41-.142*abrasion41;
 float crust=loss*smoothstep(-crust_blur,crust_blur,crust_edge);
 float aureole=loss*smoothstep(-.094,-.009,crust_edge)*(1.-crust);
 float crust_mass=smoothstep(-.014,.087,crust_edge);
 vec3 cortex=mix(vec3(.072,.046,.023),vec3(.0112,.0109,.0092),crust_mass);
 cortex*=.55+1.24*stone_grains.r+.396*(finescale-.5);
 float adhesion=smoothstep(.0,.795,-n.y+.63*pocket+.34*bed_recess+.243*grain_rough+.155*(1.-contact));
 float exposed_lime=mix(.76,.118,adhesion)*(1.-.76*protected_soffit);
 float uncovered=.144*(1.-crust_mass)+exposed_lime;
 stone*=exp(-aureole*vec3(.102,.245,.491));
 stone=mix(stone,cortex,crust*(1.-uncovered));
 // A darker manganese-rich coating in patches on sheltered overhangs.
 // Preserve the lighter, thin splash of bare carbonate on the receding edge.
 float field36=.49*wall_domain.b+.375*chalk36.g+.15*speck36.g+.135*stone_grains.g
                  -.092*n.y+.16*scab36+.08*stain_depth48-.054*lamination36;
 field36+=-.038*satin43+.045*still41-.137*abrasion41;
 float radius36=clamp(length(vec2(.74*fwidth(field36),.030)),.030,.132);
 float oxide36=plaster36*smoothstep(.853-radius36,.861+radius36,field36);
 float rind36=plaster36*smoothstep(.771,.842,field36)*(1.-oxide36);
 float edge36=plaster36*smoothstep(.740,.798,field36)*(1.-smoothstep(.802,.854,field36));
 vec3 rust36=vec3(.018,.014,.009)*(.53+1.14*speck36.r+.39*chalk36.a+.19*stone_grains.g);
 float gap39=smoothstep(.35,.7,.55*speck36.r+.28*stone_grains.g+.17*chalk36.g);
 stone*=exp(-vec3(.316,.53,.86)*rind36+vec3(.30,.35,.42)*edge36*(.45+.55*gap39));
 stone=mix(stone,rust36,.97*oxide36);
 // V37. Dark mineral films at different stages of leaching. Attach
 // their boundaries to the rock, including the small parallax of a pit.
 vec3 plane37=wp-cavity_shift;
 mat3 fold37=mat3(vec3(.8,.0,.6),vec3(.36,.80,-.48),vec3(-.48,.60,.64));
 vec3 y37=fold37*plane37;
 vec3 bed37=y37+vec3(.044,.074,.036)*sin(y37.zxy*vec3(6.9,3.7,5.3)+cluster.brg*.84)
                +.024*(host_stone.gba-.5);
 vec3 macro37=bed37*vec3(.476,.839,.68);
 vec3 seam37=bed37.zxy*vec3(1.349,1.73,2.04)+.021*(speck36.brg-.5);
 float deposit37=textureLod(growth,macro37,0.).r;
 float fleck37=textureLod(growth,seam37,0.).r;
 float cave37=textureLod(growth,vec3(.169,.153,.135)*y37.yzx+vec3(.23,.75,.42),0.).r;
 // A broader deposit survives on the undersides. The ochre halo
 // follows the weathering front where pale lime is exposed.
 float down37=smoothstep(-.21,.81,-n.y+.09*stain_depth48+.19*(1.-contact));
 float side37=.09*(1.-smoothstep(.01,.33,blanket));
 float thick37=.678*(deposit37-.50)+.274*(fleck37-.5)+.275*(cave37-.49)
                 +.11*(mantle_depth-.54)+.129*(wall_domain.b-.5)+.091*(stone_grains.g-.5)
                 +.051*(discolouration-.5)+.084*stain_depth48-.11*lamination36
                 +.151*down37+side37-.375;
 
 float substance37=loss*(1.-smoothstep(.014,.227,blanket))*(1.-smoothstep(.24,.89,n.y));
 // Patchy shelter on pendant beds. Two weakly folded layers bind
 // neighbouring pits into a common deposit. Sample the broad front
 // before view-dependent parallax, only shift the eroded margin.
 vec3 fold39=fold37*wp;
 vec3 flow39=fold39+vec3(.14,.075,.095)*sin(fold39.zxy*vec3(2.4,3.3,2.8)+cluster.brg*.37);
 float basin39=textureLod(growth,flow39*vec3(.189,.314,.212)+vec3(.63,.47,.04),0.).r;
 float pool39=.52*basin39+.29*cave37+.19*wall_domain.b;
 float pendant39=smoothstep(.06,.88,-n.y+.24*(1.-hollow)+.08*pocket);
 float sheltered39=pool39+.145*pendant39+.092*(1.-contact)+.10*(deposit37-.5)
                   +.056*(fleck37-.5)+.038*(host_stone.g-.5)-.037*lamination36;
 sheltered39+=.077*still41-.047*abrasion41;
 thick37+=.104*still41-.076*abrasion41;
 // Measure the receiving bed over the connected wall before cutting
 // its mineral boundary. A projecting grain cannot expose the whole
 // sheltered bank. The section frame still governs individual pits.
 vec3 bank48=normalize(mix(n,orient43,.75*agree43));
 float roof48=smoothstep(-.27,.73,-bank48.y+.17*(1.-hollow));
 vec3 site48=fold37*wp;
 vec3 lobes48=site48.zxy*vec3(.63,.56,.65)+.032*sin(6.1*site48.yzx+vec3(.0,2.,4.));
 vec4 host48=textureLod(front45,lobes48,clamp(log2(max(.1,footprint_m*126.)),0.,7.));
 // Mineral nucleation, washout by the current, and displacement of
 // the interface by resistant grains. Millimetre inclusions modulate
 // the margin. Their absence cannot perforate an intact deposit.
 float rind48=.54*(host48.b-.47)+.23*(host48.g-.20)+.22*(host48.r-.49)
             +.14*(province45.b-.47)+.073*(rock45.b-.47)+.059*(host48.a-.47);
 float feed48=.14*(pool39-.5)+.101*roof48+.052*still41-.072*abrasion41
             +.053*(1.-contact)+.039*stain_depth48-.034*lamination36;
 // Retain isolated calcite faces on current-washed shoulders. Where
 // the host already supports a thin film, nuclei merge at a lower
 // concentration. Avoid seeding a second set of spots on bare rock.
 float colony48=smoothstep(-.208,.058,max(thick37,.74*(sheltered39-.77)));
 float edge48=rind48+feed48-.480+.077*colony48-.056*(1.-colony48);
 edge48+=.050*(chalk36.a-.5)+.096*(province45.r-.48);
 float mantle39=smoothstep(.54,.723,sheltered39);
 float off39=smoothstep(.41,.60,.42*basin39+.41*deposit37+.17*host_stone.b);
 vec3 warm39=mix(vec3(.964,1.012,1.054),vec3(1.101,1.055,.868),off39);
 stone*=mix(vec3(1.),warm39*exp(-vec3(.0,.024,.047)*mantle39),substance37);
 // Thin breaks merge into one dark deposit under the same roof.
 float shelf39=(sheltered39-.712)*3.05;
 float drainage46=.64*province45.g+.36*province45.b;
 thick37+=.021+.096*smoothstep(.43,.685,drainage46)-.032*body46;
 // Broad, quiet nuclei coalesce with the fine carbonate islands.
 // Use the support normal for the roof band and a continuous SDF
 // union, so that neighbouring patches do not have a hard overlap.
 shelf39+=.33*(roof48-pendant39)+.134*(host48.b-.47)-.061;
 // The coarser support and the variable supply round the exposed
 // margin of the coating. Sub-centimetre chips remain at its edge.
 float supply48=.49*(host48.b-.47)+.34*(host48.r-.49)+.17*(province45.a-.48);
 float shape48=.206*supply48+.074*(roof48-down37);
 float vein48=max(thick37-.027+shape48,min(.155,shelf39+.92*shape48));
 float join48=max(.0,.085-abs(vein48-edge48));
 thick37=max(vein48,edge48)+join48*join48/.34-(.013+.029*lacquer43)*satin43;
 // The dissolved supply is a boundary condition. Accretions grow
 // from compact nuclei in the host, rather than filling an entire
 // fracture wherever the slope crosses the shelter threshold.
 vec3 substrate49=site48*vec3(.658,.639,.682)+.011*sin(8.4*site48.zxy)
                   +.012*(host48.brg-.45);
 float diameter49=clamp(log2(max(.1,footprint_m*127.)),.0,7.);
 float rim49=12.*(textureLod(nuclei49,substrate49,diameter49).r-.5);
 float supply49=thick37+.033*(roof48-down37);
 // Nuclei without a source of mineral cannot build unlimited
 // thickness. Conversely, a dense sheltered bank can span several
 // nearby growth centres. Fracture chips and exposed grains erode
 // the outer rim first and leave the buried interior intact.
 float substrate_gain49=smoothstep(-.164,.042,supply49);
 float radius49=max(.0,rim49);
 float growth49=min(.136,radius49*.039)*(.37+.63*substrate_gain49);
 float scour49=.032*min(.0,rim49)*(1.-.46*smoothstep(.018,.152,supply49));
 float ravel49=.048*(rock45.a-.48)+.076*(stone_grains.r-.47)+.046*(chalk36.g-.5);
 float lobe49=.554*supply49+growth49+scour49+.019
             +ravel49*(1.-smoothstep(.033,.135,supply49))
             +.027*(roof48-.47)+.026*(stain_depth48-.19);
 thick37=mix(supply49,lobe49,.912*(1.-smoothstep(.011,.036,footprint_m)));
 // V58. The surveyed carbonate relief (A) shares the normal and
 // hemispherical visibility maps. High ridges lose the thin deposit
 // first. Grain-scale shelter allows small inclusions to persist.
 float ridge58=clamp(3.18*(tilted.g-.50)+1.17*(tilted.r-.854),-.89,.89);
 float rind58=(1.-smoothstep(.006,.016,footprint_m))*substance37;
 float erosion58=(.049*ridge58+.024*(rock45.r-.489))*rind58;
 thick37-=erosion58*(.46+.54*smoothstep(-.064,.105,thick37));
 // In a sheltered patch the suspended precipitate penetrates more
 // than one grain before sealing a bank. Fold the transition width
 // into the pixel footprint rather than drawing a contour at the lip.
 float mix_depth59=.024+.019*smoothstep(.19,.83,stain_depth48+.29*(1.-contact)+.22*still41);
 float grade37=clamp(length(vec2(.77*fwidth(thick37),mix_depth59)),.024,.179);
 // A washed bank carries only a thin stain across its exposed faces.
 // Deep colonies can still build a sealing layer. Source varies over
 // a host bed, not with the individual high-frequency normal.
 float rinse69=(1.-smoothstep(.05,.48,blanket))*smoothstep(-.21,.67,-mix(n.y,bank48.y,.73));
 float feed69=smoothstep(.29,.70,.51*province45.a+.49*wall_domain.b);
 // Sheltered pockets retain a mineral film even on a down-facing bank.
 // Combine the parent vein and the support at the scan scale. None of
 // these terms depend on the view direction or the current lamp.
 float depth72; float contact73; float tides71=washZone71(wp,depth72,contact73);
 float trap71=smoothstep(.31,.71,.50*sheltered39+.38*feed69+
                 .31*(1.-contact)+.20*bed_recess-.13*ridge58*rind58);
 float clean71=rinse69*(1.-.91*trap71);
 float cut69=mix(rinse69*(.135-.117*feed69),clean71*(.109-.091*feed69),tides71);
 thick37-=cut69;
 grade37+=rinse69*.036;
 float film37=substance37*smoothstep(-grade37,grade37+.009,thick37);
 float coat37=clamp(.58*thick37+.61*deposit37+.29*fleck37+.12*wash,.0,1.);
 float ring37=substance37*smoothstep(-.103-grade37,-.032,thick37)*(1.-smoothstep(-.027,.006+grade37,thick37));
 float lime37=substance37*smoothstep(-.068-grade37,-.023,thick37)*(1.-smoothstep(-.021,.001+grade37,thick37));
 float stain37=substance37*smoothstep(-.194,-.009,thick37);
 vec3 vein37=mix(vec3(.0162,.0138,.0109),vec3(.0064,.0081,.0094),smoothstep(.532,.823,coat37));
 vec3 dirty37=vein37*(.59+.67*chalk36.r+.42*stone_grains.r+.16*speck36.g);
 // A thick layer buries fine grains and their normals. Preserve
 // individual lips, self-shadowed recesses and indirect returns.
 float core48=smoothstep(.007,.084+grade37,thick37);
 vec3 clay48=mix(vec3(.021,.016,.011),vec3(.0101,.0109,.0099),
                 smoothstep(.32,.77,.54*host48.r+.46*basin39));
 dirty37=mix(dirty37,clay48*(.87+.23*host48.b+.07*chalk36.g),.82*core48);
 // Use the pre-stain reflectance as backing. Eroded edges recover
 // pieces of bare rock without painting a bright contour around every pit.
 float salt39=smoothstep(.23,.79,.45*host_stone.g+.35*stone_grains.b+.20*fleck37);
 float leaf39=clamp(.27+.48*salt39+.22*chalk36.a-.16*scab36,.05,1.);
 float chip39=smoothstep(.39,.66,.46*speck36.b+.35*host_stone.r+.19*chalk36.g);
 float exposed38=(.15+.85*chip39)*mix(.36,1.,leaf39);
 float core37=smoothstep(.002,.078+grade37,thick37);
 float diffuse37=smoothstep(.36,.68,cave37-.087*down37+.14*(chalk36.r-.5));
 vec3 ivory37=mix(vec3(.977,.991,1.041),vec3(.927,.997,1.193),diffuse37);
 float chalk_area37=smoothstep(.24,.716,.56*lamination36+.334*diffuse37+.24*host_stone.g-.17*down37);
 stone*=mix(vec3(1.),ivory37,substance37*chalk_area37*(1.-.8*stain37));
 // On unworn bands a warm stain survives at the contact with
 // the coating. Use the same support as its thickness and chip mask.
 // A narrow ferruginous lamina breaks through the pale, more
 // compact matrix. Its pigment follows the same grains as scour.
 float seam41=.36*chalk36.b+.29*wall_domain.g+.24*host_stone.r+.11*speck36.b;
 float rag41=.63*speck36.g+.37*stone_grains.b;
 float fleck41=smoothstep(.442,.603,seam41+.32*(rag41-.5)*(1.-.86*satin43));
 float mineral41=(.355+.80*abrasion41)*substance37*(1.-.72*satin43);
 vec3 tint41=mix(vec3(.89,1.035,1.216),vec3(1.33,.964,.484),fleck41);
 stone*=mix(vec3(1.),tint41,min(1.,mineral41));
 // Fragments embedded in the host, carried away in patches rather
 // than uniformly stippled. Vein and oxidised cortex share a boundary.
 // Filter at the footprint of the smaller features before minification.
 vec3 contact41=chalk_uv36.zxy*vec3(4.49,5.88,8.55)+vec3(.47,.14,.65);
 vec4 fracture41=textureLod(inclusions_field,contact41+.006*speck36.abg,0.);
 float bit41=.66*fracture41.g+.29*fracture41.a+.05*speck36.b;
 float seam_width41=.056+min(.19,footprint_m*46.);
 float grit41=smoothstep(.65-seam_width41,.65+seam_width41,bit41);
 float chip41=smoothstep(.81-seam_width41,.81+seam_width41,bit41);
 float metal41=smoothstep(.23,.57,.36*chalk36.g+.36*host_stone.b+.28*stone_grains.a);
 float outcrop41=substance37*(.25+.75*broad41)*(.19+.81*metal41);
 outcrop41*=1.-.32*satin43;
 outcrop41*=1.-smoothstep(.0015,.0051,footprint_m);
 // Iron in a thin shell absorbs more blue. Occasional dark cores
 // persist beneath a pale matrix; no white edge term.
 vec3 tau41=vec3(.074,.357,.981)*grit41+vec3(.98,.87,.719)*chip41;
 stone*=exp(outcrop41*(vec3(.021,.052,.114)-tau41));
 float ferric41=smoothstep(.32,.69,.41*deposit37+.33*chalk36.g+.26*host_stone.a);
 float umber41=substance37*still41*(1.-.90*film37);
 stone*=exp(umber41*ferric41*vec3(.088,-.106,-.339));
 // A thin rind persists around old chips where daylight and
 // mechanical scouring are weak. Work on the substrate so the mud
 // and the dark layer can obscure it from either lamp.
 float rind41=substance37*(1.-.78*broad41)*(.27+.73*still41);
 float salt41=smoothstep(.37,.627,.41*wall_domain.g+.33*stone_grains.g+.26*speck36.b);
 stone*=exp(rind41*(salt41-.39)*vec3(.42,.054,-.77));
 stone=mix(stone,shell43,(.271+.458*lacquer43)*satin43*(1.-mouth43)*(1.-crust)*(1.-.94*film37));
 // Dissolution exposes discrete hard grains in fields of fine micrite.
 // A ray that hits a surviving chip still sees its original mineral hue.
 float pin43=smoothstep(.544-seam_width41*.48,.58+seam_width41*.48,bit41);
 stone*=exp((vec3(.088,.174,.308)-pin43*vec3(.226,.433,.822))*satin43*(1.-bed_recess)*(.33+.62*seam41)*(1.-.64*lacquer43)*(1.-smoothstep(.0025,.007,footprint_m)));
 // The pale islands and the dark margins share a cut in the same
 // volumetric rock. A surviving plate leaves a broken, ferric fringe.
 // Use the uncoated backing so existing deposits can bury both sides.
 float shelf44=.56*chalk36.b+.24*wall_domain.a+.20*host_stone.b;
 float rich44=smoothstep(.299,.676,shelf44+.21*(site41.r-.48));
 float parted44=smoothstep(.397,.659,.44*chalk36.r+.39*speck36.g+.17*host_stone.g+.17*(rich44-.5));
 // The coarser fabric can protect a whole band across multiple chips.
 float fold44=.61*chalk36.g+.28*speck36.b+.11*stone_grains.b;
 float cover44=smoothstep(.348,.601,.69*fold44+.31*shelf44);
 float reserve44=(.64+.36*rich44)*mix(.051,1.,smoothstep(.30,.731,.56*cover44+.44*parted44));
 float avail44=substance37*(1.-.83*film37)*(1.-.96*bed_recess)*(1.-.87*crust);
 float chip44=avail44*reserve44*(1.-.84*lacquer43)*(.94-.84*smoothstep(.26,.83,satin43));
 chip44=mix(chip44,min(.98,avail44*(.407+.65*rich44)),.66*lace45)*(1.-.456*wear45);
 float thick44=1.43+1.69*rich44;
 vec3 centre44=wp-cavity_shift;
 vec3 side44=CAMERA_POSITION_WORLD+mat3(INV_VIEW_MATRIX)*vec3(-.37,.13,-.13);
 vec4 phase44;vec3 facet44;vec2 film_gate44;
 carbonate44(centre44,n,eye,grain_axes,emitter-centre44,side44-centre44,chip44,dense41,
  thick44,footprint_m*1000.,smoothstep(.082,.34,dot(n,eye)),record_exchange,phase44,facet44,film_gate44);
 // Iron on two scales. Smaller grains are partly screened by the
 // plaster above. They carry no resolved depth at the present scale.
 vec3 micro44=grain_axes*centre44;
 vec3 subgrain44=7.35*micro44.zxy+.11*sin(17.1*micro44);
 vec4 pore44=textureLod(parting44,subgrain44,clamp(log2(max(.1,footprint_m*1500.)),.0,7.));
 float vein44=phase44.g*(.59+1.17*pore44.g)+.494*pore44.g;
 float chip_mass44=phase44.b+.28*pore44.b;
 float pit44=phase44.a;
 // Less iron in freshly exposed chalk. Clay below the fracture is
 // warmer and darker. Pigment absorbs preferentially in the blue.
 vec3 pale44=mix(vec3(.287,.269,.219),vec3(.348,.306,.211),iron36*.47);
 pale44*=exp(.27*(chalk36.r-.5)+.17*(wall_domain.g-.5)-.45*old_face);
 stone=mix(stone,pale44,chip44*(.24+.53*chip_mass44));
 vec3 density44=vec3(.29,1.74,3.82)*vein44+vec3(1.14,1.85,2.386)*pit44;
 stone*=exp(chip44*(vec3(.071,.259,.528)+.384*chip_mass44-density44));
 lip_vis*=mix(vec2(1.),film_gate44,chip44);
 // The intact carbonate is nearly uniform up to its boundary with
 // the surviving rind. Only narrow contact bands carry brown oxide.
 float glaze45=wear45*(1.-.95*mouth43)*(1.-.97*crust)*(1.-.91*oxide36);
 vec3 fresh45=mix(vec3(.181,.184,.151),vec3(.237,.213,.139),
                  smoothstep(.255,.775,.50*wall_domain.b+.50*chalk36.b));
 fresh45*=exp(.27*(province45.r-.5)+.212*(wall_domain.g-.5)+.158*(province45.b-.5)+.113*(chalk36.a-.5)+.096*(rock45.r-.5)
                +.156*(host_stone.b-.5)-.45*old_face);
 float iron45=smoothstep(.368,.766,.52*province45.g+.33*rock45.b+.26*rock45.a);
 fresh45*=exp(-vec3(.032,.198,.37)*iron45*(1.-wear45));
 float shell46=body46*(1.-.96*crust)*(1.-.92*film37)*(1.-.85*oxide36);
 float skim46=1.-(1.-.519*glaze45)*(1.-.492*shell46);
 vec3 chalk46=mix(fresh45,vec3(.267,.199,.135)*exp(.39*(host_stone.r-.5)+.26*(chalk36.g-.5)),.395*shell46);
 stone=mix(stone,chalk46,skim46);
 // The advancing dark rind follows the contact network, including
 // irregular disconnected patches between larger exposed cavities.
 float live45=banks45*(1.-.78*film37)*(1.-.82*mouth43)*(1.-.87*crust);
 float dissolved45=.418*province45.b+.367*province45.g+.152*rock45.g+.343*rock45.b+.166*rock45.a;
 float feather45=clamp(.049+.078*scale45,.05,.268);
 float oxide45=live45*dense45*smoothstep(1.046-feather45,1.108+feather45,dissolved45);
 // Keep unresolved calcite clusters and their oxide seams even on
 // broad smooth exposures. Filter the host pigment at grain scale.
 vec4 mica45=textureLod(front45,channel45.yzx*1.93+.082*sin(32.*broken45.zxy),min(7.,scale45+.835));
 float fleck45=.46*rock45.g+.28*rock45.b+.17*mica45.g+.17*mica45.b;
 float inter45=.59*(rock45.b-.46)+.32*(rock45.r-.49)+.28*(province45.b-.47)+.18*(mica45.b-.469);
 float dip45=smoothstep(.395,.873,fleck45+.151*inter45);
 float island45=smoothstep(.283,.72,.33*rock45.r+.46*province45.a+.24*chalk36.r);
 float seep45=clamp(.49*glaze45+.094*satin43+.19*chip44+.349*live45,0.,1.);
 float tooth45=seep45*(.239+1.125*island45);
 vec3 change45=vec3(.109,.161,.249)-vec3(.537,.897,1.652)*dip45
                    -vec3(.846,.976,1.214)*inter45;
 // Exposed micrite has embedded opaque fragments along the same
 // microstructure as the porous rind. Interpolate Beer absorption
 // by the projected area that remains uncoated.
 float variety46=smoothstep(.36,.61,.58*mica45.r+.42*province45.b);
 float cover46=live45*(1.-.92*bed_recess)*(.371+.571*island45)*(.506+.763*variety46);
 float crystal46=.48*mica45.a+.22*rock45.b+.30*pore44.g;
 float flecks46=smoothstep(.431,.73,crystal46+.154*(rock45.a-.5));
 vec3 absorption46=vec3(.69,.92,1.24)*flecks46+.72*vec3(mica45.b-.48);
 // The polished matrix has a finer intrinsic band than the eroded
 // contact. Use its mineral inclusions and optical thickness, even at
 // the most resistant parting, with a continuous filtered transition.
 vec4 grains46=textureLod(parting44,subgrain44.yzx*.442+.011*rock45.zxy,clamp(scale45-.302,0.,7.));
 float opacity46=(.55*grains46.a+.38*grains46.r+.36*grains46.b-.293);
 vec3 dye46=clamp(vec3(1.39,1.55,1.916)*opacity46,vec3(-.41),vec3(.908));
 // A weathered surface retains fine iron oxide and occasional
 // pale inclusions even where the relief has worn smooth.
 float ochre46=smoothstep(.37,.831,.61*grains46.g+.277*rock45.g+.332*grainline43);
 float warm46=smoothstep(.27,.66,.48*wall_domain.b+.29*province45.b+.39*grains46.r);
 vec3 film46=vec3(.070,.005,-.071)*warm46+vec3(.018,-.015,-.183)*ochre46;
 stone*=exp(live45*(film46-dye46*(.258+.862*skim46)*(1.-.735*spared46)));
 stone*=exp(tooth45*(1.-.342*shell46)*(1.-.49*spared46)*change45+cover46*(1.-.465*shell46)*(1.-.73*spared46)*(vec3(.177,.139,.151)-absorption46));
 float olive45=smoothstep(.32,.68,.52*wall_domain.r+.48*province45.a);
 vec3 dark45=mix(vec3(.025,.016,.008),vec3(.009,.010,.008),olive45);
 dark45*=exp(.93*(rock45.a-.48)+.238*(province45.a-.48));
 stone=mix(stone,dark45,.904*oxide45);
 // Iron-rich varnish in protected ceiling pores attenuates the short
 // wavelengths more strongly than open limestone. Apply before the wet
 // skin, to the substrate only. Grain and pore relief survive the stain.
 // Oxide settles across a connected bank. Preserve the orientation
 // of individual facets for Fresnel and visibility, not for deposition.
 float roof55=(1.-smoothstep(.05,.48,blanket))*smoothstep(-.21,.67,-mix(n.y,bank48.y,.73)+.12*bed_recess);
 float Fe55=smoothstep(.145,.77,.43*iron36+.23*ochre46+.21*fleck41+.28*stain_depth48+.23*warm46);
 // Inclusion R is sparse (mean .098), parting G is a vein mask
 // (mean .231). Separate their fluctuations from the mean iron load.
 float matrix58=.33*(host48.b-.469)+.22*(grains46.g-.231)
                 +.237*(stone_grains.r-.098)+.19*(chalk36.r-.098);
 float grain55=clamp(.164+matrix58,0.,1.);
 float oxide55=roof55*(.19+.81*Fe55)*(.71+.53*grain55)*(1.-.86*oxide45);
 vec3 ochre55=vec3(-.146,-.136,-1.088)*oxide55;
 float pit55=smoothstep(.16,.86,.45*(1.-contact)+.54*mouth43+.28*grain_rough);
 // Mean column of the oxidised skin and its local porosity.
 float chip55=clamp(1.54*matrix58,-.37,.61);
 float mottling55=(chip55-.39*pit55-.477)*roof55;
 stone*=exp(mottling55);
 // A dark, broken coating survives in undercuts. Its substrate is
 // the same volumetric inclusion and host bed used by the surrounding
 // wall. Gas contact and trapped deposits change the thickness, never
 // the exposure or the reflected water colour.
 vec4 lip55=bedding55(wp);
 float band55=0.;
 float wash59=.0;
 vec2 light_gate55=vec2(1.);
 vec2 inward56=vec2(.0);
 vec2 film72=vec2(0.);
 if(lip55.w>=.0){
  vec2 anchor99=vec2(wall99(wp.xz,int(lip55.w),cut55[int(lip55.w)],lip55.x),.98/286.);
  film72=fringe99(front45,wp,lip55.xy,footprint_m,anchor99);
  band55=film72.x;
  wash59=film72.y;
  vec2 inward=tangent55(wp.xz,int(lip55.w),cut55[int(lip55.w)]);
  inward56=inward;
  light_gate55.x=wet_shadow55(lip55,inward,emitter-wp,footprint_m,.0325,anchor99.x);
  light_gate55.y=wet_shadow55(lip55,inward,CAMERA_POSITION_WORLD+mat3(INV_VIEW_MATRIX)*vec3(-.37,.13,-.13)-wp,footprint_m,.034,anchor99.x);
 }
 float loading58=coat37+.25*core48*film37+.17*crust_mass*crust;
 float island55=roof55*smoothstep(.626,1.042,loading58-2.1*erosion58)*smoothstep(.22,.64,film37);
 float wet55=max(band55,island55*.91);
 // Micrite can dissolve around resistant deposits. The dark interiors
 // use the same world-space mineral field as the partially exposed rim.
 float core56=rim49+1.7*(rock45.a-.47)+.91*(host48.b-.47)+.63*(province45.b-.47);
 // Flake the exposed surface along fine fractures and etched hollows.
 core56+=1.96*(chalk36.g-.48)+1.51*(stone_grains.r-.46)+1.25*(grains46.r-.48);
 core56+=1.18*(pit55-.45)-.68*satin43-.51*abrasion41;
 float aa56=clamp(.65*fwidth(core56),.32,1.08);
 float lap56=smoothstep(3.39-aa56,4.28+aa56,core56)*roof55*(1.-smoothstep(.005,.017,footprint_m));
 wet55=max(wet55,lap56*(.32+.67*smoothstep(.15,.74,.64*pit55+.42*film37+.38*mouth43)));
 // Resolve the measured loss of open solid angle between grains
 // relative to the surrounding stone. The coarse occlusion is already
 // accounted for by the parent layer and the ray-traced cavities.
 // Retain the scan's projection, local path and mip chain throughout.
 float apertureMip58=clamp(log2(max(1.,footprint_m*533.333))+2.,2.,9.);
 vec3 hill58=vec3(textureLod(tafoni,uvw.zy,apertureMip58).b,
                  textureLod(tafoni,uvw.xz,apertureMip58).b,
                  textureLod(tafoni,uvw.xy,apertureMip58).b);
 float neighbourhood58=max(.37,dot(hill58,weights));
 float void58=clamp(1.-tilted.r/neighbourhood58,-.163,.448);
 float bank101=host_weight*(1.-smoothstep(.05,.48,blanket));
 bank101*=1.-smoothstep(.44,.89,abs(bank48.y));
 float chalk58=max(roof55,bank101)*rind58*(1.-.87*mouth43)*(1.-.83*wet55)
                *(1.-.76*oxide45)*(1.-.74*oxide36)*(1.-.71*crust);
 // Incident and outgoing paths through the granular surface layer.
 // Attenuate sheltered pores, preserving the angular light masks.
 stone*=pore_flux98(stone,neighbourhood58,void58,chalk58);
 // In recesses only, retain an oxide film where the same scan's
 // narrow openings and low bed coincide. Never coat silt or a wet
 // seam twice. Filter the substrate and aperture at the same scale.
 float pore101=smoothstep(.018,.235,void58)*smoothstep(.03,.69,-ridge58);
 float oxide101=bank101*rind58*(1.-wet55)*(1.-mouth43)*(1.-oxide45)*(1.-oxide36);
 float stain101=pore101*oxide101*(.26+.74*smoothstep(.27,.71,grains46.r));
 stone*=exp(-vec3(.76,1.04,1.43)*stain101);
 vec3 deposit55=vec3(.0091,.00607,.00254)*(.37+.76*grain55+.27*feed69);
 deposit55*=mix(vec3(1.),vec3(.81,.91,.74),lap56);
 deposit55*=exp((.49*ridge58+.38*(rock45.a-.477))*rind58);
 // A wash removes the opaque part of the film and exposes the host.
 // Carry the original fissures through the contact, including the
 // path-dependent lamp evaluations below.
 // The old varnish is removed once, in coated39 below.
 stone=mix(stone,deposit55,wet55);
 // Recrystallised micrite cements small pores in the substrate.
 // Keep large clay pockets and the actual water contact exposed.
 float fill69=mix(rinse69*(.64-.37*feed69),clean71*(.49-.27*feed69),tides71)*(1.-.93*wet55)*(1.-.73*oxide45);
 // Loss of diffuse return inside a flooded porous bank. Convert
 // reflectance to K/S and back after reducing scattering in open
 // pores. The stable root keeps black inclusions black.
 float pores71=tides71*rinse69*clamp(.224+.47*trap71+.224*pit55+.16*Fe55-.13*satin43,.0,.87);
 vec3 host71=clamp(stone,.0,.985);
 vec3 delta71=.5*(1.-host71)*(1.-host71);
 vec3 scatter71=host71*(1.-pores71);
 stone=scatter71/max(vec3(.00001),scatter71+delta71+sqrt(delta71*(delta71+2.*scatter71)));
 vec3 micrite69=mix(vec3(.181,.153,.059),vec3(.117,.091,.031),tides71)*exp(.92*matrix58+.85*(host48.b-.47)-.29*pit55);
 // Rinse leaves an iron-rich rind among the exposed calcite grains.
 // Reuse the support of the mineral bed and grain colonies. Let both
 // the matrix and the pore cement inherit their local absorption.
 float oxide71=clamp(.38*Fe55+.22*grain55+.35*feed69+.31*trap71
                   +.10*rim49+.21*(host48.r-.5)-.30*abrasion41,.0,1.);
 float film71=tides71*clean71*(1.-.95*wet55)*(1.-.67*cleavage);
 vec3 filter71=exp(-vec3(.21,.34,.79)*film71*(.34+1.68*oxide71));
 stone=mix(stone,micrite69,fill69)*filter71;
 // Absorbing mineral mantle on the pore network. The submerged
 // patina is thicker in sheltered cracks. The returning light travels
 // through the same layer in both directions, including GI.
 float flood72=tides71*clamp(.36+.37*trap71+.26*pit55+.16*bed_recess-.24*ridge58,.0,1.);
 float oxide72=0.;
 vec2 terrace72=vec2(0.);
 if(contact73>.001){
  terrace72=contact73*margin73(front45,wp,depth72,footprint_m,support43);
  float exposed72=smoothstep(.35,.69,.47*trap71+.18*pit55+.23*grain55+.32*host48.g);
  oxide72=max(oxide72,terrace72.x*exposed72);
 }
 float pool72=smoothstep(.916,1.174,.62*trap71+.19*feed69+.22*host48.r+.15*grain55+.13*pit55);
 oxide72=max(oxide72,tides71*pool72*(1.-.77*film72.y));
 float washed83=min(1.,terrace72.y/max(.0001,1.-oxide72));
 float scour72=.57*washed83*(1.-.41*pit55);
 vec3 patina72=exp(-vec3(1.37,1.51,1.63)*flood72*(1.-scour72));
 vec3 bare72=vec3(.294,.224,.112)*(.66+.62*grain55);
 stone=mix(stone*patina72,bare72,.79*scour72);
 // Residual carbonate remains in exposed pores. It contributes
 // diffuse light even in the darker, iron-rich part of the bed.
 vec3 sulphide72=deposit55*vec3(.73,.76,.79);

 // Warm inclusions in the intact waterline limestone. Narrow ribs
 // rinsed by moving water retain the clear wet surface.
 float iron74=max(roof55*.72,contact73)*(1.-.70*scour72)
             *smoothstep(.04,.76,.57*feed69+.41*host48.r+.27*grain55);
 // The two mapped columns overlap on the same intact roof.
 // Use their union. Scour exposes fresh carbonate, and the
 // dark inclusions have a separate local reflectance.
 vec3 tau94=max(-ochre55*(1.-.79*scour72),vec3(.156,.482,1.525)*iron74);
 vec3 filter74=exp(-tau94*(1.-wet55));
 stone=mix(stone*filter74,sulphide72,oxide72);
 // Only the surviving substrate is stained. Do this before
 // directional pigment transport and allow unconsolidated sediment
 // to cover it. Normal confidence limits leakage across thin shelves.
 // Attach the mineral samples to the displaced hit. A discontinuity
 // across a silhouette must not shift the mip of a whole rock face.
 float observed95=.70710678*length(vec2(length(dFdx(plane37)),length(dFdy(plane37))));
 float pitch95=mix(footprint_m,clamp(observed95,footprint_m,2.*footprint_m),max(mouth43,throat59.a));
 vec2 crust90=remnant90(front45,plane37,bank48,pitch95)*(1.-smoothstep(.05,.48,blanket));
 // Approximate the lateral spread of the carbonate return in metres.
 // Combine the pigment and pixel widths in quadrature. The neighbouring
 // pores are part of the pale bed. Do not widen an occluder or oxide.
 float lime95=roof55*(1.-wet55)*(1.-oxide72)*(1.-.81*throat59.a)*(1.-.85*film37);
 float scatter95=.0032*lime95;
 float colour95=sqrt(pitch95*pitch95+scatter95*scatter95);
 vec3 host94=mix(vec3(1.),rind91(front45,plane37,bank48,colour95),1.-smoothstep(.05,.48,blanket));
 stone*=surface94(crust90,host94);
 vec3 backing39=clamp(stone,vec3(0.),vec3(.88));
 float washed39=exposed38*(.62*lime37+.36*ring37);
 float veil39=stain37*(1.-.86*film37)*(1.-washed39);
 vec3 bare39=backing39*exp(-vec3(.041,.051,.062)*veil39);
 float flake39=mix(.0,.232,chip39)*lime37*salt39;
 bare39=mix(bare39,max(bare39,min(carbonate36*1.12,backing39*1.36)),flake39);
 // Coverage and thickness are separate. Exposed pinholes still show
 // the local face. Deposits occupy protected sites on the same rock.
 float hard39=clamp(.49*chalk36.r+.35*host_stone.b+.16*wash,.0,1.);
 float holes38=.033*smoothstep(.35,.72,hard39)*salt39*core37;
 // Absorption saturates once the mineral bed is sealed. Dense
 // accretions have their own diffuse return at the interface. The
 // buried substrate can only contribute through two transmissions.
 // Erosion breaks the opaque skin first on projecting carbonate.
 float cut58=smoothstep(.13,.67,ridge58+.53*(grains46.r-.473))*rind58;
 float sealed49=core48*film37*(1.-.31*cut58);
 float coated39=film37*mix(.703,.995,core37)*(1.-holes38*(1.-.74*core48))*(1.-.083*cut58);
 float column39=.876+.22*core37+.15*(coat37-.64)+.25*(.5-hard39)+.099*stain_depth48;
 vec3 depth39=column39*vec3(.931,.969,1.084)*(1.+.192*core48);
 vec3 opaque39=clamp(dirty37*mix(.71,1.07,hard39),vec3(.001),vec3(.085));
 vec3 matrix49=mix(vec3(.0302,.0229,.0167),vec3(.0188,.0208,.0217),
                   smoothstep(.29,.77,.58*host48.r+.42*basin39));
 // The wet clay between carbonate grains remains visible as the
 // layer thickens. Keep its diffuse albedo continuous at full cover.
 matrix49=mix(matrix49,clay48,.93);
 float seal49=smoothstep(.11,.94,sealed49);
 opaque39=mix(opaque39,matrix49*(.896+.207*host48.b+.042*(chalk36.g-.5)),seal49);
 depth39=mix(depth39,vec3(1.67,1.74,1.87)*(.96+.11*coat37),seal49);
 // Optical and geometric thickness follow the same surviving column.
 float column58=1.-.32*ridge58*rind58;
 depth39*=column58;
 opaque39*=exp((.229*ridge58-.56*void58+.31*(rock45.a-.477))*rind58);
 // Cosine-weighted hemispherical average for indirect illumination.
 // Two Gaussian nodes in the squared external cosine for both legs.
 coated39*=1.-wash59;
 opaque39=mix(opaque39,deposit55,wet55);
 opaque39=mix(opaque39*patina72*filter74,sulphide72,oxide72)*surface94(crust90,vec3(1.));
 // The iron-bearing film is a granular deposit. Exposed calcite flecks
 // occupy a small part of the projected layer, preferentially on broken
 // ridges. Mix the two reflectances before evaluating finite transmission.
 // Opaque inclusions, covered crevices and silt keep their own response.
 float grain93=smoothstep(.24,.72,.55*grains46.g+.29*rock45.g+.27*chalk36.b+.18*ridge58);
 float area93=roof55*(.17+.83*rind58)*(.013+.075*grain93)
             *(1.-.87*mouth43)*(1.-.93*oxide72)*(1.-.76*wet55);
 vec3 calcite93=clamp(fresh45*vec3(1.01,.99,1.07),vec3(.049),vec3(.305));
 opaque39=mix(opaque39,calcite93,area93);
 coated39*=1.-.91*scour72;
 vec3 under39=covered39(backing39,opaque39,depth39*1.3175);
 if(film37>.001){
  under39=.5*under39+.25*(covered39(backing39,opaque39,depth39*1.087)
                              +covered39(backing39,opaque39,depth39*1.558));
 }
 stone=mix(bare39,under39,coated39);
 // The film survives in recesses of a small weathered rind. Resolve
 // the step and the bevel at a chip with surface differentials.
 // Recover a metric gradient using the reciprocal tangent frame.
 // Quiet satin islands form where water has scoured the thin crust.
 float glaze39=substance37*smoothstep(.30,.67,.57*(1.-basin39)+.22*host_stone.g+.21*cave37);
 float face39=(.39*glaze39+.31*coated39)*(1.-.86*bed_recess)*(1.-.61*cleavage);
 // A single surviving microrelief fraction for the sealed film.
 // Sharing this fraction avoids filtering the same asperities four times.
 float crust65=(1.-.82*seal49);
 normal=normalize(mix(normal,section_n,.70*face39*crust65));
 float step37=.00078*crust90.x-.00021*crust90.y+.00084*oxide72-.00039*scour72+.00062*film37*(1.-holes38)*column58+.00044*stain37-.00023*lime37*exposed38;
 vec2 dh37=vec2(dFdx(step37),dFdy(step37));
 vec3 cellX37=cross(fd_y,geon),cellY37=cross(geon,fd_x);
 float det37=dot(fd_x,cellX37);
 vec3 ramp37=(dh37.x*cellX37+dh37.y*cellY37)*(sign(det37)/max(9.e-10,abs(det37)));
 float grazing37=smoothstep(.13,.56,dot(geon,eye));
 float resolve37=grazing37*(1.-smoothstep(.0027,.008,footprint_m));
 ramp37*=resolve37*inversesqrt(1.+5.3*dot(ramp37,ramp37));
 normal=normalize(normal+ramp37);
 // Conserve the true crease normal and the slope of resolved pits.
 vec3 bed43=normalize(mix(n,orient43,.53*agree43));
 normal=normalize(mix(normal,bed43,(.438+.412*lacquer43)*satin43*(1.-.98*mouth43)*(1.-.87*coated39))); 
 normal=normalize(normal+.78*chip44*facet44);
 // Preserve the slope of a real cavity at the edge of a worn bank.
 // Absorbing inner faces are broader than the protruding grains.
 float pooled46=max(coated39,crust_mass*crust)*smoothstep(.25,.86,film37+.27*bed_recess);
 normal=normalize(mix(normal,bed43,.518*crust65*pooled46*(1.-bed_recess)));
 float lamina48=coated39*core48*(1.-mouth43)*(1.-.81*cleavage);
 normal=normalize(mix(normal,normalize(mix(section_n,bank48,.49)),.672*crust65*lamina48));
 // A sub-mm skin bridges the shallow asperities of the host.
 // Preserve the parallax, finite visibility and slope of open pits.
 float bridge49=seal49*(1.-smoothstep(.00035,.0036,sheltered_depth))*
                smoothstep(.54,.9,cavity_gain.z)*(1.-.77*cleavage);
 // Crests carry less cement, so part of the substrate normal survives.
 bridge49*=1.-.61*cut58;
 normal=normalize(mix(normal,bank48,.795*crust65*bridge49));
 float clear45=max(glaze45,.846*shell46)*(1.-.94*coated39)*(1.-.93*bed_recess);
 normal=normalize(mix(normal,normalize(mix(n,orient43,.48*agree43)),.645*clear45));
 // A thin cement layer cannot bridge a resolved open throat. Restore
 // the rock face that the view actually struck before integrating its
 // footprint, including the separate cosine for each emitter.
 // Convert scan tangent normals to height derivatives before blending
 // the three projections. Bound grazers when the normal is quantised.
 vec3 x66=2.*(tx.ggr-.5)*vec3(0.,1.,1.);
 vec3 y66=2.*(ty.rrg-.5)*vec3(1.,0.,1.);
 vec3 z66=2.*(tz.rgg-.5)*vec3(1.,1.,0.);
 vec3 tangent66=weights.x*x66*inversesqrt(max(.25,1.-dot(x66,x66)))+
                weights.y*y66*inversesqrt(max(.25,1.-dot(y66,y66)))+
                weights.z*z66*inversesqrt(max(.25,1.-dot(z66,z66)));
 vec3 slope66=from_rock(tangent66);
 float regain66=1.-(1.-.872*intact)*(1.-.965*smooth36)*(1.-.645*clear45);
 float bare66=roof55*(1.-mouth43)*(1.-coated39)*(1.-wet55)*(1.-.8*cleavage);
 // The first relief path and this reconstructed normal use the same
 // texels. Restore lost slope plus the missing steep-face component,
 // never add the part of the original scan that is still present.
 // The measured limestone slope is also present on exposed walls.
 // Recover only uncovered host rock. Do not change the orientation
 // mask that governs deposition, nor add the slope twice on a ledge.
 float exposed101=bank101*(1.-mouth43)*(1.-coated39)*(1.-wet55)*(1.-.8*cleavage);
 float skin66=max(bare66,.91*exposed101)*(1.-smoothstep(.004,.011,footprint_m));
 vec3 axis98=slope66-normal*dot(normal,slope66);
 vec3 seed98=scanBase98-normal*dot(normal,scanBase98);
 float aligned98=clamp(dot(seed98,axis98)/max(1.e-9,dot(axis98,axis98)),.0,.89);
 float kept98=clamp(left98,.0,1.)*(1.-regain66);
 float restore98=max(.0,.89*(.28+.72*regain66)-kept98*aligned98);
 normal=normalize(normal+skin66*restore98*axis98);
 normal=normalize(mix(normal,wall_normal59,.86*throat59.a));
 // Estimate normal variance over one pixel before any light-dependent
 // branch. Project the screen differentials onto the two geological
 // tangents. Integrating a linear ramp over a unit square gives 1/12.
 vec3 strike40=cross(normal,normalize(vec3(.124,1.,-.182)));
 if(dot(strike40,strike40)<.00001)strike40=cross(normal,vec3(1.,0.,0.));
 strike40=normalize(strike40);
 vec3 dip40=cross(normal,strike40);
 vec3 nx40=dFdx(normal),ny40=dFdy(normal);
 vec2 sx40=vec2(dot(nx40,strike40),dot(ny40,strike40));
 vec2 sy40=vec2(dot(nx40,dip40),dot(ny40,dip40));
 vec3 cov40=vec3(dot(sx40,sx40),dot(sy40,sy40),dot(sx40,sy40))/12.;
 // A newly smoothed coating partially buries the slope difference
 // at a pore. Combine the surviving projected variance with the
 // variation of the mean, before applying the shared trace limit.
 vec2 sigma48=vec2(dot(split48,strike40),dot(split48,dip40));
 sigma48*=(1.-.795*bridge49)*(1.-.672*crust65*lamina48)*(1.-.645*clear45)*(1.-.70*face39);
 cov40+=vec3(sigma48.x*sigma48.x,sigma48.y*sigma48.y,sigma48.x*sigma48.y);
 // Bound the trace at silhouettes without changing the ellipse axes.
 cov40*=1./(1.+(cov40.x+cov40.y)/.026);
 NORMAL=normalize((VIEW_MATRIX*vec4(normal,0.)).xyz);
 // Optical density of fines varies across the bed. Multiplicative
 // reflectance preserves the darker mineral inclusions in a white patch.
 float wash_grade=smoothstep(.32,.72,.45*tint.b+.36*cluster.r+.19*packet.a);
 vec3 marl=mix(vec3(1.02,1.015,.985),vec3(1.295,1.319,1.327),wash_grade);
 sand=mix(sand,sand*marl,.84*blanket);
 // Keep calcareous chips below the albedo of fresh white carbonate.
 sand=min(sand,vec3(.58))+.147*(1.-exp(-max(sand-.58,vec3(0.))/.147));
 float dust_light=mix(.861,1.139,smoothstep(.013,.112,fleck.r));
 float weather=mix(.94,1.048,smoothstep(.29,.74,eh));
 ao*=1.-.41*spall_exposed*rift-.28*spall*(1.-contact);
 // A small amount of the fine material at the foot remains stained,
 // particularly in the damp seam touching exposed carbonate.
 sand*=mix(vec3(1.),vec3(.75,.704,.612),skirt*(1.-lime_fraction));
 // Fine residue stays in the actual stone/bed junction. The 26 mm
 // outward distance ramp and measured bed fit reject unsupported lips.
 // The stone side fades by vertical clearance above the local floor.
 float bed_seam42=seam_sampling*smoothstep(.028,.68,cross_cut.a);
 float bed_seat42=bed_seam42*(.35+.65*fit_steep)*(.69+.31*sheltered);
 float bed_foot42=bed_fit*(1.-smoothstep(.0007-feather,.018+feather,mineral_height));
 float bed_mount42=bed_foot42*(1.-smoothstep(.16,.86,lean))*(.68+.32*sheltered);
 float bed_soil42=clamp(.72+.19*cluster.g+.18*packet.a,.67,1.);
 sand*=1.-bed_seat42*bed_soil42*vec3(.546,.578,.617);

 float dust39=mix(dust_light,1.,max(intact*.83,blanket*.59));
 vec3 dry39=vec3(weather*(1.-blanket)*dust39)*throat59.rgb;
 // Apply the recessed bed term after evaluating the layer, for
 // the two directional lamps and the hemispherical return alike.
 dry39*=1.-bed_mount42*bed_soil42*vec3(.365,.392,.416);
 vec3 sediment39=sand*blanket*dust39;
 // Heavy material caught between two faces follows the measured
 // clearance and inclination. Broken coverage leaves clean grains.
 vec3 residue=vec3(.042,.031,.022)*(.65+.39*grain.r+.27*wash);
 float trapped39=trapped_silt*(.82-.35*lime_fraction);
 vec3 intrinsic=dressed39(stone,dry39,sediment39,residue,trapped39);
 float legacy_visibility=pow(ao,.48*(1.-.68*bridge49)*(1.-.613*smooth36)*(1.-.413*satin43));
 ao*=cavity_gain.z;
 ALBEDO=intrinsic*legacy_visibility*sqrt(max(.028,cavity_gain.z));
 AO=ao;
 ROUGHNESS=mix(mix(.213+.71*worn.g,.83*grain.g,fracture)+.11*blanket,.374,sparkle);
 SPECULAR=.079+.147*sparkle-.032*blanket;
 // Let rough carbonate and isolated grain faces respond to the moving
 // light. Mipmapped grain brightness and footprint limit distant sparkle.
 float wet_chips=blanket*flint;
 float rough_cut=mix(.886,.481,core_cut*(.37+.63*wash));
 ROUGHNESS=mix(ROUGHNESS,rough_cut,.79*spall_exposed);
 ROUGHNESS=mix(ROUGHNESS,mix(.717,.91,fine_bank),blanket);
 ROUGHNESS=mix(ROUGHNESS,.357,wet_chips);
 SPECULAR=mix(SPECULAR,mix(.102,.193,core_cut),spall_exposed*.85);
 SPECULAR=mix(SPECULAR,.112,blanket);
 SPECULAR=mix(SPECULAR,.331,wet_chips);
 ROUGHNESS=mix(ROUGHNESS,.44+.29*silica.r-.176*crystal,.58*loss);
 SPECULAR=mix(SPECULAR,.115+.171*crystal+.069*border*strength,.80*loss);
 ROUGHNESS=mix(ROUGHNESS,.425+.27*fissures.y,dark_coat);
 SPECULAR=mix(SPECULAR,.145+.087*finescale,dark_coat);
 ROUGHNESS=mix(ROUGHNESS,.5+.099*tilted.g,.42*loss*polish);
 SPECULAR=mix(SPECULAR,.155+.064*wash,.38*loss*polish);
 ROUGHNESS=mix(ROUGHNESS,.37+.18*tilted.g,.67*eroded);
 ROUGHNESS=mix(ROUGHNESS,.84,.63*grain_rough);
 ROUGHNESS=mix(ROUGHNESS,.512+.13*stone_grains.r,crust);
 SPECULAR=mix(SPECULAR,.094+.04*finescale,crust);
 ROUGHNESS=mix(ROUGHNESS,.428+.136*silica.r,.648*scan_polish);
 ROUGHNESS=mix(ROUGHNESS,.247,.88*cleavage);
 SPECULAR=mix(SPECULAR,.252,cleavage);

 // Water-contact carbonate. Keep the response of loose sediment.
 // SPECULAR is the engine value, F0 = .16 * SPECULAR^2.
 float rock35=clamp(loss*(1.-.64*oxide36)*(1.-.72*crust)*(1.-.37*dark_coat),0.,1.);
 float clean35=clamp(.34*polish+.34*crystal+.20*veins+.52*cleavage,0.,1.);
 float spec35=mix(.179,.274,clean35);
 SPECULAR=mix(SPECULAR,max(SPECULAR,spec35),.89*rock35);
 ROUGHNESS=mix(ROUGHNESS,clamp(ROUGHNESS*.85+.022,.285,.79),rock35*(.69+.23*clean35));
 ROUGHNESS=mix(ROUGHNESS,.434+.08*chalk36.r,.49*glaze39);
 SPECULAR=mix(SPECULAR,.144+.059*coat37,coated39);
 ROUGHNESS=mix(ROUGHNESS,.482+.284*chalk36.a,coated39);
 ROUGHNESS=mix(ROUGHNESS,.322+.122*chalk36.a,abrasion41*(1.-coated39));
 SPECULAR=mix(SPECULAR,.222+.033*chalk36.g,abrasion41*(1.-coated39));
 float glazed43=satin43*(1.-coated39)*(1.-mouth43);
 ROUGHNESS=mix(ROUGHNESS,.313+.076*chalk36.a,glazed43);
 SPECULAR=mix(SPECULAR,.218+.018*chalk36.g,glazed43);
 ROUGHNESS=mix(ROUGHNESS,.47+.20*vein44-.184*chip_mass44,chip44);
 ROUGHNESS=mix(ROUGHNESS,.368+.044*province45.r,clear45);
 SPECULAR=mix(SPECULAR,.221,clear45);
 ROUGHNESS=mix(ROUGHNESS,.63,oxide45);
 ROUGHNESS=mix(ROUGHNESS,.662+.056*host48.r,lamina48);
 SPECULAR=mix(SPECULAR,.123+.016*host48.b,lamina48);
 // Opaque, rough films hide the underlying polished mineral facets.
 ROUGHNESS=mix(ROUGHNESS,.69+.084*host48.r,wet55);
 SPECULAR=mix(SPECULAR,.126+.014*host48.b,wet55);
 // A cleaved crest favours the narrower lobe. The finite emitter
 // and slope covariance remain part of its filter.
 float burnish71=tides71*bare66*smoothstep(.24,.69,.33*satin43+.41*clean71+
             .28*abrasion41+.29*ridge58*rind58+.38*crystal+.23*wash59);
 ROUGHNESS=mix(ROUGHNESS,.257+.058*grain55,burnish71);
 SPECULAR=mix(SPECULAR,.243,burnish71);
 ROUGHNESS=mix(ROUGHNESS,.81,oxide72);
 SPECULAR=mix(SPECULAR,.053,oxide72);
 ROUGHNESS=mix(ROUGHNESS,.278,scour72);
 SPECULAR=mix(SPECULAR,.24,scour72);
 ROUGHNESS=mix(ROUGHNESS,.78,crust90.x);
 SPECULAR=mix(SPECULAR,.094,crust90.x);
 if(wp.z<15.){
  float daylight=1.-smoothstep(1.,14.,wp.z);
  vec3 sky=daylight*(.12+.415*max(.0,n.y))*vec3(.31,1.09,.97);
  if(spring_ready && wp.z<10.1)sky+=pool_light(wp,shard_normal,normal);
  EMISSION=sky*ALBEDO;
 }
 // Do not bake the approximate sphere under each stone into the
 // reflectance seen by both lamps. Both the macro shadow pass and
 // bounce rays already intersect this exact surface. Preserve the
 // scanned cavities above, and sub-pixel attenuation in tight joints.
 float unconsolidated=spall+bulk*blanket;
 float pore_vis=(1.-.30*(1.-contact))*(1.-.17*spall_exposed*rift);
 float vis85=legacy_visibility;
 if(volume_optics && use_aperture){
  vis85=pow(pore85,.48*(1.-.68*bridge49)*(1.-.613*smooth36)*(1.-.413*satin43));
 }
 vec3 direct_dye=intrinsic*mix(vis85,pore_vis,unconsolidated);
 // water.gdshader applies the shared return plus (1-sun) of the
 // lamp leg. Restore the missing lamp depth without dimming sky.
 // trace.hlsl already accounts for the *additional* distance on a bounce.
 vec3 outbound39=vec3(1.);
 if(volume_optics && lamp_water39.x>0. && lamp_mode!=2){
  float z39=smoothstep(2.,15.,-.5*(wp.y+CAMERA_POSITION_WORLD.y));
  vec3 ext39=mix(vec3(.267,.128,.093),vec3(.303,.145,.087),z39)
            +vec3(.68,.6392,.5644)*lamp_water39.y;
  outbound39=exp(-ext39*(lamp_water39.x*distance(wp,emitter)));
 }
 if(use_aperture && lamp_mode!=2){
  vec2 aperture43=sample_aperture(SCREEN_UV,-VERTEX.z);
  vec2 vis=aperture43*sand_vis*light_gate55;
  vec3 key_vis43,side_vis43;
  vec3 dx43=mat3(VIEW_MATRIX)*fd_x*vec3(1.,1.,-1.);
  vec3 dy43=mat3(VIEW_MATRIX)*fd_y*vec3(1.,1.,-1.);
  vec3 frame43=cross(dx43,dy43);
  frame43*=inversesqrt(max(1.e-22,dot(frame43,frame43)));
  float clarity43=clamp(.21+.62*satin43+.27*crystal-.25*iron36,0.,1.);
  float share43=.62*rock35*(1.-coated39)*(1.-bed_recess)*smoothstep(.062,.238,stone.g)
               *(1.-smoothstep(.004,.012,footprint_m))*smoothstep(.11,.32,facing);
  // Exposed pale matrix carries some light beneath the first
  // layer. Stop at oxide, grit or a separate pore wall. Limit the
  // upper envelope to the existing radial transport budget.
  vec3 body97=normalize(mix(n,shard_normal,.17*hinge));
  float view97=smoothstep(.08,.34,dot(body97,eye))*smoothstep(.52,.9,dot(body97,normal));
  float mineral97=smoothstep(.049,.193,stone.g)*(1.-blanket)*(1.-bed_recess)
                 *(1.-oxide72)*(1.-coated39)*(1.-mouth43)*(1.-wet55);
  float local97=1.-smoothstep(.0025,.009,footprint_m);
  float clean97=.58*mineral97*view97*local97;
  share43=max(share43,clean97);
  vec3 shell97;
  mineral_spread43(SCREEN_UV,-VERTEX.z,dx43,dy43,frame43,
    vec2(dFdx(SCREEN_UV.x),dFdy(SCREEN_UV.y)),aperture43,share43,clarity43,record_exchange,key_vis43,side_vis43,shell97);
  key_vis43*=sand_vis.x*light_gate55.x;
  side_vis43*=sand_vis.y*light_gate55.y;
  vec2 gate=mix(lip_vis,vec2(1.),blanket);
  // Only the visible hit resolves a directional facet. The secondary
  // transport uses the filtered reflectance and roughness baked above.
  float footprint35=clamp(footprint_m*1000.,0.,12.);
  float available35=rock35*(1.-.62*grain_rough)*(1.-smoothstep(2.5,7.2,footprint35));
  float area35=clamp(.04+.17*edge36+.07*scab36+.109*polish+.092*crystal+.101*veins+.39*cleavage,.0,.65);
  float blur35=.0085*footprint35;
  vec3 grain35=vec3(min(.76,available35*area35*(1.-coated39)+.22*glaze39*(1.-coated39)*(1.-bed_recess)),blur35*blur35,2.28);
  grain35.x*=1.-wet55;
  vec3 key_dye39=direct_dye;
  vec3 fill_dye39=direct_dye;
  if(coated39>.001){
   vec3 point39=wp-cavity_shift;
   vec3 primary39=normalize(emitter-point39);
   vec3 other39=normalize(CAMERA_POSITION_WORLD+mat3(INV_VIEW_MATRIX)*vec3(-.37,.13,-.13)-point39);
   float eye39=half_path39(dot(normal,eye));
   float p39=eye39+half_path39(dot(normal,primary39));
   float b39=eye39+half_path39(dot(normal,other39));
   vec3 key39=mix(bare39,covered39(backing39,opaque39,depth39*p39),coated39);
   vec3 side39=mix(bare39,covered39(backing39,opaque39,depth39*b39),coated39);
   float visible39=mix(vis85,pore_vis,unconsolidated);
   key_dye39=dressed39(key39,dry39,sediment39,residue,trapped39)*visible39;
   fill_dye39=dressed39(side39,dry39,sediment39,residue,trapped39)*visible39;
  }
  EMISSION+=outbound39*direct_light(wp-cavity_shift,normal,eye,vis,direct_dye,ROUGHNESS,SPECULAR,mat3(INV_VIEW_MATRIX),CAMERA_POSITION_WORLD,gate,cavity_gain.xy*(1.-blanket),grain35,cov40,key_dye39,fill_dye39,key_vis43,side_vis43,mix(facet48,vec2(1.),blanket),lip55,inward56,footprint_m,body97,shell97);
 }
 if(path_on){
  vec3 bounce_light=outbound39*gather_return(SCREEN_UV,-VERTEX.z);
  // The diffuse grid has a broader footprint than the contact. Limit
  // its leakage on concave receivers only, leaving the lamp masks intact.
  float seam_return=(1.-.79*crease*smoothstep(.05,.83,sheltered))*
                    (1.-.81*recess_width*fit_steep);
  EMISSION+=mix(ALBEDO,direct_dye*(.16+.84*cavity_gain.z),.82)*bounce_light*((volume_optics?1.:.71)*seam_return);
 }
}
