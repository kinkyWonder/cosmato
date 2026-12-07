extends Node3D

signal slots_changed(kinds: PackedInt32Array, selected: int, rounds: PackedInt32Array, spare: int)

const Player := preload("res://game/player/player.gd")
const Catalog := preload("res://game/items/item_catalog.gd")
const FX := preload("res://game/items/pistol_fx.gd")
const Projectile := preload("res://game/arena/arena_projectile.gd")
const Motion := preload("res://game/items/item_motion.gd")
const DropScene := preload("res://game/items/dropped_item.tscn")
const Drop := preload("res://game/items/dropped_item.gd")
const SLOT_COUNT := 3
const PICKUP_REACH := 2.0
const DROP_REACH := 0.75
const MIN_DROP_REACH := 0.34
const WORLD_AND_ITEMS := 5
## Magazines a pilot carries outside the slots, besides the one in the pistol.
const SPARE_MAGAZINES := 1
const SPENT_MAGAZINE_LIFETIME := 4.0
const SPENT_MAGAZINE_FADE := 0.6

enum Action { PICKUP, DROP, USE, SELECT, AIM, RELOAD, CANCEL }

@onready var arena = $"../Arena"
@onready var players: Node3D = $"../Players"
@onready var drops: Node3D = $Drops
@onready var spawner: MultiplayerSpawner = $DropSpawner

var local_player: Player
var selected_slot := 0
var aim_sent := false
var local_slots := PackedInt32Array([0, 0, 0])
var local_kinds := PackedInt32Array([0, 0, 0])
var local_rounds := PackedInt32Array([0, 0, 0])
var local_spare := 0
var inventories: Dictionary[int, PackedInt32Array] = {}
var items: Dictionary[int, Dictionary] = {}
var equipment: Dictionary[int, Dictionary] = {}
var world_items: Dictionary[int, Drop] = {}
var next_item_id := 1
var departure: Array[Dictionary] = []

var clearance := SphereShape3D.new()
var local_actions: Array[Vector2i] = []
var requested_actions: Array[Dictionary] = []


func _ready() -> void:
	spawner.spawn_function = _make_drop
	clearance.radius = 0.156


func enter(player: Player) -> void:
	local_player = player
	selected_slot = 0
	local_actions.clear()
	aim_sent = false
	if multiplayer.is_server() and inventories.has(multiplayer.get_unique_id()):
		_send_slots(multiplayer.get_unique_id())
	else:
		local_slots.fill(0)
		local_kinds.fill(0)
		local_rounds.fill(0)
		local_spare = 0
		_emit_slots()


func add_player(peer_id: int) -> void:
	inventories[peer_id] = PackedInt32Array([_register_item(Catalog.Kind.DYNAMITE),
		_register_item(Catalog.Kind.PISTOL), 0])
	equipment[peer_id] = {"wish": 0, "slot": 0, "id": 0, "phase": Catalog.Phase.EMPTY,
		"left": 0.0, "serial": 0, "aim": false, "cooldown": 0.0,
		"spare": SPARE_MAGAZINES, "inserted": false, "ejected": false}


func send_roster(peer_id: int) -> void:
	_send_slots(peer_id)
	for id in equipment:
		var pilot := _pilot(id)
		var state := equipment[id]
		equip_update.rpc_id(peer_id, id, pilot.arena_life, _presentation(state, _duration(state.phase) - state.left))


func remove_player(peer_id: int, player: Player) -> void:
	var slots: PackedInt32Array = inventories.get(peer_id, PackedInt32Array())
	var state: Dictionary = equipment.get(peer_id, {})
	if state.get("phase") == Catalog.Phase.THROW_LIT:
		_release_lit_charge(peer_id, state, false)
	inventories.erase(peer_id)
	equipment.erase(peer_id)
	departure.append({"slots": slots, "position": player.arena_position()})


func respawn(peer_id: int) -> void:
	if not multiplayer.is_server() or not equipment.has(peer_id):
		return
	var state := equipment[peer_id]
	if state.phase == Catalog.Phase.THROW_LIT:
		_release_lit_charge(peer_id, state, false)
	_begin(peer_id, state, Catalog.Phase.EMPTY, 0, 0.0)


func stop() -> void:
	local_player = null
	local_actions.clear()
	requested_actions.clear()
	departure.clear()
	inventories.clear()
	equipment.clear()
	items.clear()
	world_items.clear()
	for drop in drops.get_children():
		drops.remove_child(drop)
		drop.queue_free()
	next_item_id = 1


