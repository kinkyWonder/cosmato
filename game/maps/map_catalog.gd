extends RefCounted

const Orbit := preload("res://game/art/orbit.gd")
# Keep one GDScript handle for both independently loaded arena families.
# In Godot 4.7 reloading this common base between a Drift and an Outpost
# scene can strand its static mesh cache until shutdown. Scenes still load
# lazily, so the lobby never constructs five maps at once.
const BatchedArena := preload("res://game/maps/batched_arena.gd")
const DEFAULT := "cafeteria_har"
const CAPACITIES := {"cafeteria_har": 8, "zenith": 8, "rift": 8, "parcel": 8, "lagoon": 8}
const LABELS := {"cafeteria_har": "Cafeteria", "zenith": "Zenith", "rift": "Rift", "parcel": "Parcel", "lagoon": "Lagoon"}
const DETAILS := {
	"parcel": "Последняя почта станции. Перепрыгивай ленты или обходи сортировочный зал.",
	"lagoon": "Питомник космических скатов. Короткий круг у рифа и обход по настилу.",
	"cafeteria_har": "Столовая под куполом: короткие обходы",
	"zenith": "Оранжерея: открытый мост и проход под ним",
	"rift": "Кристальный разлом: повороты и арки",
}
const PATHS := {
	"parcel": "res://game/maps/outposts/parcel.tscn",
	"lagoon": "res://game/maps/outposts/lagoon.tscn",
	"cafeteria_har": "res://game/maps/cafeteria/cafeteria.tscn",
	"zenith": "res://game/maps/drift/zenith.tscn",
	"rift": "res://game/maps/drift/rift.tscn",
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
	map.set_meta("authored_map", true)
	map.ready.connect(Orbit.dress_map.bind(map, map_id), CONNECT_ONE_SHOT)
	return map
