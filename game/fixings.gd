extends RefCounted
# Visual lashings only. No physics bodies are added to the surveyed route.
var mesh=SurfaceTool.new()
var material=ShaderMaterial.new()
var state:PhysicsDirectSpaceState3D
var cave
var exclude:Array[RID]=[]
var strands=0
var directions=[Vector2.ZERO,Vector2(.23,0.),Vector2(-.23,0.),Vector2(0.,-.34),
	Vector2(.44,-.32),Vector2(-.44,-.32),Vector2(.65,.22),Vector2(-.65,.22),Vector2(0.,-.76)]
var umber=Color("826449").srgb_to_linear()
var twine=Color("896e47").srgb_to_linear()
var cord=Color("645941").srgb_to_linear()
var wrap=Color("38362d").srgb_to_linear()
var steel=Color("6d7069").srgb_to_linear()
var oxide=Color("443e31").srgb_to_linear()

# Auxiliary ties on exposed shoulders. The key is (route, next station).
# Fraction along chord, transverse shift in metres, surveyed-mesh seat and
# outward normal. These are placements in the simulated rock, not survey data.
const FAIRLEADS={
	Vector2i(0,4):[.33,.49,Vector3(1.76014,-6.58042,15.5155),Vector3(.83447,.54843,.05372)],
	Vector2i(0,5):[.33,.46,Vector3(-.83822,-11.97523,25.30602),Vector3(-.48191,.81208,.32908)],
	Vector2i(0,7):[.61,.41,Vector3(-2.97454,-10.27515,40.73646),Vector3(-.34065,.53028,.77638)],
	Vector2i(0,34):[.61,.42,Vector3(-36.5878,-24.5064,135.03033),Vector3(.35609,.27276,.89376)],
	Vector2i(0,47):[.69,.39,Vector3(-42.73695,-21.32339,179.94213),Vector3(-.55692,.64457,-.52381)],
	Vector2i(0,53):[.48,.45,Vector3(-42.18321,-16.86557,205.6551),Vector3(.97618,.20768,-.06278)],
	Vector2i(1,5):[.535,.37,Vector3(-5.74807,-11.91137,71.78559),Vector3(-.21351,.11094,.97062)]
}

static func intermediate(j:int,k:int,a:Vector3,b:Vector3)->Vector3:
	var row=FAIRLEADS[Vector2i(j,k)]
	var chord=a.lerp(b,row[0])
	return chord+chord.direction_to(row[2])*row[1]

func read_mounts()->Dictionary:
	# The release pack includes the draw cells, not the offline karst source.
	# Verify hashes during validation, and header/length at normal startup.
	if not FileAccess.file_exists("res://anchor_hits.json"):return {}
	var data=JSON.parse_string(FileAccess.get_file_as_string("res://anchor_hits.json"))
	if not data is Dictionary:return {}
	var path="res://cells.bin"
	var rock=FileAccess.open(path,FileAccess.READ)
	if not rock or rock.get_length()!=int(data.get("cells_bytes",-1)) or rock.get_32()!=0x43374f56:return {}
	if OS.get_cmdline_user_args().has("verify-mounts"):
		if FileAccess.get_sha256(path)!=data.get("cells_sha256",""):return {}
	if data.get("line_sha256","")!=FileAccess.get_sha256("res://line.json"):return {}
	return data.get("contacts",{})

