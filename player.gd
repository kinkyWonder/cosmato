extends CharacterBody3D

const Models := preload("res://models.gd")
const WALK_SPEED := 3.4
const SPRINT_SPEED := 5.8
const GROUND_ACCELERATION := 16.0
const GROUND_BRAKING := 20.0
const AIR_ACCELERATION := 4.0
const GRAVITY := 14.5
const JUMP_SPEED := 4.7
const LOOK_SPEED := 0.0024
const MAX_PITCH := 1.40
const EYE_HEIGHT := 1.57

@export var net_position := Vector3.ZERO
@export var net_yaw := 0.0
@export var net_pitch := 0.0
@export var net_speed := 0.0
@export var net_grounded := true

var color_id := 0
var input_enabled := false
var camera: Camera3D
var head: Node3D
var arms: Array[Node3D] = []
var legs: Array[Node3D] = []

var look_yaw := 0.0
var look_pitch := 0.0
var view_yaw := 0.0
var view_pitch := 0.0
var previous_position := Vector3.ZERO
var gait_phase := 0.0
var gait_amount := 0.0
var landing_impulse := 0.0
var landing_dip := 0.0


func _ready() -> void:
	var model := Models.build(color_id)
	add_child(model)
	var local := is_multiplayer_authority()
	model.visible = not local
	if not local:
		head = model.get_node("Head")
		arms = [model.get_node("ArmLeft"), model.get_node("ArmRight")]
		legs = [model.get_node("LegLeft"), model.get_node("LegRight")]
		return

	look_yaw = rotation.y
	view_yaw = look_yaw
	previous_position = global_position
	camera = Camera3D.new()
	camera.top_level = true
	camera.fov = 77.0
	add_child(camera)
	camera.global_position = global_position + Vector3.UP * EYE_HEIGHT
	camera.global_rotation.y = view_yaw
	camera.make_current()


func _unhandled_input(event: InputEvent) -> void:
	if input_enabled and event is InputEventMouseMotion:
		look_yaw = wrapf(look_yaw - event.screen_relative.x * LOOK_SPEED, -PI, PI)
		look_pitch = clampf(look_pitch - event.screen_relative.y * LOOK_SPEED, -MAX_PITCH, MAX_PITCH)


func _physics_process(delta: float) -> void:
	if not is_multiplayer_authority():
		return

	previous_position = global_position
	rotation.y = look_yaw
	var grounded := is_on_floor()
	var direction := Vector2.ZERO
	if input_enabled:
		direction = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var sprinting := input_enabled and Input.is_action_pressed("sprint")
	var target_speed := SPRINT_SPEED if sprinting else WALK_SPEED
	var move_direction := basis * Vector3(direction.x, 0.0, direction.y)
	var horizontal := Vector2(velocity.x, velocity.z)
	var target := Vector2(move_direction.x, move_direction.z) * target_speed

	var acceleration := GROUND_ACCELERATION if grounded else AIR_ACCELERATION
	if grounded and (target.is_zero_approx() or horizontal.length() > target.length() + 0.01):
		acceleration = GROUND_BRAKING
	if grounded or not target.is_zero_approx():
		horizontal = horizontal.move_toward(target, acceleration * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.y

	if grounded and input_enabled and Input.is_action_just_pressed("jump"):
		velocity.y = JUMP_SPEED
	elif not grounded:
		velocity.y -= GRAVITY * delta
	var impact_speed := -velocity.y
	move_and_slide()

	var actual := get_real_velocity()
	net_speed = Vector2(actual.x, actual.z).length()
	net_grounded = is_on_floor()
	net_position = position
	net_yaw = look_yaw
	net_pitch = look_pitch
	if input_enabled and not grounded and net_grounded and impact_speed > 2.5:
		landing_impulse = clampf(impact_speed * 0.0105, 0.03, 0.085)


func _process(delta: float) -> void:
	if is_multiplayer_authority():
		_update_camera(delta)
	else:
		_update_remote_model(delta)


func _update_camera(delta: float) -> void:
	var look_blend := 1.0 - exp(-27.0 * delta)
	view_yaw = wrapf(lerp_angle(view_yaw, look_yaw, look_blend), -PI, PI)
	view_pitch = lerpf(view_pitch, look_pitch, look_blend)

	var step_speed := net_speed if input_enabled and net_grounded else 0.0
	var run_amount := smoothstep(WALK_SPEED, SPRINT_SPEED, step_speed)
	var target_bob := smoothstep(0.10, WALK_SPEED, step_speed) * lerpf(0.021, 0.048, run_amount)
	gait_amount = lerpf(gait_amount, target_bob, 1.0 - exp(-13.0 * delta))
	if step_speed > 0.10:
		gait_phase = fposmod(gait_phase + TAU * step_speed * 0.25 * delta, TAU)

	var sway := sin(gait_phase)
	var rise := -cos(gait_phase * 2.0) * gait_amount
	landing_dip = lerpf(landing_dip, landing_impulse, 1.0 - exp(-32.0 * delta))
	landing_impulse *= exp(-11.0 * delta)

	var camera_origin := previous_position.lerp(global_position, Engine.get_physics_interpolation_fraction())
	var sideways := Vector3.RIGHT.rotated(Vector3.UP, view_yaw) * sway * gait_amount * 0.53
	camera.global_position = camera_origin + Vector3.UP * (EYE_HEIGHT + rise - landing_dip) + sideways
	camera.global_rotation = Vector3(view_pitch - landing_dip * 0.43, view_yaw, -sway * gait_amount * 0.65)


func _update_remote_model(delta: float) -> void:
	var pose_blend := 1.0 - exp(-14.0 * delta)
	position = position.lerp(net_position, pose_blend)
	rotation.y = wrapf(lerp_angle(rotation.y, net_yaw, pose_blend), -PI, PI)
	head.rotation.x = lerpf(head.rotation.x, clampf(net_pitch, -MAX_PITCH, MAX_PITCH), pose_blend)

	var speed := clampf(net_speed, 0.0, SPRINT_SPEED)
	var stride := smoothstep(0.15, SPRINT_SPEED, speed) * 0.73 if net_grounded else 0.0
	gait_amount = lerpf(gait_amount, stride, pose_blend)
	if net_grounded and speed > 0.15:
		gait_phase = fposmod(gait_phase + TAU * speed * 0.25 * delta, TAU)
	var swing := sin(gait_phase) * gait_amount
	var air_pose := 0.0 if net_grounded else 1.0
	legs[0].rotation.x = lerpf(legs[0].rotation.x, swing - air_pose * 0.29, pose_blend)
	legs[1].rotation.x = lerpf(legs[1].rotation.x, -swing + air_pose * 0.14, pose_blend)
	arms[0].rotation.x = lerpf(arms[0].rotation.x, -swing * 0.68 - air_pose * 0.28, pose_blend)
	arms[1].rotation.x = lerpf(arms[1].rotation.x, swing * 0.68 - air_pose * 0.28, pose_blend)
