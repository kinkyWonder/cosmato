extends SceneTree
## Prove all eight spawn markers are genuinely connected to all six
## objectives on each current map, including the greenhouse upper deck.
const Routes := preload("res://game/bots/arena_routes.gd")
const Maps := preload("res://game/maps/map_catalog.gd")
const Relay := preload("res://game/arena/relay_rules.gd")
var checks := 0
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func expect(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("BOT_ROUTE_FAILED ", message)


func run() -> void:
	for map_id: String in Maps.PATHS:
		var arena := Maps.instantiate(map_id)
		root.add_child(arena)
		await physics_frame
		await physics_frame
		var routes := Routes.new(arena, map_id)
		var frames := 0
		while not routes.complete and frames < 120:
			routes.build(arena.get_world_3d().direct_space_state)
			frames += 1
		print("BOT_GRAPH ", map_id, " nodes=", routes.graph.get_point_count(), " batches=", frames)
		expect(routes.complete, "complete " + map_id)
		for seat in 8:
			var start: Vector3 = arena.spawn_transform(seat).origin
			for zone: Vector3 in Relay.PADS[map_id]:
				var path := routes.path(start, zone)
				var ok := not path.is_empty() and path[0].distance_to(start) < .93 and path[-1].distance_to(zone) < .93
				expect(ok, "%s: %d to %s (%s)" % [map_id, seat, zone, path[-1] if not path.is_empty() else Vector3.INF])
		arena.queue_free()
		await process_frame
	print("BOT_ROUTES ", checks, " checks, ", failures, " failures")
	if failures == 0:
		print("COSMATO_BOT_ROUTES_OK")
	quit(1 if failures else 0)
