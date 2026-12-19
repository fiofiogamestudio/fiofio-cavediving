extends Node3D
var END:float=293.81
var BEGIN:float=5.6
const SCAN_RADIUS=.70
var cave=preload("res://cavern.gd").new()
var eye=preload("res://optics.gd").new()
var mix=preload("res://audio/audio.gd").new()
var recorder=preload("res://recorder.gd").new()
var body:=CharacterBody3D.new()
var ui
var args=OS.get_cmdline_user_args()
var scan_mode:bool=args.has("scan")
var mirror38:bool=args.has("mirror") and args.has("pov") and not scan_mode
# Site 13 in pockets.bin. Use the same centroid in headless camera tests.
var roof38:=Vector3(-42.51863,-14.259947,204.57933)
# The body-mounted view has a separate shoulder and attention controller.
# The existing repeatable survey track remains available for comparisons.
var pov:bool=args.has("pov")
var volume_optics:bool=args.has("volume")
var qa=null
var clock=0.
var breathe=0.
var pitch=0.
var yaw=0.
var wish=Vector2.ZERO
const FREE_LOOK_RATE=15.
var guide_pan=Vector2.ZERO
var pan=Vector2.ZERO
var gaze=Vector2.ZERO
var attention=Vector2.ZERO
var aiming=false
var looking=false
var light_click_ms := -1
var light_drag := 0.0
var last_beam := 0
var glance=Vector2.ZERO
var wrist=Vector2.ZERO
var lean=0.
var pressure=210.
var depth=0.
var peak=0.
var swum=0.
var farthest=0.
var effort=0.
var trim=0.
var silt=0.
var plumes=[]
var near_line=Vector3.ZERO
var mode=0
var clean=false
var film=true
var mute=false
var guided=false
var back=false
var cursor=BEGIN
var cruise=1.
var state="title"
var note=""
var note_time=0.
var focus=4.
var meter=4.
var contact=0.
var stroke=0.
var steer=Vector3.ZERO
var boosted=false
var next_marker=0
var log_depth=PackedFloat32Array()
var last_sec=-1
var low=false
var assist_stuck=0.
var photo=false
var auto_trim=true
var bcd_gas=0.
var buoyant_velocity=0.
var sediment=Vector4.ZERO
var closing=false
var cinema=false

# Spatial AA only on an explicit live profile. Preserve the original
# F7 supersampling, movie and F9 renderer and the physical display size
# used by the virtual geometry worker. live-dxr is the benchmark path.
var live_view37:bool=(args.has("live-smaa") or args.has("live-fsr")) and not args.has("render-clip") and (not args.has("movie") or args.has("live-dxr"))
var audit_view37:bool=args.has("audit-view")

func view_cost37():
	# Read the most recent available viewport measurement occasionally.
	# A GPU timestamp can lag the process frame. These counters are not
	# an additive breakdown of the synchronous wall-clock F34 timings.
	var process_id:=Engine.get_process_frames()
	if process_id%6!=0:return
	var vp:=get_viewport()
	var rid:=vp.get_viewport_rid()
	var cpu:=RenderingServer.viewport_get_measured_render_time_cpu(rid)
	var gpu:=RenderingServer.viewport_get_measured_render_time_gpu(rid)
	var main:=vp.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
	var shadow:=vp.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW,Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
	var calls:=vp.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
	print("V37 %d %d %.3f %.3f %d %d %d"%[process_id,Engine.get_frames_drawn(),cpu,gpu,main,shadow,calls])

# Resolve the higher resolution radiance before the lens, grain and HUD.
# Bound the offscreen buffers to UHD when a window moves to a larger display.
func sync_samples():
	var port=get_viewport()
	var pixels=maxi(1,get_window().size.x*get_window().size.y)
	var ratio=clampf(sqrt(8294400./float(pixels)),1.,2.) if cinema else 1.
	if live_view37 and not cinema:
		# Keep the normal camera and UI resolution. Only FSR 1 uses a
		# smaller 3D buffer. Neither variant jitters the DXR projection.
		if args.has("live-fsr"):
			var window_size:=get_window().size
			var short_side:=maxi(1,mini(window_size.x,window_size.y))
			ratio=clampf(450./float(short_side),5./6.,1.)
		port.msaa_3d=Viewport.MSAA_DISABLED
		port.screen_space_aa=Viewport.SCREEN_SPACE_AA_SMAA
		port.scaling_3d_scale=ratio
		port.scaling_3d_mode=Viewport.SCALING_3D_MODE_FSR if ratio<1. else Viewport.SCALING_3D_MODE_BILINEAR
		if ratio<1.:port.fsr_sharpness=.75
		print("Live AA SMAA / ", "FSR 1" if ratio<1. else "native", " / 3D scale ",ratio," / window ",get_window().size)
		return
	if live_view37:
		port.scaling_3d_mode=Viewport.SCALING_3D_MODE_BILINEAR
		port.screen_space_aa=Viewport.SCREEN_SPACE_AA_DISABLED
	port.scaling_3d_scale=ratio
	port.msaa_3d=Viewport.MSAA_DISABLED if ratio>=1.4 else Viewport.MSAA_2X

func select_quality(high:bool):
	cinema=high
	eye.high_sampling=high
	sync_samples()
	print("Render scale ",get_viewport().scaling_3d_scale," cinema=",cinema," clip=",args.has("render-clip"))

var notices=false

func _ready():
	process_mode=Node.PROCESS_MODE_ALWAYS
	Engine.max_fps=100
	get_viewport().size_changed.connect(sync_samples)
	select_quality(args.has("cinema") or args.has("ultra"))
	if audit_view37:RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(),true)
	get_tree().auto_accept_quit=false
	cave.scan_mode=scan_mode
	add_child(cave)
	if cave.lines.is_empty():return
	if scan_mode:
		get_window().title="BELOW - Porth yr Ogof / Sump 9"
		BEGIN=cave.meters[0][0]
		END=cave.meters[0][-1]
	body.motion_mode=CharacterBody3D.MOTION_MODE_FLOATING
	body.safe_margin=.006
	var col=CollisionShape3D.new()
	var sphere=SphereShape3D.new()
	sphere.radius=.345
	col.shape=sphere
	body.add_child(col)
	add_child(body)
	add_child(eye)
	if args.has("dxr"):eye.rt.activate(eye,false)
	add_child(mix)
	recorder.sim=self
	if args.has("render-clip"):
		recorder.load_clip(args[-1])
		return
	var overlay=CanvasLayer.new()
	overlay.layer=4
	add_child(overlay)
	ui=preload("res://panel.gd").new()
	ui.sim=self
	overlay.add_child(ui)
	if scan_mode:
		fresh(true)
	elif args.has("qa") or args.has("movie") or args.has("traverse") or args.has("screens") or args.has("controls"):
		locate(11.)
		qa=preload("res://capture.gd").new()
		qa.setup(self)
	elif pov:
		var spring_view=args.has("spring") and not scan_mode and not mirror38
		var pool_view=(args.has("pool") or args.has("twins") or args.has("ripples")) and not spring_view and not mirror38 and not scan_mode
		fresh(not (spring_view or pool_view))
		if spring_view:
			# Reached with the normal free-swim controller in shore.gd.
			# Stay submerged, looking at the daylight window, with full
			# controls and natural light. Normal restart is unchanged.
			body.position=Vector3(2.32,-1.37,4.53)
			yaw=.38
			pitch=1.17
			wish=Vector2(yaw,pitch)
			near_line=cave.nearest(body.position)
			mode=2
			clean=true
			print("Spring start ",body.position," lamp ",mode," guided ",guided)
		if pool_view:
			# Free-swim approach to the long reflection at the 17th index.
			# Keep the normal collision, buoyancy, wrist and eye controllers.
			body.position=Vector3(-44.95339,-18.65880,181.22696)
			yaw=2.78443
			pitch=.46686
			# Oblique view of two smaller openings, using the regular live rig.
			if args.has("twins"):
				body.position=Vector3(-34.13031866,-11.24352243,92.19773625)
				yaw=0.9925051
				pitch=0.6250325
				# Start on the approach to the two critical-angle crossings.
				# This pose is fixed only at spawn, all motion remains manual.
				if args.has("glide"):
					body.position=Vector3(-33.9929747,-11.2435224,92.2599186)
					yaw=.99576366
					pitch=.6263634
			# A free dive close to the lower edge of pocket 23. Start at
			# the next exhalation and let the normal breathing cycle run.
			elif args.has("ripples"):
				body.position=Vector3(-34.53722,-10.99715,91.08379)
				yaw=deg_to_rad(100.)
				pitch=deg_to_rad(38.)
				breathe=.464
			wish=Vector2(yaw,pitch)
			near_line=cave.nearest(body.position)
			cursor=cave.nearest(body.position,true).y
			mode=1
			last_beam=mode
			clean=true
			next_marker=3
			if args.has("twins") or args.has("ripples"):
				next_marker=0
				while next_marker<4 and cursor>=[44.56,127.43,188.38,292.91][next_marker]:
					next_marker+=1
			print("Pool start ",body.position," lamp ",mode," guided ",guided)
		if not scan_mode and args.has("deep-start") and not spring_view and not pool_view:
			# Same chainage and initial look as the deep sequence. Keep
			# the live controller, pause menu, sound and replay active.
			locate(176.)
			next_marker=2
			if not args.has("main-line"):toggle_survey()
			print("Live deep start ",cursor," m, inspection ",surveying)
	else:
		locate(11.)
		fresh(false,true)
	if mirror38:
		if cave.cap_bounds.size()>13:
			var cap38=cave.cap_bounds[13]
			roof38=Vector3(cap38.x,cap38.y,cap38.z)
		locate(269.82)
		mode=1
		last_beam=mode
		next_marker=3
		print("Mirror start ",cursor," m, pool ",roof38)
	pose(.016)

