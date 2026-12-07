extends RefCounted

const DEFAULT := "cafeteria_har"
const CAPACITIES := {"cafeteria_har": 8, "fregat_fab": 8}
const LABELS := {"cafeteria_har": "cafeteria_har", "fregat_fab": "fregat_fab"}
const PATHS := {
	"cafeteria_har": "res://game/maps/cafeteria/cafeteria.tscn",
	"fregat_fab": "res://game/maps/fregat_f/fregat_f.tscn",
}


static func has_map(map_id: String) -> bool:
	return CAPACITIES.has(map_id)


static func instantiate(map_id: String) -> Node3D:
	if not PATHS.has(map_id):
		return null
	var scene := load(PATHS[map_id]) as PackedScene
	if not scene:
		return null
	var map := scene.instantiate() as Node3D
	map.set_meta("frigate_map", true)
	return map
