shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
#include "res://diffuser.gdshaderinc"
uniform float elapsed;
uniform float brightness;
#include "res://spring.gdshaderinc"
uniform float spring_sun86=.0;
uniform float haze;
uniform vec4 cloud=vec4(0.);
uniform float spot;
uniform bool traced=false;
uniform mat3 beam_frame;
uniform sampler2D coverage:filter_linear,repeat_disable;
uniform sampler3D suspension:filter_linear,repeat_enable;
uniform vec3 beam;
uniform vec3 axis;
uniform mat4 last_view;
uniform float shutter;
uniform float frame_interval;
uniform float sensor_gain=1.;
varying vec3 profile_shape;
varying vec2 image_path;
varying float cell_span;

varying float opacity;
varying vec3 tint;
varying float falloff;
varying vec2 spread;

// Evaluate the same LED distribution as the surface and the bounce pass.
// Finite lens width prevents a pinhole singularity just in front of the torch.
uniform sampler2D profile:source_color,filter_linear_mipmap,repeat_disable;
vec3 power_at(vec2 radial,float ahead,float c,float key){
 // Preserve the emitted RGB of the hand lamp in the water column.
 // Unit-luma tints keep the broad and narrow lobe exposure scales.
 vec3 broad=(vec3(1.,.855,.701)/.8747082)*(.137-.099*key)*dish_weight(c,ahead/max(.001,c),false);
 if(key>.5 && c>.94264){
  vec2 pt=vec2(radial.x,-radial.y)/sqrt(.00082+.50160*ahead*ahead);
  float mip=clamp(1.7-log2(max(.11,ahead)),0.,5.);
  vec3 value=textureLod(profile,.5+pt,mip).rgb*(vec3(1.,.815,.648)/.8422736);
  broad+=1.31*value*(1.-pow(clamp((1.-c)/.05736,.0001,1.),1./.34));
 }
 return broad;
}
vec2 depth_uv(vec2 radial,float ahead){
 vec2 slope=radial/max(.0001,ahead);
 return .5+(traced?.5*slope/(.36+.887*abs(slope)):slope/.72);
}

