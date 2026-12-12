extends RefCounted
## Human-sized observations and ordinary game inputs. Neither last_seen nor
## heard follows a player through a wall. Only a fresh visible sample can
## open a fire window, and a second obstruction check can close it early.
const Player := preload("res://game/player/player.gd")
const Inventory := preload("res://game/items/room_inventory.gd")
const Routes := preload("res://game/bots/arena_routes.gd")
const Catalog := preload("res://game/items/item_catalog.gd")
const Action := Inventory.Action
const Phase := Catalog.Phase
const THINK := [0.26, 0.145, 0.085]
const NOTICE := [0.62, 0.39, 0.225]
const DISTANCE := [22.0, 29.0, 36.0]
const CONE := [0.63, 0.46, 0.26]
const MEMORY := [1.65, 3.25, 4.65]
const TURN := [2.4, 3.8, 5.2]
const ERROR := [0.058, 0.032, 0.017]
const RETREAT := [4.1, 2.45, 1.65]
const HEARING := [.64, .86, 1.0]
enum Plan { PATROL, LISTEN, SEARCH, POINT, DUCK, PEEK, STRAFE, RETREAT, RECOVER }

var id: int
var skill: int
var pilot: Player
var rng := RandomNumberGenerator.new()
var life := -1
var clock := 0.0
var next_scan := 0.0
var next_decision := 0.0
var next_route := 0.0
var next_jump := 0.0
var next_corner := 0.0
var next_throw := 0.0
var next_strafe := 0.0
var next_burst := 0.0
var burst_remaining := 0
var focus := 0
var sight := Vector3.INF
var last_seen := Vector3.INF
var seen_until := 0.0
var heard := Vector3.INF
var heard_until := 0.0
var reaction := 0.0
var error := Vector2.ZERO
var next_error := 0.0
var shelter := Vector3.INF
var peek := Vector3.INF
var corner_until := 0.0
var retreat_until := 0.0
var disabled_time := 0.0
var injured := 0.0
var strafe := 1.0
var destination := Vector3.INF
var plan := Plan.PATROL
var waypoints := PackedVector3Array()
var waypoint := 0
var patrol_id := -1
var stuck_seconds := 0.0
var last_motion_sample := Vector3.ZERO
var nudge_until := 0.0
var actions := {"shots": 0, "jump": 0, "listen": 0, "lost": 0, "peek": 0,
	"retreat": 0, "heal": 0, "reload": 0, "switch": 0, "throw": 0}


func _init(actor: int, level: int, body: Player) -> void:
	id = actor
	skill = clampi(level, 0, 2)
	pilot = body
	rng.randomize()
	_reset()


func _reset() -> void:
	life = pilot.arena_life
	focus = 0
	last_seen = Vector3.INF
	sight = Vector3.INF
	heard = Vector3.INF
	shelter = Vector3.INF
	peek = Vector3.INF
	destination = Vector3.INF
	waypoints.clear()
	waypoint = 0
	stuck_seconds = 0.0
	last_motion_sample = pilot.global_position
	nudge_until = 0.0
	corner_until = 0.0
	retreat_until = 0.0
	injured = 0.0
	disabled_time = 0.0
	next_decision = clock
	next_scan = clock + rng.randf_range(0, THINK[skill])
	next_throw = clock + rng.randf_range(3.0, 7.5)
	next_corner = clock + 1.0
	next_jump = clock + rng.randf_range(1.0, 2.4)
	next_burst = clock
	burst_remaining = 0
	strafe = -1.0 if rng.randf() < .5 else 1.0
	plan = Plan.PATROL
	_clear_intent()


func _clear_intent() -> void:
	pilot.bot_move = Vector3.ZERO
	pilot.bot_sprint = false
	pilot.bot_duck = false
	pilot.bot_lean = 0.0
	pilot.bot_jump = false


func hear(at: Vector3, radius: float, space: PhysicsDirectSpaceState3D, routes: Routes) -> void:
	if not is_instance_valid(pilot) or pilot.critical or focus != 0:
		return
	var eye := pilot.shot_eye()
	var distance := eye.distance_to(at)
	radius *= float(HEARING[skill])
	if distance > radius:
		return
	if not routes.visible(space, eye, at + Vector3.UP * .32):
		radius *= .49
	if distance > radius:
		return
	# Sound is a noisy direction of interest, never a target or fire command.
	var amount := (.85 + distance * .115) * (1.38 - skill * .22)
	heard = at + Vector3(rng.randf_range(-amount, amount), 0.0, rng.randf_range(-amount, amount))
	heard_until = clock + minf(float(MEMORY[skill]), 2.35)
	actions.listen += 1


