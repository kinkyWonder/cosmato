extends SceneTree
# Bakes the "Кафетерий" map into res://game/maps/cafeteria/cafeteria.tscn.
# Run: godot --headless --path . --script res://tools/maps/build_cafeteria.gd
# The scene is regenerated from scratch; edit this file, not the .tscn.
#
# Layout (metres, Y up, -Z is north): one-floor food court under a glass
# dome. The hall is an octagon 60 x 52 m (inner wall faces) with 10 m corner
# cuts. Four gate buildings lead into short tunnels where players spawn:
# C-01 west, C-02 north, C-03 north-east, C-04 south. A coffee bar fills the
# east wall, a food island sits in the centre, round tables with lamps,
# planters, crates, barriers and overturned tables give cover.
# Shares textures and planet/sky shaders with the Fregat map (same style).

const OUT := "res://game/maps/cafeteria/cafeteria.tscn"
const VISUALS := "res://game/maps/cafeteria/cafeteria_visuals.scn"
const SCRIPT_PATH := "res://game/maps/cafeteria/cafeteria.gd"
const SKY_SHADER := "res://game/maps/fregat/space_sky.gdshader"
const TEX_DIR := "res://game/maps/fregat/textures"
const DUMP := "user://cafeteria_boxes.json"

const HX := 30.0           # half width (x) to the inner wall face
const HZ := 26.0           # half depth (z)
const CUT := 10.0          # corner cut along each axis
const WALL_T := 0.6
const WALL_H := 1.3          # low base ring; the glass dome starts on top of it
const SEAL_H := 3.6          # invisible glass collider height around the base
const DOME_H := 18.0
const SLAB := 0.3
const GATE_W := 3.4        # tunnel opening width
const GATE_H := 3.2
const GATE_D := 3.5        # how far a gate building juts into the hall
const TUNNEL := 8.0        # tunnel length outside the wall
const TO_SUN := Vector3(-0.55, 0.42, -0.72)
const PLANET_DIR := Vector3(0.78, 0.10, -0.62)
const PLANET_DIST := 520.0
const PLANET_R := 290.0

var scene: Node3D
var mats := {}
var buckets := {}
var dump: Array = []
var edges: Array = []      # {a, b, len, frame basis, mid}
var blocked: Array = []    # [Vector2 centre, radius] kept clear of tables
var spawn_list: Array = [] # [Vector3 pos, float yaw]
var table_lights := 0
var signs: Node3D
var pools: Array = []   # [Vector3 centre, size] warm light pools on the floor


func _initialize() -> void:
	_build.call_deferred()


func _build() -> void:
	_materials()
	scene = Node3D.new()
	scene.name = "Cafeteria"

	var geometry := _group(scene, "Geometry")
	var cover := _group(scene, "Cover")
	var glass := _group(scene, "Glass")
	var lights := _group(scene, "Lights")
	var space := _group(scene, "Space")
	var spawns := _group(scene, "SpawnPoints")
	signs = _group(scene, "Signs")

	_environment()
	_edges()
	_floor(geometry)
	_walls(geometry, glass, lights)
	_gate(geometry, lights, 4, Vector2(-HX, 0), "C-01")
	_gate(geometry, lights, 6, Vector2(-8, -HZ), "C-02")
	_gate(geometry, lights, 7, _edge_mid(7), "C-03")
	_gate(geometry, lights, 2, Vector2(0, HZ), "C-04")
	_bar(geometry, cover, lights)
	_island(geometry, cover, lights)
	_dome(geometry, glass)
	_props(geometry, cover, lights)
	_tables(geometry, cover, lights)
	_light_pools(geometry)
	_space(space)
	_spawns(spawns)
	_menu_camera()
	_write_script()
	scene.set_script(load(SCRIPT_PATH))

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
	print("cafeteria: saved %s, %d boxes, %d cover" % [OUT, dump.size(), cover.get_child_count()])
	scene.free()
	quit(0)


# --- materials --------------------------------------------------------------

func _materials() -> void:
	# Fregat palette (sampled from its reference) plus the cafeteria extras
	mats.hull = _mat(Color("#8b7f89"), 0.9, "hull")
	mats.hull_dark = _mat(Color("#5b5260"), 0.9, "hull")
	mats.floor = _mat(Color("#857a7f"), 0.9, "floor")
	mats.floor_dark = _mat(Color("#6e6468"), 0.9, "floor")
	mats.trim = _mat(Color("#41393f"), 0.8, "metal")
	mats.crate = _mat(Color("#463f49"), 0.9, "crate")
	mats.crate_edge = _mat(Color("#63585b"), 0.8, "metal")
	mats.orange = _mat(Color("#e0652e"), 0.7, "metal", Color("#e05520"), 0.12)
	mats.orange_glow = _mat(Color("#f07a3c"), 0.6, "", Color("#ff6a26"), 0.6)
	mats.lamp = _mat(Color("#fffaf2"), 0.4, "", Color("#fff4e8"), 2.6)
	mats.lamp_warm = _mat(Color("#ffe2b8"), 0.4, "", Color("#ffc888"), 2.4)
	mats.cushion = _mat(Color("#d9692f"), 0.95, "", Color("#c04a18"), 0.05)
	mats.wood = _mat(Color("#b29a8e"), 0.8, "")
	mats.leaf = _mat(Color("#7d8a45"), 0.9, "")
	mats.leaf_dark = _mat(Color("#5d6b35"), 0.9, "")
	mats.soil = _mat(Color("#3a3236"), 1.0, "crate")
	mats.rib = _mat(Color("#7a6f7b"), 0.8, "hull")
	mats.rock = _mat(Color("#6e6a7a"), 1.0, "metal")
	var g := StandardMaterial3D.new()
	g.albedo_color = Color(0.62, 0.72, 0.95, 0.07)
	g.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	g.cull_mode = BaseMaterial3D.CULL_DISABLED
	g.roughness = 0.15
	g.metallic_specular = 0.6
	g.vertex_color_use_as_albedo = true
	mats.dome_glass = g
	var planet := ShaderMaterial.new()
	planet.shader = load("res://game/maps/fregat/planet_earth.gdshader")
	# lit from behind the usual view so the hall faces its day side
	planet.set_shader_parameter("sun_dir", Vector3(-0.88, 0.35, -0.05))
	# cold blue-violet world like the reference
	planet.set_shader_parameter("ocean_deep", Color(0.16, 0.18, 0.36))
	planet.set_shader_parameter("ocean_shallow", Color(0.30, 0.34, 0.58))
	planet.set_shader_parameter("land_low", Color(0.36, 0.38, 0.60))
	planet.set_shader_parameter("land_high", Color(0.52, 0.53, 0.72))
	planet.set_shader_parameter("ice", Color(0.80, 0.84, 0.96))
	planet.set_shader_parameter("city_color", Color(0, 0, 0))
	planet.set_shader_parameter("sun_strength", 0.8)
	planet.set_shader_parameter("atmo_color", Color(0.55, 0.62, 1.0))
	mats.planet = planet
	var atmo := ShaderMaterial.new()
	atmo.shader = load("res://game/maps/fregat/planet_atmosphere.gdshader")
	atmo.set_shader_parameter("sun_dir", Vector3(-0.88, 0.35, -0.05))
	atmo.set_shader_parameter("tint", Color(0.55, 0.62, 1.0))
	atmo.set_shader_parameter("inner", PLANET_R / (PLANET_R * 1.035))
	mats.atmosphere = atmo


