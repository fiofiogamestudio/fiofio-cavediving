extends RefCounted
# Sample the simulation at 30 Hz rather than blocking the live GPU with frame readbacks.
# A second, off-screen player renders the requested interval at a fixed frame rate.
const FPS=30
const LIMIT=600
# Nonzero success code reserved for a complete AVI with partial or no DXR.
const CLIP_FALLBACK=79
var frames: Array=[]
var events: Array=[]
var counter=0
var job=-1
var destination=""
var spool=""
var playing=false
var index=0
var tail=0
var sim

# The export player loads the same scene and builds its own DXR acceleration
# structures. Give it the live worker's memory until it closes. A fresh
# worker also starts with empty surface and per-frame transport histories.
var resume_dxr=false

func lend_worker():
	var rt=sim.eye.rt
	resume_dxr=rt.enabled or rt.loader!=null
	if rt.pipe==null and rt.loader==null:return
	rt.status(sim.eye,false)
	rt.close()
	sim.eye.rt=preload("res://radiance.gd").new()
	print("F9 live worker released, restore=",resume_dxr)

func return_worker():
	# A paused or closing player would otherwise upload a second full
	# scene and expose uninitialized light buffers until the next view.
	if not resume_dxr or sim.get_tree().paused or sim.closing:return
	resume_dxr=false
	print("F9 live worker restarting")
	sim.eye.rt.activate(sim.eye,true)

func select_after_export():
	resume_dxr=not resume_dxr
	sim.inform("录像完成后开启光追" if resume_dxr else "录像完成后保留标准照明")

func sample():
	if playing:return
	counter+=1
	if counter%3:return
	var e=sim.eye
	frames.push_back([e.transform,sim.clock,sim.breathe,sim.effort,sim.silt,sim.mode,sim.pan,sim.film,sim.focus,e.gain,sim.mute,events,sim.sediment,e.lamp.transform,sim.meter,sim.cave.guide_visible])
	events=[]
	if frames.size()>LIMIT:frames.pop_front()

func reset():
	counter=0
	frames=[]
	events=[]

func request(folder:String):
	if job>0:
		sim.inform("上一段录像仍在生成")
		return
	if frames.size()<FPS:
		sim.inform("潜水一秒后可保存录像")
		return
	if not DirAccess.dir_exists_absolute(folder):
		if DirAccess.make_dir_recursive_absolute(folder)!=OK:
			sim.inform("无法创建录像文件夹")
			return
	var token="Below-"+Time.get_datetime_string_from_system().replace(":","-")
	destination=folder.path_join(token+".avi")
	spool=ProjectSettings.globalize_path("user://"+token+".bin")
	var f=FileAccess.open(spool,FileAccess.WRITE)
	if not f:
		sim.inform("无法保存镜头数据")
		return
	f.store_var(frames)
	f.close()
	var flags=PackedStringArray(["--audio-driver","Dummy","--position","-5000,-5000","--resolution","1920x1080","--fixed-fps","30","--disable-vsync","--write-movie",destination,"--","render-clip",spool])
	# The quality selected at save time applies to the entire replay.
	if sim.volume_optics:flags.insert(flags.size()-1,"volume")
	if sim.scan_mode:flags.insert(flags.size()-1,"scan")
	if sim.args.has("ultra"):flags.insert(flags.size()-1,"ultra")
	if sim.eye.action_camera:flags.insert(flags.size()-1,"action-cam")
	else:flags.insert(flags.size()-1,"standard-cam")
	if sim.cinema:flags.insert(flags.size()-1,"cinema")
	if sim.eye.rt.enabled:flags.insert(flags.size()-1,"dxr")
	if OS.has_feature("editor"):
		flags=PackedStringArray(["--path",ProjectSettings.globalize_path("res://")])+flags
	lend_worker()
	job=OS.create_process(OS.get_executable_path(),flags)
	if job>0:
		sim.inform(("正在生成 %.1f 秒录像 · 实时光追暂歇" if resume_dxr else "正在生成 %.1f 秒录像")%[frames.size()/30.])
	else:
		return_worker()
		DirAccess.remove_absolute(spool)
		sim.inform("无法启动离屏录制")

func poll():
	if job<=0:
		if resume_dxr:return_worker()
		return
	if OS.is_process_running(job):return
	var code=OS.get_process_exit_code(job)
	job=-1
	return_worker()
	if FileAccess.file_exists(spool):DirAccess.remove_absolute(spool)
	var fallback=code==CLIP_FALLBACK
	var ok=FileAccess.file_exists(destination) and (code==0 or fallback)
	var f=FileAccess.open(destination,FileAccess.READ) if ok else null
	ok=ok and f!=null and f.get_length()>12000
	print("Clip ",destination," success=",ok," status=",code)
	if ok and fallback:
		sim.inform("录像已保存 · 光追中断，部分或全部使用标准照明")
	else:
		sim.inform("录像已保存到 视频 / Below" if ok else "录像导出失败")

func load_clip(path:String):
	playing=true
	var f=FileAccess.open(path,FileAccess.READ)
	if not f:
		sim.get_tree().quit(2)
		return
	frames=f.get_var(false)
	sim.clean=true
	sim.state="live"

func render():
	if index>=frames.size():
		if tail==0:sim.mix.finish()
		tail+=1
		if tail>6:
			var fallback=sim.args.has("dxr") and not sim.eye.rt.enabled
			sim.get_tree().quit(CLIP_FALLBACK if fallback else 0)
		return
	var a=frames[index]
	sim.cave.set_guide_visible(a[15] if a.size()>15 else true)
	sim.eye.transform=a[0]
	sim.eye.gain=a[9]
	if a.size()>13:sim.eye.lamp.transform=a[13]
	sim.eye.water.set_shader_parameter("cloud",a[12])
	sim.eye.update_view(1./FPS,a[1],a[2],a[3],a[4],a[5],a[6],a[7],a[8],a[14] if a.size()>14 else a[8])
	sim.mix.set_quiet(a[10])
	for id in a[11]:sim.mix.cue(id)
	sim.mix.tick(1./FPS,a[2],a[3],a[4])
	index+=1
