extends Camera3D
var rt=preload("res://radiance.gd").new()

func _exit_tree():
	rt.close()

var lamp := preload("res://rig/torch.gd").new()
var lights: Array[SpotLight3D]=[]
var lens := ShaderMaterial.new()
var action_camera:bool=(OS.get_cmdline_user_args().has("action-cam") or OS.get_cmdline_user_args().has("ultra")) and not OS.get_cmdline_user_args().has("standard-cam")
var water := ShaderMaterial.new()
var flecks := ShaderMaterial.new()
var bubbles := ShaderMaterial.new()
var pool := []
var ring := 0
var delay := 0.
var gain := 1.
# Native SpotLight3D only accepts a unit-gain projector. Keep
# peak and normalized profile paired when changing lamp modes.
const FLOOD_PEAK85=1.72
var wide85:ImageTexture
var spill85:ImageTexture
var bracket85:=Vector3(.09,-.11,-1.)
var duration74:float = 1./60.
var arm := Vector3.ZERO
var arm_speed := Vector3.ZERO
var housing := Vector3.ZERO
var near_glass := 0.
var rng:=RandomNumberGenerator.new()
var last_eye=Transform3D.IDENTITY
var last_time=-1.
var last_septa=-1
var high_sampling:bool=false
var last_window:=Basis.IDENTITY
var last_port:=Vector3.ZERO
var rebound=OmniLight3D.new()
var fill=0.
var anchor=Vector3.ZERO
var beam_depth=Image.create(9,9,false,Image.FORMAT_RF)
var occlusion:ImageTexture
var reflected=0.
var bloom_color=Color(1.,1.,1.)
var can_render=false
var calibrated=false
var camera_meter

# The reflector sees overhangs from a different position to the camera.
# A compact depth map here is sufficient for the volume and tiny particles.
# Direct surface shadows use Godot's higher resolution light-space maps.
func window_basis(axis:Vector3)->Basis:
	# Same rigid mounting as the visible lamp mesh, including wrist roll.
	if calibrated:return lamp.basis*Basis.looking_at((lamp.AIM-lamp.LENS).normalized())
	return Basis.looking_at(axis)

func footprint(start:Vector3,axis:Vector3):
	var frame=window_basis(axis)
	var from=to_global(start)
	var direction=global_basis*frame
	var world=get_world_3d().direct_space_state
	var rq=PhysicsRayQueryParameters3D.create(from,from+global_basis*axis*15.)
	rq.exclude=[get_parent().body.get_rid()]
	var weighted=0.
	var energy=0.
	var upward=0.
	for i in 9:
		for j in 9:
			var offset=Vector2(j-4.,i-4.)*.080
			var ray=direction*Vector3(offset.x,offset.y,-1.)
			rq.to=from+ray*15.
			var hit=world.intersect_ray(rq)
			var falloff=exp(-offset.length_squared()*38.)
			weighted+=falloff
			var depth=15.
			if hit:
				depth=-direction.z.dot(hit.position-from)
				var incident=clampf(-hit.normal.dot(ray.normalized()),0.,1.)
				var flux=falloff*(.24+.76*incident)/(.75+depth*depth)
				energy+=flux
				upward+=flux*maxf(0.,hit.normal.y)
			beam_depth.set_pixel(j,i,Color(depth,0.,0.))
	occlusion.update(beam_depth)
	for m in [water,flecks,get_parent().cave.air]:m.set_shader_parameter("beam_frame",frame.transposed())
	return Vector2(energy/weighted,upward/maxf(energy,.00001))

# The same simulated angular bins drive the projector and water. Stored
# sRGB is expanded to linear values on the GPU and in the DXR worker.
# Precompute the ratio of the desired spill to the larger native cone.
# SpotLight3D projects one plane at all distances, so this approximates
# the finite pupil at 0.6 m. DXR evaluates width per actual receiver.
func diffuser_profile(video:bool,angle:float,wide:bool=false) -> ImageTexture:
	var rim=.32557 if video else .46947
	var shape=.72 if video else .79
	var spread=.087 if video else .106
	var pupil=(.034 if video else .0325)*rim/.6
	var width=sqrt(spread*spread+1.25*pupil*pupil*(1.-rim*rim))
	var scale=1./(1.-rim)
	var native=cos(deg_to_rad(angle))
	var slope=tan(deg_to_rad(angle))
	var area=width*width*scale*scale*(1.+shape)/shape
	var n=256
	var img=Image.create(n,n,false,Image.FORMAT_RGBA8)
	for y in (n >> 1):
		for x in (n >> 1):
			var uv=Vector2(x+.5,y+.5)*(2./n)-Vector2.ONE
			var c=1./sqrt(1.+uv.length_squared()*slope*slope)
			var u=c-rim
			var s=clampf(.5+.5*u/width,0.,1.)
			var folded=maxf(0.,u-width)+width*s*s*s*(2.-s)
			var target=(1.-pow(maxf(.00001,1.-folded*scale),1./shape))/(1.+.1*area)
			if wide:
				var edge85=minf(.67,1.-c)
				var gain85=.79*(.62+1.401762*pow(c,10))+.21+400.*(pow(edge85,8)-.00021303905334)
				target*=gain85/FLOOD_PEAK85
			var reference=1.-pow(clampf((1.-c)/(1.-native),.0001,1.),1./shape)
			var value=clampf(target/maxf(reference,1e-7),0.,1.)
			var rgb=Color(value,value,value).linear_to_srgb()
			img.set_pixel(x,y,rgb)
			img.set_pixel(n-1-x,y,rgb)
			img.set_pixel(x,n-1-y,rgb)
			img.set_pixel(n-1-x,n-1-y,rgb)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

func reflector(file:String):
	var rgba=FileAccess.get_file_as_bytes("res://"+file)
	var img=Image.create_from_data(256,256,false,Image.FORMAT_RGBA8,rgba)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

# Shared by the water and the transparent grains. Read once, in Z slices.
func suspension_volume(path:String) -> ImageTexture3D:
	const SIDE := 128
	var data := FileAccess.open(path,FileAccess.READ)
	if not data or data.get_length()!=SIDE*SIDE*SIDE*2:
		push_error("Invalid water density field. Check "+path)
		return null
	var slices: Array[Image]=[]
	for z in SIDE:
		slices.append(Image.create_from_data(SIDE,SIDE,false,Image.FORMAT_RG8,data.get_buffer(SIDE*SIDE*2)))
	var volume := ImageTexture3D.new()
	if volume.create(Image.FORMAT_RG8,SIDE,SIDE,SIDE,false,slices)!=OK:
		push_error("Could not upload the suspension volume.")
		return null
	return volume

