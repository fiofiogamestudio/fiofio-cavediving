// Keep position in view space. Both shadow fields store axial, not radial,
// depth. RG16F is negotiated once with BelowLight. Without DXR only
// the primary emitter has a low-resolution collision depth texture.
#include "res://finite_lamp.gdshaderinc"
uniform bool volume_optics=false;
const vec3 VIDEO_POS=vec3(-.37,.13,-.13);

mat3 fill_coords(){
 vec3 f=normalize(bracket85);
 vec3 ex=normalize(cross(f,vec3(0.,1.,0.)));
 return transpose(mat3(ex,cross(ex,f),-f));
}
float visibility_primitive(float x){
 float u=clamp(x,0.,1.);
 return u*u*u*(1.-.5*u)+max(x-1.,0.);
}
// Integrate the visibility of each blocker before spatial interpolation.
// A bilinear depth is not a surface when part of a texel sees past the lip.
vec4 visibility_area44(vec4 x){
 vec4 v=clamp(x,vec4(0.),vec4(1.));
 return v*v*v*(1.-.5*v)+max(x-1.,vec4(0.));
}
float traced_visibility44(vec2 uv,float axial,bool video,float thickness){
 // Gather at the centre of the four texels. Avoids a different base
 // texel at the subpixel precision of the texture unit. No mip levels.
 vec2 grid=vec2(textureSize(coverage,0));
 vec2 pos=uv*grid-.5;
 vec2 t=fract(pos);
 vec2 centre=(floor(pos)+1.)/grid;
 vec4 z;
 if(video)z=textureGather(coverage,centre,1);
 else z=textureGather(coverage,centre,0);
 vec2 edge=video?vec2(.029,.019):vec2(.016,.012);
 float lo=min(min(z.x,z.y),min(z.z,z.w));
 float hi=max(max(z.x,z.y),max(z.z,z.w));
 float halfSpan=.5*thickness;
 if(axial+halfSpan<=lo-(edge.x+edge.y*lo))return 1.;
 if(axial-halfSpan>=hi+(edge.x+edge.y*hi))return 0.;
 // GLSL gather order is (0,1), (1,1), (1,0), (0,0).
 vec4 weights=vec4(1.-t.x,t.x,t.x,1.-t.x)*vec4(t.y,t.y,1.-t.y,1.-t.y);
 vec4 fade=edge.x+edge.y*z;
 vec4 inv=.5/fade;
 vec4 v=.5+(axial-z)*inv;
 vec4 seen;
 if(thickness<.004*(edge.x+edge.y*lo)){
  seen=1.-smoothstep(vec4(0.),vec4(1.),v);
 }else{
  vec4 h=halfSpan*inv;
  // Keep the primitive close to its active interval even when a tap
  // sees an entirely different distance. Full cells are handled above.
  vec4 a=clamp(v,-h,1.+h);
  seen=1.-(visibility_area44(a+h)-visibility_area44(a-h))*(2.*fade/thickness);
 }
 return clamp(dot(weights,clamp(seen,vec4(0.),vec4(1.))),0.,1.);
}
float lamp_visibility(vec3 local,bool video,float thickness){
 if(video && !traced)return 1.;
 float axial=max(.0001,-local.z);
 vec2 slope=local.xy/axial;
 vec2 uv=traced?(.5+.5*slope/((video?.88:.36)+(video?.836:.887)*abs(slope))):(.5+slope/.72);
 if(traced)return traced_visibility44(uv,axial,video,thickness);
 vec2 z=textureLod(coverage,uv,0.).rg;
 float limit=video?z.g:z.r;
 float fade=traced?(video?.029+.019*limit:.016+.012*limit):.038+.055*limit;
 // Analytic average of the shadow edge over the axial extent of this
 // integration cell. Presume a constant blocker depth within the cell.
 float h=thickness/(4.*fade);
 if(h<.001)return 1.-smoothstep(limit-fade,limit+fade,axial);
 float v=.5+(axial-limit)/(2.*fade);
 if(v-h>=1.)return 0.;
 if(v+h<=0.)return 1.;
 return clamp(1.-(visibility_primitive(v+h)-visibility_primitive(v-h))/(2.*h),0.,1.);
}
float beam_drop(float dist,float law,float extent){
 float edge=clamp(1.-pow(dist/extent,4.),0.,1.);
 return edge*edge/pow(max(.19,dist),law);
}
float cone_weight(float c,float rim,float shape){
 return 1.-pow(clamp((1.-c)/(1.-rim),.0001,1.),1./shape);
}
// Coordinates for parallel receiver planes. The first six retain
// the lens aperture explicitly. The two 150 mm layers are identical.
uniform sampler2DArray lamp_port:source_color,filter_linear_mipmap,repeat_disable;
float optical_axis(float z){
 if(z>=.15)return z;
 return sqrt(.077*.077+z*z*(1.-.077*.077/(.15*.15)));
}
float port_level(float z){
 if(z<.012)return max(0.,z/.012);
 if(z<.027)return 1.+(z-.012)/.015;
 if(z<.045)return 2.+(z-.027)/.018;
 if(z<.068)return 3.+(z-.045)/.023;
 if(z<.101)return 4.+(z-.068)/.033;
 return min(6.,5.+(z-.101)/.049);
}
vec3 near_window(vec2 uv,float z,float mip){
 float level=port_level(z);
 float i=min(5.,floor(level));
 return mix(textureLod(lamp_port,vec3(uv,i),mip).rgb,
            textureLod(lamp_port,vec3(uv,i+1.),mip).rgb,level-i);
}
vec3 volume_irradiance(vec3 local,float dist,bool video,float narrow,float thickness){
 float ahead=-local.z;
 if(ahead<=0.)return vec3(0.);
 float c=ahead/max(.0001,dist);
 float z=(!video && narrow>.5)?optical_axis(ahead):ahead;
 float rho=sqrt(max(1.e-8,dot(local.xy,local.xy)+z*z));
 float key_c=z/rho;
 if(c<(video?.212:.336) && (video || narrow<=.5 || key_c<=.8345))return vec3(0.);
 float seen=lamp_visibility(local,video,thickness);
 if(seen<.001)return vec3(0.);
 float aperture=smoothstep(.001,.034,ahead)*mix(.19,1.,smoothstep(.0,.235,dist));
 vec3 flux;
 if(video){
  flux=(narrow>.5?vec3(.69,.886,1.)*2.14:vec3(.753,.847,1.)*5.787376)*dish_weight(c,dist,true)*beam_drop(dist,narrow>.5?1.51:1.19,12.)*aperture;
 }else{
  flux=vec3(1.,.895,.797)*(narrow>.5?1.07:7.60000*flood_gain(c))*dish_weight(c,dist,false)*beam_drop(dist,narrow>.5?1.82:1.42,14.)*aperture;
  if(narrow>.5 && key_c>.8345){
   vec2 pt=vec2(local.x,-local.y)/(1.32*z);
   float mip=clamp(.61-.54*log2(max(.077,z)),0.,3.);
   vec3 led=ahead<.15?near_window(.5+pt,ahead,mip):finite_source(.5+pt,ahead,mip);
   float edge=clamp(1.-pow(rho/21.,4.),0.,1.);
   float fall=edge*edge/pow(rho,1.82);
   flux+=vec3(1.093,.897,.722)*69.*led*fall*smoothstep(0.,.008,ahead);
  }
 }
 return flux*seen;
}

