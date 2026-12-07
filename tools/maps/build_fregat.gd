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
const VISUALS := "res://game/maps/fregat/fregat_visuals.scn"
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
# Direction from the station to the sun; the directional light shines along -TO_SUN.
const TO_SUN := Vector3(-0.62, 0.30, -0.50)
# Earth below the station, off to the north-east.
const PLANET_DIR := Vector3(0.62, -0.50, -0.60)
const PLANET_DIST := 400.0
const PLANET_R := 300.0

var scene: Node3D
var mats := {}
var buckets := {}
var dump: Array = []


func _initialize() -> void:
	_build.call_deferred()


func _build() -> void:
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
	var visuals := Node3D.new()
	visuals.name = "Visuals"
	await _flush_meshes(visuals)
	_own(visuals, visuals)
	var vpacked := PackedScene.new()
	vpacked.pack(visuals)
	ResourceSaver.save(vpacked, VISUALS, ResourceSaver.FLAG_COMPRESS)
	visuals.free()
	var vinst := (load(VISUALS) as PackedScene).instantiate()
	scene.add_child(vinst)
	vinst.owner = scene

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
	# palette sampled from the reference sheet: warm taupe-grey hull and
	# floor, charcoal crates, saturated orange accents
	mats.hull = _mat(Color("#8b7f89"), 0.9, "hull")
	mats.hull_dark = _mat(Color("#5b5260"), 0.9, "hull")
	mats.floor = _mat(Color("#8c8089"), 0.9, "floor")
	mats.floor_dark = _mat(Color("#6f6570"), 0.9, "floor")
	mats.trim = _mat(Color("#41393f"), 0.8, "metal")
	mats.crate = _mat(Color("#463f49"), 0.9, "crate")
	mats.crate_edge = _mat(Color("#63585b"), 0.8, "metal")
	mats.orange = _mat(Color("#e0652e"), 0.7, "metal", Color("#e05520"), 0.12)
	mats.orange_glow = _mat(Color("#f07a3c"), 0.6, "", Color("#ff6a26"), 0.25)
	mats.lamp = _mat(Color("#fffaf2"), 0.4, "", Color("#fff4e8"), 2.6)
	mats.rock = _mat(Color("#6e6467"), 1.0, "metal")
	var earth := ShaderMaterial.new()
	earth.shader = load("res://game/maps/fregat/planet_earth.gdshader")
	earth.set_shader_parameter("sun_dir", TO_SUN)
	mats.planet = earth
	var atmo := ShaderMaterial.new()
	atmo.shader = load("res://game/maps/fregat/planet_atmosphere.gdshader")
	atmo.set_shader_parameter("sun_dir", TO_SUN)
	atmo.set_shader_parameter("inner", PLANET_R / (PLANET_R * 1.035))
	mats.atmosphere = atmo


const NO_AO := ["orange_glow", "lamp"]
const TEX_SCALE := 0.3  # textures span ~3.3 m