func end_glance():
	light_click_ms=-1
	looking=false
	glance=Vector2.ZERO

func drag_look(offset:Vector2):
	if guided and looking:
		glance=(glance-offset*.0023).clamp(Vector2(-1.36,-1.12),Vector2(1.36,1.38))

# The diver searches ahead for a surface, sweeps the torch onto it and
# inspects it from a moving viewpoint. The surface stays fixed in the cave.
var surveying=false
var explore_head=Vector2.ZERO
var explore_lamp=Vector2.ZERO
var observed=Vector3.ZERO
var selected_at=-10.
var due=0.
var visits=0
var previous_flank=0.
# A low patch and its neighbouring rock face are two separate points of
# interest. Keep the clearance planner and pace on the original survey.
var rim_point=Vector3.ZERO
var rim_valid=false
var neck=Vector2.ZERO
var neck_speed=Vector2.ZERO
var check_station:float=-1.
var check_point:=Vector3.ZERO
var check_light:=0.
var check_head:=0.

# A short glance at the actual cord. Travel and buoyancy never use the
# marker direction. The hand leads the head, then lets go before closest
# approach so the diver is already looking into the next passage.
func check_guide(dt:float,enabled:bool):
	if not enabled or scan_mode or mirror38 or not cave.guide_visible or glance.length_squared()>.0001 or wrist.length_squared()>.0001:
		check_station=-1.
		check_light=0.
		check_head=0.
		return
	var reach:=0.
	var turn_to:=0.
	for spot in cave.guide_checks:
		var distance:float=(spot.w-cursor)*(-1. if back else 1.)
		if distance<=1.02 or distance>=3.67:continue
		var fixed:=Vector3(spot.x,spot.y,spot.z)
		var to_mark:Vector3=fixed-body.position
		var local:=Basis.from_euler(Vector3(pitch,yaw,0.)).transposed()*to_mark
		var visibility:=smoothstep(.51,.86,-local.normalized().z)*smoothstep(1.04,1.67,-local.z)
		if visibility<=0. or ray(body.position,to_mark.normalized(),to_mark.length()-.06):break
		# Never jump into the middle of a sweep at spawn, after a turn
		# or when the user has just let go of the light.
		if check_station!=spot.w and distance<2.83:break
		check_station=spot.w
		check_point=fixed
		reach=visibility*smoothstep(1.29,2.16,distance)*(1.-smoothstep(2.76,3.67,distance))
		turn_to=visibility*smoothstep(1.02,1.94,distance)*(1.-smoothstep(2.61,3.46,distance))
		break
	var blend:=1.-exp(-dt*8.)
	check_light=lerpf(check_light,reach,blend)
	check_head=lerpf(check_head,turn_to,blend)
	if check_light<.0001:check_light=0.
	if check_head<.0001:check_head=0.

func nearby_rim(future:Vector3,travel:Vector3):
	var low=body.position.direction_to(observed)
	var floor_hit=ray(body.position,low,body.position.distance_to(observed)+.12)
	if not floor_hit or floor_hit.normal.y<.68 or -floor_hit.normal.dot(low)>.63:return
	var side=travel.cross(Vector3.UP).normalized()
	var lift=side.cross(travel)
	var sign_x=-1. if low.dot(side)<0. else 1.
	var best=-1e8
	for i in 30:
		# Search outward from the sediment onto the adjoining ledge.
		var x=(.28+.149*(i%5))*(sign_x if i<15 else -sign_x)
		var y=-.079+.218*floor((i%15)/5.)
		var axis=(travel+x*side+y*lift).normalized()
		var hit=ray(future,axis,6.64)
		if not hit or hit.normal.y>.57:continue
		var distance=future.distance_to(hit.position)
		if distance<2.77 or absf(axis.dot(hit.normal))<.19:continue
		var now=body.position.direction_to(hit.position)
		if ray(body.position,now,body.position.distance_to(hit.position)-.08):continue
		var score=absf(axis.dot(hit.normal))-.53*absf(distance-4.5)-1.8*absf(axis.angle_to(travel)-.51)
		if i<15:score+=.53
		if score<=best:continue
		rim_point=hit.position
		rim_valid=true
		best=score


# Keep the direction and rate of the previous physical lamp movement.
# A target is selected once. Its transfer duration stays fixed throughout
# the reach, even while the swimmer moves and the same rock is reprojected.
var use_sweep40:bool=not args.has("matched-motion")
var sweep_axis40:=Vector3.ZERO
var sweep_velocity40:=Vector3.ZERO
var sweep_arc40:=0.
var sweep_run40:=0.
var sweep_time40:=.79
var release_lead44:=0.
var release_span44:=0.

func reset_sweep40():
	release_lead44=0.
	release_span44=0.
	sweep_axis40=Vector3.ZERO
	sweep_velocity40=Vector3.ZERO
	sweep_time40=.79
	sweep_arc40=0.
	sweep_run40=0.

func track_sweep40(axis:Vector3,dt:float):
	if sweep_axis40==Vector3.ZERO or dt<=0. or dt>.08:
		sweep_velocity40=Vector3.ZERO
	else:
		var change:Vector3=((axis-sweep_axis40)/dt).limit_length(1.4)
		sweep_velocity40=sweep_velocity40.lerp(change,1.-exp(-dt/.12))
	sweep_axis40=axis

func time_sweep40():
	release_span44=0.
	sweep_time40=.79
	if sweep_axis40==Vector3.ZERO:return
	var origin:Vector3=eye.lamp.to_global(eye.lamp.LENS)
	var aim:Vector3=origin.direction_to(observed)
	if aim==Vector3.ZERO:return
	sweep_arc40=sweep_axis40.angle_to(aim)
	var tangent:Vector3=aim-sweep_axis40*aim.dot(sweep_axis40)
	sweep_run40=sweep_velocity40.dot(tangent.normalized()) if tangent.length_squared()>1.e-8 else 0.
	# A movement already heading toward the patch settles a little sooner.
	# Cap the adjustment from existing velocity at 90 ms in either direction.
	sweep_time40=clampf(.50+.64*sweep_arc40-.18*clampf(sweep_run40,-.50,.50),.58,1.08)
	# On the ordinary guided pass let the wrist start returning before
	# the head. Ease out over a longer arc when a ledge is closing in.
	# Plan once per target, independent of the beam crossing a silhouette.
	if not rim_valid and state=="live":
		var closing:float=clampf(body.velocity.dot(aim),0.,.8)
		var at_hold:float=origin.distance_to(observed)-closing*1.9
		var close_mix:float=1.-smoothstep(1.8,3.8,at_hold)
		var arc_mix:float=smoothstep(.21,.76,sweep_arc40)
		release_lead44=.16+.28*close_mix
		release_span44=1.57+1.13*close_mix+.14*arc_mix

func clear_target(takeover:=false):
	check_station=-1.
	check_light=0.
	check_head=0.
	reset_sweep40()
	# Preserve the current look direction at a switch to free swimming.
	if neck!=Vector2.ZERO and (guided or takeover):
		yaw+=neck.x
		pitch=clampf(pitch+neck.y,-1.49,1.49)
		wish=Vector2(yaw,pitch)
	if takeover:
		# Carry the last guide turn into the free-look damper. Never accelerate
		# toward a discarded guide target when the player takes control.
		wish=Vector2(yaw,pitch)+(guide_pan+neck_speed)/FREE_LOOK_RATE
		guide_pan=Vector2.ZERO
		wish.y=clampf(wish.y,-1.49,1.49)
	rim_valid=false
	# The neck still supports the housing. Unwind its lean and lever arm
	# after transferring its gaze into yaw/pitch.
	if not takeover:
		neck=Vector2.ZERO
		neck_speed=Vector2.ZERO
	previous_flank=0.
	selected_at=-10.
	dwell_start=-10.
	due=clock+((2.46 if scan_mode else 3.78) if pov and not surveying else .85)
	explore_lamp=Vector2.ZERO
	explore_head=Vector2.ZERO

func toggle_survey():
	if not guided:
		inform("自动导游时可开启岩壁观察" if scan_mode else "自动跟绳时可开启岩壁观察")
		return
	surveying=not surveying
	clear_target()
	inform("岩壁观察   ·   按 G 关闭" if surveying else "恢复向前观察")

