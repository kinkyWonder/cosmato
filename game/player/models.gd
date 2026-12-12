extends RefCounted

const Orbit := preload("res://game/art/orbit.gd")
const PilotLeg := preload("res://game/player/pilot_leg.gd")
const AvatarRig := preload("res://game/player/avatar_rig.gd")
const AVATAR_SCENES := [
	preload("res://assets/avatars/Cosmato-Astronaut.glb"),
	preload("res://assets/avatars/Cosmato-Alien.glb"),
]
const AVATAR_COUNT := 2
const AVATARS := ["Космонавт", "Пришелец"]
const ALIEN_COLOR_NAMES := ["Зелёный", "Мятный", "Оливковый", "Сланцевый", "Светлый", "Сиреневый"]
const ALIEN_COLORS := [Color("#80ae63"), Color("#74a996"), Color("#a49d59"), Color("#808a91"), Color("#bacabb"), Color("#947fb1")]

const COLOR_NAMES := ["Оранжевый", "Голубой", "Оливковый", "Серый", "Белый", "Сиреневый"]
const COLORS := [Color("#cf7e49"), Color("#679cb8"), Color("#8d9560"), Color("#a3a4a8"), Color("#ded7ce"), Color("#8973b3")]
const HEADGEAR_COUNT := 5
const DARK := Color("#24272d")


static func normalize_avatar(avatar: int) -> int:
	return clampi(avatar, 0, AVATAR_COUNT - 1)


static func avatar_color(color_id: int, avatar: int) -> Color:
	var colors: Array = COLORS if normalize_avatar(avatar) == 0 else ALIEN_COLORS
	return colors[clampi(color_id, 0, colors.size() - 1)]


static func avatar_albedo(color_id: int, avatar: int) -> Color:
	return AvatarRig.primary_albedo(avatar_color(color_id, avatar))


static func avatar_color_name(color_id: int, avatar: int) -> String:
	var names: Array = COLOR_NAMES if normalize_avatar(avatar) == 0 else ALIEN_COLOR_NAMES
	return names[clampi(color_id, 0, names.size() - 1)]


static func build(color_id: int, ears_enabled := false, headgear := -1, avatar := 0) -> Node3D:
	var model := Node3D.new()
	var suit := avatar_color(color_id, avatar)
	var hips := _pivot(model, "Hips", Vector3(0, 0.79, 0))
	var torso := _pivot(hips, "Torso", Vector3.ZERO)
	var head := _pivot(torso, "Head", Vector3(0, 0.555, 0))
	# -1 keeps the original build(color, ears) contract for old callers.
	match (1 if ears_enabled else 0) if headgear < 0 else headgear:
		1: _add_ears(head, suit)
		2: _add_cap(head)
		3: _add_headset(head)
		4: _add_hood(head, suit)

	for side: int in [-1, 1]:
		var suffix := "Left" if side < 0 else "Right"
		var arm := _pivot(torso, "Arm" + suffix, Vector3(side * 0.235, 0.415, 0))
		arm.rotation.z = side * 0.13
		var elbow := _pivot(arm, "Elbow", Vector3(0, -0.215, 0))
		_pivot(elbow, "Hand", Vector3(0, -0.188, -0.013))
		var thigh := _pivot(hips, "Thigh" + suffix, Vector3(side * 0.128, -0.025, 0))
		var knee := _pivot(thigh, "Knee", Vector3(0, PilotLeg.KNEE_OFFSET, 0))
		_pivot(knee, "Boot", Vector3(0, -0.293, 0))
	if normalize_avatar(avatar) == 0:
		Orbit.mount(head, "Helmet", 0.19)
		Orbit.mount(head, "Blink", 0.96).position.y = 0.17
		Orbit.mount(torso, "Patch", 0.22)
	else:
		Orbit.mount(head, "Dimples", 0.30)
		Orbit.mount(torso, "Scarf", 0.29)
	var driver := AvatarRig.new()
	if driver.configure(model, AVATAR_SCENES[normalize_avatar(avatar)], suit):
		model.add_child(driver)
	else:
		driver.free()
		_build_fallback(hips, torso, head, suit)
	return model


