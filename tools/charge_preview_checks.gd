extends SceneTree

const Preview := preload("res://game/arena/charge_preview.gd")
const ChargeScene := preload("res://game/arena/arena_charge.tscn")
const Sound := preload("res://game/audio/room_sound.gd")
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func expect(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("CHECK FAILED: ", message)


func solid_at(at: Vector3, dimensions: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = at
	var shape := BoxShape3D.new()
	shape.size = dimensions
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	root.add_child(body)
	return body


func run() -> void:
	var sound := Sound.new()
	root.add_child(sound)
	var preview := Preview.new()
	root.add_child(preview)
	var floor := solid_at(Vector3(0, -0.10, 0), Vector3(80, 0.20, 80))
	await physics_frame
	await physics_frame
	var space := root.world_3d.direct_space_state
	var start := Vector3(0, 1.6, 0)
	var release := {"clear": true, "pose": Transform3D(Basis.IDENTITY, start), "motion": Vector3(0, 1.65, -13.1)}
	var open := preview.sample_path(space, release)
	var charges := Node3D.new()
	root.add_child(charges)
	var launch = ChargeScene.instantiate()
	launch.position = start
	charges.add_child(launch)
	launch.linear_velocity = release.motion
	var first_contact := Vector3.INF
	for index in range(90):
		await physics_frame
		if launch.get_contact_count() > 0:
			first_contact = launch.global_position
			break
	expect(open.get("hit", false) and Vector3(open.at).z < -8.0, "new game arc reaches the farther open floor")
	var older := release.duplicate()
	older.motion = Vector3(0, 1.55, -9.2)
	var alpha18 := preview.sample_path(space, older)
	expect(Vector3(open.at).distance_to(start) - Vector3(alpha18.at).distance_to(start) > 2.0,
		"the new game throw reaches further than the previous one")
	expect(first_contact.is_finite() and first_contact.distance_to(Vector3(open.at)) < 0.9,
		"guide lands near the actual in-game rigid body's first contact")
	launch.fuse_players.stop()
	await process_frame
	launch.queue_free()

	var wall := solid_at(Vector3(0, 1.50, -3.2), Vector3(5, 3.0, 0.3))
	await physics_frame
	await physics_frame
	var blocked := preview.sample_path(space, release)
	expect(blocked.get("hit", false) and Vector3(blocked.at).z > -3.25
		and Vector3(blocked.normal).z > 0.5, "world sweep stops on the visible side of solid cover")
	for point: Vector3 in blocked.points:
		expect(point.z > -3.25, "no preview dots through the wall")
	preview.show_path(blocked)
	expect(preview.visible and preview.ring.visible and preview.batch.visible_instance_count <= Preview.DOT_LIMIT,
		"cached dots and contact ring are visible and bounded")
	expect(blocked.points.size() <= Preview.TRACK_LIMIT + 1 and preview.needs_sample(0.0)
		and not preview.needs_sample(0.01), "coarse world sweeps are batched only at the preview interval")
	preview.clear()
	expect(not preview.visible and preview.last_path.is_empty(), "the guide clears immediately")
	expect(preview.sample_path(space, {"clear": false}).is_empty(), "blocked release has no deceptive preview")
	wall.queue_free()
	charges.queue_free()
	floor.queue_free()
	preview.queue_free()
	sound.stop_world()
	sound.queue_free()
	await create_timer(0.34).timeout
	print("COSMATO_CHARGE_PREVIEW_OK" if failures == 0 else "COSMATO_CHARGE_PREVIEW_FAILED")
	quit(0 if failures == 0 else 1)
