extends SceneTree

const Limbs := preload("res://game/player/pilot_limbs.gd")
const Player := preload("res://game/player/player.gd")
const Controls := preload("res://game/ui/room_controls.gd")
const Main := preload("res://game/session/main.tscn")

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func expect(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("CHECK FAILED: ", message)


func tick(count: int) -> void:
	for frame in range(count):
		await physics_frame


func key(code: int, pressed: bool) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = pressed
	return event


func binding_check() -> void:
	var controller := Controls.new()
	var config := ConfigFile.new()
	config.set_value("bindings", "inventory_pickup", KEY_E)
	config.set_value("bindings", "drag_body", KEY_H)
	config.set_value("bindings", "jump", KEY_F)
	controller.load_bindings(config)
	expect(key(KEY_H, true).is_action_pressed("drag_body")
		and key(KEY_F, true).is_action_pressed("jump")
		and key(KEY_T, true).is_action_pressed("inventory_pickup"),
		"old E/H defaults migrate, intentional custom F survives and pickup gets a fallback")
	config.set_value("bindings", "jump", KEY_SPACE)
	config.set_value("bindings", "inventory_pickup", KEY_E)
	config.set_value("bindings", "drag_body", KEY_H)
	controller.load_bindings(config)
	expect(key(KEY_E, true).is_action_pressed("inventory_pickup")
		and key(KEY_H, true).is_action_pressed("drag_body"),
		"subsequent deliberate E/H customs are not treated as legacy defaults")
	controller.restore_defaults(config)
	expect(key(KEY_H, true).is_action_pressed("drag_body")
		and key(KEY_F, true).is_action_pressed("inventory_pickup")
		and key(KEY_Q, true).is_action_pressed("lean_left")
		and key(KEY_E, true).is_action_pressed("lean_right")
		and key(KEY_X, true).is_action_pressed("inventory_drop"),
		"defaults: Q/E lean, X drop, H drag, F pickup")


func run() -> void:
	binding_check()
	var game := Main.instantiate()
	root.add_child(game)
	await process_frame
	game.discovery.stop()
	game.multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	var arena: Node = game.arena
	var host: Player = game._make_player({"peer_id": 1, "slot": 0, "color_id": 0})
	var guest: Player = game._make_player({"peer_id": 2, "slot": 1, "color_id": 1})
	var rival: Player = game._make_player({"peer_id": 3, "slot": 2, "color_id": 2})
	for pilot in [host, guest, rival]:
		game.players.add_child(pilot)
		arena.track_spawn(pilot)
	game.local_player = host
	game.ui.enter_game()
	game.inventory.add_player(1, 0)
	game.inventory.enter(host)
	host.input_enabled = true
	host.global_position = Vector3(0, 0.03, 4)
	guest.global_position = Vector3(1.05, 0.03, 4)
	guest.net_position = guest.global_position
	rival.global_position = Vector3(2.4, 0.03, 4)
	rival.net_position = rival.global_position
	await tick(3)
	var cuts: Array[Dictionary] = [
		{"limb": Limbs.Limb.LEFT_ARM, "state": Limbs.Loss.WHOLE},
		{"limb": Limbs.Limb.RIGHT_ARM, "state": Limbs.Loss.WHOLE},
		{"limb": Limbs.Limb.LEFT_LEG, "state": Limbs.Loss.WHOLE},
		{"limb": Limbs.Limb.RIGHT_LEG, "state": Limbs.Loss.WHOLE},
	]
	arena.apply_hit(guest, guest.global_position, Vector3.ZERO, cuts, 0.0, true)
	await tick(110)
	expect(guest.posture == Player.Posture.RAGDOLL and not guest.critical, "fixture is living and incapacitated")
	var rig: Node = arena.falling.get(2)
	if not rig:
		quit(1)
		return
	var pelvis: RigidBody3D = rig.bodies[Limbs.Part.PELVIS]
	var facing := (pelvis.global_position - host.global_position).slide(Vector3.UP).normalized()
	host.camera.look_at(host.camera.global_position + facing * 2.0, Vector3.UP)
	var assisted: Dictionary = arena.aimed_drag_target(host)
	expect(int(assisted.get("id", 0)) == 2 and bool(assisted.get("assisted", false)),
		"level view near the body acquires it without pixel-precise aiming")

	pelvis.linear_velocity = facing * 1.2
	arena._request_drag(1, host.arena_life, true, 2)
	expect(arena.pending_drags.has(1) and not host.carrying_pilot, "moving but reachable body queues a short request")
	arena._request_drag(1, host.arena_life, false)
	pelvis.linear_velocity = Vector3.ZERO
	await tick(6)
	expect(not arena.pending_drags.has(1) and not host.carrying_pilot, "release cancels a pending grab")

	pelvis.linear_velocity = facing * 1.2
	arena._request_drag(1, host.arena_life, true, 2)
	pelvis.linear_velocity = Vector3.ZERO
	await tick(8)
	expect(host.carrying_pilot, "holding through the settling transition starts dragging")
	arena._request_drag(3, rival.arena_life, true, 2)
	expect(not rival.carrying_pilot and not arena.pending_drags.has(3), "second pilot cannot take an already claimed body")
	arena._request_drag(2, guest.arena_life, true, 0)
	expect(not host.carrying_pilot, "carried pilot can decline")

	Input.parse_input_event(key(KEY_H, true))
	await tick(4)
	expect(host.carrying_pilot, "desktop action is resolved on the physics tick")
	Input.parse_input_event(key(KEY_H, false))
	await tick(2)
	expect(not host.carrying_pilot and not arena.pending_drags.has(1), "desktop release clears immediately in input dispatcher")

	# Hold before adding the wall to verify that the pose is not teleported:
	# the brief grace interval should not apply any force through it.
	pelvis.linear_velocity = Vector3.ZERO
	arena._request_drag(1, host.arena_life, true, 2)
	expect(host.carrying_pilot, "host resumes a valid drag")
	# Place hard world geometry between the two nearby pilots without changing
	# their game posture, moving poses or fixture network authority.
	var barrier := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.10, 2.0, 2.8)
	shape.shape = box
	barrier.add_child(shape)
	barrier.position = host.global_position.lerp(pelvis.global_position, 0.55) + Vector3.UP
	game.room.add_child(barrier)
	await tick(4)
	expect(host.carrying_pilot, "a momentary obstruction does not flicker the carrying state")
	await tick(11)
	expect(not host.carrying_pilot, "sustained wall obstruction releases rather than pulling through")
	host.camera.look_at(host.camera.global_position + facing * 2.0, Vector3.UP)
	expect(arena.aimed_drag_target(host).is_empty(), "wall blocks close-look assistance")
	arena._request_drag(1, host.arena_life, true, 2)
	expect(not host.carrying_pilot and not arena.pending_drags.has(1), "host cannot grab an adjacent body through the wall")

	game._leave_room()
	game.queue_free()
	# --fixed-fps can finish hundreds of simulated frames between
	# mixer callbacks. Give the real audio thread time to release voices.
	await process_frame
	var drain_by := Time.get_ticks_msec() + 260
	while Time.get_ticks_msec() < drain_by:
		OS.delay_msec(4)
		await process_frame
	await process_frame
	await process_frame

	if failures == 0:
		print("COSMATO_DRAG_CHECKS_OK")
	quit(0 if failures == 0 else 1)
