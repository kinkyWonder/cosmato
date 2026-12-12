extends SceneTree

const Main := preload("res://game/session/main.tscn")
const Catalog := preload("res://game/items/item_catalog.gd")
const Prewarm := preload("res://game/session/effect_prewarm.gd")
const Player := preload("res://game/player/player.gd")

func _initialize() -> void:
	run.call_deferred()


func wait_for(predicate: Callable, frames := 200) -> bool:
	for i in range(frames):
		if predicate.call():
			return true
		await create_timer(0.05).timeout
	return false


func fail(message: String) -> void:
	printerr("LOADOUT_CHECK_FAILED ", message)
	quit(1)


func equip(game: Node, key: String, option: Variant) -> void:
	for button: Button in game.ui.deck.loadout_buttons:
		if button.get_meta("loadout_key") == key and button.get_meta("loadout_option") == option:
			button.pressed.emit()
			return


func input_action(game: Node, action: String) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	game._unhandled_input(event)
	if action == "quick_throw":
		var released := InputEventAction.new()
		released.action = action
		game._unhandled_input(released)


func verify_rifle() -> bool:
	var rifle := Catalog.build(Catalog.Kind.RIFLE)
	var passes := rifle.has_node("Scope/SightEye") and rifle.has_node("Bolt") \
		and rifle.has_node("Muzzle") and rifle.has_node("Magazine") and rifle.has_node("LooseMagazine")
	rifle.free()
	return passes


func run() -> void:
	if not verify_rifle():
		return fail("original GLB landmarks missing: fallback should not pass this check")
	if not Catalog.has_scope(Catalog.Kind.RIFLE) or Catalog.has_scope(Catalog.Kind.COMPACT):
		return fail("wrong scope assignment")
	if Catalog.normalize_loadout({"primary": 99, "secondary": "5", "impulse_only": 1}) != Catalog.DEFAULT_LOADOUT:
		return fail("malformed preset was accepted")
	var host_mode := OS.get_cmdline_user_args().has("--host")
	var game := Main.instantiate()
	root.add_child(game)
	await process_frame
	game.discovery.stop()
	Prewarm.done = true
	equip(game, "primary", Catalog.Kind.RIFLE if host_mode else Catalog.Kind.AUTOMATIC)
	equip(game, "secondary", Catalog.Kind.COMPACT)
	equip(game, "charge", int(host_mode))
	var saved := {"primary": Catalog.Kind.RIFLE if host_mode else Catalog.Kind.AUTOMATIC,
		"secondary": Catalog.Kind.COMPACT, "impulse_only": host_mode}
	game.ui.set_loadout(Catalog.DEFAULT_LOADOUT)
	game._load_settings()
	if game.ui.selected_loadout != Catalog.normalize_loadout(saved):
		return fail("Gear choice failed to reload from config")

	if host_mode:
		game._host_room(0)
		if not await wait_for(func() -> bool:
			return is_instance_valid(game.local_player) and game.local_player.net_grounded \
				and game.local_player.held_kind == Catalog.Kind.RIFLE and game.local_player.held_phase == Catalog.Phase.READY):
			return fail("host did not equip rifle")
		if game.inventory.local_kinds != PackedInt32Array([Catalog.Kind.RIFLE, Catalog.Kind.COMPACT, Catalog.Kind.MEDKIT]):
			return fail("host picked an incorrect start kit")
		print("LOADOUT_HOST_READY")
		if not await wait_for(func() -> bool: return game.players.get_child_count() == 2):
			return fail("guest did not join")
		var guest := game.players.get_child(1) as Player
		var guest_id := str(guest.name).to_int()
		var guest_slots: PackedInt32Array = game.inventory.inventories[guest_id]
		if game.inventory.items[guest_slots[0]].kind != Catalog.Kind.AUTOMATIC \
				or game.inventory.items[guest_slots[1]].kind != Catalog.Kind.COMPACT \
				or bool(game.inventory.equipment[guest_id].life_impulse_only):
			return fail("guest loadout was not applied and validated by server")
		if not game.local_player.held_view.item.has_node("Scope/SightEye"):
			return fail("local first person is not using the GLB model")
		await create_timer(0.65).timeout
		var held_rifle := int(game.inventory.local_slots[0])
		input_action(game, "inventory_drop")
		if not await wait_for(func() -> bool: return game.inventory.world_items.has(held_rifle)):
			return fail("host rifle did not drop")
		var dropped: Node = game.inventory.world_items[held_rifle]
		if not dropped.model.has_node("Scope/SightEye"):
			return fail("dropped Rifle uses a different model")
		var life: int = game.local_player.arena_life
		game.arena.respawn_local()
		if not await wait_for(func() -> bool:
			return game.local_player.arena_life > life and game.inventory.local_kinds[0] == Catalog.Kind.RIFLE):
			return fail("host loadout was not restored after respawn")
		if game.inventory.local_slots[0] != held_rifle or game.inventory.local_rounds[2] != 3:
			return fail("respawn changed selected rifle identity or medkits")
		if not bool(game.inventory.equipment[1].life_impulse_only):
			return fail("host charge variant was not restored")
		input_action(game, "quick_throw")
		if not await wait_for(func() -> bool: return game.arena.active_charges.has(1)):
			return fail("host cannot use grenade outside visible slots")
		if not game.arena.active_charges[1].impulse_only or game.inventory.local_rounds[2] != 3:
			return fail("host did not launch selected charge variant or launch consumed a medkit")
	else:
		game._connect_to_room("127.0.0.1", 0)
		if not await wait_for(func() -> bool: return is_instance_valid(game.local_player) and game.inventory.local_kinds[1] == Catalog.Kind.COMPACT):
			return fail("guest preset was not replicated")
		if game.inventory.local_kinds != PackedInt32Array([Catalog.Kind.AUTOMATIC, Catalog.Kind.COMPACT, Catalog.Kind.MEDKIT]):
			return fail("guest received unexpected kit")
		var host := game.players.get_node("1") as Player
		if not await wait_for(func() -> bool:
			return host.held_kind == Catalog.Kind.RIFLE and host.pose.held_visual.has_node("Scope/SightEye")):
			return fail("guest cannot see real rifle in third person")
		if not await wait_for(func() -> bool:
			for charge in game.arena.get_node("Charges").get_children():
				if charge.owner_id == 1 and charge.impulse_only:
					return true
			return false):
			return fail("guest did not receive launch variant")
		await create_timer(0.5).timeout
	if host_mode:
		# Let the client verify the charge before the test host closes its room.
		await create_timer(0.9).timeout
	if game.session != 0:
		game._leave_room()
	game.queue_free()
	await process_frame
	print("LOADOUT_CHECK_OK_", "HOST" if host_mode else "GUEST")
	quit()
