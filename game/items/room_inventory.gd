extends Node3D

signal slots_changed(kinds: PackedInt32Array, selected: int, rounds: PackedInt32Array)
signal magazines_changed(loaded: int, spares: PackedInt32Array, capacity: int)

const Player := preload("res://game/player/player.gd")
const Catalog := preload("res://game/items/item_catalog.gd")
const FX := preload("res://game/items/pistol_fx.gd")
const Projectile := preload("res://game/arena/arena_projectile.gd")
const Motion := preload("res://game/items/item_motion.gd")
const DropScene := preload("res://game/items/dropped_item.tscn")
const Drop := preload("res://game/items/dropped_item.gd")
const RoomSound := preload("res://game/audio/room_sound.gd")
# A predicted shot waits this long for the host's report before it is dropped.
const PREDICTION_WINDOW_MS := 700
const SLOT_COUNT := 3
const PICKUP_REACH := 2.0
const DROP_REACH := 0.75
const MIN_DROP_REACH := 0.34
const WORLD_AND_ITEMS := 5
const EJECTED_SECONDS := 4.0
const GRENADE_SLOT := 2

enum Action { PICKUP, DROP, USE, SELECT, AIM, RELOAD, CANCEL, QUICK_THROW }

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
var local_loaded := -1
var local_magazine_capacity := Catalog.MAGAZINE
var local_spares := PackedInt32Array()
var inventories: Dictionary[int, PackedInt32Array] = {}
var items: Dictionary[int, Dictionary] = {}
var equipment: Dictionary[int, Dictionary] = {}
var world_items: Dictionary[int, Drop] = {}
var next_item_id := 1
var disconnected_guests: Dictionary = {}
var infinite_magazines := false

var clearance := SphereShape3D.new()
var local_actions: Array[Dictionary] = []
var requested_actions: Array[Dictionary] = []
# Only audiovisual cues are predicted. The replicated magazine stays authoritative.
var predicted_shots: Dictionary[int, Dictionary] = {}
var predicted_cooldown := 0.0
var next_shot_id := 1
var repeat_fire := 0.0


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
		local_loaded = -1
		local_magazine_capacity = Catalog.MAGAZINE
		local_spares = PackedInt32Array()
		_emit_slots()


func add_player(peer_id: int, seat := 0) -> void:
	equipment[peer_id] = {"wish": 0, "slot": 0, "id": 0, "phase": Catalog.Phase.EMPTY,
		"left": 0.0, "serial": 0, "aim": false, "cooldown": 0.0, "last_shot": 0, "seat": seat}
	if peer_id != 1 and disconnected_guests.has(seat):
		var disconnected: Dictionary = disconnected_guests[seat]
		inventories[peer_id] = disconnected.slots
		equipment[peer_id].spares = disconnected.spares
		equipment[peer_id].charges_used = disconnected.charges_used
		disconnected_guests.erase(seat)
	else:
		_restore_loadout(peer_id, equipment[peer_id])


func _restore_loadout(peer_id: int, state: Dictionary) -> void:
	var seat := int(state.seat)
	var old_slots: PackedInt32Array = inventories.get(peer_id, PackedInt32Array([0, 0, 0]))
	var slots := PackedInt32Array([0, 0, 0])
	for index in range(old_slots.size()):
		var id := old_slots[index]
		if Catalog.is_firearm(int(items.get(id, {}).get("kind", Catalog.Kind.NONE))):
			var preferred := index if index != GRENADE_SLOT and slots[index] == 0 else slots.find(0)
			slots[preferred] = id
		elif id > 0:
			items.erase(id)
	for id in world_items.keys():
		var entry := items[id]
		if entry.seat != seat:
			continue
		if Catalog.is_firearm(int(entry.kind)):
			var index := int(entry.slot)
			if index < 0 or index == GRENADE_SLOT or slots[index] != 0:
				index = slots.find(0)
			if index >= 0 and index != GRENADE_SLOT:
				slots[index] = id
			else:
				items.erase(id)
		else:
			items.erase(id)
		world_items[id].queue_free()
		world_items.erase(id)
	if slots[0] == 0:
		slots[0] = _register_item(Catalog.Kind.AUTOMATIC, seat)
	if slots[1] == 0:
		slots[1] = _register_item(Catalog.Kind.PISTOL, seat)
	for id in slots:
		if id > 0:
			items[id].ammo = Catalog.magazine_size(items[id].kind)
			items[id].loaded = true
	slots[GRENADE_SLOT] = _register_item(Catalog.Kind.DYNAMITE, seat)
	inventories[peer_id] = slots
	state.spares = _full_spares()
	state.charges_used = 0


