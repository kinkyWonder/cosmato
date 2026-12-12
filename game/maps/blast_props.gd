extends Node3D
## Bounded breakable furnishings for the authored arenas. The host samples
## intact geometry first, applies states afterward, and sends the same states
## to guests. Structural walls and stacked crate supports are never removed.

const Models := preload("res://game/player/models.gd")
const PROP_LIMIT := 16
const PROP_RANGE := 2.45
const BREACH_RANGE := 1.14
const CRATE_SIZE := Vector3(0.82, 0.84, 0.77)

var props: Array[Node3D] = []
var solids: Array[StaticBody3D] = []
var hulls: Array[CollisionShape3D] = []
var original_layers := PackedInt32Array()
var overlays: Array[StandardMaterial3D] = []
var layout := PackedVector3Array()
var states := PackedByteArray()


static var crate_mesh: ArrayMesh


# One cached, coloured surface instead of six meshes and six materials
# for each individual breakable prop. Damage overlays remain per prop.
static func _make_crate() -> ArrayMesh:
	var parts := [[CRATE_SIZE, Vector3.ZERO, Color("#80755b")],
		[Vector3(0.20, 0.035, 0.006), Vector3(0, 0.08, -0.388), Color("#e3b973")]]
	for side: int in [-1, 1]:
		parts.append([Vector3(0.09, CRATE_SIZE.y + 0.016, CRATE_SIZE.z + 0.017),
			Vector3(side * 0.25, 0, 0), Color("#423c32")])
		parts.append([Vector3(CRATE_SIZE.x + 0.02, 0.11, CRATE_SIZE.z + 0.02),
			Vector3(0, side * 0.32, 0), Color("#aa8753")])
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for part: Array in parts:
		var box := BoxMesh.new()
		box.size = part[0]
		var data := box.get_mesh_arrays()
		for index: int in data[Mesh.ARRAY_INDEX]:
			surface.set_normal(data[Mesh.ARRAY_NORMAL][index])
			surface.set_color(part[2])
			surface.add_vertex(data[Mesh.ARRAY_VERTEX][index] + part[1])
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = 0.80
	surface.set_material(material)
	surface.index()
	return surface.commit()


func cafe_crate(at: Vector3, yaw: float) -> void:
	var body := StaticBody3D.new()
	body.name = "ServiceCrate%d" % props.size()
	body.position = at
	body.rotation.y = yaw
	if crate_mesh == null:
		crate_mesh = _make_crate()
	var shell := MeshInstance3D.new()
	shell.mesh = crate_mesh
	body.add_child(shell)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = CRATE_SIZE
	shape.shape = box
	body.add_child(shape)
	add_child(body)
	add_authored(body, shape)


func add_authored(body: StaticBody3D, shape: CollisionShape3D) -> void:
	if shape == null or not shape.shape is BoxShape3D or props.size() >= PROP_LIMIT:
		return
	props.append(body)
	solids.append(body)
	hulls.append(shape)
	original_layers.append(body.collision_layer)
	var overlay := StandardMaterial3D.new()
	overlay.albedo_color = Color("#98542f40")
	overlay.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	overlays.append(overlay)
	var original := shape.global_basis
	var b := Basis(original.x.abs(), original.y.abs(), original.z.abs())
	var size: Vector3 = (shape.shape as BoxShape3D).size
	layout.append(shape.global_position)
	layout.append(b * size)
	states.append(0)


func active_layout() -> PackedVector3Array:
	var remaining := PackedVector3Array()
	for i in range(states.size()):
		if states[i] < 2:
			remaining.append(layout[i * 2])
			remaining.append(layout[i * 2 + 1])
	return remaining


func load_states(snapshot: PackedByteArray) -> void:
	if snapshot.size() != states.size():
		return
	for i in range(snapshot.size()):
		apply_change(i, int(snapshot[i]), false)


func blast_changes(space: PhysicsDirectSpaceState3D, origin: Vector3) -> Array[Vector2i]:
	var changes: Array[Vector2i] = []
	for i in range(states.size()):
		if states[i] >= 2 or not is_instance_valid(solids[i]):
			continue
		var point := layout[i * 2]
		var half_size := layout[i * 2 + 1] * 0.50
		var gap := origin.distance_to(point + (origin - point).clamp(-half_size, half_size))
		if gap > PROP_RANGE:
			continue
		var ask := PhysicsRayQueryParameters3D.create(origin, point, 1)
		ask.hit_from_inside = true
		var obstacle := space.intersect_ray(ask)
		if obstacle.is_empty() or obstacle.get("collider") == solids[i]:
			changes.append(Vector2i(i, 2 if gap <= BREACH_RANGE else int(states[i]) + 1))
	return changes


func apply_change(id: int, state: int, animated := true) -> void:
	if id < 0 or id >= states.size() or state <= states[id] or state > 2:
		return
	states[id] = state
	var body := solids[id]
	var prop := props[id]
	if state >= 2:
		prop.hide()
		body.set_deferred("collision_layer", 0)
		hulls[id].set_deferred("disabled", true)
		for mark in get_tree().get_nodes_in_group(&"cosmato_bullet_marks"):
			if mark.has_meta("impact_support") and mark.get_meta("impact_support").get_ref() == body:
				mark.queue_free()
	else:
		for mesh: MeshInstance3D in prop.find_children("*", "MeshInstance3D", true, false):
			mesh.material_overlay = overlays[id]
	if animated and DisplayServer.get_name() != "headless":
		_debris(layout[id * 2], state)


func _debris(at: Vector3, state: int) -> void:
	var color := Color("#a19173")
	for index in range(5 if state == 2 else 3):
		var angle := TAU * float(index) / 5.0
		var ray := Vector3(cos(angle), 0.38 + 0.11 * float(index % 2), sin(angle))
		var chip := Models.box(self, Vector3(0.12, 0.085, 0.16), to_local(at + ray * 0.18), color)
		chip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var tween := chip.create_tween().set_parallel(true)
		tween.tween_property(chip, "global_position", at + ray * (0.50 + index * 0.13), 0.24).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_property(chip, "rotation", Vector3(angle + 0.7, angle * 0.4, angle - 0.6), 0.32)
		tween.tween_property(chip, "scale", Vector3.ZERO, 0.17).set_delay(0.22)
		tween.chain().tween_callback(chip.queue_free)
