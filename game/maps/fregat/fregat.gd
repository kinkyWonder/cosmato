extends Node3D
# Map "Фрегат": sci-fi low-poly station, two levels, four wings in a plus shape.
# The scene is baked by tools/maps/build_fregat.gd; regenerate instead of
# editing fregat.tscn by hand.
#
# The script mirrors the public surface of game/arena/room.gd (SPAWNS,
# SPAWN_YAWS, HALF_WIDTH/HALF_DEPTH, MenuCamera, generate_cover, set_cover,
# cover_layout) so the map can replace the room with minimal integration.
# Cover is fixed: crates under the Cover node are listed in cover_layout as
# centre/size pairs in world space, like the generated cover of the room.

const HALF_WIDTH := 18.4
const HALF_DEPTH := 18.4
const DECK_HEIGHT := 3.2
# Same order as the SpawnPoints markers: east, west, north, south on the
# ground floor, then the same wings on the upper deck. Slots 0 and 1 face
# each other across the hall.
const SPAWNS := [
	Vector3(16.2, 0.03, -1.6), Vector3(-16.2, 0.03, 1.6),
	Vector3(-1.6, 0.03, -16.2), Vector3(1.6, 0.03, 16.2),
	Vector3(16.8, 3.23, -0.8), Vector3(-16.8, 3.23, 0.8),
	Vector3(-0.8, 3.23, -16.8), Vector3(0.8, 3.23, 16.8),
]
const SPAWN_YAWS := [PI * 0.5, -PI * 0.5, PI, 0.0, PI * 0.5, -PI * 0.5, PI, 0.0]

var cover_layout := PackedVector3Array()
var cover_states := PackedByteArray()


func _ready() -> void:
	$StarLight.add_to_group(&"cosmato_quality_shadow")
	cover_layout = collect_cover()


func generate_cover() -> void:
	cover_layout = collect_cover()


# Cover is part of the map; a layout sent by the host is ignored.
func set_cover(_layout: PackedVector3Array, _states := PackedByteArray()) -> void:
	if cover_layout.is_empty():
		cover_layout = collect_cover()


func collect_cover() -> PackedVector3Array:
	var layout := PackedVector3Array()
	for body in $Cover.get_children():
		var shape_node := body.get_node_or_null("CollisionShape3D") as CollisionShape3D
		if shape_node == null:
			for child in body.get_children():
				if child is CollisionShape3D:
					shape_node = child
		if shape_node == null or not (shape_node.shape is BoxShape3D):
			continue
		var xf: Transform3D = (body as Node3D).transform
		var size: Vector3 = (shape_node.shape as BoxShape3D).size
		var b := xf.basis
		var world_size := Vector3(
			absf(b.x.x) * size.x + absf(b.y.x) * size.y + absf(b.z.x) * size.z,
			absf(b.x.y) * size.x + absf(b.y.y) * size.y + absf(b.z.y) * size.z,
			absf(b.x.z) * size.x + absf(b.y.z) * size.y + absf(b.z.z) * size.z)
		layout.append(xf.origin)
		layout.append(world_size)
	return layout


func spawn_transform(slot: int) -> Transform3D:
	var index := posmod(slot, SPAWNS.size())
	return Transform3D(Basis(Vector3.UP, SPAWN_YAWS[index]), SPAWNS[index])

func active_cover_layout() -> PackedVector3Array:
	return cover_layout


func cover_blast_changes(_space: PhysicsDirectSpaceState3D, _origin: Vector3) -> Array[Vector2i]:
	return []


func apply_cover_change(_id: int, _state: int) -> void:
	pass