func _full_spares() -> Dictionary:
	return {
		Catalog.Kind.PISTOL: PackedInt32Array([Catalog.MAGAZINE]),
		Catalog.Kind.AUTOMATIC: PackedInt32Array([Catalog.AUTOMATIC_MAGAZINE]),
	}


func send_roster(peer_id: int) -> void:
	_send_slots(peer_id)
	for id in equipment:
		var pilot := _pilot(id)
		var state := equipment[id]
		equip_update.rpc_id(peer_id, id, pilot.arena_life, _presentation(state, _duration(state.phase) - state.left))


func remove_player(peer_id: int, died: bool) -> void:
	if not equipment.has(peer_id):
		return
	var state := equipment[peer_id]
	if state.phase == Catalog.Phase.THROW_LIT:
		_release_lit_charge(peer_id, state, false)
	if died:
		_restore_loadout(peer_id, state)
	disconnected_guests[int(state.seat)] = {"slots": inventories[peer_id], "spares": state.spares, "charges_used": state.charges_used}
	inventories.erase(peer_id)
	equipment.erase(peer_id)


func respawn(peer_id: int) -> void:
	if not multiplayer.is_server() or not equipment.has(peer_id):
		return
	var state := equipment[peer_id]
	if state.phase == Catalog.Phase.THROW_LIT:
		_release_lit_charge(peer_id, state, false)
	_begin(peer_id, state, Catalog.Phase.EMPTY, 0, 0.0)
	state.cooldown = 0.0
	_restore_loadout(peer_id, state)
	_send_slots(peer_id)


func stop() -> void:
	local_player = null
	local_actions.clear()
	requested_actions.clear()
	predicted_shots.clear()
	predicted_cooldown = 0.0
	next_shot_id = 1
	disconnected_guests.clear()
	infinite_magazines = false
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
		local_actions.append({"type": Action.RELOAD, "slot": selected_slot})
		return true
	if event.is_action_pressed("quick_throw"):
		local_actions.append({"type": Action.QUICK_THROW, "slot": GRENADE_SLOT})
		return true
	if event.is_action_pressed("inventory_throw"):
		if not event.is_echo():
			_queue_item_use()
			repeat_fire = Catalog.AUTOMATIC_INTERVAL
		return true
	if event.is_action_pressed("inventory_pickup"):
		local_actions.append({"type": Action.PICKUP, "slot": selected_slot})
		return true
	if event.is_action_pressed("inventory_drop") or (event is InputEventKey and event.pressed \
			and not event.echo and event.physical_keycode == KEY_Q and InputMap.action_has_event("inventory_drop", _old_drop_key())):
		local_actions.append({"type": Action.DROP, "slot": selected_slot})
		return true
	return false


static func _old_drop_key() -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_G
	return event


func _queue_item_use() -> void:
	var action := {"type": Action.USE, "slot": selected_slot}
	if Catalog.is_firearm(local_kinds[selected_slot]):
		var look := local_player.aim_look()
		var pose_tick := 0.0
		if not multiplayer.is_server():
			var host := _pilot(1)
			if host and host.posture == Player.Posture.UPRIGHT and host.net_life == host.arena_life and host.net_body_epoch == host.body_epoch:
				pose_tick = host.displayed_pose_tick
		action.merge({"look": look, "pose_tick": pose_tick, "shot_id": next_shot_id,
			"life": local_player.arena_life, "item": local_slots[selected_slot]})
		if arena.log_hits:
			arena.log_hit_event("input", {"shooter": multiplayer.get_unique_id(), "shot_id": next_shot_id,
				"life": action.life, "look": look, "pose_tick": pose_tick, "rounds": local_rounds[selected_slot]})
		_predict_shot(next_shot_id, look)
		next_shot_id += 1
	local_actions.append(action)


func _select(slot: int) -> void:
	if slot != selected_slot:
		selected_slot = slot
		_emit_slots()
		local_actions.append({"type": Action.SELECT, "slot": slot})


