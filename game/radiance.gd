extends RefCounted
# Private binary pipe to the adjacent D3D12 worker. The renderer stays on
# Vulkan. Only a low-frequency diffuse term is interpolated at screen size.
var size:=Vector2i(320,184)
var samples=8
var ultra103:=OS.get_cmdline_user_args().has("ultra")
var bounces=1
var enabled=false
var loader:Thread
var pipe:FileAccess
var lights:ImageTexture
var incident:ImageTexture
var shadow:ImageTexture
var visibility:ImageTexture
var factor:int=2
var fault=false
var counter=0
var name="关闭"
var job={}
var started_ms=0
var recording=false
var prime_start38:=false
var linework_sent=false
var dual=false
var scene_path:="res://cells.bin"

var reflected38:ImageTexture
var pools38:=false
var audit_pools38:=OS.get_cmdline_user_args().has("audit-pools")
var tile38:=48
var single38:=OS.get_cmdline_user_args().has("single-air")
var reflected_count38:=0
var planes38:=PackedVector4Array()
var cap_ids38:=PackedInt32Array()
var cap_total38:int=0

# Each visible cap gets a small world-space patch, rather than a crop of
# the view. Exact UVs remain stable if another patch takes its atlas slot.
func collect38(eye,cave,m:Basis,tan_y:float,tan_x:float,mode:int):
	planes38.clear()
	cap_ids38.clear()
	if not pools38:return
	var wanted:Array[Vector2]=[]
	var eye_pos:Vector3=eye.global_position
	var caps:PackedVector4Array=cave.cap_bounds
	var table=PackedVector4Array()
	table.resize(16)
	if mode!=2:
		for i in caps.size():
			var cap=caps[i]
			var dir=Vector3(cap.x,cap.y,cap.z)-eye_pos
			if dir.y<=.0 or dir.length_squared()>81.:continue
			var z=-dir.dot(m.z)
			var margin=cap.w*.76
			if z+margin<=.0 or abs(dir.dot(m.y))>tan_y*z+1.5*margin or abs(dir.dot(m.x))>tan_x*z+1.9*margin:continue
			# Sort by projected size. Selection is independent of the lamp.
			wanted.append(Vector2(-cap.w/maxf(.035,dir.length()),i))
		wanted.sort()
	for k in mini(wanted.size(),16):
		var id=int(wanted[k].y)
		var cap=caps[id]
		table[k]=Vector4(id,cap.x,cap.z,cap.w)
		planes38.append(cap)
		cap_ids38.append(id)
	reflected_count38=planes38.size()
	cave.air.set_shader_parameter("cap_count",reflected_count38)
	if reflected_count38>0:cave.air.set_shader_parameter("cap_table",table)

# Camera-visible bubbles are small convex mirrors with a mobile origin.
# The two stereographic hemispheres in each slot are world aligned. Only
# positions and a reference into the existing finite-interface list travel
# down the pipe. A slot belongs to one bubble for this frame only.
var atlas76:ImageTexture
var probes76:=PackedVector4Array()
var side76:=32
const LIMIT76=32
var disabled76:=OS.get_cmdline_user_args().has("audit-grip-only") and OS.get_cmdline_user_args().has("audit-pools")

func collect76(eye,m:Basis,tan_y:float,tan_x:float,mode:int):
	probes76.clear()
	var visible:Array[Vector2]=[]
	for k in eye.pool.size():
		var b:Dictionary=eye.pool[k]
		if b.life<=0.:continue
		b.item.set_instance_shader_parameter("probe76",Vector2.ZERO)
		if disabled76 or mode==2:continue
		var offset:Vector3=b.item.global_position-eye.global_position
		var distance=offset.length()
		var z=-m.z.dot(offset)
		if z<=.025 or distance>=9.99:continue
		var pad:float=.014+2.4*b.size
		if absf(m.x.dot(offset))>tan_x*z+pad or absf(m.y.dot(offset))>tan_y*z+pad:continue
		var angular:float=b.item.mesh.size.x/distance
		if angular>.002:visible.append(Vector2(-angular,k))
	visible.sort()
	# Fade the tail before a new large bubble displaces a small one.
	var threshold:float=maxf(.002,-visible[LIMIT76].x if visible.size()>LIMIT76 else .0)
	for pair in visible:
		if probes76.size()>=LIMIT76:break
		var fade=smoothstep(threshold,threshold+maxf(.003,.33*threshold),-pair.x)
		if fade<.0001:break
		var item:MeshInstance3D=eye.pool[int(pair.y)].item
		var p=item.global_position
		var target=-1
		var best=0.
		# Select the overhead interface with the largest projected angle.
		# Final hit, aperture and nearer solid rejection are per ray.
		for j in reflected_count38:
			var cap=planes38[j]
			var dy=cap.y-p.y
			if dy<=.0:continue
			var lateral=Vector2(p.x-cap.x,p.z-cap.z).length()
			var radius=.5*cap.w
			var rim=maxf(.0,lateral-radius)
			var score=radius*radius*dy/pow(dy*dy+rim*rim+.00001,1.5)
			if score>best:
				target=j
				best=score
		item.set_instance_shader_parameter("probe76",Vector2(probes76.size()+1,fade))
		probes76.append(Vector4(p.x,p.y,p.z,target))

