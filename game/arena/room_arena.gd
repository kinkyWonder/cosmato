extends Node3D

signal local_hit_confirmed
signal audible_decoy(at: Vector3, radius: float, source_id: int)

signal respawned(peer_id: int)

const Relay := preload("res://game/arena/relay.gd")
const Player := preload("res://game/player/player.gd")
const Limbs := preload("res://game/player/pilot_limbs.gd")
const Charge := preload("res://game/arena/arena_charge.gd")
const Pattern := preload("res://game/arena/charge_pattern.gd")
const ChargeScene := preload("res://game/arena/arena_charge.tscn")
const Catalog := preload("res://game/items/item_catalog.gd")
const ItemMotion := preload("res://game/items/item_motion.gd")
const Effects := preload("res://game/arena/arena_fx.gd")
const Wave := preload("res://game/arena/blast_wave.gd")
const WAVE_RADIUS := Wave.RADIUS
const Ragdoll := preload("res://game/player/pilot_ragdoll.gd")
const Recovery := preload("res://game/player/pilot_recovery.gd")
const Projectile := preload("res://game/arena/arena_projectile.gd")
const Blood := preload("res://game/arena/arena_blood.gd")
const Damage := preload("res://game/player/pilot_damage.gd")
const Prone := preload("res://game/player/pilot_prone.gd")
const RoomSound := preload("res://game/audio/room_sound.gd")
const BODY_INTERVAL := 0.05
const BLOOD_INTERVAL := 0.26
const RESPAWN_GUARD_MS := 1500
const DRAG_REACH := 1.82
const DRAG_BREAK_REACH := 2.65
const DRAG_ASSIST_REACH := 1.20
const DRAG_PENDING_SECONDS := 0.62
const DRAG_BLOCK_GRACE := 0.18
const DRAG_ANCHORS := [Limbs.Part.TORSO, Limbs.Part.PELVIS]
# Up to 350 ms at 60 physics ticks per second.
const HIT_HISTORY_TICKS := 21

@onready var players: Node3D = $"../Players"
@onready var charges: Node3D = $Charges
@onready var charge_spawner: MultiplayerSpawner = $ChargeSpawner
@onready var effects: Node3D = $Effects
@onready var room = $"../Room"

var states: Dictionary[int, Dictionary] = {}
var relay := Relay.new()
var teams: Dictionary = {}
var seat_teams: Dictionary = {}
var score := PackedInt32Array([0, 0])
var active_charges: Dictionary[int, Charge] = {}
var next_charge := 1
var next_puncture := 1
var clearance := SphereShape3D.new()
var ragdolls := Node3D.new()
var blood := Blood.new()
var falling: Dictionary[int, Ragdoll] = {}
var rising: Dictionary[int, Recovery] = {}
var body_time := 0.0
var blood_time := 0.0
var damage_books: Dictionary[int, Damage] = {}
# Host only; a timer belongs to a particular life, never to a gun or effect.
var spawn_guards: Dictionary[int, Vector2i] = {}
# Host-only restraints. Both actor IDs and life tokens replicate on each edge.
var drags: Dictionary[int, Dictionary] = {}
var pending_drags: Dictionary[int, Dictionary] = {}
var drag_inputs: Dictionary[int, Dictionary] = {}
var shoulder_carries: Dictionary[int, Dictionary] = {}
var shoulder_inputs: Dictionary[int, Dictionary] = {}
var rng := RandomNumberGenerator.new()

var log_hits := OS.get_cmdline_user_args().has("--hit-diagnostics")
var peer_pose_history: Dictionary[int, Array] = {}
var host_pose_history: Array[Dictionary] = []


func _ready() -> void:
	charge_spawner.spawn_function = _make_charge
	clearance.radius = 0.17
	rng.randomize()
	add_child(ragdolls)
	add_child(blood)
	relay.name = "Relay"
	add_child(relay)


func team_for(peer_id: int) -> int:
	return int(teams.get(peer_id, 0))


func teammates(first: int, second: int) -> bool:
	var team := team_for(first)
	return first != second and team > 0 and team == team_for(second)


func track_spawn(pilot: Player) -> void:
	var peer_id := str(pilot.name).to_int()
	var seat := int(pilot.get_meta("seat", -1))
	if seat >= 0:
		seat_teams[seat] = team_for(peer_id)
	if not states.has(peer_id):
		states[peer_id] = {"mask": 0, "life": 0, "held": true}
	var state := states[peer_id]
	pilot.apply_arena_state(state.mask, state.life, state.held)


func untrack(peer_id: int) -> bool:
	var pilot := _pilot(peer_id)
	var died := pilot != null and _confirm_death(peer_id, pilot)
	if relay.rules and pilot:
		var old_seat := int(pilot.get_meta("seat", -1))
		if old_seat >= 0 and old_seat < score.size():
			relay.rules.depart(old_seat, score)
			receive_score.rpc(score)
	_stop_drags_for(peer_id)
	states.erase(peer_id)
	damage_books.erase(peer_id)
	spawn_guards.erase(peer_id)
	peer_pose_history.erase(peer_id)
	_discard_body(peer_id)
	return died


func send_roster(peer_id: int) -> void:
	var bodies: Dictionary = {}
	var punctures: Dictionary = {}
	for id in states:
		var pilot := _pilot(id)
		if pilot and not pilot.punctures.entries.is_empty():
			punctures[id] = pilot.punctures.entries.values()
		if pilot and pilot.posture != Player.Posture.UPRIGHT:
			bodies[id] = {"epoch": pilot.body_epoch, "mode": pilot.posture,
				"frame": _current_frame(id, pilot), "heading": pilot.body_heading, "at": pilot.global_position}
	receive_roster.rpc_id(peer_id, states, bodies, blood.marks.values(), punctures)
	receive_score.rpc_id(peer_id, score)
	relay.send_state(peer_id)
	for node in effects.get_children():
		if node is Pattern and not node.is_queued_for_deletion():
			show_pattern.rpc_id(peer_id, node.source, node.effect, node.points, node.age)
	for carrier_id in drags:
		var record := drags[carrier_id]
		drag_state.rpc_id(peer_id, carrier_id, int(record.carrier_life),
			int(record.target), int(record.target_life), true, teammates(carrier_id, record.target))
	for carrier_id in shoulder_carries:
		var carry := shoulder_carries[carrier_id]
		shoulder_state.rpc_id(peer_id, carrier_id, int(carry.carrier_life),
			int(carry.target), int(carry.target_life), true)
	for id in damage_books:
		var book := damage_books[id]
		var pilot := _pilot(id)
		if pilot and (book.blood_loss > 0.0 or book.damaged() or pilot.sealed_stump_mask != 0 or pilot.punctures.treated_through > 0):
			receive_vitals.rpc_id(peer_id, id, book.life, book.blood_loss, book.encoded_severity(),
				pilot.sealed_stump_mask, pilot.punctures.treated_through)
		if book.critical:
			critical_state.rpc_id(peer_id, id, book.life, book.critical_headshot, book.critical_age)
			if book.critical_ground_age >= 0.0:
				critical_touchdown.rpc_id(peer_id, id, book.life, book.critical_ground_age)


@rpc("authority", "call_remote", "reliable")
func receive_roster(roster: Dictionary, bodies: Dictionary, marks: Array, punctures: Dictionary) -> void:
	for peer_id: int in roster:
		var state: Dictionary = roster[peer_id]
		_apply_state(peer_id, state.mask, state.life, state.held)
	for peer_id: int in bodies:
		var state: Dictionary = bodies[peer_id]
		body_phase(peer_id, roster[peer_id].life, state.epoch, state.mode, state.frame, state.get("at", Vector3.ZERO), state.heading)
	for peer_id: int in punctures:
		var pilot := _pilot(peer_id)
		if pilot and pilot.arena_life == int(roster[peer_id].life):
			for record: Dictionary in punctures[peer_id]:
				pilot.punctures.record(record, pilot.pose.parts)
	receive_marks(marks)


func configure_capacity(capacity: int) -> void:
	score.resize(clampi(capacity, 2, 8))
	score.fill(0)


func clear() -> void:
	relay.configure("")
	states.clear()
	teams.clear()
	seat_teams.clear()
	score.fill(0)
	damage_books.clear()
	drags.clear()
	pending_drags.clear()
	drag_inputs.clear()
	shoulder_carries.clear()
	shoulder_inputs.clear()
	spawn_guards.clear()
	host_pose_history.clear()
	peer_pose_history.clear()
	active_charges.clear()
	falling.clear()
	rising.clear()
	blood.reset()
	body_time = 0.0
	blood_time = 0.0
	for container in [charges, effects, ragdolls]:
		for child in container.get_children():
			container.remove_child(child)
			child.queue_free()
	next_charge = 1
	next_puncture = 1


func _process(_delta: float) -> void:
	if not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return
	for peer_id: int in states:
		var pilot := _pilot(peer_id)
		if not pilot:
			continue
		var history: Array = host_pose_history if peer_id == 1 else peer_pose_history.get(peer_id, [])
		if pilot.posture != Player.Posture.UPRIGHT or pilot.net_life != pilot.arena_life or pilot.net_body_epoch != pilot.body_epoch:
			history.clear()
			continue
		_capture_pose(pilot, history)
		if peer_id != 1:
			peer_pose_history[peer_id] = history


func _capture_pose(host: Player, history: Array) -> void:
	var tick := host.net_pose_tick
	if tick <= 0 or (not history.is_empty() and history.back().tick >= tick):
		return
	var frame := host.pose.frame()
	if not host.is_multiplayer_authority():
		# Undo this display's smoothing of the remote root before storing the
		# sender tick; the shooter already sees their own interpolated root.
		var rendered := Transform3D(Basis(Vector3.UP, host.global_rotation.y), host.global_position)
		var sampled := Transform3D(Basis(Vector3.UP, host.net_yaw), host.net_position)
		var difference := sampled * rendered.affine_inverse()
		for index in range(frame.size()):
			frame[index] = difference * frame[index]
	history.append({"tick": tick, "life": host.arena_life, "epoch": host.body_epoch, "frame": frame})
	while tick - int(history.front().tick) > HIT_HISTORY_TICKS:
		history.pop_front()


