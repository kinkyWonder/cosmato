extends Node3D

const Models := preload("res://models.gd")
const SPAWNS := [Vector3(-3.2, 0.03, 3.2), Vector3(3.2, 0.03, 3.2)]
const SPAWN_YAWS := [-0.38, 0.38]


func _ready() -> void:
	var world := WorldEnvironment.new()
	var lighting := Environment.new()
	lighting.background_mode = Environment.BG_COLOR
	lighting.background_color = Color("#17181a")
	lighting.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	lighting.ambient_light_color = Color("#d0d4dd")
	lighting.ambient_light_energy = 0.31
	world.environment = lighting
	add_child(world)

	var wall := Color("#4b4c50")
	_solid(Vector3(16, 0.30, 12), Vector3(0, -0.15, 0), Color("#3d3f43"))
	_solid(Vector3(16, 0.30, 12), Vector3(0, 3.35, 0), Color("#424347"))
	for side in [-1, 1]:
		_solid(Vector3(16, 3.20, 0.30), Vector3(0, 1.60, side * 6), wall)
		_solid(Vector3(0.30, 3.20, 12), Vector3(side * 8, 1.60, 0), wall)
		_add_ceiling_light(side * 3.8)

	_solid(Vector3(1.45, 0.45, 1.20), Vector3(-2.2, 0.225, -0.6), Color("#626268"))
	_solid(Vector3(1.55, 0.65, 1.30), Vector3(2.2, 0.325, -1.6), Color("#626268"))

	$MenuCamera.position = Vector3(-5.3, 2.43, 4.45)
	$MenuCamera.look_at(Vector3(0.2, 1.38, -3.7))


func _add_ceiling_light(x: float) -> void:
	Models.box(self, Vector3(1.6, 0.065, 0.32), Vector3(x, 3.16, -0.7), Color("#aaa69f"), true)
	var light := OmniLight3D.new()
	light.position = Vector3(x, 3.03, -0.7)
	light.light_color = Color("#e8e4de")
	light.light_energy = 1.50
	light.light_size = 0.19
	light.omni_range = 10.0
	light.shadow_enabled = true
	add_child(light)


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
