extends "res://game/maps/batched_arena.gd"
## Parcel: sorting lanes at the last postal depot still in service.
## Lagoon: circular dry walkways inside a rescued stargazer habitat.
## The two moving displays are overhead, completely outside player space.

const Kit := preload("res://assets/orbit/outposts.glb")
const Orbit := preload("res://game/art/orbit.gd")
const WHITE := Color("#fff1d2")
const ORANGE := Color("#e36846")
const YELLOW := Color("#ffc056")
const CYAN := Color("#7dffdf")
const INK := Color("#273858")
const STEEL := Color("#526b87")
const OCEAN := Color("#256a89")
const VIOLET := Color("#7254a8")

@export var aquarium := false
static var art := {}
var moving: Array[Node3D] = []
var elapsed := 0.0


func _ready() -> void:
	var s := Stage.new(self, "lagoon" if aquarium else "parcel")
	s.sky(not aquarium)
	add_child(breakables)
	if art.is_empty():
		var library := Kit.instantiate()
		for part: MeshInstance3D in library.find_children("*", "MeshInstance3D", true, false):
			var mesh := part.mesh.duplicate() as Mesh
			mesh.surface_set_material(0, Orbit.paint(0.20))
			art[part.name] = mesh
		library.free()
	if aquarium:
		for node in get_children():
			if node is WorldEnvironment:
				var water := node.environment.sky.sky_material as ProceduralSkyMaterial
				water.sky_horizon_color = Color("#358eaf")
				water.sky_top_color = Color("#194475")
				water.ground_horizon_color = Color("#355177")
				water.sky_curve = 0.54
				node.environment.ambient_light_color = Color("#89d9f8")
			if node is DirectionalLight3D:
				node.light_color = Color("#b1edff")
				node.rotation_degrees = Vector3(-62, 32, 0)
		_reef(s)
	else:
		_depot(s)
	s.flush()
	generate_cover()
	_process(0.0)


func spawn_transform(slot: int) -> Transform3D:
	var i := posmod(slot, 8)
	var x := (-1.0 if i % 2 == 0 else 1.0)
	var z := x * (1.0 if (i % 4) < 2 else -1.0)
	var at := Vector3(x * 14.0, 0.035, z * 9.8)
	if i >= 4:
		at = Vector3(x * 6.0, 0.035, z * 12.65) if aquarium else Vector3(x * 8.6, 0.035, z * 11.14)
	return Transform3D(Basis.looking_at(Vector3(-at.x, 0, -at.z)), at)


func _model(piece: String, xf: Transform3D, size := 1.0) -> Node3D:
	var model := MeshInstance3D.new()
	model.name = piece
	model.mesh = art[piece]
	model.transform = xf.scaled_local(Vector3.ONE * size)
	model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(model)
	return model


func _sign(at: Vector3, yaw: float, words: String, tint: Color) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var signboard := Label3D.new()
	signboard.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	signboard.text = words
	signboard.position = at
	signboard.rotation.y = yaw
	signboard.font_size = 70
	signboard.pixel_size = 0.011
	signboard.outline_size = 0
	signboard.modulate = tint
	signboard.double_sided = false
	signboard.alpha_cut = Label3D.ALPHA_CUT_DISCARD
	signboard.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(signboard)


