extends SceneTree

const Main := preload("res://game/session/main.tscn")
const Diagnostic := preload("res://tools/diagnostic_room_session.gd")
const Prewarm := preload("res://game/session/effect_prewarm.gd")
const Catalog := preload("res://game/items/item_catalog.gd")
const Player := preload("res://game/player/player.gd")
const Limbs := preload("res://game/player/pilot_limbs.gd")
const Inventory := preload("res://game/items/room_inventory.gd")

var delivered := 0
var folder := ""


func _initialize() -> void:
	run.call_deferred()


func ready_when(predicate: Callable, frames := 360) -> bool:
	for i in range(frames):
		if predicate.call():
			return true
		await physics_frame
	return false


func write_flag(id: String) -> void:
	var file := FileAccess.open(folder.path_join(id), FileAccess.WRITE)
	file.store_string("1")


func read_flag(id: String) -> bool:
	return FileAccess.file_exists(folder.path_join(id))


func require(result: bool, message: String) -> bool:
	if not result:
		printerr("AUTO NETWORK FAIL: ", message)
		quit(1)
	return result


func run() -> void:
	var role := OS.get_cmdline_user_args()[0]
	folder = OS.get_environment("COSMATO_AUTO_TEST")
	var game := Main.instantiate()
	game.set_script(Diagnostic)
	root.add_child(game)
	await process_frame
	Prewarm.done = true
	if role == "host":
		game._host_room(0, "cafeteria_har", 4, false)
		game.room.set_cover(PackedVector3Array())
		game.arena.log_hits = true
	else:
		game.ui.direct_requested.emit("127.0.0.1", 0)
	if not require(await ready_when(func(): return is_instance_valid(game.local_player)), "room entry"):
		return
	print("AUTO_NETWORK_READY")
	if not require(await ready_when(func(): return game.players.get_child_count() == 3), "roster"):
		return
	game.room.set_cover(PackedVector3Array())
	var local: Player = game.local_player
	local.position = Vector3(0, 0.03, 3.8) if role == "shooter" else (Vector3(0, 0.03, -3.8) if role == "target" else Vector3(6, 0.03, 0))
	local.velocity = Vector3.ZERO
	var target: Player
	for child in game.players.get_children():
		if int(child.get_meta("seat")) == 2:
			target = child
	if not require(await ready_when(func(): return local.net_grounded and local.held_phase == Catalog.Phase.READY), "ready automatic"):
		return
	write_flag(role + "_settled")
	if not require(await ready_when(func(): return read_flag("host_settled") and read_flag("shooter_settled") and read_flag("target_settled")), "settled positions"):
		return
	if role == "shooter":
		game.arena.local_hit_confirmed.connect(func(): delivered += 1)
		Input.action_press("crouch")
		if not require(await ready_when(func(): return local.net_crouched and target.displayed_pose_tick > 0), "crouched and remote pose recorded"):
			return
		# Enter ADS through the real input path. Waiting for the transition
		# before sampling leaves both USE RPCs bunched in a single tick.
		Input.action_press("weapon_aim")
		if not require(await ready_when(func(): return local.sight_weight >= 0.999), "ADS completes"):
			return
		await create_timer(0.12).timeout
		var point := target.pose.parts[Limbs.Part.TORSO].global_position
		var direction := local.shot_eye().direction_to(point)
		var look := Vector2(atan2(-direction.x, -direction.z), asin(direction.y))
		local.look_yaw = look.x
		local.look_pitch = look.y
		var object: int = game.inventory.local_slots[0]
		var samples := {int(target.name): target.displayed_pose_tick}
		# Two valid rounds arrive in one packet/tick, like jitter bunching.
		for shot in [1, 2]:
			game.inventory.request_action.rpc_id(1, local.arena_life, Inventory.Action.USE, 0, object, look, shot, 0.0, samples)
		if not require(await ready_when(func(): return delivered == 2 and game.inventory.local_rounds[0] == 22),
				"both rounds accepted against another guest; shooter gets two confirmed markers"):
			return
		Input.action_release("crouch")
		write_flag("burst_done")
		if not require(await ready_when(func(): return read_flag("moving")), "target begins to strafe"):
			return
		if not require(await ready_when(func(): return target.position.x > 0.65 and target.position.x < 2.4), "visible moving target"):
			return
		direction = local.shot_eye().direction_to(target.pose.parts[Limbs.Part.TORSO].global_position)
		look = Vector2(atan2(-direction.x, -direction.z), asin(direction.y))
		samples[int(target.name)] = target.displayed_pose_tick
		# Deliberate extra one-way delay after sampling the target on screen.
		await create_timer(0.085).timeout
		game.inventory.request_action.rpc_id(1, local.arena_life, Inventory.Action.USE, 0, object, look, 3, 0.0, samples)
		if not require(await ready_when(func(): return delivered == 3), "moving guest hit after delayed request"):
			return
		write_flag("moving_hit")
	else:
		if not require(await ready_when(func(): return read_flag("burst_done")), "crouched stationary burst reaches two hits"):
			return
		if role == "target":
			Input.action_press("move_right")
			write_flag("moving")
		if not require(await ready_when(func(): return read_flag("moving_hit")), "delayed moving hit"):
			return
		if role == "target":
			Input.action_release("move_right")
	await create_timer(0.25).timeout
	game._leave_room()
	game.queue_free()
	await create_timer(0.26).timeout
	print("COSMATO_AUTOMATIC_NETWORK_OK")
	quit()
