extends SceneTree
## Two live game instances. File flags synchronize the fixture only; poses,
## gear, charges and movement must travel over the regular room connection.
const Main := preload("res://game/session/main.tscn")
const Prewarm := preload("res://game/session/effect_prewarm.gd")
const Catalog := preload("res://game/items/item_catalog.gd")
const Charge := preload("res://game/arena/arena_charge.gd")
const Pilot := preload("res://game/player/player.gd")
var folder := OS.get_environment("COSMATO_FIXTURE")
var host := OS.get_cmdline_user_args().has("--host")
var role := "host" if host else "guest"
var errors := 0


func _initialize() -> void:
	run.call_deferred()


func expect(cond: bool, label: String) -> void:
	if not cond:
		errors += 1
		printerr("ORBIT_ROOM_FAILED ", role, ": ", label)


func until(predicate: Callable, frames := 450) -> bool:
	for i in frames:
		if predicate.call():
			return true
		await physics_frame
	return false


func meet(stage: String) -> void:
	var flag := FileAccess.open(folder.path_join(stage + role), FileAccess.WRITE)
	flag.store_string("1")
	flag.close()
	var partner := "guest" if host else "host"
	expect(await until(func() -> bool: return FileAccess.file_exists(folder.path_join(stage + partner))), stage)


func toss(game: Node) -> void:
	for down in [true, false]:
		var event := InputEventAction.new()
		event.action = "quick_throw"
		event.pressed = down
		game._unhandled_input(event)


func run() -> void:
	var game := Main.instantiate()
	root.add_child(game)
	await process_frame
	Prewarm.done = true
	var preset := {"primary": Catalog.Kind.RIFLE if host else Catalog.Kind.HELIX,
		"optics": Catalog.DOT_BITS, "charge": Charge.Effect.VORTEX if host else Charge.Effect.LIFT}
	game.ui.set_loadout(preset)
	if host:
		game._host_room(0, "rift", 2)
	else:
		game._connect_to_room("127.0.0.1", 0)
	if not await until(func() -> bool: return game.local_player != null):
		printerr("ORBIT_ROOM_FAILED join")
		quit(1)
		return
	print("ORBIT_", role.to_upper(), "_READY")
	await meet("join")
	var local: Pilot = game.local_player
	var remote: Pilot
	if not await until(func() -> bool: return game.players.get_child_count() == 2):
		printerr("ORBIT_ROOM_FAILED roster")
		quit(1)
		return
	for p: Pilot in game.players.get_children():
		if p != local:
			remote = p
	local.global_position = Vector3(3 if host else -5, 0.035, -1 if host else 4)
	local.velocity = Vector3.ZERO
	expect(await until(func() -> bool:
		return local.net_grounded and remote.net_grounded and local.held_phase == Catalog.Phase.READY \
			and remote.held_optic == 1 and remote.pose.held_visual != null \
			and remote.pose.held_visual.has_node("Collimator")), "both rigs equipped over ENet")
	await meet("kit")
	var axis := "lean_left" if host else "lean_right"
	Input.action_press(axis)
	expect(await until(func() -> bool:
		return (remote.lean_axis > 0.80 if host else remote.lean_axis < -0.80) \
			and absf(remote.pose.lean_axis) > 0.75), "replicated lean and rig")
	await meet("bank")
	Input.action_release(axis)
	Input.action_press("sprint")
	Input.action_press("move_forward")
	for tick in 5:
		await physics_frame
	Input.action_press("crouch")
	expect(await until(func() -> bool:
		return remote.slide_weight > 0.65 and remote.net_crouched and remote.pose.slide_weight > 0.50, 80),
		"slide and lowered pose on observer")
	await meet("slide")
	for action in ["sprint", "move_forward", "crouch"]:
		Input.action_release(action)
	await create_timer(0.85).timeout
	var center := Vector3(3, 0.02, -1)
	local.global_position = center + Vector3.RIGHT * (0.95 if host else -0.95)
	local.velocity = Vector3.ZERO
	local.look_pitch = -0.77
	await meet("position")
	await create_timer(0.35).timeout
	toss(game)
	expect(await until(func() -> bool:
		var types := []
		for item in game.arena.charges.get_children():
			if item is Charge:
				types.append(item.effect)
		return Charge.Effect.VORTEX in types and Charge.Effect.LIFT in types, 125), "both utility tosses replicated")
	for entry in game.arena.charges.get_children():
		if entry is Charge:
			print("UDP_CHARGE ", role, " ", entry.effect, " ", entry.owner_id)
	await meet("toss")
	expect(await until(func() -> bool: return game.arena.charges.get_child_count() == 0, 245), "utility items expire")
	local.global_position = center + Vector3.RIGHT * (0.95 if host else -0.95)
	local.velocity = Vector3.ZERO
	await meet("vortex")
	await create_timer(0.25).timeout
	if host:
		game.arena._emit_orb(center + Vector3.UP * 0.25, Charge.Effect.VORTEX)
	expect(await until(func() -> bool: return local.blast_drift.x < -1.0 if host else local.blast_drift.x > 1.0, 65),
		"vortex attracts each peer")
	await meet("boost")
	if host:
		game.arena._emit_orb(center + Vector3.UP * 0.25, Charge.Effect.LIFT)
	expect(await until(func() -> bool: return local.velocity.y > 4.0, 65), "each peer receives lift")
	expect(game.arena.score == PackedInt32Array([0, 0]) and local.arena_life == 0, "mobility has no score or defeat")
	await meet("done")
	game._leave_room()
	await process_frame
	game.queue_free()
	await create_timer(.14).timeout  # Let the audio mixer release the last playbacks.
	await process_frame
	await process_frame
	if not errors:
		print("COSMATO_ORBIT_ROOM_OK ", role)
	quit(1 if errors else 0)
