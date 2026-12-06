extends CharacterBody3D

const Models := preload("res://models.gd")
const BlastFeedback := preload("res://blast_feedback.gd")
const PilotPose := preload("res://pilot_pose.gd")
const Limbs := preload("res://pilot_limbs.gd")
const LIMP_SPEED := 1.65
const WALK_SPEED := 3.4
const SPRINT_SPEED := 5.8
const GROUND_ACCELERATION := 16.0
const GROUND_BRAKING := 20.0
const AIR_ACCELERATION := 4.0
const GRAVITY := 14.5
const JUMP_SPEED := 4.7
const LOOK_SPEED := 0.0024
const DEFAULT_SENSITIVITY := 3.0
const MAX_PITCH := 1.40
const EYE_HEIGHT := 1.57

const IDLE_HEAD_RANGE := deg_to_rad(30.0)
const WALK_HEAD_RANGE := deg_to_rad(16.0)
const FOLLOW_STOP_ANGLE := deg_to_rad(8.0)
const TURN_START_ANGLE := deg_to_rad(35.0)
const TURN_REVERSAL_ANGLE := deg_to_rad(135.0)
const TURN_DURATION := 0.24
const TURN_SPEED := 4.2
const TURN_RATE := deg_to_rad(385.0)
const TURN_BRAKING := 11.0

@export var net_position := Vector3.ZERO
@export var net_yaw := 0.0
@export var net_pitch := 0.0
@export var net_speed := 0.0
@export var net_grounded := true
@export var net_body_yaw := 0.0
@export var net_bank := 0.0
@export var net_vertical_speed := 0.0
@export var net_life := 0

var color_id := 0
var ears_enabled := false
var arena_spawn_at := Vector3.ZERO
var arena_spawn_yaw := 0.0
var limb_mask := 0
var arena_life := 0
var charge_selected := true
var blast_drift := Vector2.ZERO
var applied_drift := Vector2.ZERO
var blast_feedback: BlastFeedback
var throw_recoil := 0.0
var eye_height := EYE_HEIGHT
var input_enabled := false
var mouse_sensitivity := DEFAULT_SENSITIVITY
var camera: Camera3D
var pose: PilotPose

var look_yaw := 0.0
var look_pitch := 0.0
var view_yaw := 0.0
var view_pitch := 0.0
var previous_position := Vector3.ZERO
var gait_phase := 0.0
var gait_amount := 0.0
var landing_impulse := 0.0
var landing_dip := 0.0
var following_head := false
var turn_remaining := 0.0
var turn_cooldown := 0.0
var turn_side := 0.0
var camera_bank := 0.0
var display_bank := 0.0


func _ready() -> void:
	var model := Models.build(color_id, ears_enabled)
	add_child(model)
	var local := is_multiplayer_authority()
	model.visible = not local
	if not local:
		pose = PilotPose.new(model, net_body_yaw)
		pose.set_loadout(limb_mask, charge_selected)
		return

	look_yaw = rotation.y
	view_yaw = look_yaw
	net_body_yaw = rotation.y
	previous_position = global_position
	camera = Camera3D.new()
	camera.top_level = true
	camera.fov = 77.0
	add_child(camera)
	camera.global_position = global_position + Vector3.UP * EYE_HEIGHT
	camera.global_rotation.y = view_yaw
	camera.make_current()
	blast_feedback = BlastFeedback.new()
	add_child(blast_feedback)


func _unhandled_input(event: InputEvent) -> void:
	if input_enabled and event is InputEventMouseMotion:
		var look_speed := LOOK_SPEED * (mouse_sensitivity / DEFAULT_SENSITIVITY)
		look_yaw = wrapf(look_yaw - event.screen_relative.x * look_speed, -PI, PI)
		look_pitch = clampf(look_pitch - event.screen_relative.y * look_speed, -MAX_PITCH, MAX_PITCH)