func advance(delta: float, game: Node, space: PhysicsDirectSpaceState3D, routes: Routes, roster: Array[Node]) -> void:
	clock += delta
	if not is_instance_valid(pilot) or pilot.is_queued_for_deletion():
		return
	if life != pilot.arena_life:
		_reset()
	_clear_intent()
	if pilot.critical or not game.inventory.equipment.has(id):
		return
	if pilot.is_passenger():
		# A rescued pilot stops navigating, but can still use their own
		# supplies. Go through the same inventory, timer and hold as a guest.
		disabled_time = 0.0
		if game.inventory._needs_treatment(pilot) and _has_supplies(game.inventory, Inventory.MEDKIT_SLOT) \
				and pilot.can_heal_while_carried():
			plan = Plan.RECOVER
			_equip(game.inventory, game.inventory.equipment[id], game, space, routes, roster)
		return
	if pilot.posture != Player.Posture.UPRIGHT:
		# Allow a friendly rescue. Only if the suit is beyond independent
		# recovery issue the same delayed respawn request as a human pilot.
		if game.arena._cannot_recover(id, pilot) and not game.arena._drag_claimed(id):
			disabled_time += delta
			if disabled_time > 11.0:
				game.arena._respawn_peer(id, pilot.arena_life)
				disabled_time = 0.0
		return
	disabled_time = 0.0
	var inventory: Inventory = game.inventory
	var state: Dictionary = inventory.equipment[id]
	var healing: bool = state.phase == Phase.HEAL
	if inventory._needs_treatment(pilot) and _has_supplies(inventory, Inventory.MEDKIT_SLOT):
		injured += delta
	else:
		injured = 0.0
		retreat_until = 0.0
	if clock >= next_scan:
		next_scan = clock + float(THINK[skill]) * rng.randf_range(.85, 1.15)
		_scan(game, space, routes, roster)
	if seen_until <= clock:
		last_seen = Vector3.INF
	if heard_until <= clock:
		heard = Vector3.INF
	if clock >= next_decision or healing:
		next_decision = clock + float(THINK[skill]) * rng.randf_range(1.0, 1.57)
		_decide(game, space, routes, healing)
	_move(delta, space, routes)
	_turn(delta)
	_equip(inventory, state, game, space, routes, roster)


func _scan(game: Node, space: PhysicsDirectSpaceState3D, routes: Routes, roster: Array[Node]) -> void:
	var eye := pilot.shot_eye()
	var forward := -Basis.from_euler(Vector3(pilot.look_pitch, pilot.look_yaw, 0)).z
	var nearest := INF
	var spotted := 0
	sight = Vector3.INF
	for rival: Player in roster:
		if rival == pilot or rival.is_queued_for_deletion() or rival.critical:
			continue
		var candidate := int(rival.name)
		if game.arena.teammates(id, candidate) or game.arena.spawn_protected(candidate, rival.arena_life):
			continue
		var point := rival.arena_position()
		var upright := rival.posture == Player.Posture.UPRIGHT
		if upright:
			point.y += rival.inventory_eye_height() * .76
		var distance := eye.distance_to(point)
		if distance <= 0.02 or distance > DISTANCE[skill]:
			continue
		if forward.dot(eye.direction_to(point)) < CONE[skill]:
			continue
		if not routes.visible(space, eye, point):
			if not upright:
				continue
			point = rival.shot_eye() - Vector3.UP * .09
			if not routes.visible(space, eye, point) or forward.dot(eye.direction_to(point)) < CONE[skill]:
				continue
		var weight := distance * (.73 if candidate == focus else 1.0)
		if weight < nearest:
			nearest = weight
			spotted = candidate
			sight = point
	if spotted != focus:
		if focus:
			actions.lost += 1
		reaction = clock + float(NOTICE[skill]) * rng.randf_range(.84, 1.19)
		next_decision = clock
		next_error = clock
		burst_remaining = 0
	focus = spotted
	if focus:
		last_seen = sight
		seen_until = clock + float(MEMORY[skill])
		heard = Vector3.INF


