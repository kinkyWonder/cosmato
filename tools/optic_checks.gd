extends SceneTree

const Player := preload("res://game/player/player.gd")
const Catalog := preload("res://game/items/item_catalog.gd")
const Controls := preload("res://game/ui/room_controls.gd")
const Touch := preload("res://game/mobile/touch_controls.gd")

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func expect(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("CHECK FAILED: ", message)


func frames(count: int) -> void:
	for i in range(count):
		await physics_frame
		await process_frame


func display_box(region: Vector3, at: Vector3, color: Color) -> void:
	var model := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = region
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	box.material = material
	model.mesh = box
	model.position = at
	root.add_child(model)


func mouse_aim(pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT
	event.pressed = pressed
	Input.parse_input_event(event)


func tap_aim(touch: Control) -> void:
	for pressed in [true, false]:
		var event := InputEventScreenTouch.new()
		event.index = 4
		event.position = touch.get_global_transform() * touch.centers.aim
		event.pressed = pressed
		root.push_input(event, true)


func count_green(image: Image, from: Vector2i, to: Vector2i) -> int:
	var pixels := 0
	for point_y in range(from.y, to.y):
		for point_x in range(from.x, to.x):
			var color := image.get_pixel(point_x, point_y)
			if color.g > 0.48 and color.r < 0.35 and color.b < 0.40:
				pixels += 1
	return pixels


func run() -> void:
	var floor_body := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var floor_shape := BoxShape3D.new()
	floor_shape.size = Vector3(150, 0.5, 150)
	collider.shape = floor_shape
	floor_body.add_child(collider)
	floor_body.position.y = -0.25
	root.add_child(floor_body)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-35, 40, 0)
	root.add_child(light)
	var rim_light := DirectionalLight3D.new()
	rim_light.rotation_degrees = Vector3(-20, 180, 0)
	rim_light.light_energy = 0.3
	root.add_child(rim_light)

	var player := preload("res://game/player/player.tscn").instantiate() as Player
	player.position.y = 0.05
	root.add_child(player)
	player.held_kind = Catalog.Kind.RIFLE
	player.held_phase = Catalog.Phase.READY
	player.input_enabled = true
	player.set_base_fov(83)
	display_box(Vector3(0.90, 0.90, 0.15), Vector3(0, 1.57, -14), Color(0.05, 0.96, 0.12))
	display_box(Vector3(3.0, 3.0, 0.3), Vector3(-7.3, 5.3, -15), Color(0.94, 0.52, 0.25))

	var touch: Control
	if Controls.touch_preview():
		Controls.touch_active = true
		touch = Touch.new()
		root.add_child(touch)
		touch.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		touch.set_state(true, false)
	await frames(9)

	expect(not player.optic.lens.visible and player.optic.feed == null, "unaimed view has no active or allocated feed")
	expect(player.is_on_floor(), "test pilot settled on fixture floor")
	var rendering := DisplayServer.get_name() != "headless"
	var hip_image: Image
	if rendering:
		await RenderingServer.frame_post_draw
		hip_image = root.get_texture().get_image()

	if touch:
		tap_aim(touch)
	else:
		mouse_aim(true)
	await frames(ceili(Catalog.aim_seconds(Catalog.Kind.RIFLE) * 60) + 6)
	var feed := player.optic.feed
	var glass := player.optic.lens
	expect(feed != null and glass.visible, "actual aim input opens the eyepiece")
	if not feed:
		quit(1)
		return
	var camera := player.optic.lens_camera
	expect(feed.world_3d == root.world_3d and feed.render_target_update_mode == SubViewport.UPDATE_ALWAYS, "renders the actual arena only on aim")
	expect(root.get_camera_3d() == player.camera and is_equal_approx(player.camera.fov, 83), "primary camera and configured FOV remain unchanged")
	expect((camera.cull_mask & player.optic.HELD_VIEW_LAYER) == 0, "lens camera does not render first-person limbs/items")
	expect(feed.size.x == (224 if touch else 384) and feed.size.x == feed.size.y, "touch uses the cheaper square render target")
	expect(player.shot_eye().distance_to(camera.global_position) < 0.005, "render center starts at the same eyes as fire")
	var angles := player.aim_look()
	var forward := -Basis.from_euler(Vector3(angles.y, angles.x, 0)).z
	expect((-camera.global_basis.z).dot(forward) > 0.99999, "reticle is centered on the same game aim direction")
	var center := root.get_visible_rect().size * 0.5
	expect((glass.position + glass.size * 0.5).distance_to(center) < 5 and glass.size.x > 40,
		"settled rifle shows a meaningful circular aperture centered near the player's gaze")
	if rendering:
		await RenderingServer.frame_post_draw
		var scoped := root.get_texture().get_image()
		var mid := Vector2i(scoped.get_size() / 2)
		var search := Vector2i(70, 70)
		var plain_green := count_green(hip_image, mid - search, mid + search)
		var scoped_green := count_green(scoped, mid - search, mid + search)
		expect(plain_green > 0 and scoped_green > plain_green * 2, "OpenGL composite visibly magnifies the live arena target")
		var sample := Vector2i(int(scoped.get_width() * 0.28), int(scoped.get_height() * 0.36))
		expect(hip_image.get_pixelv(sample).is_equal_approx(scoped.get_pixelv(sample)), "pixels well outside the lens retain their original world view")
		var path := OS.get_environment("COSMATO_OPTIC_CAPTURE")
		if not path.is_empty():
			scoped.save_png(path)
			hip_image.save_png(path.trim_suffix(".png") + "-hip.png")

	var bolt := player.held_view.item.get_node("Bolt") as Node3D
	var bolt_rest := bolt.transform
	expect(not bolt.visible and player.held_view.eye_cup.is_visible_in_tree(), "local scope shows sealed near shell instead of naked bolt")
	player.pistol_kick(Catalog.shot_kick(Catalog.Kind.RIFLE), Catalog.Kind.RIFLE)
	await frames(roundi(Catalog.RIFLE_INTERVAL * 0.47 * 60))
	expect(not bolt.transform.is_equal_approx(bolt_rest), "actual rifle shot presents the authored bolt cycle")
	expect(glass.visible and feed.render_target_update_mode == SubViewport.UPDATE_ALWAYS,
		"rifle bolt animation keeps aimed optic rendering")
	await frames(roundi(Catalog.RIFLE_INTERVAL * 0.64 * 60))
	expect(bolt.transform.is_equal_approx(bolt_rest) and glass.visible, "rifle bolt returns to rest while aim stays active")

	var before := glass.position
	Input.action_press("move_right")
	await frames(12)
	var sway := absf((glass.position - before).x) + absf((glass.position - before).y)
	Input.action_release("move_right")
	expect(sway > 0.7, "movement displaces the optic glass instead of freezing it to the HUD")

	player.set_third_person(true)
	await frames(5)
	expect(not glass.visible and feed.render_target_update_mode == SubViewport.UPDATE_DISABLED,
		"third person disables the feed instead of overlaying unrelated optics")
	player.set_third_person(false)
	if touch:
		tap_aim(touch)
		Controls.release_touch()
	else:
		mouse_aim(false)
	await frames(20)
	expect(not glass.visible and feed.render_target_update_mode == SubViewport.UPDATE_DISABLED,
		"release/untoggle disables the extra render and hides the lens")
	await frames(12)
	expect(bolt.visible and not player.held_view.eye_cup.visible, "return to full animated body on release")
	if touch:
		tap_aim(touch)
	else:
		mouse_aim(true)
	await frames(32)
	expect(glass.visible and not bolt.visible and player.held_view.eye_cup.visible, "repeated ADS restores the complete shroud")
	if touch:
		tap_aim(touch)
		Controls.release_touch()
	else:
		mouse_aim(false)
	await frames(30)
	player.set_base_fov(53)
	expect(is_equal_approx(player.camera.fov, 53), "settings continue to set the outside world FOV")
	if failures == 0:
		print("optic checks passed (", "touch" if touch else "mouse", ", ", "OpenGL" if rendering else "headless", ")")
	quit(1 if failures else 0)
