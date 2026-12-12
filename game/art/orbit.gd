extends RefCounted
## One cached paint library. Keep translucent glass, special FX, authored
## sky, UI text and visibility overlays separate from the opaque material.
const KIT := preload("res://assets/orbit/orbit.glb")
const SOFT := preload("res://game/art/soft_orbit.gdshader")
static var shapes: Dictionary[String, Mesh] = {}
static var paints: Dictionary[float, ShaderMaterial] = {}


static func mesh(piece: String) -> Mesh:
	if shapes.is_empty():
		var source := KIT.instantiate()
		for node: MeshInstance3D in source.find_children("*", "MeshInstance3D", true, false):
			shapes[node.name] = node.mesh
		source.free()
	return shapes[piece]


static func paint(light := 0.0) -> ShaderMaterial:
	if not paints.has(light):
		var mat := ShaderMaterial.new()
		mat.shader = SOFT
		mat.set_shader_parameter("painted", true)
		mat.set_shader_parameter("linear_paint", true)
		mat.set_shader_parameter("enamel", 0.65)
		mat.set_shader_parameter("luminous", light)
		paints[light] = mat
	return paints[light]


static func mount(parent: Node3D, piece: String, light := 0.0) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = piece
	node.mesh = mesh(piece)
	node.material_override = paint(light)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)
	return node


static func _surface(original: StandardMaterial3D, metal: bool, cache: Dictionary) -> Material:
	if not original or original.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or original.emission_enabled:
		return original
	if cache.has(original):
		return cache[original]
	var mat := ShaderMaterial.new()
	mat.shader = SOFT
	var base := original.albedo_color
	if metal and not original.vertex_color_use_as_albedo:
		match original.resource_name.to_lower():
			"dot", "accent", "copper", "brass", "brass2": base = Color("#f2ad62")
			"body", "frame", "steel", "steel_light": base = Color("#556883")
			"rubber", "grip", "inset": base = Color("#202942")
			_: base = Color("#34445e")
	mat.set_shader_parameter("tint", base)
	mat.set_shader_parameter("series_paint", metal and original.vertex_color_use_as_albedo)
	mat.set_shader_parameter("world_projection", original.uv1_triplanar)
	mat.set_shader_parameter("painted", original.vertex_color_use_as_albedo)
	mat.set_shader_parameter("linear_paint", original.vertex_color_use_as_albedo and not original.vertex_color_is_srgb)
	mat.set_shader_parameter("enamel", 0.64 if metal else 0.08)
	mat.set_shader_parameter("rim", 0.12 if metal else 0.043)
	if original.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
		mat.set_shader_parameter("luminous", 0.76)
	if original.albedo_texture:
		mat.set_shader_parameter("grain", original.albedo_texture)
		mat.set_shader_parameter("textured", true)
		mat.set_shader_parameter("uv_scale", original.uv1_scale)
	if original.normal_texture and not original.uv1_triplanar:
		mat.set_shader_parameter("has_relief", true)
		mat.set_shader_parameter("relief_map", original.normal_texture)
	cache[original] = mat
	return mat


static func finish(root: Node3D, metal := false) -> void:
	var local := {}
	for part: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if not part.mesh:
			continue
		if part.material_override:
			if part.material_override is StandardMaterial3D:
				part.material_override = _surface(part.material_override, metal, local)
			continue
		for i in range(part.mesh.get_surface_count()):
			var mat := part.get_active_material(i) as StandardMaterial3D
			if mat:
				part.set_surface_override_material(i, _surface(mat, metal, local))


static func dress_map(root: Node3D, map_id: String) -> void:
	# A headless game server never draws these cosmetic per-instance shaders.
	if DisplayServer.get_name() != "headless":
		finish(root)
	for sun: DirectionalLight3D in root.find_children("*", "DirectionalLight3D", true, false):
		sun.shadow_opacity = 0.59
		sun.light_angular_distance = 1.2
	for world: WorldEnvironment in root.find_children("*", "WorldEnvironment", true, false):
		var env := world.environment
		if env == null:
			continue
		env.fog_enabled = true
		env.fog_density = 0.0027 if map_id == "cafeteria_har" else 0.0045
		env.fog_light_color = Color("#e8cbdf") if map_id == "rift" else Color("#c4d6eb")
		env.fog_sky_affect = 0.03
		if map_id == "lagoon":
			env.fog_light_color = Color("#75bbd7")
			env.fog_density = 0.012
			env.fog_sky_affect = 0.14