func _host_pose_at(host: Player, tick: float) -> Array[Transform3D]:
	return _historical_pose_at(host, tick, host_pose_history)


func _historical_pose_at(host: Player, tick: float, history: Array) -> Array[Transform3D]:
	if not is_finite(tick) or tick <= 0.0 or tick > host.net_pose_tick or host.net_pose_tick - tick > HIT_HISTORY_TICKS:
		return []
	for index in range(history.size() - 1, -1, -1):
		var before: Dictionary = history[index]
		if before.tick > tick:
			continue
		if before.life != host.arena_life or before.epoch != host.body_epoch:
			return []
		var frame: Array[Transform3D] = before.frame
		if before.tick == tick:
			return frame
		if index == history.size() - 1:
			return []
		var after: Dictionary = history[index + 1]
		if after.life != before.life or after.epoch != before.epoch:
			return []
		var weight := inverse_lerp(float(before.tick), float(after.tick), tick)
		var blended: Array[Transform3D] = []
		for part in range(frame.size()):
			blended.append(frame[part].interpolate_with(after.frame[part], weight))
		return blended
	return []


func _physics_process(delta: float) -> void:
	if states.is_empty() or not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return
	body_time += delta
	blood_time += delta
	var snapshots_due := body_time >= BODY_INTERVAL - 0.00001
	var snapshots: Array[Dictionary] = []
	if snapshots_due:
		body_time = maxf(0.0, body_time - BODY_INTERVAL)
	_tick_critical(delta)
	relay.advance(delta)
	_tick_drags(delta)
	_tick_remaining_bodies(delta, snapshots_due, snapshots)
	if snapshots_due and not snapshots.is_empty():
		receive_body_frames.rpc(snapshots)
	if blood_time >= BLOOD_INTERVAL:
		blood_time = fmod(blood_time, BLOOD_INTERVAL)
		_bleed(BLOOD_INTERVAL)
		for pilot in players.get_children():
			for wound in pilot.wound_emitters.values():
				blood.sample(wound)
			for source in pilot.punctures.bleeding_sources():
				blood.sample(source)
		for drip in get_tree().get_nodes_in_group("arena_fragment_drips"):
			if effects.is_ancestor_of(drip):
				blood.sample(drip)
		var updates := blood.take_updates()
		if not updates.is_empty():
			receive_marks.rpc(updates)


func _tick_remaining_bodies(delta: float, snapshots_due: bool, snapshots: Array[Dictionary]) -> void:
	for peer_id in falling.keys():
		var pilot := _pilot(peer_id)
		var rig := falling[peer_id]
		var settled := not pilot.shoulder_carried and rig.settled(delta)
		if settled and not _is_critical(peer_id, pilot) and not _cannot_recover(peer_id, pilot):
			if Limbs.supports(pilot.limb_mask) > 0 and _try_recover(peer_id, pilot, rig.frame()):
				continue
			if Prone.can_prone(pilot.limb_mask) and _try_prone(peer_id, pilot, rig.frame()):
				continue
		if snapshots_due:
			_save_frame(snapshots, peer_id, pilot, rig.frame(), settled)
	for peer_id in rising.keys():
		var pilot := _pilot(peer_id)
		var recovery := rising[peer_id]
		recovery.elapsed += delta
		if recovery.elapsed >= recovery.duration + 0.10:
			rising.erase(peer_id)
			var mode := Player.Posture.UPRIGHT if recovery.mode == 0 else recovery.mode
			body_phase.rpc(peer_id, pilot.arena_life, pilot.body_epoch + 1, mode,
				recovery.finish, recovery.destination, recovery.yaw)
		elif snapshots_due:
			_save_frame(snapshots, peer_id, pilot, recovery.frame(minf(1.0, recovery.elapsed / recovery.duration)), false)


func _current_frame(peer_id: int, pilot: Player) -> Array[Transform3D]:
	if falling.has(peer_id):
		return falling[peer_id].frame()
	if rising.has(peer_id):
		var recovery := rising[peer_id]
		return recovery.frame(minf(1.0, recovery.elapsed / recovery.duration))
	return pilot.arena_frame()


func _save_frame(snapshots: Array[Dictionary], peer_id: int, pilot: Player, frame: Array[Transform3D], settled: bool) -> void:
	pilot.queue_body_frame(pilot.body_epoch, frame, settled)
	snapshots.append({"peer": peer_id, "life": pilot.arena_life, "epoch": pilot.body_epoch, "frame": _encode_frame(frame), "settled": settled})


@rpc("authority", "call_remote", "unreliable_ordered")
func receive_body_frames(frames: Array) -> void:
	for data: Dictionary in frames:
		var pilot := _pilot(data.peer)
		if pilot and pilot.arena_life == int(data.life):
			pilot.queue_body_frame(data.epoch, _decode_frame(data.frame), data.settled)


@rpc("authority", "call_local", "reliable")
func body_phase(peer_id: int, life: int, epoch: int, mode: int, frame: Array, at: Vector3, heading: float) -> void:
	var pilot := _pilot(peer_id)
	if pilot and pilot.arena_life == life:
		pilot.set_body_phase(epoch, mode, _typed_frame(frame), at, heading)


@rpc("authority", "call_remote", "reliable")
func receive_marks(marks: Array) -> void:
	for mark: Dictionary in marks:
		blood.set_mark(mark)


func _typed_frame(frame: Array) -> Array[Transform3D]:
	var transforms: Array[Transform3D] = []
	transforms.assign(frame)
	return transforms



func _encode_frame(frame: Array[Transform3D]) -> PackedFloat32Array:
	var packed := PackedFloat32Array()
	packed.resize(frame.size() * 7)
	for index in range(frame.size()):
		var bone := frame[index]
		var rotation := bone.basis.get_rotation_quaternion()
		var offset := index * 7
		packed[offset] = bone.origin.x
		packed[offset + 1] = bone.origin.y
		packed[offset + 2] = bone.origin.z
		packed[offset + 3] = rotation.x
		packed[offset + 4] = rotation.y
		packed[offset + 5] = rotation.z
		packed[offset + 6] = rotation.w
	return packed


func _decode_frame(packed: PackedFloat32Array) -> Array[Transform3D]:
	var frame: Array[Transform3D] = []
	for offset in range(0, packed.size(), 7):
		var origin := Vector3(packed[offset], packed[offset + 1], packed[offset + 2])
		var rotation := Quaternion(packed[offset + 3], packed[offset + 4], packed[offset + 5], packed[offset + 6]).normalized()
		frame.append(Transform3D(Basis(rotation), origin))
	return frame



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
	if current.held != held:
		sync_state.rpc(peer_id, current.mask, current.life, held)


func charge_release_pose(pilot: Player) -> Dictionary:
	var yaw := pilot.look_yaw if pilot.is_multiplayer_authority() else pilot.net_yaw
	var pitch := pilot.look_pitch if pilot.is_multiplayer_authority() else pilot.net_pitch
	var eye := pilot.shot_eye()
	var view := Transform3D(Basis.from_euler(Vector3(clampf(pitch, -Player.MAX_PITCH, Player.MAX_PITCH), yaw, 0.0)), eye)
	var hand_pose := ItemMotion.carry(Catalog.Kind.DYNAMITE, Catalog.Phase.THROW_LIT,
		Catalog.THROW_LIT_TIME, pilot.firing_hand(), 0.0)
	var release := view * hand_pose
	var chest := eye - Vector3.UP * 0.20
	var space := get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = clearance
	query.collision_mask = 1
	query.transform.origin = chest
	if not space.intersect_shape(query, 1).is_empty():
		return {}
	query.motion = release.origin - chest
	var travel := space.cast_motion(query)[0]
	if travel < 1.0:
		release.origin = chest + query.motion * maxf(0.0, travel - 0.05)
	return {"pose": release, "motion": -view.basis.z * 13.1 + Vector3.UP * 1.65, "clear": travel >= 0.25}


func has_active_charge(peer_id: int) -> bool:
	return active_charges.has(peer_id)


func has_visible_charge(peer_id: int) -> bool:
	# The host owns the authoritative index. The joining player's copy only
	# uses replicated models to hide a guide while their previous charge lives.
	if multiplayer.is_server():
		return has_active_charge(peer_id)
	for child in charges.get_children():
		var charge := child as Charge
		if charge != null and charge.owner_id == peer_id and not charge.is_queued_for_deletion():
			return true
	return false


func release_charge(peer_id: int, release: Dictionary, lit_for: float, thrown: bool, impulse_only := false, effect := 0) -> bool:
	if release.is_empty() or has_active_charge(peer_id):
		return false
	var launched: bool = thrown and release.clear
	effect = Charge.Effect.PULSE if impulse_only else clampi(effect, 0, Charge.Effect.size() - 1)
	var charge := charge_spawner.spawn({"id": next_charge, "owner": peer_id, "pose": release.pose,
		"motion": release.motion if launched else Vector3.ZERO, "impulse_only": impulse_only, "effect": effect,
		"remaining": maxf(0.01, Charge.FUSE_SECONDS - lit_for)}) as Charge
	if charge:
		next_charge += 1
		if launched:
			throw_feedback.rpc(peer_id)
	return charge != null


func _make_charge(data: Dictionary) -> Node:
	var charge := ChargeScene.instantiate() as Charge
	charge.name = "Charge%d" % data.id
	charge.owner_id = data.owner
	charge.impulse_only = bool(data.get("impulse_only", false))
	charge.effect = clampi(int(data.get("effect", 0)), 0, Charge.Effect.size() - 1) as Charge.Effect
	charge.transform = data.pose
	charge.remaining = data.remaining
	charge.net_transform = charge.transform
	if multiplayer.is_server():
		active_charges[charge.owner_id] = charge
		charge.linear_velocity = data.motion
		charge.angular_velocity = charge.basis.x * 0.65
		charge.burned_out.connect(_detonate)
	return charge


@rpc("authority", "call_local", "reliable")
func throw_feedback(peer_id: int) -> void:
	var pilot := _pilot(peer_id)
	if pilot:
		RoomSound.play("throw", pilot.shot_eye() - Vector3.UP * 0.3)
	if pilot and pilot.is_multiplayer_authority():
		pilot.throw_recoil = 1.0


