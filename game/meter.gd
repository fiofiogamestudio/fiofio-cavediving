extends CompositorEffect
# Keep exposure on the render device. The scene is still linear here, including
# the contribution from the transparent water, particles and viewing port.
# CPU-side anticipation in optics.gd handles a pan before the next histogram.
const METER = """
#version 450
layout(local_size_x=8,local_size_y=8,local_size_z=1) in;
layout(rgba16f,set=0,binding=0) uniform restrict image2D frame;
layout(std430,set=0,binding=1) restrict buffer State {
 vec4 history;
 vec4 levels;
 uint bin[256];
 vec4 wide77;
} data;
layout(push_constant,std430) uniform Settings {
 vec4 controls; // pass, simulation seconds, lamp mode, open water
} u;
const vec3 Y=vec3(.2126,.7152,.0722);

// Angular transport of linear, already transmitted radiance.
// The tent used at reconstruction is also used to deposit energy.
// An edge cell has its true solid sample weight, including the clamped
// half tent at the border of the picture.
struct Receiver {
 vec4 flux;    // mean RGB and normalized tent area
 vec2 range;   // mean log depth and its variance
 vec2 pad;     // std430 rounds the element stride to 32 bytes
};
layout(set=0,binding=2) uniform sampler2D layer_depth;
layout(std430,set=0,binding=3) restrict buffer Field {Receiver tile[];} samples50;
layout(std430,set=0,binding=4) restrict buffer Response {vec4 tap[];} scatter50;
shared vec4 field50[64];
shared vec2 range50[64];
shared vec2 log54[64];
ivec2 tiles50(ivec2 res){
 int size=max(2,(res.y+63)/126);
 return (res+size-1)/size;
}
int index50(ivec2 pos,ivec2 grid){return pos.y*grid.x+pos.x;}
void deposit50(ivec2 res,ivec2 grid){
 int i=int(gl_LocalInvocationIndex);
 ivec2 cell=ivec2(gl_WorkGroupID.xy);
 vec2 step50=vec2(res)/vec2(grid);
 vec2 center=(vec2(cell)+.5)*step50;
 ivec2 start=max(ivec2(0),ivec2(floor(center-step50)))+ivec2(gl_LocalInvocationID.xy);
 ivec2 end50=min(res,ivec2(ceil(center+step50)));
 vec4 sum=vec4(0.);
 vec2 depth=vec2(0.);
 vec2 moments54=vec2(0.);
 for(int y=start.y;y<end50.y;y+=8){
  for(int x=start.x;x<end50.x;x+=8){
   ivec2 p=ivec2(x,y);
   vec2 loc=clamp((vec2(p)+.5)/step50-.5,vec2(0.),vec2(grid-1));
   vec2 tent=max(vec2(0.),1.-abs(loc-vec2(cell)));
   float w=tent.x*tent.y;
   float z=texelFetch(layer_depth,p,0).x;
   // Reversed Z. The dive camera has near=.028, far=38.
   float logD=-log2(z*(1./.028-1./38.)+1./38.);
   vec2 slope=(2.*(vec2(p)+.5)-vec2(res))*(.753554/float(res.y));
   logD+=.5*log2(1.+dot(slope,slope));
   vec3 rgb54=max(vec3(.0),imageLoad(frame,p).rgb);
   sum+=w*vec4(rgb54,1.);
   float l54=log2(dot(Y,rgb54)+.00016);
   moments54+=w*vec2(l54,l54*l54);
   depth+=w*vec2(logD,logD*logD);
  }
 }
 field50[i]=sum;
 range50[i]=depth;
 log54[i]=moments54;
 barrier();
 for(int k=32;k>0;k>>=1){
  if(i<k){field50[i]+=field50[i+k];range50[i]+=range50[i+k];log54[i]+=log54[i+k];}
  barrier();
 }
 if(i==0){
  vec4 total=field50[0];
  float inverse=1./max(1.e-6,total.a);
  vec2 z=range50[0]*inverse;
  int n=index50(cell,grid);
  samples50.tile[n].flux=vec4(total.rgb*inverse,total.a/(step50.x*step50.y));
  vec2 stops54=log54[0]*inverse;
  samples50.tile[n].pad=vec2(stops54.x,max(.0,stops54.y-stops54.x*stops54.x));
  samples50.tile[n].range=vec2(z.x,max(.0,z.y-z.x*z.x));
 }
}
// Symmetric exchange. A bright pixel and a dark pixel have the same
// pair coefficient. Out-of-frame taps leave that energy in the ray.
// The port has no depth test. The additional, short-angle water term
// is small across a depth break and vanishes at the lamp housing.
void exchange50(ivec2 cell,ivec2 grid){
 if(any(greaterThanEqual(cell,grid)))return;
 int i=index50(cell,grid);
 vec2 a=samples50.tile[i].range;
 vec4 port=vec4(0.),water=vec4(0.);
 vec4 core93=vec4(0.);

 vec2 norm=vec2(0.);
 vec2 sector66=vec2(0.);
 float pixel_angle=1.507108/float(grid.y);
 vec2 inv_var=.5*pixel_angle*pixel_angle/vec2(.032*.032,.055*.055);
 for(int y=-7;y<=7;y++){
  for(int x=-7;x<=7;x++){
   float d2=float(x*x+y*y);
   vec2 weight=exp(-d2*inv_var);
   norm+=weight;
   // Narrow forward cone of the common water segment, in radians.
   // Include the out-of-frame weights in the normalizer. A missing
   // neighbour cannot take any power from this ray.
   float w93=weight.x;

   ivec2 q=cell+ivec2(x,y);
   if(any(lessThan(q,ivec2(0)))||any(greaterThanEqual(q,grid)))continue;
   Receiver b=samples50.tile[index50(q,grid)];
   // Use the dimmer member of each diameter. A bright half-plane
   // beside a dark reflection should not set its exposure pedestal.
   // Only complete pairs are accumulated, once, within the same grid.
   if((y>0 || (y==0 && x>0)) && d2>=9. && d2<=49.){
    ivec2 other66=cell-ivec2(x,y);
    if(all(greaterThanEqual(other66,ivec2(0)))&&all(lessThan(other66,grid))){
     float v66=min(b.pad.x,samples50.tile[index50(other66,grid)].pad.x);
     sector66+=vec2(v66,1.)*smoothstep(8.,29.,d2);
    }
   }
   float gap=a.x-b.range.x;
   float depth_pair50=exp(-10.2*(gap*gap+a.y+b.range.y));
   float nearZ=exp2(min(a.x,b.range.x));
   float path=smoothstep(.45,.86,nearZ)*min(nearZ,3.25);
   vec4 mass=vec4(b.flux.rgb,1.)*b.flux.a;
   // A single pair factor drives both directions. In-scattering and
   // the corresponding loss travel together, even at silhouettes.
   float lost93=1.-exp(-.136*min(nearZ,2.05));
   float pair93=lost93*(.36+.64*depth_pair50)*smoothstep(.055,.58,nearZ);
   core93+=mass*(w93*pair93);
   port+=mass*weight.y;
   water+=mass*(weight.x*depth_pair50*path);
  }
 }
 // Forward scatter is already accounted for in the reflected cone.
 // Limit the additional glare from the flood lamp in closed water.
 float flood60=u.controls.z>.5&&u.controls.z<1.5?1.-smoothstep(.02,.78,u.controls.w):0.;
 vec2 fraction60=mix(vec2(.030),vec2(.0045,.012),flood60);
 scatter50.tap[i]=(fraction60.x/norm.y)*port+(fraction60.y/norm.x)*water
                          +core93/norm.x;
 float ring66=sector66.x/max(.0001,sector66.y);
 float weight66=smoothstep(5.,24.,sector66.y);
 scatter50.tap[i+grid.x*grid.y]=vec4(ring66,weight66,0.,0.);
}
vec4 incoming50(ivec2 pixel,ivec2 res,ivec2 grid){
 vec2 loc=clamp((vec2(pixel)+.5)*(vec2(grid)/vec2(res))-.5,vec2(0.),vec2(grid-1));
 ivec2 a=ivec2(loc);
 ivec2 b=min(grid-1,a+1);
 vec2 f=fract(loc);
 return mix(mix(scatter50.tap[index50(a,grid)],scatter50.tap[index50(ivec2(b.x,a.y),grid)],f.x),
            mix(scatter50.tap[index50(ivec2(a.x,b.y),grid)],scatter50.tap[index50(b,grid)],f.x),f.y);
}
// Mean and variance of log exposure. A neutral, even field returns
// the same signal. Stop crossing a rock silhouette as variance rises.
// Blend distributions of log luminance, retaining the between-tile
// variance. This is equivalent to pooling the tent-weighted samples.
vec2 moments93(vec2 a,vec2 b,float t){
 float d=b.x-a.x;
 return mix(a,b,t)+vec2(0.,t*(1.-t)*d*d);
}
vec2 sensor54(ivec2 pixel,ivec2 res,ivec2 grid){
 vec2 loc=clamp((vec2(pixel)+.5)*(vec2(grid)/vec2(res))-.5,vec2(0.),vec2(grid-1));
 ivec2 a=ivec2(loc),b=min(grid-1,a+1);
 vec2 f=fract(loc);
 return moments93(moments93(samples50.tile[index50(a,grid)].pad,samples50.tile[index50(ivec2(b.x,a.y),grid)].pad,f.x),
            moments93(samples50.tile[index50(ivec2(a.x,b.y),grid)].pad,samples50.tile[index50(b,grid)].pad,f.x),f.y);
}
vec2 surround66(ivec2 pixel,ivec2 res,ivec2 grid){
 vec2 loc=clamp((vec2(pixel)+.5)*(vec2(grid)/vec2(res))-.5,vec2(0.),vec2(grid-1));
 ivec2 a=ivec2(loc),b=min(grid-1,a+1);
 vec2 f=fract(loc);
 int n=grid.x*grid.y;
 return mix(mix(scatter50.tap[n+index50(a,grid)].xy,scatter50.tap[n+index50(ivec2(b.x,a.y),grid)].xy,f.x),
            mix(scatter50.tap[n+index50(ivec2(a.x,b.y),grid)].xy,scatter50.tap[n+index50(b,grid)].xy,f.x),f.y);
}
vec3 irradiance50(vec3 raw,ivec2 pixel,ivec2 res,ivec2 grid){
 vec4 h=incoming50(pixel,res,grid);
 vec3 base=max(raw,vec3(0.));
 // Subtract only the exchanged flux. Matching constant returns cancel
 // before conversion back to the half-float camera image.
 return base+(h.rgb-h.a*base);
}

// Low-frequency scattering of the dome port. Convolve the same weighted
// sensor deposits as the exposure grid. The two 1-D passes transport flux
// and footprint together. Reflect at film edges rather than wrapping to
// the opposite side of the frame. This symmetric kernel is reciprocal.
int mirror78(int x,int n){
 int r=(x<0?-x-1:x)%(2*n);
 return r<n?r:2*n-1-r;
}
// Split flood-port stray light into a local lobe and the much
// weaker angle-independent ghost. The lobe is normalized in linear
// space. Compose both passes so the unscattered fraction is unchanged.
float ghost90(float f){ return .185*f; }
float lobe90(float f){
 float tail=ghost90(f);
 return (1.12*f*(1.-f)+f-tail)/(1.-tail);
}
void aperture78(ivec2 cell,ivec2 grid,bool across){
 if(any(greaterThanEqual(cell,grid))||data.wide77.a<=0.)return;
 int n=grid.x*grid.y;
 int i=index50(cell,grid);
 float sigma=.296*float(grid.y)/1.507108;
 int r=int(ceil(sigma*3.));
 float a=-.5/(sigma*sigma);
 vec4 mixture=vec4(0.);
 float total=0.;
 for(int j=-r;j<=r;j++){
  float k=exp(a*float(j*j));
  total+=k;
  if(across){
   int q=index50(ivec2(mirror78(cell.x+j,grid.x),cell.y),grid);
   vec4 f=samples50.tile[q].flux;
   mixture+=k*vec4(f.rgb*f.a,f.a);
  }else{
   int q=index50(ivec2(cell.x,mirror78(cell.y+j,grid.y)),grid);
   mixture+=k*scatter50.tap[q+2*n];
  }
 }
 mixture/=total;
 if(across)scatter50.tap[i+2*n]=mixture;
 else{
  // Conserve linear light. Each pixel loses the scattered fraction
  // of its own RGB at reconstruction, including at a bright edge.
  scatter50.tap[i]+=mixture*lobe90(data.wide77.a);
 }
}
void main(){
 ivec2 pixel=ivec2(gl_GlobalInvocationID.xy);
 ivec2 res=imageSize(frame);
 ivec2 grid=tiles50(res);
 if(u.controls.x>2.5){aperture78(pixel,grid,u.controls.x<3.5);return;}
 if(u.controls.x< -1.5){deposit50(res,grid);return;}
 if(u.controls.x< -.5){exchange50(pixel,grid);return;}
 if(u.controls.x<.5){
  // 32,768 stratified samples. Keep offsets fixed across successive frames
  // so a diver hovering beside the wall doesn't introduce metering noise.
  vec2 sector=vec2(pixel)+vec2(.25,.375)+.5*vec2(pixel.y&1,pixel.x&1);
  vec2 uv=sector*vec2(1./256.,1./128.);
  ivec2 coord=min(ivec2(uv*vec2(res)),res-1);
  vec3 rgb=irradiance50(imageLoad(frame,coord).rgb,coord,res,grid);
  float y=max(dot(rgb,Y),.000061035);
  int k=int(clamp(floor(16.*log2(y)+192.),0.,255.));
  atomicAdd(data.bin[k],1u);
 }else if(u.controls.x<1.5){
  // The angular exchange already has a normalized tent grid. Sum
  // irradiance with the actual edge-cell weights, once per frame.
  // This stage is dispatched as a single 8 x 8 workgroup. All lanes
  // participate before lane zero updates the histogram and port.
  int lane77=int(gl_LocalInvocationIndex);
  vec4 energy77=vec4(0.);
  for(int j=lane77;j<grid.x*grid.y;j+=64){
   vec4 f=samples50.tile[j].flux;
   energy77+=vec4(f.rgb*f.w,f.w);
  }
  field50[lane77]=energy77;
  barrier();
  for(int step77=32;step77>0;step77>>=1){
   if(lane77<step77)field50[lane77]+=field50[lane77+step77];
   barrier();
  }
  if(lane77!=0)return;
  // Integrate three continuous upper bands of the histogram in stops.
  // A specular grain can exceed white but cannot dictate exposure.
  vec3 sum=vec3(0.);
  float rank=0.;
  const vec3 bottom=vec3(.79,.947,.987);
  const vec3 top=vec3(.947,.987,.998);
  float count=0.;
  for(int k=0;k<256;++k){
   float samples=float(data.bin[k]);
   count+=samples;
   float next=rank+samples/32768.;
   vec3 overlap=max(vec3(0.),min(top,vec3(next))-max(bottom,vec3(rank)));
   sum+=overlap*((float(k)+.5)/16.-12.);
   rank=next;
   data.bin[k]=0u;
  }
  vec3 ev=sum/(top-bottom);
  bool spot=u.controls.z<.5;
  float wall=ev.x+1.55;
  float light=ev.y+.57;
  float high=ev.z-.21;
  float bias=max(.76*high+.24*light,.71*light+.29*wall);
  // Hold the spotlight ceiling and allow the flood to recover
  // a little over half a stop as its bright patch leaves the wall.
  float trim=-max(0.,bias+.45)*.825;
  trim=spot?max(-.995,trim):clamp(trim+.57,-1.19,.57);
  // Further latitude when the upper metering band falls into shadow.
  // The maximum has zero derivative at the old exposure ceiling and
  // near black. Do not drive the gain from the brightness of a bubble.
  if(u.controls.z>.5 && u.controls.z<1.5){
   float deficit79=max(.0,-.45-bias);
   float open79=.32*tanh(.83*deficit79*deficit79/(.52+deficit79));
   trim+=open79*smoothstep(-6.0,-3.0,bias)*(1.-smoothstep(.02,.78,u.controls.w));
  }
  if(u.controls.z>1.5)trim=0.;
  float now=u.controls.y;
  float age=now-data.history.y;
  // A new beam profile changes both the metering field and the shadow
  // transfer. Seed both from this frame, keeping continuous adaptation
  // for motion within a profile. Zero denotes an uninitialized history.
  float profile=1.+u.controls.z;
  bool reset=abs(data.history.z-profile)>.5||age<-.0001||age>.6;
  float previous=data.history.x;
  float response=trim<previous?7.45:1.87;
  float adjusted=reset?trim:mix(previous,trim,1.-exp(-response*clamp(age,0.,.16)));
  // Use a slower, continuous estimate for the camera's log compression.
  // A single droplet crossing a bright patch is not an exposure event.
  float band52=ev.y+adjusted;
  float key52=reset?band52:mix(data.history.w,band52,1.-exp(-3.*clamp(age,0.,.16)));
  // Very broad tail of the port PSF. Limit the measured field of
  // view contribution for a bare emitter close to the lens. The same
  // fraction leaves each ray as is shared across the entire image.
  vec3 avg77=field50[0].rgb/max(1.e-6,field50[0].w);
  float coupling77=.035/(1.+max(.0,dot(avg77,Y)-.022)/.083);
  float enabled77=(u.controls.z>.5 && u.controls.z<1.5)?
   (1.-smoothstep(.02,.78,u.controls.w))*smoothstep(-4.4,-2.39,key52):.0;
  data.wide77=vec4(avg77,enabled77*coupling77);
  data.history=vec4(adjusted,now,profile,key52);
  data.levels=vec4(ev,count);
 }else{
  if(any(greaterThanEqual(pixel,res)))return;
  vec4 raw=imageLoad(frame,pixel);
  // The same optical footprint gives the gain controller a local base.
  vec4 lens52=incoming50(pixel,res,grid);
  vec3 integrated52=max(vec3(0.),raw.rgb);
  vec3 scene52=integrated52+(lens52.rgb-lens52.a*integrated52);
  // A normalized aperture tail leaves constant light and darkness
  // unchanged. Apply before sensor gain, without feeding back into AE.
  scene52=mix(scene52,data.wide77.rgb,ghost90(data.wide77.a));
  vec3 light=scene52*exp2(data.history.x);
  // The broad pair includes much more of the cooler camera light.
  // Use a small blueward correction for its white point, with the
  // entrance transitioning to daylight. Keep the spot white point.
  if(u.controls.z>.5 && u.controls.z<1.5){
   float fill=1.-.70*u.controls.w;
   light*=mix(vec3(1.),vec3(.882,1.006,1.151),fill);
  }
  // Sensor colour response. Compensate for chroma convergence in
  // the upper shoulder of the following display transform. In log
  // space a neutral stays exactly neutral and all channels stay positive.
  float lum=dot(light,Y);
  float shoulder=smoothstep(.24,1.41,lum);
  float spec=1.-smoothstep(1.98,7.6,lum);
  float axis=dot(abs(light-lum),Y)/max(.006,lum);
  float chroma=.33*shoulder*spec*(1.-smoothstep(.38,.93,axis));
  vec3 chromatic=light*pow(clamp(light/max(lum,.0001),.12,2.95),vec3(chroma));
  light=chromatic*((lum+.00001)/(dot(chromatic,Y)+.00001));
  // Meter compensation tapers in gradually towards the upper quarter.
  light*=exp2(-.154*smoothstep(.020,.405,lum));
  // Read the lowest exposed stops before the display transform discards
  // low energies. Colour channels share the same gain. Darkness remains
  // zero and the exposure meter above still sees unmodified scene light.
  float signal40=dot(light,Y);
  float d40=signal40/.0062;
  float old40=(u.controls.z<.5?.97:(u.controls.z<1.5?.24:0.));
  float oldGain=1.+old40*(1.-u.controls.w)/(1.+d40*d40);
  // Smooth log transfer for a brightly lit chamber, before the ACES toe.
  // Keep the chromaticity, keep zero black. The high percentile excludes
  // isolated grains. Fade the compression out in open water or darkness.
  // Separate detail from the slow exposure envelope. Suppress the
  // coupling across high-contrast edges so a lit ledge cannot clip its
  // dark neighbour. Never transfer colour from the metering footprint.
  float ref52=dot(scene52,Y);
  float ring52=dot(lens52.rgb,Y)/max(lens52.a,1.e-7);
  float dif52=log2((ring52+.00016)/(ref52+.00016));
  vec2 field54=sensor54(pixel,res,grid);
  float local54=field54.x-log2(dot(Y,integrated52)+.00016);
  // Estimate the exposure field across strong edges in log space.
  // The variance is measured before the fit. Preserve the dark-detail
  // mask in those original coordinates, independent of output gain.
  float under67=smoothstep(0.,2.5,local54);
  float delta65=local54*inversesqrt(.1225+field54.y);
  float interior65=smoothstep(.046,.61,field54.y)*smoothstep(.18,1.09,delta65);
  float weight65=.13;
  float remain65=weight65/(weight65+field54.y);
  float share65=mix(remain65,1.,(.32)*interior65);
  local54*=share65;
  dif52*=share65;
  float adapt54=.96/(1.+.63*field54.y);
  float fine54=1.16*local54/(1.+.32*local54*local54);
  float base52=signal40*exp2(mix(.81*dif52/(1.+.77*dif52*dif52),fine54,adapt54));
  float logStops=log2(.128/(base52+.00085));
  float stops52=2.17*tanh(.198*logStops);
  // Lower conversion gain for the bright branch, higher for dim rays.
  // Blend on the calibrated log signal rather than adding a black floor.
  // The extra gain fades out by middle grey. Slope remains positive.
  float read52=log2(1.+.010/(base52+.00018));
  stops52+=2.28*tanh(.274*read52);
  // A second read for low exposures. Keep bright stone and lamp images
  // on the existing branch. Blend on the local log base, not the pixel,
  // to preserve the contrast of the fine structure in a weak return.
  float high53=2.72/(1.+pow(max(0.,base52/.0054),.52));
  // The high-gain read shares an angular exposure field with the
  // low-gain read. A dark inclusion can be surrounded by a fully
  // illuminated bed. In that case avoid applying the shadow lift to
  // the broad optical pedestal as if it were unlit water.
  vec2 dome66=surround66(pixel,res,grid);
  float room66=max(.0,exp2(dome66.x)-.00016)*exp2(data.history.x);
  // In a moving light pool, enclosure depends on surround-to-base
  // contrast. A second absolute gate can reverse the response when
  // both signals rise. Shoulder the ratio below the read noise.
  float ratio67=room66/max(base52,.00002);
  float gate66=smoothstep(1.45,3.85,ratio67)*(room66/(room66+.014))*dome66.y;
  float bank66=smoothstep(-3.5,-1.22,data.history.w)*(1.-smoothstep(.04,.72,u.controls.w));
  float night66=(u.controls.z>.5 && u.controls.z<1.5)?gate66*bank66:0.;
  float shade66=night66*(1.-smoothstep(.008,.078,base52));
  float cut66=0.86;
  stops52-=cut66*shade66*tanh(.274*read52);
  stops52+=high53*(1.-shade66)*(1.-smoothstep(.095,1.2,base52));
  // Normalise the hot roll-off separately, leaving reflected highlights
  // very bright even in a frame containing a direct image of a lamp.
  stops52*=mix(.76,1.,smoothstep(-1.45,1.45,logStops));
  // A high-contrast LED scene leaves the camera on its low-gain
  // branch. Keep the narrow shadows of pits and oxide distinct even
  // if they move together with a bright section of wall. Both the
  // exposure slope and the residual texture response are bounded.
  float key55=smoothstep(-2.67,-.34,data.history.w);
  float negative55=log2((signal40+.0003)/.276);
  float local55=-local54;
  float latitude55=1.09*tanh(.30*negative55);
  float grain55=.65*tanh(.844*local55)/(1.+.25*field54.y);
  // At the flood setting the upper percentile leaves headroom over
  // the metered white. A partial stop-domain lift recovers middle
  // exposures without lifting the whole water column. The local
  // moment is already in log2 radiance, before exposure compensation.
  float bank69=(u.controls.z>.5 && u.controls.z<1.5)?bank66:0.;
  float pixel70=log2(signal40+.00016);
  float field70=field54.x+data.history.x;
  float zone70=smoothstep(-6.01,-2.73,mix(pixel70,field70,.34));
  // Reserve shoulder latitude for moving highlights on a polished bank.
  float head70=1.-.86*smoothstep(-4.02,.19,pixel70);
  float hold70=mix(.093,.022,smoothstep(-2.15,-1.10,data.history.w));
  stops52*=1.-hold70*bank69;
  float lift70=bank69*1.08*zone70*head70;
  grain55*=1.-0.64*bank69;
  // Deep inclusions use stable latitude as the lamp moves. Avoid
  // applying the changing neighbourhood gain to them a second time.
  float slope55=mix(smoothstep(-5.85,-2.27,field54.x),.84,under67);
  stops52+=key55*(latitude55*slope55+grain55);
  float active52=(1.-smoothstep(.04,.84,u.controls.w))*smoothstep(-3.4,-.48,data.history.w);
  if(u.controls.z>1.5)active52=0.;
  // In the flood mode, use a second exposure for the lower stops.
  // Anchor it to local light, without coupling the entire dark side
  // of the view to the fraction of the screen covered by the rock.
  // Keep the threshold below read noise and return to the original
  // transfer in unlit passages, daylight and above middle grey.
  bool flood60=u.controls.z>.5&&u.controls.z<1.5;
  float night60=1.-smoothstep(.02,.78,u.controls.w);
  float shade60=night60*(1.-smoothstep(.012,.086,base52))*smoothstep(.00016,.0025,signal40);
  float protect60=smoothstep(-4.4,-2.39,data.history.w);
  float recovery60=flood60?.83*protect60*night60*smoothstep(.00016,.0025,signal40)
                   *(1.-smoothstep(.012,.17,base52)):0.;
  // High gain is useful across a broad weak reflection. Keep the
  // same readout for the dark side of a small high-contrast feature
  // and its bright surroundings. Work before the glare convolution.
  float detail61=interior65;
  recovery60*=1.-detail61;
  float read60=mix(active52,1.,recovery60);
  light*=mix(oldGain,exp2(stops52),read60);
  // Avoid applying full tungsten compensation to shadows under the cooler
  // fill. Balance the luminance after changing the relative response.
  float shade52=(1.-smoothstep(.009,.096,signal40))*active52;
  // LED low-light compensation. Red recovery is bounded so deep
  // attenuation remains visible. Aim at a neutral highlight rolloff.
  vec3 response52=mix(vec3(1.),vec3(.95,1.075,1.02),shade52);
  response52*=mix(vec3(1.),vec3(1.01,1.078,.895),
                 active52*(1.-smoothstep(.31,1.22,signal40)));
  // Limit red recovery as the useful signal falls. The neutral
  // channel is normalized after the white-point change.
  if(flood60)response52=mix(response52,vec3(.93,1.018,.93),shade60);
  float k52=dot(light,Y)/max(1.e-8,dot(light*response52,Y));
  light*=response52*k52;
  // Spend the remaining low-light headroom on broad flood-lit returns.
  // Fade over multiple stops to preserve the slope of the transfer curve.
  if(flood60){
   float dose64=protect60*night60*smoothstep(.00016,.0025,signal40)
               *(1.-smoothstep(.01,.38,base52))*(1.-detail61)*inversesqrt(1.+.8*field54.y);
   // Apply the broad lift after dual-gain recovery. Multiplying the
   // recovering branch alone can make a rising signal read darker.
   // Anchor a broad flood exposure to the smoothed upper percentiles,
   // retaining gradation on diffuse carbonate below the ACES shoulder.
   // Read pre-gain log luminance so this never feeds the meter itself.
   float gate73=night60*smoothstep(-3.88,-2.65,data.history.w)
              *(1.-smoothstep(-1.65,-.29,data.history.w));
   float beam73=smoothstep(-5.52,-2.21,mix(pixel70,field70,.36));
   float open73=gate73*(.079+.963*beam73);
   light*=exp2(.25*dose64+lift70*active52+open73);
  }
  // Bound the conversion gain of the shadow read before the shoulder.
  // Its older log lift, local recovery and broad exposure shared no
  // common ceiling. Short returns were compressed onto the fog level.
  // A smooth minimum of the old response and a finite-gain linear read
  // keeps black at zero and preserves order for a fixed metering field.
  // Apply one scalar to all channels, with no water mask or extra bias.
  if(flood60 && signal40>0.){
   float gain77=dot(light,Y)/max(signal40,1.e-9);
   // A bright floodlit bank can occupy only one side of the frame.
   // The dim side sees mostly the veiling radiance of the water column.
   // Avoid reading that background at the gain of the lit surface.
   // The bounded read rises monotonically over a broad exposure range.
   float pedestal101=signal40*signal40;
   float weight101=pedestal101/(pedestal101+0.137*0.137);
   float limit101=mix(1.235,3.12,weight101);
   float relative77=gain77/limit101;
   float r277=relative77*relative77;
   // Weight the constraint, not two differently exposed images.
   // Even a small fraction of the unlimited branch could swamp a
   // dark surface when a bright wall crossed the field of view.
   float range96=night60*protect60;
   light*=inversesqrt(sqrt(1.+range96*r277*r277));
  }
  // The LED and the port share a red-green overlap in the low read.
  // Reconstruct the warm opponent component of the camera signal.
  // Keep luminance while adapting the balance to the lit rock.
  // Limit chroma recovery close to the noise floor.
  if(flood60){
   float density78=dot(light,Y);
   float opponent78=(light.r-light.b)/(density78+.0001);
   float colour78=smoothstep(.015,.56,opponent78)*night60
                  *smoothstep(.035,.072,density78)*(1.-smoothstep(.095,.265,density78));
   // Correct the opposite leakage into the red channel as well.
   // Use a smooth bounded ratio rather than subtracting past zero.
   float cyan78=smoothstep(.016,.52,-opponent78)*night60
                *smoothstep(.019,.070,density78)*(1.-smoothstep(.20,.60,density78));
   // A useful red signal survives a short return from illuminated
   // limestone. Avoid suppressing it twice under the blue fill light.
   // Keep adaptation separate from brightness and normalize once below.
   float valid101=smoothstep(.043,.236,density78)*night60;
   cyan78*=1.-0.88*valid101;
   vec3 recovered78=light*vec3(1.+.072*colour78-.318*cyan78,1.-.022*colour78,1.);
   vec3 neutral101=mix(vec3(.94,.99,1.08),vec3(1.23,0.953,1.055),valid101);
   recovered78*=mix(vec3(1.),neutral101,night60);
   // In the overlap the cool fill correction acts on both reads.
   // Recover the red response only for a warm signal, before the
   // common luminance normalization.
   float warm80=smoothstep(.10,.62,opponent78)*night60*protect60
                *smoothstep(.009,.046,density78)*(1.-smoothstep(.20,.68,density78));
   recovered78*=vec3(1.+.03*warm80,1.-.016*warm80,1.-.092*warm80);
   light=recovered78*((density78+1.e-9)/(dot(recovered78,Y)+1.e-9));
  }
  float peak=max(max(light.r,light.g),light.b);
  // Smooth shoulder on scene-linear radiance before the camera transfer.
  // Preserve RGB ratios. Only the hottest returns approach saturation.
  // Extend highlight latitude only at the spring. A common scale
  // for the three linear channels avoids a hue break at the knee.
  float day63=smoothstep(.12,.93,u.controls.w);
  if(day63>0. && peak>.36){
   float hot63=peak-.36;
   float hi63=.36+.61*log(1.+hot63/.61);
   light*=mix(1.,hi63/peak,day63);
   peak=max(max(light.r,light.g),light.b);
  }
  float over=max(0.,peak-1.057);
  float compressed=over*over/(over+4.4);
  light*=1.-compressed/max(peak,.0001);
  imageStore(frame,pixel,vec4(light,raw.a));
 }
}
"""

