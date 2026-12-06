extends Node3D

const Models := preload("res://models.gd")
const SPAWNS := [Vector3(-3.2, 0.03, 3.2), Vector3(3.2, 0.03, 3.2)]
const SPAWN_YAWS := [-0.38, 0.38]
const ACCENT := Color("#53ddcf")


func _ready() -> void:
	var world := WorldEnvironment.new()
	var lighting := Environment.new()
	lighting.background_mode = Environment.BG_COLOR
	lighting.background_color = Color("#192734")
	lighting.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	lighting.ambient_light_color = Color("#b4ccef")
	lighting.ambient_light_energy = 0.64
	world.environment = lighting
	add_child(world)
	for offset in [-4.6, 4.6]:
		var light := OmniLight3D.new()
		light.position = Vector3(offset, 3.67, -1.3)
		light.light_color = Color("#d8eeff")
		light.light_energy = 1.85
		light.omni_range = 11.0
		light.shadow_enabled = true
		add_child(light)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-58, -35, 0)
	fill.light_energy = 0.54
	add_child(fill)

	_solid(Vector3(16, 0.30, 12), Vector3(0, -0.15, 0), Color("#293946"))
	_solid(Vector3(16, 4.4, 0.30), Vector3(0, 2.2, -6), Color("#344656"))
	_solid(Vector3(16, 4.4, 0.30), Vector3(0, 2.2, 6), Color("#344656"))
	for side in [-1, 1]:
		_solid(Vector3(0.30, 4.4, 12), Vector3(side * 8, 2.2, 0), Color("#304253"))
		for x in [-5.8, 0.0, 5.8]:
			Models.box(self, Vector3(0.20, 4.2, 0.12), Vector3(x, 2.1, side * 5.79), Color("#20333f"))
		Models.box(self, Vector3(15.6, 0.075, 0.08), Vector3(0, 3.73, side * 5.79), ACCENT, true)
		Models.box(self, Vector3(0.08, 0.075, 11.5), Vector3(side * 7.79, 3.73, 0), ACCENT, true)
		Models.box(self, Vector3(0.15, 0.009, 10.4), Vector3(side * 6.4, 0.008, 0), ACCENT, true)
		Models.box(self, Vector3(16, 0.28, 2.0), Vector3(0, 4.28, side * 5.0), Color("#20313e"))
	for x in range(-7, 8):
		Models.box(self, Vector3(0.018, 0.007, 11.6), Vector3(x, 0.005, 0), Color("#374d5a"))
	for z in range(-5, 6):
		Models.box(self, Vector3(15.6, 0.007, 0.018), Vector3(0, 0.005, z), Color("#374d5a"))

	_crate(Vector3(-3.4, 0, -1.3), Vector3(1.7, 1.05, 1.5), Color("#628b99"))
	_crate(Vector3(3.7, 0, -2.0), Vector3(1.8, 1.15, 1.6), Color("#978466"))
	_crate(Vector3(0, 0, -3.1), Vector3(2.1, 0.65, 1.0), Color("#597585"))
	for index in range(SPAWNS.size()):
		var color: Color = Models.COLORS[index]
		var pad: Vector3 = SPAWNS[index]
		Models.box(self, Vector3(1.85, 0.014, 1.72), Vector3(pad.x, 0.01, pad.z), Color("#3d5362"))
		for z in [-0.86, 0.86]:
			Models.box(self, Vector3(1.85, 0.01, 0.053), Vector3(pad.x, 0.023, pad.z + z), color, true)
	Models.box(self, Vector3(5.3, 1.45, 0.09), Vector3(0, 2.55, -5.79), Color("#182b38"))
	var sign := Label3D.new()
	sign.text = "ROOM LINK"
	sign.font_size = 100
	sign.pixel_size = 0.009
	sign.outline_size = 0
	sign.modulate = ACCENT
	sign.position = Vector3(0, 2.58, -5.72)
	add_child(sign)
	$MenuCamera.position = Vector3(-5.3, 2.43, 4.45)
	$MenuCamera.look_at(Vector3(0.2, 2.04, -3.7))


func _crate(at: Vector3, size: Vector3, color: Color) -> void:
	_solid(size, at + Vector3.UP * size.y / 2.0, color)
	for side in [-1, 1]:
		Models.box(self, Vector3(0.13, 0.048, size.z + 0.04),
			at + Vector3(side * (size.x / 2.0 - 0.24), size.y + 0.021, 0), Color("#22313c"))
	Models.box(self, Vector3(size.x * 0.52, 0.048, 0.02),
		at + Vector3(0, size.y * 0.72, size.z / 2.0 + 0.011), ACCENT, true)


func _solid(size: Vector3, at: Vector3, color: Color) -> void:
	var body := StaticBody3D.new()
	body.position = at
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	Models.box(body, size, Vector3.ZERO, color)
	add_child(body)
