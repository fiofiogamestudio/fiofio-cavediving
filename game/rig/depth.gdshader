shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;
#include "res://rig/pose.gdshaderinc"

uniform float depth_center;
void fragment(){
	// Rebase on the grip to keep sub-mm spacing in the linear target.
	// A separate validity channel distinguishes the empty background.
	ALBEDO=vec3(.375-depth_center-VERTEX.z,1.,0.);
}