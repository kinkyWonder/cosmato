extends SceneTree

const Catalog := preload("res://game/items/item_catalog.gd")
const Controls := preload("res://game/ui/room_controls.gd")
const K := Catalog.Kind
const P := Catalog.Phase
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func expect(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		printerr("DRIFT_ROOM_FAILED ", label)


func frames(n: int) -> void:
	for _index in n:
		await physics_frame
		await process_frame


func tap(game: Node, action_name: String) -> void:
	if Controls.touch_active:
		Controls.touch_action(action_name, true)
		await frames(2)
		Controls.touch_action(action_name, false)
	else:
		var action := InputEventAction.new()
		action.action = action_name
		action.pressed = true
		game._unhandled_input(action)
	await frames(3)


func run() -> void:
	var game: Node = preload("res://game/session/main.tscn").instantiate()
	root.add_child(game)
	await frames(2)
	var ui: Node = game.ui
	expect(Controls.touch_active == OS.get_cmdline_user_args().has("--touch-preview"), "selected controls")
	expect(ui.deck.is_visible_in_tree() and ui.deck.stage.can_process(), "hangar ready")
	ui.deck.tabs[1].pressed.emit()
	for button: Button in ui.deck.loadout_buttons:
		if button.get_meta("loadout_key") in ["primary", "secondary"] and button.get_meta("loadout_option") in [K.HELIX, K.WISP]:
			button.pressed.emit()
	ui.deck.tabs[0].pressed.emit()
	game._load_settings()
	expect(ui.selected_loadout.primary == K.HELIX and ui.selected_loadout.secondary == K.WISP, "gear persists")
	for tag in ["zenith", "rift"]:
		ui.host_button.pressed.emit()
		# This is a timed solo equipment test even when the previous
		# playtest left training bots enabled in the room defaults.
		ui.host_mode.select(0)
		ui.host_mode.item_selected.emit(0)
		ui.host_bot_count.select(0)
		ui.host_bot_count.item_selected.emit(0)
		for i in ui.host_map.item_count:
			if ui.host_map.get_item_metadata(i) == tag:
				ui.host_map.select(i)
				ui.host_map.item_selected.emit(i)
				break
		ui.host_confirm.pressed.emit()
		await frames(63)
		if not game.local_player or game.map_id != tag:
			printerr("DRIFT_ROOM_FAILED not in ", tag)
			quit(1)
			return
		var pilot: Node = game.local_player
		var inv: Node = game.inventory
		expect(pilot.held_kind == K.HELIX and pilot.held_phase == P.READY, "Helix ready")
		expect(pilot.held_view.item.has_node("Housing") and pilot.pose.held_visual.has_node("Housing"), "first and third person art")
		if Controls.touch_active:
			Controls.touch_action("inventory_throw", true)
		else:
			Input.action_press("inventory_throw")
		await frames(31)
		if Controls.touch_active:
			Controls.touch_action("inventory_throw", false)
		else:
			Input.action_release("inventory_throw")
		await frames(15)
		expect(inv.local_rounds[0] in [11, 12], "hold repeats pulses")
		await tap(game, "weapon_reload")
		await frames(34)
		expect(pilot.held_phase == P.RELOAD and inv.local_rounds[0] == -1, "Helix recharge cue")
		await frames(84)
		expect(inv.local_rounds[0] == 14 and pilot.held_phase == P.READY, "Helix capacity restored")
		await tap(game, "inventory_slot_2")
		await frames(52)
		expect(pilot.held_kind == K.WISP and pilot.held_phase == P.READY, "Wisp ready")
		expect(pilot.held_view.item.has_node("Housing") and pilot.pose.held_visual.has_node("Housing"), "secondary art")
		await tap(game, "inventory_throw")
		await frames(32)
		expect(inv.local_rounds[1] == 5, "one pulse, one debit")
		await tap(game, "weapon_reload")
		await frames(73)
		expect(inv.local_rounds[1] == 6 and pilot.held_phase == P.READY, "Wisp capacity restored")
		game._leave_room()
		await frames(3)
		expect(ui.deck.is_visible_in_tree() and ui.deck.stage.can_process(), "return and resume")
	game.queue_free()
	# --fixed-fps can finish hundreds of simulated frames between
	# mixer callbacks. Give the real audio thread time to release voices.
	await process_frame
	var drain_by := Time.get_ticks_msec() + 260
	while Time.get_ticks_msec() < drain_by:
		OS.delay_msec(4)
		await process_frame
	await frames(3)
	if not failures:
		print("COSMATO_DRIFT_ROOM_OK ", "touch" if Controls.touch_active else "desktop")
	quit(1 if failures else 0)