func _physics_process(delta: float) -> void:
	if not is_multiplayer_authority():
		return

	previous_position = global_position
	rotation.y = look_yaw
	var grounded := is_on_floor()
	var legs := Limbs.full_legs(limb_mask)
	var direction := Vector2.ZERO
	if input_enabled and legs > 0:
		direction = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var sprinting := input_enabled and legs == 2 and Input.is_action_pressed("sprint")
	var target_speed := SPRINT_SPEED if sprinting else LIMP_SPEED if legs == 1 else WALK_SPEED
	var move_direction := basis * Vector3(direction.x, 0.0, direction.y)
	var horizontal := Vector2(velocity.x, velocity.z) - applied_drift
	var target := Vector2(move_direction.x, move_direction.z) * target_speed

	var jumping := grounded and input_enabled and legs == 2 and Input.is_action_just_pressed("jump")
	horizontal = _steer(horizontal, target, sprinting, grounded and not jumping, delta)
	blast_drift = blast_drift.move_toward(Vector2.ZERO, (13.0 if grounded else 4.2) * delta)
	applied_drift = blast_drift
	velocity.x = horizontal.x + applied_drift.x
	velocity.z = horizontal.y + applied_drift.y

	if jumping:
		velocity.y = JUMP_SPEED
	elif not grounded:
		velocity.y -= GRAVITY * delta
	var impact_speed := -velocity.y
	move_and_slide()
	for index in range(get_slide_collision_count()):
		var normal := get_slide_collision(index).get_normal()
		if absf(normal.y) < 0.5:
			var wall := Vector2(normal.x, normal.z).normalized()
			if blast_drift.dot(wall) < 0.0:
				blast_drift = blast_drift.slide(wall)
	applied_drift = blast_drift

	var actual := get_real_velocity()
	net_speed = Vector2(actual.x, actual.z).length()
	net_grounded = is_on_floor()
	net_position = position
	net_yaw = look_yaw
	net_pitch = look_pitch
	net_vertical_speed = actual.y if not net_grounded else 0.0
	_follow_head(delta)
	var bank := turn_side * (turn_remaining / TURN_DURATION) * smoothstep(0.65, 3.8, net_speed)
	net_bank = lerpf(net_bank, bank if net_grounded else 0.0, 1.0 - exp(-27.0 * delta))
	if input_enabled and not grounded and net_grounded and impact_speed > 2.5:
		landing_impulse = clampf(impact_speed * 0.0105, 0.03, 0.085)


func _steer(current: Vector2, target: Vector2, sprinting: bool, grounded: bool, delta: float) -> Vector2:
	turn_remaining = maxf(0.0, turn_remaining - delta)
	turn_cooldown = maxf(0.0, turn_cooldown - delta)
	if not grounded:
		turn_remaining = 0.0
		return current if target.is_zero_approx() else current.move_toward(target, AIR_ACCELERATION * delta)

	var speed := current.length()
	var turn := current.angle_to(target)
	var turn_angle := absf(turn)
	if not sprinting or target.is_zero_approx() or turn_angle >= TURN_REVERSAL_ANGLE or speed < 1.0:
		turn_remaining = 0.0
	elif turn_cooldown <= 0.0 and speed > 4.0 and turn_angle >= TURN_START_ANGLE:
		turn_remaining = TURN_DURATION
		turn_cooldown = TURN_DURATION + 0.12
		turn_side = -signf(turn)

	if turn_remaining > 0.0:
		var steered := current.normalized().rotated(clampf(turn, -TURN_RATE * delta, TURN_RATE * delta))
		var trimmed_speed := move_toward(speed, minf(TURN_SPEED, target.length()), TURN_BRAKING * delta)
		return steered * trimmed_speed

	var braking := target.is_zero_approx() or speed > target.length() + 0.01
	return current.move_toward(target, (GROUND_BRAKING if braking else GROUND_ACCELERATION) * delta)


func _follow_head(delta: float) -> void:
	var remaining := absf(angle_difference(net_body_yaw, look_yaw))
	var threshold := WALK_HEAD_RANGE if net_speed > 0.3 else IDLE_HEAD_RANGE
	if remaining > threshold:
		following_head = true
	elif remaining <= FOLLOW_STOP_ANGLE:
		following_head = false
	if following_head:
		var blend := 1.0 - exp(-11.0 * delta)
		net_body_yaw = wrapf(lerp_angle(net_body_yaw, look_yaw, blend), -PI, PI)


func _process(delta: float) -> void:
	if is_multiplayer_authority():
		_update_camera(delta)
	else:
		_update_remote_model(delta)