func _physics_process(delta: float) -> void:
	predicted_cooldown = maxf(0.0, predicted_cooldown - delta)
	if not multiplayer.has_multiplayer_peer():
		return
	repeat_fire = maxf(0.0, repeat_fire - delta)
	if is_instance_valid(local_player) and local_player.input_enabled and local_player.can_use_items() \
			and local_player.held_kind == Catalog.Kind.AUTOMATIC and local_player.held_phase == Catalog.Phase.READY \
			and local_kinds[selected_slot] == Catalog.Kind.AUTOMATIC and local_rounds[selected_slot] > 0 \
			and Input.is_action_pressed("inventory_throw") and repeat_fire <= 0.00001:
		_queue_item_use()
		repeat_fire = Catalog.AUTOMATIC_INTERVAL
	_flush_input()
	if not multiplayer.is_server():
		return
	for request in requested_actions:
		_apply_action(request.peer, request.life, request.action, request.slot, request.id,
			request.look, request.shot_id, request.pose_tick)
	requested_actions.clear()
	for peer_id in equipment:
		_advance(peer_id, delta)


func _flush_input() -> void:
	if is_instance_valid(local_player):
		var aim := local_player.wants_item_sight()
		if aim != aim_sent:
			aim_sent = aim
			_submit(Action.AIM, selected_slot, int(aim))
		if local_player.input_enabled:
			for action in local_actions:
				var id := int(action.get("item", 0)) if action.type == Action.PICKUP else int(action.get("item", local_slots[action.slot]))
				if action.type == Action.PICKUP and not action.has("item"):
					id = int(aimed_pickup().get("id", 0))
				if action.type == Action.PICKUP and id <= 0:
					continue
				_submit(action.type, action.slot, id, action)
	local_actions.clear()


func cancel_controls() -> void:
	local_actions.clear()
	aim_sent = false
	if multiplayer.has_multiplayer_peer() and is_instance_valid(local_player):
		_submit(Action.CANCEL, selected_slot, 0)


func _submit(action: int, slot: int, id: int, input: Dictionary = {}) -> void:
	var look: Vector2 = input.get("look", Vector2.ZERO)
	var shot_id := int(input.get("shot_id", 0))
	var pose_tick := float(input.get("pose_tick", 0.0))
	var life := int(input.get("life", local_player.arena_life))
	if arena.log_hits and shot_id > 0:
		var basis := _fire_basis(look)
		arena.log_shot_view(local_player, local_player.shot_eye(),
			muzzle_at(local_player, basis, local_player.held_aim), -basis.z, _profile(local_kinds[slot]), shot_id, pose_tick)
	if multiplayer.is_server():
		_apply_action(1, life, action, slot, id, look, shot_id, pose_tick)
	else:
		request_action.rpc_id(1, life, action, slot, id, look, shot_id, pose_tick)



func aimed_pickup() -> Dictionary:
	if not is_instance_valid(local_player):
		return {}
	var aim := local_player.interaction_ray()
	var start: Vector3 = aim[0]
	var ray := PhysicsRayQueryParameters3D.create(start, start + Vector3(aim[1]) * PICKUP_REACH,
		WORLD_AND_ITEMS | Drop.PICKUP_LAYER)
	ray.collide_with_areas = true
	var result := get_world_3d().direct_space_state.intersect_ray(ray)
	var collider: Node = result.get("collider")
	var item := (collider.get_parent() if collider is Area3D else collider) as Drop
	if not item or not _can_reach(start, item):
		return {}
	return {"id": item.item_id, "distance": start.distance_to(result.position)}


func mobile_item_action(item_id: int) -> void:
	if not is_instance_valid(local_player) or not local_player.can_use_items():
		return
	if item_id > 0:
		local_actions.append({"type": Action.PICKUP, "slot": selected_slot, "item": item_id})
	else:
		local_actions.append({"type": Action.RELOAD, "slot": selected_slot})


@rpc("any_peer", "call_remote", "reliable")
func request_action(life: int, action: int, slot: int, id: int, look: Vector2, shot_id: int, pose_tick: float) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if multiplayer.is_server() and equipment.has(peer) and requested_actions.size() < 32:
		requested_actions.append({"peer": peer, "life": life, "action": action, "slot": slot, "id": id,
			"look": look, "shot_id": shot_id, "pose_tick": pose_tick})


@rpc("authority", "call_remote", "reliable")
func receive_magazines(loaded: int, spares: PackedInt32Array, capacity: int) -> void:
	local_loaded = loaded
	local_magazine_capacity = capacity
	local_spares = spares
	magazines_changed.emit(local_loaded, local_spares, local_magazine_capacity)


@rpc("authority", "call_remote", "reliable")
func receive_slots(slots: PackedInt32Array, kinds: PackedInt32Array, rounds: PackedInt32Array) -> void:
	local_slots = slots
	local_kinds = kinds
	local_rounds = rounds
	_emit_slots()


