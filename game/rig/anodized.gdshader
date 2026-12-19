shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;

#include "res://diffuser.gdshaderinc"
uniform float video_flux = .72;
uniform float video_exponent = 1.82;
uniform vec3 fill_rgb = vec3(.753,.847,1.);
#include "res://spring.gdshaderinc"
uniform float ambient63=0.;
uniform float power_level = 1.;
uniform float bounce = 1.;
uniform vec3 return_light;
uniform vec3 return_axis;
uniform sampler2D incident : filter_linear_mipmap,repeat_enable;
uniform bool has_return=false;

// Each mip 4 cell subtends pi/8 sr, including the polar rows. Normalize
// the coarse quadrature to reproduce constant radiance without banding.
vec3 diffuse_return(vec3 normal){
 vec3 energy=vec3(0.);
 float weight=0.;
 for(int j=0;j<4;j++){
  float h=(float(j)-1.5)*.5;
  float r=sqrt(1.-h*h);
  for(int i=0;i<8;i++){
   float a=(float(i)-3.5)*.785398163;
   vec3 axis=vec3(r*sin(a),h,-r*cos(a));
   float w=max(.0,dot(normal,axis));
   energy+=texelFetch(incident,ivec2(i,j),4).rgb*w;
   weight+=w;
  }
 }
 return energy/max(.001,weight);
}
vec3 metallic_return(vec3 dir,float gloss){
 // Wrap longitude only. At the poles blend toward the mean of the
 // polar cap instead of sampling the opposite side of the sphere.
 float u=.5+atan(dir.x,-dir.z)*.159154943;
 float lod=clamp(4.1-2.91*gloss,1.24,4.);
 float pad=exp2(ceil(lod))/128.;
 float v=clamp(.5+.5*dir.y,pad,1.-pad);
 vec3 stripe=textureLod(incident,vec2(u,v),lod).rgb;
 float polar=smoothstep(.91,.998,abs(dir.y));
 if(polar>.0){
  vec3 cap=vec3(.0);
  int row=dir.y>.0?3:0;
  for(int i=0;i<8;i++)cap+=texelFetch(incident,ivec2(i,row),4).rgb*.125;
  stripe=mix(stripe,cap,polar);
 }
 return stripe;
}
#include "res://rig/pose.gdshaderinc"

// Perspective shadow from the camera bracket, in metres. The depth
// pass and the colour pass share the articulated vertex program.
uniform sampler2D close_depth : filter_nearest, repeat_disable;
uniform mat3 close_basis;
uniform vec2 close_lens=vec2(0.);
vec2 pupil90(int i,int n) {
	float phase=float(i)*2.39996323;
	return sqrt((float(i)+.28)/float(n))*vec2(cos(phase),sin(phase));
}
// Compare with the local receiver plane at the actual texel centre.
// Sub-mm offset covers depth quantization without rounding off the fins.
float separation90(vec2 uv,vec2 center,float depth,vec2 slope,vec2 size){
	vec2 cell=floor(uv*size);
	if(any(lessThan(cell,vec2(0.))) || any(greaterThanEqual(cell,size)))return -1.;
	vec2 depth90=texelFetch(close_depth,ivec2(cell),0).rg;
	if(depth90.y<.5)return -1.;
	float surface=depth90.x-.375+close_lens.y;
	vec2 d=(cell+.5)/size-center;
	float predicted=depth+clamp(dot(slope,d),-.004,.004);
	return predicted-surface;
}
float near_visibility(vec3 normal90,vec3 L,float distance90){
	vec3 rel=close_basis*(-L*distance90);
	float z=-rel.z;
	if(z<.06)return 1.;
	float span=2.*close_lens.x;
	vec2 uv=.5+vec2(1.,-1.)*rel.xy/(span*z);
	if(any(lessThan(uv,vec2(.001)))||any(greaterThan(uv,vec2(.999))))return 1.;
	vec2 size=vec2(textureSize(close_depth,0));
	float pitch=1./size.x;
	vec3 n=close_basis*normal90;
	float cosine=dot(normal90,L);
	vec2 slope=vec2(n.x,-n.y)*(span*z*z/(max(.22,cosine)*distance90));
	float bias=.00038+.00042*(1.-smoothstep(.05,.58,cosine));
	// 34 mm video light. Foreshorten its circular exit pupil in the
	// plane of the bracket. Distance to blocker sets the penumbra.
	vec3 dish=close_basis*normalize(bracket85);
	vec2 major=vec2(dish.y,dish.x);
	major=dot(major,major)<1.e-6?vec2(1.,0.):normalize(major);
	mat2 disc=mat2(major,vec2(-major.y,major.x)*max(.17,abs(dish.z)));
	float angular=.034/(span*z);
	float occ=0.;
	float mass=0.;
	for(int i=0;i<18;i++){
		vec2 tap=i==0?vec2(0.):disc*pupil90(i-1,17);
		float radius=i<7?2.35*pitch:max(2.35*pitch,angular*.112/max(.12,z-.112));
		float dz=separation90(uv+tap*radius,uv,z,slope,size);
		float blocked=smoothstep(bias,bias+.00042,dz);
		// A nearby blocker cannot cover rays from across the whole pupil.
		float reach=angular*max(.0,dz)/max(.10,z-dz);
		float w=blocked*(1.-smoothstep(reach+pitch,reach+2.2*pitch,length(tap)*radius));
		occ+=min(.18,dz)*w;
		mass+=w;
	}
	if(mass<.001)return 1.;
	float gap=occ/mass;
	float radius=clamp(angular*gap/max(.10,z-gap),.97*pitch,.044);
	float visibility=0.;
	for(int i=0;i<32;i++){
		vec2 point=uv+radius*(disc*pupil90(i,32));
		float dz=separation90(point,uv,z,slope,size);
		visibility+=1.-smoothstep(bias,bias+.00042,dz);
	}
	return visibility/32.;
}

