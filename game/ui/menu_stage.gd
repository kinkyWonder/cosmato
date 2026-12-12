extends Node3D
## A small independent 3D world for the persistent left-hand menu portrait.
## The host UI owns its SubViewport. This stage never changes game cameras.

const Models := preload("res://game/player/models.gd")
const PilotLeg := preload("res://game/player/pilot_leg.gd")
const DECK := Color("#262735")
const WALL := Color("#343444")
const RAIL := Color("#c47138")
const ORANGE := Color("#f3a347")
const PLANET_SHADER := """
shader_type spatial;
render_mode unshaded, cull_back;
varying vec3 object_normal;
void vertex() {
	object_normal = NORMAL;
}
void fragment() {
	vec3 n = normalize(object_normal);
	float light = smoothstep(-0.49, 0.76, dot(n, normalize(vec3(-0.72, 0.53, -0.41))));
	float bands = sin(n.x * 17.0 + n.y * 22.0 + sin(n.z * 14.0) * 2.45 + cos(n.y * 29.0) * 0.60) * 0.54;
	bands += 0.31 * sin(n.x * 37.0 + n.z * 13.0) + 0.15 * sin(n.z * 53.0 + n.y * 72.0);
	vec3 ocean = mix(vec3(0.048, 0.094, 0.19), vec3(0.19, 0.29, 0.50), light);
	vec3 cloud = mix(vec3(0.090, 0.14, 0.27), vec3(0.55, 0.65, 0.88), light);
	float edge = pow(1.0 - clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0), 2.2);
	ALBEDO = mix(ocean, cloud, smoothstep(0.28, 0.84, bands) * 0.80);
	ALBEDO += vec3(0.05, 0.10, 0.19) * edge * (0.25 + 0.75 * light);
}
"""

var _art := Node3D.new()
var _camera := Camera3D.new()
var _pilot: Node3D
var _head: Node3D
var _torso: Node3D
var _left_arm: Node3D
var _right_boot: Node3D
var _color_id := 4
var _headgear_id := 0
var _avatar_id := 0
var _phase := 0.0
var _last_frame_size := Vector2.ZERO
var _compact_portrait := false


func _ready() -> void:
	add_child(_art)
	_build_lights()
	_build_hangar()
	_build_crate()
	Models.Orbit.finish(_art)
	add_child(_camera)
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.keep_aspect = Camera3D.KEEP_HEIGHT
	_camera.position = Vector3(2.22, 1.62, -6.1)
	_camera.look_at(Vector3(0.02, 1.06, -0.09))
	_camera.current = true
	_update_camera()
	_rebuild_pilot()


func set_appearance(color: int, headgear: int, avatar := 0) -> void:
	var next_color := clampi(color, 0, Models.COLORS.size() - 1)
	var next_headgear := clampi(headgear, 0, Models.HEADGEAR_COUNT - 1)
	var next_avatar := Models.normalize_avatar(avatar)
	if _color_id == next_color and _headgear_id == next_headgear and _avatar_id == next_avatar and is_instance_valid(_pilot):
		return
	_color_id = next_color
	_headgear_id = next_headgear
	_avatar_id = next_avatar
	if is_node_ready():
		_rebuild_pilot()


func set_compact_portrait(enabled: bool) -> void:
	if _compact_portrait == enabled:
		return
	_compact_portrait = enabled
	_last_frame_size = Vector2.ZERO
	if is_node_ready():
		_update_camera()


func _process(delta: float) -> void:
	_update_camera()
	if not is_instance_valid(_pilot):
		return
	_phase = fposmod(_phase + delta * 0.78, TAU * 10.0)
	_torso.rotation.x = -0.033 + sin(_phase * 2.0) * 0.010
	_torso.position.y = sin(_phase * 2.0) * 0.010
	_head.rotation.x = -0.020 + sin(_phase * 0.9 + 1.4) * 0.025
	_head.rotation.y = -0.13 + sin(_phase / 2.0) * 0.075
	_left_arm.rotation.x = -0.22 + sin(_phase + 2.0) * 0.027
	_right_boot.rotation.x = -0.03 + sin(_phase * 1.3) * 0.037


func _update_camera() -> void:
	var pixels := get_viewport().get_visible_rect().size
	if pixels == _last_frame_size:
		return
	_last_frame_size = pixels
	var aspect := pixels.x / maxf(1.0, pixels.y)
	if _compact_portrait:
		_camera.size = 2.12 if aspect < 1.0 else 1.26
		_camera.h_offset = 0.0
		# The portrait UI covers the lower area; keep the helmet in its upper strip.
		_camera.v_offset = 0.10 if aspect > 1.0 else -_camera.size * 0.14
		return
	_camera.size = maxf(2.32, minf(3.1, 3.48 / maxf(1.0, aspect)))
	_camera.h_offset = _camera.size * aspect * 0.345
	_camera.v_offset = 0.0