func attach(parent:Node3D):
	var baked=read_mounts()
	var from_visual=0
	var from_physics=0
	cave=parent
	state=cave.get_world_3d().direct_space_state
	for item in parent.get_parent().get_children():
		if item is CharacterBody3D:exclude.append(item.get_rid())
	material.shader=preload("res://fixings.gdshader")
	material.set_shader_parameter("weathered",parent.weathered_line)
	for j in cave.lines.size():
		var stations:PackedVector3Array=cave.lines[j]
		for k in range(1,stations.size()):
			var start=stations[k]
			var to_prev=start.direction_to(stations[k-1])
			var to_next=start.direction_to(stations[k+1]) if k+1<stations.size() else Vector3.DOWN
			var before=stations[k-1]
			if cave.weathered_line and FAIRLEADS.has(Vector2i(j,k)):
				var row=FAIRLEADS[Vector2i(j,k)]
				var pin=intermediate(j,k,before,start)
				var rock={"position":row[2],"normal":row[3].normalized()}
				lashing(pin,rock,k,j,pin.direction_to(cave._bow(before,pin,.996)),
					pin.direction_to(cave._bow(pin,start,.004)),true)
				before=pin
			var pull=-(to_prev+to_next)
			if k+1==stations.size():
				if j in [1,2]:continue # shared return stations on the main traverse
				pull=to_prev*.18+Vector3.DOWN
			if pull.length()<.117:continue
			var target={}
			var entry=baked.get("%d/%d"%[j,k],[])
			if entry is Array and entry.size()==9:
				var original=Vector3(entry[0],entry[1],entry[2])
				var seat=Vector3(entry[3],entry[4],entry[5])
				var surface=Vector3(entry[6],entry[7],entry[8])
				if original.distance_to(start)<.0002 and seat.is_finite() and surface.is_normalized():
					target={"position":seat,"normal":surface}
					from_visual+=1
			if target.is_empty():
				target=anchor(start,pull.normalized(),to_prev,to_next,j)
				from_physics+=1
			if target:
				# Match the cuffs to the local tangent of the dressed cable.
				# Keep seat selection on the original chord and survey stations.
				if cave.weathered_line:
					to_prev=start.direction_to(cave._bow(before,start,.996))
					if k+1<stations.size():
						var after=stations[k+1]
						if FAIRLEADS.has(Vector2i(j,k+1)):after=intermediate(j,k+1,start,after)
						to_next=start.direction_to(cave._bow(start,after,.004))
				lashing(start,target,k,j,to_prev,to_next)
	if OS.get_cmdline_user_args().has("verify-mounts"):
		print("Mounts from visual mesh: ",from_visual,", collision fallback: ",from_physics)
		if cave.weathered_line:print("Intermediate holds: ",FAIRLEADS.size())
	state=null
	cave=null

func anchor(p:Vector3,pull:Vector3,a:Vector3,b:Vector3,line:int):
	# Prefer a short, near-normal connection on the outside of a bend.
	# Incline overhead pulls away from the diver travelling above the line.
	if pull.y>.55:
		var side=(a-b).cross(Vector3.UP).normalized()
		if pull.dot(side)<0.:side=-side
		pull=(Vector3(pull.x,.25,pull.z)+side*.74).normalized()
	var right=pull.cross(Vector3.UP).normalized()
	if right.length_squared()<.5:right=Vector3.RIGHT
	var up=right.cross(pull)
	var best={}
	var score=INF
	for offset in directions:
		var u=(pull+offset.x*right+offset.y*up).normalized()
		if u.y>.62 or u.dot(a)>.63 or u.dot(b)>.63:continue
		var hit=state.intersect_ray(PhysicsRayQueryParameters3D.create(p,p+u*11.,4294967295,exclude))
		if hit.is_empty():continue
		if hit.position.y>-.12:continue
		var n:Vector3=hit.normal
		var value=p.distance_to(hit.position)+3.4*(1.-u.dot(pull))+1.25*(1.+u.dot(n))
		if line>0:
			# Keep the short ties of returning branches clear of the main crossing.
			var route=cave.lines[0]
			var near=1.
			var lift=Vector3.UP*.55
			for i in range(1,route.size()):
				var sep=Geometry3D.get_closest_points_between_segments(p,hit.position,route[i-1]+lift,route[i]+lift)
				near=minf(near,sep[0].distance_to(sep[1]))
			value+=maxf(0.,.43-near)*27.
		if value<score:
			best=hit
			score=value
	if best.is_empty():best=state.intersect_ray(PhysicsRayQueryParameters3D.create(p,p+Vector3.DOWN*12.,4294967295,exclude))
	return best

