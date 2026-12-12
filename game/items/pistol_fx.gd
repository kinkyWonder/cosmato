extends RefCounted

const Models := preload("res://game/player/models.gd")
const Controls := preload("res://game/ui/room_controls.gd")
const MARK_LIMIT := 72
const MOBILE_MARK_LIMIT := 36
const MARK_GROUP := &"cosmato_bullet_marks"
static var mark_material: StandardMaterial3D
static var mark_mesh: QuadMesh


static func shot(parent: Node3D, muzzle: Vector3, direction: Vector3, fired: bool, tint := Color.TRANSPARENT) -> void:
	if not fired or DisplayServer.get_name() == "headless":
		return
	var root := Node3D.new()
	parent.add_child(root)
	root.global_position = muzzle
	var blink := Models.sphere(root, 0.070, direction * 0.060, tint if tint.a > 0 else Color("#ffe4a3"), true)
	blink.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var flash := root.create_tween().set_parallel(true)
	flash.tween_property(blink, "scale", Vector3.ZERO, 0.052)
	if not Controls.touch_active and not OS.has_feature("mobile"):
		var light := OmniLight3D.new()
		light.omni_range = 2.8
		light.light_energy = 1.65
		light.light_color = tint if tint.a > 0 else Color("#ffc88b")
		root.add_child(light)
		flash.tween_property(light, "light_energy", 0.0, 0.058)
		if tint.a <= 0.0:
			_particles(root, direction, Color(0.61, 0.63, 0.62, 0.34), 12, 0.67, 0.033, 0.53)
			root.get_tree().create_timer(0.95).timeout.connect(root.queue_free)
			return
	flash.finished.connect(root.queue_free)


static func tracer(parent: Node3D, from: Vector3, to: Vector3, reflected := false, tint := Color.TRANSPARENT) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var distance := from.distance_to(to)
	if distance < 0.10:
		return
	var direction := from.direction_to(to)
	# The bright core reads on dim or busy maps; the translucent outer
	# stroke adds contrast without a light per shot or bloom dependency.
	var length := minf(distance, 2.1 if reflected else 5.2)
	var end := to - direction * (minf(0.32, (distance - length) * 0.5) if not reflected else 0.0)
	var line := MeshInstance3D.new()
	line.name = "Tracer"
	var width := 1.0 + 0.54 * smoothstep(8.0, 32.0, distance)
	var core := _tracer_mesh(line, length, width * (0.031 if reflected else 0.041),
		Color(1.0, 0.78, 0.44, 0.58) if reflected else Color(1.0, 0.94, 0.71, 0.97))
	var halo := MeshInstance3D.new()
	halo.name = "Halo"
	var soft := _tracer_mesh(halo, maxf(0.1, length * 0.94), width * (0.059 if reflected else 0.089),
		Color(1.0, 0.42, 0.1, 0.12) if reflected else Color(1.0, 0.53, 0.15, 0.34))
	if tint.a > 0.0:
		core.albedo_color = Color(tint.lightened(0.27), 0.97)
		soft.albedo_color = Color(tint, 0.4)
	line.add_child(halo)
	parent.add_child(line)
	var up := Vector3.RIGHT if absf(direction.dot(Vector3.UP)) > 0.94 else Vector3.UP
	line.global_transform = Transform3D(Basis.looking_at(direction, up), end - direction * length * 0.5)
	var lifetime := 0.115 if reflected else 0.164
	var fade := line.create_tween().set_parallel(true)
	fade.tween_property(core, "albedo_color:a", 0.0, lifetime).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	fade.tween_property(soft, "albedo_color:a", 0.0, lifetime * 0.85)
	fade.finished.connect(line.queue_free)


static func _tracer_mesh(node: MeshInstance3D, length: float, width: float, color: Color) -> StandardMaterial3D:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(width, width, length)
	node.mesh = mesh
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = color
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return material

static func surface(parent: Node3D, at: Vector3, normal: Vector3, mark := true) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if mark:
		impact_mark(parent, at, normal)
	var root := Node3D.new()
	parent.add_child(root)
	root.global_position = at + normal * 0.012
	_particles(root, normal, Color(0.68, 0.62, 0.52, 0.42), 7, 0.29, 0.013, 1.50)
	root.get_tree().create_timer(0.50).timeout.connect(root.queue_free)