# Two original mobility toys. The host resolves visible, unprotected pilots
# once; neither path enters the damage, scoring or scenery-destruction code.
func _emit_orb(point: Vector3, effect: int) -> void:
	if not multiplayer.is_server() or effect not in [Charge.Effect.VORTEX, Charge.Effect.LIFT]:
		return
	var radius := 5.2 if effect == Charge.Effect.VORTEX else 3.9
	show_orb.rpc(point, effect, radius)
	var space := get_world_3d().direct_space_state
	for pilot: Player in players.get_children():
		var peer := int(pilot.name)
		if pilot.is_queued_for_deletion() or pilot.critical or pilot.posture != Player.Posture.UPRIGHT \
				or pilot.shoulder_carrying or pilot.shoulder_carried or spawn_protected(peer, pilot.arena_life):
			continue
		var offset := pilot.arena_position() + Vector3.UP * 0.72 - point
		var dist := offset.length()
		if dist > radius or not space.intersect_ray(PhysicsRayQueryParameters3D.create(
				point + Vector3.UP * 0.06, point + offset, 1)).is_empty():
			continue
		var power := 1.0 - smoothstep(0.55 * radius, radius, dist)
		var flat := Vector3(offset.x, 0, offset.z)
		var motion := flat.normalized() * 1.35 + Vector3.UP * 8.15
		if effect == Charge.Effect.VORTEX:
			motion = -flat.normalized() * minf(8.9, sqrt(flat.length() * 24.0))
		move_orb.rpc(peer, pilot.arena_life, motion * power)


@rpc("authority", "call_local", "reliable")
func move_orb(peer: int, life: int, motion: Vector3) -> void:
	var pilot := _pilot(peer)
	if pilot and pilot.arena_life == life and pilot.is_multiplayer_authority():
		pilot.apply_orb(motion)


@rpc("authority", "call_local", "reliable")
func show_orb(point: Vector3, effect: int, radius: float) -> void:
	Effects.orbit(effects, point, Charge.TINT[effect], radius, effect == Charge.Effect.VORTEX)
	RoomSound.play("pulse_ready", point, -1.5)


@rpc("authority", "call_local", "reliable")
func show_pattern(source_id: int, kind: int, points: PackedVector3Array, age: float) -> void:
	if kind not in [Charge.Effect.ECHO, Charge.Effect.BLOOM] or points.is_empty() \
			or points.size() > Pattern.STEPS or not is_finite(age) or age < 0.0 or age >= Pattern.WARD_TIME:
		return
	for point in points:
		if not point.is_finite():
			return
	var pattern := Pattern.new()
	effects.add_child(pattern)
	pattern.begin(self, source_id, kind, points, age)


func _detonate(body: RigidBody3D) -> void:
	var charge := body as Charge
	var owner_id := charge.owner_id
	if active_charges.get(owner_id) != charge:
		return
	active_charges.erase(owner_id)
	var point := charge.global_position
	var origin := point + Vector3.UP * 0.07
	var space := get_world_3d().direct_space_state
	if charge.effect in [Charge.Effect.ECHO, Charge.Effect.BLOOM]:
		var points := Pattern.path_for(space, origin, rng.randf_range(-PI, PI), charge.effect == Charge.Effect.ECHO)
		show_pattern.rpc(owner_id, charge.effect, points, 0.0)
		charge.queue_free()
		return
	if charge.effect in [Charge.Effect.VORTEX, Charge.Effect.LIFT]:
		_emit_orb(point, charge.effect)
		charge.queue_free()
		return
	var burst_seed := rng.randi()
	var radius := Wave.charge_radius(charge.impulse_only)
	var flecks := PackedVector3Array()
	if not charge.impulse_only:
		flecks = Wave.fragment_flecks(space, origin, burst_seed)
	play_blast.rpc(point, charge.impulse_only, flecks)
	# All players and all traces see the cover as it stood at detonation.
	var cover_before: PackedVector3Array = room.active_cover_layout()
	var rectangular := not room.has_meta("authored_map")
	var cover_changes: Array[Vector2i] = []
	if not charge.impulse_only:
		cover_changes = room.cover_blast_changes(space, origin)
	var fragment_random := RandomNumberGenerator.new()
	var wall_cues: Array[Vector3] = []
	for child in players.get_children():
		var pilot := child as Player
		if not pilot or pilot.is_queued_for_deletion():
			continue
		var peer_id := str(pilot.name).to_int()
		if spawn_protected(peer_id, pilot.arena_life):
			continue
		var bleed_before := _bleed_rate(pilot)
		var frame := _current_frame(peer_id, pilot)
		var center := frame[Limbs.Part.TORSO] * Vector3(0, 0.27, 0)
		var radial := center - point
		var distance := radial.length()
		if distance >= radius:
			continue
		var initial_mask := pilot.limb_mask
		var parts := Damage.blast_parts(space, origin, frame, initial_mask)
		var book := _book(peer_id, pilot)
		var body_open := _body_exposure(parts, false)
		var head_open := _body_exposure(parts, true)
		var horizontal := Vector3(radial.x, 0.0, radial.z)
		var fallback := Vector3.FORWARD.rotated(Vector3.UP, pilot.net_body_yaw)
		var direction := horizontal.normalized() if horizontal.length() > 0.05 else fallback
		var direct := Wave.strength_at(distance, radius)
		var head := frame[Limbs.Part.HEAD] * Vector3(0, 0.157, -0.18)
		var bounce := Wave.strongest_bounce(space, origin, head, cover_before) if rectangular else {}
		var reflected := float(bounce.get("power", 0.0))
		# Solid cover weakens the direct shock; a nearby wall on the open side adds its echo.
		var push := direct * lerpf(Wave.SHADOWED, 1.0, body_open)
		var force := push * push
		var elevation := clampf(radial.y / maxf(0.65, horizontal.length()), -0.5, 0.63)
		var impulse := direction * (0.50 * push + 7.5 * force) + Vector3.UP * (elevation * force * 2.8)
		if charge.impulse_only:
			impulse *= 1.22
		if not bounce.is_empty():
			var back: Vector3 = bounce.normal
			impulse += Vector3(back.x, 0.0, back.z) * (reflected * 0.5 + 3.2 * reflected * reflected)
		var shock := clampf(direct * lerpf(Wave.SHADOWED, 1.0, head_open) + reflected * 0.55, 0.0, 1.0)
		var echo := {}
		if not bounce.is_empty():
			echo = {"point": bounce.point, "delay": bounce.delay, "gain": clampf(reflected / maxf(0.05, shock), 0.0, 1.0)}
		else:
			echo = Wave.reflection(point, head) if rectangular else {}
			if not echo.is_empty():
				# Plane-only echo of a wall the shock cannot reach directly.
				echo.gain = float(echo.gain) * 0.42
		# Only a very close shadow retains residual blunt game damage.
		# The wall still blocks every fragment ray and most exposed damage.
		var residual := Wave.cover_shock_damage(distance, body_open)
		if residual > 0.0:
			book.add(Limbs.Part.TORSO, residual * (0.45 if charge.impulse_only else 1.0))
			shock = maxf(shock, clampf(residual * 0.66, 0.0, 0.42))
		var contacts: Array[Dictionary] = []
		var critical := false
		if not charge.impulse_only:
			contacts = _blast_losses(book, pilot.limb_mask, parts)
			critical = _blast_head_critical(book, parts)
			for entry in parts:
				if int(entry.part) == Limbs.Part.HEAD and float(entry.amount) > 0.0:
					shock = maxf(shock, 0.38)
					break
		else:
			shock = minf(shock * 1.19, 0.95)
		var newly_critical := critical and not book.critical
		if newly_critical:
			_make_critical(peer_id, pilot, book, charge.owner_id)
		apply_hit(pilot, point, impulse, contacts, shock, critical or Wave.damage_at(distance) * body_open >= 2.4, echo)
		# Independent seeded streams prevent a third pilot or disconnect from
		# changing this pilot's response to the same in-game event.
		fragment_random.seed = hash(Vector2i(burst_seed, peer_id))
		var fragments: Array[Dictionary] = []
		if not charge.impulse_only:
			fragments = Wave.fragment_contacts(space, origin, peer_id, frame, initial_mask, fragment_random, wall_cues)
		var marks: Array[Dictionary] = []
		for hit in fragments:
			# Blast may already have removed the struck limb since the snapshot.
			if not Limbs.has_part(pilot.limb_mask, int(hit.part)):
				continue
			book.add(int(hit.part), float(hit.amount))
			marks.append({"id": next_puncture, "profile": "arcade_fragment", "part": hit.part,
				"entry": hit.entry, "inner": hit.inner, "exit": hit.exit, "outer": hit.outer,
				"result": Projectile.Result.EMBEDDED, "world": hit.world})
			next_puncture += 1
		if not marks.is_empty():
			receive_fragments.rpc(peer_id, pilot.arena_life, origin, marks)
		_remember_bleeder(peer_id, pilot, book, charge.owner_id, bleed_before)
		if newly_critical:
			_split_fatal_suit(peer_id, book, charge, body_open)
		if not parts.is_empty() or not marks.is_empty() or residual > 0.0:
			_send_vitals(peer_id, book)
	if not wall_cues.is_empty():
		receive_fragment_walls.rpc(origin, PackedVector3Array(wall_cues))
	# Clients apply the same state changes after observing this blast's results.
	if not cover_changes.is_empty():
		receive_cover_changes.rpc(cover_changes)
	charge.queue_free()


@rpc("authority", "call_local", "reliable")
func receive_cover_changes(changes: Array) -> void:
	# The RPC decoder can reconstruct an untyped Array even when sent a typed literal.
	for change in changes:
		if change is Vector2i:
			room.apply_cover_change(change.x, change.y)


