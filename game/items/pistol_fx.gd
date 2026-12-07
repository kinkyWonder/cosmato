extends RefCounted

const Models := preload("res://game/player/models.gd")


static func shot(parent: Node3D, muzzle: Vector3, direction: Vector3, fired: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var root := Node3D.new()
	parent.add_child(root)
	root.global_position = muzzle
	if fired:
		var light := OmniLight3D.new()
		light.omni_range = 2.8
		light.light_energy = 1.65
		light.light_color = Color("#ffc88b")
		root.add_child(light)
		var blink := Models.sphere(root, 0.070, direction * 0.060, Color("#ffe4a3"), true)
		blink.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var flash := root.create_tween()
		flash.tween_property(light, "light_energy", 0.0, 0.058)
		flash.parallel().tween_property(blink, "scale", Vector3.ZERO, 0.052)
		_particles(root, direction, Color(0.61, 0.63, 0.62, 0.34), 12, 0.67, 0.033, 0.53)
	root.get_tree().create_timer(0.95).timeout.connect(root.queue_free)


static func surface(parent: Node3D, at: Vector3, normal: Vector3) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var root := Node3D.new()
	parent.add_child(root)
	root.global_position = at + normal * 0.012
	_particles(root, normal, Color(0.68, 0.62, 0.52, 0.42), 7, 0.29, 0.013, 1.50)
	root.get_tree().create_timer(0.50).timeout.connect(root.queue_free)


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
	smoke.amount = amount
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