func receive76()->bool:
	if probes76.is_empty():return true
	var stride=16*side76*side76
	var bytes=read_plane60(pipe,stride*probes76.size())
	if bytes.size()!=stride*probes76.size():return false
	if audit_pools38:
		var water=0
		for row in probes76:
			if row.w>=0.:water+=1
		print("RAYS76 ",counter," ",probes76.size()," ",water," ",side76," ",hash(bytes))
		if OS.get_cmdline_user_args().has("audit-bubbles") and counter in [11,28,33,45,53,63,69,77,85,92,108,129]:
			var folder=OS.get_cmdline_user_args()[-1]
			var target=folder.path_join("probe%03d.bin"%counter)
			if DirAccess.dir_exists_absolute(folder) and not FileAccess.file_exists(target):
				var dump=FileAccess.open(target,FileAccess.WRITE)
				if dump:
					dump.store_buffer(probes76.to_byte_array())
					dump.store_buffer(bytes)
					dump.close()
	bytes.resize(stride*LIMIT76)
	atlas76.update(Image.create_from_data(2*side76,side76*LIMIT76,false,Image.FORMAT_RGBAH,bytes))
	return true

# The moving lighting footprint may enter from outside the viewport.
# Collect mirrors independently of the camera's visible atlas. Bound by
# distance to the nearest point on the square containing each aperture.
var lamps79:=PackedByteArray()
var audit79:=OS.get_cmdline_user_args().has("audit-port79")
var isolate79:=OS.get_cmdline_user_args().has("audit-roof-only") and audit79

func reflectors79(eye,cave,key:Vector3,fill:Vector3,mode:int):
	lamps79.clear()
	if mode==2 or single38 or isolate79:return
	var candidates:Array[Vector2]=[]
	var caps:PackedVector4Array=cave.cap_bounds
	for i in caps.size():
		var cap=caps[i]
		var center=Vector3(cap.x,cap.y,cap.z)
		var range79:=Vector3(.53*cap.w,0,.53*cap.w)
		var delta:Vector3=(center-key).abs()-range79
		var other:Vector3=(center-fill).abs()-range79
		var near=minf(delta.max(Vector3.ZERO).length() if key.y<cap.y+.034 else INF,other.max(Vector3.ZERO).length() if fill.y<cap.y+.034 else INF)
		if near<5.5:candidates.append(Vector2(near,i))
	candidates.sort()
	var count=mini(32,candidates.size())
	var limit=5.5 if candidates.size()<=32 else candidates[32].x
	var record=StreamPeerBuffer.new()
	var outside=0
	for k in count:
		var id=int(candidates[k].y)
		var weight=1.-smoothstep(.68*limit,limit,candidates[k].x)
		if weight<=0.:continue
		if not cap_ids38.has(id):outside+=1
		record.put_data(PackedVector4Array([caps[id]]).to_byte_array())
		record.put_u32(id)
		record.put_float(weight)
		if eye.pending75:
			record.put_data(PackedVector4Array([eye.first75[id],eye.second75[id]]).to_byte_array())
		else:
			record.put_data(PackedVector4Array([Vector4.ZERO,Vector4.ZERO]).to_byte_array())
	lamps79=record.data_array
	if audit79:print("LIGHT79 ",counter," ",lamps79.size()/56," ",outside," ",reflected_count38)

func send_tiles38(time:float,eye):
	# Optional two vec4 slots per visible tile, in the same order as
	# planes38. They are indexed in game space even as atlas slots move.
	var impacts=PackedVector4Array()
	if eye.pending75 and reflected_count38>0:
		impacts.resize(2*reflected_count38)
		for i in reflected_count38:
			var id=cap_ids38[i]
			impacts[2*i]=eye.first75[id]
			impacts[2*i+1]=eye.second75[id]
	pipe.store_32(reflected_count38 | (0x10000000 if not lamps79.is_empty() else 0) | (0x20000000 if not probes76.is_empty() else 0) | (0x80000000 if single38 else 0) | (0x40000000 if not impacts.is_empty() else 0))
	if reflected_count38>0:
		pipe.store_float(time)
		pipe.store_buffer(planes38.to_byte_array())
		pipe.store_buffer(cap_ids38.to_byte_array())
		if not impacts.is_empty():pipe.store_buffer(impacts.to_byte_array())
	if not lamps79.is_empty():
		pipe.store_32(lamps79.size()/56)
		pipe.store_float(time)
		pipe.store_buffer(lamps79)
	if not probes76.is_empty():
		pipe.store_32(probes76.size())
		pipe.store_buffer(probes76.to_byte_array())

