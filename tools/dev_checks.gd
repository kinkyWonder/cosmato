extends SceneTree

const Lan := preload("res://game/network/lan_discovery.gd")
const Catalog := preload("res://game/items/item_catalog.gd")
const Limbs := preload("res://game/player/pilot_limbs.gd")
const Rig := preload("res://game/player/pilot_ragdoll.gd")
const Inventory := preload("res://game/items/room_inventory.gd")
const Player := preload("res://game/player/player.gd")
const Damage := preload("res://game/player/pilot_damage.gd")
const Vision := preload("res://game/player/pilot_vision.gd")
const HIT_CASE_COUNT := 5
const DiagnosticSession := preload("res://tools/diagnostic_room_session.gd")
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func expect(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("CHECK FAILED: ", message)


func run() -> void:
	var args := OS.get_cmdline_user_args()
	var game: Node = load("res://game/session/main.tscn").instantiate()
	# Use only the bundled training backdrop for deterministic collision
	# fixtures; production discovery and map validation stay unchanged.
	if args.has("--hit-diagnostics") or args.has("--round-rules"):
		game.set_script(DiagnosticSession)
	root.add_child(game)
	await process_frame
	var ui: Node = game.get_node("Interface")
	expect((ui.mobile != null) == args.has("--touch-preview"), "platform layer")
	game.discovery.stop()
	await check_menu_details(ui)
	ui.deck.show_tab(1)
	ui.deck.color_buttons[4].pressed.emit()
	ui.deck.headgear_buttons[3].pressed.emit()
	var appearance := ConfigFile.new()
	expect(appearance.load("user://settings.cfg") == OK and appearance.get_value("profile", "suit_color", -1) == 4
		and appearance.get_value("profile", "headgear", -1) == 3, "menu choices persist")
	expect(ui.deck.stage.get_node("SeatedPilot") != null and ui.selected_headgear == 3,
		"live pilot switches headgear on the equipment tab")
	ui.deck.show_tab(2)
	await process_frame
	await process_frame
	const Quality := preload("res://game/ui/render_quality.gd")
	expect(str(ProjectSettings.get_setting("application/config/name")) == "Cosmato"
		and ui.deck.brand.text.begins_with("COSMATO")
		and ui.deck.brand.text.ends_with(str(ProjectSettings.get_setting("application/config/version")).replace("-alpha.", "a")),
		"Cosmato window, lobby branding and current build number")
	var default_quality := Quality.default_for_phone(ui.mobile != null)
	var initial_quality := int(appearance.get_value("video", "graphics_quality", default_quality))
	expect(game.graphics_quality == initial_quality and ui.quality_options.selected == initial_quality,
		"startup respects saved graphics or chooses the platform default")
	ui.quality_options.item_selected.emit(Quality.Preset.LOW)
	expect(root.msaa_3d == Viewport.MSAA_DISABLED and ui.deck.stage_viewport.msaa_3d == Viewport.MSAA_DISABLED,
		"low disables MSAA in the match and independent menu viewport")
	for light in get_nodes_in_group(Quality.SHADOW_GROUP):
		expect(not light.shadow_enabled, "low disables the dynamic shadow casters")
	ui.quality_options.item_selected.emit(Quality.Preset.HIGH)
	expect(root.msaa_3d == Viewport.MSAA_4X and ui.deck.stage_viewport.msaa_3d == Viewport.MSAA_4X
		and root.positional_shadow_atlas_size == 4096,
		"high enables 4x MSAA and the larger arena shadow atlas")
	for light in get_nodes_in_group(Quality.SHADOW_GROUP):
		expect(light.shadow_enabled, "high restores the dynamic shadow casters")
	var video_config := ConfigFile.new()
	expect(video_config.load("user://settings.cfg") == OK and video_config.get_value("video", "graphics_quality", -1)
		== Quality.Preset.HIGH, "graphics choice persists")
	game._load_settings()
	expect(ui.quality_options.selected == Quality.Preset.HIGH, "saved preset is restored on profile reload")
	var had_shake_key := video_config.has_section_key("video", "camera_shake")
	var initial_shake: float = game.camera_shake
	expect(had_shake_key or is_equal_approx(initial_shake, 0.35), "older profiles get 35 percent camera shake")
	expect(ui.camera_shake_slider.is_visible_in_tree()
		and is_equal_approx(ui.camera_shake_slider.value, initial_shake)
		and (not ui.mobile or ui.camera_shake_slider.custom_minimum_size.y >= 56.0),
		"camera shake is shown in graphics/video with a touch-friendly target")
	ui.camera_shake_slider.value = 0.62
	ui.camera_shake_slider.value = 0.0
	expect(is_zero_approx(game.camera_shake) and ui.camera_shake_value.text == "0%"
		and game.camera_shake_dirty, "zero applies before the settings write")
	var shake_before_deadline := ConfigFile.new()
	expect(shake_before_deadline.load("user://settings.cfg") == OK
		and shake_before_deadline.has_section_key("video", "camera_shake") == had_shake_key
		and is_equal_approx(float(shake_before_deadline.get_value("video", "camera_shake", initial_shake)), initial_shake),
		"rapid slider changes are not written synchronously")
	await create_timer(0.42).timeout
	var shake_saved := ConfigFile.new()
	expect(shake_saved.load("user://settings.cfg") == OK and shake_saved.has_section_key("video", "camera_shake")
		and is_zero_approx(float(shake_saved.get_value("video", "camera_shake", -1.0))) and not game.camera_shake_dirty,
		"debounce flushes the latest camera shake value, including zero")
	game._load_settings()
	expect(is_zero_approx(game.camera_shake) and is_zero_approx(ui.camera_shake_slider.value),
		"zero survives profile reload")
	ui.camera_shake_slider.value = initial_shake
	game._save_settings()
	expect(ui.settings_docked and ui.deck.settings_host.is_ancestor_of(ui.settings_scroll)
		and ui.settings_scroll.size.y > 130.0, "settings are docked with the pilot still visible")
	ui.deck.settings_nav[1].pressed.emit()
	expect(ui.audio_page.is_visible_in_tree() and (not ui.mobile or ui.master_slider.custom_minimum_size.y >= 56.0),
		"sound controls remain usable with large phone sliders")
	ui.deck.show_tab(0)
	expect(not ui.settings_docked and not ui.settings_layer.visible, "return leaves settings ready for in-game pause")
	game.discovery.start_browser()
	expect(Lan.is_compatible(Lan.wire_version()), "current wire version")
	expect(Lan.is_compatible("0.15.99+net." + Lan.GAMEPLAY_PROTOCOL), "same protocol, another release")
	expect(not Lan.is_compatible("0.15.0-alpha.5"), "legacy version is not a protocol")
	expect(not Lan.is_compatible("0.15.0-alpha.6+net.1"), "old shot protocol rejected")
	expect(not Lan.is_compatible("0.15.0-alpha.6+net.2"), "old room rules protocol rejected")
	expect(not Lan.is_compatible("0.15.0-alpha.6+net.3"), "old death sequence protocol rejected")
	expect(not Lan.is_compatible("0.15.0-alpha.6+net.5"), "older combat balance protocol rejected")
	expect(not Lan.is_compatible("0.15.0-alpha.6+net.6"), "peers without cosmetic replication are rejected")
	const Pistol := preload("res://game/arena/arena_projectile.gd")
	var near := Damage.head_critical_chance(2.0, 0.20, Pistol.PISTOL)
	var medium := Damage.head_critical_chance(7.0, 0.20, Pistol.PISTOL)
	var far := Damage.head_critical_chance(20.0, 0.20, Pistol.PISTOL)
	expect(near > medium and medium > far and near < 0.50 and far < 0.075,
		"pistol headshot balance drops with game distance and stays below old rates")
	expect(Damage.head_critical_chance(2.0, 100.0, Pistol.PISTOL) < 0.67,
		"repeated head damage cannot make the pistol roll certain")
	expect(is_zero_approx(Vision.lids_at(2.0)) and Vision.lids_at(2.55) > Vision.lids_at(3.10)
		and Vision.lids_at(3.95) > Vision.lids_at(4.52), "two uneven blinks follow the floor pause")
	expect(Vision.black_at(4.65) == 0.0 and Vision.black_at(5.2) > 0.0 and Vision.black_at(Damage.CRITICAL_BLACK_AT) == 1.0,
		"final blackout rises gradually")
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
			ui._fit_hud()
			await process_frame
			var score_rect: Rect2 = ui.score_panel.get_rect()
			expect(touch.safe_override.encloses(score_rect), "score fits the safe area at %s" % dimensions)
			expect(not score_rect.intersects(ui.body_status.get_rect()), "score is clear of body status at %s" % dimensions)
			for id in ["view", "chat", "pause"]:
				var center: Vector2 = touch.centers[id]
				var nearest := center.clamp(score_rect.position, score_rect.end)
				expect(nearest.distance_to(center) >= touch.radii[id], "score is clear of %s at %s" % [id, dimensions])
			for id in ["interact", "crouch", "jump", "fire", "sprint", "aim", "drop"]:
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
			if args.has("--round-rules"):
				ui.room_refresh.pressed.emit()
				var room_id := ""
				for attempt in range(60):
					for room: Dictionary in game.discovery.rooms.values():
						if room.address == "127.0.0.1":
							room_id = room.id
							break
					if not room_id.is_empty():
						break
					await create_timer(0.05).timeout
				expect(not room_id.is_empty(), "refresh discovered the live loopback room")
				if not room_id.is_empty():
					game._join_room(room_id, 1)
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
						expect(int(player.get("headgear_id")) == 3, "selected headset replicates to both peers")
						expect(player.find_children("*", "Label3D", true, false).is_empty(),
							"no floating nickname during a match")
					expect(names.has("Check Host") and names.has("Check Guest"), "both peers have the same roster")
					break
				await create_timer(0.1).timeout
			expect(paired, "desktop and touch preview joined the same room")
			if paired:
				expect(is_equal_approx(game.local_player.camera_shake, game.camera_shake), "new players inherit the saved local preference")
				var match_shake: float = game.camera_shake
				ui.camera_shake_slider.value = 0.0
				expect(is_zero_approx(game.local_player.camera_shake), "camera shake changes on the active player")
				ui.camera_shake_slider.value = match_shake
				game._save_settings()
			if paired and args.has("--hit-diagnostics"):
				await hit_cases(game, host)
			if paired and args.has("--round-rules"):
				game.arena.log_hits = false
				await round_cases(game, host)
			if paired and (args.has("--hit-diagnostics") or args.has("--round-rules")):
				game._leave_room()
				game.queue_free()
				# Let the audio server release playback before the process exits.
				await create_timer(0.25).timeout
			elif paired:
				await create_timer(2.0).timeout
	if is_instance_valid(game):
		game.queue_free()
		await create_timer(0.20).timeout
	if failures == 0:
		print("ROOMLINK_CHECK_OK")
	quit(0 if failures == 0 else 1)


func press(game: Node, action: StringName) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	expect(game.inventory.handle_input(event), "test action accepted: " + action)
	if action == &"quick_throw":
		var released := InputEventAction.new()
		released.action = action
		expect(game.inventory.handle_input(released), "quick throw accepts the release edge")


func check_menu_details(ui: Node) -> void:
	ui.set_rooms([])
	ui.set_room_scan_state(Lan.ScanState.SEARCHING)
	expect(ui.room_list.get_item_text(0).begins_with("Ищем"), "room search message")
	ui.set_room_scan_state(Lan.ScanState.READY)
	expect(ui.room_list.get_item_text(0) == "Нет доступных серверов", "empty room search message")
	ui.set_room_scan_state(Lan.ScanState.FAILED)
	expect(ui.room_list.get_item_text(0).begins_with("Ошибка"), "failed room search message")
	var rooms: Array[Dictionary] = []
	for index in range(16):
		rooms.append({"id": str(index), "name": "Room %02d" % index, "seats": 1, "version": Lan.wire_version()})
	ui.set_rooms(rooms)
	await process_frame
	expect(ui.deck.row_buttons.size() == 16 and ui.deck.row_buttons["3"].is_visible_in_tree(),
		"real room rows have visible join buttons")
	var scrollbar: VScrollBar = ui.room_list.get_v_scroll_bar()
	ui.room_list.select(9)
	scrollbar.value = 120.0
	var before := scrollbar.value
	ui.set_room_scan_state(Lan.ScanState.SEARCHING)
	rooms[4].seats = 2
	ui.set_rooms(rooms)
	await process_frame
	expect(ui._selected_room() == "9", "refresh keeps selected room by ID")
	expect(before > 0.0 and is_equal_approx(scrollbar.value, before), "refresh keeps room list scroll")
	ui.set_rooms([])

	var body = ui.body_status
	body.wounds.fill(3)
	body.severity.resize(Limbs.PART_COUNT)
	body.severity.fill(0.9)
	body._update_report()
	ui.set_body_expanded(true)
	ui.hud.show()
	await process_frame
	await process_frame
	var page_down := InputEventKey.new()
	page_down.physical_keycode = KEY_PAGEDOWN
	page_down.pressed = true
	if ui.mobile:
		expect(body.compact_report().size() == 7 and body.report_label.get_line_count() == 7, "mobile groups all injured parts into seven readable rows")
		expect(body.report_label.size.y <= body.report_scroll.size.y and not body.scroll_report(page_down), "all phone injury rows fit without scrolling")
		body.mask = Limbs.with_loss(0, Limbs.Limb.LEFT_ARM, Limbs.Loss.WHOLE)
		expect(body.compact_report()[3].contains("Левая рука: отсутствует"), "missing limb stays explicit in the compact report")
		body.mask = 0
	else:
		expect(body.report_label.get_line_count() > body.report().size(), "long desktop injury descriptions wrap")
		expect(body.scroll_report(page_down) and body.report_scroll.scroll_vertical > 0, "desktop injury list can scroll to lower entries")
	body.wounds.fill(0)
	body.severity.clear()
	body._update_report()
	ui.set_body_expanded(false)
	ui.hud.hide()


func rendezvous(marker: String, host: bool, attempts := 120) -> bool:
	var local := FileAccess.open(marker + (".host" if host else ".guest"), FileAccess.WRITE)
	if local == null:
		return false
	local.close()
	var remote := marker + (".guest" if host else ".host")
	for attempt in range(attempts):
		if FileAccess.file_exists(remote):
			return true
		await create_timer(0.05).timeout
	return false


func wait_until(condition: Callable, attempts := 100) -> bool:
	for attempt in range(attempts):
		if condition.call():
			return true
		await create_timer(0.05).timeout
	return false


func seed_critical_hit(arena: Node) -> void:
	arena.rng.seed = 1
	for attempt in range(80):
		var state: int = arena.rng.state
		if arena.rng.randf() < 0.15:
			arena.rng.state = state
			return
	expect(false, "critical-hit test seed")


func fire_at_head(game: Node, target: Node) -> void:
	var local = game.local_player
	press(game, &"inventory_slot_2")
	expect(await wait_until(func() -> bool: return local.held_kind == Catalog.Kind.PISTOL and local.held_phase == Catalog.Phase.READY), "pistol ready for fatal-hit check")
	var head: Transform3D = target.pose.parts[Limbs.Part.HEAD].global_transform
	var aim: Vector3 = local.shot_eye().direction_to(head * Rig.PADDING[Limbs.Part.HEAD])
	local.look_yaw = atan2(-aim.x, -aim.z)
	local.look_pitch = asin(aim.y)
	local.view_yaw = local.look_yaw
	local.view_pitch = local.look_pitch
	press(game, &"inventory_throw")


func check_remote_fall(target: Node, before: Vector3) -> void:
	expect(await wait_until(func() -> bool: return target.critical and target.posture == Player.Posture.RAGDOLL),
		"other peer sees the fatal ragdoll")
	expect(await wait_until(func() -> bool:
		var torso: Vector3 = target.pose.parts[Limbs.Part.TORSO].global_position
		return torso.y < before.y - 0.30 and torso.z < before.z - 0.10), "remote ragdoll falls in the shot direction")
	expect(await wait_until(func() -> bool: return target.critical_ground_age >= 0.0), "other peer receives touchdown")
	expect(target.critical_age - target.critical_ground_age < Damage.CRITICAL_FALL_LIMIT - 0.025,
		"touchdown came from ragdoll contact before the fallback")


func check_fatal_view(game: Node) -> void:
	var pilot = game.local_player
	var life: int = pilot.arena_life
	var standing_y: float = pilot.camera.global_position.y
	if not await wait_until(func() -> bool: return pilot.critical and pilot.posture == Player.Posture.RAGDOLL, 200):
		expect(false, "local fatal ragdoll started")
		return
	var started := Time.get_ticks_msec()
	expect(not pilot.can_use_items() and pilot.blast_feedback.impairment > 0.0, "fatal shot blocks equipment and produces a brief concussion")
	expect(await wait_until(func() -> bool: return pilot.critical_ground_age >= 0.0), "host reports floor contact")
	if pilot.critical_ground_age >= 0.0:
		var camera_followed := await wait_until(func() -> bool:
			return pilot.vision.tint > 0.08 and pilot.boom_length < 0.10 and pilot.camera.global_position.y < standing_y - 0.25)
		expect(camera_followed, "local camera drops with the helmet and takes on a red tint")
		expect(pilot.vision.lids == 0.0 and pilot.vision.black == 0.0, "eyelids stay open shortly after landing")
	expect(await wait_until(func() -> bool: return pilot.vision.black > 0.99, 155), "view reaches full black before respawn")
	if pilot.vision.black > 0.99:
		expect(pilot.arena_life == life, "gear and life stay unchanged through the fade")
	expect(await wait_until(func() -> bool: return pilot.arena_life == life + 1), "automatic respawn advances life once")
	expect(Time.get_ticks_msec() - started >= 7100, "fatal sequence lasts about two seconds longer")
	expect(is_equal_approx(pilot.camera_shake, game.camera_shake), "respawn keeps the local camera shake setting")
	expect(not pilot.critical and pilot.critical_ground_age < 0.0 and not pilot.vision.overlay.visible
		and is_equal_approx(pilot.camera.fov, pilot.base_fov), "respawn restores view and clears the effect")


func round_cases(game: Node, host: bool) -> void:
	var folder := OS.get_environment("ROOMLINK_HIT_CASES_DIR")
	var inventory = game.inventory
	var arena = game.arena
	var ready := await wait_until(func() -> bool: return game.local_player != null and game.local_player.input_enabled and inventory.local_loaded >= 0)
	if not ready or folder.is_empty():
		expect(false, "room is ready for loadout checks")
		return
	var marker := folder.path_join("round")
	var cover_layout := PackedVector3Array([Vector3(9.4, 0.8, -6.0), Vector3(1.1, 1.6, 0.3)])
	game.room.set_cover(cover_layout)
	if not await rendezvous(marker + "_cover_ready", host):
		expect(false, "both clients have the cover fixture")
		return
	if host:
		arena.receive_cover_changes.rpc([Vector2i(0, 1)])
	expect(await wait_until(func() -> bool: return game.room.cover_states == PackedByteArray([1])), "host crack replicated and keeps collision")
	if not await rendezvous(marker + "_cover_cracked", host):
		expect(false, "both clients saw cracked cover")
		return
	if host:
		arena.receive_cover_changes.rpc([Vector2i(0, 2)])
	expect(await wait_until(func() -> bool: return game.room.cover_states == PackedByteArray([2])), "host breach replicated")
	expect(game.room.cover_sections[0].get_node_or_null("Solid") == null, "breach removes gameplay collision")
	if OS.get_cmdline_user_args().has("--hit-diagnostics"):
		expect(not game.local_player.critical, "nonfatal target hits do not start the death sequence")
		arena.respawn_local()
		await create_timer(0.7).timeout
	press(game, &"inventory_slot_1")
	expect(await wait_until(func() -> bool: return game.local_player.held_kind == Catalog.Kind.AUTOMATIC and game.local_player.held_phase == Catalog.Phase.READY), "automatic starts in slot one")
	var fresh := func() -> bool:
		return inventory.local_rounds == PackedInt32Array([24, 8, 3]) and inventory.local_loaded == 24 and inventory.local_spares == PackedInt32Array([24])
	expect(await wait_until(fresh), "fresh loadout: %s ammo=%s spare=%s" % [inventory.local_rounds, inventory.local_loaded, inventory.local_spares])
	expect(game.ui.slot_counts[2].text == "3" and inventory.local_kinds[2] == Catalog.Kind.MEDKIT, "three medkits in slot 3")
	if not host:
		var auto_start: int = inventory.local_rounds[0]
		Input.action_press("inventory_throw")
		await create_timer(0.52).timeout
		Input.action_release("inventory_throw")
		expect(await wait_until(func() -> bool: return inventory.local_rounds[0] <= auto_start - 2), "holding fires a burst")
		expect(inventory.local_rounds[0] >= auto_start - 5, "burst cadence is bounded")
		press(game, &"weapon_reload")
		expect(await wait_until(func() -> bool: return inventory.local_rounds[0] == 24 and inventory.local_spares.is_empty() and game.local_player.held_phase == Catalog.Phase.READY), "automatic uses its own spare")
		press(game, &"inventory_slot_2")
		expect(await wait_until(func() -> bool: return game.local_player.held_kind == Catalog.Kind.PISTOL and game.local_player.held_phase == Catalog.Phase.READY), "pistol ready")
		expect(inventory.local_spares == PackedInt32Array([8]), "rifle reload did not spend the pistol spare")
		press(game, &"inventory_throw")
		expect(await wait_until(func() -> bool: return inventory.local_loaded == 7), "guest fired one round")
		press(game, &"weapon_reload")
		expect(await wait_until(func() -> bool: return inventory.local_spares.is_empty() and game.local_player.held_phase == Catalog.Phase.READY), "guest spent spare magazine")
		press(game, &"inventory_throw")
		expect(await wait_until(func() -> bool: return inventory.local_loaded == 7), "guest used the replacement magazine")
	# Do not start the host's per-throw timeout while the other peer is
	# still performing both reloads. That setup may take more than five
	# seconds on a busy machine, even without any packet loss.
	if not await rendezvous(marker + "_ready_to_throw", host, 320):
		expect(false, "both clients ready for charge checks")
		return
	# Check the host's accepted charge count (the guest may already be
	# dropping a replicated node when the next reliable cue arrives).
	for index in range(Catalog.CHARGES_PER_LIFE):
		if host:
			var guest = game.players.get_child(1)
			var guest_id := str(guest.name).to_int()
			expect(await wait_until(func() -> bool: return inventory.equipment[guest_id].charges_used == index + 1),
				"host accepted exactly one requested hidden charge")
			expect(await wait_until(func() -> bool: return not arena.has_active_charge(guest_id), 240),
				"charge detonated on host")
		else:
			press(game, &"quick_throw")
		if not await rendezvous(marker + "_charge_%d" % index, host, 280):
			expect(false, "charge completed on both peers")
			return
		if not host:
			expect(inventory.local_rounds[2] == 3 and inventory.local_kinds[2] == Catalog.Kind.MEDKIT, "throw does not change medkit slot")
	if not host:
		press(game, &"quick_throw")
		await create_timer(0.7).timeout
	if not await rendezvous(marker + "_used", host, 520):
		expect(false, "spent-loadout checks on both peers")
		return
	if host:
		var guest = game.players.get_child(1)
		var guest_id := str(guest.name).to_int()
		expect(arena.next_charge == 4, "host spawned exactly three charges")
		var item_id: int = inventory.place_item(guest.arena_position() + Vector3(0, 0.35, -0.75), Catalog.Kind.DYNAMITE)
		await create_timer(0.5).timeout
		var item: Node3D = inventory.world_items.get(item_id)
		var eye: Vector3 = guest.arena_position() + Vector3.UP * guest.inventory_eye_height()
		await physics_frame
		expect(item != null and inventory._can_reach(eye, item), "pickup candidate in reach")
		var medkit_id: int = inventory.inventories[guest_id][2]
		inventory._pickup(guest_id, guest, inventory.inventories[guest_id], 2, item_id)
		expect(inventory.world_items.has(item_id) and inventory.inventories[guest_id][2] == medkit_id, "charge never replaces the medkit slot")
		expect(inventory.equipment[guest_id].charges_used == Catalog.CHARGES_PER_LIFE, "pickup cannot refill hidden supply")
	if not await rendezvous(marker + "_pickup", host):
		expect(false, "pickup check completed")
		return
	if host:
		expect(await wait_until(func() -> bool: return inventory.disconnected_guests.has(1)), "guest loadout retained on disconnect")
	else:
		game._leave_room()
	if not await rendezvous(marker + "_left", host):
		expect(false, "room ready to reconnect")
		return
	if not host:
		game._join_direct("127.0.0.1", 1)
		expect(await wait_until(func() -> bool: return game.local_player != null and inventory.local_loaded >= 0), "guest rejoined")
		expect(game.room.cover_states == PackedByteArray([2]) and game.room.cover_sections[0].get_node_or_null("Solid") == null,
			"late join received the breached cover snapshot")
		press(game, &"inventory_slot_2")
		expect(await wait_until(func() -> bool: return inventory.local_kinds[2] == Catalog.Kind.MEDKIT and inventory.local_rounds[2] == 3 and inventory.local_loaded == 7 and inventory.local_spares.is_empty()), "reconnect preserved consumed equipment")
	if not await rendezvous(marker + "_rejoined", host):
		expect(false, "reconnect checks completed")
		return
	var first_pistol := 0
	var rifle := 0
	if host:
		var guest = game.players.get_child(1)
		var guest_id := str(guest.name).to_int()
		first_pistol = inventory.inventories[guest_id][1]
		rifle = inventory.inventories[guest_id][0]
	else:
		press(game, &"inventory_slot_1")
		expect(await wait_until(func() -> bool: return game.local_player.held_kind == Catalog.Kind.AUTOMATIC and game.local_player.held_phase == Catalog.Phase.READY), "automatic ready before dropping")
		press(game, &"inventory_drop")
		expect(await wait_until(func() -> bool: return inventory.local_kinds[0] == Catalog.Kind.NONE), "guest dropped automatic")
		press(game, &"inventory_slot_2")
		expect(await wait_until(func() -> bool: return game.local_player.held_kind == Catalog.Kind.PISTOL and game.local_player.held_phase == Catalog.Phase.READY), "pistol ready before dropping")
		press(game, &"inventory_drop")
		expect(await wait_until(func() -> bool: return inventory.local_loaded == -1), "guest dropped both weapons")
		game.local_player.set_third_person(true)
	if not await rendezvous(marker + "_dropped", host):
		expect(false, "both peers reached the recovery check")
		return
	if host:
		var host_pilot = game.local_player
		var guest = game.players.get_child(1)
		var guest_id := str(guest.name).to_int()
		var life: int = guest.arena_life
		var torso: Vector3 = guest.pose.parts[Limbs.Part.TORSO].global_position
		expect(inventory.world_items.has(first_pistol) and inventory.world_items.has(rifle), "both spent weapons are on the floor")
		host_pilot.global_position = guest.arena_position() + Vector3(0, 0.03, 1.8)
		host_pilot.velocity = Vector3.ZERO
		seed_critical_hit(arena)
		await fire_at_head(game, guest)
		await check_remote_fall(guest, torso)
		var book = arena._book(guest_id, guest)
		arena._make_critical(guest_id, guest, book, guest_id)
		expect(arena.score == PackedInt32Array([0, 0]) and inventory.inventories[guest_id][1] == 0, "score and kit wait for death")
		expect(await wait_until(func() -> bool: return guest.arena_life == life + 1, 200), "guest automatically respawned")
		var restored: PackedInt32Array = inventory.inventories[guest_id]
		expect(restored[1] == first_pistol and restored[0] == rifle, "both original weapons returned to their slots")
		expect(not inventory.world_items.has(first_pistol) and not inventory.world_items.has(rifle), "no returned weapon remains on the floor")
		arena._respawn_peer(guest_id, life)
		expect(arena.score == PackedInt32Array([1, 0]), "one frag after confirmed death")
		var host_book = arena._book(1, host_pilot)
		arena._make_critical(1, host_pilot, host_book, 1)
		arena.respawn_local()
		var protected_life: int = host_pilot.arena_life
		expect(arena.spawn_protected(1, protected_life), "new life gets spawn protection")
		expect(not arena._point_impact({"peer": 1}, {}, 0.0),
			"damage is rejected before recording impact for a protected life")
		expect(not arena._book(1, host_pilot).damaged(), "blocked damage does not change vitals")
		arena.respawn_local()
		expect(host_pilot.arena_life == protected_life, "manual respawn cannot renew spawn protection early")
		expect(arena.score == PackedInt32Array([1, 0]), "self-inflicted death and manual respawn give no frag")
		seed_critical_hit(arena)
		game.local_player.global_position = Vector3(0, 0.03, -0.5)
	else:
		await check_fatal_view(game)
		expect(await wait_until(func() -> bool: return inventory.local_rounds == PackedInt32Array([24, 8, 3])),
			"both returned weapons are fully loaded after respawn")
		expect(game.local_player.third_person, "temporary fatal camera preserves the third-person setting")
		game.local_player.set_third_person(false)
		game.local_player.global_position = Vector3(0, 0.03, 1.3)
	game.local_player.velocity = Vector3.ZERO
	await create_timer(1.65).timeout
	if host:
		expect(not arena.spawn_protected(1, game.local_player.arena_life), "protection expires before the next fatal shot")
	if not await rendezvous(marker + "_reverse_roles", host, 220):
		expect(false, "both peers reached the reversed fatal shot")
		return
	if host:
		await check_fatal_view(game)
	else:
		var remote = game.players.get_node("1")
		var torso: Vector3 = remote.pose.parts[Limbs.Part.TORSO].global_position
		await fire_at_head(game, remote)
		await check_remote_fall(remote, torso)
		expect(await wait_until(func() -> bool: return arena.score == PackedInt32Array([1, 1]), 200), "guest receives one frag")
	var confirmed := await wait_until(func() -> bool: return arena.score == PackedInt32Array([1, 1]))
	expect(confirmed, "both peers see the same two awarded frags")
	if host:
		expect(inventory.local_rounds == PackedInt32Array([24, 8, 3]),
			"respawn restored the host's full loadout")
	else:
		expect(inventory.local_rounds == PackedInt32Array([24, 7, 3]), "the killer's shot stays spent")
	await process_frame
	expect(game.ui.score_counts[0].text == "1" and game.ui.score_counts[1].text == "1", "HUD displays both scores")
	expect(await rendezvous(marker + "_complete", host), "round checks completed on both peers")
	if failures == 0:
		print("ROOMLINK_ROUND_RULES_OK")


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
			var wall_x := -1.02 if scenario == 2 else 0.0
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
						request.item, request.look, request.shot_id, request.pose_tick, {})
		elif walking:
			Input.action_press("move_right")
		await create_timer(1.0).timeout
		Input.action_release("move_right")
		if shooter:
			expect(game.inventory.local_loaded == Catalog.MAGAZINE - scenario - 1, "one round spent per accepted shot")
		if not await rendezvous(marker + "_done", host):
			expect(false, "both peers finished case %d" % index)
			return
