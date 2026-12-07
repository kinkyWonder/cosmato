extends SceneTree

const Lan := preload("res://game/network/lan_discovery.gd")
const Catalog := preload("res://game/items/item_catalog.gd")

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func expect(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("CHECK FAILED: ", message)


func wait_for(check: Callable, seconds := 7.0) -> bool:
	for poll in range(ceili(seconds / 0.05)):
		if check.call():
			return true
		await create_timer(0.05).timeout
	return false


func run() -> void:
	var game: Node = load("res://game/session/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	var args := OS.get_cmdline_user_args()
	var map_id := "fregat_f" if args.has("--fregat_f") else "fregat_h"
	var ui: Node = game.get_node("Interface")
	if args.has("--host"):
		ui.host_button.pressed.emit()
		expect(ui.host_setup.visible and not ui.deck.visible, "create server opens modal")
		for index in range(ui.host_map.item_count):
			if ui.host_map.get_item_metadata(index) == map_id:
				ui.host_map.select(index)
				ui.host_map.item_selected.emit(index)
				break
		expect(ui.host_capacity.item_count == 7, "selected map supports capacities 2–8")
		ui.host_capacity.select(1)
		ui.host_unlimited.button_pressed = true
		ui.host_confirm.pressed.emit()
		expect(game.session == 1 and game.map_id == map_id and game.max_players == 3, "hosts selected map and capacity")
		expect(game.inventory.infinite_magazines and ui.ammo_gauge.spares == PackedInt32Array([-1]), "host has infinite reserve indicator")
		expect(game.arena.room == game.room, "arena uses current map")
		if failures != 0:
			quit(1)
			return
		print("HOST_READY")
		expect(await wait_for(func() -> bool: return game.players.get_child_count() == 3), "host sees two guests at once")
		var seats := {}
		for player in game.players.get_children():
			var seat := int(player.get_meta("seat", -1))
			seats[seat] = true
			expect(player.arena_spawn_at.distance_to(game.room.spawn_transform(seat).origin) < 0.01,
				"spawn belongs to selected map")
		expect(seats.has(0) and seats.has(1) and seats.has(2) and seats.size() == 3, "distinct slot per player")
		var inventory: Node = game.inventory
		var state: Dictionary = inventory.equipment[1]
		var pistol_id := int(inventory.inventories[1][1])
		var entry: Dictionary = inventory.items[pistol_id]
		state.spares[Catalog.Kind.PISTOL] = PackedInt32Array()
		entry.ammo = 0
		game.local_player.net_grounded = true
		game.local_player.net_sprinting = false
		expect(inventory._can_reload(game.local_player, state, entry), "reload allowed with empty reserve")
		state.id = pistol_id
		state.left = Catalog.RELOAD_TIME
		state.inserted = false
		state.ejected = false
		inventory._advance_reload(1, game.local_player, state, pistol_id, 0.0)
		expect(entry.ammo == 0, "rounds do not magically return")
		inventory._advance_reload(1, game.local_player, state, pistol_id, Catalog.RELOAD_TIME)
		expect(entry.ammo == Catalog.magazine_size(Catalog.Kind.PISTOL), "animated reload puts full magazine in pistol")
		expect(state.spares[Catalog.Kind.PISTOL].is_empty(), "unlimited mode does not grow the finite reserve")
		expect(state.charges_used == 0, "magazine mode does not alter grenade accounting")
		print("ROOM_FULL")
		# Keep the server running longer than the overflow client's join
		# timeout, so server exit cannot be mistaken for rejection.
		await create_timer(11.0).timeout
	else:
		if args.has("--full"):
			game._join_direct("127.0.0.1", 1)
			expect(await wait_for(func() -> bool: return game.session == 0, 10.0), "room rejects overflow connection")
			expect(game.local_player == null, "overflow client did not receive player")
		else:
			if args.has("--direct"):
				game._join_direct("127.0.0.1", 1)
			else:
				expect(await wait_for(func() -> bool: return not game.discovery.rooms.is_empty()), "LAN sees server")
				var info: Dictionary = game.discovery.rooms.values().front()
				expect(info.map_id == map_id and info.max_players == 3 and Lan.is_compatible(info.version), "validated discovery metadata")
				ui.deck.row_buttons[info.id].pressed.emit()
			expect(await wait_for(func() -> bool: return game.local_player != null), "guest connected")
			expect(game.map_id == map_id and game.max_players == 3 and game.inventory.infinite_magazines,
				"guest receives authoritative map/limit/magazines")
			expect(game.arena.room == game.room, "guest UI and arena agree")
			print("GUEST_READY")
			expect(await wait_for(func() -> bool: return game.players.get_child_count() == 3), "guest sees three players")
			await create_timer(11.3).timeout
	game._leave_room()
	expect(game.map_id == "arena" and game.room == game.default_room and game.menu_camera.is_current(),
		"leave restores original arena behind the menu")
	expect(not game.inventory.infinite_magazines, "leave clears room-only settings")
	if failures == 0:
		print("COSMATO_SERVER_ROOM_OK")
	quit(0 if failures == 0 else 1)
