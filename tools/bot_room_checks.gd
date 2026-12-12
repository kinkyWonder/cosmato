extends SceneTree
## The host uses the real setup dialog. The other process uses LAN or direct IP.
## No artificial pilot transforms. Both peers must see actual bot movement.
const Main := preload("res://game/session/main.tscn")
const Prewarm := preload("res://game/session/effect_prewarm.gd")
const Controls := preload("res://game/ui/room_controls.gd")
const Director := preload("res://game/bots/bot_director.gd")
const Player := preload("res://game/player/player.gd")
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func expect(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		printerr("BOT_ROOM_FAILED ", label)


func until(predicate: Callable, frames := 720) -> bool:
	for i in frames:
		if predicate.call():
			return true
		await physics_frame
	return false


func run() -> void:
	var args := OS.get_cmdline_user_args()
	var host := args.has("--host")
	var touch := args.has("--touch-preview")
	var tag := "lagoon" if touch else "parcel"
	var game := Main.instantiate()
	root.add_child(game)
	await process_frame
	Prewarm.done = true
	var ui = game.ui
	expect(Controls.touch_active == touch, "selected layout")
	if host:
		ui.deck.practice.pressed.emit()
		expect(ui.host_capacity.text == "4" and ui.host_bot_count.get_selected_id() == 3, "prefill")
		ui._select_host_map(tag)
		ui.host_mode.select(2 if touch else 1)
		ui.host_mode.item_selected.emit(ui.host_mode.selected)
		ui.host_bot_count.select(2)
		ui.host_bot_count.item_selected.emit(2)
		ui.host_bot_skill.select(1 if touch else 2)
		ui.host_confirm.pressed.emit()
		expect(game.bots.brains.size() == 2 and game.players.get_child_count() == 3, "host AI")
		expect(game.discovery.player_count == 3, "occupied slots")
		print("BOT_HOST_READY")
	elif touch:
		if not await until(func() -> bool: return not game.discovery.rooms.is_empty()):
			expect(false, "LAN discovery")
			quit(1)
			return
		var info: Dictionary = game.discovery.rooms.values().front()
		expect(info.relay_mode and info.seats == 3 and info.max_players == 4, "LAN metadata")
		ui.deck.row_buttons[info.id].pressed.emit()
	else:
		ui.direct_address.text = "127.0.0.1"
		ui.direct_requested.emit("127.0.0.1", 0)
	if not await until(func() -> bool: return game.local_player != null and game.players.get_child_count() == 4):
		expect(false, "host, guest, two bots")
		quit(1)
		return
	if not host:
		print("BOT_GUEST_READY")
		expect(game.bots.brains.is_empty() and game.local_player.get_meta("seat") == 3, "late human seat")
	expect(game.map_id == tag and game.room_rules.relay_mode == touch, "map and mode")
	var pilots: Array[Player] = []
	for i in 2:
		var actor: Player = game.players.get_node(str(Director.ID_BASE + i))
		expect(actor.net_nickname.begins_with("Бот ") and actor.get_meta("seat") == i + 1, "identity")
		pilots.append(actor)
	expect(await until(func() -> bool:
		return pilots.all(func(p: Player) -> bool:
			return p.net_position.distance_to(p.arena_spawn_at) > 1.65 and p.held_kind > 0), 420),
		"replicated AI movement and loadout")
	expect(root.get_camera_3d() == game.local_player.camera, "only human owns camera")
	if host:
		expect(await until(func() -> bool: return game.players.get_child_count() == 3), "guest left")
	else:
		await create_timer(0.48).timeout
	game._leave_room()
	await process_frame
	game.queue_free()
	await create_timer(0.16).timeout
	if not failures:
		print("COSMATO_BOT_ROOM_OK ", tag, " host=" if host else " guest=", host)
	quit(1 if failures else 0)
