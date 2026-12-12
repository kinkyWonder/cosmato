extends RefCounted

const Models := preload("res://game/player/models.gd")
const Blood := preload("res://game/arena/arena_blood.gd")
const Ragdoll := preload("res://game/player/pilot_ragdoll.gd")
const Wave := preload("res://game/arena/blast_wave.gd")
const WaveShell := preload("res://game/arena/shock_shell.gdshader")
const RED := Color("#ce3f48")


static func orbit(parent: Node3D, at: Vector3, color: Color, radius: float, inward: bool) -> void:
	var effect := Node3D.new()
	parent.add_child(effect)
	effect.global_position = at
	var tween := effect.create_tween().set_parallel(true)
	for i in 3:
		var ring := _ring(effect, 0.04, Color(color, 0.76))
		var from := radius if inward else 0.14
		var to := 0.07 if inward else radius * (1.0 - 0.22 * i)
		ring.scale = Vector3(from, 0.5, from)
		ring.position.y = i * 0.21 if inward else 0.0
		tween.tween_property(ring, "scale", Vector3(to, 0.5, to), 0.44).set_delay(i * 0.055).set_trans(Tween.TRANS_QUAD)
		tween.tween_property(ring, "position:y", 0.65 if inward else 1.2 + i * 0.75, 0.46).set_delay(i * 0.055)
		tween.tween_property(ring.material_override, "albedo_color:a", 0.0, 0.25).set_delay(0.24 + i * 0.055)
	tween.chain().tween_callback(effect.queue_free)


static func explosion(parent: Node3D, at: Vector3, radius: float, rectangular := true) -> void:
	var effect := Node3D.new()
	parent.add_child(effect)
	effect.global_position = at
	var light := OmniLight3D.new()
	light.light_color = Color("#ffb66d")
	light.light_energy = 5.0
	light.omni_range = radius
	effect.add_child(light)
	var cradle := Models.sphere(effect, 0.46, Vector3.ZERO, Color("#ffd097"), true)
	var wave := _ring(effect, -at.y + 0.065)
	var close_wave := _ring(effect, -at.y + 0.074, Color("#ffe2a087"))
	var shell := _shell(effect)
	var floor_wave := Wave.DURATION
	var tween := effect.create_tween().set_parallel(true)
	tween.tween_property(light, "light_energy", 0.0, 0.24).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tween.tween_property(cradle, "scale", Vector3.ONE * 2.8, 0.15)
	var flash_material := cradle.material_override as StandardMaterial3D
	flash_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flash_material.albedo_color.a = 0.70
	tween.tween_property(flash_material, "albedo_color:a", 0.0, 0.15)
	tween.tween_property(wave, "scale", Vector3(radius, 0.55, radius), floor_wave)
	tween.tween_property(wave.material_override, "albedo_color:a", 0.0, floor_wave + 0.065)
	tween.tween_property(close_wave, "scale", Vector3(radius * 0.68, 0.48, radius * 0.68), floor_wave * 0.85).set_delay(0.025)
	tween.tween_property(close_wave.material_override, "albedo_color:a", 0.0, floor_wave + 0.03).set_delay(0.025)
	tween.tween_property(shell, "scale", Vector3(radius, 4.5, radius), floor_wave)
	tween.tween_method(func(alpha: float): shell.material_override.set_shader_parameter("opacity", alpha),
		0.72, 0.0, floor_wave + 0.072).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	for contact in (Wave.wall_contacts(at) if rectangular else []):
		var cue := effect.create_tween()
		cue.tween_interval(contact.delay)
		cue.tween_callback(_wall_dust.bind(effect, contact.point, contact.normal, contact.strength))
	_particles(effect, Vector3.ZERO, Color("#ffad55"), 44, 0.64, Vector3.UP, 165, 4.0, 14.0, 0.043)
	# Split the existing particle budget into a rolling floor wash and slower rising dust.
	_particles(effect, Vector3.UP * 0.07, Color("#928577"), 18, 0.92, Vector3.UP, 165, 1.8, 4.2, 0.17)
	_particles(effect, Vector3.UP * 0.16, Color("#635c59"), 19, 1.85, Vector3.UP, 48, 0.45, 1.65, 0.26)
	_remove_later(effect, 2.45)


