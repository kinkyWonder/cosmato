extends SceneTree

const Catalog := preload("res://game/items/item_catalog.gd")
const Inventory := preload("res://game/items/room_inventory.gd")
const Lan := preload("res://game/network/lan_discovery.gd")
var failures := 0


func expect(condition: bool, details: String) -> void:
	if not condition:
		failures += 1
		printerr("CHECK FAILED: ", details)


func _initialize() -> void:
	var basis := Basis.from_euler(Vector3(0.1, 1.1, 0))
	var ahead := -basis.z
	var automatic := Catalog.Kind.AUTOMATIC
	expect(is_equal_approx(Catalog.fire_interval(automatic), 7.0 / 60.0), "automatic cadence is seven simulation ticks")
	expect(is_equal_approx(Catalog.fire_interval(Catalog.Kind.PISTOL), 0.23), "pistol cadence untouched")
	expect(Catalog.AUTOMATIC_CAMERA_KICK < 0.95 and Catalog.AUTOMATIC_CAMERA_KICK > 0.84, "small recoil reduction")
	const Player := preload("res://game/player/player.gd")
	const Motion := preload("res://game/items/item_motion.gd")
	const Quality := preload("res://game/ui/render_quality.gd")
	expect(is_equal_approx(Quality.desktop_scale(Vector2(1920, 1080)), 1.2)
		and is_equal_approx(Quality.desktop_scale(Vector2(3840, 2160)), 1.0), "PC AA scales down extra work on 4K monitors")
	expect(Player.shot_motion(1, 1, 1, 0) == Vector2.ZERO and Player.shot_motion(1, 1, 1, 1).length() < 0.012,
		"shake slider mutes camera motion, ADS is gentle at max shake")
	for kind in Catalog.ART:
		var obj := Catalog.build(kind, 1)
		var dot := obj.get_node("Collimator") as Node3D
		var foot := dot.get_node("Plinth") as MeshInstance3D
		var bridge := (dot.transform * foot.transform) * foot.get_aabb()
		var contact := false
		for mesh: MeshInstance3D in obj.find_children("*", "MeshInstance3D", true, false):
			if dot.is_ancestor_of(mesh):
				continue
			var pose := mesh.transform
			var parent := mesh.get_parent()
			while parent != obj and parent.visible:
				pose = parent.transform * pose
				parent = parent.get_parent()
			if parent == obj and mesh.visible and bridge.intersects(pose * mesh.get_aabb()):
				contact = true
		expect(contact, "plinth touches visible %s art" % Catalog.ART[kind])
		if kind == Catalog.Kind.PISTOL:
			var slide := obj.get_node("Slide") as Node3D
			var anchor := slide.transform.affine_inverse() * dot.transform
			for i in range(31):
				Motion.move_pistol_parts(obj, Catalog.Phase.RELOAD, i * 0.05, 1, 0.0)
				expect(dot.transform.is_equal_approx(slide.transform * anchor), "dot follows animated prop")
		obj.free()
	for shot in range(1, 201):
		var hip := Inventory.shot_direction(basis, automatic, false, shot, 14)
		var aim := Inventory.shot_direction(basis, automatic, true, shot, 14)
		var pistol := Inventory.shot_direction(basis, Catalog.Kind.PISTOL, true, shot, 14)
		var repeat := Inventory.shot_direction(basis, automatic, false, shot, 14)
		var burst := Inventory.shot_direction(basis, automatic, true, shot, 14, 1.0)
		var sprint := Inventory.shot_direction(basis, automatic, false, shot, 14, 1.0, true)
		expect(hip.is_equal_approx(repeat) and hip.angle_to(ahead) <= 0.0441, "stable disc, no corner outliers")
		expect(burst.angle_to(ahead) > 0.0 and burst.angle_to(ahead) < hip.angle_to(ahead),
			"focused burst widens but stays tighter than the first shot from the hip")
		expect(sprint.angle_to(ahead) > hip.angle_to(ahead) and sprint.angle_to(ahead) < 0.091,
			"moving volley has wider, bounded spread")
		expect(aim.is_equal_approx(ahead), "collimator removes random deviation while aimed")
		expect(pistol.is_equal_approx(ahead), "no additional pistol spread")
	expect(not Lan.is_compatible("0.15.0-alpha.11+net.11"), "different cooldown contracts cannot mix")
	print("COSMATO_AUTOMATIC_TUNING_OK" if failures == 0 else "COSMATO_AUTOMATIC_TUNING_FAILED")
	quit(0 if failures == 0 else 1)
