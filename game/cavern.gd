extends Node3D

var lines: Array[PackedVector3Array] = []
var meters: Array = []
var widths: Array = []
var cap_bounds:=PackedVector4Array()
var spring51 := ShaderMaterial.new()
var air := ShaderMaterial.new()
var rock := ShaderMaterial.new()
var guide := ShaderMaterial.new()
var branch := ShaderMaterial.new()
var ivory := ShaderMaterial.new()
var seal := StandardMaterial3D.new()
var chunks: Array[MeshInstance3D] = []
const CELL_FORMAT=(Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM3_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM2_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
var cell_footing:Array[PackedByteArray]=[]
var cell_boxes:Array[AABB]=[]
var source_tris:=PackedInt32Array()
var ties_built := false
var weathered_line:=OS.get_cmdline_user_args().has("volume")
var linework:Array[MeshInstance3D]=[]
var guide_visible := true
# Actual marker centres and sharp bends on the installed main line.
# xyz = world point, w = distance along the surveyed route.
var guide_checks:=PackedVector4Array()
var horizon:FileAccess
var settling:FileAccess
var scan_mode:=false
var data_root:="res://"

func _ready():
	if scan_mode:data_root="res://scan/"
	var data = JSON.parse_string(FileAccess.get_file_as_string(data_root+"line.json"))
	if not data is Dictionary or not data.has("paths") or data.paths.is_empty():
		push_error("Missing cave route in "+data_root)
		get_tree().quit(1)
		return
	for path in data.paths:
		var p := PackedVector3Array()
		for a in path:
			p.append(Vector3(a[0],a[1],a[2]))
		lines.append(p)
	meters=data.meters
	widths=data.widths
	rock.shader=preload("res://strata.gdshader")
	for i in ["Color","NormalGL","AmbientOcclusion","Displacement"]:
		rock.set_shader_parameter("s_"+i,load("res://stone/Rock044_2K-PNG_%s.png"%i))
	for channel in ["arm","diff","nor_gl","disp"]:
		rock.set_shader_parameter("b_"+channel,load("res://stone/marble_cliff_06_%s_2k.jpg"%channel))
		rock.set_shader_parameter("t_"+channel,load("res://stone/rock_05_%s_2k.jpg"%channel))
		rock.set_shader_parameter("p_"+channel,load("res://stone/rock_3_%s_2k.jpg"%channel))
	for channel in ["diff","nor_gl"]:
		for key in ["seaside_rock","coast_sand_04","gravelly_sand"]:
			rock.set_shader_parameter(key+"_"+channel,load("res://stone/%s_%s_2k.jpg"%[key,channel]))
	var bed=Image.create_from_data(2048,2048,false,Image.FORMAT_RGBA8,FileAccess.get_file_as_bytes("res://bedform.bin"))
	bed.generate_mipmaps()
	rock.set_shader_parameter("bedform",ImageTexture.create_from_image(bed))
	var pores=Image.create_from_data(1024,1024,false,Image.FORMAT_RGBA8,FileAccess.get_file_as_bytes("res://tafoni.bin"))
	pores.generate_mipmaps()
	rock.set_shader_parameter("tafoni",ImageTexture.create_from_image(pores))
	var tones=Image.create_from_data(2048,2048,false,Image.FORMAT_RGBA8,FileAccess.get_file_as_bytes("res://albedo.bin"))
	tones.generate_mipmaps()
	rock.set_shader_parameter("tafoni_albedo",ImageTexture.create_from_image(tones))
	# Registered carbonate patches. Use the same bytes for surface baking.
	for site in ["karren","karren_slope"]:
		var sample_map=Image.create_from_data(1024,1024,false,Image.FORMAT_RGBA8,FileAccess.get_file_as_bytes("res://"+site+".bin"))
		sample_map.generate_mipmaps()
		rock.set_shader_parameter(site,ImageTexture.create_from_image(sample_map))
	var layers:Array[Image]=[]
	var vol=FileAccess.open("res://minerals.bin",FileAccess.READ)
	for i in 128:
		layers.append(Image.create_from_data(128,128,false,Image.FORMAT_RGBA8,vol.get_buffer(65536)))
	var field=ImageTexture3D.new()
	field.create(Image.FORMAT_RGBA8,128,128,128,false,layers)
	rock.set_shader_parameter("lithology",field)
	layers.clear()
	vol=FileAccess.open("res://relief.bin",FileAccess.READ)
	for i in 128:
		layers.append(Image.create_from_data(128,128,false,Image.FORMAT_RGBA8,vol.get_buffer(65536)))
	var relief=ImageTexture3D.new()
	relief.create(Image.FORMAT_RGBA8,128,128,128,false,layers)
	rock.set_shader_parameter("micro_relief",relief)
	layers.clear()
	vol=FileAccess.open("res://bank.bin",FileAccess.READ)
	if vol==null or vol.get_length()!=224*224*224*4:
		push_error("Missing limestone volume")
		get_tree().quit(1)
		return
	for i in 224:
		layers.append(Image.create_from_data(224,224,false,Image.FORMAT_RGBA8,vol.get_buffer(224*224*4)))
	var cavities=ImageTexture3D.new()
	if cavities.create(Image.FORMAT_RGBA8,224,224,224,false,layers)!=OK:
		push_error("Limestone volume upload failed")
		get_tree().quit(1)
		return
	rock.set_shader_parameter("solution_field",cavities)
	layers.clear()
	vol=FileAccess.open("res://grain.bin",FileAccess.READ)
	if vol==null or vol.get_length()!=192*192*192*4:
		push_error("Missing grain field")
		get_tree().quit(1)
		return
	for i in 192:
		layers.append(Image.create_from_data(192,192,false,Image.FORMAT_RGBA8,vol.get_buffer(192*192*4)))
	var fabric_field=ImageTexture3D.new()
	if fabric_field.create(Image.FORMAT_RGBA8,192,192,192,false,layers)!=OK:
		push_error("Grain upload failed")
		get_tree().quit(1)
		return
	rock.set_shader_parameter("matrix_field",fabric_field)
	layers.clear()
	vol=FileAccess.open("res://vugs.bin",FileAccess.READ)
	if vol==null or vol.get_length()!=224*224*224:
		push_error("Missing pore clearance volume")
		get_tree().quit(1)
		return
	for i in 224:
		layers.append(Image.create_from_data(224,224,false,Image.FORMAT_R8,vol.get_buffer(224*224)))
	var vug_field=ImageTexture3D.new()
	if vug_field.create(Image.FORMAT_R8,224,224,224,false,layers)!=OK:
		push_error("Pore volume upload failed")
		get_tree().quit(1)
		return
	rock.set_shader_parameter("vugs",vug_field)
	layers.clear()
	vol=FileAccess.open("res://cups.bin",FileAccess.READ)
	if vol==null or vol.get_length()!=256*256*256:
		push_error("Missing secondary cup clearance volume")
		get_tree().quit(1)
		return
	for i in 256:
		layers.append(Image.create_from_data(256,256,false,Image.FORMAT_R8,vol.get_buffer(256*256)))
	var cup_field=ImageTexture3D.new()
	if cup_field.create(Image.FORMAT_R8,256,256,256,false,layers)!=OK:
		push_error("Large cup volume upload failed")
		get_tree().quit(1)
		return
	rock.set_shader_parameter("cups",cup_field)
	layers.clear()
	vol=FileAccess.open("res://growth.bin",FileAccess.READ)
	if vol==null or vol.get_length()!=192*192*192:
		push_error("Missing mineral growth volume")
		get_tree().quit(1)
		return
	for i in 192:
		layers.append(Image.create_from_data(192,192,false,Image.FORMAT_R8,vol.get_buffer(192*192)))
	var growth_field=ImageTexture3D.new()
	if growth_field.create(Image.FORMAT_R8,192,192,192,false,layers)!=OK:
		push_error("Mineral growth volume upload failed")
		get_tree().quit(1)
		return
	rock.set_shader_parameter("growth",growth_field)
	layers.clear()
	# Signed, oriented shell-cast relief. RGB stores the world-scale
	# analytic slope; A stores signed depth in 1/16 millimetres.
	vol=FileAccess.open("res://lamina.bin",FileAccess.READ)
	if vol==null or vol.get_length()!=192*192*192*4:
		push_error("Missing laminated carbonate volume")
		get_tree().quit(1)
		return
	for i in 192:
		layers.append(Image.create_from_data(192,192,false,Image.FORMAT_RGBA8,vol.get_buffer(192*192*4)))
	var flake_field=ImageTexture3D.new()
	if flake_field.create(Image.FORMAT_RGBA8,192,192,192,false,layers)!=OK:
		push_error("Carbonate volume upload failed")
		get_tree().quit(1)
		return
	rock.set_shader_parameter("lamina",flake_field)
	layers.clear()
	vol=FileAccess.open("res://mould.bin",FileAccess.READ)
	if vol==null or vol.get_length()!=192*192*192*4:
		push_error("Missing mould field")
		get_tree().quit(1)
		return
	for i in 192:
		layers.append(Image.create_from_data(192,192,false,Image.FORMAT_RGBA8,vol.get_buffer(192*192*4)))
	var mould_field=ImageTexture3D.new()
	if mould_field.create(Image.FORMAT_RGBA8,192,192,192,false,layers)!=OK:
		push_error("Mould upload failed")
		get_tree().quit(1)
		return
	rock.set_shader_parameter("mould_field",mould_field)
	layers.clear()
	vol=FileAccess.open("res://inclusions.bin",FileAccess.READ)
	if vol==null or vol.get_length()!=192*192*192*4:
		push_error("Missing inclusions field")
		get_tree().quit(1)
		return
	for i in 192:
		layers.append(Image.create_from_data(192,192,false,Image.FORMAT_RGBA8,vol.get_buffer(192*192*4)))
	var inclusions_field=ImageTexture3D.new()
	if inclusions_field.create(Image.FORMAT_RGBA8,192,192,192,false,layers)!=OK:
		push_error("Mineral texture upload failed")
		get_tree().quit(1)
		return
	rock.set_shader_parameter("inclusions_field",inclusions_field)
	layers.clear()
	# The two grain fields and the scalar growth front share a mip pyramid.
	# Both are sampled relative to world coordinates, including in the GI bake.
	var fields49={"parting44":"parting","front45":"front","nuclei49":"nuclei"}
	for channel:String in fields49:
		var fn:String="res://"+str(fields49[channel])+".bin"
		var components:int=1 if channel=="nuclei49" else 4
		var format49:=Image.FORMAT_R8 if components==1 else Image.FORMAT_RGBA8
		vol=FileAccess.open(fn,FileAccess.READ)
		if vol==null or vol.get_length()!=8089012*components:
			push_error("Bad carbonate volume "+fn)
			get_tree().quit(1)
			return
		for width:int in [192,96,48,24,12,6,3,1]:
			for slice in width:
				layers.append(Image.create_from_data(width,width,false,format49,vol.get_buffer(width*width*components)))
		var pale_field=ImageTexture3D.new()
		if pale_field.create(format49,192,192,192,true,layers)!=OK:
			push_error("Carbonate volume upload failed "+fn)
			get_tree().quit(1)
			return
		rock.set_shader_parameter(channel,pale_field)
		layers.clear()
	if not scan_mode and DisplayServer.get_name()!="headless":
		var imprint_data=FileAccess.get_file_as_bytes("res://imprint.bin")
		if imprint_data.size()!=4096*3562*4:
			push_error("Missing scree intersections for this cave")
			get_tree().quit(1)
			return
		var imprint_tex=Image.create_from_data(4096,3562,false,Image.FORMAT_RGBA8,imprint_data)
		rock.set_shader_parameter("seam_atlas",ImageTexture.create_from_image(imprint_tex))
		rock.set_shader_parameter("seam_ready",true)
		var sky_bytes=FileAccess.get_file_as_bytes("res://skylight.bin")
		if sky_bytes.size()!=2048*2048*2:
			push_error("Missing sun visibility depth")
			get_tree().quit(1)
			return
		var sky_depth=Image.create_from_data(2048,2048,false,Image.FORMAT_RH,sky_bytes)
		rock.set_shader_parameter("spring_depth",ImageTexture.create_from_image(sky_depth))
		var opening86=FileAccess.get_file_as_bytes("res://sunmask86.bin")
		if opening86.size()!=524288:
			push_error("Missing spring sky visibility")
			get_tree().quit(1)
			return
		var access86=Image.create_from_data(512,512,false,Image.FORMAT_RG8,opening86)
		rock.set_shader_parameter("sunmask86",ImageTexture.create_from_image(access86))
		rock.set_shader_parameter("spring_ready",true)
		var ripples=FileAccess.open("res://ripple.bin",FileAccess.READ)
		if not ripples or ripples.get_length()!=192*192*4*120:
			push_error("Missing ripple planes")
			get_tree().quit(1)
			return
		layers.clear()
		for i in 120:
			layers.append(Image.create_from_data(192,192,false,Image.FORMAT_RGBA8,ripples.get_buffer(192*192*4)))
		var sunlight=ImageTexture3D.new()
		if sunlight.create(Image.FORMAT_RGBA8,192,192,120,false,layers)!=OK:
			push_error("Could not upload refracted sunlight")
			get_tree().quit(1)
			return
		rock.set_shader_parameter("sun_flux",sunlight)
	# World-space exposure atlas. A page spans 8 cells, with both
	# end points present so interpolation is identical across pages.
	if DisplayServer.get_name()!="headless":
		var file41=FileAccess.open("res://scan/bedding.bin" if scan_mode else "res://bedding.bin",FileAccess.READ)
		if not file41 or file41.get_buffer(4).get_string_from_ascii()!="BW41":
			push_error("Missing wall exposure atlas")
			get_tree().quit(1)
			return
		var frame41=Vector4(file41.get_float(),file41.get_float(),file41.get_float(),file41.get_float())
		var grid41=Vector3i(file41.get_32(),file41.get_32(),file41.get_32())
		var extent41=Vector3i(file41.get_32(),file41.get_32(),file41.get_32())
		var b41=file41.get_32()
		var bytes41=grid41.x*grid41.y*grid41.z*4+extent41.x*extent41.y*extent41.z*2
		if b41!=8 or frame41.w<=0. or file41.get_length()!=file41.get_position()+bytes41:
			push_error("Damaged wall exposure atlas")
			get_tree().quit(1)
			return
		for pass41 in 2:
			var dim41=grid41 if pass41==0 else extent41
			var format41=Image.FORMAT_RGBA8 if pass41==0 else Image.FORMAT_RG8
			var step41=dim41.x*dim41.y*(4 if pass41==0 else 2)
			layers.clear()
			for i in dim41.z:
				layers.append(Image.create_from_data(dim41.x,dim41.y,false,format41,file41.get_buffer(step41)))
			var tex41=ImageTexture3D.new()
			if tex41.create(format41,dim41.x,dim41.y,dim41.z,false,layers)!=OK:
				push_error("Could not upload wall exposure field")
				get_tree().quit(1)
				return
			rock.set_shader_parameter("wall_pages" if pass41==0 else "wall_atlas",tex41)
		layers.clear()
		rock.set_shader_parameter("wall_origin",frame41)
		print("Rock exposure ",grid41," atlas ",extent41," bytes ",bytes41)
		# Share the exact page directory. A guard band keeps the sparse
		# support atlas valid across both virtual refinement levels.
		var profile43=FileAccess.open("res://scan/support.bin" if scan_mode else "res://support.bin",FileAccess.READ)
		file41.seek(4)
		if not profile43 or profile43.get_buffer(4).get_string_from_ascii()!="PF43" or profile43.get_buffer(44)!=file41.get_buffer(44):
			push_error("Mismatched rock support volume")
			get_tree().quit(1)
			return
		var digest43=HashingContext.new()
		digest43.start(HashingContext.HASH_SHA256)
		digest43.update(file41.get_buffer(grid41.x*grid41.y*grid41.z*4))
		if digest43.finish()!=profile43.get_buffer(32) or profile43.get_length()!=80+extent41.x*extent41.y*extent41.z*4:
			push_error("Rock support pages do not match the source mesh")
			get_tree().quit(1)
			return
		for j43 in extent41.z:
			layers.append(Image.create_from_data(extent41.x,extent41.y,false,Image.FORMAT_RGBA8,profile43.get_buffer(extent41.x*extent41.y*4)))
		var support43=ImageTexture3D.new()
		if support43.create(Image.FORMAT_RGBA8,extent41.x,extent41.y,extent41.z,false,layers)!=OK:
			push_error("Could not upload rock support volume")
			get_tree().quit(1)
			return
		rock.set_shader_parameter("rock_support",support43)
		layers.clear()
		print("Support normal volume ",extent41," bytes ",profile43.get_position())
	var f=FileAccess.open(data_root+"cells.bin",FileAccess.READ)
	if f==null or f.get_buffer(4).get_string_from_ascii()!="VO7C":
		push_error("Missing visual cells. Run tools/cells.py to pack the wall.")
		get_tree().quit(1)
		return
	if DisplayServer.get_name()!="headless":
		settling=FileAccess.open(data_root+"settle.bin",FileAccess.READ)
		if settling==null or settling.get_buffer(4).get_string_from_ascii()!="VS12":
			push_error("Missing baked sediment support")
			get_tree().quit(1)
			return
		horizon=FileAccess.open(data_root+"horizon.bin",FileAccess.READ)
		if horizon==null or horizon.get_buffer(4).get_string_from_ascii()!="VO9H":
			push_error("Missing baked visibility data")
			get_tree().quit(1)
			return
	while f.get_position()<f.get_length():
		var parts=f.get_32()
		for part in parts:_cell(f)
		_collision(f)
	if horizon:
		if horizon.get_position()!=horizon.get_length():push_error("Visibility data has extra entries")
		if settling.get_position()!=settling.get_length():push_error("Sediment data has extra entries")
		settling.close()
		settling=null
		horizon.close()
		horizon=null
		if not scan_mode:_pockets()
	if scan_mode:
		# The scan path is only a camera track, with no physical line.
		ties_built=true
		return
	var begin=get_child_count()
	_linework()
	_collect_linework(begin)
	if DisplayServer.get_name()!="headless":_surface()
	# Daylight entering through the spring, occluded by the first overhangs.
	var sky=SpotLight3D.new()
	# Keep the diffuse sky proxy centred on the ray of the baked emitter.
	var incident86=Vector3(.34,-1.,.86)
	sky.position=Vector3(1.16,0.,1.68)+.30*incident86
	sky.basis=Basis.looking_at(incident86.normalized())
	sky.light_color=Color("8bffe1")
	sky.spot_angle=52.
	sky.spot_angle_attenuation=1.28
	sky.spot_attenuation=1.16
	sky.spot_range=13.
	# Fill the unmodelled diffuse dome on hardware and small stones.
	# The solar component on the rock already comes from pool_light.
	sky.light_energy=9.0
	sky.shadow_enabled=true
	sky.shadow_bias=.026
	sky.shadow_normal_bias=.53
	sky.shadow_blur=2.8
	add_child(sky)

# The bubble path samples the very same signed-distance tile as gap55.
# Use the GPU texel-centre convention. Values outside the finite opening
# must not leak across a tile seam, even when two levels overlap.
var shore75:PackedByteArray
func gap75(q:Vector3,id:int)->float:
	var cap=cap_bounds[id]
	var uv=Vector2(q.x-cap.x,q.z-cap.z)/(cap.w+.096)+Vector2(.5,.5)
	if uv.x<.0011 or uv.x>.9989 or uv.y<.0011 or uv.y>.9989:return -.0512
	var xy=uv*512.-Vector2(.5,.5)
	var x=floori(xy.x)
	var y=floori(xy.y)
	var at=(id>>4)*4194304+(id%16)*512+y*8192+x
	var lo=lerpf(shore75[at],shore75[at+1],xy.x-x)
	var hi=lerpf(shore75[at+8192],shore75[at+8193],xy.x-x)
	return (lerpf(lo,hi,xy.y-y)-128.)*.0004

func _pockets():
	var values=FileAccess.get_file_as_bytes("res://pockets.bin").to_float32_array()
	var traces=FileAccess.get_file_as_bytes("res://reflections.bin")
	var count=traces.size()/(112*48*4)
	var tex=Image.create_from_data(112,count*48,false,Image.FORMAT_RGBA8,traces)
	var vertices=PackedVector3Array()
	var coords=PackedVector2Array()
	vertices.resize(values.size()/4)
	coords.resize(vertices.size())
	var layer=-1
	for i in vertices.size():
		var k=i*4
		if i==0 or values[k+1]!=values[k-3]:layer+=1
		vertices[i]=Vector3(values[k],values[k+1],values[k+2])
		coords[i]=Vector2(values[k+3],float(layer)/count)
	assert(layer+1==count)
	# Reconstruct exactly the probe origin used by reflections.gd and
	# pass a small offset, preserving precision in the farthest chamber.
	var offset=PackedVector2Array()
	offset.resize(vertices.size())
	var start=0
	cap_bounds.clear()
	while start<vertices.size():
		var center=Vector3.ZERO
		var lo38=vertices[start]
		var hi38=lo38
		var last=start
		while last<vertices.size() and vertices[last].y==vertices[start].y:
			center+=vertices[last]
			lo38=lo38.min(vertices[last])
			hi38=hi38.max(vertices[last])
			last+=1
		var c38=.5*(lo38+hi38)
		var span38=maxf(hi38.x-lo38.x,hi38.z-lo38.z)
		cap_bounds.append(Vector4(c38.x,c38.y,c38.z,span38*1.053+.001))
		center*=1./(last-start)
		for i in range(start,last):
			var displacement=vertices[i]-center
			offset[i]=Vector2(displacement.x,displacement.z)
		start=last
	var arrays=[]
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=vertices
	arrays[Mesh.ARRAY_TEX_UV]=coords
	arrays[Mesh.ARRAY_TEX_UV2]=offset
	air.shader=preload("res://meniscus.gdshader")
	air.render_priority=-123
	var spans54=PackedFloat32Array()
	spans54.resize(512)
	assert(cap_bounds.size()<=spans54.size())
	for i in cap_bounds.size():
		spans54[i]=cap_bounds[i].w
	air.set_shader_parameter("widths54",spans54)
	var shelter58=FileAccess.get_file_as_bytes("res://shelter58.bin")
	assert(shelter58.size()==18432*cap_bounds.size())
	# Keep 16-bit coefficients packed as two bytes. This avoids a
	# low-precision gradient near one and works on RG8-only filters.
	var atlas58=Image.create(1536,960,false,Image.FORMAT_RG8)
	for idx58 in cap_bounds.size():
		var page58=Image.create_from_data(96,96,false,Image.FORMAT_RG8,shelter58.slice(idx58*18432,(idx58+1)*18432))
		atlas58.blit_rect(page58,Rect2i(0,0,96,96),Vector2i(idx58%16,idx58>>4)*96)
	air.set_shader_parameter("shelter58",ImageTexture.create_from_image(atlas58))
	# Every one-metre slab holds up to twelve polygon indices. Three
	# one-based bytes per float are exact even on the end slabs.
	var slabs55=PackedVector4Array()
	slabs55.resize(256)
	var cut55=PackedVector4Array()
	cut55.resize(160)
	assert(cap_bounds.size()<=cut55.size())
	for id55 in cap_bounds.size():
		cut55[id55]=cap_bounds[id55]
	for slab55 in slabs55.size():
		var ids55=Vector4.ZERO
		var count55=0
		for id55 in cap_bounds.size():
			var bound55=cap_bounds[id55]
			if absf(float(slab55)+.5-bound55.z)>.549+.5*bound55.w:
				continue
			assert(count55<12)
			ids55[count55/3]+=float((id55+1)<<(8*(count55%3)))
			count55+=1
		slabs55[slab55]=ids55
	var rim55=FileAccess.get_file_as_bytes("res://wetline.bin")
	assert(rim55.size()==8192*5120)
	shore75=rim55
	var surface55=ImageTexture.create_from_image(Image.create_from_data(8192,5120,false,Image.FORMAT_R8,rim55))
	var offset99=FileAccess.get_file_as_bytes("res://slope99.bin")
	if offset99.size()!=8192*5120:
		push_error("Missing raised contact sections")
		get_tree().quit(1)
		return
	var slope99=ImageTexture.create_from_image(Image.create_from_data(8192,5120,false,Image.FORMAT_R8,offset99))
	for mat55 in [rock,air]:
		mat55.set_shader_parameter("rise99",slope99)
		mat55.set_shader_parameter("wetline55",surface55)
		mat55.set_shader_parameter("cut55",cut55)
	rock.set_shader_parameter("slab55",slabs55)
	rock.set_shader_parameter("has_water55",true)
	air.set_shader_parameter("traces",ImageTexture.create_from_image(tex))
	air.set_shader_parameter("mineral",rock.get_shader_parameter("s_Color"))
	air.set_shader_parameter("pore54",rock.get_shader_parameter("tafoni"))
	air.set_shader_parameter("dye54",rock.get_shader_parameter("tafoni_albedo"))
	air.set_shader_parameter("front59",rock.get_shader_parameter("front45"))
	air.set_shader_parameter("veins59",rock.get_shader_parameter("parting44"))
	# Reuse the bank's volume textures. Secondary rock hits are in the same
	# world frame as primary surfaces, even outside the camera frustum.
	if DisplayServer.get_name()!="headless":
		for param81 in ["wall_pages","wall_atlas","wall_origin","rock_support"]:
			air.set_shader_parameter(param81,rock.get_shader_parameter(param81))
	var geo=MeshInstance3D.new()
	geo.mesh=ArrayMesh.new()
	geo.mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	geo.material_override=air
	geo.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(geo)

# Bin triangles by position before drawing. Each pass can now cull the
# rock on other sides of turns and outside the light frustum independently.
func _cell(f: FileAccess):
	var n=f.get_32()
	var k=f.get_32()
	if DisplayServer.get_name()=="headless":
		f.seek(f.get_position()+n*32+k*4)
		return
	var arrays=[]
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=f.get_buffer(n*12).to_vector3_array()
	arrays[Mesh.ARRAY_NORMAL]=f.get_buffer(n*12).to_vector3_array()
	if horizon.get_32()!=n:
		push_error("Stale visibility data, bake horizon.bin after cells.bin")
		get_tree().quit(1)
		return
	if settling.get_32()!=n:
		push_error("Stale sediment data, bake settle.bin after cells.bin")
		get_tree().quit(1)
		return
	arrays[Mesh.ARRAY_CUSTOM3]=settling.get_buffer(n*4)
	arrays[Mesh.ARRAY_CUSTOM2]=horizon.get_buffer(n*4)
	arrays[Mesh.ARRAY_CUSTOM1]=f.get_buffer(n*4)
	arrays[Mesh.ARRAY_CUSTOM0]=f.get_buffer(n*4)
	arrays[Mesh.ARRAY_INDEX]=f.get_buffer(k*4).to_int32_array()
	var mesh:=ArrayMesh.new()
	var flags=CELL_FORMAT
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],{},flags)
	var geo:=MeshInstance3D.new()
	geo.mesh=mesh
	geo.layers=2
	geo.material_override=rock
	add_child(geo)
	chunks.append(geo)
	var footing:PackedByteArray=arrays[Mesh.ARRAY_CUSTOM2]
	footing.append_array(arrays[Mesh.ARRAY_CUSTOM3])
	cell_footing.append(footing)
	cell_boxes.append(mesh.get_aabb())
	source_tris.append(k/3)