func inspect_wall(dt:float,look:Vector3):
	var passing=pov and not surveying
	if not surveying and not passing:return
	var yaw0=atan2(-look.x,-look.z)
	var pitch0=asin(look.y)
	if aiming or looking or mode==2 or (passing and look.dot(-eye.basis.z)<.32):
		due=clock+1.3
		selected_at=-10.
	if clock>=due:
		var seed=floor(cursor*1.2)+visits*41.
		var side=(-1. if visits%2 else 1.)
		if passing:
			side=1. if knot(seed+9.61)>.0 else -1.
			if visits==0:side=-1. if scan_mode else 1.
			elif not scan_mode and previous_flank!=0.:side=-previous_flank
		var elevation=[.29,-.21,.38,.01][visits%4]+.095*knot(seed+4.)
		if passing:elevation*=.67
		var best=-1e8
		due=clock+1.1
		# Estimate the viewpoint during fixation. A patch looking ideal now
		# can disappear behind a lip as soon as the line turns.
		var lead=1.45 if passing else 1.82
		if pov:lead=(1.48 if passing else 1.85)*clampf(momentum,.29,.86)
		var station=clampf(cursor+(-1. if back else 1.)*lead*cruise,BEGIN,END)
		var future=guided_point(station)
		var travel=heading(station)
		for i in 36:
			var sign_x=side if i%18<9 else -side
			var origin=body.position if i<18 else future
			var f=look if i<18 else travel
			var offset=.28+.225*(i%3)+.066*knot(seed+3.*i)
			var u=atan2(-f.x,-f.z)+sign_x*offset*(.63 if passing else 1.)
			var v=clampf(asin(f.y)+elevation+.19*(floor((i%9)/3.)-1.),-1.19,1.19)
			var axis=Vector3(-sin(u)*cos(v),sin(v),-cos(u)*cos(v))
			var hit=ray(origin,axis,7.3)
			if not hit:continue
			var range_m=body.position.distance_to(hit.position)
			var from_now=body.position.direction_to(hit.position)
			var from_next=future.direction_to(hit.position)
			var at_hold=future.distance_to(hit.position)
			if range_m<2.24 or range_m>8. or at_hold<1.7:continue
			if from_now.dot(look)<.48 or from_next.dot(travel)<.56:continue
			if ray(body.position,from_now,range_m-.105) or ray(future,from_next,at_hold-.105):continue
			var score=-absf(at_hold-3.18)-1.65*absf(from_next.angle_to(travel)-.63)
			if passing:
				score=-.62*absf(at_hold-3.66)-3.8*absf(from_next.angle_to(travel)-.38)
				if not scan_mode:
					# Favor lateral edges over the centre of a sand bed.
					var flank=absf(from_next.dot(travel.cross(Vector3.UP)))
					score+=1.24*smoothstep(.13,.48,flank)-1.15*maxf(0.,hit.normal.y)+.84*sign_x*side
					# A grazing ray can choose a tiny lip. Check from the predicted
					# lamp as well as the two eye positions, including the beam rim.
					var mount=future+travel.cross(Vector3.UP)*.32+travel*.34-Vector3.UP*.23
					var toward=mount.direction_to(hit.position)
					var dist=mount.distance_to(hit.position)
					var tangent=toward.cross(Vector3.UP).normalized()
					var vertical=tangent.cross(toward)
					if ray(mount,toward,dist-.07):continue
					for edge in [tangent,-tangent,vertical,-vertical]:
						var test=ray(mount,(toward+edge*.092).normalized(),dist+1.39)
						if not test or mount.distance_to(test.position)<dist-1.16:score-=.84
			score+=.53*from_next.dot(-hit.normal)+.17*knot(seed-i)+(.52 if sign_x==side else 0.)
			if score<=best:continue
			best=score
			observed=hit.position
			if passing and not scan_mode:previous_flank=signf(sign_x)
			selected_at=clock
			dwell_start=clock
			due=clock+5.85+1.06*knot(seed+71.)
			if passing:due=clock+8.63+2.53*knot(seed+20.)
		rim_valid=false
		if selected_at==clock and passing and film and not scan_mode:
			nearby_rim(future,travel)
			if use_sweep40 and not mirror38:time_sweep40()
		visits+=1
	var elapsed=clock-selected_at
	var head=Vector2.ZERO
	var beam=Vector2.ZERO
	if elapsed<4.65:
		var r=observed-body.position
		var rel=Vector2(wrapf(atan2(-r.x,-r.z)-yaw0,-PI,PI),asin(r.normalized().y)-pitch0)
		var visible=smoothstep(.68,1.41,r.length())*(1.-smoothstep(1.02,1.62,rel.length()))
		head=rel.limit_length(.91)*visible*.85*smoothstep(.21,1.29,elapsed)*(1.-smoothstep(2.43,4.43,elapsed))
		if passing:
			var end=2.22+.49*knot(12.+visits)
			head=rel.limit_length(.56)*visible*.75*smoothstep(.29,1.43,elapsed)*(1.-smoothstep(end,end+1.61,elapsed))
		var follow=(rel-explore_head).limit_length(.50)
		beam=follow*visible*smoothstep(.0,.96,elapsed)*(1.-smoothstep(2.68,4.12,elapsed))
	explore_head=explore_head.lerp(head,1.-exp(-dt*4.2))
	explore_lamp=explore_lamp.lerp(beam,1.-exp(-dt*5.2))

func locate(d:float):
	reset_glide()
	clear_target()
	end_glance()
	eye.reset_arm()
	cursor=d
	body.position=guided_point(d)
	var look=heading(d)
	wish=Vector2(atan2(-look.x,-look.z),asin(look.y))
	yaw=wish.x
	pitch=wish.y
	body.velocity=Vector3.ZERO
	pan=Vector2.ZERO
	guide_pan=Vector2.ZERO
	gaze=Vector2.ZERO
	attention=Vector2.ZERO
	lean=0.
	aiming=false
	wrist=Vector2.ZERO
	near_line=cave.nearest(body.position)

func fresh(autopilot:bool,title:=false):
	recorder.reset()
	state="title" if title else "live"
	back=false
	guided=autopilot
	surveying=false
	visits=0
	trim=0.
	auto_trim=true
	buoyant_velocity=0.
	sediment=Vector4.ZERO
	pressure=210.
	farthest=0.
	swum=0.
	peak=0.
	clock=0.
	breathe=0.
	stroke=0.
	effort=0.
	silt=0.
	contact=0.
	assist_stuck=0.
	near_line=Vector3.ZERO
	plumes.clear()
	mode=0
	last_beam=0
	cave.set_guide_visible(true)
	low=false
	log_depth.clear()
	last_sec=-1
	next_marker=0
	note_time=0.
	cruise=1.
	clean=(scan_mode or pov) and autopilot
	locate(18. if title else BEGIN)
	get_tree().paused=false
	if qa==null:
		Input.mouse_mode=Input.MOUSE_MODE_VISIBLE if title else Input.MOUSE_MODE_CAPTURED
	if not title:
		cue("start")

func cue(id):
	mix.cue(id)
	recorder.events.append(id)

# C1 noise in simulation time, independent of the render frame rate.
func knot(k:float):
	return fposmod(sin(k*17.917+4.16)*1827.134,2.)-1.

func drift(t:float):
	var i=floor(t)
	return cubic_interpolate(knot(i),knot(i+1.),knot(i-1.),knot(i+2.),t-i)

func sight_line(d:float):
	# Let the diver inspect a ledge or a tie-off, then look down the line again.
	var cell=floor(d/10.)
	var at=cell*10.+5.+1.1*knot(cell+91.)
	var bearing=Vector2(knot(cell+18.)*.24,knot(cell+53.)*.17)
	if cell==1:at=16.1; bearing=Vector2(.208,.096)
	if cell==2:at=24.5; bearing=Vector2(-.161,.207)
	if cell==3:at=36.3; bearing=Vector2(.105,-.17)
	if back:bearing.x=-bearing.x
	return bearing*(1.-smoothstep(.37,2.94,absf(d-at)))

const CLEARANCE_STEP=.1
const CHEST_RISE=.048
var lowering=PackedFloat32Array()

# Sample the actual offset over the line. Breathing changes height only.
func guide_path(d:float,rise:float)->Vector3:
	if scan_mode:
		# Drifting across the flow adds parallax on long straight runs.
		# Use route distance so forward and return share a clear corridor.
		var forward=cave.point(d+.65)-cave.point(d-.65)
		var crossflow=forward.normalized().cross(Vector3.UP)
		var drift_side=.147*drift(d*.224+72.)+.042*drift(d*.571)
		if pov:drift_side=clampf(.197*drift(d*.217+42.)+.045*drift(d*.462),-.228,.228)
		return cave.point(d)+crossflow*drift_side+Vector3.UP*(rise+.074*drift(d*.193+6.))
	var ahead=cave.point(d+.25)-cave.point(d-.25)
	var across=ahead.normalized().cross(Vector3.UP)
	var side=.164+.107*drift(d*.32+22.)
	if pov:
		# Cross the line slowly as the swimmer looks at successive ledges.
		# Use distance rather than time so the clearance planner sees every shift.
		side=.012+.295*drift(d*.158+21.23)+.063*drift(d*.312)
	return cave.point(d)+Vector3.UP*(.55+rise+.036*drift(d*.36))+across*side

