// R8 signed distance to a finite horizontal opening. Positive towards
// the gas, in metres. The atlas includes 48 mm of overscan on each side.
uniform sampler2D wetline55:filter_linear,repeat_disable;
uniform vec4 cut55[160];
vec2 atlas55(vec2 p,int id,vec4 bounds){
 vec2 tile=vec2(float(id%16),float(id/16));
 vec2 at=(p-bounds.xz)/(bounds.w+.096)+.5;
 return (tile+clamp(at,vec2(.0011),vec2(.9989)))/vec2(16.,10.);
}
float gap55(vec2 p,int id,vec4 bounds){
 return (255.*textureLod(wetline55,atlas55(p,id,bounds),0.).r-128.)*.0004;
}
vec2 tangent55(vec2 p,int id,vec4 bounds){
 float s=(bounds.w+.096)/512.;
 vec2 dx=vec2(s,.0);
 vec2 v=vec2(gap55(p+dx,id,bounds)-gap55(p-dx,id,bounds),
             gap55(p+dx.yx,id,bounds)-gap55(p-dx.yx,id,bounds));
 return v/max(length(v),.61*s);
}


// Registered wall section at the capillary contact height (3.427 mm).
// R8 stores signed 0.1mm steps, positive into the water polygon.
// The 0 code is outside the bake. All texels through 15.2mm are valid.
uniform sampler2D rise99:filter_linear,repeat_disable;
float sample99(vec2 p,int id,vec4 bounds){
 float code=textureLod(rise99,atlas55(p,id,bounds),0.).r*255.;
 return code<.5?.00125:(code-128.)*.0001;
}
float wall99(vec2 p,int id,vec4 bounds,float gap){
 if(abs(gap)>=.044)return .00125;
 vec2 q=p;
 if(abs(gap)>.010)q-=tangent55(p,id,bounds)*(gap-clamp(gap,-.010,.010));
 return mix(sample99(q,id,bounds),.00125,smoothstep(.024,.044,abs(gap)));
}
// Geodesic estimates of exposed and sheltered rock. The atlas is
// continuous at all occupied brick boundaries and independent of LOD.
uniform sampler3D wall_pages:filter_nearest,repeat_disable;
uniform sampler3D wall_atlas:filter_linear,repeat_disable;
uniform vec4 wall_origin=vec4(0.,0.,0.,1.);
uniform sampler3D rock_support:filter_linear,repeat_disable;
vec2 bank_conditions(vec3 point,out vec4 support43){
 vec3 grid=(point-wall_origin.xyz)/wall_origin.w;
 vec3 cell=floor(grid*.125);
 ivec3 id=clamp(ivec3(cell),ivec3(0),textureSize(wall_pages,0)-ivec3(1));
 vec4 page=texelFetch(wall_pages,id,0);
 vec3 xyz=9.*floor(page.rgb*255.+.5)+(grid-8.*cell)+.5;
 support43=mix(vec4(.5,.5,.5,.0),textureLod(rock_support,xyz/vec3(textureSize(wall_atlas,0)),0.),page.a);
 vec2 lookup=textureLod(wall_atlas,xyz/vec3(textureSize(wall_atlas,0)),0.).rg;
 return mix(vec2(.40,.275),lookup,page.a);
}

