shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled, depth_draw_never, depth_test_disabled;
#include "res://diffuser.gdshaderinc"
#include "res://spring.gdshaderinc"
uniform sampler2D scene : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D depth : hint_depth_texture, filter_nearest;
uniform vec3 lamp;
uniform vec3 axis;
uniform float strength;
uniform float spot;
uniform bool flood70=false;
uniform bool traced=false;
uniform bool rig_visible=false;

uniform mat3 beam_frame;
uniform sampler2D coverage:filter_linear,repeat_disable;
uniform float wall_return;
uniform float silt;
uniform float sun;
uniform float gain=1.0;
uniform vec4 cloud;
uniform float seconds;
uniform mat4 last_view;
uniform float shutter;
uniform bool film_aperture=false;
// Linear RG8. Each read includes both the local concentration and the
// same field prefiltered at 9.4 cm in volume mode (16.4 cm in classic). Use the length of the integration
// interval in metres to suppress unresolved detail along the view ray.
uniform sampler3D suspension:filter_linear,repeat_enable;
const vec3 INV_SPAN=1./vec3(7.5,5.75,9.75);
const float MEAN_DENSITY=.925;
float suspended(vec3 p,float footprint){
 vec2 f=2.55*textureLod(suspension,p,0.).rg;
 float local=mix(f.r,f.g,smoothstep(.08,.55,footprint));
 return mix(local,MEAN_DENSITY,smoothstep(.56,1.85,footprint));
}
// Four-point Gaussian quadrature after changing variables to the
// cumulative return of the broad fill light (1 - exp(-.57*t)).
// Its samples approach the eye continuously as a wall draws nearer.
float fill_density(vec3 origin,vec3 gradient,float path){
 const vec4 nodes=vec4(.06943184,.33000948,.66999052,.93056816);
 const vec4 weights=vec4(.17392742,.32607258,.32607258,.17392742);
 vec4 u=1.-nodes*path;
 vec4 t=-log(u)/.57;
 vec4 width=weights*path/(.57*u);
 vec4 density=vec4(suspended(origin+gradient*t.x,width.x),
                   suspended(origin+gradient*t.y,width.y),
                   suspended(origin+gradient*t.z,width.z),
                   suspended(origin+gradient*t.w,width.w));
 return dot(density,weights);
}
// Evaluate the same LED distribution as the surface and the bounce pass.
// Finite lens width prevents a pinhole singularity just in front of the torch.
uniform sampler2D profile:source_color,filter_linear_mipmap,repeat_disable;
vec3 power_at(vec2 radial,float ahead,float c,float key){
 // Preserve the emitted RGB of the hand lamp in the water column.
 // Unit-luma tints keep the broad and narrow lobe exposure scales.
 vec3 broad=(vec3(1.,.895,.797)/.9102394)*(.137-.124*key)*dish_weight(c,ahead/max(.001,c),false);
 if(key>.5 && c>.94264){
  vec2 pt=vec2(radial.x,-radial.y)/sqrt(.00082+.50160*ahead*ahead);
  float mip=clamp(1.7-log2(max(.11,ahead)),0.,5.);
  vec3 value=textureLod(profile,.5+pt,mip).rgb*(vec3(1.,.91,.824)/.9229252);
  broad+=1.31*value*(1.-pow(clamp((1.-c)/.05736,.0001,1.),1./.34));
 }
 return broad;
}
vec2 depth_uv(vec2 radial,float ahead){
 vec2 slope=radial/max(.0001,ahead);
 return .5+(traced?.5*slope/(.36+.887*abs(slope)):slope/.72);
}

// Two-term Henyey-Greenstein for particles plus a weak Rayleigh
// component. Relative to the isotropic phase 1/(4*pi).
#include "res://chamber.gdshaderinc"
// Scene mips contain linear radiance but no depth. Bound a tap's change
// in luminance relative to the smaller footprint. A lit projection on
// a foreground lip must not flood the dark tunnel behind it. Retain a
// narrow bright return (guide line) when the wider sample is mostly black.
const vec3 LUMA=vec3(.2126,.7152,.0722);
vec3 bounded_tap(vec3 base,vec3 tap,float allowance){
 float y=dot(base,LUMA);
 float delta=dot(tap,LUMA)-y;
 float limit=allowance+y*(delta>0.?1.45:.72);
 return mix(base,tap,min(1.,limit/max(.00001,abs(delta))));
}
#include "res://beam_field.gdshaderinc"
uniform float beam_distance=4.;
uniform bool linear_sensor=false;
uniform bool offline=false;
#include "res://water_path.gdshaderinc"

