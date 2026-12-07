extends Node3D

const Models := preload("res://game/player/models.gd")
const Player := preload("res://game/player/player.gd")
const HALF_WIDTH := 12.0
const HALF_DEPTH := 9.0
const SPAWNS := [
	Vector3(-5.4, 0.03, 5.2), Vector3(5.4, 0.03, 5.2),
	Vector3(-9.7, 0.03, 3.8), Vector3(9.7, 0.03, 3.8),
	Vector3(-9.0, 0.03, 7.3), Vector3(9.0, 0.03, 7.3),
	Vector3(-2.2, 0.03, 7.3), Vector3(2.2, 0.03, 7.3),
]
const SPAWN_YAWS := [-0.38, 0.38, -1.02, 1.02, -0.83, 0.83, -0.28, 0.28]
const COVER_COLUMNS := [-8.4, -2.8, 2.8, 8.4]
const COVER_ROWS := [-6.4, -2.7, 1.0]
const COVER_COLOR := Color("#595b59")
const BREAKABLE_COLOR := Color("#7d7160")
const CRACK_COLOR := Color("#37322c")
const COVER_PER_ROW := 2
const COVER_STRESS_REACH := 2.7

enum CoverState { INTACT, CRACKED, BREACHED }
const COVER_WIDTH := Player.CAPSULE_RADIUS * 4.0
const COVER_MIN_HEIGHT := Player.STANDING_HEIGHT - Player.CROUCH_DROP
const COVER_MAX_HEIGHT := Player.STANDING_HEIGHT + 0.10

var cover := Node3D.new()
var cover_layout := PackedVector3Array()
var cover_states := PackedByteArray()
var cover_sections: Array[Node3D] = []


func _ready() -> void:
	cover.name = "Cover"
	add_child(cover)
	var world := WorldEnvironment.new()
	var lighting := Environment.new()
	lighting.background_mode = Environment.BG_COLOR
	lighting.background_color = Color("#17181a")
	lighting.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	lighting.ambient_light_color = Color("#d0d4dd")
	lighting.ambient_light_energy = 0.31
	world.environment = lighting
	add_child(world)

	var wall := Color("#4b4c50")
	_solid(Vector3(HALF_WIDTH * 2.0 + 0.6, 0.30, HALF_DEPTH * 2.0 + 0.6), Vector3(0, -0.15, 0), Color("#3d3f43"))
	_solid(Vector3(HALF_WIDTH * 2.0 + 0.6, 0.30, HALF_DEPTH * 2.0 + 0.6), Vector3(0, 5.95, 0), Color("#424347"))
	for side in [-1, 1]:
		_solid(Vector3(HALF_WIDTH * 2.0 + 0.6, 5.8, 0.30), Vector3(0, 2.90, side * (HALF_DEPTH + 0.15)), wall)
		_solid(Vector3(0.30, 5.8, HALF_DEPTH * 2.0 + 0.6), Vector3(side * (HALF_WIDTH + 0.15), 2.90, 0), wall)
		_add_ceiling_light(side * 5.7)

	$MenuCamera.position = Vector3(-8.1, 3.4, 6.7)
	$MenuCamera.look_at(Vector3(0.4, 1.65, -4.4))


func spawn_transform(slot: int) -> Transform3D:
	var index := posmod(slot, SPAWNS.size())
	return Transform3D(Basis(Vector3.UP, SPAWN_YAWS[index]), SPAWNS[index])


func generate_cover() -> void:
	var layout := PackedVector3Array()
	# Generating north of the spawn line leaves a clear lane between both spawns.
	for row: float in COVER_ROWS:
		var columns := COVER_COLUMNS.duplicate()
		columns.shuffle()
		for index in range(COVER_PER_ROW):
			var width := randf_range(0.96, COVER_WIDTH)
			var height := randf_range(COVER_MIN_HEIGHT, COVER_MAX_HEIGHT)
			var thickness := randf_range(0.21, 0.34)
			var size := Vector3(width, height, thickness)
			if randf() < 0.5:
				size = Vector3(thickness, height, width)
			var center := Vector3(columns[index] + randf_range(-1.0, 1.0), height * 0.5,
				row + randf_range(-0.65, 0.65))
			layout.append(center)
			layout.append(size)
	set_cover(layout)


func set_cover(layout: PackedVector3Array, snapshot := PackedByteArray()) -> void:
	for section in cover.get_children():
		cover.remove_child(section)
		section.queue_free()
	cover_layout = layout.duplicate()
	cover_sections.clear()
	cover_states = PackedByteArray()
	cover_states.resize(layout.size() >> 1)
	for id in range(cover_states.size()):
		var section := Node3D.new()
		section.name = "Section%d" % id
		section.position = layout[id * 2]
		cover.add_child(section)
		cover_sections.append(section)
		if snapshot.size() == cover_states.size() and _breakable(id):
			cover_states[id] = mini(int(snapshot[id]), CoverState.BREACHED)
		_build_cover_section(id)


# Breakable sections have a warm composite face; grey barriers stay solid.
func _breakable(id: int) -> bool:
	return id % 2 == 0


