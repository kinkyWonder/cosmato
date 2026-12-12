extends SceneTree

const Models := preload("res://game/player/models.gd")
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("GEAR PALETTE FAILED: ", message)


func _run() -> void:
	var game: Node = load("res://game/session/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.discovery.stop()
	var ui: Node = game.get_node("Interface")
	var deck: Control = ui.deck
	_expect(deck.is_touch == OS.get_cmdline_user_args().has("--touch-preview"), "selected desktop or touch mode")
	deck.tabs[1].pressed.emit()
	_expect(deck.gear_page.visible, "Gear tab opened through its own button")
	deck.locker_button.pressed.emit()
	_expect(deck.locker.visible and deck.slot_rows[0].visible, "Locker opens on pilot appearance")
	for avatar in range(Models.AVATAR_COUNT):
		deck.avatar_buttons[avatar].pressed.emit()
		for color in range(Models.COLORS.size()):
			var button: Button = deck.color_buttons[color]
			button.pressed.emit()
			_expect(ui.selected_avatar == avatar and ui.selected_color == color,
				"actual buttons select avatar %d and color %d" % [avatar, color])
			var title := Models.avatar_color_name(color, avatar)
			_expect(button.text == "✓  " + title and button.tooltip_text == title, "button name and selection")
			var expected := Models.avatar_albedo(color, avatar)
			for state in ["normal", "hover", "pressed", "hover_pressed"]:
				var style := button.get_theme_stylebox(state) as StyleBoxFlat
				_expect(style != null and style.bg_color.is_equal_approx(expected), "this color stays in " + state)
			var text_luminance := button.get_theme_color("font_color").srgb_to_linear().get_luminance()
			var swatch_luminance := expected.srgb_to_linear().get_luminance()
			_expect((swatch_luminance + 0.05) / (text_luminance + 0.05) >= 4.5, "color label contrast")
			var surface_count := 0
			var rig: Node = deck.stage.get_node("SeatedPilot/AvatarRig")
			for mesh: MeshInstance3D in rig._segments.values():
				for slot in range(mesh.mesh.get_surface_count()):
					var material := mesh.get_surface_override_material(slot) as StandardMaterial3D
					if material.resource_name.to_lower() in ["suit", "skin"]:
						surface_count += 1
						_expect(material.albedo_color.is_equal_approx(expected), "displayed rig uses the swatch's base color")
			_expect(surface_count > 0, "currently displayed rig has a suit or skin")
	game.queue_free()
	# --fixed-fps can finish hundreds of simulated frames between
	# mixer callbacks. Give the real audio thread time to release voices.
	await process_frame
	var drain_by := Time.get_ticks_msec() + 260
	while Time.get_ticks_msec() < drain_by:
		OS.delay_msec(4)
		await process_frame
	await process_frame
	if failures == 0:
		print("GEAR_PALETTE_OK: both avatars, all twelve selections and all four direct button states")
	quit(1 if failures else 0)