@rpc("authority", "call_local", "reliable")
func receive_fragments(peer_id: int, life: int, origin: Vector3, marks: Array) -> void:
	var pilot := _pilot(peer_id)
	if not pilot or pilot.arena_life != life:
		return
	var head_hit := false
	for mark in marks:
		if not mark is Dictionary:
			continue
		pilot.punctures.record(mark, pilot.pose.parts)
		head_hit = head_hit or int(mark.get("part", -1)) == Limbs.Part.HEAD
		_fragment_trail(origin, Vector3(mark.world))
	if head_hit:
		pilot.head_concussion()


@rpc("authority", "call_local", "reliable")
func receive_fragment_walls(origin: Vector3, contacts: PackedVector3Array) -> void:
	for index in range(mini(contacts.size(), Wave.FRAGMENT_WALL_CUES)):
		_fragment_trail(origin, contacts[index], true)


func _fragment_trail(origin: Vector3, end: Vector3, at_wall := false) -> void:
	var delta := end - origin
	var distance := delta.length()
	if distance < 0.10:
		return
	var trail := MeshInstance3D.new()
	var shape := BoxMesh.new()
	shape.size = Vector3(0.034, 0.034, minf(distance * 0.34, 0.69))
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color("#ffc879d9") if at_wall else Color("#ffedc5e0")
	trail.mesh = shape
	trail.material_override = material
	trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	effects.add_child(trail)
	var direction := delta / distance
	var up := Vector3.RIGHT if absf(direction.dot(Vector3.UP)) > 0.90 else Vector3.UP
	var start := origin + direction * shape.size.z * 0.5
	var finish := end - direction * (shape.size.z * 0.5 + 0.008)
	trail.global_transform = Transform3D(Basis.looking_at(direction, up), start)
	var flight := Wave.fragment_flight_time(distance)
	var animation := trail.create_tween().set_parallel(true)
	animation.tween_property(trail, "global_position", finish, flight)
	animation.tween_property(material, "albedo_color:a", 0.0, 0.086).set_delay(flight * 0.62)
	animation.chain().tween_callback(trail.queue_free)
	if at_wall:
		# Keep the tiny marker on the near side of the impact surface.
		_wall_shard_flash(end - direction * 0.065, flight)


func _wall_shard_flash(at: Vector3, delay: float) -> void:
	var light_mark := MeshInstance3D.new()
	var shape := SphereMesh.new()
	shape.radius = 0.062
	shape.height = 0.124
	shape.radial_segments = 5
	shape.rings = 2
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color("#ffd079d9")
	light_mark.mesh = shape
	light_mark.material_override = material
	light_mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	effects.add_child(light_mark)
	light_mark.global_position = at
	light_mark.hide()
	var animation := light_mark.create_tween()
	animation.tween_interval(delay)
	animation.tween_callback(light_mark.show)
	animation.tween_property(light_mark, "scale", Vector3.ONE * 0.15, 0.10)
	animation.parallel().tween_property(material, "albedo_color:a", 0.0, 0.10)
	animation.tween_callback(light_mark.queue_free)


func _blast_head_critical(book: Damage, parts: Array[Dictionary]) -> bool:
	for entry in parts:
		if int(entry.part) == Limbs.Part.HEAD:
			return float(entry.amount) >= Damage.HEAD_BLAST_CRITICAL \
				or book.severity(Limbs.Part.HEAD) >= Damage.HEAD_SEVERITY_CRITICAL
	return false


func _body_exposure(parts: Array[Dictionary], head_only: bool) -> float:
	var total := 0.0
	var count := 0
	for entry in parts:
		if (int(entry.part) == Limbs.Part.HEAD) if head_only else (int(entry.part) <= Limbs.Part.HEAD):
			total += float(entry.exposure)
			count += 1
	return total / float(count) if count > 0 else 0.0


# Every exposed part takes its own share of the blast. Each limb then gives way
# at the most proximal joint whose accumulated damage fails its roll.
func _blast_losses(book: Damage, mask: int, parts: Array[Dictionary]) -> Array[Dictionary]:
	for entry in parts:
		book.add(int(entry.part), float(entry.amount))
	var contacts: Array[Dictionary] = []
	for limb in range(Limbs.COUNT):
		for state in range(Limbs.Loss.WHOLE, Limbs.loss(mask, limb), -1):
			var part := Limbs.cut_part(limb, state)
			var exposed := false
			for entry in parts:
				if int(entry.part) == part and float(entry.amount) > 0.05:
					exposed = true
			if exposed and rng.randf() < Damage.blast_loss_chance(book.severity(part)):
				contacts.append({"limb": limb, "state": state})
				break
	return contacts


@rpc("authority", "call_local", "reliable")
func play_blast(point: Vector3, impulse_only := false, flecks := PackedVector3Array()) -> void:
	Effects.explosion(effects, point, Wave.charge_radius(impulse_only), not room.has_meta("authored_map"))
	if impulse_only:
		RoomSound.play("explosion", point, -4.5)
	else:
		Effects.fragment_flecks(effects, point + Vector3.UP * 0.07, flecks)
		RoomSound.play("explosion", point)


func fire_point(shooter: Player, eye: Vector3, muzzle: Vector3, aim: Vector3, profile: Dictionary,
		shot_id: int, pose_tick: float, peer_ticks := {}) -> Dictionary:
	assert(multiplayer.is_server())
	var targets := _shot_targets(shooter, false, pose_tick, peer_ticks)
	var shot := Projectile.trace(get_world_3d().direct_space_state, targets, eye, muzzle, aim, profile)
	var hit: Dictionary = shot.hit
	if not hit.is_empty():
		hit.id = next_puncture
		hit.shot_id = shot_id
		hit.shooter = str(shooter.name).to_int()
		next_puncture += 1
	if not hit.is_empty() and not _point_impact(hit, profile, eye.distance_to(hit.world)):
		shot.hit = {}
	if log_hits:
		_log_shot_trace("host_trace", shooter, eye, aim, targets, shot, shot_id, pose_tick)
	return shot


func _shot_targets(shooter: Player, displayed: bool, pose_tick: float, peer_ticks := {}) -> Array[Dictionary]:
	var targets: Array[Dictionary] = []
	for child in players.get_children():
		var victim := child as Player
		if not victim or victim == shooter or victim.is_queued_for_deletion():
			continue
		var peer := str(victim.name).to_int()
		# The carried model overlaps its partner. Skip only that mutually
		# bound teammate; normal friendly fire still applies to everyone else.
		if peer == shooter.transport_partner and victim.transport_partner == int(shooter.name) \
				and teammates(int(shooter.name), peer):
			continue
		var rewound := false
		var frame: Array[Transform3D] = []
		if displayed or (shooter.is_multiplayer_authority() and victim.posture == Player.Posture.UPRIGHT):
			frame = victim.pose.frame()
		elif victim.posture == Player.Posture.UPRIGHT:
			var tick = pose_tick if peer == 1 else peer_ticks.get(peer, 0.0)
			if tick is float or tick is int:
				frame = _historical_pose_at(victim, float(tick), host_pose_history if peer == 1 else peer_pose_history.get(peer, []))
				rewound = not frame.is_empty()
		if frame.is_empty():
			frame = _current_frame(peer, victim)
		targets.append({"peer": peer, "mask": victim.limb_mask, "frame": frame, "rewound": rewound})
	return targets


# Run the same geometry test against the pose displayed on the shooting peer.
# This probe runs during physics processing and never applies damage or cues.
func log_shot_view(shooter: Player, eye: Vector3, muzzle: Vector3, aim: Vector3, profile: Dictionary,
		shot_id: int, pose_tick: float) -> void:
	var targets := _shot_targets(shooter, true, pose_tick)
	var shot := Projectile.trace(get_world_3d().direct_space_state, targets, eye, muzzle, aim, profile)
	_log_shot_trace("display_trace", shooter, eye, aim, targets, shot, shot_id, pose_tick)


func _log_shot_trace(event: String, shooter: Player, eye: Vector3, aim: Vector3, targets: Array[Dictionary],
		shot: Dictionary, shot_id: int, pose_tick: float) -> void:
	var poses: Array[Dictionary] = []
	for target in targets:
		var pilot := _pilot(target.peer)
		var torso: Transform3D = target.frame[Limbs.Part.TORSO]
		poses.append({"peer": target.peer, "life": pilot.arena_life, "posture": pilot.posture,
			"mask": target.mask, "speed": pilot.net_speed, "displayed_root": pilot.global_position, "rewound": target.rewound,
			"replicated_root": pilot.net_position, "sampled_torso": torso.origin})
	var contact: Dictionary = shot.hit
	log_hit_event(event, {"shooter": str(shooter.name).to_int(), "life": shooter.arena_life,
		"shot_id": shot_id, "pose_tick": pose_tick, "targets": poses, "eye": eye, "aim": aim, "muzzle": shot.muzzle, "direction": shot.direction,
		"wall": shot.surface.get("position"), "target": contact.get("peer"), "part": contact.get("part"),
		"contact": contact.get("world"), "impact_id": contact.get("id")})


func log_hit_event(event: String, fields: Dictionary) -> void:
	fields.event = event
	fields.observer = multiplayer.get_unique_id()
	fields.tick = Engine.get_physics_frames()
	fields.ms = Time.get_ticks_msec()
	print("ROOMLINK_HIT ", JSON.stringify(fields))


