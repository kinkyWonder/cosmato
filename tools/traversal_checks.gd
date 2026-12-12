extends SceneTree

const PlayerScene := preload("res://game/player/player.tscn")
const Player := preload("res://game/player/player.gd")
const Move := preload("res://game/player/pilot_traversal.gd")
const Limbs := preload("res://game/player/pilot_limbs.gd")
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func expect(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		printerr("CHECK FAILED: ", label)


func frames(count: int) -> void:
	for i in range(count):
		await physics_frame
	await process_frame


func tap(action: String) -> void:
	Input.action_press(action)
	await frames(2)
	Input.action_release(action)
	await frames(2)


func platform(at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = at
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	collision.shape = box
	body.add_child(collision)
	root.add_child(body)
	return body


func run() -> void:
	get_multiplayer().multiplayer_peer = OfflineMultiplayerPeer.new()
	platform(Vector3(0, 3.75, 0), Vector3(80, 0.5, 80))
	var pilot: Player = PlayerScene.instantiate()
	pilot.position = Vector3(0, 4.04, 0)
	root.add_child(pilot)
	pilot.input_enabled = true
	await frames(12)
	expect(pilot.is_on_floor(), "upper deck spawn stands")
	Input.action_press("move_forward")
	Input.action_press("sprint")
	await frames(12)
	await tap("crouch")
	expect(pilot.slide_left > 0.0 and pilot.net_crouched and pilot.can_use_items(), "sprint + crouch slides, keeping hands free")
	var slide_start := pilot.position.z
	await frames(19)
	expect(pilot.position.z < slide_start - 1.7 and pilot.net_mobility.y > 0.95, "slide glides and replicates")
	await tap("jump")
	expect(not pilot.is_on_floor() and pilot.slide_left == 0.0, "jump interrupts slide")
	await frames(47)
	await tap("roll")
	expect(pilot.traversal == Move.Mode.ROLL, "dedicated roll stays available")
	expect(not pilot.can_use_items(), "cannot use equipment in roll")
	var roll_start := pilot.position.z
	await frames(18)
	expect(pilot.position.z < roll_start - 0.55 and pilot.camera.position.y < 5.2, "roll moves and lowers eye")
	Input.action_release("sprint")
	Input.action_release("move_forward")
	await frames(32)
	expect(pilot.traversal == Move.Mode.NONE and pilot.can_use_items(), "roll ends automatically")

	Input.action_press("lean_right")
	await frames(20)
	expect(pilot.shot_eye().x > pilot.position.x + 0.28 and pilot.net_mobility.x > 0.9, "right lean shifts view and network pose")
	expect(pilot.pose.head.global_position.x > pilot.position.x + 0.19, "collision rig follows lean")
	Input.action_release("lean_right")
	await frames(15)
	var edge := platform(pilot.position + Vector3(-0.49, 1.4, 0), Vector3(0.16, 1.4, 1.0))
	Input.action_press("lean_left")
	await frames(20)
	expect(pilot.lean_axis < 0.0 and pilot.lean_axis > -0.8, "left lean stops short of wall")
	edge.queue_free()
	await frames(16)
	expect(pilot.lean_axis < -0.98 and pilot.shot_eye().x < pilot.position.x - 0.28, "left lean resumes in clear space")
	Input.action_release("lean_left")
	await frames(15)
	expect(pilot.net_mobility.is_zero_approx(), "lean resets without drift")

	await tap("jump")
	expect(pilot.controlled_jump and not pilot.is_on_floor(), "normal first press still jumps")
	await frames(7)
	await tap("jump")
	expect(pilot.traversal == Move.Mode.DIVE, "second press in same jump dives")
	await frames(52)
	expect(pilot.traversal == Move.Mode.DOWN and pilot.is_on_floor(), "dive settles prone and stays there")
	var down := pilot.position
	expect(down.z < roll_start - 3.35, "stronger dive travels forward in addition to the roll")
	expect(pilot.camera.position.y > 4.24 and pilot.camera.position.y < 4.53, "prone eye follows upper deck")
	expect(pilot.pose.elbows[0].global_position.y > 4.04, "elbows settle on upper deck")
	expect(not pilot.can_use_items() and pilot.held_view.hands[0].visible, "prone shows hands only in first person")
	Input.action_press("move_forward")
	await frames(17)
	Input.action_release("move_forward")
	expect(down.distance_to(pilot.position) < 0.02, "normal controls do not get pilot back up or move prone")
	var low_roof := platform(pilot.position + Vector3.UP, Vector3(3.0, 0.2, 3.0))
	await frames(3)
	await tap("jump")
	expect(pilot.traversal == Move.Mode.DOWN, "cannot rise into a ceiling")
	low_roof.queue_free()
	await frames(3)
	pilot.third_person = true
	await frames(20)
	expect(pilot.model.visible and not pilot.held_view.visible, "third person shows animated suit instead of view model")
	await tap("jump")
	expect(pilot.traversal == Move.Mode.RISE, "jump starts push off from the floor")
	await frames(60)
	expect(pilot.traversal == Move.Mode.NONE and pilot.can_use_items(), "rise restores movement and equipment")
	expect(pilot.net_traversal == Vector2.ZERO, "replication state clears")

	# Tight standing radius near a wall: the prone capsule fits there,
	# so take a safe short step back before releasing the animation.
	var wall := platform(Vector3(0, 4.9, pilot.position.z - 1.42), Vector3(3.0, 1.8, 0.18))
	await tap("jump")
	await frames(9)
	await tap("jump")
	await frames(52)
	expect(pilot.traversal == Move.Mode.DOWN, "wall stops the dive")
	expect(not pilot._has_standing_clearance(), "near wall, original stand check is genuinely obstructed")
	var distance_before := absf(wall.position.z - pilot.position.z)
	await tap("jump")
	await frames(60)
	expect(pilot.traversal == Move.Mode.NONE, "jump rises from wall after a short clearance move")
	expect(absf(wall.position.z - pilot.position.z) > distance_before + 0.04, "stand recovers away from wall")
	wall.queue_free()

	# Densely sample the actual joint chain, not just finite transforms.
	var base := Transform3D(Basis(Vector3.UP, 0.7), Vector3(2, 4, 0))
	var across := Move.frame(Move.Mode.ROLL, Move.ROLL_TIME * 0.48, base, pilot.pose.rest)
	expect(across[Limbs.Part.TORSO].basis.y.dot(Vector3.UP) < -0.5, "roll actually turns through inversion")
	var down_pose := Move.frame(Move.Mode.DOWN, 0, base, pilot.pose.rest)
	var rise_start := Move.frame(Move.Mode.RISE, 0, base, pilot.pose.rest)
	var rise_end := Move.frame(Move.Mode.RISE, Move.RISE_TIME, base, pilot.pose.rest)
	var standing := Move.frame(Move.Mode.NONE, 0, base, pilot.pose.rest)
	for part in range(Limbs.PART_COUNT):
		expect(down_pose[part].is_equal_approx(rise_start[part]), "rise begins from exact prone pose")
		expect(rise_end[part].is_equal_approx(standing[part]), "rise finishes in exact standing pose")
	var left_hand := Limbs.Part.LEFT_HAND
	expect(Move.frame(Move.Mode.RISE, Move.RISE_TIME * 0.24, base, pilot.pose.rest)[left_hand].origin.distance_to(down_pose[left_hand].origin) < 0.018,
		"leading palm stays planted during early weight transfer")
	for mode in range(Move.Mode.ROLL, Move.Mode.RISE + 1):
		var duration := Move.ROLL_TIME if mode == Move.Mode.ROLL else Move.RISE_TIME if mode == Move.Mode.RISE else 0.28
		var previous := Move.frame(mode, 0.0, base, pilot.pose.rest)
		for step in range(1, 101):
			var body := Move.frame(mode, float(step) / 100.0 * duration, base, pilot.pose.rest)
			for index in range(Limbs.PART_COUNT):
				expect(body[index].is_finite(), "finite animation sample")
				expect(Quaternion(body[index].basis).angle_to(Quaternion(previous[index].basis)) < 0.39,
					"no sudden world joint flip %d:%d@%d" % [mode, index, step])
			for limb in Limbs.FIRST:
				for segment: int in [limb, limb + 1]:
					expect(absf(body[segment].origin.distance_to(body[segment + 1].origin) - pilot.pose.rest[segment + 1].origin.length()) < 0.002,
						"bone length invariance %d:%d@%d" % [mode, segment, step])
			previous = body

	pilot.set_camera_shake(0.0)
	expect(pilot.camera_shake == 0.0 and pilot.shock_fov == 0.0, "0 disables camera shake and concussion zoom")
	pilot.set_camera_shake(10.0)
	expect(pilot.camera_shake == 1.0, "out-of-range shake clamps")
	print("COSMATO_TRAVERSAL_OK" if failures == 0 else "COSMATO_TRAVERSAL_FAILED")
	quit(0 if failures == 0 else 1)
