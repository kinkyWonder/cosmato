extends Node3D

signal respawned(peer_id: int)

const Player := preload("res://player.gd")
const Limbs := preload("res://pilot_limbs.gd")
const Charge := preload("res://arena_charge.gd")
const ChargeScene := preload("res://arena_charge.tscn")
const Effects := preload("res://arena_fx.gd")
const Wave := preload("res://blast_wave.gd")
const WAVE_RADIUS := Wave.RADIUS

@onready var players: Node3D = $"../Players"
@onready var charges: Node3D = $Charges
@onready var charge_spawner: MultiplayerSpawner = $ChargeSpawner
@onready var effects: Node3D = $Effects

var states: Dictionary[int, Dictionary] = {}
var active_charges: Dictionary[int, Charge] = {}
var next_charge := 1
var clearance := SphereShape3D.new()


func _ready() -> void:
	charge_spawner.spawn_function = _make_charge
	clearance.radius = 0.12


func track_spawn(pilot: Player) -> void:
	var peer_id := str(pilot.name).to_int()
	if not states.has(peer_id):
		states[peer_id] = {"mask": 0, "life": 0, "held": true}
	var state := states[peer_id]
	pilot.apply_arena_state(state.mask, state.life, state.held)


func untrack(peer_id: int) -> void:
	states.erase(peer_id)


func send_roster(peer_id: int) -> void:
	receive_roster.rpc_id(peer_id, states)


@rpc("authority", "call_remote", "reliable")
func receive_roster(roster: Dictionary) -> void:
	for peer_id: int in roster:
		var state: Dictionary = roster[peer_id]
		_apply_state(peer_id, state.mask, state.life, state.held)


func clear() -> void:
	states.clear()
	active_charges.clear()
	for container in [charges, effects]:
		for child in container.get_children():
			container.remove_child(child)
			child.queue_free()
	next_charge = 1


func set_selected(slot: int) -> void:
	if multiplayer.is_server():
		_change_held(1, slot == 0)
	else:
		request_held.rpc_id(1, slot == 0)


@rpc("any_peer", "call_remote", "reliable")
func request_held(held: bool) -> void:
	if multiplayer.is_server():
		_change_held(multiplayer.get_remote_sender_id(), held)


func _change_held(peer_id: int, held: bool) -> void:
	var pilot := _pilot(peer_id)
	if not pilot or not states.has(peer_id):
		return
	var current := states[peer_id]
	if current.held != held and pilot.can_use_items():
		sync_state.rpc(peer_id, current.mask, current.life, held)


func try_throw(peer_id: int) -> void:
	var pilot := _pilot(peer_id)
	if not pilot or not pilot.can_use_items() or active_charges.has(peer_id):
		return
	var yaw := pilot.look_yaw if peer_id == 1 else pilot.net_yaw
	var pitch := pilot.look_pitch if peer_id == 1 else pilot.net_pitch
	var origin := pilot.arena_position()
	var launch := Basis.from_euler(Vector3(pitch, yaw, 0.0)) * Vector3.FORWARD
	var right := Basis(Vector3.UP, yaw) * Vector3.RIGHT
	var side := 1.0 if Limbs.throwing_hand(pilot.limb_mask) == Limbs.Limb.RIGHT_ARM else -1.0
	var chest := origin + Vector3.UP * 1.34
	var space := get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = clearance
	query.collision_mask = 1
	query.transform.origin = chest
	if not space.intersect_shape(query, 1).is_empty():
		return
	query.motion = launch * 0.66 + right * 0.23 * side
	var travel := space.cast_motion(query)[0]
	if travel < 0.25:
		return
	var spawn_at := chest + query.motion * minf(travel * 0.96, 1.0)
	var charge := charge_spawner.spawn({"id": next_charge, "owner": peer_id, "position": spawn_at,
		"motion": launch * 10.0 + Vector3.UP * 1.55, "yaw": yaw}) as Charge
	if charge:
		next_charge += 1
		throw_feedback.rpc(peer_id)


