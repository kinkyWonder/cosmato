extends SceneTree
# Loaded by check_export_maps.py from outside the game pack. All game resources
# consequently resolve only through the exported pack and its resource remaps.

const MAPS := {
	"cafeteria_har": "res://game/maps/cafeteria/cafeteria.tscn",
	"fregat_fab": "res://game/maps/fregat_f/fregat_f.tscn",
}
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func _check_dependencies(path: String, visited: Dictionary) -> void:
	if path.is_empty() or visited.has(path):
		return
	visited[path] = true
	if not ResourceLoader.exists(path):
		failures += 1
		printerr("PACKED_MAP_MISSING_RESOURCE ", path)
		return
	for entry in ResourceLoader.get_dependencies(path):
		# Godot may annotate a dependency with its UID and a fallback path.
		_check_dependencies(entry.get_slice("::", entry.get_slice_count("::") - 1), visited)


func run() -> void:
	var scene := load("res://game/session/main.tscn") as PackedScene
	if scene == null:
		printerr("PACKED_MAP_FAILED main scene")
		quit(1)
		return
	var game := scene.instantiate()
	root.add_child(game)
	await process_frame
	for map_id: String in MAPS:
		var before := failures
		_check_dependencies(MAPS[map_id], {})
		game.ui.host_requested.emit(0, map_id, 2, false)
		await physics_frame
		if game.session != 1 or game.map_id != map_id or not is_instance_valid(game.local_player):
			failures += 1
			printerr("PACKED_MAP_FAILED ", map_id)
		else:
			if before == failures:
				print("PACKED_MAP_OK ", map_id)
			game._leave_room()
		await physics_frame
	game.queue_free()
	await process_frame
	quit(0 if failures == 0 else 1)
