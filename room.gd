extends Node3D

const Models := preload("res://models.gd")
const HALF_WIDTH := 12.0
const HALF_DEPTH := 9.0
const SPAWNS := [Vector3(-5.4, 0.03, 5.2), Vector3(5.4, 0.03, 5.2)]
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
	_solid(Vector3(HALF_WIDTH * 2.0 + 0.6, 0.30, HALF_DEPTH * 2.0 + 0.6), Vector3(0, -0.15, 0), Color("#3d3f43"))
	_solid(Vector3(HALF_WIDTH * 2.0 + 0.6, 0.30, HALF_DEPTH * 2.0 + 0.6), Vector3(0, 5.95, 0), Color("#424347"))
	for side in [-1, 1]:
		_solid(Vector3(HALF_WIDTH * 2.0 + 0.6, 5.8, 0.30), Vector3(0, 2.90, side * (HALF_DEPTH + 0.15)), wall)
		_solid(Vector3(0.30, 5.8, HALF_DEPTH * 2.0 + 0.6), Vector3(side * (HALF_WIDTH + 0.15), 2.90, 0), wall)
		_add_ceiling_light(side * 5.7)

	$MenuCamera.position = Vector3(-8.1, 3.4, 6.7)
	$MenuCamera.look_at(Vector3(0.4, 1.65, -4.4))

func _add_ceiling_light(x: float) -> void:
	Models.box(self, Vector3(1.6, 0.065, 0.32), Vector3(x, 5.74, -0.7), Color("#aaa69f"), true)
	var light := OmniLight3D.new()
	light.position = Vector3(x, 5.58, -0.7)
	light.light_color = Color("#e8e4de")
	light.light_energy = 2.05
	light.light_size = 0.19
	light.omni_range = 16.0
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
