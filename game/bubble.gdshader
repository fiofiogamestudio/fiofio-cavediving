shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;
#include "res://diffuser.gdshaderinc"

// Same view-space lamps, axial shadow maps and near-port irradiance as the water.
// The equal-solid-angle map is centred at the grip. This is a small-bubble
// approximation to incident radiance, not an extra environment light.
uniform sampler2D screen:hint_screen_texture,filter_linear_mipmap,repeat_disable;
uniform sampler2D incident:filter_linear_mipmap,repeat_enable;
uniform sampler2D coverage:filter_linear,repeat_disable;
uniform bool traced=false;
uniform float clock;
uniform vec3 lamp;
uniform mat3 beam_frame;
uniform float spot;
uniform float strength;
uniform float sun;
uniform float haze;
uniform vec4 cloud=vec4(0.);
uniform float sensor_gain=1.;
uniform bool precise_air=false;
uniform mat4 last_view;
uniform float shutter;
uniform float frame_interval;
#include "res://beam_field.gdshaderinc"

// Phase, squash, current velocity x/y in camera axes; velocity z separately.
instance uniform vec4 shape;
instance uniform float drift_z;
instance uniform vec2 probe76;
uniform sampler2D sky76:filter_linear,repeat_disable;
uniform bool use76=false;
varying vec3 center;
varying vec2 plane;
varying float pixel_radius;
varying vec4 trail_blur;
varying vec3 key_rgb;
varying vec3 fill_rgb;
varying vec3 attenuation;
varying vec3 bulk96;
varying vec3 polar_up;
varying vec3 polar_down;
varying vec3 up_eye;
varying vec3 opening;
varying vec2 projection_gain;

vec3 air_tangent(vec3 to_eye){
 return normalize(vec3(to_eye.z,0.,-to_eye.x)+vec3(.000001,0.,0.));
}

// Legacy non-volume sessions don't have the calibrated angular textures.
vec3 dry_lamp(vec3 local,float dist,bool video){
 if(-local.z<=0.)return vec3(0.);
 float c=-local.z/max(.0001,dist);
 float a=smoothstep(.001,.034,-local.z);
 float light=0.;
 if(video){
  light=mix(4.22,1.62,spot)*dish_weight(c,dist,true)*beam_drop(dist,1.19,12.);
 }else{
  light=mix(12.25,1.28,spot)*dish_weight(c,dist,false)*beam_drop(dist,1.42,14.);
  light+=93.*spot*cone_weight(c,.94264,.34)*beam_drop(dist,1.62,21.);
 }
 return (video?vec3(.753,.847,1.):vec3(1.,.895,.797))*light*a*lamp_visibility(local,video,0.);
}
vec3 air_lamp(vec3 v,bool video,vec3 loss,float diameter){
 if(strength<=0.)return vec3(0.);
 vec3 local=(video?fill_coords():beam_frame)*v;
 if(local.z>=0.)return vec3(0.);
 float d=length(v);
 vec3 incoming;
 if(volume_optics){
  incoming=volume_irradiance(local,d,video,spot,diameter);
 }else{
  incoming=dry_lamp(local,d,video);
 }
 return incoming*exp(-loss*d);
}

