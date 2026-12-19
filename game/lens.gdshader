shader_type canvas_item;
render_mode unshaded;
uniform sampler2D screen:hint_screen_texture,filter_linear_mipmap,repeat_disable;
uniform float clock;
uniform bool action_cam=false;
uniform float effect=1.;
uniform float iso;
uniform bool volume_optics=false;
uniform bool linear_sensor=false;
uniform vec2 pan;
uniform vec3 readout=vec3(0.);
uniform vec3 rotation_span=vec3(0.);
uniform float half_fov=.75355;

const vec3 Y=vec3(.2126,.7152,.0722);
float hash(vec2 p){
 vec3 v=fract(vec3(p.xyx)*.1031);
 v+=dot(v,v.yzx+31.32);
 return fract((v.x+v.y)*v.z);
}
// Chroma noise has a longer integration window and lower resolution
// than the luma samples. Two independent components keep Y unchanged.
vec2 chroma_cell(vec2 p,float frame){
 vec3 v=fract(vec3(p,mod(frame,4096.))*vec3(.1031,.1030,.0973));
 v+=dot(v,v.yzx+33.33);
 return fract((v.xx+v.yz)*v.zy)-.5;
}
vec2 chroma_noise(vec2 p,float t){
 vec2 q=floor(p), f=fract(p);
 f=f*f*(3.-2.*f);
 vec2 a=mix(chroma_cell(q,t),chroma_cell(q+vec2(1.,0.),t),f.x);
 vec2 b=mix(chroma_cell(q+vec2(0.,1.),t),chroma_cell(q+vec2(1.),t),f.x);
 return mix(a,b,f.y);
}

