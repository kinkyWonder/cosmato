extends RefCounted

const KNEE_OFFSET := -0.315
const SHIN_BONE := 1

static var sleeve_mesh: ArrayMesh


static func build(thigh: Node3D, color: Color) -> void:
	var skeleton := Skeleton3D.new()
	skeleton.name = "SleeveRig"
	skeleton.add_bone("Thigh")
	skeleton.add_bone("Shin")
	skeleton.set_bone_parent(SHIN_BONE, 0)
	skeleton.set_bone_rest(SHIN_BONE, Transform3D(Basis.IDENTITY, Vector3(0, KNEE_OFFSET, 0)))
	skeleton.reset_bone_poses()
	thigh.add_child(skeleton)

	var sleeve := MeshInstance3D.new()
	sleeve.name = "Sleeve"
	if not sleeve_mesh:
		sleeve_mesh = _make_sleeve()
	sleeve.mesh = sleeve_mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.73
	sleeve.material_override = material
	sleeve.skeleton = NodePath("../SleeveRig")
	sleeve.skin = skeleton.create_skin_from_rest_transforms()
	thigh.add_child(sleeve)


static func _make_sleeve() -> ArrayMesh:
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.106
	capsule.height = 0.655
	capsule.radial_segments = 24
	capsule.rings = 16
	var arrays := capsule.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	bones.resize(vertices.size() * 4)
	weights.resize(vertices.size() * 4)
	for index in range(vertices.size()):
		var point := vertices[index]
		point.y -= 0.273
		var taper := lerpf(0.80, 1.0, smoothstep(-0.54, -0.13, point.y))
		point.x *= taper
		point.z *= taper
		vertices[index] = point
		var normal := normals[index]
		normals[index] = Vector3(normal.x / taper, normal.y, normal.z / taper).normalized()
		var shin_weight := 1.0 - smoothstep(KNEE_OFFSET - 0.082, KNEE_OFFSET + 0.082, point.y)
		bones[index * 4 + 1] = SHIN_BONE
		weights[index * 4] = 1.0 - shin_weight
		weights[index * 4 + 1] = shin_weight
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
