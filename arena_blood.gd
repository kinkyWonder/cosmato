extends Node3D

const MAX_MARKS := 256
const RED := Color("#a6303e")

var marks: Dictionary[int, Dictionary] = {}
var nodes: Dictionary[int, MeshInstance3D] = {}
var sources: Dictionary[int, int] = {}
var pending: Dictionary[int, Dictionary] = {}
var serial := 0


static func add_drips(parent: Node3D, at := Vector3.ZERO) -> void:
	var drips := CPUParticles3D.new()
	var bead := SphereMesh.new()
	bead.radius = 0.016
	bead.height = 0.032
	bead.radial_segments = 5
	bead.rings = 3
	var material := StandardMaterial3D.new()
	material.albedo_color = RED
	material.roughness = 0.78
	bead.material = material
	drips.mesh = bead
	drips.position = at
	drips.amount = 7
	drips.lifetime = 0.90
	drips.direction = Vector3.DOWN
	drips.spread = 63.0
	drips.initial_velocity_min = 0.22
	drips.initial_velocity_max = 0.72
	drips.gravity = Vector3.DOWN * 7.6
	drips.scale_amount_min = 0.57
	drips.scale_amount_max = 1.10
	drips.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(drips)


func sample(source: Node3D) -> void:
	var at := source.global_position
	at.y = maxf(at.y, 0.045)
	var ray := PhysicsRayQueryParameters3D.create(at, at + Vector3.DOWN * 6.0, 1)
	var floor_hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if floor_hit.is_empty() or floor_hit.normal.y < 0.85:
		return
	var point: Vector3 = floor_hit.position
	var source_id := source.get_instance_id()
	var last_id: int = sources.get(source_id, -1)
	if marks.has(last_id):
		var last := marks[last_id]
		if point.distance_squared_to(last.point) < 0.065:
			if last.size < 0.25:
				var spread := {"id": last_id, "point": last.point, "size": minf(0.25, float(last.size) + 0.026)}
				set_mark(spread)
				pending[last_id] = spread
			return
	var next := {"id": serial, "point": point, "size": 0.085 + randf() * 0.040}
	sources[source_id] = serial
	set_mark(next)
	pending[serial] = next
	serial += 1


func take_updates() -> Array:
	for source_id in sources.keys():
		if not is_instance_id_valid(source_id):
			sources.erase(source_id)
	var updates := pending.values()
	pending.clear()
	return updates


func set_mark(mark: Dictionary) -> void:
	var id := int(mark.id)
	if not marks.has(id):
		if marks.size() >= MAX_MARKS:
			var oldest: int = marks.keys()[0]
			nodes[oldest].queue_free()
			nodes.erase(oldest)
			marks.erase(oldest)
			pending.erase(oldest)
		nodes[id] = _make_mark(id)
	var node := nodes[id]
	var point: Vector3 = mark.point
	node.global_position = point + Vector3.UP * (0.008 + float(id % 19) * 0.00015)
	node.scale = Vector3(mark.size, 1.0, mark.size)
	marks[id] = mark


func reset() -> void:
	for node in nodes.values():
		remove_child(node)
		node.queue_free()
	marks.clear()
	nodes.clear()
	sources.clear()
	pending.clear()
	serial = 0


func _make_mark(id: int) -> MeshInstance3D:
	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	var random := RandomNumberGenerator.new()
	random.seed = id + 4751
	var rim: PackedVector3Array = []
	for wedge in range(13):
		var angle := TAU * wedge / 13.0
		var distance := random.randf_range(0.68, 1.23)
		rim.append(Vector3(cos(angle), 0.0, sin(angle)) * distance)
	for wedge in range(rim.size()):
		mesh.set_color(Color(1.0, 1.0, 1.0, 0.96))
		mesh.add_vertex(Vector3.ZERO)
		mesh.set_color(Color(1.0, 1.0, 1.0, 0.35))
		mesh.add_vertex(rim[wedge])
		mesh.add_vertex(rim[(wedge + 1) % rim.size()])
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("#641d28")
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.vertex_color_use_as_albedo = true
	var node := MeshInstance3D.new()
	node.mesh = mesh.commit()
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node