func _ready():
	calibrated=get_parent().volume_optics
	rng.seed=42371
	current=true
	fov=83. if action_camera else 74.
	near=.028
	far=38.
	environment=Environment.new()
	environment.background_mode=Environment.BG_COLOR
	environment.background_color=Color("02100f")
	environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color=Color("7db9af")
	environment.ambient_light_energy=.155
	environment.tonemap_mode=Environment.TONE_MAPPER_ACES
	environment.tonemap_white=5.
	environment.ssao_enabled=true
	environment.ssil_enabled=true
	environment.ssil_radius=1.28
	environment.ssil_intensity=.71
	environment.ssil_normal_rejection=1.18
	environment.ssil_sharpness=.67
	environment.ssao_intensity=1.18
	environment.ssao_radius=.51
	environment.ssao_light_affect=.67
	environment.glow_enabled=true
	environment.glow_intensity=.30
	environment.glow_bloom=.016
	environment.glow_hdr_threshold=1.15
	environment.glow_blend_mode=Environment.GLOW_BLEND_MODE_ADDITIVE
	add_child(lamp)
	bubbles.shader=preload("res://bubble.gdshader")
	bubbles.set_shader_parameter("volume_optics",calibrated)
	for i in 3:
		var light=SpotLight3D.new()
		light.light_color=[Color("fff5ea"),Color("fff3e7"),Color("e1edff")][i]
		light.spot_range=[21.,14.,12.][i]
		light.spot_angle=[19.5,71.,79.][i]
		if i>0:
			light.light_projector=diffuser_profile(i==2,light.spot_angle)
			if calibrated and i==1:
				spill85=light.light_projector
				wide85=diffuser_profile(false,light.spot_angle,true)
		light.spot_angle_attenuation=[.34,.79,.72][i]
		light.spot_attenuation=[1.62,1.42,1.19][i]
		light.shadow_enabled=true
		if i==0:
			var profile=reflector("spread.bin" if calibrated else "beam.bin")
			light.light_projector=profile
			var receivers=[water,flecks,get_parent().cave.rock,get_parent().cave.air]
			for m in receivers:m.set_shader_parameter("profile",profile)
			if calibrated:
				var layers:Array[Image]=[]
				var data=FileAccess.open("res://column.bin",FileAccess.READ)
				if not data or data.get_length()!=8*262144:
					push_error("Invalid column.bin")
					return
				for z in 8:
					var plate=Image.create_from_data(256,256,false,Image.FORMAT_RGBA8,data.get_buffer(262144))
					plate.generate_mipmaps()
					layers.append(plate)
				var distribution=Texture2DArray.new()
				if distribution.create_from_images(layers)!=OK:
					push_error("Could not upload scattering layers")
					return
				for m in receivers:m.set_shader_parameter("lamp_column",distribution)
				var near_data=FileAccess.open("res://port.bin",FileAccess.READ)
				if not near_data or near_data.get_length()!=7*262144:
					push_error("Invalid port.bin")
					return
				var near_layers:Array[Image]=[]
				for z in 7:
					var near_plane=Image.create_from_data(256,256,false,Image.FORMAT_RGBA8,near_data.get_buffer(262144))
					near_plane.generate_mipmaps()
					near_layers.append(near_plane)
				var aperture=Texture2DArray.new()
				if aperture.create_from_images(near_layers)!=OK:
					push_error("Could not upload near field")
					return
				for m in [water,flecks,get_parent().cave.air]:m.set_shader_parameter("lamp_port",aperture)
				bubbles.set_shader_parameter("lamp_column",distribution)
				bubbles.set_shader_parameter("lamp_port",aperture)

		light.shadow_bias=.041
		light.shadow_normal_bias=.41
		light.shadow_blur=[1.36,1.93,1.69][i]
		light.light_size=[.011,.018,.035][i]
		add_child(light)
		lights.append(light)
	# Diffuse return from the first wall intersected by the lamp.
	rebound.light_color=Color("ffe4c5")
	rebound.omni_attenuation=1.17
	rebound.light_specular=0.
	rebound.omni_range=2.55
	rebound.light_energy=0.
	rebound.shadow_enabled=true
	rebound.shadow_bias=.04
	rebound.shadow_normal_bias=.39
	rebound.shadow_blur=2.35
	rebound.light_size=.071
	add_child(rebound)
	var post=MeshInstance3D.new()
	var quad=QuadMesh.new()
	quad.size=Vector2(2,2)
	post.mesh=quad
	water.shader=preload("res://water.gdshader")
	water.set_shader_parameter("rig_visible",lamp.show_rig)
	water.render_priority=-127
	post.material_override=water
	post.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	post.extra_cull_margin=800.
	add_child(post)
	var fx=CanvasLayer.new()
	fx.layer=2
	add_child(fx)
	var layer=ColorRect.new()
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.mouse_filter=Control.MOUSE_FILTER_IGNORE
	lens.shader=preload("res://lens.gdshader")
	layer.material=lens
	fx.add_child(layer)
	for m in [water,lens,get_parent().cave.rock,get_parent().cave.air]:m.set_shader_parameter("volume_optics",calibrated)
	var swarm=MultiMeshInstance3D.new()
	var mm=MultiMesh.new()
	mm.transform_format=MultiMesh.TRANSFORM_3D
	mm.use_custom_data=true
	mm.mesh=QuadMesh.new()
	mm.instance_count=39120 if calibrated else 18200
	var grains:=RandomNumberGenerator.new()
	grains.seed=872466
	for i in mm.instance_count:
		# Keep the air and the main grain population on the original stream.
		if i>=18200:
			mm.set_instance_transform(i,Transform3D(Basis.IDENTITY,Vector3(grains.randf(),grains.randf(),grains.randf())*4.8))
			mm.set_instance_custom_data(i,Color(grains.randf(),grains.randf(),.76,0.))
			continue
		mm.set_instance_transform(i,Transform3D(Basis.IDENTITY,Vector3(rng.randf(),rng.randf(),rng.randf())*10.))
		mm.set_instance_custom_data(i,Color(rng.randf(),rng.randf(),float(i>=9200)))
	swarm.multimesh=mm
	flecks.shader=preload("res://motes.gdshader")
	flecks.set_shader_parameter("volume_optics",calibrated)
	can_render=DisplayServer.get_name()!="headless"
	if calibrated and can_render and RenderingServer.get_rendering_device() and not get_parent().args.has("fixed-meter"):
		camera_meter=preload("res://meter.gd").new()
		compositor=Compositor.new()
		compositor.compositor_effects=[camera_meter]
		# The active HDR sensor integrates port scatter before the display transform.
		# Keep the environment glow only when this compositor is absent.
		environment.glow_enabled=false
		lens.set_shader_parameter("linear_sensor",true)
		water.set_shader_parameter("linear_sensor",true)
		get_parent().cave.air.set_shader_parameter("linear_sensor",true)
	beam_depth.fill(Color(15.,0.,0.))
	occlusion=ImageTexture.create_from_image(beam_depth)
	var suspension := suspension_volume("res://flow.bin" if calibrated else "res://suspension.bin")
	var fines := suspension_volume("res://floc.bin") if calibrated else suspension
	for m in [water,flecks,get_parent().cave.air]:
		m.set_shader_parameter("floc",fines)
	for m in [water,flecks,get_parent().cave.air]:
		m.set_shader_parameter("suspension",suspension)
		m.set_shader_parameter("coverage",occlusion)
		m.set_shader_parameter("beam_frame",Basis.IDENTITY)
	swarm.material_override=flecks
	swarm.extra_cull_margin=800.
	swarm.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	get_parent().add_child(swarm)
	bubbles.render_priority=3
	first75.resize(160)
	second75.resize(160)
	audit75=get_parent().args.has("audit-pools")
	for i in 136:
		var item=MeshInstance3D.new()
		item.mesh=QuadMesh.new()
		item.material_override=bubbles
		item.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		item.visible=false
		get_parent().add_child(item)
		pool.append({"item":item,"life":0.,"vel":Vector3.ZERO,"size":0.})

