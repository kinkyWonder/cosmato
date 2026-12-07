extends SceneTree

const Path := "user://settings.cfg"
const Graphics := preload("res://game/ui/render_quality.gd")
const Maps := preload("res://game/maps/map_catalog.gd")
const Player := preload("res://game/player/player.gd")
const Controls := preload("res://game/ui/room_controls.gd")
const SettingsStorage := preload("res://game/session/settings_storage.gd")
const LAYOUT := {"jump": {"at": Vector2(0.68, 0.79), "size": 1.25}}
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func expect(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("SETTINGS CHECK FAILED: ", message)


func run() -> void:
	var args := OS.get_cmdline_user_args()
	var touch := args.has("--touch-preview")
	var write := args.has("--write-settings")
	if write:
		# Legacy format: keeps old keys and missing modern keys get defaults.
		check_backup_recovery()
		var old := ConfigFile.new()
		old.set_value("controls", "mouse_sensitivity", 2.4)
		old.set_value("bindings", "jump", KEY_F6)
		old.set_value("host", "map_id", "not-a-playable-map")
		old.set_value("host", "capacity", 99)
		old.set_value("host", "infinite_magazines", true)
		old.set_value("future", "unrecognized_key", "preserve")
		expect(SettingsStorage.write(old, Path) == OK, "seed an isolated legacy config")
	var game: Node = load("res://game/session/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	var ui: Node = game.get_node("Interface")
	expect((ui.mobile != null) == touch, "selected desktop or touch mode")
	game.discovery.stop()
	if write:
		expect(is_equal_approx(game.sensitivity, 2.4), "legacy sensitivity")
		expect(is_equal_approx(game.field_of_view, Player.DEFAULT_FOV), "default FOV for legacy config")
		expect(game.graphics_quality == Graphics.default_for_phone(touch), "graphics default by platform")
		expect(has_jump_code(KEY_F6), "legacy keyboard binding")
		expect(ui._selected_host_map() == Maps.DEFAULT and ui.host_capacity.get_selected_id() == 2
			and not ui.host_unlimited.button_pressed, "removed map falls back to default room settings")
		ui.sensitivity_changed.emit(4.2)
		ui.fov_changed.emit(102.0)
		ui.graphics_changed.emit(Graphics.Preset.MEDIUM)
		Controls.assign("jump", KEY_F7)
		ui.binding_changed.emit("jump", KEY_F7)
		ui.audio_changed.emit(0.65, 0.35)
		ui.third_person_changed.emit(true)
		ui.deck.show_tab(1)
		expect(ui.deck.nickname_input.is_visible_in_tree(), "Gear profile field is visible")
		ui.deck.nickname_input.text = "?"
		ui.deck.nickname_input.text_submitted.emit(ui.deck.nickname_input.text)
		expect(game.nickname.is_empty() and ui.deck.nickname_feedback.visible, "Gear rejects and explains an invalid name")
		ui.deck.nickname_input.text = "Cosmo_17"
		ui.deck.nickname_input.text_submitted.emit(ui.deck.nickname_input.text)
		expect(game.nickname == "Cosmo_17" and ui.deck.nickname_feedback.visible, "Gear saves a validated name through the normal profile handler")
		ui.appearance_changed.emit(2, 3)
		ui.set_mobile_theme("ember")
		ui.theme_changed.emit("ember")
		ui.touch_settings_changed.emit(4.3, 1.2, 0.5)
		ui.touch_layout_changed.emit(LAYOUT.duplicate(true))
		game._set_body_expanded(true)
		var alternate_map := "fregat_fab" if Maps.has_map("fregat_fab") else Maps.DEFAULT
		game._store_host_defaults(alternate_map, 4, true, {"infinite_grenades": true, "mobile_fire": true, "regrow_limbs": true})
		ui.camera_shake_changed.emit(0.72)
		expect(game.camera_shake_dirty and game.settings_dirty, "camera shake still in debounce")
		game.notification(Node.NOTIFICATION_APPLICATION_PAUSED if touch else Node.NOTIFICATION_WM_CLOSE_REQUEST)
		expect(not game.settings_dirty, "lifecycle flush saves before debounce expires")
	else:
		expect(is_equal_approx(game.sensitivity, 4.2), "saved sensitivity")
		expect(is_equal_approx(game.field_of_view, 102.0), "saved FOV")
		expect(is_equal_approx(game.camera_shake, 0.72), "pending shake survived restart")
		expect(game.graphics_quality == Graphics.Preset.MEDIUM, "saved graphics preset")
		expect(has_jump_code(KEY_F7), "saved keyboard binding")
		expect(is_equal_approx(game.master_volume, 0.65) and is_equal_approx(game.effects_volume, 0.35), "saved audio levels")
		expect(game.third_person and game.body_expanded, "camera mode and expanded HUD")
		expect(game.nickname == "Cosmo_17" and ui.deck.nickname_input.text == game.nickname and ui.selected_color == 2 and ui.selected_headgear == 3, "saved player profile")
		expect(is_equal_approx(game.mobile.look, 4.3) and is_equal_approx(game.mobile.button_scale, 1.2)
			and is_equal_approx(game.mobile.opacity, 0.5), "saved touch settings")
		expect(game.mobile.theme == "ember" and game.mobile.layout == LAYOUT, "saved touch theme and layout")
		var alternate_map := "fregat_fab" if Maps.has_map("fregat_fab") else Maps.DEFAULT
		expect(ui._selected_host_map() == alternate_map and ui.host_capacity.get_selected_id() == 4
			and ui.host_unlimited.button_pressed, "saved room creation choices")
		var rules: Dictionary = ui.selected_host_rules()
		expect(rules.infinite_grenades and rules.mobile_fire and rules.regrow_limbs and not rules.team_mode,
			"new host switches survive a restart and don't change the mode")
	var saved := ConfigFile.new()
	expect(saved.load(Path) == OK and saved.get_value("future", "unrecognized_key", "") == "preserve",
		"unknown config keys remain after atomic writes")
	game.queue_free()
	await process_frame
	print("SETTINGS_RESTART_OK" if failures == 0 else "SETTINGS_RESTART_FAILED")
	quit(0 if failures == 0 else 1)



func check_backup_recovery() -> void:
	var backup_probe := "user://settings-recovery-test.cfg"
	var probe := ConfigFile.new()
	probe.set_value("previous", "value", 7)
	expect(SettingsStorage.write(probe, backup_probe, true) == OK, "seed backup recovery fixture")
	probe.set_value("previous", "value", 9)
	expect(SettingsStorage.write(probe, backup_probe, true) == OK, "write previous valid copy before replacing")
	# Simulate a process interrupted between removing and replacing the target.
	expect(DirAccess.remove_absolute(ProjectSettings.globalize_path(backup_probe)) == OK, "simulate interrupted replacement")
	var recovered := ConfigFile.new()
	expect(SettingsStorage.read(recovered, backup_probe) == OK and recovered.get_value("previous", "value", -1) == 7,
		"missing primary recovers last valid settings")


func has_jump_code(code: int) -> bool:
	for event: InputEvent in InputMap.action_get_events("jump"):
		if Controls.event_code(event) == code:
			return true
	return false
