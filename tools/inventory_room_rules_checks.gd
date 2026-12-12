extends SceneTree

const Main := preload("res://game/session/main.tscn")
const Pawn := preload("res://game/player/player.tscn")
const Catalog := preload("res://game/items/item_catalog.gd")
const Inventory := preload("res://game/items/room_inventory.gd")
const Limbs := preload("res://game/player/pilot_limbs.gd")
const Player := preload("res://game/player/player.gd")
var fails := 0


func _initialize() -> void:
	_run.call_deferred()


func verify(ok: bool, criterion: String) -> void:
	if not ok:
		fails += 1
		printerr("ROOM_INVENTORY_RULES_FAILED ", criterion)


func _run() -> void:
	var game := Main.instantiate()
	root.add_child(game)
	await process_frame
	game.discovery.stop()
	var inv: Inventory = game.inventory
	inv.set_physics_process(false)
	var healer := Pawn.instantiate() as Player
	var other := Pawn.instantiate() as Player
	healer.name = "1"
	other.name = "2"
	healer.position = Vector3(0, 10.0, 0)
	other.position = Vector3(0, 10.0, -1.3)
	game.players.add_child(healer)
	game.players.add_child(other)
	healer.set_physics_process(false)
	other.set_physics_process(false)
	healer.net_grounded = true
	game.arena.teams = {1: 1, 2: 2}
	inv.add_player(1)
	var state := inv.equipment[1]
	var kit_id: int = inv.inventories[1][Inventory.MEDKIT_SLOT]
	state.slot = Inventory.MEDKIT_SLOT
	state.wish = Inventory.MEDKIT_SLOT
	state.id = kit_id
	state.phase = Catalog.Phase.READY
	var mark := {"id": 101, "part": Limbs.Part.PELVIS, "result": -1, "entry": Vector3.ZERO,
		"inner": Vector3.FORWARD, "world": other.global_position + Vector3.UP}
	game.arena.receive_fragments.rpc(2, other.arena_life, mark.world, [mark])
	verify(other.active_bleed_rate() > 0.0, "fixture creates an active wound")
	var vector := healer.shot_eye().direction_to(inv._treatment_point(other))
	var look := Vector2(atan2(-vector.x, -vector.z), asin(vector.y))
	inv._apply_action(1, healer.arena_life, Inventory.Action.TREAT_ALLY, 2, kit_id, look, 0, 0.0)
	verify(state.phase == Catalog.Phase.READY, "enemy cannot be healed")
	game.arena.teams[2] = 1
	inv._apply_action(1, healer.arena_life, Inventory.Action.TREAT_ALLY, 2, kit_id, look + Vector2(1.0, 0), 0, 0.0)
	verify(state.phase == Catalog.Phase.READY, "does not heal a teammate outside aim")
	inv._apply_action(1, healer.arena_life, Inventory.Action.TREAT_ALLY, 2, kit_id, look, 0, 0.0)
	verify(state.phase == Catalog.Phase.HEAL and state.get("heal_target") == 2, "aimed nearby teammate is pinned")
	inv._advance_heal(1, healer, state, kit_id, 4.9)
	verify(inv.items[kit_id].ammo == 3 and other.active_bleed_rate() > 0.0, "no effect before five seconds")
	inv._advance_heal(1, healer, state, kit_id, 0.11)
	verify(inv.items[kit_id].ammo == 2 and is_zero_approx(other.active_bleed_rate()), "successful ally treatment consumes exactly one charge")
	game.arena.receive_fragments.rpc(2, other.arena_life, mark.world, [mark.merged({"id": 102}, true)])
	inv._apply_action(1, healer.arena_life, Inventory.Action.TREAT_ALLY, 2, kit_id, look, 0, 0.0)
	var cover := StaticBody3D.new()
	cover.position = healer.shot_eye().lerp(inv._treatment_point(other), 0.5)
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.0, 1.0, 0.15)
	collision.shape = box
	cover.add_child(collision)
	root.add_child(cover)
	await physics_frame
	await physics_frame
	inv._advance_heal(1, healer, state, kit_id, 5.0)
	verify(state.phase == Catalog.Phase.READY and inv.items[kit_id].ammo == 2 and other.active_bleed_rate() > 0.0,
		"cover aborts locked treatment without spending a charge")
	healer.net_grounded = false
	healer.net_sprinting = true
	verify(not inv._fire_motion_allowed(healer), "default moving and airborne fire remains blocked")
	inv.mobile_fire = true
	verify(inv._fire_motion_allowed(healer), "opt-in moving and airborne fire enabled")
	healer.net_grounded = true
	healer.net_sprinting = false
	state.charges_used = Catalog.CHARGES_PER_LIFE
	inv._quick_throw(1, healer, state)
	verify(not game.arena.has_active_charge(1), "finite grenades stop at the existing per-life cap")
	inv.infinite_grenades = true
	inv._quick_throw(1, healer, state)
	verify(game.arena.has_active_charge(1) and state.charges_used == Catalog.CHARGES_PER_LIFE,
		"unlimited grenades allow a real additional throw without consuming a finite charge")
	healer.shoulder_carrying = true
	verify(inv._can_equip(healer, Catalog.Kind.PISTOL, 1) and not inv._can_equip(healer, Catalog.Kind.RIFLE, 0)
		and not inv._can_equip(healer, Catalog.Kind.MEDKIT, 2), "carrier restricted to secondary")
	healer.shoulder_carrying = false
	healer.shoulder_carried = true
	verify(inv._can_equip(healer, Catalog.Kind.MEDKIT, 2) and inv._can_equip(healer, Catalog.Kind.PISTOL, 1)
		and not inv._can_equip(healer, Catalog.Kind.RIFLE, 0), "passenger gets sidearm and medkit only")
	var healer_mark := mark.merged({"id": 103, "world": healer.global_position + Vector3.UP}, true)
	game.arena.receive_fragments.rpc(1, healer.arena_life, healer_mark.world, [healer_mark])
	inv._apply_action(1, healer.arena_life, Inventory.Action.USE, 2, kit_id, Vector2.ZERO, 0, 0.0)
	verify(state.phase == Catalog.Phase.HEAL, "carried teammate with a hand begins self-treatment")
	inv._advance_heal(1, healer, state, kit_id, 5.0)
	verify(inv.items[kit_id].ammo == 1 and is_zero_approx(healer.active_bleed_rate()), "carried teammate completes self-treatment")
	game._leave_room()
	await process_frame
	game.queue_free()
	cover.queue_free()
	await create_timer(.14).timeout
	if fails == 0:
		print("ROOM_INVENTORY_RULES_OK")
	quit(1 if fails else 0)
