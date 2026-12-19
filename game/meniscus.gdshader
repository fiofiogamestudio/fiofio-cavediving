shader_type spatial;
render_mode unshaded,cull_disabled,blend_mix,depth_draw_never,shadows_disabled,fog_disabled;
#include "res://diffuser.gdshaderinc"
#include "res://pore98.gdshaderinc"

uniform sampler2D traces:filter_linear,repeat_enable;
uniform sampler2D mineral:source_color,filter_linear_mipmap,repeat_enable;
uniform vec3 lamp;
uniform vec3 axis;
uniform vec2 return78;
uniform float strength;
uniform float duration74 = .016666667;
uniform vec3 travel84=vec3(0.);
uniform vec3 turn84=vec3(0.);
uniform float spot;
uniform float gain;
uniform float seconds;
uniform float sun;
uniform float silt;
varying vec3 position;
uniform bool traced=false;
uniform int cap_count=0;
uniform vec4 cap_table[16];
uniform float widths54[512];
#include "res://contact55.gdshaderinc"
// Compact parabolic distribution on the Snell discriminant k. The
// normalization is 3/4*(1-x*x), var(x)=1/5. Integrate q=sqrt(k) so
// even a grazing sliver has a finite, continuous transmission moment.
vec2 critical68(float ci,float eta,float radius68){
 float mid=1.-eta*eta*(1.-ci*ci);
 if(mid+radius68<=0.)return vec2(0.,0.);
 float ct=sqrt(max(.0,mid));
 float rs68=(eta*ci-ct)/max(.00001,eta*ci+ct);
 float rp68=(ci-eta*ct)/max(.00001,ci+eta*ct);
 float direct68=1.-.5*(rs68*rs68+rp68*rp68);
 if(mid>=3.*radius68)return vec2(direct68,ct);
 float lo=sqrt(max(.0,mid-radius68)),hi=sqrt(min(1.,mid+radius68));
 vec4 q=.5*(lo+hi)+.5*(hi-lo)*vec4(-.861136312,-.339981044,.339981044,.861136312);
 vec4 aa=sqrt(1.-(1.-q*q)/(eta*eta));
 vec4 s=(eta*aa-q)/(eta*aa+q);
 vec4 p=(aa-eta*q)/(aa+eta*q);
 vec4 x68=(q*q-mid)/radius68;
 vec4 mass68=vec4(.347854845,.652145155,.652145155,.347854845)*q*(.75*(hi-lo)/radius68);
 vec4 w68=mass68*(1.-x68*x68)*(1.-.5*(s*s+p*p));
 float weight68=dot(w68,vec4(1.,1.,1.,1.));
 float exit68=smoothstep(2.,3.,mid/radius68);
 float trans=mix(weight68,direct68,exit68);
 float moment=mix(dot(w68,q),direct68*ct,exit68);
 return vec2(clamp(trans,.0,1.),moment/max(.00000001,trans));
}
// The forward lobe sees a finite opening. The grip probe cannot tell
// where an opaque wall under the gas is replaced by a reflected ray.
// Intersect angular sectors with this specific opening in world space.
// The final wide-angle 10% of HG stays in the chamber estimate.
float aperture60(vec3 p,vec3 axis60,float eyeLeg,int id60,vec4 box60,bool film60){
 if(axis60.y<.015)return .0;
 vec3 across60=vec3(axis60.z,.0,-axis60.x);
 vec3 x60=length(across60)>.00001?normalize(across60):vec3(1.,0.,0.);
 vec3 y60=cross(axis60,x60);
 float span60=eyeLeg*.56;
 vec3 from60=p-span60*axis60;
 float sum60=.0;
 int rings60=film60?4:3;
 int sides60=film60?6:4;
 vec2 step60=film60?vec2(.5,.866025404):vec2(.0,1.);
 vec2 half60=film60?vec2(.866025404,.5):vec2(.70710678);
 for(int j60=0;j60<rings60;j60++){
  // Inverse Henyey-Greenstein CDF from the forward pole, g=.91.
  float u60=(float(j60)+.5)*(.90/float(rings60));
  float m60=.1719/(1.91-1.82*u60);
  float cos60=(1.8281-m60*m60)/1.82;
  float sin60=sqrt(max(.0,1.-cos60*cos60));
  vec2 w60=j60%2==0?vec2(1.,0.):half60;
  for(int k60=0;k60<sides60;k60++){
   vec3 q60=axis60*cos60+sin60*(x60*w60.x+y60*w60.y);
   w60=w60*step60.x+vec2(-w60.y,w60.x)*step60.y;
   if(q60.y<.004)continue;
   float t60=(p.y-from60.y)/q60.y;
   vec2 site60=from60.xz+t60*q60.xz;
   vec2 offset60=abs(site60-box60.xz);
   if(max(offset60.x,offset60.y)>.5*box60.w+.036)continue;
   float gap60=gap55(site60,id60,box60);
   gap60-=wall99(site60,id60,box60,gap60);
   float soft60=clamp(.41*t60*sin60,.0015,.035);
   sum60+=smoothstep(-soft60,soft60,gap60);
  }
 }
 return (.90/float(rings60*sides60))*sum60;
}
uniform sampler2D cap_light:filter_linear,repeat_disable;
uniform mat3 beam_frame;
uniform sampler2D coverage:filter_linear,repeat_disable;
uniform sampler2D profile:source_color,filter_linear_mipmap,repeat_disable;
uniform sampler3D suspension:filter_linear,repeat_enable;
uniform bool linear_sensor=false;
uniform bool offline=false;
uniform mat4 last_view;
uniform float exposure97;
uniform sampler2D rock_scene:hint_screen_texture,filter_linear_mipmap,repeat_disable;
uniform sampler2D rock_depth:hint_depth_texture,filter_nearest,repeat_disable;
#include "res://beam_field.gdshaderinc"

#include "res://chamber.gdshaderinc"
uniform vec4 cloud=vec4(0.);
const vec3 INV_SPAN=1./vec3(7.5,5.75,9.75);
const float MEAN_DENSITY=.925;
#include "res://water_path.gdshaderinc"
// Radiance scattered more than once along the folded column. Both
// legs are in the water, but the phase space changes at the mirror.
// The joint Poisson tail integrates through the first rock only. The
// energy estimate is bounded and goes to zero with incident light.
vec3 folded_tail55(vec3 broad98,float first,float second,vec3 incident,vec3 ext){
 float length55=min(13.,first+second);
 float tau=length55*(.138+.086*silt);
 float probability=1.-(1.+tau)*exp(-tau);
 vec3 room=broad98;
 const vec3 y=vec3(.2126,.7152,.0722);
 room/=1.+dot(room,y)/.092;
 vec3 broadened=incident/(1.+dot(incident,y)/.014);
 // The extra path of a scattered photon is longer in a deep return.
 vec3 through=exp(-ext*(.78*length55));
 vec3 coefficient=vec3(.016,.055,.074);
 vec3 multiple=through*(room*coefficient+broadened*vec3(.42,.94,1.06));
 return probability*multiple*(1.-sun)*(.83+.59*spot);
}

// Approximate the core of the forward-scattering lobe separately from
// the broader chamber. The two sides of a folded path are in different
// directions even if they query the same equal-solid-angle sensor.
vec3 chamber57(vec3 w,vec3 low98){
 vec2 uv=.5+vec2(atan(w.x,-w.z)*.159154943,.5*w.y);
 uv.y=clamp(uv.y,1./32.,31./32.);
 vec3 core=textureLod(radiance_field,uv,1.65).rgb;
 return mix(low98,core,.48);
}
// Replace the unresolved blue-green floor where illumination is known.
// Isolate the lamp component so daylight and both traced sources survive.
vec3 baseline57(vec3 ambient,vec3 scatter,float through57,float confidence){
 float knee=.00078*max(.01,strength);
 float dark=knee/(knee+max(0.,dot(scatter,vec3(.2126,.7152,.0722))));
 float replaced=confidence*(.21+.79*dark*dark);
 return ambient-vec3(.0015,.0072,.011)*(.61*strength*through57*(1.-sun)*replaced);
}
// Near-lip and chamber light sampled in the same equal-area domain.
// The light near the lamp is not the light at a distant wall. Integrate
// a decaying near field plus a wider diffuse component away from the port.
// Sources carry RGB which has already been filtered along both legs.
vec3 cap_column52(vec3 close98,vec3 remote,vec3 chamber,float d,float reach,vec3 ext,vec4 return55,float support74,float share80){

 // Match the spatial support of the grip field. A large-angle mean
 // is a poor estimator of forward scatter where a bright rim encloses
 // a black return. Use the two actual directions of propagation.
 vec3 proximal=close98;
 // The grip probe sees opaque rock straight through this gas pocket.
 // Replace only the occupied solid angle with the folded radiance.
 proximal=mix(proximal,return55.rgb,return55.a);

 float near_len=(1.-exp(-.69*d))/.69;
 float leg_len=min(8.,reach);
 // Product of the absorption along the near leg and falloff of
 // the probe's spatial correlation away from the lamp.
 vec3 fade=exp(-(ext+vec3(.53))*d);
 vec3 photons=mix(proximal,chamber,.13)*near_len;
 // Integrate complementary near and distant contributions on the
 // reflected leg. Close to the cap favour the directional probe. As
 // spatial correlation decays, use a wider cone in the water column.
 vec3 broad=photons*vec3(.016,.027,.036);
 vec3 beta59=ext+vec3(.28);
 vec3 k59=beta59+vec3(1.35);
 vec3 localLeg59=(1.-exp(-k59*leg_len))/k59;
 vec3 wideLeg59=max(vec3(.0),(1.-exp(-beta59*leg_len))/beta59-localLeg59);
 // Use the residual solid angle of the forward lobe. The traced
 // illuminated patch already contributes its share via wallForward64.
 // Bound both kernels by the scattering left after water absorption.
 vec3 budget80=max(vec3(0.),ext-vec3(.193,.046,.010));
 vec3 core80=min(budget80,vec3(.016,.027,.036));
 vec3 wide80=min(budget80,vec3(.017,.128,.155)*(.11+.48*support74));
 vec3 far80=mix(remote,chamber,.13)*localLeg59*core80
            +mix(remote,chamber,.21+.21*support74)*wideLeg59*wide80;
 broad+=fade*far80*(1.-share80);
 return broad/(1.+dot(broad,vec3(.2126,.7152,.0722))/.022);}
// The transparent pass runs after the water quad. Reflected and refracted
// paths each apply the near column once. A miss preserves the original background.
// This remaining segment starts at the displaced surface and travels
// along its reflection. The primary column is integrated separately.
vec3 air_scatter(vec3 start,vec3 dir,float path,vec3 key,vec3 loss,mat3 view_to_world,vec3 drift,vec3 camera){
 vec3 medium53=cloud.xyz-camera-vec3(0.,.175,0.);
 vec3 relative53=view_to_world*start;
 float front53=length(start);
 float reference53=smoothstep(2.,15.,-camera.y-.5*(view_to_world*start).y);
 vec3 along53=view_to_world*dir;
 vec3 hand53=view_to_world*key;
 vec3 fill53=view_to_world*VIDEO_POS;
 vec3 sum=vec3(0.);
 int count=offline?24:12;
 float length_m=min(path,13.);
 float width=length_m/float(count);
 for(int i=0;i<count;i++){
  float q=(float(i)+.5)/float(count);
  float t=length_m*q;
  float ds=width;
  vec3 at=start+t*dir;
  vec3 light_ray=at-key;
  vec3 fill_ray=at-VIDEO_POS;
  float a=max(.0001,length(light_ray));
  float b=max(.0001,length(fill_ray));
  vec3 direct=volume_irradiance(beam_frame*light_ray,a,false,spot,ds*abs((beam_frame*dir).z));
  vec3 video=volume_irradiance(fill_coords()*fill_ray,b,true,spot,ds*abs((fill_coords()*dir).z));
  vec3 shift53=t*along53;
  vec3 world53=relative53+shift53;
  float mass=path_density((drift+world53)*INV_SPAN,ds*along53*INV_SPAN,ds);
  mass=mix(mass,MEAN_DENSITY,.14*(1.-silt));
  float middle53=-camera.y-.5*world53.y;
  vec3 factors53=smoothstep(vec3(2.),vec3(15.),middle53-.5*vec3(relative53.y,hand53.y,fill53.y))-reference53;
  vec3 diff53=vec3(.036,.017,-.006);
  vec3 la53=loss*(a+t)+diff53*(factors53.x*t+factors53.y*a);
  vec3 lb53=loss*(b+t)+diff53*(factors53.x*t+factors53.z*b);
  if(cloud.w>.001){
   direct*=sediment_beam47(medium53-relative53,shift53,hand53-relative53,t,a);
   video*=sediment_beam47(medium53-relative53,shift53,fill53-relative53,t,b);
  }
  vec3 l=direct*exp(-la53)*angular_return(clamp(-dot(dir,light_ray)/a,-1.,1.))
        *particle_tint53(front53+a+t,false,spot)*phase_colour53(false,spot,silt);
  l+=video*exp(-lb53)*angular_return(clamp(-dot(dir,fill_ray)/b,-1.,1.))
        *particle_tint53(front53+b+t,true,spot)*phase_colour53(true,spot,silt);
  sum+=l*(ds*mix(mass,1.,.19*silt));
 }
 return .25*(vec3(.010,.016,.020)+silt*vec3(.105,.085,.064))*sum;
}
// Approximate a finite emitting disk convolved with a smooth aperture.
// Use an ellipse in the ray's tangent plane. The projected minor axis
// shrinks by cos(incidence). The receiving shader is in pi-scaled units.
// A smoothstep rim of half width w has area pi*(1+w*w/5) for w<=1.
// Match the integrated power even for a source smaller than the blur.
float disc52(vec2 offset,float radius,float tilt,float variance){
 vec2 radii=radius*vec2(1.,tilt);
 vec2 axes=sqrt(radii*radii+4.*variance);
 float r=length(offset/axes);
 float w=clamp(2.22*sqrt(variance)/sqrt(axes.x*axes.y),.045,1.);
 float disk=1.-smoothstep(1.-w,1.+w,r);
 float norm=1./(axes.x*axes.y);
 float resolved=smoothstep(.24,1.66,radius*sqrt(tilt/variance));
 return norm*mix(2.*exp(-2.*r*r),disk/(1.+.2*w*w),resolved);
}
vec3 port_image(vec3 point,vec3 ray,vec3 water_normal,vec3 source,bool video,float variance,vec3 ext){
 vec3 incoming=point-source;
 float dist=max(.001,length(incoming));
 vec3 to_port=-incoming/dist;
 float align=dot(ray,to_port);
 if(align<.48 || dot(water_normal,to_port)<=0. || (video && !traced))return vec3(0.);
 mat3 transform52=video?fill_coords():beam_frame;
 vec3 local=transform52*incoming;
 float tilt=-local.z/dist;
 if(tilt<=.10)return vec3(0.);
 vec3 axis52=transpose(transform52)*vec3(0.,0.,-1.);
 vec3 across=cross(to_port,axis52);
 if(dot(across,across)<1.e-8)across=transpose(transform52)*vec3(1.,0.,0.);
 across=normalize(across);
 vec2 off=vec2(dot(ray,across),dot(ray,cross(to_port,across)));
 // Equal-area projection around the emitter centre.
 off*=sqrt(2./(1.+align));
 float window52=(video?.034:.0325)/dist;
 if(dot(off,off)>6.*window52*window52+26.*variance)return vec3(0.);
 float pupil=disc52(off,window52,tilt,variance);
 if(!video && spot<.5)
  pupil=.65*pupil+.35*disc52(off,.30*window52,tilt,variance);
 // The pupil in the equal-area chart has integral pi. Radiant
 // intensity maps to emitter radiance by dividing by projected area.
 // Do not apply the empirical volume-beam falloff a second time here.
 float seen=lamp_visibility(local,video,.008);
 if(seen<=.0001)return vec3(0.);
 vec3 energy88;
 if(video){
  energy88=(spot>.5?vec3(.69,.886,1.)*2.14:vec3(.753,.847,1.)*5.787376)*dish_weight(tilt,0.,true);
 }else{
  energy88=vec3(1.,.895,.797)*(spot>.5?1.07:7.60*flood_gain(tilt))*dish_weight(tilt,0.,false);
  if(spot>.5 && tilt>.8345 && volume_optics){
   float z88=-local.z;
   vec2 q88=.5+vec2(local.x,-local.y)/(1.32*optical_axis(z88));
   vec3 led88=z88<.15?near_window(q88,z88,1.):finite_source(q88,z88,1.);
   energy88+=vec3(1.093,.897,.722)*69.*led88;
  }
 }
 return energy88*exp(-ext*dist)*(seen*pupil/(PI*dist*dist));
}

