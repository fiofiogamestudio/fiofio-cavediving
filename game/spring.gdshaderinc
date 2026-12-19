// y=0 is the prescribed virtual illumination boundary. The actual
// reconstructed mesh has no open route to the sky over this footprint.
uniform sampler2D spring_depth:filter_nearest,repeat_disable;
uniform bool spring_ready=false;
uniform sampler2D sunmask86:filter_linear,repeat_disable;
vec2 sky_access86(vec2 entry){
 // RG8 linear. R integrates the finite solar disc in air. G is
 // the cosine-weighted sky aperture, excluding the submerged bed.
 return textureLod(sunmask86,(entry+vec2(4.))/12.,0.).rg;
}
float solar_weight86(vec2 access86,float pupil86,float footprint86){
 // Fit the diffuse and collimated terms separately. Only the
 // collimated component can form a resolved pattern of caustics.
 return .62*access86.g+(.10+1.12*access86.r*footprint86)*pupil86;
}
// Same refracted ray as the first-hit atlas, in horizontal metres
// per metre of vertical travel, positive in the direction of the sunbeam.
const vec2 SPRING_SLOPE86=vec2(.34,.86);
vec2 solar_entry86(vec3 p){
 return p.xz+p.y*SPRING_SLOPE86;
}
vec3 to_sun86(){
 return normalize(vec3(-SPRING_SLOPE86.x,1.,-SPRING_SLOPE86.y));
}
float entrance_weight86(vec2 entry){
 vec2 uv=(entry-vec2(1.16,1.68))*vec2(.39,.285);
 return exp(-dot(uv,uv));
}

// The first hit is stored in vertical metres below the surface. Use
// its hit triangle plane when moving to adjacent texel centres. Compare
// depths before filtering to keep a shallow overhang off the floor.
float spring_visibility(vec3 point,vec3 face_n){
 if(!spring_ready || point.y>=.0)return .0;
 vec2 water=solar_entry86(point);
 vec2 st=(water+vec2(4.))/12.;
 if(any(lessThan(st,vec2(.001))) || any(greaterThan(st,vec2(.999))))return .0;
 float facing_sun=dot(face_n,vec3(-.34,1.,-.86));
 if(facing_sun<=.0)return .0;
 vec2 slope=clamp(face_n.xz/max(.095,facing_sun),vec2(-6.),vec2(6.));
 vec2 coord=st*2048.-.5;
 ivec2 base=ivec2(floor(coord));
 vec2 f=fract(coord);
 float transmission=.0;
 for(int j=0;j<=1;j++){
  for(int i=0;i<=1;i++){
   vec2 ofs=vec2(float(i),float(j))-f;
   float first=texelFetch(spring_depth,base+ivec2(i,j),0).r;
   float receiver=-point.y+dot(slope,ofs)*(12./2048.);
   float area=(1.-abs(ofs.x))*(1.-abs(ofs.y));
   if(first>.0)transmission+=area*smoothstep(-.0052,-.0021,first-receiver);
  }
 }
 return smoothstep(.23,1.,transmission)*smoothstep(.0,.11,facing_sun);
}

uniform sampler3D sun_flux:filter_linear,repeat_enable;
uniform float solar_time;

float focus_at_depth(vec2 q,float depth){
 // Reference rays land at q + depth * vec2(.34,.86).
 // Continuous slow advection prevents a fixed tiling in time.
 vec2 entry=(q-solar_time*vec2(.029,-.012))/4.8;
 vec3 uv=vec3(entry,solar_time/4.8+.5/120.);
 vec4 field=textureLod(sun_flux,uv,0.)*(255./80.);
 field*=field;
 float flux=mix(1.,field.r,smoothstep(.04,1.,depth));
 flux=mix(flux,field.g,clamp((depth-1.)/1.5,0.,1.));
 flux=mix(flux,field.b,clamp((depth-2.5)/1.5,0.,1.));
 return mix(flux,field.a,clamp((depth-4.)*.5,0.,1.));
}

vec3 pool_light(vec3 point,vec3 surface,vec3 detail_n){
 float visible=spring_visibility(point,surface);
 if(visible<.001)return vec3(0.);
 vec2 entry=solar_entry86(point);
 float depth=-point.y;
 float footprint=focus_at_depth(entry,depth);
 vec3 incoming=to_sun86();
 float facing=max(0.,dot(incoming,normalize(surface+.72*detail_n)));
 // The assumed gap in the ceiling has a brighter southern edge.
 float sky=.235+.765*entrance_weight86(entry);
 vec3 trans=exp(-depth*vec3(.298,.131,.107)*1.362);
 return vec3(.765,1.,.938)*trans*visible*facing*solar_weight86(sky_access86(entry),sky,footprint);
}

// Integrate the long-wave slope coefficients analytically. The six
// shortest capillaries stay in the shading normal, their combined
// vertical excursion is below a millimetre.
float elevation53(vec2 q,float t){
 const float seed=0.;
 float h=0.;
 h+=0.014295026*sin(dot(q,vec2(3.600000,0.880000))-6.029885*t+0.830000+1.010000*seed);
 h+=0.008876031*sin(dot(q,vec2(1.400000,-5.220000))-7.282131*t+1.930000+2.664000*seed);
 h+=0.004244084*sin(dot(q,vec2(-6.100000,-2.500000))-8.043165*t+5.230000+1.318000*seed);
 h+=0.002855761*sin(dot(q,vec2(10.780000,4.120000))-10.645377*t+4.446815+2.972000*seed);
 h+=0.001895427*sin(dot(q,vec2(-4.600000,12.900000))-11.599183*t+5.863630+1.626000*seed);
 h+=0.001013396*sin(dot(q,vec2(18.220000,-9.770000))-14.263832*t+3.197260+3.280000*seed);
 h+=0.000620391*sin(dot(q,vec2(7.420000,27.950000))-16.895191*t+2.730890+1.934000*seed);
 return h;
}
