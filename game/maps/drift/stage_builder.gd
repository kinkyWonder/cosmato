extends RefCounted
## Compact static art batches. Visuals are immutable and can be reused after a
## return to the menu. Each room still receives its own colliders and props.

const PANEL := preload("res://assets/drift/deck.png")
const STONE := preload("res://assets/drift/basalt.png")
const FLOWER := preload("res://assets/drift/bloom.glb")
const CRYSTAL := preload("res://assets/drift/spire.glb")
enum Finish { PAINT, TILE, ROCK, LIGHT }
static var cache := {}
var root: Node3D
var hull: StaticBody3D
var cache_key: String
var batch: Array[SurfaceTool] = []
var used := {}
var trees: Array[Transform3D] = []
var spires: Array[Transform3D] = []
var stamp := Transform3D.IDENTITY
var cached := false


func _init(parent: Node3D, key: String) -> void:
	root = parent
	cache_key = key
	cached = cache.has(key)
	hull = StaticBody3D.new()
	hull.name = "Walkable"
	hull.collision_mask = 0
	root.add_child(hull)
	if cached:
		return
	for finish in range(Finish.size()):
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		batch.append(surface)


func flush() -> void:
	if not cached:
		var result: Array[Mesh] = []
		for i in range(batch.size()):
			var mat := StandardMaterial3D.new()
			mat.vertex_color_use_as_albedo = true
			mat.vertex_color_is_srgb = true
			mat.roughness = 0.78
			if i == Finish.LIGHT:
				mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			elif i == Finish.TILE:
				mat.albedo_texture = PANEL
			elif i == Finish.ROCK:
				mat.albedo_texture = STONE
			if not used.has(i):
				result.append(null)
				continue
			var mesh := batch[i].commit()
			if mesh and mesh.get_surface_count():
				mesh.surface_set_material(0, mat)
				result.append(mesh)
			else:
				result.append(null)
		cache[cache_key] = result
	for i in range(Finish.size()):
		var mesh: Mesh = cache[cache_key][i]
		if not mesh:
			continue
		var art := MeshInstance3D.new()
		art.name = "Architecture%d" % i
		art.mesh = mesh
		if i == Finish.LIGHT:
			art.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(art)
	_instances(FLOWER, trees, "Canopy")
	_instances(CRYSTAL, spires, "Quartz")


func _instances(scene: PackedScene, poses: Array[Transform3D], title: String) -> void:
	if poses.is_empty():
		return
	var asset := scene.instantiate()
	var model: MeshInstance3D = asset if asset is MeshInstance3D else asset.find_children("*", "MeshInstance3D", true, false).front()
	var group := MultiMesh.new()
	group.transform_format = MultiMesh.TRANSFORM_3D
	group.mesh = model.mesh
	# glTF surface overrides belong to the imported node, not to the
	# MultiMesh. Restore COLOR_0 explicitly on the instanced source mesh.
	var mat := model.get_active_material(0) as StandardMaterial3D
	if mat:
		mat.vertex_color_use_as_albedo = true
		mat.vertex_color_is_srgb = false
	group.instance_count = poses.size()
	for i in range(poses.size()):
		group.set_instance_transform(i, poses[i])
	asset.free()
	var field := MultiMeshInstance3D.new()
	field.name = title
	field.multimesh = group
	field.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(field)


func plant(at: Vector3, size: float, yaw: float, stone := false) -> void:
	var pose := stamp * Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * size), at)
	if stone:
		spires.append(pose)
	else:
		trees.append(pose)


func block(at: Vector3, size: Vector3, tint: Color, solid := false,
		finish := Finish.PAINT, yaw := 0.0, local := Basis.IDENTITY) -> void:
	var xf := stamp * Transform3D(Basis(Vector3.UP, yaw) * local, at)
	if solid:
		var shape := BoxShape3D.new()
		shape.size = size
		_collision(shape, xf)
	if cached:
		return
	var edges := [xf.basis.x * size.x, xf.basis.y * size.y, xf.basis.z * size.z]
	for axis in range(3):
		var u: Vector3 = edges[(axis + 1) % 3]
		var v: Vector3 = edges[(axis + 2) % 3]
		var half: Vector3 = edges[axis] * 0.5
		_rect(finish, tint, xf.origin + half, u, v)
		_rect(finish, tint, xf.origin - half, -u, v)


func _collision(shape: Shape3D, xf: Transform3D) -> void:
	var col := CollisionShape3D.new()
	col.shape = shape
	col.transform = xf
	hull.add_child(col)


func _rect(finish: int, tint: Color, at: Vector3, u: Vector3, v: Vector3) -> void:
	_quad(finish, tint, at - (u + v) * 0.5, at + (v - u) * 0.5, at + (v + u) * 0.5, at + (u - v) * 0.5)


