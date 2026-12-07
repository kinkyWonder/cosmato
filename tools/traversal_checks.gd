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
	expect(pilot.traversal == Move.Mode.ROLL, "sprint + crouch starts roll")
	expect(not pilot.can_use_items(), "cannot use equipment in roll")
	var roll_start := pilot.position.z
	await frames(18)
	expect(pilot.position.z < roll_start - 0.55 and pilot.camera.position.y < 5.2, "roll moves and lowers eye")
	Input.action_release("sprint")
	Input.action_release("move_forward")
	await frames(32)
	expect(pilot.traversal == Move.Mode.NONE and pilot.can_use_items(), "roll ends automatically")

	await tap("jump")
	expect(pilot.controlled_jump and not pilot.is_on_floor(), "normal first press still jumps")
	await frames(7)
	await tap("jump")
	expect(pilot.traversal == Move.Mode.DIVE, "second press in same jump dives")
	await frames(52)
	expect(pilot.traversal == Move.Mode.DOWN and pilot.is_on_floor(), "dive settles prone and stays there")
	var down := pilot.position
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
	await frames(50)
	expect(pilot.traversal == Move.Mode.NONE and pilot.can_use_items(), "rise restores movement and equipment")
	expect(pilot.net_traversal == Vector2.ZERO, "replication state clears")

	# Match all finite poses at the authored sample keyframes at non-zero
	# height/heading and verify the roll doesn't animate as a simple crouch.
	var base := Transform3D(Basis(Vector3.UP, 0.7), Vector3(2, 4, 0))
	var rest := Move.rest_frame(base, pilot.pose.rest, false)
	var tuck := Move.rest_frame(base, pilot.pose.rest, true)
	var across := Move.frame(Move.Mode.ROLL, Move.ROLL_TIME * 0.48, base, pilot.pose.rest, 0, rest, tuck)
	expect(across[Limbs.Part.TORSO].basis.y.dot(Vector3.UP) < -0.5, "roll pose passes through inverted rotation")
	for mode in range(Move.Mode.ROLL, Move.Mode.RISE + 1):
		for step in range(25):
			for part in Move.frame(mode, float(step) / 30.0, base, pilot.pose.rest, 0, rest, tuck):
				expect(part.is_finite(), "finite animation sample")
	print("COSMATO_TRAVERSAL_OK" if failures == 0 else "COSMATO_TRAVERSAL_FAILED")
	quit(0 if failures == 0 else 1)