func _make_charge(data: Dictionary) -> Node:
	var charge := ChargeScene.instantiate() as Charge
	charge.name = "Charge%d" % data.id
	charge.owner_id = data.owner
	charge.position = data.position
	charge.rotation.y = data.yaw
	charge.net_transform = charge.transform
	if multiplayer.is_server():
		active_charges[charge.owner_id] = charge
		charge.linear_velocity = data.motion
		charge.angular_velocity = Vector3(3.2, 1.0, 2.3)
		charge.burned_out.connect(_detonate)
	return charge


@rpc("authority", "call_local", "reliable")
func throw_feedback(peer_id: int) -> void:
	var pilot := _pilot(peer_id)
	if pilot and pilot.is_multiplayer_authority():
		pilot.throw_recoil = 1.0


func _detonate(body: RigidBody3D) -> void:
	var charge := body as Charge
	if active_charges.get(charge.owner_id) != charge:
		return
	active_charges.erase(charge.owner_id)
	var point := charge.global_position
	var hits: Array[Dictionary] = []
	for child in players.get_children():
		var pilot := child as Player
		if not pilot or pilot.is_queued_for_deletion():
			continue
		var peer_id := str(pilot.name).to_int()
		var origin := pilot.arena_position()
		var horizontal := Vector3(origin.x - point.x, 0.0, origin.z - point.z)
		var distance := horizontal.length()
		if distance > WAVE_RADIUS:
			continue
		var force := maxf(0.10, 1.0 - distance / WAVE_RADIUS)
		var direction := horizontal.normalized() if distance > 0.05 else Vector3.FORWARD.rotated(Vector3.UP, pilot.net_yaw)
		var fragments := Limbs.hits(pilot.limb_mask, origin, pilot.net_body_yaw, point)
		var mask := pilot.limb_mask
		for fragment in fragments:
			mask = Limbs.with_loss(mask, fragment.limb, fragment.state)
		hits.append({"target": peer_id, "life": pilot.arena_life, "mask": mask,
			"push": direction * (0.65 + 8.1 * force * force) + Vector3.UP * (0.25 + 2.9 * force),
			"force": Wave.strength_at(distance), "echo": Wave.reflection(point, origin + Vector3.UP * Player.EYE_HEIGHT), "parts": fragments, "yaw": pilot.net_body_yaw, "color": pilot.color_id})
	play_blast.rpc(point, hits)
	charge.queue_free()


@rpc("authority", "call_local", "reliable")
func play_blast(point: Vector3, hits: Array) -> void:
	Effects.explosion(effects, point, WAVE_RADIUS)
	for hit: Dictionary in hits:
		var pilot := _pilot(hit.target)
		if not pilot or pilot.arena_life != hit.life:
			continue
		_apply_state(hit.target, hit.mask, hit.life, pilot.charge_selected)
		if pilot.is_multiplayer_authority():
			pilot.push_by_blast(hit.push, hit.force, hit.echo)
		for fragment: Dictionary in hit.parts:
			Effects.fragment(effects, pilot, fragment, hit.color, hit.yaw, point)


func respawn_local() -> void:
	if multiplayer.is_server():
		_respawn_peer(1)
	else:
		request_respawn.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func request_respawn() -> void:
	if multiplayer.is_server():
		_respawn_peer(multiplayer.get_remote_sender_id())


func _respawn_peer(peer_id: int) -> void:
	var pilot := _pilot(peer_id)
	if pilot and states.has(peer_id):
		sync_state.rpc(peer_id, 0, pilot.arena_life + 1, pilot.charge_selected)


@rpc("authority", "call_local", "reliable")
func sync_state(peer_id: int, mask: int, life: int, held: bool) -> void:
	_apply_state(peer_id, mask, life, held)


func _apply_state(peer_id: int, mask: int, life: int, held: bool) -> void:
	var pilot := _pilot(peer_id)
	if pilot and life < pilot.arena_life:
		return
	states[peer_id] = {"mask": mask, "life": life, "held": held}
	if pilot:
		var renewed := life > pilot.arena_life
		pilot.apply_arena_state(mask, life, held)
		if renewed:
			respawned.emit(peer_id)


func _pilot(peer_id: int) -> Player:
	return players.get_node_or_null(str(peer_id)) as Player