void vertex(){
 center=MODELVIEW_MATRIX[3].xyz;
 float dist=max(.0001,length(center));
 vec3 eye=-center/dist;
 vec3 tx=air_tangent(eye);
 vec3 ty=cross(eye,tx);
 up_eye=VIEW_MATRIX[1].xyz;
 // The entrance opens toward decreasing world Z. Only used where sun>0.
 opening=normalize(.81*up_eye-.59*VIEW_MATRIX[2].xyz);
 projection_gain=vec2(.5*PROJECTION_MATRIX[0].x,-.5*PROJECTION_MATRIX[1].y);
 // All four vertices of this square QuadMesh have the same radius.
 float radius=max(.0001,.70710678*length(VERTEX.xy));
 float diameter=2.*radius;
 pixel_radius=max(.5,VIEWPORT_SIZE.y*abs(projection_gain.y)*radius/max(.025,-center.z));
 vec3 motion=vec3(shape.zw,drift_z);
 vec3 old=(last_view*vec4(center-motion*frame_interval,1.)).xyz;
 vec3 projected=old*(dist/max(.025,-dot(old,eye)))-center;
 vec2 trail=vec2(dot(tx,projected),dot(ty,projected))*(shutter/radius);
 float total=length(trail);
 // The same entrance pupil and focal plane as suspended grains. The blur
 // radius is measured in units of bubble radius at the tangent plane.
 float pupil=.00247*abs(1.-dist/1.62);
 float width=sqrt(pupil*pupil+.00125*.00125*dist*dist);
 float coc=width/diameter;
 float cap=precise_air?5.4:3.3;
 float weight=min(1.,cap/max(.0001,total));
 trail*=weight;
 trail_blur=vec4(trail,min(1.6,coc),weight*min(1.,2.56/max(.001,coc*coc)));
 plane=(VERTEX.xy/radius)*(vec2(1.35+min(1.6,coc))+.5*abs(trail));
 // The disc faces the eye, not the sensor plane. Preserve its solid angle
 // away from the optical axis, especially along the edges of wide lenses.
 vec3 p=center+radius*(plane.x*tx+plane.y*ty);
 POSITION=PROJECTION_MATRIX*vec4(p,1.);
 if(center.z>=-.025 || (strength<=0. && sun<=0.)){
  POSITION=vec4(3.,3.,3.,1.);
 }
 float depth=smoothstep(2.,15.,-CAMERA_POSITION_WORLD.y);
 vec3 fines96=volume_optics?vec3(.68,.6392,.5644)*haze:vec3(.43*haze);
 vec3 loss=mix(vec3(.267,.128,.093),vec3(.303,.145,.087),depth)+fines96;
 attenuation=exp(-loss*dist);
 key_rgb=air_lamp(center-lamp,false,loss,diameter);
 fill_rgb=air_lamp(center-VIDEO_POS,true,loss,diameter);
 // Probe parallax adjusts homogeneous attenuation only. Do not
 // extrapolate a short sediment chord to the far wall.
 bulk96=attenuation;
 if(volume_optics && cloud.w>.001){
  mat3 world96=mat3(INV_VIEW_MATRIX);
  vec3 centre96=cloud.xyz-CAMERA_POSITION_WORLD-vec3(0.,.175,0.);
  vec4 legs96=sediment_legs96(world96*center,world96*lamp,world96*VIDEO_POS,centre96,cloud.w);
  attenuation*=exp(-SED_LOSS47*legs96.x);
  key_rgb*=exp(-SED_LOSS47*legs96.y);
  fill_rgb*=exp(-SED_LOSS47*legs96.z);
 }
 polar_up=vec3(0.);
 polar_down=vec3(0.);
 if(traced && strength>0.){
  for(int j=0;j<8;j++){
   polar_up+=texelFetch(incident,ivec2(j,3),4).rgb*.125;
   polar_down+=texelFetch(incident,ivec2(j,0),4).rgb*.125;
  }
 }
}

