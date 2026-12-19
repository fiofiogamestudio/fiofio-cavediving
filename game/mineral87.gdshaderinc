vec3 rock_space(vec3 p){
 return vec3(.916*p.x+.401*p.z,p.y+.124*p.x-.182*p.z,.916*p.z-.401*p.x);
}
float emitter_loss(float d,float law,float extent){
 float clip=clamp(1.-pow(d/extent,4.),0.,1.);
 return clip*clip/pow(max(.19,d),law);
}
// Energy-preserving rough diffuse return (Portsmouth, Kutz & Hill).
// Evaluate pi*f / rho, also the path weight per unit albedo for
// cosine-distributed continuation rays. Single-bounce loss is factored
// as B * deficit(mu). The constrained fit in sqrt(1-mu) matches both
// endpoints and keeps the Lambert limit well-defined at zero roughness.
float angular_deficit(float mu){
 float x=sqrt(max(0.,1.-mu));
 float y=.28749193+x*(-.29442024+x*(.24536921+x*(-.35624632+x*(.21733012-.06898643*x))));
 return mu*(.287793409+(1.-mu)*y);
}
vec3 diffuse_weight(vec3 rho,float nv,float nl,float vl,float rough){
 nv=clamp(nv,0.,1.);
 nl=clamp(nl,0.,1.);
 float s=clamp(vl-nv*nl,-1.,1.);
 float lobe=s/max(.00001,s>0.?max(nv,nl):1.);
 float sigma=clamp(.316*rough*rough,0.,1.);
 float single=1./(1.+.287793409*sigma);
 float b=single*sigma;
 float lost=.215305197*b;
 float angular=b*angular_deficit(nv)*angular_deficit(nl)*(1./.215305197);
 vec3 recovery=rho*(1.-lost)/(1.-lost*rho);
 return (single+b*lobe)+angular*recovery;
}
// Integrate max(0, N.L) on a finite projected ellipse. The column
// along one axis of a uniform disk has density 2 sqrt(1-x*x)/pi.
// Match the port and unresolved slope variances, not their radii.
// In the tangent frame B B^T = 4 Cov + radius^2 I. For a uniform
// unit disk U, the effective normal before normalization is N + B U.
// RMS length bounds E|N + B U|, so integrated projected area over
// all incident directions cannot exceed that of a flat receiver.
// X is projected irradiance. Y is mean cosine conditional on light
// above the horizon, used only in the rough diffuse angular factor.
vec2 limb97(float m,float nv97,vec2 axis97,vec3 cov97,float radius97){
 float r297=radius97*radius97;
 float tr97=max(.0,cov97.x+cov97.y);
 float norm97=inversesqrt(1.+tr97+.5*r297);
 float base97=max(.0,m);
 float width297=max(.0,(4.*tr97+r297)*(1.-m*m));
 if(m*m>=width297)return vec2(base97*norm97,base97);
 float proj97=dot(axis97*axis97,cov97.xy)+2.*cov97.z*axis97.x*axis97.y;
 float s297=max(.0,4.*proj97+r297*(1.-m*m));
 if(m*m>=s297)return vec2(base97*norm97,base97);
 float s97=sqrt(s297);
 float t97=min(1.,abs(m)/s97);
 float q97=sqrt(max(.0,1.-t97*t97));
 // Evaluate the smaller cap on either side. Use symmetry to
 // avoid subtracting a nearly full disk from its total area.
 float cap97=max(.0,acos(t97)-t97*q97)/PI;
 float gain97=s97*max(.0,(2./(3.*PI))*q97*q97*q97-t97*cap97);
 float area97=m>=0.?1.-cap97:cap97;
 float mean97=(base97+gain97)/max(1.e-6,area97);
 // No new diffuse return behind the viewing horizon. Camera and
 // lamp visibility, including cavity gates, remain multiplicative.
 float facing97=smoothstep(.0,.064,nv97);
 return vec2((base97+facing97*gain97)*norm97,mix(base97,mean97,facing97));
}