# The fallback shares all gameplay anchors with the imported shell. Never
# allocate its meshes, materials or second set of skeletons on the normal path.
static func _build_fallback(hips: Node3D, torso: Node3D, head: Node3D, suit: Color) -> void:
	var trim := suit.darkened(0.26)
	var webbing := Color("#343c40")
	_ellipsoid(hips, Vector3(0.46, 0.23, 0.32), Vector3(0, 0.015, 0), trim)

	capsule(torso, 0.238, 0.59, Vector3(0, 0.30, 0), suit).scale.z = 0.73
	_ellipsoid(torso, Vector3(0.40, 0.14, 0.31), Vector3(0, 0.10, 0.01), trim)
	_ellipsoid(torso, Vector3(0.24, 0.085, 0.21), Vector3(0, 0.525, 0), DARK)

	var pack := _pivot(torso, "Backpack", Vector3(0, 0.305, 0.18))
	box(pack, Vector3(0.33, 0.34, 0.075), Vector3.ZERO, DARK)
	capsule(pack, 0.178, 0.405, Vector3(0, 0.015, 0.056), webbing).scale.z = 0.51
	capsule(pack, 0.145, 0.318, Vector3(0, 0.025, 0.118), trim).scale.z = 0.35
	box(pack, Vector3(0.213, 0.021, 0.016), Vector3(0, -0.057, 0.164), DARK)
	box(pack, Vector3(0.095, 0.022, 0.009), Vector3(0, 0.095, 0.166), suit.lightened(0.20))
	box(pack, Vector3(0.11, 0.032, 0.050), Vector3(0, 0.208, 0.068), DARK)

	sphere(head, 0.221, Vector3(0, 0.165, 0), suit)
	var visor := _ellipsoid(head, Vector3(0.382, 0.216, 0.245), Vector3(0, 0.17, -0.136), DARK)
	var visor_material := visor.material_override as StandardMaterial3D
	visor_material.roughness = 0.30
	visor_material.metallic = 0.26
	visor_material.clearcoat_enabled = true
	visor_material.clearcoat = 0.18
	# Helmet brow and chest badge are visual only; all original joints stay put.
	var brow := box(head, Vector3(0.23, 0.027, 0.032), Vector3(0, 0.278, -0.170), trim)
	brow.rotation.x = -0.12
	box(torso, Vector3(0.093, 0.040, 0.015), Vector3(0.025, 0.386, -0.174), webbing)
	box(torso, Vector3(0.054, 0.009, 0.008), Vector3(0.025, 0.389, -0.183), suit.lightened(0.27))
	for side: int in [-1, 1]:
		var suffix := "Left" if side < 0 else "Right"
		var front := Vector3(side * 0.13, 0.13, -0.146)
		var upper_chest := Vector3(side * 0.145, 0.435, -0.157)
		var shoulder := Vector3(side * 0.147, 0.509, -0.025)
		var rear := Vector3(side * 0.137, 0.473, 0.209)
		_strap(torso, front, upper_chest, webbing)
		_strap(torso, upper_chest, shoulder, webbing)
		_strap(torso, shoulder, rear, webbing)
		box(torso, Vector3(0.048, 0.046, 0.018), Vector3(side * 0.137, 0.248, -0.168), DARK)

		# Repeated inset colors read as suit hardware without new skeleton nodes.
		var hinge := box(head, Vector3(0.016, 0.055, 0.065), Vector3(side * 0.208, 0.168, -0.021), trim)
		hinge.rotation.y = side * 0.24
		var arm := torso.get_node("Arm" + suffix) as Node3D
		capsule(arm, 0.092, 0.245, Vector3(0, -0.081, 0), suit)
		var elbow := arm.get_node("Elbow") as Node3D
		capsule(elbow, 0.080, 0.224, Vector3(0, -0.069, -0.006), suit)
		box(elbow, Vector3(0.104, 0.034, 0.039), Vector3(0, -0.157, -0.042), trim)
		var hand := elbow.get_node("Hand") as Node3D
		_ellipsoid(hand, Vector3(0.157, 0.161, 0.149), Vector3.ZERO, DARK)
		box(hand, Vector3(0.087, 0.025, 0.038), Vector3(0.0, 0.049, 0.054), trim)

		var thigh := hips.get_node("Thigh" + suffix) as Node3D
		PilotLeg.build(thigh, trim)
		var short_leg := capsule(thigh, 0.105, 0.37, Vector3(0, -0.125, 0), trim)
		short_leg.name = "ShortSleeve"
		short_leg.hide()
		var knee := thigh.get_node("Knee") as Node3D
		_ellipsoid(knee, Vector3(0.158, 0.142, 0.079), Vector3(0, -0.018, -0.066), DARK)
		var boot := knee.get_node("Boot") as Node3D
		_ellipsoid(boot, Vector3(0.194, 0.144, 0.265), Vector3(0, -0.044, -0.042), DARK)
		box(boot, Vector3(0.183, 0.023, 0.235), Vector3(0, -0.117, -0.050), webbing)
		box(boot, Vector3(0.137, 0.022, 0.020), Vector3(0, -0.064, -0.159), trim)


