extends Control

# A separate 3D world keeps the turntable lights and camera out of the hangar.
# Never instantiate an arena physics body or duplicate an imported mesh for this.
const Catalog := preload("res://game/items/item_catalog.gd")
const Charge := preload("res://game/arena/arena_charge.gd")

var static_card := false
var viewport := SubViewport.new()
var turntable := Node3D.new()
var camera := Camera3D.new()
var model: Node3D
var signature := ""
var span := Vector3.ONE
var angle := 0.0
var rest := 0.0
var tint := Color("#89dacf")


func _ready() -> void:
	if static_card:
		custom_minimum_size.y = 80
		mouse_filter = MOUSE_FILTER_IGNORE
	else:
		custom_minimum_size.y = 158
		mouse_default_cursor_shape = CURSOR_DRAG
		mouse_filter = MOUSE_FILTER_STOP
		tooltip_text = "Потяни в сторону, чтобы повернуть"
	clip_contents = true
	var box := SubViewportContainer.new()
	box.mouse_filter = MOUSE_FILTER_IGNORE
	box.stretch = true
	add_child(box)
	box.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.msaa_3d = Viewport.MSAA_2X if OS.has_feature("mobile") else Viewport.MSAA_4X
	box.add_child(viewport)
	viewport.add_child(turntable)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.position = Vector3(3.0, 0.53, 0.46)
	camera.environment = Environment.new()
	camera.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	camera.environment.ambient_light_color = Color("#d3dcff")
	camera.environment.ambient_light_energy = 1.08
	viewport.add_child(camera)
	camera.look_at(Vector3.ZERO)
	_light(Vector3(-40, 55, 0), Color("#fff1da"), 1.15)
	_light(Vector3(-24, -98, 0), Color("#a1cfff"), 1.28)
	visibility_changed.connect(_sync_visibility)
	resized.connect(_fit)
	_sync_visibility()


func _light(degrees: Vector3, shade: Color, power: float) -> void:
	var source := DirectionalLight3D.new()
	source.rotation_degrees = degrees
	source.light_color = shade
	source.light_energy = power
	viewport.add_child(source)


func _sync_visibility() -> void:
	set_process(not static_card and is_visible_in_tree())
	if is_visible_in_tree():
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE if static_card else SubViewport.UPDATE_WHEN_VISIBLE
	else:
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED


func show_item(kind: int, optic: int, charge: bool) -> void:
	var next := "%d:%d:%s" % [kind, optic, charge]
	if next == signature:
		return
	signature = next
	if model:
		turntable.remove_child(model)
		model.queue_free()
	model = Charge.build_bundle(kind == Charge.Effect.PULSE, kind) if charge else Catalog.build(kind, optic)
	tint = Charge.TINT[kind] if charge else Color("#81dbdb")
	turntable.add_child(model)
	var bounds := AABB()
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if not part.mesh or not part.visible:
			continue
		var local := turntable.global_transform.affine_inverse() * part.global_transform
		var parent := part.get_parent()
		while parent != turntable and parent.visible:
			parent = parent.get_parent()
		if parent != turntable:
			continue
		var extent := local * part.get_aabb()
		bounds = extent if not bounds.has_volume() else bounds.merge(extent)
	span = bounds.size
	model.position -= bounds.get_center()
	angle = 0.0
	turntable.rotation.y = 0.0
	rest = 0.0
	_fit()
	queue_redraw()


func _fit() -> void:
	if static_card:
		_sync_visibility()
	# Rotation is around Y. Fit every yaw, not just the first one.
	var width := Vector2(span.x, span.z).length()
	var height := span.y + width * 0.178
	var ratio := maxf(size.x / maxf(size.y, 1.0), 0.5)
	camera.size = maxf(0.06, maxf(width / ratio, height) * 1.09)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_turn(event.relative.x)
	elif event is InputEventScreenDrag:
		_turn(event.relative.x)
	elif event is InputEventMouseButton and event.double_click and event.pressed:
		_turn(-angle * 120.0)


func _turn(offset: float) -> void:
	angle = wrapf(angle + offset / 120.0, -PI, PI)
	rest = 3.0
	turntable.rotation.y = angle
	accept_event()


func _process(delta: float) -> void:
	rest = maxf(0.0, rest - delta)
	if rest == 0.0:
		angle = lerp_angle(angle, 0.0, 1.0 - exp(-delta * 2.4))
		turntable.rotation.y = angle + sin(Time.get_ticks_msec() * 0.001) * 0.12


func _draw() -> void:
	var center := size * 0.5
	draw_set_transform(center, 0.0, Vector2(2.0, 0.38))
	for i in [0.61, 0.69, 0.94]:
		draw_arc(Vector2.ZERO, minf(center.x * 0.49, center.y * 1.3) * i,
			0.0, TAU, 96, Color(tint, 0.21), 1.1, true)
	draw_set_transform(Vector2.ZERO)
	for x in [9.0, size.x - 9.0]:
		draw_line(Vector2(x, center.y - 7), Vector2(x, center.y + 7), Color(tint, 0.75), 2.0, true)