// A repeatedly wetted lip, interrupted by solution pockets.
// The upper zone survives only as residual deposits in
// the pore network. Resolve fractional coverage, not optical thickness.
// Both views use the same 192^3 bedding sample and the same metres.
// .r is occupied area, .g is the abraded edge of the carbonate face.
// Distance to the same pocket envelope for the two light paths.
float reach73(float squaredDistance){
 return 1.-smoothstep(.28,.403,sqrt(squaredDistance));
}
// Integral of a cubic smoothstep over a finite mineral transition.
// Outside its support the primitive has slope zero or one.
vec3 edge_area83(vec3 x,vec3 halfwidth){
 vec3 t=clamp(.5+.5*x/halfwidth,vec3(.0),vec3(1.));
 return halfwidth*t*t*t*(2.-t)+max(vec3(.0),x-halfwidth);
}
vec2 margin73(sampler3D bed,vec3 p,float depth,float radius,vec4 base82){
 if(depth<.002 || depth>.183)return vec2(.0);
 mat3 grain=mat3(vec3(2.,14.,-5.),vec3(-10.,5.,10.),vec3(11.,2.,10.))*(1./15.);
 vec3 q=grain*p;
 vec3 fracture=q.zxy*vec3(4.36,4.81,4.093)+.079*sin(18.7*q.yzx);
 float mip=clamp(log2(max(.08,radius*909.)),0.,7.);
 vec4 fines=textureLod(bed,fracture,mip);
 vec4 shelf=textureLod(bed,.86*q+.022*sin(q.zxy*9.),max(.0,mip-2.33));
 float trough=shelf.b-.47;
 float texture73=fines.a-.47;
 // Weathering is registered in world space, so both the directly
 // visible face and the face seen through total reflection keep the
 // same outcrops. Water depth is measured downwards from the pocket.
 float slope76=texture73+.47*(shelf.g-.48);
 float offset=.014*trough+.012*(shelf.r-.48)+.012*slope76;
 float level=depth+offset;
 float porosity=.41*shelf.r+.19*fines.r+.19*shelf.a+.21*fines.b;
 // Sheltered bedding retains a thicker crust. Exposed asperities
 // interrupt it. Broaden only by the projected footprint of this hit.
 float retain=smoothstep(.315,.575,porosity+.14*(fines.g-.47));
 // Use one common horizontal section of the support volume. Following
 // the point down the wall also changes local exposure, which can fold
 // the front back on itself and leave two marks on a continuous slope.
 vec4 bank82;
 vec3 station82=p+vec3(.0,depth-.09375,.0);
 vec2 flow82=bank_conditions(station82,bank82);
 vec3 from82=2.*bank82.xyz-1.;
 vec3 here82=2.*base82.xyz-1.;
 float stable82=smoothstep(.43,.81,length(from82))*smoothstep(.18,.48,dot(from82,here82));
 float scrub82=smoothstep(.362,.463,bank82.a);
 float flush82=smoothstep(-.15,.21,flow82.x-.48*flow82.y);
 float centre=mix(.134,mix(.054,.136,scrub82*flush82),stable82);
 centre+=.011*(shelf.a-.47)-.008*trough;
 float halfwidth=.005+.0062*retain+.0023*(fines.g-.47);
 // The aperture samples a deposit, a washed rim and an intact host.
 // Integrate their transitions along the footprint before mixing colours.
 float gap=clamp(.54*radius,.00032,.018);
 vec3 widths83=vec3(.001,.0012,.002);
 vec3 at83=vec3(level-centre)-vec3(-halfwidth,halfwidth,.020);
 vec3 step83=clamp((edge_area83(at83+gap,widths83)-edge_area83(at83-gap,widths83))/(2.*gap),vec3(0.),vec3(1.));
 float trough76=max(.0,step83.x-step83.y);
 float dark=trough76*mix(.986,1.,retain);
 // The exposed carbonate and the film occupy separate areas.
 float exposure=clamp(1.12-.24*retain+.37*(shelf.a-.45),.38,.985);
 float edge=max(.0,step83.y-step83.z);
 float stain=smoothstep(.455,.677,.39*shelf.r+.39*fines.g+.22*fines.b);
 float old=stain*smoothstep(.022,.049,depth)*(1.-smoothstep(.057,.087,depth));
 float coat83=max(dark,.66*old*(1.-edge));
 return vec2(coat83,min(1.-coat83,edge*exposure));
}
// Wetting history at the current rim. Both primary and reflected hits
// sample the same world-space bed. The first component is fractional
// oxide cover; the second is the fraction of old varnish that has worn
// away. Washing reveals the existing substrate, never a second paint.
vec2 fringe99(sampler3D bed,vec3 p,vec2 seam,float pitch,vec2 origin99){
 vec2 r=seam-origin99;
 float span=length(r);
 if(span>=.038)return vec2(0.);
 mat3 grain=mat3(vec3(2.,14.,-5.),vec3(-10.,5.,10.),vec3(11.,2.,10.))*(1./15.);
 vec3 q=grain*p;
 vec3 fracture=q.zxy*vec3(4.36,4.81,4.093)+.079*sin(18.7*q.yzx);
 float mip=clamp(log2(max(.08,pitch*909.)),.0,7.);
 vec4 fines=textureLod(bed,fracture,mip);
 vec4 shelf=textureLod(bed,.86*q+.022*sin(q.zxy*9.),max(.0,mip-2.33));
 float pore=.41*shelf.r+.19*fines.r+.19*shelf.a+.21*fines.b;
 float retain=smoothstep(.355,.598,pore+.14*(fines.g-.47));
 // A Gaussian distribution of the repeatedly wetted zone convolved
 // with pixel variance. Keep the integral fixed at grazing angles.
 float variance=min(.030,pitch)*min(.030,pitch)/12.;
 float width=.0032+.0063*retain;
 float v99=width*width+variance;
 float immersed=1.-smoothstep(-.001,.004+sqrt(variance),r.y);
 float cycles=(width*inversesqrt(v99))*exp(-.5*span*span/v99)*immersed;
 cycles*=1.-smoothstep(.025,.038,span);
 float cleanWidth=.0019+.0017*(1.-retain);
 float cleanVar=cleanWidth*cleanWidth+variance;
 float scour=exp(-.5*span*span/cleanVar)*cleanWidth*inversesqrt(cleanVar);
 scour*=1.-smoothstep(.017,.026,span);
 // Shelter competes with flushing. A protected pore can retain oxide
 // right at the contact. Mineral loss never increases the host albedo.
 float wash=scour*(1.-retain);
 float cover99=cycles*retain*(.38+.62*retain)*(1.-wash);
 return vec2(cover99,wash);
}