// V13: resolve the two normals separately. Packets arrive as binary16
// converted to floats. The containers span 0x2000..0x5fff and their
// negatives. All values are finite, normal and exactly representable.
uint unpack89(float v){
 if(v==0.)return 0u;
 return ((floatBitsToUint(abs(v))-0x3c000000u)>>13u)+(v<0.?16384u:0u);
}
vec3 unfold89(vec2 p){
 if(any(greaterThan(abs(p),vec2(1.))))return vec3(0.);
 vec3 n=vec3(p,1.-abs(p.x)-abs(p.y));
 if(n.z<0.)n.xy=(1.-abs(n.yx))*vec2(p.x<0.?-1.:1.,p.y<0.?-1.:1.);
 return normalize(n);
}
vec3 dryAxis89(float code){
 if(code==0.)return vec3(0.);
 uint q=unpack89(code);
 vec2 p=vec2(float(q&127u),float((q>>7u)&127u));
 return unfold89(p*(2./127.)-1.);
}
vec3 ratios89(float code){
 uint q=unpack89(code);
 vec3 v=vec3(float(q&31u),float((q>>5u)&31u),float((q>>10u)&31u));
 return v/max(31.,dot(v,vec3(1.)));
}

// Each of the four texels carries a first-hit distance in metres.
// Reconstruct visibility separately from radiance near a silhouette.
// Bilinear depth here can be halfway between a ledge and a wall.
void interface54(vec2 uv,int slot,out vec4 hit0,out vec4 attr0,
                 out vec4 hit1,out vec4 attr1,out float split,out vec4 air,out float valid,out float coherence88,out vec3 front88,out vec3 roofN89,out vec3 lobe89,
                 out vec4 shift82,out vec4 dryD95,out vec4 dryW95,out vec2 dryF95){
 int width=textureSize(cap_light,0).x;
 vec2 screen=clamp(uv*float(width)-.5,vec2(0.),vec2(float(width)-1.0002));
 ivec2 base=ivec2(screen)+ivec2(0,4*width*slot);
 vec2 f=fract(screen);
 dryF95=f;dryW95=vec4(0.);dryD95=vec4(0.);
 vec4 weight=vec4((1.-f.x)*(1.-f.y),f.x*(1.-f.y),(1.-f.x)*f.y,f.x*f.y);
 vec4 wet[4];
 vec4 info[4];
 vec4 depth;
 vec4 visibility58;
 air=vec4(0.);
 valid=0.;
 float moment88=0.;
 front88=vec3(0.);
 roofN89=vec3(0.);lobe89=vec3(0.);
 const vec3 y89=vec3(.2126,.7152,.0722);
 for(int i=0;i<4;i++){
  ivec2 q=base+ivec2(i%2,i/2);
  wet[i]=texelFetch(cap_light,q,0);
  info[i]=texelFetch(cap_light,q+ivec2(0,2*width),0);
  vec4 trans=texelFetch(cap_light,q+ivec2(0,width),0);
  // The refracted ray starts in water, so the first ceiling can be
  // closer than the usual self-hit offset on a solid receiver.
  float w=weight[i]*step(.00014,trans.w);
  dryD95[i]=trans.w;
  dryW95[i]=w;
  air+=w*trans;
  vec4 mist89=texelFetch(cap_light,q+ivec2(0,3*width),0);
  front88+=w*mist89.rgb;
  // Decode before filtering. A bright partial hit must contribute
  // more to the light mixture than a fully shadowed neighbour.
  roofN89+=w*dryAxis89(mist89.w);
  lobe89+=w*dot(trans.rgb,y89)*ratios89(info[i].z);
  info[i].xyz=unfold89(info[i].xy);
  valid+=w;
  moment88+=w*trans.w*trans.w;
  depth[i]=wet[i].w;
  visibility58[i]=trans.r< -1. && trans.w==0.?-trans.r-1.:step(.65,depth[i]);
 }
 // Negative red is a wet occlusion marker, never an air return.
 // The sum is premultiplied by bilinear hit coverage. Undo that
 // weighting once for both metres and light before reprojection.
 // Leave coverage intact for the final Fresnel split.
 if(valid>1.e-6){
  air/=valid;
  dryW95/=valid;
  front88/=valid;
  roofN89/=valid;
  lobe89/=max(1.e-9,valid*dot(air.rgb,y89));
  float sigma88=sqrt(max(.0,moment88/valid-air.a*air.a));
  // Tiny relief may share a footprint. Separated surfaces cannot
  // supply relative detail from a fictitious intermediate point.
  coherence88=1.-smoothstep(.004+.016*air.a,.015+.054*air.a,sigma88);
 }else{
  air=vec4(0.);front88=vec3(0.);coherence88=0.;valid=0.;roofN89=vec3(0.);lobe89=vec3(0.);
 }
 // Integrate the depth distribution with a two-node quadrature rule.
 // In compact depth a distant miss has bounded leverage on the fit.
 // Both nodes depend only on contributors, so a tap entering the cell
 // at zero weight cannot change the group of an existing sample.
 vec4 unit83=vec4(1.);
 vec4 z83=depth/(depth+.47);
 float mean83=dot(weight,z83);
 vec4 u83=z83-mean83;
 vec4 second83=weight*u83*u83;
 float variance83=dot(second83,unit83);
 float half83=.5*dot(second83,u83)/max(1.e-10,variance83);
 float centre83=mean83+half83;
 float spread83=sqrt(max(0.,variance83+half83*half83));
 vec2 pair83=clamp(centre83+vec2(-spread83,spread83),vec2(.0),vec2(.999));
 vec2 metres83=.47*pair83/(1.-pair83);
 float cutoff83=1.047*metres83.x+.023;
 float tolerance83=max(.0001,cutoff83/(.47+cutoff83)-pair83.x);
 float separate83=smoothstep(.8,1.35,(pair83.y-pair83.x)/tolerance83);
 vec4 group83=separate83*smoothstep(vec4(-.18),vec4(.18),(z83-centre83)/tolerance83);
 vec4 remote=weight*group83;
 float fraction=clamp(dot(remote,unit83),0.,1.);
 vec4 near_w=(weight-remote)/max(1.e-7,dot(weight-remote,unit83));
 vec4 far_w=remote/max(1.e-7,fraction);
 // The finite visibility estimate describes two particular depth
 // classes. Use it continuously in proportion to their agreement.
 float mask54=fraction;
 vec4 labels58=step(vec4(.65),depth);
 float agree83=1.-smoothstep(.0,.08,dot(weight,abs(group83-labels58)));
 float both58=smoothstep(.0,.12,min(fraction,1.-fraction));
 float cover58=clamp(dot(weight,visibility58),0.,1.);
 mask54=mix(mask54,cover58,both58*agree83*smoothstep(.8,1.2,metres83.y));
 vec4 w0=near_w;
 vec4 w1=far_w;
 split=mask54;
 // The retained taps of a split bilinear footprint no longer have
 // their centroid on the current ray. Keep an offset for each layer.
 vec2 midA82=vec2(w0.y+w0.w,w0.z+w0.w);
 vec2 midB82=vec2(w1.y+w1.w,w1.z+w1.w);
 shift82=vec4(midA82-f,midB82-f)/float(width);
 hit0=vec4(0.);attr0=vec4(0.);hit1=vec4(0.);attr1=vec4(0.);
 for(int i=0;i<4;i++){
  hit0+=wet[i]*w0[i];attr0+=info[i]*w0[i];
  hit1+=wet[i]*w1[i];attr1+=info[i]*w1[i];
 }
}