func _decide(game: Node, space: PhysicsDirectSpaceState3D, routes: Routes, healing: bool) -> void:
	var here := pilot.global_position
	if healing:
		_set_goal(Plan.RECOVER, here)
		return
	if injured > 0.0 and (injured > RETREAT[skill] or focus == 0):
		if plan != Plan.RETREAT and plan != Plan.RECOVER:
			actions.retreat += 1
			corner_until = 0.0
			retreat_until = clock + 3.15
			var danger := last_seen
			if danger == Vector3.INF:
				danger = heard + Vector3.UP if heard != Vector3.INF else Vector3.INF
			var escape := {} if danger == Vector3.INF else routes.cover(space, here, danger, true, strafe)
			shelter = escape.get("shelter", here)
			if escape.is_empty() and focus:
				shelter = here + _flat(danger.direction_to(here)).normalized() * 5.1
		var hidden := focus == 0 and (last_seen == Vector3.INF or not routes.visible(space, last_seen, pilot.shot_eye()))
		if clock >= retreat_until or _flat(shelter - here).length() < .85 or (hidden and injured > 1.0):
			_set_goal(Plan.RECOVER, here)
		else:
			_set_goal(Plan.RETREAT, shelter)
		return
	var relay = game.arena.relay.rules
	var zone := Vector3.INF
	if relay and relay.winner < 0:
		zone = relay.center()
	# An expert uses the public capture circle while it is under threat.
	# It's not necessary to know which opponent is inside it.
	if zone != Vector3.INF and (not focus or (skill == 2 and relay.owner >= 0)):
		if _flat(here - zone).length() < 0.53 and absf(here.y - zone.y) < .7:
			_set_goal(Plan.POINT, here)
		else:
			_set_goal(Plan.POINT, zone)
		return
	if skill >= 1 and focus and clock >= next_corner and clock >= reaction and here.distance_to(sight) > 4.0:
		next_corner = clock + rng.randf_range(2.6, 4.8)
		if skill == 2 or rng.randf() < .35:
			var corner := routes.cover(space, here, sight, false, strafe)
			if not corner.is_empty():
				shelter = corner.shelter
				peek = corner.peek
				corner_until = clock + rng.randf_range(2.0, 3.2)
				_set_goal(Plan.DUCK, shelter)
				return
	if clock < corner_until and last_seen != Vector3.INF and peek != Vector3.INF:
		if plan == Plan.DUCK and here.distance_to(shelter) < .52:
			actions.peek += 1
			_set_goal(Plan.PEEK, peek)
		elif plan == Plan.PEEK and here.distance_to(peek) < .58 and clock > reaction + .45:
			_set_goal(Plan.DUCK, shelter)
		return
	if focus:
		if clock >= next_strafe:
			strafe = -strafe
			next_strafe = clock + rng.randf_range(.7, 1.65)
		var offset := _flat(sight - here)
		var forward := offset.normalized()
		var right := forward.cross(Vector3.UP)
		var gap := offset.length()
		var amount := clampf((gap - (10.0 if skill == 2 else 7.0)) * .39, -2.7, 4.2)
		_set_goal(Plan.STRAFE, here + forward * amount + right * strafe * (1.0 + .72 * skill))
		if skill == 2 and gap < 12 and clock > next_jump and pilot.net_grounded and rng.randf() < .34:
			_jump()
		return
	if heard != Vector3.INF:
		_set_goal(Plan.LISTEN, heard)
		return
	if last_seen != Vector3.INF:
		_set_goal(Plan.SEARCH, last_seen - Vector3.UP * 1.08)
		return
	if plan != Plan.PATROL or destination == Vector3.INF or here.distance_to(destination) < 1.2 or waypoints.is_empty():
		# Known landmarks are fair game. Do not query unseen enemies to
		# select the next patrol route; visit the hub and outer lanes.
		var next := rng.randi_range(0, routes.patrol.size() - 2)
		if next >= patrol_id:
			next += 1
		patrol_id = next
		var goal := routes.patrol[patrol_id] if rng.randf() > .36 else Vector3.ZERO
		_set_goal(Plan.PATROL, goal)


func _set_goal(next: int, new_at: Vector3) -> void:
	if next != plan or destination == Vector3.INF or destination.distance_squared_to(new_at) > 3.2:
		next_route = clock
	plan = next
	destination = new_at


func _jump() -> void:
	pilot.bot_jump = true
	actions.jump += 1
	next_jump = clock + rng.randf_range(2.0, 4.3)


