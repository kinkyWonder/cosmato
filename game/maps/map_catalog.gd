extends RefCounted

const DEFAULT := "arena"
const CAPACITIES := {"arena": 8, "fregat_h": 8, "fregat_f": 8}
const LABELS := {"arena": "Арена", "fregat_h": "fregat_h", "fregat_f": "fregat_f"}
const PATHS := {
	"fregat_h": "res://game/maps/fregat/fregat.tscn",
	"fregat_f": "res://game/maps/fregat_f/fregat_f.tscn",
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