#include "res://beam_field.gdshaderinc"
// Short-exposure samples of the rotating emitter in its own frame.
// For the water ray the pixel is stationary, while a drifting flake
// supplies its two different view-space endpoints.
uniform mat3 old_window;
uniform vec3 old_port;
uniform sampler3D floc:filter_linear,repeat_enable;
const vec3 INV_FLOC=1./vec3(1.2544,.9728,1.4848);
vec3 floc_position(vec3 world_drift,float t){
 // Superpose two transverse shears in advected, metric coordinates.
 // Each shear has unit Jacobian and does not compress the material.
 world_drift.x+=.034*sin(world_drift.z*5.13+world_drift.y*2.48+t*.51);
 world_drift.y+=.042*sin(world_drift.x*4.32-world_drift.z*2.48+t*.43);
 return world_drift*INV_FLOC;
}
float filament(vec3 uv,vec3 du,float width){
 // Use the same 2-point box quadrature as for the coarser field.
 vec2 f=(textureLod(floc,uv-du*.288675,0.).rg+textureLod(floc,uv+du*.288675,0.).rg)*(255./128.);
 float c=mix(f.r,f.g,smoothstep(.023,.095,width));
 return mix(c,1.,smoothstep(.102,.254,width));
}
vec3 exposed_key(vec3 local,vec3 previous,float span,float exposure,float narrow){
 // Two-point Gauss rule over shutter time. Cap the excursion if a
 // discontinuity would extrapolate the emitter behind the diver.
 vec3 shift=(previous-local)*(.288675135*exposure);
 float len=length(shift);
 if(len<.00014)return volume_irradiance(local,length(local),false,narrow,span);
 shift*=min(1.,(.017+.058*length(local))/len);
 vec3 a=local+shift,b=local-shift;
 return .5*(volume_irradiance(a,length(a),false,narrow,span)+
            volume_irradiance(b,length(b),false,narrow,span));
}
// Use the same angular law as the unresolved water. mu is the angle
// between propagation from the lamp and propagation towards the eye.
// Normalise near 160 degrees. The separate specular term can brighten
// one lamp while the other stays faint on the same tumbling platelet.
float sediment_return(vec3 incident,vec3 eye_ray,vec3 face,float mica){
 vec3 ray=incident*inversesqrt(max(1.e-8,dot(incident,incident)));
 float mu=clamp(-dot(ray,eye_ray),-1.,1.);
 float f=1.8281-1.82*mu;
 float b=1.1521+.78*mu;
 float lobe=.1638207*inversesqrt(f)/f+.0144143*inversesqrt(b)/b+.0225*(1.+mu*mu);
 vec3 half_ray=ray+eye_ray;
 float h=dot(face,half_ray);
 float h2=clamp(h*h/max(.0001,dot(half_ray,half_ray)),0.,1.);
 float h4=h2*h2;
 float h8=h4*h4;
 return min(1.42,lobe*8.32)+mica*(h8*h8*h4);
}
// The same sky aperture, first hit and moving irradiance as the rock.
// A grain has no horizontal receiving plane. Undo its projected cosine
// and let the platelet and the underwater phase function scatter light.
vec3 grain_sun86(vec3 point86,mat3 view86,vec3 sight86,vec3 face86,float mica86){
 float depth86=-point86.y;
 if(depth86<=.0)return vec3(0.);
 vec3 down86=vec3(.34,-1.,.86);
 vec3 up86=vec3(0.,1.,0.);
 vec2 entry86=point86.xz+point86.y*down86.xz;
 vec2 offset86=(entry86-vec2(1.16,1.68))*vec2(.39,.285);
 float gap86=exp(-dot(offset86,offset86));
 // The soft sky term is shared with the wrist housing, even in shade.
 vec3 sky86=vec3(.062,.104,.119)*exp(-vec3(.303,.145,.099)*depth86)*(.24+.76*gap86);
 vec3 direct86=pool_light(point86,up86,up86)*length(down86);
 if(volume_optics && cloud.w>.001){
  // Integrate from the grain toward the surface. Broad sky is
  // represented by a vertical chord, sun by the refracted direction.
  vec3 from96=point86-cloud.xyz+vec3(0.,.175,0.);
  sky86*=exp(-SED_LOSS47*sediment_chord96(from96,depth86*up86,depth86,cloud.w));
  direct86*=exp(-SED_LOSS47*sediment_chord96(from96,-depth86*down86,depth86*length(down86),cloud.w));
 }
 float phase86=sediment_return(view86*normalize(down86),sight86,face86,mica86);
 vec3 haze86=volume_optics?vec3(.68,.6392,.5644)*haze*depth86:vec3(.43*haze*depth86);
 return smoothstep(.0,.025,depth86)*(sky86*exp(-haze86)+direct86*phase86*exp(-haze86*length(down86)));
}
void vertex(){
 vec3 p=MODEL_MATRIX[3].xyz;
 vec3 center=CAMERA_POSITION_WORLD;
 float seed=INSTANCE_CUSTOM.r;
 float size=INSTANCE_CUSTOM.g;
 bool micro=volume_optics && abs(INSTANCE_CUSTOM.b-.76)<.05;
 float fine=step(.5,INSTANCE_CUSTOM.b);
 profile_shape=vec3(1.,0.,0.);
 image_path=vec2(0.);
 cell_span=0.;
 // Keep composition, size scatter and rotation phase fixed to each grain.
 vec3 grain=fract(seed*vec3(53.361,79.321,61.827)+size*vec3(37.159,51.837,41.719));
 vec3 base=p;
 p+=vec3(.029*elapsed+.078*sin(.71*elapsed+p.z),.046*cos(elapsed*.52+p.x)-.017*elapsed*seed,-.035*elapsed);
 // A weak curl in the flow. Its derivative below belongs to the same
 // particle in world space, even as the camera turns.
 vec3 wave=base.zxy*1.87+elapsed*vec3(1.06,.68,.86);
 vec3 sway=vec3(.024,.031,.025)*(.46+.72*grain.x);
 if(volume_optics)p+=sway*sin(wave);
 float range=micro?2.4:mix(5.,1.91,fine);
 p=mod(p-center+vec3(range),vec3(range*2.))-vec3(range);
 vec4 v=VIEW_MATRIX*vec4(p+center,1.);
 float d=length(p);
 if(volume_optics && (d<.17 || d>range || v.z>-.035)){
  POSITION=vec4(0.,0.,2.,1.);
 }else{
 vec3 medium=p+center-elapsed*vec3(.029,-.011,-.035);
 vec3 old=(last_view*v).xyz;
 // Include the local drift relative to the shutter endpoints as well
 // as camera motion. Nearby grains have independent vertical velocities.
 vec3 drift=vec3(.029+.055*cos(.71*elapsed+medium.z),-.024*sin(elapsed*.52+medium.x)-.017*seed,-.035);
 if(volume_optics){
  drift=vec3(.029+.05538*cos(.71*elapsed+base.z),-.02392*sin(elapsed*.52+base.x)-.017*seed,-.035);
  drift+=sway*cos(wave)*vec3(1.06,.68,.86);
 }
 vec3 slip=mat3(VIEW_MATRIX)*drift;
 if(volume_optics)slip=mat3(last_view)*slip;
 old-=slip*(volume_optics?frame_interval:.0333);
 vec3 delta=v.xyz-beam;
 float outbound=length(delta);
 float cone=dot(delta,axis)/max(.0001,outbound);
 // Match the width of the volume and its finite emitting aperture.
 float ahead=cone*outbound;
 vec3 local=beam_frame*delta;
 vec3 light=vec3(0.);
 if(!volume_optics){
 light=power_at(local.xy,ahead,cone,spot)*smoothstep(.0001,.036,ahead);
 vec2 st=depth_uv(local.xy,ahead);
 float depth=textureLod(coverage,st,0.).r;
 float feather=traced?.016+.012*depth:.038+.055*depth;
 light*=1.-.99*smoothstep(depth-feather,depth+feather,-local.z);
 }

 // Rendered after the water pass. Apply selective absorption to the
 // linear, additive return along both legs of the light path.
 float path=d+outbound;
 vec3 material_color=mix(vec3(.44,.76,.94),vec3(1.,.83,.58),grain.x);
 // Most of the achromatic distance rolloff is in opacity below.
 float water_depth=smoothstep(2.,15.,-(center.y+.5*p.y));
 vec3 extinction=mix(vec3(.267,.128,.093),vec3(.303,.145,.087),water_depth);
 // The resolved grains and the bulk water share both loss paths,
 // including the different baselines of the key and fill in silty water.
 if(volume_optics)extinction+=vec3(1.,.94,.83)*(.68*haze);
 tint=material_color*exp(-path*(volume_optics?extinction:extinction-vec3(.069)));

 // Directional grain return in the broad camera light and hand beam.
 // Clouds and grains share advected coordinates, also when turning back.

 vec3 uvw=medium/vec3(7.5,5.75,9.75);
 float local_density=2.55*textureLod(suspension,uvw,0.).r;
 // Small grains follow fine concentrations more strongly than flakes.
 float density=max(.16,.90+mix(1.12,1.54,fine)*(local_density-.925));
 if(volume_optics)density=mix(.275,1.82,smoothstep(.10,1.88,local_density));
 if(volume_optics){
  float concentration=textureLod(floc,floc_position(medium,elapsed),0.).r*(255./64.);
  density*=mix(1.,concentration,micro?.72:.34);
 }
 float flick=.5+.5*sin(6.283*grain.z+(.41+.86*grain.x)*elapsed);
 float glint=grain.z*grain.z*flick*flick*flick;
 if(volume_optics)glint=0.;
 float reflectance=(.106+1.22*seed*seed*seed)*(.62+.47*flick+1.18*glint);
 vec3 camray=v.xyz-vec3(-.37,.13,-.13);
 float wide=smoothstep(.38,.978,dot(normalize(camray),normalize(bracket85)));
 vec3 fill_tint=vec3(.753,.847,1.)/.8380622;
 // The broad lamp and the key take different paths to the same grain.
 vec3 correction=exp((outbound-length(camray))*extinction);
 vec3 broad=fill_tint*correction*(.039+.152*wide)/(.75+.54*dot(camray,camray));
 vec3 flake_face=vec3(0.,0.,1.);
 float concentration96=volume_optics?0.:haze;
 vec3 eye96=vec3(1.);
 if(volume_optics){
  // Match the two surface and volume lobes. The small-area highlights
  // still have an individual phase response and catchment per grain.
  light=exposed_key(local,old_window*(old-old_port),0.,shutter,spot)*.034;
  broad=correction*volume_irradiance(fill_coords()*camray,length(camray),true,spot,0.)*(.038+.024*spot);
  // Shared plume in world coordinates. A grain can be clear of the
  // cloud while one lamp is behind it. The eye leg also covers daylight.
  if(cloud.w>.001){
   mat3 world96=mat3(INV_VIEW_MATRIX);
   vec3 centre96=cloud.xyz-center-vec3(0.,.175,0.);
   vec4 legs96=sediment_legs96(p,world96*beam,world96*VIDEO_POS,centre96,cloud.w);
   eye96=exp(-SED_LOSS47*legs96.x);
   light*=exp(-SED_LOSS47*legs96.y);
   broad*=exp(-SED_LOSS47*legs96.z);
   concentration96=min(1.,legs96.w);
  }
  // Tumble in the water frame, independent of the camera. Keep the
  // diffuse material, size, shape and the two glints on this one grain.
  float spin=TAU*grain.z+elapsed*(.36+.47*grain.y);
  float tilt=.89*(2.*seed-1.)+.10*sin(spin*.67+TAU*grain.x);
  float radius=sqrt(max(.0001,1.-tilt*tilt));
  flake_face=mat3(VIEW_MATRIX)*vec3(radius*cos(spin),tilt,radius*sin(spin));
  float mica=4.8*smoothstep(.69,.99,grain.x);
  vec3 eye_ray=v.xyz/max(.0001,d);
  light*=sediment_return(delta,eye_ray,flake_face,mica);
  broad*=sediment_return(camray,eye_ray,flake_face,mica);
 }
 vec3 lit=volume_optics?broad+light:broad+light/(.62+.64*outbound*outbound);
 float fade=smoothstep(.22,.43,d)*(1.-smoothstep(3.3,4.92,d));
 if(fine>.5){
  lit=volume_optics?.61*broad+.85*light:.61*broad+.85*light/(.67+.65*outbound*outbound);
  fade=micro?smoothstep(.22,.51,d)*(1.-smoothstep(1.61,2.38,d)):smoothstep(.24,.49,d)*(1.-smoothstep(1.28,1.89,d));
  reflectance=(.14+1.01*seed*seed)*(.58+.54*flick+.82*glint);
 }
 float irradiance=max(1e-8,dot(lit,vec3(.2126,.7152,.0722)));
 tint*=lit/irradiance;
 opacity=4.95*brightness*fade*density*irradiance*reflectance;
 if(spring_sun86>0.){
  // The solar leg is already attenuated in world space. Preserve the
  // original LED transfer on its own path. Combine both in linear light
  // before the common exposure shoulder and shutter integration.
  float mica86=volume_optics?4.8*smoothstep(.69,.99,grain.x):.0;
  vec3 sky86=grain_sun86(center+p,mat3(VIEW_MATRIX),v.xyz/max(.0001,d),flake_face,mica86);
  // Match the integrated grain return at the entrance. The fine-grain
  // response sits between the two original source responses.
  sky86*=.18*.27*spring_sun86*(fine>.5?.72:1.);
  float source86=dot(sky86,vec3(.2126,.7152,.0722));
  vec3 rgb86=sky86*material_color*exp(-d*(volume_optics?extinction:extinction-vec3(.069)));
  if(brightness>0.){
   float lamp86=brightness*irradiance;
   if(!volume_optics)lamp86*=exp(-.43*haze*outbound);
   source86+=lamp86;
   rgb86+=lamp86*tint;
  }
  if(!volume_optics)path=d; // Only the eye leg remains for legacy haze.
  tint=rgb86/max(1.e-8,source86);
  opacity=4.95*source86*fade*density*reflectance;
 }
 if(volume_optics){
  // The glint has already been evaluated for each source.
  // Do not multiply size and albedo by the same random variable.
  // Keep the old micro/normal populations, not a new per-frame jitter.
  float mineral=fract(17.219*seed+47.137*size);
  opacity*=(micro?1.83:3.21)*sensor_gain*(.91+.34*mineral);
  tint*=eye96;
  tint*=dive_balance(tint*opacity,sensor_gain,spring_sun86);
 }
 opacity*=(1.+concentration96*mix(.55,2.7,fine))*(volume_optics?1.:exp(-.43*haze*path));
 // Unit QuadMesh spans -0.5 to 0.5. Combine grain diameter and optical
 // blur in quadrature; a large diffuse disk has a lower peak.
 float diameter=(.00245+.012*size*size*size)*(.69+.68*grain.y)*mix(1.,.45,fine);
 float defocus=.012*(1.-smoothstep(.26,1.15,d))+.00265*d;
 if(volume_optics){
  // A projected circle of confusion scales with |1/d-1/focus|.
  // Express all widths in metres at the grain to combine in quadrature.
  diameter=(.00071+.00334*pow(size,4.5))*(.61+.97*grain.y)*(micro?.29:mix(1.,.49,fine));
  // Porous aggregates: the sparse fringe contributes to the continuous
  // veil, not to the coherent solid core. Smooth compact-diameter limit in
  // metres, near identity below 0.7 mm. Fit parameter, not a measured PSD.
  float clump=diameter/.00185;
  float clump2=clump*clump;
  diameter*=inversesqrt(sqrt(1.+clump2*clump2));
  float pupil=.00247*abs(1.-d/1.62);
  defocus=sqrt(pupil*pupil+.00125*.00125*d*d);
 }
 float width=1.15*sqrt(diameter*diameter+defocus*defocus);
 float original_width=width;
 if(volume_optics){
  // For exp(-pow(2*2.13*x/width,2)), sigma = width / 6.02455.
  // Match the second moment of a square raster cell, pitch^2 / 12.
  // Physical optical spread is independent of raster density. Keep
  // the lens stage responsible for the final housing PSF and the sensor.
  float pitch=(-2.*v.z)/max(.001,abs(PROJECTION_MATRIX[1][1])*VIEWPORT_SIZE.y);
  float cell_width=1.739137*pitch;
  float core_width=.55*original_width;
  width=sqrt(core_width*core_width+cell_width*cell_width);
  cell_span=width/pitch;
  // Apply the shoulder before pixel integration so raster scale cannot
  // change the integrated energy of a sub-pixel return.
  float radiance=opacity*(diameter*diameter)/(original_width*original_width);
  float weight=original_width*original_width/(width*width);
  // Smooth ceiling for the brightest resolved return, evaluated before
  // raster filtering. At any resolution weight is at most 1 / .55^2.
  opacity=weight*radiance/(1.+3.35*radiance);
 }else{
  opacity*=diameter*diameter/(width*width);
  opacity/=1.+1.41*opacity;
 }
 falloff=mix(6.75,4.8,defocus/width);

 // Project the two shutter endpoints. Use a finite line spread with
 // rounded ends, preserving energy as the smear grows longer. Long
 // trajectories fade below the exposure, including when the quad caps.
 vec2 trail=(old.xy*(-v.z)/max(.12,-old.z)-v.xy)*shutter;
 if(volume_optics){
  // last_view maps this housing space into the preceding housing space.
  // old already includes grain advection. Project both shutter endpoints
  // about the current exposure centre, including the radial depth change.
  vec3 extent=(old-v.xyz)*(.5*shutter);
  vec3 early=v.xyz+extent;
  vec3 late=v.xyz-extent;
  vec2 first=early.xy*(-v.z)/max(.001,-early.z);
  vec2 last=late.xy*(-v.z)/max(.001,-late.z);
  trail=first-last;
  v.xy=.5*(first+last);
 }
 float len=length(trail);
 vec2 dir=len>.00002?trail/len:vec2(1.,0.);
 float line=len/width;
 // Dot spread seen through a finite shutter. Width and integrating
 // footprint are independent. The ellipsoid's long axis is tied to
 // the grain, never to the camera movement.
 float bar=min(6.2,.87*line);
 spread=vec2(1.,0.);
 if(volume_optics){
  // Project the long axis of the platelet onto the finite shutter
  // coordinates. UV.y on a camera-facing QuadMesh points down.
  float eccentricity=.24*diameter/original_width*dot(flake_face.xy,flake_face.xy);
  vec2 tangent=vec2(-flake_face.y,flake_face.x);
  float roll=atan(dot(tangent,vec2(dir.y,-dir.x)),dot(tangent,dir)+.000001);
  float stretch=1.+eccentricity*cos(2.*roll);
  float shear=eccentricity*sin(2.*roll);
  spread=dir;
  float streak=min(line,11.);
  profile_shape=vec3(stretch,shear,streak);
  image_path=vec2(1.66+streak,1.66);
  opacity*=min(1.,11./max(.0001,line));
  v.xy+=width*(VERTEX.x*image_path.x*dir+VERTEX.y*image_path.y*vec2(-dir.y,dir.x));
 }else{
 opacity/=1.+bar*1.38+1.45*max(0.,.87*line-bar);
 spread=vec2(1.+bar,bar);
 v.xy+=width*(VERTEX.x*spread.x*dir+VERTEX.y*vec2(-dir.y,dir.x));
  }
 POSITION=PROJECTION_MATRIX*v;
 }
}

