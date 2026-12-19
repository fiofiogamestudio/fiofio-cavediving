extends SceneTree
# Explicitly draw every simulation tick, then read the full backbuffer.
# Movie maker provides synchronized audio. The RGB master bypasses MJPEG.
var sim
var sink:FileAccess
var folder:String
var sample:bool
var show=[]
var start:int
var prev_hash:int=0
var count:int=0
var done=false
var repeats=0
class CameraGate extends Node:
	var shoot
	func _process(dt):
		shoot.frame(dt)

func _initialize():
	call_deferred("roll")

func roll():
	var args=OS.get_cmdline_user_args()
	folder=args[args.find("out-dir")+1]
	sample=args.has("sample")
	sim=load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.set_disable_input(true)
	root.add_child(sim)
	current_scene=sim
	var eye=sim.eye
	var r=eye.rt
	print("Preflight ",r.binary()," ",FileAccess.file_exists(r.binary())," ",r.recording," ",r.enabled," ",r.fault," ",eye.lamp.show_rig," ",sim.recorder.playing," ",args)
	if not r.recording or not r.enabled or eye.lamp.show_rig or not sim.recorder.playing:
		printerr("Missing DXR clip")
		quit(2)
		return
	if sample:
		var poses=[]
		for at in args[args.find("sample")+1].split(","):
			var n=roundi(float(at)*30.)
			show.append(n)
			poses.append_array(sim.recorder.frames.slice(n-3,n+1))
		sim.recorder.frames=poses
	print("Begin ",sim.recorder.frames.size()," frames ",root.size," rays ",r.samples)
	var gate=CameraGate.new()
	gate.shoot=self
	gate.process_priority=999
	root.add_child(gate)
	RenderingServer.viewport_set_update_mode(root.get_viewport_rid(),RenderingServer.VIEWPORT_UPDATE_ALWAYS)
	sink=FileAccess.open(folder+"/take.rgb",FileAccess.WRITE)
	if sink==null:
		printerr("No sink")
		quit(3)
		return
	start=Time.get_ticks_msec()

func frame(dt:float):
	if done:return
	var eye=sim.eye
	var r=eye.rt
	var i=count
	if sim.recorder.index!=i+1 or not r.enabled or r.fault or not r.page_live:
		printerr("State lost ",i," vs ",sim.recorder.index," dt ",dt)
		quit(3)
		return
	if r.samples!=96 or r.bounces!=4 or eye.fov!=83.0 or not sim.clean or eye.lamp.show_rig or not sim.cave.guide_visible or not eye.lens.get_shader_parameter("action_cam"):
		printerr("Unexpected profile or HUD at ",i)
		quit(4)
		return
	eye.force_update_transform()
	var img:Image
	var next:int
	var bytes:PackedByteArray
	for attempt in 5:
		RenderingServer.force_draw(false,1./30. if not attempt else 0.0)
		img=root.get_texture().get_image()
		if not img or img.get_size()!=Vector2i(1920,1080):continue
		img.convert(Image.FORMAT_RGB8)
		bytes=img.get_data()
		next=hash(bytes)
		if bytes.size()==6220800 and (not i or next!=prev_hash):break
		print("Retry backbuffer ",i," ",attempt)
		repeats+=1
	if not img or bytes.size()!=6220800 or (i>0 and next==prev_hash):
		printerr("No image ",i)
		quit(5)
		return
	prev_hash=next
	if not sink.store_buffer(bytes) or sink.get_position()!=(i+1)*6220800:
		printerr("Write error ",i)
		quit(6)
		return
	if i%30==0 or sample:
		sink.flush()
		print("Frame ",i," elapsed ms ",Time.get_ticks_msec()-start," pos ",eye.global_position," samples ",r.samples," hash ",next)
	if sample and i%4==3:
		var p=folder+"/%04d.png"%show[i/4]
		img.save_png(p)
		print("Scout ",p)
	count+=1
	if count==sim.recorder.frames.size():
		sink.close()
		done=true
		print("PASS uninterrupted replay ",sim.recorder.index," with DXR")
		print("Repeated readbacks ",repeats)