func _collision(f: FileAccess):
	var count=f.get_32()
	var size=f.get_32()
	var v=f.get_buffer(count*12).to_vector3_array()
	var idx=f.get_buffer(size*4).to_int32_array()
	var faces:=PackedVector3Array()
	faces.resize(size)
	for i in size: faces[i]=v[idx[i]]
	var body:=StaticBody3D.new()
	var col:=CollisionShape3D.new()
	var concave:=ConcavePolygonShape3D.new()
	concave.backface_collision=true
	concave.set_faces(faces)
	col.shape=concave
	body.add_child(col)
	add_child(body)

func point(d:float,j:=0)->Vector3:
	var m=meters[j]
	var i=clampi(m.bsearch(d),1,m.size()-1)
	return lines[j][i-1].lerp(lines[j][i],clampf(inverse_lerp(m[i-1],m[i],d),0,1))

func nearest(pos:Vector3,only_main:=false)->Vector3:
	var best:=Vector3(INF,0.,0.)
	for j in (1 if only_main else lines.size()):
		var p=lines[j]
		for i in range(1,p.size()):
			var a:Vector3=p[i-1]
			var b:Vector3=p[i]
			var c=Geometry3D.get_closest_point_to_segment(pos,a,b)
			var d=c.distance_to(pos)
			if d<best.x:
				best=Vector3(d,lerpf(meters[j][i-1],meters[j][i],c.distance_to(a)/b.distance_to(a)),j)
	return best

