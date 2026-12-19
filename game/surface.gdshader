shader_type spatial;
// Retain opaque depth at the interface so the water, lens, meter and
// particle passes all stop at the same plane.
render_mode unshaded,cull_disabled,fog_disabled;
#include "res://spring.gdshaderinc"
#include "res://diffuser.gdshaderinc"
uniform bool traced=false;
uniform float spot;
uniform float fines87;
uniform sampler2D spring_depth87:filter_linear,repeat_disable;
uniform sampler2D spring_dye87:filter_linear_mipmap,repeat_disable;
uniform sampler2D spring_normal87:filter_linear_mipmap,repeat_disable;
uniform sampler2D roof_dye87:filter_linear_mipmap,repeat_disable;
uniform sampler2D roof_normal87:filter_linear_mipmap,repeat_disable;
#include "res://mineral87.gdshaderinc"
uniform mat3 view86;
uniform vec3 eye86;
uniform mat3 hand86;
uniform sampler2D coverage:filter_linear,repeat_disable;
#include "res://beam_field.gdshaderinc"
uniform sampler2D spring_floor:filter_linear,repeat_disable;
uniform sampler2D spring_roof:filter_linear,repeat_disable;
uniform sampler2D sky51:filter_linear_mipmap,repeat_enable;
uniform sampler2D stone51:source_color,filter_linear_mipmap,repeat_enable;
uniform vec3 torch51;
uniform vec3 axis51;
uniform float power51;
uniform bool narrow51;
uniform bool film51;
uniform float duration74=.016666667;
varying vec3 wp;
// Gradient of a gravity-capillary height field. Distances in metres,
// omega^2 = g |k| + sigma |k|^3 / rho. Short waves have less slope
// energy, including the time average of a 1/60 s global shutter.
vec2 water_slope51(vec2 q,float t,float seed){
 vec2 slope=vec2(0.,0.);
 slope+=vec2(0.051462,0.012580)*cos(dot(q,vec2(3.600000,0.880000))-6.029885*t+0.830000+1.010000*seed);
 slope+=vec2(0.012426,-0.046333)*cos(dot(q,vec2(1.400000,-5.220000))-7.282131*t+1.930000+2.664000*seed);
 slope+=vec2(-0.025889,-0.010610)*cos(dot(q,vec2(-6.100000,-2.500000))-8.043165*t+5.230000+1.318000*seed);
 slope+=vec2(0.030785,0.011766)*cos(dot(q,vec2(10.780000,4.120000))-10.645377*t+4.446815+2.972000*seed);
 slope+=vec2(-0.008719,0.024451)*cos(dot(q,vec2(-4.600000,12.900000))-11.599183*t+5.863630+1.626000*seed);
 slope+=vec2(0.018464,-0.009901)*cos(dot(q,vec2(18.220000,-9.770000))-14.263832*t+3.197260+3.280000*seed);
 slope+=vec2(0.004603,0.017340)*cos(dot(q,vec2(7.420000,27.950000))-16.895191*t+2.730890+1.934000*seed);
 slope+=vec2(-0.012537,0.006089)*cos(dot(q,vec2(-35.000000,17.000000))-19.646813*t+4.464520+3.588000*seed);
 slope+=vec2(0.011807,0.007325)*cos(dot(q,vec2(54.800000,34.000000))-25.537802*t+2.114965+2.242000*seed);
 slope+=vec2(-0.001080,-0.009848)*cos(dot(q,vec2(-8.600000,-78.400000))-28.450555*t+1.965410+3.896000*seed);
 slope+=vec2(-0.004973,0.003208)*cos(dot(q,vec2(-93.000000,60.000000))-34.415343*t+4.015855+2.550000*seed);
 slope+=vec2(0.004529,-0.001272)*cos(dot(q,vec2(146.000000,-41.000000))-41.731868*t+1.983115+1.204000*seed);
 slope+=vec2(0.001013,0.003442)*cos(dot(q,vec2(58.000000,197.000000))-51.430392*t+2.150375+2.858000*seed);
 return slope;
}
void vertex(){
 // C1, monotone, centre-dense parametrisation of the original 36 m
 // opening. Keep the perimeter fixed. World-locked phase survives turns.
 vec2 a=VERTEX.xz/18.;
 VERTEX.xz=a*(6.+12.*a*a);
 vec3 world53=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
 VERTEX.y+=elevation53(world53.xz-vec2(.029,-.012)*solar_time,solar_time);
 wp=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
}

