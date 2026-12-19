extends SceneTree
# First person take. After spawn, only apply free-swim control inputs.
var sim
var path:String
var steer=Vector3.ZERO
var frames=[]
var csv:FileAccess
var last=-1.
var prev:Basis
var done=false
var ticks=0
var touches=0

var duration=80
# Progress along the measured line, elevation above the rope and lateral excursion toward -X.
var swim=[
 [0,243.18,.67,0],[3.9,245.65,.72,.08],[7.4,248.01,.72,-.14],
 [10.5,250.12,.66,-.03],[13.4,251.51,.67,.13],[16.4,253.82,.79,.19],[19.5,256.06,.76,-.075],
 [22.9,257.77,.74,-.21],[26.2,259.62,.88,.08],[29.6,261.21,.82,.15],
 [32.4,262.42,.935,-.03],[35,263.85,.92,-.23],[37.8,265.82,.75,-.19],
 [39.6,266.53,.685,-.03],[41.5,267.43,.81,.16],[45,270.3,.74,.025],
 [47.9,272.25,.714,.21],[51.,274.05,.657,.436],[53.7,275.52,.694,.06],
 [56.8,277.79,.73,-.17],[60.4,280.10,.62,.11],[62.7,281.13,.58,.25],
 [65.1,281.88,.60,.21],[67.5,282.52,.59,.034],[69.55,283.33,.58,.015],
 [72.25,285.09,.58,-.15],[75.3,287.19,.65,-.14],[78.25,289.22,.669,.04],[80,290.17,.66,.12]]
# Bearing along the survey, in degrees. The arches and the fork are the main subjects.
var look=[
 [0,8,-19],[3.8,13,-12],[5.42,24,-17],[6.3,23,-17],[8.36,4,-8],
 [9.8,-9,-12],[11.4,-14,-23],[12.13,-8,-21],[14.6,-7,-4],[15.6,-11,-7],
 [17.66,-41,2],[19.6,-57,1],[20.41,-52,5],[22.15,-22,-5],[23.7,-7,-3],
 [25.52,2,8],[27.76,9,16],[29.75,-7,4],[31.73,-12,7],
 [33.63,-22,28],[34.95,-35,39],[35.55,-38,37],[37.7,-16,-5],
 [38.9,-4,-22],[39.51,-2,-25],[40.52,7,-19],[42.3,2,0],[43.93,-5,7],[46,2,4],
 [47.35,8,0],[48.6,9,6],[49.66,22,28],[50.7,30,50],[51.03,30,52],
 [52.11,16,32],[53.38,-3,0],[54.67,-10,-14],[56.98,1,-7],
 [58.54,18,-3],[60.28,22,-5],[62.58,36,1],[63.31,34,2],
 [64.46,45,0],[66.5,63,1],[67.4,59,-3],[68.76,33,-17],[69.8,21,-23],
 [70.55,14,-18],[72.24,4,4],[74.04,10,8],[75.85,16,-3],[77.8,36,2],[79.35,45,1],[80,43,-1]]
# Lamp follows glances loosely. Scan over nearby gravel and point into the fork before turning.
var hand=[
 [0,-2,0],[3.78,-5,-4],[5.26,-13,3],[6.58,2,-4],[8.,10,-6],[10.77,8,1],
 [12.27,-6,2],[14.3,0,6],[15.58,9,6],[17.61,13,-5],[19.5,-3,-9],
 [20.57,-13,-2],[22.94,-5,4],[25.53,-8,-3],[26.7,2,-9],[28.88,9,0],
 [31.03,-4,5],[32.41,7,10],[34.1,12,2],[35.64,-12,-11],[36.68,-9,-13],
 [38.89,0,-4],[39.93,-5,0],[41.38,4,9],[43.81,6,0],[45.9,-6,-5],[47.,2,4],
 [48.43,-10,14],[49.5,0,4],[50.9,3,-6],[51.54,11,-14],[52.87,5,-2],
 [54.04,-2,-7],[55.82,-5,5],[57.44,-11,3],[59.64,8,4],[61.55,-3,-3],
 [63.2,-14,3],[65.13,-6,1],[66.83,1,-7],[67.6,12,-11],[69.86,4,0],
 [71.55,-4,6],[73.84,1,-6],[75.54,-6,-1],[77.56,-8,1],[79.48,4,-3],[80,4,-3]]

func _initialize():
	call_deferred("start")
func start():
	path=OS.get_cmdline_user_args()[-1]
	if FileAccess.file_exists(path) or Engine.physics_ticks_per_second!=90:quit(2);return
	sim=load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.set_disable_input(true)
	root.add_child(sim)
	current_scene=sim
	sim.qa=self
	sim.locate(swim[0][1])
	if sim.guided:sim.follow()
	sim.next_marker=3
	sim.set_light(1)
	sim.clean=true
	csv=FileAccess.open(path+".csv",FileAccess.WRITE)
	csv.store_csv_line(["frame","time","chainage","depth","mode","speed","swivel","pitch","roll","gain","look","check","effort","breath","cue","px","py","pz","xx","xy","xz","yx","yy","yz","zx","zy","zz","bearing","contacts","range","tx","ty","tz","silt","vx","vy","vz","deviation"])