const NO_AO := ["orange_glow", "lamp", "lamp_warm", "dome_glass"]
const NO_SHADOW := ["lamp", "lamp_warm", "orange_glow", "orange", "trim", "crate_edge", "dome_glass", "rib", "leaf", "leaf_dark"]
const TEX_SCALE := 0.3  # textures span ~3.3 m


func _mat(color: Color, rough: float, tex: String, emit := Color.BLACK, energy := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic_specular = 0.18
	m.vertex_color_use_as_albedo = true
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT_WRAP
	m.rim_enabled = true
	m.rim = 0.08
	m.rim_tint = 0.6
	if tex != "":
		m.albedo_texture = load("%s/%s_albedo.png" % [TEX_DIR, tex])
		m.normal_enabled = true
		m.normal_texture = load("%s/%s_normal.png" % [TEX_DIR, tex])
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


func _region(p: Vector3) -> String:
	if p.y > WALL_H + 0.5:
		return "Dome"
	var sector := posmod(int(floor((atan2(p.z, p.x) + PI / 8.0) / (PI / 4.0))), 8)
	var inner := absf(p.x) < 14.0 and absf(p.z) < 12.0
	return "%s%d" % ["In" if inner else "Out", sector]


# --- primitives (shared with build_fregat.gd) -------------------------------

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
		if parts[1] in NO_SHADOW:
			instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		region.add_child(instance)
	body.queue_free()
	print("cafeteria: %d vertices, %d AO rays" % [total, rays])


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


# --- helpers ----------------------------------------------------------------

func _octagon(grow := 0.0) -> Array:
	# inner wall face outline, counter-clockwise seen from above (x right, z down)
	var x := HX + grow
	var z := HZ + grow
	var c := CUT + grow * (2.0 - sqrt(2.0))
	return [Vector2(x, -(z - c)), Vector2(x, z - c), Vector2(x - c, z), Vector2(-(x - c), z),
		Vector2(-x, z - c), Vector2(-x, -(z - c)), Vector2(-(x - c), -z), Vector2(x - c, -z)]


func _inside(p: Vector2, margin: float) -> bool:
	return absf(p.x) <= HX - margin and absf(p.y) <= HZ - margin \
		and absf(p.x) + absf(p.y) <= HX + HZ - CUT - margin * sqrt(2.0)


func _edges() -> void:
	var pts := _octagon()
	for i in range(8):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[(i + 1) % 8]
		var along := (b - a).normalized()
		var mid := (a + b) * 0.5
		var out := Vector2(along.y, -along.x)
		if out.dot(mid) < 0.0:
			out = -out
		var x := Vector3(along.x, 0, along.y)
		var z := Vector3(out.x, 0, out.y)
		if x.cross(Vector3.UP).dot(z) < 0.0:
			x = -x
		edges.append({"a": a, "b": b, "len": a.distance_to(b), "mid": mid,
			"basis": Basis(x, Vector3.UP, z), "out": out})


func _edge_mid(i: int) -> Vector2:
	return edges[i].mid


# Group whose local X runs along edge i, local Z points out of the hall and
# z = 0 is the inner wall face; u is measured from `centre` (world XZ on the edge).
func _edge_frame(parent: Node3D, i: int, centre: Vector2, name: String) -> Node3D:
	var g := _group(parent, name)
	g.transform = Transform3D(edges[i].basis, Vector3(centre.x, 0, centre.y))
	return g


func _edge_u(i: int, p: Vector2) -> float:
	var b: Basis = edges[i].basis
	return (p - (edges[i].mid as Vector2)).dot(Vector2(b.x.x, b.x.z))


func _block_out(c: Vector2, r: float) -> void:
	blocked.append([c, r])


func _is_blocked(p: Vector2, r: float) -> bool:
	for item: Array in blocked:
		if p.distance_to(item[0]) < float(item[1]) + r:
			return true
	return false


# Vertical polygonal cylinder (n sides) from y0 to y1, visual only.
func cyl(parent: Node3D, centre: Vector3, radius: float, y0: float, y1: float, sides: int, mat_key: String) -> void:
	var xf := _world_xf(parent)
	var key := "%s/%s" % [_region(xf * centre), mat_key]
	if not buckets.has(key):
		buckets[key] = {"v": PackedVector3Array(), "n": PackedVector3Array()}
	var out: Dictionary = buckets[key]
	var ring: Array = []
	for k in range(sides):
		var a := TAU * (k + 0.5) / sides
		ring.append(Vector3(cos(a) * radius, 0, sin(a) * radius))
	for k in range(sides):
		var p: Vector3 = ring[k]
		var q: Vector3 = ring[(k + 1) % sides]
		var top := Vector3(0, y1, 0)
		var bot := Vector3(0, y0, 0)
		_tri(out, xf, centre + top, centre + p + top, centre + q + top, Vector3.UP)
		_tri(out, xf, centre + bot, centre + q + bot, centre + p + bot, Vector3.DOWN)
		var n := ((p + q) * 0.5).normalized()
		var na := p.normalized()
		var nb := q.normalized()
		_tri(out, xf, centre + p + bot, centre + q + bot, centre + q + top, n, [na, nb, nb])
		_tri(out, xf, centre + p + bot, centre + q + top, centre + p + top, n, [na, nb, na])


# Box placed between two world points (beams, ribs).
func beam(parent: Node3D, a: Vector3, b: Vector3, thick: float, mat_key: String, up_hint := Vector3.UP) -> void:
	var dir := b - a
	var hint := up_hint
	if absf(dir.normalized().dot(hint)) > 0.98:
		hint = Vector3.RIGHT
	var basis := Basis.looking_at(dir, hint)
	box(parent, Vector3(thick, thick, dir.length()), (a + b) * 0.5, mat_key, false, "", basis.get_euler())


func label(text: String, at: Vector3, yaw: float, height: float, color := Color("#d8d0da")) -> void:
	var l := Label3D.new()
	l.name = "Sign_" + text.replace("»", "arrow")
	l.text = text
	l.font_size = 128
	l.pixel_size = height / 128.0
	l.modulate = color
	l.outline_size = 0
	l.position = at
	l.rotation.y = yaw
	l.double_sided = false
	signs.add_child(l)


# --- floor ------------------------------------------------------------------

func _floor(geo: Node3D) -> void:
	var f := _group(geo, "Floor")
	var tile := 4.0
	var nx := int(ceil((HX + 1.0) / tile))
	var nz := int(ceil((HZ + 1.0) / tile))
	for ix in range(-nx, nx):
		for iz in range(-nz, nz):
			var x0 := ix * tile
			var z0 := iz * tile
			var touches := false
			for cx: float in [x0, x0 + tile]:
				for cz: float in [z0, z0 + tile]:
					if _inside(Vector2(cx, cz), -0.6):
						touches = true
			if not touches:
				continue
			var dark := posmod(ix * 7 + iz * 3, 5) == 0 or (absi(ix) <= 1 and absi(iz) <= 1)
			collider(f, Vector3(tile, SLAB, tile), Vector3(x0 + tile * 0.5, -SLAB * 0.5, z0 + tile * 0.5), "Floor")
			block(f, Vector3(x0 + 0.012, -0.03, z0 + 0.012), Vector3(x0 + tile - 0.012, 0, z0 + tile - 0.012), "floor_dark" if dark else "floor", false)
			block(f, Vector3(x0, -0.06, z0), Vector3(x0 + tile, -0.03, z0 + tile), "hull_dark", false)


# --- perimeter wall ---------------------------------------------------------

func _walls(geo: Node3D, glass: Node3D, lights: Node3D) -> void:
	var gate_edges := {4: _edge_u(4, Vector2(-HX, 0)), 6: _edge_u(6, Vector2(-8, -HZ)), 7: 0.0, 2: _edge_u(2, Vector2(0, HZ))}
	var top := WALL_H + DOME_H + 0.6
	for i in range(8):
		var e: Dictionary = edges[i]
		var w := _edge_frame(geo, i, e.mid, "Wall%d" % i)
		var h: float = e.len * 0.5 + 0.45
		var spans: Array = [[-h, h]]
		# the base ring ends where a gate building sits
		if gate_edges.has(i):
			var gu: float = gate_edges[i]
			spans = [[-h, gu - GATE_W * 0.5], [gu + GATE_W * 0.5, h]]
		for s: Array in spans:
			block(w, Vector3(s[0], 0, 0), Vector3(s[1], WALL_H, WALL_T), "hull_dark", true, "Wall")
			block(w, Vector3(s[0], 0, -0.04), Vector3(s[1], 0.2, 0), "trim", false)
			collider(w, Vector3(s[1] - s[0], SEAL_H - WALL_H, 0.2), Vector3((s[0] + s[1]) * 0.5, (SEAL_H + WALL_H) * 0.5, WALL_T * 0.5), "BaseGlass")
		# vertical ribs on the inner face
		var ribs := int(floor(e.len / 4.0))
		for k in range(ribs + 1):
			var u: float = -e.len * 0.5 + e.len * float(k) / ribs
			if gate_edges.has(i) and absf(u - float(gate_edges[i])) < 4.2:
				continue
			if i == 0 and absf(u) < 10.0:
				continue
			block(w, Vector3(u - 0.22, 0, -0.12), Vector3(u + 0.22, WALL_H, 0), "hull", false, "Rib")
		# dome ring on top of the wall with a warm light strip
		for s2: Array in spans:
			block(w, Vector3(s2[0], WALL_H, -0.2), Vector3(s2[1], WALL_H + 0.4, WALL_T + 0.15), "hull", true, "DomeRing")
			block(w, Vector3(s2[0] + 0.3, WALL_H + 0.1, -0.24), Vector3(s2[1] - 0.3, WALL_H + 0.24, -0.2), "orange_glow", false)
		# invisible glass up to the dome crown keeps the hall sealed
		collider(w, Vector3(e.len + 1.0, top - SEAL_H, 0.2), Vector3(0, (top + SEAL_H) * 0.5, WALL_T + 0.3), "DomeGlass")
	collider(glass, Vector3(HX * 2.0 + 4.0, 0.2, HZ * 2.0 + 4.0), Vector3(0, top, 0), "DomeCrown")


# --- gates ------------------------------------------------------------------

func _gate(geo: Node3D, lights: Node3D, i: int, centre: Vector2, name: String) -> void:
	var g := _edge_frame(geo, i, centre, "Gate_" + name)
	var hw := GATE_W * 0.5
	var ow := 3.6   # half width of the gate building
	var d := GATE_D
	# angular portal: two pillars with cut tops and a lintel
	prism(g, [Vector2(-ow, 0), Vector2(-hw, 0), Vector2(-hw, 5.4), Vector2(-ow + 1.1, 5.4), Vector2(-ow, 4.3)], -d, 0.0, "hull")
	prism(g, [Vector2(hw, 0), Vector2(ow, 0), Vector2(ow, 4.3), Vector2(ow - 1.1, 5.4), Vector2(hw, 5.4)], -d, 0.0, "hull")
	prism(g, [Vector2(-hw, GATE_H), Vector2(hw, GATE_H), Vector2(hw, 5.4), Vector2(-hw, 5.4)], -d, 0.0, "hull")
	# darker recessed band around the opening and a base plinth
	block(g, Vector3(-ow - 0.02, 0, -d - 0.02), Vector3(ow + 0.02, 0.35, 0.0), "hull_dark", false)
	collider(g, Vector3(ow - hw, 5.0, d), Vector3(-(ow + hw) * 0.5, 2.5, -d * 0.5), "Portal")
	collider(g, Vector3(ow - hw, 5.0, d), Vector3((ow + hw) * 0.5, 2.5, -d * 0.5), "Portal")
	collider(g, Vector3(GATE_W, 5.4 - GATE_H, d), Vector3(0, (5.4 + GATE_H) * 0.5, -d * 0.5), "Portal")
	# roof cap and trims on the hall face
	block(g, Vector3(-ow + 1.0, 5.4, -d), Vector3(ow - 1.0, 5.6, 0.3), "hull", false)
	block(g, Vector3(-hw - 0.2, 0, -d - 0.06), Vector3(-hw, GATE_H + 0.2, -d + 0.02), "trim", false)
	block(g, Vector3(hw, 0, -d - 0.06), Vector3(hw + 0.2, GATE_H + 0.2, -d + 0.02), "trim", false)
	block(g, Vector3(-hw - 0.2, GATE_H, -d - 0.06), Vector3(hw + 0.2, GATE_H + 0.2, -d + 0.02), "trim", false)
	block(g, Vector3(-hw + 0.3, GATE_H - 0.1, -d + 0.1), Vector3(hw - 0.3, GATE_H - 0.02, -d + 0.4), "lamp", false, "Lamp")
	# orange arrow plate on the left pillar
	block(g, Vector3(-ow + 0.25, 1.9, -d - 0.05), Vector3(-hw - 0.35, 2.55, -d), "orange_glow", false)
	var yaw := atan2(g.transform.basis.z.x, g.transform.basis.z.z) + PI
	label(name, g.transform * Vector3(0, 4.25, -d - 0.04), yaw, 0.95)
	label("»", g.transform * Vector3(-(ow + hw) * 0.5, 2.2, -d - 0.08), yaw, 0.6, Color("#3a2a26"))
	label(name, g.transform * Vector3(-(ow + hw) * 0.5, 3.45, -d - 0.04), yaw, 0.45)
	# tunnel through the wall to a sealed door
	var t := TUNNEL
	block(g, Vector3(-hw - 0.5, -SLAB, 0), Vector3(hw + 0.5, 0, t + 0.5), "floor_dark", true, "TunnelFloor")
	for s: float in [-1.0, 1.0]:
		block(g, Vector3(s * hw, 0, 0), Vector3(s * (hw + 0.5), GATE_H + 0.4, t + 0.5), "hull_dark", true, "TunnelWall")
		block(g, Vector3(s * (hw - 0.04), 0.9, WALL_T), Vector3(s * hw, 1.05, t), "orange", false)
		block(g, Vector3(s * (hw - 0.04), 0, WALL_T), Vector3(s * hw, 0.16, t), "trim", false)
	block(g, Vector3(-hw - 0.5, GATE_H, 0), Vector3(hw + 0.5, GATE_H + 0.4, t + 0.5), "hull_dark", true, "TunnelRoof")
	block(g, Vector3(-hw, 0, t), Vector3(hw, GATE_H, t + 0.5), "hull", true, "TunnelEnd")
	block(g, Vector3(-1.1, 0.1, t - 0.06), Vector3(1.1, 2.5, t), "orange_glow", false, "Door")
	block(g, Vector3(-0.03, 0.1, t - 0.07), Vector3(0.03, 2.5, t - 0.06), "trim", false)
	block(g, Vector3(-0.25, GATE_H - 0.06, 1.5), Vector3(0.25, GATE_H, t - 1.0), "lamp", false, "Lamp")
	# floor chevrons leading into the hall
	for k in range(3):
		var z := -d - 1.5 - k * 1.3
		for s: float in [-1.0, 1.0]:
			box(g, Vector3(0.9, 0.012, 0.16), Vector3(s * 0.4, 0.007, z), "orange", false, "", Vector3(0, s * 0.6, 0))
	_omni(lights, g.transform * Vector3(0, 2.6, t * 0.5), 1.0, 5.5)
	_omni(lights, g.transform * Vector3(0, 2.4, -d - 1.6), 1.2, 6.0, Color("#ff9a5c"))
	pools.append([g.transform * Vector3(0, 0.014, -d - 1.0), 5.0])
	# spawns inside the tunnel, facing the hall
	var inward := -(g.transform.basis.z)
	var spawn_yaw := atan2(-inward.x, -inward.z)
	spawn_list.append([g.transform * Vector3(-0.7, 0.03, 6.2), spawn_yaw])
	spawn_list.append([g.transform * Vector3(0.7, 0.03, 3.4), spawn_yaw])
	var c3 := g.transform * Vector3(0, 0, -d)
	_block_out(Vector2(c3.x, c3.z), 6.0)


# --- coffee bar (east wall) -------------------------------------------------

func _bar(geo: Node3D, cover: Node3D, lights: Node3D) -> void:
	var b := _edge_frame(geo, 0, edges[0].mid, "CoffeeBar")
	var hw := 9.0
	var d := 6.0
	var top := 5.0
	for s: float in [-1.0, 1.0]:
		block(b, Vector3(s * hw, 0, -d), Vector3(s * (hw + 0.6), top, 0), "hull_dark", true, "BarSide")
		block(b, Vector3(s * hw, 0, -d - 0.05), Vector3(s * (hw + 0.6), top, -d), "trim", false)
	block(b, Vector3(-hw - 0.6, top, -d - 0.6), Vector3(hw + 0.6, top + 0.5, 0), "hull", true, "BarRoof")
	block(b, Vector3(-hw, 3.7, -d - 0.6), Vector3(hw, top, -d + 0.2), "hull_dark", true, "BarFascia")
	block(b, Vector3(-hw + 0.4, 3.55, -d - 0.5), Vector3(hw - 0.4, 3.7, -d - 0.2), "lamp_warm", false, "Lamp")
	block(b, Vector3(-hw, 0, -0.6), Vector3(hw, 3.7, 0), "hull", false, "BackPanel")
	# counter: dark body, orange top with a warm under-glow
	block(b, Vector3(-7.5, 0, -4.6), Vector3(7.5, 1.05, -3.8), "hull_dark", true, "Counter")
	block(b, Vector3(-7.6, 1.05, -4.7), Vector3(7.6, 1.13, -3.7), "orange", false)
	block(b, Vector3(-7.4, 0.12, -4.66), Vector3(7.4, 0.2, -4.6), "lamp_warm", false)
	block(b, Vector3(-7.0, 0, -1.7), Vector3(7.0, 1.0, -0.9), "hull_dark", true, "BackCounter")
	block(b, Vector3(-7.1, 1.0, -1.75), Vector3(7.1, 1.06, -0.85), "wood", false)
	# coffee machines and cups
	for u: float in [-5.0, -1.0, 3.0]:
		block(b, Vector3(u - 0.5, 1.06, -1.6), Vector3(u + 0.5, 1.8, -1.0), "trim", false)
		block(b, Vector3(u - 0.35, 1.5, -1.62), Vector3(u + 0.35, 1.65, -1.58), "orange_glow", false)
	# shelves with jars along the back panel
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for y: float in [1.6, 2.3, 3.0]:
		block(b, Vector3(-7.5, y - 0.05, -0.95), Vector3(7.5, y, -0.6), "wood", false)
		var u := -7.2
		while u < 7.0:
			var w := rng.randf_range(0.15, 0.3)
			var hgt := rng.randf_range(0.18, 0.4)
			var key: String = ["crate_edge", "hull", "orange", "trim", "lamp_warm"][rng.randi() % 5]
			block(b, Vector3(u, y, -0.85), Vector3(u + w, y + hgt, -0.65), key, false)
			u += w + rng.randf_range(0.08, 0.3)
	# stools in front of the counter
	var u2 := -6.6
	while u2 <= 6.7:
		var at := Vector3(u2, 0, -5.4)
		cyl(b, at, 0.05, 0.0, 0.72, 6, "trim")
		cyl(b, at, 0.26, 0.0, 0.04, 8, "trim")
		cyl(b, at, 0.24, 0.72, 0.8, 10, "cushion")
		u2 += 1.65
	# cup sign on the fascia
	var s0 := Vector3(5.6, 4.35, -d - 0.62)
	block(b, s0 + Vector3(-0.32, -0.3, -0.04), s0 + Vector3(0.22, 0.2, 0.0), "lamp_warm", false)
	block(b, s0 + Vector3(0.22, -0.18, -0.04), s0 + Vector3(0.36, 0.08, 0.0), "lamp_warm", false)
	block(b, s0 + Vector3(-0.42, -0.36, -0.04), s0 + Vector3(0.32, -0.3, 0.0), "lamp_warm", false)
	for k in range(3):
		var x := -0.22 + k * 0.17
		block(b, s0 + Vector3(x, 0.28, -0.04), s0 + Vector3(x + 0.05, 0.5, 0.0), "lamp_warm", false)
	# planters on the roof
	for u3: float in [-6.0, 0.0, 6.0]:
		_planter(b, Vector3(u3, top + 0.5, -3.4), 0.0, 4.0, false)
	_omni(lights, b.transform * Vector3(-4.5, 3.2, -3.0), 2.0, 7.5, Color("#ffcf9e"))
	_omni(lights, b.transform * Vector3(4.5, 3.2, -3.0), 2.0, 7.5, Color("#ffcf9e"))
	_omni(lights, b.transform * Vector3(0, 2.6, -7.0), 1.2, 7.0, Color("#ffcf9e"))
	for u4: float in [-5.0, 0.0, 5.0]:
		pools.append([b.transform * Vector3(u4, 0.014, -5.5), 7.0])
	_block_out(Vector2(HX - 6.0, 0), 11.5)


# --- food island ------------------------------------------------------------

func _island(geo: Node3D, cover: Node3D, lights: Node3D) -> void:
	var g := _group(geo, "Island")
	block(g, Vector3(-4.0, 0, -1.2), Vector3(4.0, 1.0, 1.2), "hull_dark", true, "IslandCounter")
	block(g, Vector3(-4.1, 1.0, -1.3), Vector3(4.1, 1.08, 1.3), "orange", false)
	block(g, Vector3(-3.6, 1.08, -0.8), Vector3(3.6, 1.24, 0.8), "trim", false)
	for s: float in [-1.0, 1.0]:
		block(g, Vector3(-3.8, 0.12, s * 1.2), Vector3(3.8, 0.2, s * 1.26), "lamp_warm", false)
	for sx: float in [-3.6, 3.6]:
		for sz: float in [-0.9, 0.9]:
			box(g, Vector3(0.12, 2.2, 0.12), Vector3(sx, 2.3, sz), "trim", false)
	block(g, Vector3(-4.0, 3.4, -1.1), Vector3(4.0, 3.6, 1.1), "hull_dark", false, "Canopy")
	for u: float in [-2.6, 0.0, 2.6]:
		block(g, Vector3(u - 0.9, 3.34, -0.3), Vector3(u + 0.9, 3.4, 0.3), "lamp_warm", false, "Lamp")
	_omni(lights, Vector3(0, 3.0, 0), 2.2, 9.0, Color("#ffd2a8"))
	pools.append([Vector3(0, 0.014, 0), 10.0])
	for s2: float in [-1.0, 1.0]:
		for u2: float in [-2.4, 0.0, 2.4]:
			var at := Vector3(u2, 0, s2 * 2.0)
			cyl(g, at, 0.05, 0.0, 0.72, 6, "trim")
			cyl(g, at, 0.24, 0.72, 0.8, 10, "cushion")
	_block_out(Vector2.ZERO, 6.5)


# --- planters, cover --------------------------------------------------------

func _plant(parent: Node3D, at: Vector3, size: float, seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var leaves := 7
	for k in range(leaves):
		var yaw := TAU * k / leaves + rng.randf_range(-0.3, 0.3)
		var length := size * rng.randf_range(0.8, 1.15)
		var droop := rng.randf_range(0.35, 0.75)
		var dir := Vector3(cos(yaw), 0, -sin(yaw))
		var leaf := _group(parent, "Leaf")
		leaf.position = at + dir * length * 0.4 + Vector3(0, length * 0.25, 0)
		leaf.rotation = Vector3(0, yaw, -droop)
		box(leaf, Vector3(length, 0.04, length * 0.28), Vector3.ZERO, "leaf" if k % 2 == 0 else "leaf_dark", false)
	var up := _group(parent, "Leaf")
	up.position = at + Vector3(0, size * 0.45, 0)
	box(up, Vector3(0.06, size * 0.9, size * 0.25), Vector3.ZERO, "leaf", false, "", Vector3(0, rng.randf() * PI, 0.2))


func _planter(parent: Node3D, at: Vector3, yaw: float, length: float, bench := true, solid := true) -> void:
	var p := _group(parent, "Planter")
	p.position = at
	p.rotation.y = yaw
	block(p, Vector3(-length * 0.5, 0, -0.65), Vector3(length * 0.5, 0.75, 0.65), "hull", solid, "PlanterBox")
	block(p, Vector3(-length * 0.5 + 0.12, 0.75, -0.53), Vector3(length * 0.5 - 0.12, 0.8, 0.53), "soil", false)
	block(p, Vector3(-length * 0.5 - 0.02, 0.6, -0.67), Vector3(length * 0.5 + 0.02, 0.68, 0.67), "crate_edge", false)
	var count := maxi(1, int(round(length / 1.8)))
	for k in range(count):
		var x := -length * 0.5 + length * (k + 0.5) / count
		_plant(p, Vector3(x, 0.8, 0), 1.0 + 0.25 * float(k % 2), int(at.x * 13 + at.z * 7) + k)
	if bench:
		block(p, Vector3(-length * 0.5 + 0.2, 0, 0.65), Vector3(length * 0.5 - 0.2, 0.25, 1.15), "hull_dark", solid, "Bench")
		block(p, Vector3(-length * 0.5 + 0.25, 0.25, 0.68), Vector3(length * 0.5 - 0.25, 0.45, 1.12), "cushion", false)


func _cover_planter(geo: Node3D, cover: Node3D, at: Vector2, yaw: float, length: float) -> void:
	_planter(geo, Vector3(at.x, 0, at.y), yaw, length)
	_block_out(at, length * 0.5 + 1.6)


func overturned_table(cover: Node3D, at: Vector2, yaw: float) -> void:
	var body := box(cover, Vector3(2.2, 0.95, 0.1), Vector3(at.x, 0.5, at.y), "hull", true, "TableCover", Vector3(0, yaw, 0))
	box(body, Vector3(2.24, 0.06, 0.12), Vector3(0, 0.47, 0), "orange", false)
	for sx: float in [-0.9, 0.9]:
		for sy: float in [-0.3, 0.3]:
			box(body, Vector3(0.07, 0.07, 0.75), Vector3(sx, sy, 0.42), "trim", false)
	_block_out(at, 2.0)


func barrier(cover: Node3D, at: Vector2, yaw: float, length := 2.6) -> void:
	var body := box(cover, Vector3(length, 1.05, 0.55), Vector3(at.x, 0.525, at.y), "hull_dark", true, "Barrier", Vector3(0, yaw, 0))
	box(body, Vector3(length + 0.02, 0.1, 0.57), Vector3(0, 0.3, 0), "orange", false)
	box(body, Vector3(length * 0.6, 0.06, 0.02), Vector3(0, -0.2, 0.28), "orange_glow", false)
	_block_out(at, length * 0.5 + 1.2)


func crate_stack(cover: Node3D, at: Vector2, yaw: float, tall := false) -> void:
	var b := Basis(Vector3.UP, yaw)
	crate(cover, Vector3(1.2, 1.2, 1.2), Vector3(at.x, 0.6, at.y) + b * Vector3(-0.65, 0, 0), yaw)
	crate(cover, Vector3(1.0, 1.0, 1.0), Vector3(at.x, 0.5, at.y) + b * Vector3(0.6, 0, 0.1), yaw + 0.15)
	if tall:
		crate(cover, Vector3(1.0, 1.0, 1.0), Vector3(at.x, 1.7, at.y) + b * Vector3(-0.65, 0, 0), yaw + 0.1)
	_block_out(at, 2.3)


func _props(geo: Node3D, cover: Node3D, lights: Node3D) -> void:
	_cover_planter(geo, cover, Vector2(-15, 13), 0.0, 4.6)
	_cover_planter(geo, cover, Vector2(-8, 4), 0.0, 4.2)
	_cover_planter(geo, cover, Vector2(10, 12), PI * 0.5, 4.2)
	_cover_planter(geo, cover, Vector2(-16, -11), 0.5, 4.2)
	_cover_planter(geo, cover, Vector2(11, -14), 0.0, 4.6)
	_cover_planter(geo, cover, Vector2(-9, 19), 0.0, 4.2)
	_cover_planter(geo, cover, Vector2(6, -6), -0.3, 3.6)
	# big planters along the three free diagonal walls
	for e: int in [1, 3, 5]:
		var mid: Vector2 = edges[e].mid
		var out: Vector2 = edges[e].out
		var at := mid - out * 2.2
		var b: Basis = edges[e].basis
		_cover_planter(geo, cover, at, atan2(-b.x.z, b.x.x), 9.0)
	crate_stack(cover, Vector2(5, 7), 0.3, true)
	crate_stack(cover, Vector2(-5, -8), -0.2)
	crate_stack(cover, Vector2(14, 3), 1.2)
	crate_stack(cover, Vector2(-20, 7), 0.0, true)
	crate_stack(cover, Vector2(18, 16), 0.6)
	crate_stack(cover, Vector2(3, -15), 0.1, true)
	crate_stack(cover, Vector2(-13, -2), 1.4)
	crate_stack(cover, Vector2(18, -9), 0.4)
	overturned_table(cover, Vector2(9, -7), 0.35)
	overturned_table(cover, Vector2(-10, 10), -0.5)
	overturned_table(cover, Vector2(-3, 14), 1.2)
	overturned_table(cover, Vector2(16, 8), -0.25)
	overturned_table(cover, Vector2(-19, -4), 1.4)
	overturned_table(cover, Vector2(-1, -21), 0.15)
	barrier(cover, Vector2(-21, 3), PI * 0.5)
	barrier(cover, Vector2(4, 18.5), 0.0)
	barrier(cover, Vector2(-5, -18), 0.0)
	barrier(cover, Vector2(16.5, -14.5), PI * 0.25)
	# dashed floor lanes between the gates and the island
	for lane: Array in [[Vector2(-22, 0), Vector2(-7, 0)], [Vector2(0, 19), Vector2(0, 7)],
			[Vector2(-7, -19), Vector2(-2, -7)], [Vector2(18, -15), Vector2(6, -5)]]:
		var a: Vector2 = lane[0]
		var bb: Vector2 = lane[1]
		var dir := (bb - a).normalized()
		var side := Vector2(-dir.y, dir.x) * 1.6
		var count := int(a.distance_to(bb) / 1.3)
		for k2 in range(int(a.distance_to(bb) / 1.5) + 1):
			_block_out(a + dir * k2 * 1.5, 1.0)  # lanes stay free of tables
		for k in range(count):
			var p := a + dir * (k * 1.3 + 0.4)
			for s: float in [-1.0, 1.0]:
				var q := p + side * s
				box(geo, Vector3(0.65, 0.012, 0.14), Vector3(q.x, 0.007, q.y), "orange", false, "", Vector3(0, -dir.angle(), 0))


# --- tables -----------------------------------------------------------------

func _table(geo: Node3D, cover: Node3D, lights: Node3D, at: Vector2, seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var body := collider(cover, Vector3(1.0, 0.78, 1.0), Vector3(at.x, 0.39, at.y), "Table")
	var c := Vector3(at.x, 0, at.y)
	cyl(geo, c, 0.62, 0.72, 0.78, 12, "wood")
	cyl(geo, c, 0.64, 0.69, 0.72, 12, "trim")
	cyl(geo, c, 0.07, 0.0, 0.69, 6, "trim")
	cyl(geo, c, 0.32, 0.0, 0.04, 10, "trim")
	cyl(geo, c, 0.075, 0.78, 1.0, 8, "lamp_warm")
	cyl(geo, c, 0.09, 1.0, 1.04, 8, "trim")
	var seats := 4 if rng.randf() < 0.75 else 3
	var turn := rng.randf() * TAU
	for k in range(seats):
		var a := turn + TAU * k / 4.0 + rng.randf_range(-0.2, 0.2)
		var r := rng.randf_range(0.8, 1.0)
		var ch := _group(geo, "Chair")
		ch.position = c + Vector3(cos(a) * r, 0, sin(a) * r)
		ch.rotation.y = -a + PI * 0.5 + rng.randf_range(-0.25, 0.25)
		# chair local -Z faces the table... seat, back away from the table
		box(ch, Vector3(0.46, 0.07, 0.44), Vector3(0, 0.46, 0), "cushion", false)
		box(ch, Vector3(0.46, 0.46, 0.07), Vector3(0, 0.74, 0.21), "cushion", false)
		box(ch, Vector3(0.06, 0.43, 0.06), Vector3(0, 0.215, 0), "trim", false)
		box(ch, Vector3(0.34, 0.03, 0.34), Vector3(0, 0.015, 0), "trim", false)
	if table_lights < 8 and seed % 4 == 0:
		_omni(lights, c + Vector3(0, 1.3, 0), 0.7, 3.6, Color("#ffc890"))
		table_lights += 1


func _tables(geo: Node3D, cover: Node3D, lights: Node3D) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var spacing := 3.9
	var count := 0
	var gx := int(HX / spacing)
	var gz := int(HZ / spacing)
	for ix in range(-gx, gx + 1):
		for iz in range(-gz, gz + 1):
			var p := Vector2(ix * spacing + (iz % 2) * spacing * 0.5, iz * spacing)
			p += Vector2(rng.randf_range(-0.6, 0.6), rng.randf_range(-0.6, 0.6))
			if not _inside(p, 2.6) or _is_blocked(p, 1.0):
				continue
			_table(geo, cover, lights, p, ix * 31 + iz * 17 + 400)
			_block_out(p, 0.9)
			pools.append([Vector3(p.x, 0.012, p.y), 2.6])
			count += 1
	print("cafeteria: %d tables" % count)


# --- light pools ------------------------------------------------------------

# Warm additive glow on the floor under lamps: one mesh of textured quads,
# no real lights. (A MultiMesh loses its transforms when baked headless.)
func _light_pools(geo: Node3D) -> void:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	m.albedo_texture = load("res://game/maps/cafeteria/light_pool.png")
	m.albedo_color = Color(1.0, 0.6, 0.32, 0.9)
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var norms := PackedVector3Array()
	for item: Array in pools:
		var c: Vector3 = item[0]
		var h: float = float(item[1]) * 0.5
		var p00 := c + Vector3(-h, 0, -h)
		var p10 := c + Vector3(h, 0, -h)
		var p11 := c + Vector3(h, 0, h)
		var p01 := c + Vector3(-h, 0, h)
		# clockwise from above = front face up
		for v: Vector3 in [p00, p10, p11, p00, p11, p01]:
			verts.append(v)
			norms.append(Vector3.UP)
		for uv: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]:
			uvs.append(uv)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, m)
	var inst := MeshInstance3D.new()
	inst.name = "LightPools"
	inst.mesh = mesh
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	geo.add_child(inst)


# --- dome -------------------------------------------------------------------

func _dome(geo: Node3D, glass: Node3D) -> void:
	var d := _group(geo, "Dome")
	var base := _octagon(WALL_T * 0.5)
	var perim: Array = []
	for i in range(8):
		var a: Vector2 = base[i]
		var b: Vector2 = base[(i + 1) % 8]
		perim.append(a)
		perim.append((a + b) * 0.5)
	var y0 := WALL_H + 0.4
	var rings := 5
	var pts: Array = []  # pts[j][k]
	for j in range(rings + 1):
		var th := PI * 0.5 * j / rings
		var row: Array = []
		for k in range(perim.size()):
			var q: Vector2 = perim[k] * cos(th)
			row.append(Vector3(q.x, y0 + DOME_H * sin(th), q.y))
		pts.append(row)
	var n := perim.size()
	var out_key := "Dome/dome_glass"
	if not buckets.has(out_key):
		buckets[out_key] = {"v": PackedVector3Array(), "n": PackedVector3Array()}
	var out: Dictionary = buckets[out_key]
	var centre := Vector3(0, y0, 0)
	for j in range(rings):
		for k in range(n):
			var a: Vector3 = pts[j][k]
			var b: Vector3 = pts[j][(k + 1) % n]
			var c: Vector3 = pts[j + 1][(k + 1) % n]
			var e: Vector3 = pts[j + 1][k]
			var nrm := ((a + b + c + e) * 0.25 - centre).normalized()
			_tri(out, Transform3D.IDENTITY, a, b, c, nrm)
			if j < rings - 1:
				_tri(out, Transform3D.IDENTITY, a, c, e, nrm)
	# ribs: every meridian, rings 1..4 and the crown hub
	for k in range(n):
		var radial := Vector3((perim[k] as Vector2).x, 0, (perim[k] as Vector2).y).normalized()
		for j in range(rings):
			if j == 0 and k % 2 == 1 and (k - 1) / 2 in [4, 7, 2]:
				continue  # keep the gate tunnels clear
			beam(d, pts[j][k], pts[j + 1][k], 0.5 if k % 2 == 0 else 0.36, "rib", radial)
	for j in range(1, rings):
		for k in range(n):
			beam(d, pts[j][k], pts[j][(k + 1) % n], 0.34, "rib")
	cyl(d, Vector3(0, y0 + DOME_H - 0.3, 0), 1.0, 0.0, 0.5, 8, "rib")


# --- environment ------------------------------------------------------------

func _environment() -> void:
	var world := WorldEnvironment.new()
	world.name = "WorldEnvironment"
	var env := Environment.new()
	var sky := Sky.new()
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = load(SKY_SHADER)
	# no sun disk here: the reference shows only stars, asteroids and the planet
	sky_mat.set_shader_parameter("sun_color", Color(0, 0, 0))
	sky_mat.set_shader_parameter("sun_size_deg", 0.01)
	sky_mat.set_shader_parameter("deep_color", Color(0.07, 0.075, 0.14))
	sky_mat.set_shader_parameter("band_color", Color(0.12, 0.12, 0.21))
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#aaa0aa")
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.95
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

	# cool key light from the open sky through the dome
	var key := DirectionalLight3D.new()
	key.name = "SkyLight"
	key.light_color = Color("#ece0dc")
	key.light_energy = 0.6
	key.shadow_blur = 2.5
	key.shadow_opacity = 0.7
	key.shadow_enabled = true
	key.directional_shadow_max_distance = 70.0
	key.basis = Basis.looking_at(-TO_SUN.normalized(), Vector3.UP)
	scene.add_child(key)


func _omni(parent: Node3D, at: Vector3, energy: float, reach: float, color := Color("#f6eeee"),
		shadow := false) -> void:
	var light := OmniLight3D.new()
	light.position = at
	light.light_color = color
	light.light_energy = energy
	light.omni_range = reach * 1.2
	light.omni_attenuation = 1.0
	light.shadow_enabled = shadow
	parent.add_child(light)


func crate(cover: Node3D, size: Vector3, at: Vector3, angle: float) -> void:
	var body := box(cover, size, at, "crate", true, "Crate", Vector3(0, angle, 0))
	var belt := Vector3(size.x + 0.04, minf(0.12, size.y * 0.15), size.z + 0.04)
	box(body, belt, Vector3(0, 0, 0), "crate_edge", false)
	box(body, Vector3(size.x + 0.02, 0.05, size.z + 0.02), Vector3(0, size.y * 0.5 - 0.025, 0), "crate_edge", false)
	box(body, Vector3(size.x + 0.02, 0.05, size.z + 0.02), Vector3(0, -size.y * 0.5 + 0.025, 0), "crate_edge", false)
	box(body, Vector3(size.x * 0.5, 0.06, 0.02), Vector3(0, size.y * 0.22, size.z * 0.5 + 0.01), "orange_glow", false)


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
	planet.rotation = Vector3(0.2, 1.4, 0.1)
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
	rng.seed = 21
	for i in range(46):
		var rock := MeshInstance3D.new()
		rock.name = "Asteroid"
		var m := SphereMesh.new()
		m.radius = 1.0
		m.height = 2.0
		m.radial_segments = 6
		m.rings = 3
		m.material = mats.rock
		rock.mesh = m
		# most of the field hangs over the north-west, like the reference
		var yaw := rng.randf_range(1.6, 3.6) if i < 34 else rng.randf_range(0.0, TAU)
		var elev := rng.randf_range(0.25, 0.9)
		var dir := Vector3(cos(yaw) * cos(elev), sin(elev), -sin(yaw) * cos(elev))
		rock.position = dir * rng.randf_range(70.0, 170.0)
		var s := rng.randf_range(1.2, 4.5)
		rock.scale = Vector3(s * rng.randf_range(0.8, 1.3), s * rng.randf_range(0.6, 1.0), s * rng.randf_range(0.8, 1.2))
		rock.rotation = Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU)
		rock.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		space.add_child(rock)