// Trace in the local height fields of the actual submerged and emergent
// cells. World distances survive camera rotation and viewport cropping.
vec4 bed51(vec3 start,vec3 dir,bool roof,out vec3 hit){
 float a=.0;
 float b=.0;
 vec4 sample51=vec4(0.);
 for(int i=0;i<32;i++){
  float t=.041*float(i+1)+.0066*float(i*i);
  vec3 p=start+dir*t;
  vec2 st=(p.xz+9.)/24.;
  vec4 h=roof?textureLod(spring_roof,st,0.):textureLod(spring_floor,st,0.);
  if((roof?p.y:-p.y)>=h.r){
   b=t;
   break;
  }
  a=t;
 }
 if(b==.0){
  hit=start+dir*8.;
  return vec4(0.);
 }
 for(int i=0;i<6;i++){
  float t=.5*(a+b);
  vec3 p=start+dir*t;
  vec2 st=(p.xz+9.)/24.;
  vec4 h=roof?textureLod(spring_roof,st,0.):textureLod(spring_floor,st,0.);
  if((roof?p.y:-p.y)>=h.r)b=t;
  else a=t;
 }
 hit=start+dir*a;
 vec2 st=(hit.xz+9.)/24.;
 sample51=roof?textureLod(spring_roof,st,0.):textureLod(spring_floor,st,0.);
 vec3 normal=vec3(sample51.g,(roof?-1.:1.)*sqrt(max(0.,1.-dot(sample51.gb,sample51.gb))),sample51.b);
 // At overhang discontinuities the height field is open on one side.
 // The first valid terrace, facing the ray, represents its vertical lip.
 if(dot(normal,dir)>-.025)normal=normalize(-dir+normal*.39);
 return vec4(normal,sample51.a);
}
// Propagate the ray differential to the actual receiver. Compute
// derivatives in the whole quad *before* branching at the critical angle.
vec3 terrace86(vec3 dw,vec3 dr,vec3 dir,vec3 n,float reach){
 vec3 u=dw+dr*reach;
 return u-dir*(dot(n,u)/min(-.14,dot(n,dir)));
}
vec2 bed_uv86(vec3 p){return (p.xz+p.y*vec2(.66,-.78))*.53;}
vec2 ledge_uv86(vec3 p){return p.xy*.84+p.z*vec2(.73,-.37);}
vec3 calcite86(vec3 pos,vec3 n,vec3 dx,vec3 dy){
 vec3 tone=textureGrad(stone51,bed_uv86(pos),bed_uv86(dx),bed_uv86(dy)).rgb;
 vec3 near86=textureGrad(stone51,ledge_uv86(pos),ledge_uv86(dx),ledge_uv86(dy)).rgb;
 return max(vec3(.014),mix(tone,near86,abs(n.z)*.8));
}
// A true emitter image replaces the obscured background. Its own
// Beer path ends at the window, even if no bed is hit on the same ray.
vec3 mirror_disk86(vec3 background,vec3 dir,vec3 delta,vec3 axis,float stop86,
                   vec3 beta,bool side,float areaSlope86){
 float mu=-dot(axis,dir);
 if(mu<.13)return background;
 float t=-dot(delta,axis)/mu;
 if(t<=.001 || t>=stop86)return background;
 vec3 offset=dir*t-delta;
 float radius=side?.034:.0325;
 float w=clamp(areaSlope86*t,.0008,.060);
 float alpha=1.-smoothstep(radius-w,radius+w,length(offset));
 if(alpha<=.0)return background;
 vec3 energy;
 if(side){
  energy=(narrow51?vec3(.69,.886,1.)*2.14:vec3(.753,.847,1.)*5.787376)*dish_weight(mu,0.,true);
 }else{
  energy=vec3(1.,.895,.797)*(narrow51?1.07:7.60*flood_gain(mu))*dish_weight(mu,0.,false);
  if(narrow51 && mu>.8345 && volume_optics){
   vec3 ray=hand86*(-dir);
   energy+=vec3(1.093,.897,.722)*69.*finite_source(.5+vec2(ray.x,-ray.y)/(1.32*mu),t,1.);
  }
 }
 float projected=PI*mu*(radius*radius+.2*w*w);
 vec3 returned=energy*exp(-t*beta)/max(projected,.000001);
 return mix(background,returned,alpha);
}
// The axial field records the *first* hit. Test the plane at each
// of the four ray directions before averaging visibilities. A receiver
// coincident with that first hit sees the emitter in full.
float plane_visibility87(vec3 local,vec3 normal,bool side){
 if(!traced)return lamp_visibility(local,side,0.);
 vec2 grid=vec2(textureSize(coverage,0));
 vec2 slope=local.xy/max(.0001,-local.z);
 float angle=side?.88:.36;
 float warp=side?.836:.887;
 vec2 p=(.5+.5*slope/(angle+warp*abs(slope)))*grid-.5;
 vec2 t=fract(p);
 vec2 centre=(floor(p)+1.)/grid;
 vec4 first;
 if(side)first=textureGather(coverage,centre,1);
 else first=textureGather(coverage,centre,0);
 vec2 base=(floor(p)+.5)*2./grid-1.;
 vec4 qx=clamp(base.x+vec4(0.,1.,1.,0.)*(2./grid.x),-1.+1./grid.x,1.-1./grid.x);
 vec4 qy=clamp(base.y+vec4(1.,1.,0.,0.)*(2./grid.y),-1.+1./grid.y,1.-1./grid.y);
 vec4 x=angle*qx/(1.-warp*abs(qx));
 vec4 y=angle*qy/(1.-warp*abs(qy));
 vec4 dotNV=normal.x*x+normal.y*y-normal.z;
 float axial=-local.z;
 float slopeBound=.004+axial*(side?.045:.026);
 vec4 receiver=clamp(dot(normal,local)/min(dotNV,vec4(-.045)),axial-slopeBound,axial+slopeBound);
 // Receiver grid error, depth quantisation and half a shadow texel
 // of unresolved relief. Do not re-use the water-column blur here.
 float eps=.0055+.0012*axial;
 vec4 vis=smoothstep(vec4(-eps),vec4(-.22*eps),first-receiver);
 return mix(mix(vis.w,vis.z,t.x),mix(vis.x,vis.y,t.x),t.y);
}
vec3 spring_water87(float y){
 return mix(vec3(.267,.128,.093),vec3(.303,.145,.087),smoothstep(2.,15.,-y))
        +vec3(.68,.6392,.5644)*fines87;
}
// All distances in metres. V and L point away from the hit. Use
// the very same pi-normalized diffuse, wet GGX and spectral fits as
// a direct hit on strata. A film footprint can resolve the broad lobe.
vec3 submerged87(vec3 delta,vec3 n,vec3 view87,vec3 dye,float rough,float blur,
                  vec3 beta,float eyePath,bool side){
 float d=max(.001,length(delta));
 vec3 L=-delta/d;
 if(dot(n,L)<=0.)return vec3(0.);
 mat3 frame=side?fill_coords():hand86;
 vec3 local=frame*delta;
 float c=-local.z/d;
 if(c<(side?.212:.336))return vec3(0.);
 float vis=plane_visibility87(local,frame*n,side);
 if(vis<=.0001)return vec3(0.);
 vec3 flux;
 if(side){
  flux=(narrow51?vec3(.69,.886,1.)*2.14:vec3(.753,.847,1.)*5.787376)
        *dish_weight(c,d,true)*emitter_loss(d,narrow51?1.51:1.19,12.);
 }else{
  flux=vec3(1.,.895,.797)*(narrow51?1.07:7.60*flood_gain(c))*dish_weight(c,d,false)*emitter_loss(d,narrow51?1.82:1.42,14.);
  if(narrow51 && c>.8345 && volume_optics){
   vec2 uv=.5+vec2(local.x,-local.y)/(-1.32*local.z);
   flux+=vec3(1.093,.897,.722)*69.*finite_source(uv,-local.z,0.)*emitter_loss(d,1.82,21.);
  }
  flux=min(flux,vec3(345.));
 }
 float radius=side?.034:(narrow51?.0325:.0268);
 vec3 weight=mineral_lobe(dye,L,view87,n,rough,.143,vec3(0.),vec3(blur,blur,0.),
                           radius/max(.12,d),vec3(vis),vis);
 if(volume_optics){
  if(!narrow51){
   vec3 excess=max(vec3(0.),beta-vec3(.193,.046,.010));
   vec3 b=min(.86*excess,vec3(.092,.086,.067)+fines87*vec3(.25,.21,.17));
   weight*=1.+(.90*.953)*b*min(d,4.)*smoothstep(.08,.16,d);
  }
  if(side){
   vec3 gain87=narrow51?vec3(.82225354,1.01603068,1.22264991):vec3(.74064579,1.04473903,1.20185703);
   weight=max(vec3(0.),bracket41(d+eyePath)*weight)*gain87;
  }else{
   weight=max(vec3(0.),torch41(d+eyePath)*weight)*vec3(.93038626,1.00198788,1.22728197);
  }
 }
 return flux*weight*exp(-beta*d);
}
// Follow the top layer of the submerged virtual geometry. The old atlas
// remains useful at vertical lips and at the edges of the 24 m chart.
// A no-hit texel (32 m) must not pull an adjacent terrace downwards.
float floor87(vec2 uv){
 vec2 p=uv*2048.-.5;
 vec2 f=fract(p);
 vec4 z=textureGather(spring_depth87,(floor(p)+1.)/2048.,0);
 float lo=min(min(z.x,z.y),min(z.z,z.w));
 float hi=max(max(z.x,z.y),max(z.z,z.w));
 if(hi-lo>.083){
  // Opposite sides of a ledge are separate sheets. Use the closest
  // sample rather than inventing geometry between them.
  float nearest=f.y<.5?(f.x<.5?z.w:z.z):(f.x<.5?z.x:z.y);
  if(nearest<31.)return nearest;
 }else if(hi<31.){
  return mix(mix(z.w,z.z,f.x),mix(z.x,z.y,f.x),f.y);
 }
 return textureLod(spring_floor,uv,0.).r;
}
vec4 floor_contact87(vec3 start,vec3 dir,out vec3 hit){
 float a=0.;
 float b=0.;
 float ga=0.;
 float gb=0.;
 for(int i=0;i<36;i++){
  float t=.041*float(i+1)+.0053*float(i*i);
  vec3 p=start+dir*t;
  float g=p.y+floor87((p.xz+9.)/24.);
  if(g<=0.){b=t;gb=g;break;}
  a=t;ga=g;
 }
 if(b==0.){
  hit=start+dir*8.;
  return vec4(0.);
 }
 for(int i=0;i<6;i++){
  float t=.5*(a+b);
  vec3 p=start+dir*t;
  float g=p.y+floor87((p.xz+9.)/24.);
  if(g<=0.){b=t;gb=g;}else{a=t;ga=g;}
 }
 float root=mix(a,b,clamp(ga/max(ga-gb,.000001),0.,1.));
 hit=start+dir*root;
 vec2 uv=(hit.xz+9.)/24.;
 vec4 legacy=textureLod(spring_floor,uv,0.);
 vec3 proxy=vec3(legacy.g,sqrt(max(0.,1.-dot(legacy.gb,legacy.gb))),legacy.b);
 vec3 v=textureLod(spring_normal87,uv,0.).xyz*2.-1.;
 float coverage87=textureLod(spring_dye87,uv,0.).a;
 vec3 n=mix(proxy,v,smoothstep(.86,.998,coverage87));
 float slope87=ga-gb;
 // A discontinuous terrace has a vertical, not a horizontal, lip.
 // Estimate its horizontal normal from the chart, facing open water.
 if(slope87>.024 && slope87>4.*(b-a)){
  vec2 step87=vec2(24./2048.,0.);
  vec2 diff=vec2(floor87(uv+step87)-floor87(uv-step87),floor87(uv+step87.yx)-floor87(uv-step87.yx));
  vec3 lip=normalize(vec3(diff.x,2.*step87.x,diff.y));
  n=mix(n,lip,smoothstep(.024,.15,slope87)*smoothstep(.04,.3,-dot(lip,dir)));
 }
 if(dot(n,dir)>-.025)n=-dir+.39*n;
 return vec4(normalize(n),legacy.a);
}
// Keep the low-frequency VGP reflectance. Only restore detail finer
// than the material samples, using the same Rock044 chart as strata.
vec3 stone_scale87(vec3 p,vec3 n,vec3 hx,vec3 hy){
 vec3 u=(rock_space(p)+.21)/1.32;
 vec3 x=rock_space(hx)/1.32;
 vec3 y=rock_space(hy)/1.32;
 vec3 w=abs(vec3(.916*n.x+.401*n.z-.040602*n.y,n.y,.916*n.z-.401*n.x+.216436*n.y));
 w=w*w;w=w*w;
 w/=max(.00001,w.x+w.y+w.z);
 vec3 tex=vec3(0.);
 if(w.x>.002)tex+=w.x*textureGrad(stone51,u.zy,x.zy,y.zy).rgb;
 if(w.y>.002)tex+=w.y*textureGrad(stone51,u.xz,x.xz,y.xz).rgb;
 if(w.z>.002)tex+=w.z*textureGrad(stone51,u.xy,x.xy,y.xy).rgb;
 float fine=1.-smoothstep(.008,.085,max(length(hx),length(hy)));
 vec3 ratio=clamp(tex/vec3(.302,.264,.182),vec3(.28),vec3(1.97));
 return mix(vec3(1.),ratio,.55*fine);
}
vec3 reflected51(vec3 dir,vec3 port53,vec3 dx,vec3 dy,vec3 rx,vec3 ry){
 vec3 hit;
 vec4 plane=floor_contact87(port53,dir,hit);
 float reach=distance(hit,port53);
 vec3 beta=spring_water87(.5*(port53.y+hit.y));
 vec3 medium=vec3(.012,.085,.10);
 vec3 result=medium*(1.-exp(-reach*.37));
 if(dot(plane.xyz,plane.xyz)>.02){
  vec3 n=plane.xyz;
  vec3 hx=terrace86(dx,rx,dir,n,reach);
  vec3 hy=terrace86(dy,ry,dir,n,reach);
  vec2 uv=(hit.xz+9.)/24.;
  vec4 dye=textureGrad(spring_dye87,uv,hx.xz/24.,hy.xz/24.);
  vec4 packed87=textureGrad(spring_normal87,uv,hx.xz/24.,hy.xz/24.);
  vec3 albedo=dye.rgb/max(dye.a,.001);
  float rough=clamp((packed87.a-(1.-dye.a))/max(dye.a,.001),.28,.98);
  if(dye.a<.29){
   float weight=smoothstep(.035,.29,dye.a);
   albedo=mix(calcite86(hit,n,hx,hy)*vec3(.632,.545,.478),albedo,weight);
   rough=mix(.64,rough,weight);
  }
  albedo*=stone_scale87(hit,n,hx,hy);
  float daylight=1.-smoothstep(1.,14.,hit.z);
  vec3 sky=daylight*(.12+.415*max(0.,n.y))*vec3(.31,1.09,.97);
  if(hit.z<10.1)sky+=pool_light(hit,n,n);
  vec3 light=albedo*sky;
  if(power51>0.){
   vec3 nView=view86*n;
   vec3 fromHand=view86*(hit-torch51);
   vec3 fromSide=view86*(hit-eye86)-VIDEO_POS;
   float eyePath=reach+distance(port53,eye86);
   float blur=min(.068,(dot(rx,rx)+dot(ry,ry))/12.);
   vec3 leg=spring_water87(.5*(hit.y+eye86.y));
   vec3 V=view86*(-dir);
   light+=submerged87(fromHand,nView,V,albedo,rough,blur,leg,eyePath,false)
         +submerged87(fromSide,nView,V,albedo,rough,blur,leg,eyePath,true);
  }
  result+=light*exp(-beta*reach);
 }
 if(power51>0.){
  vec3 outgoing=view86*dir;
  float w=.48*sqrt(dot(rx,rx)+dot(ry,ry));
  result=mirror_disk86(result,outgoing,VIDEO_POS-view86*(port53-eye86),normalize(bracket85),reach,beta,true,w);
  result=mirror_disk86(result,outgoing,view86*(torch51-port53),view86*axis51,reach,beta,false,w);
 }
 return result;
}
// The survey-based mesh is closed at the spring. Its daylight source
// already assumes an opening at (1.16,1.68). Retain the surrounding
// physical overhang, opening only that part of the upper height field.
// Project derivatives of the *refracted direction* onto the canopy.
 // Differentiating atan itself is discontinuous at the panorama seam.
