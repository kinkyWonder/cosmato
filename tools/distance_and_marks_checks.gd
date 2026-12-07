extends SceneTree

const Shots := preload("res://game/arena/arena_projectile.gd")
const FX := preload("res://game/items/pistol_fx.gd")
const Damage := preload("res://game/player/pilot_damage.gd")
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func expect(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		printerr("CHECK FAILED: ", label)


func run() -> void:
	for profile in [Shots.PISTOL, Shots.AUTOMATIC]:
		var last := INF
		for distance in range(37):
			var scale := Shots.damage_scale(distance, profile.range)
			var damage := Damage.point_amount(profile, {"energy": profile.energy * scale})
			expect(damage <= last + 0.00001 and scale >= 0.38, "in-game damage never increases with distance")
			last = damage
		expect(is_equal_approx(Shots.damage_scale(2.0, profile.range), 1.0), "short range stays unchanged")
		expect(Shots.damage_scale(26.0, profile.range) < 0.6, "far damage noticeably lower")
	var fake_wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(15, 5, 0.2)
	shape.shape = box
	fake_wall.add_child(shape)
	root.add_child(fake_wall)
	var visuals := Node3D.new()
	root.add_child(visuals)
	await physics_frame
	await physics_frame
	var first := FX.impact_mark(visuals, Vector3(0, 0.1, 0.10), Vector3.BACK)
	expect(first != null and first.global_position.z > 0.102, "mark created just outside contact face")
	expect(FX.impact_mark(visuals, Vector3(0, 0.1, 0.10), Vector3.BACK) == null, "coincident impacts avoid layering")
	expect(FX.impact_mark(visuals, Vector3(0, 0.1, 2.0), Vector3.BACK) == null, "no floating mark")
	expect(FX.impact_mark(visuals, Vector3(0, 0.1, 0.10), Vector3.ZERO) == null, "no fake normal")
	for i in range(90):
		var x := 0.15 * float(i % 30) - 2.0
		var y := 0.18 * float(i / 30 + 1)
		FX.impact_mark(visuals, Vector3(x, y, 0.10), Vector3.BACK)
	await process_frame
	await process_frame
	expect(visuals.get_child_count() == FX.MARK_LIMIT, "bounded persistent marks")
	fake_wall.queue_free()
	await process_frame
	await process_frame
	await process_frame
	expect(visuals.get_child_count() == 0, "destroyed surface does not leave floating marks")
	print("COSMATO_DISTANCE_AND_MARKS_OK" if failures == 0 else "COSMATO_DISTANCE_AND_MARKS_FAILED")
	quit(0 if failures == 0 else 1)
