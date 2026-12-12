extends SceneTree

const Main := preload("res://game/session/main.tscn")
const Prewarm := preload("res://game/session/effect_prewarm.gd")
const Rules := preload("res://game/session/room_rules.gd")
const Discovery := preload("res://game/network/lan_discovery.gd")
const Limbs := preload("res://game/player/pilot_limbs.gd")
const Damage := preload("res://game/player/pilot_damage.gd")
const Catalog := preload("res://game/items/item_catalog.gd")
const Inventory := preload("res://game/items/room_inventory.gd")
const Player := preload("res://game/player/player.gd")
const Maps := preload("res://game/maps/map_catalog.gd")

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func expect(condition: bool, details: String) -> void:
	if not condition:
		failures += 1
		printerr("TEAM ROOM FAILED: ", details)


func until(predicate: Callable, frames := 720) -> bool:
	for i in range(frames):
		if predicate.call():
			return true
		await physics_frame
	return false


func write_marker(path: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file:
		file.store_string("ok")


func all_clients_at(folder: String, phase: String) -> bool:
	for seat in range(1, 4):
		if not FileAccess.file_exists(folder.path_join("%s_%d" % [phase, seat])):
			return false
	return true


func use_sidearm(game: Node, kind: String) -> void:
	var local: Player = game.local_player
	var inv: Inventory = game.inventory
	var slot := Inventory.SECONDARY_SLOT
	if not await until(func() -> bool:
		return local.input_enabled and inv.selected_slot == slot and local.held_phase == Catalog.Phase.READY \
			and local.held_kind in Catalog.SECONDARY and inv.local_rounds[slot] > 0, 180):
		expect(false, "%s secondary auto draw at %s" % [kind, local.name])
		return
	inv._select(0)
	expect(inv.selected_slot == slot, "cannot switch to primary during " + kind)
	var rounds := int(inv.local_rounds[slot])
	# Use the actual input queue. A guest ammo decrement must be confirmed
	# by the server, not just a local animation or predicted report.
	local.look_pitch = 0.9
	await physics_frame
	await process_frame
	inv._queue_item_use()
	expect(await until(func() -> bool: return inv.local_rounds[slot] == rounds - 1, 120),
		"%s partner %s fired" % [kind, local.name])


func verify_carry(game: Node, pilots: Dictionary, local_seat: int, folder: String) -> void:
	var carrier: Player = pilots[0]
	var injured: Player = pilots[2]
	var id := int(injured.name)
	if local_seat == 0:
		var book = game.arena._book(id, injured)
		book.immobile = true
		book.blood_loss = Damage.INCAPACITATED_AT + 1.0
		game.arena._send_vitals(id, book)
		var contacts: Array[Dictionary] = [{"limb": Limbs.Limb.LEFT_ARM, "state": Limbs.Loss.TIP}]
		carrier.global_position = injured.arena_position() + Vector3(-1.1, 0.0, 0.0)
		game.arena.apply_hit(injured, injured.arena_position(), Vector3.ZERO, contacts, 0.0, true)
		expect(await until(func() -> bool:
			if not game.arena.falling.has(id):
				return false
			game.arena._request_shoulder(1, carrier.arena_life, id)
			return carrier.shoulder_carrying and injured.shoulder_carried, 180), "host starts authoritative carry")
		write_marker(folder.path_join("carry_sent"))
		await use_sidearm(game, "shoulder")
		expect(await until(func() -> bool: return all_clients_at(folder, "carry")), "three guests saw synchronized carry")
		if carrier.shoulder_carrying:
			game.arena._request_shoulder(1, carrier.arena_life, 0)
		write_marker(folder.path_join("carry_released"))
	else:
		expect(await until(func() -> bool:
			return FileAccess.file_exists(folder.path_join("carry_sent")) and carrier.shoulder_carrying \
				and injured.shoulder_carried), "host and injured teammate carry flags replicate")
		if local_seat == 2:
			await use_sidearm(game, "shoulder")
		write_marker(folder.path_join("carry_%d" % local_seat))
		expect(await until(func() -> bool:
			return FileAccess.file_exists(folder.path_join("carry_released")) and not carrier.shoulder_carrying \
				and not injured.shoulder_carried), "release replicates to the room")
		write_marker(folder.path_join("released_%d" % local_seat))
	if local_seat == 0:
		expect(await until(func() -> bool: return all_clients_at(folder, "released")), "release seen")
		if not await until(func() -> bool:
			game.arena._request_drag(1, carrier.arena_life, true, id)
			return carrier.is_carrier() and injured.dragged_by_ally, 210):
			expect(false, "host starts authoritative drag")
			write_marker(folder.path_join("drag_failed"))
			return
		write_marker(folder.path_join("drag_sent"))
		await use_sidearm(game, "drag")
		expect(await until(func() -> bool: return all_clients_at(folder, "drag"), 660), "fired and healed")
		expect(injured.limb_mask == 0 and is_zero_approx(injured.active_bleed_rate()), "host acknowledged kit")
		game.arena._request_drag(1, carrier.arena_life, false)
		write_marker(folder.path_join("drag_released"))
	else:
		expect(await until(func() -> bool:
			return FileAccess.file_exists(folder.path_join("drag_failed")) or \
				(FileAccess.file_exists(folder.path_join("drag_sent")) and carrier.is_carrier()
				and injured.dragged_by_ally)), "drag contact replicates")
		if FileAccess.file_exists(folder.path_join("drag_failed")):
			expect(false, "host could not start drag")
			return
		expect(injured.transport_partner == 1 and carrier.transport_partner == id, "mutual binding")
		if local_seat == 2:
			await use_sidearm(game, "drag")
			var inv: Inventory = game.inventory
			inv._cycle(1)
			expect(await until(func() -> bool:
				return injured.held_kind == Catalog.Kind.MEDKIT and injured.held_phase == Catalog.Phase.READY, 120),
				"drag passenger selects medkit")
			inv._queue_item_use()
			expect(await until(func() -> bool: return injured.held_phase == Catalog.Phase.HEAL, 90), "treatment starts")
			expect(await until(func() -> bool: return injured.limb_mask == 0, 420), "guest sees regrowth while dragged")
		write_marker(folder.path_join("drag_%d" % local_seat))
		expect(await until(func() -> bool:
			return FileAccess.file_exists(folder.path_join("drag_released")) and not injured.is_passenger() \
				and not carrier.is_carrier()), "all drag bindings released")


func run() -> void:
	var args := OS.get_cmdline_user_args()
	var host := args.has("--host")
	var folder := OS.get_environment("COSMATO_TEAM_ROOM_DIR")
	var game := Main.instantiate()
	root.add_child(game)
	await process_frame
	Prewarm.done = true
	expect(Rules.normalize({"team_mode": "true", "infinite_grenades": 1}) == Rules.normalize({}),
		"rules accept only boolean flags")
	var ui = game.ui
	expect(ui.host_map.get_item_text(0) == "Cafeteria" and ui.host_map.get_item_text(1) == "Zenith", "map suffixes not visible")
	if host:
		ui.host_button.pressed.emit()
		ui.host_capacity.text = "6"
		ui.host_capacity.text_changed.emit("6")
		ui.host_mode.select(1)
		ui.host_mode.item_selected.emit(1)
		expect(not ui.host_capacity.editable and int(ui.host_capacity.text) == 4, "2×2 locks the room to four seats")
		ui.host_mode.select(0)
		ui.host_mode.item_selected.emit(0)
		expect(ui.host_capacity.editable and int(ui.host_capacity.text) == 6, "changing modes restores FFA capacity")
		ui.host_mode.select(1)
		ui.host_mode.item_selected.emit(1)
		for flag: String in ui.host_rule_buttons:
			ui.host_rule_buttons[flag].set_pressed_no_signal(true)
		ui.host_confirm.pressed.emit()
		expect(game.session == 1 and game.max_players == 4, "host starts from the actual dialog")
		if game.session != 1:
			quit(1)
			return
		var metadata := Discovery.new()
		var wire := "roomlink/2|000000000000000f|1|%s|4|%s|1" % [Discovery.wire_version(), Maps.DEFAULT]
		expect(metadata._receive_room(wire, "127.0.0.1", 1) and metadata.rooms["000000000000000f"].team_mode,
			"LAN discovery decodes 2×2")
		expect(not metadata._receive_room(wire.replace("|4|", "|3|"), "127.0.0.1", 2),
			"advertisements cannot label a three-seat room as 2×2")
		metadata.free()
		print("TEAM_HOST_READY")
	else:
		ui.direct_address.text = "127.0.0.1"
		ui.direct_requested.emit("127.0.0.1", 0)
		if not await until(func() -> bool: return game.session == 3 and is_instance_valid(game.local_player)):
			expect(false, "direct join reaches guest scene")
			quit(1)
			return
		print("TEAM_GUEST_READY")
	if not await until(func() -> bool: return game.players.get_child_count() == 4):
		expect(false, "full roster appears")
		quit(1)
		return
	await process_frame
	expect(game.room_rules.team_mode and game.max_players == 4, "server room metadata on host and all guests")
	expect(game.inventory.infinite_grenades and game.inventory.mobile_fire and game.inventory.regrow_limbs,
		"all participants receive rule flags")
	var pilots := {}
	for pilot in game.players.get_children():
		var seat := int(pilot.get_meta("seat"))
		pilots[seat] = pilot
		expect(game.arena.team_for(str(pilot.name).to_int()) == seat % 2 + 1, "same teams on every client")
	var local_seat := int(game.local_player.get_meta("seat"))
	var teammate: Node = pilots[(local_seat + 2) % 4]
	var opponent: Node = pilots[(local_seat + 1) % 4]
	var ally_marker := teammate.get_node_or_null("LocalAllyMarker") as Label3D
	expect(ally_marker != null and not ally_marker.no_depth_test, "teammate marker is depth-tested")
	expect(not opponent.has_node("LocalAllyMarker"), "opponents never get an ally marker")
	var left: Vector3 = pilots[0].arena_spawn_at
	var right: Vector3 = pilots[1].arena_spawn_at
	var left_friend: Vector3 = pilots[2].arena_spawn_at
	expect(left.distance_to(left_friend) < left.distance_to(right) * 0.5, "Cafeteria teammates spawn near each other")
	await verify_carry(game, pilots, local_seat, folder)
	if host:
		for seat in [2, 1]:
			var pilot: Node = pilots[seat]
			var id := str(pilot.name).to_int()
			var book = game.arena._book(id, pilot)
			game.arena._make_critical(id, pilot, book, 1)
			expect(pilot.critical, "friendly fire deals real damage" if seat == 2 else "enemy is damaged")
			expect(game.arena._confirm_death(id, pilot), "death confirmed by host")
			expect(game.arena.score[0] == (0 if seat == 2 else 1), "only enemy kills award team score")
		write_marker(folder.path_join("score_sent"))
	else:
		expect(await until(func() -> bool:
			return FileAccess.file_exists(folder.path_join("score_sent")) and game.arena.score[0] == 1),
			"team score is replicated, including to a knocked-out guest")
		write_marker(folder.path_join("seen_%d" % local_seat))
	if host:
		expect(await until(func() -> bool:
			return FileAccess.file_exists(folder.path_join("seen_1")) and FileAccess.file_exists(folder.path_join("seen_2")) \
				and FileAccess.file_exists(folder.path_join("seen_3"))), "all guests accept host scoreboard")
		write_marker(folder.path_join("done"))
	else:
		expect(await until(func() -> bool: return FileAccess.file_exists(folder.path_join("done"))), "room finishes")
	game._leave_room()
	game.queue_free()
	await create_timer(.14).timeout  # Let the audio mixer release the last playbacks.
	await process_frame
	print("COSMATO_TEAM_ROOM_OK" if failures == 0 else "COSMATO_TEAM_ROOM_FAILED")
	quit(0 if failures == 0 else 1)
