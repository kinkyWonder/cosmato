extends SceneTree

const Room := preload("res://game/arena/room.gd")
const Wave := preload("res://game/arena/blast_wave.gd")
const Models := preload("res://game/player/models.gd")
const Pose := preload("res://game/player/pilot_pose.gd")
const Effects := preload("res://game/arena/arena_fx.gd")

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func expect(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func ray_hits(space: PhysicsDirectSpaceState3D, source: Vector3, destination: Vector3) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(source, destination, 1)
	return not space.intersect_ray(ray).is_empty()


func results(space: PhysicsDirectSpaceState3D, origin: Vector3, frame: Array[Transform3D],
		seed_value: int) -> Array[Dictionary]:
	var random := RandomNumberGenerator.new()
	random.seed = seed_value
	return Wave.fragment_contacts(space, origin, 2, frame, 0, random)


func run() -> void:
	var room := Room.new()
	var camera := Camera3D.new()
	camera.name = "MenuCamera"
	room.add_child(camera)
	root.add_child(room)
	room.generate_cover()
	expect(room.cover_states.size() == 6, "six internal sections are generated")
	for id in range(room.cover_states.size()):
		var point := room.cover_layout[id * 2]
		expect(point.z < Room.SPAWNS[0].z - 1.0, "spawn lane is clear")

	var layout := PackedVector3Array([
		Vector3(0, 1.2, 0), Vector3(3.0, 2.4, 0.30),
		Vector3(3, 1.1, 0), Vector3(1.0, 2.2, 0.30),
	])
	room.set_cover(layout)
	var model := Models.build(0)
	model.position = Vector3(0, 0.035, 1.75)
	root.add_child(model)
	var pose := Pose.new(model, 0.0)
	var frame := pose.frame()
	var origin := Vector3(0, 0.42, -1.7)
	var destination := Vector3(0, 0.42, 1.5)
	await physics_frame
	await physics_frame
	var space := root.world_3d.direct_space_state
	expect(ray_hits(space, origin, destination), "intact cover obstructs the passage")
	var flight_paths := Wave.fragment_flecks(space, origin, 2201)
	var unblocked_paths := Wave.fragment_flecks(null, origin, 2201)
	expect(flight_paths == Wave.fragment_flecks(space, origin, 2201),
		"decorative endpoints are stable for all peers")
	expect(flight_paths.size() <= Wave.FRAGMENT_FLECKS and flight_paths.size() > 0
		and flight_paths != unblocked_paths, "a bounded set of visible flecks is clipped by arena cover")
	for point: Vector3 in flight_paths:
		expect(not ray_hits(space, origin, point) and origin.distance_to(point) <= Wave.FRAGMENT_REACH + 0.01,
			"no cosmetic fleck ends beyond the first wall or its maximum reach")
	Effects.fragment_flecks(room, origin, flight_paths)
	var flecks := room.get_node_or_null("FragmentFlecks") as MultiMeshInstance3D
	expect(flecks != null and flecks.multimesh.instance_count == flight_paths.size(),
		"visible flecks use a single bounded mesh batch")
	for seed_value in range(24):
		expect(results(space, origin, frame, seed_value).is_empty(), "intact cover shields fragment samples")

	var first := room.cover_blast_changes(space, origin)
	expect(first == [Vector2i(0, Room.CoverState.CRACKED)], "only exposed breakable cover cracks")
	for change in first:
		room.apply_cover_change(change.x, change.y)
	await physics_frame
	await physics_frame
	expect(ray_hits(space, origin, destination), "cracked cover still has collision")
	expect(room.active_cover_layout() == layout, "cracked cover still reflects waves")
	for seed_value in range(24):
		expect(results(space, origin, frame, seed_value).is_empty(), "cracked cover still blocks fragments")

	var second := room.cover_blast_changes(space, origin)
	expect(second == [Vector2i(0, Room.CoverState.BREACHED)], "second eligible blast creates a breach")
	expect(ray_hits(space, origin, destination), "querying the impending breach does not move the collider")
	for change in second:
		room.apply_cover_change(change.x, change.y)
	room.apply_cover_change(0, Room.CoverState.CRACKED)
	room.apply_cover_change(1, Room.CoverState.BREACHED)
	await physics_frame
	await physics_frame
	expect(not ray_hits(space, origin, destination), "breached geometry no longer blocks passages")
	expect(room.active_cover_layout().size() == 2, "breached section no longer reflects shock")
	expect(room.cover_states == PackedByteArray([2, 0]), "late old events and solid cover changes are ignored")
	expect(room.cover_blast_changes(space, origin).is_empty(), "a breach cannot repeat")

	var signatures := {}
	var nonempty := 0
	for seed_value in range(24):
		var first_result := results(space, origin, frame, seed_value)
		expect(first_result == results(space, origin, frame, seed_value), "same seed repeats, including hit positions")
		expect(first_result.size() <= Wave.FRAGMENT_HITS, "fragment traces respect the visual and damage budget")
		if not first_result.is_empty():
			nonempty += 1
		var signatures_for_seed := PackedInt32Array()
		for hit in first_result:
			signatures_for_seed.append(int(hit.part))
		signatures[str(signatures_for_seed)] = true
	expect(nonempty > 0 and signatures.size() > 1, "unobstructed inputs give different outcomes by seed")

	model.position = Vector3(10.2, 0.035, origin.z)
	var distant_frame := pose.frame()
	var distant_hits := 0
	for seed_value in range(24):
		distant_hits += results(space, origin, distant_frame, seed_value).size()
	expect(distant_hits > 0, "an exposed pilot beyond the old reach receives seeded game fragment hits")
	model.position = Vector3(Wave.FRAGMENT_REACH + 1.0, 0.035, origin.z)
	expect(results(null, origin, pose.frame(), 2).is_empty(), "the extended gameplay reach still has a hard end")
	expect(is_equal_approx(Wave.charge_radius(true), Wave.RADIUS)
		and is_zero_approx(Wave.strength_at(Wave.RADIUS + 0.6, Wave.charge_radius(true)))
		and Wave.strength_at(Wave.RADIUS + 0.6, Wave.charge_radius(false)) > 0.0,
		"only the fragmentation preset gets the wider wave")
	expect(Wave.fragment_flight_time(Wave.FRAGMENT_REACH) < 0.11, "longer visual travel still beats the previous fixed flight time")
	await create_timer(0.25).timeout
	expect(room.get_node_or_null("FragmentFlecks") == null, "flecks clean up after the short effect lifetime")

	var snapshot := room.cover_states.duplicate()
	room.set_cover(layout, snapshot)
	await physics_frame
	await physics_frame
	expect(room.cover_states == snapshot and not ray_hits(space, origin, destination),
		"late-join snapshot restores both geometry and state")
	if failures == 0:
		print("ROOMLINK_COVER_CHECKS_OK")
	quit(0 if failures == 0 else 1)