static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


func _move(delta: float, space: PhysicsDirectSpaceState3D, routes: Routes) -> void:
	var here := pilot.global_position
	if destination == Vector3.INF or plan == Plan.RECOVER or here.distance_to(destination) < .26:
		pilot.bot_duck = plan == Plan.RECOVER and pilot.net_grounded
		stuck_seconds = 0.0
		return
	if clock >= next_route:
		waypoints = routes.path(here, destination)
		waypoint = 0
		next_route = clock + rng.randf_range(.63, 1.05)
	while waypoint < waypoints.size() and here.distance_squared_to(waypoints[waypoint]) < .195:
		waypoint += 1
	var dir := Vector3.ZERO
	if waypoint < waypoints.size():
		dir = _flat(waypoints[waypoint] - here).normalized()
	elif plan in [Plan.PATROL, Plan.LISTEN, Plan.SEARCH] and clock >= next_route - .34:
		waypoints.clear()
	if plan in [Plan.PEEK, Plan.DUCK] and _flat(here - destination).length() < 1.45:
		dir = _flat(destination - here).normalized()
	if plan == Plan.PEEK:
		var to_cover := _flat(peek - shelter)
		var right := Vector3.RIGHT.rotated(Vector3.UP, pilot.look_yaw)
		pilot.bot_lean = signf(to_cover.dot(right))
	if plan == Plan.DUCK and here.distance_to(shelter) < .77:
		pilot.bot_duck = true
	if clock < nudge_until:
		dir = dir.rotated(Vector3.UP, strafe * 1.15)
	if not dir.is_zero_approx() and pilot.net_grounded:
		if _flat(here - last_motion_sample).length() > .25:
			last_motion_sample = here
			stuck_seconds = 0.0
		else:
			stuck_seconds += delta
		if stuck_seconds >= .5:
			if clock >= next_jump:
				_jump()
			nudge_until = clock + .31
			next_route = clock + .28
			strafe = -strafe
			stuck_seconds = 0.0
			if not focus and plan == Plan.PATROL:
				destination = Vector3.INF
				next_decision = clock
		# High skill will vault a low obstacle, never a full-height wall.
		elif skill == 2 and clock >= next_jump and not pilot.bot_duck and not focus:
			var probe := here + Vector3.UP * .43
			if not routes.visible(space, probe, probe + dir * 1.21) and routes.visible(
					space, probe + Vector3.UP * .71, probe + Vector3.UP * .71 + dir * 1.21):
				_jump()
	pilot.bot_move = dir
	pilot.bot_sprint = (plan == Plan.RETREAT or not focus) and plan not in [Plan.PEEK, Plan.DUCK] \
		and destination != Vector3.INF and here.distance_to(destination) > 4.1 and skill > 0


func _turn(delta: float) -> void:
	var eye := pilot.shot_eye()
	var point := sight
	if point == Vector3.INF and plan == Plan.LISTEN:
		point = heard + Vector3.UP if heard != Vector3.INF else Vector3.INF
	if point == Vector3.INF and plan in [Plan.SEARCH, Plan.PEEK, Plan.DUCK]:
		point = last_seen
	if point == Vector3.INF and not pilot.bot_move.is_zero_approx():
		point = eye + pilot.bot_move * 2.0
	var desired := Vector2(pilot.look_yaw + delta * .74, 0)
	if point != Vector3.INF and eye.distance_squared_to(point) > .01:
		var dir := eye.direction_to(point)
		desired = Vector2(atan2(-dir.x, -dir.z), asin(clampf(dir.y, -1.0, 1.0)))
		if focus:
			if clock >= next_error:
				var spread := float(ERROR[skill]) * clampf(eye.distance_to(point) / 9.0, .63, 1.29)
				error = Vector2(rng.randfn(0.0, spread), rng.randfn(0.0, spread))
				next_error = clock + rng.randf_range(.19, .45)
			desired += error
	var limit := float(TURN[skill]) * delta
	var turn := angle_difference(pilot.look_yaw, desired.x)
	pilot.look_yaw = wrapf(pilot.look_yaw + clampf(turn, -limit, limit), -PI, PI)
	pilot.look_pitch = move_toward(pilot.look_pitch, clampf(desired.y, -Player.MAX_PITCH, Player.MAX_PITCH), limit * .81)
	pilot.view_yaw = pilot.look_yaw
	pilot.view_pitch = pilot.look_pitch