func handle_input(event: InputEvent) -> bool:
	for slot in range(SLOT_COUNT):
		if event.is_action_pressed("inventory_slot_%d" % (slot + 1)):
			_select(slot)
			return true
	if event.is_action_pressed("inventory_previous"):
		_select(posmod(selected_slot - 1, SLOT_COUNT))
		return true
	if event.is_action_pressed("inventory_next"):
		_select(posmod(selected_slot + 1, SLOT_COUNT))
		return true
	if not local_player.can_use_items():
		return false
	if event.is_action_pressed("weapon_reload"):
		local_actions.append(Vector2i(Action.RELOAD, selected_slot))
		return true
	if event.is_action_pressed("inventory_throw"):
		local_actions.append(Vector2i(Action.USE, selected_slot))
		return true
	if event.is_action_pressed("inventory_pickup"):
		local_actions.append(Vector2i(Action.PICKUP, selected_slot))
		return true
	if event.is_action_pressed("inventory_drop"):
		local_actions.append(Vector2i(Action.DROP, selected_slot))
		return true
	return false


func _select(slot: int) -> void:
	if slot != selected_slot:
		selected_slot = slot
		_emit_slots()
		local_actions.append(Vector2i(Action.SELECT, slot))


func _physics_process(delta: float) -> void:
	if not multiplayer.has_multiplayer_peer():
		return
	_flush_input()
	if not multiplayer.is_server():
		return
	for request in requested_actions:
		_apply_action(request.peer, request.life, request.action, request.slot, request.id, request.look)
	requested_actions.clear()
	for peer_id in equipment:
		_advance(peer_id, delta)
	_release_departing_items()


func _flush_input() -> void:
	if is_instance_valid(local_player):
		var aim := local_player.wants_item_sight()
		if aim != aim_sent:
			aim_sent = aim
			_submit(Action.AIM, selected_slot, int(aim))
		if local_player.input_enabled:
			for action in local_actions:
				var id := _aimed_item() if action.x == Action.PICKUP else local_slots[action.y]
				if action.x == Action.PICKUP and id <= 0:
					continue
				_submit(action.x, action.y, id)
	local_actions.clear()


func cancel_controls() -> void:
	local_actions.clear()
	aim_sent = false
	if multiplayer.has_multiplayer_peer() and is_instance_valid(local_player):
		_submit(Action.CANCEL, selected_slot, 0)


func _submit(action: int, slot: int, id: int) -> void:
	var look := Vector2(local_player.view_yaw + local_player.shot_turn.x,
		local_player.view_pitch + local_player.shot_turn.y)
	if multiplayer.is_server():
		_apply_action(1, local_player.arena_life, action, slot, id, look)
	else:
		request_action.rpc_id(1, local_player.arena_life, action, slot, id, look)



func _aimed_item() -> int:
	var camera := local_player.camera
	var start := camera.global_position
	var ray := PhysicsRayQueryParameters3D.create(start, start - camera.global_basis.z * PICKUP_REACH, WORLD_AND_ITEMS)
	var result := get_world_3d().direct_space_state.intersect_ray(ray)
	var target := result.get("collider") as Drop
	return target.item_id if target else 0


@rpc("any_peer", "call_remote", "reliable")
func request_action(life: int, action: int, slot: int, id: int, look: Vector2) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if multiplayer.is_server() and equipment.has(peer) and requested_actions.size() < 32:
		requested_actions.append({"peer": peer, "life": life, "action": action, "slot": slot, "id": id, "look": look})


@rpc("authority", "call_remote", "reliable")
func receive_slots(slots: PackedInt32Array, kinds: PackedInt32Array, rounds: PackedInt32Array, spare: int) -> void:
	local_slots = slots
	local_kinds = kinds
	local_rounds = rounds
	local_spare = spare
	_emit_slots()


func _send_slots(peer_id: int) -> void:
	var slots := inventories[peer_id]
	var kinds := PackedInt32Array()
	var rounds := PackedInt32Array()
	for id in slots:
		var entry: Dictionary = items.get(id, {})
		kinds.append(entry.get("kind", Catalog.Kind.NONE))
		# -1 marks a pistol whose magazine is out.
		rounds.append(entry.get("ammo", 0) if entry.get("mag", true) else -1)
	var spare := int(equipment.get(peer_id, {}).get("spare", 0))
	if peer_id == 1:
		receive_slots(slots, kinds, rounds, spare)
	else:
		receive_slots.rpc_id(peer_id, slots, kinds, rounds, spare)