// Camera-space PSF of a compensated housing. The reference coordinate
// is the final 1600 px frame. Derivatives include the rectification map.
// Three evaluation points integrate the longer radial axis of the PSF.
// The last term partially inverts the display transfer while blending:
// retain more light around a saturated return than a gamma-space lerp.
vec3 aperture_rgb(vec3 c0,vec3 c1,vec3 c2,float w){
 vec3 v=mix(c0,.5*(c1+c2),w);
 vec3 residual=(1.-w)*(c0-v)*(c0-v)+.5*w*((c1-v)*(c1-v)+(c2-v)*(c2-v));
 return v+.47*residual/(.11+v);
}
// Base level reconstruction. Differentiating floor(coords) across a quad
// can request the next mip for a Catmull-Rom lobe and soften only one
// side of a pixel. The wide bloom still has its own optical footprint.
vec3 window_sample(vec2 uv,vec2 rr,vec2 bb){
 return vec3(textureLod(screen,uv+rr,0.).r,textureLod(screen,uv,0.).g,textureLod(screen,uv-bb,0.).b);
}
vec3 resolve_window(vec2 uv,vec2 q,vec3 center,float r,vec2 pitch,float rotation_px){
 // Fitted displacement is measured on the OUTPUT grid. The radial
 // eigenvalue of the input warp is .869 + .24*r. Use Euclidean radius
 // in physical pixels, independent of the .62 vertical shaping in r.
 vec2 xy=q*vec2(pitch.y/pitch.x,1.)*.5625;
 float p2=dot(xy,xy);
 float jac_r=.869+.24*r;
 float jac_t=.869+.08*r;
 if(action_cam){
  // Tangential scale and d(radius * scale)/d(radius), respectively.
  jac_t=.802+p2*(.102+.031*p2);
  jac_r=.802+p2*(.306+.155*p2);
 }
 vec2 radial=xy*inversesqrt(max(.000001,p2));
 vec2 tangent=vec2(-radial.y,radial.x);
 vec2 unit_px=vec2(pitch.x/pitch.y,1.)/900.;
 vec2 principal=unit_px*xy*jac_r;
 // Residual lateral colour after calibrating the wide port. Move
 // the sample position, before aperture integration and sharpening.
 // Correct the larger displacements more strongly at the extreme rim.
 float lateral90=(action_cam?.39:.64)-.105*smoothstep(.36,1.4,p2);
 vec2 red=principal*lateral90*(1.37+.77*p2);
 vec2 blue=principal*lateral90*(2.12+1.96*p2);
 vec3 ray=window_sample(uv,red,blue);
 ray.g=mix(ray.g,center.g,.58);
 float coma=smoothstep(.085,1.14,p2);
 vec2 axis=unit_px*radial*jac_r*(.45+.75*coma);
 vec3 near_r=window_sample(uv-axis,red,blue);
 vec3 far_r=window_sample(uv+axis,red,blue);
 vec3 optical=aperture_rgb(ray,near_r,far_r,.023+.237*coma);
 // Evaluate neighbouring gradients in the basis of the actual lens.
 // Local contrast drives the detail gain. Low-amplitude surface chatter
 // receives no edge boost and cannot trigger a red or blue outline.
 // The warp's elliptical radius introduces a small radial component
 // even for an originally tangential step.
 float aspect=pitch.y/pitch.x;
 float shear=action_cam?0.:.16*q.x*q.y*(.62*aspect-1./aspect);
 vec2 cross_axis=unit_px*(tangent*jac_t+radial*shear)*1.72;
 vec3 a=window_sample(uv-cross_axis,red,blue);
 vec3 b=window_sample(uv+cross_axis,red,blue);
 vec2 radial_halo=unit_px*radial*jac_r*(1.75+.46*coma);
 vec3 aa=window_sample(uv-radial_halo,red,blue);
 vec3 bb=window_sample(uv+radial_halo,red,blue);
 vec3 apron=(a+b+aa+bb)*.25;
 vec3 signal=optical-apron;
 float y=dot(optical,Y);
 vec4 sides=vec4(dot(a,Y),dot(b,Y),dot(aa,Y),dot(bb,Y));
 float min_y=min(y,min(min(sides.x,sides.y),min(sides.z,sides.w)));
 float max_y=max(y,max(max(sides.x,sides.y),max(sides.z,sides.w)));
 float contrast=max_y-min_y;
 float local=dot(.46*optical+.54*apron,Y);
 float resolve=smoothstep(.055,.17,contrast)*smoothstep(.037,.20,local);
 float strong=smoothstep(.125,.34,contrast);
 float detail35=0.72000;
 // V40. Separate the channel response near a bright textured wall from
 // the low-ISO floor. All contrast limits here are display-referred.
 float lit40=smoothstep(.215,.435,local);
 float ceiling=1.-smoothstep(.81+.032*detail35,.98,y);
 float fine_ceiling=mix(ceiling,1.-smoothstep(.895,.997,y),lit40);
 float tang=dot(optical-.5*(a+b),Y);
 float mer=dot(optical-.5*(aa+bb),Y);
 float detail=(tang+mer*(1.-.61*coma))*.5;
 float shutters=1.-.61*smoothstep(1.4,8.,rotation_px);
 float boost=(.022+1.068*resolve)*(1.-.26*coma)*ceiling*shutters*(1.-.60*smoothstep(.42,.69,local));
 // Restrain the wide-radius halo, particularly in the outer field.
 // A separate one-pixel luma response below handles real fine structure.
 boost*=1.-lit40*(.092+.225*coma)*resolve;
 // The bright plate retains a wider usable sensor range at the
 // port rim. Recover only a resolved local variation inside that
 // range. Fall back to the same clipping envelope at a silhouette.
 float resolved43=smoothstep(.009,.035,contrast)*(1.-smoothstep(.17,.37,contrast));
 float speed43=smoothstep(.018,.75,iso);
 float gain43=smoothstep(.212+.054*speed43,.43+.077*speed43,local)*resolved43*ceiling*shutters;
 boost+=gain43*(.914+.872*coma);
 // A monotonic step is a poor predictor of the modulation of
 // texture. Restrain signed detail on the dark side of a bright rim.
 float step46=max(abs(sides.x-sides.y),abs(sides.z-sides.w));
 float ledge46=smoothstep(.029,.118,contrast)*smoothstep(.32,.89,step46/max(.001,contrast));
 float undershoot46=(1.-smoothstep(-.018,.005,detail))*smoothstep(.012,.063,max_y-y);
 float soft46=max(ledge46,.85*undershoot46);
 boost*=1.-.90*soft46;
 // The broad detail tap spans 3.4 to 4.4 output pixels. Applying
 // full gain to pores with only a few codes of variation turns
 // mid-band motion into a travelling dark/light pair. Separate that
 // footprint from actual one-pixel resolution before emphasis.
 float shoulder58=smoothstep(.34,.64,local);
 float middle58=1.-smoothstep(.12,.32,contrast);
 float quiet58=(1.-.59*shoulder58)*middle58;
 boost*=1.-.58*quiet58;
 // Share the mid-band gain between the wider tap and the narrow
 // green-channel reconstruction. The same high-contrast grains
 // used to receive both budgets on top of optical edge recovery.
 float overlap96=smoothstep(.27,.56,local)*smoothstep(.018,.11,contrast);
 boost*=1.-.38*overlap96;
 float envelope=(.002+.045*contrast)*(1.-.75*soft46);
 float change=clamp(boost*detail,max(-.062,min_y-y-envelope),min(.057,max_y-y+envelope));
 // Attenuate fine noise more than a mineral boundary. Keep differences
 // between channel centroids when the gain rises in the dark.
 float shadow=1.-smoothstep(.058,.265,local);
 float floor_mix=(.074+.208*shadow)*(1.-resolve);
 // Suppress low-amplitude chatter without flattening larger variations.
 float flat40=(1.-smoothstep(.038,.106,contrast))*lit40;
 floor_mix+=flat40*(.048+.16*coma)*(1.-gain43);
 // Redistribute unresolved energy between the centre and the two
 // axes of the housing PSF. Keep a constant field constant.
 floor_mix+=.102*quiet58*smoothstep(.01,.052,contrast);
 vec3 c=mix(optical,apron,floor_mix);
 // Keep the measured low-frequency colour displacement of the port.
 // The two chroma planes have less bandwidth than green. Limit their
 // high-frequency residual before detail gain, preserving weighted luma.
 vec3 chroma_detail=signal-vec3(dot(signal,Y));
 float chroma_gain=.14*(1.-.78*strong)+lit40*(.235+.255*coma);
 c-=chroma_gain*chroma_detail;
 vec3 slope=(signal-.5*.61*coma*(optical-.5*(aa+bb)))*boost;
 // Apply part of the bounded detail independently in the three
 // sensor planes, before the encoder subsamples the colour fields.
 vec3 lo=min(min(a,b),min(aa,bb));
 vec3 hi=max(max(a,b),max(aa,bb));
 vec3 delta=clamp(slope,max(vec3(-.066),min(vec3(.0),lo-c)-envelope),
                  min(vec3(.061),max(vec3(.0),hi-c)+envelope));
 // Channel-wise sharpening exaggerates a blue edge at the rim.
 float plane_mix=.55-lit40*(.26+.205*coma);
 c+=mix(vec3(change),delta,plane_mix);
 // A small long-baseline phase correction preserves the broad radial
 // offset while the sensor rejects one-pixel red and blue excursions.
 // The shifted response is restricted to chroma and bounded at steep edges.
 vec3 rb_slope=(bb-aa)/(3.50+.92*coma);
 vec3 rb_drift=clamp(rb_slope*lateral90*vec3(.14,0.,-.32)*sqrt(p2),vec3(-.018),vec3(.018));
 c+=lit40*(1.-.55*strong)*(rb_drift-vec3(dot(rb_drift,Y)));
 // A small fraction of the highlight reaches a wider neighborhood
 // and the long tails should not pull the dark side below black.
 // Split fine optical contrast from the wider halo. The outer image
 // is already astigmatic; restore the small luma residual only where
 // the port still resolves single-pixel detail.
 float film_gate=1.-.66*smoothstep(.22,.91,p2);
 vec2 sx=vec2(unit_px.x*jac_r,0.);
 vec2 sy=vec2(0.,unit_px.y*jac_t);
 float side_green=.25*(textureLod(screen,uv-sx,0.).g+textureLod(screen,uv+sx,0.).g+
                         textureLod(screen,uv-sy,0.).g+textureLod(screen,uv+sy,0.).g);
 float fine_y=textureLod(screen,uv,0.).g-side_green;
 float bandpass=fine_y-.285*detail;
 float support=smoothstep(.037,.112,contrast)*smoothstep(.116,.396,local)*(1.-smoothstep(.176,.365,contrast));
 // A measured local excursion must support the narrow lobe. Avoid
 // lifting the whole texture floor or adding detail on moving silhouettes.
 // A monotone transition has opposite neighbours at the extremes of
 // the whole interval. Limit its boost; a narrow ridge can still peak.
 float span40=max(abs(sides.x-sides.y),abs(sides.z-sides.w));
 float step40=smoothstep(.75,.975,span40/max(.001,contrast))*smoothstep(.145,.235,contrast);
 float activity40=smoothstep(.0032,.0185,abs(bandpass))*lit40*(1.-.87*step40);
 float weak40=smoothstep(.031,.077,contrast)*(1.-smoothstep(.086,.155,contrast));
 support=mix(support,1.,.35*activity40*weak40);
 float guard=.004+(.222+.057*detail35+.205*activity40-.052*lit40*step40)*min(.245,contrast);
 float core_gate=film_gate+activity40*(.13+.158*coma);
 float curve=core_gate*support*fine_ceiling*(.34+.66*shutters);
 curve*=1.-.22*lit40+.90*activity40-.18*lit40*step40;
 float old_y=dot(c,Y);
 float micro_y=clamp((1.-.93*soft46)*curve*(2.71+1.45*detail35)*bandpass,-guard,guard);
 // Protect high-contrast mineral grain from double sharpening.
 // At these frequencies the port and sensor already integrate
 // across a coloured edge. Preserve low-contrast shadow detail.
 float texture74=smoothstep(.072,.237,contrast)*smoothstep(.16,.54,local);
 micro_y*=(1.-.32*quiet58)*(1.-.58*texture74);
 c+=clamp(micro_y,min(0.,min_y-old_y-.24*guard),max(0.,max_y-old_y+.24*guard));
 // A resolved edge loses its high band when the wide-radius limiter
 // and the green sensor limiter both reject it. Restore the narrow
 // excursion only where independent spatial supports agree in sign.
 // Stay inside the input extrema, so a monotone step gains no halo.
 float strong58=smoothstep(.13,.32,contrast)*smoothstep(.16,.40,local);
 float agree58=max(0.,detail*fine_y);
 float coverage58=2.*agree58/(.000072+detail*detail+fine_y*fine_y);
 float edge58=strong58*coverage58*film_gate*shutters* fine_ceiling;
 float pre58=dot(c,Y);
 float step58=clamp(.74*fine_y,-.059,.059);
 c+=edge58*(1.-.45*overlap96)*clamp(step58,min(0.,min_y-pre58),max(0.,max_y-pre58));
 // Estimate the residual after directional interpolation. Linear ramps
 // pass through unchanged. A grain, fissure or hard colour edge should
 // not borrow from across the step. Read noise dominates the faint toe.
 float low43=1.-smoothstep(.20+.046*speed43,.413+.052*speed43,local);
 float sigma43=.013+.006*clamp(iso,.0,1.)+.025*sqrt(max(.0,local));
 vec3 east43=.5*(a+b), north43=.5*(aa+bb);
 vec3 gapE43=east43-optical;
 vec3 gapN43=north43-optical;
 vec3 noise43=vec3(.21,.65,.14);
 float e43=dot(gapE43*gapE43+.166*(a-b)*(a-b),noise43);
 float f43=dot(gapN43*gapN43+.166*(aa-bb)*(aa-bb),noise43);
 vec2 affinity43=1./(vec2(1.)+vec2(e43,f43)/(sigma43*sigma43));
 float area43=low43*(1.-smoothstep(.068,.125,contrast))*smoothstep(.14,.66,affinity43.x*affinity43.y);
 vec3 estimate43=(east43*affinity43.x+north43*affinity43.y)/max(.0001,affinity43.x+affinity43.y);
 // Retain the coarse signal in the next sensor band where a
 // shadow already has low energy on both axes. Keep chroma from
 // the lens samples. Reject a mismatch with the wider footprint.
 float avg43=dot(textureLod(screen,uv,clamp(log2(5.1/(900.*pitch.y)),0.,3.)).rgb,Y);
 float flux43=avg43-dot(estimate43,Y);
 // Two estimates of the same local excursion. A resolved fold tends
 // to survive the directional interpolation with the same sign; a
 // single noisy photosite usually does not. The variance proxy uses
 // a read term and a signal-dependent term in display units.
 float drift45=y-avg43;
 float noise46=.000006+.000009*speed43+.000046*max(.0,local);
 float joint46=max(.0,-drift45*flux43);
 float support46=(2.*joint46)/(drift45*drift45+flux43*flux43+2.*noise46);
 // Shrink the wider scale less when both estimates agree. Keep the
 // directional chroma estimate. All decisions use pre-emphasis samples.
 float smooth43=(1.-smoothstep(.008,.041,abs(flux43)))*affinity43.x*affinity43.y;
 float limit45=(1.-smoothstep(.207,.449,local))*(1.-smoothstep(.092,.201,contrast));
 float base45=1.-smoothstep(.010,.071,abs(drift45));
 float smooth45=limit45*base45*sqrt(max(.0,affinity43.x*affinity43.y));
 float dark45=1.-smoothstep(.183,.432,local);
 float rms45=sqrt(.5*(e43+f43)+.000001);
 float confidence45=(1.-smoothstep(.020,.072,rms45))*(1.-smoothstep(.013,.057,abs(drift45)));
 float guard45=dark45*confidence45*(.483+.263*iso);
 float share46=1.-.59*support46;
 float blur46=(.122+.233*speed43)*smooth43+.433*smooth45;
 estimate43+=blur46*share46*flux43;
 c=mix(c,estimate43,min(.927,.813*area43+.472*smooth45));
 c+=clamp(avg43-dot(c,Y),-.076,.076)*(guard45*share46);
 // A bounded luminance-only response for low-contrast bright rock.
 // Use the band between the two interpolated footprints, not the
 // pixel-to-neighbour residual. Do not ring across the lamp edge.
 float plate46=smoothstep(.375,.637,local)*(1.-smoothstep(.851,.977,y));
 float faint46=1.-smoothstep(.072,.164,contrast);
 float band46=mix(-flux43,drift45,.37);
 float cap46=.235*min(.084,contrast);
 // A ramp or a step may also satisfy the agreement test. Keep
 // the contrast of a single boundary under the existing edge limit.
 float sided46=1.-smoothstep(.70,.986,span40/max(.001,contrast))*smoothstep(.008,.053,contrast);
 float response46=plate46*faint46*support46*shutters*sided46;
 c+=response46*(1.-.40*quiet58)*(1.-.48*overlap96)*clamp(.89*band46,-cap46,cap46);
 // Keep sensor luma and the long-baseline red/blue offset. The
 // decimated colour planes integrate over a wider neighbourhood
 // than resolved luminance, particularly across fine white grains.
 vec3 residual48=c-apron;
 float lowpass48=.28*smoothstep(.16,.34,local)*(1.-.30*strong);
 c-=lowpass48*(residual48-vec3(dot(residual48,Y)));
 // Veiling glare and forward scatter have already been integrated in
 // linear radiance. Never add a second, one-sided halo in display space.
 if(linear_sensor)return c;
 float lod=max(0.,log2(8.6/(900.*pitch.y)));
 vec3 mist=textureLod(screen,uv,lod).rgb;
 float port35=0.80000;
 float bloom=smoothstep(.28,.71,max(max_y,1.28*dot(mist,Y)))*(.124+.026*port35);
 // Low-amplitude outer scattering around a bright lens return.
 // Sample sensor-space colour after underwater attenuation, before noise.
 // Restrict the wing to nearby excited pixels to avoid a screen-wide veil.
 vec3 veil35=textureLod(screen,uv,lod+1.72).rgb;
 float wing35=smoothstep(.227,.695,dot(veil35,Y))*smoothstep(.028,.255,contrast);
 c+=port35*.053*wing35*(veil35-c);
 c+=bloom*max(mist-c,vec3(.0));
 return c;
}

