// Radiance from an offset finite emitter up to the nearest camera hit.
// u=asinh((t-along)/b) resolves the near field, while far samples grow
// linearly in range. Interval widths follow the same Jacobian as energy.
// Finite quadrature along a *line*, not across neighbouring sightlines.
// Two Gauss nodes within the current cell preserve thin, tilted layers.
// Filter only the residual subinterval, falling back to the bulk density
// gradually for the most distant samples.
float path_density(vec3 p,vec3 step_vec,float span){
 vec3 offset=.288675135*step_vec;
 vec2 rho=(textureLod(suspension,p+offset,0.).rg+textureLod(suspension,p-offset,0.).rg)*1.275;
 float c=mix(rho.r,rho.g,smoothstep(.18,.86,span));
 return mix(c,MEAN_DENSITY,smoothstep(1.08,2.74,span));
}
// BEGIN CIE derived 57-band coefficients (CC BY-SA 4.0).
// See tools/narrows/spectral/README.md and bands.py for sources and fit.
vec3 beam_torch41(float u){
 return vec3(0.930669873,0.892441854,0.808213779)+u*(vec3(-0.307300765,-0.059234323,0.038072165)+u*(vec3(-0.030235669,0.000581453,-0.009218210)+u*(vec3(-0.058924409,0.002726872,0.002907288)+u*(vec3(-0.008565517,-0.001875851,-0.001028178)+u*(vec3(-0.003001148,0.000685582,0.000299461))))));
}
vec3 beam_fill41(float u){
 return vec3(0.698266736,0.922768592,1.143416043)+u*(vec3(-0.359623569,-0.060721707,0.038499290)+u*(vec3(-0.083088386,0.001205118,-0.008386841)+u*(vec3(-0.066659679,0.001888728,0.002529900)+u*(vec3(-0.011732212,-0.001437786,-0.000867859)+u*(vec3(-0.003238592,0.000527783,0.000249025))))));
}
// END CIE derived coefficients
float sediment_path47(vec3 start,vec3 delta,float span){
 return sediment_chord96(start,delta,span,cloud.w);
}
vec4 sediment_components96(vec3 centre,vec3 sample_pos,vec3 source,float t,float s){
 // Integrate extinction on BOTH legs up to the water sample. Only a
 // sample inside the illuminated plume contributes extra backscatter.
 float here=sediment_local96(sample_pos-centre,cloud.w);
 float path=sediment_path47(-centre,sample_pos,t)+sediment_path47(source-centre,sample_pos-source,s);
 return vec4((1.+vec3(5.6,3.32,2.08)*here)*exp(-SED_LOSS47*path),here);
}
vec3 sediment_beam47(vec3 centre,vec3 sample_pos,vec3 source,float t,float s){
 return sediment_components96(centre,sample_pos,source,t,s).rgb;
}
// A scatterer and its reflection see the same spectrum for equal path
// lengths. The matrix fits are shared with the primary camera column.
vec3 particle_tint53(float span,bool video,float narrow){
 float u41=clamp(span/6.-1.,-1.,1.);
 vec3 c41=video?beam_fill41(u41)*vec3(.60,.952,1.293):beam_torch41(u41)*vec3(1.052,1.014,1.106);
 vec3 old41=video?(narrow>.5?vec3(.69,.886,1.):vec3(.753,.847,1.)):vec3(1.,.895,.797);
 const vec3 y53=vec3(.2126,.7152,.0722);
 vec3 gain41=c41/old41*(dot(old41,y53)/max(.001,dot(c41,y53)));
 return mix(vec3(1.),gain41,video?.78:.87);
}
vec3 phase_colour53(bool video,float narrow,float fines){
 vec3 tint=video?vec3(.90,1.05,1.21):mix(vec3(.96,1.,1.09),vec3(.889,.942,1.014),narrow);
 return mix(tint,vec3(1.),fines);
}