func _point_impact(hit: Dictionary, profile: Dictionary, distance: float) -> bool:
	var peer := int(hit.peer)
	var victim := _pilot(peer)
	if not victim or spawn_protected(peer, victim.arena_life):
		return false
	var part := int(hit.part)
	var direction: Vector3 = hit.direction
	var lateral := Vector3(direction.x, 0, direction.z)
	var force := float(profile.motion) * float(hit.energy)
	var is_leg := part >= Limbs.Part.LEFT_THIGH
	var force_down := is_leg and _breaks_support(peer, victim, part)
	var unstable := victim.net_sprinting or not victim.net_grounded
	if part <= Limbs.Part.HEAD and unstable:
		var facing := Vector3.FORWARD.rotated(Vector3.UP, victim.net_body_yaw)
		force_down = absf(lateral.normalized().dot(facing)) < 0.62 or not victim.net_grounded
	var impulse := lateral.normalized() * force * (1.0 if force_down else 0.62)
	impulse.y = clampf(direction.y, -0.5, 0.5) * force * 0.48
	var book := _book(peer, victim)
	var bleed_before := _bleed_rate(victim)
	var contacts := _point_losses(book, victim.limb_mask, hit, profile, distance)
	if not contacts.is_empty() and is_leg:
		force_down = true
	if part == Limbs.Part.HEAD and not book.critical \
			and rng.randf() < Damage.head_critical_chance(distance, book.severity(part), profile):
		_make_critical(peer, victim, book, hit.shooter, true)
	if book.critical:
		force_down = true
	var current_point: Vector3 = _current_frame(peer, victim)[part] * Vector3(hit.entry)
	apply_hit(victim, current_point, impulse, contacts, 0.0, force_down)
	var record := {"id": hit.id, "profile": hit.profile, "part": part, "entry": hit.entry,
		"inner": hit.inner, "exit": hit.exit, "outer": hit.outer, "result": hit.result,
		"energy": hit.energy, "remaining": hit.remaining, "direction": direction,
		"shooter": hit.shooter, "shot_id": hit.shot_id}
	point_damage.rpc(peer, victim.arena_life, record, impulse)
	_remember_bleeder(peer, victim, book, int(hit.shooter), bleed_before)
	_send_vitals(peer, book)
	return true


# The part found by the shot trace accumulates damage. A limb segment may give
# way at the joint closest to the entry point.
func _point_losses(book: Damage, mask: int, hit: Dictionary, profile: Dictionary, _distance: float) -> Array[Dictionary]:
	var part := int(hit.part)
	book.add(part, Damage.point_amount(profile, hit))
	var contacts: Array[Dictionary] = []
	var limb := Damage.limb_of(part)
	if limb < 0:
		return contacts
	var joint := Damage.nearest_joint(part, hit.entry)
	var state := int(joint.state)
	if state <= Limbs.loss(mask, limb):
		return contacts
	if rng.randf() < Damage.point_loss_chance(book.severity(part), joint.proximity, profile):
		contacts.append({"limb": limb, "state": state})
	return contacts


func _make_critical(peer_id: int, pilot: Player, book: Damage, attacker_id: int, headshot := false) -> void:
	if book.critical:
		return
	_stop_drags_for(peer_id)
	book.critical = true
	book.critical_left = Damage.CRITICAL_RESPAWN
	book.critical_headshot = headshot
	if attacker_id != peer_id and _pilot(attacker_id):
		book.killer_seat = int(_pilot(attacker_id).get_meta("seat", -1))
	critical_state.rpc(peer_id, pilot.arena_life, headshot, 0.0)


func _confirm_death(peer_id: int, pilot: Player) -> bool:
	if not _is_critical(peer_id, pilot):
		return false
	var book := damage_books[peer_id]
	if not book.death_confirmed:
		book.death_confirmed = true
		var victim_team := team_for(peer_id)
		var killer_team := int(seat_teams.get(book.killer_seat, 0))
		var friendly := victim_team > 0 and victim_team == killer_team
		if not relay.rules and not friendly and book.killer_seat >= 0 and book.killer_seat < score.size():
			score[book.killer_seat] += 1
			receive_score.rpc(score)
	return true


@rpc("authority", "call_local", "reliable")
func receive_score(snapshot: PackedInt32Array) -> void:
	if snapshot.size() == score.size():
		score = snapshot.duplicate()


func _is_critical(peer_id: int, pilot: Player) -> bool:
	var book: Damage = damage_books.get(peer_id)
	return book != null and book.life == pilot.arena_life and book.critical


func _tick_critical(delta: float) -> void:
	for peer_id in damage_books.keys():
		var book := damage_books[peer_id]
		var pilot := _pilot(peer_id)
		if not pilot or not book.critical or book.death_confirmed or book.life != pilot.arena_life:
			continue
		book.critical_age += delta
		book.critical_left -= delta
		if book.critical_ground_age < 0.0:
			var rig: Ragdoll = falling.get(peer_id)
			if book.critical_age >= Damage.CRITICAL_FALL_LIMIT or (rig and rig.has_ground_contact()):
				book.critical_ground_age = 0.0
				book.critical_left = maxf(book.critical_left, Damage.CRITICAL_BLACK_AT + Damage.CRITICAL_BLACK_HOLD)
				critical_touchdown.rpc(peer_id, book.life, 0.0)
		else:
			book.critical_ground_age += delta
			if book.critical_left <= 0.0:
				_respawn_peer(peer_id, book.life)


@rpc("authority", "call_local", "reliable")
func critical_state(peer_id: int, life: int, headshot: bool, age: float) -> void:
	var pilot := _pilot(peer_id)
	if pilot and pilot.arena_life == life:
		pilot.set_critical(headshot, age)


@rpc("authority", "call_local", "reliable")
func critical_touchdown(peer_id: int, life: int, ground_age: float) -> void:
	var pilot := _pilot(peer_id)
	if pilot and pilot.arena_life == life and pilot.critical and pilot.critical_ground_age < 0.0:
		pilot.critical_ground_age = ground_age


func _book(peer_id: int, pilot: Player) -> Damage:
	var book: Damage = damage_books.get(peer_id)
	if not book:
		book = Damage.new()
		damage_books[peer_id] = book
	if book.life != pilot.arena_life:
		book.reset(pilot.arena_life)
	return book


func _bleed_rate(pilot: Player) -> float:
	return pilot.active_bleed_rate()


func complete_medkit(peer_id: int, regrow := false) -> bool:
	var pilot := _pilot(peer_id)
	if not pilot or not pilot.can_hold(Catalog.Kind.MEDKIT):
		return false
	return apply_medkit(peer_id, regrow)


# Called only by the authoritative inventory once that use has completed.
func apply_medkit(peer_id: int, regrow := false) -> bool:
	if not multiplayer.is_server():
		return false
	var pilot := _pilot(peer_id)
	if not pilot or pilot.critical:
		return false
	var restore_parts := regrow and pilot.limb_mask != 0
	if _bleed_rate(pilot) <= 0.0 and not restore_parts:
		return false
	var book := _book(peer_id, pilot)
	if book.critical:
		return false
	if restore_parts:
		_regrow_medkit_parts(peer_id, pilot, book)
	pilot.apply_medkit_wounds(pilot.limb_mask, pilot.punctures.latest_id)
	book.bleeding_attacker_seat = -1
	_send_vitals(peer_id, book)
	return true


func _regrow_medkit_parts(peer_id: int, pilot: Player, book: Damage) -> void:
	var old_mask := pilot.limb_mask
	var rig: Ragdoll = falling.get(peer_id)
	var previous_frame: Array[Transform3D] = []
	if rig:
		previous_frame = rig.frame()
		_discard_body(peer_id)
	for part in range(Limbs.PART_COUNT):
		if not Limbs.has_part(old_mask, part):
			book.damage[part] = float(Damage.TOUGHNESS[part]) * 0.28
	sync_state.rpc(peer_id, 0, pilot.arena_life, pilot.charge_selected)
	if not previous_frame.is_empty():
		var restored_rig := Ragdoll.new()
		ragdolls.add_child(restored_rig)
		restored_rig.build(previous_frame, pilot.pose.rest, 0, Vector3.ZERO)
		falling[peer_id] = restored_rig
		if pilot.shoulder_carried:
			restored_rig.place_on_shoulder(previous_frame)


func _remember_bleeder(peer_id: int, pilot: Player, book: Damage, attacker_id: int, before: float) -> void:
	if _bleed_rate(pilot) <= before:
		return
	book.bleeding_attacker_seat = -1
	if attacker_id != peer_id and _pilot(attacker_id):
		book.bleeding_attacker_seat = int(_pilot(attacker_id).get_meta("seat", -1))


func _cannot_recover(peer_id: int, pilot: Player) -> bool:
	var book: Damage = damage_books.get(peer_id)
	if not pilot:
		return false
	var shut_down := book != null and book.life == pilot.arena_life and book.immobile
	return shut_down or (Limbs.supports(pilot.limb_mask) <= 0 and not Prone.can_prone(pilot.limb_mask))


func _split_fatal_suit(peer_id: int, book: Damage, charge: Charge, exposure: float) -> void:
	if not book.critical or book.critical_headshot or exposure < 0.66:
		return
	var rig: Ragdoll = falling.get(peer_id)
	if not rig:
		return
	var variant := (str(charge.name).hash() ^ book.life ^ (0 if peer_id == 1 else 5)) % 3
	if variant != 0:
		rig.split_fatal_suit(abs(variant))


func _bleed(delta: float) -> void:
	for peer_id in states:
		var pilot := _pilot(peer_id)
		if not pilot:
			continue
		var book := _book(peer_id, pilot)
		var rate := _bleed_rate(pilot)
		if rate <= 0.0 or book.critical:
			continue
		book.blood_loss = minf(Damage.TOTAL_BLEED, book.blood_loss + minf(rate, Damage.BLEED_CAP) * delta)
		if book.blood_loss >= Damage.TOTAL_BLEED:
			_make_critical(peer_id, pilot, book, 0)
			book.killer_seat = book.bleeding_attacker_seat
			var no_parts: Array[Dictionary] = []
			apply_hit(pilot, pilot.arena_position(), Vector3.ZERO, no_parts, 0.0, true)
		elif not book.immobile and rate >= 2.0 and book.blood_loss >= Damage.INCAPACITATED_AT:
			book.immobile = true
			var no_parts: Array[Dictionary] = []
			apply_hit(pilot, pilot.arena_position(), Vector3.ZERO, no_parts, 0.0, true)
		if book.blood_loss - book.sent_loss >= 0.5 or book.critical:
			_send_vitals(peer_id, book)


func _send_vitals(peer_id: int, book: Damage) -> void:
	book.sent_loss = book.blood_loss
	var pilot := _pilot(peer_id)
	if pilot:
		receive_vitals.rpc(peer_id, book.life, book.blood_loss, book.encoded_severity(),
			pilot.sealed_stump_mask, pilot.punctures.treated_through)


