extends SceneTree

const Lan := preload("res://game/network/lan_discovery.gd")
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func expect(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("CHECK FAILED: ", message)


func run() -> void:
	var game: Node = load("res://game/session/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	var args := OS.get_cmdline_user_args()
	var ui: Node = game.get_node("Interface")
	expect((ui.mobile != null) == args.has("--touch-preview"), "platform layer")
	expect(Lan.is_compatible(Lan.wire_version()), "current wire version")
	expect(Lan.is_compatible("0.15.99+net." + Lan.GAMEPLAY_PROTOCOL), "same protocol, another release")
	expect(not Lan.is_compatible("0.15.0-alpha.5"), "legacy version is not a protocol")
	expect(not Lan.is_compatible("0.15.0+net.999"), "different protocol rejected")
	var browser := Lan.new()
	expect(browser._receive_room("roomlink/2|0123456789abcdef|1|" + Lan.wire_version(), "127.0.0.1", 1), "discovery response parses")
	var record: Dictionary = browser.rooms.get("0123456789abcdef", {})
	expect(Lan.is_compatible(str(record.get("version", ""))), "discovery advertises the current protocol")
	browser.free()
	if ui.mobile:
		ui.touch.safe_override = Rect2(20, 32, 700, 620)
		ui.mobile.fit_menus()
		await process_frame
		await process_frame
		expect(is_equal_approx(ui.main_menu.position.y, 32.0), "top safe inset remains with keyboard closed")
		expect(is_equal_approx(ui.settings_layer.position.y, 32.0), "settings also respect safe inset")
		for dimensions: Vector2 in [Vector2(640, 680), Vector2(700, 700), Vector2(1050, 675), Vector2(1500, 670)]:
			var touch = ui.touch
			touch.safe_override = Rect2(Vector2.ZERO, dimensions)
			touch.configure(1.5, 0.75)
			touch.layout()
			for id in ["pickup", "crouch", "jump", "fire", "sprint", "aim", "reload", "drop"]:
				var distance: float = touch.stick_home.distance_to(touch.centers[id])
				expect(distance > touch.stick_radius() + touch.radii[id] * 1.12, "joystick clear of %s at %s" % [id, dimensions])
		game._set_touch_settings(2.2, 1.1, 0.55)
		var saved := ConfigFile.new()
		expect(saved.load("user://settings.cfg") == OK, "saved settings parse")
		expect(is_equal_approx(float(saved.get_value("touch", "look_sensitivity", 0.0)), 2.2), "touch settings survive a read-back")
	if args.has("--host") or args.has("--guest"):
		var host := args.has("--host")
		var role := "Host" if host else "Guest"
		game._set_nickname("Check " + role)
		if host:
			game._host_room(0)
			expect(int(game.session) == 1, "host started; UDP 7000/7001 must be free")
			if failures == 0:
				print("HOST_READY")
		else:
			game._join_direct("127.0.0.1", 1)
		if failures == 0:
			var paired := false
			for i in range(120):
				if game.local_player != null and game.get_node("Players").get_child_count() == 2:
					paired = true
					var names := PackedStringArray()
					for player in game.get_node("Players").get_children():
						names.append(str(player.get("net_nickname")))
					expect(names.has("Check Host") and names.has("Check Guest"), "both peers have the same roster")
					break
				await create_timer(0.1).timeout
			expect(paired, "direct join between desktop and touch preview")
			if paired:
				await create_timer(2.0).timeout
	if failures == 0:
		print("ROOMLINK_CHECK_OK")
	quit(0 if failures == 0 else 1)