// Irradiance normalized by PI as in the non-physical Godot light units.
// A rough diffuse lobe and GGX microfacets share the same light visibility.
// The weathered matrix and polished cleavage faces share a limited
// Fresnel budget. Use the same direct visibility for both populations.
// grain35.x = resolved polished fraction, y = angular slope blur^2,
// z = across/along slope ratio before conditioning against the bedding.
vec3 mineral_eval97(vec3 diffuse,vec3 L,vec3 V,vec3 N,float rough,float spec,vec3 grain35,vec3 cov40,float emitter_sine,vec3 diffuse_vis43,float spec_vis43,bool limestone97,vec3 bedding97,vec3 farVis97){
 float nv=max(.015,dot(N,V));
 float m97=clamp(dot(N,L),-1.,1.);
 float nl=max(.0,m97);
 if(!limestone97 && nl<=.0)return vec3(.0);
 // The intersection of the rock and regional bedding planes defines
 // strike. A horizontal bed with no preferred tangent is isotropic.
 vec3 bedding=normalize(vec3(.124,1.,-.182));
 vec3 strike=cross(N,bedding);
 float strength35=dot(strike,strike);
 if(strength35<.00001)strike=cross(N,vec3(1.,0.,0.));
 strike=normalize(strike);
 vec3 dip=cross(N,strike);
 vec2 lit97=vec2(nl);
 if(limestone97){
  lit97=limb97(m97,dot(N,V),vec2(dot(L,strike),dot(L,dip)),cov40,emitter_sine);
  if(lit97.x<=.0 && dot(bedding97,L)<=.0)return vec3(.0);
 }
 vec3 H=(L+V)*inversesqrt(max(1.e-8,dot(L+V,L+V)));
 float nh=clamp(dot(N,H),0.,1.);
 float lh=clamp(dot(L,H),0.,1.);
 float a=max(.068,rough*rough);
 // The broad grain population sees the mean squared slope in the
 // pixel and the finite emitter solid angle. The narrow population
 // below retains the full oriented footprint instead.
 float disk40=.5*emitter_sine/max(.30,lh);
 float a2=min(1.,a*a+.5*(cov40.x+cov40.y)+disk40*disk40);
 float d=nh*nh*(a2-1.)+1.;
 float smith=.5/(nl*sqrt(nv*nv*(1.-a2)+a2)+nv*sqrt(nl*nl*(1.-a2)+a2));
 float f0=.16*spec*spec;
 float fresnel=f0+(1.-f0)*pow(clamp(1.-lh,.0,1.),5.);
 float reflection=smith*a2/(d*d);
 if(grain35.x>.0005 && nh>.0 && nl>.0){
  float ratio=mix(1.,grain35.z,smoothstep(.012,.42,strength35));
  // Half-vector footprint of a disk. Match its on-axis GGX peak by
  // adding the squared disk radius in slope space, then limit detail
  // as individual grains become smaller than the pixel footprint.
  float source=.5*emitter_sine/max(.30,lh);
  float spread=grain35.y+source*source;
  float core=.034+.031*smoothstep(.27,.78,rough);
  // Projected GGX in the strike/dip basis. C = L*L^T, where L is
  // lower triangular. Use inv(L) for D and transpose(L) for Smith.
  vec2 diag40=core*core*vec2(1./ratio,ratio)+vec2(spread)+cov40.xy;
  float x40=sqrt(diag40.x);
  float shear40=cov40.z/x40;
  float y40=sqrt(max(1.e-7,diag40.y-shear40*shear40));
  float hx40=dot(H,strike)/x40;
  float hy40=(dot(H,dip)-shear40*hx40)/y40;
  vec3 u40=x40*strike+shear40*dip;
  vec3 w40=y40*dip;
  vec2 v=vec2(dot(V,u40),dot(V,w40));
  vec2 l=vec2(dot(L,u40),dot(L,w40));
  float denom=nh*nh+hx40*hx40+hy40*hy40;
  float distribution=1./(x40*y40*denom*denom);
  float visibility=.5/(nl*sqrt(nv*nv+dot(v,v))+nv*sqrt(nl*nl+dot(l,l)));
  reflection=mix(reflection,distribution*visibility,grain35.x);
 }
 vec3 angular=diffuse_weight(diffuse,nv,lit97.y,dot(V,L),rough);
 float gloss=min(1.5,reflection*fresnel)*smoothstep(.0,.064,dot(N,V));
 // GGX includes the source and covariance in its slope distribution.
 // Do not broaden it again or lift specular on the unlit side.
 // Only the photons that traversed the longer annuli lose the
 // individual facet direction. Keep their own aperture integral
 // and use the underlying carbonate plane for that cosine. The
 // exit point keeps the same dye, Fresnel loss and gloss.
 vec3 projected97=(lit97.x*angular)*diffuse_vis43;
 if(limestone97 && max(farVis97.x,max(farVis97.y,farVis97.z))>0.){
  // The long component cannot inherit a grazing peak from a
  // differently oriented surface facet. Use its own angular response.
  float plane97=max(.0,dot(bedding97,L));
  vec3 broad97=diffuse_weight(diffuse,max(.015,dot(bedding97,V)),plane97,dot(V,L),rough);
  projected97=lit97.x*angular*(diffuse_vis43-farVis97)+plane97*broad97*farVis97;
 }
 return projected97*diffuse*(1.-fresnel)+vec3(nl*gloss*spec_vis43);
}
// Reflected spring imagery passes ray spread instead of rock slopes.
vec3 mineral_lobe(vec3 diffuse,vec3 L,vec3 V,vec3 N,float rough,float spec,vec3 grain35,vec3 cov40,float emitter_sine,vec3 diffuse_vis43,float spec_vis43){
 return mineral_eval97(diffuse,L,V,N,rough,spec,grain35,cov40,emitter_sine,diffuse_vis43,spec_vis43,false,N,vec3(0.));
}
vec3 mineral_face97(vec3 diffuse,vec3 L,vec3 V,vec3 N,float rough,float spec,vec3 grain35,vec3 cov40,float emitter_sine,vec3 diffuse_vis43,float spec_vis43,vec3 bedding97,vec3 farVis97){
 return mineral_eval97(diffuse,L,V,N,rough,spec,grain35,cov40,emitter_sine,diffuse_vis43,spec_vis43,true,bedding97,farVis97);
}