# Blood loss and per-part damage (severity in hundredths) for the body panel.
@rpc("authority", "call_local", "reliable")
func receive_vitals(peer_id: int, life: int, loss: float, severity := PackedByteArray(),
		sealed_mask := 0, treated_id := 0) -> void:
	var pilot := _pilot(peer_id)
	if pilot and pilot.arena_life == life:
		pilot.blood_loss = maxf(pilot.blood_loss, loss)
		pilot.set_part_severity(severity)
		pilot.apply_medkit_wounds(sealed_mask, treated_id)


func _breaks_support(peer_id: int, pilot: Player, part: int) -> bool:
	var is_left := part <= Limbs.Part.LEFT_FOOT
	var limb := Limbs.Limb.LEFT_LEG if is_left else Limbs.Limb.RIGHT_LEG
	var state := Limbs.loss(pilot.limb_mask, limb)
	if state > Limbs.Loss.TIP:
		return false
	if not pilot.net_grounded or Limbs.full_legs(pilot.limb_mask) < 2:
		return true
	var frame := _current_frame(peer_id, pilot)
	var foot := Limbs.Part.LEFT_FOOT if is_left else Limbs.Part.RIGHT_FOOT
	var other := Limbs.Part.RIGHT_FOOT if is_left else Limbs.Part.LEFT_FOOT
	var loaded := frame[foot].origin.y <= frame[other].origin.y + 0.13
	var thigh := Limbs.Part.LEFT_THIGH if is_left else Limbs.Part.RIGHT_THIGH
	return loaded and (part != thigh or pilot.net_sprinting)


@rpc("authority", "call_local", "reliable")
func point_damage(peer_id: int, life: int, record: Dictionary, impulse: Vector3) -> void:
	var victim := _pilot(peer_id)
	if log_hits:
		log_hit_event("impact_report", {"target": peer_id, "life": life, "impact_id": record.id,
			"shooter": record.shooter, "shot_id": record.shot_id,
			"part": record.part, "current_life": victim != null and victim.arena_life == life})
	if victim and victim.arena_life == life:
		if int(record.get("shooter", 0)) == multiplayer.get_unique_id():
			local_hit_confirmed.emit()
		victim.punctures.record(record, victim.pose.parts)
		victim.point_flinch(impulse)
		var part := int(record.get("part", Limbs.Part.TORSO))
		if part == Limbs.Part.HEAD:
			victim.head_concussion()
		var at: Vector3 = victim.pose.parts[part].global_transform * Vector3(record.get("entry", Vector3.ZERO))
		RoomSound.play("hit_body", at)
		victim.hurt_sound()



# Shared server entry point: a source supplies motion and joint contacts. Area
# effects select their contacts before calling this, as can a single point hit.
func apply_hit(pilot: Player, point: Vector3, impulse: Vector3, contacts: Array[Dictionary],
		pressure := 0.0, force_down := false, echo := {}) -> void:
	if not multiplayer.is_server() or not is_instance_valid(pilot) or pilot.is_queued_for_deletion():
		return
	var peer_id := str(pilot.name).to_int()
	if not states.has(peer_id):
		return
	var frame := _current_frame(peer_id, pilot)
	var outcome := Limbs.resolve(pilot.limb_mask, frame, contacts)
	var mask: int = outcome.mask
	var support := Limbs.supports(mask)
	var threshold := 0.80 if Limbs.full_legs(mask) == 2 else 0.45
	var forward := Vector3.FORWARD.rotated(Vector3.UP, pilot.net_body_yaw)
	var side_hit := absf(forward.dot(impulse.normalized())) < 0.54
	if not pilot.net_grounded or (pilot.net_speed > 4.3 and side_hit):
		threshold -= 0.12
	var topple := support == 0 or force_down or pressure >= threshold
	if pilot.posture == Player.Posture.PRONE and not force_down and mask == pilot.limb_mask \
			and pressure < 0.45 and impulse.length() < 4.0:
		# Lying on the elbows already; a light hit only flinches the pilot.
		topple = false
	var interrupts_recovery := rising.has(peer_id) and (mask != pilot.limb_mask or impulse.length() > 1.85)
	var physical := falling.has(peer_id) or topple or interrupts_recovery
	var use_character := not physical and pilot.posture in [Player.Posture.UPRIGHT, Player.Posture.PRONE]
	receive_impact.rpc(peer_id, pilot.arena_life, mask, impulse, pressure, echo, outcome.fragments, use_character)
	if not physical:
		return
	if not falling.has(peer_id):
		rising.erase(peer_id)
		var rig := Ragdoll.new()
		ragdolls.add_child(rig)
		rig.build(frame, pilot.pose.rest, mask, pilot.net_motion.limit_length(9.0))
		falling[peer_id] = rig
		body_phase.rpc(peer_id, pilot.arena_life, pilot.body_epoch + 1, Player.Posture.RAGDOLL,
			frame, Vector3.ZERO, pilot.net_body_yaw)
	var rig := falling[peer_id]
	rig.remove_parts(mask)
	rig.strike(point, impulse, pressure > 0.0)


@rpc("authority", "call_local", "reliable")
func receive_impact(peer_id: int, life: int, mask: int, impulse: Vector3, pressure: float, echo: Dictionary,
		fragments: Array, use_character: bool) -> void:
	var pilot := _pilot(peer_id)
	if not pilot or pilot.arena_life != life:
		return
	_apply_state(peer_id, mask, life, pilot.charge_selected)
	pilot.receive_impact(impulse, pressure, echo, use_character)
	for fragment: Dictionary in fragments:
		Effects.fragment(effects, fragment, pilot.color_id, impulse)


func _try_recover(peer_id: int, pilot: Player, frame: Array[Transform3D]) -> bool:
	var torso := frame[Limbs.Part.TORSO]
	var head_axis := torso.basis.y
	var facing := Vector3(head_axis.x, 0.0, head_axis.z)
	if facing.length_squared() < 0.01:
		facing = Vector3.FORWARD.rotated(Vector3.UP, pilot.body_heading)
	elif -torso.basis.z.y > 0.18:
		facing = -facing
	facing = facing.normalized()
	var heading := Vector3.FORWARD.signed_angle_to(facing, Vector3.UP)
	var lateral := Vector3.UP.cross(facing)
	var hips := frame[Limbs.Part.PELVIS].origin
	var at := Vector3(hips.x, 0.032, hips.z)
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.35
	capsule.height = 1.72 - Limbs.height_drop(pilot.limb_mask)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = capsule
	query.collision_mask = 1
	var room := get_world_3d().direct_space_state
	for offset: Vector3 in [Vector3.ZERO, facing * 0.30, -facing * 0.30, lateral * 0.34, -lateral * 0.34,
			facing * 0.52, -facing * 0.52, lateral * 0.58, -lateral * 0.58]:
		var place := at + offset
		query.transform.origin = place + Vector3.UP * capsule.height * 0.5
		if not room.intersect_shape(query, 1).is_empty():
			continue
		var preferred := -1.0 if Limbs.loss(pilot.limb_mask, Limbs.Limb.LEFT_ARM) == Limbs.Loss.INTACT else 1.0
		for side in [preferred, -preferred]:
			var recovery := Recovery.new(frame, pilot.pose.rest, pilot.limb_mask, place, heading, side)
			if not _recovery_clear(room, recovery):
				continue
			_discard_body(peer_id)
			rising[peer_id] = recovery
			body_phase.rpc(peer_id, pilot.arena_life, pilot.body_epoch + 1, Player.Posture.RECOVERING,
				frame, place, heading)
			return true
	return false


# A pilot without legs but with a forearm props the chest up on the elbows.
func _try_prone(peer_id: int, pilot: Player, frame: Array[Transform3D]) -> bool:
	var torso := frame[Limbs.Part.TORSO]
	var head_axis := torso.basis.y
	var facing := Vector3(head_axis.x, 0.0, head_axis.z)
	if facing.length_squared() < 0.01:
		facing = Vector3.FORWARD.rotated(Vector3.UP, pilot.body_heading)
	var base_heading := Vector3.FORWARD.signed_angle_to(facing.normalized(), Vector3.UP)
	var hips := frame[Limbs.Part.PELVIS].origin
	var at := Vector3(hips.x, 0.0, hips.z)
	var room_space := get_world_3d().direct_space_state
	var back := -torso.basis.z.y > 0.18
	for turn in [0.0, 0.6, -0.6, 1.2, -1.2, PI]:
		var heading := wrapf(base_heading + turn, -PI, PI)
		var target := Prone.frame(Transform3D(Basis(Vector3.UP, heading), at), pilot.pose.rest, pilot.limb_mask, 0.0)
		if not _prone_clear(room_space, target):
			continue
		var side := -1.0 if Limbs.loss(pilot.limb_mask, Limbs.Limb.LEFT_ARM) == Limbs.Loss.INTACT else 1.0
		var recovery := Recovery.new(frame, pilot.pose.rest, pilot.limb_mask, at, heading, side, target, Player.Posture.PRONE)
		_discard_body(peer_id)
		rising[peer_id] = recovery
		body_phase.rpc(peer_id, pilot.arena_life, pilot.body_epoch + 1, Player.Posture.RECOVERING, frame, at, heading)
		return true
	return false


func _prone_clear(room_space: PhysicsDirectSpaceState3D, target: Array[Transform3D]) -> bool:
	var sphere := SphereShape3D.new()
	sphere.radius = 0.14
	var query := PhysicsShapeQueryParameters3D.new()
	query.collision_mask = 1
	query.shape = sphere
	for part in [Limbs.Part.PELVIS, Limbs.Part.TORSO, Limbs.Part.HEAD]:
		var center := target[part] * Vector3(Ragdoll.PADDING[part])
		center.y = maxf(center.y, 0.181)
		query.transform.origin = center
		if not room_space.intersect_shape(query, 1).is_empty():
			return false
	return true


func _recovery_clear(room: PhysicsDirectSpaceState3D, recovery: Recovery) -> bool:
	var sphere := SphereShape3D.new()
	sphere.radius = 0.16
	var query := PhysicsShapeQueryParameters3D.new()
	query.collision_mask = 1
	query.shape = sphere
	for time in [0.18, 0.32, 0.46, 0.65, 0.86]:
		var frame := recovery.frame(time)
		for part in [Limbs.Part.PELVIS, Limbs.Part.TORSO, Limbs.Part.HEAD]:
			var center := frame[part] * Vector3(Ragdoll.PADDING[part])
			center.y = maxf(center.y, 0.181)
			query.transform.origin = center
			if not room.intersect_shape(query, 1).is_empty():
				return false
	return true


