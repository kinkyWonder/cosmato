extends RefCounted

enum Kind { NONE, DYNAMITE, PISTOL, AUTOMATIC, MEDKIT, RIFLE, COMPACT, HELIX, WISP }
enum Phase { EMPTY, DRAW, READY, HOLSTER, DROP, RELOAD, THROW_WINDUP, THROW_LIT, THROW_RECOVER, HEAL }

const Models := preload("res://game/player/models.gd")
const Charge := preload("res://game/arena/arena_charge.gd")
const MAGAZINE := 8
const CHARGES_PER_LIFE := 3
const MEDKITS_PER_LIFE := 3
const MEDKIT_TIME := 5.0
const DRAW_TIME := 0.34
const HOLSTER_TIME := 0.25
const DROP_TIME := 0.23
const RELOAD_TIME := 1.53
const RELOAD_INSERT := 0.99
# The emptied magazine leaves the hand and falls at this point of a reload.
const RELOAD_EJECT := 0.36
const SPARE_MAGAZINES := 1
# Presentation flags for a pistol magazine.
const MAG_LOADED := 1
const MAG_HAD := 2
const FIRE_INTERVAL := 0.23
const AUTOMATIC_INTERVAL := 7.0 / 60.0
const AUTOMATIC_CAMERA_KICK := 0.88
const AUTOMATIC_MAGAZINE := 24
const AUTOMATIC_MUZZLE := Vector3(0, 0.040, -0.472)
const RIFLE_MUZZLE := Vector3(0, 0.024, -0.795)
const RIFLE_MAGAZINE_ANCHOR := Vector3(0, -0.040, -0.090)
const RIFLE_SIGHT_GRIP := Vector3(0, -0.078, -0.225)
const RIFLE_INTERVAL := 1.40
const RIFLE_RELOAD := 3.65
const RIFLE_RELOAD_EJECT := 0.93
const RIFLE_RELOAD_INSERT := 2.12
const COMPACT_INTERVAL := 5.0 / 60.0
const COLLIMATOR_GLASS := Vector3(0, 0.107, -0.132)
const COLLIMATOR_APERTURE := Vector2(0.046, 0.033)
const COMPACT_SCALE := Vector3(0.94, 0.90, 0.72)
const PRIMARY := [Kind.AUTOMATIC, Kind.RIFLE, Kind.HELIX]
const SECONDARY := [Kind.PISTOL, Kind.COMPACT, Kind.WISP]
const DEFAULT_DOTS := 1 << Kind.AUTOMATIC
const DOT_BITS := (1 << Kind.AUTOMATIC) | (1 << Kind.RIFLE) | (1 << Kind.PISTOL) | (1 << Kind.COMPACT) | (1 << Kind.HELIX) | (1 << Kind.WISP)
const DEFAULT_LOADOUT := {"primary": Kind.AUTOMATIC, "secondary": Kind.PISTOL, "impulse_only": false,
	"charge": 0, "optics": DEFAULT_DOTS}
const NAMES := {
	Kind.AUTOMATIC: "Аэро", Kind.RIFLE: "Селар", Kind.HELIX: "Кайро",
	Kind.PISTOL: "Люма", Kind.COMPACT: "Вейла", Kind.WISP: "Нова",
}
const SERIES := {
	Kind.AUTOMATIC: "ОР-01", Kind.RIFLE: "ОР-02", Kind.HELIX: "ОР-03",
	Kind.PISTOL: "ОР-04", Kind.COMPACT: "ОР-05", Kind.WISP: "ОР-06",
}
const ART := {
	Kind.AUTOMATIC: "Comet", Kind.RIFLE: "Orion", Kind.HELIX: "Halo",
	Kind.PISTOL: "Pico", Kind.COMPACT: "Vega", Kind.WISP: "Lyra",
}
const ROLES := {
	Kind.AUTOMATIC: "Универсальная серия", Kind.RIFLE: "Дальний обзор", Kind.HELIX: "Импульсная серия",
	Kind.PISTOL: "Быстрый ответ", Kind.COMPACT: "Плотная серия", Kind.WISP: "Одиночный импульс",
}
const DOT_DELAY := 0.045
const Orbit := preload("res://game/art/orbit.gd")
const THROW_WINDUP_TIME := 0.20
const THROW_LIT_TIME := 0.35
const THROW_RECOVER_TIME := 0.38
const FRONT := Vector3(0, 0.076, -0.176)
const REAR := Vector3(0, 0.076, -0.010)
const MUZZLE := Vector3(0, 0.035, -0.220)
const HIP := Vector3(0.189, -0.227, -0.38)
const SIGHT_DEPTH := 0.37