func _rebuild_pilot() -> void:
	if is_instance_valid(_pilot):
		remove_child(_pilot)
		_pilot.queue_free()
	_pilot = Models.build(_color_id, _headgear_id == 1, _headgear_id, _avatar_id)
	_pilot.name = "SeatedPilot"
	add_child(_pilot)
	_pilot.position = Vector3(0.0, 0.0, -0.19)
	_pilot.rotation.y = -0.16
	var hips := _pilot.get_node("Hips") as Node3D
	hips.position.y = 0.675
	_torso = hips.get_node("Torso") as Node3D
	_head = _torso.get_node("Head") as Node3D
	_left_arm = _torso.get_node("ArmLeft") as Node3D
	var right_arm := _torso.get_node("ArmRight") as Node3D
	_left_arm.rotation = Vector3(-0.22, 0.0, -0.28)
	right_arm.rotation = Vector3(-0.38, 0.0, 0.20)
	var left_elbow := _left_arm.get_node("Elbow") as Node3D
	var right_elbow := right_arm.get_node("Elbow") as Node3D
	left_elbow.rotation.x = -0.31
	right_elbow.rotation.x = -0.35
	for side in ["Left", "Right"]:
		var thigh := hips.get_node("Thigh" + side) as Node3D
		var knee := thigh.get_node("Knee") as Node3D
		var boot := knee.get_node("Boot") as Node3D
		thigh.rotation.x = 1.41 if side == "Left" else 1.47
		thigh.rotation.z = -0.07 if side == "Left" else 0.09
		knee.rotation.x = -1.55 if side == "Left" else -1.63
		boot.rotation.x = -0.02
		if side == "Right":
			_right_boot = boot
		var sleeve := thigh.get_node_or_null("SleeveRig") as Skeleton3D
		if sleeve:
			sleeve.set_bone_pose_rotation(PilotLeg.SHIN_BONE, knee.quaternion)
	_head.rotation.y = -0.13
	var imported := _pilot.get_node_or_null("AvatarRig")
	if imported:
		imported.sync_pose(0.0)


func _build_lights() -> void:
	var world := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#171d38")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#a8b2de")
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	world.environment = env
	add_child(world)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-48.0, -116.0, -12.0)
	key.light_color = Color("#ffe6d4")
	key.light_energy = 0.55
	key.shadow_enabled = true
	# Tight shadow coverage: the miniature scene does not need the default
	# outdoor range, which wastes precision and makes the silhouette jagged.
	key.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	key.directional_shadow_max_distance = 15.0
	key.shadow_normal_bias = 0.62
	key.shadow_opacity = 0.54
	key.add_to_group("cosmato_quality_shadow")
	add_child(key)
	_point(Vector3(1.8, 2.1, -0.9), Color("#d5def9"), 0.45, 5.0)
	_point(Vector3(-2.2, 1.2, 0.9), Color("#fd9b57"), 0.45, 4.3)
	_point(Vector3(0.7, 2.8, 1.9), Color("#8ab6ff"), 0.48, 5.2)


func _point(at: Vector3, color: Color, strength: float, radius: float) -> void:
	var light := OmniLight3D.new()
	light.position = at
	light.light_color = color
	light.light_energy = strength
	light.omni_range = radius
	add_child(light)


func _build_hangar() -> void:
	_box(Vector3(14.0, 0.18, 19.0), Vector3(0.0, -0.105, 1.0), DECK)
	for stripe in range(-1, 2):
		_box(Vector3(0.012, 0.014, 13.0), Vector3(stripe * 1.2, -0.005, 0.8), DECK.darkened(0.34))
	var line := _box(Vector3(0.064, 0.016, 7.3), Vector3(0.50, 0.003, -0.59), Color("#db8c43"))
	line.rotation.y = -0.46
	_box(Vector3(0.48, 0.012, 3.7), Vector3(-1.42, 0.001, -0.30), DECK.lightened(0.12))

	# The visible band behind the seat is a glass rail beneath a broad outer window.
	_box(Vector3(13.0, 1.55, 0.25), Vector3(0.0, 0.12, 2.85), WALL)
	_box(Vector3(13.0, 0.20, 0.53), Vector3(0.0, 0.95, 2.78), WALL.lightened(0.15))
	_box(Vector3(13.0, 0.04, 0.06), Vector3(0.0, 1.26, 2.50), RAIL)
	for index in range(-5, 6):
		var x := index * 0.88
		_box(Vector3(0.034, 0.34, 0.036), Vector3(x, 1.10, 2.50), RAIL.darkened(0.18))
		_box(Vector3(0.66, 0.31, 0.043), Vector3(x, 0.36, 2.69), WALL.darkened(0.32))
	for index in range(-3, 4):
		var x := index * 1.58
		var brace := _box(Vector3(0.18, 3.50, 0.34), Vector3(x, 2.67, 3.27), WALL.darkened(0.32))
		brace.rotation.z = -0.49
	var ceiling := _box(Vector3(13.0, 0.88, 0.57), Vector3(0.0, 3.49, 3.05), WALL)
	ceiling.rotation.z = 0.055
	for index in range(-2, 3):
		_box(Vector3(0.67, 0.065, 0.13), Vector3(index * 2.0 + 0.4, 2.85, 2.66), Color("#fbe1c4"), true)
	for x in [-2.4, 1.6]:
		var stair := _box(Vector3(0.55, 1.53, 0.28), Vector3(x, 0.65, 1.82), WALL.lightened(0.13))
		stair.rotation.x = -0.60
		stair.rotation.z = -0.20
	_build_sky()