# A small depth-tested sticker on the contact face sent by the host.
# Anchoring it to a locally confirmed static contact keeps marks off
# missing/breached pieces and avoids floating after cover is removed.
static func impact_mark(parent: Node3D, at: Vector3, normal: Vector3) -> MeshInstance3D:
	if not parent.is_inside_tree() or not at.is_finite() or not normal.is_finite() or normal.length_squared() < 0.45:
		return null
	var face := normal.normalized()
	var space := parent.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(at + face * 0.09, at - face * 0.075, 1)
	var back := space.intersect_ray(query)
	if back.is_empty() or back.normal.dot(face) < 0.72 or at.distance_squared_to(back.position) > 0.013:
		return null
	var count := 0
	var oldest: Node
	for node in parent.get_tree().get_nodes_in_group(MARK_GROUP):
		if node.get_parent() == parent and not node.is_queued_for_deletion():
			if node.global_position.distance_squared_to(back.position) < 0.00013:
				return null
			count += 1
			if oldest == null:
				oldest = node
	var budget := MOBILE_MARK_LIMIT if Controls.touch_active or OS.has_feature("mobile") else MARK_LIMIT
	if count >= budget:
		oldest.queue_free()
	_prepare_mark_visual()
	var result := MeshInstance3D.new()
	result.name = "BulletMark"
	result.mesh = mark_mesh
	result.material_override = mark_material
	result.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(result)
	result.add_to_group(MARK_GROUP)
	var up := Vector3.RIGHT if absf(face.dot(Vector3.UP)) > 0.94 else Vector3.UP
	var twist := float(abs(hash(Vector3i(at * 241.0))) % 360) * TAU / 360.0
	result.global_transform = Transform3D(Basis.looking_at(-face, up).rotated(face, twist), back.position + face * 0.0045)
	var support := back.collider as Node
	if is_instance_valid(support):
		result.set_meta("impact_support", weakref(support))
		support.tree_exiting.connect(result.queue_free, CONNECT_ONE_SHOT)
	parent.get_tree().create_timer(50.0).timeout.connect(result.queue_free)
	return result


static func _prepare_mark_visual() -> void:
	if mark_mesh != null:
		return
	var pixels := Image.create_empty(32, 32, false, Image.FORMAT_RGBA8)
	for y in range(32):
		for x in range(32):
			var p := (Vector2(x, y) + Vector2(0.5, 0.5) - Vector2(16.0, 16.0)) / 16.0
			var angle := atan2(p.y, p.x)
			var radius := p.length() + sin(angle * 7.0) * 0.07 + sin(angle * 11.0) * 0.038
			var rim := smoothstep(0.29, 0.59, radius) * (1.0 - smoothstep(0.59, 0.89, radius))
			var core := 1.0 - smoothstep(0.23, 0.68, radius)
			var color := Color(0.08, 0.07, 0.068, 0.88 * core + 0.31 * rim)
			color = color.lerp(Color(0.45, 0.38, 0.30, color.a), rim * (1.0 - core) * 0.82)
			pixels.set_pixel(x, y, color)
	mark_material = StandardMaterial3D.new()
	mark_material.albedo_texture = ImageTexture.create_from_image(pixels)
	mark_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mark_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mark_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	mark_mesh = QuadMesh.new()
	mark_mesh.size = Vector2(0.108, 0.108)


static func _particles(root: Node3D, direction: Vector3, color: Color, amount: int,
		duration: float, radius: float, speed: float) -> void:
	var smoke := CPUParticles3D.new()
	var shape := SphereMesh.new()
	shape.radius = radius
	shape.height = radius * 2.0
	shape.radial_segments = 8
	shape.rings = 5
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shape.material = material
	var fade := Gradient.new()
	fade.set_offsets(PackedFloat32Array([0.0, 0.18, 1.0]))
	fade.set_colors(PackedColorArray([Color(1, 1, 1, 0), Color.WHITE, Color(1, 1, 1, 0)]))
	var swell := Curve.new()
	swell.add_point(Vector2(0, 0.4))
	swell.add_point(Vector2(1, 1.0))
	smoke.emitting = false
	smoke.one_shot = true
	smoke.mesh = shape
	smoke.amount = maxi(2, amount >> 1) if Controls.touch_active or OS.has_feature("mobile") else amount
	smoke.lifetime = duration
	smoke.explosiveness = 0.89
	smoke.direction = (direction + Vector3.UP * 0.21).normalized()
	smoke.spread = 32.0
	smoke.initial_velocity_min = speed * 0.25
	smoke.initial_velocity_max = speed
	smoke.gravity = Vector3.UP * 0.36
	smoke.color_ramp = fade
	smoke.scale_amount_curve = swell
	smoke.scale_amount_min = 0.72
	smoke.scale_amount_max = 2.3
	smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(smoke)
	smoke.emitting = true