const EQUIPMENT_ART := {
	Kind.HELIX: "res://assets/drift/helix.glb",
	Kind.WISP: "res://assets/drift/wisp.glb",
	Kind.PISTOL: "res://assets/equipment/Cosmato-Pistol.glb",
	Kind.AUTOMATIC: "res://assets/equipment/Cosmato-Automatic.glb",
	Kind.RIFLE: "res://assets/equipment/Cosmato-Rifle.glb",
	Kind.COMPACT: "res://assets/equipment/Cosmato-Automatic.glb",
}

static var equipment_scenes: Dictionary[int, PackedScene] = {}


static func normalize_loadout(value: Variant) -> Dictionary:
	var source: Dictionary = value if value is Dictionary else {}
	var primary: Variant = source.get("primary", Kind.AUTOMATIC)
	var secondary: Variant = source.get("secondary", Kind.PISTOL)
	var impulse: Variant = source.get("impulse_only", false)
	var effect: Variant = source.get("charge", int(impulse is bool and impulse))
	var charge: int = effect if effect is int and effect >= 0 and effect < Charge.Effect.size() else 0
	var optics: Variant = source.get("optics", DEFAULT_DOTS)
	return {
		"primary": primary if primary is int and primary in PRIMARY else Kind.AUTOMATIC,
		"secondary": secondary if secondary is int and secondary in SECONDARY else Kind.PISTOL,
		"impulse_only": charge == Charge.Effect.PULSE,
		"charge": charge,
		"optics": optics if optics is int and optics >= 0 and (optics & DOT_BITS) == optics else DEFAULT_DOTS,
	}


static func is_firearm(kind: int) -> bool:
	return kind in PRIMARY or kind in SECONDARY


static func usable_prone(kind: int) -> bool:
	return kind in [Kind.PISTOL, Kind.WISP]


static func is_automatic(kind: int) -> bool:
	return kind in [Kind.AUTOMATIC, Kind.COMPACT, Kind.HELIX]


static func is_pulse(kind: int) -> bool:
	return kind == Kind.HELIX or kind == Kind.WISP


static func pulse_tint(kind: int) -> Color:
	match kind:
		Kind.HELIX: return Color("#67ffe2")
		Kind.WISP: return Color("#ff8bd6")
	return Color.TRANSPARENT


static func has_long_grip(kind: int) -> bool:
	return is_automatic(kind) or kind == Kind.RIFLE


static func uses_dot(kind: int, optic := -1) -> bool:
	return is_firearm(kind) and ((kind == Kind.AUTOMATIC) if optic < 0 else optic == 1)


static func optic_for(preset: Dictionary, kind: int) -> int:
	return int(is_firearm(kind) and (int(preset.get("optics", DEFAULT_DOTS)) & (1 << kind)) != 0)


static func has_scope(kind: int, optic := -1) -> bool:
	return kind == Kind.RIFLE and not uses_dot(kind, optic)


static func muzzle(kind: int) -> Vector3:
	match kind:
		Kind.HELIX: return Vector3(0, 0.021, -0.400)
		Kind.WISP: return Vector3(0, 0.014, -0.247)
		Kind.RIFLE:
			return RIFLE_MUZZLE
		Kind.AUTOMATIC:
			return AUTOMATIC_MUZZLE
		Kind.COMPACT:
			return AUTOMATIC_MUZZLE * COMPACT_SCALE
	return MUZZLE


static func magazine_size(kind: int) -> int:
	if kind == Kind.HELIX:
		return 14
	if kind == Kind.WISP:
		return 6
	return AUTOMATIC_MAGAZINE if is_automatic(kind) else MAGAZINE