func receive_tiles38()->bool:
	if reflected_count38==0:return true
	var stride=32*tile38*tile38 # V13 wet, dry, wet normal + diffuse shares + column, near scatter + dry normal
	var bytes=read_plane60(pipe,stride*reflected_count38)
	if bytes.size()!=stride*reflected_count38:return false
	if audit_pools38:
		# CAP38 field 5 hashes the packed bytes directly, not a hex string.
		# Use only for comparisons between runs with the same hash scheme.
		var tiles=Image.create_from_data(tile38,4*reflected_count38*tile38,false,Image.FORMAT_RGBAH,bytes)
		if audit79 and counter%4==0:
			var target79=OS.get_cmdline_user_args()[-1].get_base_dir().path_join("roof%03d.bin"%counter)
			if not FileAccess.file_exists(target79):
				var dump79=FileAccess.open(target79,FileAccess.WRITE)
				if dump79:dump79.store_buffer(bytes.slice(tile38*tile38*8,tile38*tile38*16))
		var a=tiles.get_pixel(tile38>>1,tile38>>1)
		print("CAP38 ",counter," ",reflected_count38," ",bytes.size()," ",hash(bytes)," ",a," ROOF51 ",tiles.get_pixel(tile38>>1,tile38+(tile38>>1))," WET89 ",tiles.get_pixel(tile38>>1,2*tile38+(tile38>>1))," AIR89 ",tiles.get_pixel(tile38>>1,3*tile38+(tile38>>1)))
	bytes.resize(stride*16)
	reflected38.update(Image.create_from_data(tile38,64*tile38,false,Image.FORMAT_RGBAH,bytes))
	return true

func binary():
	var dir=OS.get_executable_path().get_base_dir()
	if OS.has_feature("editor"):
		dir=ProjectSettings.globalize_path("res://../rt")
	return dir.path_join("BelowLight.exe")

# Only fixed, bounded image planes get one large read. The worker still
# speaks the same byte protocol. Legacy workers, split transfers and EOF
# must work even when the first read ends in the middle of a plane.
func read_plane60(file:FileAccess,length:int)->PackedByteArray:
	if length<=0 or length>32*1024*1024:return PackedByteArray()
	var first:=file.get_buffer(length)
	if first.size()==length or first.is_empty():return first
	return read_exact(file,length,first)

func read_exact(file:FileAccess,length:int,buffer:=PackedByteArray()):
	while buffer.size()<length:
		var chunk=file.get_buffer(mini(65536,length-buffer.size()))
		if chunk.is_empty():break
		buffer.append_array(chunk)
	return buffer

func start_worker(path:String):
	var worker=OS.execute_with_pipe(path,PackedStringArray(["--ultra"]) if ultra103 else PackedStringArray(),true)
	if worker.is_empty():return {}
	var p:FileAccess=worker.stdio
	if p.get_32()!=0x41584c42:
		p.close()
		return {}
	var vendor=p.get_32()
	var device=p.get_32()
	print("DXR GPU %04X:%04X tier=%d shader=%X"%[vendor,device,p.get_32(),p.get_32()])
	p.store_32(size.x | (0xfff00000 if pools38 else (0xf8100000 if dual else 0)))
	p.store_32(size.y)
	if p.get_32()!=(0x454b4f if dual else 0x314b4f):
		p.close()
		return {}
	if pools38:
		var waterline=FileAccess.get_file_as_bytes("res://waterline.bin")
		if cap_total38<=0 or cap_total38>512 or waterline.size()!=9216*cap_total38:
			p.close()
			return {}
		var coefficients=FileAccess.get_file_as_bytes("res://shelter58.bin")
		if coefficients.size()!=18432*cap_total38:
			p.close()
			return {}
		var rim79=FileAccess.get_file_as_bytes("res://wetline.bin")
		if cap_total38!=160 or rim79.size()!=8192*5120:
			p.close()
			return {}
		p.store_32(cap_total38 | 0xc0000000)
		p.store_buffer(waterline)
		p.store_buffer(coefficients)
		p.store_buffer(rim79)
	# V14 makes the same uncompressed material field available to all
	# reflected lighting queries, including the survey without air tiles.
	if dual:
		var bed91:=FileAccess.open("res://front.bin",FileAccess.READ)
		if not bed91 or bed91.get_length()!=8089012*4:
			p.close()
			return {}
		var left91:=bed91.get_length()
		p.store_32(left91)
		while left91>0:
			var span91:=mini(4194304,left91)
			var portion91:=bed91.get_buffer(span91)
			if portion91.size()!=span91 or not p.store_buffer(portion91):
				p.close()
				return {}
			left91-=span91
		bed91.close()
		print("DXR V14 rock field 192^3 RGBA8, 8 levels / 32356048 bytes")
	var projectors=["column.bin","primary.bin"] if dual else ["beam.bin"]
	for file in projectors:
		var profile=FileAccess.get_file_as_bytes("res://"+file)
		if profile.size()!=(8 if dual else 1)*262144:
			p.close()
			return {}
		p.store_buffer(profile)

	if dual:
		# RGB/roughness/specular are indexed in the same order as the
		# visible meshes. The worker checks every cell before building BLAS.
		var baked=FileAccess.get_file_as_bytes(scene_path.get_base_dir().path_join("bounce.bin"))
		if baked.size()<12 or baked.slice(0,4).get_string_from_ascii()!="R24C":
			p.close()
			return {}
		if baked.size()!=12+baked.decode_u32(8)*8+baked.decode_u32(4)*4:
			p.close()
			return {}
		p.store_buffer(baked)
		print("DXR material samples ",baked.decode_u32(4)," from ",baked.decode_u32(8)," cells / two optical fields")
	var scene=FileAccess.open(scene_path,FileAccess.READ)
	if scene==null:
		p.close()
		return {}
	var remaining=scene.get_length()
	while remaining>0:
		var batch=scene.get_buffer(mini(4194304,remaining))
		if batch.is_empty():
			p.close()
			return {}
		p.store_buffer(batch)
		if p.get_error()!=OK:
			p.close()
			return {}
		remaining-=batch.size()
	scene.close()
	var parts=p.get_32()
	if parts<=0:
		p.close()
		return {}
	print("DXR loaded ",parts," cells; target ",size," spp ",samples," diffuse bounces ",bounces)
	return worker

