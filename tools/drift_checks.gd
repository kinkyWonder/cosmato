extends SceneTree
## Asset, movement and scene-space visibility regressions for Solar Drift.
const RelayRules := preload("res://game/arena/relay_rules.gd")
const Maps := preload("res://game/maps/map_catalog.gd")
const Catalog := preload("res://game/items/item_catalog.gd")
const Motion := preload("res://game/items/item_motion.gd")
const Player := preload("res://game/player/player.gd")
const Trace := preload("res://game/arena/arena_projectile.gd")
const Rig := preload("res://game/player/pilot_ragdoll.gd")
const Quality := preload("res://game/ui/render_quality.gd")
const K := Catalog.Kind
const P := Catalog.Phase
const STEP := 0.4
var failures := 0
var checks := 0


func _initialize() -> void:
	run.call_deferred()


func expect(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("DRIFT_FAILED: ", label)


func run() -> void:
	_motion()
	Quality.apply(Quality.Preset.MEDIUM, root, null, self, true)
	expect(is_equal_approx(root.scaling_3d_scale, 0.85) and root.positional_shadow_atlas_size == 1024, "phone budget")
	Quality.apply(Quality.Preset.LOW, root, null, self, true)
	expect(is_equal_approx(root.scaling_3d_scale, 0.70), "low phone budget")
	Quality.apply(Quality.Preset.HIGH, root, null, self, false)
	expect(is_equal_approx(root.scaling_3d_scale, Quality.desktop_scale(root.get_visible_rect().size)),
		"desktop high quality applies capped 3D supersampling")
	await _visibility()
	for map_id in Maps.PATHS:
		var arena := Maps.instantiate(map_id)
		root.add_child(arena)
		await physics_frame
		await physics_frame
		var grid := _ground_component(arena, map_id)
		_relay_sites(arena, map_id, grid)
		if map_id == "zenith":
			expect(grid.has(Vector2i.ZERO), "greenhouse underpass connects to spawn component")
			for side in [-1, 1]:
				await _climb(arena, side)
		arena.queue_free()
		await process_frame
	print("DRIFT_CHECKS: ", checks, " checks, ", failures, " failures")
	if failures == 0:
		print("COSMATO_DRIFT_OK")
	quit(1 if failures else 0)


func _motion() -> void:
	var loadout := Catalog.normalize_loadout({"primary": K.HELIX, "secondary": K.WISP, "impulse_only": true})
	expect(loadout.primary == K.HELIX and loadout.secondary == K.WISP, "new gear survives validation")
	expect(Catalog.magazine_size(K.HELIX) == 14 and Catalog.magazine_size(K.WISP) == 6, "displayed counts")
	for kind: int in [K.HELIX, K.WISP]:
		var item := Catalog.build(kind)
		expect(item.has_node("Housing") and item.has_node("Slide") and item.has_node("Magazine")
			and item.has_node("LooseMagazine"), "authored art for %d" % kind)
		var rotor := item.get_node("Slide") as Node3D
		var idle := rotor.transform
		for side in [0, 1]:
			var ready := Motion.carry(kind, P.READY, 1.0, side, 0.0)
			var phases := {P.DRAW: Catalog.DRAW_TIME, P.HOLSTER: Catalog.HOLSTER_TIME, P.RELOAD: Catalog.reload_duration(kind)}
			for phase: int in phases:
				var previous := Motion.carry(kind, phase, 0.0, side, 0.0)
				for frame in range(1, 61):
					var age := float(phases[phase]) * frame / 60.0
					var pose := Motion.carry(kind, phase, age, side, 0.0)
					expect(pose.is_finite() and pose.origin.distance_to(previous.origin) < 0.08
						and absf(pose.basis.determinant() - 1.0) < 0.001, "continuous carry pose")
					Motion.move_pistol_parts(item, phase, age, side, 0.0, 3, kind, 999.0)
					expect(rotor.transform.is_finite(), "finite auxiliary motion")
					previous = pose
				if phase != P.HOLSTER:
					expect(previous.origin.distance_to(ready.origin) < 0.001, "return to resting grip")
			Motion.move_pistol_parts(item, P.READY, 1.0, side, 0.0, 3, kind, Catalog.fire_interval(kind) * 0.22)
			expect(not rotor.transform.is_equal_approx(idle), "pulse animates")
			Motion.move_pistol_parts(item, P.RELOAD, Catalog.reload_duration(kind) * 0.56, side, 0.0, 3, kind)
			Motion.move_pistol_parts(item, P.READY, 1.0, side, 0.0, 3, kind)
			expect(rotor.transform.is_equal_approx(idle) and not item.get_node("LooseMagazine").visible,
				"interrupting reload restores authored rest")
		item.free()


func _dummy(at: Vector3, peer: int) -> Dictionary:
	var frame: Array[Transform3D] = [Transform3D(Basis.IDENTITY, at - Vector3(Rig.PADDING[0]))]
	return {"peer": peer, "frame": frame, "mask": 0}


func _visibility() -> void:
	var world := Node3D.new()
	root.add_child(world)
	await physics_frame
	var space := world.get_world_3d().direct_space_state
	var eye := Vector3.ZERO
	var tip := Vector3(0.19, -0.07, -0.53)
	var ahead := Vector3.FORWARD
	var targets: Array[Dictionary] = []
	for z in [2.4, 33.0, 70.0]:
		targets.assign([_dummy(Vector3(0.21495, 0, -z), 2)])
		var edge := Trace.trace(space, targets, eye, tip, ahead * 2.0, Trace.HELIX)
		expect(edge.hit.get("peer", -1) == 2, "visible narrow avatar edge at %s" % z)
		targets.assign([_dummy(Vector3(0.2151, 0, -z), 2)])
		expect(Trace._nearest(targets, eye, ahead, 75.0).is_empty(), "adjacent miss at %s" % z)
	targets.assign([_dummy(ahead * 4.0, 4), _dummy(ahead * 0.37, 3)])
	var close := Trace.trace(space, targets, eye, tip, ahead, Trace.WISP)
	expect(close.hit.get("peer", -1) == 3 and close.direction.dot(ahead) > 0.999, "nearest, never backwards")
	var skipped := Trace.trace(space, targets, eye, tip, Vector3.ZERO, Trace.HELIX)
	expect(skipped.hit.is_empty() and skipped.end == eye, "invalid view cannot score")
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(3.0, 2.0, 0.04)
	wall.add_child(shape)
	wall.position.z = -0.18
	world.add_child(wall)
	await physics_frame
	await physics_frame
	var blocked := Trace.trace(space, targets, eye, tip, ahead, Trace.WISP)
	expect(blocked.hit.is_empty() and not blocked.surface.is_empty(), "contact behind near wall")
	wall.position.z = -2.0
	targets.assign([_dummy(ahead * 4.0, 4)])
	await physics_frame
	await physics_frame
	blocked = Trace.trace(space, targets, eye, tip, ahead, Trace.HELIX)
	expect(blocked.hit.is_empty() and not blocked.surface.is_empty(), "wall in front of avatar")
	world.queue_free()
	await process_frame


func _capsule() -> CapsuleShape3D:
	var capsule := CapsuleShape3D.new()
	capsule.radius = Player.CAPSULE_RADIUS
	capsule.height = Player.STANDING_HEIGHT
	return capsule


func _ground_component(arena: Node3D, map_id: String) -> Dictionary:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _capsule()
	query.collision_mask = 1
	var space := arena.get_world_3d().direct_space_state
	var cells := {}
	var bounds := Vector2i(36, 30)
	for seat in 8:
		var spawn: Vector3 = arena.spawn_transform(seat).origin
		bounds = bounds.max(Vector2i(ceili(absf(spawn.x) / STEP) + 4, ceili(absf(spawn.z) / STEP) + 4))
	for i in range(-bounds.x, bounds.x + 1):
		for j in range(-bounds.y, bounds.y + 1):
			var at := Vector3(i * STEP, 0, j * STEP)
			query.transform = Transform3D(Basis.IDENTITY, at + Vector3.UP * (Player.STANDING_HEIGHT * 0.5 + 0.04))
			if not space.intersect_shape(query, 1).is_empty():
				continue
			if not space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.09, at - Vector3.UP * 0.1, 1)).is_empty():
				cells[Vector2i(i, j)] = true
	var origin: Vector3 = arena.spawn_transform(0).origin
	var start := Vector2i(roundi(origin.x / STEP), roundi(origin.z / STEP))
	var reached := {start: true}
	var queue: Array[Vector2i] = [start]
	var cursor := 0
	while cursor < queue.size():
		var current := queue[cursor]
		cursor += 1
		for step: Vector2i in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.UP, Vector2i.DOWN]:
			var point := current + step
			if cells.has(point) and not reached.has(point):
				queue.append(point)
				reached[point] = true
	for seat in range(8):
		var at: Vector3 = arena.spawn_transform(seat).origin
		if at.y > 1.0:
			continue
		var cell := Vector2i(roundi(at.x / STEP), roundi(at.z / STEP))
		expect(cells.has(cell) and reached.has(cell), "%s seat %d has a standing route" % [map_id, seat])
	print("CONNECTED ", map_id, " ground cells: ", reached.size())
	return reached


