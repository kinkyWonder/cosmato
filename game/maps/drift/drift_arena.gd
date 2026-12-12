extends Node3D
## Two bite-sized arenas: one high bridge over greenhouse lanes, one broken
## spiral beneath a mineral arch. No randomness in game-affecting geometry.

const Stage := preload("res://game/maps/drift/stage_builder.gd")
const BlastProps := preload("res://game/maps/blast_props.gd")
const F := Stage.Finish
const WHITE := Color("#ebf0e2")
const METAL := Color("#264859")
const WATER := Color("#55ffda")
const GOLD := Color("#ffb657")
const LAVA := Color("#ff7251")
const ICE := Color("#63e3ff")
const OBSIDIAN := Color("#363757")
const BLUE := Color("#416693")
const SPAWNS_GARDEN := [
	Vector3(-13.7, 0.035, -7.8), Vector3(13.7, 0.035, 7.8),
	Vector3(-13.7, 0.035, 7.8), Vector3(13.7, 0.035, -7.8),
	Vector3(-5.4, 0.035, 10.4), Vector3(5.4, 0.035, -10.4),
	Vector3(5.4, 0.035, 10.4), Vector3(-5.4, 0.035, -10.4),
]
const SPAWNS_RIFT := [
	Vector3(-13, 0.035, -7), Vector3(13, 0.035, 7),
	Vector3(-13, 0.035, 7), Vector3(13, 0.035, -7),
	Vector3(-5.7, 0.035, -11.2), Vector3(5.7, 0.035, 11.2),
	Vector3(-5.7, 0.035, 11.2), Vector3(5.7, 0.035, -11.2),
]
@export var garden := true
var breakables := BlastProps.new()
var cover_layout := PackedVector3Array()
var cover_states := PackedByteArray()


func _ready() -> void:
	var stage := Stage.new(self, "zenith" if garden else "rift")
	stage.sky(garden)
	add_child(breakables)
	if garden:
		_zenith(stage)
	else:
		_rift(stage)
	stage.flush()
	generate_cover()