// Insoluble crust left behind by dissolution on the soffit.
// Coordinate and handedness are shared between direct, reflected
// and refracted hits. Evaluate in 3D, never on the viewing plane.
// Returns covered area and the fractional area of the bleached edge.
vec2 remnant90(sampler3D host,vec3 p,vec3 face,float diameter){
 float ceiling=smoothstep(.012,.58,-face.y);
 if(ceiling<.0001 || diameter>.064)return vec2(0.);
 mat3 frame90=mat3(vec3(2.,14.,-5.),vec3(-10.,5.,10.),vec3(11.,2.,10.))*(1./15.);
 vec3 q=frame90*p;
 float lod=log2(max(1.e-5,192.*diameter));
 vec4 bed=textureLod(host,q*vec3(.264,.312,.283),clamp(lod-1.85,0.,7.));
 vec3 path=q.zxy*vec3(.853,.945,.804)+.109*(bed.zxy-.47);
 vec4 joint=textureLod(host,path,clamp(lod-.08,0.,7.));
 vec4 pits=textureLod(host,q.yzx*3.5+.083*joint.abr,clamp(lod+1.87,0.,7.));
 // Preserve coherent areas within a bed. Break their margins at
 // branch fractures down to grains. Filter the uncertain boundary
 // as coverage before mixing reflectance or differentiating relief.
 float load=.61*bed.r+.13*bed.a+.26*joint.r+.082*(pits.b-.47)
             +.038*(joint.g-.23)-.18*(1.-ceiling);
 float spread=clamp(.010+diameter*7.9,.010,.214);
 float seal=smoothstep(.649-spread,.669+spread,load);
 float rim=max(0.,smoothstep(.605-spread,.635+spread,load)-seal);
 // Friable crust flakes along the finer perforations. Preserve
 // islands of host limestone in thick, dark regions and remnants
 // of the old deposit on the exposed side. Both use the same joint.
 float resolve=1.-smoothstep(.0015,.009,diameter);
 float chipped=smoothstep(.795-spread,.874+spread,.62*pits.a+.26*pits.r+.12*joint.b);
 float clusters=smoothstep(.755-spread,.825+spread,.55*pits.b+.32*pits.r+.13*joint.a);
 float chips=seal*(.79*chipped)*resolve;
 float grains=(1.-seal)*.94*clusters*resolve*smoothstep(.34,.62,load);
 seal+=grains-chips;
 rim=min(1.-seal,rim+.74*chips);
 return vec2(seal,rim)*ceiling*(1.-smoothstep(.019,.064,diameter));
}
// Old deposits occupy projected surface area. A covered pore cannot
// occlude a second time. Ratios are relative to the adjacent matrix.
// Disjoint fractions: intact, pale rim, iron-rich core.
vec3 surface94(vec2 mask,vec3 host94){
 vec3 exposed94=vec3(1.)-mask.x+mask.y*vec3(.064,.121,.293);
 return host94*exposed94+mask.x*vec3(.238,.262,.311);
}