func _discard_body(peer_id: int) -> void:
	if falling.has(peer_id):
		var rig := falling[peer_id]
		ragdolls.remove_child(rig)
		rig.queue_free()
		falling.erase(peer_id)
	rising.erase(peer_id)



func respawn_local() -> void:
	var peer_id := multiplayer.get_unique_id()
	var pilot := _pilot(peer_id)
	if not pilot:
		return
	if multiplayer.is_server():
		_respawn_peer(peer_id, pilot.arena_life)
	else:
		request_respawn.rpc_id(1, pilot.arena_life)


@rpc("any_peer", "call_remote", "reliable")
func request_respawn(life: int) -> void:
	if multiplayer.is_server():
		_respawn_peer(multiplayer.get_remote_sender_id(), life)


func spawn_protected(peer_id: int, life: int) -> bool:
	var guard: Vector2i = spawn_guards.get(peer_id, Vector2i(-1, 0))
	return guard.x == life and Time.get_ticks_msec() < guard.y


func _respawn_peer(peer_id: int, life: int) -> void:
	var pilot := _pilot(peer_id)
	if pilot and pilot.arena_life == life and states.has(peer_id) and not spawn_protected(peer_id, life):
		_confirm_death(peer_id, pilot)
		_stop_drags_for(peer_id)
		spawn_guards[peer_id] = Vector2i(life + 1, Time.get_ticks_msec() + RESPAWN_GUARD_MS)
		sync_state.rpc(peer_id, 0, life + 1, pilot.charge_selected)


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
		if renewed:
			_discard_body(peer_id)
		pilot.apply_arena_state(mask, life, held)
		if renewed:
			respawned.emit(peer_id)



# Press H to hold, release H to let go. A downed player can press H to decline.
func set_local_drag(held: bool, target := -1) -> void:
	if not multiplayer.has_multiplayer_peer():
		return
	var peer_id := multiplayer.get_unique_id()
	var pilot := _pilot(peer_id)
	if not pilot:
		return
	if multiplayer.is_server():
		_request_drag(peer_id, pilot.arena_life, held, target)
	else:
		request_drag.rpc_id(1, pilot.arena_life, held, target)


@rpc("any_peer", "call_remote", "reliable")
func request_drag(life: int, held: bool, target: int) -> void:
	if not multiplayer.is_server():
		return
	var peer_id := multiplayer.get_remote_sender_id()
	var pilot := _pilot(peer_id)
	if not pilot or pilot.arena_life != life:
		return
	if held:
		drag_inputs[peer_id] = {"life": life, "target": target}
	else:
		# Coalesce input edges before a physics step, but never postpone a release.
		drag_inputs.erase(peer_id)
		_request_drag(peer_id, life, false)


func _request_drag(peer_id: int, life: int, held: bool, target := -1) -> void:
	var carrier := _pilot(peer_id)
	if not carrier or carrier.arena_life != life:
		return
	if not held:
		pending_drags.erase(peer_id)
		_stop_drag(peer_id)
		return
	for active_id in drags.keys():
		if int(drags[active_id].target) == peer_id:
			_stop_drag(active_id)
			return
	if target == 0 or target < -1 or drags.has(peer_id) or pending_drags.has(peer_id) \
			or not carrier.can_use_items() or carrier.posture != Player.Posture.UPRIGHT or carrier.shoulder_carrying:
		return
	var candidate := _drag_candidate(carrier, peer_id, target)
	if candidate.is_empty():
		return
	if bool(candidate.ready):
		_attach_drag(carrier, peer_id, int(candidate.id))
	else:
		# A visible and eligible pilot may still be settling. A held request may
		# complete soon, but never persists after release or a loss of contact.
		pending_drags[peer_id] = {"target": candidate.id, "life": life, "left": DRAG_PENDING_SECONDS}


func _attach_drag(carrier: Player, peer_id: int, target: int) -> void:
	var injured := _pilot(target)
	var rig: Ragdoll = falling.get(target)
	if not injured or not rig:
		return
	var away := rig.bodies[Limbs.Part.PELVIS].global_position - carrier.arena_position()
	away.y = 0.0
	if away.length_squared() < 0.012:
		away = Vector3.BACK.rotated(Vector3.UP, carrier.net_body_yaw)
	drags[peer_id] = {"target": target, "carrier_life": carrier.arena_life, "target_life": injured.arena_life,
		"offset": away.normalized() * 0.84, "blocked": 0.0}
	drag_state.rpc(peer_id, carrier.arena_life, target, injured.arena_life, true, teammates(peer_id, target))


func _drag_claimed(target: int) -> bool:
	for records in [drags, shoulder_carries]:
		for carry: Dictionary in records.values():
			if int(carry.target) == target:
				return true
	var pilot := _pilot(target)
	return pilot != null and pilot.is_passenger()


func _drag_contact(space: PhysicsDirectSpaceState3D, at: Vector3, frame: Array[Transform3D], reach: float) -> Dictionary:
	if frame.size() != Limbs.PART_COUNT:
		return {}
	var best := {}
	var nearest := reach
	for part: int in DRAG_ANCHORS:
		var point := frame[part].origin
		var distance := Vector2(point.x - at.x, point.z - at.z).length()
		if distance <= nearest and absf(point.y - at.y) <= 1.05 \
				and _drag_clear(space, at + Vector3.UP * 0.92, point + Vector3.UP * 0.07):
			nearest = distance
			best = {"point": point, "distance": distance}
	return best


func _drag_candidate(carrier: Player, peer_id: int, target: int) -> Dictionary:
	var at := carrier.arena_position()
	var space := get_world_3d().direct_space_state
	var best := {}
	for other_id: int in falling:
		if other_id == peer_id or (target > 0 and other_id != target) or _drag_claimed(other_id):
			continue
		var injured := _pilot(other_id)
		var rig := falling[other_id]
		if not injured or injured.posture != Player.Posture.RAGDOLL or _is_critical(other_id, injured) \
				or not _cannot_recover(other_id, injured):
			continue
		var contact := _drag_contact(space, at, rig.frame(), DRAG_REACH)
		if contact.is_empty():
			continue
		var ready := rig.available_for_drag(space)
		var preferred := best.is_empty() or (ready and not bool(best.ready))
		var closer := not best.is_empty() and ready == bool(best.ready) and float(contact.distance) < float(best.distance)
		if preferred or closer:
			best = {"id": other_id, "distance": contact.distance, "ready": ready}
	return best


# Mobile selection uses an aim cone for torso/pelvis. Within arm's reach only,
# allow a relaxed visible-body pick when looking toward it. The shared host
# contact rule still decides whether the player may actually be grabbed.
func aimed_drag_target(carrier: Player, allies_only := false) -> Dictionary:
	if carrier.posture != Player.Posture.UPRIGHT:
		return {}
	var origin_and_direction := carrier.interaction_ray()
	var eye: Vector3 = origin_and_direction[0]
	var direction: Vector3 = origin_and_direction[1]
	var space := get_world_3d().direct_space_state
	var at := carrier.arena_position()
	var best := {}
	var nearby := {}
	var nearest := INF
	var nearest_assisted := INF
	var horizontal_view := Vector3(direction.x, 0.0, direction.z).normalized()
	if horizontal_view.is_zero_approx():
		horizontal_view = Vector3.FORWARD.rotated(Vector3.UP, carrier.look_yaw)
	for child in players.get_children():
		var injured := child as Player
		if not injured or injured == carrier or injured.critical or injured.posture != Player.Posture.RAGDOLL:
			continue
		var other_id := str(injured.name).to_int()
		if allies_only and not teammates(str(carrier.name).to_int(), other_id):
			continue
		var lost_support := Limbs.supports(injured.limb_mask) <= 0 and not Prone.can_prone(injured.limb_mask)
		if not (lost_support or injured.blood_loss >= Damage.INCAPACITATED_AT) or _drag_claimed(other_id):
			continue
		var frame := _current_frame(other_id, injured)
		var contact := _drag_contact(space, at, frame, DRAG_REACH)
		if contact.is_empty():
			continue
		for part: int in DRAG_ANCHORS:
			var point := frame[part].origin
			var projected := (point - eye).dot(direction)
			if projected <= 0.0 or projected >= nearest or projected > 2.70:
				continue
			if (eye + direction * projected).distance_squared_to(point) > 0.42 * 0.42:
				continue
			if _drag_clear(space, eye, point + Vector3.UP * 0.07):
				nearest = projected
				best = {"id": other_id, "distance": projected, "assisted": false}
		var ground_delta: Vector3 = contact.point - at
		ground_delta.y = 0.0
		if float(contact.distance) <= DRAG_ASSIST_REACH and float(contact.distance) < nearest_assisted \
				and (ground_delta.length_squared() < 0.04 or horizontal_view.dot(ground_delta.normalized()) > 0.18):
			nearest_assisted = float(contact.distance)
			nearby = {"id": other_id, "distance": eye.distance_to(contact.point), "assisted": true}
	return nearby if best.is_empty() else best


func _drag_clear(space: PhysicsDirectSpaceState3D, at: Vector3, destination: Vector3) -> bool:
	if at.distance_squared_to(destination) < 0.001:
		return true
	var query := PhysicsRayQueryParameters3D.create(at, destination, 1)
	query.hit_from_inside = true
	return space.intersect_ray(query).is_empty()