func _has_supplies(inventory: Inventory, slot: int) -> bool:
	var item: int = inventory.inventories[id][slot]
	var entry: Dictionary = inventory.items.get(item, {})
	if int(entry.get("ammo", 0)) > 0:
		return true
	if slot == Inventory.MEDKIT_SLOT or entry.is_empty():
		return false
	var spare: PackedInt32Array = inventory.equipment[id].spares.get(entry.kind, PackedInt32Array())
	return inventory.infinite_magazines or not spare.is_empty()


func _input(inventory: Inventory, action: int, slot: int, item: int, shot := 0) -> void:
	inventory._apply_action(id, life, action, slot, item, Vector2(pilot.look_yaw, pilot.look_pitch), shot, 0.0)


func _equip(inventory: Inventory, state: Dictionary, game: Node, space: PhysicsDirectSpaceState3D,
		routes: Routes, roster: Array[Node]) -> void:
	if state.phase == Phase.HEAL:
		return
	var recover := plan == Plan.RECOVER
	var desired := Inventory.MEDKIT_SLOT if recover else 0
	if not recover and (not _has_supplies(inventory, 0) or not pilot.has_two_hands()):
		desired = Inventory.SECONDARY_SLOT
	if state.wish != desired:
		_input(inventory, Action.SELECT, desired, 0)
		actions.switch += 1
		return
	if state.slot != desired or state.phase != Phase.READY or state.id <= 0 or not inventory.items.has(state.id):
		return
	var item: Dictionary = inventory.items[state.id]
	if recover:
		if inventory._can_heal(pilot, pilot) and item.ammo > 0:
			_input(inventory, Action.USE, desired, state.id)
			if state.phase == Phase.HEAL:
				actions.heal += 1
		return
	var ready := focus != 0 and clock >= reaction and plan not in [Plan.RETREAT, Plan.DUCK]
	var want_aim := ready and pilot.net_grounded and not pilot.net_sprinting
	if state.aim != want_aim:
		_input(inventory, Action.AIM, desired, int(want_aim))
	if item.ammo <= 0:
		pilot.bot_sprint = false
	if item.ammo <= 0 or (not focus and skill > 0 and item.ammo <= Catalog.magazine_size(item.kind) / 5.0):
		if inventory._can_reload(pilot, state, item):
			_input(inventory, Action.RELOAD, desired, state.id)
			actions.reload += 1
		if item.ammo <= 0 or state.phase == Phase.RELOAD:
			return
	if not ready or state.cooldown > .00001 or clock < next_burst or not inventory._fire_motion_allowed(pilot):
		return
	var eye := pilot.shot_eye()
	var facing := -Basis.from_euler(Vector3(pilot.look_pitch, pilot.look_yaw, 0)).z
	if facing.dot(eye.direction_to(sight)) < .982 or not routes.visible(space, eye, sight):
		return
	# A fresh ray is a veto, not an update to the sampled enemy position.
	# Never keep firing after the target ducks behind a wall.
	var current: Player = game.players.get_node_or_null(str(focus))
	if not current or current.critical or not routes.visible(space, eye, current.shot_eye()):
		return
	for friend: Player in roster:
		if not game.arena.teammates(id, int(friend.name)):
			continue
		var offset := friend.arena_position() + Vector3.UP * .98 - eye
		var along := offset.dot(facing)
		if along > 0.0 and along < eye.distance_to(sight) and (offset - facing * along).length() < .66:
			return
	if skill > 0 and clock > next_throw and eye.distance_to(sight) > 6.3 and eye.distance_to(sight) < 14:
		next_throw = clock + rng.randf_range(7.7, 12.5)
		if rng.randf() < .48:
			_input(inventory, Action.QUICK_THROW, Inventory.MEDKIT_SLOT, 0)
			actions.throw += 1
			next_burst = clock + .52
			return
	if burst_remaining <= 0:
		burst_remaining = rng.randi_range(2, 3 + skill)
	var old_ammo := int(item.ammo)
	_input(inventory, Action.USE, desired, state.id, int(state.last_shot) + 1)
	if int(item.ammo) < old_ammo:
		actions.shots += 1
		burst_remaining -= 1
		if burst_remaining <= 0:
			next_burst = clock + rng.randf_range(.23, .47) + (2 - skill) * .17
