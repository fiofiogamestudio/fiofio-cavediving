extends Node3D

# The mount is in camera space. +Z of the mesh runs from the lens into the grip.
const LENS := Vector3(.324, -.207, -.370)
const AIM := Vector3(.24, -.32, -4.0)
var mount := Transform3D(Basis.looking_at((AIM - LENS).normalized()), LENS)
var material := ShaderMaterial.new()
# The light's pose is needed for both live play and recorded dives.
# The housing, glove and their private shadow map are purely visual.
var show_rig := OS.get_cmdline_user_args().has("show-rig")

func power(on: bool) -> void:
	material.set_shader_parameter("power_level", float(on))
	if near_map:
		near_map.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED

func _ready() -> void:
	material.shader = preload("res://rig/anodized.gdshader")
	if not show_rig:
		return
	var head := MeshInstance3D.new()
	head.mesh = preload("res://rig/torch.res")
	head.material_override = material
	head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	head.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	head.transform = mount
	add_child(head)
	setup_near_map(head)

# The bracket light is fixed to the camera. Render the posed glove
# and lamp from that point, in the same camera-local frame. The
# subviewport owns a separate world, so no cave or HUD appears in it.
const BRACKET := Vector3(-.37, .13, -.13)
var near_map: SubViewport
var near_camera: Camera3D
var caster: MeshInstance3D
var depth_material: ShaderMaterial

func setup_near_map(head: MeshInstance3D) -> void:
	if not RenderingServer.get_rendering_device(): return
	near_map = SubViewport.new()
	near_map.size = Vector2i(1024, 1024)
	near_map.world_3d = World3D.new()
	near_map.use_hdr_2d = true
	near_map.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	near_map.gui_disable_input = true
	add_child(near_map)
	near_camera = Camera3D.new()
	near_camera.environment = Environment.new()
	near_camera.environment.background_mode = Environment.BG_COLOR
	near_camera.environment.background_color = Color.BLACK
	near_camera.environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	near_map.add_child(near_camera)
	caster = MeshInstance3D.new()
	caster.mesh = head.mesh
	caster.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	caster.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	depth_material = ShaderMaterial.new()
	depth_material.shader = preload("res://rig/depth.gdshader")
	caster.material_override = depth_material
	near_map.add_child(caster)
	material.set_shader_parameter("close_depth",near_map.get_texture())

func pose(bend: Basis, fingers: Vector3) -> void:
	material.set_shader_parameter("wrist_bend",bend)
	material.set_shader_parameter("grasp",fingers)
	if not near_map: return
	depth_material.set_shader_parameter("wrist_bend",bend)
	depth_material.set_shader_parameter("grasp",fingers)
	caster.transform = transform * mount
	var position90 := caster.transform * Vector3(.006,0.,.137)
	var axis := position90 - BRACKET
	var distance := axis.length()
	var up := caster.basis.z
	if absf(up.dot(axis.normalized()))>.94: up = caster.basis.y
	near_camera.transform = Transform3D(Basis.looking_at(axis.normalized(),up),BRACKET)
	var slope := .233 / maxf(.18,distance-.117)
	near_camera.set_perspective(rad_to_deg(2.*atan(slope)),.04,2.)
	depth_material.set_shader_parameter("depth_center",distance)
	material.set_shader_parameter("close_basis",near_camera.basis.transposed())
	material.set_shader_parameter("close_lens",Vector2(slope,distance))

