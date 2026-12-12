extends SceneTree

const Lan := preload("res://game/network/lan_discovery.gd")
const Move := preload("res://game/player/pilot_traversal.gd")
const Maps := preload("res://game/maps/map_catalog.gd")
const Player := preload("res://game/player/player.gd")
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


func jump() -> void:
	Input.action_press("jump")
	for tick in range(3):
		await physics_frame
	Input.action_release("jump")
	for tick in range(3):
		await physics_frame


func run() -> void:
	var game: Node = load("res://game/session/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	var args := OS.get_cmdline_user_args()
	var map_id := Maps.DEFAULT
	for key: String in Maps.PATHS:
		if args.has("--" + key):
			map_id = key
			break
	var ui: Node = game.get_node("Interface")
	var pulse := map_id in ["zenith", "rift"]
	var spare := Catalog.Kind.WISP if pulse else Catalog.Kind.PISTOL
	expect((ui.mobile != null) == args.has("--touch-preview"), "peer uses selected layout")
	if pulse:
		ui.deck.tabs[1].pressed.emit()
		for button: Button in ui.deck.loadout_buttons:
			if button.get_meta("loadout_key") in ["primary", "secondary"] and button.get_meta("loadout_option") in [Catalog.Kind.HELIX, Catalog.Kind.WISP]:
				button.pressed.emit()
		ui.deck.tabs[0].pressed.emit()
	if args.has("--host"):
		ui.host_button.pressed.emit()
		expect(ui.host_setup.visible and not ui.deck.visible, "create server opens modal")
		expect(ui.host_map.item_count == 5, "server menu exposes all five maps")
		for index in range(ui.host_map.item_count):
			if ui.host_map.get_item_metadata(index) == map_id:
				ui.host_map.select(index)
				ui.host_map.item_selected.emit(index)
				break
		expect(ui.host_capacity.editable and ui.host_capacity.virtual_keyboard_type == LineEdit.KEYBOARD_TYPE_NUMBER, "selected map supports capacities 2–8")
		expect(ui.host_mode.item_count == 3 and ui.deck.map_banner.map_id == map_id,
			"three modes; host map matches lobby banner")
		for invalid in ["", "1", "9", "42", "3,4", "+4", "3 игрока"]:
			ui.host_capacity.text = invalid
			ui.host_capacity.text_changed.emit(invalid)
			expect(ui.host_confirm.disabled, "reject invalid manual capacity " + invalid)
			ui.host_confirm.pressed.emit()
			expect(ui.host_setup.visible, "invalid capacity cannot bypass validation")
		ui.host_capacity.text = "3"
		ui.host_capacity.text_changed.emit("3")
		expect(not ui.host_confirm.disabled and ui.host_bot_count.item_count == 3,
			"host counts towards capacity")
		ui.host_unlimited.button_pressed = true
		ui.host_confirm.pressed.emit()
		expect(game.session == 1 and game.map_id == map_id and game.max_players == 3, "hosts selected map and capacity")
		expect(game.inventory.infinite_magazines and ui.ammo_gauge.spares == PackedInt32Array([-1]), "host has infinite reserve indicator")
		expect(game.arena.room == game.room, "arena uses current map")
		expect(not ui.deck.stage.can_process() and ui.deck.stage_viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED,
			"the hangar sleeps while the room is active")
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
		if pulse:
			for peer_id in inventory.inventories:
				var slots: PackedInt32Array = inventory.inventories[peer_id]
				expect(inventory.items[slots[0]].kind == Catalog.Kind.HELIX and inventory.items[slots[1]].kind == spare,
					"host received both pulse selections for peer %s" % peer_id)
		var state: Dictionary = inventory.equipment[1]
		var spare_id := int(inventory.inventories[1][1])
		var entry: Dictionary = inventory.items[spare_id]
		state.spares[spare] = PackedInt32Array()
		entry.ammo = 0
		game.local_player.net_grounded = true
		game.local_player.net_sprinting = false
		expect(inventory._can_reload(game.local_player, state, entry), "reload allowed with empty reserve")
		state.id = spare_id
		state.left = Catalog.reload_duration(spare)
		state.inserted = false
		state.ejected = false
		inventory._advance_reload(1, game.local_player, state, spare_id, 0.0)
		expect(entry.ammo == 0, "rounds do not magically return")
		inventory._advance_reload(1, game.local_player, state, spare_id, Catalog.reload_duration(spare))
		expect(entry.ammo == Catalog.magazine_size(spare), "animated reload restores full spare capacity")
		expect(state.spares[spare].is_empty(), "unlimited mode does not grow the finite reserve")
		expect(state.charges_used == 0, "magazine mode does not alter grenade accounting")
		print("ROOM_FULL")
		# Keep the server running longer than the overflow client's join
		# timeout, so server exit cannot be mistaken for rejection.
		if map_id == "cafeteria_har":
			var actor: Player = game.local_player
			expect(await wait_for(actor.is_on_floor, 2.0), "host settles on map floor")
			await jump()
			await jump()
			expect(await wait_for(func() -> bool: return actor.traversal == Move.Mode.DOWN, 2.0), "host enters prone")
			expect(await wait_for(func() -> bool:
				for buddy: Player in game.players.get_children():
					if buddy != actor and buddy.traversal == Move.Mode.DOWN:
						return true
				return false, 4.0), "host receives guest's dive and hold")
			await jump()
			expect(await wait_for(func() -> bool: return actor.traversal == Move.Mode.NONE, 2.0), "host stands")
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
			if pulse:
				expect(await wait_for(func() -> bool:
					return game.inventory.local_kinds[0] == Catalog.Kind.HELIX and game.inventory.local_kinds[1] == spare),
					"guest receives selected loadout from authority")
			print("GUEST_READY")
			expect(await wait_for(func() -> bool: return game.players.get_child_count() == 3), "guest sees three players")
			if map_id == "cafeteria_har":
				var actor: Player = game.local_player
				var host: Player
				for buddy: Player in game.players.get_children():
					if buddy.get_multiplayer_authority() == 1:
						host = buddy
						break
				expect(host != null and await wait_for(func() -> bool:
					return host.traversal == Move.Mode.DOWN and host.pose.hips.global_position.y - host.global_position.y < 0.3,
					3.0), "guest sees host lying down and animated")
				if not args.has("--direct"):
					expect(await wait_for(actor.is_on_floor, 2.0), "guest settles on map floor")
					await jump()
					await jump()
					expect(await wait_for(func() -> bool: return actor.traversal == Move.Mode.DOWN, 2.0), "guest enters prone")
				expect(host != null and await wait_for(func() -> bool: return host.traversal == Move.Mode.NONE, 5.0),
					"guest sees host stand")
			await create_timer(11.3).timeout
	game._leave_room()
	expect(game.map_id == "arena" and game.room == game.default_room and game.menu_camera.is_current(),
		"leave restores original arena behind the menu")
	expect(not game.inventory.infinite_magazines, "leave clears room-only settings")
	expect(ui.deck.stage.can_process() and ui.deck.stage_viewport.render_target_update_mode != SubViewport.UPDATE_DISABLED,
		"return restores the hangar")
	game.queue_free()
	await process_frame
	await process_frame
	if failures == 0:
		print("COSMATO_SERVER_ROOM_OK")
	quit(0 if failures == 0 else 1)
