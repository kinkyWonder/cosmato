extends SceneTree

const Maps := preload("res://game/maps/map_catalog.gd")
const Pilot := preload("res://game/player/player.gd")
var failures := 0
var checks := 0


func _initialize() -> void:
	run.call_deferred()


func expect(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("FAIL ", label)


func ray(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3) -> Dictionary:
	return space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, 1))


func run() -> void:
	var map := Maps.instantiate("fregat_fab")
	if map == null:
		push_error("Cannot load fregat_fab")
		quit(1)
		return
	root.add_child(map)
	for frame in range(3):
		await physics_frame
	var space := map.get_world_3d().direct_space_state
	var seen := {}
	var capsule := CapsuleShape3D.new()
	capsule.radius = Pilot.CAPSULE_RADIUS
	capsule.height = Pilot.STANDING_HEIGHT
	for slot in range(Maps.CAPACITIES.fregat_fab):
		var spawn: Transform3D = map.spawn_transform(slot)
		var feet := spawn.origin
		var footing := ray(space, feet + Vector3.UP * 0.1, feet - Vector3.UP * 0.15)
		expect(not footing.is_empty(), "floor below spawn %d, %s" % [slot, feet])
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = capsule
		query.collision_mask = 1
		query.transform.origin = feet + Vector3.UP * capsule.height * 0.5
		expect(space.intersect_shape(query, 1).is_empty(), "spawn %d free for pilot at %s" % [slot, feet])
		expect(not seen.has(feet), "unique spawn %d" % slot)
		seen[feet] = true
		var eye := feet + Vector3.UP * 1.53
		expect(ray(space, eye, eye - spawn.basis.z * 1.0).is_empty(), "spawn %d looks into playable room" % slot)

	for origin in [Vector3(0, 1.15, 2.5), Vector3(0, 4.65, 2.5),
			Vector3(13.5, 1.1, 2.7), Vector3(13.5, 4.65, 2.7)]:
		var leaks := PackedInt32Array()
		for i in range(144):
			var angle := TAU * float(i) / 144
			var direction := Vector3(cos(angle), 0.0, sin(angle))
			if ray(space, origin, origin + direction * 45.0).is_empty():
				leaks.append(i)
		expect(leaks.is_empty(), "no openings to space from %s; misses %s" % [origin, leaks])
	expect(not ray(space, Vector3(2, 5, 2), Vector3(2, 25, 2)).is_empty(), "closed skylight")
	expect(not ray(space, Vector3(0.56, 1, 3), Vector3(0.56, 1, 0)).is_empty(), "center crates are solid")

	for wing in range(4):
		var b := Basis(Vector3.UP, wing * PI * 0.5)
		var walker := CharacterBody3D.new()
		var shape := CollisionShape3D.new()
		shape.shape = capsule
		shape.position.y = capsule.height * 0.5
		walker.add_child(shape)
		walker.position = b * Vector3(6.5, 0.035, 0)
		walker.floor_snap_length = 0.24
		walker.collision_layer = 0
		walker.collision_mask = 1
		map.add_child(walker)
		for frame in range(160):
			await physics_frame
			var vy := 0.0 if walker.is_on_floor() else walker.velocity.y - 14.5 / 60.0
			walker.velocity = b * Vector3(4.0, vy, 0.0)
			walker.move_and_slide()
		var local := b.inverse() * walker.position
		expect(local.x > 12.35 and absf(local.y - 3.2) < 0.12, "stairs %d reach upper deck at %s" % [wing, local])
		for frame in range(160):
			await physics_frame
			var vy := 0.0 if walker.is_on_floor() else walker.velocity.y - 14.5 / 60.0
			walker.velocity = b * Vector3(-4.0, vy, 0.0)
			walker.move_and_slide()
		local = b.inverse() * walker.position
		expect(local.x < 7.3 and absf(local.y) < 0.12, "stairs %d return to lower floor at %s" % [wing, local])
		walker.queue_free()

	print("fregat_fab: %d PASS / %d FAIL" % [checks - failures, failures])
	quit(1 if failures else 0)