// Differential weathering of compact pale grains and soft inclusions.
// The two rotated lobes are a coarse connected pore network and
// individual grain sites. The film can sample the same coordinates at
// several shutter positions. Match the texture mip to a world footprint.
vec3 rind91(sampler3D host,vec3 p,vec3 face,float diameter){
 float roof91=smoothstep(.018,.54,-face.y);
 if(roof91<.0001 || diameter>=.033)return vec3(1.);
 vec3 t=vec3(.80*p.x+.60*p.z,.48*p.x+.60*p.y-.64*p.z,-.36*p.x+.80*p.y+.48*p.z);
 float lod=log2(max(1.e-5,192.*diameter));
 vec4 site=textureLod(host,t*vec3(1.22,1.54,1.27),clamp(lod+.48,0.,7.));
 vec4 dot91=textureLod(host,t.zxy*2.93+.013*site.abr,clamp(lod+1.64,0.,7.));
 float aa=clamp(diameter*23.,.006,.24);
 float fine=1.-smoothstep(.0025,.011,diameter);
 float eroded=smoothstep(.41,.79,site.r+.19*(site.b-.47));
 float access=smoothstep(.58-aa,.764+aa,.42*site.g+.30*dot91.g+.28*dot91.b);
 float pore=access*(.42+.58*fine);
 float chip=smoothstep(.47-aa,.81+aa,.49*dot91.a+.27*site.a+.24*dot91.r);
 float split=smoothstep(.44,.78,1.-site.r+.44*(dot91.a-.47));
 // Pore mouths obscure the diffuse matrix. On freshly broken
 // patches a thinner oxide path reveals cooler calcite underneath.
 float crack=eroded*smoothstep(.44-aa,.74+aa,.68*dot91.g+.32*site.a)*fine;
 float hole=1.-(1.-.97*pore)*(1.-.85*crack);
 float clean=clamp(.76*split+.88*chip*fine,.0,1.);
 vec3 rock91=mix(vec3(.96,.891,.79),vec3(1.04,1.13,1.52),clean);
 rock91*=1.+(.94*dot91.a-.447)*fine;
 // Diffuse escape from an unresolved pocket. Cavity aperture divided
 // by interior area is the mean escape probability by reciprocity.
 // Sum successive wall returns for a porous carbonate matrix.
 float escape94=1./(1.+2.*(1.54+1.24*crack+.83*access));
 vec3 rho94=vec3(.246,.192,.126);
 vec3 pore94=escape94/(vec3(1.)-(1.-escape94)*rho94);
 rock91=mix(rock91,pore94,hole);
 return mix(vec3(1.),rock91,roof91*(1.-smoothstep(.009,.033,diameter)));
}

