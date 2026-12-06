extends CharacterBody3D

const Models := preload("res://models.gd")
const WALK_SPEED := 4.5
const LOOK_SPEED := 0.0024

@export var net_position := Vector3.ZERO
@export var net_yaw := 0.0

var color_id := 0
var input_enabled := false
var camera: Camera3D


func _ready() -> void:
	var model := Models.build(color_id)
	add_child(model)
	model.visible = not is_multiplayer_authority()

	if is_multiplayer_authority():
		camera = Camera3D.new()
		camera.position.y = 1.57
		camera.fov = 77.0
		add_child(camera)
		camera.make_current()


func _unhandled_input(event: InputEvent) -> void:
	if input_enabled and event is InputEventMouseMotion:
		rotation.y = wrapf(rotation.y - event.relative.x * LOOK_SPEED, -PI, PI)
		camera.rotation.x = clampf(camera.rotation.x - event.relative.y * LOOK_SPEED, -1.42, 1.42)


func _physics_process(delta: float) -> void:
	if not is_multiplayer_authority():
		var smoothing := 1.0 - exp(-18.0 * delta)
		position = position.lerp(net_position, smoothing)
		rotation.y = lerp_angle(rotation.y, net_yaw, smoothing)
		return

	var direction := Vector2.ZERO
	if input_enabled:
		direction = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var walk := basis * Vector3(direction.x, 0.0, direction.y)
	velocity.x = walk.x * WALK_SPEED
	velocity.z = walk.z * WALK_SPEED
	if not is_on_floor():
		velocity.y -= 19.0 * delta
	move_and_slide()
	net_position = position
	net_yaw = rotation.y