func plan_clearance():
	var space=get_world_3d().direct_space_state
	var query=PhysicsShapeQueryParameters3D.new()
	var probe=SphereShape3D.new()
	probe.radius=body.get_child(0).shape.radius+body.safe_margin+.164
	query.shape=probe
	query.exclude=[body.get_rid()]
	lowering.resize(ceili(END/CLEARANCE_STEP)+2)
	lowering.fill(0.)
	# Find the smallest dip clearing both the top and bottom of a breath.
	for i in range(floori(BEGIN/CLEARANCE_STEP),lowering.size()):
		var top=guide_path(i*CLEARANCE_STEP,CHEST_RISE)
		for step in 13:
			var dip=step*.02
			query.transform=Transform3D(Basis.IDENTITY,top-Vector3.UP*dip)
			if space.intersect_shape(query,1):continue
			query.transform.origin.y-=2.*CHEST_RISE
			if space.intersect_shape(query,1):break
			# Anticipate an overhang from either direction, at any swim speed.
			if step:
				for k in range(maxi(i-20,0),mini(i+21,lowering.size())):
					lowering[k]=maxf(lowering[k],dip*(1.-smoothstep(.34,2.,absf(k-i)*CLEARANCE_STEP)))
			break

func planned_dip(d:float)->float:
	if lowering.is_empty():return 0.
	var x=clampf(d/CLEARANCE_STEP,0.,lowering.size()-1.)
	var k=mini(floori(x),lowering.size()-2)
	return lerpf(lowering[k],lowering[k+1],x-k)

func guided_point(d:float)->Vector3:
	return guide_path(d,CHEST_RISE*sin(breathe*TAU-1.)-planned_dip(d))

func heading(d:float)->Vector3:
	var sign_dir=-1 if back else 1
	var target=d+sign_dir*3.6
	var p=cave.point(target)*.5+(cave.point(target-.72)+cave.point(target+.72))*.25
	if not scan_mode:p+=Vector3.UP*.17
	if pov:
		# A swimmer keeps the passage in frame, rarely a specific point on the rope.
		var ahead=cave.point(target+.88)-cave.point(target-.88)
		var bias=.49*drift(d*.142+40.3)+.17*drift(d*.256+9.)
		var track=ahead.normalized().cross(Vector3.UP)
		p+=(track*bias+Vector3.UP*(.13*drift(d*.29+4.1)))*smoothstep(1.4,3.3,absf(clampf(target,BEGIN,END)-d))
	var v=p-guided_point(d)
	if v.length()<.82:
		v=cave.point(d+sign_dir*.57)-cave.point(d-sign_dir*.57)
	return v.normalized()

func inform(s:String):
	note=s
	note_time=3.3
	notices=s.contains("光追") or s.contains("录像") or s.contains("图片")

func hold(view:String):
	end_glance()
	aiming=false
	state=view
	get_tree().paused=(view!="live" and view!="title")
	if qa==null:
		Input.mouse_mode=Input.MOUSE_MODE_CAPTURED if view=="live" else Input.MOUSE_MODE_VISIBLE

func turn():
	clear_target()
	end_glance()
	back=not back
	if not guided:
		wish.x+=PI
		wish.y=-wish.y
	if scan_mode:inform("返回导游起点" if back else "前往导游终点")
	else:inform("返向入口" if back else "向洞内前进")

func follow():
	end_glance()
	if not guided:
		var close=cave.nearest(body.position,true)
		if not scan_mode and close.x>2.6:
			inform("靠近黄色主绳后再开启跟随")
			return
		cursor=clampf(close.y,BEGIN,END)
		trim=0.
		auto_trim=true
		buoyant_velocity=0.
		assist_stuck=0.
		if pov:
			# Start from the current forward component, not a stale kick.
			# Keep the physical mount continuous across handover.
			next_range_sample=0.
			momentum=clampf(body.velocity.dot(heading(cursor)),.315,.61)
			impulse=0.
	surveying=false
	clear_target(guided)
	guided=not guided
	var guide_label="自动导游" if scan_mode else "自动跟绳"
	inform(("自动返程" if back else guide_label)+"   ·   WASD 接管" if guided else "自由潜游")

func set_light(which:int):
	light_click_ms=-1
	mode=which
	if mode!=2:last_beam=mode
	cue("light")
	inform(["聚光","泛光","灯已关闭"][mode])

func _input(e):
	if qa!=null or recorder.playing:return
	if state=="live" and e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_LEFT:
		# Consume the live gesture before the full-screen HUD runs its GUI
		# pass. A blocked mouse-down dispatch would otherwise count as time
		# held before the next queued release, even with a hidden HUD.
		get_viewport().set_input_as_handled()
		# A release can belong to a menu press, an interrupted drag or a
		# previous dive. Only pair events inside the current live gesture.
		looking=guided and e.pressed
		if e.pressed:
			light_drag=0.
			light_click_ms=Time.get_ticks_msec() if not aiming else -1
		else:
			var elapsed=Time.get_ticks_msec()-light_click_ms
			var tap=light_click_ms>=0 and elapsed<=450 and light_drag<=6. and not aiming and not e.canceled
			light_click_ms=-1
			if tap:set_light(last_beam if mode==2 else 2)
		return
	if state=="live" and e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_RIGHT:
		aiming=e.pressed
		if aiming:light_click_ms=-1
		return
	if state=="live" and e is InputEventMouseMotion and light_click_ms>=0:
		light_drag+=e.screen_relative.length() if e.screen_relative!=Vector2.ZERO else e.relative.length()
		if light_drag>6.:light_click_ms=-1
	if state=="live" and e is InputEventMouseMotion and Input.mouse_mode==Input.MOUSE_MODE_CAPTURED:
		if aiming:
			wrist=(wrist-e.screen_relative*.00245).clamp(Vector2(-.55,-.42),Vector2(.55,.52))
		elif guided:
			drag_look(e.screen_relative)
		else:
			wish.x-=e.screen_relative.x*.0023
			wish.y=clampf(wish.y-e.screen_relative.y*.0023,-1.49,1.49)
	if not (e is InputEventKey and e.pressed and not e.echo):return
	var key=e.physical_keycode if e.physical_keycode!=KEY_NONE else e.keycode
	if key==KEY_F5 and state=="live":
		film=true
		eye.action_camera=not eye.action_camera
		inform("广角运动相机" if eye.action_camera else "标准水下镜头")
		return
	if key==KEY_F6:
		if recorder.job>0 or recorder.resume_dxr:
			recorder.select_after_export()
			return
		eye.rt.activate(eye,true)
		if state=="live":inform("硬件光追   ·   "+eye.rt.name)
		return
	if key==KEY_F7:
		select_quality(not cinema)
		if state=="live":
			inform("高采样   ·   %.2f×   /   F9 保存录像"%get_viewport().scaling_3d_scale if cinema else "标准采样   ·   F9 保存录像")
		return
	if key==KEY_F11:
		var win=get_window()
		win.mode=Window.MODE_WINDOWED if win.mode==Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN
		return
	if state!="live":
		if key==KEY_ENTER or key==KEY_SPACE:
			if state in ["pause","map"]:hold("live")
			else:fresh(false)
		elif key==KEY_ESCAPE:
			if state in ["pause","map"]:hold("live")
			elif state=="title":shutdown()
			else:fresh(false,true)
		elif key==KEY_P:fresh(true)
		elif key==KEY_R:fresh(false)
		elif key==KEY_M and state=="map":hold("live")
		elif key==KEY_M and state=="pause":hold("map")
		elif key==KEY_Q and state=="pause":fresh(false,true)
		return
	match key:
		KEY_ESCAPE:hold("pause")
		KEY_M:hold("map")
		KEY_F:set_light((mode+1)%3)
		KEY_H:
			clean=not clean
			ui.queue_redraw()
		KEY_R:
			if scan_mode:inform("此处只有导游路线，没有实体引导绳")
			else:
				cave.set_guide_visible(not cave.guide_visible)
				inform("引导绳已显示" if cave.guide_visible else "引导绳已隐藏")
		KEY_C:
			film=not film
			inform("运动相机" if film else "直线镜头")
		KEY_V:
			mute=not mute
			mix.set_quiet(mute)
			inform("静音" if mute else "声音开启")
		KEY_G:toggle_survey()
		KEY_P:follow()
		KEY_T:turn()
		KEY_Q,KEY_E,KEY_X:
			if guided:
				end_glance()
				guided=false
				surveying=false
				clear_target(true)
			auto_trim=key==KEY_X
			var ambient=1.+depth*.097
			if auto_trim:
				trim=0.
				buoyant_velocity=0.
				inform("恢复自动配平")
			else:
				var change=.55 if key==KEY_E else -.55
				bcd_gas=clampf(4.+trim+change,1.,8.)*ambient
				if change>0.:pressure=maxf(0.,pressure-change*ambient/24.)
				inform("手动浮力   ·   X 恢复自动配平")
		KEY_W,KEY_A,KEY_S,KEY_D,KEY_CTRL,KEY_SPACE:
			if guided: follow()
		KEY_F8:photo=true
		KEY_F9:recorder.request(OS.get_system_dir(OS.SYSTEM_DIR_MOVIES).path_join("Below"))