func _tick_drags(delta: float) -> void:
	for peer_id in shoulder_inputs.keys():
		var input := shoulder_inputs[peer_id]
		_request_shoulder(peer_id, int(input.life), int(input.target))
	shoulder_inputs.clear()
	_tick_shoulders(delta)
	for peer_id in drag_inputs.keys():
		var input := drag_inputs[peer_id]
		_request_drag(peer_id, int(input.life), true, int(input.target))
	drag_inputs.clear()
	for peer_id in pending_drags.keys():
		var waiting := pending_drags[peer_id]
		var carrier := _pilot(peer_id)
		waiting.left = float(waiting.left) - delta
		if waiting.left <= 0.0 or not carrier or carrier.arena_life != int(waiting.life) \
				or carrier.posture != Player.Posture.UPRIGHT or not carrier.can_use_items():
			pending_drags.erase(peer_id)
			continue
		var candidate := _drag_candidate(carrier, peer_id, int(waiting.target))
		if candidate.is_empty() or bool(candidate.ready):
			pending_drags.erase(peer_id)
			if not candidate.is_empty():
				_attach_drag(carrier, peer_id, int(candidate.id))
	for peer_id in drags.keys():
		var carry: Dictionary = drags[peer_id]
		var carrier := _pilot(peer_id)
		var target_id := int(carry.target)
		var injured := _pilot(target_id)
		var rig: Ragdoll = falling.get(target_id)
		var unavailable := not carrier or not injured or not rig
		if not unavailable:
			unavailable = carrier.arena_life != int(carry.carrier_life) or injured.arena_life != int(carry.target_life)
			unavailable = unavailable or carrier.posture != Player.Posture.UPRIGHT or injured.posture != Player.Posture.RAGDOLL
			unavailable = unavailable or _is_critical(peer_id, carrier) or _is_critical(target_id, injured)
			unavailable = unavailable or not _cannot_recover(target_id, injured)
		if unavailable:
			_stop_drag(peer_id)
			continue
		var point := rig.bodies[Limbs.Part.PELVIS].global_position
		var at := carrier.arena_position()
		if point.distance_to(at) > DRAG_BREAK_REACH:
			_stop_drag(peer_id)
			continue
		var goal := at + Vector3(carry.offset) + Vector3.UP * 0.24
		var space := get_world_3d().direct_space_state
		if _drag_contact(space, at, rig.frame(), DRAG_BREAK_REACH).is_empty() or not _drag_clear(space, point, goal):
			carry.blocked = float(carry.blocked) + delta
			if carry.blocked >= DRAG_BLOCK_GRACE:
				_stop_drag(peer_id)
			continue
		carry.blocked = 0.0
		rig.pull_toward(goal)


func _stop_drags_for(peer_id: int) -> void:
	shoulder_inputs.erase(peer_id)
	for carrier in shoulder_carries.keys():
		if carrier == peer_id or int(shoulder_carries[carrier].target) == peer_id:
			_stop_shoulder(carrier)
	drag_inputs.erase(peer_id)
	for carrier in pending_drags.keys():
		if carrier == peer_id or int(pending_drags[carrier].target) == peer_id:
			pending_drags.erase(carrier)
	for carrier in drags.keys():
		if carrier == peer_id or int(drags[carrier].target) == peer_id:
			_stop_drag(carrier)


func _stop_drag(peer_id: int) -> void:
	var record: Dictionary = drags.get(peer_id, {})
	if record.is_empty():
		return
	drags.erase(peer_id)
	drag_state.rpc(peer_id, int(record.carrier_life), int(record.target), int(record.target_life), false, false)


@rpc("authority", "call_local", "reliable")
func drag_state(peer_id: int, life: int, target: int, target_life: int, carrying: bool, allied: bool) -> void:
	var pilot := _pilot(peer_id)
	var passenger := _pilot(target)
	if pilot and pilot.arena_life == life:
		pilot.carrying_pilot = carrying
		pilot.transport_partner = target if carrying and allied else 0
	if passenger and passenger.arena_life == target_life:
		passenger.dragged_by_ally = carrying and allied
		passenger.transport_partner = peer_id if carrying and allied else 0


# Double-tap starts a persistent shoulder carry. Another press by either
# participant requests release; an ordinary drag remains hold-to-use.
func set_local_shoulder(target := 0) -> void:
	if not multiplayer.has_multiplayer_peer():
		return
	var peer_id := multiplayer.get_unique_id()
	var pilot := _pilot(peer_id)
	if not pilot:
		return
	if multiplayer.is_server():
		_request_shoulder(peer_id, pilot.arena_life, target)
	else:
		request_shoulder.rpc_id(1, pilot.arena_life, target)


@rpc("any_peer", "call_remote", "reliable")
func request_shoulder(life: int, target: int) -> void:
	var peer_id := multiplayer.get_remote_sender_id()
	var pilot := _pilot(peer_id)
	if multiplayer.is_server() and pilot and pilot.arena_life == life:
		shoulder_inputs[peer_id] = {"life": life, "target": target}


func _request_shoulder(peer_id: int, life: int, target: int) -> void:
	var carrier := _pilot(peer_id)
	if not carrier or carrier.arena_life != life:
		return
	for carrier_id in shoulder_carries.keys():
		if carrier_id == peer_id or int(shoulder_carries[carrier_id].target) == peer_id:
			_stop_shoulder(carrier_id)
			return
	if target <= 0 or not teammates(peer_id, target) or not carrier.can_use_items() \
			or carrier.posture != Player.Posture.UPRIGHT or drags.has(peer_id):
		return
	pending_drags.erase(peer_id)
	var check := _drag_candidate(carrier, peer_id, target)
	if check.is_empty():
		return
	var victim := _pilot(target)
	var rig: Ragdoll = falling.get(target)
	var space := get_world_3d().direct_space_state
	var frame := _shoulder_frame(carrier, rig)
	if not _shoulder_room_clear(space, carrier, frame):
		return
	shoulder_carries[peer_id] = {"target": target, "carrier_life": life, "target_life": victim.arena_life, "blocked": 0.0}
	rig.place_on_shoulder(frame)
	shoulder_state.rpc(peer_id, life, target, victim.arena_life, true)


func _shoulder_frame(carrier: Player, rig: Ragdoll) -> Array[Transform3D]:
	# Carry animation: body crosses the shoulder, and the arms and legs
	# hang from authored model pivots. No gameplay outside the fictional suit.
	var facing := Basis(Vector3.UP, carrier.net_body_yaw)
	var bob := sin(carrier.gait_phase * 2.0) * minf(carrier.net_speed, 2.0) * 0.012
	var center := carrier.arena_position() + facing * Vector3(-0.26, carrier.inventory_eye_height() - 0.13 + bob, 0.10)
	var frame: Array[Transform3D] = [Transform3D(facing * Basis(Vector3.RIGHT, -1.32), center)]
	for part in range(1, Limbs.PART_COUNT):
		var local: Transform3D = rig.rest[part]
		match part:
			Limbs.Part.TORSO:
				local.basis *= Basis(Vector3.RIGHT, -0.37)
			Limbs.Part.HEAD:
				local.basis *= Basis(Vector3.RIGHT, -0.42)
			Limbs.Part.LEFT_ARM, Limbs.Part.RIGHT_ARM:
				local.basis *= Basis(Vector3.RIGHT, -1.14)
			Limbs.Part.LEFT_THIGH, Limbs.Part.RIGHT_THIGH:
				local.basis *= Basis(Vector3.RIGHT, -0.82)
			Limbs.Part.LEFT_SHIN, Limbs.Part.RIGHT_SHIN:
				local.basis *= Basis(Vector3.RIGHT, -0.36)
		frame.append(frame[Limbs.PARENTS[part]] * local)
	return frame


func _shoulder_room_clear(space: PhysicsDirectSpaceState3D, carrier: Player, frame: Array[Transform3D]) -> bool:
	var from := carrier.arena_position() + Vector3.UP * (carrier.inventory_eye_height() - 0.19)
	for part in [Limbs.Part.PELVIS, Limbs.Part.TORSO, Limbs.Part.HEAD]:
		if not _drag_clear(space, from, frame[part].origin):
			return false
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = clearance
		query.collision_mask = 1
		query.transform.origin = frame[part].origin
		if not space.intersect_shape(query, 1).is_empty():
			return false
	return true


func _tick_shoulders(delta: float) -> void:
	for carrier_id in shoulder_carries.keys():
		var record := shoulder_carries[carrier_id]
		var target := int(record.target)
		var carrier := _pilot(carrier_id)
		var victim := _pilot(target)
		var rig: Ragdoll = falling.get(target)
		if not carrier or not victim or not rig or not teammates(carrier_id, target) \
				or carrier.arena_life != int(record.carrier_life) or victim.arena_life != int(record.target_life) \
				or carrier.posture != Player.Posture.UPRIGHT or victim.posture != Player.Posture.RAGDOLL \
				or not carrier.can_use_items() or _is_critical(target, victim):
			_stop_shoulder(carrier_id)
			continue
		var frame := _shoulder_frame(carrier, rig)
		if not _shoulder_room_clear(get_world_3d().direct_space_state, carrier, frame):
			record.blocked = float(record.blocked) + delta
			if record.blocked >= DRAG_BLOCK_GRACE:
				_stop_shoulder(carrier_id)
			continue
		record.blocked = 0.0
		rig.place_on_shoulder(frame)


func _stop_shoulder(carrier_id: int) -> void:
	var record: Dictionary = shoulder_carries.get(carrier_id, {})
	if record.is_empty():
		return
	shoulder_carries.erase(carrier_id)
	var target := int(record.target)
	var rig: Ragdoll = falling.get(target)
	var carrier := _pilot(carrier_id)
	if rig:
		rig.release_shoulder(carrier.net_motion.limit_length(1.35) if carrier else Vector3.ZERO)
	shoulder_state.rpc(carrier_id, int(record.carrier_life), target, int(record.target_life), false)


@rpc("authority", "call_local", "reliable")
func shoulder_state(carrier_id: int, carrier_life: int, target_id: int, target_life: int, active: bool) -> void:
	var carrier := _pilot(carrier_id)
	var victim := _pilot(target_id)
	if carrier and carrier.arena_life == carrier_life:
		carrier.shoulder_carrying = active
		carrier.transport_partner = target_id if active else 0
	if victim and victim.arena_life == target_life:
		victim.shoulder_carried = active
		victim.transport_partner = carrier_id if active else 0


func _pilot(peer_id: int) -> Player:
	return players.get_node_or_null(str(peer_id)) as Player