static func fire_interval(kind: int) -> float:
	match kind:
		Kind.HELIX: return 12.0 / 60.0
		Kind.WISP: return 0.36
		Kind.RIFLE: return RIFLE_INTERVAL
		Kind.AUTOMATIC: return AUTOMATIC_INTERVAL
		Kind.COMPACT: return COMPACT_INTERVAL
	return FIRE_INTERVAL


static func aim_seconds(kind: int, optic := -1) -> float:
	return _base_seconds(kind) + (DOT_DELAY if uses_dot(kind, optic) else 0.0)


static func _base_seconds(kind: int) -> float:
	match kind:
		Kind.HELIX: return 0.20
		Kind.WISP: return 0.11
		Kind.RIFLE: return 0.40
		Kind.AUTOMATIC: return 0.245
		Kind.COMPACT: return 0.18
	return 0.13


static func reload_duration(kind: int) -> float:
	if kind == Kind.HELIX:
		return 1.86
	if kind == Kind.WISP:
		return 1.14
	return RIFLE_RELOAD if kind == Kind.RIFLE else RELOAD_TIME


static func reload_eject(kind: int) -> float:
	return reload_duration(kind) * 0.24 if is_pulse(kind) else (RIFLE_RELOAD_EJECT if kind == Kind.RIFLE else RELOAD_EJECT)


static func reload_insert(kind: int) -> float:
	return reload_duration(kind) * 0.69 if is_pulse(kind) else (RIFLE_RELOAD_INSERT if kind == Kind.RIFLE else RELOAD_INSERT)


static func shot_kick(kind: int) -> float:
	match kind:
		Kind.HELIX: return 0.59
		Kind.WISP: return 0.71
		Kind.RIFLE: return 0.88
		Kind.AUTOMATIC: return AUTOMATIC_CAMERA_KICK
		Kind.COMPACT: return 1.18
	return 0.0


static func dot_at(kind: int) -> Vector3:
	match kind:
		Kind.RIFLE: return Vector3(0, 0.097, -0.058)
		Kind.PISTOL: return Vector3(0, 0.108, -0.07)
		Kind.HELIX: return Vector3(0, 0.114, -0.109)
		Kind.COMPACT: return Vector3(0, 0.099, -0.078)
		Kind.WISP: return Vector3(0, 0.096, -0.072)
	return COLLIMATOR_GLASS


static func muzzle_grip(kind: int, aimed: bool, side: float, optic := -1) -> Vector3:
	if aimed:
		if uses_dot(kind, optic):
			return Vector3(0, 0, -0.258) - dot_at(kind)
		match kind:
			Kind.HELIX: return Vector3(0, -0.095, -0.29)
			Kind.WISP: return Vector3(0, -0.077, -0.27)
			Kind.RIFLE: return RIFLE_SIGHT_GRIP
			Kind.AUTOMATIC: return Vector3(0, -REAR.y, -0.31)
			Kind.PISTOL: return Vector3(0, -REAR.y, -0.275)
		return Vector3(0, -REAR.y, -SIGHT_DEPTH)
	var position := HIP
	position.x *= side
	return position


static func build(kind: int, optic := -1) -> Node3D:
	var item := _build_base(kind)
	if not is_firearm(kind):
		return item
	Orbit.finish(item, true)
	var trim := Orbit.mount(item, ART[kind], 0.22)
	if kind == Kind.PISTOL and item.has_node("Slide"):
		var parent := item.get_node("Slide") as Node3D
		item.remove_child(trim)
		parent.add_child(trim)
		trim.transform = parent.transform.affine_inverse()
	if uses_dot(kind, optic):
		var scope := item.get_node_or_null("Scope") as Node3D
		if scope:
			scope.hide()
		_add_collimator(item, kind)
	return item