static func _add_cap(head: Node3D) -> void:
	var cap := _pivot(head, "Cap", Vector3.ZERO)
	var orange := Color("#e4842c")
	_ellipsoid(cap, Vector3(0.39, 0.175, 0.40), Vector3(0.0, 0.318, -0.035), orange)
	var bill := _ellipsoid(cap, Vector3(0.389, 0.034, 0.18), Vector3(0.0, 0.300, -0.197), orange.lightened(0.13))
	bill.rotation.x = -0.12
	var badge := box(cap, Vector3(0.055, 0.033, 0.009), Vector3(0.0, 0.353, -0.221), Color("#f4d0a5"))
	badge.rotation.x = -0.3


static func _add_headset(head: Node3D) -> void:
	var headset := _pivot(head, "Headset", Vector3.ZERO)
	for side in [-1, 1]:
		_ellipsoid(headset, Vector3(0.083, 0.175, 0.159), Vector3(side * 0.211, 0.161, 0.005), DARK)
		_ellipsoid(headset, Vector3(0.034, 0.109, 0.097), Vector3(side * 0.251, 0.163, 0.002), Color("#a6a4a8"))
		_ellipsoid(headset, Vector3(0.012, 0.047, 0.042), Vector3(side * 0.270, 0.164, 0.001), Color("#ffad53"))
	var aerial := box(headset, Vector3(0.014, 0.236, 0.014), Vector3(0.233, 0.355, 0.017), DARK)
	aerial.rotation.z = -0.13
	sphere(headset, 0.024, Vector3(0.248, 0.481, 0.017), Color("#ffb35a"), true)


static func _add_hood(head: Node3D, suit: Color) -> void:
	var hood := _pivot(head, "Hood", Vector3.ZERO)
	_ellipsoid(hood, Vector3(0.488, 0.446, 0.465), Vector3(0.0, 0.173, 0.035), suit.darkened(0.15))
	_ellipsoid(hood, Vector3(0.455, 0.082, 0.350), Vector3(0.0, 0.056, -0.057), suit.lightened(0.12))
	var trim := box(hood, Vector3(0.077, 0.019, 0.147), Vector3(0.0, 0.395, 0.003), Color("#e48b42"))
	trim.rotation.x = 0.11
	# Outer shell stays behind the exposed visor at the front.


static func _add_ears(head: Node3D, suit: Color) -> void:
	var pair := _pivot(head, "Ears", Vector3.ZERO)
	for side: int in [-1, 1]:
		var ear := _pivot(pair, "Ear%d" % side, Vector3(side * 0.14, 0.323, 0.015))
		ear.rotation.z = side * -0.23
		var shell := CylinderMesh.new()
		shell.top_radius = 0.018
		shell.bottom_radius = 0.083
		shell.height = 0.215
		shell.radial_segments = 5
		shell.rings = 1
		_mesh(ear, shell, Vector3(0, 0.062, 0), suit.darkened(0.18), false).scale.z = 0.58
		var inner := CylinderMesh.new()
		inner.top_radius = 0.008
		inner.bottom_radius = 0.045
		inner.height = 0.127
		inner.radial_segments = 5
		inner.rings = 1
		_mesh(ear, inner, Vector3(0, 0.061, -0.036), Color("#e6a1a1"), false).scale.z = 0.28


static func _strap(parent: Node3D, from: Vector3, to: Vector3, color: Color) -> void:
	var direction := to - from
	var strap := box(parent, Vector3(0.052, direction.length() + 0.015, 0.023), (from + to) / 2.0, color)
	strap.quaternion = Quaternion(Vector3.UP, direction.normalized())


static func _ellipsoid(parent: Node3D, size: Vector3, at: Vector3, color: Color) -> MeshInstance3D:
	var instance := sphere(parent, 0.5, at, color)
	instance.scale = size
	return instance


static func _pivot(parent: Node3D, pivot_name: String, at: Vector3) -> Node3D:
	var pivot := Node3D.new()
	pivot.name = pivot_name
	pivot.position = at
	parent.add_child(pivot)
	return pivot


static func box(parent: Node3D, size: Vector3, at: Vector3, color: Color, glow := false) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _mesh(parent, mesh, at, color, glow)


static func capsule(parent: Node3D, radius: float, height: float, at: Vector3, color: Color) -> MeshInstance3D:
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = height
	return _mesh(parent, mesh, at, color)


static func sphere(parent: Node3D, radius: float, at: Vector3, color: Color, glow := false) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	return _mesh(parent, mesh, at, color, glow)


static func _mesh(parent: Node3D, mesh: Mesh, at: Vector3, color: Color, glow := false) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.73
	if glow:
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	instance.mesh = mesh
	instance.material_override = material
	instance.position = at
	parent.add_child(instance)
	return instance