var shoulder_lag=Vector2.ZERO
var recovery=0.
var tuck=0.
var pronation:=0.
var mount_blend:=1.

# Aiming already follows the next rock patch with a lagged forearm. Keep
# a second, short inertial frame for the head camera's own angular impulses.
# Both are in world rotation space. Never integrate wrapped yaw angles.
var supported36:=Quaternion.IDENTITY
var deviation36:=Quaternion.IDENTITY
var wrist_valid36:=false
var preserve_take36:=OS.get_cmdline_user_args().has("matched-motion") and not OS.get_cmdline_user_args().has("wrist-inertia")

func counterturn36(dt:float,swimmer,wide:bool,aiming:bool)->Basis:
	var head:=global_basis.orthonormalized().get_rotation_quaternion()
	if not wrist_valid36 or dt<=0. or dt>.08 or absf(supported36.dot(head))<.943:
		supported36=head
		deviation36=Quaternion.IDENTITY
		wrist_valid36=true
		return Basis.IDENTITY
	# The support frame is approximately fixed during a brief nod; it
	# catches up during a deliberate turn. Bound the residual on abrupt
	# turns and hand aiming. Leave all explicit targets and pan inputs intact.
	var free:bool=wide and swimmer.guided and swimmer.state=="live" and not swimmer.surveying and not swimmer.looking and not aiming and swimmer.mode!=2
	if free:
		supported36=supported36.slerp(head,1.-exp(-dt/.123)).normalized()
		var local_delta:Quaternion=(head.inverse()*supported36).normalized()
		if local_delta.w<0.:local_delta=-local_delta
		var swing:float=2.*atan2(Vector3(local_delta.x,local_delta.y,local_delta.z).length(),local_delta.w)
		var cap:=.069
		var weight:float=cap*tanh(.60*swing/cap)/swing if swing>.00001 else .60
		deviation36=Quaternion.IDENTITY.slerp(local_delta,weight).normalized()
	else:
		# Let the held offset disappear before yielding to a manual command.
		# Keep following the head during the transition, including re-entry.
		deviation36=deviation36.slerp(Quaternion.IDENTITY,1.-exp(-dt*24.)).normalized()
		supported36=head*deviation36
		if deviation36.w>.99999994:
			deviation36=Quaternion.IDENTITY
			supported36=head
			return Basis.IDENTITY
	return Basis(deviation36)

func reset_arm():
	wrist_valid36=false
	shoulder_lag=Vector2.ZERO
	recovery=0.
	tuck=0.
	pronation=0.
	mount_blend=1. if not is_inside_tree() or get_parent().film else 0.
	arm=Vector3.ZERO
	arm_speed=Vector3.ZERO
	housing=Vector3.ZERO
	near_glass=0.
	last_time=-1.
	fill=0.
	reflected=0.
	gain=1.
	clear_air75()

func clear_air75():
	time75=-1.
	delay=0.
	impulses75.clear()
	for b in pool:
		b.life=0.
		b.item.hide()