# Transport a circular section down a free curve, keeping UVs in metres.
func tube(points:PackedVector3Array,r:float,col:Color,metal:=0.,sides:=7,welded:=Vector3.ZERO):
	var side=Vector3.ZERO
	var d=0.
	var base=strands
	for i in points.size():
		var pt=points[i]
		var t=points[maxi(i-1,0)].direction_to(points[mini(i+1,points.size()-1)])
		if welded!=Vector3.ZERO:
			var n=points.size()-1
			t=points[(i+n-1)%n].direction_to(points[(i+1)%n])
			side=welded
		if i>0:d+=pt.distance_to(points[i-1])
		side=side.slide(t).normalized()
		if side.length_squared()<.5:side=t.cross(Vector3.UP if absf(t.y)<.85 else Vector3.RIGHT).normalized()
		var up=t.cross(side)
		for h in sides+1:
			var f=float(h)/sides
			var n=side if h==sides else side*cos(TAU*f)+up*sin(TAU*f)
			mesh.set_color(col)
			mesh.set_normal(n)
			mesh.set_uv(Vector2(f,d))
			mesh.set_uv2(Vector2(metal,r))
			mesh.add_vertex(pt+n*r)
			strands+=1
			if i>0 and h>0:
				var l=base+i*(sides+1)+h
				var q=l-sides-1
				for index in [q-1,l-1,q,q,l-1,l]:mesh.add_index(index)

	if welded!=Vector3.ZERO:return
	# Flatten the cut ends. The starting and finishing hems are dark with silt.
	for tip in [false,true]:
		var i=points.size()-1 if tip else 0
		var outer=base+(sides+1)*i
		var normal=points[i-1 if tip else 1].direction_to(points[i])
		mesh.set_color(col*.43)
		mesh.set_normal(normal)
		mesh.set_uv(Vector2(.5,d if tip else 0.))
		mesh.set_uv2(Vector2(metal,r))
		mesh.add_vertex(points[i])
		for h in sides:
			mesh.add_index(strands)
			mesh.add_index(outer+h+int(tip))
			mesh.add_index(outer+h+int(not tip))
		strands+=1

func coil(origin:Vector3,axis:Vector3,side:Vector3,r:float,step_size:float,turns:int,thickness:float,color:Color,metal:=0.,oval:=1.,bound:=false):
	var up=axis.cross(side)
	var path=PackedVector3Array()
	var num=turns*(16 if turns==1 else 10)
	for i in num+1:
		var s=float(i)*turns/num
		var irregularity=.0 if metal>.1 else (.031 if bound else .058)
		var radius=r*(1.+irregularity*(sin(2.54*s)+.61*sin(11.33*s)))
		var drift=step_size*(s+irregularity*.56*sin(s*2.84))
		path.append(origin+axis*drift+radius*(cos(TAU*s)*side*oval+sin(TAU*s)*up))
	if metal>.1 and step_size==0.:
		path[-1]=path[0]
		tube(path,thickness,color,metal,7,axis)
	else:
		tube(path,thickness,color,metal)

# Lathe profile in millimetres (axial distance, radius). Actual facets
# and relieved shoulders survive in the geometry sent to the ray tracer.
func machined(pos:Vector3,axis:Vector3,side:Vector3,profile:PackedVector2Array,facets:int,colors:Array,irons:Array):
	var up=axis.cross(side)
	for j in facets:
		var a=TAU*float(j)/facets
		var b=TAU*float((j+1)%facets)/facets
		var radial=[side*cos(a)+up*sin(a),side*cos(b)+up*sin(b)]
		for h in profile.size()-1:
			var lo=profile[h]
			var hi=profile[h+1]
			var face=[axis*lo.x+radial[0]*lo.y,axis*hi.x+radial[0]*hi.y,
				axis*hi.x+radial[1]*hi.y,axis*lo.x+radial[1]*lo.y]
			var normal=(face[3]-face[0]).cross(face[1]-face[0]).normalized()
			for k in 4:
				mesh.set_normal(normal)
				mesh.set_color(colors[h])
				mesh.set_uv2(Vector2(irons[h],lo.y*.001))
				mesh.set_uv(Vector2(float(j+int(k>=2))/facets,(hi.x if k in [1,2] else lo.x)*.001))
				mesh.add_vertex(pos+face[k]*.001)
			for k in [0,1,2,0,2,3]:mesh.add_index(strands+k)
			strands+=4
		for tip in [false,true]:
			var rim=profile[-1] if tip else profile[0]
			for k in 3:
				mesh.set_color((colors[-1] if tip else colors[0])*.78)
				mesh.set_normal(axis if tip else -axis)
				mesh.set_uv(Vector2(.5,.001*rim.x))
				mesh.set_uv2(Vector2(irons[-1] if tip else irons[0],rim.y*.001))
				mesh.add_vertex(pos+(axis*rim.x+(Vector3.ZERO if k==0 else radial[k-1]*rim.y))*.001)
			for k in [0,2,1] if tip else [0,1,2]:mesh.add_index(strands+k)
			strands+=3