func status(eye,active:bool):
	enabled=active
	eye.bubbles.set_shader_parameter("use76",active and pools38)
	if not active:eye.get_parent().cave.air.set_shader_parameter("cap_count",0)
	eye.lamp.material.set_shader_parameter("has_return",active and dual)
	eye.water.set_shader_parameter("has_radiance",active and dual)
	eye.get_parent().cave.air.set_shader_parameter("has_radiance",active and dual)
	for mat in [eye.water,eye.flecks,eye.get_parent().cave.air]:
		mat.set_shader_parameter("coverage",shadow if active else eye.occlusion)
		mat.set_shader_parameter("traced",active)
	eye.environment.ssil_enabled=not active
	# Only hand-held hardware and line remain in the raster light pass.
	for spot in eye.lights:spot.light_cull_mask=1 if active else 3
	eye.get_parent().cave.rock.set_shader_parameter("use_aperture",active)
	eye.get_parent().cave.rock.set_shader_parameter("path_on",active)
	if active:
		name="开启"
		eye.rebound.visible=false
	elif loader==null:
		name="不可用" if fault else "关闭"

func activate(eye,async_start:bool):
	if loader!=null:return
	if enabled:
		status(eye,false)
		return
	if pipe!=null:
		status(eye,true)
		return
	fault=false
	if not eye.can_render or OS.get_name()!="Windows" or not FileAccess.file_exists(binary()):
		fault=true
		status(eye,false)
		return
	started_ms=Time.get_ticks_msec()
	var sim=eye.get_parent()
	dual=sim.volume_optics
	cap_total38=sim.cave.cap_bounds.size()
	pools38=dual and not sim.scan_mode and not sim.args.has("cached-air") and not sim.cave.cap_bounds.is_empty()
	scene_path=sim.cave.data_root+"cells.bin"
	recording=sim.args.has("render-clip") or (sim.args.has("movie") and not sim.args.has("live-dxr"))
	# The blocking launch already uploads the scene and builds the first
	# acceleration structures. Seed one real display-sized replacement
	# there. F6 activation and all movie/replay paths stay unchanged.
	prime_start38=not async_start and not recording and counter==0 and not sim.args.has("async-first")
	if recording or ultra103:
		size=Vector2i(640,360) if ultra103 else Vector2i(512,288)
		factor=3
		samples=96 if ultra103 else 48
		bounces=4
	name="载入中"
	if async_start:
		loader=Thread.new()
		if loader.start(start_worker.bind(binary()))!=OK:
			loader=null
			fault=true
			status(eye,false)
	else:
		connect_worker(eye,start_worker(binary()))

func connect_worker(eye,worker:Dictionary):
	if worker.is_empty():
		fault=true
		status(eye,false)
		print("DXR unavailable, using raster fallback")
		return
	job=worker
	pipe=worker.stdio
	linework_sent=false
	var im=Image.create(size.x,size.y,false,Image.FORMAT_RGBAH)
	lights=ImageTexture.create_from_image(im)
	if pools38:
		side76=48 if size.x>=512 else 32
		atlas76=ImageTexture.create_from_image(Image.create(2*side76,side76*LIMIT76,false,Image.FORMAT_RGBAH))
		eye.bubbles.set_shader_parameter("sky76",atlas76)
		tile38=224 if size.x>=512 else 72
		reflected38=ImageTexture.create_from_image(Image.create(tile38,tile38*64,false,Image.FORMAT_RGBAH))
		eye.get_parent().cave.air.set_shader_parameter("cap_light",reflected38)
		print("DXR interface tiles ",tile38," square, 16 four-plane slots V14, ",eye.get_parent().cave.cap_bounds.size()," caps")
	if dual:
		incident=ImageTexture.create_from_image(Image.create(128,64,true,Image.FORMAT_RGBAH))
		eye.lamp.material.set_shader_parameter("incident",incident)
		eye.water.set_shader_parameter("radiance_field",incident)
		eye.get_parent().cave.air.set_shader_parameter("radiance_field",incident)
		print("DXR grip 128x64 RGBA16F / 4 rays per cell / equal solid angle")
	shadow=ImageTexture.create_from_image(Image.create(256,256,false,Image.FORMAT_RGH if dual else Image.FORMAT_RF))
	visibility=ImageTexture.create_from_image(Image.create(size.x*factor,size.y*factor,false,Image.FORMAT_RGBA8))
	eye.get_parent().cave.rock.set_shader_parameter("direct_mask",visibility)
	print("DXR direct ",size*factor," wide beam 256x256", " dual RG16F / 8 scattering planes / rotating port" if dual else "")
	eye.get_parent().cave.rock.set_shader_parameter("path_light",lights)
	status(eye,true)