// Resolve the same 1.92 m limestone survey and orientation used by
// strata.gdshader. Only the residual within the cap sample is missing.
// Transport the normal to the local frame before choosing projections.
uniform sampler2D pore54:filter_linear_mipmap,repeat_enable;
uniform sampler2D dye54:source_color,filter_linear_mipmap,repeat_enable;
// The secondary DXR material is stored before deposition in the
// per-triangle tag. Reconstruct a filtered mineral skin in world space
// at each distinct hit. The column radiance stored in info.w has not
// touched the rock, and must not be filtered by this skin.
uniform sampler3D front59:filter_linear_mipmap,repeat_enable;
uniform sampler3D veins59:filter_linear_mipmap,repeat_enable;
vec3 stoneFrame59(vec3 p){
 return vec3(.916*p.x+.401*p.z,p.y+.124*p.x-.182*p.z,.916*p.z-.401*p.x)/1.92;
}
float stoneHeight59(vec3 t,vec3 w,float mip59){
 return dot(vec3(textureLod(pore54,t.zy,mip59).a,textureLod(pore54,t.xz,mip59).a,
                 textureLod(pore54,t.xy,mip59).a),w);
}
// Follow the actual reflected viewing direction into the measured height
// field. One ray for each independently reconstructed rock layer; never
// march through a depth blended between the shelf and the far wall.
float occlude59(vec3 n,vec3 l,vec3 tc,vec3 w,float height,float v,float a){
 float nl=dot(n,l);
 vec3 rayL=stoneFrame59((l-nl*n)*(height/max(.19,nl)));
 float blocked=.0;
 for(int j=1;j<=4;j++){
  // A fixed endpoint in the pore used to discard a blocker as the
  // intersection crossed a height step. Integrate along the actual exit.
  float u=(float(j)-.5)*.25*v;
  float next=stoneHeight59(tc+u*rayL,w,a);
  blocked=max(blocked,smoothstep(.008,.078+.064*u,next+v-u-1.));
 }
 return blocked*smoothstep(.0,.16,nl);
}
vec3 ledge59(vec3 p,vec3 n,vec3 ray,vec3 l,vec3 fill59,vec2 mix59,vec3 w,float radius,float lod59,out vec3 access93){
 // xy are direct visibility (one value per lamp), z is the diffuse sky
 // fraction inside the pore. No height response outside the footprint.
 access93=vec3(1.);
 float mu=max(.0,-dot(ray,n));
 float gate=(1.-smoothstep(.0031,.011,radius))*smoothstep(.04,.22,mu);
 if(gate<=.00001)return p;
 // Project the slanted ray into the rock tangent. The shell extends
 // above and below the hit plane, giving a signed parallax correction.
 float height=.0105*gate;
 vec3 travel=(ray+n*mu)*(height/max(.135,mu));
 vec3 layer=stoneFrame59(p)+vec3(.419,.513,.152);
 vec3 shift=stoneFrame59(travel);
 float a=max(lod59,.46);
 bool cinema59=textureSize(cap_light,0).x>96;
 int steps=cinema59?8:4;
 float span59=length(shift)*1024.;
 if(span59>14.)steps=cinema59?16:8;
 // Limit aliasing when successive height queries are several texels apart.
 a=max(a,log2(max(1.,.76*span59/float(steps))));
 float v0=.0;
 float v1=1.;
 float dv=1./float(steps);
 for(int j=1;j<=steps;j++){
  float v=dv*float(j);
  float h=stoneHeight59(layer+(v-.5)*shift,w,a);
  if(v+h>=1.){v1=v;break;}
  v0=v;
 }
 for(int k=0;k<3;k++){
  float f=(v0+v1)*.5;
  if(f+stoneHeight59(layer+(f-.5)*shift,w,a)>=1.)v1=f;
  else v0=f;
 }
 float v=.5*(v0+v1);
 vec3 pp=p+(v-.5)*travel;
 vec3 tc=layer+(v-.5)*shift;
 // A ridge can hide the torch and still receive the video light.
 vec2 occluded=vec2(0.);
 if(mix59.x>0.)occluded.x=occlude59(n,l,tc,w,height,v,a);
 if(mix59.y>0.)occluded.y=occlude59(n,fill59,tc,w,height,v,a);
 float viewAO=1.-smoothstep(.14,.86,mu);
 float cavity=smoothstep(.39,.75,v);
 access93=vec3(vec2(1.)-.63*gate*occluded,1.-.29*gate*cavity*viewAO);
 return pp;
}
// Finite two-flux coating over a diffuse limestone backing. A and S are
// dimensionless absorption and scattering depths per crossing. Factor
// out exp(q) so opaque and near-transparent layers both stay finite.
vec3 coat62(vec3 A,vec3 S,vec3 rho){
 vec3 q2=A*(A+2.*S);
 vec3 q=sqrt(q2);
 vec3 e=exp(-q);
 // Divide the two-flux equations by q before evaluating them.
 // c = (1-exp(-2q))/q = 2 exp(-q) sinh(q)/q, including bare stone.
 vec3 thin67=2.*e*(1.+q2*(1./6.+q2/120.));
 vec3 c=mix(thin67,(1.-e*e)/max(q,vec3(.03)),step(vec3(.03),q));
 vec3 den=1.+e*e+(A+S)*c;
 vec3 r=S*c/den;
 vec3 t=2.*e/den;
 return r/rho+t*t/(1.-rho*r);
}
vec3 rind59(vec3 p,vec3 n,vec3 sight,vec3 lightDir,float radius,vec4 micro,vec4 base,float pocketDepth59,vec3 substrate62){
 mat3 grain=mat3(vec3(2.,14.,-5.),vec3(-10.,5.,10.),vec3(11.,2.,10.))*(1./15.);
 mat3 fold=mat3(vec3(.8,.0,.6),vec3(.36,.80,-.48),vec3(-.48,.60,.64));
 vec3 site=fold*p;
 vec3 lobes=site.zxy*vec3(.63,.56,.65)+.032*sin(6.1*site.yzx+vec3(.0,2.,4.));
 vec3 broken=grain*p;
 vec3 channel=broken.zxy*vec3(4.36,4.81,4.093)+.079*sin(18.7*broken.yzx);
 vec3 subgrain=7.35*broken.zxy+.11*sin(17.1*broken);
 float lod=clamp(log2(max(.08,radius*909.)),.0,7.);
 vec4 host=textureLod(front59,lobes,clamp(log2(max(.1,radius*126.)),0.,7.));
 vec4 flake=textureLod(front59,channel,lod);
 vec4 vein=textureLod(veins59,subgrain.yzx*.442+.011*flake.zxy,clamp(lod-.302,0.,7.));
 float voids=clamp(1.-micro.b/max(.38,base.b),-.18,.52);
 float bank=clamp(.52+.72*(host.b-.47)+.43*(flake.a-.48)+.32*(vein.g-.23),.09,.98);
 float ferric=clamp(.34*host.g+.42*host.b+.21*vein.g+.21*flake.b,.05,1.);
 // Effective material path in a porous, wet rind. Limit the grazing
 // path by the internal refracted angle. Local dissolution reveals
 // brighter grains on exposed ridges and shelters recessed specks.
 float mu=clamp(-dot(n,sight),0.,1.);
 float ml=clamp(dot(n,lightDir),0.,1.);
 vec2 cosines=vec2(mu,ml);
 vec2 inv=inversesqrt(vec2(1.)-.744*(1.-cosines*cosines));
 float path=.5*(inv.x+inv.y);
 float stain=.28+.72*smoothstep(.24,.76,ferric);
 float iron=path*(.48+.52*bank)*stain;
 // The sampled shelf is in the surficial weathered layer. The
 // constantly submerged stone has much less iron; never attribute
 // the entire long optical path to a surface pigment.
 float skin59=1.-smoothstep(.115,.59,pocketDepth59);
 float exposed59=smoothstep(-.012,.12,micro.a-base.a);
 vec3 loss=iron*mix(vec3(.071,.026,.033),vec3(.47,.38,1.64),skin59);
 loss*=1.-.25*exposed59;
 float dust59=.33*(host.b-.469)+.22*(vein.g-.231)+.16*(flake.r-.489);
 float porous=clamp(.31+1.64*voids+.35*(bank-.47)-.77*dust59,.045,1.2);
 float slope=.23*max(.0,inv.x-1.)+.15*max(.0,inv.y-1.);
 float column=path*porous*(.75+slope);
 // In the permanently submerged matrix there is no air/mineral
 // boundary at every void. The DXR substrate already carries its
 // diffuse colour. Keep differential mineral coverage while the
 // explicit micro.b/ref.b ratio below supplies the pore contrast.
 float bed64=max(.0,.35*(bank-.47)-.77*dust59);
 float soaked64=smoothstep(.115,.59,pocketDepth59);
 column=mix(column,path*bed64*(.75+slope),soaked64);
 float sheen59=pow(1.-mu,4.)*(.24+.76*exposed59);
 // Near the waterline the exposed calcite holds less mineral film
  // than a sheltered pore. Thin absorption and scattering together.
  // Use the resting water level, so deposits stay put under moving waves.
  float crest67=clamp(.70+.54*exposed59-.68*porous+.14*(vein.g-.25),.05,1.);
  float glaze67=1.-skin59*crest67;
  vec3 optical62=glaze67*(loss+vec3(.91,1.,1.13)*column);
 vec3 trans59;
 if(skin59>0.){
  // Increase the path through fine suspended mineral grains at a wet
  // margin. Ridges break through the crust. Coefficients are estimates.
  float bed62=.52*glaze67*skin59*path*(.47+.52*bank+.53*porous)*(1.-.42*exposed59);
  vec3 A=.5*optical62+bed62*vec3(1.01,.94,1.17);
  vec3 S=bed62*vec3(.046,.033,.009);
  vec3 rho=vec3(.24,.186,.111)*clamp(.82+.82*substrate62,vec3(.85),vec3(1.26));
  trans59=coat62(A,S,rho);
 }else{
  trans59=exp(-optical62);
 }
 return mix(trans59,vec3(1.),.46*sheen59);
}
// The cap sees a second submerged outcrop. Its granular substrate loses
// scattering contrast as pores fill, as on the directly visible bank.
// Use a ratio to the unfilled backing so the DXR irradiance, including
// the shadow of the lip, is never replaced by an assumed lamp flux.
vec3 soaked81(vec3 rho,float pores){
 vec3 a=1.-rho;
 vec3 k=.5*a*a;
 vec3 s=rho*(1.-pores);
 return vec3(1.-pores)/(s+k+sqrt(k*(k+2.*s)));
}
// Refract into the same wet mineral as half_path39. Optical depth is
// calibrated for two normal crossings. Average the transmittances of
// the lamp, fill and diffuse field, not the directions or path lengths.
float leg81(float mu){
 return .5*inversesqrt(.255+.745*mu*mu);
}
vec3 trans81(vec3 tau,float viewCos,vec2 litCos,vec2 weights){
 float leave=leg81(viewCos);
 vec3 key=exp(-tau*(leave+leg81(litCos.x)));
 vec3 fill=exp(-tau*(leave+leg81(litCos.y)));
 // Cosine-weighted diffuse irradiance has uniform mu squared.
 // Two-point Gauss quadrature on [0,1].
 vec3 soft=.5*(exp(-tau*(leave+leg81(.459700843)))+
               exp(-tau*(leave+leg81(.888073834))));
 return weights.x*key+weights.y*fill+(1.-dot(weights,vec2(1.)))*soft;
}
vec3 carbonate54(vec3 p,vec4 info,vec3 sight,vec3 power,vec3 incident,vec3 aux59,vec2 direct59,float radius,float pocketDepth59,vec3 proj59,int id72){
 float len=length(info.xyz);
 if(len<.18)return vec3(1.);
 vec3 N=info.xyz/len;
 vec3 n=vec3(.916*N.x+.401*N.z-.040602*N.y,.999857*N.y,.916*N.z-.401*N.x+.216436*N.y);
 vec3 w=n*n;
 w=w*w;
 w/=dot(w,vec3(1.));
 vec3 t=vec3(.916*p.x+.401*p.z,p.y+.124*p.x-.182*p.z,.916*p.z-.401*p.x)/1.92+vec3(.419,.513,.152);
 float a=clamp(log2(max(.0005,radius)*533.333),.05,4.85);
 vec3 fill59=normalize(aux59);
 vec3 L=normalize(incident);
 // The DXR payload contains combined light. Estimate the two source
 // weights from their separate profiles, visibility and incident cosines.
 // Leave low-frequency indirect light out of directional microshadows.
 vec2 nL59=max(vec2(0.),vec2(dot(N,L),dot(N,fill59)));
 vec2 weights59=nL59*direct59;
 weights59/=dot(weights59,vec2(1.12))+.013;
 vec3 mask93;
 vec3 local59=ledge59(p,N,sight,L,fill59,weights59,w,radius,a,mask93);
 t=stoneFrame59(local59.xyz)+vec3(.419,.513,.152);
 float b=max(4.25,a+1.63);
 vec4 tx=textureLod(pore54,t.zy,a);
 vec4 ty=textureLod(pore54,t.xz,a);
 vec4 tz=textureLod(pore54,t.xy,a);
 vec4 micro=tx*w.x+ty*w.y+tz*w.z;
 vec4 ref=textureLod(pore54,t.zy,b)*w.x+textureLod(pore54,t.xz,b)*w.y+textureLod(pore54,t.xy,b)*w.z;
 float colourLod93=clamp(log2(max(.00001,radius)*1066.6667),0.,5.85);
 vec3 col=textureLod(dye54,t.zy,colourLod93).rgb*w.x+textureLod(dye54,t.xz,colourLod93).rgb*w.y+textureLod(dye54,t.xy,colourLod93).rgb*w.z;
 vec3 broad=textureLod(dye54,t.zy,b+1.).rgb*w.x+textureLod(dye54,t.xz,b+1.).rgb*w.y+textureLod(dye54,t.xy,b+1.).rgb*w.z;
 vec3 grad=vec3(0.,tx.g-.5,tx.r-.5)*w.x+vec3(ty.r-.5,0.,ty.g-.5)*w.y+vec3(tz.r-.5,tz.g-.5,0.)*w.z;
 grad=vec3(.916*grad.x-.401*grad.z+.124*grad.y,grad.y,.916*grad.z+.401*grad.x-.182*grad.y);
 vec3 m=normalize(N+2.1*(grad-N*dot(N,grad)));
 vec2 dL59=max(vec2(0.),vec2(dot(m,L),dot(m,fill59)));
 float cosine=dot(weights59,mask93.xy*(.23+dL59)/(.23+nL59))
             +mask93.z*max(0.,1.-weights59.x-weights59.y);
 float shade=(.27+micro.b)/(.27+ref.b);
 vec3 ratio=(.046+col)/(.046+broad);
 vec3 residual=clamp(ratio*shade*cosine,vec3(.25),vec3(2.55));
 float solid=1.-clamp(info.w/max(.000001,dot(power,vec3(.2126,.7152,.0722))),0.,1.);
 vec3 layer59=rind59(local59.xyz,N,sight,(1.-dot(weights59,vec2(1.)))*N+weights59.x*L+weights59.y*fill59,radius,micro,ref,pocketDepth59,broad);
 float gate59=solid*smoothstep(.16,.81,len);
 vec3 detail59=mix(vec3(1.),residual,smoothstep(.02,.29,abs(dot(N,sight))));
 // Apply the sub-tile wet mineral layer to each surface return at its
 // own world-space hit. Do not modulate the in-water radiance.
 vec3 bed72=layer59*detail59*mix(vec3(1.),proj59,.64);
 if(pocketDepth59<.20){
  vec4 plane=cut55[id72];
  vec2 film72=vec2(0.);
  if(pocketDepth59<.048){
   float gap=gap55(p.xz,id72,plane);
   film72=fringe99(front59,p,vec2(gap,p.y-plane.y),radius,vec2(wall99(p.xz,id72,plane,gap),.98/286.));
  }
  float coat72=(1.-smoothstep(.091,.19,pocketDepth59))*(1.-film72.y);
  float facets72=clamp(.49+.51*(1.-micro.b)+.47*(.44-micro.a)+.31*(broad.g-.46),0.,1.);
  // Water level varies over the life of a shelf. Mineral retention
  // follows the submerged bed, thinning out where the face breaks.
  float fringe73=max(0.,length(p.xz-plane.xz)-.38*plane.w);
  float intact73=reach73(fringe73*fringe73+3.24*pocketDepth59*pocketDepth59);
  vec4 support81;
  vec2 site81=bank_conditions(p,support81);
  vec2 strata72=intact73*margin73(front59,p,pocketDepth59,radius,support81);
  float acc72=smoothstep(.215,.405,facets72+.26*(1.-abs(N.y)));
  float cover72=acc72*strata72.x;
  // The pigment pass below already multiplies the uncoated fraction.
  // Express the washed fraction conditionally to avoid doing it twice.
  float white83=min(1.,strata72.y/max(.0001,1.-cover72));
  bed72=mix(bed72,vec3(2.13,1.83,.95)*detail59,.98*white83);
  // The attenuation inside a coated patch is exponential. The
  // footprint contains uncovered stone as well as covered stone.
  // A residual carbonate fraction returns light through the patina.
  vec3 dark73=exp(-vec3(4.75,4.92,5.29));
  bed72*=mix(vec3(1.),dark73,cover72);
  float eye81=clamp(-dot(N,sight),.0,1.);
  vec2 source81=clamp(nL59,vec2(0.),vec2(1.));
  vec3 tau81=vec3(.98,1.23,1.96)*coat72*(.49+.24*(1.-micro.b));
  float hollow81=clamp(1.-micro.b/max(.38,ref.b),-.18,.50);
  // Sample the same sparse bank as a direct view. A low mean normal
  // can represent both faces of a thin fin. Do not smear a deposit
  // from the opposite face onto the exposed edge.

  vec3 orient81=2.*support81.xyz-1.;
  float length81=length(orient81);
  float agree81=dot(N,orient81)/max(.001,length81);
  float bounded81=smoothstep(.57,.88,length81)*smoothstep(.63,.925,agree81);
  float shelter81=1.-smoothstep(.29,.716,site81.x-.17*site81.y);
  float worn81=smoothstep(.524,.889,.72*support81.a+.19*site81.x-.032*site81.y+.071+.57*(micro.a-.5));
  float lee81=smoothstep(.32,.88,site81.y);
  float abrasion81=worn81*smoothstep(.34,.71,site81.x);
  float bed81=coat72*intact73;
  float matrix81=clamp(.235+.36*facets72+.48*hollow81,.0,.79);
  float pores81=bed81*matrix81*(1.-.74*abrasion81);
  // Oxide and fine mud remain in leeward pockets. Broken laminae
  // and scoured faces lose the film. Stop when the aged crust starts.
  float retained81=smoothstep(.30,.74,.43*shelter81+.26*lee81+.24*facets72
                   +.32*hollow81+.18*(micro.a-.49));
  float loading81=bed81*(1.-cover72)*(1.-strata72.y)*bounded81*retained81;
  tau81=tau81*(1.-.47*bed81*abrasion81)+vec3(.63,.675,.74)*loading81;
  vec3 ground81=vec3(.24,.186,.111)*clamp(.82+.82*broad,vec3(.85),vec3(1.26));
  vec3 mantle81=soaked81(ground81,pores81)*trans81(tau81,eye81,source81,weights59);
  // Rays glancing off exposed grains need not cross the pore filling.
  // Use the external Fresnel term as a bound for unresolved surface
  // return in the DXR radiance. Preserve the traced lobe rather than
  // adding another source. Microcavities reduce the open fraction.
  float eta81=sqrt(.745);
  float ct81=sqrt(.255+.745*eye81*eye81);
  float rs81=(eta81*eye81-ct81)/(eta81*eye81+ct81);
  float rp81=(eye81-eta81*ct81)/(eye81+eta81*ct81);
  float edge81=.5*(rs81*rs81+rp81*rp81);
  float grain81=clamp(.69+.35*abrasion81-.66*hollow81-.22*loading81,.0,1.);
  float skim81=edge81*grain81*bed81*(1.-cover72);
  bed72=mix(bed72*mantle81,vec3(.84),skim81);
  bed72=mix(bed72,vec3(.008,.011,.014),film72.x);
  // host detail remains visible through the eroded area.
 }
 bed72*=surface94(remnant90(front59,p,N,radius),rind91(front59,p,N,radius));
 return mix(vec3(1.),bed72,gate59);
}
// Gradient of a gravity-capillary height field. Distances in metres,
// omega^2 = g |k| + sigma |k|^3 / rho. Short waves have less slope
// energy, with sub-pixel filtering over the housing shutter.
uniform sampler2D shelter58:filter_nearest,repeat_disable;
float read58(ivec2 p,int id){
 ivec2 q=96*ivec2(id%16,id/16)+clamp(p,ivec2(0),ivec2(95));
 return dot(texelFetch(shelter58,q,0).rg,vec2(1.,256.))*(1./257.);
}
// C2 cubic B-spline reconstruction. Pinned surface height is A(x,z)*h.
// Use the derivatives of the same interpolant for the ray, both light
// connections and the reflected beam divergence.
struct Envelope58 {
 float a;
 vec2 g;
 vec3 c;
};
void weights58(float x,out vec4 v,out vec4 d,out vec4 dd){
 float y=1.-x;
 v=vec4(y*y*y,4.-6.*x*x+3.*x*x*x,4.-6.*y*y+3.*y*y*y,x*x*x)/6.;
 d=vec4(-.5*y*y,-2.*x+1.5*x*x,2.*y-1.5*y*y,.5*x*x);
 dd=vec4(y,3.*x-2.,3.*y-2.,x);
}
Envelope58 envelope58(vec2 q,int id){
 vec4 plane=cut55[id];
 float r=96./plane.w;
 vec2 u=(q-plane.xz)*r+47.5;
 ivec2 p=ivec2(floor(u))-ivec2(1,1);
 vec4 x,y,dx,dy,xx,yy;
 weights58(fract(u.x),x,dx,xx);
 weights58(fract(u.y),y,dy,yy);
 vec4 v,d,h;
 for(int j=0;j<4;j++){
  ivec2 ij=p+ivec2(0,j);
  vec4 row=vec4(read58(ij,id),read58(ij+ivec2(1,0),id),
                read58(ij+ivec2(2,0),id),read58(ij+ivec2(3,0),id));
  v[j]=dot(x,row);
  d[j]=dot(dx,row);
  h[j]=dot(xx,row);
 }
 Envelope58 e;
 e.a=dot(y,v);
 e.g=vec2(dot(y,d),dot(dy,v))*r;
 e.c=vec3(dot(y,h),dot(dy,d),dot(yy,v))*(r*r);
 return e;
}
// Heights, metric slopes and symmetric Hessian (xx,xz,zz) of the same
// finite-fetch capillary field on the camera and emitter paths.
uniform vec4 first75[160];
uniform vec4 second75[160];
// A short gravity-capillary wave train radiated when gas joins a
// pocket. Packed inputs are world xz, age in seconds and displaced
// height in metres. The two branches disperse at their own group speeds.
struct Packet75 {
 float z;
 vec2 g;
 vec3 h;
 float speed;
 vec2 rate;
};
void radial75(inout Packet75 acc,vec2 u,float d,float age,float a,float da,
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
 acc.h+=gain75*((frr-tangent75)*u.xxy*u.xyy+tangent75*vec3(1.,0.,1.));
 acc.speed+=area75*(da*f+a*ft);
 acc.rate+=area75*(da*fr+a*frt)*u;
}
void pulse75(inout Packet75 acc,vec2 q,vec4 event75,vec3 lens75){
 float age=event75.z;
 if(event75.w<=0. || age<=0. || age>=1.20)return;
 vec2 delta75=q-event75.xy;
 float ss75=dot(delta75,delta75);
 if(ss75>.171)return;
 float d=sqrt(ss75+.000144);
 vec2 u=delta75/d;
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
Packet75 impact75(vec2 q,int id75,vec3 lens75){
 Packet75 res75;
 res75.z=0.;res75.g=vec2(0.,0.);res75.h=vec3(0.,0.,0.);
 res75.speed=0.;res75.rate=vec2(0.,0.);
 pulse75(res75,q,first75[id75],lens75);
 pulse75(res75,q,second75[id75],lens75);
 return res75;
}
struct Wave57 {
 float drive72;
 float driveRate84;
 float speed68;
 vec2 rate68;
 float fetch68;
 float z;
 vec2 g;
 vec3 c;
};
// Independent submerged and near-surface forcing. The second
// source has a 32 mm RMS radius per axis. The three wave sums
// use the same power per mode (see source72.py).
void mode57(inout Wave57 s,vec2 q,float t,float seed,float span,vec2 k,
            float omega,float theta,float offset,float amp,float scale2){
 float phase=dot(q,k)-omega*t+theta+offset*seed;
 float a=amp*span*inversesqrt(span*span+scale2);
 float h=a*sin(phase);
 s.z+=h;
 s.g+=a*cos(phase)*k;
 s.speed68-=omega*a*cos(phase);
 s.rate68+=omega*h*k;
 s.c-=h*k.xxy*k.xyy;
}
Wave57 surface57(vec2 q,float t,float seed){
 float span=max(.015,(widths54[clamp(int(seed),0,511)]-.001)/1.053);
 Wave57 s;
 s.speed68=0.;
 s.rate68=vec2(0.,0.);
 s.z=0.;
 s.g=vec2(0.,0.);
 s.c=vec3(0.,0.,0.);
 // Split long-wave elevation power across opposing directions within
 // each fetch band. Each companion uses its own capillary dispersion.
 mode57(s,q,t,seed,span,vec2(7.80000,3.40000),9.138729,0.830000,1.010000,0.000727374639,1.48453028);
 mode57(s,q,t,seed,span,vec2(2.40000,-11.80000),10.874519,1.930000,2.664000,0.000517560560,0.74124132);
 mode57(s,q,t,seed,span,vec2(-13.60000,-6.40000),12.153096,5.230000,1.318000,0.000496013168,0.47574359);
 mode57(s,q,t,seed,span,vec2(-6.30000,18.80000),13.966936,4.446815,2.972000,0.00036891132,0.27339555);
 mode57(s,q,t,seed,span,vec2(27.40000,10.70000),17.041576,5.863630,1.626000,0.00023949675,0.12421842);
 mode57(s,q,t,seed,span,vec2(16.80000,-34.10000),19.414287,3.197260,3.280000,0.00016397601,0.07437804);
 mode57(s,q,t,seed,span,vec2(-50.40000,25.75000),23.841453,2.730890,1.934000,0.00005971179,0.03355371);
 mode57(s,q,t,seed,span,vec2(-12.50000,-62.80000),25.441424,4.464520,3.588000,0.00004420664,0.02621406);
 mode57(s,q,t,seed,span,vec2(83.80000,28.60000),30.317932,2.114965,2.242000,0.00002282370,0.01370848);
 mode57(s,q,t,seed,span,vec2(-64.80000,108.00000),37.161869,1.965410,3.896000,0.00001343349,0.00677550);
 mode57(s,q,t,seed,span,vec2(9.80000,-164.00000),43.983498,4.015855,2.550000,0.00000723660,0.00398191);
 mode57(s,q,t,seed,span,vec2(216.00000,-38.00000),54.032207,1.983115,1.204000,0.00000285795,0.00223451);
 mode57(s,q,t,seed,span,vec2(-5.75000,-1.70000),7.670518,2.472000,2.852000,0.000551464708,1.48453028);
 mode57(s,q,t,seed,span,vec2(-1.70000,8.95000),9.456445,4.950000,1.281000,0.000363229190,0.74124132);
 mode57(s,q,t,seed,span,vec2(9.18000,6.43000),10.490573,3.167000,2.131000,0.000317002751,0.47574359);
 Packet75 ripple75=impact75(q,int(seed),vec3(0.,0.,0.));
 s.z+=ripple75.z;
 s.g+=ripple75.g;
 s.c+=ripple75.h;
 s.speed68+=ripple75.speed;
 s.rate68+=ripple75.rate;
 s.driveRate84=s.speed68;
 s.drive72=s.z;
 Envelope58 e= envelope58(q,int(seed));
 vec3 cross58=s.g.xxy*e.g.xyy+s.g.xyy*e.g.xxy;
 s.c=s.c*e.a+e.c*s.z+cross58;
 s.g=s.g*e.a+e.g*s.z;
 s.rate68=s.rate68*e.a+e.g*s.speed68;
 s.speed68*=e.a;
 s.fetch68=e.a;
 s.z*=e.a;
 return s;
}
// A fixed pixel sees a different world ray at each end of the shutter.
// All vectors here are full signed sweeps, not variances or rates.
struct Sweep84 {
 vec3 direction;
 vec3 point;
 vec2 slope;
};
vec3 drift84(vec3 I,vec3 N,vec3 R,vec3 wall,vec3 P,vec2 H,vec3 dI,float distanceR){
 vec3 G=vec3(H.x,0.,H.y);
 vec3 dN=(-N.y)*(G-N*dot(G,N));
 vec3 dR=dI-2.*(N*(dot(dI,N)+dot(I,dN))+dot(I,N)*dN);
 vec3 B=P+distanceR*dR;
 float cosine=dot(wall,R);
 return B-R*(dot(B,wall)*sign(cosine)/max(.19,abs(cosine)));
}
// Follow one pixel to the *reflecting* rock.
// U is a differential on the nominal water plane.
// The perturbed surface displaces the hit along the incident ray. No
// screen-space differentiation across unrelated DXR hits or silhouettes.
vec3 rockDelta69(Wave57 surf,vec3 I,vec3 N,vec3 R,vec3 wall,vec2 U,
                 float invDepth,float distanceR){
 float rise=dot(surf.g,U)/max(.08,I.y-dot(surf.g,I.xz));
 vec3 P=vec3(U.x,0.,U.y)+I*rise;
 vec2 H=vec2(dot(surf.c.xy,P.xz),dot(surf.c.yz,P.xz));
 vec3 dI=(P-I*dot(P,I))*invDepth;
 return drift84(I,N,R,wall,P,H,dI,distanceR);
}
// Re-intersect the tangent plane of a submerged hit with the eye's
// reflected ray. du is an offset on the ACTUAL cap grid. Its vertical
// differential comes from the wave gradient, not the nominal eye ray.
float focus82(Wave57 surf,vec3 I,vec3 N,vec3 R,vec3 W,vec2 du,
              float eye,float D,float adjacent){
 float norm82=length(W);
 float gate=smoothstep(.55,.94,norm82)*smoothstep(.016,.048,adjacent)
            *(1.-smoothstep(.5,1.,D));
 if(gate<=.0 || D<=.0)return D;
 W/=norm82;
 float facing=-dot(W,R);
 if(facing<=.12)return D;
 vec3 P=vec3(du.x,dot(surf.g,du),du.y);
 vec2 H=vec2(dot(surf.c.xy,du),dot(surf.c.yz,du));
 vec3 G=vec3(H.x,0.,H.y);
 vec3 dN=(-N.y)*(G-N*dot(G,N));
 vec3 dI=(P-I*dot(I,P))/max(.001,eye);
 vec3 dR=dI-2.*(N*(dot(dI,N)+dot(I,dN))+dot(I,N)*dN);
 float correction=-dot(W,P+D*dR)/facing;
 float bound=min(.22*D,.032);
 return D+gate*smoothstep(.12,.34,facing)*clamp(correction,-bound,bound);
}
float rockCone69(Wave57 surf,vec3 I,vec3 N,vec3 R,vec3 wall,vec2 u,vec2 v,
                 float depthI,float distanceR,float edgeDistance,float planar,Sweep84 shutter){
 float len=length(wall);
 float valid=smoothstep(.013,.028,edgeDistance)*smoothstep(.18,.81,len);
 if(valid<.001)return planar;
 wall/=len;
 float invD=1./max(.12,depthI);
 vec3 dx=rockDelta69(surf,I,N,R,wall,u,invD,distanceR);
 vec3 dy=rockDelta69(surf,I,N,R,wall,v,invD,distanceR);
 vec3 st=drift84(I,N,R,wall,shutter.point,shutter.slope,shutter.direction,distanceR);
 // Keep the previous footprint as a lower bound for tiled transport,
 // and cap an unresolved grazing footprint at two extra mip levels.
 float span=.70*sqrt(max(dot(dx,dx),dot(dy,dy))+dot(st,st));
 return mix(planar,clamp(span,planar,4.*planar),valid);
}
// The interface is pin(s) h(x,t) + bend(s,t). Use its signed
// Hessian along each pixel ray. Near the wall, the second derivative
// of the 9 mm pin can cancel or reinforce the contact curvature.
vec2 slopeDifferential88(Wave57 field,vec2 delta,vec2 gradGap,vec2 slope88,
                         float gap88,float pin88,float contact88,vec3 V){
 vec2 dx=delta-V.xz*(dot(slope88,delta)/max(.08,-V.y+dot(slope88,V.xz)));
 vec2 dG=pin88*vec2(dot(field.c.xy,dx),dot(field.c.yz,dx));
 float ds=dot(gradGap,dx);
 if(gap88>.004 && gap88<.013){
  float r=(gap88-.004)/.009;
  float dp=6.*r*(1.-r)/.009;
  float ddp=6.*(1.-2.*r)/(.009*.009);
  dG+=dp*(ds*field.g+dot(field.g,dx)*gradGap)+ddp*field.z*ds*gradGap;
 }
 return dG+contact88*ds*gradGap;
}
// Transform a change in slope to a change in unit surface normal.
vec3 dNormal88(vec3 N,vec2 change){
 vec3 tangent=vec3(change.x,0.,change.y);
 return (-N.y)*(tangent-N*dot(tangent,N));
}
// Differential of incidence at the displaced surface. dx68,dy68
// are measured on the nominal plane, slope derivatives on the wave.
float footprint68(Wave57 surf,vec3 V,vec3 N,float ci,float dist68,vec2 dx68,vec2 dy68,float pin68,Sweep84 shutter,vec2 fx88,vec2 fy88,float shutter88Gap){
 vec2 jac68=(V.xz-ci*N.xz)*(-N.y);
 vec2 dir88=(ci*V.xz-N.xz)/max(.06,dist68);
 vec2 pixel68=vec2(dot(dir88,dx68)+dot(jac68,fx88),dot(dir88,dy68)+dot(jac68,fy88));
 float shutter68=dot(jac68,shutter.slope)-dot(N,shutter.direction);
 float micro68=pin68*surf.fetch68;
 float var68=(dot(pixel68,pixel68)+shutter68*shutter68)/12.
           +.000011*micro68*micro68*dot(jac68,jac68);
 float edge88=1.-smoothstep(.013,.028,shutter88Gap);
 return clamp(3.553778*ci*sqrt(5.*var68),.00025,mix(.054,.245,edge88));
}

// Screen-space refinement of the dry-side hit. The depth texture and
// pre-water HDR radiance share the opaque projection. A miss or occluder
// must not drag colour from the viewport border or a passing light rig.
vec4 first55(vec3 point,vec3 ray,float hint_m,mat4 proj,mat4 iproj,out float length55){
 length55=.0;
 // The reverse-Z march must begin in water, in front of a receiver.
 // Otherwise its first interval would converge on a foreground rock.
 vec4 start72=proj*vec4(point+.00015*ray,1.);
 if(start72.w<=.01)return vec4(0.);
 vec2 at72=.5+.5*start72.xy/start72.w;
 if(any(lessThanEqual(at72,vec2(.001)))||any(greaterThanEqual(at72,vec2(.999))))return vec4(0.);
 if(textureLod(rock_depth,at72,0.).r>=start72.z/start72.w)return vec4(0.);
 float lo=.00015;
 float hi=0.;
 vec2 st=vec2(0.);
 float valid=.0;
 // Increasing steps through the first 60 cm. Refine the first crossing
 // rather than applying a normal-dependent offset to unrelated pixels.
 for(int i=0;i<11;i++){
  float t=.003*float(i+1)*float(i+1)+.00021*float(i*i*i);
  vec3 x=point+t*ray;
  vec4 clip=proj*vec4(x,1.);
  if(clip.w<.01)return vec4(0.);
  vec2 uv=.5+.5*clip.xy/clip.w;
  if(any(lessThanEqual(uv,vec2(.001))) || any(greaterThanEqual(uv,vec2(.999))))return vec4(0.);
  float depth=textureLod(rock_depth,uv,0.).r;
  if(depth>=clip.z/clip.w){
   hi=t;
   break;
  }
  lo=t;
 }
 if(hi==.0)return vec4(0.);
 for(int i=0;i<5;i++){
  float t=.5*(lo+hi);
  vec4 clip=proj*vec4(point+t*ray,1.);
  vec2 uv=.5+.5*clip.xy/clip.w;
  if(textureLod(rock_depth,uv,0.).r>=clip.z/clip.w)hi=t;
  else lo=t;
 }
 vec3 x=point+ray*.5*(lo+hi);
 vec4 clip=proj*vec4(x,1.);
 st=.5+.5*clip.xy/clip.w;
 vec2 border=min(st,1.-st);
 valid=smoothstep(.001,.015,min(border.x,border.y));
 float depth=textureLod(rock_depth,st,0.).r;
 vec4 h=iproj*vec4(st*2.-1.,depth,1.);
 vec3 actual=h.xyz/max(.0001,h.w);
 float pitch72=2.*clip.w/(max(.01,abs(proj[1][1]))*float(textureSize(rock_depth,0).y));
 float band72=clamp(1.15*pitch72+.5*(hi-lo),.00055,.009);
 valid*=1.-smoothstep(band72,min(.026,3.6*band72+.0006),length(actual-x));
 if(hint_m>.001)valid*=1.-smoothstep(.012,.048,abs(hint_m-hi));
 length55=.5*(lo+hi);
 return vec4(textureLod(rock_scene,st,.21).rgb,valid);
}
vec4 roof51(vec3 point,vec3 ray,float hint_m,mat4 proj,mat4 iproj){
 float length55;
 return first55(point,ray,hint_m,proj,iproj,length55);
}
// The DXR atlas integrates source visibility and low-frequency albedo
// over a patch. Recover only detail smaller than that patch at the
// physical hit, without receiving unrelated light through a shadow.
vec3 relief51(vec3 v,mat4 proj,mat4 iproj,vec3 location,float footprint_m){
 vec4 c=proj*vec4(v,1.);
 float lod=clamp(log2(max(.0002,footprint_m)*1300.),.25,4.4);
 vec2 pos=(location.xz+vec2(.36,-.77)*location.y)/1.54;
 vec3 fine=textureLod(mineral,pos,lod).rgb;
 vec3 coarse=textureLod(mineral,pos,lod+2.9).rgb;
 vec3 base=clamp((fine+.043)/(coarse+.043),vec3(.46),vec3(1.74));
 base=mix(vec3(1.),base,.68);
 if(c.w<.01)return base;
 vec2 uv=.5+.5*c.xy/c.w;
 vec2 edge=min(uv,1.-uv);
 float conf=smoothstep(.008,.036,min(edge.x,edge.y));
 if(conf<=.0)return base;
 // Validate each depth independently. A bilinear depth would put a
 // receiver in empty space between occluding and occluded surfaces.
 ivec2 grid83=textureSize(rock_depth,0);
 vec2 local83=uv*vec2(grid83)-.5;
 ivec2 base83=ivec2(floor(local83));
 vec2 f83=fract(local83);
 vec4 w83=vec4(1.-f83.x,f83.x,1.-f83.x,f83.x)*vec4(1.-f83.y,1.-f83.y,f83.y,f83.y);
 float visible83=0.;
 vec4 axis83=iproj*vec4(uv*2.-1.,.0,1.);
 for(int j83=0;j83<4;j83++){
  ivec2 tex83=base83+ivec2(j83%2,j83/2);
  float z83=texelFetch(rock_depth,clamp(tex83,ivec2(0),grid83-1),0).r;
  vec4 pos83=axis83+iproj[2]*z83;
  float err83=length(pos83.xyz/max(1.e-5,pos83.w)-v);
  visible83+=w83[j83]*(1.-smoothstep(.008,.045,err83));
 }
 conf*=visible83;
 if(conf<=.0)return base;
 // The source is on a different leg of the optical path. Project
 // the reflected cone back into that image before borrowing contrast.
 float metres83=2.*c.w/max(.01,abs(proj[1][1])*float(grid83.y));
 float mip83=clamp(log2(max(.0002,footprint_m)/metres83),.38,3.5);
 vec3 lit=textureLod(rock_scene,uv,mip83).rgb;
 vec3 low=textureLod(rock_scene,uv,3.5).rgb;
 vec3 ratio=clamp((lit+.035)/(low+.035),vec3(.21),vec3(2.1));
 return mix(base,ratio,conf*.85);
}
void vertex(){
 position=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
}
// Integrate the forward part of the wall's radiance over the water
// segment from the reflector to the wet hit, independently per layer.
// An aperture in the tangent plane limits the angular coherence of a
// Lambertian patch. Its projected radius contracts at grazing incidence.
vec3 wallForward64(vec3 signal64,vec4 attr64,vec3 dir64,float L64,vec3 beta64,float radius64,out float share80){
 share80=.0;
 float lengthN=length(attr64.xyz);
 if(lengthN<.2 || L64<.01)return signal64;
 float mu64=clamp(-dot(dir64,attr64.xyz)/lengthN,0.,1.);
 float patch64=radius64*sqrt(mu64);
 // The two Gauss pairs use distances measured from the emitting patch.
 vec4 x64=L64*vec4(.06943184,.33000948,.66999052,.93056816);
 vec4 cos64=min(vec4(1.),x64*inversesqrt(x64*x64+patch64*patch64));
 vec4 hg64=clamp((1.91-.1719*inversesqrt(1.8281-1.82*cos64))/1.82,vec4(0.),vec4(.9));
 float share64=dot(hg64,vec4(.17392742,.32607258,.32607258,.17392742));
 // The direct and mirror lamp columns are already in the volume term.
 float y64=dot(signal64,vec3(.2126,.7152,.0722));
 float rock64=smoothstep(.2,.8,lengthN)*clamp(1.-attr64.w/max(y64,1.e-6),.0,1.);
 share80=share64*smoothstep(.2,.8,lengthN);
 vec3 residual64=max(vec3(.0),beta64-vec3(.193,.046,.010));
 vec3 b64=min(.86*residual64,vec3(.092,.086,.067)+silt*vec3(.25,.21,.17));
 return signal64*(1.+rock64*.953*share64*L64*b64);
}
vec3 snell95(vec3 I,vec3 N,vec3 di,vec3 dn,float ct){
 float ci=max(0.,-dot(I,N));
 float dc=-dot(di,N)-dot(I,dn);
 float eta=1.333;
 return eta*di+(eta*ci-ct)*dn+(eta-eta*eta*ci/max(.066,ct))*dc*N;
}
// Affine range correction for one grid step at the water surface.
// The grid is regular in world XZ. Move the hit along the free wave,
// differentiate its normal, then refract the changed eye direction.
vec2 chart95(Wave57 surf,vec3 I,vec3 N,vec3 W,vec2 offset95,
             float ct,float distance95,float projection95){
 vec3 dp=vec3(offset95.x,dot(surf.g,offset95),offset95.y);
 vec2 change=vec2(dot(surf.c.xy,offset95),dot(surf.c.yz,offset95));
 vec3 di=(dp-I*dot(I,dp))/max(.004,distance95);
 vec3 dt=snell95(I,N,di,dNormal88(N,change),ct);
 return vec2(dot(W,dp),dot(W,dt))/projection95;
}
// Project each first hit to the centre ray before checking the spread.
// Angle, capillary contact and normal agreement gate the approximation.
// Radiance, foreground scattering and hit coverage are never rescaled.
vec2 roof95(Wave57 surf,vec3 I,vec3 N,vec3 T,vec3 normal95,float ct,
            float distance95,float gap95,float cell95,vec4 depth95,
            vec4 weights95,vec2 f,vec2 raw95){
 float concentration95=length(normal95);
 vec3 W=normal95/max(1.e-6,concentration95);
 float q=dot(W,T);
 float trust95=smoothstep(.12,.34,-q)*smoothstep(.86,.98,concentration95)
              *smoothstep(.013,.028,gap95)*smoothstep(.12,.34,ct);
 if(trust95<=.0 || cell95<=.0 || raw95.x<=.0)return raw95;
 vec2 ax95=chart95(surf,I,N,W,vec2(cell95,0.),ct,distance95,q);
 vec2 az95=chart95(surf,I,N,W,vec2(0.,cell95),ct,distance95,q);
 vec4 x95=vec4(0.,1.,0.,1.)-f.x;
 vec4 z95=vec4(0.,0.,1.,1.)-f.y;
 vec4 diff95=x95*(ax95.x+depth95*ax95.y)+z95*(az95.x+depth95*az95.y);
 vec4 bound95=min(vec4(.060),.30*max(depth95,vec4(0.)));
 vec4 range95=depth95+trust95*clamp(diff95,-bound95,bound95);
 float mean95=dot(weights95,range95);
 vec4 residual95=range95-mean95;
 float sigma95=sqrt(max(0.,dot(weights95,residual95*residual95)));
 float confidence95=1.-smoothstep(.004+.016*mean95,.015+.054*mean95,sigma95);
 return vec2(mean95,confidence95);
}
// Ray differentials evaluated at the dry hit. The wave displaces each
// pixel and turns its normal. Near the critical angle the refraction
// stretches the pupil even if the footprint on the water is small.
vec3 throw89(vec3 I,vec3 N,vec3 T,vec3 face,float ct,float distance89,
             vec3 dp,vec3 di,vec3 dn){
 vec3 dt=snell95(I,N,di,dn,ct);
 vec3 end89=dp+distance89*dt;
 return end89-T*(dot(face,end89)/min(-.085,dot(face,T)));
}
vec3 pixel89(vec2 x,vec2 slope,vec2 change,vec3 I,vec3 N,vec3 T,vec3 face,
             float ct,float d,float range89){
 vec3 base=vec3(x.x,0.,x.y);
 vec3 di=(base-I*dot(base,I))/max(.004,d);
 vec3 dp=base+I*(dot(slope,x)/max(.08,I.y-dot(slope,I.xz)));
 return throw89(I,N,T,face,ct,range89,dp,di,dNormal88(N,change));
}
// Incident direction on the air side of the lamp connection. This
// planar directional approximation affects local normals only. DXR
// already integrated actual power and visibility on the moving wave.
vec3 sourceDir89(vec3 hit,vec3 source,float level){
 vec2 delta=source.xz-hit.xz;
 float horizontal=length(delta);
 float air=max(.00015,hit.y-level);
 float water=max(.0003,level-source.y);
 float lo=0.,hi=min(horizontal,1.135*water);
 for(int i=0;i<14;i++){
  float a=.5*(lo+hi);
  float b=horizontal-a;
  if(1.333*a*inversesqrt(water*water+a*a)>b*inversesqrt(air*air+b*b))hi=a;
  else lo=a;
 }
 vec2 q=delta*((horizontal-.5*(lo+hi))/max(.000001,horizontal));
 return normalize(vec3(q.x,-air,q.y));
}
// Filter the pore and colour scans in the same 1.92 m frame as the
// actual rock. A screen-space brightness ratio cannot recover a part
// of the ledge that is visible exclusively through the refracted ray.
vec3 limestone89(vec3 p,vec3 ray,vec3 N,vec3 shares,vec3 primary,vec3 fill,
                 float level,vec3 dx,vec3 dy,vec3 ds){
 vec3 n=vec3(.916*N.x+.401*N.z-.040602*N.y,.999857*N.y,.916*N.z-.401*N.x+.216436*N.y);
 vec3 w=n*n;
 w=w*w;
 w/=max(.0001,dot(w,vec3(1.)));

 // Resolve the same material at the same time and position along
 // each transmitted ray. A screen-space colour already includes the
 // other light path, so its highlights must not be applied again.
 vec3 u=stoneFrame59(dx),v=stoneFrame59(dy),z=stoneFrame59(ds);
 bool cinema92=textureSize(cap_light,0).x>96;
 int intervals92=cinema92?5:3;
 int cells92=cinema92?4:1;
 float dt=1./float(intervals92);
 float cell=1./float(cells92);
 // The projected second moment is the sum of independent spatial
 // and shutter terms. As the motion falls to zero, all times converge
 // to the same point. There is no hard change in LOD or sample count.
 vec3 variance92=(u*u+v*v)*cell+z*z*dt*dt;
 vec3 span=.5*vec3(variance92.y+variance92.z,variance92.x+variance92.z,variance92.x+variance92.y);
 vec3 lod=clamp(.5*log2(max(vec3(1.),span*1048576.)),vec3(0.),vec3(8.));
 // The colour scan is twice the resolution of the relief. Compute its
 // continuous footprint independently so its finest mip remains reachable.
 vec3 dyeLod93=clamp(.5*log2(max(vec3(1.),span*4194304.)),vec3(0.),vec3(9.));
 float spatial92=dot(dx,dx)+dot(dy,dy);
 float trail92=dot(ds,ds)*dt*dt;
 float radius=sqrt(.5*(spatial92+trail92));
 float diameter92=sqrt(.5*(spatial92*cell+trail92));
 float ndv=clamp(-dot(N,ray),0.,1.);
 vec2 direct=min(vec2(1.),shares.xy/max(.0001,1.-shares.z));
 vec3 L=sourceDir89(p,primary,level);
 vec3 A=sourceDir89(p,fill,level);
 vec2 broadCos=max(vec2(0.),vec2(dot(N,L),dot(N,A)));
 // The broad ratio and the displacement intersection are shared
 // within a pixel. Preserve the footprint used by the relief march.
 vec3 lodWide92=clamp(.5*log2(max(vec3(1.),(span+.5*(1.-cell)*vec3(
 dot(u.yz,u.yz)+dot(v.yz,v.yz),dot(u.xz,u.xz)+dot(v.xz,v.xz),dot(u.xy,u.xy)+dot(v.xy,v.xy)))*1048576.)),vec3(0.),vec3(8.));
 vec3 mask93;
 direct/=max(1.,direct.x+direct.y);
 vec3 shift=ledge59(p,N,ray,L,A,direct,w,radius,dot(w,lodWide92),mask93);
 vec3 uv=stoneFrame59(shift.xyz)+vec3(.419,.513,.152);
 vec3 coarse=max(vec3(4.25),lodWide92+vec3(1.6));
 vec4 cx=textureLod(pore54,uv.zy,coarse.x);
 vec4 cy=textureLod(pore54,uv.xz,coarse.y);
 vec4 cz=textureLod(pore54,uv.xy,coarse.z);
 vec4 mean=cx*w.x+cy*w.y+cz*w.z;
 // Occlusion of larger hollows is partly in the DXR return. Use the
 // two-octave neighbourhood for fine pores, as on a directly viewed wall.
 vec3 nearLod93=clamp(lodWide92+vec3(2.),vec3(2.),vec3(9.));
 float nearB93=max(.37,dot(w,vec3(textureLod(pore54,uv.zy,nearLod93.x).b,
                 textureLod(pore54,uv.xz,nearLod93.y).b,textureLod(pore54,uv.xy,nearLod93.z).b)));
 vec3 broad=textureLod(dye54,uv.zy,coarse.x+1.).rgb*w.x+textureLod(dye54,uv.xz,coarse.y+1.).rgb*w.y+textureLod(dye54,uv.xy,coarse.z+1.).rgb*w.z;
 float visible=smoothstep(.04,.25,ndv)*(1.-smoothstep(.012,.046,radius));
 vec3 diffuse89=vec3(0.);
 for(int j=0;j<intervals92;j++){
  float time92=(float(j)+.5)*dt-.5;
  for(int k=0;k<cells92;k++){
   vec3 off92=time92*ds;
   if(cinema92)off92+=((k%2==0)?-.25:.25)*dx+((k<2)?-.25:.25)*dy;
   vec3 rock92=p+off92;
   vec3 tc=uv+stoneFrame59(off92);
   vec4 x=textureLod(pore54,tc.zy,lod.x);
   vec4 y=textureLod(pore54,tc.xz,lod.y);
   vec4 t=textureLod(pore54,tc.xy,lod.z);
   vec4 local=x*w.x+y*w.y+t*w.z;
   vec3 col=textureLod(dye54,tc.zy,dyeLod93.x).rgb*w.x+textureLod(dye54,tc.xz,dyeLod93.y).rgb*w.y+textureLod(dye54,tc.xy,dyeLod93.z).rgb*w.z;
   // Normalizing the average slope brightens the sheltered sides
   // of small pores. Evaluate cosine and absorption before summing.
   vec3 g=vec3(0.,x.g-cx.g,x.r-cx.r)*w.x+vec3(y.r-cy.r,0.,y.g-cy.g)*w.y+vec3(t.r-cz.r,t.g-cz.g,0.)*w.z;
   g=vec3(.916*g.x-.401*g.z+.124*g.y,g.y,.916*g.z+.401*g.x-.182*g.y);
   vec3 m=normalize(N+2.37*(g-N*dot(g,N)));
   vec2 fineCos=max(vec2(0.),vec2(dot(m,L),dot(m,A)));
   // GGX belongs to the coarse hit. Keep both diffuse lamp responses
   // independent through self-shadowing and the local cosine.
   float incident=1.+dot(direct,mask93.xy*(.18+fineCos)/(.18+broadCos)-vec2(1.));
   incident-=(1.-mask93.z)*max(0.,1.-direct.x-direct.y);
   float sheltered=clamp(1.-local.b/nearB93+.45*(1.-nearB93/max(.37,mean.b)),-.163,.448);
   float saturation=1.-smoothstep(.005,.155,rock92.y-level);
   vec3 pores=pore_flux98(col,nearB93,sheltered,1.-.72*saturation);
   vec3 dye=(col+.039)/(broad+.039);
   vec3 layer92=surface94(remnant90(front59,rock92,N,diameter92),rind91(front59,rock92,N,diameter92));
   // In air the same discontinuous oxide between the carbonate
   // grains remains visible. Use the rock's physical coordinates and
   // the same channels as the directly visible surface. Do not take
   // a high pass of the lamp-lit colour through a different water path.
   mat3 grains92=mat3(vec3(2.,14.,-5.),vec3(-10.,5.,10.),vec3(11.,2.,10.))*(1./15.);
   vec3 broken92=grains92*rock92;
   vec3 channel92=broken92.zxy*vec3(4.36,4.81,4.093)+.079*sin(18.7*broken92.yzx);
   vec3 fine92=7.35*broken92.zxy+.11*sin(17.1*broken92);
   float raw93=log2(max(.001,diameter92*960.));
   float mip92=clamp(raw93,0.,7.);
   vec4 flake92=textureLod(front59,channel92,mip92);
   vec4 mica92=textureLod(front59,channel92.yzx*1.93+.082*sin(32.*broken92.zxy),clamp(raw93+.93,0.,7.));
   vec4 seam92=textureLod(veins59,fine92.yzx*.442+.011*flake92.zxy,clamp(raw93-.302,0.,7.));
   float fleck92=dot(vec4(flake92.gb,mica92.gb),vec4(.46,.28,.17,.17));
   float inter92=.59*(flake92.b-.46)+.32*(flake92.r-.49)+.18*(mica92.b-.469);
   float dip92=smoothstep(.395,.873,fleck92+.151*inter92);
   float opacity92=.55*seam92.a+.38*seam92.r+.36*seam92.b-.293;
   vec3 tau92=clamp(vec3(1.39,1.55,1.916)*opacity92,vec3(-.41),vec3(.908));
   vec3 coating92=vec3(.113,.182,.277)-vec3(.537,.897,1.652)*dip92-vec3(.846,.976,1.214)*inter92;
   float clear92=(1.-smoothstep(.0032,.012,diameter92))*smoothstep(.010,.085,rock92.y-level);
   vec3 logGain92=1.19*coating92-.902*tau92;
   vec3 surplus92=max(logGain92-vec3(.145),vec3(0.));
   logGain92-=surplus92*surplus92/(vec3(.24)+surplus92);
   // A thin surface deposit has a finite optical thickness.
   // Keep the underlying shadows and the broad rind independent.
   vec3 excess92=max(-logGain92-vec3(.31),vec3(0.));
   logGain92+=excess92*excess92/(vec3(.696)+excess92);
   layer92*=exp(clear92*logGain92);
   diffuse89+=clamp(dye*pores*incident,vec3(.14),vec3(2.85))*layer92;
  }
 }
 diffuse89*=dt*cell;
 return mix(vec3(1.),diffuse89,visible*(1.-shares.z));
}

// The cap atlas stores a single coarse dry receiver. Resolve the colour
// scan on that same plane along each transmitted wavelength, in metres.
// The tangent is that of the moving interface, never a screen radius.
// Do not infer a new visibility sample across an occlusion or critical ray.
vec3 spread97(vec3 T,vec3 N,vec3 tangent97,vec3 wall97,float ct97,
              float range97,float trust97,float cell97,float footprint97){
 vec3 bent97=sqrt(max(.0,1.-ct97*ct97))*tangent97-ct97*N;
 float facing97=-dot(wall97,bent97);
 float along97=-dot(wall97,T);
 float use97=trust97*smoothstep(.13,.34,min(facing97,along97))*smoothstep(.09,.26,ct97);
 vec3 offset97=range97*(bent97*(along97/max(.08,facing97))-T);
 float radius97=length(offset97);
 // The chart is local. Do not extrapolate the tangent plane through
 // a whole neighbouring ridge. Suppress unresolved band separation.
 float limit97=min(.024,1.5*cell97+.004);
 float span97=smoothstep(.08,.45,radius97/max(.00035,footprint97));
 return offset97*(use97*span97*(1.-smoothstep(limit97,2.*limit97,radius97)));
}
void fragment(){
 vec3 view=normalize(CAMERA_POSITION_WORLD-position);
 float d=distance(CAMERA_POSITION_WORLD,position);
 // The contact angle bends a few millimetres at the wetted perimeter.
 vec2 a=dFdx(position.xz), b=dFdy(position.xz);
 float det=a.x*b.y-b.x*a.y;
 vec2 g=(dFdx(UV.x)*vec2(b.y,-b.x)+dFdy(UV.x)*vec2(-a.y,a.x))*sign(det)/max(1.e-10,abs(det));
 float cap_no=floor(.5+UV.y*float(textureSize(traces,0).y)/48.);
 int id55=clamp(int(cap_no),0,159);
 vec4 bounds55=cut55[id55];
 float adjacent=UV.x;
 float footprint=max(.0002,fwidth(UV.x));
 float rolloff=0.;
 if(volume_optics){
  // Sample the same physical curve even where triangles meeting in a
  // sharp corner have zero distance at every vertex. Use the old UV
  // only where the R8 distance field saturates, far from any contact.
  float distance55=gap55(position.xz,id55,bounds55);
  float blend55=1.-smoothstep(.032,.049,distance55);
  adjacent=mix(adjacent,distance55,blend55);
  vec2 gradient55=tangent55(position.xz,id55,bounds55);
  g=mix(g,gradient55,blend55);
  footprint=mix(footprint,max(.0002,abs(dot(g,a))+abs(dot(g,b))),blend55);
  // The cross-section follows measured triangle intersections rather
  // than a sinusoid pinned to the nominal outline. Estimate its along-
  // shore derivative over a finite optical footprint. The bake extends
  // the same value along the normal on both sides of the line.
  g/=max(1.,length(g));
  if(abs(distance55)<.044){
   float offset99=wall99(position.xz,id55,bounds55,distance55);
   adjacent-=offset99;
   if(adjacent<.024){
    vec2 side99=vec2(-g.y,g.x);
    // Filter only the wall intercept, never the displayed radiance.
    // Project a rectangular pixel onto the tangent to the shoreline.
    // 1/4,1/2,1/4 at +/-R adds R^2/2 to the variance. The optical
    // footprint adds (a_t^2+b_t^2)/12 to the atlas texel variance.
    vec2 extent99=vec2(dot(side99,a),dot(side99,b));
    float step99=(bounds55.w+.096)/512.;
    float radius99=clamp(sqrt((dot(extent99,extent99)+step99*step99)/6.),.00025,.005);
    float grad99=max(step99,.00085);
    float rad99=max(radius99,grad99);
    float upper99=wall99(position.xz+rad99*side99,id55,bounds55,distance55);
    float lower99=wall99(position.xz-rad99*side99,id55,bounds55,distance55);
    float influence99=1.-smoothstep(.013,.024,adjacent);
    float weight99=.25*influence99*radius99*radius99/(rad99*rad99);
    adjacent-=weight99*(upper99+lower99-2.*offset99);
    float bank99=influence99*(upper99-lower99)/(2.*rad99);
    vec2 tilt99=g-side99*bank99;
    float scale99=1./max(1.,length(tilt99));
    adjacent*=scale99;
    g=tilt99*scale99;
    footprint=max(.0002,abs(dot(g,a))+abs(dot(g,b)));
   }
  }else adjacent-=.00125;
  rolloff=clamp(footprint,.0005,.021);
 }
 // The pressure jump creates a height as well as a change in normal.
 // Intersect the viewing ray with that same surface. Stop at the first
 // stable root, before the tangent, and blend subpixel coverage there.
 // Free forcing comes from the unattenuated wave field. Only the
 // drainage angle responds at the wall. Keep the contact height
 // fixed. The drive is frozen over this few-mm tangential section.
 float drain72=0.;
 float drainRate84=.0;
 if(volume_optics && adjacent<.040){
  Wave57 incoming84=surface57(position.xz,seconds,cap_no);
  float drive84=tanh(286.*1.12*incoming84.drive72);
  float amplitude84=.24*(1.-smoothstep(.025,.040,adjacent));
  drain72=amplitude84*drive84;
  drainRate84=amplitude84*(1.-drive84*drive84)*286.*1.12*incoming84.driveRate84;
 }
 float edgeVis54=1.;
 vec3 base54=position;
 if(volume_optics && view.y<-.02 && adjacent<.027){
  float c54=-view.y;
  float drift54=-dot(view.xz,g);
  float along=0.;
  for(int j=0;j<4;j++){
   float inside=adjacent+drift54*along;
   float u72=286.*max(0.,inside);
   float decay72=exp(-u72);
   float h54=(.98+u72*drain72)*decay72/286.;
   float jac=c54+drift54*(.98+(u72-1.)*drain72)*decay72;
   along=clamp(along+clamp((h54-c54*along)/max(.08,jac),-.004,.005),0.,.018);
  }
  float real54=adjacent+drift54*along;
  float u72=286.*max(0.,real54);
  float decay72=exp(-u72);
  float h54=(.98+u72*drain72)*decay72/286.;
  float jac=c54+drift54*(.98+(u72-1.)*drain72)*decay72;
  float error54=abs(c54*along-h54);
  edgeVis54=smoothstep(-.08,.10,jac)*(1.-smoothstep(.00017,.00047+.64*rolloff,error54));
  float amplify54=clamp(c54/max(.1,jac),.28,3.);
  footprint*=amplify54;
  rolloff*=amplify54;
  adjacent=real54;
  base54-=along*view;
  d+=along;
 }
 float edge=exp(-207.*max(0.,adjacent));

 Wave57 sea57=surface57(base54.xz,seconds,cap_no);
 vec2 slope=sea57.g;
 if(volume_optics && adjacent>.004 && view.y<-.04){
  // The DXR tile is parameterized by the actual horizontal hit.
  // Lift the intersection along the eye ray. Pin the height to zero
  // before the steep lip takes over, including the derivative of the pin.
  float r57=clamp((adjacent-.004)/.009,.0,1.);
  float pin57=r57*r57*(3.-2.*r57);
  float deriv57=6.*r57*(1.-r57)/.009;
  vec2 grad57=pin57*sea57.g+deriv57*sea57.z*g;
  float move57=clamp(pin57*sea57.z/max(.05,-view.y+dot(grad57,view.xz)),-.012,.012);
  vec2 shift57=-move57*view.xz;
  vec2 curve57=vec2(dot(sea57.c.xy,shift57),dot(sea57.c.yz,shift57));
  slope=grad57+pin57*curve57;
  adjacent+=dot(shift57,g);
  base54-=view*move57;
  d+=move57;
 }
 // Differentiate a decaying meniscus height. Keep the cap flat away
 // from the wall. Both the bend and the perturbation move with the rock.
 float v72=286.*max(.0,adjacent);
 float bend=volume_optics?(.98+(v72-1.)*drain72)*exp(-v72):.51*edge;
 // The contact line is pinned to the wall. Only its drainage angle
 // changes with the passing wave. The free surface stays phase-locked
 // to the DXR solution away from the limestone.
 if(volume_optics && adjacent<.004)slope=vec2(0.);
 slope-=bend*g;
 vec3 n=normalize(vec3(slope.x,-1.,slope.y));
 float signed_cos=dot(n,view);
 float cos_i=clamp(signed_cos,0.,1.);
 float k=1.-1.333*1.333*(1.-cos_i*cos_i);
 float cos_t=sqrt(max(0.,k));
 float rs=(1.333*cos_i-cos_t)/max(.001,1.333*cos_i+cos_t);
 float rp=(cos_i-1.333*cos_t)/max(.001,cos_i+1.333*cos_t);
 float fresnel=mix(1.,.5*(rs*rs+rp*rp),smoothstep(-.022,.021,k));
 // Approximate the angular footprint analytically. Differentiating n
 // here would take derivatives of the screen derivatives used for g.
 float ds=bend*length(g);
 float curvature72=volume_optics?abs(.98+(v72-2.)*drain72)*exp(-v72)*length(g):ds;
 // Linearise the ray/height constraint at the displaced surface.
 // This includes the bend in the contact Jacobian. A sideways pan
 // parallel to the contact does not widen its silhouette.
 Sweep84 expose84;
 expose84.direction=cross(turn84,-view);
 vec3 beam84=travel84+d*expose84.direction;
 float pin84=smoothstep(.004,.013,adjacent);
 float decay84=exp(-v72);
 float height84=pin84*sea57.speed68+v72*decay84*drainRate84/286.;
 float rise84=(dot(slope,beam84.xz)-beam84.y+duration74*height84)
               /max(.08,-view.y+dot(slope,view.xz));
 expose84.point=beam84-view*rise84;
 float span84=dot(g,expose84.point.xz);
 vec2 curve84=vec2(dot(sea57.c.xy,expose84.point.xz),dot(sea57.c.yz,expose84.point.xz));
 expose84.slope=pin84*(curve84+sea57.rate68*duration74);
 // Product rule across the 4..13 mm band where the free surface
 // meets the rock. Include both appearances of the pin gradient.
 if(adjacent>.004 && adjacent<.013){
  float r84=(adjacent-.004)/.009;
  float dp84=6.*r84*(1.-r84)/.009;
  float ddp84=6.*(1.-2.*r84)/(.009*.009);
  float dh84=dot(sea57.g,expose84.point.xz)+sea57.speed68*duration74;
  expose84.slope+=dp84*(span84*sea57.g+dh84*g)+ddp84*sea57.z*span84*g;
 }
 float contact84=decay84*(286.*(.98+(v72-2.)*drain72)*span84
                           -(v72-1.)*duration74*drainRate84);
 float spread=min(.42,286.*footprint*curvature72/(1.+ds*ds));
 if(volume_optics){
  // The critical angle depends on the *signed* total slope.
  expose84.slope+=contact84*g;
 }
 vec2 dx88=vec2(0.),dy88=vec2(0.);
 vec3 trans55=vec3(1.-fresnel);
 float transmitted55=cos_t;
 vec3 transmitted97=vec3(cos_t);
 if(volume_optics){
  float free68=smoothstep(.004,.013,adjacent);
  float lip88=286.*decay84*(.98+(v72-2.)*drain72);
  dx88=slopeDifferential88(sea57,a,g,slope,adjacent,free68,lip88,view);
  dy88=slopeDifferential88(sea57,b,g,slope,adjacent,free68,lip88,view);
  float width55=footprint68(sea57,view,n,cos_i,d,a,b,free68,expose84,dx88,dy88,adjacent);
  vec2 red55=critical68(cos_i,1.331,width55);
  vec2 green55=critical68(cos_i,1.333,width55);
  vec2 blue55=critical68(cos_i,1.339,width55);
  trans55=vec3(red55.x,green55.x,blue55.x);
  transmitted97=clamp(vec3(red55.y,green55.y,blue55.y),vec3(.0),vec3(1.));
  vec3 power55=trans55*vec3(.2126,.7152,.0722);
  float mass55=dot(power55,vec3(1.));
  transmitted55=dot(power55,vec3(red55.y,green55.y,blue55.y))/max(.000001,mass55);
  fresnel=1.-mass55;
 }
 vec3 r=reflect(-view,n);
 // Reproject the secondary ray to the centre of the local depth
 // hemisphere. The surface can be over a metre wide in a large alcove.
 vec3 delta=vec3(UV2.x,.042,UV2.y)+(base54-position);
 vec3 lookup=r;
 vec4 tap=vec4(.5);
 float reach=0.;
 for(int i=0;i<3;i++){
  float az=atan(lookup.z,lookup.x)/TAU;
  float pitch=clamp(asin(clamp(-lookup.y,0.,1.))*(2./PI),.011,.989);
  tap=textureLod(traces,vec2(az,UV.y+pitch*48./float(textureSize(traces,0).y)),0.);
  float radius=tap.a*tap.a*14.;
  float dr=dot(r,delta);
  reach=max(.035,sqrt(max(0.,radius*radius-dot(delta,delta)+dr*dr))-dr);
  lookup=normalize(delta+r*reach);
 }
 // The DXR return is calculated from the cap in world space. The
 // finite lip slope and reflected light windows stay at pixel resolution.
 // The depth hemisphere is independent of the DXR surface hits.
 // During handoff, blend returned light, never endpoint positions.
 float cached82=reach;
 vec4 dry51=vec4(0.);
 vec4 dryD95=vec4(0.),dryW95=vec4(0.);
 vec2 dryF95=vec2(0.);
 float cell95=.0;
 vec3 front88=vec3(0.),normal89=vec3(0.),lobe89=vec3(0.);
 float dry_valid54=.0,split54=.0,coherence88=.0;
 vec4 mat0=vec4(0.),hit1=vec4(0.),mat1=vec4(0.);
 float ray_blend=0.;
 float dryBlend56=0.;
 vec3 ray_rgb=vec3(0.);
 if(volume_optics && traced && cap_count>0 && strength>.0001){
  float id=cap_no;
  for(int j=0;j<16;j++){
   if(j>=cap_count)break;
   vec4 tile=cap_table[j];
   if(abs(tile.x-id)<.25){
    vec2 st=(base54.xz-tile.yz)/tile.w+.5;

    vec4 ray;
    vec4 shift82;
    interface54(st,j,ray,mat0,hit1,mat1,split54,dry51,dry_valid54,coherence88,front88,normal89,lobe89,shift82,dryD95,dryW95,dryF95);
    cell95=tile.w/float(textureSize(cap_light,0).x);
    if(split54>.00001 && split54<.99999){
     ray.a=focus82(sea57,-view,n,r,mat0.xyz,shift82.xy*tile.w,d,ray.a,adjacent);
     hit1.a=focus82(sea57,-view,n,r,mat1.xyz,shift82.zw*tile.w,d,hit1.a,adjacent);
    }
    // Return smoothly to the higher-slope contact calculation at the rim.
    dryBlend56=smoothstep(.0015,.013,adjacent)*(1.-smoothstep(.022,.20,bend*length(g)))*
              (1.-smoothstep(5.7,8.35,d));
    // Self-intersection rejection is a probability on each path.
    // Switching the order of a pair cannot change total coverage.
    vec2 valid83=vec2(1.-split54,split54)*smoothstep(vec2(.004),vec2(.035),vec2(ray.a,hit1.a));
    float area83=valid83.x+valid83.y;
    ray_blend=dryBlend56*area83;
    split54=min(valid83.x,valid83.y)/max(.000001,area83);
    if(valid83.y>valid83.x){
     vec4 tmp83=ray;ray=hit1;hit1=tmp83;
     tmp83=mat0;mat0=mat1;mat1=tmp83;
    }
    if(ray_blend>.001){reach=ray.a;}else{ray_blend=.0;split54=.0;mat0=vec4(0.);}
    if(split54<=.001)split54=.0;
    ray_rgb=ray.rgb;
    break;
   }
  }
 }
 vec3 encoded_n=tap.rgb*2.-1.;
 float normal_length=length(encoded_n);
 vec3 rock_n=encoded_n/max(.00001,normal_length);
 vec3 hit=base54+r*reach;
 vec3 cacheHit82=base54+r*cached82;
 vec3 ray=hit-lamp;
 float fall=length(ray);
 float beam=dot(normalize(ray),axis);
 float lit=.36+1.91*smoothstep(.28,.96,beam)+spot*15.*smoothstep(.968,.994,beam);
 float shading=max(0.,-dot(rock_n,normalize(ray)));
 vec3 color=texture(mineral,(cacheHit82.xz+.49*cacheHit82.y)/1.54).rgb;
 if(volume_optics){
  if(view.y>=.0 || adjacent<-.002-.86*rolloff)discard;
  mat3 eye_to_world=mat3(INV_VIEW_MATRIX);
  mat3 world_to_eye=transpose(eye_to_world);
  vec3 key=world_to_eye*(lamp-CAMERA_POSITION_WORLD);
  vec3 point=world_to_eye*(base54-CAMERA_POSITION_WORLD);
  vec3 outgoing=world_to_eye*r;
  vec3 endpoint=point+outgoing*reach;
  vec3 origin=CAMERA_POSITION_WORLD-seconds*vec3(.029,-.011,-.035);
  float depth=smoothstep(2.,15.,-.5*(base54.y+CAMERA_POSITION_WORLD.y));
  vec3 ext=mix(vec3(.267,.128,.093),vec3(.303,.145,.087),depth)+vec3(1.,.94,.83)*silt*.68;
  vec3 loss=ext+vec3(.008,.017,.019)+silt*vec3(.32,.36,.43);
  vec3 flux=vec3(0.);
  vec3 air_path=vec3(0.);
  vec3 via54=vec3(0.);
  float solidA80=.0,solidB80=.0;
  if(strength>.0001){
   // The cached rock location includes depth quantisation. Evaluate each
   // shadow a few centimetres in front of the hit to avoid self-occlusion.
   vec3 rock_return=vec3(.0);
   if(ray_blend<1.){
    vec3 local82=point+outgoing*cached82;
    vec3 to_a=local82-key;
    vec3 to_b=local82-VIDEO_POS;
    float da=max(.001,length(to_a));
    float db=max(.001,length(to_b));
    vec3 loc_a=beam_frame*to_a;
    vec3 loc_b=fill_coords()*to_b;
    float bias_a=max(.8,1.-(.025+.014*da)/da);
    vec3 diffuse_a=volume_irradiance(loc_a*bias_a,da*bias_a,false,spot,.05);
    float bias_b=max(.8,1.-(.036+.023*db)/db);
    vec3 diffuse_b=volume_irradiance(loc_b*bias_b,db*bias_b,true,spot,.05);
    vec3 ne=world_to_eye*rock_n;
    vec3 key_lit=diffuse_a*max(.0,-dot(ne,to_a)/da)*exp(-ext*da);
    vec3 fill_lit=diffuse_b*max(.0,-dot(ne,to_b)/db)*exp(-ext*db);
    // A miss is stored as neutral RGB, full range. Do not normalize
    // its quantization noise into a lit normal.
    rock_return=color*(key_lit+fill_lit)*(.64*smoothstep(.05,.34,normal_length));
   }
   float cone54=max(length(a),length(b));
   float foot54=.70*cone54*(1.+reach/max(.12,d));
   if(ray_blend>.001 && fresnel>.005){
    vec3 aux59=CAMERA_POSITION_WORLD+eye_to_world*VIDEO_POS;
    vec3 y59=vec3(.2126,.7152,.0722);
    vec3 main82=endpoint-key;
    vec3 fill82=endpoint-VIDEO_POS;
    float lens82=max(.001,length(main82));
    float fillD82=max(.001,length(fill82));
    float bias82=max(.8,1.-(.025+.014*lens82)/lens82);
    float biasF82=max(.8,1.-(.036+.023*fillD82)/fillD82);
    vec3 lit82=volume_irradiance(beam_frame*main82*bias82,lens82*bias82,false,spot,.05);
    vec3 aux82=volume_irradiance(fill_coords()*fill82*biasF82,fillD82*biasF82,true,spot,.05);
    vec2 direct59=vec2(dot(lit82*exp(-ext*lens82),y59),dot(aux82*exp(-ext*fillD82),y59));
    foot54=rockCone69(sea57,-view,n,r,mat0.xyz,a,b,d,reach,adjacent,foot54,expose84);
    ray_rgb=wallForward64(ray_rgb,mat0,r,reach,ext,.31,solidA80);
    vec3 high=relief51(endpoint,PROJECTION_MATRIX,INV_PROJECTION_MATRIX,hit,foot54);
    ray_rgb*=carbonate54(hit,mat0,r,ray_rgb,lamp-hit,aux59-hit,direct59,foot54,max(.0,position.y-hit.y),high,id55);
   }
   via54=air_scatter(point,outgoing,reach,key,loss,eye_to_world,origin,CAMERA_POSITION_WORLD);
   if(split54>.001 && ray_blend>.001 && fresnel>.005){
    vec3 other=base54+r*hit1.a;
    float foot_b=.70*cone54*(1.+hit1.a/max(.12,d));
    foot_b=rockCone69(sea57,-view,n,r,mat1.xyz,a,b,d,hit1.a,adjacent,foot_b,expose84);
    vec3 high=relief51(point+outgoing*hit1.a,PROJECTION_MATRIX,INV_PROJECTION_MATRIX,other,foot_b);
    vec3 aux59=CAMERA_POSITION_WORLD+eye_to_world*VIDEO_POS;
    vec3 y59=vec3(.2126,.7152,.0722);
    vec3 end59=point+outgoing*hit1.a;
    vec3 ta59=end59-key;
    vec3 tb59=end59-VIDEO_POS;
    float a59=max(.001,length(ta59));
    float b59=max(.001,length(tb59));
    float ia59=max(.8,1.-(.025+.014*a59)/a59);
    float ib59=max(.8,1.-(.036+.023*b59)/b59);
    vec3 dl59=volume_irradiance(beam_frame*ta59*ia59,a59*ia59,false,spot,.05);
    vec3 df59=volume_irradiance(fill_coords()*tb59*ib59,b59*ib59,true,spot,.05);
    vec2 direct59=vec2(dot(dl59*exp(-ext*a59),y59),dot(df59*exp(-ext*b59),y59));
    hit1.rgb=wallForward64(hit1.rgb,mat1,r,hit1.a,ext,.31,solidB80);
    vec3 resolved=carbonate54(other,mat1,r,hit1.rgb,lamp-other,aux59-other,direct59,foot_b,max(.0,position.y-other.y),high,id55);
    vec3 fog=air_scatter(point,outgoing,hit1.a,key,loss,eye_to_world,origin,CAMERA_POSITION_WORLD);
    ray_rgb=mix(ray_rgb,hit1.rgb*resolved,split54);
    via54=mix(via54,fog,split54);
   }
   // Scattered light from beyond the interface crosses the water on
   // the camera side too. The ordinary extinction exp(-ext*d) is
   // applied below, so only the additional term belongs here.
   if(ray_blend>.0 && ray_blend<1.){
    vec3 mist82=air_scatter(point,outgoing,cached82,key,loss,eye_to_world,origin,CAMERA_POSITION_WORLD);
    via54=mix(mist82,via54,ray_blend);
   }
   via54*=exp(-(loss-ext)*d);
   flux=mix(rock_return*exp(-ext*cached82),ray_rgb,ray_blend)+via54;
   air_path=camera_column97(point/max(d,.001),d,key,loss,eye_to_world,CAMERA_POSITION_WORLD,depth,exposure97);
   // Unresolved slopes during shutter integration, plus the pixel cone.
   // Convert each pixel and time differential of the slope into
   // angular variance of the reflected pupil. The factor 4 is
   // reflection, 1/12 is box integration and 1/2 averages both axes.
   // The unresolved prior vanishes where the free surface is pinned.
   float pin74=smoothstep(.004,.013,adjacent);
   float fetch74=pin74*sea57.fetch68;
   // Contact curvature is part of the signed differential. Adding
   // spread^2 again would duplicate its energy at the waterline.
   vec3 dx74=dNormal88(n,dx88);
   vec3 dy74=dNormal88(n,dy88);
   vec3 dt74=dNormal88(n,expose84.slope);
   float width74=(dot(dx74,dx74)+dot(dy74,dy74)+dot(dt74,dt74))/6.;
   float bound88=mix(.01828,.00028,smoothstep(.013,.028,adjacent));
   float variance=max(1.e-10,.000044*fetch74*fetch74+min(bound88,width74+footprint*footprint/(12.*d*d)));
   vec3 neye=world_to_eye*n;
   flux+=port_image(point,outgoing,neye,key,false,variance,ext);
   flux+=port_image(point,outgoing,neye,VIDEO_POS,true,variance,ext);
  }
  float layer82=1.-mix(exp(-.35*(d+reach)),exp(-.35*(d+hit1.a)),split54);
  float through=mix(1.-exp(-.35*(d+cached82)),layer82,ray_blend);
  vec3 back=vec3(.0015,.0072,.011)*strength+vec3(.006,.064,.062)*sun;
  // The beam, port, background scene and DXR response already include
  // the selected mode's power. Use its state only, just like water.gdshader.
  float on52=step(.0001,strength);
  vec3 light=on52*(flux*exp(-ext*d)+air_path);
  light+=back*through*mix(.61,1.,sun);
  light+=sun*exp(-ext*(d+cached82))*color*vec3(.27,.76,.69);
  // This leg is present only in the reflected path. The shorter
  // transmitted path below carries its own near-column scattering.
  vec3 near52=vec3(0.);
  if(traced && has_radiance && on52>.5){
   // Directions and LOD are shared across the folded shells. Only
   // sample the grip radiance field once per direction. The path
   // length, return, support and solid angle remain per hit.
   vec3 sight98=point/max(.001,d);
   vec3 close98=chamber57(sight98,chamber_light(sight98));
   vec3 broad98=chamber_light(outgoing);
   vec3 far98=chamber57(outgoing,broad98);
   vec3 room98=textureLod(radiance_field,vec2(.5),7.).rgb;
   near52=(1.-sun)*cap_column52(close98,far98,room98,d,0.,ext,vec4(0.),1.,.0);
   near52=baseline57(near52,air_path+near52,1.-exp(-.35*d),1.);
   // This is the conditional radiance of the reflected path.
   // Apply wavelength-dependent Fresnel weights only in the final
   // reflection / transmission blend, including the near integral.
   float mass55=ray_blend;
   if(mass55>.001)mass55*=aperture60(base54,-view,d,id55,bounds55,textureSize(cap_light,0).x>96);
   vec4 folded55=vec4(max(ray_rgb,vec3(.0))*exp(-ext*d),mass55);
   vec3 fill54=cap_column52(close98,far98,room98,d,reach,ext,folded55,smoothstep(.12,.83,length(mat0.xyz)),solidA80);
   if(split54>.001)fill54=mix(fill54,cap_column52(close98,far98,room98,d,hit1.a,ext,folded55,smoothstep(.12,.83,length(mat1.xyz)),solidB80),split54);
   if(ray_blend>.0 && ray_blend<1.)fill54=mix(cap_column52(close98,far98,room98,d,cached82,ext,folded55,.0,.0),fill54,ray_blend);
   vec3 source55=air_path+via54*exp(-ext*d);
   // A resolved path supplies its own scatter, even when that
   // scatter is zero. Keep the blue-green fallback on uncovered
   // rays and leave sunlight untouched. The near water is shared
   // with the transmitted roof, including the lip interpolation.
   float front57=1.-exp(-.35*d);
   vec3 nearFill57=cap_column52(close98,far98,room98,d,0.,ext,folded55,1.,.0);
   float far57=max(0.,layer82-front57);
   light+=baseline57((1.-sun)*fill54,air_path+nearFill57,front57,1.);
   light-=vec3(.0015,.0072,.011)*(.61*strength*far57*(1.-sun)*ray_blend);
   vec3 tail55=folded_tail55(broad98,d,reach,source55,ext);
   if(split54>.001)tail55=mix(tail55,folded_tail55(broad98,d,hit1.a,source55,ext),split54);
   if(ray_blend>.0 && ray_blend<1.)tail55=mix(folded_tail55(broad98,d,cached82,source55,ext),tail55,ray_blend);
   light+=tail55;
  }
  // Short curved paths can hit either face of the shelf. Search in
  // opaque, linear radiance, using the same optics as the dry roof.
  // A foreground obstruction or off-screen miss leaves the probe intact.
  // A tangent ray can travel several cm under the shelf. Use the
  // actual first crossing to choose between the local image and DXR.
  float rimVis54=1.-smoothstep(.028,.053,adjacent);
  if(rimVis54>.001 && strength>.0001 && fresnel>.001){
   float travel;
   vec4 lip=first55(point,outgoing,0.,PROJECTION_MATRIX,INV_PROJECTION_MATRIX,travel);
   float lamp_leg=length(point+travel*outgoing-key)*(1.-sun);
   vec3 nearby=lip.rgb*exp(-ext*(d+travel+lamp_leg));
   nearby+=near52+air_path+back*(1.-exp(-.35*(d+travel)))*mix(.61,1.,sun);
   float clear55=1.-smoothstep(.032,.092,travel);
   light=mix(light,nearby,rimVis54*lip.a*clear55);
  }
  // The same water column lies between both returns and the camera.
  // Resolve the Fresnel split in linear radiance, before tone mapping.
  float cover51=fresnel;
  vec3 channelCoverage68=vec3(fresnel);
  if(fresnel<.9999 && transmitted55>.0){
   // DXR uses the RGB conditional ray only across the critical band.
   // Retain spectral Fresnel weights for every direction.
   if(k>=.175 || (k>.0 && -view.y<=.035))transmitted55=cos_t;
   vec3 tangent_dir55=-view+n*cos_i;
   float sinus55=sqrt(max(.0,1.-transmitted55*transmitted55));
   vec3 to_air=normalize(tangent_dir55*(sinus55/max(.000001,length(tangent_dir55)))-n*transmitted55);
   // The reflected ray may immediately hit a ledge even though
   // the transmitted ray sees the dry roof. Gate by its own range.
   vec2 fit95=roof95(sea57,-view,n,to_air,normal89,transmitted55,d,adjacent,cell95,
                    dryD95,dryW95,dryF95,vec2(dry51.a,coherence88));
   dry51.a=fit95.x;
   coherence88=fit95.y;
   float hit_valid=dryBlend56*dry_valid54*smoothstep(.00014,.0012,dry51.a);
   vec4 local_roof=roof51(point,world_to_eye*to_air,dry51.a,PROJECTION_MATRIX,INV_PROJECTION_MATRIX);
   float lamp_leg=length(point-key)*(1.-sun);
   vec3 fallback=local_roof.rgb*exp(-ext*lamp_leg);
   // Restore sub-tile lithology from the actual HDR roof at the refracted
   // hit. Preserve the traced source visibility even under a dark shelf.
   vec3 traced_roof=dry51.rgb*on52;
   // A refracted rock hit, in world metres. Reject mismatched
   // normals and separated depths before adding any material residual.
   float concentration89=length(normal89);
   float confidence89=coherence88*smoothstep(.68,.967,concentration89);
   if(hit_valid>.001 && confidence89>.001){
    vec3 face89=normal89/max(.001,concentration89);
    vec3 p89=base54+to_air*dry51.a;
    vec3 fill89=CAMERA_POSITION_WORLD+eye_to_world*VIDEO_POS;
    vec3 dx89=pixel89(a,slope,dx88,-view,n,to_air,face89,transmitted55,d,dry51.a);
    vec3 dy89=pixel89(b,slope,dy88,-view,n,to_air,face89,transmitted55,d,dry51.a);
    vec3 ds89=throw89(-view,n,to_air,face89,transmitted55,dry51.a,expose84.point,expose84.direction,dNormal88(n,expose84.slope));
    float trust97=smoothstep(.53,.94,confidence89)*smoothstep(.010,.023,adjacent)
                  *smoothstep(.10,.30,transmitted55);
    vec3 tang97=tangent_dir55/max(1.e-6,length(tangent_dir55));
    float pitch97=sqrt(.5*(dot(dx89,dx89)+dot(dy89,dy89))+.10*dot(ds89,ds89));
    vec3 dR97=spread97(to_air,n,tang97,face89,transmitted97.r,dry51.a,trust97,cell95,pitch97);
    vec3 dB97=spread97(to_air,n,tang97,face89,transmitted97.b,dry51.a,trust97,cell95,pitch97);
    // Green stays on the atlas ray. Keep the same pupil, exposure
    // and atmospheric radiance for all bands. Only the stone moves.
    vec3 skin89=limestone89(p89,to_air,face89,lobe89,lamp,fill89,position.y,dx89,dy89,ds89);
    // Estimated overlapping spectral responses at the three indices.
    // Integrate the *same* colour plane at each offset. Coefficients
    // sum to one per channel. The green first moment remains at 1.333.
    vec3 redSkin97=skin89,blueSkin97=skin89;
    if(dot(dR97,dR97)>1.e-12)
     redSkin97=limestone89(p89+dR97,to_air,face89,lobe89,lamp,fill89,position.y,dx89,dy89,ds89);
    if(dot(dB97,dB97)>1.e-12)
     blueSkin97=limestone89(p89+dB97,to_air,face89,lobe89,lamp,fill89,position.y,dx89,dy89,ds89);
    skin89+=vec3(.80,.15,.0)*(redSkin97-skin89)+vec3(.0,.05,.66)*(blueSkin97-skin89);
    traced_roof*=mix(vec3(1.),skin89,confidence89);
   }
   // V12 stores the reflected light scattered before reaching the
   // interface independently of both ceiling and direct eye scatter.
   // It shares the normalization and extinction, never rock contrast.
   traced_roof+=front88*on52;
   // hit_valid is the covered fraction, not a conditional blend.
   // A failed local march can still contain RGB from its last sample.
   float confidence55=max(hit_valid,local_roof.a);
   float weight69=confidence55>0.?hit_valid/confidence55:0.;
   vec3 tx=mix(fallback,traced_roof,weight69)*exp(-ext*d);
   tx+=near52+on52*air_path+back*(1.-exp(-.35*d))*mix(.61,1.,sun);
   vec3 channels55=1.-trans55+trans55*confidence55;
   channelCoverage68=channels55;
   cover51=max(channels55.r,max(channels55.g,channels55.b));
   light=(light*(1.-trans55)+tx*(trans55*confidence55))/max(vec3(.0001),channels55);
  }
  // The segment up to the interface is common to both branches.
  // air_path is the integral along that segment and already attenuated.
  if(cloud.w>.001){
   vec3 centre53=cloud.xyz-CAMERA_POSITION_WORLD-vec3(0.,.175,0.);
   float sediment53=sediment_path47(-centre53,base54-CAMERA_POSITION_WORLD,d);
   vec3 before53=min(light,air_path*on52);
   light=before53+(light-before53)*exp(-SED_LOSS47*sediment53);
  }
  // The near leg is shared. Do not multiply by Fresnel twice or add a
  // reflected footprint behind the interface on the transmitted path.
  float eye78=length(point);
  float coupled78=has_radiance?(1.-sun)*smoothstep(.45,.86,eye78):.0;
  light+=near_return78(point/max(.0001,eye78),key,world_to_eye*axis,return78.x,eye78,coupled78,return78.y);
  light=capture78(light*(1.105*gain),gain,sun);

  float peak=max(light.r,max(light.g,light.b));
  vec3 resolved68=linear_sensor?light:light/(1.+max(.0,peak-1.12)*.185);
  // Source-over has only one alpha. Restore the missing RGB footprint
  // from the opaque buffer before the scalar blend. Uncovered pixels
  // never receive the water exposure correction a second time.
  if(cover51-min(channelCoverage68.r,min(channelCoverage68.g,channelCoverage68.b))>.00001){
   vec3 scene68=textureLod(rock_scene,SCREEN_UV,.0).rgb;
   resolved68=mix(scene68,resolved68,channelCoverage68/max(cover51,.00001));
  }
  ALBEDO=resolved68;
  float w=.00022+.55*length(vec2(rolloff,min(.021,abs(span84))));
  float motion84=contact84*length(g)/(1.+ds*ds);
  spread=min(.42,length(vec2(spread,motion84)));
  // Raster depth tests the flat support mesh. A ray that continues up
  // into the capillary rise can cross solid limestone before reaching
  // the displaced interface. Test the displaced eye depth in metres.
  float lineOfSight99=1.;
  if(adjacent<.027 && base54.y>position.y && view.y<-.02){
   float stoneZ99=textureLod(rock_depth,SCREEN_UV,0.).r;
   vec4 eye99=INV_PROJECTION_MATRIX*vec4(2.*SCREEN_UV-1.,stoneZ99,1.);
   float clear99=point.z-eye99.z/max(.000001,eye99.w);
   float pitch99=-2.*point.z/(abs(PROJECTION_MATRIX[1][1])*float(textureSize(rock_depth,0).y));
   float soft99=clamp(.5*pitch99+.24*min(footprint,.009)*ds,.00008,.002);
   lineOfSight99=smoothstep(-soft99,soft99,clear99);
  }
  ALPHA=lineOfSight99*edgeVis54*cover51*smoothstep(-w,w,adjacent)*smoothstep(-.04-spread,.02,signed_cos);
 }else{
 vec3 ext=vec3(.251,.131,.088)+silt*.6;
 // Reflections can include the camera's fill and near rock even
 // when the wrist spot has swung out of the mirrored cone.
 vec3 fill=CAMERA_POSITION_WORLD+mat3(INV_VIEW_MATRIX)*vec3(-.37,.13,-.13);
 vec3 path=hit-fill;
 vec3 lamp_axis=mat3(INV_VIEW_MATRIX)*normalize(bracket85);
 float brdf=(.17+max(.0,-dot(rock_n,normalize(path))))*smoothstep(.14,.94,dot(normalize(path),lamp_axis));
 vec3 radiance=color*(.15+shading)*lit*exp(-ext*(reach+fall))*4.1/(.5+fall*fall);
 radiance+=color*brdf*exp(-ext*(reach+length(path)))*3.9/(.56+dot(path,path));
 radiance+=vec3(.001,.01,.014)*(1.-exp(-reach*.41));
 // A reflected emitter briefly crosses the lens at the critical angle.
 vec3 src=lamp-base54;
 float local=dot(-normalize(src),axis);
 float rim=pow(max(.0,dot(normalize(src),r)),520.);
 radiance+=vec3(1.,.95,.82)*rim*(.31+8.4*smoothstep(.9,.997,local))/(.16+dot(src,src));
 // Part of the return path lies inside the incoming beam. Scattered
 // light there is also reflected by the air/water boundary.
 float intensity=1./(.36+dot(src,src));
 float inward=smoothstep(.18,.98,local)+spot*2.6*smoothstep(.966,.999,local);
 float extent46=1.-exp(-.68*reach);
 radiance+=vec3(.061,.294,.299)*extent46*intensity*inward;
 radiance+=vec3(.495,.512,.417)*(edge*1.96+.016)*intensity*inward;
 // Blue-green scattered return along the reflected path. The
 // optically narrow edge briefly mirrors the opposing pale stone.
 float shaft=dot(normalize(base54-fill),lamp_axis);
 float spread=smoothstep(.05,.82,shaft)/(.92+dot(base54-fill,base54-fill)*.38);
 radiance+=vec3(.037,.217,.237)*spread*(.22+.78*extent46)*(1.+.37*rock_n.y);
 radiance+=vec3(.272,.326,.304)*edge*spread*(.68+.32*rock_n.z);
 radiance*=strength;
 radiance+=vec3(.032,.21,.165)*sun;
 vec3 trans=exp(-ext*d);
 ALBEDO=gain*(radiance*trans+vec3(.001,.009,.014)*(1.-trans)*strength);
 float opacity51=fresnel;
 if(fresnel<.9999 && cos_t>.0){
  mat3 w2e51=transpose(mat3(INV_VIEW_MATRIX));
  vec4 roof=roof51(w2e51*(base54-CAMERA_POSITION_WORLD),w2e51*refract(-view,n,1.333),0.,PROJECTION_MATRIX,INV_PROJECTION_MATRIX);
  float weight=(1.-fresnel)*roof.a;
  opacity51+=weight;
  vec3 across=roof.rgb*trans*exp(-ext*(1.-sun)*length(lamp-base54))*gain;
  ALBEDO=(ALBEDO*fresnel+across*weight)/max(.0001,opacity51);
 }
 ALPHA=opacity51*smoothstep(.0,.002,UV.x);
 }
}
