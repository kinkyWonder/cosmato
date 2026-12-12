extends SceneTree
## Two live game instances. File flags synchronize the fixture only; poses,
## gear, charges and movement must travel over the regular room connection.
const Main := preload("res://game/session/main.tscn")
const Prewarm := preload("res://game/session/effect_prewarm.gd")
const Catalog := preload("res://game/items/item_catalog.gd")
const Charge := preload("res://game/arena/arena_charge.gd")
const Pattern := preload("res://game/arena/charge_pattern.gd")
const Limbs := preload("res://game/player/pilot_limbs.gd")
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
		printerr("PATTERN_ROOM_FAILED ", role, ": ", label)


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


func pattern(arena: Node, kind: int) -> Pattern:
	for child in arena.effects.get_children():
		if child is Pattern and child.effect == kind and not child.is_queued_for_deletion():
			return child
	return null


func run() -> void:
	var game := Main.instantiate()
	root.add_child(game)
	await process_frame
	Prewarm.done = true
	var ui = game.ui
	var choice := Charge.Effect.ECHO if host else Charge.Effect.BLOOM
	ui.deck.tabs[1].pressed.emit()
	ui.deck.kit_summary[2].pressed.emit()
	for button in ui.deck.loadout_buttons:
		if button.get_meta("loadout_key") == "charge" and button.get_meta("loadout_option") == choice:
			button.pressed.emit()
	expect(ui.selected_loadout.charge == choice, "selected from locker")
	ui.deck.tabs[0].pressed.emit()
	if host:
		ui.host_button.pressed.emit()
		ui._select_host_map("rift")
		ui.host_capacity.text = "2"
		ui.host_capacity.text_changed.emit("2")
		ui.host_confirm.pressed.emit()
	else:
		ui.direct_requested.emit("127.0.0.1", 0)
	if not await until(func() -> bool: return game.local_player != null):
		printerr("PATTERN_ROOM_FAILED room unavailable")
		quit(1)
		return
	print("PATTERN_", role.to_upper(), "_READY")
	await meet("join")
	var local: Pilot = game.local_player
	var host_steps := PackedVector3Array()
	game.arena.audible_decoy.connect(func(at: Vector3, radius: float, source: int):
		expect(host and radius == 16.0 and source == 1, "only the host supplies AI sounds")
		host_steps.append(at))
	var center := Vector3(3, .025, -1)
	local.global_position = center + Vector3.RIGHT * (1 if host else -1)
	local.look_pitch = -1.05
	local.velocity = Vector3.ZERO
	expect(await until(func() -> bool:
		return local.net_grounded and local.input_enabled and local.held_phase == Catalog.Phase.READY), "ready")
	await meet("start")
	toss(game)
	expect(await until(func() -> bool:
		var types := []
		for item in game.arena.charges.get_children():
			if item is Charge:
				types.append(item.effect)
		return Charge.Effect.ECHO in types and Charge.Effect.BLOOM in types, 125), "both utility items replicated")
	expect(await until(func() -> bool:
		return pattern(game.arena, Charge.Effect.ECHO) and pattern(game.arena, Charge.Effect.BLOOM), 240),
		"both physical results replicate")
	var echo := pattern(game.arena, Charge.Effect.ECHO)
	var field := pattern(game.arena, Charge.Effect.BLOOM)
	if not echo or not field:
		quit(1)
		return
	expect(echo.points.size() == Pattern.STEPS and echo.points[0].distance_to(echo.points[4]) > .1, "moving decoy")
	for i in range(1, echo.points.size()):
		expect(echo.points[i].distance_to(echo.points[i - 1]) <= 1.1, "steps are continuous")
	var shared := folder.path_join("path")
	if host:
		var output := FileAccess.open(shared, FileAccess.WRITE)
		output.store_var(echo.points)
		output.close()
	await meet("wave")
	expect(FileAccess.open(shared, FileAccess.READ).get_var() == echo.points, "same path across peers")
	expect(local.active_bleed_rate() == 0.0 and local.limb_mask == 0, "no damage from utility items")
	# Place the host in the guest's circle. A non-ally must also be
	# eligible, but only after remaining inside the visible field.
	if host:
		local.global_position = field.global_position
		local.velocity = Vector3.ZERO
		await create_timer(.2).timeout
		var mark := {"id": 101, "part": Limbs.Part.PELVIS, "result": -1, "entry": Vector3.ZERO,
			"inner": Vector3.FORWARD, "world": local.global_position + Vector3.UP}
		game.arena.receive_fragments.rpc(1, local.arena_life, mark.world, [mark])
	var holder: Pilot = game.players.get_node("1")
	expect(await until(func() -> bool: return holder.active_bleed_rate() > 0.0, 60), "wound replicated")
	await create_timer(.7).timeout
	expect(holder.active_bleed_rate() > 0, "not instant")
	expect(await until(func() -> bool: return holder.active_bleed_rate() == 0.0, 135), "field seals wound")
	expect(await until(func() -> bool:
		return pattern(game.arena, Charge.Effect.ECHO) == null and pattern(game.arena, Charge.Effect.BLOOM) == null, 300), "results expire without residue")
	if host:
		expect(host_steps.size() == Pattern.STEPS, "one AI event per step")
	expect(game.arena.score == PackedInt32Array([0, 0]) and local.arena_life == 0, "no scoring side effect")
	await meet("done")
	game._leave_room()
	await process_frame
	game.queue_free()
	await create_timer(.14).timeout
	if not errors:
		print("COSMATO_PATTERN_ROOM_OK ", role)
	quit(1 if errors else 0)
