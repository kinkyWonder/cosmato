extends SceneTree
# Bakes the "Фрегат" map into res://game/maps/fregat/fregat.tscn.
# Run: godot --headless --path . --script res://tools/maps/build_fregat.gd
# The scene is regenerated from scratch; edit this file, not the .tscn.
#
# Layout (metres, Y up): a 16x16 central hall with a balcony ring at 3.2 m
# and four 8x10 wings in a plus shape, ~36.8 m across. Every wing has a
# ground corridor, an upper deck on the balcony level and a stair that rises
# from the hall edge to the upper deck. Wings are built once in local space
# (pointing +X) and rotated by 0, 90, 180 and 270 degrees.

const OUT := "res://game/maps/fregat/fregat.tscn"
const SCRIPT_PATH := "res://game/maps/fregat/fregat.gd"
const SKY_SHADER := "res://game/maps/fregat/space_sky.gdshader"
const DUMP := "user://fregat_boxes.json"

const HALL := 8.0          # hall half size (inner face of walls)
const WALL := 0.4
const DECK := 3.2          # upper level floor height
const SLAB := 0.3
const BALCONY_EDGE := 5.5  # inner edge of the balcony ring
const HALL_TOP := 8.0
const WING_END := 18.0
const WING_HALF := 4.0
const WING_TOP := 6.4
const STAIR_HALF := 0.9
const STEP_RISE := 0.2
const STEP_RUN := 0.3
const STEP_COUNT := 15     # 15 steps to 3.0 m, the deck edge is the 16th
const STAIR_TOP_X := HALL + STEP_RUN * STEP_COUNT  # 12.5
const RAIL_HEIGHT := 1.05

var scene: Node3D
var mats := {}
var buckets := {}
var dump: Array = []


func _init() -> void:
	_materials()
	scene = Node3D.new()
	scene.name = "Fregat"
	scene.set_script(load(SCRIPT_PATH))

	var geometry := _group(scene, "Geometry")
	var cover := _group(scene, "Cover")
	var glass := _group(scene, "Glass")
	var lights := _group(scene, "Lights")
	var space := _group(scene, "Space")
	var spawns := _group(scene, "SpawnPoints")

	_environment()
	_hall(geometry, cover, glass, lights)
	for index in range(4):
		var angle := index * PI * 0.5
		var wing := _group(geometry, "Wing%d" % index)
		wing.rotation.y = angle
		_wing(wing, cover, glass, lights, angle)
	_space(space)
	_spawns(spawns)
	_menu_camera()
	_flush_meshes(_group(scene, "Visuals"))

	_own(scene, scene)
	var packed := PackedScene.new()
	var err := packed.pack(scene)
	if err != OK:
		push_error("pack failed %d" % err)
		quit(1)
		return
	err = ResourceSaver.save(packed, OUT)
	if err != OK:
		push_error("save failed %d" % err)
		quit(1)
		return
	var file := FileAccess.open(DUMP, FileAccess.WRITE)
	file.store_string(JSON.stringify(dump))
	print("fregat: saved %s, %d boxes, dump %s" % [OUT, dump.size(), ProjectSettings.globalize_path(DUMP)])
	scene.free()
	quit(0)


# --- materials --------------------------------------------------------------

func _materials() -> void:
	mats.hull = _mat(Color("#8b8790"), 0.86)
	mats.hull_dark = _mat(Color("#5a565e"), 0.88)
	mats.floor = _mat(Color("#77737b"), 0.92)
	mats.floor_dark = _mat(Color("#605c64"), 0.92)
	mats.trim = _mat(Color("#46434a"), 0.8)
	mats.crate = _mat(Color("#4a474e"), 0.85)
	mats.crate_edge = _mat(Color("#67636b"), 0.8)
	mats.orange = _mat(Color("#e06a2c"), 0.6, Color("#e06a2c"), 0.25)
	mats.orange_glow = _mat(Color("#ff8a3d"), 0.5, Color("#ff7a2a"), 2.2)
	mats.lamp = _mat(Color("#f4f1ea"), 0.4, Color("#f6f2ea"), 3.0)
	mats.planet = _mat(Color("#6c8fc4"), 0.95, Color("#20314f"), 0.35)
	mats.rock = _mat(Color("#55525a"), 1.0)