func _emit_slots() -> void:
	slots_changed.emit(local_kinds, selected_slot, local_rounds, local_spare)


func _apply_action(peer_id: int, life: int, action: int, slot: int, item_id: int, look: Vector2) -> void:
	var pilot := _pilot(peer_id)
	if not pilot or pilot.arena_life != life or not equipment.has(peer_id) or slot < 0 or slot >= SLOT_COUNT:
		return
	var state := equipment[peer_id]
	var slots := inventories[peer_id]
	if action == Action.SELECT:
		state.wish = slot
		return
	if action == Action.CANCEL:
		if state.phase == Catalog.Phase.RELOAD:
			_begin(peer_id, state, Catalog.Phase.READY, state.id, 0.0)
		_set_aim(peer_id, pilot, state, false)
		return
	if action == Action.AIM:
		_set_aim(peer_id, pilot, state, item_id == 1)
		return
	if not pilot.can_use_items():
		return
	if action == Action.PICKUP:
		_pickup(peer_id, pilot, slots, slot, item_id)
		return
	if state.slot != slot or state.wish != slot or state.id != item_id or item_id <= 0:
		return
	if action == Action.DROP and state.phase in [Catalog.Phase.READY, Catalog.Phase.RELOAD]:
		if _drop_position(pilot) is Vector3:
			_begin(peer_id, state, Catalog.Phase.DROP, item_id, Catalog.DROP_TIME)
		return
	if state.phase != Catalog.Phase.READY:
		return
	var kind := int(items[item_id].kind)
	if kind == Catalog.Kind.DYNAMITE and action == Action.USE:
		_start_throw(peer_id, pilot, state)
	elif kind == Catalog.Kind.PISTOL:
		if action == Action.USE:
			_fire(peer_id, pilot, state, look)
		elif action == Action.RELOAD and pilot.has_two_hands() and pilot.net_grounded and not pilot.net_sprinting \
				and int(state.spare) > 0 \
				and (not items[item_id].get("mag", true) or int(items[item_id].ammo) < Catalog.MAGAZINE):
			state.inserted = false
			state.ejected = not items[item_id].get("mag", true)
			_begin(peer_id, state, Catalog.Phase.RELOAD, item_id, Catalog.RELOAD_TIME)


func _set_aim(peer_id: int, pilot: Player, state: Dictionary, enabled: bool) -> void:
	var kind := int(items.get(state.id, {}).get("kind", Catalog.Kind.NONE))
	var aim: bool = enabled and kind == Catalog.Kind.PISTOL and state.phase == Catalog.Phase.READY 		and pilot.can_use_items() and pilot.net_grounded
	if state.aim != aim:
		state.aim = aim
		equip_update.rpc(peer_id, pilot.arena_life, _presentation(state, _duration(state.phase) - state.left))


func _fire(peer_id: int, pilot: Player, state: Dictionary, look: Vector2) -> void:
	if state.cooldown > 0.0 or not look.is_finite() or not pilot.net_grounded 			or pilot.net_sprinting or pilot.net_speed > 3.78:
		return
	var basis := Basis.from_euler(Vector3(clampf(look.y, -Player.MAX_PITCH, Player.MAX_PITCH),
		wrapf(look.x, -PI, PI), 0.0))
	var eye := pilot.arena_position() + Vector3.UP * pilot.inventory_eye_height()
	var side := 1.0 if pilot.firing_hand() == 1 else -1.0
	var grip := Vector3(Catalog.HIP.x * side, Catalog.HIP.y, Catalog.HIP.z)
	if state.aim:
		grip = Motion.SIGHT
	var muzzle := eye + basis * (grip + Catalog.MUZZLE)
	var entry := items[int(state.id)]
	state.cooldown = Catalog.FIRE_INTERVAL
	if int(entry.ammo) <= 0:
		pistol_report.rpc(peer_id, pilot.arena_life, muzzle, -basis.z, false, {})
		return
	entry.ammo = int(entry.ammo) - 1
	_send_slots(peer_id)
	var hit: Dictionary = arena.fire_point(pilot, eye, muzzle, -basis.z, Projectile.PISTOL)
	pistol_report.rpc(peer_id, pilot.arena_life, hit.muzzle, hit.direction, true, hit.surface)