func poll(eye):
	if loader==null or loader.is_alive():return
	var worker=loader.wait_to_finish()
	loader=null
	connect_worker(eye,worker)
	eye.get_parent().inform("硬件光追已开启" if enabled else "硬件光追不可用，已保留原照明")

func close():
	reset_surface()
	if loader!=null:
		job=loader.wait_to_finish()
		loader=null
		if not job.is_empty():pipe=job.stdio
	if pipe!=null:
		if OS.is_process_running(job.pid):pipe.store_32(0)
		pipe.close()
		pipe=null
		print("DXR released after ",counter," frames")
	job={}

# Use the actual static render meshes. Only the main thread may access the
# scene. Tie-offs are attached in the first physics tick, sometimes after the
# command-line DXR worker has loaded. A later F6 toggle reuses these BLAS.
func upload_linework(cave)->bool:
	var payload=PackedByteArray()
	var pieces=0
	var triangles=0
	for geo in cave.linework:
		var mesh:Mesh=geo.mesh
		for surface in mesh.get_surface_count():
			var arrays=mesh.surface_get_arrays(surface)
			var vertices:PackedVector3Array=geo.global_transform*arrays[Mesh.ARRAY_VERTEX]
			var indices:PackedInt32Array=arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX]!=null else PackedInt32Array()
			payload.append_array(PackedInt32Array([vertices.size(),indices.size()]).to_byte_array())
			payload.append_array(vertices.to_byte_array())
			if not indices.is_empty():payload.append_array(indices.to_byte_array())
			triangles+=(vertices.size() if indices.is_empty() else indices.size())/3
			pieces+=1
	if not pieces or not triangles:return false
	pipe.store_32(2)
	if pipe.get_32()!=0x31524957:return false
	pipe.store_32(pieces)
	pipe.store_buffer(payload)
	if pipe.get_error()!=OK or pipe.get_32()!=triangles:return false
	print("DXR guide ",pieces," surfaces, ",triangles," triangles")
	return true

# Two resident subdivision bands. The base mesh is retained so a cell can
# be dropped without touching the survey, collision shell or guide geometry.
const SURFACE_OK := 0x34334b4f
var originals := {}
var levels := PackedByteArray()
var in_view := PackedInt32Array()
var scene_ref:WeakRef
var last_surface := Vector3.INF
var last_high := false
var trace_detail := OS.get_cmdline_user_args().has("audit-surface")
var subdivide := not OS.get_cmdline_user_args().has("plain-rock")
var one_pass := OS.get_cmdline_user_args().has("coarse-rock")
var changed_cells := 0
var last_detail_ms := 0
var surface_pending := false

var qa34 := OS.get_cmdline_user_args().has("audit-frame")
var qflags := 0
var qbytes := 0
var decoder:Thread
var pending_id := -1
var pending_lod := 0
var pending_tris := 0
var pending_buffer := PackedByteArray()
var deferred := {}

func drop_request():
	if decoder:
		decoder.wait_to_finish()
		decoder=null
	pending_id=-1
	pending_buffer=PackedByteArray()

func reset_surface():
	if scene_ref != null:
		var cave = scene_ref.get_ref()
		if is_instance_valid(cave):
			for i in originals:
				if is_instance_valid(cave.chunks[i]):
					cave.chunks[i].mesh=originals[i]
	originals.clear()
	drop_request()
	deferred.clear()
	scene_ref=null
	levels.clear()
	in_view.clear()
	last_surface=Vector3.INF
	page_at=Vector3.INF
	page_dir=Vector3.ZERO
	page_dirty.clear()
	page_live=false
	surface_pending=false

func unpack_surface(format_flags:int,count:int,stream:PackedByteArray)->ArrayMesh:
	var bytes=stream.size()
	var a=[]
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX]=stream.slice(0,12*count).to_vector3_array()
	a[Mesh.ARRAY_NORMAL]=stream.slice(12*count,24*count).to_vector3_array()
	a[Mesh.ARRAY_CUSTOM1]=stream.slice(24*count,28*count)
	a[Mesh.ARRAY_CUSTOM0]=stream.slice(28*count,32*count)
	a[Mesh.ARRAY_CUSTOM2]=stream.slice(32*count,36*count)
	a[Mesh.ARRAY_CUSTOM3]=stream.slice(36*count,40*count)
	a[Mesh.ARRAY_INDEX]=stream.slice(40*count,bytes).to_int32_array()
	var surface=ArrayMesh.new()
	surface.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a,[],{},format_flags)
	if surface.get_surface_count()!=1:return null
	return surface

func publish(cave,id:int,level:int,surface:ArrayMesh,t0:int,tris:=0):
	var geo:MeshInstance3D=cave.chunks[id]
	if surface:
		if not originals.has(id):originals[id]=geo.mesh
		geo.mesh=surface
		in_view[id]=tris
	else:
		if originals.has(id):
			geo.mesh=originals[id]
			originals.erase(id)
		in_view[id]=0
	deferred.erase(id)
	levels[id]=level
	changed_cells+=1
	if trace_detail:
		print("SPAR cell ",id," lod ",level," frame ",counter," baseline ",cave.source_tris[id]," active ",in_view[id]," us ",Time.get_ticks_usec()-t0)