# Draw several phone-readable flecks in one batch with no RigidBodies,
# audio, or extra networked items for these purely cosmetic streaks.
static func fragment_flecks(parent: Node3D, source: Vector3, ends: PackedVector3Array) -> void:
	var count := mini(ends.size(), Wave.FRAGMENT_FLECKS)
	if count == 0:
		return
	var visual := MultiMeshInstance3D.new()
	visual.name = "FragmentFlecks"
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	material.albedo_color = Color("#ffedc5")
	visual.material_override = material
	var mesh := BoxMesh.new()
	mesh.size = Vector3.ONE
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.mesh = mesh
	batch.instance_count = count
	var spread := Vector3.ONE * (Wave.FRAGMENT_REACH + 1.0)
	batch.custom_aabb = AABB(-spread, spread * 2.0)
	visual.multimesh = batch
	parent.add_child(visual)
	visual.global_position = source
	_update_flecks(0.0, batch, source, ends, count)
	var tween := visual.create_tween()
	tween.tween_method(_update_flecks.bind(batch, source, ends, count), 0.0,
		Wave.fragment_flight_time(Wave.FRAGMENT_REACH) + 0.085,
		Wave.fragment_flight_time(Wave.FRAGMENT_REACH) + 0.085)
	tween.tween_callback(visual.queue_free)


