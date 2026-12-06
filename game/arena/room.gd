extends Node3D

const Models := preload("res://game/player/models.gd")
const Player := preload("res://game/player/player.gd")
const HALF_WIDTH := 12.0
const HALF_DEPTH := 9.0
const SPAWNS := [Vector3(-5.4, 0.03, 5.2), Vector3(5.4, 0.03, 5.2)]
const SPAWN_YAWS := [-0.38, 0.38]
const COVER_COLUMNS := [-8.4, -2.8, 2.8, 8.4]
const COVER_ROWS := [-6.4, -2.7, 1.0]
const COVER_COLOR := Color("#595b59")
const COVER_WIDTH := Player.CAPSULE_RADIUS * 4.0
const COVER_MIN_HEIGHT := Player.STANDING_HEIGHT - Player.CROUCH_DROP
const COVER_MAX_HEIGHT := Player.STANDING_HEIGHT + 0.10

var cover := Node3D.new()
var cover_layout := PackedVector3Array()


func _ready() -> void:
	cover.name = "Cover"
	add_child(cover)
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


func generate_cover() -> void:
	var layout := PackedVector3Array()
	# Generating north of the spawn line leaves a clear lane between both spawns.
	for row: float in COVER_ROWS:
		var columns := COVER_COLUMNS.duplicate()
		columns.shuffle()
		for index in range(3):
			var width := randf_range(0.96, COVER_WIDTH)
			var height := randf_range(COVER_MIN_HEIGHT, COVER_MAX_HEIGHT)
			var thickness := randf_range(0.21, 0.34)
			var size := Vector3(width, height, thickness)
			if randf() < 0.5:
				size = Vector3(thickness, height, width)
			var center := Vector3(columns[index] + randf_range(-1.0, 1.0), height * 0.5,
				row + randf_range(-0.65, 0.65))
			layout.append(center)
			layout.append(size)
	set_cover(layout)


func set_cover(layout: PackedVector3Array) -> void:
	for wall in cover.get_children():
		cover.remove_child(wall)
		wall.queue_free()
	cover_layout = layout
	for index in range(0, layout.size(), 2):
		_solid(layout[index + 1], layout[index], COVER_COLOR, cover)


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


func _solid(size: Vector3, at: Vector3, color: Color, parent: Node3D = null) -> void:
	var body := StaticBody3D.new()
	body.position = at
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	Models.box(body, size, Vector3.ZERO, color)
	(parent if parent else self).add_child(body)