func _zenith(s: Stage) -> void:
	s.block(Vector3(0, -0.24, 0), Vector3(31, 0.48, 24), Color("#719495"), true, F.TILE)
	# Framed observation deck. Clear overhead, solid waist/shoulder-level panels.
	for wing in range(4):
		var length := 31.0 if wing % 2 == 0 else 24.0
		var distance := 11.84 if wing % 2 == 0 else 15.34
		var tint := WATER if wing < 2 else GOLD
		s.stamp = Transform3D(Basis(Vector3.UP, wing * PI * 0.5), Vector3.ZERO)
		s.block(Vector3(0, 1.63, distance), Vector3(length, 3.26, 0.42), METAL, true, F.TILE)
		s.block(Vector3(0, 1.1, distance - 0.24), Vector3(length, 1.8, 0.12), WHITE)
		s.block(Vector3(0, 2.15, distance - 0.26), Vector3(length, 0.07, 0.1), tint, false, F.LIGHT)
		s.block(Vector3(0, 3.19, distance), Vector3(length, 0.22, 0.64), WHITE)
		s.block(Vector3(0, 6.05, distance), Vector3(length, 0.3, 0.68), METAL)
		s.block(Vector3(0, 6.28, distance), Vector3(length, 0.15, 0.72), tint, false, F.LIGHT)
		for j in range(9):
			var x := (j - 4.0) * (length / 9.0)
			s.block(Vector3(x, 3, distance), Vector3(0.37, 6, 0.83), WHITE, true)
			s.block(Vector3(x, 1.36, distance - 0.46), Vector3(0.25, 2.7, 0.12), METAL)
			s.block(Vector3(x, 2.1, distance - 0.54), Vector3(0.13, 0.89, 0.043), tint, false, F.LIGHT)
			s.plant(Vector3(x, 1.8, distance + 2.4), 2.0 + posmod(j, 3) * 0.67, j)
			s.block(Vector3(x, 0.012, distance - 1.05), Vector3(length / 9.0 - 0.16, 0.014, 0.13), tint, false, F.LIGHT)
	# A broad bridge with open sides, so jumps down into the arcade work.
	s.stamp = Transform3D.IDENTITY
	s.block(Vector3(0, 2.64, 0), Vector3(9.6, 0.32, 4.4), WHITE, true, F.TILE)
	s.block(Vector3(0, 2.44, 0), Vector3(9.6, 0.08, 4.3), METAL)
	s.ring(Vector3(0, 0.011, 0), 2.18, 0.09, 0.015, WATER, F.LIGHT, 24)
	for i in range(2):
		s.stamp = Transform3D(Basis(Vector3.UP, i * PI), Vector3.ZERO)
		var signal_color := GOLD if i == 0 else WATER
		s.ramp(Vector3(11.9, 0, 0), 7.1, 2.8, 4.4, Color("#bbd6ca"), signal_color)
		for side in [-1, 1]:
			s.column(Vector3(4.23, 1.22, side * 1.65), 0.48, 2.44, METAL)
			s.column(Vector3(4.23, 1.98, side * 1.65), 0.51, 0.14, signal_color, false, F.LIGHT)
			s.block(Vector3(2.94, 3.27, side * 2.05), Vector3(3.55, 0.94, 0.28), METAL, true)
			s.block(Vector3(2.94, 3.76, side * 2.05), Vector3(3.63, 0.075, 0.32), signal_color, false, F.LIGHT)
			var pos := Vector3(10, 0, side * 6.4)
			_planter(s, pos, 1.19, 1.31, signal_color)
			# A longitudinal route and a shorter slalom along the glass.
			s.block(Vector3(6, 0.011, side * 3.15), Vector3(10.3, 0.015, 0.09), signal_color, false, F.LIGHT)
			_planter(s, Vector3(4.2, 0, side * 7.5), 1.30, 1.12, signal_color)
			if side < 0:
				continue
			s.block(Vector3(0, 1.1, side * 7.9), Vector3(1.37, 2.2, 3.9), WHITE, true, F.TILE)
			s.block(Vector3(0, 2.27, side * 7.9), Vector3(1.41, 0.14, 3.96), METAL)
			s.block(Vector3(0, 2.03, side * 7.9), Vector3(1.4, 0.07, 3.96), signal_color, false, F.LIGHT)
			for offset in [-1, 0, 1]:
				s.plant(Vector3(0, 2.34, side * 7.9 + offset), 0.81, offset + side)
		for x in [6.9, 7.85]:
			breakables.cafe_crate(s.stamp * Vector3(x, 0.42, 4.6), 0.06)
		breakables.cafe_crate(s.stamp * Vector3(2.5, 0.42, -4.1), -0.35)
	# Halo greenhouse roof; plants are purely decorative above the ledges.
	s.stamp = Transform3D.IDENTITY
	for r in [5.0, 8.2, 10.8]:
		s.ring(Vector3(0, 8.3, 0), r, 0.36, 0.33, WHITE, F.PAINT, 36)
		s.ring(Vector3(0, 8.095, 0), r, 0.15, 0.09, GOLD, F.LIGHT, 36)
	for n in range(12):
		s.stamp = Transform3D(Basis(Vector3.UP, n * TAU / 12.0), Vector3.ZERO)
		s.block(Vector3(8.68, 8.35, 0), Vector3(7.5, 0.28, 0.26), METAL)
	s.stamp = Transform3D.IDENTITY
	s.column(Vector3(0, 2.97, 0), 1.02, 0.34, METAL)
	s.column(Vector3(0, 3.18, 0), 1.04, 0.1, WATER, false, F.LIGHT)
	s.plant(Vector3(0, 3.23, 0), 1.05, 0.2)


func _planter(s: Stage, at: Vector3, r: float, h: float, tint: Color) -> void:
	s.column(at + Vector3.UP * h * 0.5, r, h, WHITE, true, F.TILE)
	s.column(at + Vector3.UP * 0.19, r + 0.025, 0.27, METAL, false)
	s.column(at + Vector3.UP * (h - 0.15), r + 0.029, 0.1, tint, false, F.LIGHT)
	s.column(at + Vector3.UP * h, r * 0.91, 0.055, METAL, false)
	s.plant(at + Vector3.UP * h, r * 0.94, at.z)


