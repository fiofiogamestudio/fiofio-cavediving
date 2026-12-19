shader_type spatial;
render_mode diffuse_burley,specular_schlick_ggx;
uniform bool weathered=false;
varying vec3 world;
void vertex(){world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;}
void fragment(){
 float twist=UV.y*TAU/.009;
 float strand=UV.x*TAU*5.;
 float braid=sin(twist+strand)*cos(twist-strand);
 float iron=UV2.x;
 float pitch=1.-smoothstep(.88,3.3,fwidth(twist));
 float wear=sin(world.y*57.+world.x*27.)*sin(world.z*48.+world.y*61.);
 ALBEDO=COLOR.rgb*(.69+.21*wear+.23*pitch*braid);
 METALLIC=iron;
 ROUGHNESS=mix(.86,.38,iron)+.061*wear;
 SPECULAR=.061+.27*iron;
 if(weathered && iron<.1){
  // A small binding and a load-bearing tie do not have the same pick
  // length. Alternate the top yarn at each crossing, in strand UVs.
  float radius=max(.0013,UV2.y);
  float advance=TAU*UV.y/max(.0046,3.12*radius);
  float a=strand+advance, b=strand-advance;
  float fa=1.-smoothstep(.86,3.70,fwidth(a));
  float fb=1.-smoothstep(.86,3.70,fwidth(b));
  float top=.5+.5*cos(.5*a)*cos(.5*b)*fa*fb;
  float one=cos(a)*fa,two=cos(b)*fb;
  float over=1.-.78*(1.-top)*max(two,0.);
  float under=1.-.78*top*max(one,0.);
  vec3 dx=dFdx(VERTEX),dy=dFdy(VERTEX);
  vec2 u=dFdx(UV),v=dFdy(UV);
  float orient=sign(u.x*v.y-u.y*v.x);
  vec3 along=(u.x*dy-v.x*dx)*orient;
  vec3 across=(v.y*dx-u.y*dy)*orient;
  along*=inversesqrt(max(dot(along,along),1.e-20));
  across*=inversesqrt(max(dot(across,across),1.e-20));
  float l=.146*sin(a)*fa*over;
  float r=.146*sin(b)*fb*under;
  NORMAL=normalize(NORMAL+across*(l+r)+along*(l-r)*.39);
  float residue=smoothstep(-.72,.93,sin(world.x*9.67+world.z*7.15)*cos(world.y*5.93-world.z*6.34));
  float grazing=clamp(dot(VIEW,NORMAL),0.,1.);
  float weave=one*over+two*under;
  ALBEDO=COLOR.rgb*(.69+.159*wear+.145*weave);
  ALBEDO*=mix(vec3(.51,.52,.50),vec3(.21,.22,.25),residue)*(.46+.54*grazing);
  ROUGHNESS=.819+.073*residue-.048*weave;
  SPECULAR=.027-.009*residue;
 }else if(weathered){
  // Exposed corners abrade, darker oxides accumulate in sheltered pores.
  float exposed=clamp((INV_VIEW_MATRIX*vec4(NORMAL,0.)).y,0.,1.);
  vec2 phase=vec2(dot(world,vec3(1340.,873.,-497.)),dot(world,vec3(-803.,967.,1521.)));
  float resolved=1.-smoothstep(.90,3.24,max(fwidth(phase.x),fwidth(phase.y)));
  float stipple=sin(phase.x+sin(phase.y))*cos(phase.y)*resolved;
  float oxide=smoothstep(-.25,.74,wear+.46*exposed-.34*iron+.22*stipple);
  ALBEDO=mix(COLOR.rgb*(.79+.102*stipple),vec3(.055,.031,.016),oxide*.68);
  METALLIC=iron*(1.-.73*oxide);
  ROUGHNESS=mix(.72-.39*iron,.85,oxide)+.054*stipple;
  SPECULAR*=1.-.49*oxide;
 }
}
