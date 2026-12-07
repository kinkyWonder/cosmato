extends SceneTree

const Main := preload("res://game/session/main.tscn")
const Layout := preload("res://game/mobile/touch_layout.gd")

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func expect(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func run() -> void:
	var game := Main.instantiate()
	root.add_child(game)
	await process_frame
	await process_frame
	var mobile: Node = game.ui.mobile
	if not mobile:
		push_error("Missing touch UI")
		quit(1)
		return
	var touch: Control = mobile.touch
	game.ui.deck.show_tab(2)
	game.ui._show_docked_page(mobile.page)
	expect(mobile.page.visible, "touch settings can open from the deck")
	mobile.set_layout({})
	var fire_default: Vector2 = touch.centers.fire
	var interact_default: Vector2 = touch.centers.interact
	expect(fire_default.x < interact_default.x and fire_default.y < interact_default.y, "fire and interact swap default positions")
	expect(touch.icon_name("interact") == "interact" and touch.icon_name("fire") == "fire", "new icons assigned")

	mobile.open_editor()
	await process_frame
	await process_frame
	var editor: Control = mobile.editor
	var region: Rect2 = editor.preview_region()
	expect(editor.visible and region.has_area(), "real editor opens")
	expect(editor.canvas.size.is_equal_approx(root.get_visible_rect().size), "preview fills the viewport, not a nested card")
	expect(region.is_equal_approx(touch.safe_rect()), "fullscreen preview uses the same safe area as gameplay")
	expect(region.encloses(editor.toolbar.get_rect()), "editor controls are inside the safe area")
	expect(editor.preview_bounds("fire").get_center().is_equal_approx(fire_default), "default preview uses real fire coordinates")
	editor.size_toggle.pressed.emit()
	expect(editor.size_tools.visible, "size control opens in-screen")
	await process_frame
	expect(region.encloses(editor.toolbar.get_rect()), "size controls remain in the safe area")
	editor.preview_toggle.pressed.emit()
	await process_frame
	expect(editor.grip_mode and not editor.size_tools.visible and not editor.edit_tools.visible
		and editor.toolbar.size.x < 185.0, "grip mode leaves only a small return button")
	expect(not editor.toolbar.get_rect().intersects(editor.preview_bounds("score")), "return control clears the score")
	expect(editor._press(20, editor.preview_bounds("stick").get_center())
		and editor._press(21, editor.preview_bounds("fire").get_center()), "grip preview accepts two simulated fingers")
	expect(editor.grip_elements.get(20) == "stick" and editor.grip_elements.get(21) == "fire",
		"grip check hits the correct elements at actual gameplay positions")
	editor._release(20)
	editor._release(21)
	expect(editor.draft.is_empty(), "grip preview never rearranges the draft")
	editor.preview_toggle.pressed.emit()
	await process_frame
	expect(not editor.grip_mode and editor.edit_tools.visible, "return leaves grip mode")
	expect(editor.defaults.size() == Layout.LABELS.size(), "all HUD controls and widgets are selectable")
	var fire_center: Vector2 = editor.preview_bounds("fire").get_center()
	expect(editor.begin_move(3, fire_center), "touch drag begins")
	editor.drag_to(region.position + region.size * Vector2(0.61, 0.39))
	editor.end_move(3)
	editor.resize_selected(1.40)
	expect(touch.centers.fire.is_equal_approx(fire_default), "live controls are not modified before save")
	editor.draft.stick = {"at": Vector2(0.65, 0.72), "size": 0.85}
	editor.draft.hotbar = {"at": Vector2(0.35, 0.76), "size": 0.80}
	editor.draft.reticle = {"at": Vector2(0.30, 0.60), "size": 1.35}
	editor.draft.score = {"at": Vector2(0.35, 0.38), "size": 1.20}
	editor._refresh_geometry()
	var sampled_fire: Rect2 = editor.preview_bounds("fire")
	var sampled_hotbar: Rect2 = editor.preview_bounds("hotbar")
	editor.save()
	await process_frame
	expect(not editor.visible and not fire_default.is_equal_approx(touch.centers.fire), "commit applies resized and moved fire")
	expect(touch.centers.interact.is_equal_approx(interact_default), "interact does not move when fire is edited")
	expect(sampled_fire.get_center().is_equal_approx(touch.centers.fire)
		and is_equal_approx(sampled_fire.size.x * 0.5, touch.radii.fire), "custom attack geometry matches gameplay")
	var hot_transform: Transform2D = game.ui.hotbar.get_global_transform_with_canvas()
	expect(sampled_hotbar.position.is_equal_approx(hot_transform.origin)
		and sampled_hotbar.size.is_equal_approx(hot_transform * game.ui.hotbar.size - hot_transform.origin),
		"dependent slot geometry matches gameplay")
	expect(is_equal_approx(game.ui.hotbar.scale.x, 0.80), "slot bar scales independently")
	expect(is_equal_approx(game.ui.score_panel.scale.x, 1.20), "score scales independently")
	expect(not mobile.layout_overrides.reticle.has("at"), "reticle stays centrally aligned")
	expect(is_equal_approx(game.ui.aim_dot.scale.x, 1.35), "reticle size applies")

	game.ui.hud.show()
	game.ui.hotbar.show()
	await process_frame
	touch.set_state(true, false)
	expect(touch._touch_began(5, touch.stick_home) and touch.stick_finger == 5, "joystick hit follows its custom placement")
	touch._touch_ended(5)
	for index in range(game.ui.hotbar.get_child_count()):
		var slot: Control = game.ui.hotbar.get_child(index)
		var center: Vector2 = touch.get_global_transform().affine_inverse() * (slot.get_global_transform() * (slot.size * 0.5))
		expect(touch.slot_at(center) == index, "slot touch hit follows resized bar")
	touch.set_state(false, false)

	var saved := ConfigFile.new()
	expect(saved.load("user://settings.cfg") == OK, "saved config loads")
	var snapshot: Dictionary = saved.get_value("touch", "layout", {})
	expect(snapshot == mobile.layout_overrides, "all positions persist")
	mobile.open_editor()
	await process_frame
	editor.reset_draft()
	editor.close()
	expect(snapshot == mobile.layout_overrides, "cancel after reset keeps previous layout")
	mobile.set_layout({})
	game._load_settings()
	expect(snapshot == mobile.layout_overrides, "layout restored from disk")

	touch.safe_override = Rect2(Vector2(24, 28), Vector2(600, 420))
	mobile.set_layout({"fire": {"at": Vector2(1.0, 0.0), "size": 1.65}})
	var safe: Rect2 = touch.safe_rect()
	var radius: float = touch.radii.fire
	var used := Rect2(touch.centers.fire - Vector2.ONE * radius, Vector2.ONE * 2.0 * radius)
	expect(safe.encloses(used), "large edge button stays inside safe area")
	expect(Layout.sanitize({"bogus": {"size": 2.0}, "fire": {"at": Vector2(INF, 2.0), "size": INF}}).is_empty(),
		"invalid entries ignored")
	mobile.open_editor()
	await process_frame
	expect(editor.preview_region().is_equal_approx(safe), "cutout stays visible without shrinking the preview")
	expect(editor.preview_bounds("fire").is_equal_approx(used), "cutout preview matches resized edge control")
	editor.reset_draft()
	editor.save()
	expect(mobile.layout_overrides.is_empty(), "reset and save restores default controls")
	game.discovery.stop()
	game.queue_free()
	await process_frame
	print("COSMATO_TOUCH_LAYOUT_OK" if failures == 0 else "COSMATO_TOUCH_LAYOUT_FAILED")
	quit(0 if failures == 0 else 1)
