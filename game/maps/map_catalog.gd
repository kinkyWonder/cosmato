extends RefCounted

const DEFAULT := "arena"
const CAPACITIES := {"arena": 8, "fregat_har": 8, "fregat_fab": 8, "cafeteria_har": 8, "cafeteria_gem": 8}
const LABELS := {"arena": "Арена", "fregat_har": "fregat_har", "fregat_fab": "fregat_fab",
	"cafeteria_har": "cafeteria_har", "cafeteria_gem": "cafeteria_gem"}
const PATHS := {
	"fregat_har": "res://game/maps/fregat/fregat.tscn",
	"fregat_fab": "res://game/maps/fregat_f/fregat_f.tscn",
	"cafeteria_har": "res://game/maps/cafeteria/cafeteria.tscn",
	"cafeteria_gem": "res://game/maps/cafeteria_gem/cafeteria_gem.tscn",
}


static func has_map(map_id: String) -> bool:
	return CAPACITIES.has(map_id)


static func instantiate(map_id: String) -> Node3D:
	# The original arena has its own nodes and camera already in main.tscn.
	if not PATHS.has(map_id):
		return null
	var scene := load(PATHS[map_id]) as PackedScene
	if not scene:
		return null
	var map := scene.instantiate() as Node3D
	map.set_meta("frigate_map", true)
	return map
