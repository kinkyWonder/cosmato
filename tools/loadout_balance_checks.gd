extends SceneTree

const Catalog := preload("res://game/items/item_catalog.gd")
const Inventory := preload("res://game/items/room_inventory.gd")
const Player := preload("res://game/player/player.gd")
const Controls := preload("res://game/ui/room_controls.gd")
const Touch := preload("res://game/mobile/touch_controls.gd")
const Projectile := preload("res://game/arena/arena_projectile.gd")
const Damage := preload("res://game/player/pilot_damage.gd")
const L := preload("res://game/network/lan_discovery.gd")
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


func tap_aim(touch: Control) -> void:
	for pressed in [true, false]:
		var event := InputEventScreenTouch.new()
		event.index = 4
		event.position = touch.get_global_transform() * touch.centers.aim
		event.pressed = pressed
		root.push_input(event, true)


func run() -> void:
	var p := Catalog.Kind.PISTOL
	var a := Catalog.Kind.AUTOMATIC
	var r := Catalog.Kind.RIFLE
	var c := Catalog.Kind.COMPACT
	expect(Catalog.aim_seconds(p) < Catalog.aim_seconds(c) and Catalog.aim_seconds(c) < Catalog.aim_seconds(a)
		and Catalog.aim_seconds(a) < Catalog.aim_seconds(r), "pistol → compact → automatic → rifle ADS time")
	expect(Catalog.fire_interval(c) < Catalog.fire_interval(a) and is_equal_approx(Catalog.fire_interval(r), 1.4),
		"compact is fastest and rifle pauses for 1400 ms")
	expect(Catalog.shot_kick(c) > Catalog.shot_kick(a),
		"compact kicks more than the automatic")
	var compact := Inventory._profile(c)
	var pistol := Inventory._profile(p)
	for distance in range(0, 29):
		var cd := Damage.point_amount(compact, {"energy": compact.energy * Projectile.damage_scale(distance, compact.range)})
		var pd := Damage.point_amount(pistol, {"energy": pistol.energy * Projectile.damage_scale(distance, pistol.range)})
		expect(cd < pd, "compact damage per hit is below pistol at all shared distances")
		expect(Damage.head_critical_chance(distance, 0.0, compact) < Damage.head_critical_chance(distance, 0.0, pistol),
			"compact head critical chance is lower than the pistol too")
	var basis := Basis.from_euler(Vector3(0.13, 1.06, 0.0))
	var rifle_hip_outliers := 0
	for id in range(1, 200):
		expect(Inventory.shot_direction(basis, r, true, id, 42).is_equal_approx(-basis.z),
			"rifle through its optic has no extra random spread")
		var hip := Inventory.shot_direction(basis, r, false, id, 42)
		var hip_error := hip.angle_to(-basis.z)
		expect(hip_error < deg_to_rad(16.0) and hip.is_equal_approx(Inventory.shot_direction(basis, r, false, id, 42)),
			"rifle hip spread is bounded and deterministic")
		if hip_error > deg_to_rad(7.0):
			rifle_hip_outliers += 1
		expect(Inventory.shot_direction(basis, c, true, id, 42).angle_to(-basis.z)
			<= Inventory.shot_direction(basis, c, false, id, 42).angle_to(-basis.z) + 0.0001,
			"compact aims more tightly than hipfire")
	expect(rifle_hip_outliers > 100, "most rifle hip shots deviate at least seven screen-angle degrees")
	expect(not L.is_compatible("0.15.0-alpha.16+net.15"), "incompatible gameplay versions do not connect")
	var gun := Catalog.build(a)
	var compact_gun := Catalog.build(c)
	expect(gun.has_node("Collimator") and not compact_gun.has_node("Collimator"), "only the automatic has a collimator model")
	gun.free()
	compact_gun.free()

	var floor_body := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80, 1, 80)
	collider.shape = box
	floor_body.add_child(collider)
	floor_body.position.y = -0.5
	root.add_child(floor_body)
	var pilot := preload("res://game/player/player.tscn").instantiate() as Player
	pilot.position.y = 0.04
	root.add_child(pilot)
	pilot.held_kind = a
	pilot.held_phase = Catalog.Phase.READY
	pilot.input_enabled = true
	pilot.set_camera_shake(0)
	var touch: Control
	if Controls.touch_preview():
		Controls.touch_active = true
		touch = Touch.new()
		root.add_child(touch)
		touch.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		touch.set_state(true, false)
	await frames(9)
	expect(not pilot.optic.red_dot.visible, "no red dot before aiming")
	if touch:
		tap_aim(touch)
	else:
		Input.action_press("weapon_aim")
	await frames(20)
	for fov in [37.0, 77.0, 117.0]:
		pilot.set_base_fov(fov)
		await frames(4)
		expect(pilot.optic.red_dot.visible and pilot.optic.feed == null, "true 1x dot visible at FOV %s without another render target" % fov)
		expect(is_equal_approx(pilot.camera.fov, fov), "collimator does not change primary FOV")
		var center := root.get_visible_rect().get_center()
		expect((pilot.optic.red_dot.position + pilot.optic.red_dot.size * 0.5).distance_to(center) < 2.0,
			"collimator dot matches the steady aim point")
	if DisplayServer.get_name() != "headless":
		var path := OS.get_environment("COSMATO_BALANCE_CAPTURE")
		if not path.is_empty():
			pilot.set_base_fov(77)
			await frames(3)
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(path)
	pilot.third_person = true
	await frames(5)
	expect(not pilot.optic.red_dot.visible, "the world model is visible but the local dot hides in third person")
	if touch:
		tap_aim(touch)
	else:
		Input.action_release("weapon_aim")
	print("COSMATO_LOADOUT_BALANCE_OK" if failures == 0 else "COSMATO_LOADOUT_BALANCE_FAILED")
	quit(0 if failures == 0 else 1)