func _mat(m:StandardMaterial3D,tint:Color,emit:float):
	m.albedo_color=tint
	m.roughness=.69
	m.emission_enabled=true
	m.emission=tint
	m.emission_energy_multiplier=emit
	m.cull_mode=BaseMaterial3D.CULL_DISABLED

func _cylinder(a:Vector3,b:Vector3,r:float,mat:Material):
	var node:=MeshInstance3D.new()
	var cyl:=CylinderMesh.new()
	cyl.radial_segments=9
	cyl.rings=1
	cyl.top_radius=r
	cyl.bottom_radius=r
	cyl.height=a.distance_to(b)+r
	node.mesh=cyl
	node.material_override=mat
	node.position=(a+b)*.5
	node.quaternion=Quaternion(Vector3.UP,(b-a).normalized())
	add_child(node)

func _legacy_bow(a:Vector3,b:Vector3,f:float):
	var d=b-a
	var sag=minf(.140,d.length_squared()*(.0039+.00141*sin(a.y*2.13+a.z)))
	var current=Vector3(.31*sin(a.z*.71),-1.,.19).slide(d.normalized())
	var crossflow=Vector3(.29,.06,.25).slide(d.normalized())
	var bow=current*sag+crossflow*minf(.070,.0067*d.length())*sin(a.x+.72*a.z+3.*f)
	return a+d*f+bow*4.*f*(1.-f)