func lashing(p:Vector3,hit:Dictionary,k:int,j:int,prev:Vector3,next:Vector3,short_hold:=false):
	var wall:Vector3=hit.position
	var out:Vector3=hit.normal
	var t=p.direction_to(wall)
	if out.dot(t)>0.:out=-out
	var tangent=(prev-next).slide(t).normalized()
	if tangent.length_squared()<.5:tangent=Vector3.FORWARD.slide(t).normalized()
	var binormal=t.cross(tangent)
	mesh=SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	strands=0
	# Steel eye and shank seated below the collision surface to allow for rock relief.
	var axis=out.lerp(-t,.28).normalized()
	var phase=sin(.91*p.z+.76*p.x+3.8*j)
	var trim=(.83+.18*phase) if cave.weathered_line else 1.
	var stem=wall+axis*(.057 if short_hold else .078*trim)
	var eye=stem+axis*.019
	var rod=tangent.slide(axis).normalized()
	var perp=axis.cross(rod)
	tube([wall-axis*.19,stem],.009,oxide,.55)
	machined(wall,axis,rod,[Vector2(-18.,22.),Vector2(16.,22.),Vector2(17.6,24.5),Vector2(23.4,24.5),
			Vector2(25.,22.),Vector2(26.6,22.),Vector2(28.,20.6)],10,
			[oxide,wrap,wrap,wrap,oxide,oxide],[.39,.31,.31,.31,.39,.39])
	machined(wall,axis,rod,[Vector2(27.,14.),Vector2(28.5,15.5),Vector2(41.4,15.5),Vector2(43.,13.7)],6,
			[steel,steel,steel],[.85,.85,.85])
	coil(eye,perp,axis,.019,0.,1,.005,steel,.93,1.23)
	# A backed-up short tether returns along itself at each knot.
	var sling=eye+axis*.023
	var origin=p+t*.016
	var along=origin.direction_to(sling)
	var side=binormal.slide(along).normalized()
	var dim=side.cross(along)
	var tip=sling-along*.035
	var length_m=origin.distance_to(tip)
	var bend=PackedVector3Array()
	var span=maxi(7,ceili(7.2*length_m))
	var sag=minf(.095,(.017+.008*phase if cave.weathered_line else .010)*length_m*length_m)
	var flow=Vector3(.31*sin(p.z*.71),-1.,.19).slide(along)
	for i in span+1:
		var fraction=float(i)/span
		var shear=side*(.24*phase+.31*sin(4.8*fraction+phase)) if cave.weathered_line else Vector3.ZERO
		bend.append(origin.lerp(tip,fraction)+(flow+shear)*sag*4.*fraction*(1.-fraction))
	var color=cord.lerp(twine,.19+.34*(.5+.5*sin(k*23.+j)))
	tube(bend,.00305,color.lerp(twine,.31))
	tube([origin+along*(.101+.018*trim)+side*.008-Vector3.UP*(.024*trim),origin+along*.101+side*.006-Vector3.UP*.007,
		origin+along*.082+side*.005,origin+side*.005,p+side*.0055,p-along*.006,p-side*.0055,
		origin-side*.005,origin+along*.063-side*.0048],.0032,umber)
	coil(origin+along*.003,along,side,.0076,.0059,5,.00325,color)
	tube([origin+side*.008+along*.032,origin-side*.004+dim*.009+along*.022,
		origin-side*.009+dim*.003+along*.014,origin-dim*.007+along*.002],.00305,twine)
	coil(origin+along*.036,along,side,.0067,.0044,4,.0027,wrap)
	coil(p+prev*.011,prev,binormal.slide(prev).normalized(),.00465,.00495,3 if short_hold else 5,.0029,wrap,0.,1.,true)
	if next!=Vector3.DOWN or not cave.weathered_line:
		coil(p+next*.011,next,binormal.slide(next).normalized(),.00435,.0048,3,.0026,twine,0.,1.,true)
	var back=sling-along*.045
	# Feed the bight through the eye and wrap around the far side of the ring.
	tube([back,sling+axis*.014+perp*.009,sling+perp*.0085,
		sling-axis*.008+perp*.005,sling-axis*.008-perp*.005,
		sling-perp*.0085,sling+axis*.014-perp*.008,back-perp*.005,
		back-along*.012-perp*.006,back-along*.024-perp*.015],.0032,color)
	coil(back,along,side,.0068,.0052,5,.003,umber)
	var piece=MeshInstance3D.new()
	piece.mesh=mesh.commit()
	piece.material_override=material
	cave.add_child(piece)