func _send_slots(peer_id: int) -> void:
	var slots := inventories[peer_id]
	var kinds := PackedInt32Array()
	var rounds := PackedInt32Array()
	for id in slots:
		var entry: Dictionary = items.get(id, {})
		kinds.append(entry.get("kind", Catalog.Kind.NONE))
		# A pistol without a magazine reports -1 so the slot shows a dash.
		var unloaded: bool = Catalog.is_firearm(int(entry.get("kind", Catalog.Kind.NONE))) and not entry.get("loaded", false)
		rounds.append(-1 if unloaded else entry.get("ammo", 0))
	var loaded := -1
	var state := equipment[peer_id]
	var weapon_slot := int(state.wish)
	if not Catalog.is_firearm(kinds[weapon_slot]):
		weapon_slot = kinds.find(Catalog.Kind.PISTOL)
		if weapon_slot < 0:
			weapon_slot = kinds.find(Catalog.Kind.AUTOMATIC)
	if weapon_slot >= 0:
		loaded = rounds[weapon_slot]
	var spares: PackedInt32Array = state.spares.get(kinds[weapon_slot], PackedInt32Array()) if weapon_slot >= 0 else PackedInt32Array()
	var capacity := Catalog.magazine_size(kinds[weapon_slot]) if weapon_slot >= 0 else Catalog.MAGAZINE
	if infinite_magazines and weapon_slot >= 0:
		spares = PackedInt32Array([-1])
	if peer_id == 1:
		receive_slots(slots, kinds, rounds)
		receive_magazines(loaded, spares, capacity)
	else:
		receive_slots.rpc_id(peer_id, slots, kinds, rounds)
		receive_magazines.rpc_id(peer_id, loaded, spares, capacity)


func _emit_slots() -> void:
	slots_changed.emit(local_kinds, selected_slot, local_rounds)
	magazines_changed.emit(local_loaded, local_spares, local_magazine_capacity)


func _apply_action(peer_id: int, life: int, action: int, slot: int, item_id: int, look: Vector2,
		shot_id: int, pose_tick: float) -> void:
	var pilot := _pilot(peer_id)
	if not pilot or pilot.arena_life != life or not equipment.has(peer_id) or slot < 0 or slot >= SLOT_COUNT:
		return
	var state := equipment[peer_id]
	if action == Action.USE and shot_id > 0:
		if shot_id <= state.last_shot:
			if arena.log_hits:
				arena.log_hit_event("duplicate_shot", {"shooter": peer_id, "life": life, "shot_id": shot_id})
			return
		state.last_shot = shot_id
	var slots := inventories[peer_id]
	if action == Action.SELECT:
		state.wish = slot
		_send_slots(peer_id)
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
	if action == Action.QUICK_THROW:
		_quick_throw(peer_id, pilot, state, slots)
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
	if not pilot.can_hold(kind):
		return
	if kind == Catalog.Kind.DYNAMITE and action == Action.USE:
		_start_throw(peer_id, pilot, state)
	elif Catalog.is_firearm(kind):
		if action == Action.USE and shot_id > 0:
			_fire(peer_id, pilot, state, look, shot_id, pose_tick)
		elif action == Action.RELOAD and _can_reload(pilot, state, items[item_id]):
			state.inserted = false
			state.ejected = not items[item_id].get("loaded", true)
			state.had_magazine = not state.ejected
			_begin(peer_id, state, Catalog.Phase.RELOAD, item_id, Catalog.RELOAD_TIME)


# The server may supply unlimited spares, but every loaded magazine is finite.
func _can_reload(pilot: Player, state: Dictionary, entry: Dictionary) -> bool:
	var spares: PackedInt32Array = state.spares.get(int(entry.kind), PackedInt32Array())
	var loaded: bool = entry.get("loaded", true)
	return pilot.has_two_hands() and pilot.net_grounded and not pilot.net_sprinting and (infinite_magazines or not spares.is_empty()) \
		and (not loaded or int(entry.ammo) < Catalog.magazine_size(int(entry.kind)))


func _set_aim(peer_id: int, pilot: Player, state: Dictionary, enabled: bool) -> void:
	var kind := int(items.get(state.id, {}).get("kind", Catalog.Kind.NONE))
	var aim: bool = enabled and Catalog.is_firearm(kind) and state.phase == Catalog.Phase.READY 		and pilot.can_use_items() and pilot.net_grounded
	if state.aim != aim:
		state.aim = aim
		equip_update.rpc(peer_id, pilot.arena_life, _presentation(state, _duration(state.phase) - state.left))