func _relay_sites(arena: Node3D, map_id: String, reached: Dictionary) -> void:
	var space := arena.get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	var volume := CylinderShape3D.new()
	volume.radius = RelayRules.RADIUS
	volume.height = Player.STANDING_HEIGHT
	query.shape = volume
	query.collision_mask = 1
	var sites: Array = RelayRules.PADS.get(map_id, [])
	expect(sites.size() == 6, "%s has six capture pads" % map_id)
	for at: Vector3 in sites:
		var label := "%s %s" % [map_id, at]
		query.transform = Transform3D(Basis.IDENTITY, at + Vector3.UP * (0.04 + volume.height * 0.5))
		expect(space.intersect_shape(query, 1).is_empty(), label + " standing clearance")
		if is_zero_approx(at.y):
			expect(reached.has(Vector2i(roundi(at.x / STEP), roundi(at.z / STEP))), label + " connects to spawns")
		else:
			expect(map_id == "zenith" and is_equal_approx(at.y, 2.8) and is_zero_approx(at.z),
				label + " on bridge checked by both ramp traversals")
		for index in 16:
			var edge := at + Vector3.RIGHT.rotated(Vector3.UP, TAU * index / 16.0) * RelayRules.RADIUS
			var ground := space.intersect_ray(PhysicsRayQueryParameters3D.create(edge + Vector3.UP * 0.12, edge - Vector3.UP * 0.12, 1))
			expect(not ground.is_empty() and ground.normal.y > 0.97, label + " supported edge %d" % index)
		for index in 8:
			expect(at.distance_to(arena.spawn_transform(index).origin) > 3.0, label + " away from %d" % index)


func _climb(arena: Node3D, side: int) -> void:
	var walker := CharacterBody3D.new()
	var collider := CollisionShape3D.new()
	collider.shape = _capsule()
	collider.position.y = Player.STANDING_HEIGHT * 0.5
	walker.add_child(collider)
	walker.position = Vector3(side * 12.6, 0.01, 0)
	walker.floor_snap_length = 0.20
	arena.add_child(walker)
	await physics_frame
	for i in range(100):
		walker.velocity = Vector3(-side * 6.3, -1.0, 0)
		walker.move_and_slide()
		await physics_frame
	expect(walker.position.y > 2.75 and absf(walker.position.x) < 4.8, "walk onto bridge from side %s" % side)
	walker.queue_free()