static func _build_base(kind: int) -> Node3D:
	if kind == Kind.MEDKIT:
		return _build_medkit()
	if kind == Kind.DYNAMITE:
		var grip := Node3D.new()
		var bundle := Charge.build_bundle()
		bundle.name = "Bundle"
		bundle.scale = Vector3.ONE * 0.82
		grip.add_child(bundle)
		return grip
	if not is_firearm(kind):
		return Node3D.new()
	var cosmetic := _build_equipment_art(kind)
	if cosmetic != null:
		return cosmetic
	var fallback := _build_automatic() if has_long_grip(kind) else _build_pistol()
	if kind == Kind.COMPACT:
		_fit_compact(fallback)
	elif kind == Kind.RIFLE:
		var scope := Node3D.new()
		scope.name = "Scope"
		scope.position.y = 0.078
		Models.box(scope, Vector3(0.046, 0.05, 0.29), Vector3(0, 0.018, -0.08), Color("#293744"))
		fallback.add_child(scope)
	return fallback


static func _build_medkit() -> Node3D:
	var pack := Node3D.new()
	var case := Node3D.new()
	case.name = "Case"
	pack.add_child(case)
	Models.box(case, Vector3(0.114, 0.066, 0.092), Vector3(0.0, 0.041, 0.0), Color("#e6ebe7"))
	Models.box(case, Vector3(0.120, 0.012, 0.096), Vector3(0.0, 0.050, 0.0), Color("#344d57"))
	var wrap := Node3D.new()
	wrap.name = "Wrap"
	pack.add_child(wrap)
	for index in range(3):
		var loop := Models.box(wrap, Vector3(0.078, 0.043, 0.023),
			Vector3(0.0, -0.014 + index * 0.004, -0.036 + index * 0.019), Color("#fff1da"))
		loop.rotation.z = float(index - 1) * 0.12
	wrap.hide()
	for extent in [Vector3(0.038, 0.005, 0.013), Vector3(0.013, 0.005, 0.038)]:
		Models.box(case, extent, Vector3(0.0, 0.075, 0.0), Color("#b54b52"))
	return pack


static func _instantiate_equipment_art(kind: int) -> Node3D:
	var scene: PackedScene = equipment_scenes.get(kind)
	if scene == null:
		var path: String = EQUIPMENT_ART.get(kind, "")
		if path.is_empty() or not ResourceLoader.exists(path, "PackedScene"):
			return null
		scene = load(path) as PackedScene
		if scene == null:
			return null
		equipment_scenes[kind] = scene
	var instance := scene.instantiate()
	if instance is Node3D:
		if is_pulse(kind):
			for part: MeshInstance3D in instance.find_children("*", "MeshInstance3D", true, false):
				var material := part.get_active_material(0) as StandardMaterial3D
				if material:
					material.vertex_color_use_as_albedo = true
					material.vertex_color_is_srgb = false
		return instance
	instance.free()
	return null


static func _build_equipment_art(kind: int) -> Node3D:
	# The supplied props are already in the game's grip space, facing -Z.
	# Keep all part pivots so the same scene can be animated in either view,
	# shown on the ground, or omitted without affecting game rules.
	var item := _instantiate_equipment_art(kind)
	if item == null:
		return null
	var magazine := item.get_node_or_null("Magazine") as Node3D
	var slide := item.get_node_or_null("Bolt" if kind == Kind.RIFLE else "Slide") as Node3D
	if magazine == null or slide == null:
		item.free()
		return null
	_hide_display_round(magazine)
	if kind == Kind.COMPACT:
		_fit_compact(item)
	var loose := magazine.duplicate() as Node3D
	loose.name = "LooseMagazine"
	loose.position = Vector3.ZERO
	loose.rotation = Vector3.ZERO
	loose.hide()
	item.add_child(loose)
	return item