func _fire(peer_id: int, pilot: Player, state: Dictionary, look: Vector2, shot_id: int, pose_tick: float) -> void:
	if state.cooldown > 0.00001 or not look.is_finite() or not pilot.net_grounded 			or pilot.net_sprinting or pilot.net_speed > 3.78:
		if arena.log_hits:
			arena.log_hit_event("host_fire_rejected", {"shooter": peer_id, "life": pilot.arena_life, "shot_id": shot_id,
				"cooldown": state.cooldown, "finite_look": look.is_finite(), "grounded": pilot.net_grounded,
				"sprinting": pilot.net_sprinting, "speed": pilot.net_speed})
		return
	var basis := _fire_basis(look)
	var eye := pilot.shot_eye()
	var muzzle := muzzle_at(pilot, basis, state.aim)
	var entry := items[int(state.id)]
	var kind := int(entry.kind)
	state.cooldown = Catalog.fire_interval(kind)
	if int(entry.ammo) <= 0:
		pistol_report.rpc(peer_id, pilot.arena_life, shot_id, muzzle, -basis.z, false, {}, kind, muzzle)
		return
	entry.ammo = int(entry.ammo) - 1
	_send_slots(peer_id)
	var direction := shot_direction(basis, kind, state.aim, shot_id, peer_id)
	var hit: Dictionary = arena.fire_point(pilot, eye, muzzle, direction, _profile(kind), shot_id, pose_tick)
	pistol_report.rpc(peer_id, pilot.arena_life, shot_id, hit.muzzle, hit.direction, true, hit.surface, kind, hit.end)


# Shared deterministic direction for the current host tuning. Hip fire
# keeps the previous envelope; only the automatic's sights tighten it.
static func shot_direction(basis: Basis, kind: int, aimed: bool, shot_id: int, peer_id: int) -> Vector3:
	var direction := -basis.z
	if kind != Catalog.Kind.AUTOMATIC:
		return direction
	var spread := 0.015 if aimed else 0.048
	var scatter := RandomNumberGenerator.new()
	scatter.seed = shot_id * 65537 + peer_id
	return (direction + basis.x * scatter.randf_range(-spread, spread)
		+ basis.y * scatter.randf_range(-spread, spread)).normalized()


static func _fire_basis(look: Vector2) -> Basis:
	return Basis.from_euler(Vector3(clampf(look.y, -Player.MAX_PITCH, Player.MAX_PITCH),
		wrapf(look.x, -PI, PI), 0.0))


static func muzzle_at(pilot: Player, basis: Basis, aim: bool) -> Vector3:
	var side := 1.0 if pilot.firing_hand() == 1 else -1.0
	var grip := Vector3(Catalog.HIP.x * side, Catalog.HIP.y, Catalog.HIP.z)
	if aim:
		grip = Motion.SIGHT
	var muzzle := Catalog.AUTOMATIC_MUZZLE if pilot.held_kind == Catalog.Kind.AUTOMATIC else Catalog.MUZZLE
	return pilot.shot_eye() + basis * (grip + muzzle)


static func _profile(kind: int) -> Dictionary:
	return Projectile.AUTOMATIC if kind == Catalog.Kind.AUTOMATIC else Projectile.PISTOL


@rpc("authority", "call_local", "reliable")
func pistol_report(peer_id: int, life: int, shot_id: int, muzzle: Vector3, direction: Vector3, fired: bool, surface: Dictionary, kind: int, end: Vector3) -> void:
	var pilot := _pilot(peer_id)
	# A guest already played its own shot when the button went down.
	var predicted := peer_id == multiplayer.get_unique_id() and _take_prediction(shot_id, life, fired)
	if arena.log_hits:
		arena.log_hit_event("fire_report", {"shooter": peer_id, "life": life, "shot_id": shot_id, "fired": fired,
			"reused_local_cue": predicted, "wall": surface.get("position")})
	if not predicted:
		if pilot and pilot.arena_life == life and fired:
			pilot.pistol_kick(Catalog.AUTOMATIC_CAMERA_KICK if kind == Catalog.Kind.AUTOMATIC else 0.0)
		_shot_cues(pilot, muzzle, direction, fired, kind)
	if fired:
		FX.tracer(arena.effects, muzzle, end)
	if not surface.is_empty():
		FX.surface(arena.effects, surface.position, surface.normal)
		RoomSound.play("hit_wall", surface.position)
		if surface.has("ricochet"):
			var ricochet: Vector3 = surface.ricochet
			FX.tracer(arena.effects, Vector3(surface.position) + Vector3(surface.normal) * 0.025, ricochet, true)
			positional_ricochet(ricochet)