func _notification(what):
	if what==NOTIFICATION_WM_CLOSE_REQUEST and not closing:shutdown()
	if state=="live" and what in [NOTIFICATION_WM_WINDOW_FOCUS_OUT,NOTIFICATION_APPLICATION_FOCUS_OUT]:
		if qa!=null or recorder.playing or args.has("movie"):return
		# Focus can change without an app pause, including during export.
		# Drop gestures even if the OS never delivers the release.
		if what==NOTIFICATION_APPLICATION_FOCUS_OUT and recorder.job<=0:
			hold("pause")
		else:
			end_glance()
			aiming=false

func shutdown():
	if closing:return
	closing=true
	mix.finish()
	await get_tree().create_timer(.32,true).timeout
	get_tree().quit()

# Limit the requested motion before collision detection. The scan has
# open edges, including at its extremities. Closest points on the finite
# polyline also cap the playable volume beyond both ends.
func constrain_scan_motion(dt:float):
	var target=body.position+body.velocity*dt
	var near=cave.nearest(target,true)
	if near.x<=SCAN_RADIUS:return
	var center=cave.point(near.y)
	body.velocity=(center+(target-center).limit_length(SCAN_RADIUS)-body.position)/dt

# The guided POV operator estimates parallax from a ring of rays in
# the travel frame. A glance or a sweep of the lamp cannot accelerate
# the diver. These distances describe the collision shell, not the
# camera depth buffer, so recording and live playback share one clock.
var dwell_start := -10.
var next_range_sample := 0.
var room_rate := .43
var cruise_target := .46
var momentum := .46
var impulse := 0.
var mount_offset := Vector3.ZERO
var mount_rate := Vector3.ZERO
var head_response := Vector3.ZERO
var head_velocity := Vector3.ZERO

# Let the camera respond in the mask frame during an ordinary guided
# pass. Keep a little of the previous head orientation through a turn.
var mount_mix45:=0.
var previous_yaw45:=0.
var tilt_hold45:=0.

func reset_glide():
	reset_load98()
	mount_mix45=0.
	previous_yaw45=0.
	tilt_hold45=0.
	next_range_sample=0.
	room_rate=.43
	cruise_target=.46
	momentum=.46
	impulse=0.
	mount_offset=Vector3.ZERO
	mount_rate=Vector3.ZERO
	head_response=Vector3.ZERO
	head_velocity=Vector3.ZERO

func sample_passage(direction:Vector3):
	var side=direction.cross(Vector3.UP).normalized()
	var rise=side.cross(direction)
	var weighted=0.
	var weight=0.
	for k in 12:
		var a=(float(k)+.33)*TAU/12.
		var delta=(side*(1.06*cos(a))+rise*(.622*sin(a)))*(.74 if k%2==1 else 1.)
		var hit=ray(body.position,(direction+delta).normalized(),9.)
		var z=dot_depth(direction,hit)
		var w=.76+.24*absf(cos(a))
		weighted+=w/clampf(z,.64,6.2)
		weight+=w
	room_rate=weighted/weight
	# Target fractional expansion per second before allowing for the
	# inspection dwell and the varying angle between view and motion.
	cruise_target=clampf(.226/maxf(room_rate,.18),.308,.625)

func dot_depth(direction:Vector3,hit:Dictionary)->float:
	if not hit:return 9.
	return direction.dot(hit.position-body.position)

func glide_speed(dt:float,look:Vector3)->float:
	if clock>=next_range_sample:
		sample_passage(look)
		next_range_sample=clock+.14
	var rhythm=1.+.083*drift(clock*.21-21.)+.061*drift(cursor*.26+7.)
	# Cancelling a gaze with either mouse button must not cancel
	# the ongoing glide. Only a route change or a new stop resets it.
	var age=clock-dwell_start
	var settle=smoothstep(.13,1.22,age)*(1.-smoothstep(2.07,3.57,age))
	var pause=1.-settle*(.256+.121*clampf(attention.length()*2.,0.,1.))
	var fast=1. if boosted else 0.
	var desired=lerpf(cruise_target*rhythm*pause,.98,fast)
	var phase=fposmod(stroke/TAU+.29,1.)
	# Brief power impulse then a much longer passive glide. Each
	# smoothstep ramp has half its interval in area. The pulse area is .236.
	var push=smoothstep(.108,.296,phase)*(1.-smoothstep(.321,.555,phase))
	var torque=push/.236
	# Thrust compensates drag at the target speed in the mean. A small
	# proportional term controls the recovery from a turn or an inspection.
	var thrust=(.19+.81*torque)*desired*desired
	var accel=.72*(thrust-momentum*momentum)+.59*(desired-momentum)
	momentum=clampf(momentum+dt*accel,.18,1.36)
	impulse=lerpf(impulse,accel,1.-exp(-dt*6.4))
	return momentum*cruise

# The housing follows the mask, with a small compliant movement
# relative to it. Subtract the slow component of the excitation;
# actual rotation is integrated by the same damped spring as before.
func housing_load(t:float) -> float:
	return drift(t)-.5*(drift(t-.68)+drift(t+.68))

func housing_response(dt:float):
	# Low-amplitude angular corrections at the camera mount. Damped
	# response to the stroke, the torso turning, and asymmetrical trim.
	var q=.6+.4*effort
	var excite=Vector3(.0075*drift(clock*3.59+26.)+.0028*drift(clock*6.01+9.),
			.0082*drift(clock*3.87+63.)+.0032*drift(clock*5.19+16.),
			.0057*drift(clock*2.98+71.)+.0016*drift(clock*5.39+39.))
	var drive=Vector3(-.022*impulse,.012*impulse*drift(clock*.76),.027*impulse)
	var goal=excite*q+drive-Vector3(.022*pan.y,.026*pan.x,.004*pan.x)
	if state=="live" and guided and not looking and not aiming and not scan_mode and not args.has("matched-motion"):
		var trim=Vector3(0.91*housing_load(clock*6.46+19.6),housing_load(clock*6.93+52.3),0.)
		var correction=clampf((mount_mix-.27)/.73,0.,1.)
		goal+=trim*(.0042*q*correction)
	var w=22.
	mount_rate+=dt*(w*w*(goal-mount_offset)-1.48*w*mount_rate)
	mount_offset+=mount_rate.limit_length(.28)*dt
	# Resolve the head's compliance separately from navigation. The
	# shoulder carrying the lamp resists one half of the recovery. The
	# short compression at the start of a kick pitches the housing down.
	var target=Vector3.ZERO
	if guided and film and state=="live" and not looking and not aiming:
		var loaded=smoothstep(.14,.48,momentum+.11*effort)
		var lift=sin(TAU*breathe-1.52)
		var sweep=sin(stroke-.81)
		var pull=clampf(impulse,-.47,.63)
		var turn_rate=pan.limit_length(.37)
		var weight=.65+.35*cos(TAU*breathe+.45)
		# A brief lead in the direction of the next fixation. During
		# dwell suppress the alternating fin reaction, retain lift.
		var age=clock-dwell_start
		var fixation=smoothstep(.25,1.12,age)*(1.-smoothstep(2.31,3.74,age))
		var reaction=loaded*(1.-.47*fixation)
		var glance_rate=Vector2(turn_rate.x*(.155 if turn_rate.x>0. else .102),turn_rate.y*.115)
		var carried=reaction*(.048*sweep*(1.+.23*lift)+.019*weight*cos(stroke*2.-.87))
		var nod=reaction*(.023*cos(stroke-.14)-.12*pull)+.012*lift*loaded
		target=(1.30*Vector3(nod+glance_rate.y,carried+glance_rate.x,.095*carried)).limit_length(.092)
	var stiffness=12.
	head_velocity+=dt*(stiffness*stiffness*(target-head_response)-1.58*stiffness*head_velocity)
	head_response+=dt*head_velocity.limit_length(.60)