func _update_camera(delta: float) -> void:
	var look_blend := 1.0 - exp(-27.0 * delta)
	view_yaw = wrapf(lerp_angle(view_yaw, look_yaw, look_blend), -PI, PI)
	view_pitch = lerpf(view_pitch, look_pitch, look_blend)

	var step_speed := net_speed if input_enabled and net_grounded and Limbs.full_legs(limb_mask) > 0 else 0.0
	var run_amount := smoothstep(WALK_SPEED, SPRINT_SPEED, step_speed)
	var target_bob := smoothstep(0.10, WALK_SPEED, step_speed) * lerpf(0.021, 0.0336, run_amount)
	gait_amount = lerpf(gait_amount, target_bob, 1.0 - exp(-13.0 * delta))
	if step_speed > 0.10:
		gait_phase = fposmod(gait_phase + TAU * step_speed * 0.25 * delta, TAU)

	var sway := sin(gait_phase)
	var rise := -cos(gait_phase * 2.0) * gait_amount
	landing_dip = lerpf(landing_dip, landing_impulse, 1.0 - exp(-32.0 * delta))
	landing_impulse *= exp(-11.0 * delta)
	camera_bank = lerpf(camera_bank, net_bank if input_enabled else 0.0, 1.0 - exp(-24.0 * delta))

	var camera_origin := previous_position.lerp(global_position, Engine.get_physics_interpolation_fraction())
	var sideways := Vector3.RIGHT.rotated(Vector3.UP, view_yaw) * (sway * gait_amount * 0.53 - camera_bank * 0.023)
	eye_height = lerpf(eye_height, 0.99 if Limbs.full_legs(limb_mask) == 0 else EYE_HEIGHT, 1.0 - exp(-10.0 * delta))
	blast_feedback.advance(delta)
	throw_recoil = move_toward(throw_recoil, 0.0, delta * 5.2)
	var height := eye_height + rise - landing_dip - absf(camera_bank) * 0.022
	var roll := -sway * gait_amount * 0.65 * (1.0 - absf(camera_bank)) + deg_to_rad(3.0) * camera_bank
	var shock_offset := Basis(Vector3.UP, view_yaw) * blast_feedback.displacement
	camera.global_position = camera_origin + Vector3.UP * height + sideways + shock_offset
	camera.global_rotation = Vector3(view_pitch - landing_dip * 0.43 + throw_recoil * 0.025, view_yaw, roll) + blast_feedback.rotation_kick


func _update_remote_model(delta: float) -> void:
	if net_life != arena_life:
		return
	var pose_blend := 1.0 - exp(-14.0 * delta)
	position = position.lerp(net_position, pose_blend)
	rotation.y = wrapf(lerp_angle(rotation.y, net_yaw, pose_blend), -PI, PI)
	display_bank = lerpf(display_bank, clampf(net_bank, -1.0, 1.0), pose_blend)
	pose.update_pose(delta, net_body_yaw, rotation.y, clampf(net_pitch, -MAX_PITCH, MAX_PITCH),
		clampf(net_speed, 0.0, SPRINT_SPEED), net_grounded, net_vertical_speed, display_bank)


func can_use_items() -> bool:
	return Limbs.full_legs(limb_mask) > 0 and Limbs.throwing_hand(limb_mask) >= 0


func push_by_blast(impulse: Vector3, strength: float, echo := {}) -> void:
	blast_drift = (blast_drift + Vector2(impulse.x, impulse.z)).limit_length(10.0)
	velocity.y = maxf(velocity.y, 0.0) + impulse.y
	if blast_feedback:
		blast_feedback.begin(strength, echo)


func apply_arena_state(mask: int, life: int, held: bool) -> void:
	limb_mask = mask
	charge_selected = held
	if life > arena_life:
		arena_life = life
		position = arena_spawn_at
		rotation.y = arena_spawn_yaw
		net_position = position
		net_yaw = rotation.y
		net_body_yaw = rotation.y
		net_life = life
		net_speed = 0
		net_pitch = 0
		net_vertical_speed = 0
		net_bank = 0
		net_grounded = true
		velocity = Vector3.ZERO
		blast_drift = Vector2.ZERO
		applied_drift = Vector2.ZERO
		landing_impulse = 0.0
		landing_dip = 0.0
		throw_recoil = 0.0
		eye_height = EYE_HEIGHT
		turn_remaining = 0.0
		turn_cooldown = 0.0
		following_head = false
		look_yaw = rotation.y
		view_yaw = look_yaw
		look_pitch = 0.0
		view_pitch = 0.0
		previous_position = global_position
		gait_phase = 0.0
		gait_amount = 0.0
		camera_bank = 0.0
		display_bank = 0.0
		for child in get_children():
			if child.is_in_group("arena_wound_effect"):
				remove_child(child)
				child.queue_free()
		if blast_feedback:
			blast_feedback.clear()
			camera.global_position = global_position + Vector3.UP * EYE_HEIGHT
			camera.global_rotation = Vector3(0.0, view_yaw, 0.0)
	if pose:
		pose.set_loadout(mask, held)


func arena_position() -> Vector3:
	return global_position if is_multiplayer_authority() or net_life != arena_life else net_position