func _depot(s: Stage) -> void:
	s.block(Vector3(0, -0.22, 0), Vector3(34, 0.44, 26), Color("#8d999e"), true, F.TILE)
	for wing in range(4):
		var length := 34.0 if wing % 2 == 0 else 26.0
		var depth := 12.75 if wing % 2 == 0 else 16.75
		var ink := ORANGE if wing % 2 == 0 else STEEL
		var paint := YELLOW if wing < 2 else CYAN
		s.stamp = Transform3D(Basis(Vector3.UP, wing * PI * 0.5), Vector3.ZERO)
		s.block(Vector3(0, 2.45, depth), Vector3(length, 4.9, 0.5), INK, true, F.TILE)
		s.block(Vector3(0, 0.7, depth - 0.27), Vector3(length, 1.4, 0.12), ink)
		s.block(Vector3(0, 1.47, depth - 0.28), Vector3(length, 0.10, 0.12), paint, false, F.LIGHT)
		s.block(Vector3(0, 5.16, depth), Vector3(length, 0.49, 0.8), WHITE)
		for j in range(9):
			var x := length * (j - 4.0) / 9.0
			s.block(Vector3(x, 2.4, depth - 0.34), Vector3(0.37, 4.8, 0.33), WHITE)
			s.block(Vector3(x, 5.95, depth), Vector3(0.31, 1.1, 0.31), ink)
			if absf(x) < 3.1:
				continue
			s.block(Vector3(x + 0.84, 3.32, depth - 0.27), Vector3(1.05, 0.32, 0.04), paint, false, F.LIGHT)
			for k in range(3):
				s.block(Vector3(x + 0.84, 2.85 - k * 0.22, depth - 0.27), Vector3(1.05, 0.10, 0.04), STEEL)
		s.block(Vector3(0, 6.7, depth), Vector3(length, 0.45, 0.6), ink)
		# Oversized gate numbers and strip colours help with LAN callouts.
		s.block(Vector3(0, 3.1, depth - 0.57), Vector3(6.6, 1.66, 0.16), INK)
		var message: String = ["04   ПОЧТА", "01   ПРИЁМ", "02   ВЫДАЧА", "03   ВОЗВРАТ"][wing]
		_sign(s.stamp * Vector3(0, 3.10, depth - 0.67), PI + wing * PI * 0.5, message, paint)
	for side in range(2):
		s.stamp = Transform3D(Basis(Vector3.UP, side * PI), Vector3.ZERO)
		var paint := CYAN if side == 0 else YELLOW
		# Sorting islands. The centre has a blind turn; the long outer lanes
		# stay connected and the low belts can be jumped in either direction.
		s.block(Vector3(4.86, 1.34, 0), Vector3(1.26, 2.68, 3.18), ORANGE, true, F.TILE)
		s.block(Vector3(4.86, 2.22, 0), Vector3(1.30, 0.53, 3.21), INK)
		s.block(Vector3(4.86, 2.27, 0), Vector3(1.33, 0.13, 3.24), paint, false, F.LIGHT)
		for z in [-4.6, 4.6]:
			s.block(Vector3(7.08, 0.305, z), Vector3(7.4, 0.61, 1.7), STEEL, true)
			s.block(Vector3(7.08, 0.55, z), Vector3(7.42, 0.10, 1.73), ORANGE)
			for j in range(20):
				s.block(Vector3(3.55 + j * 0.37, 0.617, z), Vector3(0.29, 0.015, 1.42), INK)
			for direction in [-1, 1]:
				s.block(Vector3(7.08, 0.64, z + direction * 0.78), Vector3(7.43, 0.06, 0.075), paint, false, F.LIGHT)
			var pos := Vector3(7.1 + signf(z) * 1.2, 0.62, z)
			_parcel_stack(s, pos, 2 if z < 0 else 1)
			_parcel_stack(s, Vector3(13.45, 0, z * 1.21), 3 if z > 0 else 2)
			s.block(Vector3(5.2, 1.07, z * 1.89), Vector3(3.4, 2.14, 1.58), WHITE, true, F.TILE)
			for j in range(6):
				s.block(Vector3(3.9 + j * 0.52, 1.1, z * 1.89), Vector3(0.35, 1.68, 1.617), STEEL)
			s.block(Vector3(5.2, 1.74, z * 1.89), Vector3(3.42, 0.082, 1.632), paint, false, F.LIGHT)
			for j in range(8):
				s.block(Vector3(2.1 + j * 1.47, 0.014, z * 1.53), Vector3(0.93, 0.014, 0.11), paint, false, F.LIGHT)
		for x in [9.4, 10.36]:
			breakables.cafe_crate(s.stamp * Vector3(x, 0.42, 8.1), -0.07)
		# Rail vehicles pass over the gate roofs; their motion is cosmetic.
		s.block(Vector3(0, 7.24, 4.6), Vector3(56.0, 0.53, 0.76), STEEL)
		s.block(Vector3(0, 6.95, 4.6), Vector3(55.9, 0.08, 0.79), paint, false, F.LIGHT)
		moving.append(_model("Postman", s.stamp))
	s.stamp = Transform3D.IDENTITY
	for radius in [1.73, 2.15]:
		s.ring(Vector3(0, 0.012, 0), radius, 0.084, 0.022, WHITE, F.LIGHT)
	for side in [-1, 1]:
		s.block(Vector3(0, 8.56, 9.2 * side), Vector3(36, 0.41, 5.6), WHITE)
		for i in range(-4, 5):
			s.block(Vector3(i * 3.9, 8.11, 0), Vector3(0.24, 0.4, 26), INK)
			s.block(Vector3(i * 3.9, 7.90, 0), Vector3(0.20, 0.06, 6.3), YELLOW, false, F.LIGHT)


