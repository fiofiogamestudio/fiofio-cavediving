uniform mat3 wrist_bend=mat3(1.);
uniform vec3 grasp=vec3(0.);
varying vec3 mm;
varying float compression;
varying float contact;

// The same pose drives the sewn panels and the shadows they cast on
// the grip. Coordinates follow the control points of panel() in build.gd.
// Return roll (radians) and axial travel (mm) at a point on a digit.
vec2 finger_pose(int digit,float t){
	float pad=smoothstep(.31,.91,t);
	float load=grasp.x-.36;
	float point=smoothstep(-.52,.78,grasp.y)-.335;
	if(digit==1){
		return pad*vec2(-.04-.147*load+.264*point,1.2-7.9*point-1.2*grasp.z);
	}
	if(digit==2){
		return pad*vec2(.082-.079*load-.039*point,-1.35*point-.52*grasp.z);
	}
	if(digit==3){
		return pad*vec2(-.016-.209*load-.073*point,.43*grasp.z-.94*load);
	}
	if(digit==4){
		return pad*vec2(-.119-.359*load-.131*point-.035*grasp.z,2.7*point+1.39*grasp.z-2.26*load);
	}
	// Unfold at the saddle first. The last phalanx folds back over the
	// index as the thumb advances, leaving the second fingertip free.
	float distal=smoothstep(.57,.99,t);
	return pad*vec2(-.132+.14*point-.024*load,-10.5-12.5*point+3.25*load)
		 + distal*vec2(.105+.105*point,-3.2-6.*point);
}
mat2 roll_pad(float a){
	return mat2(vec2(cos(a),sin(a)),vec2(-sin(a),cos(a)));
}
vec3 joint_mm(int digit,float t,vec3 rest){
	vec2 pose=finger_pose(digit,t);
	return vec3(roll_pad(pose.x)*rest.xy,rest.z+pose.y);
}
// From a surface point to the closest point on the swept pad centreline.
vec3 towards_pad(vec3 p,vec3 a,vec3 b){
	vec3 ab=b-a;
	return a-p+ab*clamp(dot(p-a,ab)/max(.01,dot(ab,ab)),0.,1.);
}
float covered(vec3 delta,float radius){
	return 1.-smoothstep(radius-.5,radius+13.,length(delta));
}
vec3 towards_thumb(vec3 p){
	return towards_pad(p,joint_mm(5,.651,vec3(-33.,35.5,98.)),
			joint_mm(5,.930,vec3(-44.8,19.4,90.)));
}
vec3 towards_index(vec3 p){
	return towards_pad(p,joint_mm(1,.6,vec3(-32.8,-13.,76.)),
			joint_mm(1,.9,vec3(-32.,9.,73.)));
}
void vertex(){
	mm = VERTEX * 1000.;
	compression=0.;
	contact=0.;
	int digit=int(round(COLOR.r*8.));
	if(digit==6){
		// Rotate beyond the heel of the hand. Blend the two rigid
		// sections over the compressible neoprene of the wrist.
		vec3 heel=vec3(.048,-.004,.190);
		float cuff=smoothstep(.159,.232,VERTEX.z);
		vec3 turn=wrist_bend*(VERTEX-heel);
		VERTEX=mix(VERTEX,heel+turn,cuff);
		NORMAL=normalize(mix(NORMAL,wrist_bend*NORMAL,cuff));
		compression=max(0.,dot(NORMAL,wrist_bend[2]))*4.*cuff*(1.-cuff);
	}else if(digit>0 && digit<=5){
		// Roll the pads around the barrel. A pointing gesture uncurls the
		// index while the ring finger and little finger take the weight.
		// All terms come from the replayable hold, seek and breathing values.
		float t=COLOR.g;
		float pad=smoothstep(.31,.91,t);
		float load=grasp.x-.36;
		vec2 pose=finger_pose(digit,t);
		mat2 twist=roll_pad(pose.x);
		VERTEX.z+=.001*pose.y;
		float radius=length(VERTEX.xy);
		float outside=smoothstep(.022,.041,radius);
		float squeeze=digit==5?.012:.048;
		VERTEX.xy=twist*VERTEX.xy*(1.-pad*outside*squeeze*load);
		if(digit==1){
			// Index pad rides onto the wider switch collar as it slides
			// forward. Blend the two diameters over the rubber fillet.
			float shell=mix(.02415,.02235,smoothstep(.067,.073,VERTEX.z));
			vec2 key=vec2(dot(VERTEX.xy,vec2(-.58233065,-.81295204)),.0565-VERTEX.z);
			shell+=.0029*(1.-smoothstep(.009,.012,length(key)));
			float radial=length(VERTEX.xy);
			VERTEX.xy*=max(1.,shell/max(.001,radial));
		}
		NORMAL.xy=twist*NORMAL.xy;
		compression=pad*grasp.x;
		if(digit==1 || digit==2 || digit==5){
			vec3 p=VERTEX*1000.;
			vec3 d=digit==5?towards_index(p):towards_thumb(p);
			float faced=smoothstep(-.45,.92,dot(NORMAL,d)/max(.01,length(d)));
			contact=covered(d,digit==5?10.6:12.1)*faced;
		}
	}
}

