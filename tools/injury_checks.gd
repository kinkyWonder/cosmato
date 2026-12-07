extends SceneTree

const Damage := preload("res://game/player/pilot_damage.gd")
const Limbs := preload("res://game/player/pilot_limbs.gd")
const Player := preload("res://game/player/player.gd")
const Main := preload("res://game/session/main.tscn")

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func expect(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func run() -> void:
	var game := Main.instantiate()
	root.add_child(game)
	await process_frame
	game.discovery.stop()
	game.multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	var arena: Node = game.arena
	var host: Player = game._make_player({"peer_id": 1, "slot": 0, "color_id": 0})
	var guest: Player = game._make_player({"peer_id": 2, "slot": 1, "color_id": 1})
	game.players.add_child(host)
	game.players.add_child(guest)
	arena.track_spawn(host)
	arena.track_spawn(guest)
	host.global_position = Vector3(0, 0.03, 4)
	guest.global_position = Vector3(1.05, 0.03, 4)
	guest.net_position = guest.global_position
	await physics_frame
	var book: Damage = arena._book(2, guest)
	var cuts: Array[Dictionary] = [
		{"limb": Limbs.Limb.LEFT_ARM, "state": Limbs.Loss.WHOLE},
		{"limb": Limbs.Limb.RIGHT_ARM, "state": Limbs.Loss.WHOLE},
		{"limb": Limbs.Limb.LEFT_LEG, "state": Limbs.Loss.WHOLE},
		{"limb": Limbs.Limb.RIGHT_LEG, "state": Limbs.Loss.WHOLE},
	]
	arena.apply_hit(guest, guest.global_position, Vector3.ZERO, cuts, 0.0, true)
	arena._remember_bleeder(2, guest, book, 1, 0.0)
	expect(book.bleeding_attacker_seat == 0, "new bleeding remembers the opposing seat")
	await create_timer(2.0).timeout
	expect(guest.posture == Player.Posture.RAGDOLL and not guest.critical, "immobile target is alive")
	arena._request_drag(1, host.arena_life, true)
	expect(host.carrying_pilot and arena.drags.has(1), "host grabs a close, living, immobile pilot")
	if host.carrying_pilot:
		expect(not host.can_use_items(), "carrying blocks item use")
		var before: Vector3 = arena.falling[2].bodies[Limbs.Part.PELVIS].global_position
		var origin := host.global_position
		for i in range(35):
			host.global_position = origin + Vector3(0, 0, -0.02 * i)
			await physics_frame
		var after: Vector3 = arena.falling[2].bodies[Limbs.Part.PELVIS].global_position
		expect(after.z < before.z - 0.20, "dragged pilot actually follows at floor level")
		arena._request_drag(2, guest.arena_life, true)
		expect(not host.carrying_pilot and arena.drags.is_empty(), "injured pilot can let go")
	var expected := 40.0
	expect(is_equal_approx(Damage.TOTAL_BLEED / Damage.BLEED_CAP, expected), "maximum game bleed rate leaves forty seconds from full")
	expect(is_equal_approx(Damage.INCAPACITATED_AT, 68.4), "incapacitation begins at the same gameplay threshold")
	book.blood_loss = 90.0 - 0.01
	arena._bleed(0.26)
	expect(not book.critical and not guest.critical, "old bleed-out threshold is now survivable")
	book.blood_loss = Damage.TOTAL_BLEED - 0.01
	arena._bleed(0.26)
	expect(book.critical and guest.critical, "severe bleeding starts fatal transition")
	expect(not book.critical_headshot and book.killer_seat == 0, "bleeding credits last wound, not a headshot")
	var rig: Node = arena.falling.get(2)
	rig.split_fatal_suit(2)
	expect(rig.joints[Limbs.Part.TORSO] == null and rig.frame().size() == Limbs.PART_COUNT,
		"fatal suit variant retains a complete stream of part frames")
	expect(arena._confirm_death(2, guest) and arena._confirm_death(2, guest) and arena.score[0] == 1,
		"death attribution is awarded once")
	arena._respawn_peer(2, guest.arena_life)
	expect(not guest.critical and not guest.carrying_pilot and guest.blood_loss == 0.0, "respawn resets injury state")
	print("ROOMLINK_INJURY_CHECK_OK" if failures == 0 else "ROOMLINK_INJURY_CHECK_FAILED")
	quit(0 if failures == 0 else 1)