func _parcel_stack(s: Stage, at: Vector3, count: int) -> void:
	var angle := 0.11 if count % 2 else -0.13
	var rot := Basis(Vector3.UP, angle)
	for i in range(count):
		_model("Parcel", s.stamp * Transform3D(rot, at + Vector3.UP * 0.8 * i))
	var height := 0.8 * count
	var box := BoxShape3D.new()
	box.size = Vector3(0.995, height, 0.84)
	s._collision(box, s.stamp * Transform3D(rot, at + Vector3.UP * height * 0.5), "wood")


func _reef(s: Stage) -> void:
	s.block(Vector3(0, -0.28, 0), Vector3(32, 0.56, 30), Color("#a0807a"), true, F.TILE)
	# Dry dock planking winds around a protected nursery, not a reskin
	# of the sorting hall. The service bays break the circular sightline.
	for i in range(-20, 21):
		s.block(Vector3(0, 0.004, i * 0.71), Vector3(31.7, 0.007, 0.027), INK)
	for wing in range(4):
		var length := 32.0 if wing % 2 == 0 else 30.0
		var depth := 14.77 if wing % 2 == 0 else 15.77
		var paint := CYAN if wing % 2 == 0 else Color("#ff8b89")
		s.stamp = Transform3D(Basis(Vector3.UP, wing * PI * 0.5), Vector3.ZERO)
		s.block(Vector3(0, 2.10, depth), Vector3(length, 4.20, 0.46), OCEAN, true, F.TILE)
		s.block(Vector3(0, 1.1, depth - 0.28), Vector3(length, 2.2, 0.11), INK)
		s.block(Vector3(0, 2.12, depth - 0.30), Vector3(length, 0.15, 0.16), paint, false, F.LIGHT)
		s.block(Vector3(0, 4.18, depth), Vector3(length, 0.25, 0.78), WHITE)
		for j in range(-3, 4):
			var x := j * (length / 7.0)
			s.column(Vector3(x, 4.25, depth), 0.41, 8.5, STEEL, false)
			s.column(Vector3(x, 4.59, depth), 0.427, 0.14, paint, false, F.LIGHT)
			s.plant(Vector3(x, .12, depth + 2.7), 5.5 + cos(j) * 2.2, j, true)
			s.ring(Vector3(x + 1.04, 3.08, depth - .275), .62, .08, .08, CYAN, F.LIGHT, 16, Basis(Vector3.RIGHT, PI / 2.0))
		s.block(Vector3(0, 8.54, depth), Vector3(length, 0.46, 0.85), INK)
		var pos := Vector3(6.38, 0, 6.12)
		_nursery(s, pos, 1.68, 2.17, paint)
		_nursery(s, Vector3(-2.87, 0, 10.92), 1.29, 1.13, paint)
		s.block(Vector3(8.67, 1.44, 9.6), Vector3(3.65, 2.88, 0.59), STEEL, true, F.TILE, -0.55)
		s.block(Vector3(8.67, 2.17, 9.6), Vector3(3.69, 0.133, 0.619), paint, false, F.LIGHT, -0.55)
		breakables.cafe_crate(s.stamp * Vector3(3.13, 0.42, 9.28), wing * 0.13)
		s.column(Vector3(0.0, 1.2, 10.84), 0.76, 2.40, VIOLET)
		s.column(Vector3(0.0, 2.41, 10.84), 0.79, 0.13, paint, false, F.LIGHT)
		s.ring(Vector3(0, 2.83, 10.84), 1.54, .18, .24, WHITE, F.PAINT, 24, Basis(Vector3.RIGHT, PI * .5))
	s.stamp = Transform3D.IDENTITY
	_nursery(s, Vector3.ZERO, 2.36, 2.28, CYAN)
	for i in range(3):
		s.ring(Vector3(0, .016, 0), 3.2 + i * 4.7, .07, .018, CYAN if i % 2 == 0 else WHITE, F.LIGHT, 48)
		s.ring(Vector3(0, 8.75, 0), 3.65 + i * 5.3, .46, .22, STEEL, F.PAINT, 48)
		s.ring(Vector3(0, 8.58, 0), 3.65 + i * 5.3, .095, .124, CYAN, F.LIGHT, 48)
	for i in range(8):
		var a := i * TAU / 8.0
		s.stamp = Transform3D(Basis(Vector3.UP, a), Vector3.ZERO)
		s.block(Vector3(9.4, 8.82, 0), Vector3(14.63, 0.32, 0.34), WHITE)
		for j in range(6):
			s.column(Vector3(14.17 + sin(j + i) * 0.39, 3.5 + .83 * j, 1.38 + cos(j) * .53),
				.08 + j * .018, .15 + j * .032, CYAN, false, F.LIGHT, 8)
		if i % 2 == 0:
			_sign(s.stamp * Vector3(0, 1.3, 2.43), a, "РИФ  07", WHITE)
	s.stamp = Transform3D.IDENTITY
	for i in range(3):
		moving.append(_model("Stargazer", Transform3D.IDENTITY, 1.52 if i == 0 else 0.85))