func _rift(s: Stage) -> void:
	# Tension comes from bends and hard occlusion, not a reskin of the bridge.
	s.block(Vector3(0, -0.25, 0), Vector3(30, 0.5, 26), Color("#6a6280"), true, F.ROCK)
	for side in range(4):
		var distance := 13.0 if side % 2 == 0 else 15.0
		var length := 30.0 if side % 2 == 0 else 26.0
		s.stamp = Transform3D(Basis(Vector3.UP, side * PI * 0.5), Vector3.ZERO)
		s.block(Vector3(0, 2.0, distance), Vector3(length + 0.6, 4.0, 0.48), OBSIDIAN, true, F.ROCK)
		for n in range(11):
			var x := (n - 5.0) * (length / 10.0)
			var h := 4.1 + (0.5 + 0.5 * sin(n * 7.23 + side)) * 2.2
			s.column(Vector3(x, h * 0.5, distance + 1.29), 1.99, h, BLUE if n%2 else OBSIDIAN, false, F.ROCK, 7, 0.86)
			s.plant(Vector3(x, h - 1.56, distance + 1.63), 1.37 + n%4 * 0.56, x, true)
			s.block(Vector3(x, 0.35, distance - 0.28), Vector3(1.37, 0.08, 0.075), ICE, false, F.LIGHT)
	# Curving rock walls, mirrored across the octagonal relic.
	for half in range(2):
		s.stamp = Transform3D(Basis(Vector3.UP, PI * half), Vector3.ZERO)
		_basalt(s, Vector3(10.05, 0, 3.9), 4.5, 2.46, 0.89)
		_basalt(s, Vector3(9.0, 0, -6.0), 4.77, 2.88, -0.65)
		_basalt(s, Vector3(3.12, 0, -8.13), 3.97, 1.19, 0.09)
		_basalt(s, Vector3(-1.36, 0, -5.15), 4.98, 2.38, -0.58)
		_basalt(s, Vector3(5.44, 0, 0.2), 3.04, 1.08, 1.32)
		_basalt(s, Vector3(0.0, 0, 11.47), 2.31, 2.56, 1.57)
		breakables.cafe_crate(s.stamp * Vector3(11.4, 0.42, -2.57), 0.2)
		breakables.cafe_crate(s.stamp * Vector3(5.17, 0.42, 4.38), -0.33)
		breakables.cafe_crate(s.stamp * Vector3(-3.3, 0.42, -9.13), 0.1)
		s.column(Vector3(4.35, 2.62, 4.6), 0.68, 5.24, OBSIDIAN, true, F.ROCK, 8)
		s.column(Vector3(4.35, 4.72, 4.6), 0.71, 0.29, LAVA, false, F.LIGHT, 8)
		# Overhead arch and illuminated outline of the outer route.
		s.block(Vector3(2.14, 6.1, 2.25), Vector3(7.3, 1.39, 1.44), OBSIDIAN, false, F.ROCK,
			-0.812, Basis(Vector3.BACK, -0.36))
		s.block(Vector3(2.14, 5.38, 2.25), Vector3(7.3, 0.075, 0.16), LAVA, false, F.LIGHT,
			-0.812, Basis(Vector3.BACK, -0.36))
		for j in range(7):
			s.block(Vector3(9.0-j*0.69, 0.014, -0.4-j*0.42), Vector3(0.48, 0.01, 0.07), ICE, false, F.LIGHT, -0.55)
	s.stamp = Transform3D.IDENTITY
	s.column(Vector3(0, 1.06, 0), 1.54, 2.12, OBSIDIAN, true, F.ROCK, 10)
	s.column(Vector3(0, 1.85, 0), 1.57, 0.11, ICE, false, F.LIGHT)
	s.plant(Vector3(0, 2.11, 0), 1.72, 2.1, true)
	for i in range(3):
		s.ring(Vector3(0, 0.012, 0), 2.27 + i*0.24, 0.049, 0.011, LAVA, F.LIGHT, 20)
	s.ring(Vector3(0, 8.7, 0), 2.5, 0.31, 0.18, LAVA, F.LIGHT, 40, Basis(Vector3.RIGHT, 1.25))
	s.ring(Vector3(0, 8.7, 0), 2.97, 0.15, 0.41, BLUE, F.PAINT, 40, Basis(Vector3.RIGHT, 1.25))


func _basalt(s: Stage, at: Vector3, length: float, h: float, yaw: float) -> void:
	var original := s.stamp
	s.stamp = original * Transform3D(Basis(Vector3.UP, yaw), at)
	s.block(Vector3(0, h * 0.5, 0), Vector3(length, h, 1.45), BLUE, true, F.ROCK)
	s.block(Vector3(0, 0.19, 0), Vector3(length + 0.05, 0.38, 1.54), OBSIDIAN, false, F.ROCK)
	s.block(Vector3(0, h - 0.31, 0), Vector3(length + 0.02, 0.09, 1.48), LAVA, false, F.LIGHT)
	for end in [-1, 1]:
		s.block(Vector3(end * (length * 0.5 - 0.21), h * 0.5, 0), Vector3(0.38, h + 0.04, 1.52), OBSIDIAN)
	if h > 1.6:
		s.plant(Vector3(length * 0.19, h, 0), 0.82, yaw, true)
	s.stamp = original


func spawn_transform(slot: int) -> Transform3D:
	var list := SPAWNS_GARDEN if garden else SPAWNS_RIFT
	var feet: Vector3 = list[posmod(slot, list.size())]
	return Transform3D(Basis.looking_at(Vector3(-feet.x, 0, -feet.z)), feet)


func generate_cover() -> void:
	cover_layout = breakables.layout
	cover_states = breakables.states


func set_cover(_layout: PackedVector3Array, snapshot := PackedByteArray()) -> void:
	breakables.load_states(snapshot)
	cover_states = breakables.states


func active_cover_layout() -> PackedVector3Array:
	return breakables.active_layout()


func cover_blast_changes(space: PhysicsDirectSpaceState3D, origin: Vector3) -> Array[Vector2i]:
	return breakables.blast_changes(space, origin)


func apply_cover_change(id: int, state: int) -> void:
	breakables.apply_change(id, state)
	cover_states = breakables.states
