extends RefCounted
# Local axes are the unchanged surveyed span tangent, board width and face.
# Distances for tooling the plate are millimetres. The final vertices, not
# a coverage mask, are handed to both the raster and DXR shadow passes.
const FRONT = -36.
const REAR = 4.
const BORE = 3.45
const PITCH = 6.6
const SPREAD = 2.90
const HALF = 1.65
const LIP = .70
const ARC = 6
const OFFSET = 3.70
var origin:Vector3
var frame:Basis
var st:=SurfaceTool.new()
var order:int
static var lace_material:ShaderMaterial

func _vertex(p:Vector3,n:Vector3,region:float):
	st.set_normal(frame*n)
	st.set_uv(Vector2(p.x,p.y)*.001)
	st.set_uv2(Vector2(region,origin.z))
	st.add_vertex(origin+frame*Vector3(p.x,p.y,OFFSET+p.z)*.001)
	order+=1

# Draw the left or right semicircle from top to bottom. Make endpoints
# exact so each face partition mates with both conical countersinks.
func _arc(x:float,y:float,left:bool,r:float)->PackedVector2Array:
	var a=PackedVector2Array([Vector2(x,y+r)])
	for i in range(1,ARC):
		var phi=float(i)*PI/ARC
		a.append(Vector2(x+(-r if left else r)*sin(phi),y+r*cos(phi)))
	a.append(Vector2(x,y-r))
	return a

func _joint(x:float,left:bool)->PackedVector2Array:
	var pitch=PITCH+(SPREAD if x==REAR else 0.)
	var a=_arc(x,pitch,left,BORE+LIP)
	a.append_array(_arc(x,-pitch,left,BORE+LIP))
	if not left:a.reverse()
	return a

func _ring(x:float,y:float,r:float)->PackedVector2Array:
	var a=_arc(x,y,true,r)
	var b=_arc(x,y,false,r)
	b.reverse()
	a.append_array(b.slice(1,ARC))
	return a

func _outline(b:float)->Array:
	# Soften the nose, both barbs and the concave saddle. The cuts
	# on FRONT and REAR divide the drilled face into three simple loops.
	var k=Vector2(FRONT,13.76-.74*b)
	var l=Vector2(REAR,27.52-.74*b)
	var tip=PackedVector2Array([
		Vector2(k.x,-k.y),Vector2(-73.75+1.52*b,-.90+.22*b),
		Vector2(-75.31+1.6*b,-.49+.13*b),Vector2(-75.79+1.64*b,0.),
		Vector2(-75.31+1.6*b,.49-.13*b),Vector2(-73.75+1.52*b,.90-.22*b),k])
	var fork=PackedVector2Array([
		l,Vector2(46.75-.1*b,42.23-.77*b),Vector2(48.42-.51*b,42.21-.72*b),
		Vector2(48.91-.71*b,40.96-.07*b),Vector2(46.16-.69*b,31.07+.32*b),
		Vector2(45.23-.51*b,29.37+.51*b),Vector2(15.35-.5*b,3.70+.52*b),
		Vector2(13.04-.66*b,1.54+.35*b),Vector2(12.72-.78*b,0.)])
	for i in range(fork.size()-2,-1,-1):fork.append(Vector2(fork[i].x,-fork[i].y))
	return [tip,fork]

func _face(poly:PackedVector2Array):
	var indices=Geometry2D.triangulate_polygon(poly)
	assert(indices.size()==3*(poly.size()-2))
	for sign_z in [1.,-1.]:
		var start=order
		for uv in poly:_vertex(Vector3(uv.x,uv.y,sign_z*HALF),Vector3(0.,0.,sign_z),0.)
		for i in range(0,indices.size(),3):
			var a=indices[i]
			var b=indices[i+1]
			var c=indices[i+2]
			var flip=(poly[b]-poly[a]).cross(poly[c]-poly[a])*sign_z<0.
			st.add_index(start+a)
			st.add_index(start+(c if flip else b))
			st.add_index(start+(b if flip else c))

