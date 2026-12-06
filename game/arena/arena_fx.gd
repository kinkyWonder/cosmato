extends RefCounted

const Models := preload("res://game/player/models.gd")
const Blood := preload("res://game/arena/arena_blood.gd")
const Ragdoll := preload("res://game/player/pilot_ragdoll.gd")
const Wave := preload("res://game/arena/blast_wave.gd")
const WaveShell := preload("res://game/arena/shock_shell.gdshader")
const RED := Color("#ce3f48")
static var blast_sample: AudioStreamWAV
static var echo_sample: AudioStreamWAV


static func explosion(parent: Node3D, at: Vector3, radius: float) -> void:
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
	tween.tween_property(light, "light_energy", 0.0, 0.36).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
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
	for contact in Wave.wall_contacts(at):
		var cue := effect.create_tween()
		cue.tween_interval(contact.delay)
		cue.tween_callback(_wall_dust.bind(effect, contact.point, contact.normal, contact.strength))
	_particles(effect, Vector3.ZERO, Color("#ffad55"), 58, 0.84, Vector3.UP, 165, 4.0, 14.0, 0.047)
	_particles(effect, Vector3.ZERO, Color("#756e69"), 23, 1.65, Vector3.UP, 82, 1.3, 5.1, 0.19)
	if DisplayServer.get_name() != "headless":
		var audio := AudioStreamPlayer3D.new()
		audio.stream = _blast_sound()
		audio.max_distance = 42.0
		audio.unit_size = 8.0
		audio.volume_db = -3.0
		effect.add_child(audio)
		audio.play()
	_remove_later(effect, 2.45)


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


static func echo_sound() -> AudioStreamWAV:
	if echo_sample:
		return echo_sample
	var dry := _blast_sound()
	var input := dry.data
	var bytes := PackedByteArray()
	bytes.resize(16000 * 2)
	var low := 0.0
	for i in range(16000):
		low = lerpf(low, float(input.decode_s16(i * 2)), 0.028)
		var tail := exp(-float(i) / 11500.0)
		bytes.encode_s16(i * 2, int(low * tail * 0.75))
	echo_sample = AudioStreamWAV.new()
	echo_sample.format = AudioStreamWAV.FORMAT_16_BITS
	echo_sample.mix_rate = dry.mix_rate
	echo_sample.data = bytes
	return echo_sample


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


static func _blast_sound() -> AudioStreamWAV:
	if blast_sample:
		return blast_sample
	var sample := AudioStreamWAV.new()
	sample.mix_rate = 22050
	sample.format = AudioStreamWAV.FORMAT_16_BITS
	var bytes := PackedByteArray()
	bytes.resize(28000 * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 22519
	var low := 0.0
	for i in range(28000):
		var t := float(i) / sample.mix_rate
		var noise := rng.randf_range(-1.0, 1.0)
		low = lerpf(low, noise, 0.033)
		var pulse := sin(TAU * (64.0 * t - 18.0 * t * t)) * exp(-8.8 * t) * 0.63
		var snap := noise * exp(-36.0 * t) * 0.34
		var tail := low * exp(-4.3 * t) * 0.52
		bytes.encode_s16(i * 2, int(clampf(pulse + snap + tail, -0.96, 0.96) * 32767))
	sample.data = bytes
	blast_sample = sample
	return sample