var rd: RenderingDevice
var shader:=RID()
var pipeline:=RID()
var stats:=RID()
var range_sampler:=RID()
var flux_grid:=RID()
var incoming_grid:=RID()
var capacity:=0
var mutex:=Mutex.new()
var parameters:=Vector3.ZERO
var log_frames:=false
var frame_index:=0

func _init():
	effect_callback_type=CompositorEffect.EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	access_resolved_color=true
	access_resolved_depth=true
	log_frames=OS.get_cmdline_user_args().has("audit-meter")
	RenderingServer.call_on_render_thread(_prepare)

func _prepare():
	rd=RenderingServer.get_rendering_device()
	if not rd:return
	var source:=RDShaderSource.new()
	source.source_compute=METER
	var code:=rd.shader_compile_spirv_from_source(source)
	if not code.compile_error_compute.is_empty():
		push_error(code.compile_error_compute)
		return
	shader=rd.shader_create_from_spirv(code)
	if not shader.is_valid():return
	pipeline=rd.compute_pipeline_create(shader)
	var initial:=PackedByteArray()
	range_sampler=rd.sampler_create(RDSamplerState.new())
	initial.resize((256+8+4)*4)
	stats=rd.storage_buffer_create(initial.size(),initial)

func _notification(what):
	if what==NOTIFICATION_PREDELETE and rd:
		if flux_grid.is_valid():rd.free_rid(flux_grid)
		if incoming_grid.is_valid():rd.free_rid(incoming_grid)
		if range_sampler.is_valid():rd.free_rid(range_sampler)
		if stats.is_valid():rd.free_rid(stats)
		if shader.is_valid():rd.free_rid(shader)