# --- spawns, menu camera, map script ----------------------------------------

func _spawns(spawns: Node3D) -> void:
	# gate order C-01, C-02, C-03, C-04; slot 0 and 1 are far apart (west, north)
	var order := [0, 4, 6, 2, 1, 5, 7, 3]
	var index := 0
	var sorted: Array = []
	for o: int in order:
		sorted.append(spawn_list[o])
	spawn_list = sorted
	for item: Array in spawn_list:
		var marker := Marker3D.new()
		marker.name = "Spawn%d" % index
		marker.position = item[0]
		marker.rotation.y = item[1]
		marker.add_to_group("spawn_points", true)
		spawns.add_child(marker)
		index += 1


func _menu_camera() -> void:
	var cam := Camera3D.new()
	cam.name = "MenuCamera"
	cam.fov = 70.0
	cam.far = 2000.0
	scene.add_child(cam)
	var t := Transform3D.IDENTITY.translated(Vector3(-23.0, 4.2, 17.0))
	cam.transform = t.looking_at(Vector3(6.0, 2.4, -8.0), Vector3.UP)


func _write_script() -> void:
	var spawns := ""
	var yaws := ""
	for item: Array in spawn_list:
		var p: Vector3 = item[0]
		spawns += "\tVector3(%.3f, %.3f, %.3f),\n" % [p.x, p.y, p.z]
		yaws += "%.5f, " % float(item[1])
	var src := FileAccess.get_file_as_string("res://tools/maps/cafeteria_script.gd.in")
	src = src.replace("@SPAWNS@", spawns).replace("@YAWS@", yaws.trim_suffix(", "))
	src = src.replace("@HALF_WIDTH@", "%.1f" % (HX + WALL_T + TUNNEL + 0.5)).replace("@HALF_DEPTH@", "%.1f" % (HZ + WALL_T + TUNNEL + 0.5))
	var f := FileAccess.open(SCRIPT_PATH, FileAccess.WRITE)
	f.store_string(src)
	f.close()