// Directions in the grip probe are measured at the hand, not the air
// bubble. Reintersect the stored range shell before gathering the colour.
// At a pole the longitude is immaterial. Refuse a shell behind the bubble.
vec2 sample56(vec3 w,float pad){
 return vec2(.5+atan(w.x+.000001,-w.z)*.159154943,clamp(.5+.5*w.y,pad,1.-pad));
}
vec3 surroundings(vec3 dir,float lod){
 vec3 color=vec3(0.);
 if(traced && strength>0.){
  float pad=exp2(ceil(lod))/128.;
  vec3 offset56=center-lamp-.110*transpose(beam_frame)[2];
  float axial=dot(offset56,dir);
  vec3 side56=offset56-dir*axial;
  float r2=dot(side56,side56);
  vec3 aim56=dir;
  float weight56=0.;
  float path56=.0;
  float span56=.0;
  // One shell solve in real time, two in the recorded high sample mode.
  for(int i=0;i<2;i++){
   if(i==1 && !precise_air)break;
   span56=textureLod(incident,sample56(aim56,.019),1.1).a;
   float proj56=sqrt(max(.0,span56*span56-r2));
   path56=proj56-axial;
   weight56=smoothstep(.09,.42,path56)*smoothstep(.25,.76,proj56/max(.01,span56));
   weight56*=1.-smoothstep(.80,.985,abs(aim56.y));
   aim56=normalize(dir*mix(max(.1,span56),proj56,weight56)+side56*weight56);
  }
  vec4 sampleLight=textureLod(incident,sample56(aim56,pad),lod);
  float plausible=1.-smoothstep(.16,.67,abs(sampleLight.a-span56)/max(.25,span56));
  vec3 base56=textureLod(incident,sample56(dir,pad),lod).rgb;
  // Compensate for the change in outgoing water distance. The incident
  // image already integrates both the lamp leg and the return to the hand.
  vec3 correction=exp(log(max(bulk96,vec3(.0001)))*
                         clamp((path56-span56)/max(.001,length(center)),-1.8,1.8));
  color=mix(base56,sampleLight.rgb*correction,weight56*plausible);
  color=mix(color,aim56.y>.0?polar_up:polar_down,smoothstep(.91,.998,abs(aim56.y)));
 }else if(dir.z<-.012){
  // Outside the screen there is no reliable fallback radiance.
  vec2 st=.5+dir.xy*projection_gain/(-dir.z);
  vec2 bound=.5-abs(st-.5);
  float inside=smoothstep(0.,.063,min(bound.x,bound.y));
  if(inside>0.)color=textureLod(screen,st,2.6+lod).rgb*inside;
 }
 // Daylight at the portal. The emitter is fixed in world coordinates.
 // Do not leave a silver cap attached to the camera in deep water.
 float window_lobe=max(0.,dot(dir,opening));
 color+=sun*vec3(.116,.28,.25)*window_lobe*window_lobe*window_lobe;
 return color;
}

// The body uses a probe at the actual world position of this bubble.
// The stereographic disks overlap the equator by a texel. Evaluate both
// sides of their shared rim so filtering never sees another bubble.
vec3 hemi76(vec3 w,float sign76,float side){
 vec2 q=w.xz/max(.1,1.+sign76*w.y);
 vec2 st=clamp(.5*side+.5*(side-2.)*q,vec2(.5),vec2(side-.5));
 st+=side*vec2(sign76<0.?1.:0.,probe76.x-1.);
 return textureLod(sky76,st/vec2(textureSize(sky76,0)),.0).rgb;
}
vec3 scene76(vec3 dir,float lod,mat3 orient){
 float blend=(traced && use76 && probe76.x>.5)?probe76.y:.0;
 if(blend<.0001)return surroundings(dir,lod);
 vec3 w=orient*dir;
 float side=.5*float(textureSize(sky76,0).x);
 float seam=smoothstep(-.72/side,.72/side,w.y);
 vec3 local=vec3(0.);
 if(seam>0.)local+=seam*hemi76(w,1.,side);
 if(seam<1.)local+=(1.-seam)*hemi76(w,-1.,side);
 float window_lobe=max(0.,dot(dir,opening));
 local+=sun*vec3(.116,.28,.25)*window_lobe*window_lobe*window_lobe;
 if(blend>=1.)return local;
 return mix(surroundings(dir,lod),local,blend);
}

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
vec3 window76(vec3 point,vec3 ray,vec3 water_normal,vec3 source,bool video,float variance,vec3 flux){
 vec3 incoming=point-source;
 float dist=max(.001,length(incoming));
 vec3 to_port=-incoming/dist;
 float align=dot(ray,to_port);
 if(align<.48 || dot(water_normal,to_port)<=0.)return vec3(0.);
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
 return flux*pupil;
}