func active_cover_layout() -> PackedVector3Array:
	var active := PackedVector3Array()
	for id in range(cover_states.size()):
		if cover_states[id] != CoverState.BREACHED:
			active.append(cover_layout[id * 2])
			active.append(cover_layout[id * 2 + 1])
	return active


# Calculate changes against the old geometry without touching any collider.
func cover_blast_changes(space: PhysicsDirectSpaceState3D, origin: Vector3) -> Array[Vector2i]:
	var changes: Array[Vector2i] = []
	for id in range(cover_states.size()):
		if not _breakable(id) or cover_states[id] >= CoverState.BREACHED:
			continue
		var section := cover_sections[id]
		var solid := section.get_node_or_null("Solid") as StaticBody3D
		if not solid:
			continue
		var center := section.global_position
		var half_size := cover_layout[id * 2 + 1] * 0.5
		var offset := origin - center
		var closest := offset.clamp(-half_size, half_size) + center
		if closest.distance_to(origin) > COVER_STRESS_REACH:
			continue
		var ray := PhysicsRayQueryParameters3D.create(origin, center, 1)
		ray.hit_from_inside = true
		var contact := space.intersect_ray(ray)
		if contact.is_empty() or contact.get("collider") == solid:
			changes.append(Vector2i(id, int(cover_states[id]) + 1))
	return changes


func apply_cover_change(id: int, state: int) -> void:
	if id < 0 or id >= cover_states.size() or not _breakable(id):
		return
	if state <= cover_states[id] or state > CoverState.BREACHED:
		return
	cover_states[id] = state
	_build_cover_section(id)


func _build_cover_section(id: int) -> void:
	var section := cover_sections[id]
	for object in section.get_children():
		section.remove_child(object)
		object.queue_free()
	var size := cover_layout[id * 2 + 1]
	var along_x := size.x >= size.z
	var span := size.x if along_x else size.z
	var thickness := size.z if along_x else size.x
	var state := int(cover_states[id])
	if state == CoverState.BREACHED:
		# Low, collisionless rubble leaves the full passage clear.
		for index in range(4):
			var at := Vector3((float(index) / 3.0 - 0.5) * span * 0.85, -size.y * 0.5 + 0.06,
				cos(float(index) * 4.0) * (thickness * 0.62))
			var piece := Models.box(section, Vector3(span * 0.24, 0.13, thickness * 0.60),
				at if along_x else Vector3(at.z, at.y, at.x), BREAKABLE_COLOR.darkened(0.20))
			piece.rotation = Vector3(0.0, float(index) * 0.79, 0.12 * sin(float(index)))
		return
	var color := COVER_COLOR
	if _breakable(id):
		color = BREAKABLE_COLOR.darkened(0.20 if state == CoverState.CRACKED else 0.0)
	var body := _solid(size, Vector3.ZERO, color, section)
	body.name = "Solid"
	if not _breakable(id):
		return
	for side: int in [-1, 1]:
		var face := Node3D.new()
		face.rotation.y = 0.0 if along_x else PI * 0.5
		face.position = Vector3(0, 0, float(side) * (thickness * 0.5 + 0.006)) if along_x \
			else Vector3(float(side) * (thickness * 0.5 + 0.006), 0, 0)
		section.add_child(face)
		if state == CoverState.INTACT:
			Models.box(face, Vector3(span * 0.56, 0.040, 0.011), Vector3(0, size.y * 0.28, 0),
				BREAKABLE_COLOR.lightened(0.30))
			continue
		var upper := Vector2(-0.24 * span, 0.42 * size.y)
		var middle := Vector2(0.10 * span, 0.10 * size.y)
		var lower := Vector2(-0.04 * span, -0.02 * size.y)
		_crack(face, upper, middle)
		_crack(face, middle, lower)
		_crack(face, lower, Vector2(0.23 * span, -0.45 * size.y))
		_crack(face, middle, Vector2(0.40 * span, 0.24 * size.y))


func _crack(face: Node3D, from: Vector2, to: Vector2) -> void:
	var direction := to - from
	var center := (from + to) * 0.5
	var line := Models.box(face, Vector3(0.026, direction.length(), 0.015),
		Vector3(center.x, center.y, 0), CRACK_COLOR)
	line.rotation.z = direction.angle() - PI * 0.5


func _add_ceiling_light(x: float) -> void:
	Models.box(self, Vector3(1.6, 0.065, 0.32), Vector3(x, 5.74, -0.7), Color("#aaa69f"), true)
	var light := OmniLight3D.new()
	light.position = Vector3(x, 5.58, -0.7)
	light.light_color = Color("#e8e4de")
	light.light_energy = 2.05
	light.light_size = 0.19
	light.omni_range = 16.0
	light.shadow_enabled = true
	light.add_to_group("cosmato_quality_shadow")
	add_child(light)


func _solid(size: Vector3, at: Vector3, color: Color, parent: Node3D = null) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = at
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	Models.box(body, size, Vector3.ZERO, color)
	(parent if parent else self).add_child(body)
	return body