func _mat(color: Color, rough: float, tex: String, emit := Color.BLACK, energy := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic_specular = 0.18
	m.vertex_color_use_as_albedo = true
	# soft, cartoon-friendly shading: wrapped diffuse and a gentle rim
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT_WRAP
	m.rim_enabled = true
	m.rim = 0.08
	m.rim_tint = 0.6
	if tex != "":
		m.albedo_texture = load("res://game/maps/fregat/textures/%s_albedo.png" % tex)
		m.normal_enabled = true
		m.normal_texture = load("res://game/maps/fregat/textures/%s_normal.png" % tex)
		m.normal_scale = 0.3
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE * TEX_SCALE
		m.uv1_triplanar_sharpness = 4.0
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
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
		buckets[key] = {"v": PackedVector3Array(), "n": PackedVector3Array()}
	_chamfer_box(size, xf, buckets[key])


# Low-poly box with chamfered edges (flat shaded); big faces are split into
# ~1 m cells so baked vertex AO has resolution.
func _chamfer_box(size: Vector3, xf: Transform3D, out: Dictionary) -> void:
	var h := size * 0.5
	var smallest := minf(size.x, minf(size.y, size.z))
	var c := 0.0 if smallest < 0.035 else minf(0.15, smallest * 0.32)
	var axes := [Vector3.RIGHT, Vector3.UP, Vector3.BACK]
	for a in range(3):
		var b := (a + 1) % 3
		var d := (a + 2) % 3
		for s: float in [-1.0, 1.0]:
			var ea: Vector3 = axes[a]
			var eb: Vector3 = axes[b]
			var ed: Vector3 = axes[d]
			var base := ea * s * h[a]
			var p00 := base - eb * (h[b] - c) - ed * (h[d] - c)
			var du := eb * 2.0 * (h[b] - c)
			var dv := ed * 2.0 * (h[d] - c)
			_quad(out, xf, p00, du, dv, ea * s)
	if c <= 0.0:
		return
	# edges: between axis a and axis b, running along d
	for a in range(3):
		var b := (a + 1) % 3
		var d := (a + 2) % 3
		var ea: Vector3 = axes[a]
		var eb: Vector3 = axes[b]
		var ed: Vector3 = axes[d]
		for sa: float in [-1.0, 1.0]:
			for sb: float in [-1.0, 1.0]:
				var p1 := ea * sa * h[a] + eb * sb * (h[b] - c) - ed * (h[d] - c)
				var p2 := ea * sa * (h[a] - c) + eb * sb * h[b] - ed * (h[d] - c)
				_quad(out, xf, p1, p2 - p1, ed * 2.0 * (h[d] - c), (ea * sa + eb * sb).normalized(),
					ea * sa, eb * sb)
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				var p1 := Vector3(sx * h.x, sy * (h.y - c), sz * (h.z - c))
				var p2 := Vector3(sx * (h.x - c), sy * h.y, sz * (h.z - c))
				var p3 := Vector3(sx * (h.x - c), sy * (h.y - c), sz * h.z)
				_tri(out, xf, p1, p2, p3, Vector3(sx, sy, sz).normalized(),
					[Vector3(sx, 0, 0), Vector3(0, sy, 0), Vector3(0, 0, sz)])


# n0/n1 (optional) give smooth normals that blend across u: used by the
# rounded edge strips so bevels shade like soft curves.
func _quad(out: Dictionary, xf: Transform3D, p00: Vector3, du: Vector3, dv: Vector3, n: Vector3,
		n0 := Vector3.ZERO, n1 := Vector3.ZERO) -> void:
	var nu := maxi(1, int(ceil(du.length() / 1.4)))
	var nv := maxi(1, int(ceil(dv.length() / 1.4)))
	for i in range(nu):
		for j in range(nv):
			var a := p00 + du * (float(i) / nu) + dv * (float(j) / nv)
			var b := p00 + du * (float(i + 1) / nu) + dv * (float(j) / nv)
			var cc := p00 + du * (float(i + 1) / nu) + dv * (float(j + 1) / nv)
			var d := p00 + du * (float(i) / nu) + dv * (float(j + 1) / nv)
			if n0 == Vector3.ZERO:
				_tri(out, xf, a, b, cc, n)
				_tri(out, xf, a, cc, d, n)
			else:
				var na := n0.lerp(n1, float(i) / nu).normalized()
				var nb := n0.lerp(n1, float(i + 1) / nu).normalized()
				_tri(out, xf, a, b, cc, n, [na, nb, nb])
				_tri(out, xf, a, cc, d, n, [na, nb, na])


func _tri(out: Dictionary, xf: Transform3D, a: Vector3, b: Vector3, c: Vector3, n: Vector3,
		vn: Array = []) -> void:
	var na := n
	var nb := n
	var nc := n
	if vn.size() == 3:
		na = vn[0]
		nb = vn[1]
		nc = vn[2]
	# Godot treats clockwise triangles (seen from the front) as front faces.
	if (b - a).cross(c - a).dot(n) > 0.0:
		var t := b
		b = c
		c = t
		var tn := nb
		nb = nc
		nc = tn
	var verts: PackedVector3Array = out.v
	var norms: PackedVector3Array = out.n
	verts.append(xf * a)
	verts.append(xf * b)
	verts.append(xf * c)
	norms.append((xf.basis * na).normalized())
	norms.append((xf.basis * nb).normalized())
	norms.append((xf.basis * nc).normalized())
	out.v = verts
	out.n = norms


# Extruded profile in the parent's XY plane between z0 and z1. With rise set,
# the top edge of a quad profile follows y += (x - x_left) * rise (a sloped cap).
func prism(parent: Node3D, profile: Array, z0: float, z1: float, mat_key: String, rise := 0.0) -> void:
	var pts: Array = []
	for i in range(profile.size()):
		var q: Vector2 = profile[i]
		pts.append(q)
	if rise != 0.0:
		# raise the two top corners along the slope from the left end
		var left: float = (pts[0] as Vector2).x
		pts[2] = Vector2(pts[2].x, pts[3].y + (pts[2].x - left) * rise)
	var xf := _world_xf(parent)
	var key := "%s/%s" % [_region(xf * Vector3((pts[0].x + pts[1].x) * 0.5, 0, (z0 + z1) * 0.5)), mat_key]
	if not buckets.has(key):
		buckets[key] = {"v": PackedVector3Array(), "n": PackedVector3Array()}
	var out: Dictionary = buckets[key]
	var count := pts.size()
	for i in range(1, count - 1):
		var a: Vector2 = pts[0]
		var b: Vector2 = pts[i]
		var c: Vector2 = pts[i + 1]
		_tri(out, xf, Vector3(a.x, a.y, z1), Vector3(b.x, b.y, z1), Vector3(c.x, c.y, z1), Vector3.BACK)
		_tri(out, xf, Vector3(a.x, a.y, z0), Vector3(b.x, b.y, z0), Vector3(c.x, c.y, z0), Vector3.FORWARD)
	var centre := Vector2.ZERO
	for q: Vector2 in pts:
		centre += q
	centre /= count
	for i in range(count):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[(i + 1) % count]
		var edge := b - a
		var nrm := Vector3(edge.y, -edge.x, 0).normalized()
		if Vector2(nrm.x, nrm.y).dot((a + b) * 0.5 - centre) < 0.0:
			nrm = -nrm
		_quad(out, xf, Vector3(a.x, a.y, z0), Vector3(edge.x, edge.y, 0), Vector3(0, 0, z1 - z0), nrm)


func _world_xf(node: Node) -> Transform3D:
	var xf := Transform3D.IDENTITY
	while node and node is Node3D:
		xf = (node as Node3D).transform * xf
		node = node.get_parent()
	return xf


func _flush_meshes(parent: Node3D) -> void:
	var keys := buckets.keys()
	keys.sort()
	# occluder for the AO bake: every opaque triangle
	var faces := PackedVector3Array()
	for key: String in keys:
		if key.split("/")[1] in NO_AO:
			continue
		faces.append_array(buckets[key].v)
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	shape.backface_collision = true
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	root.add_child(body)
	await physics_frame
	await physics_frame
	var space := root.get_world_3d().direct_space_state
	var dirs := _hemisphere(14)
	var cache := {}
	var rays := 0
	var total := 0
	for key: String in keys:
		var parts := key.split("/")
		var verts: PackedVector3Array = buckets[key].v
		var norms: PackedVector3Array = buckets[key].n
		var colors := PackedColorArray()
		colors.resize(verts.size())
		for i in range(verts.size()):
			var ao := 1.0
			if not parts[1] in NO_AO:
				var ck := "%d,%d,%d|%d,%d,%d" % [roundi(verts[i].x * 50), roundi(verts[i].y * 50), roundi(verts[i].z * 50),
					roundi(norms[i].x * 10), roundi(norms[i].y * 10), roundi(norms[i].z * 10)]
				if cache.has(ck):
					ao = cache[ck]
				else:
					ao = _ao(space, verts[i], norms[i], dirs)
					cache[ck] = ao
					rays += dirs.size()
			colors[i] = Color(ao, ao, ao)
		total += verts.size()
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = norms
		arrays[Mesh.ARRAY_COLOR] = colors
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, mats[parts[1]])
		var region := parent.get_node_or_null(parts[0]) as Node3D
		if region == null:
			region = _group(parent, parts[0])
		var instance := MeshInstance3D.new()
		instance.name = parts[1]
		instance.mesh = mesh
		if parts[1] in ["lamp", "orange_glow", "orange", "trim", "crate_edge"]:
			instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		region.add_child(instance)
	body.queue_free()
	print("fregat: %d vertices, %d AO rays" % [total, rays])


