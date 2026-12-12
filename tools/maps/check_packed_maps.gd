extends SceneTree
# Loaded by check_export_maps.py from outside the game pack. All game resources
# consequently resolve only through the exported pack and its resource remaps.

const MAPS := {
	"cafeteria_har": "res://game/maps/cafeteria/cafeteria.tscn",
	"zenith": "res://game/maps/drift/zenith.tscn",
	"rift": "res://game/maps/drift/rift.tscn",
	"parcel": "res://game/maps/outposts/parcel.tscn",
	"lagoon": "res://game/maps/outposts/lagoon.tscn",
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


func _check_equipment() -> void:
	var catalog: GDScript = load("res://game/items/item_catalog.gd")
	if catalog == null:
		failures += 1
		printerr("PACKED_EQUIPMENT_MISSING catalog")
		return
	var before := failures
	for kind in [catalog.Kind.PISTOL, catalog.Kind.AUTOMATIC, catalog.Kind.RIFLE]:
		var item: Node3D = catalog.build(kind)
		var clip := item.get_node_or_null("AnimationPlayer") as AnimationPlayer
		if not clip or not clip.has_animation("Reload") or (kind == catalog.Kind.RIFLE and not clip.has_animation("BoltCycle")):
			failures += 1
			printerr("PACKED_EQUIPMENT_MISSING animation for ", kind)
		item.free()
	for kind in [catalog.Kind.HELIX, catalog.Kind.WISP]:
		var item: Node3D = catalog.build(kind)
		if not item.has_node("Housing") or not item.has_node("Slide") or not item.has_node("LooseMagazine"):
			failures += 1
			printerr("PACKED_EQUIPMENT_MISSING pulse art for ", kind)
		item.free()
	for kind in catalog.PRIMARY + catalog.SECONDARY:
		var variant: Node3D = catalog.build(kind, 1)
		if not variant.has_node("Collimator") or not variant.find_child(catalog.ART[kind], true, false):
			failures += 1
			printerr("PACKED_EQUIPMENT_MISSING variant for ", kind)
		variant.free()
	for sound in ["helix", "helix_far", "wisp", "wisp_far", "pulse_ready"]:
		_check_dependencies("res://assets/sounds/" + sound + ".wav", {})
	for sound in ["sole_deck", "sole_gravel", "sole_wood"]:
		for variant in 3:
			_check_dependencies("res://assets/sounds/%s_%d.wav" % [sound, variant], {})
	_check_dependencies("res://assets/sounds/sole_slide.wav", {})
	for script in ["game/arena/charge_pattern", "game/bots/bot_director", "game/bots/arena_routes", "game/bots/pilot_brain"]:
		_check_dependencies("res://" + script + ".gd", {})
	if failures == before:
		print("PACKED_EQUIPMENT_OK")


func run() -> void:
	await _exercise_rooms()
	# Drop fixture refs before the engine tears down the pack and its loaders.
	await create_timer(0.28).timeout
	quit(0 if failures == 0 else 1)


func _exercise_rooms() -> void:
	for retired in ["res://game/maps/fregat/fregat.tscn", "res://game/maps/fregat_f/fregat_f.tscn",
			"res://game/maps/cafeteria_gem/cafeteria_gem.tscn"]:
		if ResourceLoader.exists(retired):
			failures += 1
			printerr("PACKED_MAP_RETIRED ", retired)
	_check_equipment()
	var scene := load("res://game/session/main.tscn") as PackedScene
	if scene == null:
		printerr("PACKED_MAP_FAILED main scene")
		failures += 1
		return
	var game := scene.instantiate()
	root.add_child(game)
	await process_frame
	for map_id: String in MAPS:
		var before := failures
		_check_dependencies(MAPS[map_id], {})
		_check_dependencies("res://assets/outposts/" + map_id + ".jpg", {})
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
