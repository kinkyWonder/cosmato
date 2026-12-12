extends SceneTree
## Deterministic host-state regressions at 10 Hz. No GPU or network required.
const Rules := preload("res://game/arena/relay_rules.gd")
const Options := preload("res://game/session/room_rules.gd")
const Discovery := preload("res://game/network/lan_discovery.gd")

var checks := 0
var failures := 0


func expect(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("RELAY_FAILED: ", label)


func _initialize() -> void:
	expect(not Options.normalize({"relay_mode": "1"}).relay_mode, "reject string room flags")
	expect(not Options.normalize({"relay_mode": true, "team_mode": true}).relay_mode, "never enable two modes")
	expect(not Discovery.is_compatible("0.16.0-alpha.1+net.19"), "exclude Solar Drift peers")
	expect(not Discovery.is_compatible("0.16.0-alpha.2+net.20"), "exclude outdated pose snapshots")
	for map_id: String in Rules.PADS:
		_check(map_id)
		_duel(map_id)
	print("RELAY_CHECKS: ", checks, " checks, ", failures, " failures")
	if not failures:
		print("COSMATO_RELAY_OK")
	quit(1 if failures else 0)


func _check(map_id: String) -> void:
	var rules := Rules.new(map_id)
	var client := Rules.new(map_id)
	var score := PackedInt32Array([0, 0])
	var roster: Array[Dictionary] = [
		{"peer": 1, "seat": 0, "life": 4, "at": rules.center(), "active": true}]
	var empty := Vector3(80, 0, 80)
	for tick in 25:
		rules.step(roster, score)
	expect(rules.waiting and rules.remaining == Rules.PAD_TICKS and score[0] == 0, "no solo farming")
	expect(not rules.contains(rules.center() + Vector3.UP * 2.8), "another deck is not inside")
	expect(not rules.contains(Vector3(INF, 0, 0)), "invalid location is ignored")
	expect(not rules.contains(rules.center() + Vector3.FORWARD * (Rules.RADIUS + 0.02)), "outside ring")
	roster.append({"peer": 55, "seat": 1, "life": 1, "at": empty, "active": true})
	for tick in 9:
		rules.step(roster, score)
	expect(not rules.waiting and rules.progress == 9 and score[0] == 0, "no early award")
	roster[1].at = rules.center()
	for tick in 15:
		rules.step(roster, score)
	expect(rules.contested and rules.progress == 9 and score[0] == 0, "contest freezes capture")
	roster[1].at = empty
	expect(rules.step(roster, score) and score[0] == 1, "uncontested last tick awards")
	for tick in 30:
		rules.step(roster, score)
	expect(rules.slot == 1 and score[0] == 4 and rules.bonus == 0, "four ticks of scoring move pad")
	roster[0].at = rules.center()
	for tick in 10:
		rules.step(roster, score)
	expect(score[0] == 6 and rules.bonus == -1, "first next capture is doubled")
	for tick in 30:
		rules.step(roster, score)
	expect(score[0] == 9 and rules.slot == 2, "bonus does not stack")
	roster[0].life += 1
	roster[0].at = rules.center()
	for tick in 10:
		rules.step(roster, score)
	expect(score[0] == 10 and rules.bonus == -1, "new life loses chain")
	for tick in 20:
		rules.step(roster, score)
	expect(score[0] == 12 and rules.winner == 0 and rules.remaining == Rules.RESULT_TICKS, "result")
	client.receive(rules.snapshot())
	expect(client.snapshot() == rules.snapshot(), "winner snapshot")
	client.receive(PackedInt32Array([42]))
	expect(client.snapshot() == rules.snapshot(), "ignore malformed packet")
	for tick in Rules.RESULT_TICKS - 1:
		rules.step(roster, score)
	expect(rules.winner == 0 and score[0] == 12, "banner lasts full interval")
	expect(rules.step(roster, score) and rules.winner == -1 and score[0] == 0 and rules.slot == 3, "new round")
	roster[1].at = rules.center()
	for tick in 5:
		rules.step(roster, score)
	roster[1].active = false
	rules.step(roster, score)
	expect(rules.owner == -1 and rules.progress == 0, "downed participants cannot hold")
	roster[1].active = true
	for tick in 9:
		rules.step(roster, score)
	roster[1].peer = 66
	rules.step(roster, score)
	expect(score[1] == 0 and rules.progress == 1, "a replacement never inherits a hold")
	for tick in 39:
		rules.step(roster, score)
	expect(rules.bonus == 1, "guest earns chain")
	roster[0].at = rules.center()
	for tick in 10:
		rules.step(roster, score)
	expect(rules.bonus == -1 and score[0] == 1, "rival can break the chain")
	roster[0].at = empty
	for tick in Rules.PAD_TICKS - 10:
		rules.step(roster, score)
	expect(rules.slot == 5 and rules.bonus == 0, "timeout rotates and hands off latest score")
	rules.depart(0, score)
	expect(rules.bonus == -1 and score[0] == 0, "disconnect clears charge and score")
	for tick in Rules.PAD_TICKS:
		rules.step(roster, score)
	expect(rules.slot == 0 and rules.bonus == -1, "empty pad wraps cleanly")
	score[1] = Rules.WIN_SCORE - 1
	roster[1].at = rules.center()
	for tick in 10:
		rules.step(roster, score)
	expect(rules.winner == 1, "guest can win")
	rules.depart(1, score)
	expect(rules.winner == -1 and score == PackedInt32Array([0, 0]), "winner leaves before restart")


func _duel(tag: String) -> void:
	var duel := Rules.new(tag, true)
	var client := Rules.new(tag, true)
	var score := PackedInt32Array([0, 0])
	var far := Vector3(80, 0, 80)
	var pilots: Array[Dictionary] = [
		{"peer": 1, "seat": 0, "life": 4, "at": duel.center(), "active": true},
		{"peer": 2, "seat": 1, "life": 1, "at": far, "active": true}]
	expect(Options.capacity_for(5, 6, false, true) == 2 and Options.normalize({"duel_mode": true}).relay_mode, "two seats")
	expect(not Options.normalize({"duel_mode": true, "team_mode": true}).duel_mode, "duel is not teams")
	for slot in 2:
		pilots[0].at = duel.center()
		for tick in duel.hold_ticks - 1:
			expect(not duel.step(pilots, score), "1.4 seconds required")
		expect(duel.step(pilots, score) and score[0] == slot + 1 and duel.slot == slot + 1, "one point and move")
	expect(duel.bonus == 1, "underdog gets a chance")
	pilots[0].at = duel.center()
	pilots[1].at = duel.center()
	for tick in 17:
		duel.step(pilots, score)
	expect(duel.contested and duel.progress == 0, "contest blocks duel")
	pilots[0].at = far
	for tick in duel.hold_ticks:
		duel.step(pilots, score)
	expect(score == PackedInt32Array([2, 2]) and duel.bonus == -1, "comeback cannot chain")
	for capture in 5:
		pilots[1].at = duel.center()
		for tick in duel.hold_ticks:
			duel.step(pilots, score)
		client.receive(duel.snapshot())
		expect(client.snapshot() == duel.snapshot(), "same duel board")
	expect(duel.winner == 1 and score[1] == 7, "first to seven")
	for tick in Rules.RESULT_TICKS:
		duel.step(pilots, score)
	expect(duel.winner == -1 and score == PackedInt32Array([0, 0]), "duel rematch")
	score[0] = 5
	duel.depart(1, score)
	expect(duel.waiting and score == PackedInt32Array([0, 0]), "both reset on opponent change")
