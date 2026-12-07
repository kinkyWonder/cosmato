extends SceneTree

const Lan := preload("res://game/network/lan_discovery.gd")
const Catalog := preload("res://game/items/item_catalog.gd")
const Limbs := preload("res://game/player/pilot_limbs.gd")
const Rig := preload("res://game/player/pilot_ragdoll.gd")
const Inventory := preload("res://game/items/room_inventory.gd")
const HIT_CASE_COUNT := 5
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
	expect(not Lan.is_compatible("0.15.0-alpha.6+net.1"), "old shot protocol rejected")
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
			if paired and args.has("--hit-diagnostics"):
				await hit_cases(game, host)
				game._leave_room()
				await process_frame
			elif paired:
				await create_timer(2.0).timeout
	if failures == 0:
		print("ROOMLINK_CHECK_OK")
	quit(0 if failures == 0 else 1)


func press(game: Node, action: StringName) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	expect(game.inventory.handle_input(event), "test action accepted: " + action)


func rendezvous(marker: String, host: bool) -> bool:
	var local := FileAccess.open(marker + (".host" if host else ".guest"), FileAccess.WRITE)
	if local == null:
		return false
	local.close()
	var remote := marker + (".guest" if host else ".host")
	for attempt in range(120):
		if FileAccess.file_exists(remote):
			return true
		await create_timer(0.05).timeout
	return false


func hit_cases(game: Node, host: bool) -> void:
	var folder := OS.get_environment("ROOMLINK_HIT_CASES_DIR")
	var local = game.local_player
	var other: Node3D
	for player in game.players.get_children():
		if player != local:
			other = player
	for attempt in range(100):
		if local.input_enabled:
			break
		await create_timer(0.05).timeout
	if folder.is_empty() or not local.input_enabled or other == null:
		expect(false, "hit diagnostics are ready on both peers")
		return
	press(game, &"inventory_slot_2")
	for index in range(HIT_CASE_COUNT * 2):
		var shooter := host == (index < HIT_CASE_COUNT)
		var scenario := index % HIT_CASE_COUNT
		var walking := scenario in [1, 2, 4]
		var marker := folder.path_join("shot_%d" % index)
		var layout := PackedVector3Array()
		if scenario == 2 or scenario == 3:
			var wall_x := -0.95 if scenario == 2 else 0.0
			layout = PackedVector3Array([Vector3(wall_x, 1, 1), Vector3(2, 2, 0.35)])
		game.room.set_cover(layout)
		local.global_position = Vector3(0, 0.03, 3.8) if shooter else Vector3(-1.35 if walking else 0.0, 0.03, -3.8)
		local.velocity = Vector3.ZERO
		local.look_yaw = 0.0
		local.look_pitch = 0.0
		await create_timer(0.7).timeout
		if not await rendezvous(marker + "_ready", host):
			expect(false, "both peers reached case %d" % index)
			return
		if host and index == 0:
			var latest: int = game.arena.host_pose_history.back().tick
			expect(not game.arena._host_pose_at(local, latest).is_empty(), "current-life pose retained")
			expect(game.arena._host_pose_at(local, latest - 60).is_empty(), "expired pose ignored")
			expect(game.arena._host_pose_at(local, latest + 60).is_empty(), "future pose ignored")
			expect(game.arena._host_pose_at(local, NAN).is_empty(), "invalid pose ignored")
		if shooter:
			if walking:
				for attempt in range(105):
					if other.position.x >= 0.13:
						break
					await physics_frame
				expect(other.position.x >= 0.13, "target reached the lateral firing point")
			var pose: Transform3D = other.pose.parts[Limbs.Part.TORSO].global_transform
			var aim: Vector3 = local.shot_eye().direction_to(pose * Rig.PADDING[Limbs.Part.TORSO])
			local.look_yaw = atan2(-aim.x, -aim.z)
			local.look_pitch = asin(aim.y)
			local.view_yaw = local.look_yaw
			local.view_pitch = local.look_pitch
			expect(local.held_phase == Catalog.Phase.READY, "pistol is equipped")
			var delay_request := scenario == 4 and not host
			if delay_request:
				game.inventory.set_physics_process(false)
			press(game, &"inventory_throw")
			if delay_request:
				await create_timer(0.035).timeout
				game.inventory.set_physics_process(true)
			if scenario == 0:
				var request: Dictionary = game.inventory.local_actions.back()
				await create_timer(0.55).timeout
				# Replay after the normal cooldown so the ID check has to reject it.
				if host:
					game.inventory._apply_action(1, request.life, Inventory.Action.USE, request.slot,
						request.item, request.look, request.shot_id, request.pose_tick)
				else:
					game.inventory.request_action.rpc_id(1, request.life, Inventory.Action.USE, request.slot,
						request.item, request.look, request.shot_id, request.pose_tick)
		elif walking:
			Input.action_press("move_right")
		await create_timer(1.0).timeout
		Input.action_release("move_right")
		if shooter:
			expect(game.inventory.local_loaded == Catalog.MAGAZINE - scenario - 1, "one round spent per accepted shot")
		if not await rendezvous(marker + "_done", host):
			expect(false, "both peers finished case %d" % index)
			return