vec4 interface_sample(vec2 p,vec3 eye,mat2 turn,vec4 curl,float aspect,float soft,float lod,float variance,mat3 orient){
 if(dot(p,p)>1.96)return vec4(0.);
 vec2 a=turn*p;
 a.y/=aspect;
 float x=a.x;
 float y=a.y;
 // Capillary modes in a gravity-oriented frame. Differentiate this same
 // warp to obtain the normal; a wobbling outline with spherical normals
 // leaves motionless vertical highlights across the whole group.
 float X=x+curl.x*(.25-y*y)+curl.y*x*y;
 float Y=y+curl.z*(.27-x*x)+curl.w*x*(.58-x*x);
 float rr=X*X+Y*Y;
 float alpha=1.-smoothstep(1.-soft,1.+soft,sqrt(rr));
 if(alpha<.0001)return vec4(0.);
 // Linearize the deformation at the front hit. A local oblate ellipsoid
 // has an analytic second intersection and a different exit normal.
 vec3 tx=air_tangent(eye);
 vec3 ty=cross(eye,tx);
 vec3 sx=turn[0].x*tx+turn[1].x*ty;
 vec3 sy=(turn[0].y*tx+turn[1].y*ty)/aspect;
 vec3 du=(1.+curl.y*y)*sx+(-2.*curl.x*y+curl.y*x)*sy;
 vec3 dv=(-2.*curl.z*x+curl.w*(.58-3.*x*x))*sx+sy;
 float upDot=dot(up_eye,eye);
 vec3 dw=eye/max(.59,1.-shape.y*.94*upDot*upDot);
 mat3 gradient56=mat3(du,dv,dw);
 vec3 Q=vec3(X,Y,sqrt(max(.000001,1.-rr)));
 vec3 n=normalize(gradient56*Q);
 float ci=clamp(dot(eye,n),0.,1.);
 // Unpolarised Fresnel. Follow the outer reflection, refraction at
 // both interfaces and the first internal reflection independently.
 const float eta=1.333;
 float ct2=1.-eta*eta*(1.-ci*ci);
 float ct=sqrt(max(0.,ct2));
 float rs=(eta*ci-ct)/max(.0001,eta*ci+ct);
 float rp=(ci-eta*ct)/max(.0001,ci+eta*ct);
 float f=ct2<=0.?1.:.5*(rs*rs+rp*rp);
 vec3 ray=reflect(-eye,n);
 vec3 color=f*scene76(ray,lod,orient);
 if(ct2>0.){
  vec3 t=-eta*eye+(eta*ci-ct)*n;
  vec3 D=transpose(gradient56)*t;
  vec3 X2=Q-D*(2.*dot(Q,D)/max(.0001,dot(D,D)));
  vec3 exit_normal=normalize(gradient56*X2);
  float airCos=clamp(dot(exit_normal,t),.0,1.);
  float wetCos=sqrt(max(.0,1.-(1.-airCos*airCos)/(eta*eta)));
  float u=(airCos-eta*wetCos)/(airCos+eta*wetCos);
  float v=(eta*airCos-wetCos)/(eta*airCos+wetCos);
  float backF=.5*(u*u+v*v);
  vec3 through=refract(t,-exit_normal,1./eta);
  vec3 forward56=scene76(through,lod,orient);
  vec3 back56=forward56;
  if(backF*(1.-f)>.012){
   vec3 bounced=reflect(t,exit_normal);
   vec3 thirdDir=transpose(gradient56)*bounced;
   vec3 X3=X2-thirdDir*(2.*dot(X2,thirdDir)/max(.0001,dot(thirdDir,thirdDir)));
   vec3 inward=-normalize(gradient56*X3);
   back56=scene76(refract(bounced,inward,1./eta),min(3.95,lod+.34),orient);
  }
  color+=(1.-f)*mix(forward56,back56,backF);
 }
 vec3 glint=window76(center,ray,n,lamp,false,variance,key_rgb)
           +window76(center,ray,n,VIDEO_POS,true,variance,fill_rgb);
 // Limit subpixel returns in the equivalent sensor footprint, keeping hue.
 glint*=f;
 glint/=1.+dot(glint,vec3(.2126,.7152,.0722))*.37;
 return vec4((color+glint)*alpha,alpha);
}

// Project the uniform circular entrance pupil into two coordinates aligned
// with shutter motion. In normalized transverse position y the marginal
// is (2/pi)*sqrt(1-y*y). Approximate its inverse CDF for signed quantiles
// in [-1,1], preserving both endpoints (peak absolute error < .000072).
float pupil_height57(float u){
 float p=pow(max(0.,1.-abs(u)),.66666667);
 return sign(u)*(1.-p)*(1.+p*(.11617836+p*(.02547608+p*.03406792)));
}
// At this height the aperture contributes a uniform chord along the travel
// axis. Its convolution with a uniform shutter is trapezoidal. Invert the
// central plateau and the two sloping wings, including zero-motion frames.
vec2 shutter_disc57(vec2 uv,float half_trail,float blur){
 float y=pupil_height57(uv.y);
 float chord=blur*sqrt(max(0.,1.-y*y));
 float a=max(half_trail,chord);
 float b=min(half_trail,chord);
 float wing=a*(1.-abs(uv.x));
 float x=wing>=b?a*uv.x:sign(uv.x)*(a+b-2.*sqrt(max(.0,wing*b)));
 return vec2(x,y*blur);
}