func _bow(a:Vector3,b:Vector3,f:float)->Vector3:
	if not weathered_line:return _legacy_bow(a,b,f)
	# Static elastic line between adjacent holds. The constant load gives
	# a parabola, the asymmetric pressure term changes sign along a span.
	# A small residual bend survives where the line was stored in coils.
	# Avoid clipping the curvature at the belly of a long span.
	if f==0.:return a
	if f==1.:return b
	var d=b-a
	var axis=d.normalized()
	var side=axis.cross(Vector3.UP).normalized()
	var phase=(a.x+b.x)*.211+(a.z+b.z)*.146
	var bias=sin(phase+.41*cos(a.y*.79))
	var length_m=d.length()
	var pressure=.0068*length_m*length_m
	var deflection=pressure/sqrt(1.+pressure*pressure/.026)
	var envelope=4.*f*(1.-f)
	var down=Vector3.DOWN.slide(axis)
	var drift=(.59+.13*cos(phase*1.43))*(1. if bias>=0. else -1.)
	var shear=(.82*cos(.67*phase)+.26*sin(a.y*.71))*(1.-2.*f)
	var weight=.48+.115*cos(a.x*.63+a.z*.37)
	var load=deflection*(down*weight+side*(drift+shear))
	var distance=f*length_m
	var turn=distance*(4.7+.89*cos(phase))+.47*sin(2.6*distance+b.x)+a.y
	var memory=minf(.0058,.00057*length_m*length_m)
	var set_bend=memory*(side*cos(turn)+down*.58*sin(turn))*(.62+.38*sin(1.8*distance+b.y))
	return a+d*f+envelope*(load+set_bend)