@rpc("authority", "call_local", "reliable")
func pistol_report(peer_id: int, life: int, muzzle: Vector3, direction: Vector3, fired: bool, surface: Dictionary) -> void:
	var pilot := _pilot(peer_id)
	if pilot and pilot.arena_life == life and fired:
		pilot.pistol_kick()
	FX.shot(arena.effects, muzzle, direction, fired)
	if not surface.is_empty():
		FX.surface(arena.effects, surface.position, surface.normal)



func _pickup(peer_id: int, pilot: Player, slots: PackedInt32Array, slot: int, id: int) -> void:
	var free := slot if slots[slot] == 0 else slots.find(0)
	var item: Drop = world_items.get(id)
	var eyes := pilot.arena_position() + Vector3.UP * pilot.inventory_eye_height()
	if free < 0 or not item or not _can_reach(eyes, item):
		return
	world_items.erase(id)
	# Deactivate immediately so a second pickup in the same tick sees the new owner.
	item.queue_free()
	slots[free] = id
	inventories[peer_id] = slots
	_send_slots(peer_id)


func _advance(peer_id: int, delta: float) -> void:
	var pilot := _pilot(peer_id)
	if not pilot:
		return
	var state := equipment[peer_id]
	state.cooldown = maxf(0.0, float(state.cooldown) - delta)
	if not pilot.can_use_items():
		if state.phase == Catalog.Phase.THROW_LIT:
			_release_lit_charge(peer_id, state, false)
		if state.phase != Catalog.Phase.EMPTY:
			_begin(peer_id, state, Catalog.Phase.EMPTY, 0, 0.0)
		return
	var slots := inventories[peer_id]
	var desired := int(slots[state.wish])
	match int(state.phase):
		Catalog.Phase.EMPTY:
			if desired > 0:
				state.slot = state.wish
				_begin(peer_id, state, Catalog.Phase.DRAW, desired, Catalog.DRAW_TIME)
		Catalog.Phase.READY:
			if desired != state.id:
				_begin(peer_id, state, Catalog.Phase.HOLSTER, state.id, Catalog.HOLSTER_TIME)
			elif state.aim and not pilot.net_grounded:
				_set_aim(peer_id, pilot, state, false)
		Catalog.Phase.RELOAD:
			_advance_reload(peer_id, pilot, state, desired, delta)
		Catalog.Phase.THROW_WINDUP, Catalog.Phase.THROW_LIT, Catalog.Phase.THROW_RECOVER:
			_advance_throw(peer_id, pilot, state, delta)
		_:
			state.left = maxf(0.0, float(state.left) - delta)
			if state.left > 0.0:
				return
			match int(state.phase):
				Catalog.Phase.DRAW:
					_begin(peer_id, state, Catalog.Phase.READY, state.id, 0.0)
				Catalog.Phase.HOLSTER:
					_begin(peer_id, state, Catalog.Phase.EMPTY, 0, 0.0)
				Catalog.Phase.DROP:
					_release_item(peer_id, pilot, state, slots)


func _start_throw(peer_id: int, pilot: Player, state: Dictionary) -> void:
	if arena.active_charges.has(peer_id):
		return
	var release: Dictionary = arena.charge_release_pose(pilot)
	if release.is_empty():
		return
	state.charge_release = release
	_begin(peer_id, state, Catalog.Phase.THROW_WINDUP, state.id, Catalog.THROW_WINDUP_TIME)


func _advance_throw(peer_id: int, pilot: Player, state: Dictionary, delta: float) -> void:
	if state.phase != Catalog.Phase.THROW_RECOVER:
		var release: Dictionary = arena.charge_release_pose(pilot)
		if not release.is_empty():
			state.charge_release = release
	state.left = maxf(0.0, float(state.left) - delta)
	if state.left > 0.0001:
		return
	match int(state.phase):
		Catalog.Phase.THROW_WINDUP:
			_begin(peer_id, state, Catalog.Phase.THROW_LIT, state.id, Catalog.THROW_LIT_TIME)
		Catalog.Phase.THROW_LIT:
			_release_lit_charge(peer_id, state, true)
			_begin(peer_id, state, Catalog.Phase.THROW_RECOVER, state.id, Catalog.THROW_RECOVER_TIME)
		Catalog.Phase.THROW_RECOVER:
			_begin(peer_id, state, Catalog.Phase.EMPTY, 0, 0.0)