void fragment(){
 vec3 eye=normalize(-center);
 vec3 tx=air_tangent(eye);
 vec3 ty=cross(eye,tx);
 float seed=shape.x;
 float phase=seed+clock*(10.+2.1*sin(seed));
 float sag=shape.y;
 float down=atan(-dot(up_eye,tx)+.000001,dot(up_eye,ty));
 float theta=down+.33*sin(.53*phase)+.19*cos(seed);
 mat2 turn=mat2(vec2(cos(theta),-sin(theta)),vec2(sin(theta),cos(theta)));
 float aspect=1.-sag*(.83+.28*cos(phase))*(1.-.75*pow(abs(dot(up_eye,eye)),2.));
 vec4 curl=(sag+.025)*vec4(.26*sin(1.17*phase),.32*cos(.69*phase+seed),
                .39+.16*cos(.83*phase),.36*sin(.56*phase-seed));
 float blur=trail_blur.z;
 float pixel=length(fwidth(plane));
 float soft=clamp(.54*pixel+.18*blur,.014,.37);
 float lod=clamp(.61+3.1*blur+2.08*pixel,.64,3.9);
 // The pupil is already integrated by shutter_disc57. What remains
 // here is the angular extent of one box-filtered pixel after reflection
 // (slope factor 2, 1/12 per axis; pixel is the two-axis norm).
 float variance=clamp(.00031+pixel*pixel/6.,.00031,.28);
 // Resolve moving reflections at their projected shutter length. The ray
 // interval in the tangent plane never needs to be much smaller than
 // the joint aperture / sensor footprint. Use the centre derivative so
 // resolution is constant across each bubble, including its trailing rim.
 // A quad mesh carries its actual diameter in the vertex positions.
 float spacing=max(.003,max(.26*blur,.84/pixel_radius));
 float length_px=length(trail_blur.xy)/spacing;
 int base=precise_air?11:7;
 int cap=precise_air?173:67;
 int taps=clamp(int(ceil(length_px*1.28)),base,cap);
 // Joint pupil + shutter sampling. Uniform shutter times paired with a
 // rotating pupil can revisit the same few offsets on successive rays,
 // repeating high-contrast critical-angle reflections in front of the lens.
 float travel=length(trail_blur.xy);
 vec2 along=travel>.00001?trail_blur.xy/travel:vec2(1.,0.);
 mat2 to_plane=mat2(along,vec2(-along.y,along.x));
 // Interleave four different strata across each 2x2 supersample resolve.
 // The phase is fixed to the sensor (no frame seed). Retain a single
 // distribution in interactive mode without a supersampling resolve.
 vec2 parity57=mod(floor(FRAGCOORD.xy),2.);
 float lane57=precise_air?2.*parity57.x+parity57.y:0.;
 float offset57=precise_air?.125+.25*lane57:.5;
 float shift57=fract(.159154943*seed+.38196601*lane57);
 vec4 sum=vec4(0.);
 for(int i=0;i<taps;i++){
  vec2 u=vec2((float(i)+offset57)/float(taps),fract(.61803399*float(i)+shift57));
  vec2 sample_p=plane+to_plane*shutter_disc57(2.*u-1.,.5*travel,blur);
  sum+=interface_sample(sample_p,eye,turn,curl,aspect,soft,lod,variance,mat3(INV_VIEW_MATRIX));
 }
 if(sum.a<.001)discard;
 vec3 color=sum.rgb/sum.a*attenuation*(sensor_gain*1.105);
 if(volume_optics)color*=dive_balance(color,sensor_gain,sun);
 ALBEDO=color;
 ALPHA=(sum.a/float(taps))*.89*trail_blur.w;
}