func scalar(track,t,col):
	var i=0
	while i<track.size()-2 and t>track[i+1][0]:i+=1
	var a=track[maxi(i-1,0)]
	var b=track[i]
	var c=track[i+1]
	var d=track[mini(i+2,track.size()-1)]
	var h=float(c[0]-b[0])
	var x=clampf((t-b[0])/h,0.,1.)
	var m0=slope(a,b,c,col)
	var m1=slope(b,c,d,col)
	return lerpf(b[col],c[col],x*x*(3.-2.*x))+h*x*(1.-x)*((1.-x)*m0-x*m1)
func slope(a,b,c,k):
	if a==b or b==c:return 0.
	var u=(b[k]-a[k])/float(b[0]-a[0])
	var v=(c[k]-b[k])/float(c[0]-b[0])
	return 0. if u*v<=0. else 2.*u*v/(u+v)
func travel(t):
	return sim.cave.point(scalar(swim,t,1))+Vector3(-scalar(swim,t,3),scalar(swim,t,2),0.)
var wish_v=Vector3.ZERO
var deviation:float
func before_tick(dt):
	if done:return
	ticks+=1
	var t=sim.clock
	if sim.body.get_slide_collision_count()>0:
		touches+=1
		if touches%30==1:print("Contact ",t," ",sim.body.position)
	var dy=1.22*sim.drift(.75*t+31.)+.54*sim.drift(1.4*t+13.)
	var dp=1.04*sim.drift(.65*t-29.)+.31*sim.drift(2.07*t)
	var yaw=deg_to_rad(180.-scalar(look,t,1)+dy)
	var pitch=deg_to_rad(scalar(look,t,2)+dp)
	sim.wish=Vector2(yaw,pitch)
	var hand_goal=Vector2(deg_to_rad(scalar(hand,t,1)),deg_to_rad(scalar(hand,t,2)))
	sim.wrist=hand_goal*exp(5.4*dt)
	var fwd=Vector3(-sin(sim.yaw)*cos(sim.pitch),sin(sim.pitch),-cos(sim.yaw)*cos(sim.pitch))
	var right=Vector3(cos(sim.yaw),0.,-sin(sim.yaw))
	var delta=travel(t)-sim.body.position
	deviation=delta.length()
	var target=(travel(t+.52)-travel(t-.06))/.58+delta*1.48
	target.z+=.036
	var z=target.dot(Vector3(fwd.x,0.,fwd.z).normalized())/maxf(.31,cos(sim.pitch))
	z=clampf(z,-.82,.96)
	var y=clampf((target.y-fwd.y*z)/.73,-.98,.98)
	var x=clampf(target.dot(right)/.74,-.98,.98)
	var push=Vector3(x,y,z)
	var fin=.89+.22*sim.drift(.69*t+23.)+.17*sin(2.05*t+.31*sin(t*.82))
	steer=steer.lerp((push*fin).clamp(Vector3.ONE*-1.,Vector3.ONE),1.-exp(-dt*5.75))
func frame():
	if done or sim.recorder.frames.is_empty():return
	var a=sim.recorder.frames[-1]
	if a[1]==last:return
	if a.size()!=16 or not a[0].is_finite() or not a[13].is_finite() or not a[15] or not a[7] or a[10] or a[5]!=1 or sim.guided or not sim.cave.guide_visible or (last>0 and absf(a[1]-last-1./30.)>.000001):
		printerr("Bad take ",last," ",a[1]);done=true;quit(4);return
	last=a[1]
	var basis=a[0].basis
	var u=0. if frames.is_empty() else rad_to_deg(prev.get_rotation_quaternion().angle_to(basis.get_rotation_quaternion()))*30.
	prev=basis
	var sound=a[11].duplicate()
	for tag in ["marker","low","start"]:a[11].erase(tag)
	var row=[frames.size(),a[1],sim.cave.nearest(a[0].origin,true).y,-a[0].origin.y,a[5],sim.body.velocity.length(),u,rad_to_deg(asin(-basis.z.y)),rad_to_deg(basis.get_euler().z),a[9],sim.explore_head.length(),sim.check_head,a[3],a[2],str(sound)]
	for v in [a[0].origin,basis.x,basis.y,basis.z]:row.append_array([v.x,v.y,v.z])
	var axis=sim.eye.lamp.to_global(sim.eye.lamp.LENS).direction_to(sim.eye.lamp.to_global(sim.eye.lamp.AIM))
	var vel=sim.body.velocity
	row.append_array([rad_to_deg(atan2(basis.z.x,-basis.z.z)),touches,sim.focus,axis.x,axis.y,axis.z,sim.silt,vel.x,vel.y,vel.z,deviation])
	csv.store_csv_line(row)
	frames.append(a)
	if frames.size()%(30*10)==0:print("Track ",frames.size()," line ",row[2]," time ",last," contacts ",touches)
	if frames.size()<duration*30:return
	done=true
	csv.close()
	var file=FileAccess.open(path,FileAccess.WRITE)
	file.store_var(frames,false)
	file.close()
	print("PASS uninterrupted route ",frames.size()," contacts ",touches," ticks ",ticks)
	sim.shutdown()