func _quad(finish: int, tint: Color, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	used[finish] = true
	var tool := batch[finish]
	var n := (d - a).cross(b - a).normalized()
	var texel := 2.0 if finish == Finish.TILE else 3.25
	var u := a.distance_to(d) / texel
	var v := a.distance_to(b) / texel
	var points := [a, b, c, d]
	var uvs := [Vector2.ZERO, Vector2(0, v), Vector2(u, v), Vector2(u, 0)]
	tool.set_normal(n)
	tool.set_color(tint)
	for i: int in [0, 1, 2, 0, 2, 3]:
		tool.set_uv(uvs[i])
		tool.add_vertex(points[i])


func ring(at: Vector3, radius: float, width: float, height: float, tint: Color, finish := Finish.PAINT,
		sectors := 28, frame := Basis.IDENTITY) -> void:
	if cached:
		return
	var original := stamp
	for i in range(sectors):
		var orientation := frame * Basis(Vector3.UP, TAU * float(i) / sectors)
		stamp = original * Transform3D(orientation, at)
		block(Vector3(radius, 0, 0), Vector3(width, height, 2.0 * (radius + width * 0.48) * tan(PI / sectors)), tint, false, finish)
	stamp = original


func column(at: Vector3, radius: float, height: float, tint: Color, solid := true, finish := Finish.PAINT,
		count := 12, taper := 1.0) -> void:
	if solid:
		var shape := CylinderShape3D.new()
		shape.radius = radius
		shape.height = height
		_collision(shape, stamp * Transform3D(Basis.IDENTITY, at))
	if cached:
		return
	var down := stamp * (at - Vector3.UP * height * 0.5)
	var up := stamp * (at + Vector3.UP * height * 0.5)
	for i in range(count):
		var p := stamp.basis * Vector3.RIGHT.rotated(Vector3.UP, i * TAU / count) * radius
		var q := stamp.basis * Vector3.RIGHT.rotated(Vector3.UP, (i + 1) * TAU / count) * radius
		_quad(finish, tint, down + p, up + p * taper, up + q * taper, down + q)
		_quad(finish, tint, up, up + q * taper, up + (q + p) * 0.5 * taper, up + p * taper)
		_quad(finish, tint.darkened(0.18), down, down + p, down + (p + q) * 0.5, down + q)


# Rising from low (local +X) to high (local -X). The wedge is solid all
# the way down: no thin ramp with a diminishing pocket beneath it.
func ramp(foot: Vector3, length: float, rise: float, width: float, color: Color, edge: Color) -> void:
	var start := stamp
	stamp = start * Transform3D(Basis.IDENTITY, foot)
	var x := Vector3(-length, 0, 0)
	var up := Vector3.UP * rise
	var z := Vector3.BACK * (width * 0.5)
	var points := PackedVector3Array([z, -z, x + z, x - z, x + up + z, x + up - z])
	var shape := ConvexPolygonShape3D.new()
	shape.points = points
	_collision(shape, stamp)
	if not cached:
		var s := stamp
		_quad(Finish.TILE, color, s * (-z), s * z, s * (x + up + z), s * (x + up - z))
		_quad(Finish.PAINT, color.darkened(0.35), s * z, s * (x + z), s * (x + z), s * (x + up + z))
		_quad(Finish.PAINT, color.darkened(0.35), s * (-z), s * (x + up - z), s * (x - z), s * (x - z))
		var pitch := Basis(Vector3.BACK, -atan2(rise, length))
		for sign_value: int in [-1, 1]:
			block((x + up) * 0.5 + Vector3(0, 0.012, sign_value * (width * 0.5 - 0.16)),
				Vector3(Vector2(length, rise).length(), 0.014, 0.12), edge, false, Finish.LIGHT, 0.0, pitch)
	stamp = start


func sky(day: bool) -> void:
	var env := Environment.new()
	var dome := Sky.new()
	var material := ProceduralSkyMaterial.new()
	material.sky_top_color = Color("#3573b0") if day else Color("#0e163b")
	material.sky_horizon_color = Color("#ffe4aa") if day else Color("#fd8290")
	material.sky_curve = 0.32 if day else 0.48
	material.ground_horizon_color = material.sky_horizon_color
	material.ground_bottom_color = Color("#35506a") if day else Color("#222348")
	dome.sky_material = material
	env.background_mode = Environment.BG_SKY
	env.sky = dome
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#d9f1fb") if day else Color("#b2ccff")
	env.ambient_light_energy = 0.73 if day else 0.78
	var sky_node := WorldEnvironment.new()
	sky_node.environment = env
	root.add_child(sky_node)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-54, -37, 0) if day else Vector3(-32, 54, 0)
	sun.light_color = Color("#ffe7be") if day else Color("#ffbda0")
	sun.light_energy = 0.70 if day else 1.05
	sun.directional_shadow_max_distance = 39.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.add_to_group(&"cosmato_quality_shadow")
	root.add_child(sun)
