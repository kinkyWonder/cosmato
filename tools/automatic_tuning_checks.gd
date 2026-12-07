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
	for shot in range(1, 201):
		var hip := Inventory.shot_direction(basis, automatic, false, shot, 14)
		var aim := Inventory.shot_direction(basis, automatic, true, shot, 14)
		var pistol := Inventory.shot_direction(basis, Catalog.Kind.PISTOL, true, shot, 14)
		var seeded := RandomNumberGenerator.new()
		seeded.seed = shot * 65537 + 14
		var previous_hip := (ahead + basis.x * seeded.randf_range(-0.048, 0.048)
			+ basis.y * seeded.randf_range(-0.048, 0.048)).normalized()
		expect(hip.is_equal_approx(previous_hip), "hip fire remains identical")
		expect(ahead.angle_to(aim) <= ahead.angle_to(hip) * 0.33 + 0.0001, "sights tighten the same random shot")
		expect(pistol.is_equal_approx(ahead), "no additional pistol spread")
	expect(not Lan.is_compatible("0.15.0-alpha.11+net.11"), "different cooldown contracts cannot mix")
	print("COSMATO_AUTOMATIC_TUNING_OK" if failures == 0 else "COSMATO_AUTOMATIC_TUNING_FAILED")
	quit(0 if failures == 0 else 1)