func _release_lit_charge(peer_id: int, state: Dictionary, thrown: bool) -> void:
	var lit_for := Catalog.THROW_LIT_TIME - float(state.left)
	arena.release_charge(peer_id, state.charge_release, lit_for, thrown)


func _advance_reload(peer_id: int, pilot: Player, state: Dictionary, desired: int, delta: float) -> void:
	if desired != state.id:
		_begin(peer_id, state, Catalog.Phase.HOLSTER, state.id, Catalog.HOLSTER_TIME)
		return
	if not pilot.has_two_hands() or not pilot.net_grounded:
		_begin(peer_id, state, Catalog.Phase.READY, state.id, 0.0)
		return
	state.left = maxf(0.0, float(state.left) - delta)
	var age := Catalog.RELOAD_TIME - float(state.left)
	var entry := items[int(state.id)]
	if not state.ejected and age >= Catalog.RELOAD_EJECT:
		state.ejected = true
		var left_in := int(entry.ammo)
		entry.ammo = 0
		entry.mag = false
		_eject_magazine(pilot, left_in)
		_send_slots(peer_id)
	if not state.inserted and age >= Catalog.RELOAD_INSERT and int(state.spare) > 0:
		entry.ammo = Catalog.MAGAZINE
		entry.mag = true
		state.spare = int(state.spare) - 1
		state.inserted = true
		_send_slots(peer_id)
	if state.left <= 0.0:
		_begin(peer_id, state, Catalog.Phase.READY, state.id, 0.0)



func _release_item(peer_id: int, pilot: Player, state: Dictionary, slots: PackedInt32Array) -> void:
	var at: Variant = _drop_position(pilot)
	var heading := Vector3.FORWARD.rotated(Vector3.UP, pilot.net_yaw)
	if at is Vector3 and _spawn_drop(state.id, at, heading * 1.15 + Vector3.UP * 0.34):
		slots[state.slot] = 0
		inventories[peer_id] = slots
		_send_slots(peer_id)
		_begin(peer_id, state, Catalog.Phase.EMPTY, 0, 0.0)
	else:
		_begin(peer_id, state, Catalog.Phase.DRAW, state.id, Catalog.DRAW_TIME)


func _begin(peer_id: int, state: Dictionary, phase: int, id: int, seconds: float) -> void:
	state.id = id
	state.phase = phase
	state.left = seconds
	state.serial += 1
	state.aim = false
	var pilot := _pilot(peer_id)
	if pilot:
		equip_update.rpc(peer_id, pilot.arena_life, _presentation(state, 0.0))


func _presentation(state: Dictionary, age: float) -> Dictionary:
	return {"kind": int(items.get(state.id, {}).get("kind", Catalog.Kind.NONE)),
		"phase": state.phase, "age": maxf(0.0, age), "serial": state.serial, "aim": state.aim}


func _duration(phase: int) -> float:
	match phase:
		Catalog.Phase.DRAW:
			return Catalog.DRAW_TIME
		Catalog.Phase.HOLSTER:
			return Catalog.HOLSTER_TIME
		Catalog.Phase.DROP:
			return Catalog.DROP_TIME
		Catalog.Phase.RELOAD:
			return Catalog.RELOAD_TIME
		Catalog.Phase.THROW_WINDUP:
			return Catalog.THROW_WINDUP_TIME
		Catalog.Phase.THROW_LIT:
			return Catalog.THROW_LIT_TIME
		Catalog.Phase.THROW_RECOVER:
			return Catalog.THROW_RECOVER_TIME
	return 0.0


@rpc("authority", "call_local", "reliable")
func equip_update(peer_id: int, life: int, data: Dictionary) -> void:
	var pilot := _pilot(peer_id)
	if pilot and pilot.arena_life == life:
		pilot.present_item(data)


func _can_reach(eyes: Vector3, item: Drop) -> bool:
	var toward := item.global_position - eyes
	var end := eyes + toward.limit_length(PICKUP_REACH)
	var ray := PhysicsRayQueryParameters3D.create(eyes, end, WORLD_AND_ITEMS)
	return get_world_3d().direct_space_state.intersect_ray(ray).get("collider") == item


func _drop_position(pilot: Player) -> Variant:
	var origin := pilot.arena_position() + Vector3.UP * (pilot.inventory_eye_height() - 0.43)
	var query := _clearance_query(origin)
	var space := get_world_3d().direct_space_state
	if not space.intersect_shape(query, 1).is_empty():
		return null
	var forward := Vector3.FORWARD.rotated(Vector3.UP, pilot.net_yaw)
	query.motion = forward * DROP_REACH
	var fraction := space.cast_motion(query)[0]
	var distance := DROP_REACH * fraction
	if fraction < 1.0:
		distance -= 0.025
	if distance < MIN_DROP_REACH:
		return origin

	return origin + forward * distance


