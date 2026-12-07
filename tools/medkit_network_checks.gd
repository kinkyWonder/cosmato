extends SceneTree

const Main := preload("res://game/session/main.tscn")
const Limbs := preload("res://game/player/pilot_limbs.gd")
const Catalog := preload("res://game/items/item_catalog.gd")
const Prewarm := preload("res://game/session/effect_prewarm.gd")
const Player := preload("res://game/player/player.gd")

func _initialize() -> void:
	run.call_deferred()

func wait_for(check: Callable, frames := 200) -> bool:
	for i in range(frames):
		if check.call(): return true
		await create_timer(0.05).timeout
	return false

func abort_msg(message: String) -> void:
	printerr("MEDKIT_TEST_FAIL ", message)
	quit(1)

func input_action(game: Node, action: String) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	game._unhandled_input(event)

func injury(game: Node, player: Player, number: int) -> void:
	var mark := {"id": number, "part": Limbs.Part.PELVIS, "result": -1, "entry": Vector3.ZERO,
		"inner": Vector3.FORWARD, "world": player.global_position + Vector3.UP}
	game.arena.receive_fragments.rpc(str(player.name).to_int(), player.arena_life, mark.world, [mark])

func run() -> void:
	var game := Main.instantiate()
	root.add_child(game)
	await process_frame
	game.discovery.stop()
	Prewarm.done = true
	if OS.get_cmdline_user_args().has("--host"):
		game._host_room(0)
		if not is_instance_valid(game.local_player): return abort_msg("host failed to start")
		var arena: Node = game.arena
		print("HOST_READY_MEDKIT")
		if not await wait_for(func() -> bool: return game.players.get_child_count() == 2): return abort_msg("guest did not join")
		var guest: Player = game.players.get_child(1)
		var guest_id := str(guest.name).to_int()
		var kit_id: int = game.inventory.inventories[guest_id][2]
		injury(game, guest, 101)
		var cuts: Array[Dictionary] = [{"limb": Limbs.Limb.LEFT_ARM, "state": Limbs.Loss.TIP}]
		arena.apply_hit(guest, guest.global_position, Vector3.ZERO, cuts, 0.0, false)
		injury(game, guest, 102)
		if not await wait_for(func() -> bool: return game.inventory.equipment[guest_id].phase == Catalog.Phase.HEAL): return abort_msg("cancel attempt did not start")
		if not await wait_for(func() -> bool: return game.inventory.equipment[guest_id].phase != Catalog.Phase.HEAL): return abort_msg("not canceled")
		if game.inventory.items[kit_id].ammo != 3 or guest.active_bleed_rate() <= 0.0: return abort_msg("cancel changed blood or spent charge")
		if not await wait_for(func() -> bool: return game.inventory.equipment[guest_id].phase == Catalog.Phase.HEAL): return abort_msg("second attempt did not start")
		if not await wait_for(func() -> bool: return game.inventory.items[kit_id].ammo == 2): return abort_msg("no charge consumed")
		if guest.active_bleed_rate() != 0.0 or guest.blood_loss <= 0.0 or guest.limb_mask == 0: return abort_msg("authority bleeding/injury did not reconcile")
		if guest.punctures.entries.size() != 2 or not guest.wound_emitters.is_empty(): return abort_msg("marks removed or stump emits")
		var before := guest.blood_loss
		await create_timer(0.4).timeout
		if not is_equal_approx(guest.blood_loss, before): return abort_msg("bleeding returned before new damage")
		injury(game, guest, 103)
		var guest_path := NodePath(str(guest_id))
		if not await wait_for(func() -> bool:
			var visible_pilot := game.players.get_node_or_null(guest_path) as Player
			return visible_pilot and visible_pilot.blood_loss > before): return abort_msg("new injuries do not reopen bleeding")
		await create_timer(0.55).timeout
	else:
		game._connect_to_room("127.0.0.1", 0)
		if not await wait_for(func() -> bool: return is_instance_valid(game.local_player)): return abort_msg("no client player")
		var local: Player = game.local_player
		if not await wait_for(func() -> bool: return local.active_bleed_rate() > 0.0 and local.limb_mask != 0): return abort_msg("no replicated injury")
		if not await wait_for(func() -> bool: return local.net_grounded and local.can_use_items()): return abort_msg("no recovery")
		if game.inventory.local_kinds[2] != Catalog.Kind.MEDKIT or game.inventory.local_rounds[2] != 3 or Catalog.Kind.DYNAMITE in game.inventory.local_kinds: return abort_msg("unexpected slots")
		input_action(game, "inventory_slot_3")
		if not await wait_for(func() -> bool: return local.held_phase == Catalog.Phase.READY and local.held_kind == Catalog.Kind.MEDKIT): return abort_msg("medkit not in hand")
		input_action(game, "inventory_throw")
		if not await wait_for(func() -> bool: return local.held_phase == Catalog.Phase.HEAL and game.ui.healing_panel.visible): return abort_msg("no progress feedback")
		input_action(game, "inventory_slot_1")
		if not await wait_for(func() -> bool: return local.held_phase != Catalog.Phase.HEAL and not game.ui.healing_panel.visible): return abort_msg("no cancel feedback")
		await create_timer(0.4).timeout
		if game.inventory.local_rounds[2] != 3: return abort_msg("guest cancel consumed charge")
		input_action(game, "inventory_slot_3")
		if not await wait_for(func() -> bool: return local.held_phase == Catalog.Phase.READY and local.held_kind == Catalog.Kind.MEDKIT): return abort_msg("medkit not reselected")
		var tick := Time.get_ticks_msec()
		input_action(game, "inventory_throw")
		if not await wait_for(func() -> bool: return game.inventory.local_rounds[2] == 2 and local.active_bleed_rate() == 0.0): return abort_msg("guest lacks completed treatment")
		if Time.get_ticks_msec() - tick < 4900: return abort_msg("used before 5 seconds")
		if local.punctures.entries.size() != 2 or local.limb_mask == 0 or local.blood_loss <= 0.0: return abort_msg("injuries incorrectly removed")
		if not await wait_for(func() -> bool: return not game.ui.healing_panel.visible): return abort_msg("HUD persists")
		if not await wait_for(func() -> bool: return local.punctures.bleeding_count() == 1 and local.active_bleed_rate() > 0.0): return abort_msg("new injury not shown")
		var before := local.blood_loss
		if not await wait_for(func() -> bool: return local.blood_loss > before): return abort_msg("new blood loss not replicated")
		await create_timer(0.7).timeout
	print("MEDKIT_TEST_OK_", "HOST" if OS.get_cmdline_user_args().has("--host") else "GUEST")
	quit()
