extends SceneTree
# Headless checks for the Cafeteria map scene.
# Run: godot --headless --path . --script res://tools/maps/check_cafeteria.gd

const MAP := "res://game/maps/cafeteria/cafeteria.tscn"
const RADIUS := 0.35
const HEIGHT := 1.72

var passed := 0
var failed := 0
var map: Node3D


func _initialize() -> void:
	_run.call_deferred()


func _ok(cond: bool, what: String) -> void:
	if cond:
		passed += 1
		print("PASS ", what)
	else:
		failed += 1
		print("FAIL ", what)


func _run() -> void:
	map = (load(MAP) as PackedScene).instantiate()
	root.add_child(map)
	for i in range(3):
		await physics_frame
	var space := map.get_world_3d().direct_space_state

	# spawns: markers match the constants, standing on floor, room for a pilot
	var markers := get_nodes_in_group("spawn_points")
	_ok(markers.size() == map.SPAWNS.size(), "spawn markers %d == SPAWNS %d" % [markers.size(), map.SPAWNS.size()])
	for i in range(map.SPAWNS.size()):
		var at: Vector3 = map.SPAWNS[i]
		var m := map.get_node("SpawnPoints/Spawn%d" % i) as Node3D
		_ok(m.position.distance_to(at) < 0.01 and absf(angle_difference(m.rotation.y, map.SPAWN_YAWS[i])) < 0.01,
			"spawn %d marker matches constant" % i)
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP, at + Vector3.DOWN))
		_ok(not hit.is_empty() and absf(hit.position.y - (at.y - 0.03)) < 0.02, "spawn %d on floor (y=%.2f)" % [i, hit.get("position", Vector3.ZERO).y])
		_ok(_free(space, at + Vector3(0, HEIGHT * 0.5 + 0.02, 0)), "spawn %d clear for capsule" % i)
		var fwd := Basis(Vector3.UP, map.SPAWN_YAWS[i]) * Vector3.FORWARD
		var look := space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 1.57, at + Vector3.UP * 1.57 + fwd * 3.0))
		_ok(look.is_empty(), "spawn %d faces open space" % i)

	# every gate: a pilot walks from the tunnel spawn out into the hall
	for i in range(map.SPAWNS.size()):
		var at: Vector3 = map.SPAWNS[i]
		var fwd := Basis(Vector3.UP, map.SPAWN_YAWS[i]) * Vector3.FORWARD
		var body := _pilot(at)
		await _walk(body, fwd, 3.5)
		var p := Vector2(body.position.x, body.position.z)
		var inside := absf(p.x) < 26.0 and absf(p.y) < 22.0 and absf(p.x) + absf(p.y) < 40.0
		_ok(inside and absf(body.position.y) < 0.06, "spawn %d walks into the hall (%.1f, %.1f)" % [i, p.x, p.y])
		body.queue_free()

	# the dome is sealed: horizontal rays from inside hit something in every direction
	var leaks := 0
	for origin: Vector3 in [Vector3(0, 1.0, 0), Vector3(0, 2.5, 0), Vector3(0, 5.0, 0), Vector3(-20, 1.5, -8),
			Vector3(18, 2.0, 14), Vector3(-10, 4.0, 18), Vector3(10, 3.0, -18)]:
		for k in range(72):
			var d := Vector3(cos(k * TAU / 72.0), 0, sin(k * TAU / 72.0))
			if space.intersect_ray(PhysicsRayQueryParameters3D.create(origin, origin + d * 90.0)).is_empty():
				leaks += 1
	_ok(leaks == 0, "no openings to space (%d leaking rays)" % leaks)
	var up := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(3, 2, 3), Vector3(3, 60, 3)))
	_ok(not up.is_empty() and up.position.y < 25.0, "dome closed above (y=%.1f)" % up.get("position", Vector3.ZERO).y)
	var down := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(-24, 5, 12), Vector3(-24, -5, 12)))
	_ok(not down.is_empty() and absf(down.position.y) < 0.05, "floor reaches the corners")
	# the marked lanes from the gates to the island are walkable
	var walker := _pilot(Vector3(-24, 0, 0))
	await _walk(walker, Vector3.RIGHT, 6.0)
	_ok(walker.position.x > -5.0, "lane from C-01 to the island is clear (x=%.1f)" % walker.position.x)
	walker.queue_free()
	walker = _pilot(Vector3(0, 0, 21))
	await _walk(walker, Vector3.FORWARD, 6.5)
	_ok(walker.position.z < 2.0, "lane from C-04 to the island is clear (z=%.1f)" % walker.position.z)
	walker.queue_free()
	_ok(map.get_node("Signs").get_child_count() >= 8, "gate signs present")

	# cover layout
	var crates := map.get_node("Cover").get_child_count()
	var static_layout: PackedVector3Array = map.collect_cover()
	_ok(static_layout.size() == crates * 2 and crates > 20, "static layout lists %d authored crates" % crates)
	var bounds := true
	for i in range(0, static_layout.size(), 2):
		var c: Vector3 = static_layout[i]
		if absf(c.x) > map.HALF_WIDTH or absf(c.z) > map.HALF_DEPTH:
			bounds = false
	_ok(bounds, "cover inside map bounds")
	_ok(map.has_node("MenuCamera") and map.get_node("MenuCamera") is Camera3D, "MenuCamera present")

	print("cafeteria checks: %d PASS / %d FAIL" % [passed, failed])
	quit(1 if failed else 0)


func _free(space: PhysicsDirectSpaceState3D, centre: Vector3) -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = RADIUS
	shape.height = HEIGHT
	q.shape = shape
	q.transform = Transform3D(Basis.IDENTITY, centre)
	return space.intersect_shape(q, 1).is_empty()


func _pilot(feet: Vector3) -> CharacterBody3D:
	var body := CharacterBody3D.new()
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = RADIUS
	capsule.height = HEIGHT
	shape.shape = capsule
	shape.position.y = HEIGHT * 0.5
	body.add_child(shape)
	body.position = feet + Vector3(0, 0.02, 0)
	map.add_child(body)
	return body


func _walk(body: CharacterBody3D, dir: Vector3, seconds: float) -> void:
	var steps := int(seconds * 60.0)
	for i in range(steps):
		var v := dir * 3.4
		body.velocity.x = v.x
		body.velocity.z = v.z
		body.velocity.y = 0.0 if body.is_on_floor() else body.velocity.y - 14.5 / 60.0
		body.move_and_slide()
		await physics_frame