func _hemisphere(count: int) -> Array:
	# cosine-weighted directions around +Z (golden spiral)
	var out := []
	for i in range(count):
		var u := (i + 0.5) / count
		var r := sqrt(u)
		var phi := i * 2.39996
		out.append(Vector3(r * cos(phi), r * sin(phi), sqrt(1.0 - u)))
	return out


func _ao(space: PhysicsDirectSpaceState3D, p: Vector3, n: Vector3, dirs: Array) -> float:
	var t := n.cross(Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT).normalized()
	var bt := n.cross(t)
	var origin := p + n * 0.02
	var occ := 0.0
	const REACH := 2.2
	var q := PhysicsRayQueryParameters3D.new()
	for d: Vector3 in dirs:
		var dir := t * d.x + bt * d.y + n * d.z
		q.from = origin
		q.to = origin + dir * REACH
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			var f := 1.0 - origin.distance_to(hit.position) / REACH
			occ += f * 0.6 + 0.4
	occ /= dirs.size()
	return clampf(1.0 - occ * 0.55, 0.5, 1.0)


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
		if child.scene_file_path == "":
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
	env.ambient_light_color = Color("#9c97ab")
	env.ambient_light_energy = 0.36
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.74
	env.tonemap_white = 6.0
	env.glow_enabled = true
	env.glow_intensity = 0.6
	env.glow_bloom = 0.09
	env.glow_hdr_threshold = 1.0
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.95
	env.adjustment_contrast = 1.02
	world.environment = env
	scene.add_child(world)

	var sun := DirectionalLight3D.new()
	sun.name = "StarLight"
	sun.light_color = Color("#fff0e4")
	sun.light_energy = 0.7
	sun.shadow_blur = 2.5
	sun.shadow_opacity = 0.75
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 60.0
	sun.basis = Basis.looking_at(-TO_SUN.normalized(), Vector3.UP)
	scene.add_child(sun)


