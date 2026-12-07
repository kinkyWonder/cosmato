extends SceneTree
# Headless checks for the Fregat map scene.
# Run: godot --headless --path . --script res://tools/maps/check_fregat.gd

const MAP := "res://game/maps/fregat/fregat.tscn"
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

	# stairs: walk from the hall floor up to each wing deck
	for q in range(4):
		var basis := Basis(Vector3.UP, q * PI * 0.5)
		var body := _pilot(basis * Vector3(6.6, 0.0, 0.0))
		await _walk(body, basis * Vector3.RIGHT, 4.5)
		var local := basis.inverse() * body.position
		_ok(local.x > 13.0 and absf(body.position.y - 3.2) < 0.06, "stair %d climbed to deck (x=%.2f y=%.2f)" % [q, local.x, body.position.y])
		body.queue_free()
		# and back down to the hall floor
		body = _pilot(basis * Vector3(14.0, 3.2, 0.0))
		await _walk(body, basis * Vector3.LEFT, 4.0)
		local = basis.inverse() * body.position
		_ok(local.x < 7.6 and absf(body.position.y) < 0.06, "stair %d descended to hall (x=%.2f y=%.2f)" % [q, local.x, body.position.y])
		body.queue_free()

	# balcony is continuous: walk around the ring corner and into a wing deck
	var walker := _pilot(Vector3(6.75, 3.2, -6.75))
	await _walk(walker, Vector3(0, 0, 1), 3.5)
	_ok(walker.position.z > 2.0 and absf(walker.position.y - 3.2) < 0.06, "balcony east side walkable (z=%.2f)" % walker.position.z)
	walker.queue_free()
	walker = _pilot(Vector3(6.75, 3.2, 2.6))
	await _walk(walker, Vector3.RIGHT, 3.0)
	_ok(walker.position.x > 12.0 and absf(walker.position.y - 3.2) < 0.06, "balcony leads into wing deck (x=%.2f)" % walker.position.x)
	walker.queue_free()
	# a pilot cannot jump over the balcony railing
	walker = _pilot(Vector3(4.0, 3.2, 6.75) + Vector3(2.5, 0, 0))
	walker.velocity = Vector3(-3.4, 4.7, 0)
	for i in range(90):
		walker.velocity.x = -3.4
		walker.velocity.y -= 14.5 / 60.0
		walker.move_and_slide()
		if walker.is_on_floor() and i > 5 and walker.velocity.y <= 0:
			walker.velocity.y = 4.7
		await physics_frame
	_ok(walker.position.y > 3.0, "railing holds a jumping pilot (y=%.2f)" % walker.position.y)
	walker.queue_free()

	# sealed: horizontal rays from inside hit geometry in every direction
	var leaks := 0
	for origin: Vector3 in [Vector3(0, 1.0, 0), Vector3(0, 4.6, 0), Vector3(0, 6.5, 0), Vector3(13, 1.0, 2.5),
			Vector3(13, 4.6, 2.5), Vector3(-2.5, 4.6, -15), Vector3(6.75, 5.5, 6.75)]:
		for k in range(72):
			var d := Vector3(cos(k * TAU / 72.0), 0, sin(k * TAU / 72.0))
			var ray := PhysicsRayQueryParameters3D.create(origin, origin + d * 40.0)
			if space.intersect_ray(ray).is_empty():
				leaks += 1
	_ok(leaks == 0, "no openings to space (%d leaking rays)" % leaks)
	var up := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(0, 4.6, 0), Vector3(0, 30, 0)))
	_ok(not up.is_empty() and up.position.y < 8.5, "skylight is closed")
	var down := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(2, 9, 2), Vector3(2, -5, 2)))
	_ok(not down.is_empty(), "floor under the hall")

	# cover layout
	var crates := map.get_node("Cover").get_child_count()
	_ok(map.cover_layout.size() == crates * 2 and crates > 20, "cover_layout lists %d crates" % crates)
	var bounds := true
	for i in range(0, map.cover_layout.size(), 2):
		var c: Vector3 = map.cover_layout[i]
		if absf(c.x) > map.HALF_WIDTH or absf(c.z) > map.HALF_DEPTH:
			bounds = false
	_ok(bounds, "cover inside map bounds")
	_ok(map.has_node("MenuCamera") and map.get_node("MenuCamera") is Camera3D, "MenuCamera present")

	print("fregat checks: %d PASS / %d FAIL" % [passed, failed])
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
