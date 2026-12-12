extends SceneTree

const Maps := preload("res://game/maps/map_catalog.gd")
const Wave := preload("res://game/arena/blast_wave.gd")
const Feedback := preload("res://game/arena/blast_feedback.gd")
const Game := preload("res://game/session/main.tscn")
const Limbs := preload("res://game/player/pilot_limbs.gd")
const Damage := preload("res://game/player/pilot_damage.gd")
const Player := preload("res://game/player/player.gd")

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func expect(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		printerr("CHECK FAILED: ", label)


func run() -> void:
	expect(Wave.cover_shock_damage(1.0, 0.0) > 0.28, "nearby full shadow still transmits a little game shock")
	expect(Wave.cover_shock_damage(2.0, 0.0) < Wave.cover_shock_damage(1.0, 0.0), "shadow shock falls with distance")
	expect(is_zero_approx(Wave.cover_shock_damage(3.0, 0.0)), "distant cover blocks residual damage")
	expect(is_zero_approx(Wave.cover_shock_damage(1.0, 1.0)), "open-space damage is not counted twice")
	var local := Feedback.new()
	root.add_child(local)
	local.begin_head_impact()
	expect(local.overlay.visible and local.impairment >= 0.40 and local.whiteout == 0.0,
		"head wounds cause noticeable blur without a full-screen flash")
	local.begin_head_impact()
	expect(local.pulses.size() == 1, "successive wounds refresh rather than stack blur")
	local.advance(3.4)
	expect(not local.overlay.visible, "head concussion clears after its short effect")
	local.queue_free()
	for id: String in Maps.PATHS:
		var arena := Maps.instantiate(id)
		expect(arena != null, "match map loaded " + id)
		if not arena:
			continue
		root.add_child(arena)
		await physics_frame
		await physics_frame
		var breakables: Node3D = arena.breakables
		expect(breakables.states.size() > 0 and breakables.states.size() <= 16, id + " has bounded props")
		var hittable := false
		for i in range(breakables.states.size()):
			var center: Vector3 = breakables.layout[i * 2]
			var hull: Vector3 = breakables.layout[i * 2 + 1]
			var space := arena.get_world_3d().direct_space_state
			var index := i
			for from_side: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]:
				var aim_at := center + from_side * (hull.length() * 0.5 + 0.34)
				var changes: Array[Vector2i] = arena.cover_blast_changes(space, aim_at)
				if not Vector2i(index, 2) in changes:
					continue
				expect(breakables.states[index] == 0, "probe does not mutate live cover")
				var snapshot: PackedByteArray = arena.cover_states.duplicate()
				snapshot[index] = 2
				arena.set_cover(arena.cover_layout, snapshot)
				await physics_frame
				await physics_frame
				var prop: Node3D = breakables.props[index]
				var solid: StaticBody3D = breakables.solids[index]
				expect(not prop.visible and solid.collision_layer == 0 and arena.cover_states[index] == 2,
					"late-join snapshot hides graphics and collision together")
				expect(not Vector2i(index, 2) in arena.cover_blast_changes(space, aim_at), "prop does not break twice")
				hittable = true
				break
			if hittable: break
		expect(hittable, "a close event reaches at least one live prop in " + id)
		arena.queue_free()
		await physics_frame
	await exercise_host()
	# Audio playback is released by the mixer, not synchronously with queue_free.
	await create_timer(0.26).timeout
	print("COSMATO_MATCH_BLAST_OK" if failures == 0 else "COSMATO_MATCH_BLAST_FAILED")
	quit(0 if failures == 0 else 1)



func exercise_host() -> void:
	var game := Game.instantiate()
	root.add_child(game)
	await process_frame
	game.discovery.stop()
	game.multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	var arena: Node = game.arena
	var pilot: Player = game._make_player({"peer_id": 1, "slot": 0, "color_id": 0})
	pilot.position = Vector3(0.82, 0.03, 4)
	game.players.add_child(pilot)
	arena.track_spawn(pilot)
	arena.spawn_guards.clear()
	var wall := StaticBody3D.new()
	wall.position = Vector3(0, 1.10, 4)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.18, 2.2, 2.8)
	shape.shape = box
	wall.add_child(shape)
	game.room.add_child(wall)
	await physics_frame
	await physics_frame
	var blast := Vector3(-0.74, 0.33, 4)
	var blocked := Damage.blast_parts(arena.get_world_3d().direct_space_state,
		blast + Vector3.UP * 0.07, pilot.pose.frame(), pilot.limb_mask)
	expect(not blocked.is_empty() and blocked.all(func(entry: Dictionary) -> bool: return is_zero_approx(float(entry.exposure))), "a real intact wall blocks direct samples in the host fixture")
	var spec := {"pose": Transform3D(Basis.IDENTITY, blast), "motion": Vector3.ZERO, "clear": true}
	expect(arena.release_charge(1, spec, 0.0, false), "host spawns the normal match charge")
	arena._detonate(arena.active_charges[1])
	var book: Damage = arena._book(1, pilot)
	expect(book.severity(Limbs.Part.TORSO) > 0.05 and not pilot.critical,
		"close full shadow leaves modest injury without becoming an instant kill")
	expect(pilot.punctures.entries.is_empty(), "intact wall still stops fragments")
	arena.point_damage(1, pilot.arena_life, {"id": 517, "part": Limbs.Part.HEAD,
		"entry": Vector3.ZERO, "inner": Vector3.FORWARD, "result": -1}, Vector3.ZERO)
	expect(pilot.blast_feedback.overlay.visible and pilot.blast_feedback.pulses.any(
		func(pulse: Dictionary) -> bool: return bool(pulse.get("head_impact", false))),
		"authoritative head-impact report creates local concussion")
	await process_frame
	game._leave_room()
	game.queue_free()
	await process_frame
	await process_frame