// A plume has finite extent in WORLD space. Integrate the anisotropic
// Gaussian over the clipped segment rather than extruding its density
// from the diver to the far wall. Position is relative to the eye (m).
const vec3 SED_INV47=vec3(1.78,3.86,1.78);
const vec3 SED_LOSS47=vec3(1.04,.97,.89);
float sediment_cdf47(float v){
 // Logistic approximation of the unit Gaussian CDF.
 v=clamp(v,-5.,5.);
 return 1./(1.+exp(-v*(1.5976+.07056*v*v)));
}
float sediment_chord96(vec3 start,vec3 delta,float span,float amplitude){
 vec3 a=start*SED_INV47;
 vec3 u=delta*SED_INV47;
 float len=max(.00001,length(u));
 float near47=dot(a,u)/len;
 vec3 radial=a-u*(near47/len);
 float r2=dot(radial,radial);
 float chord=sediment_cdf47(near47+len)-sediment_cdf47(near47);
 return 2.506628*exp(-.5*r2)*max(.0,chord)*(span/len)*amplitude;
}

float sediment_local96(vec3 offset96,float amplitude){
 vec3 rho96=offset96*SED_INV47;
 return amplitude*exp(-.5*dot(rho96,rho96));
}
// World axes, eye-relative metres. X,Y,Z hold the optical lengths
// to the eye, hand lamp and fill. W is the concentration at the point.
// Keep this in the quad vertex pass, outside the shutter sample loop.
vec4 sediment_legs96(vec3 point96,vec3 key96,vec3 fill96,vec3 centre96,float amplitude){
 vec3 from96=point96-centre96;
 return vec4(sediment_chord96(from96,-point96,length(point96),amplitude),
             sediment_chord96(from96,key96-point96,length(key96-point96),amplitude),
             sediment_chord96(from96,fill96-point96,length(fill96-point96),amplitude),
             sediment_local96(from96,amplitude));
}