// BEGIN CIE derived 57-band coefficients (CC BY-SA 4.0).
// See tools/narrows/spectral/README.md and bands.py for sources and fit.
mat3 torch41(float path_m){
 float u=clamp(path_m/6.-1.,-1.,1.);
 return mat3(vec3(0.949333880,0.037671470,0.017498058),vec3(-0.024914821,0.902485447,-0.039627040),vec3(0.006250814,-0.047715062,0.830342761))+u*(
  mat3(vec3(0.091054264,-0.017048200,0.010544618),vec3(-0.383172028,-0.033667099,0.021012289),vec3(-0.015183001,-0.008519024,0.006515258))+u*(
  mat3(vec3(0.162656907,-0.003104515,-0.004599257),vec3(-0.214304579,0.006509394,-0.004684369),vec3(0.021412003,-0.002823426,0.000065417))+u*(
  mat3(vec3(0.013258219,0.003113025,0.001877211),vec3(-0.079997693,-0.000739317,0.000938275),vec3(0.007815065,0.000353164,0.000091802))+u*(
  mat3(vec3(0.008992384,-0.001790000,-0.000751955),vec3(-0.021668314,0.000163157,-0.000222306),vec3(0.004110413,-0.000249009,-0.000053917))+u*(
  mat3(vec3(0.000371007,0.000643298,0.000230443),vec3(-0.004253016,-0.000041531,0.000049919),vec3(0.000880862,0.000083815,0.000019099)))))));
}
mat3 bracket41(float path_m){
 float u=clamp(path_m/6.-1.,-1.,1.);
 return mat3(vec3(0.865101143,0.027772747,0.027282131),vec3(-0.177005424,0.956628739,-0.018067462),vec3(0.010171017,-0.061632895,1.134201374))+u*(
  mat3(vec3(0.133850497,-0.018420655,0.009785692),vec3(-0.495097548,-0.029121296,0.020390100),vec3(0.001623482,-0.013179757,0.008323498))+u*(
  mat3(vec3(0.156595080,-0.001999775,-0.004006065),vec3(-0.268245308,0.006383319,-0.004503434),vec3(0.028561842,-0.003178426,0.000122658))+u*(
  mat3(vec3(0.018482379,0.002336150,0.001595529),vec3(-0.096845985,-0.000652360,0.000862795),vec3(0.011703926,0.000204939,0.000071576))+u*(
  mat3(vec3(0.008969652,-0.001378996,-0.000627015),vec3(-0.025889190,0.000139455,-0.000197604),vec3(0.005187326,-0.000198245,-0.000043240))+u*(
  mat3(vec3(0.000676277,0.000496251,0.000189920),vec3(-0.005098217,-0.000033045,0.000043794),vec3(0.001183348,0.000064577,0.000015311)))))));
}
// END CIE derived coefficients