float hg(float mu,float g){
 float t=1.+g*g-2.*g*mu;
 return (1.-g*g)*inversesqrt(t)/t;
}
float angular_return(float mu){
 return .953*hg(mu,.91)+.017*hg(mu,-.39)+.0225*(1.+mu*mu);
}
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
float filament(vec3 drift,vec3 delta,float width,float sweep,float local96){
 // Both RG8 channels have unit mean. R resolves the small flocs and
 // G is their 24 mm Gaussian average. flow.bin describes a separate
 // (much larger) sediment distribution. Keep the folds in G when
 // the fine residual becomes too small for the exposure to resolve.
 // As the interval widens, add the central Gauss node. Adjust the
 // outer pair so the energy and second moment of the box are exact
 // throughout the transition from the 2-point to the 3-point rule.
 float centre=(4./9.)*smoothstep(.035,.09,width);
 vec3 offset=.288675135*inversesqrt(1.-centre)*delta;
 vec3 a=floc_position(drift-offset,seconds);
 vec3 b=floc_position(drift+offset,seconds);
 vec2 f=(textureLod(floc,a,0.).rg+textureLod(floc,b,0.).rg)*(255./128.);
 if(centre>0.){
  vec2 mid=textureLod(floc,floc_position(drift,seconds),0.).rg*(255./64.);
  f=mix(f,mid,centre);
 }
 // The samples resolve a longer interval in depth than transverse
 // camera motion. Blend to successively wider filters in metres.
 float fine=(1.-smoothstep(.015,.108,width))*(1.-smoothstep(.007,.041,sweep));
 float folds=(1.-smoothstep(.140,.30,width))*(1.-smoothstep(.039,.118,sweep));
 // Keep the unit-mean concentration of the two fields. In clear
 // water the 24 mm clusters contribute less than the fine residual.
 // The diluted bulk never exceeds .024. Resolve folds only inside
 // the plume using the local concentration from the same beam sample.
 float cluster_mix=mix(.574,1.,smoothstep(.025,.68,local96));
 float fine_mix=.62*fine*mix(.855,1.,cluster_mix);
 return 1.+folds*(cluster_mix*(f.g-1.)+fine_mix*(f.r-f.g));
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
float inv_sinh(float x){
 return sign(x)*log(abs(x)+sqrt(1.+x*x));
}

vec3 beam_volume(vec3 dir,float far_z,vec3 origin,vec3 gradient,vec3 extinction,vec3 motion_sq,bool video,vec4 levels45,vec3 plume47,vec3 lamp47,vec3 key97,float spanTime97){
 vec3 source=video?VIDEO_POS:key97;
 mat3 coords=video?fill_coords():beam_frame;
 vec3 projected=coords*source;
 vec3 heading=coords*dir;
 vec3 prev_heading=old_window*dir;
 vec3 prev_pos=old_window*old_port;
 float first=0.,last=min(far_z,13.);
 float front=-projected.z;
 float rise=-heading.z;
 if(front>0.)first=front/max(.00001,rise);
 if(rise<0.)last=min(last,front/rise);
 if(last<=first)return vec3(0.);
 float along=dot(dir,source);
 // Concentrate steps near the emitting window. A large regularizer
 // skips the return from the first 5 to 12 cm of the pencil beam.
 float radius2=(!video && spot>.5)?.001444:.0225;
 float b=sqrt(max(radius2,dot(source,source)-along*along+radius2));
 // The narrow beam changes fastest as a ray crosses the 68 mm port.
 // Reduce the integration scale only for rays passing near that port.
 // This changes sample spacing and its Jacobian, never the emitter.
 if(!video && spot>.5)b*=mix(.54,1.,smoothstep(.13,.32,b));
 float u0=inv_sinh((first-along)/b);
 float u1=inv_sinh((last-along)/b);
 int count=video?(offline?13:8):(offline?38:22);
 float step_u=(u1-u0)/float(count);
 float growth=exp(step_u);
 float pos=exp(u0+.5*step_u);
 float neg=1./pos;
 float shrink=1./growth;
 vec3 fog=vec3(0.);
 for(int i=0;i<count;i++){
  float t=along+.5*b*(pos-neg);
  float width=.5*b*step_u*(pos+neg);
  pos*=growth;
  neg*=shrink;
  vec3 light_local=heading*t-projected;
  float dist=length(light_local);
  vec3 flux;
  float axial=abs(rise)*width;
  // Even at grazing incidence a ray can intersect the finite window.
  bool core=!video && spot>.5 && (-light_local.z>.75*dist || dist<.13);
  if(core)flux=exposed_key(light_local,prev_heading*t-prev_pos,axial,spanTime97,spot);
  else flux=volume_irradiance(light_local,dist,video,spot,axial);
  if(max(flux.r,max(flux.g,flux.b))<.0001)continue;
  float mu=clamp((along-t)/max(.0001,dist),-1.,1.);
  if(!video && spot>.5)mu=mix(clamp(-rise,-1.,1.),mu,smoothstep(0.,.12,-light_local.z));
  float local96=0.;
  if(cloud.w>.001){
   vec4 plume96=sediment_components96(plume47,t*gradient/INV_SPAN,lamp47,t,dist);
   flux*=plume96.rgb;
   local96=plume96.a;
  }
  float density=path_density(origin+t*gradient,width*gradient,width);
  // A patch of sediment is shared by both lamps. Its distance from
  // the eye controls the fade into the separately integrated bulk.
  if(width<.30 && t<2.90){
   vec3 drift=(origin+t*gradient)/INV_SPAN;
   float sweep=sqrt(max(0.,dot(motion_sq,vec3(1.,t,t*t))));
   float f=filament(drift,width*gradient/INV_SPAN,width,sweep,local96);
   density*=mix(f,1.,smoothstep(1.95,2.90,t));
  }
  // Part of the return comes from the uniform water, independent of flocs.
  density=mix(density,MEAN_DENSITY,.14*(1.-silt));
  density=mix(density,1.,.19*silt);
  // Use both legs at the actual scattering site, including the
  // near-port returns. The neutral matrix sums leave the angular
  // and phase functions intact. Match integrated source power.
   flux*=particle_tint53(dist+t,video,spot);
  // Match the rock and probe midpoint law on each water leg. A
  // distant background cannot change the depth of a foreground floc.
  float mid45=levels45.x+t*levels45.y;
  vec2 depth45=smoothstep(vec2(2.),vec2(15.),vec2(mid45,mid45+levels45.z));
  float extra45=dot(depth45-vec2(levels45.w),vec2(t,dist));
  vec3 optical45=extinction*(dist+t)+vec3(.036,.017,-.006)*extra45;
  fog+=flux*exp(-optical45)*(width*density*angular_return(mu));
 }
 // Surface radiance is expressed without 1/pi. Relative scattering phase
 // therefore has a factor 1/4 in these units. Coefficients are estimated.
 vec3 scatter=vec3(.010,.016,.020)+silt*vec3(.105,.085,.064);
 // The diffuse phase has a short-wavelength tail. Some large-grain
 // backscatter has moved to the explicitly rendered population.
 return .25*scatter*fog*phase_colour53(video,spot,silt);
}

// Eye-to-first-hit scattering. All vectors are in the eye frame
// except the camera position, the world drift and the plume samples.
// Both surfaces sample exactly the same medium up to their first hit.
vec3 camera_column97(vec3 dir,float d,vec3 key97,vec3 loss,mat3 orient97,
                    vec3 camera97,float depth97,float spanTime97){
 vec3 travel=orient97*dir;
 vec3 hand47=orient97*key97,aux47=orient97*VIDEO_POS;
 vec3 plume47=cloud.xyz-camera97-vec3(.0,.175,.0);
 vec3 origin=(camera97-seconds*vec3(.029,-.011,-.035))*INV_SPAN;
 vec3 gradient=travel*INV_SPAN;
 // |a+b*t| is displacement in metres during one shutter interval.
 vec3 a=last_view[3].xyz*spanTime97;
 vec3 b=(mat3(last_view)*dir-dir)*spanTime97;
 vec3 motion_sq=vec3(dot(a,a),2.*dot(a,b),dot(b,b));
 vec4 levels45=vec4(-camera97.y,-.5*travel.y,-.5*hand47.y,depth97);
 vec3 hand40=beam_volume(dir,d,origin,gradient,loss,motion_sq,false,levels45,plume47,hand47,key97,spanTime97);
 levels45.z=-.5*aux47.y;
 vec3 fill40=beam_volume(dir,d,origin,gradient,loss,motion_sq,true,levels45,plume47,aux47,key97,spanTime97);
 return hand40+fill40;
}