func _physics_process(dt):
	if recorder.playing:
		if not cave.ties_built:cave.tie_off()
		return
	if not scan_mode and lowering.is_empty():plan_clearance()
	if qa!=null:qa.before_tick(dt)
	if get_tree().paused:return
	if not cave.ties_built:cave.tie_off()
	clock+=dt
	breathe=fposmod(breathe+dt/(5.95-effort*1.61+.17*sin(clock*.18)),1.)
	if state=="title":
		yaw=wish.x+sin(clock*.19)*.165
		pitch=wish.y+.10*cos(clock*.27)
		pose(dt)
		return
	note_time-=dt
	contact=move_toward(contact,0.,dt*1.7)
	var fwd=Vector3(-sin(yaw)*cos(pitch),sin(pitch),-cos(yaw)*cos(pitch))
	var right=Vector3(cos(yaw),0,-sin(yaw))
	boosted=Input.is_physical_key_pressed(KEY_SHIFT) and qa==null
	var v=Vector3.ZERO
	var dir=1 if not back else -1
	if guided and pov:
		stroke+=dt*(2.07+effort*.93+.37*drift(clock*.315+21.)+.32*drift(clock*.61-77.))
	else:
		stroke+=dt*(3.42+effort*1.21+.59*drift(clock*.71))
	if pov:
		if not guided:impulse*=exp(-dt*7.6)
		housing_response(dt)
	if guided:
		var look=heading(cursor)
		if not looking:
			glance=glance.lerp(Vector2.ZERO,1.-exp(-dt*4.8))
			if glance.length()<.0003:glance=Vector2.ZERO
		inspect_wall(dt,look)
		attention=sight_line(cursor)
		if surveying:attention=attention*.36+explore_head
		if pov:
			var side_view=.214*drift(clock*.202+(45. if scan_mode else 17.6))
			var tilt_view=.068*drift(clock*.34+79.)
			attention=Vector2(side_view,tilt_view)*(.29 if surveying else 1.)+explore_head
		gaze=Vector2(.092*drift(clock*.54+17.),.073*drift(clock*.63+6.))+attention+glance
		wish.x=atan2(-look.x,-look.z)+gaze.x
		wish.y=clampf(asin(look.y)+gaze.y,-1.49,1.49)
		var gap=body.position.distance_to(guided_point(cursor))
		var speed=(1.55 if boosted else 1.022)*cruise*(1.+.113*drift(clock*.49)-.83*attention.length())
		if scan_mode:speed*=.895+.082*drift(cursor*.18+39.)
		if pov:speed=glide_speed(dt,look)
		var drive_phase=1. if pov else 1.+.136*sin(stroke)+.041*sin(stroke*2.-.7)
		var align=smoothstep(-.38,.72,look.dot(fwd))
		cursor=clampf(cursor+dir*dt*speed*align*(1.-smoothstep(.34,.88,gap))*drive_phase,BEGIN,END)
		v=(guided_point(cursor)-body.position)*4.2
		v=v.limit_length(maxf(1.48,speed*1.3))
		assist_stuck=assist_stuck+dt if gap>.76 else 0.
		if assist_stuck>3.5:
			end_glance()
			guided=false
			surveying=false
			clear_target(true)
			inform("岩壁阻挡   ·   已切换为自由潜游" if scan_mode else "岩壁阻挡   ·   请手动靠近主绳")
		if cursor>=END-.035 and not back:turn()
		elif scan_mode and cursor<=BEGIN+.035 and back:turn()
	else:
		steer=Vector3(key_axis(KEY_D,KEY_A),key_axis(KEY_SPACE,KEY_CTRL),key_axis(KEY_W,KEY_S))
		if qa!=null:steer=qa.steer
		if qa==null:
			wish.x+=key_axis(KEY_LEFT,KEY_RIGHT)*dt*1.5
			wish.y=clampf(wish.y+key_axis(KEY_UP,KEY_DOWN)*dt*1.25,-1.49,1.49)
		var drive=(fwd*steer.z+right*steer.x*.74+Vector3.UP*steer.y*.73).limit_length(1.)
		v=drive*(1.65 if boosted else 1.02)*(.94+.26*sin(stroke))
		# Gas in the bladder expands on ascent. In manual mode integrate a
		# volume imbalance as acceleration, including velocity-squared drag.
		if not auto_trim:
			trim=clampf(bcd_gas/(1.+depth*.097),.6,8.)-4.
			var force=.093*(trim+.31*sin(TAU*breathe-1.4))
			buoyant_velocity+=dt*(force-buoyant_velocity*(.18+.83*absf(buoyant_velocity)))
		v+=Vector3.UP*(buoyant_velocity+.045*sin(breathe*TAU-.75))
		var current=(cave.point(near_line.y-.6,int(near_line.z))-cave.point(near_line.y+.6,int(near_line.z))).normalized()
		v+=current*(.037+.02*sin(clock*.66))
	var delta_y=wrapf(wish.x-yaw,-PI,PI)
	var rate=1.-exp(-dt*(3.65 if guided else FREE_LOOK_RATE))
	var delta_h=delta_y*rate
	if guided:delta_h=clampf(delta_h,-1.27*dt,1.27*dt)
	yaw+=delta_h
	var delta_p=(wish.y-pitch)*rate
	if guided:delta_p=clampf(delta_p,-.83*dt,.83*dt)
	pitch+=delta_p
	if guided:guide_pan=Vector2(delta_h,delta_p)/dt
	pan=pan.lerp(Vector2(delta_h,delta_p).limit_length(dt*2.8)/dt,1.-exp(-dt*9.))
	lean=lerpf(lean,clampf(pan.x*.059-.049*right.dot(v),-.108,.108),1.-exp(-dt*3.))
	effort=lerpf(effort,minf(1.,v.length()*.61),1.-exp(-dt*1.6))
	var last=body.position
	body.velocity=body.velocity.lerp(v,1.-exp(-dt*(7.8 if guided else 1.94)))
	if scan_mode:constrain_scan_motion(dt)
	var before=body.velocity
	body.move_and_slide()
	if not scan_mode:body.position.y=minf(body.position.y,-.24)
	swum+=last.distance_to(body.position)
	depth=-body.position.y
	peak=maxf(peak,depth)
	for i in body.get_slide_collision_count():
		var hit=body.get_slide_collision(i)
		var impact=-hit.get_normal().dot(before)
		if impact>.32 and contact<=.01:
			cue("impact")
			contact=minf(.8,impact)
		if hit.get_normal().y>.38 and effort>.15:disturb(hit.get_position(),dt*3.3)
	if effort>.24:
		var floor_hit=ray(body.position,Vector3.DOWN,.76)
		if floor_hit:disturb(floor_hit.position,effort*dt*1.85)
	silt=0.
	sediment=Vector4.ZERO
	var strongest=0.
	for i in range(plumes.size()-1,-1,-1):
		var cloud=plumes[i]
		cloud.density-=dt*.052
		cloud.point.y+=dt*.047
		if cloud.density<=0:
			plumes.remove_at(i)
		else:
			var influence=cloud.density*exp(-.39*body.position.distance_squared_to(cloud.point))
			silt+=influence
			if influence>strongest:
				strongest=influence
				sediment=Vector4(cloud.point.x,cloud.point.y,cloud.point.z,cloud.density)
	silt=minf(silt,1.)
	near_line=cave.nearest(body.position)
	var main=near_line if near_line.z==0 else cave.nearest(body.position,true)
	if main.x<2.5:farthest=maxf(farthest,main.y)
	# Nominal twin 12 L cylinders. Workload changes surface-normalised consumption.
	pressure=maxf(0.,pressure-dt*(15.6+13.4*effort*effort)*(1.+depth*.097)/(60.*24.))
	if pressure<65 and not low:
		low=true
		cue("low")
		inform("气压偏低")
	if int(clock)>last_sec:
		last_sec=int(clock)
		log_depth.append(depth)
	if pressure<=0.:hold("empty")
	elif not scan_mode and farthest>17. and (body.position.distance_to(cave.point(BEGIN))<1.25 or (body.position.z<5 and depth<1.15)):hold("finish")
	elif not scan_mode and not guided and not back and main.y>END-.8 and main.x<1.7:turn()
	if not scan_mode and next_marker<4 and farthest>=[44.56,127.43,188.38,292.91][next_marker]:
		inform(["ML 07     ·     主绳起点","ML 24     ·     大厅环线","ML 35     ·     最深测站","ML 57     ·     主绳终点"][next_marker])
		next_marker+=1
		cue("marker")
	pose(dt)
	recorder.sample()

func key_axis(positive,negative):
	return int(Input.is_physical_key_pressed(positive))-int(Input.is_physical_key_pressed(negative))

func disturb(p:Vector3,amount:float):
	for cloud in plumes:
		if cloud.point.distance_to(p)<1.05:
			cloud.density=minf(1.25,cloud.density+amount)
			return
	plumes.append({"point":p+Vector3.UP*.36,"density":amount})