func change_surface(cave,id:int,level:int,prime:bool=false)->bool:
	var t0=Time.get_ticks_usec()
	var blocking:bool=recording or ultra103 or prime
	pipe.store_32(3 if blocking or level==0 else 5)
	pipe.store_32(id)
	pipe.store_32(level)
	if not level:
		qflags|=64
		if pipe.get_32()!=SURFACE_OK:return false
		publish(cave,id,0,null,t0)
		return true
	var details:PackedByteArray=cave.cell_footing[id]
	var nv:int=details.size()>>3
	pipe.store_32(nv)
	pipe.store_buffer(details)
	if blocking and ultra103:
		var actual_level=pipe.get_32()
		if actual_level>level:return false
		if actual_level<level:
			print("Ultra refinement fallback ",id," requested ",level," actual ",actual_level," at ",counter)
			level=actual_level
	if pipe.get_error()!=OK or pipe.get_32()!=SURFACE_OK:return false
	if not blocking:
		qflags|=1
		pending_id=id
		pending_lod=level
		return true
	qflags|=32
	var count=pipe.get_32()
	var indices=pipe.get_32()
	if count<nv or count>2000000 or indices<3 or indices%3!=0 or indices>12000000:return false
	var bytes=40*count+4*indices
	var stream=read_exact(pipe,bytes)
	if stream.size()!=bytes:return false
	var mesh=unpack_surface(cave.CELL_FORMAT,count,stream) if count>nv else null
	if not mesh and count>nv:return false
	if prime and not mesh:
		# Command 3 returned the immutable base after a failed or identical
		# refinement. Keep the existing visible mesh and mark no promotion.
		deferred[id]=level
		qflags|=128
		print("SEED38 base ",id," frame ",counter," bytes ",bytes)
		return true
	if ultra103 and level==0:
		publish(cave,id,0,null,t0)
		return true
	publish(cave,id,level,mesh,t0,indices/3)
	if prime:
		print("SEED38 cell ",id," frame ",counter," triangles ",in_view[id]," bytes ",bytes," us ",Time.get_ticks_usec()-t0)
	return true

# A single owner polls for a bounded amount of data before the next
# transport packet. The previous pair of meshes lives until command 7.
func drain_surface(cave)->bool:
	var t0=Time.get_ticks_usec()
	if decoder:
		if decoder.is_alive():
			qflags|=2
			return true
		var mesh=decoder.wait_to_finish()
		decoder=null
		if not mesh:return false
		qflags|=16
		pipe.store_32(7)
		if pipe.get_32()!=SURFACE_OK:return false
		if pipe.get_32()==1:
			publish(cave,pending_id,pending_lod,mesh,t0,pending_tris)
		else:
			deferred[pending_id]=pending_lod
			qflags|=128
		drop_request()
		return true
	for part in 3:
		pipe.store_32(6)
		if pipe.get_32()!=SURFACE_OK:return false
		var state=pipe.get_32()
		if state==0:
			qflags|=2
			return true
		if state==2:
			qflags|=128
			deferred[pending_id]=pending_lod
			drop_request()
			return true
		if state!=1:return false
		var count=pipe.get_32()
		var indices=pipe.get_32()
		var offset=pipe.get_32()
		var length=pipe.get_32()
		if count<(cave.cell_footing[pending_id].size()>>3) or count>2000000 or indices<3 or indices%3!=0 or indices>12000000:return false
		var total=40*count+4*indices
		if offset!=pending_buffer.size() or length<=0 or length>786432 or offset+length>total:return false
		qflags|=4
		qbytes+=length
		var packet=read_exact(pipe,length)
		if packet.size()!=length:return false
		pending_buffer.append_array(packet)
		if pending_buffer.size()==total:
			# ArrayMesh builds a private RID. Only the main thread attaches it.
			qflags|=8
			pending_tris=indices/3
			decoder=Thread.new()
			if decoder.start(unpack_surface.bind(cave.CELL_FORMAT,count,pending_buffer))!=OK:
				decoder=null
				return false
			return true
		if Time.get_ticks_usec()-t0>2700:break
	return true

func surface_stats(cave)->bool:
	pipe.store_32(4)
	if pipe.get_32()!=SURFACE_OK:return false
	var active=pipe.get_32()
	var tris=pipe.get_32()
	var capacity=pipe.get_32()
	var tags=pipe.get_32()
	var blas=pipe.get_32()
	var cached=pipe.get_32()
	var reserved=pipe.get_32()
	var base=0
	var actual=0
	for i in originals:
		base+=cave.source_tris[i]
		actual+=cave.chunks[i].mesh.surface_get_array_index_len(0)/3 if trace_detail else in_view[i]
	print("SPAR resident ",active," cells: ",base," -> ",tris," triangles. Frame ",counter,". DXR tags ",tags,"/",reserved,", BLAS ",blas,", CPU cache ",cached,", cap ",capacity)
	return originals.size()==active and actual==tris and page_stats()

# The page table is shared with the DXR worker. Only refresh complete
# regions. A matching array mesh and BLAS are published in one transaction.
var allow_pages := not OS.get_cmdline_user_args().has("base-rock")
var page_live := false
var page_dirty := {}
var page_at := Vector3.INF
var page_dir := Vector3.ZERO
var page_size := Vector2i.ZERO

