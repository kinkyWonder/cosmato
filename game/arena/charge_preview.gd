extends Node3D

# Local-only guide for the fictional room item. Queries and mesh resources
# are reused; the dotted guide is one batch and the contact ring one mesh.
const TRACK_STEP := 0.095
const TRACK_LIMIT := 26
const DOT_LIMIT := 16
const TRACE_INTERVAL := 0.085

var dots := MultiMeshInstance3D.new()
var ring := MeshInstance3D.new()
var batch := MultiMesh.new()
var query := PhysicsShapeQueryParameters3D.new()
var sweep := SphereShape3D.new()
var last_path := PackedVector3Array()
var gravity := Vector3.DOWN * 9.8
var air_damp := 0.1
var next_trace := 0.0


func _ready() -> void:
	hide()
	gravity = Vector3(ProjectSettings.get_setting("physics/3d/default_gravity_vector", Vector3.DOWN)) 		* float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	air_damp = float(ProjectSettings.get_setting("physics/3d/default_linear_damp", 0.1))
	sweep.radius = 0.133
	query.shape = sweep
	query.margin = 0.007
	query.collision_mask = 1

	var bead := SphereMesh.new()
	bead.radius = 0.036
	bead.height = 0.072
	bead.radial_segments = 6
	bead.rings = 2
	batch.mesh = bead
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.instance_count = DOT_LIMIT
	batch.visible_instance_count = 0
	dots.multimesh = batch
	dots.material_override = _flat(Color("#ffe7a7"))
	dots.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(dots)

	var target := TorusMesh.new()
	target.inner_radius = 0.27
	target.outer_radius = 0.40
	target.rings = 24
	target.ring_segments = 8
	ring.mesh = target
	ring.material_override = _flat(Color("#fff2c0"))
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)


static func _flat(color: Color) -> StandardMaterial3D:
	var finish := StandardMaterial3D.new()
	finish.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	finish.albedo_color = color
	return finish


func needs_sample(delta: float) -> bool:
	next_trace -= delta
	if next_trace > 0.0:
		return false
	next_trace = TRACE_INTERVAL
	return true


func clear() -> void:
	if visible:
		hide()
	last_path.clear()
	next_trace = 0.0


func sample_path(space: PhysicsDirectSpaceState3D, release: Dictionary) -> Dictionary:
	if not release.get("clear", false):
		return {}
	var at: Vector3 = release.pose.origin
	var motion: Vector3 = release.motion
	var points := PackedVector3Array([at])
	for _index in range(TRACK_LIMIT):
		var travel := motion * TRACK_STEP + gravity * 0.5 * TRACK_STEP * TRACK_STEP
		if travel.length_squared() < 0.00001:
			break
		query.transform.origin = at
		query.motion = travel
		var cast := space.cast_motion(query) if space else PackedFloat32Array([1.0, 1.0])
		if cast.size() >= 2 and cast[0] < 0.999:
			points.append(at + travel * cast[0])
			query.transform.origin = at + travel * cast[1] + travel.normalized() * 0.012
			query.motion = Vector3.ZERO
			var contact := space.get_rest_info(query)
			var normal: Vector3 = contact.get("normal", -travel.normalized())
			var hit: Vector3 = contact.get("point", points[-1] - normal * sweep.radius)
			return {"points": points, "hit": true, "at": hit, "normal": normal}
		at += travel
		motion = (motion + gravity * TRACK_STEP) * maxf(0.0, 1.0 - air_damp * TRACK_STEP)
		points.append(at)
	return {"points": points, "hit": false}


func show_path(path: Dictionary) -> void:
	if path.is_empty():
		clear()
		# Invalid hand poses should still respect the query budget while held.
		next_trace = TRACE_INTERVAL
		return
	last_path = path.points
	if last_path.is_empty():
		clear()
		return
	global_position = last_path[0]
	var count := mini(maxi(0, last_path.size() - 2), DOT_LIMIT)
	batch.visible_instance_count = count
	for index in range(count):
		var sample := 1 + floori(float(index) * float(last_path.size() - 2) / float(maxi(1, count)))
		var local := last_path[sample] - global_position
		batch.set_instance_transform(index, Transform3D(Basis.IDENTITY, local))
	ring.visible = bool(path.hit)
	if ring.visible:
		var normal: Vector3 = path.normal
		ring.global_transform = Transform3D(Basis(Quaternion(Vector3.UP, normal)), Vector3(path.at) + normal * 0.027)
	show()