// Approximate the integral of exp(-u*u) with a bounded odd function.
// The endpoint difference gives the exposure of a Gaussian spot along
// a line, with the stationary solution as its zero-length limit.
float erf_fast(float u){
 u=clamp(u,-3.,3.);
 return tanh(u*(1.128379+.1024*u*u));
}
float integrate_spot(float x,float y,float half_width,float scale){
 float h=half_width*scale;
 float g=x*scale;
 float along=exp(-g*g);
 if(h>.018)along=.44311346*(erf_fast(g+h)-erf_fast(g-h))/h;
 return along*exp(-y*y*scale*scale);
}
// Exact integral of a bilinear pixel footprint, along the real shutter
// segment. On each interval the two 1D tent functions are linear, and the
// product is quadratic. Its integral depends only on their endpoint values.
float tent_piece(vec2 a,vec2 b,float duration){
 return duration*(dot(a,b.yx)+2.*(a.x*a.y+b.x*b.y));
}
vec2 cell_at(vec2 p,vec2 delta,float t){
 return max(vec2(0.),1.-abs(p+t*delta));
}
float cell_shutter(vec2 p,vec2 delta){
 // Time in [-1,1]. Clip first, then split at the two zero crossings.
 vec2 denom=mix(vec2(-1.),vec2(1.),step(vec2(0.),delta))*max(vec2(.000001),abs(delta));
 vec2 left=(-1.-p)/denom;
 vec2 right=(1.-p)/denom;
 vec2 entry=min(left,right);
 vec2 exit_at=max(left,right);
 float t0=max(-1.,max(entry.x,entry.y));
 float t3=min(1.,min(exit_at.x,exit_at.y));
 if(t3<=t0)return 0.;
 vec2 breaks=clamp(-p/denom,vec2(t0),vec2(t3));
 float t1=min(breaks.x,breaks.y);
 float t2=max(breaks.x,breaks.y);
 vec2 a=cell_at(p,delta,t0);
 vec2 b=cell_at(p,delta,t1);
 vec2 c=cell_at(p,delta,t2);
 vec2 d=cell_at(p,delta,t3);
 return (tent_piece(a,b,t1-t0)+tent_piece(b,c,t2-t1)+tent_piece(c,d,t3-t2))*(1./12.);
}
void fragment(){
 vec2 q=(UV-.5)*2.;
 if(volume_optics){
  vec2 p=q*image_path;
  float a=(p.x-profile_shape.y*p.y)/profile_shape.x;
  float b=p.y*profile_shape.x;
  float h=profile_shape.z/profile_shape.x;
  // Core image plus weaker forward-scattered halo.
  // Most of the wide-angle veil is integrated in the water pass.
  float value=0.;
  // Resolve subpixel particles in pixel axes instead of rotating a sampled
  // Gaussian through the pixel lattice. The integrated tent has unit
  // discrete mass at every subpixel offset, even during motion.
  float resolved=smoothstep(2.16,3.08,cell_span);
  if(resolved>0.){
   value=.91*integrate_spot(a,b,h,2.13)+.035*integrate_spot(a,b,h,1.32);
  }
  if(resolved<1.){
   vec2 pixel=(p.x*spread+p.y*vec2(spread.y,-spread.x))*(.5*cell_span);
   vec2 shift=spread*(.5*profile_shape.z*cell_span);
   // Area of the two existing circular lobes in units of width squared.
   float mask=.17330967*cell_span*cell_span*cell_shutter(pixel,shift);
   value=mix(mask,value,resolved);
  }
  ALBEDO=tint;
  ALPHA=opacity*value;
 }else{
 q.x=max(.0,abs(q.x)*spread.x-spread.y);
 float r2=dot(q,q);
 ALBEDO=tint;
 ALPHA=opacity*exp2(-falloff*r2)*(1.-smoothstep(.66,1.,r2));
 }
}
