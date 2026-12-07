extends SceneTree
# Validates the actual runtime resource for every authored map, not a preview.
# godot --headless --path . --script res://tools/maps/check_catalog.gd

const Maps := preload("res://game/maps/map_catalog.gd")
const Pilot := preload("res://game/player/player.gd")
var failures := 0
var checks := 0


func _initialize() -> void:
	run.call_deferred()


func expect(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		print("FAIL ", label)


func ray(space: PhysicsDirectSpaceState3D, origin: Vector3, end: Vector3) -> Dictionary:
	return space.intersect_ray(PhysicsRayQueryParameters3D.create(origin, end, 1))


func run() -> void:
	var shape := CapsuleShape3D.new()
	shape.radius = Pilot.CAPSULE_RADIUS
	shape.height = Pilot.STANDING_HEIGHT
	for id in Maps.PATHS:
		var map := Maps.instantiate(id)
		expect(map != null, id + " instantiates")
		if map == null:
			continue
		root.add_child(map)
		for frame in range(3):
			await physics_frame
		var space := map.get_world_3d().direct_space_state
		var spawns: Array[Vector3] = []
		expect(map.find_children("*", "WorldEnvironment", true, false).size() == 1, id + " has exactly one environment")
		expect(not map.get_tree().get_nodes_in_group("cosmato_quality_shadow").is_empty(), id + " scene has a quality-controlled light")
		expect(not map.has_node("PreviewPlayer"), id + " excludes standalone test player")
		var collider_count := 0
		for collider in map.find_children("*", "CollisionShape3D", true, false):
			if collider.get_parent() is StaticBody3D and not collider.disabled and collider.shape != null:
				collider_count += 1
		expect(collider_count >= 10, id + " has real static collisions")
		for slot in range(Maps.CAPACITIES[id]):
			var placement: Transform3D = map.spawn_transform(slot)
			var feet := placement.origin
			var ground := ray(space, feet + Vector3.UP * 0.08, feet - Vector3.UP * 0.30)
			var name := "%s spawn %d at %s" % [id, slot, feet]
			expect(not ground.is_empty() and ground.get("normal", Vector3.ZERO).y >= 0.8, name + " supported")
			var query := PhysicsShapeQueryParameters3D.new()
			query.shape = shape
			query.collision_mask = 1
			query.transform.origin = feet + Vector3.UP * shape.height * 0.5
			expect(space.intersect_shape(query, 1).is_empty(), name + " clear")
			for other in spawns:
				expect(feet.distance_to(other) >= shape.radius * 2.0, name + " distinct")
			spawns.append(feet)
			var eye := feet + Vector3.UP * 1.53
			expect(ray(space, eye, eye - placement.basis.z * 1.0).is_empty(), name + " faces accessible space")
		if id == "cafeteria_gem":
			await check_gem_routes(map, shape, space)
		map.generate_cover()
		expect(map.active_cover_layout().size() % 2 == 0, id + " cover data consists of center and size pairs")
		map.set_cover(PackedVector3Array(), PackedByteArray())
		print("CATALOG_MAP_OK ", id, " static colliders=", collider_count, " spawn count=", spawns.size())
		map.queue_free()
		await physics_frame
	print("MAP_CATALOG_CHECKS: %d PASS / %d FAIL" % [checks - failures, failures])
	quit(1 if failures else 0)



func check_gem_routes(map: Node3D, capsule: CapsuleShape3D, space: PhysicsDirectSpaceState3D) -> void:
	for origin in [Vector3(0, 1.15, 3), Vector3(0, 1.15, 14), Vector3(13.5, 1.10, 0), Vector3(-13.5, 1.10, 0)]:
		var misses := 0
		for i in range(144):
			var angle := TAU * float(i) / 144
			if ray(space, origin, origin + Vector3(cos(angle), 0.0, sin(angle)) * 40.0).is_empty():
				misses += 1
		expect(misses == 0, "cafeteria_gem lower hull closed at %s (%d misses)" % [origin, misses])
	for side in [-1, 1]:
		var walker := CharacterBody3D.new()
		var shape := CollisionShape3D.new()
		shape.shape = capsule
		shape.position.y = capsule.height * 0.5
		walker.add_child(shape)
		walker.position = Vector3(4.5 * side, 0.03, 0.0)
		walker.floor_snap_length = 0.22
		walker.collision_layer = 0
		walker.collision_mask = 1
		map.add_child(walker)
		for frame in range(165):
			await physics_frame
			var y := 0.0 if walker.is_on_floor() else walker.velocity.y - 14.5 / 60.0
			walker.velocity = Vector3(3.5 * side, y, 0.0)
			walker.move_and_slide()
		expect(absf(walker.position.x) > 11.4 and absf(walker.position.y - 3.6) < 0.12,
			"cafeteria_gem stair %d reaches upper wing, at %s" % [side, walker.position])
		walker.queue_free()
