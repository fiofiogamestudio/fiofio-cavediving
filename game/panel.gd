extends Control
var sim
const INK=Color("07161c")
const CHALK=Color("eff6f4")
const QUIET=Color("a2b7ba")
const CYAN=Color("99e5da")
const GOLD=Color("f6c867")
const RED=Color("ff6a4f")
const RULE=Color(.64,.83,.86,.24)
var action=0
var normal=SystemFont.new()
var heavy=SystemFont.new()
var mono=SystemFont.new()
var title=SystemFont.new()
var grad=GradientTexture1D.new()
var hot=[]
var prev=""

func _ready():
	size=Vector2(1600,900)
	normal.font_names=["Microsoft YaHei UI","Microsoft YaHei","Noto Sans CJK SC"]
	heavy.font_names=normal.font_names
	heavy.font_weight=700
	mono.font_names=["Consolas","Courier New"]
	title.font_names=["Bahnschrift","Arial"]
	title.font_weight=600
	grad.gradient=Gradient.new()
	grad.gradient.offsets=PackedFloat32Array([0.,.29,.64,1.])
	grad.gradient.colors=PackedColorArray([Color(.008,.04,.057,.96),Color(.008,.04,.057,.75),Color(.008,.04,.057,.10),Color(.008,.04,.057,0.)])
	grad.width=512

func label(x,y,t,sz=20,col=CHALK,font=normal,alignment=0):
	var s=str(t)
	var px=x-font.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,sz).x*.5*alignment
	var p=Vector2(roundf(px),roundf(y))
	draw_string(font,p+Vector2(1,2),s,HORIZONTAL_ALIGNMENT_LEFT,-1,sz,Color(.0,.018,.026,col.a*.52))
	draw_string(font,p,s,HORIZONTAL_ALIGNMENT_LEFT,-1,sz,col)
func segment(x,y,u,v,color=RULE,w=1.0):
	draw_line(Vector2(x,y),Vector2(u,v),color,w,true)
func timer(time):
	var s=int(time)
	return "%02d:%02d:%02d"%[int(s/3600),int(s/60)%60,s%60]