func _cord(a:Vector3,b:Vector3,rad:float,mat:Material):
	# Use one strip per span. Keep endpoints on the actual surveyed stations.
	var mesh=SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	var total=a.distance_to(b)
	var count=maxi(12,ceili(total*9.3)) if weathered_line else maxi(6,ceili(total*5.7))
	var side=(b-a).normalized().cross(Vector3.UP).normalized()
	var sides=10
	for j in count+1:
		var f=float(j)/count
		var p=_bow(a,b,f)
		var tangent=(_bow(a,b,f+.002)-_bow(a,b,f-.002)).normalized()
		var up=tangent.cross(side).normalized()
		var u=up.cross(tangent).normalized()
		for k in sides+1:
			var phi=float(k)/sides
			var n=u*cos(TAU*phi)+up*sin(TAU*phi)
			mesh.set_normal(n)
			mesh.set_uv(Vector2(phi,f*total))
			if weathered_line:mesh.set_uv2(Vector2(minf(f,1.-f)*total,a.x*.173+a.z*.319+a.y*.61))
			var thickness=1.+.051*sin(10.64*total*f+a.z)+.033*cos(23.7*f*total)
			if weathered_line:
				# The cross-section is flattened by each knot, relaxing
				# back into an irregular oval on the unsupported line.
				var flattened=1.-smoothstep(.014,.116,minf(f,1.-f)*total)
				thickness+=cos(2.*TAU*phi+4.2*total*f+a.y)*(.045+.13*flattened)
				thickness-=.081*flattened
			mesh.add_vertex(p+n*rad*thickness)
			if j>0 and k>0:
				var r=j*(sides+1)+k
				var q=r-sides-1
				for index in [q-1,r-1,q,q,r-1,r]:mesh.add_index(index)
	var geo=MeshInstance3D.new()
	geo.mesh=mesh.commit()
	geo.material_override=mat
	add_child(geo)

