shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
uniform vec3 dye:source_color;
uniform bool weathered=false;

// Cubic interpolation along the wetted line, in fixed material coordinates.
float deposit(float u){
 float a=floor(u);
 vec2 ids=fract((vec2(a,a+1.)+.13)*.1031);
 ids*=ids+33.33;
 ids=fract(ids*(ids+ids));
 return mix(ids.x,ids.y,smoothstep(0.,1.,fract(u)));
}
varying vec3 p;
varying float lengthwise;
void vertex(){
 p=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
 lengthwise=UV.y;
}
void fragment(){
 float track=lengthwise*TAU/.0086;
 float turn=UV.x*TAU*6.;
 float fibre=sin(turn+track)*cos(turn-track);
 float fade=1.-smoothstep(1.56,5.3,fwidth(track));
 float braid=.79+fade*.22*fibre;
 float stain=sin(p.z*6.3+p.x*9.8)*cos(p.y*14.-p.z*5.6);
 float dye_load=.84+.123*sin(lengthwise*51.)-.31*smoothstep(.33,.91,stain);
 float scale=.5+.5*sin(lengthwise*11.1+sin(4.27*p.y)+.53*sin(lengthwise*34.7));
 vec3 cotton=mix(dye,vec3(.173,.145,.104),.4*smoothstep(.3,.8,scale));
 float rubbed=smoothstep(.37,.96,scale)*(.61+.39*cos(turn+track*.14)*fade);
 ALBEDO=cotton*(.86+.46*rubbed)*braid*dye_load*(.68+.22*sin(p.x*8.+p.z*6.+4.*cos(p.y*3.8))+.08*fade*fibre);
 ROUGHNESS=.81-.08*fade*fibre;
 SPECULAR=.046;
 if(weathered){
  // Two families cross diagonally. Average the unresolved yarns over
  // the pixel footprint in both angular and axial texture coordinates.
  float s=lengthwise+UV2.y;
  float winding=UV.x*TAU*4.+1.85*deposit(s*3.78);
  float turn_a=winding+track;
  float turn_b=winding-track;
  float fa=1.-smoothstep(.87,3.8,fwidth(turn_a));
  float fb=1.-smoothstep(.87,3.8,fwidth(turn_b));
  float left=cos(turn_a)*fa;
  float right=cos(turn_b)*fb;
  // The raised family alternates at successive crossings. Resolve
  // the finer twist only when the material footprint supports it.
  float top=.5+.5*cos(.5*turn_a)*cos(.5*turn_b)*fa*fb;
  float over=1.-.81*(1.-top)*max(0.,right);
  float under=1.-.81*top*max(0.,left);
  float fibre_a=3.*turn_a+.75*turn_b;
  float fibre_b=3.*turn_b+.75*turn_a;
  float micro_a=(1.-smoothstep(.75,2.91,fwidth(fibre_a)))*fa;
  float micro_b=(1.-smoothstep(.75,2.91,fwidth(fibre_b)))*fb;
  float threadlet=over*micro_a*cos(fibre_a)+under*micro_b*cos(fibre_b);
  float yarn=.79+.147*(over*left+under*right)+.034*threadlet;
  // Reconstruct a tangent along increasing arc length from UV derivatives.
  // One crossing is above its neighbour. The opposing yarn ridges turn
  // the normal in different directions and average to zero at distance.
  vec3 dx=dFdx(VERTEX),dy=dFdy(VERTEX);
  vec2 du=dFdx(UV),dv=dFdy(UV);
  vec3 axis=(du.x*dy-dv.x*dx)*sign(du.x*dv.y-du.y*dv.x);
  axis*=inversesqrt(max(dot(axis,axis),1.e-20));
  vec3 across=cross(axis,NORMAL);
  float lobe=over*(.162*sin(turn_a)*fa+.047*sin(fibre_a)*micro_a);
  float recess=under*(.162*sin(turn_b)*fb+.047*sin(fibre_b)*micro_b);
  NORMAL=normalize(NORMAL+axis*(lobe-recess)*.42+across*(lobe+recess));
  float crust=.57*deposit(s*1.93)+.30*deposit(s*6.41+.51)+.13*deposit(s*22.7);
  float trapped=1.-smoothstep(.024,.123,UV2.x);
  float upper=clamp((INV_VIEW_MATRIX*vec4(NORMAL,0.)).y,0.,1.);
  float muck=smoothstep(.22,.81,crust+.19*trapped+.103*upper);
  float scour=smoothstep(.48,.89,deposit(s*9.7))*(1.-muck);
  vec3 pigment=mix(dye,vec3(.044,.034,.025),.77*muck);
  pigment*=mix(vec3(1.),vec3(1.36,1.14,.91),scour);
  // Across the cylindrical silhouette and along receding spans the
  // visible strands hide one another, especially when sediment-loaded.
  float facing=clamp(dot(NORMAL,VIEW),0.,1.);
  float masking=facing/(.36+.64*facing);
  float tissue=(.34+.66*masking)*(.87-.32*muck)*(.86+.19*deposit(s*12.1));
  ALBEDO=pigment*yarn*tissue;
  ROUGHNESS=.83+.053*muck-.051*(over*left+under*right)-.009*threadlet;
  SPECULAR=.025-.01*muck;
 }
}
