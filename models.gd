extends RefCounted

const NAMES := ["Робот", "Пилот", "Капсула"]
const COLORS := [Color("#51ddce"), Color("#ffb462"), Color("#b3a5ff")]
const DARK := Color("#172431")


static func build(model_id: int) -> Node3D:
	var model := Node3D.new()
	var accent: Color = COLORS[model_id]
	match model_id:
		0:
			box(model, Vector3(0.60, 0.49, 0.34), Vector3(0, 1.01, 0), accent)
			box(model, Vector3(0.49, 0.30, 0.40), Vector3(0, 1.48, 0), accent)
			box(model, Vector3(0.39, 0.10, 0.035), Vector3(0, 1.49, -0.212), DARK)
			for side in [-1, 1]:
				box(model, Vector3(0.13, 0.05, 0.02), Vector3(side * 0.11, 1.49, -0.232), Color.WHITE, true)
				box(model, Vector3(0.18, 0.40, 0.20), Vector3(side * 0.39, 1.00, 0), DARK)
				box(model, Vector3(0.20, 0.45, 0.25), Vector3(side * 0.17, 0.48, 0), accent)
			box(model, Vector3(0.045, 0.17, 0.045), Vector3(0.15, 1.68, 0), accent)
		1:
			capsule(model, 0.28, 0.64, Vector3(0, 1.04, 0), accent)
			sphere(model, 0.24, Vector3(0, 1.48, 0), accent)
			var visor := sphere(model, 0.19, Vector3(0, 1.49, -0.14), DARK)
			visor.scale = Vector3(1.05, 0.58, 0.67)
			box(model, Vector3(0.23, 0.31, 0.17), Vector3(0, 1.12, 0.26), DARK)
			for side in [-1, 1]:
				capsule(model, 0.10, 0.54, Vector3(side * 0.31, 0.99, 0), accent).rotation_degrees.z = side * 13.0
				capsule(model, 0.11, 0.49, Vector3(side * 0.13, 0.48, 0), DARK)
		2:
			capsule(model, 0.33, 1.19, Vector3(0, 0.98, 0), accent)
			var face := sphere(model, 0.27, Vector3(0, 1.17, -0.19), DARK)
			face.scale = Vector3(0.90, 0.56, 0.55)
			for side in [-1, 1]:
				sphere(model, 0.056, Vector3(side * 0.09, 1.17, -0.323), Color.WHITE, true)
				sphere(model, 0.11, Vector3(side * 0.33, 0.95, 0), DARK)
	for side in [-1, 1]:
		box(model, Vector3(0.23, 0.17, 0.34), Vector3(side * 0.16, 0.17, -0.035), DARK)
	return model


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