func _nursery(s: Stage, at: Vector3, radius: float, height: float, tint: Color) -> void:
	s.column(at + Vector3.UP * height * 0.5, radius, height, OCEAN, true, F.TILE, 20)
	s.column(at + Vector3.UP * height * 0.75, radius + .032, 0.13, tint, false, F.LIGHT, 20)
	s.column(at + Vector3.UP * 0.19, radius + .038, 0.36, INK, false, F.PAINT, 20)
	s.column(at + Vector3.UP * height, radius + .041, 0.11, WHITE, false, F.PAINT, 20)
	_model("FanCoral", s.stamp * Transform3D(Basis.IDENTITY, at + Vector3.UP * height), radius * .92)


func _process(delta: float) -> void:
	elapsed = fmod(elapsed + delta, 900.0)
	for i in range(moving.size()):
		var model := moving[i]
		if aquarium:
			var phase := elapsed * (.13 + .015 * i) + i * 2.04
			var radius := 7.3 + i * 1.53
			model.position = Vector3(cos(phase) * radius, 6.33 + .42 * sin(phase * 3), sin(phase) * radius)
			model.rotation = Vector3(.06 * sin(phase * 3), PI - phase, .09 * cos(phase * 2))
		else:
			var sign_value := 1.0 if i == 0 else -1.0
			model.position = Vector3((fposmod(elapsed * 3.5 + i * 12, 49.0) - 24.5) * sign_value, 5.72, 4.6 * sign_value)