func advance(clock:float,mode:int,sun:float):
	mutex.lock()
	parameters=Vector3(clock,mode,sun)
	mutex.unlock()

func _render_callback(phase,render_data):
	if not rd or not pipeline.is_valid() or phase!=effect_callback_type:return
	var buffers:RenderSceneBuffersRD=render_data.get_render_scene_buffers()
	if not buffers:return
	var size:=buffers.get_internal_size()
	if size.x<=0 or size.y<=0:return
	mutex.lock()
	var args:=parameters
	mutex.unlock()
	var target:=RDUniform.new()
	target.uniform_type=RenderingDevice.UNIFORM_TYPE_IMAGE
	target.binding=0
	target.add_id(buffers.get_color_layer(0))
	var state:=RDUniform.new()
	state.uniform_type=RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	state.binding=1
	state.add_id(stats)
	# One tile spans about 1/126 of the picture height at every quality.
	@warning_ignore("integer_division")
	var width:int=maxi(2,(size.y+63)/126)
	var grid:=Vector2i((size.x+width-1)/width,(size.y+width-1)/width)
	var count:int=grid.x*grid.y
	if count>capacity:
		if flux_grid.is_valid():rd.free_rid(flux_grid)
		if incoming_grid.is_valid():rd.free_rid(incoming_grid)
		capacity=count
		flux_grid=rd.storage_buffer_create(32*capacity)
		incoming_grid=rd.storage_buffer_create(48*capacity)
	var depth:=RDUniform.new()
	depth.uniform_type=RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	depth.binding=2
	depth.add_id(range_sampler)
	depth.add_id(buffers.get_depth_layer(0))
	var input_grid:=RDUniform.new()
	input_grid.uniform_type=RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	input_grid.binding=3
	input_grid.add_id(flux_grid)
	var response:=RDUniform.new()
	response.uniform_type=RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	response.binding=4
	response.add_id(incoming_grid)
	var bindings:=UniformSetCacheRD.get_cache(shader,0,[target,state,depth,input_grid,response])
	var list:=rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(list,pipeline)
	rd.compute_list_bind_uniform_set(list,bindings,0)
	var groups:=[grid,Vector2i((grid.x+7)>>3,(grid.y+7)>>3),Vector2i(32,16),Vector2i.ONE,Vector2i((size.x+7)>>3,(size.y+7)>>3)]
	# Only the flood exposure uses the broad dome response. Moment and
	# histogram passes finish before any cell receives additional light.
	var transport78:=args.y==1. and args.z<.78
	var passes:Array=[-2,-1,0,1,3,4,2] if transport78 else [-2,-1,0,1,2]
	for pass_no in passes:
		var dispatch:int=pass_no+2 if pass_no<=2 else 1
		if pass_no!= -2:rd.compute_list_add_barrier(list)
		var values:=PackedFloat32Array([pass_no,args.x,args.y,args.z]).to_byte_array()
		rd.compute_list_set_push_constant(list,values,values.size())
		rd.compute_list_dispatch(list,groups[dispatch].x,groups[dispatch].y,1)
	rd.compute_list_end()
	if frame_index==0:print("Linear camera meter ",size," / 32768 samples / depth exchange ",grid," cells")
	if log_frames and (frame_index%6==0 or frame_index<4):
		var bins:=rd.buffer_get_data(stats,0,32).to_float32_array()
		print("METER ",frame_index," ",bins)
		print("PORT77 ",frame_index," ",rd.buffer_get_data(stats,1056,16).to_float32_array())
	frame_index+=1
