extends SceneTree
## The host uses the real setup dialog. The other process uses LAN or direct IP.
## Only local pilot positions are scripted; all scoring and replication run live.
const Main := preload("res://game/session/main.tscn")
const Prewarm := preload("res://game/session/effect_prewarm.gd")
const Controls := preload("res://game/ui/room_controls.gd")
const Rules := preload("res://game/arena/relay_rules.gd")
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func expect(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		printerr("RELAY_ROOM_FAILED ", label)


func until(predicate: Callable, frames := 720) -> bool:
	for i in frames:
		if predicate.call():
			return true
		await physics_frame
	return false


func move_to(pilot: CharacterBody3D, at: Vector3) -> void:
	pilot.global_position = at + Vector3.UP * 0.035
	pilot.velocity = Vector3.ZERO


func run() -> void:
	var args := OS.get_cmdline_user_args()
	var host := args.has("--host")
	var touch := args.has("--touch-preview")
	var duel := args.has("--duel")
	var mode := 3 if duel else 2
	var tag := "rift" if touch else "zenith"
	var game := Main.instantiate()
	root.add_child(game)
	await process_frame
	Prewarm.done = true
	var ui = game.ui
	expect(Controls.touch_active == touch, "selected layout")
	expect(ui.deck.is_visible_in_tree() and ui.deck.stage.can_process(), "hangar visible")
	if host:
		ui.host_button.pressed.emit()
		for index in ui.host_map.item_count:
			if ui.host_map.get_item_metadata(index) == tag:
				ui.host_map.select(index)
				ui.host_map.item_selected.emit(index)
				break
		ui.host_mode.select(mode)
		ui.host_mode.item_selected.emit(mode)
		expect(ui.host_capacity.disabled == duel and ui.host_team_hint.visible, "relay setup hints")
		ui.host_capacity.select(0)
		ui.host_confirm.pressed.emit()
		if not await until(func() -> bool: return game.local_player != null):
			expect(false, "host enters room")
			quit(1)
			return
		expect(game.arena.relay.rules != null and game.arena.relay.rules.waiting, "host waits")
		print("RELAY_HOST_READY")
	elif touch:
		if not await until(func() -> bool: return not game.discovery.rooms.is_empty()):
			expect(false, "LAN discovery")
			quit(1)
			return
		var info: Dictionary = game.discovery.rooms.values().front()
		expect(info.relay_mode and not info.team_mode and info.duel_mode == duel and info.map_id == tag, "Relay LAN metadata")
		ui.deck.row_buttons[info.id].pressed.emit()
	else:
		ui.direct_address.text = "127.0.0.1"
		ui.direct_requested.emit("127.0.0.1", 0)
	if not await until(func() -> bool: return game.local_player != null and game.players.get_child_count() == 2):
		expect(false, "host and guest both present")
		quit(1)
		return
	if not host:
		print("RELAY_GUEST_READY")
	if not game.room_rules.relay_mode or game.room_rules.team_mode or game.map_id != tag or game.room_rules.duel_mode != duel:
		expect(false, "relay metadata handshake")
		quit(1)
		return
	var state: Rules = game.arena.relay.rules
	expect(await until(func() -> bool: return not state.waiting and game.relay_hud.is_visible_in_tree()), "HUD active")
	expect(game.arena.relay.visible and state.center() == game.arena.relay.position, "ring location")
	if duel:
		expect(game.max_players == 2 and state.target == 7, "duel: two players only")
		# Each peer owns its own pilot. The host scores twice, then the
		# guest catches up and wins; both see the rematch and a clean HUD.
		for event: Array in [[0, 1], [0, 2], [1, 2], [1, 3], [1, 4], [1, 5], [1, 6], [1, 7]]:
			var seat := int(event[0])
			var mark := int(event[1])
			var previous := state.slot
			move_to(game.local_player, state.center() if (seat == 0) == host else game.local_player.arena_spawn_at)
			# Reliable scoreboard and ordered game-state packets can arrive on
			# different frames. Wait for both before stepping to the next ring.
			if not await until(func() -> bool:
					return game.arena.score[seat] == mark and (state.winner == seat or state.slot != previous), 240):
				printerr("RELAY_ROOM_FAILED duel: ", event, game.arena.score, " ", state.snapshot(), " ", game.local_player.global_position)
				quit(1)
				return
		expect(state.winner == 1 and not game.arena.relay.visible, "winner on both peers")
		expect(await until(func() -> bool: return state.winner == -1 and game.arena.score[1] == 0, 450), "duel rematch")
		expect(game.arena.score[0] == 0 and state.bonus == -1, "no inherited points or comeback")
		print("DUEL_OK ", tag, " 2:7 + rematch")
	else:
		if host:
			move_to(game.local_player, state.center())
		if not await until(func() -> bool: return game.arena.score[0] == 4 and state.slot == 1 and state.bonus == 0):
			printerr("RELAY_ROOM_FAILED first pad: ", game.arena.score, " ", state.snapshot())
			quit(1)
			return
		if host:
			move_to(game.local_player, state.center())
		expect(await until(func() -> bool: return game.arena.score[0] == 6 and state.bonus == -1, 200), "double transfer")
		if host:
			move_to(game.local_player, game.local_player.arena_spawn_at)
		else:
			move_to(game.local_player, state.center())
		expect(await until(func() -> bool: return game.arena.score[1] == 1 and state.owner == 1, 210), "guest captures")
		expect(game.arena.score[0] == 6 and state.slot == 1, "same 6:1 scoreboard")
	print("RELAY_SCORE ", tag, " ", game.arena.score, " pad=", state.slot)
	if host:
		expect(await until(func() -> bool: return game.players.get_child_count() == 1 and state.waiting, 300),
			"guest leave pauses relay")
		expect(game.arena.score[1] == 0 and state.bonus < 0, "seat cleared on disconnect")
	else:
		await create_timer(0.35).timeout
	game._leave_room()
	await process_frame
	await process_frame
	expect(ui.deck.is_visible_in_tree() and not game.arena.relay.visible, "back to hangar")
	if host:
		ui.host_button.pressed.emit()
		expect(ui.host_mode.get_selected_id() == mode, "relay default persists")
		ui.host_mode.select(0)
		ui.host_mode.item_selected.emit(0)
		ui.host_confirm.pressed.emit()
		await process_frame
		expect(game.local_player != null and not game.room_rules.relay_mode and not game.relay_hud.visible,
			"FFA has no leftover relay HUD")
		expect(game.arena.relay.rules == null and game.arena.score[0] == 0, "FFA starts fresh")
		# Let the new room's spawn/UI callbacks and click sound settle before
		# this test ends the SceneTree rather than returning to the main loop.
		await create_timer(0.45).timeout
		game._leave_room()
	await create_timer(0.32).timeout
	game.queue_free()
	await process_frame
	await process_frame
	if not failures:
		print("COSMATO_RELAY_ROOM_OK ", "host" if host else "guest", " ", tag)
	quit(1 if failures else 0)
