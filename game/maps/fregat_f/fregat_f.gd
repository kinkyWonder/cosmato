extends Node3D
## Imported frigate: geometry and fixed props are authored in the scene.

const SPAWN_ORDER := ["Spawn_East_Lower", "Spawn_West_Lower", "Spawn_North_Lower",
	"Spawn_South_Lower", "Spawn_East_Upper", "Spawn_West_Upper",
	"Spawn_North_Upper", "Spawn_South_Upper"]

var cover_layout := PackedVector3Array()
var cover_states := PackedByteArray()


func _ready() -> void:
	# Baked geometry includes solid glass. Only the sun casts dynamic shadows:
	# six shadow-casting lights on an orbit map were needlessly heavy on phones.
	$SunLight.add_to_group(&"cosmato_quality_shadow")
	for light in find_children("*", "SpotLight3D", true, false):
		light.shadow_enabled = false


func spawn_transform(slot: int) -> Transform3D:
	var marker: Marker3D = $SpawnPoints.get_node(SPAWN_ORDER[posmod(slot, SPAWN_ORDER.size())])
	var at := marker.position
	at.y += 0.035
	return Transform3D(Basis.looking_at(Vector3(-at.x, 0.0, -at.z)), at)


func generate_cover() -> void:
	pass


func set_cover(_layout: PackedVector3Array, _states := PackedByteArray()) -> void:
	pass


func active_cover_layout() -> PackedVector3Array:
	return cover_layout


func cover_blast_changes(_space: PhysicsDirectSpaceState3D, _origin: Vector3) -> Array[Vector2i]:
	return []


func apply_cover_change(_id: int, _state: int) -> void:
	pass
