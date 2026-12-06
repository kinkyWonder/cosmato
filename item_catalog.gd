extends RefCounted

enum Kind { NONE, DYNAMITE, PISTOL }
enum Phase { EMPTY, DRAW, READY, HOLSTER, DROP, RELOAD }

const Models := preload("res://models.gd")
const Charge := preload("res://arena_charge.gd")
const MAGAZINE := 8
const DRAW_TIME := 0.34
const HOLSTER_TIME := 0.25
const DROP_TIME := 0.23
const RELOAD_TIME := 1.53
const RELOAD_INSERT := 0.99
const FIRE_INTERVAL := 0.23
const FRONT := Vector3(0, 0.076, -0.176)
const REAR := Vector3(0, 0.076, -0.010)
const MUZZLE := Vector3(0, 0.035, -0.220)
const HIP := Vector3(0.189, -0.227, -0.38)
const SIGHT_DEPTH := 0.37


static func build(kind: int) -> Node3D:
	if kind == Kind.DYNAMITE:
		return Charge.build_bundle()
	var item := Node3D.new()
	if kind != Kind.PISTOL:
		return item
	var frame := Color("#393c42")
	var steel := Color("#5d646e")
	var inset := Color("#23272b")
	var slide := Node3D.new()
	slide.name = "Slide"
	item.add_child(slide)
	Models.box(slide, Vector3(0.065, 0.055, 0.213), Vector3(0, 0.041, -0.108), steel)
	Models.box(item, Vector3(0.070, 0.032, 0.191), Vector3(0, 0.007, -0.097), frame)
	var grip := Models.box(item, Vector3(0.055, 0.105, 0.077), Vector3(0, -0.051, -0.029), inset)
	grip.rotation.x = -0.18
	Models.box(item, Vector3(0.048, 0.018, 0.066), Vector3(0, -0.032, -0.096), frame)
	Models.box(item, Vector3(0.022, 0.032, 0.018), Vector3(0, -0.015, -0.119), frame)
	Models.box(slide, Vector3(0.033, 0.030, 0.004), MUZZLE + Vector3(0, 0.005, -0.0007), inset)
	Models.box(slide, Vector3(0.010, 0.010, 0.013), FRONT - Vector3.UP * 0.005, inset)
	for side in [-1, 1]:
		Models.box(slide, Vector3(0.010, 0.010, 0.015), REAR + Vector3(0.015 * side, -0.005, 0.0), inset)
	var magazine := build_magazine()
	magazine.name = "Magazine"
	magazine.position = Vector3(0, -0.086, -0.022)
	item.add_child(magazine)
	var loose := build_magazine()
	loose.name = "LooseMagazine"
	loose.hide()
	item.add_child(loose)
	return item


static func build_magazine() -> Node3D:
	var part := Node3D.new()
	Models.box(part, Vector3(0.049, 0.063, 0.060), Vector3(0, 0.026, 0), Color("#373a40"))
	Models.box(part, Vector3(0.060, 0.010, 0.068), Vector3(0, -0.003, 0), Color("#565c65"))
	return part


static func eased(t: float) -> float:
	var p := clampf(t, 0.0, 1.0)
	return p * p * (3.0 - 2.0 * p)


static func carry_weight(phase: int, age: float) -> float:
	match phase:
		Phase.DRAW:
			return eased(age / DRAW_TIME)
		Phase.HOLSTER:
			return 1.0 - eased(age / HOLSTER_TIME)
		Phase.DROP:
			return 1.0 - eased(age / DROP_TIME) * 0.36
		Phase.EMPTY:
			return 0.0
	return 1.0
