extends Node3D
## Authority owns the relay clock and scoring. Clients draw the same arena
## marker and HUD using small ordered snapshots, never a second simulation.

const Rules := preload("res://game/arena/relay_rules.gd")
const Player := preload("res://game/player/player.gd")
const Sound := preload("res://game/audio/room_sound.gd")
const CYAN := Color("#63f8e9")
const MAGENTA := Color("#ff718e")
const ORANGE := Color("#ffc66b")

var rules: Rules
var _arena: Node
var _accumulator := 0.0
var _tick := 0
var _seen := -1
var _bob := 0.0
var _ring: MeshInstance3D
var _core: MeshInstance3D
var _mat := StandardMaterial3D.new()


func _ready() -> void:
	_arena = get_parent()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.albedo_color = CYAN
	set_process(false)
	hide()


func configure(map_id: String) -> void:
	rules = Rules.new(map_id) if Rules.PADS.has(map_id) else null
	_accumulator = 0.0
	_tick = 0
	_seen = -1
	_bob = 0.0
	if not rules:
		hide()
		set_process(false)
		return
	if not _ring:
		_build_marker()
	_refresh(false)
	set_process(true)


func _build_marker() -> void:
	var ring := TorusMesh.new()
	ring.inner_radius = Rules.RADIUS - 0.08
	ring.outer_radius = Rules.RADIUS
	ring.rings = 48
	ring.ring_segments = 6
	_ring = _mesh(ring)
	_ring.position.y = 0.05
	var core := PrismMesh.new()
	core.size = Vector3(0.28, 0.32, 0.28)
	_core = _mesh(core)
	_core.rotation.z = PI
	var crown := TorusMesh.new()
	crown.inner_radius = 0.20
	crown.outer_radius = 0.23
	crown.rings = 20
	crown.ring_segments = 5
	var halo := _mesh(crown)
	halo.position.y = 0.20


func _mesh(shape: PrimitiveMesh) -> MeshInstance3D:
	var visual := MeshInstance3D.new()
	visual.mesh = shape
	visual.material_override = _mat
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(visual)
	return visual


func _process(delta: float) -> void:
	if not rules or not visible:
		return
	_bob = fmod(_bob + delta * 2.8, TAU)
	_core.rotation.y = _bob
	_core.position.y = 0.91 + 0.10 * sin(_bob)


func _refresh(announce: bool) -> void:
	position = rules.center()
	visible = rules.winner < 0
	_mat.albedo_color = MAGENTA if rules.contested else (ORANGE if rules.owner >= 0 else CYAN)
	if announce and visible:
		Sound.play("pulse_ready", global_position, -3.0)


func advance(delta: float) -> void:
	if not rules:
		return
	_accumulator += delta
	if _accumulator < Rules.STEP_SECONDS - 0.000001:
		return
	_accumulator = maxf(0.0, _accumulator - Rules.STEP_SECONDS)
	_tick += 1
	var roster: Array[Dictionary] = []
	for pilot: Player in _arena.players.get_children():
		var peer := int(pilot.name)
		if pilot.is_queued_for_deletion() or not _arena.states.has(peer):
			continue
		var eligible: bool = pilot.posture in [Player.Posture.UPRIGHT, Player.Posture.PRONE] \
			and not pilot.critical and not pilot.shoulder_carried and not _arena._is_critical(peer, pilot)
		roster.append({"peer": peer, "life": pilot.arena_life, "seat": int(pilot.get_meta("seat", -1)),
			"active": eligible, "at": pilot.arena_position()})
	var previous := rules.slot
	var changed := rules.step(roster, _arena.score)
	if changed:
		_arena.receive_score.rpc(_arena.score)
	_refresh(previous != rules.slot)
	if (_tick % 2 == 0 or changed or previous != rules.slot) and roster.size() > 1:
		# Don't send gameplay state to peers that haven't been admitted.
		var packet := rules.snapshot()
		for participant in roster:
			if participant.peer != 1 and participant.peer in multiplayer.get_peers():
				receive_state.rpc_id(participant.peer, _tick, packet)


func send_state(peer: int) -> void:
	if rules:
		receive_state.rpc_id(peer, _tick, rules.snapshot())


@rpc("authority", "call_remote", "unreliable_ordered", 0)
func receive_state(tick: int, data: PackedInt32Array) -> void:
	if not rules or tick <= _seen:
		return
	var before := rules.slot
	var initialized := _seen >= 0
	rules.receive(data)
	_seen = tick
	_refresh(initialized and before != rules.slot)
