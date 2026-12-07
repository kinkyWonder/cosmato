extends Node3D
## The owner's Godot archive supplies the authored layout and static shapes.

const SPAWN_ORDER := [&"Spawn_North_Lower", &"Spawn_South_Lower", &"Spawn_North_Upper",
	&"Spawn_South_Upper", &"Spawn_East_Wing", &"Spawn_West_Wing",
	&"Spawn_NE_Corridor", &"Spawn_SW_Corridor"]

var cover_layout := PackedVector3Array()
var cover_states := PackedByteArray()


func _ready() -> void:
	$Lighting/StarlightKey.add_to_group(&"cosmato_quality_shadow")
	generate_cover()


func spawn_transform(slot: int) -> Transform3D:
	var marker: Marker3D = $SpawnPoints.get_node(NodePath(SPAWN_ORDER[posmod(slot, SPAWN_ORDER.size())]))
	return marker.transform


func generate_cover() -> void:
	cover_layout.clear()
	for collider: CollisionShape3D in $StaticCollisions.get_children():
		var label := str(collider.name)
		if ("Crate" in label or "Cover" in label) and collider.shape is BoxShape3D:
			cover_layout.append(collider.position)
			cover_layout.append((collider.shape as BoxShape3D).size)


func set_cover(_layout: PackedVector3Array, _states := PackedByteArray()) -> void:
	# The author placed these props, so do not replace them with random boxes.
	pass


func active_cover_layout() -> PackedVector3Array:
	return cover_layout


func cover_blast_changes(_space: PhysicsDirectSpaceState3D, _origin: Vector3) -> Array[Vector2i]:
	return []


func apply_cover_change(_id: int, _state: int) -> void:
	pass