// Positive shutter times index a symmetric unit pupil. Each rule,
// including the central ray, has second moments (1/4, 1/4) and zero
// cross moments xy, xt, yt. Switching budgets preserves the blur axes.
const vec2 DISC[24]=vec2[24](
 vec2(-0.957896,0.180098),
 vec2(0.358686,-0.470473),
 vec2(0.043735,0.864920),
 vec2(-0.435576,-0.600228),
 vec2(0.370325,0.113400),
 vec2(-0.286982,-0.939110),
 vec2(0.202029,-0.257541),
 vec2(0.901581,0.092628),
 vec2(-0.703734,0.428171),
 vec2(0.307101,-0.664382),
 vec2(0.321589,0.537994),
 vec2(-0.495989,-0.063205),
 vec2(-0.855886,-0.496614),
 vec2(0.287966,0.803892),
 vec2(-0.724200,-0.195024),
 vec2(0.431752,-0.206778),
 vec2(-0.912854,0.250063),
 vec2(0.263345,-0.493102),
 vec2(-0.340943,0.834421),
 vec2(0.069969,0.240009),
 vec2(0.603298,-0.339409),
 vec2(-0.373900,-0.077668),
 vec2(0.068508,-0.800712),
 vec2(0.257693,0.573958)
);

void vertex(){ POSITION=vec4(VERTEX.xy,1.,1.); }
void fragment(){
 vec2 st=SCREEN_UV;
 float z=texture(depth,st).r;
 vec4 pos=INV_PROJECTION_MATRIX*vec4(st*2.-1.,z,1.);
 vec3 dir=normalize(pos.xyz);
 float d=min(42.,length(pos.xyz)/max(pos.w,.0001));
 vec3 color=textureLod(scene,st,0.).rgb;
 // Reproject by exposure in camera space. Limit the trail in fractions of
 // image height, so the same angular motion receives the same blur
 // length horizontally and vertically, including on a wide viewport.
 vec4 old=PROJECTION_MATRIX*last_view*vec4(dir*d,1.);
 vec2 trail=(.5+.5*old.xy/max(.03,old.w)-st)*shutter;
 // Reproject hardware through the two measured torch poses. The mask
 // follows the port, so a close wall retains its world-space velocity.
 float rig=0.;
 float rig_lod=0.;
 if(rig_visible && volume_optics && d<.91){
  vec3 local_housing=beam_frame*(dir*d-lamp);
  rig=1.-smoothstep(.04,.046,length(local_housing.xy));
  rig*=smoothstep(-.008,.0,local_housing.z+.003);
  float glove=1.-smoothstep(.083,.108,length(local_housing.xy-vec2(.019,0.)));
  rig=max(rig,glove*smoothstep(.05,.078,local_housing.z));
  rig*=1.-smoothstep(.25,.34,local_housing.z);
  vec4 previous=PROJECTION_MATRIX*vec4(old_port+transpose(old_window)*local_housing,1.);
  vec2 motion=(.5+.5*previous.xy/max(.03,previous.w)-st)*shutter;
  trail=mix(trail,motion,rig);
  float circle=clamp((1./max(.15,-dir.z*d)-.88)*.52,.18,2.65);
  rig_lod=film_aperture?0.:rig*log2(1.+circle*VIEWPORT_SIZE.y/900.);
  color=mix(color,textureLod(scene,st,rig_lod).rgb,.78*rig);
 }
 // A fixed focus lens behind a wet window. All distances are in metres.
 // The field angle is that of the effective (corrected) camera. The
 // sagittal and meridional virtual depths vary with cos(i)/cos(t)
 // and its cube, respectively. Residual in-focus spread is applied by
 // the sensor pass. No range or aperture blur in the steady view.
 vec2 pupil_x=vec2(0.);
 vec2 pupil_y=vec2(0.);
 float outside=0.;
 float aperture_weight=0.;
 if(film_aperture && volume_optics){
  float cosine_air=max(.22,-dir.z);
  float cosine_water=sqrt(1.-(1.-cosine_air*cosine_air)/1.77778);
  float ratio=cosine_air/cosine_water;
  float axial=max(.12,d*cosine_air)*.75;
  vec2 virtual_depth=.027+axial*vec2(ratio*ratio*ratio,ratio);
  // Entrance pupil 1.02 mm. Virtual focal plane at 0.93 m in air.
  float focal_pixels=VIEWPORT_SIZE.y*.5*abs(PROJECTION_MATRIX[1][1]);
  vec2 circle=abs((1./virtual_depth-1./.93)*(.00051*focal_pixels));
  // Partial field correction, and no unbounded circles at the edge.
  circle=mix(circle.yy,circle,.62);
  circle*=inversesqrt(vec2(1.)+pow(circle*(900./(4.5*VIEWPORT_SIZE.y)),vec2(2.)));
  // Use pixel axes for both directions, including backends with a Y flip.
  vec2 xy=(st-.5)*VIEWPORT_SIZE;
  vec2 axis_r=dot(xy,xy)>1e-9?normalize(xy):vec2(1.,0.);
  pupil_x=circle.x*axis_r/VIEWPORT_SIZE;
  pupil_y=circle.y*vec2(-axis_r.y,axis_r.x)/VIEWPORT_SIZE;
  outside=max(circle.x,circle.y)*900./VIEWPORT_SIZE.y;
  aperture_weight=smoothstep(.29,.73,outside);
 }
 float raw=length(trail*VIEWPORT_SIZE)/VIEWPORT_SIZE.y;
 float speed=raw/(volume_optics?.022:.0155);
 trail*=max(rig,volume_optics?smoothstep(.20,.52,d):smoothstep(.45,.86,d))*inversesqrt(sqrt(1.+speed*speed*speed*speed));
 float size=length(trail*VIEWPORT_SIZE);
 // At a depth jump, never smear across the nearby rig or adjacent ledge.
 // Test the observed hardware depth against a short local depth plane
 // to keep valid taps on slanted rock. Limit the derivative at occlusions.
 vec2 slope=clamp(vec2(dFdx(z),dFdy(z)),-.017*z,.017*z);
 if(size>.34 || aperture_weight>.001){
  vec3 sum=color;
  float shutter_weight=1.;
  int wings=volume_optics && offline && size>10.?10:5;
  if(aperture_weight>.001){
   wings=offline?12:(size>4.?7:5);
  }
  float inv_samples=1./float(wings*2+1);
  float shutter_mix=smoothstep(.34,1.18,size)*(volume_optics?1.:.693);
  // The central sample and opposite pairs integrate a disc. Pair
  // diaphragm coordinates with shutter time without selecting a
  // single direction for the entire path of a moving point.
  for(int i=-wings;i<=wings;i++){
   if(i==0)continue;
   vec2 step_uv=trail*(float(i)*inv_samples);
   if(aperture_weight>.001){
    int base=wings==12?12:(wings==7?5:0);
    vec2 p=DISC[base+abs(i)-1]*sign(float(i));
    step_uv=step_uv*mix(1.,shutter_mix,aperture_weight)+aperture_weight*(pupil_x*p.x+pupil_y*p.y);
   }
   vec2 uv=clamp(st+step_uv,vec2(.0),vec2(1.));
   float test=textureLod(depth,uv,0.).r;
   float expected=z+dot(step_uv*VIEWPORT_SIZE,slope);
   float error=abs(test-expected)/max(.0001,z);
   float accept=(1.-smoothstep(.034,.138,error))*(volume_optics?1.:1.-.022*float(i*i));
   sum+=accept*textureLod(scene,uv,rig_lod).rgb;
   shutter_weight+=accept;
  }
  color=mix(color,sum/shutter_weight,max(shutter_mix,aperture_weight));
 }
 // Spectral absorption along the view path, plus forward scattering by fines
 // Lamp path and return path share attenuation under the overhang.
 vec3 travel=mat3(INV_VIEW_MATRIX)*dir;
 vec3 arrival=CAMERA_POSITION_WORLD+travel*.5*d;
 vec3 origin=(CAMERA_POSITION_WORLD-seconds*vec3(.029,-.011,-.035))*INV_SPAN;
 vec3 gradient=travel*INV_SPAN;
 float fill_path=1.-exp(-.57*d);
 float mass=fill_density(origin,gradient,fill_path);
 float clarity=clamp(.49+.55*mass,.60,1.44);
 float mineral_depth=smoothstep(2.,15.,-arrival.y);
 vec3 ext=mix(vec3(.267,.128,.093),vec3(.303,.145,.087),mineral_depth)+vec3(1.,.94,.83)*silt*.68;
 float outbound=length(dir*d-lamp);
 // Changing the wrist angle with the lamps off cannot alter the
 // attenuation of daylight arriving from the surface.
 float lamp_path86=strength==0.?0.:outbound;
 // The interface already includes both non-camera paths. Match
 // the displaced surface within the interpolation error of its mesh.
 float common87=1.-sun;
 vec3 end87=CAMERA_POSITION_WORLD+travel*d;
 if(spring_ready && abs(end87.y)<.042 && abs(end87.x)<18. && abs(end87.z-4.)<18. && common87>.0){
  float h87=elevation53(end87.xz-vec2(.029,-.012)*solar_time,solar_time);
  common87*=smoothstep(.0012,.0037,abs(end87.y-h87));
 }
 vec3 trans=exp(-(d+lamp_path86*common87)*ext);
 vec3 plume47=cloud.xyz-CAMERA_POSITION_WORLD-vec3(.0,.175,.0);
 vec3 hand47=mat3(INV_VIEW_MATRIX)*lamp;
 float eye_dust47=0.;
 if(cloud.w>.001){
  vec3 hit47=travel*d;
  eye_dust47=sediment_path47(-plume47,hit47,d);
  float key47=sediment_path47(hand47-plume47,hit47-hand47,outbound);
  trans*=exp(-SED_LOSS47*(eye_dust47+key47*common87));
 }
 if(volume_optics && strength>0.){
  // Excess scattering of the same suspended population on both legs.
  // Correct only the particulate part of the loss around its mean. The
  // solvent still absorbs even if a pocket holds very little sediment.
  vec3 out_origin=origin+mat3(INV_VIEW_MATRIX)*lamp*INV_SPAN;
  vec3 xm=origin+d*gradient;
  vec3 incident=xm-out_origin;
  vec3 incident_step=.33333333*incident;
  float i1=path_density(out_origin+.16666667*incident,incident_step,.33333333*outbound);
  float i2=path_density(out_origin+.5*incident,incident_step,.33333333*outbound);
  float i3=path_density(out_origin+.83333333*incident,incident_step,.33333333*outbound);
  float delta_light=(i1+i2+i3-3.*MEAN_DENSITY)*(.33333333*outbound);
  vec3 return_step=.33333333*d*gradient;
  float r1=path_density(origin+.5*return_step,return_step,.33333333*d);
  float r2=path_density(origin+1.5*return_step,return_step,.33333333*d);
  float r3=path_density(origin+2.5*return_step,return_step,.33333333*d);
  float delta_eye=(r1+r2+r3-3.*MEAN_DENSITY)*(.33333333*d);
  trans*=exp(-vec3(.034,.042,.047)*(delta_eye+delta_light*common87));
 }
 // Split the return from the surface into a direct component and two
 // angular lobes. At short ranges much of the forward peak still falls
 // inside a pixel. These effective rates are tuned to the 74 degree view.
 // Only the camera leg redistributes resolved image detail. Both legs
 // receive the existing spectral attenuation once, at final composition.
 float near_clear=smoothstep(.45,.86,d);
 float resolved=smoothstep(1.65,5.,d);
 float tau=d*clarity*(.047+.119*resolved+.18*silt);
 float scattered=near_clear*(1.-exp(-tau));
 float multiple=smoothstep(.08,.84,tau);
 float mip=log2(max(.16,VIEWPORT_SIZE.y/1800.));
 float width=mip+clamp(.52*log2(max(.06,d)*.52),-.71,1.15)+silt*.53;
 vec3 fringe=bounded_tap(color,textureLod(scene,st,2.35+width).rgb,.012);
 vec3 diffuse=bounded_tap(mix(color,fringe,.5),textureLod(scene,st,4.8+width).rgb,.016);
 vec3 veil=mix(fringe,diffuse,.34+.18*multiple);
 // The port redistributes a small share of that same light. Its broad
 // footprint must also lose contrast through silt and opaque clouds.
 vec3 wide_return=bounded_tap(diffuse,textureLod(scene,st,6.85+mip).rgb,.045);
 vec3 port=.016*min(diffuse,vec3(1.7))+.014*min(wide_return,vec3(1.4));
 vec3 haze42=vec3(scattered);
 if(volume_optics){
  vec3 optical42=tau*mix(vec3(.943,1.,1.072),vec3(.66,1.,1.46),spot);
  haze42=(1.-exp(-optical42))*near_clear;
 }
 if(linear_sensor){
  // Redirect port scatter and part of the water wing to
  // the linear camera, after transmission. Only the tight component
  // around the original ray remains local. Keep the full fallback
  // when the camera has no compositor.
  // Match the camera's exchanged water fraction. The port has its
  // own footprint and is not part of this volume scattering budget.
  float enclosed70=flood70?1.-smoothstep(.02,.78,sun):0.;
  float transfer50=near_clear*min(d,3.25)*mix(.030,.012,enclosed70);
  vec3 resolved50=max(vec3(0.),haze42*(.34+.18*multiple)-vec3(transfer50));
  vec3 tight50=max(vec3(0.),haze42-resolved50-transfer50);
  color+=(fringe-color)*tight50+(diffuse-color)*resolved50;
 }else{
  color=mix(color,veil,haze42)*(1.-.030*near_clear)+port*near_clear;
 }
 if(volume_optics){
  // A small amount of forward scatter remains unresolved by the voxel
  // integration. In the water, microscopic amber particles preferentially
  // return light from the lamp-facing side of bright relief. Do not
  // scatter through the port, hand or the air-water aperture of the torch.
  float grazing35=near_clear*(1.-rig)*strength*(1.-sun);
  float strength35=0.80000*grazing35*(.043+.052*multiple);
  vec3 rim35=mix(fringe,diffuse,.39);
  vec3 port_flux35=mix(rim35,wide_return,.13);
  color=mix(color,port_flux35,strength35*vec3(.86,.95,1.));
 }
 // Approximate the loss outside the two collected lobes and preferential
 // loss of red on longer, multiply scattered paths.
 color*=1.-vec3(.41,.245,.221)*(multiple*scattered);
 // A weak wide lobe from the illuminated water ahead, integrated over
 // the viewing path. In darkness the lobe disappears with the scene.
 float length_weight=1.-exp(-.29*max(.0,d-1.25));
 vec3 medium_return=min(diffuse,vec3(.58))*exp(-.096*d);
 float available=dot(medium_return,LUMA);
 vec3 pool_return=length_weight*clarity*available*vec3(.003,.018,.027);
 vec3 back=vec3(.0015,.0072,.011)*(volume_optics?strength:.04+.96*strength)*(.61+.40*mass)+vec3(.006,.064,.062)*sun;
 if(volume_optics){
  // Blue-green radiance returned along a long, illuminated column.
  // Use only existing light; no extra floor when the torch is off.
  float long_path=(1.-sun)*strength*smoothstep(1.75,6.,d)*(1.-exp(-d*.28));
  float direct=dot(color*trans,LUMA);
  float shadow=1.-smoothstep(.012,.125,direct*gain);
  float remote=long_path*shadow*(.83+.17*clarity);
  // Backscatter from the extended illuminated column behind the
  // hotspot. Keep it behind nearby occluders and extinguish with the lamp.
  // Exchange the pedestal of unresolved scatter for the incident
  // field at depth. Retain the entrance contribution on sunlit views.
  back-=vec3(.0015,.0072,.011)*strength*(.61+.40*mass)*vec3(.19,.37,.58)*long_path;
  float drift37=smoothstep(.24,1.25,mass);
  vec3 offshore37=mix(vec3(.00013,.00101,.00230),vec3(.00041,.00212,.00342),drift37);
  back+=remote*offshore37*(.77+.36*spot);
  trans*=1.+vec3(-.060,-.040,.065)*remote;
  // In closed water the flood and its bracket already contribute
  // through both integrals in camera_column97. Do not also illuminate
  // the column with a direction-independent copy of those lamps.
  // Keep the sky term and fade the unresolved approximation out as
  // the clear water path opens in front of the housing.
  if(flood70){
   float resolved101=near_clear*(1.-smoothstep(.02,.78,sun));
   back=mix(back,vec3(.006,.064,.062)*sun,resolved101);
  }
 }
 vec3 water=pool_return+back*(1.-exp(-d*.35))*(volume_optics?mix(.61,1.,sun):1.);
 // Replace part of the spatially uniform return by broad forward
 // scattering of the chamber radiance near the eye. The field becomes
 // less representative farther from the grip, so integrate its influence
 // with a 1.8 m decay length and stop at the first surface. Effective
 // scattering coefficients in inverse metres, estimated for these shots.
 float coupling=(has_radiance && volume_optics && strength>0.)?(1.-sun)*near_clear:0.;
 vec3 from_rock45=vec3(0.);
 vec3 unresolved45=vec3(0.);
 if(coupling>0.){
  vec3 field_rgb=chamber_light(dir);
  float segment=(1.-exp(-.56*d))/.56;
  vec3 return_rgb=field_rgb*(segment*clarity*strength)*vec3(.016,.027,.036);
  // Bound only the replacement term when a very close pale rock fills
  // the probe. Preserve its RGB ratio and leave the direct beam intact.
  return_rgb/=1.+dot(return_rgb,LUMA)/.011;
  vec3 previous=(back-vec3(.006,.064,.062)*sun)*(1.-exp(-d*.35))*mix(.61,1.,sun);
  water+=coupling*(return_rgb-.21*previous);
  from_rock45=return_rgb;
  // Preserve daylight. This is the remaining lamp-only pedestal
  // after the partial replacement by the live radiance probe.
  unresolved45=previous*(coupling*(1.-.21*coupling));
 }
 // Soft backscatter from the offset video light on the camera bracket.
 // Integrate the broad lobe only up to the hit point. The beam can cross
 // the view axis, but it cannot brighten the lamp or glove behind it.
 float grain=fract(52.982*fract(dot(FRAGCOORD.xy,vec2(.06711,.005837))));
 if(volume_optics){
  if(strength>0.){
   vec3 loss=ext+vec3(.008,.017,.019)+silt*vec3(.32,.36,.43);
   vec3 column97=camera_column97(dir,d,lamp,loss,mat3(INV_VIEW_MATRIX),CAMERA_POSITION_WORLD,mineral_depth,shutter);
   water+=column97;
   // In a dark, screened column there is no energy for unresolved
   // scatter. Use the two occluded lamp integrals and incident wall
   // radiance already evaluated for this ray. The knee is estimated
   // in linear, pre-exposure radiance. No direct beam is subtracted.
   float energy45=max(.0,dot(column97+from_rock45,LUMA));
   float knee45=.00078*strength;
   float dark45=knee45/(knee45+energy45);
   water-=unresolved45*(dark45*dark45);
   // Low orders outside the resolved single-scattering lobe. Approximate
   // the conditional probability of another scattering on this line.
   // Stop at the eye's first hit. The two shadowed terms already carry
   // the emitter spectrum and the transmittance of both legs.
   float span40=min(d,13.);
   float t40=span40*(.138+.086*silt)*clarity;
   float p40=1.-(1.+t40)*exp(-t40);
   vec3 in40=column97;
   // Saturate the forward peak; unfettered it double-counts the narrow
   // direct return next to the torch. Approximate the broad-field part
   // with a sample of the live chamber radiance at the mean deviation.
   in40/=1.+dot(in40,LUMA)/.008;
   vec3 room40=vec3(0.);
   if(has_radiance){
    vec3 incoming40=normalize(dir+.48*bracket85);
    vec3 field40=chamber_light(incoming40);
    room40=field40/(1.+dot(field40,LUMA)/.084);
   }
   vec3 tail40=(in40*vec3(.42,.94,1.06)+room40*vec3(.016,.055,.074)*strength);
   water+=tail40*p40*(1.-sun)*(.48+.94*spot);

  }
 }else{
 float onaxis=dot(dir,normalize(bracket85));
 float wide=smoothstep(.23,1.,onaxis);
 float path=smoothstep(.45,1.8,d)*fill_path;
 vec3 fill_mist=mix(vec3(.00145,.0059,.0115),vec3(.0042,.0144,.021),smoothstep(.71,1.37,mass));
 water+=strength*(.14+.86*wide)*path*fill_mist*clarity*(1.-.605*spot);
 // Clip to the emitting side of the lens and the first visible surface.
 // The lamp may be aimed across the view, even back towards the camera.
 float first=0.;
 float last=min(d,13.);
 float front=dot(axis,lamp);
 float rise=dot(axis,dir);
 if(front>0.) first=front/max(.00001,rise);
 if(rise<0.) last=min(last,front/rise);
 if(strength>0. && last>first){
  vec2 uv_dir=(beam_frame*dir).xy;
  vec2 uv_lamp=(beam_frame*lamp).xy;
  // Integrate dt/(distance_to_lamp^2 + 0.15^2) in angular coordinates.
  float along=dot(dir,lamp);
  float closest=sqrt(max(.0225,dot(lamp,lamp)-along*along+.0225));
  float start_angle=atan((first-along)/closest);
  float step_angle=(atan((last-along)/closest)-start_angle)/20.;
  float offset_angle=start_angle+step_angle*(.37+.26*grain);
  float step_scale=step_angle/closest;
  vec3 loss=ext+vec3(.008,.017,.019)+silt*vec3(.32,.36,.43);
  vec3 fog=vec3(0.);
  for(int i=0;i<20;i++){
   float t=along+closest*tan(offset_angle+step_angle*float(i));
   float ahead=rise*t-front;
   vec2 radial=t*uv_dir-uv_lamp;
   float r2=dot(radial,radial);
   float l=sqrt(r2+ahead*ahead);
   float beam=ahead/max(.0001,l);
   vec3 flux=power_at(radial,ahead,beam,spot);
   if(max(flux.r,max(flux.g,flux.b))>.0001){
    if(ahead>.04){
     vec2 q=depth_uv(radial,ahead);
     float limit=textureLod(coverage,q,0.).r;
     float feather=traced?.016+.012*limit:.038+.055*limit;
     flux*=1.-.99*smoothstep(limit-feather,limit+feather,ahead);
    }
    // Each lit segment picks up its own drifting concentration and
    // two-leg spectral transmission, even across a partially occluded ray.
    float footprint=step_scale*(l*l+.0225);
    float density=suspended(origin+t*gradient,footprint);
    density=mix(density,1.,.19*silt);
    float mu=clamp((along-t)/max(.0001,l),-1.,1.);
    float phase=5.76*angular_return(mu);
    float aperture=smoothstep(.0001,.036,ahead)*mix(.19,1.,smoothstep(.0,.235,l));
    if(cloud.w>.001)flux*=sediment_beam47(plume47,t*travel,hand47,t,l);
    fog+=flux*phase*density*aperture*exp(-loss*(l+t));
   }
  }
  vec3 scatter=vec3(.02,.034,.044)+silt*vec3(.30,.26,.19);
  water+=strength*scatter*fog*step_scale;
 }
 }
 // Integrate only the illuminated length of the eye ray. The bed and
 // the suspended material read the same solar atlas and ripple phases.
 if(sun>.001 && spring_ready){
  int ns=offline?24:14;
  float step86=min(d,10.)/float(ns);
  vec3 source86=to_sun86();
  float scatterCos=clamp(dot(source86,travel),-1.,1.);
  // A broad forward lobe, regularised by the extent of the skylight.
  float phase86=.84*inversesqrt(pow(1.16-.8*scatterCos,3.));
  vec3 direct86=vec3(0.);
  for(int j=0;j<ns;j++){
   float s=(float(j)+grain)*step86;
   vec3 x=CAMERA_POSITION_WORLD+s*travel;
   vec2 entry=solar_entry86(x);
   vec2 uv=(entry+4.)/12.;
   if(x.y>=0. || any(lessThan(uv,vec2(.001))) || any(greaterThan(uv,vec2(.999))))continue;
   float dep=-x.y;
   // Compare before filtering. A partial interval at a ridge must
   // not interpolate the depth of the foreground with that of the bed.
   vec4 blockers=textureGather(spring_depth,uv,0);
   float eps86=.007+.35*abs(travel.y)*step86;
   vec4 vis=step(vec4(.0001),blockers)*smoothstep(vec4(-eps86),vec4(eps86),blockers-vec4(dep));
   vec2 f=fract(uv*2048.-.5);
   float gate=mix(mix(vis.w,vis.z,f.x),mix(vis.x,vis.y,f.x),f.y);
   if(gate<.001)continue;
   float flux=focus_at_depth(entry,dep);
   float aperture86=.235+.765*entrance_weight86(entry);
   // The volume step averages a wider strip than a wall pixel.
   float band86=mix(flux,1.,smoothstep(.02,.45,step86)*.78);
   // The open hemisphere has no single preferred direction.
   // Keep its broad return separate from the strongly phased sun.
   vec2 sky86=sky_access86(entry);
   float diffuse86=solar_weight86(sky86,aperture86,0.);
   float beam86=1.12*sky86.r*aperture86*band86;
   float rho=.53*diffuse86+phase86*beam86;
   rho*=mix(1.,suspended(origin+gradient*s,step86),.22);
   vec3 depth86=exp(-dep*vec3(.298,.131,.107)*1.362-s*ext);
   direct86+=depth86*gate*rho;
  }
  water+=vec3(.0062,.019,.0197)*sun*direct86*step86;
 }
 // Short, warm veiling light kicked back along the incident ray.
 if(volume_optics){
  water+=near_return78(dir,lamp,axis,beam_distance,d,coupling,wall_return);
 }else{
  float glow=exp(-9.*(1.-max(0.,dot(axis,dir))));
  water+=vec3(.028,.028,.025)*wall_return*(.35+.65*glow)*(1.-exp(-d*1.92));
 }
 // The diffuse tail is fed by the local incident field, not a white
 // camera-space wash. Retain some warm, uneven floc near the bottom.
 if(eye_dust47>.0001 && strength>0.){
  float t=clamp(dot(plume47,travel),0.,d);
  vec3 sample47=(travel*t-plume47)*1.65+seconds*vec3(.067,-.126,.043);
  float floc47=smoothstep(.27,1.54,suspended(sample47*INV_SPAN,.12));
  float turn47=max(.0,dot(axis,travel));
  float src47=(.00083+.00148*turn47*turn47+.014*wall_return)*strength;
  vec3 veil47=vec3(1.,.91,.74)*src47*(.54+.86*floc47);
  water+=veil47*(1.-exp(-1.38*eye_dust47));
 }
 // Roll off high-energy returns from retroreflective line tags before bloom.
 vec3 light=max(vec3(0.),(color*trans+water)*gain*1.105);
 if(volume_optics){
  // One common camera response for both emitters, mixed reflected
  // radiance, resolved caustics and suspended particles. No second
  // spotlight, proxy normal, visibility lookup or emitter share here.
  light=capture78(light,gain,sun);
 }
 float peak=max(max(light.r,light.g),light.b);
 ALBEDO=linear_sensor?light:light/(1.+max(0.,peak-1.12)*.185);
}