static func _add_collimator(item: Node3D, kind: int) -> void:
	var unit := Node3D.new()
	unit.name = "Collimator"
	unit.position = dot_at(kind)
	item.add_child(unit)
	var shell := Color("#2a394f")
	# A painted plinth spans the actual gap between the cosmetic meshes.
	# Each entry is local to the corresponding imported Orbit prop.
	var seat: float = {Kind.PISTOL: 0.060, Kind.AUTOMATIC: 0.045, Kind.RIFLE: 0.039,
		Kind.COMPACT: 0.041, Kind.HELIX: 0.048, Kind.WISP: 0.043}[kind]
	var half := COLLIMATOR_APERTURE * 0.5
	var top := unit.position.y - half.y - 0.010
	var foot := Models.box(unit, Vector3(0.035, top - seat, 0.055),
		Vector3(0, (top + seat) * 0.5 - unit.position.y, -0.006), shell)
	foot.name = "Plinth"
	Models.box(unit, Vector3(0.043, 0.0045, 0.060), Vector3(0, top - unit.position.y - 0.006, -0.006), Color("#67cbc6"))
	if kind == Kind.PISTOL and item.has_node("Slide"):
		var slide := item.get_node("Slide") as Node3D
		unit.set_meta("slide_offset", slide.transform.affine_inverse() * unit.transform)
	Models.box(unit, Vector3(0.060, 0.015, 0.066), Vector3(0, -half.y - 0.009, -0.007), shell)
	Models.box(unit, Vector3(0.061, 0.006, 0.040), Vector3(0, half.y + 0.004, -0.004), shell)
	for side in [-1, 1]:
		Models.box(unit, Vector3(0.007, 0.044, 0.038), Vector3(side * (half.x + 0.0035), -0.002, -0.004), shell)
	var window := Models.box(unit, Vector3(COLLIMATOR_APERTURE.x, COLLIMATOR_APERTURE.y, 0.001), Vector3.ZERO, Color("#77b4a9"))
	var glass := window.material_override as StandardMaterial3D
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.albedo_color = Color(0.48, 0.74, 0.67, 0.115)
	glass.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED


static func _fit_compact(item: Node3D) -> void:
	for child in item.get_children():
		if child is Node3D:
			child.position *= COMPACT_SCALE
			child.scale *= COMPACT_SCALE
	# A compact game prop reads differently from the primary at a glance.
	Models.box(item, Vector3(0.084, 0.019, 0.055), Vector3(0, 0.031, -0.198), Color("#3d796f"))


static func _hide_display_round(magazine: Node3D) -> void:
	var round_art := magazine.get_node_or_null("Round") as Node3D
	if round_art:
		round_art.hide()


static func _build_pistol() -> Node3D:
	var item := Node3D.new()
	var frame := Color("#393c42")
	var steel := Color("#5d646e")
	var inset := Color("#23272b")
	var slide := Node3D.new()
	slide.name = "Slide"
	item.add_child(slide)
	_chamfered_slide(slide, steel)
	Models.box(slide, Vector3(0.050, 0.003, 0.148), Vector3(0, 0.069, -0.123), steel.lightened(0.11))
	for side in [-1, 1]:
		Models.box(slide, Vector3(0.002, 0.019, 0.058), Vector3(side * 0.031, 0.041, -0.046), frame)
		for index in range(3):
			var groove := Models.box(slide, Vector3(0.003, 0.017, 0.003),
				Vector3(side * 0.0322, 0.040, -0.034 - index * 0.009), steel.lightened(0.19))
			groove.rotation.x = 0.29
	Models.box(item, Vector3(0.070, 0.032, 0.191), Vector3(0, 0.007, -0.097), frame)
	var grip := Models.box(item, Vector3(0.055, 0.105, 0.077), Vector3(0, -0.051, -0.029), inset)
	grip.rotation.x = -0.18
	Models.box(item, Vector3(0.048, 0.018, 0.066), Vector3(0, -0.032, -0.096), frame)
	Models.box(item, Vector3(0.022, 0.032, 0.018), Vector3(0, -0.015, -0.119), frame)
	Models.box(slide, Vector3(0.033, 0.030, 0.004), MUZZLE + Vector3(0, 0.005, -0.0007), inset)
	Models.box(slide, Vector3(0.010, 0.010, 0.013), FRONT - Vector3.UP * 0.005, inset)
	Models.box(slide, Vector3(0.005, 0.003, 0.001), FRONT + Vector3(0, -0.003, 0.0068), Color("#d6cdb1"), true)
	for side in [-1, 1]:
		Models.box(slide, Vector3(0.010, 0.010, 0.015), REAR + Vector3(0.015 * side, -0.005, 0.0), inset)
	var magazine := _build_basic_magazine()
	magazine.name = "Magazine"
	magazine.position = Vector3(0, -0.108, -0.022)
	item.add_child(magazine)
	var loose := _build_basic_magazine()
	loose.name = "LooseMagazine"
	loose.hide()
	item.add_child(loose)
	return item