// Low-intensity reflections from the cone, adjacent water and dive gear.
// Positions in millimetres keep wear attached to the anodized surface.
float hash(vec3 x){
	x = fract(x*.1031);
	x += dot(x, x.yxz+33.33);
	return fract((x.x+x.y)*x.z);
}
float soft(vec3 x){
	vec3 i=floor(x), f=fract(x);
	f=f*f*(3.-2.*f);
	return mix(mix(mix(hash(i),hash(i+vec3(1,0,0)),f.x),
				   mix(hash(i+vec3(0,1,0)),hash(i+vec3(1,1,0)),f.x),f.y),
			   mix(mix(hash(i+vec3(0,0,1)),hash(i+vec3(1,0,1)),f.x),
				   mix(hash(i+vec3(0,1,1)),hash(i+1.),f.x),f.y),f.z);
}
float pos(float k){return clamp(k,0.,1.);}
// The measured mesh coordinates are in millimetres. The switch uses
// the same local axes as the revolved contact in tools/build.gd.
float stripe(float x, float half_band, float pixel){
	float w=.54*pixel+.04;
	return (1.-smoothstep(max(0.,half_band-w),half_band+w,abs(x)))*min(1.,half_band/w);
}
// A narrow trough with a softer raised lip on the uphill side. Heights
// and filter widths are in millimetres on the glove before articulation.
float flex41(float d,float pixel){
 return stripe(d,.63,pixel)-.44*stripe(d-1.46,.88,pixel);
}
float glint(vec3 ray,vec3 R,float gloss){
	return pow(max(0.,dot(ray,R)),gloss);
}
void fragment(){
	int id=int(round(UV2.x));
	bool textile=id>=9 && id<=11;
	vec3 N=normalize(NORMAL);
	vec3 V=normalize(VIEW);
	vec3 sx=dFdx(VERTEX)*1000.;
	vec3 sy=dFdy(VERTEX)*1000.;
	float pixel=clamp(max(length(sx),length(sy)),.03,8.);
	float fine=1.-smoothstep(.24,1.14,pixel);
	float r=length(mm.xy);
	float z=mm.z;
	vec2 button=vec2(dot(mm.xy,vec2(-.58233065,-.81295204)),56.5-z);
	float rb=length(button);
	float ao=UV2.y;

	// Wear follows the actual raised lands, flutes, retaining collar and fins.
	// Keep old scores elongated in object space. Filter the smaller cuts
	// at oblique angles and close to the edge of the field of view.
	float stain=soft(mm*.107);
	float coarse=soft(mm*.347);
	float grit=mix(.5,soft(mm*1.67),fine);
	float lathe=sin(z*8.13+.24*coarse)*(1.-smoothstep(.20,.51,pixel));
	float nick=soft(mm*vec3(.257,.176,1.36));
	float groove=soft(vec3(.184*mm.y+.504*mm.x,.153*z,(mm.y+.23*mm.x+.417*z)*2.21));
	float score=smoothstep(.73,.90,groove)*(.16+.84*fine);
	float rear=1.-smoothstep(.24,.74,abs(z-30.85));
	float collar=max(stripe(z-1.75,.48,pixel),stripe(z-15.19,.34,pixel));
	float lip=max(rear,collar);
	float face=step(32.,z)*(1.-step(45.,z));
	float raised=face*smoothstep(29.1,29.9,r+.8024*(z-41.3));
	float crown=smoothstep(38.8,39.75,r);
	float edge_mask=max(max(raised,crown),lip);
	float exposed=pos(.32*score+.08*smoothstep(.74,.9,nick)+edge_mask*(
		.088+.41*smoothstep(.49,.73,nick)+.43*smoothstep(.58,.77,coarse)));
	float damage=exposed*(.37+.72*stain);
	// Sediment retained by the grooves and the annulus around the boot.
	float dust=smoothstep(.43,.72,.75*stain+.25*coarse);
	float pocket=max(1.-ao,stripe(rb-10.53,.48,pixel)*(1.-step(69.,z)));
	float silt=dust*(.012+.24*pocket);
	float emboss=0.;
	vec3 base=vec3(.038,.043,.048);
	float gloss=.54;
	float nap=0.;
	float press=0.;
	float polish41=0.;
	float fiber41=0.;
	float rubber41=0.;
	float rib41=0.;
	float brush41=0.;
	if(textile){
		// Fourchette tape sits in a rolled hem. Follow the actual raised
		// lip (UV.x is signed transverse distance, UV.y distance sewn).
		// Filter stitch width and spacing in object millimetres.
		float s=UV.x;
		float along_seam=UV.y;
		float cuff=step(.68,COLOR.r);
		float thumb=step(.59,COLOR.r)*(1.-cuff);
		float tip=COLOR.b;
		// Near the mobile pads the baked shadow belongs to an open
		// grip. Replace part of it with the moving opposing pad.
		float moving=(1.-cuff)*smoothstep(.43,.84,COLOR.g);
		ao=mix(ao,sqrt(max(.0,ao)),.68*moving);
		ao*=1.-.68*contact;
		// Slight changes of stitch phase and thread tension from one
		// panel to the next. The thread stays within the modelled welt.
		float bias41=(coarse-.5)*.32+(stain-.5)*.48;
		float binding=stripe(s+.34*bias41,1.08,pixel);
		float fold=stripe(s-1.81+bias41,.68,pixel);
		float overlap=1.-smoothstep(-1.54,1.75,s);
		float welt=stripe(s+2.04+bias41,.52,pixel);
		float thread=sin(1.67*along_seam+.32*s+.45*coarse+.71*stain+COLOR.r*15.7);
		float running=mix(.49,smoothstep(-.35,.21,thread),1.-smoothstep(.41,1.5,pixel));
		float cord=welt*running;
		float bite41=welt*(1.-running);
		// The mesh generator stores curve position in green, normalized
		// over 10 phalanx intervals (10.75 on the thumb). Follow the
		// three authored folds instead of banding every finger equally.
		float u41=COLOR.g*(10.+.75*thumb);
		float distance41=along_seam*.063+COLOR.r*18.7;
		float fold_bias41=.145*s+1.03*sin(distance41+.18*s)+1.12*(stain-.5);
		float p41=u41-1.85*thumb;
		float fold_a41=flex41((p41-4.43)*13.+fold_bias41,pixel);
		float fold_b41=flex41((p41-5.54)*12.-.58*fold_bias41,pixel);
		float fold_c41=flex41((u41-7.05-.74*thumb)*9.2+fold_bias41,pixel);
		float joint41=(.58*fold_a41+fold_b41+.77*fold_c41)*(1.-cuff)
			*(.42+.58*overlap)*(.57+.43*compression)*(1.-.72*binding);
		float ridge41=1.-smoothstep(.4,3.8,abs(s+2.6-.92*bias41));
		float seal=smoothstep(212.,216.,z)*(1.-smoothstep(224.,228.,z));
		float cap_edge=tip-.61+.047*s+.023*(stain-.5);
		float cap=smoothstep(-.047,.055,cap_edge);
		float welt_cap=(1.-cuff)*stripe(cap_edge*14.,.58,pixel)*overlap;
		float pad=max(cap,1.-overlap);
		// Average unresolved yarn and tread cells to avoid a crawling
		// checker pattern at grazing incidence. Thread spacing is larger.
		float twill=sin((s+along_seam)*3.8+bias41)*sin((s-along_seam)*3.8)*fine
			*(1.-smoothstep(.21,.53,pixel));
		float tread=smoothstep(.14,.80,sin(s*2.25)*sin(along_seam*2.25))*fine*pad
			*(1.-smoothstep(.41,.95,pixel));
		float faded=pos(1.56*(stain-.41)+.71*(coarse-.45));
		float chalk=smoothstep(.47,.95,.72*coarse+.28*grit);
		// Matte salt-worn panels over more reflective rubberized pads.
		// The reinforced thumb has a wider, lighter leading edge.
		base=mix(vec3(.082,.091,.094),vec3(.046,.049,.051),pad);
		// The reinforcement is a dull, salt-abraded suede. Aluminium
		// oxide and exposed stitches shift towards grey-tan, not white.
		float raw41=smoothstep(.29,.74,.56*stain+.44*coarse);
		float suede41=overlap*(1.-seal)*(.39+.61*tip)*(.56+.54*raw41);
		base+=vec3(.071,.053,.032)*suede41;
		// The suede reinforcement follows the authored nail and tip
		// panels. Leave the black fourchettes recessed between them.
		base+=vec3(.047,.041,.033)*overlap*tip*(.62+.38*coarse);
		base+=vec3(.062,.058,.05)*faded*(1.-.39*pad);
		base*=.78+.24*grit+.18*coarse+.16*twill+.19*tread;
		base=mix(base,vec3(.014,.019,.021),seal);
		base=mix(base,vec3(.175,.134,.089)*(.43+1.14*coarse+.19*thumb),binding*.88);
		base+=vec3(.27,.222,.157)*cord*(.51+.62*grit+.18*stain)+vec3(.048,.049,.043)*welt_cap;
		// Pressure burnishes the rubber, while exposed fabric raises
		// lighter loose fibres along convex joins, especially at the tip.
		rubber41=pos(pad*(.48+.36*compression+.23*stain)+.55*seal);
		fiber41=pos((.38+.62*overlap)*(.18+.49*tip+.33*ridge41)
			*(.68+.57*coarse)*(1.-seal));
		base+=vec3(.044,.039,.033)*fiber41*(.62+.68*grit);
		base*=1.-.39*joint41-.41*bite41;
		emboss-=.36*joint41+.105*bite41;
		base+=vec3(.046,.042,.034)*chalk*tip;
		// Worn diagonal overlap of the reinforced thumb tip.
		float join_line=along_seam-113.-.34*s;
		float tip_fold=thumb*overlap*stripe(join_line-1.33,1.12,pixel);
		float tip_binding=thumb*overlap*stripe(join_line+.91,1.03,pixel);
		base+=vec3(.084,.082,.076)*tip_binding*(.68+.71*coarse);
		ao*=1.-.33*fold-.34*tip_fold-.10*compression-.21*welt_cap;
		ao*=mix(.56,1.,smoothstep(22.,31.7,r));
		emboss+=.046*twill+.12*cord+.069*tread+.071*grit+.082*coarse;
		emboss+=.056*tip_binding-.086*tip_fold+.061*binding-.074*fold+.085*welt_cap+.062*seal*thread;
		// Some of the diffuse return survives between adjacent glove
		// panels. Keep the moving thumb-index contact fully occluded.
		ao=mix(ao,sqrt(max(.0,ao)),.56*(1.-contact));
		gloss=.057+.091*pad+.024*faded+.085*seal+.047*binding
			+.139*rubber41+.044*coarse;
		nap=pos(.36+.32*grit+.14*twill+.13*coarse+.23*binding-.33*pad);
	}else{
		// A specular return from the exposed ribs cannot pass through
		// the encircling fingers. Follow the poses rather than painting
		// a shadow onto a fixed axial band of the handle.
		if(z>41. && z<175.){
			float cover=max(covered(towards_index(mm),11.3),covered(towards_thumb(mm),12.1));
			cover=max(cover,covered(towards_pad(mm,joint_mm(2,.6,vec3(-34.8,-13.,102.)),
					joint_mm(2,.9,vec3(-31.,14.8,99.))),12.3));
			cover=max(cover,covered(towards_pad(mm,joint_mm(3,.7,vec3(-34.5,-5.,127.)),
					joint_mm(3,1.,vec3(-26.3,19.5,122.))),11.9));
			cover=max(cover,covered(towards_pad(mm,joint_mm(4,.7,vec3(-32.,-11.,153.)),
					joint_mm(4,1.,vec3(-30.9,9.3,145.5))),10.1));
			ao*=1.-.76*cover;
		}
		if(id==1){base=vec3(.061,.067,.071);gloss=.72;}
		else if(id==2){base=vec3(.009,.011,.012);gloss=.051;silt+=dust*.062;}
		else if(id==3){base=mix(vec3(.36,.176,.058),vec3(.102,.133,.11),.77*dust);gloss=.50;}
		else if(id==4){
			// flutes() raises the 24 longitudinal pads from 21.3 to
			// 22.65 mm. Wear the lands, keep the cut valleys dark.
			float ridge=smoothstep(21.34,22.54,r)*smoothstep(72.,75.,z);
			rib41=ridge*(.53+.30*stain+.31*coarse);
			base=mix(vec3(.019,.022,.023),vec3(.071,.077,.074),rib41);
			base*=.84+.33*coarse;
			gloss=.079+.070*coarse+.222*rib41;
			emboss+=.037*grit*ridge;
		}
		else if(id==5){
			float a=sin((UV.x+UV.y)*4.7);
			float b=sin((UV.x-UV.y)*4.7);
			float tooth=smoothstep(-.72,-.24,a)*smoothstep(-.72,-.24,b);
			tooth=mix(.43,tooth,1.-smoothstep(.22,.62,pixel));
			base=vec3(.032,.036,.039)*(.75+.53*tooth);
			emboss=.034*tooth*fine;
			gloss=.30+.125*(a+b)*fine;
		}
		else if(id==6){base=vec3(.015,.026,.023);gloss=.14;}
		else if(id==7){
			// The power symbol is molded into rubber, while the rating
			// on the barrel is a worn etch.
			base=z>45.?vec3(.060,.066,.065):vec3(.32,.316,.273)*(.55+.45*stain);
			gloss=.078;
		}
		else if(id==8){base=vec3(.012,.024,.029);gloss=.91;}
		else if(id==12){base=vec3(.20,.218,.218);gloss=.83;}
		if(id<=1 || id==5 || id==12){
			base=mix(base,vec3(.44,.424,.391),damage);
			gloss=mix(gloss,.81,damage);
			emboss+=.0031*lathe-.048*damage-.061*score;
			// Three machined cooling fins at z = 33, 37.15 and 41.30.
			// Match the high radius and both bevels in tools/build.gd.
			// Mask the true corner rather than bleaching the full band.
			float band41=clamp(floor((z-32.37)/4.15),0.,2.);
			float dz41=z-(33.+4.15*band41);
			float dr41=r-(37.-3.33*band41);
			float edge41=max(stripe(dz41-.56,.32,pixel),stripe(dz41-2.10,.29,pixel));
			float fin41=edge41*smoothstep(-.91,-.13,dr41);
			float shoulder41=max(stripe(z-1.74,.38,pixel),stripe(z-30.71,.41,pixel));
			float land41=max(fin41,shoulder41*smoothstep(37.,38.4,r));
			float rubbed41=smoothstep(.39,.77,.43*stain+.39*coarse+.18*nick);
			polish41=land41*(.16+.91*rubbed41);
			// Bare spots on the flutes and shoulders differ from the
			// continuous dark anodized finish between them.
			float flank41=smoothstep(38.81,39.86,r);
			float shell41=smoothstep(37.99,38.43,r)*smoothstep(17.8,19.1,z)*(1.-smoothstep(30.4,31.6,z));
			brush41=(.28+.72*rubbed41)*(.48*shell41+.74*flank41);
			base+=vec3(.045,.046,.047)*brush41;
			base+=vec3(.135,.095,.047)*score*(.42+.58*edge_mask);
			base=mix(base,vec3(.45,.435,.397),.41*polish41);
			gloss=mix(gloss,.84,.68*polish41);
			emboss+=.019*polish41-.023*land41*score;
			// The anodized housing carries a directional satin finish.
			base*=1.+.061*(nick-.5)+.114*(coarse-.5);
		}
		base*=.723+.244*stain+.165*grit+.077*lathe;
		gloss*=.67+.37*grit+.21*coarse+.055*lathe;
		emboss+=.019*grit+.011*coarse;
		if(abs(z-56.5)<11.1 && r>23.95){
			press=1.-smoothstep(6.8,7.32,rb);
			emboss+=press*.083*sin(4.02*rb)*fine;
			ao*=1.-.42*stripe(rb-6.7,.57,pixel);
		}
	}
	base=mix(base,vec3(.33,.278,.19),silt);
	// Recover a tangent gradient from the physical bump height. Screen
	// derivatives include foreshortening, displacement is in millimetres.
	vec3 a1=cross(sy,N);
	vec3 a2=cross(N,sx);
	float det=dot(sx,a1);
	vec3 grad=(dFdx(emboss)*a1+dFdy(emboss)*a2)*sign(det)/max(abs(det),.0001);
	N=normalize(N-grad*min(1.,.46/max(.0001,length(grad))));
	vec3 R=reflect(-V,N);
	
	// View-fixed lighting is only a fallback without traced returns.
	float sky=pos(.16+.77*N.y-.38*N.x-.43*N.z);
	vec3 water=vec3(.56,.851,.93);
	vec3 radiance=has_return?vec3(0.):water*(.036+.19*sky)*bounce*(.16+.84*power_level);
	// Side spill from the camera lamp. The position, beam edge and
	// attenuation exponents agree with beam_field.gdshaderinc.
	vec3 delta=vec3(-.37,.13,-.13)-VERTEX;
	float dist=max(.19,length(delta));
	vec3 to_fill=delta/dist;
	float along=dot(-to_fill,normalize(bracket85));
	float angular=dish_weight(along,dist,true);
	float incoming=video_flux*power_level*angular/pow(dist,video_exponent);
	// Spread the tail of the near-field response, without a hard cap.
	float irradiance90=.31830989*incoming;
	vec3 fill=fill_rgb*irradiance90*inversesqrt(1.+.050*irradiance90*irradiance90);
	float lit_side=pos(dot(N,to_fill));
	float visibility90=1.;
	if(incoming>0. && close_lens.x>0. && lit_side>.0){
		visibility90=near_visibility(normalize(NORMAL),to_fill,dist);
	}
	fill*=visibility90;
	float exponent=mix(9.,52.,pos(gloss));
	// A dark anodic film, the exposed aluminium beneath it, and
	// the hydrated glove do not share a specular lobe. The maps are
	// physical inputs to both direct reflection and the chamber probe.
	float exposed90=0.;
	if(id<2 || id==5 || id==12){
		exposed90=pos(.93*damage+.42*polish41+.155*brush41);
		if(id==12)exposed90=max(.55,exposed90);
	}
	vec3 al90=vec3(.76,.745,.705);
	float rubber90=pos(rubber41+.69*rib41);
	float wet_f0=textile?mix(.0038,.0087,rubber90):mix(.0055,.0175,gloss);
	vec3 spec90=mix(vec3(wet_f0),al90,exposed90);
	float rough90=textile?mix(.805,.53,rubber90):mix(.77,.31,gloss);
	rough90=mix(rough90,.332,exposed90);
	float alpha90=rough90*rough90;
	// Integrate across the finite source disc and the normal footprint.
	vec3 nx90=dFdx(N);
	vec3 ny90=dFdy(N);
	float var90=min(.058,.079*(dot(nx90,nx90)+dot(ny90,ny90)));
	float a290=clamp(alpha90*alpha90+var90+.25*.034*.034/(dist*dist),.012,.76);
	float nv90=max(.036,dot(N,V));
	vec3 h90=normalize(to_fill+V);
	float nh90=pos(dot(N,h90));
	float vh90=pos(dot(V,h90));
	float d90=1.+(a290-1.)*nh90*nh90;
	float g90=lit_side*sqrt(nv90*nv90*(1.-a290)+a290)+nv90*sqrt(lit_side*lit_side*(1.-a290)+a290);
	vec3 f90=spec90+(1.-spec90)*pow(1.-vh90,5.);
	vec3 ggx90=f90*a290*lit_side/(d90*d90*max(.0001,2.*g90));
	// Diffuse fabric under water. With less air between the fibres
	// the white surface scatter is weak and more light enters the yarn.
	float soaked90=textile?mix(.54,.33,rubber90):mix(.74,.92,exposed90);
	base*=soaked90*(1.-exposed90)*(1.-spec90);
	// Oren-Nayar rough diffuse return, with the grazing term bounded
	// at the projected radius of the fill lamp.
	float sigma90=textile?mix(.64,.37,rubber90):.29;
	float s90=sigma90*sigma90;
	float back90=max(0.,dot(to_fill,V)-lit_side*nv90);
	float cloth90=1.-.5*s90/(s90+.33)+.45*s90/(s90+.09)*back90/max(.14,max(nv90,lit_side));
	radiance+=fill*(lit_side*cloth90);
	// The large head shadows the narrow handle from the returning light.
	float behind=max(0.,z-25.);
	float reach=1.+behind*.38;
	float visible=mix(1.,smoothstep(38.-reach,38.+reach,r),smoothstep(25.,36.,z));
	vec3 wall=return_light*mix(.23,1.,visible);
	float facing=pos(dot(N,return_axis));
	vec3 reflection=vec3(.0);
	if(has_return){
		// The metal bezel partly shields the glove. The actual off-camera
		// chamber supplies the incident light on both the cuff and barrel.
		radiance+=diffuse_return(N)*mix(.48,1.,visible);
		reflection=metallic_return(R,clamp(1.17-sqrt(sqrt(a290)),.14,.90));
	}else{
		radiance+=wall*(.092+.48*facing);
	}
	// The metal sees the sun through the pool even with the LED off.
	// Use the rock shadow depth and the same moving focusing field.
	vec3 daylight63=vec3(0.);
	if(ambient63>.0 && spring_ready){
		vec3 world63=(INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz;
		vec3 wn63=normalize(mat3(INV_VIEW_MATRIX)*N);
		vec3 wr63=normalize(mat3(INV_VIEW_MATRIX)*R);
		vec3 skyDir63=normalize(vec3(-.34,1.,-.86));
		float depth63=max(.0,-world63.y);
		vec2 entry63=world63.xz+world63.y*vec2(.34,.86);
		vec2 dist63=(entry63-vec2(1.16,1.68))*vec2(.39,.285);
		float gap63=exp(-dot(dist63,dist63));
		vec3 hemi63=vec3(.062,.104,.119)*exp(-vec3(.303,.145,.099)*depth63);
		float skyMask63=spring_visibility(world63,vec3(0.,1.,0.));
		vec3 shaft63=pool_light(world63,wn63,wn63);
		vec3 skylight63=hemi63*(.24+.76*gap63)*(.32+.68*skyMask63);
		daylight63=ambient63*(.54+.46*visible)*(shaft63+skylight63*(.62+.38*wn63.y));
		radiance+=daylight63;
		// The wide window and the focused beam subtend different angles.
		vec3 spec63=ambient63*(skylight63*smoothstep(.22,.91,wr63.y)
		            +shaft63*glint(skyDir63,wr63,exponent*.66));
		reflection+=spec63;
	}
	// Direct microfacet response uses the same pupil visibility
	// as the diffuse term. Only the secondary rays sample the probe.
	vec3 c=base*radiance+fill*ggx90;
	float grazing90=pow(1.-nv90,5.);
	vec3 reflected90=spec90+(max(vec3(1.-rough90),spec90)-spec90)*grazing90;
	if(has_return || ambient63>0.){
		c+=reflection*reflected90*mix(.46,1.,visible);
	}
	if(!has_return){
		c+=reflected90*glint(return_axis,R,.54*exponent)*wall;
	}
	if(textile){
		// Single fibre layer, backed by rubber where the nap wears
		// through. The hem and thread can scatter at glancing angles.
		float nap90=nap*(.38+.62*fiber41)*(1.-.81*rubber90);
		float sheen90=.005+.048*pow(1.-nv90,2.35);
		c+=nap90*sheen90*radiance*(.58+.81*stain);
	}else if(id==6){
		// Dark switch gasket and a short recessed translucent indicator.
		// Estimate the coverage of the two ends in the same units as mm.
		float window=stripe(button.x-.86,1.47,pixel)*smoothstep(6.,7.5,button.y);
		float emitter=window*(.62+.31*stain+.07*coarse);
		c+=vec3(.022,.166,.084)*power_level*emitter;
	}else if(id==8){
		c+=vec3(.61,1.,1.)*power_level*2.;
	}
	ALBEDO=max(vec3(0.),c*ao);
}