func aim(dt:float,time:float,phase:float,stroke:float,effort:float,pan:Vector2,scan:Vector2,reach:float,pov:=false,wide:=true,aiming:=false):
	# Pivot is behind the lens at the knuckles. Don't rotate the lamp around the camera.
	var breathing=sin(TAU*phase-1.1)
	var delay_angle=pan.limit_length(1.9)*.126
	var desired=Vector3(scan.y-.019-delay_angle.y,scan.x+.07-delay_angle.x,-.064)
	desired+=Vector3(.014*breathing+.009*effort*sin(stroke),.017*cos(time*.91),.063*sin(stroke*.47))
	var omega=8.25
	arm_speed+=dt*((desired-arm)*omega*omega-1.8*omega*arm_speed)
	arm+=dt*arm_speed
	if not pov:near_glass=lerpf(near_glass,smoothstep(0.,.42,.84-reach),1.-exp(-dt*10.))
	housing=Vector3(.012*cos(time*1.1),.017*breathing-.013*effort*cos(stroke),.012*sin(time*1.94))
	# Shoulder dips on the glide and lifts when the wrist scans.
	var relax=(.52+.48*sin(.91*time+cos(time*.316)))*effort
	housing+=Vector3(.023*relax,-.093*relax+.027*arm.x,-.009*relax)
	if not pov:housing+=near_glass*Vector3(-.076,-.012,.174)
	var pivot=Vector3(.32,-.24,-.17)
	lamp.rotation=arm
	if not pov:
		wrist_valid36=false
		lamp.position=housing+pivot-lamp.basis*pivot
		return
	# Integrate the angular separation of the shoulders and head. The diver
	# keeps the housing lower when coasting and reaches forward to point.
	var follow=1.-exp(-dt/.48)
	shoulder_lag=shoulder_lag.lerp(pan*.48,follow).limit_length(.34)
	var torso=Basis.from_euler(Vector3(-shoulder_lag.y,-shoulder_lag.x,-rotation.z*.61))
	var swimmer=get_parent()
	var reach_out=smoothstep(.055,.36,scan.length())
	var relax_hand=smoothstep(.16,.59,effort)*(.56+.44*swimmer.drift(time*.338+3.3))
	recovery=lerpf(recovery,(1. if aiming else reach_out)-.79*relax_hand,1.-exp(-dt*2.8))
	var offset=Vector3(.067*swimmer.drift(time*.44+18.3),.071*swimmer.drift(time*.355+31.1),.074*swimmer.drift(time*.394+6.72))
	offset+=Vector3(-.027,.034,-.063)*recovery
	offset.y-=.022+.024*relax_hand
	offset.y+=.069*arm.x
	offset.x-=.082*arm.y
	# Carry the light below the camera between inspections. A relaxed
	# elbow lowers and retracts the emitter, independently of its aim.
	var low=0.
	if wide and swimmer.guided and not swimmer.surveying and not aiming and not swimmer.looking and swimmer.mode!=2:
		var age=time-swimmer.selected_at
		var reaching=smoothstep(.08,.89,age)*(1.-smoothstep(2.76,4.23,age))
		low=clampf(.66+.29*swimmer.drift(time*.309+9.3)-.71*reaching,0.,1.)
	tuck=lerpf(tuck,low,1.-exp(-dt*(2.18 if low>tuck else 3.42)))
	offset+=Vector3(.068,-.118,.042)*tuck
	# C switches the camera instantly. The diver still needs time to
	# lower the arm and settle the weight of the housing in the palm.
	mount_blend=move_toward(mount_blend,1. if wide else 0.,dt*1.75)
	var mounted=smoothstep(0.,1.,mount_blend)
	if mounted>0.:
		# Let the wrist sweep a short arc about the elbow. Limit this
		# movement before testing the actual port against the shell.
		var arc=Vector3(-.046*arm.y+.018*breathing,.059*arm.x-.014*effort*sin(stroke-.68),.027*tuck-.023*recovery)
		offset+=arc.limit_length(.046)*mounted
	var grip=pivot+housing
	var shifted=torso*(grip+offset)
	grip=grip.lerp(shifted,lerpf(.46,1.,mounted))
	# Test the proposed emitter position, including all three rotations. Pull
	# back immediately near a wall and extend slowly when the lens is clear.

	# Rotate the housing about the palm. The elbow accepts only part of
	# this motion. The exact port position is tested after both rotations.
	if not preserve_take36:
		var correction36:=counterturn36(dt,swimmer,wide,aiming)
		if correction36!=Basis.IDENTITY:
			lamp.basis=correction36*lamp.basis
			grip+=((correction36*grip-grip)*.46).limit_length(.015)
	var predicted=grip+lamp.basis*(lamp.LENS-pivot)
	var distance=predicted.length()
	var hit=swimmer.ray(global_position,global_basis*predicted.normalized(),distance+.26)
	var allowed=1.
	if hit:
		var gap=global_position.distance_to(hit.position)
		allowed=clampf((gap-.081)/distance,0.,1.)
		allowed=minf(allowed,1.-.36*smoothstep(0.,.36,distance+.26-gap))
	near_glass=maxf(1.-allowed,near_glass*exp(-dt*4.4))
	# Roll the hand around the optical axis, rather than rotating the spot
	# away from the inspected patch. The housing, cookie and occlusion all
	# inherit this basis. Replay records that same transform per frame.
	if mounted>0.:
		# Forearm rotation follows wrist deviation, then unwinds as the
		# elbow drops. The free hand turns slightly on each fin impulse.
		var torque=.64*arm.y-.32*arm.x-.246*recovery+.235*tuck
		torque+=.185*swimmer.drift(.29*time+29.77)+.074*breathing
		torque+=effort*(.073*sin(stroke-.81)+.043*sin(stroke*1.74))
		torque+=.30*shoulder_lag.x+.108*arm_speed.y
		var goal_roll=.77*tanh(torque/.77)
		pronation=lerpf(pronation,goal_roll,1.-exp(-dt*3.61))
		var axis=lamp.basis*(lamp.AIM-lamp.LENS).normalized()
		lamp.basis=Basis(axis.normalized(),pronation*mounted)*lamp.basis
	else:
		pronation=0.
	lamp.position=predicted*(1.-near_glass)-lamp.basis*lamp.LENS

# Meter only the broad lobes here. The emitter geometry is the one used by
# dish_weight in finite-light shading, evaluated at the actual receiver.
# The old angular weights integrate to .30 and .40 in d(cos theta). A dish
# integrates to (1-rim)/(1+shape). Keep the calibrated meter units by
# changing only its directional response, not the total exposure per lamp.
static func meter_dish100(c:float,dist:float,video:bool) -> float:
	var rim=.32557 if video else .46947
	var shape=.72 if video else .79
	var spread=.087 if video else .106
	var radius=.034 if video else .0325
	var pupil=radius*rim/maxf(.19,dist)
	var width=sqrt(spread*spread+1.25*pupil*pupil*(1.-rim*rim))
	var x=c-rim
	if x<=-width:return 0.
	var t=clampf(.5+.5*x/width,0.,1.)
	var h=maxf(0.,x-width)+width*t*t*t*(2.-t)
	var inv=1./(1.-rim)
	var lobe=1.-pow(maxf(.00001,1.-h*inv),1./shape)
	var area=width*width*inv*inv*(1.+shape)/shape
	return lobe/(1.+.1*area)*(.40 if video else .30)*(1.+shape)*inv

static func meter_hand100(c:float,dist:float,narrow:bool) -> float:
	var spill=meter_dish100(c,dist,false)
	if c<=0.:return 0.
	if not narrow:
		# Same unit-flux shoulder as the wide projector and ray tracer.
		var edge=minf(.67,1.-c)
		var wide=.79*(.62+1.401762*pow(c,10))+.21+400.*(pow(edge,8)-.00021303905334)
		return spill*wide
	# Integrating the linear RGB column planes in solid angle gives
	# 71.4 to 71.7% of the hand light in the core, the rest in the spill.
	# Fit its first angular moment in 1-cos(theta). Filter across the
	# coarse 5x4 metering grid to avoid a single ray driving exposure.
	var ahead=c*dist
	var near100=clampf((1./maxf(.15,ahead)-1./1.4)/(1./.15-1./1.4),0.,1.)
	var far100=clampf((ahead-1.4)/10.6,0.,1.)
	var moment=.0163+.0254*near100+.0059*far100+.034
	var core=.30*exp((c-1.)/moment)/moment
	return lerpf(spill,core,.716)

