extends SceneTree

const Main := preload("res://game/session/main.tscn")
const Limbs := preload("res://game/player/pilot_limbs.gd")
const Player := preload("res://game/player/player.gd")
const Damage := preload("res://game/player/pilot_damage.gd")
const Catalog := preload("res://game/items/item_catalog.gd")
const Controls := preload("res://game/ui/room_controls.gd")

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func expect(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL ", label)


func tick(count: int) -> void:
	for frame in range(count):
		await physics_frame


func press_drag(pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_H
	event.pressed = pressed
	Input.parse_input_event(event)


func run() -> void:
	var game := Main.instantiate()
	root.add_child(game)
	await process_frame
	game.discovery.stop()
	game.multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	var arena: Node = game.arena
	arena.configure_capacity(4)
	var host: Player = game._make_player({"peer_id": 1, "slot": 0, "color_id": 0})
	var ally: Player = game._make_player({"peer_id": 2, "slot": 1, "color_id": 1})
	var rival: Player = game._make_player({"peer_id": 3, "slot": 2, "color_id": 2})
	arena.teams = {1: 1, 2: 1, 3: 2}
	for pilot in [host, ally, rival]:
		game.players.add_child(pilot)
		arena.track_spawn(pilot)
	game.local_player = host
	game.ui.enter_game()
	game.inventory.add_player(1, 0)
	game.inventory.enter(host)
	host.input_enabled = true
	host.look_yaw = -PI * 0.5
	host.net_body_yaw = host.look_yaw
	host.global_position = Vector3(0, 0.03, 4)
	ally.global_position = Vector3(1.05, 0.03, 4)
	ally.net_position = ally.global_position
	rival.global_position = Vector3(2.40, 0.03, 4)
	rival.net_position = rival.global_position
	await tick(3)
	var book: Damage = arena._book(2, ally)
	book.immobile = true
	book.damage[Limbs.Part.TORSO] = float(Damage.TOUGHNESS[Limbs.Part.TORSO]) * 0.56
	book.blood_loss = Damage.INCAPACITATED_AT + 1.0
	arena._send_vitals(2, book)
	var hits: Array[Dictionary] = [{"limb": Limbs.Limb.LEFT_ARM, "state": Limbs.Loss.TIP}]
	arena.apply_hit(ally, ally.global_position, Vector3.ZERO, hits, 0.0, true)
	await tick(105)
	expect(arena.teams.get(2) == 1 and arena.teammates(1, 2) and not arena.teammates(3, 2), "team allocation")
	expect(ally.posture == Player.Posture.RAGDOLL and not ally.critical, "fixture is living and incapacitated")
	if not arena.falling.has(2):
		quit(1)
		return
	arena._request_shoulder(3, rival.arena_life, 2)
	expect(not rival.shoulder_carrying and not ally.shoulder_carried, "enemy cannot use ally carry")
	var before := ally.arena_position()
	var facing := (before - host.global_position).slide(Vector3.UP).normalized()
	host.camera.look_at(host.camera.global_position + facing * 2.0, Vector3.UP)
	press_drag(true)
	await tick(2)
	press_drag(false)
	await tick(2)
	host.camera.look_at(host.camera.global_position + facing * 2.0, Vector3.UP)
	press_drag(true)
	await tick(3)
	press_drag(false)
	await tick(3)
	expect(host.shoulder_carrying and ally.shoulder_carried, "double E carries, releasing E does not drop")
	if not ally.shoulder_carried:
		quit(1)
		return
	expect(ally.can_heal_while_carried() and ally.can_hold(Catalog.Kind.PISTOL)
		and not ally.can_hold(Catalog.Kind.RIFLE), "passenger has sidearm and medkit, no primary")
	var rig: Node = arena.falling[2]
	var hip: RigidBody3D = rig.bodies[Limbs.Part.PELVIS]
	expect(hip.freeze and hip.global_position.y > before.y + 0.5, "suit is visibly elevated and carried")
	var before_move := hip.global_position
	Input.action_press("move_forward")
	Input.action_press("sprint")
	await tick(18)
	Input.action_release("move_forward")
	Input.action_release("sprint")
	expect(hip.global_position.distance_to(before_move) > 0.08 and host.net_speed < Player.SPRINT_SPEED,
		"carrier moves and carried suit follows without sprinting")
	Input.action_press("crouch")
	await tick(4)
	expect(host.net_crouched and hip.global_position.y < before_move.y - 0.15, "carrier can crouch")
	Input.action_release("crouch")
	await tick(4)
	var loss := book.blood_loss
	var mask := ally.limb_mask
	expect(arena.complete_medkit(2, false), "carried ally can heal with surviving hand")
	expect(ally.active_bleed_rate() == 0.0 and ally.limb_mask == mask and is_equal_approx(ally.blood_loss, loss),
		"normal heal stanches without restoring blood or limbs")
	expect(arena.complete_medkit(2, true), "configured regeneration can restore sealed missing limbs")
	expect(ally.limb_mask == 0 and ally.shoulder_carried and arena.falling[2].bodies[Limbs.Part.LEFT_HAND] != null,
		"regained limb is present in carried physical frame")
	expect(is_equal_approx(ally.blood_loss, loss), "regeneration leaves blood loss unchanged")
	expect(is_equal_approx(ally.severity_of(Limbs.Part.LEFT_HAND), 0.28)
		and is_equal_approx(ally.severity_of(Limbs.Part.TORSO), 0.56),
		"regained limb is bruised, and existing injuries do not heal")
	press_drag(true)
	await tick(3)
	press_drag(false)
	await tick(3)
	expect(not host.shoulder_carrying and not ally.shoulder_carried, "one press releases shoulder carry")
	var released: RigidBody3D = arena.falling[2].bodies[Limbs.Part.PELVIS]
	expect(not released.freeze and released.collision_mask == 1, "released pilot regains world physics")
	book.critical = true
	book.killer_seat = 0
	expect(arena._confirm_death(2, ally) and arena.score[0] == 0, "friendly elimination grants no point")
	book.death_confirmed = false
	book.killer_seat = 2
	expect(arena._confirm_death(2, ally) and arena.score[2] == 1, "opposing elimination grants exactly one point")
	game._leave_room()
	game.queue_free()
	await process_frame
	await process_frame
	if failures == 0:
		print("COSMATO_SHOULDER_CHECKS_OK")
	quit(0 if failures == 0 else 1)