void fragment(){
 vec2 q=SCREEN_UV*2.-1.;
 float r=dot(q,q*vec2(1.,.62));
 vec2 uv=.5+.5*q*(1.+effect*(.08*r-.131));
 if(action_cam){
  // Equidistant wide-port approximation on a physical 16:9 sensor.
  // The guard leaves space for rolling readout at the corners.
  vec2 sensor103=q*vec2(1.,SCREEN_PIXEL_SIZE.x/SCREEN_PIXEL_SIZE.y);
  float r103=dot(sensor103,sensor103);
  float warp103=.802+r103*(.102+.031*r103);
  uv=.5+.5*q*mix(1.,warp103,effect);
 }
 vec2 sweep=effect*clamp(pan,vec2(-.025),vec2(.025));
 float rotation_px=0.;
 if(volume_optics){
  // A top-to-bottom sensor centred at the exposure timestamp. Map
  // each ray from the row's attitude into the frame-centre lens.
  vec2 projection=half_fov*vec2(SCREEN_PIXEL_SIZE.y/SCREEN_PIXEL_SIZE.x,-1.);
  vec3 ray=vec3((uv*2.-1.)*projection,-1.);
  vec3 swing=cross(rotation_span,ray);
  rotation_px=length((swing.xy+swing.z*ray.xy)*(.5/half_fov))/SCREEN_PIXEL_SIZE.y;
  ray+=cross(readout,ray)*(.5*q.y*effect*(action_cam?.58:1.));
  uv=.5+.5*ray.xy/(-ray.z*projection);
 }else uv+=q.y*sweep*.27;
 // Reconstruct the warped sensor grid before evaluating local contrast.
 // Catmull-Rom's two positive lobes share a bilinear tap on each axis.
 // Drop the four small corner products and restore DC response.
 vec2 coords=uv/SCREEN_PIXEL_SIZE-vec2(.5);
 vec2 f=fract(coords);
 vec2 base_px=floor(coords)+vec2(.5);
 vec2 a=-.5*f*(1.-f)*(1.-f);
 vec2 d=-.5*f*f*(1.-f);
 vec2 b=1.-a-d;
 vec2 m=.5*f+2.*f*f-1.5*f*f*f;
 vec2 p=(base_px+m/b)*SCREEN_PIXEL_SIZE;
 vec2 tap_before=(base_px-1.)*SCREEN_PIXEL_SIZE;
 vec2 h=(base_px+2.)*SCREEN_PIXEL_SIZE;
 float normalization=b.x*b.y+(a.x+d.x)*b.y+b.x*(a.y+d.y);
 vec3 center=textureLod(screen,p,0.).rgb*(b.x*b.y);
 center+=textureLod(screen,vec2(tap_before.x,p.y),0.).rgb*(a.x*b.y);
 center+=textureLod(screen,vec2(h.x,p.y),0.).rgb*(d.x*b.y);
 center+=textureLod(screen,vec2(p.x,tap_before.y),0.).rgb*(b.x*a.y);
 center+=textureLod(screen,vec2(p.x,h.y),0.).rgb*(b.x*d.y);
 center=clamp(center/normalization,vec3(0.),vec3(1.));
 vec3 c=center;
 if(volume_optics && effect>.001){
  c=resolve_window(uv,q,center,r,SCREEN_PIXEL_SIZE,rotation_px);
 }else{
  // Residual transverse colour outside the corrected image centre.
  vec2 rad=q*min(1.23,.11+.89*r)*effect*.54;
 
  c.r=texture(screen,uv+.00213*rad).r;
  c.b=texture(screen,uv-.00293*rad).b;
  float rim=smoothstep(.29,1.43,r);
  vec2 dx=vec2(SCREEN_PIXEL_SIZE.x,0.);
  vec2 dy=vec2(0.,SCREEN_PIXEL_SIZE.y);
  vec3 left=texture(screen,uv-dx).rgb;
  vec3 right=texture(screen,uv+dx).rgb;
  vec3 top=texture(screen,uv-dy).rgb;
  vec3 bottom=texture(screen,uv+dy).rgb;
  vec3 low=(left+right+top+bottom)*.25;
  vec3 diff=low-c;
  c+=.135*(diff-dot(diff,Y));
  // A camera's detail stage works on luma. Use the unshifted return
  // for part of the edge signal so colour fringes stay chromatic.
  float luma=dot(center,Y);
  c+=.32*(luma-dot(c,Y));
  float surface=smoothstep(.045,.255,luma)*(1.-smoothstep(.71,.94,luma));
  vec4 value=vec4(dot(left,Y),dot(right,Y),dot(top,Y),dot(bottom,Y));
  float lo=min(luma,min(min(value.x,value.y),min(value.z,value.w)));
  float hi=max(luma,max(max(value.x,value.y),max(value.z,value.w)));
  float span=hi-lo;
  float delta=(luma-dot(low,Y))*mix(1.16,.96,rim);
  // Restrict excursions at silhouettes and on suspended grains.
  float headroom=.0035+.076*min(.4,span);
  delta=clamp(delta,max(-.051,lo-luma-headroom),min(.051,hi-luma+headroom));
  c+=delta*smoothstep(.004,.027,span)*surface;
  c=mix(c,low,.185*(1.-surface));
  vec2 smear=q*(.00053+.00057*rim);
  vec3 edge=.5*(texture(screen,uv-smear).rgb+texture(screen,uv+smear).rgb);
  c=mix(c,edge,.091*rim);
 }
 // The 3D stage has already done exposure and ACES mapping.
 c=pow(max(c,vec3(0.)),vec3(.972,.976,.964))*vec3(1.021,1.003,1.026);
 // A soft zero instead of subtracting a fixed black code from
 // even the faintest signal. Match the old response above the toe.
 vec3 offset40=vec3(.031*1.036)-vec3(.007,.009,.012);
 if(volume_optics){
  // Apply one luminance-controlled black correction to both modes.
  // Avoid removing the photosites' faint return a second time.
  offset40*=(1.-exp(-24.00*c))*mix(0.650,1.,smoothstep(0.04,0.15,dot(c,Y)));
 }
 c=c*1.036-offset40;
 float y=max(0.,dot(c,Y));
 float toe=smoothstep(.061,.233,y);
 // Combine a lower black level in deep water with brighter matte
 // midtones. Roll the gain off before it reaches the lamp hotspot.
 float transfer=mix(1.01,volume_optics?1.024:1.118,toe);
 if(volume_optics){
  // A partial rational shoulder. Its output slope is continuous at
  // the join and approaches 1.024 - .133 without a second contrast
  // reversal as the torch crosses a pale rock.
  float over46=max(.0,y-.312);
  transfer-=.133*over46*over46/(max(.312,y)*(.101+over46));
 }else{
  transfer-=.063*smoothstep(.48,.97,y);
 }
 float sat=mix(.76,1.02,toe);
 float warm=smoothstep(.021,.24,c.r-c.b);
 sat+=warm*.041*(1.-smoothstep(.63,.94,y));
 c=vec3(y*transfer)+(c-y)*sat;
 if(action_cam){
  // Wide action camera: compress bright diffuse returns, preserve detail
  // below the white knee and avoid pulling up suspended particles.
  float value103=max(0.,dot(c,Y));
  float body103=smoothstep(.076,.37,value103);
  float shade103=1.-smoothstep(.06,.32,value103);
  float rock103=body103*(1.-smoothstep(.86,1.,value103));
  // Keep the response monotonic across the two gain ranges.
  float film103=value103*(1.-.102*body103)+.008*shade103*smoothstep(.002,.036,value103);
  float near103=dot(textureLod(screen,uv,1.55).rgb,Y);
  float far103=dot(textureLod(screen,uv,3.82).rgb,Y);
  float delta103=near103-far103;
  // Restrict wide-area enhancement to low contrast surfaces. The fine
  // channel is already filtered in resolve_window. Never sharpen the rim.
  float pass103=delta103*exp(-112.*delta103*delta103);
  film103+=rock103*(.34*pass103+.035*(value103-.54));
  vec3 balance103=mix(vec3(.87,1.023,1.05),vec3(1.006,1.009,1.008),body103);
  vec3 dye103=c*balance103;
  dye103-=vec3(dot(dye103,Y));
  c=vec3(film103)+dye103*mix(.92,1.115,rock103);
 }
 float vignette=1.-(action_cam?.223:.176)*smoothstep(.29,1.91,r);
 c*=vignette;
 // Leave midtones and unsaturated shadow colours untouched. Roll off
 // the most exposed channel via a single scale on chroma, reserving
 // finite headroom for the simulated sensor and video conversion.
 if(volume_optics){
  float grey92=dot(c,Y);
  // The optical pipeline has already applied ACES. Keep the upper
  // midtones intact and roll the last stops into a finite video range.
  float knee96=.876;
  float white96=.993;
  float excess96=max(0.,grey92-knee96);
  float x96=excess96/(white96-knee96);
  float tone92=min(grey92,knee96)+excess96*inversesqrt(1.+x96*x96);
  vec3 chroma92=c-vec3(grey92);
  float peak92=max(chroma92.r,max(chroma92.g,chroma92.b));
  float room92=max(0.,white96-tone92);
  float cap92=.27*room92;
  float high92=max(.0,peak92-.73*room92);
  // Keep the small remainder directly. Subtracting two near-ones
  // can rotate the brightest hue once channel headroom is tiny.
  float keep92=1.;
  if(high92>0.){
   float usable96=.73*room92+cap92*(high92/(cap92+high92));
   keep92=usable96/peak92;
  }
  c=vec3(tone92)+chroma92*keep92;
 }else{
  vec3 head=max(c-.899,vec3(0.));
  c-=head*head/(head+.204);
 }
 vec2 pix=FRAGCOORD.xy;
 float tf=mod(floor(clock*30.),4096.);
 float n=hash(pix+tf)-hash(pix+67.-tf*.63);
 float shot=sqrt(clamp(y,.012,.75));
 float speck=.0073+iso*.0092+.0101*shot;
 float t=clock*12.;
 vec2 cell=pix*.292;
 vec2 rb=mix(chroma_noise(cell,floor(t)),chroma_noise(cell,floor(t)+1.),fract(t));
 vec3 chroma=vec3(rb.x,-dot(rb,vec2(.2973,.101)),rb.y);
 vec3 grain=vec3(n)*speck+chroma*(.024+.035*iso)*(1.-smoothstep(.10,.42,y));
 // Independent display grain after the camera's low-light processing.
 if(volume_optics)grain*=.269+.731*smoothstep(.138,.357,y);
 if(action_cam){
  // More luma than colour noise in deep water. The noise floor disappears
  // on a black sensor, including when both lights are switched off.
  float dark103=1.-smoothstep(.08,.42,y);
  grain=.72*grain+vec3(n)*(.0016+.0088*iso*dark103);
 }
 c+=grain*smoothstep(.008,.052,y);
 COLOR=vec4(mix(center,c,effect),1.);
}