func positional_ricochet(at: Vector3) -> void:
	RoomSound.play("hit_wall", at, -12.0)
	if is_instance_valid(local_player) and local_player.arena_position().distance_to(at) < 1.8:
		local_player.soft_ricochet()


func _shot_cues(pilot: Player, muzzle: Vector3, direction: Vector3, fired: bool, kind: int) -> void:
	FX.shot(arena.effects, muzzle, direction, fired)
	RoomSound.play(("automatic" if kind == Catalog.Kind.AUTOMATIC else "gunshot") if fired else "dry_fire", muzzle, 0.0, pilot == local_player)
	if fired and pilot:
		var floor_at := pilot.arena_position() + Vector3.RIGHT.rotated(Vector3.UP, pilot.net_yaw) * 0.45
		get_tree().create_timer(randf_range(0.42, 0.62)).timeout.connect(func():
			RoomSound.play("casing", floor_at + Vector3.UP * 0.02))


# A guest plays its own shot at once, with the same checks the host makes,
# and skips the host's report for it when it arrives.
func _predict_shot(shot_id: int, look: Vector2) -> void:
	if multiplayer.is_server() or not is_instance_valid(local_player) or not local_player.input_enabled:
		return
	var pilot := local_player
	var kind := local_kinds[selected_slot]
	if not Catalog.is_firearm(kind) or pilot.held_kind != kind or pilot.held_phase != Catalog.Phase.READY \
			or not pilot.can_hold(kind) or predicted_cooldown > 0.00001:
		return
	if not (pilot.posture == Player.Posture.PRONE or pilot.net_grounded) or pilot.net_sprinting or pilot.net_speed > 3.78:
		return
	_expire_predictions()
	var item_id := local_slots[selected_slot]
	var available := local_rounds[selected_slot]
	for prediction in predicted_shots.values():
		if prediction.fired and prediction.item == item_id and prediction.life == pilot.arena_life:
			available -= 1
	var fired := available > 0
	var basis := _fire_basis(look)
	predicted_cooldown = Catalog.fire_interval(kind)
	predicted_shots[shot_id] = {"time": Time.get_ticks_msec(), "fired": fired, "item": item_id, "life": pilot.arena_life}
	if fired:
		pilot.pistol_kick(Catalog.AUTOMATIC_CAMERA_KICK if kind == Catalog.Kind.AUTOMATIC else 0.0)
	_shot_cues(pilot, muzzle_at(pilot, basis, pilot.held_aim), -basis.z, fired, kind)


func _take_prediction(shot_id: int, life: int, fired: bool) -> bool:
	_expire_predictions()
	var prediction: Dictionary = predicted_shots.get(shot_id, {})
	predicted_shots.erase(shot_id)
	return not prediction.is_empty() and prediction.life == life and prediction.fired == fired


func _expire_predictions() -> void:
	var now := Time.get_ticks_msec()
	for shot_id in predicted_shots.keys():
		if now - int(predicted_shots[shot_id].time) > PREDICTION_WINDOW_MS:
			predicted_shots.erase(shot_id)



func _pickup(peer_id: int, pilot: Player, slots: PackedInt32Array, slot: int, id: int) -> void:
	var item: Drop = world_items.get(id)
	if not item:
		return
	var free := GRENADE_SLOT if item.kind == Catalog.Kind.DYNAMITE else (slot if slot < GRENADE_SLOT and slots[slot] == 0 else -1)
	if free < 0 and Catalog.is_firearm(item.kind):
		for index in range(GRENADE_SLOT):
			if slots[index] == 0:
				free = index
				break
	if free >= 0 and slots[free] != 0:
		return
	var eyes := pilot.arena_position() + Vector3.UP * pilot.inventory_eye_height()
	if free < 0 or not item or not _can_reach(eyes, item):
		return
	if item.kind == Catalog.Kind.DYNAMITE:
		var capacity := Catalog.CHARGES_PER_LIFE - int(equipment[peer_id].charges_used)
		for held_id in slots:
			var entry: Dictionary = items.get(held_id, {})
			if entry.get("kind") == Catalog.Kind.DYNAMITE:
				capacity -= int(entry.ammo)
		if int(items[id].ammo) > capacity:
			return
	elif Catalog.is_firearm(item.kind):
		var seat := int(equipment[peer_id].seat)
		if items[id].seat != seat:
			var owned := 0
			for entry in items.values():
				if Catalog.is_firearm(entry.kind) and entry.seat == seat:
					owned += 1
			if owned >= SLOT_COUNT - 1:
				return
			items[id].seat = seat
	world_items.erase(id)
	item_sound.rpc("pickup", item.global_position)
	# Deactivate immediately so a second pickup in the same tick sees the new owner.
	item.queue_free()
	slots[free] = id
	inventories[peer_id] = slots
	_send_slots(peer_id)