func _omni(parent: Node3D, at: Vector3, energy: float, reach: float, color := Color("#f6eeee"),
		shadow := false) -> void:
	var light := OmniLight3D.new()
	light.position = at
	light.light_color = color
	light.light_energy = energy * 1.0
	light.omni_range = reach * 1.2
	light.omni_attenuation = 1.0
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
			# angled knee braces from the pillar head to the slab (outward, both axes)
			var out_dir := Vector3(signf(p.x), 0, 0) if absf(p.x) > absf(p.z) else Vector3(0, 0, signf(p.z))
			var brace_at := p + out_dir * 0.55 + Vector3(0, y0 - 0.45, 0)
			var yaw := atan2(-out_dir.z, out_dir.x)
			var brace := _group(hall, "Brace")
			brace.position = brace_at
			brace.rotation = Vector3(0, yaw, 0)
			box(brace, Vector3(1.1, 0.22, 0.4), Vector3.ZERO, "hull_dark", false, "", Vector3(0, 0, deg_to_rad(42.0)))

	# outer walls: corner segments of the hall between the wing openings
	for q in range(4):
		var w := _group(hall, "Walls%d" % q)
		w.rotation.y = q * PI * 0.5
		for sz: float in [-1.0, 1.0]:
			# wall at x = HALL..HALL+WALL, z from WING_HALF to HALL+WALL (sign sz)
			var z0 := WING_HALF * sz
			var z1 := (HALL + WALL) * sz
			var win0 := 4.45 * sz
			var win1 := 7.65 * sz
			block(w, Vector3(HALL, 0, z0), Vector3(o, 4.0, z1), "hull", true, "Wall")
			block(w, Vector3(HALL, 7.6, z0), Vector3(o, HALL_TOP, z1), "hull", true, "Wall")
			block(w, Vector3(HALL, 4.0, z0), Vector3(o, 7.6, win0), "hull", true, "Wall")
			block(w, Vector3(HALL, 4.0, win1), Vector3(o, 7.6, z1), "hull", true, "Wall")
			collider(w, Vector3(0.1, 3.6, 3.2), Vector3(HALL + 0.2, 5.8, (4.45 + 7.65) * 0.5 * sz), "Glass")
			# window mullion
			block(w, Vector3(HALL + 0.1, 4.0, 6.0 * sz - 0.06), Vector3(HALL + 0.3, 7.6, 6.0 * sz + 0.06), "trim", false)
			# window frame and wall belts, inner face
			block(w, Vector3(HALL - 0.08, 3.9, win0), Vector3(HALL, 4.0, win1), "trim", false)
			block(w, Vector3(HALL - 0.08, 7.6, win0), Vector3(HALL, 7.7, win1), "trim", false)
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
		_omni(lights, Vector3(p.x, y0 - 0.35, p.z), 1.5, 7.5)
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
		# cheek plate: solid side under the stair line, a bit above the step noses
		var zc := (STAIR_HALF + 0.03) * sz
		prism(stair, [Vector2(x0 - STEP_RUN - 0.05, 0.0), Vector2(STAIR_TOP_X + 0.02, 0.0),
			Vector2(STAIR_TOP_X + 0.02, DECK + 0.12), Vector2(x0 - STEP_RUN - 0.05, 0.12)],
			zc - 0.04, zc + 0.04, "hull_dark", slope)
		for k in range(1, 5):
			var t := k / 5.0
			var px := lerpf(start.x, finish.x, t)
			var py := lerpf(start.y, finish.y, t)
			box(stair, Vector3(0.05, 0.95, 0.05), Vector3(px, py + 0.5, z), "trim", false)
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
	sphere.radius = PLANET_R
	sphere.height = PLANET_R * 2.0
	sphere.radial_segments = 96
	sphere.rings = 48
	sphere.material = mats.planet
	planet.mesh = sphere
	planet.position = PLANET_DIR.normalized() * PLANET_DIST
	planet.rotation = Vector3(0.35, 0.8, 0.2)
	planet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	space.add_child(planet)
	var halo := MeshInstance3D.new()
	halo.name = "Atmosphere"
	var shell := SphereMesh.new()
	shell.radius = PLANET_R * 1.035
	shell.height = PLANET_R * 2.07
	shell.radial_segments = 96
	shell.rings = 48
	shell.material = mats.atmosphere
	halo.mesh = shell
	halo.position = planet.position
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	space.add_child(halo)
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