# Meter the image as well as the hand light. Twenty evenly spread rays
# approximate the solid angle covered by nearby surfaces. A diver pointing
# the light down a tunnel may still have a brightly lit ceiling overhead.
func frame_meter(start:Vector3,axis:Vector3,mode:int) -> float:
	var world=get_world_3d().direct_space_state
	var query=PhysicsRayQueryParameters3D.create(global_position,global_position-10.*global_basis.z)
	query.exclude=[get_parent().body.get_rid()]
	var scale=tan(deg_to_rad(fov*.5))
	var video=Vector3(-.37,.13,-.13)
	var fill_axis=bracket85.normalized()
	var flux=0.
	var samples=0.
	for j in 4:
		for i in 5:
			var u=(i-1.965+.21*sin(j*11.+i*4.))*.365
			var v=(j-1.53+.14*cos(j*7.+i*6.))*.434
			var ray=Vector3(u*scale*1.77778,v*scale,-1.).normalized()
			var weight=1.-.25*(u*u+v*v)
			samples+=weight
			query.to=global_position+global_basis*ray*9.
			var hit=world.intersect_ray(query)
			if not hit:continue
			var point=to_local(hit.position)
			var normal=global_basis.transposed()*hit.normal
			var incident=point-start
			var fill_path=point-video
			var wide=fill_path.normalized()
			var cone=incident.normalized()
			var primary_cos=clampf(cone.dot(axis),-1.,1.)
			var beam=meter_hand100(primary_cos,incident.length(),mode==0) if calibrated else smoothstep(.44,.96,primary_cos)
			var broad=meter_dish100(clampf(wide.dot(fill_axis),-1.,1.),fill_path.length(),true) if calibrated else smoothstep(.25,.95,-wide.z)
			var density=beam*(.12+.88*maxf(.0,-normal.dot(cone)))/(.42+incident.length_squared())
			density+=broad*(.14+.86*maxf(.0,-normal.dot(wide)))/(.5+fill_path.length_squared())*(.81 if mode==0 else .58)
			flux+=weight*minf(density,1.12)*exp(-.184*point.length())
	return flux/samples

# This articulation is a pure function of F9 fields. In particular no
# live pan spring, previous frame or off-screen player state is required.
func grip_pose(time:float,phase:float,effort:float,pan:Vector2,start:Vector3,axis:Vector3):
	var frame=lamp.basis*Basis.looking_at((lamp.AIM-lamp.LENS).normalized())
	var breath=sin(TAU*phase-1.38)
	var pivot=start+frame*Vector3(.048,-.004,.190)
	var elbow=Vector3(.392+.025*breath,-.418-.049*effort,-.016)
	var reach=frame.transposed()*(elbow-pivot)
	var toward=Vector3(reach.x,reach.y,maxf(.09,reach.z)).normalized()
	var swivel=Quaternion(Vector3.BACK,toward)
	var bend=Quaternion.IDENTITY.slerp(swivel,.79)
	var effort_turn=pan.length_squared()/(pan.length_squared()+.28)
	var hold=clampf(.18+.33*effort+.24*effort_turn+.14*breath-.47*axis.x,.0,1.)
	var seek=tanh(-1.31*axis.x+1.85*axis.y+.53*breath+.49*sin(.91*time+.72*sin(.48*time)))
	lamp.pose(Basis(bend),Vector3(hold,seek,breath))