@rpc("authority", "call_local", "reliable")
func item_sound(cue: String, at: Vector3) -> void:
	if cue in ["pickup", "item_drop", "throw"]:
		RoomSound.play(cue, at)


func _advance(peer_id: int, delta: float) -> void:
	var pilot := _pilot(peer_id)
	if not pilot:
		return
	var state := equipment[peer_id]
	state.cooldown = maxf(0.0, float(state.cooldown) - delta)
	if not pilot.can_use_items():
		if state.phase == Catalog.Phase.THROW_LIT:
			_release_lit_charge(peer_id, state, false)
			_send_slots(peer_id)
		if state.phase != Catalog.Phase.EMPTY:
			_begin(peer_id, state, Catalog.Phase.EMPTY, 0, 0.0)
		return
	var slots := inventories[peer_id]
	var desired := int(slots[state.wish])
	match int(state.phase):
		Catalog.Phase.EMPTY:
			if desired > 0 and pilot.can_hold(int(items[desired].kind)):
				state.slot = state.wish
				_begin(peer_id, state, Catalog.Phase.DRAW, desired, Catalog.DRAW_TIME)
		Catalog.Phase.READY:
			if desired != state.id or not pilot.can_hold(int(items[state.id].kind)):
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


func _quick_throw(peer_id: int, pilot: Player, state: Dictionary, slots: PackedInt32Array) -> void:
	if not pilot.can_hold(Catalog.Kind.DYNAMITE) or arena.has_active_charge(peer_id) \
			or state.charges_used >= Catalog.CHARGES_PER_LIFE or state.phase in [Catalog.Phase.THROW_WINDUP, Catalog.Phase.THROW_LIT]:
		return
	var id := int(slots[GRENADE_SLOT])
	var entry: Dictionary = items.get(id, {})
	if entry.get("kind") != Catalog.Kind.DYNAMITE or int(entry.get("ammo", 0)) <= 0:
		return
	var release: Dictionary = arena.charge_release_pose(pilot)
	if release.is_empty() or not release.clear or not arena.release_charge(peer_id, release, 0.0, true):
		return
	state.charges_used += 1
	entry.ammo -= 1
	if int(entry.ammo) == 0:
		slots[GRENADE_SLOT] = 0
		inventories[peer_id] = slots
		items.erase(id)
		if state.id == id:
			_begin(peer_id, state, Catalog.Phase.EMPTY, 0, 0.0)
	_send_slots(peer_id)


func _start_throw(peer_id: int, pilot: Player, state: Dictionary) -> void:
	if arena.has_active_charge(peer_id) or state.charges_used >= Catalog.CHARGES_PER_LIFE or items[state.id].ammo <= 0:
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
			_send_slots(peer_id)
			_begin(peer_id, state, Catalog.Phase.THROW_RECOVER, state.id, Catalog.THROW_RECOVER_TIME)
		Catalog.Phase.THROW_RECOVER:
			_begin(peer_id, state, Catalog.Phase.EMPTY, 0, 0.0)


func _release_lit_charge(peer_id: int, state: Dictionary, thrown: bool) -> void:
	var lit_for := Catalog.THROW_LIT_TIME - float(state.left)
	if not arena.release_charge(peer_id, state.charge_release, lit_for, thrown):
		return
	var id := int(state.id)
	state.charges_used += 1
	items[id].ammo -= 1
	if items[id].ammo == 0:
		var slots := inventories[peer_id]
		slots[state.slot] = 0
		inventories[peer_id] = slots
		items.erase(id)
		state.id = 0


