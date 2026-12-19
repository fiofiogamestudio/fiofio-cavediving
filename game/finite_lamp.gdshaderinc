// Angular radiant intensity after small-angle scattering in water. The pupil
// and beam falloff are already integrated. Same range rule as rt/trace.hlsl.
uniform sampler2DArray lamp_column:source_color,filter_linear_mipmap,repeat_disable;
float column_level(float d){
 float inv=1./max(.15,d);
 if(d<.25)return (1./.15-inv)/(1./.15-1./.25);
 if(d<.48)return 1.+(1./.25-inv)/(1./.25-1./.48);
 if(d<1.4)return 2.+(1./.48-inv)/(1./.48-1./1.4);
 if(d<3.)return 3.+(d-1.4)/1.6;
 if(d<5.)return 4.+(d-3.)*.5;
 if(d<8.)return 5.+(d-5.)/3.;
 return min(7.,6.+(d-8.)*.25);
}
vec3 finite_source(vec2 uv,float ahead,float lod){
 float level=column_level(ahead);
 float idx=min(6.,floor(level));
 return mix(textureLod(lamp_column,vec3(uv,idx),lod).rgb,
            textureLod(lamp_column,vec3(uv,idx+1.),lod).rgb,level-idx);
}