func sync_pages(cave,eye,pos:Vector3,forward:Vector3,port:Vector2i)->bool:
	if not allow_pages or one_pass:return true
	if page_size==port and page_dir.dot(forward)>.983 and page_at.distance_squared_to(pos)<.138:return true
	if not page_live and not FileAccess.file_exists(binary().get_base_dir().path_join("Sump9.vgp" if cave.scan_mode else "Veliko.vgp")):
		allow_pages=false
		print("VGP missing, keeping foundation")
		return true
	page_at=pos
	page_dir=forward
	page_size=port
	pipe.store_32(8)
	pipe.store_32(int(cave.scan_mode))
	pipe.store_buffer(PackedFloat32Array([pos.x,pos.y,pos.z,forward.x,forward.y,forward.z,.5*port.y/tan(deg_to_rad(.5*eye.fov))]).to_byte_array())
	pipe.store_32(port.x)
	pipe.store_32(port.y)
	if pipe.get_32()!=SURFACE_OK:return false
	var available=pipe.get_32()
	var updates=pipe.get_32()
	if updates>available:return false
	page_dirty.clear()
	for n in updates:
		var i=pipe.get_32()
		if i>=levels.size():return false
		page_dirty[i]=true
	if not page_live:print("VGP opened ",available," regions, render ",port)
	page_live=available>0
	if not page_live:allow_pages=false
	return true

func page_stats()->bool:
	if not page_live or pending_id>=0:return true
	pipe.store_32(9)
	if pipe.get_32()!=SURFACE_OK:return false
	var metrics=[]
	for i in 11:metrics.append(pipe.get_32())
	print("VGP cells=%d clusters=%d/%d edges=%d page_loads=%d cache_hits=%d prepared=%d built=%d base_bytes=%d mismatch=%d reject=%d"%metrics)
	return true

func surfaces(cave,eye)->bool:
	if not dual or not subdivide or not cave.get("cell_footing"):return true
	var pos:Vector3=eye.global_position
	var forward:Vector3=-eye.global_basis.z.normalized()
	var port:=Vector2i(eye.get_viewport().get_visible_rect().size)
	# canvas_items keeps the logical rect at the project resolution even
	# in a 960x540 window. Select against the displayed, letterboxed image.
	# The fixed movie output keeps its own configured render rectangle.
	if not recording:
		var physical:Vector2i=eye.get_window().size
		if physical.x>0 and physical.y>0:
			var zoom=minf(float(physical.x)/maxi(1,port.x),float(physical.y)/maxi(1,port.y))
			port=Vector2i(maxi(1,roundi(port.x*zoom)),maxi(1,roundi(port.y*zoom)))
	# Rank geometry against the physical multisample image, before resolve.
	if ultra103:
		var scale=eye.get_viewport().scaling_3d_scale
		port=Vector2i(roundi(port.x*scale),roundi(port.y*scale))
	var turn:bool=allow_pages and not one_pass and (page_dir.dot(forward)<=.983 or page_size!=port)
	if not surface_pending and not turn and last_high==eye.high_sampling and last_surface.distance_squared_to(pos)<.0081:return true
	last_high=eye.high_sampling
	var all_at_once:bool=recording or ultra103
	last_surface=pos
	if scene_ref==null:
		scene_ref=weakref(cave)
		levels.resize(cave.chunks.size())
		in_view.resize(cave.chunks.size())
	# Locked perimeter edges do not need skirts, even when a neighbour
	# streams in a frame later. Outgoing radii include hysteresis.
	var large:bool=recording or ultra103 or eye.high_sampling
	var inner=3.56 if large else 2.89
	var outer=6.40 if large else 5.07
	var start=Time.get_ticks_msec()
	var changed_before=changed_cells
	if pending_id>=0:
		if not drain_surface(cave):return false
		if pending_id>=0:return true
	if not sync_pages(cave,eye,pos,forward,port):return false
	var queue:Array[Vector3]=[]
	for i in cave.chunks.size():
		var box:AABB=cave.cell_boxes[i]
		var lo=box.position
		var hi=box.end
		var point=pos.clamp(lo,hi)
		var dist=pos.distance_to(point)
		var here=levels[i]
		var want=0
		if dist<outer+(1.23 if here>0 else 0.):want=1
		if not one_pass and dist<inner+(.98 if here==2 else 0.):want=2
		if deferred.get(i,-1)==want:continue
		deferred.erase(i)
		if here==want and (want!=2 or not page_dirty.has(i)):continue
		var priority=dist if want>=here else -dist
		queue.push_back(Vector3(priority,i,want))
	queue.sort()
	surface_pending=false
	for candidate in queue:
		# Preserve the exact priority, display size, VGP cluster budget
		# and LOD selected above. Never block on an interactive update
		# after frame zero or prime when a request is already in flight.
		var prime:bool=prime_start38 and counter==0 and page_live and int(candidate.z)==2
		prime_start38=false
		if not change_surface(cave,int(candidate.y),int(candidate.z),prime):return false
		page_dirty.erase(int(candidate.y))
		if prime or pending_id>=0 or (not all_at_once and Time.get_ticks_msec()-start>4):
			surface_pending=true
			break
	if changed_before!=changed_cells:
		last_detail_ms=Time.get_ticks_msec()-start
		if trace_detail or (qa34 and changed_before==0) or all_at_once:
			if not surface_stats(cave):return false
			print("SPAR updated ",changed_cells-changed_before," cells in ",last_detail_ms," ms")
	return true

