extends RefCounted
var sim
var route=false
var previous=false
var checks=0
var hits=0
var maxgap=0.
var tick_count=0
var probes=0
var tick=0
var shots=[6.,11.,18.,24.,33.,47.,69.,89.,125.,182.,234.,287.]
var steer=Vector3.ZERO
var output=""
var movie=false
var movie_end:=1080
var inspection=false
var deep=false
var screens=false
var controls=false
var max_silt=0.
var max_depth=0.
var moved=0.
var finished=false
var drain=0
var shutdown_time=0
func setup(s):
	sim=s
	output=s.args[s.args.size()-1]
	movie=s.args.has("movie")
	# Truncated camera comparisons need the same audio drain as the
	# full 36 s capture. Pass the actual count before the 16 tail frames.
	if movie:
		for flag in s.args:
			if flag.begins_with("movie-frames="):
				var length=flag.get_slice("=",1)
				if length.is_valid_int() and length.to_int()>0:movie_end=length.to_int()
	inspection=s.args.has("inspection")
	deep=s.args.has("deep")
	route=s.args.has("traverse")
	screens=s.args.has("screens")
	controls=s.args.has("controls")
	s.fresh(true)
	if controls:
		s.fresh(false)
		# A shallow bed below the survey line. Reach it using the actual
		# free-swim controller so a missed silt plume is caught by this test.
		s.locate(112.)
		return
	if screens:
		s.fresh(false,true)
		return
	s.clean=true
	if route:
		s.mix.set_quiet(true)
		return
	if movie and deep:
		s.locate(176.)
		s.next_marker=2
		s.toggle_survey()
		return
	s.locate(17. if inspection else (7. if movie else shots[0]))
func before_tick(dt):
	if finished or not route:return
	tick_count+=1
	if tick_count==2:
		var params=PhysicsShapeQueryParameters3D.new()
		params.shape=sim.body.get_child(0).shape
		params.exclude=[sim.body.get_rid()]
		for j in sim.cave.lines.size():
			var d=1.
			while d<sim.cave.meters[j][-1]:
				var p=sim.cave.point(d,j)
				for offset in [0.,.48]:
					params.transform=Transform3D(Basis.IDENTITY,p+Vector3.UP*offset)
					if sim.get_world_3d().direct_space_state.intersect_shape(params,1):
						print("OBSTRUCTED ",j," ",d," offset ",offset)
						hits+=1
					probes+=1
				d+=.125
		var distance=sim.BEGIN
		var dips=0
		var deepest=0.
		var edge=-1.
		while distance<=sim.END:
			var dip=sim.planned_dip(distance)
			if dip>0.:
				if edge<0.:edge=distance
				dips+=1
			elif edge>=0.:
				print("Low ceiling adjustment from ",edge," to ",distance," m")
				edge=-1.
			deepest=maxf(deepest,dip)
			for lift in [-sim.CHEST_RISE,0.,sim.CHEST_RISE]:
				var center=sim.guide_path(distance,lift-dip)
				params.transform=Transform3D(Basis.IDENTITY,center)
				if sim.get_world_3d().direct_space_state.intersect_shape(params,1):
					print("OBSTRUCTED guided ",distance," lift ",lift)
					hits+=1
				probes+=1
			distance+=.05
		print("Guide clearance samples with lowering ",dips," deepest ",deepest)
	if sim.state=="live":
		if sim.body.get_slide_collision_count():checks+=1
		maxgap=maxf(maxgap,sim.body.position.distance_to(sim.guided_point(sim.cursor)))
		if not sim.guided or sim.clock>(2290. if sim.pov else 730.):
			print("Stopped ",sim.clock," cursor ",sim.cursor," gap ",maxgap)
			sim.get_tree().quit(1)
		if sim.back!=previous:
			print("Reversal ",sim.cursor," @ ",sim.clock)
			previous=sim.back
		if tick_count%4500==0: print("progress ",sim.cursor)
func frame():
	tick+=1
	if finished:
		drain+=1
		if drain>=9 and Time.get_ticks_msec()>=shutdown_time:sim.get_tree().quit()
		return
	if screens:
		if tick%16==0:
			var label=sim.state
			sim.get_viewport().get_texture().get_image().save_png(output+"/"+label+".png")
			match tick:
				16:
					sim.fresh(false)
					sim.locate(18.)
				32:sim.hold("pause")
				48:sim.hold("map")
				64:sim.hold("finish")
				80:finish()
		return
	if route:
		if sim.state!="live":
			print("result ",sim.state," farthest ",sim.farthest," peak ",sim.peak," time ",sim.clock," distance ",sim.swum," air ",sim.pressure," maximum tracking error ",maxgap," collisions ",checks," / ",tick_count," probes ",probes," obstructed ",hits)
			if sim.state=="finish" and sim.farthest>292 and hits==0 and checks==0:finish()
			else:sim.get_tree().quit(1)
		return
	if controls:
		max_silt=maxf(max_silt,sim.silt)
		max_depth=maxf(max_depth,sim.depth)
		moved=maxf(moved,sim.swum)
		match tick:
			2:steer.z=1.
			40:
				steer=Vector3.DOWN
				sim.mode=1
			90:
				sim.mode=2
				sim.cue("light")
			105:
				sim.mode=0
				sim.cue("light")
			120:
				print("Silt capture at line 112m: ",sim.silt," depth ",sim.depth)
				if sim.silt<.5:push_error("Expected a plume from contact with the cave bed")
				steer=Vector3.UP
				sim.get_viewport().get_texture().get_image().save_png(output+"/silt.png")
			150:
				steer=Vector3.ZERO
				sim.recorder.request(output)
				print("Test controls max silt ",max_silt," max depth ",max_depth," swum ",moved)
			160:sim.hold("pause")
		if tick>162 and sim.recorder.job<=0:
			finish()
		return
	if movie and deep:
		if tick%30==0:print("ML35 frame ",tick," position ",sim.cursor," depth ",sim.depth," gaze ",sim.explore_head," lamp ",sim.explore_lamp)
		if tick==726:sim.mix.finish()
		return
	if movie and inspection:
		# Apply the same angular deltas as a left-button drag. The route,
		# camera, wrist dynamics, exposure and feedback remain live.
		var time=tick/30.
		var high=smoothstep(.88,4.83,time)*(1.-smoothstep(11.35,14.34,time))
		var look=Vector2(.195*sin(time*.91-.28)-.086,.72+.27*sin(time*.87-2.45))*high
		if time<13.4:
			sim.looking=true
			sim.drag_look((sim.glance-look)/.0023)
		else:sim.looking=false
		if tick==141 or tick==319 or tick==328:
			sim.mode=(sim.mode+1)%3
			sim.cue("light")
		if tick==486:sim.mix.finish()
		return
	if movie:
		if tick==1 and not sim.pov:sim.clean=false
		if tick==195:sim.clean=true
		if tick==movie_end+5:sim.mix.finish()
		return
	if tick%10==0:
		var i=int(tick/10)-1
		sim.get_viewport().get_texture().get_image().save_png(output+"/%d.png"%int(shots[i]))
		if i+1==shots.size():
			finish()
		else:
			sim.locate(shots[i+1])
func finish():
	sim.mix.finish()
	finished=true
	shutdown_time=Time.get_ticks_msec()+360