func update_view(dt:float,time:float,phase:float,effort:float,silt:float,mode:int,pan:Vector2,film_camera:bool,focus:float,meter:float=-1.):
	# FOV and all view-dependent queries, including DXR, share one lens.
	var angle103=83. if action_camera and film_camera else 74.
	if fov!=angle103:fov=angle103
	var exhale=smoothstep(.48,.6,phase)*(1.-smoothstep(.76,.88,phase))
	var sun=0. if get_parent().cave.scan_mode else 1.-smoothstep(2.,15.,global_position.z)
	# The disturbed layer is tracked as a local cloud by water.gdshader.
	# Only the diluted fine fraction contributes to bulk attenuation.
	# Keep nearby particulate motion driven by the undiluted disturbance.
	var disturbed=silt
	silt*=.024
	var strength=[1.,.78,0.][mode]
	lamp.power(mode!=2)
	
	var start=lamp.transform*lamp.LENS
	var axis=(lamp.transform*lamp.AIM-start).normalized()
	grip_pose(time,phase,effort,pan,start,axis)
	var hit_energy=Vector2(1./(.75+focus*focus),.25)
	# A headless POV recording still stores the adapted exposure for each
	# frame. Both estimators use the physics space and need no GPU pass.
	var measure_light=can_render or calibrated
	if strength>0. and measure_light:hit_energy=footprint(start,axis)
	var blend=1.-exp(-dt*9.)
	reflected=lerpf(reflected,clampf(hit_energy.x*2.5,0.,1.),blend)
	bloom_color=bloom_color.lerp(Color(.99,.71,.51).lerp(Color(.95,.94,.82),hit_energy.y),blend)
	lamp.material.set_shader_parameter("bounce",.046+strength*(.23+.91*reflected)+sun*.44)
	lamp.material.set_shader_parameter("return_light",Vector3(bloom_color.r,bloom_color.g,bloom_color.b)*strength*(.26+1.71*reflected))
	lamp.material.set_shader_parameter("return_axis",axis)
	# The wide lamp on the left bracket converges on the close field.
	# Never move its centre or change the hand-held spotlight.
	bracket85=Vector3(.72,.10,-1.) if calibrated and mode==1 else Vector3(.09,-.11,-1.)
	if can_render:
		for sheet85 in [water,bubbles,flecks,lamp.material,get_parent().cave.rock,get_parent().cave.air]:
			sheet85.set_shader_parameter("bracket85",bracket85)
	for i in 3:
		lights[i].position=start if i<2 else Vector3(-.37,.13,-.13)
		lights[i].basis=window_basis(axis) if i<2 else Basis.looking_at(bracket85.normalized())
		if calibrated and mode==0:
			lights[i].light_energy=[69.,1.07,2.14][i]
			lights[i].spot_attenuation=1.51 if i==2 else 1.82
			if i==2:lights[i].light_color=Color("d8f2ff")
			if i==0:lights[i].light_color=Color("ffe8d4")
		else:
			lights[i].light_energy=[[93.,1.28,1.62],[0.,7.60000 if calibrated else 12.25,5.787376 if calibrated else 4.22],[0.,0.,0.]][mode][i]
			if calibrated:
				lights[i].spot_attenuation=[1.62,1.42,1.19][i]
				lights[i].light_color=[Color("fff5ea"),Color("fff3e7"),Color("e1edff")][i]
	if calibrated:
		var profile85=wide85 if mode==1 else spill85
		if lights[1].light_projector!=profile85:lights[1].light_projector=profile85
		if mode==1:lights[1].light_energy*=FLOOD_PEAK85
	lamp.material.set_shader_parameter("video_flux",lights[2].light_energy)
	lamp.material.set_shader_parameter("video_exponent",lights[2].spot_attenuation)
	lamp.material.set_shader_parameter("fill_rgb",Vector3(.69,.886,1.) if calibrated and mode==0 else Vector3(.753,.847,1.))
	# The diffuse footprint is broader than the spot. Avoid dragging the
	# secondary light through the water when the beam clears a ledge.
	var wall=to_global(start+axis*maxf(.04,focus-.41))
	var new_energy=(.351 if mode==0 else .174)*(1.-smoothstep(1.5,6.,focus))*strength
	if anchor.distance_to(wall)>.89:
		anchor=wall
		fill=0.
	anchor=anchor.lerp(wall,1.-exp(-dt*24.))
	fill=lerpf(fill,new_energy,1.-exp(-dt*13.))
	rebound.global_position=anchor
	rebound.visible=fill>.008 and strength>0. and not rt.enabled
	rebound.light_energy=fill
	if meter<0.:meter=focus
	var target=lerpf(.115,1.36,smoothstep(.26,5.11,meter))
	if mode==1:target=lerpf(.25,1.22,smoothstep(.2,3.9,meter))
	if mode==2 and sun>0.:target=lerpf(target,.81,smoothstep(.0,.30,sun))
	if measure_light and mode!=2:
		var illumination=frame_meter(start,axis,mode)
		var adapted=(.106 if mode==0 else .081)/(.047+illumination)
		target=minf(target,adapted)*(1.-.078*smoothstep(.05,.30,illumination))
	target=lerpf(target,.81,sun*smoothstep(.16,.45,sun))
	if strength>0.:target*=lerpf(1.094,.86,reflected)
	if calibrated and mode==1:target*=.89
	# Keep the original adaptation time constants for small corrections.
	# A right-hand spot or the bracket fill may enter a near wall within
	# one integration. Bound the *gain* step in stops, not the physical LED
	# transition. A dark start cannot be clamped around zero.
	var previous100=gain
	gain=lerpf(gain,target,1.-exp(-dt*(4.9 if target<gain else 1.58)))
	if calibrated and mode!=2 and previous100>.0001 and dt>0.:
		gain=clampf(gain,previous100*pow(2.,-5.5*dt),previous100*pow(2.,2.8*dt))
	environment.ambient_light_energy=.00016+strength*(.0031 if calibrated else .0088)+sun*.26
	if camera_meter:camera_meter.advance(time,mode,sun)
	water.set_shader_parameter("gain",gain)
	water.set_shader_parameter("film_aperture",film_camera and calibrated)
	water.set_shader_parameter("seconds",time)
	water.set_shader_parameter("silt",silt)
	water.set_shader_parameter("sun",sun)
	water.set_shader_parameter("strength",strength)
	water.set_shader_parameter("wall_return",reflected*strength)
	water.set_shader_parameter("spot",float(mode==0))
	water.set_shader_parameter("flood70",mode==1)
	water.set_shader_parameter("lamp",start)
	water.set_shader_parameter("axis",axis)
	if calibrated:
		water.set_shader_parameter("beam_distance",focus)
		water.set_shader_parameter("offline",rt.recording)
	# Shutter seconds apply to water motion even on a stationary camera.
	duration74=1./60.
	if film_camera:
		duration74=lerpf(.0167,.028,smoothstep(.44,1.48,gain))
		if calibrated:
			duration74=lerpf(.0094,.0255,smoothstep(.22,1.34,gain))
			# The wide lamp lights a larger field, so the auto shutter can
			# spend less of a frame integrating the camera's rotation. Apply
			# this at the common shutter, before water, particles and lens.
			if mode==1:
				var flood_time=lerpf(.0083,.0138,smoothstep(.22,1.34,gain))
				duration74=lerpf(duration74,flood_time,1.-smoothstep(.02,.78,sun))
			duration74=lerpf(duration74,.0092,.84*sun)
	advance75(dt,time,exhale)
	if can_render:
		var air=get_parent().cave.air
		var rock=get_parent().cave.rock
		rock.set_shader_parameter("emitter",to_global(start))
		rock.set_shader_parameter("solar_time",time)
		water.set_shader_parameter("solar_time",time)
		if not get_parent().cave.scan_mode and not water.get_shader_parameter("spring_ready"):
			for param86 in ["spring_depth","sun_flux","sunmask86","spring_ready"]:
				water.set_shader_parameter(param86,rock.get_shader_parameter(param86))
		lamp.material.set_shader_parameter("ambient63",sun)
		if sun>0.:
			lamp.material.set_shader_parameter("solar_time",time)
			if not lamp.material.get_shader_parameter("spring_ready"):
				for uniform63 in ["spring_depth","sun_flux","sunmask86","spring_ready"]:
					lamp.material.set_shader_parameter(uniform63,rock.get_shader_parameter(uniform63))
		if not get_parent().cave.scan_mode:
			var surface51=get_parent().cave.spring51
			surface51.set_shader_parameter("solar_time",time)
			surface51.set_shader_parameter("torch51",to_global(start))
			surface51.set_shader_parameter("axis51",global_basis*axis)
			surface51.set_shader_parameter("power51",strength)
			surface51.set_shader_parameter("fines87",silt)
			surface51.set_shader_parameter("narrow51",mode==0)
			surface51.set_shader_parameter("film51",rt.recording)
			surface51.set_shader_parameter("duration74",duration74)
		# Recorded clips get precise thin-lip intersections independently
		# of the player’s interactive resolution scale.
		var precise:bool=high_sampling or rt.recording
		rock.set_shader_parameter("trace_septa",precise)
		rock.set_shader_parameter("record_exchange",rt.recording)
		if last_septa!=int(precise):
			last_septa=int(precise)
			print("Limestone optics ", "cell boundaries and minima / 48 shadows" if precise else "24 intervals / 12 shadows", " / exchange ",26 if rt.recording else (14 if precise else 12))
		rock.set_shader_parameter("lamp_basis",(global_basis*lights[0].basis).transposed())
		rock.set_shader_parameter("lamp_mode",mode)
		rock.set_shader_parameter("lamp_water39",Vector2(sun,silt))
		rt.transport(self,start,axis,mode,silt,strength,time)
		if not get_parent().cave.scan_mode:
			# Keep shadow readiness, emitter pose and column data in sync
			# with the packet just completed, including after F6 toggles.
			var sheet86=get_parent().cave.spring51
			sheet86.set_shader_parameter("view86",global_basis.transposed())
			sheet86.set_shader_parameter("eye86",global_position)
			sheet86.set_shader_parameter("hand86",lights[0].basis.transposed())
			sheet86.set_shader_parameter("bracket85",bracket85)
			sheet86.set_shader_parameter("spot",float(mode==0))
			sheet86.set_shader_parameter("volume_optics",calibrated)
			sheet86.set_shader_parameter("traced",water.get_shader_parameter("traced"))
			sheet86.set_shader_parameter("coverage",water.get_shader_parameter("coverage"))
			if calibrated and sheet86.get_shader_parameter("lamp_column")==null:
				for param86 in ["lamp_column","lamp_port"]:
					sheet86.set_shader_parameter(param86,water.get_shader_parameter(param86))
		air.set_shader_parameter("lamp",to_global(start))
		air.set_shader_parameter("axis",global_basis*axis)
		air.set_shader_parameter("return78",Vector2(focus,reflected*strength))
		air.set_shader_parameter("seconds",time)
		air.set_shader_parameter("duration74",duration74)
		air.set_shader_parameter("offline",rt.recording)
		air.set_shader_parameter("spot",float(mode==0))
		air.set_shader_parameter("gain",gain)
		air.set_shader_parameter("strength",strength)
		air.set_shader_parameter("sun",sun)
		air.set_shader_parameter("silt",silt)
		var plume96=water.get_shader_parameter("cloud")
		air.set_shader_parameter("cloud",plume96)
		if calibrated:
			flecks.set_shader_parameter("cloud",plume96)
			bubbles.set_shader_parameter("cloud",plume96)
	flecks.set_shader_parameter("axis",axis)
	flecks.set_shader_parameter("beam",start)
	flecks.set_shader_parameter("spot",float(mode==0))
	flecks.set_shader_parameter("brightness",strength)
	flecks.set_shader_parameter("spring_sun86",sun)
	if can_render:
		# Bind the same depth and ripple textures as the walls once. Closed
		# surveys have no spring maps. Supply valid samplers of both types.
		if flecks.get_shader_parameter("spring_depth")==null:
			var source86=get_parent().cave.rock
			var ready86:bool=not get_parent().cave.scan_mode and source86.get_shader_parameter("spring_ready")==true
			flecks.set_shader_parameter("spring_depth",source86.get_shader_parameter("spring_depth") if ready86 else occlusion)
			flecks.set_shader_parameter("sun_flux",source86.get_shader_parameter("sun_flux") if ready86 else flecks.get_shader_parameter("floc"))
			flecks.set_shader_parameter("sunmask86",source86.get_shader_parameter("sunmask86") if ready86 else occlusion)
			flecks.set_shader_parameter("spring_ready",ready86)
		if sun>0.:flecks.set_shader_parameter("solar_time",time)
	flecks.set_shader_parameter("elapsed",time)
	flecks.set_shader_parameter("sensor_gain",gain)
	flecks.set_shader_parameter("haze",silt if calibrated else disturbed)
	# Bind the same camera-space field after transport, including F6 or fallback.
	var air_traced:bool=rt.enabled and rt.dual and rt.counter>0 and rt.incident!=null and rt.shadow!=null
	bubbles.set_shader_parameter("traced",air_traced)
	bubbles.set_shader_parameter("coverage",rt.shadow if air_traced else occlusion)
	if air_traced:bubbles.set_shader_parameter("incident",rt.incident)
	bubbles.set_shader_parameter("beam_frame",lights[0].basis.transposed())
	bubbles.set_shader_parameter("spot",float(mode==0))
	bubbles.set_shader_parameter("strength",strength)
	bubbles.set_shader_parameter("sun",sun)
	bubbles.set_shader_parameter("haze",silt if calibrated else disturbed)
	bubbles.set_shader_parameter("sensor_gain",gain)
	bubbles.set_shader_parameter("precise_air",high_sampling or rt.recording)
	bubbles.set_shader_parameter("clock",time)
	bubbles.set_shader_parameter("lamp",start)
	lens.set_shader_parameter("action_cam",action_camera and film_camera)
	lens.set_shader_parameter("clock",time)
	lens.set_shader_parameter("iso",smoothstep(.42,1.55,gain))
	# Reproject eye-space samples for a short shutter, including forward
	# swimming and roll. Exclude teleports and pauses from velocity.
	if last_time!=time:
		var elapsed=time-last_time
		var relative=Transform3D.IDENTITY
		var exposure=0.
		if last_time>=0. and elapsed>0. and elapsed<.15 and (film_camera or calibrated):
			relative=last_eye.affine_inverse()*global_transform
			if film_camera:
				exposure=duration74/elapsed
		if calibrated:
			# Relative rotation in the housing frame. For a brief exposure
			# the antisymmetric component measures the three local rates.
			var r=relative.basis
			var omega=Vector3(r.y.z-r.z.y,r.z.x-r.x.z,r.x.y-r.y.x)
			omega=(omega*(.5/maxf(.001,elapsed))).limit_length(3.4)
			# Camera sweep in world units over one centred exposure. A cut,
			# a pause or a disabled lens leaves no displacement on the cap.
			if can_render:
				var sheet84=get_parent().cave.air
				var move84:Vector3=(global_position-last_eye.origin)*exposure
				var spin84:Vector3=global_basis*omega*(elapsed*exposure)
				sheet84.set_shader_parameter("travel84",move84)
				sheet84.set_shader_parameter("turn84",spin84)
			lens.set_shader_parameter("readout",omega*.0134)
			lens.set_shader_parameter("rotation_span",omega*(elapsed*exposure))
			lens.set_shader_parameter("half_fov",tan(deg_to_rad(fov*.5)))
		if calibrated:
			# The beam has its own motion relative to the housing. Both
			# views are sampled about the current exposure centre.
			for m in [water,flecks,get_parent().cave.air]:
				m.set_shader_parameter("old_window",last_window)
				m.set_shader_parameter("old_port",last_port)
			last_window=window_basis(axis).transposed()
			last_port=start
		if can_render:
			get_parent().cave.air.set_shader_parameter("last_view",relative)
			get_parent().cave.air.set_shader_parameter("exposure97",exposure)
		water.set_shader_parameter("last_view",relative)
		water.set_shader_parameter("shutter",exposure)
		flecks.set_shader_parameter("last_view",relative)
		flecks.set_shader_parameter("shutter",exposure)
		flecks.set_shader_parameter("frame_interval",elapsed if exposure>0. else 0.)
		var air_dt:float=elapsed if last_time>=0. and elapsed>0. and elapsed<.15 and (film_camera or calibrated) else 0.
		var air_shutter:float=exposure if film_camera else .011/maxf(.001,air_dt)
		bubbles.set_shader_parameter("last_view",relative)
		bubbles.set_shader_parameter("frame_interval",air_dt)
		bubbles.set_shader_parameter("shutter",minf(3.,air_shutter) if air_dt>0. else 0.)
		last_time=time
		last_eye=global_transform
	lens.set_shader_parameter("pan",pan*.008)
	lens.set_shader_parameter("effect",1. if film_camera else 0.)