func _arrow(a:Vector3,dir:Vector3):
	preload("res://tag41.gd").new().attach(self,a,dir)

func _linework():
	const Tie=preload("res://fixings.gd")
	guide.shader=preload("res://braid.gdshader")
	branch.shader=guide.shader
	guide.set_shader_parameter("weathered",weathered_line)
	branch.set_shader_parameter("weathered",weathered_line)
	guide.set_shader_parameter("dye",Color("665a38") if weathered_line else Color("907349"))
	branch.set_shader_parameter("dye",Color("354b48") if weathered_line else Color("486b66"))
	ivory.shader=preload("res://marker.gdshader")
	_mat(seal,Color("171a1a"),0.)
	for j in lines.size():
		var p=lines[j]
		for i in range(1,p.size()):
			var a=p[i-1]
			var dir=(p[i]-a).normalized()
			var radius=.00221 if j==0 else .00207
			var material=guide if j==0 else branch
			if weathered_line and Tie.FAIRLEADS.has(Vector2i(j,i)):
				var pin=Tie.intermediate(j,i,a,p[i])
				_cord(a,pin,radius,material)
				a=pin
			_cord(a,p[i],radius,material)
			var tagged=j==0 and (i%3==0 or i in [4,11,16,23,32,54,56])
			if tagged:
				var f=1.-.43/p[i].distance_to(a)
				var t=_bow(a,p[i],f+.002)-_bow(a,p[i],f-.002)
				var centre=_bow(a,p[i],f)
				_arrow(centre,t.normalized() if weathered_line else dir)
				add_guide_check(centre,meters[0][i]-.43)
			elif j==0 and i+1<p.size() and dir.dot(p[i].direction_to(p[i+1]))<.68:
				add_guide_check(p[i],meters[0][i])
			if j>0 and (i==1 or i==p.size()-1):
				_cylinder(p[i-1],p[i-1]+dir*.074,.016,branch)

