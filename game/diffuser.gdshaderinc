// The rig sends one view-space axis to the lamps, water, rock and DXR.
uniform vec3 bracket85=vec3(.09,-.11,-1.);
// Smooth the cutoff of the two broad dishes, leaving the measured
// core field untouched. In cosine space a compact parabolic spread
// has variance width^2/5. A uniformly emitting disk of radius R adds
// (R cos(theta) sin(theta) / distance)^2/4. Use the latter only when
// the sample represents the entire pupil. A single sampled ray has
// distance = 0 here. Both sources have an estimated diffuser spread.
// A fraction of the axial power is spread towards the shoulder
// of the broad lamp. Subtract the mean under the solid-angle
// measure of dish_weight. Spot and bracket optics are independent.
float flood_gain(float cosine){
 float c=clamp(cosine,0.,1.);
 float c2=c*c;
 float c4=c2*c2;
 float q=min(.67,1.-c);
 float q4=q*q*q*q;
 return .79*(.62+1.401762*c4*c4*c2)+.21+400.*(q4*q4-.00021303905334);
}
float dish_weight(float c,float distance_m,bool video){
 float rim=video?.32557:.46947;
 float dish_spread_exponent=video?.72:.79;
 float spread=video?.087:.106;
 float radius_m=video?.034:.0325;
 float pupil=distance_m>0.?radius_m*rim/max(.19,distance_m):0.;
 float width=sqrt(spread*spread+1.25*pupil*pupil*(1.-rim*rim));
 float x=c-rim;
 float t=clamp(.5+.5*x/width,0.,1.);
 // Integral of max(0, x+u) against the normalised parabolic kernel.
 // Equal to x for x >= width, zero for x <= -width, C2 at both joins.
 float h=max(0.,x-width)+width*t*t*t*(2.-t);
 float inv=1./(1.-rim);
 float lobe=1.-pow(max(.00001,1.-h*inv),1./dish_spread_exponent);
 // Leading correction to the integral in solid angle, 2pi dcos.
 float area=width*width*inv*inv*(1.+dish_spread_exponent)/dish_spread_exponent;
 return lobe/(1.+.1*area);
}

