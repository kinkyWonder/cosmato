extends SceneTree
## Integrated locker, migration, optics and movement regression without network.
const Catalog := preload("res://game/items/item_catalog.gd")
const Controls := preload("res://game/ui/room_controls.gd")
const Maps := preload("res://game/maps/map_catalog.gd")
const Player := preload("res://game/player/player.gd")
const Charge := preload("res://game/arena/arena_charge.gd")
const Main := preload("res://game/session/main.tscn")
var errors := 0
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		printerr("ORBIT_FAILED ", label)
		errors += 1


func _frames(count: int) -> void:
	for i in count:
		await physics_frame
		await process_frame


func _binding(action: String) -> int:
	var events := InputMap.action_get_events(action)
	return 0 if events.is_empty() else Controls.event_code(events.front())


func _bindings() -> void:
	var binds := Controls.new()
	var old := ConfigFile.new()
	old.set_value("binding_meta", "layout", 2)
	old.set_value("bindings", "inventory_drop", KEY_Q)
	old.set_value("bindings", "drag_body", KEY_E)
	binds.load_bindings(old)
	_check(_binding("lean_left") == KEY_Q and _binding("lean_right") == KEY_E, "lean defaults")
	_check(_binding("inventory_drop") == KEY_X and _binding("drag_body") == KEY_H, "migrate old keys")
	_check(_binding("inventory_pickup") == KEY_F and _binding("quick_throw") == KEY_G, "other keys untouched")
	old.set_value("binding_meta", "layout", 2)
	old.set_value("bindings", "roll", KEY_Q)
	old.set_value("bindings", "inventory_drop", KEY_E)
	binds.load_bindings(old)
	_check(_binding("roll") == KEY_Q and _binding("inventory_drop") == KEY_E, "preserve custom layout")
	for key: String in Controls.ACTIONS:
		var code := _binding(key)
		_check(code != 0 and Controls.conflict(key, code).is_empty(), key + " has a usable binding")
	binds.restore_defaults(old)


func _locker() -> void:
	var game := Main.instantiate()
	root.add_child(game)
	await process_frame
	game.discovery.stop()
	var ui = game.ui
	var deck = ui.deck
	game.settings.set_value("host", "map_id", "fregat_har")
	game.settings.set_value("host", "relay_mode", true)
	game._apply_host_defaults()
	_check(ui._selected_host_map() == Maps.DEFAULT and ui.selected_host_rules().relay_mode, "map migration keeps mode")
	_check(Catalog.normalize_loadout({"impulse_only": true}).charge == 1, "old impulse kit")
	_check(Catalog.normalize_loadout({"charge": -1, "optics": 4096}) == Catalog.DEFAULT_LOADOUT, "invalid options")
	deck.tabs[1].pressed.emit()
	_check(deck.profile_page.visible and deck.nickname_input.is_visible_in_tree() and not deck.locker.visible, "profile first")
	deck.locker_button.pressed.emit()
	_check(deck.slot_rows[0].visible and not deck.inspect_card.visible, "pilot")
	for index in range(1, 4):
		deck.locker_tabs[index].pressed.emit()
		await process_frame
		var active: String = deck.SLOTS[index]
		for button: Button in deck.loadout_buttons:
			if button.get_meta("loadout_key") != active:
				continue
			_check(button.is_visible_in_tree(), "slot visible")
			button.pressed.emit()
			var kind := int(button.get_meta("loadout_option"))
			_check(ui.selected_loadout[active] == kind and button.button_pressed, "choose " + active)
			_check(deck.preview.is_visible_in_tree() and deck.preview.span.length() > 0.01, "3D preview")
			if index == 3:
				_check(deck.gear_title.text == Charge.LABELS[kind] and not deck.optic_row.visible, "charge row")
				continue
			for dot in [0, 1]:
				deck.optic_buttons[dot].pressed.emit()
				var model: Node3D = deck.preview.model
				_check(model.has_node("Collimator") == bool(dot), "attachment updates 3D")
				_check(Catalog.optic_for(ui.selected_loadout, kind) == dot, "optic stored per item")
				var ms := roundi(Catalog.aim_seconds(kind, dot) * 1000)
				_check(deck.gear_stats.text.contains("ADS %d мс" % ms), "live timing")
				_check(model.find_child(Catalog.ART[kind], true, false) != null, "Blender part present")
			_check(is_equal_approx(Catalog.aim_seconds(kind, 1) - Catalog.aim_seconds(kind, 0), 0.045), "consistent cost")
	await process_frame
	var saved: Dictionary = game.settings.get_value("profile", "loadout", {})
	_check(saved == ui.selected_loadout and saved.optics == Catalog.DOT_BITS, "all six independently persisted")
	game._go_back()
	_check(deck.profile_page.visible and not deck.preview.is_processing(), "hidden turntable sleeps")
	deck.kit_summary[0].pressed.emit()
	_check(deck.active_slot == 1 and deck.optic_buttons[1].button_pressed, "inspect equipped directly")
	deck.tabs[0].pressed.emit()
	_check(not deck.preview.is_visible_in_tree() and not deck.locker.visible, "hangar reset")
	Controls.release_touch()
	game.queue_free()
	await process_frame
	await process_frame


func _optics() -> void:
	get_multiplayer().multiplayer_peer = OfflineMultiplayerPeer.new()
	var floor_body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(120, 0.5, 120)
	collision.shape = shape
	floor_body.add_child(collision)
	floor_body.position.y = -0.25
	root.add_child(floor_body)
	var pilot := preload("res://game/player/player.tscn").instantiate() as Player
	pilot.position.y = 0.05
	root.add_child(pilot)
	pilot.input_enabled = true
	await _frames(8)
	for kind: int in Catalog.PRIMARY + Catalog.SECONDARY:
		for dot in [1, 0, 1]:
			pilot.held_kind = kind
			pilot.held_optic = dot
			pilot.held_phase = Catalog.Phase.READY
			var speed := ceili(Catalog.aim_seconds(kind, dot) * 60) + 4
			Input.action_press("weapon_aim")
			await _frames(speed)
			var label := "%s %d" % [Catalog.NAMES[kind], dot]
			_check(pilot.optic.red_dot.visible == bool(dot), label + " correct reticle")
			_check(pilot.optic.lens.visible == Catalog.has_scope(kind, dot), label + " correct lens")
			_check(pilot.pose.held_visual.has_node("Collimator") == bool(dot), label + " world model")
			if dot:
				var pos := pilot.optic.red_dot.position + pilot.optic.red_dot.size * 0.5
				_check(pos.distance_to(root.get_visible_rect().size * 0.5) <= 5, label + " centered")
			Input.action_release("weapon_aim")
			await _frames(speed)
			_check(not pilot.optic.red_dot.visible and not pilot.optic.lens.visible, label + " rest")
	pilot.apply_orb(Vector3(NAN, INF, 0))
	_check(pilot.velocity.is_finite(), "non-finite boost rejected")
	pilot.apply_orb(Vector3(25, 20, 0))
	_check(pilot.blast_drift.length() <= 10.001 and pilot.velocity.y < 8.3, "boost bounded")
	await _frames(8)
	_check(not pilot.is_on_floor() and pilot.position.y > 0.6, "lift moves a free pilot")
	pilot.queue_free()
	floor_body.queue_free()
	await process_frame
	await process_frame


func _run() -> void:
	_bindings()
	await _locker()
	await _optics()
	print("ORBIT_CHECKS: ", checks, " checks, ", errors, " failures")
	if errors == 0:
		print("COSMATO_ORBIT_OK")
	quit(1 if errors else 0)