func _mat(color: Color, rough: float, emit := Color.BLACK, energy := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic_specular = 0.25
	if energy > 0.0:
		m.emission_enabled = true
		m.emission = emit
		m.emission_energy_multiplier = energy
	return m


# --- primitives -------------------------------------------------------------

func _group(parent: Node, name: String) -> Node3D:
	var node := Node3D.new()
	node.name = name
	parent.add_child(node)
	return node


# A box given by its min/max corners in the parent's space.
func block(parent: Node3D, a: Vector3, b: Vector3, mat_key: String, collide := true, name := "") -> Node3D:
	var lo := Vector3(minf(a.x, b.x), minf(a.y, b.y), minf(a.z, b.z))
	var hi := Vector3(maxf(a.x, b.x), maxf(a.y, b.y), maxf(a.z, b.z))
	return box(parent, hi - lo, (lo + hi) * 0.5, mat_key, collide, name)


func box(parent: Node3D, size: Vector3, at: Vector3, mat_key: String, collide := true, name := "",
		rot := Vector3.ZERO) -> Node3D:
	# Visuals are merged per region and material (see _flush_meshes) to keep
	# draw calls low on phones; collision stays as separate static boxes.
	var node: Node3D = null
	if collide:
		var body := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		var box_shape := BoxShape3D.new()
		box_shape.size = size
		shape.shape = box_shape
		body.add_child(shape)
		if name != "":
			body.name = name
		body.position = at
		body.rotation = rot
		parent.add_child(body)
		node = body
	var xf := _record(parent, size, at, rot, mat_key, collide)
	_merge(size, xf, mat_key)
	return node


func _region(p: Vector3) -> String:
	var inside := absf(p.x) <= HALL + WALL and absf(p.z) <= HALL + WALL
	var side := ""
	if p.x >= absf(p.z):
		side = "E"
	elif -p.x >= absf(p.z):
		side = "W"
	elif p.z < 0.0:
		side = "N"
	else:
		side = "S"
	return ("Hall" if inside else "Wing") + side


func _merge(size: Vector3, xf: Transform3D, mat_key: String) -> void:
	var key := "%s/%s" % [_region(xf.origin), mat_key]
	if not buckets.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		buckets[key] = st
	var mesh := BoxMesh.new()
	mesh.size = size
	(buckets[key] as SurfaceTool).append_from(mesh, 0, xf)


func _flush_meshes(parent: Node3D) -> void:
	var keys := buckets.keys()
	keys.sort()
	for key: String in keys:
		var parts := key.split("/")
		var region := parent.get_node_or_null(parts[0]) as Node3D
		if region == null:
			region = _group(parent, parts[0])
		var st := buckets[key] as SurfaceTool
		st.index()
		var mesh := st.commit()
		mesh.surface_set_material(0, mats[parts[1]])
		var instance := MeshInstance3D.new()
		instance.name = parts[1]
		instance.mesh = mesh
		if parts[1] in ["lamp", "orange_glow", "orange", "trim", "crate_edge"]:
			instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		region.add_child(instance)


func collider(parent: Node3D, size: Vector3, at: Vector3, name := "Collider", rot := Vector3.ZERO) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = name
	var shape := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = size
	shape.shape = box_shape
	body.add_child(shape)
	body.position = at
	body.rotation = rot
	parent.add_child(body)
	return body


func _record(parent: Node3D, size: Vector3, at: Vector3, rot: Vector3, mat_key: String, collide: bool) -> Transform3D:
	# World transform for the preview dump (nodes are not in a tree yet).
	var xf := Transform3D(Basis.from_euler(rot), at)
	var node: Node = parent
	while node and node is Node3D:
		xf = (node as Node3D).transform * xf
		node = node.get_parent()
	var o := xf.origin
	var b := xf.basis
	dump.append({"c": [o.x, o.y, o.z], "s": [size.x, size.y, size.z],
		"b": [b.x.x, b.x.y, b.x.z, b.y.x, b.y.y, b.y.z, b.z.x, b.z.y, b.z.z], "m": mat_key, "col": collide})
	return xf


func _own(node: Node, owner: Node) -> void:
	for child in node.get_children():
		child.owner = owner
		_own(child, owner)


# --- environment ------------------------------------------------------------

func _environment() -> void:
	var world := WorldEnvironment.new()
	world.name = "WorldEnvironment"
	var env := Environment.new()
	var sky := Sky.new()
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = load(SKY_SHADER)
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#a7abc2")
	env.ambient_light_energy = 0.42
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.05
	world.environment = env
	scene.add_child(world)

	var sun := DirectionalLight3D.new()
	sun.name = "StarLight"
	sun.light_color = Color("#c9d4ff")
	sun.light_energy = 0.75
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 60.0
	sun.rotation = Vector3(deg_to_rad(-58.0), deg_to_rad(-35.0), 0.0)
	scene.add_child(sun)


func _omni(parent: Node3D, at: Vector3, energy: float, reach: float, color := Color("#f1ede6"),
		shadow := false) -> void:
	var light := OmniLight3D.new()
	light.position = at
	light.light_color = color
	light.light_energy = energy
	light.omni_range = reach
	light.omni_attenuation = 1.3
	light.shadow_enabled = shadow
	parent.add_child(light)


# --- railings ---------------------------------------------------------------

# Straight railing on a deck at height y from a to b (XZ), orange top rail.
func railing(parent: Node3D, a: Vector2, b: Vector2, y: float, solid := true) -> void:
	var along := b - a
	var length := along.length()
	var mid := (a + b) * 0.5
	var yaw := -along.angle()  # local X follows the rail
	var rail := _group(parent, "Rail")
	rail.position = Vector3(mid.x, y, mid.y)
	rail.rotation.y = yaw
	box(rail, Vector3(length + 0.08, 0.08, 0.08), Vector3(0, RAIL_HEIGHT, 0), "orange", false)
	box(rail, Vector3(length, 0.05, 0.05), Vector3(0, RAIL_HEIGHT * 0.5, 0), "trim", false)
	var posts := maxi(1, int(ceil(length / 1.5)))
	for i in range(posts + 1):
		var x := -length * 0.5 + length * float(i) / posts
		box(rail, Vector3(0.07, RAIL_HEIGHT, 0.07), Vector3(x, RAIL_HEIGHT * 0.5, 0), "trim", false)
	if solid:
		collider(rail, Vector3(length + 0.08, RAIL_HEIGHT, 0.1), Vector3(0, RAIL_HEIGHT * 0.5, 0), "RailCollider")


# --- crates -----------------------------------------------------------------

# Static cover crate: dark body with a lighter belt and lid frame.
func crate(cover: Node3D, size: Vector3, local_at: Vector3, angle: float) -> void:
	var at := Basis(Vector3.UP, angle) * local_at
	var body := box(cover, size, at, "crate", true, "Crate", Vector3(0, angle, 0))
	var belt := Vector3(size.x + 0.04, minf(0.12, size.y * 0.15), size.z + 0.04)
	box(body, belt, Vector3(0, 0, 0), "crate_edge", false)
	box(body, Vector3(size.x + 0.02, 0.05, size.z + 0.02), Vector3(0, size.y * 0.5 - 0.025, 0), "crate_edge", false)
	box(body, Vector3(size.x + 0.02, 0.05, size.z + 0.02), Vector3(0, -size.y * 0.5 + 0.025, 0), "crate_edge", false)


# --- hall -------------------------------------------------------------------

func _hall(geo: Node3D, cover: Node3D, glass: Node3D, lights: Node3D) -> void:
	var hall := _group(geo, "Hall")
	var o := HALL + WALL
	# floor with a darker inner square and an orange octagon marking
	block(hall, Vector3(-o, -SLAB, -o), Vector3(o, 0, o), "floor", true, "Floor")
	box(hall, Vector3(7.6, 0.01, 7.6), Vector3(0, 0.005, 0), "floor_dark", false)
	for i in range(8):
		var a := i * TAU / 8.0 + TAU / 16.0
		var r := 3.55
		var seg := 2.0 * r * tan(PI / 8.0)
		box(hall, Vector3(seg + 0.12, 0.012, 0.12), Vector3(cos(a) * r, 0.008, -sin(a) * r), "orange", false,
			"Marking", Vector3(0, a + PI * 0.5, 0))

	# balcony ring
	var y0 := DECK - SLAB
	block(hall, Vector3(-HALL, y0, BALCONY_EDGE), Vector3(HALL, DECK, HALL), "hull", true, "BalconyS")
	block(hall, Vector3(-HALL, y0, -HALL), Vector3(HALL, DECK, -BALCONY_EDGE), "hull", true, "BalconyN")
	block(hall, Vector3(BALCONY_EDGE, y0, -BALCONY_EDGE), Vector3(HALL, DECK, BALCONY_EDGE), "hull", true, "BalconyE")
	block(hall, Vector3(-HALL, y0, -BALCONY_EDGE), Vector3(-BALCONY_EDGE, DECK, BALCONY_EDGE), "hull", true, "BalconyW")
	# balcony fascia (orange band on the hall-facing edge)
	for side in range(4):
		var f := _group(hall, "Fascia%d" % side)
		f.rotation.y = side * PI * 0.5
		box(f, Vector3(0.06, 0.16, BALCONY_EDGE * 2.0), Vector3(BALCONY_EDGE - 0.03, y0 + 0.12, 0), "orange", false)
	var e := BALCONY_EDGE
	railing(hall, Vector2(-e, e), Vector2(e, e), DECK)
	railing(hall, Vector2(-e, -e), Vector2(e, -e), DECK)
	railing(hall, Vector2(e, -e), Vector2(e, e), DECK)
	railing(hall, Vector2(-e, -e), Vector2(-e, e), DECK)

	# pillars under the balcony edge (orange belt at chest height)
	var pillar_spots := [Vector2(5.8, 5.8), Vector2(5.8, 2.4), Vector2(2.4, 5.8)]
	for q in range(4):
		var basis := Basis(Vector3.UP, q * PI * 0.5)
		for spot: Vector2 in pillar_spots:
			var p := basis * Vector3(spot.x, 0, spot.y)
			box(hall, Vector3(0.62, y0, 0.62), Vector3(p.x, y0 * 0.5, p.z), "hull_dark", true, "Pillar")
			box(hall, Vector3(0.66, 0.5, 0.66), Vector3(p.x, 1.25, p.z), "orange", false)
			box(hall, Vector3(0.8, 0.18, 0.8), Vector3(p.x, y0 - 0.09, p.z), "hull", false)

	# outer walls: corner segments of the hall between the wing openings
	for q in range(4):
		var w := _group(hall, "Walls%d" % q)
		w.rotation.y = q * PI * 0.5
		for sz: float in [-1.0, 1.0]:
			# wall at x = HALL..HALL+WALL, z from WING_HALF to HALL+WALL (sign sz)
			var z0 := WING_HALF * sz
			var z1 := (HALL + WALL) * sz
			var win0 := 4.55 * sz
			var win1 := 7.55 * sz
			block(w, Vector3(HALL, 0, z0), Vector3(o, 4.4, z1), "hull", true, "Wall")
			block(w, Vector3(HALL, 7.2, z0), Vector3(o, HALL_TOP, z1), "hull", true, "Wall")
			block(w, Vector3(HALL, 4.4, z0), Vector3(o, 7.2, win0), "hull", true, "Wall")
			block(w, Vector3(HALL, 4.4, win1), Vector3(o, 7.2, z1), "hull", true, "Wall")
			collider(w, Vector3(0.1, 2.8, 3.0), Vector3(HALL + 0.2, 5.8, (4.55 + 7.55) * 0.5 * sz), "Glass")
			# window frame and wall belts, inner face
			block(w, Vector3(HALL - 0.06, 4.3, win0), Vector3(HALL, 4.4, win1), "trim", false)
			block(w, Vector3(HALL - 0.06, 7.2, win0), Vector3(HALL, 7.3, win1), "trim", false)
			block(w, Vector3(HALL - 0.04, 0.0, z0), Vector3(HALL, 0.18, z1), "trim", false)
			block(w, Vector3(HALL - 0.04, 0.95, z0), Vector3(HALL, 1.45, z1), "orange", false)
			block(w, Vector3(HALL - 0.04, DECK + 0.6, z0), Vector3(HALL, DECK + 0.75, z1), "orange", false)
		# lintel above the wing opening, up to the hall roof
		block(w, Vector3(HALL, WING_TOP, -WING_HALF), Vector3(o, HALL_TOP, WING_HALF), "hull", true, "Lintel")
		# corner column on the balcony (tall support like the reference arches)
		box(w, Vector3(0.9, HALL_TOP - DECK, 0.9), Vector3(HALL - 0.45, (HALL_TOP + DECK) * 0.5, HALL - 0.45),
			"hull_dark", true, "CornerColumn")
		box(w, Vector3(0.94, 0.4, 0.94), Vector3(HALL - 0.45, DECK + 1.2, HALL - 0.45), "orange", false)

	# roof with a skylight and two crossing beams
	var r0 := HALL_TOP
	var r1 := HALL_TOP + SLAB
	var hole := 3.0
	block(hall, Vector3(-o, r0, hole), Vector3(o, r1, o), "hull", true, "Roof")
	block(hall, Vector3(-o, r0, -o), Vector3(o, r1, -hole), "hull", true, "Roof")
	block(hall, Vector3(hole, r0, -hole), Vector3(o, r1, hole), "hull", true, "Roof")
	block(hall, Vector3(-o, r0, -hole), Vector3(-hole, r1, hole), "hull", true, "Roof")
	box(hall, Vector3(0.35, 0.5, hole * 2.0), Vector3(0, r0 - 0.1, 0), "hull_dark", false, "Beam")
	box(hall, Vector3(hole * 2.0, 0.5, 0.35), Vector3(0, r0 - 0.1, 0), "hull_dark", false, "Beam")
	box(hall, Vector3(hole * 2.0 + 0.3, 0.4, 0.3), Vector3(0, r0 - 0.05, hole), "trim", false)
	box(hall, Vector3(hole * 2.0 + 0.3, 0.4, 0.3), Vector3(0, r0 - 0.05, -hole), "trim", false)
	box(hall, Vector3(0.3, 0.4, hole * 2.0), Vector3(hole, r0 - 0.05, 0), "trim", false)
	box(hall, Vector3(0.3, 0.4, hole * 2.0), Vector3(-hole, r0 - 0.05, 0), "trim", false)
	collider(glass, Vector3(hole * 2.0, 0.1, hole * 2.0), Vector3(0, r1 - 0.05, 0), "Skylight")

	# lamps: panels under the balcony and on the roof ring
	for q in range(4):
		var basis := Basis(Vector3.UP, q * PI * 0.5)
		var p := basis * Vector3(6.75, y0 - 0.02, 6.75)
		box(hall, Vector3(1.3, 0.05, 0.35), p, "lamp", false, "Lamp", Vector3(0, q * PI * 0.5, 0))
		_omni(lights, Vector3(p.x, y0 - 0.35, p.z), 1.1, 6.5)
		var top := basis * Vector3(5.0, r0 - 0.03, 0)
		box(hall, Vector3(0.4, 0.05, 2.2), top, "lamp", false, "Lamp", Vector3(0, q * PI * 0.5, 0))
	_omni(lights, Vector3(0, 6.8, 0), 3.2, 17.0, Color("#f3efe8"))
	_omni(lights, Vector3(0, 3.0, 0), 0.9, 9.0, Color("#ffd9bf"))

	# central crate stack and low cover around the hall
	for sx: float in [-0.52, 0.52]:
		for sz: float in [-0.52, 0.52]:
			crate(cover, Vector3(1.0, 1.0, 1.0), Vector3(sx, 0.5, sz), 0.0)
	crate(cover, Vector3(1.0, 1.0, 1.0), Vector3(-0.52, 1.5, 0.0), 0.0)
	crate(cover, Vector3(1.0, 1.0, 1.0), Vector3(0.52, 1.5, 0.0), 0.0)
	for q in range(4):
		var a := q * PI * 0.5
		crate(cover, Vector3(1.7, 0.95, 0.8), Vector3(0.0, 0.475, 3.9), a)          # crouch cover
		crate(cover, Vector3(1.3, 1.25, 1.1), Vector3(6.75, 0.625, 4.9), a)         # alcove under balcony
		crate(cover, Vector3(1.0, 1.0, 1.0), Vector3(6.4, DECK + 0.5, 6.2), a)      # balcony corner


# --- wing -------------------------------------------------------------------

func _wing(w: Node3D, cover: Node3D, glass: Node3D, lights: Node3D, angle: float) -> void:
	var x0 := HALL
	var x1 := WING_END
	var xo := WING_END + WALL
	var h := WING_HALF
	var ho := WING_HALF + WALL
	var y0 := DECK - SLAB
	# floor, deck slab with a stairwell, roof
	block(w, Vector3(x0 + WALL, -SLAB, -ho), Vector3(xo, 0, ho), "floor", true, "Floor")
	block(w, Vector3(x0, 0.0, -1.4), Vector3(x1, 0.01, -1.3), "orange", false)
	block(w, Vector3(x0, 0.0, 1.3), Vector3(x1, 0.01, 1.4), "orange", false)
	block(w, Vector3(STAIR_TOP_X, y0, -h), Vector3(x1, DECK, h), "hull", true, "Deck")
	block(w, Vector3(x0, y0, STAIR_HALF), Vector3(STAIR_TOP_X, DECK, h), "hull", true, "Deck")
	block(w, Vector3(x0, y0, -h), Vector3(STAIR_TOP_X, DECK, -STAIR_HALF), "hull", true, "Deck")
	block(w, Vector3(x0, WING_TOP, -ho), Vector3(xo, WING_TOP + SLAB, ho), "hull", true, "Roof")
	# side walls with an upper window band
	for sz: float in [-1.0, 1.0]:
		var zi := h * sz
		var zo := ho * sz
		block(w, Vector3(x0, 0, zi), Vector3(xo, 4.3, zo), "hull", true, "SideWall")
		block(w, Vector3(x0, 5.8, zi), Vector3(xo, WING_TOP, zo), "hull", true, "SideWall")
		block(w, Vector3(x0, 4.3, zi), Vector3(10.5, 5.8, zo), "hull", true, "SideWall")
		block(w, Vector3(16.5, 4.3, zi), Vector3(xo, 5.8, zo), "hull", true, "SideWall")
		collider(w, Vector3(6.0, 1.5, 0.1), Vector3(13.5, 5.05, (h + 0.2) * sz), "Glass")
		var face := zi - 0.04 * sz
		block(w, Vector3(x0, 0.0, face), Vector3(x1, 0.18, zi), "trim", false)
		block(w, Vector3(x0 + 1.0, 0.95, face), Vector3(x1, 1.45, zi), "orange", false)
		block(w, Vector3(x0, DECK, face), Vector3(x1, DECK + 0.18, zi), "trim", false)
		block(w, Vector3(10.5, 4.2, face), Vector3(16.5, 4.3, zi), "trim", false)
		# wall ribs between ground and deck
		for rx: float in [10.0, 13.8, 17.4]:
			block(w, Vector3(rx - 0.25, 0, zi - 0.3 * sz), Vector3(rx + 0.25, y0, zi), "hull_dark", true, "Rib")
		for rx: float in [10.3, 16.7]:
			block(w, Vector3(rx - 0.2, DECK, zi - 0.25 * sz), Vector3(rx + 0.2, WING_TOP, zi), "hull_dark", true, "Rib")
	# end wall: sealed airlock door below, glowing hatch above
	block(w, Vector3(x1, 0, -ho), Vector3(xo, WING_TOP, ho), "hull", true, "EndWall")
	block(w, Vector3(x1 - 0.12, 0, -1.7), Vector3(x1, 2.7, 1.7), "trim", true, "DoorFrame")
	block(w, Vector3(x1 - 0.16, 0.1, -1.35), Vector3(x1 - 0.12, 2.5, 1.35), "orange_glow", false, "Door")
	block(w, Vector3(x1 - 0.17, 0.1, -0.03), Vector3(x1 - 0.16, 2.5, 0.03), "trim", false)
	block(w, Vector3(x1 - 0.1, DECK + 0.9, -2.1), Vector3(x1, DECK + 2.6, 2.1), "trim", false)
	block(w, Vector3(x1 - 0.14, DECK + 1.0, -1.95), Vector3(x1 - 0.1, DECK + 2.5, 1.95), "orange_glow", false, "Hatch")
	_omni(lights, Basis(Vector3.UP, angle) * Vector3(x1 - 0.9, 1.6, 0), 0.9, 4.5, Color("#ff8a4a"))
	_omni(lights, Basis(Vector3.UP, angle) * Vector3(x1 - 0.9, DECK + 1.7, 0), 0.7, 4.0, Color("#ff8a4a"))

	# stair: solid steps from the hall edge up to the deck, smooth ramp collider
	var stair := _group(w, "Stair")
	for i in range(STEP_COUNT):
		var sx := x0 + i * STEP_RUN
		var top := (i + 1) * STEP_RISE
		block(stair, Vector3(sx, 0, -STAIR_HALF + 0.05), Vector3(sx + STEP_RUN, top, STAIR_HALF - 0.05),
			"hull" if i % 2 == 0 else "hull_dark", true, "Step")
		block(stair, Vector3(sx, top - 0.02, -STAIR_HALF + 0.05), Vector3(sx + 0.06, top, STAIR_HALF - 0.05), "orange", false)
	# ramp through the step noses: y = rise + (x - x0) * rise / run
	var slope := STEP_RISE / STEP_RUN
	var start := Vector2(x0 - STEP_RUN, 0.0)
	var finish := Vector2(STAIR_TOP_X, DECK)
	var length := (finish - start).length()
	var tilt := atan(slope)
	var n := Vector2(-sin(tilt), cos(tilt))
	var thick := 0.3
	var mid := (start + finish) * 0.5 - n * thick * 0.5
	collider(stair, Vector3(length, thick, STAIR_HALF * 2.0), Vector3(mid.x, mid.y, 0), "Ramp", Vector3(0, 0, tilt))
	# stringers and slanted handrails along both sides
	for sz: float in [-1.0, 1.0]:
		var z := (STAIR_HALF - 0.025) * sz
		var rail_mid := (start + finish) * 0.5 + n * 0.95
		box(stair, Vector3(length, 0.07, 0.07), Vector3(rail_mid.x, rail_mid.y, z), "orange", false, "Handrail",
			Vector3(0, 0, tilt))
		var str_mid := (start + finish) * 0.5 + n * 0.05
		box(stair, Vector3(length, 0.25, 0.06), Vector3(str_mid.x, str_mid.y, z), "trim", false, "Stringer",
			Vector3(0, 0, tilt))
	block(stair, Vector3(STAIR_TOP_X - 0.04, 0.4, -STAIR_HALF), Vector3(STAIR_TOP_X, 0.9, STAIR_HALF), "orange", false)
	# railings round the stairwell on the deck
	railing(w, Vector2(x0, STAIR_HALF + 0.05), Vector2(STAIR_TOP_X, STAIR_HALF + 0.05), DECK)
	railing(w, Vector2(x0, -STAIR_HALF - 0.05), Vector2(STAIR_TOP_X, -STAIR_HALF - 0.05), DECK)
	railing(w, Vector2(x0 - 0.05, -STAIR_HALF), Vector2(x0 - 0.05, STAIR_HALF), DECK)

	# lamps
	for spot: Vector3 in [Vector3(11.2, y0 - 0.02, 2.6), Vector3(11.2, y0 - 0.02, -2.6), Vector3(15.6, y0 - 0.02, 0)]:
		box(w, Vector3(1.4, 0.05, 0.35), spot, "lamp", false, "Lamp")
	box(w, Vector3(2.4, 0.05, 0.4), Vector3(13.0, WING_TOP - 0.03, 0), "lamp", false, "Lamp")
	_omni(lights, Basis(Vector3.UP, angle) * Vector3(13.5, 2.4, 0), 1.5, 8.5)
	_omni(lights, Basis(Vector3.UP, angle) * Vector3(13.5, WING_TOP - 0.5, 0), 1.4, 8.5)

	# cover
	crate(cover, Vector3(1.2, 1.2, 1.2), Vector3(15.4, 0.6, 2.9), angle)
	crate(cover, Vector3(1.0, 1.0, 1.0), Vector3(16.9, 0.5, -3.2), angle)
	crate(cover, Vector3(1.6, 0.9, 0.8), Vector3(14.0, 0.45, -2.6), angle)
	crate(cover, Vector3(0.9, 0.9, 0.9), Vector3(16.6, 1.65, 3.15), angle)
	crate(cover, Vector3(1.0, 1.0, 1.0), Vector3(15.8, DECK + 0.5, 2.6), angle)
	crate(cover, Vector3(1.6, 0.9, 0.8), Vector3(14.2, DECK + 0.45, -2.8), angle)


# --- space outside ----------------------------------------------------------

func _space(space: Node3D) -> void:
	var planet := MeshInstance3D.new()
	planet.name = "Planet"
	var sphere := SphereMesh.new()
	sphere.radius = 55.0
	sphere.height = 110.0
	sphere.radial_segments = 40
	sphere.rings = 20
	sphere.material = mats.planet
	planet.mesh = sphere
	planet.position = Vector3(105, -6, -125)
	planet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	space.add_child(planet)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in range(14):
		var rock := MeshInstance3D.new()
		rock.name = "Asteroid"
		var m := SphereMesh.new()
		m.radius = 1.0
		m.height = 2.0
		m.radial_segments = 6
		m.rings = 3
		m.material = mats.rock
		rock.mesh = m
		var dir := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.15, 0.6), rng.randf_range(-1, 1)).normalized()
		rock.position = dir * rng.randf_range(38.0, 80.0)
		rock.scale = Vector3(rng.randf_range(0.8, 2.6), rng.randf_range(0.6, 1.8), rng.randf_range(0.8, 2.4))
		rock.rotation = Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU)
		rock.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		space.add_child(rock)


# --- spawns, menu camera ----------------------------------------------------

func _spawns(spawns: Node3D) -> void:
	var local := [Vector3(16.2, 0.03, -1.6), Vector3(16.8, DECK + 0.03, -0.8)]
	# slot order: east, west, north, south on the ground, then the same on the deck
	var order := [0, 2, 1, 3]
	var index := 0
	for level in range(2):
		for q: int in order:
			var a := q * PI * 0.5
			var marker := Marker3D.new()
			marker.name = "Spawn%d" % index
			marker.position = Basis(Vector3.UP, a) * local[level]
			marker.rotation.y = a + PI * 0.5
			marker.add_to_group("spawn_points", true)
			spawns.add_child(marker)
			index += 1


func _menu_camera() -> void:
	var cam := Camera3D.new()
	cam.name = "MenuCamera"
	cam.fov = 70.0
	scene.add_child(cam)
	var t := Transform3D.IDENTITY.translated(Vector3(-6.9, 5.1, 7.1))
	cam.transform = t.looking_at(Vector3(1.5, 1.2, -2.5), Vector3.UP)
