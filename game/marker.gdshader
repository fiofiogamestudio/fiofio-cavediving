shader_type spatial;
render_mode diffuse_burley,specular_schlick_ggx,cull_back;

// Local metre coordinates are shared across the two faces and each bevel.
// UV2.x separates the shoulder, cut edge and bore. No optical cutout.
float grit(vec2 p){
 vec3 h=fract(p.xyx*vec3(.1031,.1030,.0973));
 h+=dot(h,h.yzx+33.33);
 return fract((h.x+h.y)*h.z);
}
float mottled(vec2 p){
 vec2 i=floor(p), f=smoothstep(vec2(0.),vec2(1.),fract(p));
 return mix(mix(grit(i),grit(i+vec2(1.,0.)),f.x),
            mix(grit(i+vec2(0.,1.)),grit(i+1.),f.x),f.y);
}
void fragment(){
 float id=fract(UV2.y*.7143);
 vec2 mm=UV*1000.;
 vec2 p=mm+id*54.;
 float pixel=max(length(dFdx(mm)),length(dFdy(mm)));
 float resolved=1.-smoothstep(.80,2.55,pixel);
 float near_field=1.-smoothstep(.31,.92,pixel);
 float edge=smoothstep(.1,.63,UV2.x);
 float throat=smoothstep(.77,.94,UV2.x);
 // Settlement gathers along the bottom of each drilled lip and beneath
 // a compressed twine. Handling burnishes the longer exposed flanks.
 float column=min(abs(mm.x+36.),abs(mm.x-4.));
 float pitch=mm.x < -16.?6.6:9.5;
 float radius=length(vec2(column,abs(mm.y)-pitch));
 float lip=1.-smoothstep(3.65,6.18,radius);
 float twine=(1.-smoothstep(1.16,2.95,column))*(1.-smoothstep(pitch-3.6,pitch-.6,abs(mm.y)));
 float shelter=max(lip,twine);
 float grime=mottled(p*.068);
 float stain=mottled(p*.20+grime*1.55);
 float fine=mix(.5,mottled(p*.52),resolved);
 vec2 cut=mat2(vec2(.936,.352),vec2(-.352,.936))*p;
 float scuff=smoothstep(.71,.94,mottled(cut*vec2(.073,1.33)+grime*.35))*near_field;
 float pick=smoothstep(.67,.93,mottled(p*.96))*near_field;
 float deposit=smoothstep(.43,.86,.48*grime+.31*stain+.21*fine+.10*id+.23*shelter+.13*edge);
 float polish=smoothstep(.10,.66,UV2.x)*(1.-throat);
 vec3 ivory=mix(vec3(.194,.174,.118),vec3(.091,.069,.031),deposit);
 ivory*=1.+.21*(fine-.5)-.21*pick;
 ivory=mix(ivory,vec3(.252,.235,.185),scuff*.57);
 ivory*=1.-.31*shelter-.19*twine;
 // Worn, exposed polymer edges scatter into the plate; avoid the hard,
 // constant specular line of the former flat-sided extrusion.
 ALBEDO=ivory*(1.-.20*polish-.28*throat);
 ROUGHNESS=clamp(.61+.16*deposit+.12*throat-.07*scuff+.032*(fine-.5),.5,.94);
 SPECULAR=(.123+.028*(1.-deposit))*(1.-.34*edge);
 BACKLIGHT=ALBEDO*(.160-.092*shelter-.055*deposit)*(1.-edge);
 // Millimetre scratches become a surface gradient only at close range.
 // The physical countersink remains intact even with a singular UV Jacobian.
 float height_mm=.074*fine-.063*pick-.038*scuff+.067*stain;
 vec3 vx=dFdx(VERTEX)*1000.,vy=dFdy(VERTEX)*1000.;
 vec3 ax=cross(vy,NORMAL),ay=cross(NORMAL,vx);
 float det=dot(vx,ax);
 vec3 g=(ax*dFdx(height_mm)+ay*dFdy(height_mm))*sign(det)/max(abs(det),1.e-7);
 NORMAL=normalize(NORMAL-g*resolved*(1.-edge)*min(1.,.14/max(length(g),.0001)));
}