func button(x,y,w,h,txt,key,id,main=false):
	var r=Rect2(x,y,w,h)
	var hover=r.has_point(get_local_mouse_position())
	hot.append([r,id])
	var fill=main or hover
	var color=(Color.WHITE if hover else GOLD) if fill else Color(.033,.09,.12,.45)
	draw_rect(r,color)
	if not fill: draw_rect(r,Color(.72,.86,.88,.55),false,1.5)
	var fg=INK if fill else CHALK
	draw_string(heavy,Vector2(x+23,y+h*.5+8),txt,HORIZONTAL_ALIGNMENT_LEFT,-1,21,fg)
	var lenkey=mono.get_string_size(key,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x
	draw_string(mono,Vector2(x+w-22-lenkey,y+h*.5+6),key,HORIZONTAL_ALIGNMENT_LEFT,-1,16,fg)
func _input(e):
	if sim==null or sim.state=="live" or sim.qa!=null:return
	if e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_LEFT and e.pressed:
		for item in hot:
			if not item[0].has_point(get_local_mouse_position()):continue
			get_viewport().set_input_as_handled()
			match item[1]:
				"free":sim.fresh(false)
				"auto":sim.fresh(true)
				"resume":sim.hold("live")
				"title":sim.fresh(false,true)
				"quit":sim.shutdown()
				"map":sim.hold("map")
				"pause":sim.hold("pause")
			return
func _draw():
	if sim==null:return
	hot.clear()
	if sim.state=="title":opening()
	elif sim.state=="live":
		if not sim.clean:hud()
	else:slate()
func logo(x,y):
	for i in 3:
		var pts=PackedVector2Array()
		for j in 35:
			var a=TAU*j/34.
			var radius=(1.+.11*sin(a*3.)+.13*cos(a*2.+.84))
			pts.append(Vector2(x+cos(a)*radius*(26-i*7)+i*2.,y+sin(a)*radius*(19-i*4)))
		draw_polyline(pts,GOLD,1.8,true)
	draw_circle(Vector2(x+4,y),2.8,GOLD)
	label(x+48,y+8,"B E L O W",24,CHALK,title)
func opening():
	draw_texture_rect(grad,Rect2(0,0,1600,900),false)
	logo(121,91)
	segment(94,153,550,153)
	label(1507,80,"F6   光追"+sim.eye.rt.name+"      F7   "+("高采样" if sim.cinema else "标准采样")+"      F11   全屏      ESC   退出",16,CHALK,normal,2)
	if sim.scan_mode:
		label(96,241,"W A L E S    /    S U M P   9",17,GOLD,mono)
		label(89,351,"BELOW",85,CHALK,heavy)
		label(96,405,"Porth yr Ogof",35,CHALK,title)
		label(97,450,"威尔士    /    9 号水下通道    ·    摄影测量洞体",19,QUIET)
		segment(96,494,546,494)
		label(96,544,"跟随镜头往返，或在路线附近自由潜游。",19,CHALK)
		button(96,628,219,64,"自由潜游","ENTER","free",true)
		button(331,628,213,64,"自动导游","P","auto")
		label(96,739,"WASD 接管    P 切换导游    H 切换界面    Esc 暂停",18,QUIET)
		label(96,828,"模型比例未经校核，路线、水深和光照均为模拟。",16,QUIET)
		return
	label(96,241,"S L O V E N I A    /    0 1",17,GOLD,mono)
	label(89,351,"BELOW",85,CHALK,heavy)
	label(96,405,"Veliko okence",35,CHALK,title)
	label(97,450,"斯洛文尼亚    /    弗尔赫尼卡    ·    洞穴潜水模拟",19,QUIET)
	segment(96,494,546,494)
	label(96,538,"293.81 m",29,CHALK,mono)
	label(96,570,"主线长度",16,QUIET)
	segment(287,515,287,571)
	label(327,538,"24.24 m",29,CHALK,mono)
	label(327,570,"最深测站",16,QUIET)
	button(96,628,219,64,"开始潜水","ENTER","free",true)
	button(331,628,213,64,"自动跟绳","P","auto")
	label(96,739,"沿黄色导绳探索，回到入口完成本次潜水。",18,QUIET)
	label(96,828,"SiCS   /   2022     实测路线 · 洞壁重建     仅供模拟体验",15,QUIET)
func route_readout():
	if sim.scan_mode:
		var progress=inverse_lerp(sim.BEGIN,sim.END,sim.near_line.y)
		label(800,58,"路线位置    %.0f%%"%(100.*progress),18,CHALK,normal,1)
		segment(684,79,916,79,QUIET,2.)
		draw_circle(Vector2(684+232*progress,79),5.,GOLD)
		label(1542,67,"PORTH YR OGOF   /   SUMP 9",21,CHALK,mono,2)
		label(1542,99,("返程观察" if sim.back else "岩壁观察") if sim.surveying else ("自动返程" if sim.back else "自动导游") if sim.guided else "自由潜游",17,GOLD if sim.guided else QUIET,normal,2)
		label(54,791,"模拟水深 / 模型单位",15,CYAN)
		return
	var bearing=fposmod(-rad_to_deg(sim.yaw),360.)
	var letters=["N","NE","E","SE","S","SW","W","NW"]
	for i in range(int(bearing/5)-7,int(bearing/5)+9):
		var angle=i*5-bearing
		var x=800.+angle*4.2
		var a=1.-smoothstep(19.,39.,absf(angle))
		if i%9==0:
			label(x,40,letters[posmod(int(i/9),8)],16,Color(CHALK,a),mono,1)
		var h=13. if i%3==0 else 6.
		segment(x,52.,x,52.+h,Color(CHALK,.81*a),1.4)
	draw_colored_polygon(PackedVector2Array([Vector2(800,65),Vector2(794,75),Vector2(806,75)]),GOLD)
	label(800,100,"%03d°"%posmod(roundi(bearing),360),19,CHALK,mono,1)
	var name=["主线","左侧通道","大厅环线","末端支洞"][int(sim.near_line.z)]
	label(1542,67,"%s    %05.1f m"%[name,sim.near_line.y],21,CHALK,normal,2)
	label(1542,99,("返程观察" if sim.back else "岩壁观察") if sim.surveying else ("自动返程" if sim.back else "自动跟绳") if sim.guided else "自由潜游",17,GOLD if sim.guided else QUIET,normal,2)
	label(54,791,"DEPTH   /   m",16,CYAN,mono)
func hud():
	# A small camcorder time code and the only continuously visible dive instruments.
	var start=sim.clock
	var color=RED if sim.pressure<65 else CHALK
	draw_circle(Vector2(60,61),6.,Color(RED,.78+.21*sin(sim.clock*4.)))
	label(78,68,"CAM  01",21,CHALK,mono)
	segment(184,51,184,71,QUIET)
	label(204,68,timer(sim.clock),21,CHALK,mono)
	route_readout()
	label(51,845,"%04.1f"%sim.depth,53,CHALK,mono)
	segment(206,777,206,844,Color(QUIET,.58))
	label(238,791,"GAS   /   bar",16,CYAN,mono)
	label(235,845,"%03d"%int(ceil(sim.pressure)),53,color,mono)
	for i in 14:
		var fill=color if (float(i)/14.)<sim.pressure/210. else Color(.7,.8,.8,.18)
		draw_rect(Rect2(361,835-i*4,15,2.4),fill)
	if not sim.auto_trim:label(54,750,"浮力   %+.1f L    X 配平"%sim.trim,18,GOLD)
	if sim.note_time>0.:
		label(800,752,sim.note,21,Color(CHALK,minf(1.,sim.note_time*2.)),normal,1)
	if start<10. and not sim.args.has("movie"):
		var hint="左键 开关灯   按住环顾   右键 扫灯   H 界面   R 引导绳   WASD 接管   Esc 暂停" if sim.guided else "WASD 游动   空格 / Ctrl 升降   左键 开关灯   H 界面   R 引导绳   Esc 说明"
		if sim.scan_mode:hint=hint.replace("R 引导绳","F 灯型")
		var fade=1.-smoothstep(8.,10.,start)
		draw_rect(Rect2(448,796,704,54),Color(.014,.033,.05,.56*fade))
		label(800,831,hint,18,Color(CHALK,fade),normal,1)
func plan_point(v:Vector3):
	return Vector2(251.+v.z*4.94,261.-v.x*4.94)
func scan_map():
	# No geographic north or calibrated scale is available for the scan.
	var points=PackedVector2Array()
	for p in sim.cave.lines[0]:points.append(Vector2(p.z,-p.x))
	var bounds=Rect2(points[0],Vector2.ZERO)
	for p in points:bounds=bounds.expand(p)
	var factor=minf(1040./(bounds.size.x+2.),380./(bounds.size.y+2.))
	var origin=Vector2(800,458)-bounds.get_center()*factor
	for i in points.size():points[i]=origin+points[i]*factor
	segment(175,202,1420,202)
	draw_polyline(points,GOLD,2.5,true)
	draw_circle(points[0],5.,GOLD)
	draw_circle(points[-1],5.,GOLD)
	label(points[0].x,points[0].y+43,"起点",18,GOLD,normal,1)
	label(points[-1].x,points[-1].y-29,"终点",18,GOLD,normal,1)
	var pos=sim.body.position
	var here=origin+Vector2(pos.z,-pos.x)*factor
	var d=Vector2(-cos(sim.yaw),sin(sim.yaw))
	draw_circle(here,14.,Color(CYAN,.22))
	draw_circle(here,6.,CYAN)
	draw_colored_polygon(PackedVector2Array([here+21*d,here+8*d+5*d.orthogonal(),here+8*d-5*d.orthogonal()]),CHALK)
	label(180,788,"黄色为导游路线，蓝点为当前位置。可在路线附近自由潜游。",18,CHALK)
	label(180,822,"摄影测量洞体    /    路线为模拟轨迹，比例和方位未经校核。",17,QUIET)
	button(1172,785,233,58,"继续潜水","M","resume",true)
func map_panel():
	segment(175,202,1420,202)
	for x in range(250,1370,99):segment(x,230,x,536,Color(RULE,.42))
	for y in range(261,541,49):segment(203,y,1400,y,Color(RULE,.42))
	for j in sim.cave.lines.size():
		var ps=PackedVector2Array()
		for p in sim.cave.lines[j]:ps.append(plan_point(p))
		draw_polyline(ps,GOLD if j==0 else CYAN,2.5,true)
		for v in ps:draw_circle(v,2.6,CHALK)
	var here=plan_point(sim.body.position)
	var d=Vector2(-cos(sim.yaw),sin(sim.yaw))
	draw_circle(here,14.,Color(CYAN,.22))
	draw_circle(here,6.,CYAN)
	draw_colored_polygon(PackedVector2Array([here+21*d,here+8*d+5*d.orthogonal(),here+8*d-5*d.orthogonal()]),CHALK)
	label(251,241,"入口",17,GOLD)
	label(888,506,"ML 35   /   24.24 m",18,QUIET,mono)
	label(1363,459,"ML 57",17,GOLD,mono,2)
	label(203,525,"←  N",17,QUIET,mono)
	segment(287,520,386,520,QUIET,1.6)
	for x in [287,386]:segment(x,513,x,527,QUIET,1.6)
	label(400,525,"20 m",17,QUIET,mono)
	label(180,595,"主线深度   /   m",18,CHALK)
	for i in range(0,26,10):
		label(211,631+i*5,str(i),16,QUIET,mono,2)
		segment(230,626+i*5,1390,626+i*5)
	var depthline=PackedVector2Array()
	for i in sim.cave.lines[0].size():
		depthline.append(Vector2(230+sim.cave.meters[0][i]*3.94,626-sim.cave.lines[0][i].y*5))
	draw_polyline(depthline,GOLD,2.,true)
	if sim.near_line.z==0:
		draw_circle(Vector2(230+sim.near_line.y*3.94,626+sim.depth*5),6.,CYAN)
	label(180,822,"SiCS   /   Veliko okence     ·     黄色为主线，浅蓝为支线。仅供游戏内定位。",17,QUIET)
	button(1172,785,233,58,"继续潜水","M","resume",true)
func slate():
	draw_rect(Rect2(0,0,1600,900),Color(.008,.035,.049,.89))
	logo(202,102)
	var is_map=sim.state=="map"
	var paused=sim.state=="pause"
	var msg="测线图" if is_map else ("潜水暂停" if paused else ("已返回入口" if sim.state=="finish" else "气瓶耗尽"))
	if sim.scan_mode and is_map:msg="导游路线"
	label(176,178,msg,39,CHALK,heavy)
	var location="PORTH YR OGOF    /    SUMP 9" if sim.scan_mode else "VELIKO OKENCE"
	label(1417,174,location+"     /     "+timer(sim.clock),21,QUIET,mono,2)
	if is_map:
		if sim.scan_mode:scan_map()
		else:map_panel()
		return
	segment(176,217,1418,217)
	var values=["%.1f m"%sim.swum,"%.1f m"%sim.peak,"%.1f m"%sim.farthest,"%.1f bar"%sim.pressure]
	var titles=["游动距离","最大深度","主线最远位置","剩余气压"]
	if sim.scan_mode:
		titles=["游动距离 / 模型单位","模拟最大水深 / 模型单位","路线最远位置","模拟剩余气压"]
		values=["%.1f"%sim.swum,"%.1f"%sim.peak,"%.0f%%"%(100.*inverse_lerp(sim.BEGIN,sim.END,sim.farthest)),"%.1f bar"%sim.pressure]
		label(178,724,"威尔士 · Porth yr Ogof    /    摄影测量洞体。比例未经校核，水深和导游路线均为模拟。",17,QUIET)
	for i in 4:
		var x=178+i*330
		label(x,273,titles[i],18,QUIET)
		label(x,332,values[i],40,CHALK,mono)
	segment(176,373,1418,373)
	if paused:
		var items=[["W A S D","前进、后退与侧移"],["鼠标 / 方向键","转动视角，按住右键扫灯"],["空格 / Ctrl","上浮 / 下潜"],["Shift","加速踢蹼"],["Q / E / X","减少 / 增加浮力 / 悬停"],["左键 / F","开关手电 / 切换灯型，左键拖动环顾"],["P / T / G","跟绳 / 掉头 / 自动观察岩壁"],["M / F7","测线图 / 画质（"+("高采样" if sim.cinema else "标准采样")+"）"],["H / R / C","界面 / 引导绳 / 切换镜头"],["F8 / F9","截图 / 导出最近 20 秒录像"],["V / F11","声音开关 / 全屏"],["暂停时 R / F6","重来 / 光追（"+sim.eye.rt.name+"）"]]
		if sim.scan_mode:
			items[6][1]="切换自动导游 / 掉头 / 岩壁观察"
			items[7][1]="导游路线 / 画质（"+("高采样" if sim.cinema else "标准采样")+"）"
			items[8]=["H / C","界面 / 切换镜头"]
		for i in items.size():
			var x=178+655*int(i/6)
			var y=433+(i%6)*49
			label(x,y,items[i][0],19,GOLD)
			label(x+190,y,items[i][1],19,CHALK)
		button(178,759,238,60,"继续潜水","ESC","resume",true)
		button(434,759,222,60,"导游路线" if sim.scan_mode else "查看测线","M","map")
		button(1179,759,230,60,"返回主菜单","Q","title")
	else:
		label(178,437,"模拟水深曲线   /   模型单位" if sim.scan_mode else "本次潜水深度曲线   /   m",20,QUIET)
		var graph=PackedVector2Array()
		for i in sim.log_depth.size():graph.append(Vector2(180.+1220.*i/maxi(1,sim.log_depth.size()-1),480.+sim.log_depth[i]*7.))
		if graph.size()>1:draw_polyline(graph,CYAN,2.4,true)
		segment(177,480,1410,480)
		segment(177,655,1410,655)
		button(178,759,249,60,"重新潜水","ENTER","free",true)
		button(446,759,229,60,"自动导游" if sim.scan_mode else "自动跟绳","P","auto")
		button(1179,759,230,60,"返回主菜单","ESC","title")