# The camera and the worker use exactly the same pair of impact packets.
# Keep both ages relative to the current frame for float precision on long dives.
var time75:float=-1.
var eye75:Vector3
var audit75:=false
var pending75:=false
var first75:=PackedVector4Array()
var second75:=PackedVector4Array()
var impulses75:Array[Dictionary]=[]

func burst75(id:int,p:Vector3,stamp:float,diameter:float,vy:float):
	# Many bubbles enter together. Represent each cluster by its first
	# substantial impact, never replace a wave which is still propagating.
	if diameter<.007:return
	# QA reference uses identical bubbles, absorption, camera and lighting.
	# Suppress only the transient surface impulses in the paired test.
	if audit75 and get_parent().args.has("audit-no-waves"):return
	var same=0
	for ev in impulses75:
		if ev.id!=id or stamp-ev.time>=1.2:continue
		if stamp-ev.time<.42:return
		same+=1
	if same>=2:return
	var energy=clampf(pow(diameter/.018,1.5)*vy/.48,.23,1.36)
	var height=.00083*energy
	impulses75.append({"id":id,"time":stamp,"pos":Vector2(p.x,p.z),"height":height})
	if audit75:print("WAVE75 ",id," ",stamp," ",p.x," ",p.z," ",height," ",diameter," ",vy)