vec2 skySlope63(vec3 v,vec3 dv){
 float h2=max(.000016,dot(v.xz,v.xz));
 float du=(v.z*dv.x-v.x*dv.z)/(TAU*h2);
 float dr=dot(v.xz,dv.xz)*inversesqrt(h2);
 float dc=(v.y*dr-sqrt(h2)*dv.y)*(2./PI);
 return vec2(du,dc);
}
vec3 canopy63(vec3 v,vec3 dx,vec3 dy){
 // Covariance in texture texels. Resolve the longer axis separately
 // so refracted branches retain their narrow dimension while moving.
 vec2 dim=vec2(textureSize(sky51,0));
 vec2 a=skySlope63(v,dx)*dim;
 vec2 b=skySlope63(v,dy)*dim;
 float xx=a.x*a.x+b.x*b.x;
 float yy=a.y*a.y+b.y*b.y;
 float xy=a.x*a.y+b.x*b.y;
 float disc=length(vec2(xx-yy,2.*xy));
 float major=sqrt(max(0.,.5*(xx+yy+disc)));
 float minor=abs(a.x*b.y-a.y*b.x)/max(.0001,major);
 vec2 axis=xx>=yy?vec2(.5*(xx-yy+disc),xy):vec2(xy,.5*(yy-xx+disc));
 axis/=max(.00001,length(axis));
 float footprint=max(1.35,max(minor,major/3.));
 float mip=clamp(log2(footprint),.45,5.4);
 vec2 polar=vec2(.76+atan(v.x,v.z)/TAU,acos(clamp(v.y,0.,1.))*2./PI);
 float inset=exp2(mip)/dim.y;
 vec2 margin=vec2(inset,1.-inset);
 // A three-tap box quadrature. Subtract the mip variance before
 // spreading taps. Guard the lower border of the hemisphere.
 float width=sqrt(max(0.,major*major-footprint*footprint))*.35355339;
 vec2 delta=axis*(min(width,28.)/dim);
 vec2 uv0=polar-delta;
 vec2 uv1=polar+delta;
 uv0.y=clamp(uv0.y,margin.x,margin.y);
 uv1.y=clamp(uv1.y,margin.x,margin.y);
 polar.y=clamp(polar.y,margin.x,margin.y);
 vec3 result=textureLod(sky51,polar,mip).rgb;
 if(width>.21)result=(result+textureLod(sky51,uv0,mip).rgb+textureLod(sky51,uv1,mip).rgb)/3.;
 return result;
}
vec3 transmitted51(vec3 dir,vec3 port53,vec3 look,vec3 dx,vec3 dy,
                   vec3 pwx,vec3 pwy,vec3 tx,vec3 ty){
 vec3 hit;
 vec4 plane=bed51(port53,dir,true,hit);
 vec2 coord=(hit.xz-vec2(1.16,1.68))*vec2(.39,.285);
 float r=length(coord);
 float edge=textureLod(stone51,hit.xz*.31,3.).g;
 float reach=length(hit-port53);
 vec3 hx=terrace86(pwx,tx,dir,plane.xyz,reach);
 vec3 hy=terrace86(pwy,ty,dir,plane.xyz,reach);
 vec2 grad=coord*vec2(.39,.285)/max(r,.001);
 vec2 footprint86=vec2(dot(grad,hx.xz),dot(grad,hy.xz));
 float width86=clamp(.64*length(footprint86),.007,.0975);
 float gap=1.-smoothstep(.9625-width86,.9625+width86,r-.23*(edge-.22));
 // A low ledge blocks the canopy. Only an unresolved rim may
 // contain both materials. The precomputed solar atlas uses the
 // same 21.75 cm crown and a 2 cm area filter at the entrance.
 float lip86=clamp(.64*length(vec2(hx.y,hy.y)),.020,.098);
 gap*=smoothstep(.2175-lip86,.2175+lip86,hit.y);
 vec3 n=plane.xyz;
 vec3 stone=vec3(.022,.051,.058);
 if(dot(n,n)>.01){
  n=normalize(n);
  // Interpolate the emergent limestone from the same material page
  // as the submerged receiver. Use the original air-side height and
  // sky silhouette for agreement with the baked solar visibility.
  vec2 uv87=(hit.xz+9.)/24.;
  vec4 dry87=textureGrad(roof_dye87,uv87,hx.xz/24.,hy.xz/24.);
  vec4 detail87=textureGrad(roof_normal87,uv87,hx.xz/24.,hy.xz/24.);
  vec3 face87=detail87.rgb*2.-1.;
  float coherence=clamp(length(face87),0.,1.);
  float valid87=smoothstep(.32,.93,dry87.a)*smoothstep(.53,.94,coherence);
  valid87*=smoothstep(.0,.45,dot(n,face87))*smoothstep(.0,.18,-dot(dir,face87));
  n=normalize(mix(n,face87,.86*valid87));
  vec3 dryDye87=dry87.rgb/max(.001,dry87.a);
  if(dry87.a<.35){
   dryDye87=mix(calcite86(hit,n,hx,hy)*vec3(.632,.545,.478),dryDye87,smoothstep(.02,.35,dry87.a));
  }
  // The secondary-ray proxy is dark in submerged recesses. Dry
  // limestone has much less index matching in its air-filled pores.
  // Restore the diffuse response of the dry carbonate scan where
  // water has drained. Retain registered mineral boundaries and
  // restore the detail at the scale of the emergent rock.
  vec3 dryScan87=calcite86(hit,n,hx,hy);
  float drain87=smoothstep(.065,.65,hit.y-port53.y);
  vec3 grains87=dryDye87*stone_scale87(hit,n,hx,hy);
  vec3 pigment87=mix(grains87,dryScan87*vec3(.87,.83,.82),.20+.31*drain87);
  // Diffuse sky through a finite opening plus a cooler return from
  // the pool below. Broad skylight wraps around the weathered lip.
  vec3 window87=vec3(1.16,2.41,1.68)-hit;
  vec3 to_sky=normalize(window87+vec3(0.,.001,0.));
  float cosine87=dot(to_sky,n);
  float solid87=6.2/(6.2+dot(window87,window87));
  float diff=max(0.,cosine87+.32*solid87);
  float ao87=clamp(plane.a,0.,1.);
  vec3 bounce87a=vec3(.116,.277,.260)*(.32+ao87)*(.48-.52*n.y);
  vec3 sky87=vec3(.93,1.,.956)*(.13+.31*ao87+(1.16+1.35*solid87)*diff);
  stone=pigment87*(sky87+bounce87a);
  // Residual water film near the rim. Transfer a grazing Fresnel
  // fraction to the reflected water or sky instead of whitening
  // the albedo. The long-wave height moves the wet boundary.
  float damp86=1.-smoothstep(.05,.82,hit.y-port53.y+.10*(edge-.22));
  stone*=mix(vec3(1.),vec3(.44,.67,.67),damp86);
  if(damp86>.01){
   vec3 bounce86=reflect(dir,n);
   float nov86=clamp(-dot(dir,n),0.,1.);
   float gloss86=.0204+.9796*pow(1.-nov86,5.);
   vec3 horizon86=vec3(.029,.102,.122);
   if(bounce86.y>.025){
    vec2 crossing86=hit.xz+bounce86.xz*(max(.0,2.41-hit.y)/bounce86.y);
    float sky86=entrance_weight86(crossing86)*smoothstep(.025,.28,bounce86.y);
    vec2 coord86=vec2(.76+atan(bounce86.x,bounce86.z)/TAU,
                      clamp(acos(clamp(bounce86.y,.0,1.))*2./PI,.084,.916));
    vec3 dome86=textureLod(sky51,coord86,clamp(3.25+3.2*detail87.a+1.6*(1.-coherence),3.7,6.5)).rgb;
    horizon86=mix(horizon86,dome86*vec3(.64,.72,.81),sky86);
   }
   stone=mix(stone,horizon86,.78*damp86*gloss86);
  }
 }
 // Finite parallax uses the same camera ray as the overhead stone.
 vec3 forest=canopy63(look,dx,dy);
 // The HDR records radiance in air. Transport across the dielectric
 // scales radiance by n^2 and the exact transmission probability.
 return 1.333*1.333*mix(stone,forest*vec3(.64,.72,.81),gap);
}
vec3 at_time51(float t,vec3 view){
 // Re-intersect the moving interface along this ray at each shutter
 // sample. The rasterised depth is the initial intersection, so a
 // bounded Newton step suffices except at tangencies. At a grazing
 // tangent retain the actual frontmost rasterised triangle.
 vec2 drift53=vec2(.029,-.012)*t;
 vec2 q53=wp.xz-drift53;
 vec2 slope=water_slope51(q53,t,.0);
 float den53=view.y-dot(slope,view.xz);
 float delta53=(elevation53(q53,t)-wp.y)/max(.055,den53);
 vec3 port53=wp+view*clamp(delta53,-.035,.035)*smoothstep(.055,.22,den53);
 slope=water_slope51(port53.xz-drift53,t,.0);
 vec3 n=normalize(vec3(slope.x,-1.,slope.y));
 float c=clamp(-dot(view,n),.0,1.);
 float k=1.-1.333*1.333*(1.-c*c);
 vec3 r=reflect(view,n);
 vec3 px=dFdx(port53);
 vec3 py=dFdy(port53);
 vec3 rx=dFdx(r);
 vec3 ry=dFdy(r);
 // Compute both derivatives before splitting at the critical angle.
 // At total reflection only the neighbouring footprint uses this ray.
 float a=sqrt(max(0.,k));
 vec3 refracted=1.333*view+(1.333*c-a)*n;
 vec3 look=normalize(refracted+vec3(port53.x-1.16,0.,port53.z-1.68)*.055);
 vec3 dx=dFdx(look);
 vec3 dy=dFdy(look);
 vec3 tx=dFdx(refracted);
 vec3 ty=dFdy(refracted);
 vec3 wet=reflected51(r,port53,px,py,rx,ry);
 if(k<=.0)return wet;
 float rs=(1.333*c-a)/(1.333*c+a);
 float rp=(c-1.333*a)/(c+1.333*a);
 float F=.5*(rs*rs+rp*rp);
 vec3 dry=transmitted51(refracted,port53,look,dx,dy,px,py,tx,ty);
 return mix(dry,wet,F);
}
void fragment(){
 vec3 view=normalize(wp-CAMERA_POSITION_WORLD);
 vec3 radiance=vec3(0.);
 int taps=film51?4:2;
 for(int i=0;i<taps;i++){
  // Camera translation is resolved later at opaque depth.
  // Integrate the changing sky and wave normals at sensor time.
  float t=solar_time+((float(i)+.5)/float(taps)-.5)*duration74;
  radiance+=at_time51(t,view);
 }
 ALBEDO=radiance/float(taps);
}
