extends CanvasLayer

const LensShader := preload("res://game/player/pilot_optic.gdshader")
const Controls := preload("res://game/ui/room_controls.gd")
# Local-only visual meshes. The lens camera must never render its own viewmodel.
const HELD_VIEW_LAYER := 1 << 19
const DESKTOP_RESOLUTION := 384
const TOUCH_RESOLUTION := 224
const LENS_FOV := 8.0
const GLASS_RADIUS := 0.0178
const REAR_GLASS_FROM_ANCHOR := Vector3(0, 0, -0.075)
const ADS_GLASS_Z := -0.112
const MODEL_REAR_GLASS := Vector3(0.0, 0.078, 0.125)

var lens := ColorRect.new()
var optics := ShaderMaterial.new()
var feed: SubViewport
var lens_camera: Camera3D


func _ready() -> void:
	layer = 0
	optics.shader = LensShader
	lens.material = optics
	lens.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lens.hide()
	add_child(lens)


static func align_view(pose: Transform3D, blend: float, old_endpoint: Vector3) -> Transform3D:
	# Keep the carry animation; only adjust the aimed endpoint to place the
	# modeled eyepiece just in front of the view camera.
	var endpoint := Vector3(0, 0, ADS_GLASS_Z) - MODEL_REAR_GLASS
	pose.origin += (endpoint - old_endpoint) * smoothstep(0.0, 1.0, blend)
	return pose


func _build_feed(base: Camera3D) -> void:
	feed = SubViewport.new()
	feed.name = "OpticViewport"
	feed.render_target_update_mode = SubViewport.UPDATE_DISABLED
	feed.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	feed.world_3d = base.get_world_3d()
	feed.disable_3d = false
	feed.gui_disable_input = true
	feed.audio_listener_enable_3d = false
	feed.positional_shadow_atlas_size = 0
	add_child(feed)
	lens_camera = Camera3D.new()
	lens_camera.name = "OpticCamera"
	lens_camera.cull_mask = base.cull_mask & ~HELD_VIEW_LAYER
	lens_camera.fov = LENS_FOV
	lens_camera.near = base.near
	lens_camera.far = base.far
	feed.add_child(lens_camera)
	lens_camera.make_current()
	optics.set_shader_parameter("scene_view", feed.get_texture())


func deactivate() -> void:
	if lens.visible:
		lens.hide()
	if feed and feed.render_target_update_mode != SubViewport.UPDATE_DISABLED:
		feed.render_target_update_mode = SubViewport.UPDATE_DISABLED


func present(base: Camera3D, item: Node3D, eye: Vector3, angles: Vector2, factor: float) -> void:
	if factor <= 0.0 or not item or not item.is_visible_in_tree():
		deactivate()
		return
	var anchor := item.get_node_or_null("Scope/SightEye") as Node3D
	var center := (anchor.global_transform * REAR_GLASS_FROM_ANCHOR
		if anchor else item.global_transform * MODEL_REAR_GLASS)
	var basis := anchor.global_basis if anchor else item.global_basis
	var rim := center + basis.x * GLASS_RADIUS
	if base.is_position_behind(center) or base.is_position_behind(rim):
		deactivate()
		return
	var span := base.get_viewport().get_visible_rect().size
	var center_px := base.unproject_position(center)
	var radius := clampf(center_px.distance_to(base.unproject_position(rim)), 1.0, span.y * 0.23)
	if not Rect2(-Vector2.ONE * radius, span + Vector2.ONE * 2.0 * radius).has_point(center_px):
		deactivate()
		return

	if not feed:
		_build_feed(base)
	var resolution := TOUCH_RESOLUTION if OS.has_feature("mobile") or Controls.touch_active else DESKTOP_RESOLUTION
	if feed.size.x != resolution:
		feed.size = Vector2i(resolution, resolution)
	lens_camera.global_transform = Transform3D(Basis.from_euler(Vector3(angles.y, angles.x, base.global_rotation.z)), eye)
	lens.size = Vector2.ONE * (radius * 2.0)
	lens.position = center_px - lens.size * 0.5
	optics.set_shader_parameter("opacity", factor)
	feed.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	lens.show()