func transport(eye,src:Vector3,axis:Vector3,mode:int,fines:float,strength:float,time:float):
	if not enabled:return
	var qt0=Time.get_ticks_usec()
	qflags=0
	qbytes=0
	var cave=eye.get_parent().cave
	if not cave.scan_mode and not linework_sent and cave.ties_built:
		linework_sent=upload_linework(cave)
		if not linework_sent:
			print("DXR guide upload failed, using raster fallback")
			close()
			fault=true
			status(eye,false)
			eye.get_parent().inform("光追中断，已恢复标准照明")
			return
	var qs0=Time.get_ticks_usec()
	if not surfaces(cave,eye):
		print("DXR surface update failed at frame ",counter)
		close()
		fault=true
		status(eye,false)
		return
	var qs_us=Time.get_ticks_usec()-qs0
	var m=eye.global_basis
	var port=eye.get_viewport().get_visible_rect().size
	var scale=tan(deg_to_rad(eye.fov*.5))
	# Packet word 19 is overwritten with the protocol version by the
	# worker. A negative sentinel suppresses only linework in this frame.
	# No state accumulates across F6, seeking, or a new recording worker.
	var wire_power47:float=-1.0 if linework_sent and not cave.guide_visible else strength
	var packet=PackedFloat32Array()
	for pair in [[eye.global_position,scale*port.x/port.y],[m.x,scale],[m.y,mode],[-m.z,fines],[eye.to_global(src),wire_power47],[m*axis,int(time*30.)%1024],[eye.to_global(Vector3(-.37,.13,-.13)),samples],[m*eye.bracket85.normalized(),bounces]]:
		var dir:Vector3=pair[0]
		packet.append_array(PackedFloat32Array([dir.x,dir.y,dir.z,pair[1]]))
	if dual:
		var side=m*eye.lights[0].basis.x
		# Keep the forward-visibility flag set. Fractional part in seconds.
		packet.append_array(PackedFloat32Array([side.x,side.y,side.z,1.+eye.duration74]))
	pipe.store_32(1)
	pipe.store_buffer(packet.to_byte_array())
	if pools38:
		collect38(eye,cave,m,scale,scale*port.x/port.y,mode)
		collect76(eye,m,scale,scale*port.x/port.y,mode)
		reflectors79(eye,cave,eye.to_global(src),eye.to_global(Vector3(-.37,.13,-.13)),mode)
		send_tiles38(time,eye)
	var tris=pipe.get_32()
	var parts=pipe.get_32()
	var buffer=read_plane60(pipe,8*size.x*size.y) if tris>0 else PackedByteArray()
	var field=read_plane60(pipe,262144) if buffer.size()==8*size.x*size.y else PackedByteArray()
	var nbytes=4*size.x*size.y*factor*factor
	var screen=read_plane60(pipe,nbytes) if field.size()==262144 else PackedByteArray()
	var env=read_plane60(pipe,65536) if dual and screen.size()==nbytes else PackedByteArray()
	if screen.size()!=nbytes or (dual and env.size()!=65536) or (pools38 and (not receive_tiles38() or not receive76())):
		print("DXR fallback after frame ",counter," code=",parts," bytes=",buffer.size())
		close()
		fault=true
		status(eye,false)
		eye.get_parent().inform("光追中断，已恢复标准照明")
		return
	var im=Image.create_from_data(size.x,size.y,false,Image.FORMAT_RGBAH,buffer)
	if audit79 and counter%4==0:
		var target79=OS.get_cmdline_user_args()[-1].get_base_dir().path_join("irr%03d.bin"%counter)
		if not FileAccess.file_exists(target79):
			var dump79=FileAccess.open(target79,FileAccess.WRITE)
			if dump79:dump79.store_buffer(buffer)
	lights.update(im)
	if dual:
		var local=Image.create_from_data(128,64,false,Image.FORMAT_RGBAH,env)
		local.generate_mipmaps()
		incident.update(local)
		if counter%180==0:
			var a=local.get_pixel(63,31)
			var b=local.get_pixel(9,31)
			print("Grip probe frame ",counter," forward ",a," rear ",b)
	shadow.update(Image.create_from_data(256,256,false,Image.FORMAT_RGH if dual else Image.FORMAT_RF,field))
	visibility.update(Image.create_from_data(size.x*factor,size.y*factor,false,Image.FORMAT_RGBA8,screen))
	if counter==0:print("DXR first frame ready after ",Time.get_ticks_msec()-started_ms," ms")
	if counter%180==0:
		print("DXR frame ",counter," active ",parts," triangles ",tris," centre ",im.get_pixel(size.x>>1,size.y>>1))
	if qa34:print("F34 %d %d %d %d %d %d %d %d %d"%[counter,qt0,qs_us,Time.get_ticks_usec()-qt0,qflags,qbytes,Engine.get_process_frames(),Engine.get_frames_drawn(),Engine.get_frames_per_second()])
	counter+=1