func send75(time:float,cave):
	if not pending75 and impulses75.is_empty():return
	first75.fill(Vector4.ZERO)
	second75.fill(Vector4.ZERO)
	for i in range(impulses75.size()-1,-1,-1):
		var e=impulses75[i]
		var age:float=time-e.time
		if age<0. or age>=1.2:
			impulses75.remove_at(i)
			continue
		var packet=Vector4(e.pos.x,e.pos.y,age,e.height)
		if first75[e.id].w==0.:first75[e.id]=packet
		else:second75[e.id]=packet
	pending75=not impulses75.is_empty()
	if can_render and not cave.scan_mode:
		cave.air.set_shader_parameter("first75",first75)
		cave.air.set_shader_parameter("second75",second75)

func targets75(cave,at:Vector3,v:Vector3)->PackedInt32Array:
	# The vertical drift is monotone. Use a conservative box around
	# the linear trajectory to limit the exact segment tests below.
	var ids=PackedInt32Array()
	if v.y<.06:return ids
	for id in cave.cap_bounds.size():
		var cap=cave.cap_bounds[id]
		var dy:float=cap.y-at.y
		if dy<0. or dy>4.*(v.y+.026)+.014:continue
		var t=dy/v.y
		var margin=.5*cap.w+.04+.080*t
		if absf(at.x+t*v.x-cap.x)>margin or absf(at.z+t*v.z-cap.z)>margin:continue
		ids.append(id)
	return ids

func absorb75(b,cave,begin:Vector3,end:Vector3,dt:float,time:float)->bool:
	var path=end-begin
	var dist=path.length()
	if dist<.000001 or path.y<=.0:return false
	var radius:float=.5*b.size*(1.-b.squeeze)
	var nearest=1.01
	var pocket=-1
	for id in b.targets:
		var cap=cave.cap_bounds[id]
		var fraction:float=(cap.y-begin.y-radius)/path.y
		if fraction>1. or fraction>=nearest or fraction<-.00005:continue
		var q=begin+maxf(0.,fraction)*path
		if cave.gap75(q,id)<=.0015:continue
		nearest=maxf(0.,fraction)
		pocket=id
	# Test the actual wobbling segment, stopping at the first finite
	# gas interface. Solid shelves between two levels block the impact.
	var hit:Dictionary=get_parent().ray(begin,path/dist,dist*minf(1.,nearest))
	if not hit.is_empty():return true
	if pocket<0:return false
	var contact=begin+nearest*path
	contact.y=cave.cap_bounds[pocket].y
	var stamp=time-(1.-nearest)*dt
	if audit75:print("MERGE75 ",pocket," ",stamp," ",contact.x," ",contact.z," ",b.size," ",cave.gap75(contact,pocket))
	burst75(pocket,contact,stamp,b.size,path.y/dt)
	return true

func advance75(dt:float,time:float,exhale:float):
	var cave=get_parent().cave
	if time75>=0.:
		if time<time75 or time-time75>.50 or global_position.distance_squared_to(eye75)>1.:
			clear_air75()
		else:
			dt=time-time75
	time75=time
	eye75=global_position
	if dt<=0.:
		send75(time,cave)
		return
	delay-=dt
	if exhale>.01 and delay<0.:
		delay=.045/(.2+exhale)
		for k in 2:
			var b=pool[ring]
			ring=(ring+1)%pool.size()
			b.item.visible=true
			var side=-1. if rng.randf()>.28 else 1.
			b.item.position=to_global(Vector3(side*rng.randf_range(.133,.19),-.16,-rng.randf_range(.128,.19)))
			b.phase=rng.randf_range(.0,TAU*6.)
			b.size=.0038+.021*pow(rng.randf(),2.11)
			b.squeeze=clampf(11.2*b.size+.061*rng.randf(),.054,.345)
			b.vel=Vector3.UP*(.295+6.4*b.size+rng.randf_range(.012,.19))+global_basis*Vector3(side*.106,0.,-.137)
			b.targets=targets75(cave,b.item.position,b.vel)
			b.life=1.65 if b.targets.is_empty() else 4.
			b.wobble=1.65
	for b in pool:
		if b.life<=0.:continue
		b.life-=dt
		b.wobble-=dt
		var v:Vector3=b.vel+Vector3(.065*sin(b.wobble*21.+b.phase),.026*sin(b.wobble*15.+b.phase),.043*cos(b.phase+b.wobble*13.))
		var start:Vector3=b.item.position
		var next:Vector3=start+dt*v
		if b.life<=0. or next.y>0. or (not b.targets.is_empty() and absorb75(b,cave,start,next,dt,time)):
			b.item.hide()
			b.life=0.
			continue
		b.item.position=next
		var local=global_basis.transposed()*v
		b.item.set_instance_shader_parameter("shape",Vector4(b.phase,b.squeeze,local.x,local.y))
		b.item.set_instance_shader_parameter("drift_z",local.z)
		b.item.mesh.size=Vector2.ONE*b.size*minf(1.,b.life*6.)
	send75(time,cave)