static func _update_flecks(age: float, batch: MultiMesh, source: Vector3,
		ends: PackedVector3Array, count: int) -> void:
	for index in range(count):
		var delta := ends[index] - source
		var distance := delta.length()
		if distance < 0.12:
			batch.set_instance_transform(index, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
			batch.set_instance_color(index, Color.TRANSPARENT)
			continue
		var direction := delta / distance
		var up := Vector3.RIGHT if absf(direction.dot(Vector3.UP)) > 0.90 else Vector3.UP
		var flight := Wave.fragment_flight_time(distance)
		var progress := clampf(age / flight, 0.0, 1.0)
		var retreat := 1.0 - clampf((age - flight) / 0.085, 0.0, 1.0)
		var length := minf(0.72, distance * 0.42) * retreat
		var width := lerpf(0.048, 0.078, clampf(distance / Wave.FRAGMENT_REACH, 0.0, 1.0)) * retreat
		var center := direction * lerpf(length * 0.5, distance - length * 0.5, progress)
		var basis := Basis.looking_at(direction, up).scaled_local(Vector3(width, width, length))
		batch.set_instance_transform(index, Transform3D(basis, center))
		batch.set_instance_color(index, Color(1.0, 0.83 + 0.02 * float(index % 5), 0.69, retreat * 0.93))


static func fragment(world: Node3D, hit: Dictionary, color_id: int, impulse: Vector3) -> void:
	var frames: Array[Transform3D] = []
	frames.assign(hit.frames)
	if frames.is_empty():
		return
	var first := int(hit.first)
	var start := frames[0].translated_local(Ragdoll.PADDING[first])
	var suit: Color = Models.COLORS[color_id]
	var piece := RigidBody3D.new()
	piece.collision_layer = 0
	piece.collision_mask = 1
	piece.continuous_cd = true
	piece.mass = 0.45
	for index in range(frames.size()):
		var part := first + index
		var local := start.affine_inverse() * frames[index]
		piece.add_child(Ragdoll.part_shape(part, local))
		Ragdoll.fragment_mesh(piece, part, local, suit)
	var cut := start.affine_inverse() * frames[0].origin
	Models.sphere(piece, 0.039, cut, RED)
	var drip_source := Node3D.new()
	drip_source.position = cut
	piece.add_child(drip_source)
	drip_source.add_to_group("arena_fragment_drips")
	world.add_child(piece)
	piece.global_transform = start
	piece.linear_velocity = impulse.limit_length(9.0) * 0.77 + Vector3.UP * 0.82
	piece.angular_velocity = Vector3(3.35, 2.25 * sin(first * 0.9), -4.10)
	_particles(piece, cut, RED, 17, 0.52, Vector3.UP, 75, 0.6, 2.3, 0.026)
	Blood.add_drips(drip_source)
	_remove_later(piece, 6.0)



static func _shell(parent: Node3D) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = 1.0
	mesh.height = 2.0
	mesh.radial_segments = 48
	mesh.rings = 20
	var material := ShaderMaterial.new()
	material.shader = WaveShell
	var shell := MeshInstance3D.new()
	shell.mesh = mesh
	shell.material_override = material
	shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shell.scale = Vector3(0.26, 0.21, 0.26)
	parent.add_child(shell)
	return shell


static func _wall_dust(parent: Node3D, at: Vector3, normal: Vector3, strength: float) -> void:
	var trace := Node3D.new()
	parent.add_child(trace)
	trace.global_position = Vector3(at.x, 0.10, at.z) + normal * 0.12
	_particles(trace, Vector3.ZERO, Color("#998475"), int(12.0 + 22.0 * strength),
		0.82, (normal + Vector3.UP * 0.42).normalized(), 79, 0.75, 4.6, 0.17)
	var bounce := OmniLight3D.new()
	bounce.position.y = 0.46
	bounce.omni_range = 2.2 + 2.0 * strength
	bounce.light_color = Color("#d6aa82")
	bounce.light_energy = 0.73 * strength
	trace.add_child(bounce)
	trace.create_tween().tween_property(bounce, "light_energy", 0.0, 0.22)
	_remove_later(trace, 1.05)


static func _ring(parent: Node3D, y: float, color := Color("#ffca83be")) -> MeshInstance3D:
	var mesh := TorusMesh.new()
	mesh.inner_radius = 0.93
	mesh.outer_radius = 1.0
	mesh.rings = 64
	mesh.ring_segments = 8
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	var ring := MeshInstance3D.new()
	ring.mesh = mesh
	ring.material_override = material
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.position.y = y
	ring.scale = Vector3(0.23, 0.5, 0.23)
	parent.add_child(ring)
	return ring


static func _particles(parent: Node3D, at: Vector3, color: Color, count: int, duration: float,
		direction: Vector3, spread: float, minimum: float, maximum: float, radius: float) -> void:
	var cloud := CPUParticles3D.new()
	var particle := SphereMesh.new()
	particle.radius = radius
	particle.height = radius * 2.0
	particle.radial_segments = 6
	particle.rings = 3
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	if radius > 0.1:
		material.albedo_color.a = 0.42
	particle.material = material
	var fade := Gradient.new()
	fade.set_offsets(PackedFloat32Array([0.0, 0.45, 1.0]))
	fade.set_colors(PackedColorArray([Color.WHITE, Color.WHITE, Color(1, 1, 1, 0)]))
	cloud.color_ramp = fade
	cloud.mesh = particle
	cloud.position = at
	cloud.emitting = false
	cloud.one_shot = true
	cloud.amount = count
	cloud.lifetime = duration
	cloud.explosiveness = 0.89
	cloud.direction = direction
	cloud.spread = spread
	cloud.initial_velocity_min = minimum
	cloud.initial_velocity_max = maximum
	cloud.gravity = Vector3.DOWN * (1.1 if radius > 0.1 else 6.5)
	cloud.scale_amount_min = 0.48
	cloud.scale_amount_max = 1.28
	cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(cloud)
	cloud.emitting = true


static func _remove_later(node: Node, seconds: float) -> void:
	var tween := node.create_tween()
	tween.tween_interval(seconds)
	tween.tween_callback(node.queue_free)