# Stylized RoomLink prop. Visual rig anchors match the existing held-item animations.
static func _build_automatic() -> Node3D:
	var item := Node3D.new()
	var frame := Color("#3d4651")
	var trim := Color("#657883")
	var dark := Color("#222831")
	var slide := Node3D.new()
	slide.name = "Slide"
	item.add_child(slide)
	Models.box(item, Vector3(0.102, 0.090, 0.248), Vector3(0, 0.018, -0.112), frame)
	Models.box(slide, Vector3(0.072, 0.016, 0.120), Vector3(0, 0.052, -0.068), trim)
	Models.box(item, Vector3(0.091, 0.066, 0.160), Vector3(0, 0.017, -0.284), dark)
	Models.box(item, Vector3(0.040, 0.040, 0.120), Vector3(0, 0.040, -0.413), frame)
	Models.box(item, Vector3(0.085, 0.072, 0.138), Vector3(0, 0.013, 0.074), dark)
	Models.box(item, Vector3(0.057, 0.11, 0.075), Vector3(0, -0.052, -0.033), dark)
	for side in [-1, 1]:
		Models.box(item, Vector3(0.005, 0.012, 0.09), Vector3(side * 0.047, 0.026, -0.270), Color("#b28750"))
		Models.box(item, Vector3(0.011, 0.012, 0.017), REAR + Vector3(side * 0.015, -0.006, 0), dark)
	Models.box(item, Vector3(0.008, 0.016, 0.013), Vector3(0, 0.068, -0.377), trim)
	var magazine := _build_basic_magazine()
	magazine.name = "Magazine"
	magazine.position = Vector3(0, -0.108, -0.022)
	item.add_child(magazine)
	var loose := _build_basic_magazine()
	loose.name = "LooseMagazine"
	loose.hide()
	item.add_child(loose)
	return item


static func _chamfered_slide(parent: Node3D, color: Color) -> void:
	var rim := PackedVector2Array([
		Vector2(-0.025, 0.013), Vector2(-0.033, 0.022), Vector2(-0.033, 0.055), Vector2(-0.024, 0.068),
		Vector2(0.024, 0.068), Vector2(0.033, 0.055), Vector2(0.033, 0.022), Vector2(0.025, 0.013)
	])
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for index in range(rim.size()):
		var a := rim[index]
		var b := rim[(index + 1) % rim.size()]
		var front_a := Vector3(a.x, a.y, -0.219)
		var rear_a := Vector3(a.x, a.y, 0.004)
		var front_b := Vector3(b.x, b.y, -0.219)
		var rear_b := Vector3(b.x, b.y, 0.004)
		for vertex in [rear_a, front_a, front_b, rear_a, front_b, rear_b,
				Vector3(0, 0.041, -0.219), front_b, front_a, Vector3(0, 0.041, 0.004), rear_a, rear_b]:
			surface.add_vertex(vertex)
	surface.generate_normals()
	var mesh := MeshInstance3D.new()
	mesh.mesh = surface.commit()
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.74
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.material_override = material
	parent.add_child(mesh)



static func build_magazine(kind := Kind.PISTOL) -> Node3D:
	var item := _instantiate_equipment_art(kind)
	if item != null:
		var magazine := item.get_node_or_null("Magazine") as Node3D
		if magazine != null:
			item.remove_child(magazine)
			item.free()
			magazine.transform = Transform3D.IDENTITY
			if kind == Kind.COMPACT:
				magazine.scale = COMPACT_SCALE
			_hide_display_round(magazine)
			if DisplayServer.get_name() != "headless":
				Orbit.finish(magazine, true)
			return magazine
		item.free()
	return _build_basic_magazine()


static func _build_basic_magazine() -> Node3D:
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
		Phase.THROW_RECOVER:
			return 1.0 - eased(age / THROW_RECOVER_TIME)
	return 1.0