func _advance_reload(peer_id: int, pilot: Player, state: Dictionary, desired: int, delta: float) -> void:
	if desired != state.id:
		_begin(peer_id, state, Catalog.Phase.HOLSTER, state.id, Catalog.HOLSTER_TIME)
		return
	if not pilot.has_two_hands() or not pilot.net_grounded:
		_begin(peer_id, state, Catalog.Phase.READY, state.id, 0.0)
		return
	state.left = maxf(0.0, float(state.left) - delta)
	var entry := items[int(state.id)]
	var age := Catalog.RELOAD_TIME - float(state.left)
	if not state.ejected and age >= Catalog.RELOAD_EJECT:
		state.ejected = true
		_eject_magazine(pilot, int(entry.ammo), int(entry.kind))
		entry.ammo = 0
		entry.loaded = false
		_send_slots(peer_id)
	if not state.inserted and age >= Catalog.RELOAD_INSERT:
		state.inserted = true
		var spares: PackedInt32Array = state.spares.get(int(entry.kind), PackedInt32Array())
		if infinite_magazines:
			entry.ammo = Catalog.magazine_size(int(entry.kind))
			entry.loaded = true
		elif not spares.is_empty():
			entry.ammo = spares[spares.size() - 1]
			spares.remove_at(spares.size() - 1)
			state.spares[int(entry.kind)] = spares
			entry.loaded = true
		_send_slots(peer_id)
	if state.left <= 0.0:
		_begin(peer_id, state, Catalog.Phase.READY, state.id, 0.0)



func _eject_magazine(pilot: Player, rounds: int, kind: int) -> void:
	var at: Variant = pilot.pose.magazine_transform(pilot.firing_hand(), kind)
	var place: Transform3D
	if at is Transform3D:
		place = at
	else:
		var eye := pilot.arena_position() + Vector3.UP * (pilot.inventory_eye_height() - 0.45)
		place = Transform3D(Basis(Vector3.UP, pilot.net_yaw), eye + Vector3.FORWARD.rotated(Vector3.UP, pilot.net_yaw) * 0.3)
	var drift := pilot.net_motion * 0.8 + Vector3.DOWN * 0.4
	magazine_ejected.rpc(place, drift, rounds, kind)


@rpc("authority", "call_local", "reliable")
func magazine_ejected(place: Transform3D, motion: Vector3, rounds: int, kind: int) -> void:
	var body := RigidBody3D.new()
	body.name = "EjectedMagazine"
	body.collision_layer = 0
	body.collision_mask = 1
	body.mass = 0.25
	body.continuous_cd = true
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.05, 0.075, 0.062)
	shape.shape = box
	shape.position.y = 0.026
	body.add_child(shape)
	var model := Catalog.build_magazine(kind)
	body.add_child(model)
	body.set_meta("rounds", rounds)
	body.add_to_group("ejected_magazines")
	body.contact_monitor = true
	body.max_contacts_reported = 2
	var clacks := [0]
	body.body_entered.connect(func(_other: Node):
		if clacks[0] < 2 and body.linear_velocity.length() > 0.6:
			RoomSound.play("mag_drop", body.global_position, -6.0 * clacks[0])
			clacks[0] += 1)
	arena.effects.add_child(body)
	body.global_transform = place
	body.linear_velocity = motion
	body.angular_velocity = Vector3(1.7, 0.4, -2.3)
	var fade := body.create_tween()
	fade.tween_interval(EJECTED_SECONDS - 0.4)
	fade.tween_property(model, "scale", Vector3.ONE * 0.01, 0.4)
	fade.tween_callback(body.queue_free)


func _release_item(peer_id: int, pilot: Player, state: Dictionary, slots: PackedInt32Array) -> void:
	var at: Variant = _drop_position(pilot)
	var heading := Vector3.FORWARD.rotated(Vector3.UP, pilot.net_yaw)
	if at is Vector3 and _spawn_drop(state.id, at, heading * 1.15 + Vector3.UP * 0.34):
		items[state.id].slot = state.slot
		item_sound.rpc("throw", at)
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
	var entry: Dictionary = items.get(state.id, {})
	var kind := Catalog.Kind.DYNAMITE if state.phase == Catalog.Phase.THROW_RECOVER else int(entry.get("kind", Catalog.Kind.NONE))
	var magazine := 0
	if entry.get("loaded", true):
		magazine |= Catalog.MAG_LOADED
	if state.phase != Catalog.Phase.RELOAD or state.get("had_magazine", true):
		magazine |= Catalog.MAG_HAD
	return {"kind": kind,
		"phase": state.phase, "age": maxf(0.0, age), "serial": state.serial, "aim": state.aim, "mag": magazine}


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


func _register_item(kind: int, seat := -1) -> int:
	var id := next_item_id
	next_item_id += 1
	var ammo := 0
	if Catalog.is_firearm(kind):
		ammo = Catalog.magazine_size(kind)
	elif kind == Catalog.Kind.DYNAMITE:
		ammo = 1 if seat < 0 else Catalog.CHARGES_PER_LIFE
	items[id] = {"kind": kind, "ammo": ammo, "loaded": Catalog.is_firearm(kind), "seat": seat, "slot": -1}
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


func _pilot(id: int) -> Player:
	return players.get_node_or_null(str(id)) as Player