// One metering response for all paths. In dim regions the cool fill
// dominates and boosting the red channel would amplify dark noise.
vec3 dive_balance(vec3 flux,float camera_gain,float sky){
 float adaptation=smoothstep(.19,1.03,camera_gain);
 // Set the main white point from the metered field, shared across the
 // frame. A chromatic shoulder remains on the hot part of
 // the beam. Avoid flipping between very different white points inside
 // an edge on the same rock.
 vec3 flood39=mix(vec3(1.508,.965,.751),vec3(1.737,.931,.745),adaptation);
 vec3 spot39=mix(vec3(1.212,1.03,.97),vec3(1.328,.974,.969),adaptation);
 vec3 target39=mix(flood39,spot39,spot);
 float raw=dot(flux,vec3(.2126,.7152,.0722));
 float high39=smoothstep(.009,.136,raw);
 vec3 trim39=mix(mix(vec3(.847,1.038,.990),vec3(.848,1.065,.953),spot),vec3(1.195,.987,.86),high39);
 // The camera's highlight correction is shared by the lamps, rock,
 // volume and suspended particles. Keep the metered midtone neutral
 // as the red channel approaches the sensor shoulder.
 // Work in stops. A highlight can bleach without crossing through
 // orange as the lamp rolls across the same patch of limestone.
 vec3 Y96=vec3(.2126,.7152,.0722);
 float shoulder96=smoothstep(log2(.166),log2(.90),log2(max(1.e-7,raw)));
 vec3 white96=mix(vec3(.553,1.05,1.782),vec3(.762,1.052,1.395),spot);
 vec3 mid96=target39*mix(trim39,vec3(1.07,1.,1.025),high39*(1.-spot));
 vec3 basis96=mix(mid96,vec3(1.312,.97,.957),sky);
 // Set a wider common adaptation region for the two illuminants.
 // A surface's radiance still carries the return path's spectral loss.
 vec3 anchor96=target39*mix(vec3(1.015,1.003,.968),vec3(1.056,1.013,.919),spot);
 vec3 balance96=mix(basis96,anchor96,.56*(1.-sky));
 vec3 ratio96=mix(vec3(1.),white96,shoulder96*(1.-sky));
 vec3 corrected96=balance96*ratio96;
 // Normalize once against the lit colour, including the LED spectrum.
 float k96=(dot(flux*basis96,Y96)+1.e-8)/(dot(flux*corrected96,Y96)+1.e-8);
 return corrected96*k96;
}

// Same eye-side water for immersed rock and the air-water interface.
// The visible cone is centred on the projected footprint, not the
// origin of the lamp. Stop its path integral at the first surface.
vec3 near_return78(vec3 eye_ray,vec3 origin78,vec3 beam78,float range78,
                   float travel78,float occlusion78,float energy78){
 vec3 projected=origin78+beam78*max(.1,range78);
 float mu=clamp(dot(projected,eye_ray)*inversesqrt(max(1.e-9,dot(projected,projected))),.0,1.);
 float lobe=exp(-14.*(1.-mu));
 return vec3(.024,.022,.019)*(1.-.42*occlusion78)*energy78*lobe*(1.-exp(-travel78*1.92));
}
vec3 capture78(vec3 incoming78,float exposure78,float sky78){
 vec3 measured=incoming78*dive_balance(incoming78,exposure78,sky78);
 float amount=dot(measured,vec3(.2126,.7152,.0722));
 float low=1.-smoothstep(.020,.150,amount);
 float high=smoothstep(.31,.79,amount);
 float bleed=(.013+mix(.102,.037,spot)*low+.012*high)*(1.-sky78);
 return mix(measured,vec3(amount),bleed);
}