func _clearance_query(at: Vector3) -> PhysicsShapeQueryParameters3D:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = clearance
	query.collision_mask = WORLD_AND_ITEMS
	query.transform.origin = at
	return query


func _register_item(kind: int) -> int:
	var id := next_item_id
	next_item_id += 1
	items[id] = {"kind": kind, "ammo": Catalog.MAGAZINE if kind == Catalog.Kind.PISTOL else 0, "mag": true}
	return id


func place_item(at: Vector3, kind := Catalog.Kind.PISTOL) -> int:
	if not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return 0
	var id := _register_item(kind)
	if _spawn_drop(id, at):
		return id
	items.erase(id)
	return 0


func _spawn_drop(id: int, at: Vector3, motion := Vector3.ZERO) -> bool:
	return spawner.spawn({"id": id, "kind": items[id].kind, "position": at, "motion": motion}) != null


func _make_drop(data: Dictionary) -> Node:
	var item := DropScene.instantiate() as Drop
	item.item_id = data.id
	item.kind = data.kind
	item.start_motion = data.motion
	item.name = "Item%d" % item.item_id
	item.position = data.position
	item.net_transform = item.transform
	world_items[item.item_id] = item
	item.tree_exiting.connect(_forget_drop.bind(item.item_id, item))
	return item


func _forget_drop(item_id: int, item: Drop) -> void:
	if world_items.get(item_id) == item:
		world_items.erase(item_id)


func _release_departing_items() -> void:
	if departure.is_empty():
		return
	var space := get_world_3d().direct_space_state
	for player in departure:
		var slots: PackedInt32Array = player.slots
		for i in range(SLOT_COUNT):
			if slots[i] <= 0:
				continue
			var at := Vector3(player.position) + Vector3((i - 1) * 0.39, 0.30, 0.0)
			if not space.intersect_shape(_clearance_query(at), 1).is_empty():
				at = Vector3((i - 1) * 0.43, 0.72, 0.0)
			if _spawn_drop(slots[i], at):
				slots[i] = 0
		player.slots = slots
	departure = departure.filter(func(player: Dictionary): return player.slots.count(0) != SLOT_COUNT)


# The host decides when the magazine leaves the pistol; every peer then drops
# the same spent magazine locally. It is scenery only and cannot be picked up.
func _eject_magazine(pilot: Player, rounds: int) -> void:
	var basis := Basis.from_euler(Vector3(clampf(pilot.net_pitch, -Player.MAX_PITCH, Player.MAX_PITCH) * 0.5,
		pilot.net_yaw, 0.0))
	var side := 1.0 if pilot.firing_hand() == 1 else -1.0
	var eye := pilot.arena_position() + Vector3.UP * pilot.inventory_eye_height()
	var at := eye + basis * Vector3(Catalog.HIP.x * side * 0.8, Catalog.HIP.y - 0.12, Catalog.HIP.z + 0.06)
	var motion := basis * Vector3(0.25 * side, -0.4, -0.15)
	magazine_ejected.rpc(at, motion, pilot.net_yaw, rounds)


@rpc("authority", "call_local", "reliable")
func magazine_ejected(at: Vector3, motion: Vector3, yaw: float, _rounds: int) -> void:
	var body := RigidBody3D.new()
	body.collision_layer = 0
	body.collision_mask = 1
	body.mass = 0.12
	body.continuous_cd = true
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.05, 0.07, 0.065)
	shape.shape = box
	shape.position.y = 0.026
	body.add_child(shape)
	body.add_child(Catalog.build_magazine())
	arena.effects.add_child(body)
	body.global_position = at
	body.rotation.y = yaw
	body.linear_velocity = motion
	body.angular_velocity = Vector3(1.8, 0.0, 0.9)
	var fade := body.create_tween()
	fade.tween_interval(SPENT_MAGAZINE_LIFETIME - SPENT_MAGAZINE_FADE)
	fade.tween_property(body, "scale", Vector3.ONE * 0.01, SPENT_MAGAZINE_FADE)
	fade.tween_callback(body.queue_free)


func _pilot(id: int) -> Player:
	return players.get_node_or_null(str(id)) as Player