func _build_sky() -> void:
	var planet := Models.sphere(_art, 1.07, Vector3(-2.62, 1.86, 5.65), Color("#5b82b2"))
	var material := ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = PLANET_SHADER
	material.shader = shader
	planet.material_override = material
	planet.scale = Vector3(1.0, 0.94, 1.0)
	planet.rotation.y = 0.25
	planet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var random := RandomNumberGenerator.new()
	random.seed = 61207
	# One draw call for the whole star field.
	var stars := MultiMeshInstance3D.new()
	var star_material := StandardMaterial3D.new()
	star_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	star_material.albedo_color = Color("#99a8cf")
	var star_mesh := SphereMesh.new()
	star_mesh.radial_segments = 5
	star_mesh.rings = 2
	star_mesh.radius = 1.0
	star_mesh.height = 2.0
	star_mesh.material = star_material
	var instances := MultiMesh.new()
	instances.transform_format = MultiMesh.TRANSFORM_3D
	instances.mesh = star_mesh
	instances.instance_count = 45
	for i in range(instances.instance_count):
		var radius := random.randf_range(0.008, 0.023)
		var at := Vector3(random.randf_range(-5.4, 4.8),
			random.randf_range(0.95, 3.14), random.randf_range(8.1, 10.5))
		instances.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * radius), at))
	stars.multimesh = instances
	stars.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_art.add_child(stars)
	for i in range(5):
		var rock := MeshInstance3D.new()
		var mesh := SphereMesh.new()
		mesh.radial_segments = 5
		mesh.rings = 2
		mesh.radius = 0.125 + 0.035 * i
		mesh.height = mesh.radius * 1.80
		rock.mesh = mesh
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color("#596077")
		mat.roughness = 0.90
		rock.material_override = mat
		rock.position = Vector3(-3.3 + i * 0.55, 1.60 + sin(i) * 0.39, 5.0 + i * 0.12)
		rock.scale = Vector3(1.3, 0.64, 0.90)
		rock.rotation = Vector3(i * 0.69, i * 0.49, i * 0.24)
		rock.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_art.add_child(rock)


func _build_crate() -> void:
	var base := Color("#323440")
	var edge := Color("#494a58")
	_box(Vector3(1.03, 0.55, 0.89), Vector3(0.0, 0.298, 0.0), base)
	_box(Vector3(1.06, 0.11, 0.94), Vector3(0.0, 0.575, -0.002), edge)
	_box(Vector3(0.96, 0.047, 0.84), Vector3(0.0, 0.075, 0.0), DECK.darkened(0.35))
	for side in [-1, 1]:
		_box(Vector3(0.086, 0.57, 0.93), Vector3(0.482 * side, 0.302, 0.0), edge)
		_box(Vector3(1.02, 0.05, 0.058), Vector3(0.0, 0.141, 0.458 * side), edge)
		_box(Vector3(0.38, 0.175, 0.026), Vector3(0.05, 0.318, -0.456 * side), base.darkened(0.37))
		_box(Vector3(0.044, 0.16, 0.37), Vector3(0.54 * side, 0.318, -0.014), base.darkened(0.34))
		_box(Vector3(0.012, 0.034, 0.196), Vector3(0.565 * side, 0.341, -0.014), ORANGE, true)
	_box(Vector3(0.235, 0.035, 0.025), Vector3(-0.23, 0.339, -0.478), ORANGE, true)

	# Contact decal is a geometry plane, so the floor beneath stays visible
	# even with very low shadow quality on mobile adapters.
	var shadow := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(1.66, 1.18)
	shadow.mesh = plane
	var material := ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = "shader_type spatial; render_mode unshaded, cull_disabled; void fragment(){ ALBEDO=vec3(0.025,0.023,0.045); ALPHA=(1.0-smoothstep(0.20,0.50,length(UV-0.5)))*0.45; }"
	material.shader = shader
	shadow.material_override = material
	shadow.position = Vector3(0.06, 0.004, 0.016)
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_art.add_child(shadow)


func _box(size: Vector3, at: Vector3, color: Color, glow := false) -> MeshInstance3D:
	return Models.box(_art, size, at, color, glow)
