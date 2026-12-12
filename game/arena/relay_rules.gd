extends RefCounted
## Pure, deterministic host state. One step is 100 ms. A carrier earns a
## bonus only on the next pad, for that exact peer, seat and avatar life.

const RADIUS := 1.55
const STEP_SECONDS := 0.1
const PAD_TICKS := 160
const HOLD_TICKS := 10
const PAD_POINTS := 4
const WIN_SCORE := 12
const RESULT_TICKS := 60
const DUEL_TARGET := 7
const DUEL_LIFETIME := 120
const DUEL_HOLD := 14
const PADS := {
	"parcel": [Vector3.ZERO, Vector3(-10.8, 0, 0), Vector3(0, 0, 8.6),
		Vector3(10.8, 0, 0), Vector3(0, 0, -8.6), Vector3(0, 0, 4.35)],
	"lagoon": [Vector3(5.8, 0, 0), Vector3(0, 0, -6.3), Vector3(-12.5, 0, 5.7),
		Vector3(-5.8, 0, 0), Vector3(0, 0, 6.3), Vector3(12.5, 0, -5.7)],
	"cafeteria_har": [Vector3(0, 0, 3), Vector3(5, 0, -3), Vector3(-4, 0, 5),
		Vector3(-2, 0, -6), Vector3(4, 0, 3), Vector3(-6, 0, 1)],
	"zenith": [Vector3.ZERO, Vector3(3, 2.8, 0), Vector3(-4, 0, -4),
		Vector3(2, 0, 5), Vector3(-3, 2.8, 0), Vector3(5, 0, -4)],
	"rift": [Vector3(3, 0, -1), Vector3(-5, 0, 4), Vector3(-1, 0, -8),
		Vector3(7, 0, 3), Vector3(-9, 0, -1), Vector3(1, 0, 8)],
}

var duel := false
var target := WIN_SCORE
var hold_ticks := HOLD_TICKS
var pad_limit := PAD_POINTS
var lifetime := PAD_TICKS
var pads: Array = []
var slot := 0
var remaining := PAD_TICKS
var owner := -1
var progress := 0
var contested := false
var waiting := true
var winner := -1
var pieces := 0
var bonus := -1
var _owner_key := Vector3i(-1, 0, 0)
var _bonus_key := Vector3i(-1, 0, 0)
var _last_key := Vector3i(-1, 0, 0)


func _init(map_id: String, short_duel := false) -> void:
	duel = short_duel
	if duel:
		target = DUEL_TARGET
		lifetime = DUEL_LIFETIME
		hold_ticks = DUEL_HOLD
		pad_limit = 1
		remaining = lifetime
	pads = PADS.get(map_id, [])


func center() -> Vector3:
	return pads[slot]


func contains(at: Vector3) -> bool:
	var gap := at - center()
	return gap.is_finite() and absf(gap.y) < 0.72 and Vector2(gap.x, gap.z).length_squared() <= RADIUS * RADIUS


func _drop_owner() -> void:
	owner = -1
	progress = 0
	_owner_key = Vector3i(-1, 0, 0)


func _drop_charge() -> void:
	bonus = -1
	_bonus_key = Vector3i(-1, 0, 0)


func _rotate() -> void:
	slot = (slot + 1) % pads.size()
	remaining = lifetime
	pieces = 0
	contested = false
	_drop_owner()
	_bonus_key = Vector3i(-1, 0, 0) if duel else _last_key
	bonus = _bonus_key.x
	_last_key = Vector3i(-1, 0, 0)


func _restart(score: PackedInt32Array) -> void:
	winner = -1
	score.fill(0)
	_last_key = Vector3i(-1, 0, 0)
	_rotate()


func depart(seat: int, score: PackedInt32Array) -> void:
	if seat < 0 or seat >= score.size():
		return
	if duel:
		_restart(score)
		waiting = true
		return
	score[seat] = 0
	# A replacement in the same seat must never inherit the winner banner,
	# partial capture or chain. The next step recomputes contested occupancy.
	if winner == seat:
		_restart(score)
	elif owner == seat:
		_drop_owner()
	if bonus == seat:
		_drop_charge()
	if _last_key.x == seat:
		_last_key = Vector3i(-1, 0, 0)


# Return true only if score actually changed. The host then broadcasts the
# normal scoreboard. Never use a peer-provided "I am in the zone" message.
func step(roster: Array[Dictionary], score: PackedInt32Array) -> bool:
	if winner >= 0:
		remaining -= 1
		if remaining <= 0:
			_restart(score)
			waiting = roster.size() < 2
			return true
		return false
	waiting = roster.size() < 2
	if waiting:
		_drop_owner()
		_drop_charge()
		_last_key = Vector3i(-1, 0, 0)
		contested = false
		return false
	remaining -= 1
	var in_zone := 0
	var candidate := Vector3i(-1, 0, 0)
	var previous_inside := false
	var carrier_alive := false
	var last_alive := false
	for pilot in roster:
		if not pilot.active or pilot.seat < 0 or pilot.seat >= score.size():
			continue
		var token := Vector3i(pilot.seat, pilot.peer, pilot.life)
		carrier_alive = carrier_alive or token == _bonus_key
		last_alive = last_alive or token == _last_key
		if contains(pilot.at):
			candidate = token
			previous_inside = previous_inside or candidate == _owner_key
			in_zone += 1
	if duel:
		_catch_up(score)
	elif not carrier_alive:
		_drop_charge()
	if not last_alive:
		_last_key = Vector3i(-1, 0, 0)
	if not previous_inside:
		_drop_owner()
	contested = in_zone > 1
	var changed := false
	if in_zone == 1:
		_owner_key = candidate
		owner = candidate.x
		progress += 1
		if progress >= hold_ticks:
			var boost := (owner == bonus) if duel else (_owner_key == _bonus_key)
			var amount := 2 if boost else 1
			_drop_charge()
			_last_key = _owner_key
			progress = 0
			pieces += 1
			score[owner] = mini(target, score[owner] + amount)
			changed = true
			if score[owner] >= target:
				winner = owner
				remaining = RESULT_TICKS
				_drop_owner()
				return true
	if remaining <= 0 or pieces >= pad_limit:
		_rotate()
		if duel:
			_catch_up(score)
	return changed


# In a duel, every capture relocates the pad. Only the player down by two
# or more gets a one-capture comeback. No chaining, no extra KO points.
func _catch_up(score: PackedInt32Array) -> void:
	bonus = -1
	if score.size() == 2 and absi(score[0] - score[1]) >= 2:
		bonus = 0 if score[0] < score[1] else 1


func snapshot() -> PackedInt32Array:
	return PackedInt32Array([slot, remaining, owner, progress, int(contested), int(waiting), winner, pieces, bonus])


func receive(data: PackedInt32Array) -> void:
	if data.size() != 9 or data[0] < 0 or data[0] >= pads.size():
		return
	slot = data[0]
	remaining = data[1]
	owner = data[2]
	progress = data[3]
	contested = data[4] != 0
	waiting = data[5] != 0
	winner = data[6]
	pieces = data[7]
	bonus = data[8]
