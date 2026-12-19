// V22. Equal-solid-angle radiance at the grip, in camera axes. The
// tracer has already propagated both legs of the wall return. Sample
// a broad angular lobe to suppress eye/grip parallax and retain light
// from bright rock outside the viewport. Mip 3 spans 16 x 8 cells.
// Cubic B-spline on both axes via four bilinear reads. Smooth first
// derivatives avoid cell transitions when the diver turns the camera.
uniform sampler2D radiance_field : filter_linear_mipmap,repeat_enable;
uniform bool has_radiance=false;
vec3 chamber_light(vec3 direction){
 const vec2 scale=vec2(16.,8.);
 vec2 uv=.5+vec2(atan(direction.x,-direction.z)*.159154943,.5*direction.y);
 vec2 cell=uv*scale-.5;
 vec2 f=fract(cell);
 vec2 g=1.-f;
 vec2 w0=g*g*g/6.;
 vec2 w3=f*f*f/6.;
 vec2 w1=(4.-6.*f*f+3.*f*f*f)/6.;
 vec2 near_pair=w0+w1;
 vec2 lower=(floor(cell)+.5-w0/near_pair)/scale;
 vec2 upper=(floor(cell)+1.5+w3/(1.-near_pair))/scale;
 // Longitude wraps. Never blend the ceiling with the floor.
 lower.y=clamp(lower.y,.0625,.9375);
 upper.y=clamp(upper.y,.0625,.9375);
 vec3 a=mix(textureLod(radiance_field,vec2(upper.x,lower.y),3.).rgb,
            textureLod(radiance_field,lower,3.).rgb,near_pair.x);
 vec3 b=mix(textureLod(radiance_field,upper,3.).rgb,
            textureLod(radiance_field,vec2(lower.x,upper.y),3.).rgb,near_pair.x);
 return mix(b,a,near_pair.y);
}