func ray(pt:Vector3,dir:Vector3,amount:float):
	var query=PhysicsRayQueryParameters3D.create(pt,pt+amount*dir)
	query.exclude=[body.get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(query)

func follow_head45(dt:float,active:bool,handheld:float):
	var torso:Vector3=eye.rotation
	var local:Vector3=(mount_offset+head_response)*handheld
	# Downward gaze turns world yaw into camera roll. Transport just the
	# recent part of that turn around the viewing axis, then relax. The
	# bounded angle keeps long bends and reversals from accumulating tilt.
	var turn:float=wrapf(torso.y-previous_yaw45,-PI,PI)
	previous_yaw45=torso.y
	if active and mount_mix45>0. and dt>0. and dt<.08:
		tilt_hold45+=clampf(.95*sin(torso.x)*turn,-.45*dt,.45*dt)
	tilt_hold45*=exp(-dt/.87)
	# No prior frame exists after a fresh dive or teleport.
	mount_mix45=1. if active and eye.last_time<0. else move_toward(mount_mix45,1. if active else 0.,dt*2.4)
	if mount_mix45==0.:
		tilt_hold45=0.
		eye.rotation=torso+local
		return
	var prior:=Basis.from_euler(torso+local)
	torso.z+=.11*tanh(tilt_hold45/.11)
	# The shoulders pitch into a stroke. The head counters a little of
	# the shoulder roll while the neck stays free to turn.
	local.x+=.017*tanh(head_response.x/.044)
	local.z-=.21*head_response.y
	var on_mask:=Basis.from_euler(torso)*Basis.from_euler(local)
	eye.basis=on_mask if mount_mix45==1. else prior.slerp(on_mask,smoothstep(.0,1.,mount_mix45))

# Free swimming has no guide's speed servo. Use the actual change in
# velocity, breath and wrist load to drive the shoulders. A second,
# compliant degree of freedom lets the mask move relative to the light.
var shoulder98:=Vector3.ZERO
var mask98:=Vector3.ZERO
var mask_speed98:=Vector3.ZERO
var water_speed98:=Vector3.ZERO
var last_speed98:=Vector3.ZERO
var primed98:=false

func reset_load98():
	shoulder98=Vector3.ZERO
	mask98=Vector3.ZERO
	mask_speed98=Vector3.ZERO
	water_speed98=Vector3.ZERO
	last_speed98=Vector3.ZERO
	primed98=false

func free_load98(dt:float,velocity:Vector3,arm_rate:Vector3):
	if dt<=0. or state!="live":return
	# No acceleration at first sample or across a cut. Filter in world
	# space so a change of gaze cannot inject a spurious kick.
	if not primed98 or dt>.08:
		reset_load98()
		primed98=true
		last_speed98=velocity
	var acc:Vector3=((velocity-last_speed98)/dt).limit_length(1.48)
	last_speed98=velocity
	water_speed98=water_speed98.lerp(acc,1.-exp(-dt*8.))
	var support:=Vector3.ZERO
	var nod:=Vector3.ZERO
	if film and not guided:
		var frame:=Basis.from_euler(Vector3(pitch,yaw,0.)).transposed()
		var local:Vector3=frame*velocity
		var force:Vector3=frame*water_speed98
		var drive:=smoothstep(.06,.86,velocity.length())*smoothstep(.018,.39,effort)
		var push:=drive*clampf(-local.z*1.62,-1.,1.)
		# The same fin cycle as linear propulsion. Pitch loads on the
		# power stroke. Yaw and roll peak later as the feet recover.
		var power:=push*cos(stroke+.17)
		var sweep:=push*sin(stroke-.55)
		var limb:=clampf(-force.z,-.70,.70)
		var inhale:=smoothstep(.02,.45,breathe)*(1.-smoothstep(.48,.85,breathe))
		var vent:=smoothstep(.48,.60,breathe)*(1.-smoothstep(.76,.88,breathe))
		var lift:=inhale-.46
		var unload:=1.-.39*smoothstep(.1,1.5,pan.length())
		var carry:=1.-.54*smoothstep(.16,.78,arm_rate.length())
		var bank:float=clampf(force.x+.31*local.x,-.60,.60)
		# Keep aiming precise. Limit the extra tilt before the steepest
		# look-up, where the existing elbow solution uses camera roll.
		support=Vector3(.024*lift-.018*power-.021*limb+.016*force.y,
				(.020+.006*lift)*sweep-.021*bank,
				.012*lift-.021*sweep-.025*bank)
		support*=unload*(.42+.58*carry)
		support.x*=1.-smoothstep(1.30,1.45,absf(pitch))
		support=support.limit_length(.048)
		# Acceleration at the regulator and changing wrist tension move
		# the mask, while the lamp follows the shoulders. Pan is already
		# the filtered controller rate, never a render-frame difference.
		var turn:=Vector3(pan.y,pan.x*cos(pitch),-pan.x*sin(pitch))
		var arm:=arm_rate.limit_length(.9)
		nod=Vector3(.011*lift-.010*vent-.014*power-.008*arm.x,
				.011*sweep+.008*limb-.011*arm.y,
				.020*power-.010*vent+.013*limb-.012*arm.z)
		nod=(nod*unload-.022*turn).limit_length(.042)
	elif shoulder98==Vector3.ZERO and mask98==Vector3.ZERO and mask_speed98==Vector3.ZERO:
		return
	# Integrate the support drag and a critically damped angular spring
	# analytically. Both remain continuous across film and guide toggles.
	shoulder98=shoulder98.lerp(support,1.-exp(-dt*10.))
	var omega:=14.
	var gap:=mask98-nod
	var slope:=mask_speed98+gap*omega
	var decay:=exp(-dt*omega)
	mask98=nod+(gap+slope*dt)*decay
	mask_speed98=(mask_speed98-slope*(omega*dt))*decay
	if support==Vector3.ZERO and nod==Vector3.ZERO and shoulder98.length_squared()+mask98.length_squared()+mask_speed98.length_squared()<1.e-12:
		shoulder98=Vector3.ZERO
		mask98=Vector3.ZERO
		mask_speed98=Vector3.ZERO

func seat_mask98():
	# Do not turn the beam a second time with the mask. Re-express the
	# tested emitter and grip in the final camera coordinates, keeping
	# the port's world position and axis unchanged for shadows and DXR.
	if mask98==Vector3.ZERO:return
	var relative:=Basis.from_euler(mask98)
	eye.basis=(eye.basis*relative).orthonormalized()
	eye.lamp.transform=(Transform3D(relative.transposed(),Vector3.ZERO)*eye.lamp.transform).orthonormalized()


var mount_mix := 1.
func pose(dt:float):
	var target_mix=1. if film else .27
	# Blend only across a C switch, never across a new dive or teleport.
	if not pov or eye.last_time<0.:
		mount_mix=target_mix
	else:
		mount_mix=move_toward(mount_mix,target_mix,dt*2.3)
	var handheld=mount_mix
	var passing=pov and guided and not surveying and state=="live" and film
	var free_view=passing and not looking and not aiming and mode!=2
	var age_rim=clock-selected_at
	var wanted=Vector2.ZERO
	if free_view and rim_valid and age_rim<5.65:
		var local=Basis.from_euler(Vector3(pitch,yaw,0.)).transposed()*(rim_point-body.position)
		var visible=smoothstep(.84,2.12,-local.z)
		var glance_at_rim=visible*smoothstep(.53,1.94,age_rim)*(1.-smoothstep(3.21,5.65,age_rim))
		var rel=Vector2(atan2(-local.x,-local.z),asin(clampf(local.normalized().y,-1.,1.)))
		wanted=rel.limit_length(.53)*.72*glance_at_rim
		wanted.y=clampf(wanted.y,-1.49-pitch,1.49-pitch)
	# The housing leads the torch on approach. Track the physical patch
	# with the same rate-limited neck as the smaller inspection glances.
	var watch38=0.
	if mirror38 and free_view and not back:
		watch38=smoothstep(270.03,271.78,cursor)*(1.-smoothstep(273.51,274.64,cursor))
		if watch38>0.:
			var upward38=body.position.direction_to(roof38)
			var angle38=Vector2(wrapf(atan2(-upward38.x,-upward38.z)-yaw,-PI,PI),asin(clampf(upward38.y,-1.,1.))-pitch)
			wanted=wanted.lerp((angle38*.914).limit_length(1.23),watch38)
			wanted.y=clampf(wanted.y,-1.49-pitch,1.49-pitch)
	check_guide(dt,free_view)
	if check_head>0.:
		var bearing:Vector3=body.position.direction_to(check_point)
		var align:=Vector2(wrapf(atan2(-bearing.x,-bearing.z)-yaw,-PI,PI),asin(clampf(bearing.y,-1.,1.))-pitch)
		wanted=wanted.lerp(align.limit_length(.43)*.68,check_head)
		wanted.y=clampf(wanted.y,-1.49-pitch,1.49-pitch)
	if not guided and (neck!=Vector2.ZERO or neck_speed!=Vector2.ZERO):
		# Only the residual roll and lateral offset remain after transfer.
		neck*=exp(-dt*8.1)
		neck_speed*=exp(-dt*8.1)
		if neck.length_squared()+neck_speed.length_squared()<1.e-10:
			neck=Vector2.ZERO
			neck_speed=Vector2.ZERO
	elif neck.length_squared()>1.e-10 or neck_speed.length_squared()>1.e-10 or wanted!=Vector2.ZERO:
		# The swimmer lets the light reach the ledge before turning the head.
		# Damping is independent of the existing body steering and free look.
		var speed=4.5 if free_view else 8.1
		neck_speed+=dt*((wanted-neck)*speed*speed-2.*speed*neck_speed)
		neck_speed=neck_speed.limit_length(.42)
		neck+=dt*neck_speed
	else:
		neck_speed=Vector2.ZERO
		neck=Vector2.ZERO
	var heave=sin(TAU*breathe-.73)
	var roll=(lean+.038*drift(clock*.51-82.)+.016*drift(clock*1.82+8.)+.017*effort*sin(stroke-.4)+.0041*drift(clock*4.3))*handheld
	var tilt=.011*heave+.006*effort*cos(stroke)+.009*drift(clock*2.4)+.013*contact*sin(clock*39.)
	var swivel=.012*drift(clock*1.71-72.)+.006*effort*sin(stroke+.46)+.002*drift(clock*4.6+39.)
	# Fin reactions are strongest during acceleration. As the diver
	# coasts, a small shift at the neck lags the turn of the body.
	var glide=clampf(body.velocity.length(),0.,1.22)*effort
	var sweep=.0084*glide*sin(stroke-.71)
	var bank_angle=.0095*glide*sin(stroke-1.37)
	var offset=neck if guided else Vector2.ZERO
	eye.rotation=Vector3(pitch+tilt*handheld+offset.y,yaw+(swivel+sweep)*handheld+offset.x,roll+bank_angle*handheld+.057*neck.x+.082*neck_speed.x)
	if pov:
		if use_sweep40 and not mirror38 and not scan_mode:
			follow_head45(dt,free_view,handheld)
			free_load98(dt,body.velocity,eye.arm_speed)
			if shoulder98!=Vector3.ZERO:eye.basis=(eye.basis*Basis.from_euler(shoulder98)).orthonormalized()
		else:
			eye.rotation+=(mount_offset+head_response)*handheld
	eye.position=body.position+Vector3.UP*(.019*heave+.007*effort*sin(stroke))+eye.basis.x*(.014*drift(clock*.74)+.009*effort*cos(stroke)+.013*glide*sin(stroke-1.23))
	if pov:
		# Near the centre of rotation, yaw and pitch still move the camera
		# sideways on a short lever arm. Keep offsets within the guide margin.
		eye.position+=handheld*(eye.basis.x*(-.099*neck.x-.042*pan.x-.105*(mount_offset.y+head_response.y))+eye.basis.y*(.086*neck.y+.036*pan.y+.105*(mount_offset.x+head_response.x))).limit_length(.059)
	if is_inside_tree():
		var reach=1.
		if not pov:
			var near_hit=ray(eye.position,eye.basis*eye.lamp.LENS.normalized(),1.)
			if near_hit:reach=near_hit.position.distance_to(eye.position)
		var scan=Vector2(.039*drift(clock*.82+6.),.032*drift(clock*.94-12.))
		if guided:
			if not pov:scan+=sight_line(cursor+(.33 if not back else -.33))*.83
			elif not surveying:
				# Aim across the passage independently from head motion.
				scan-=.46*attention
				scan+=Vector2(.116*drift(clock*.425+20.),.083*drift(clock*.48+36.))
				if not scan_mode:
					# Wrist rotates freely on the glide back to the guide.
					scan+=Vector2(.221*drift(clock*.374+61.75),.112*drift(clock*.31+74.6))
			# The camera is head mounted. The wrist follows a glance partway.
			if surveying:scan=scan*.24+explore_lamp
			scan-=glance*.29
			scan+=Vector2(.104*drift(clock*.91+81.),.086*drift(clock*.84+32.))
		elif state=="title":scan+=Vector2(.134*drift(clock*.59+81.),.074*drift(clock*.53+32.))
		if guided and (surveying or pov) and not looking and not aiming and mode!=2:
			# Account for the wrist's offset from the eye and anticipate the
			# translation during the spring response. Leave a little hand drift.
			var age=clock-selected_at
			var lock=smoothstep(.12,.99,age)*(1.-smoothstep(2.55,3.81,age))
			if pov and not surveying:
				var release=2.28+.49*knot(12.+visits)
				if free_view and release_span44>0. and not rim_valid:
					var lower:float=release-release_lead44
					lock=smoothstep(.0,sweep_time40,age)*(1.-smoothstep(lower,lower+release_span44,age))
				else:
					lock=smoothstep(.0,sweep_time40,age)*(1.-smoothstep(release+.09,release+1.46,age))
				if not scan_mode:lock*=.89
			if lock>0.:
				var source=eye.lamp.transform*eye.lamp.LENS
				var to_patch=eye.to_local(observed-body.velocity*.16)-source
				var target=to_patch.normalized()
				lock*=smoothstep(.66,1.26,to_patch.length())*smoothstep(.24,.72,-target.z)
				var seek=Vector2(atan2(-target.x,-target.z)-.093,asin(target.y)+.05)-pan*.05
				scan=scan.lerp(seek.limit_length(.71),.945*lock)
			if free_view and rim_valid and age_rim<5.12:
				# After checking the sand carry the beam up the bank. Reproject
				# the fixed rock point for lamp parallax and the spring delay.
				var shifted=eye.to_local(rim_point-body.velocity*.18)-eye.lamp.transform*eye.lamp.LENS
				var aim=shifted.normalized()
				var trace=smoothstep(.26,1.56,age_rim)*(1.-smoothstep(3.06,5.12,age_rim))
				trace*=smoothstep(.73,1.74,-shifted.z)*smoothstep(.24,.71,-aim.z)
				var along=Vector2(atan2(-aim.x,-aim.z)-.093,asin(aim.y)+.05)-pan*.05
				scan=scan.lerp(along.limit_length(.75),.921*trace)
		if check_light>0.:
			var socket:Vector3=eye.lamp.transform*eye.lamp.LENS
			var point:Vector3=eye.to_local(check_point-body.velocity*.15)-socket
			var aim:Vector3=point.normalized()
			var seek:=Vector2(atan2(-aim.x,-aim.z)-.093,asin(clampf(aim.y,-1.,1.))+.05)
			var cover:=smoothstep(.38,.77,-aim.z)*smoothstep(.52,1.25,point.length())
			scan=scan.lerp(seek.limit_length(.71),.96*cover*check_light)
		if watch38>.001:
			var glass38=eye.lamp.transform*eye.lamp.LENS
			var spot38=roof38+Vector3(.117*drift(clock*.61),0.,.14*drift(clock*.59+13.))
			var point38=(eye.to_local(spot38)-glass38).normalized()
			var direct38=Vector2(atan2(-point38.x,-point38.z)-.093,asin(clampf(point38.y,-1.,1.))+.05)-pan*.05
			scan=scan.lerp(direct38.limit_length(.69),.884*watch38*smoothstep(.23,.74,-point38.z))
		if not aiming:wrist=wrist.lerp(Vector2.ZERO,1.-exp(-dt*5.4))
		scan=scan*(1.-.9*smoothstep(.02,.22,wrist.length()))+wrist
		eye.aim(dt,clock,breathe,stroke,effort,(pan+neck_speed if guided else pan),scan,reach,pov,film,aiming)
		if pov and use_sweep40 and not mirror38 and not scan_mode:seat_mask98()
		var emitter=eye.lamp.to_global(eye.lamp.LENS)
		var axis=emitter.direction_to(eye.lamp.to_global(eye.lamp.AIM))
		if use_sweep40 and not scan_mode and not mirror38:
			if free_view:track_sweep40(axis,dt)
			else:reset_sweep40()
		var hit=ray(emitter,axis,15.)
		focus=hit.position.distance_to(emitter) if hit else 15.
		# Measure incident light over the hotspot, reducing single-ray jumps
		# when crossing the silhouette of an overhang. Keep central focus
		# for the shadowed bounce and the end of the volume.
		var weight=2.2/(.6+focus*focus)
		for v in [eye.basis.x,eye.basis.y,-eye.basis.x,-eye.basis.y]:
			var side=ray(emitter,(axis+v*.132).normalized(),15.)
			weight+=1./(.6+(side.position.distance_squared_to(emitter) if side else 225.))
		meter=sqrt(maxf(.0,6.2/weight-.6))

func _process(dt):
	if audit_view37:view_cost37()
	eye.rt.poll(eye)
	if recorder.playing:
		recorder.render()
		return
	recorder.poll()
	if not get_tree().paused:
		eye.water.set_shader_parameter("cloud",sediment)
		eye.update_view(dt,clock,breathe,effort,silt,mode,pan,film,focus,meter)
		mix.tick(dt,breathe,effort,silt)
	if ui:ui.queue_redraw()
	if qa!=null:qa.frame()
	if photo:
		photo=false
		var path=OS.get_system_dir(OS.SYSTEM_DIR_PICTURES).path_join("Below-%d.png"%int(Time.get_unix_time_from_system()*1000))
		var err=get_viewport().get_texture().get_image().save_png(path)
		inform("已保存到图片文件夹" if err==OK else "保存失败")
