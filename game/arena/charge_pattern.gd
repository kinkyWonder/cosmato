extends Node3D
## Temporary arena results, never a projectile and never a scoring entity.
## The host authors a short path once. Clients play the same material and
## directional cues, but only the host may resolve treatment or notify AI.
const Charge := preload("res://game/arena/arena_charge.gd")
const Effects := preload("res://game/arena/arena_fx.gd")
const Limbs := preload("res://game/player/pilot_limbs.gd")
const Models := preload("res://game/player/models.gd")
const Sound := preload("res://game/audio/room_sound.gd")
const RADIUS := 2.45
const HOLD := 1.65
const WARD_TIME := 5.0
const STEPS := 11
const BEAT := .226
const RESPONSE := .15
const SNAP := .075
var arena: Node
var source := 0
var effect := Charge.Effect.ECHO
var points := PackedVector3Array()
var age := 0.0
var cursor := 0
var dwell: Dictionary[int, float] = {}
var served: Dictionary[int, bool] = {}
var check_clock := 0.0
var timer_ring: MeshInstance3D


static func _floor(space: PhysicsDirectSpaceState3D, at: Vector3, depth: float) -> Vector3:
	var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * .38, at - Vector3.UP * depth, 1)
	ray.hit_from_inside = true
	var ground := space.intersect_ray(ray)
	if ground.is_empty() or Vector3(ground.normal).y < .72:
		return Vector3.INF
	return ground.position + Vector3.UP * .038


static func _open(space: PhysicsDirectSpaceState3D, start: Vector3, end: Vector3) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(start, end, 1)
	ray.hit_from_inside = true
	return space.intersect_ray(ray).is_empty()


static func path_for(space: PhysicsDirectSpaceState3D, origin: Vector3, heading: float, echo: bool) -> PackedVector3Array:
	var at := _floor(space, origin, 6.0)
	if not at.is_finite():
		at = origin
	var path := PackedVector3Array([at])
	if not echo:
		return path
	var angle := heading
	for i in range(1, STEPS):
		# Steps may take a bend or reverse, but must have ground and clear
		# ankle and waist lines. No fake running through a sealed wall.
		var choices := [.0, .56, -.56, 1.2, -1.2, 1.8, -1.8, PI]
		for turn: float in choices:
			var next := _floor(space, at + Vector3.FORWARD.rotated(Vector3.UP, angle + turn) * .92, .48)
			if not next.is_finite() or not _open(space, at + Vector3.UP * .33, next + Vector3.UP * .33) \
					or not _open(space, at + Vector3.UP, next + Vector3.UP):
				continue
			angle += turn
			at = next
			break
		path.append(at)
	return path


func begin(room: Node, owner_id: int, kind: int, path: PackedVector3Array, elapsed: float) -> void:
	arena = room
	source = owner_id
	effect = kind as Charge.Effect
	points = path
	age = elapsed
	global_position = points[0]
	if effect == Charge.Effect.ECHO:
		cursor = maxi(0, ceili((age - RESPONSE) / BEAT))
		if cursor == 0:
			Effects.orbit(self, global_position, Charge.TINT[effect], .62, true)
		return
	var tint: Color = Charge.TINT[effect]
	if age == 0.0:
		Sound.play("pulse_ready", global_position)
	var border := Effects._ring(self, .01, Color(tint, .64))
	border.scale = Vector3(RADIUS, .34, RADIUS)
	timer_ring = Effects._ring(self, .035, Color(tint, .90))
	var badge := Node3D.new()
	add_child(badge)
	badge.position.y = .52
	for angle in [0.0, PI * .5]:
		var leaf := Models.sphere(badge, .085, Vector3.ZERO, tint, true)
		leaf.scale = Vector3(1.0, 3.2, 1.0)
		leaf.rotation.z = angle
	badge.create_tween().set_loops().tween_property(badge, "rotation:y", TAU, 2.1).from(.0)


func _physics_process(delta: float) -> void:
	age += delta
	if effect == Charge.Effect.ECHO:
		if cursor >= points.size():
			if age > RESPONSE + BEAT * points.size() + .6:
				queue_free()
			return
		if age < RESPONSE + cursor * BEAT:
			return
		var point := points[cursor]
		var material := Sound.surface_at(get_world_3d().direct_space_state, point)
		Sound.step("step_run", point, 0.0, false, material)
		if multiplayer.is_server():
			arena.audible_decoy.emit(point, 16.0, source)
		cursor += 1
		if cursor == points.size():
			# The final shimmer makes it possible to spot the trick.
			Effects.orbit(self, point, Charge.TINT[effect], .78, false)
		return
	if age >= WARD_TIME:
		queue_free()
		return
	var radius := RADIUS * (1.0 - age / WARD_TIME)
	timer_ring.scale = Vector3(radius, .34, radius)
	if not multiplayer.is_server():
		return
	check_clock += delta
	if check_clock < SNAP:
		return
	_check_contacts(check_clock)
	check_clock = 0.0


func _check_contacts(duration: float) -> void:
	for pilot in arena.players.get_children():
		var id := int(pilot.name)
		if served.has(id) or pilot.is_queued_for_deletion():
			continue
		if pilot.critical or pilot.active_bleed_rate() <= 0.0:
			dwell.erase(id)
			continue
		var frame: Array[Transform3D] = arena._current_frame(id, pilot)
		var center: Vector3 = frame[Limbs.Part.TORSO].origin
		var delta := center - global_position
		if absf(delta.y) > 2.1 or Vector2(delta.x, delta.z).length() > RADIUS or not _open(
				get_world_3d().direct_space_state, global_position + Vector3.UP * .42, center):
			dwell.erase(id)
			continue
		dwell[id] = float(dwell.get(id, 0.0)) + duration
		if dwell[id] >= HOLD and arena.apply_medkit(id, false):
			# Neutral zone. Anyone can contest it, once per pilot. Never
			# regrow, refund an inventory charge or revive a critical suit.
			served[id] = true
			dwell.erase(id)