func _edge(shell:PackedVector2Array,skin:PackedVector2Array,bore:bool):
	# The clockwise profile and counterclockwise bores share the same
	# winding here because frame is left handed in Godot coordinates.
	var region=.97 if bore else .64
	for i in shell.size():
		var j=(i+1)%shell.size()
		var a=shell[i]
		var b=shell[j]
		var u=skin[i]
		var v=skin[j]
		var va=[Vector3(u.x,u.y,-HALF),Vector3(a.x,a.y,LIP-HALF),Vector3(a.x,a.y,HALF-LIP),Vector3(u.x,u.y,HALF)]
		var vb=[Vector3(v.x,v.y,-HALF),Vector3(b.x,b.y,LIP-HALF),Vector3(b.x,b.y,HALF-LIP),Vector3(v.x,v.y,HALF)]
		for h in 3:
			var first=order
			var n=(va[h+1]-va[h]).cross(vb[h]-va[h]).normalized()
			for p in [va[h],va[h+1],vb[h+1],vb[h]]:_vertex(p,n,region if h==1 else region*.55)
			for index in [0,1,2,0,2,3]:st.add_index(first+index)

func _plate():
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var skin=_outline(1.)
	var shell=_outline(0.)
	var head:PackedVector2Array=skin[0]
	var fork:PackedVector2Array=skin[1]
	_face(head+_joint(FRONT,true))
	_face(PackedVector2Array([head[-1],fork[0]])+_joint(REAR,true)+PackedVector2Array([fork[-1],head[0]])+_joint(FRONT,false))
	_face(fork+_joint(REAR,false))
	_edge(shell[0]+shell[1],head+fork,false)
	for x in [FRONT,REAR]:
		var pitch=PITCH+(SPREAD if x==REAR else 0.)
		for y in [pitch,-pitch]:_edge(_ring(x,y,BORE),_ring(x,y,BORE+LIP),true)

# A pair of closed dark cord loops through four real holes. The return
# strand bears on the back of the 4.42 mm guide, not on the lamp side.
func _lace(tie:SurfaceTool,x:float,first:int)->int:
	var yz=PackedVector2Array([
		Vector2(0.,6.62),Vector2(2.45,6.62),Vector2(3.39,6.28),Vector2(4.09,5.58),
		Vector2(4.50,4.65),Vector2(4.50,2.75),Vector2(3.50,-.89),
		Vector2(2.53,-2.12),Vector2(1.39,-2.91),Vector2(0.,-3.10)])
	if x==REAR:
		for i in range(1,6):yz[i].x+=SPREAD
		yz[6]=Vector2(5.48,-.52)
		yz[7]=Vector2(3.56,-1.85)
		yz[8]=Vector2(1.72,-2.80)
	for i in range(yz.size()-2,0,-1):yz.append(Vector2(-yz[i].x,yz[i].y))
	const SIDES=6
	var seed=origin.z*.74+x
	var d=0.
	var shade=Color("796140").srgb_to_linear().lerp(Color("413727").srgb_to_linear(),.46+.25*sin(seed))
	for i in yz.size()+1:
		var at=i%yz.size()
		var p=yz[at]
		if i>0:d+=p.distance_to(yz[i-1])
		var slope=(yz[(at+1)%yz.size()]-yz[at-1]).normalized()
		for h in SIDES+1:
			var phi=TAU*(float(h%SIDES)+.5)/SIDES
			var n=Vector3(cos(phi),slope.y*sin(phi),-slope.x*sin(phi))
			var q=Vector3(x+.43*sin(seed+.34*p.x),p.x,p.y)
			tie.set_color(shade)
			tie.set_normal(frame*n)
			tie.set_uv(Vector2(float(h)/SIDES,d*.001))
			tie.set_uv2(Vector2(0.,.00132))
			tie.add_vertex(origin+frame*(q+1.32*n)*.001)
			if i>0 and h>0:
				var r=first+i*(SIDES+1)+h
				var l=r-SIDES-1
				for index in [l-1,l,r-1,l,r,r-1]:tie.add_index(index)
	return first+(yz.size()+1)*(SIDES+1)

func attach(parent:Node3D,a:Vector3,dir:Vector3):
	origin=a
	var u=dir.cross(Vector3.UP).normalized()
	var v=u.cross(dir).normalized()
	var across=(u*.835+v*.55).normalized()
	frame=Basis(dir,across,across.cross(dir).normalized())
	_plate()
	var board=MeshInstance3D.new()
	board.mesh=st.commit()
	board.material_override=parent.ivory
	parent.add_child(board)
	var tie=SurfaceTool.new()
	tie.begin(Mesh.PRIMITIVE_TRIANGLES)
	_lace(tie,REAR,_lace(tie,FRONT,0))
	var loops=MeshInstance3D.new()
	loops.mesh=tie.commit()
	if lace_material==null:
		lace_material=ShaderMaterial.new()
		lace_material.shader=preload("res://fixings.gdshader")
		lace_material.set_shader_parameter("weathered",parent.weathered_line)
	loops.material_override=lace_material
	parent.add_child(loops)