func add_guide_check(at:Vector3,station:float):
	# Leave time to look back into the passage between two inspections.
	if not guide_checks.is_empty() and station-guide_checks[-1].w<5.3:return
	guide_checks.append(Vector4(at.x,at.y,at.z,station))

# Keep references only. The first DXR frame after tie_off uploads the final
# same geometry once. Positions include sag, hardware offsets and rope taper.
func _collect_linework(start:int):
	for i in range(start,get_child_count()):
		var child=get_child(i)
		if child is MeshInstance3D:
			linework.append(child)
			child.visible=guide_visible

func set_guide_visible(enabled:bool):
	if guide_visible==enabled:return
	guide_visible=enabled
	for piece in linework:piece.visible=enabled

func tie_off():
	if ties_built:return
	ties_built=true
	var begin=get_child_count()
	preload("res://fixings.gd").new().attach(self)
	_collect_linework(begin)

func _surface():
	var plane=MeshInstance3D.new()
	var sheet=PlaneMesh.new()
	sheet.size=Vector2(36,36)
	# World-space displacement and movable shoreline contact. The centre
	# of the sheet gets the densest sampling via the vertex shader.
	sheet.subdivide_width=383
	sheet.subdivide_depth=383
	plane.extra_cull_margin=.045
	plane.mesh=sheet
	spring51.shader=preload("res://surface.gdshader")
	# Use the same local clock, limestone and sunlight as the walls.
	# The wall sampler has no mip chain. Keep it immutable and filter
	# a dedicated copy for reflection and transmission footprints.
	var bedrock86:Image=rock.get_shader_parameter("s_Color").get_image()
	if bedrock86.is_compressed():bedrock86.decompress()
	if not bedrock86.has_mipmaps():bedrock86.generate_mipmaps()
	spring51.set_shader_parameter("stone51",ImageTexture.create_from_image(bedrock86))
	for uniform51 in ["spring_depth","spring_ready","sun_flux","sunmask86"]:
		spring51.set_shader_parameter(uniform51,rock.get_shader_parameter(uniform51))
	for file51 in ["spring_floor","spring_roof","sky51"]:
		var bytes=FileAccess.get_file_as_bytes("res://"+file51+".bin")
		var sky:bool=file51=="sky51"
		if bytes.size()!=(6291456 if sky else 8388608):
			push_error("Invalid spring data "+file51)
			get_tree().quit(1)
			return
		var img=Image.create_from_data(2048 if sky else 1024,512 if sky else 1024,false,Image.FORMAT_RGBH if sky else Image.FORMAT_RGBAH,bytes)
		if sky:img.generate_mipmaps()
		spring51.set_shader_parameter(file51,ImageTexture.create_from_image(img))
	# Positive vertical depth, linear paint and low-pass world normals.
	for key87 in ["spring_depth87","spring_dye87","spring_normal87","roof_dye87","roof_normal87"]:
		var data87=FileAccess.get_file_as_bytes("res://"+key87+".bin")
		if data87.size()!=2048*2048*4:
			push_error("Invalid limestone data "+key87)
			get_tree().quit(1)
			return
		var height87:bool=key87=="spring_depth87"
		var image87=Image.create_from_data(2048,2048,false,Image.FORMAT_RF if height87 else Image.FORMAT_RGBA8,data87)
		if not height87:image87.generate_mipmaps()
		spring51.set_shader_parameter(key87,ImageTexture.create_from_image(image87))
	plane.material_override=spring51
	plane.position.z=4.
	plane.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(plane)
