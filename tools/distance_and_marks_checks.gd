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
	var previous := 0.0
	for profile in [Shots.COMPACT, Shots.PISTOL, Shots.AUTOMATIC, Shots.HELIX, Shots.RIFLE]:
		var ratio := Shots.damage_scale(23.0, profile.range)
		expect(ratio > previous, "different series retain distinct proportions of their close damage")
		previous = ratio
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
	# A target beyond the previous hard cutoff still receives a distant hit.
	var frame: Array[Transform3D] = []
	frame.resize(2)
	frame[0] = Transform3D(Basis.IDENTITY, Vector3(0, 0.3, -48))
	frame[1] = Transform3D(Basis.IDENTITY, Vector3(0, 0.915, -48))
	var targets: Array[Dictionary] = [{"peer": 2, "mask": 0, "frame": frame}]
	var eye := Vector3(0, 1.2, -0.5)
	var space := root.world_3d.direct_space_state
	var muzzle := eye + Vector3(0.06, -0.08, -0.5)
	var distant := Shots.trace(space, targets, eye, muzzle, Vector3.FORWARD, Shots.AUTOMATIC)
	expect(not distant.hit.is_empty() and distant.hit.peer == 2, "collimator can hit beyond the old cutoff")
	if not distant.hit.is_empty():
		expect(is_equal_approx(distant.hit.energy, Shots.AUTOMATIC.energy * 0.38), "long range keeps the planned damage floor")
	expect(Shots.trace(space, targets, Vector3(0, 1.2, 1), Vector3(0, 1.2, 0.65),
		Vector3.FORWARD, Shots.AUTOMATIC).hit.is_empty(), "long trace never bypasses cover")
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
