extends RefCounted

const COLOR_NAMES := ["Оранжевый", "Голубой", "Оливковый", "Серый"]
const COLORS := [Color("#cf7e49"), Color("#679cb8"), Color("#8d9560"), Color("#a3a4a8")]
const DARK := Color("#24272d")


static func build(color_id: int) -> Node3D:
	var model := Node3D.new()
	var suit: Color = COLORS[color_id]
	capsule(model, 0.255, 0.58, Vector3(0, 1.05, 0), suit)
	box(model, Vector3(0.23, 0.31, 0.17), Vector3(0, 1.14, 0.24), DARK)
	var head := _pivot(model, "Head", Vector3(0, 1.34, 0))
	sphere(head, 0.221, Vector3(0, 0.17, 0), suit)
	var visor := sphere(head, 0.18, Vector3(0, 0.177, -0.135), DARK)
	visor.scale = Vector3(1.05, 0.60, 0.68)
	var visor_material := visor.material_override as StandardMaterial3D
	visor_material.roughness = 0.30

	for side: int in [-1, 1]:
		var suffix := "Left" if side < 0 else "Right"
		var arm := _pivot(model, "Arm" + suffix, Vector3(side * 0.27, 1.25, 0))
		arm.rotation.z = side * 0.16
		capsule(arm, 0.095, 0.50, Vector3(0, -0.19, 0), suit)
		sphere(arm, 0.092, Vector3(0, -0.43, 0), DARK)
		var leg := _pivot(model, "Leg" + suffix, Vector3(side * 0.125, 0.80, 0))
		capsule(leg, 0.117, 0.55, Vector3(0, -0.28, 0), suit.darkened(0.22))
		capsule(leg, 0.106, 0.30, Vector3(0, -0.56, 0), DARK)
		box(leg, Vector3(0.22, 0.14, 0.29), Vector3(0, -0.73, -0.038), DARK)
	return model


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
