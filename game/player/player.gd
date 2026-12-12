extends CharacterBody3D

signal roll_started

const Models := preload("res://game/player/models.gd")
const Punctures := preload("res://game/player/pilot_punctures.gd")
const Catalog := preload("res://game/items/item_catalog.gd")
const ItemMotion := preload("res://game/items/item_motion.gd")
const HeldView := preload("res://game/items/held_item_view.gd")
const Optic := preload("res://game/player/pilot_optic.gd")
const Blood := preload("res://game/arena/arena_blood.gd")
const BlastFeedback := preload("res://game/arena/blast_feedback.gd")
const PilotPose := preload("res://game/player/pilot_pose.gd")
const Limbs := preload("res://game/player/pilot_limbs.gd")
const Controls := preload("res://game/ui/room_controls.gd")
const Vision := preload("res://game/player/pilot_vision.gd")
const Damage := preload("res://game/player/pilot_damage.gd")
const Traversal := preload("res://game/player/pilot_traversal.gd")
const Prone := preload("res://game/player/pilot_prone.gd")
const RoomSound := preload("res://game/audio/room_sound.gd")
const Profile := preload("res://game/session/profile.gd")
enum Posture { UPRIGHT, RAGDOLL, RECOVERING, PRONE }
const WALK_SPEED := 3.4
const SPRINT_SPEED := 5.8
const GROUND_ACCELERATION := 16.0
const GROUND_BRAKING := 20.0
const AIR_ACCELERATION := 4.0
const GRAVITY := 14.5
const JUMP_SPEED := 4.7
const LOOK_SPEED := 0.0024
const DEFAULT_SENSITIVITY := 3.0
# Base vertical field of view and its range in Settings → Video.
const DEFAULT_FOV := 77.0
const DEFAULT_CAMERA_SHAKE := 0.35
const DIVE_PUSH := 6.10
const DIVE_COAST := 3.50
const MIN_FOV := 37.0
const MAX_FOV := 117.0
const AIM_NARROWING := 9.0
const MAX_PITCH := 1.40
const EYE_HEIGHT := 1.57
const CAPSULE_RADIUS := 0.35
const STANDING_HEIGHT := 1.72
const CROUCH_DROP := 0.36
const CROUCH_SPEED := 1.85
const SLIDE_DURATION := 0.76
const SLIDE_RECHARGE := 1.38
const LEAN_DISTANCE := 0.32

const IDLE_HEAD_RANGE := deg_to_rad(30.0)
const WALK_HEAD_RANGE := deg_to_rad(16.0)
const FOLLOW_STOP_ANGLE := deg_to_rad(8.0)
const TURN_START_ANGLE := deg_to_rad(35.0)
const TURN_REVERSAL_ANGLE := deg_to_rad(135.0)
const TURN_DURATION := 0.24
const TURN_SPEED := 4.2
const TURN_RATE := deg_to_rad(385.0)
const TURN_BRAKING := 11.0
# Third-person camera: over the right shoulder, closer while aiming.
const BOOM_OFFSET := Vector3(0.48, 0.16, 2.35)
const BOOM_AIM_OFFSET := Vector3(0.52, 0.06, 1.30)
const BOOM_RADIUS := 0.2
const AIM_REACH := 120.0

@export var net_position := Vector3.ZERO
@export var net_yaw := 0.0
@export var net_pitch := 0.0
@export var net_speed := 0.0
@export var net_grounded := true
@export var net_body_yaw := 0.0
@export var net_bank := 0.0
@export var net_vertical_speed := 0.0
@export var net_life := 0
@export var net_motion := Vector3.ZERO
@export var net_body_epoch := 0
@export var net_sprinting := false
@export var net_crouched := false
@export var net_pose_tick := 0
@export var net_traversal := Vector2.ZERO
# Signed upper-body lean and ground-slide blend, not a second position.
@export var net_mobility := Vector2.ZERO
var slide_left := 0.0
var slide_cooldown := 0.0
var slide_heading := Vector2.ZERO
var lean_axis := 0.0
var slide_weight := 0.0
var lean_clearance := SphereShape3D.new()
# Chosen by the owning peer; every view cleans it with Profile.sanitize.
@export var net_nickname := ""

var color_id := 0
var ears_enabled := false
var headgear_id := -1
var avatar_id := 0
var arena_spawn_at := Vector3.ZERO
var arena_spawn_yaw := 0.0
var limb_mask := 0
var arena_life := 0
var charge_selected := true
var blast_drift := Vector2.ZERO
var applied_drift := Vector2.ZERO
var blast_feedback: BlastFeedback
var vision: Vision
var blood_loss := 0.0
var critical := false
var critical_age := -1.0
var critical_ground_age := -1.0
var throw_recoil := 0.0
var eye_height := EYE_HEIGHT
# Only the server writes these input intents for simulated pilots. Clients
# receive the same replicated motion/pose fields as for any other pilot.
var is_bot := false
var bot_move := Vector3.ZERO
var bot_jump := false
var bot_sprint := false
var bot_duck := false
var bot_lean := 0.0
var input_enabled := false
var crouched := false
var standing_clearance := CapsuleShape3D.new()
var mouse_sensitivity := DEFAULT_SENSITIVITY
var base_fov := DEFAULT_FOV
var camera_shake := DEFAULT_CAMERA_SHAKE
var camera: Camera3D
var pose: PilotPose
var posture := Posture.UPRIGHT
var body_epoch := 0
var displayed_pose_tick := 0.0
var physical_frame: Array[Transform3D] = []
var target_frame: Array[Transform3D] = []
var body_heading := 0.0
var settled_body := false
var stagger := Vector2.ZERO
var camera_return := 0.0
var held_view: HeldView
var optic: Optic
var held_kind := Catalog.Kind.NONE
var held_optic := -1
var held_phase := Catalog.Phase.EMPTY
var held_age := 0.0
var held_serial := -1
var held_aim := false
var held_magazine := Catalog.MAG_LOADED | Catalog.MAG_HAD
var prone_raise := 0.0
var traversal := Traversal.Mode.NONE
var traversal_age := 0.0
var traversal_facing := 0.0
var traversal_stride := Vector3.ZERO
var controlled_jump := false
var stand_buffer := 0.0
var sight_weight := 0.0
var mobile_fire := false
var lower_weight := 0.0
var pistol_age := 10.0
var last_shot_kind := Catalog.Kind.NONE
var pistol_twist := 1.0
var shot_recoil := 0.0
var shot_turn := Vector2.ZERO
var punctures := Punctures.new()
var impact_age := 2.0
var impact_turn := Vector3.ZERO
var wound_emitters: Dictionary[int, Node3D] = {}
var sealed_stump_mask := 0
# Damage per body part from the host, as a share of the part's toughness.
var part_severity := PackedFloat32Array()
var third_person := false
var boom_weight := 0.0
var boom_length := 0.0
# First-person view before the third-person boom is applied.
var view_xform := Transform3D.IDENTITY
var model: Node3D
var stride_before := 0.0
var was_grounded := true
var airborne_low := 0.0
var cue_age := 0.0
var hurt_cooldown := 0.0
# First-person hand sway from turning, steps and landings.
var hand_sway := Vector2.ZERO
var sway_yaw := 0.0
var sway_pitch := 0.0
@onready var collider: CollisionShape3D = $Collider

var look_yaw := 0.0
var look_pitch := 0.0
var view_yaw := 0.0
var view_pitch := 0.0
var previous_position := Vector3.ZERO
var gait_phase := 0.0
var gait_amount := 0.0
var strafe_weight := 0.0
var carrying_pilot := false
var dragged_by_ally := false
var transport_partner := 0
var shoulder_carrying := false
var shoulder_carried := false
var shock_fov := 0.0
var landing_impulse := 0.0
var landing_dip := 0.0
var following_head := false
var turn_remaining := 0.0
var turn_cooldown := 0.0
var turn_side := 0.0
var camera_bank := 0.0
var boom_shape := SphereShape3D.new()
var boom_query := PhysicsShapeQueryParameters3D.new()
var display_bank := 0.0


func _ready() -> void:
	model = Models.build(color_id, ears_enabled, headgear_id, avatar_id)
	add_child(model)
	add_child(punctures)
	var local := is_multiplayer_authority() and not is_bot
	look_yaw = rotation.y
	model.visible = not local
	pose = PilotPose.new(model, net_body_yaw)
	pose.set_loadout(limb_mask, charge_selected)
	collider.shape = collider.shape.duplicate()
	lean_clearance.radius = 0.20
	standing_clearance.radius = (collider.shape as CapsuleShape3D).radius
	if not local:
		return

	boom_shape.radius = BOOM_RADIUS
	boom_query.shape = boom_shape
	boom_query.collision_mask = 1
	look_yaw = rotation.y
	view_yaw = look_yaw
	net_body_yaw = rotation.y
	previous_position = global_position
	camera = Camera3D.new()
	camera.top_level = true
	camera.fov = base_fov
	camera.near = 0.032
	add_child(camera)
	camera.global_position = global_position + Vector3.UP * EYE_HEIGHT
	camera.global_rotation.y = view_yaw
	view_xform = camera.global_transform
	camera.make_current()
	held_view = HeldView.new()
	camera.add_child(held_view)
	held_view.build(color_id, avatar_id)
	optic = Optic.new()
	add_child(optic)
	set_base_fov(base_fov)
	blast_feedback = BlastFeedback.new()
	add_child(blast_feedback)
	vision = Vision.new()
	add_child(vision)


func _unhandled_input(event: InputEvent) -> void:
	if input_enabled and not critical and event is InputEventMouseMotion:
		# Touch drags look through the touch controls; skip the mouse they emulate.
		if Controls.touch_active and event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		var look_speed := LOOK_SPEED * (mouse_sensitivity / DEFAULT_SENSITIVITY)
		turn_view(event.screen_relative * look_speed)


# Turn the view by an angle in radians: x to the right, y downward.
func turn_view(turn: Vector2) -> void:
	if input_enabled and not critical:
		look_yaw = wrapf(look_yaw - turn.x, -PI, PI)
		look_pitch = clampf(look_pitch - turn.y, -MAX_PITCH, MAX_PITCH)
		if traversal in [Traversal.Mode.DOWN, Traversal.Mode.RISE]:
			look_yaw = wrapf(traversal_facing + clampf(angle_difference(traversal_facing, look_yaw), -1.15, 1.15), -PI, PI)
			look_pitch = clampf(look_pitch, -0.65, 0.75)
		elif posture == Posture.PRONE:
			look_yaw = wrapf(body_heading + clampf(angle_difference(body_heading, look_yaw), -Prone.MAX_TURN, Prone.MAX_TURN), -PI, PI)
			look_pitch = clampf(look_pitch, Prone.PITCH_DOWN, Prone.PITCH_UP)
		elif posture != Posture.UPRIGHT and not is_passenger():
			look_yaw = wrapf(body_heading + clampf(angle_difference(body_heading, look_yaw), -1.02, 1.02), -PI, PI)
			look_pitch = clampf(look_pitch, -0.75, 0.65)


func _physics_process(delta: float) -> void:
	if not is_multiplayer_authority():
		if posture == Posture.UPRIGHT and net_life == arena_life and net_body_epoch == body_epoch:
			_set_crouched(net_crouched)
			_sync_traversal(delta)
			var safe := net_mobility if net_mobility.is_finite() and traversal == Traversal.Mode.NONE else Vector2.ZERO
			lean_axis = _clear_lean(clampf(safe.x, -1.0, 1.0)) if net_grounded and not net_sprinting else 0.0
			slide_weight = clampf(safe.y, 0.0, 1.0) if net_crouched and net_grounded else 0.0
		return

	net_pose_tick = Engine.get_physics_frames()
	if posture != Posture.UPRIGHT:
		net_yaw = look_yaw
		net_pitch = look_pitch
		net_sprinting = false
		if posture == Posture.PRONE:
			_turn_on_elbows(delta)
		return
	slide_cooldown = maxf(0.0, slide_cooldown - delta)
	previous_position = global_position
	rotation.y = look_yaw
	var grounded := is_on_floor()
	if grounded:
		controlled_jump = false
	var legs := Limbs.full_legs(limb_mask)
	var control := (input_enabled or is_bot) and not critical
	var jump_press := control and (bot_jump if is_bot else Input.is_action_just_pressed("jump"))
	bot_jump = false
	var sprint_held := bot_sprint if is_bot else Controls.held("sprint")
	var aim_held := held_aim if is_bot else Controls.held("weapon_aim")
	var duck_held := bot_duck if is_bot else Controls.held("crouch")
	var lean := bot_lean if is_bot else float(Controls.held("lean_right")) - float(Controls.held("lean_left"))
	var transporting := carrying_pilot or shoulder_carrying
	if traversal != Traversal.Mode.NONE:
		if critical or legs != 2 or transporting:
			_set_traversal(Traversal.Mode.NONE)
		else:
			_step_traversal(delta, jump_press)
			return
	var moving := Vector2.ZERO
	if is_bot:
		var local_stride := basis.inverse() * bot_move
		moving = Vector2(local_stride.x, local_stride.z).limit_length()
	else:
		moving = Controls.movement()
	if control and legs == 2 and not transporting:
		if not is_bot and grounded and slide_left <= 0.0 and Input.is_action_just_pressed("roll") and not moving.is_zero_approx():
			var dir := (basis * Vector3(moving.x, 0, moving.y)).normalized()
			traversal_stride = dir
			traversal_facing = atan2(-dir.x, -dir.z)
			_set_traversal(Traversal.Mode.ROLL)
			_step_traversal(delta, false)
			return
		elif not grounded and controlled_jump and jump_press:
			traversal_facing = look_yaw
			traversal_stride = -basis.z
			controlled_jump = false
			velocity.y = minf(velocity.y, 0.25)
			_set_traversal(Traversal.Mode.DIVE)
			_step_traversal(delta, false)
			return
	var slide_allowed := grounded and control and legs == 2 and not transporting
	if not slide_allowed:
		slide_left = 0.0
	if not is_bot and slide_allowed and slide_cooldown <= 0.0 and sprint_held and Input.is_action_just_pressed("crouch") \
			and not moving.is_zero_approx() and not Controls.held("weapon_aim") and held_phase != Catalog.Phase.RELOAD:
		var facing := basis * Vector3(moving.x, 0, moving.y)
		slide_heading = Vector2(facing.x, facing.z).normalized()
		slide_left = SLIDE_DURATION
		slide_cooldown = SLIDE_RECHARGE
		roll_started.emit() # Consumes a touch crouch latch, as for the roll.
	var slide_jump := slide_left > 0.0 and jump_press and _has_standing_clearance()
	if slide_jump:
		slide_left = 0.0
	var sliding := slide_left > 0.0
	var wants_crouch := sliding or (control and legs == 2 and duck_held and not slide_jump and grounded)
	if wants_crouch or (crouched and not _has_standing_clearance()):
		_set_crouched(true)
	else:
		_set_crouched(false)
	net_crouched = crouched
	var direction := Vector2.ZERO
	if control and Limbs.supports(limb_mask) > 0:
		direction = moving
	var sprinting := control and not transporting and legs == 2 and not crouched and not direction.is_zero_approx() \
		and held_phase != Catalog.Phase.RELOAD and not aim_held and sprint_held and is_zero_approx(lean)
	net_sprinting = sprinting
	var target_speed := SPRINT_SPEED if sprinting else Limbs.walking_speed(limb_mask)
	if crouched:
		target_speed = minf(CROUCH_SPEED, target_speed)
	target_speed *= Damage.blood_mobility(blood_loss)
	if transporting:
		target_speed *= 0.58
	var move_direction := basis * Vector3(direction.x, 0.0, direction.y)
	var horizontal := Vector2(velocity.x, velocity.z) - applied_drift
	var target := Vector2(move_direction.x, move_direction.z) * target_speed

	var jumping := grounded and control and not transporting and legs == 2 and not crouched and jump_press
	if sliding:
		# Momentum follows the entry vector, not the mouse. Small course
		# corrections are possible; spinning the camera cannot reverse it.
		if not target.is_zero_approx():
			var turn := slide_heading.angle_to(target)
			slide_heading = slide_heading.rotated(clampf(turn, -delta * 1.25, delta * 1.25))
		var fraction := 1.0 - slide_left / SLIDE_DURATION
		var glide := lerpf(8.35, 2.45, smoothstep(0.02, 0.97, fraction))
		horizontal = slide_heading * glide * Damage.blood_mobility(blood_loss)
		slide_left = maxf(0.0, slide_left - delta)
	elif slide_jump:
		horizontal = horizontal.limit_length(SPRINT_SPEED + 0.65)
	else:
		horizontal = _steer(horizontal, target, sprinting, grounded and not jumping, delta)
	blast_drift = blast_drift.move_toward(Vector2.ZERO, (13.0 if grounded else 4.2) * delta)
	applied_drift = blast_drift
	velocity.x = horizontal.x + applied_drift.x
	velocity.z = horizontal.y + applied_drift.y

	if jumping:
		controlled_jump = true
		velocity.y = JUMP_SPEED
	elif not grounded:
		velocity.y -= GRAVITY * delta
	var impact_speed := -velocity.y
	move_and_slide()
	for index in range(get_slide_collision_count()):
		var normal := get_slide_collision(index).get_normal()
		if absf(normal.y) < 0.5:
			var wall := Vector2(normal.x, normal.z).normalized()
			if sliding and slide_heading.dot(wall) < -0.62:
				slide_left = 0.0
			if blast_drift.dot(wall) < 0.0:
				blast_drift = blast_drift.slide(wall)
	applied_drift = blast_drift

	var actual := get_real_velocity()
	net_motion = actual
	net_speed = Vector2(actual.x, actual.z).length()
	net_grounded = is_on_floor()
	net_position = position
	net_yaw = look_yaw
	net_pitch = look_pitch
	net_vertical_speed = actual.y if not net_grounded else 0.0
	_follow_head(delta)
	var lean_target := 0.0
	if control and net_grounded and not transporting and not sliding and not sprinting and legs == 2:
		lean_target = lean
	lean_axis = _clear_lean(move_toward(lean_axis, lean_target, delta * 7.8))
	slide_weight = move_toward(slide_weight, 1.0 if sliding else 0.0, delta * 8.0)
	net_mobility = Vector2(lean_axis, slide_weight)
	var bank := turn_side * (turn_remaining / TURN_DURATION) * smoothstep(0.65, 3.8, net_speed)
	net_bank = lerpf(net_bank, bank if net_grounded else 0.0, 1.0 - exp(-27.0 * delta))
	if input_enabled and not grounded and net_grounded and impact_speed > 2.5:
		landing_impulse = clampf(impact_speed * 0.0105, 0.03, 0.085)


func _lean_offset(axis: float) -> Vector3:
	return Vector3.RIGHT.rotated(Vector3.UP, net_yaw) * LEAN_DISTANCE * axis - Vector3.UP * 0.055 * absf(axis)


# Recheck the replicated lean on each peer. The view and the tracked
# helmet use the same bounded displacement, including beside cover.
func _clear_lean(axis: float) -> float:
	if is_zero_approx(axis) or not is_inside_tree() or not is_finite(net_yaw):
		return 0.0
	var shape := PhysicsShapeQueryParameters3D.new()
	shape.shape = lean_clearance
	shape.collision_mask = 1
	shape.transform.origin = arena_position() + Vector3.UP * (inventory_eye_height() - 0.06)
	shape.motion = _lean_offset(axis)
	var space := get_world_3d().direct_space_state
	if not space.intersect_shape(shape, 1).is_empty():
		return 0.0
	return axis * space.cast_motion(shape)[0]


func _reset_mobility() -> void:
	slide_left = 0.0
	lean_axis = 0.0
	slide_weight = 0.0
	net_mobility = Vector2.ZERO


func _set_traversal(mode: int) -> void:
	if traversal == mode:
		return
	_reset_mobility()
	traversal = mode as Traversal.Mode
	traversal_age = 0.0
	if is_multiplayer_authority():
		net_traversal = Vector2(mode, 0.0)
		if mode == Traversal.Mode.NONE:
			stand_buffer = 0.0
			camera_return = 0.91
		elif mode == Traversal.Mode.ROLL:
			roll_started.emit()
	_set_stance()


func _sync_traversal(delta: float) -> void:
	if not net_traversal.is_finite():
		_set_traversal(Traversal.Mode.NONE)
		return
	var mode := clampi(roundi(net_traversal.x), Traversal.Mode.NONE, Traversal.Mode.RISE)
	var age := clampf(net_traversal.y, 0.0, 60.0)
	if traversal != mode:
		_set_traversal(mode)
		traversal_age = age
	elif mode != Traversal.Mode.NONE:
		traversal_age = minf(traversal_age + delta, age + 0.055)
	traversal_facing = net_body_yaw


func _step_traversal(delta: float, jump_press: bool) -> void:
	if jump_press and traversal in [Traversal.Mode.DIVE, Traversal.Mode.SETTLE, Traversal.Mode.DOWN]:
		stand_buffer = 0.37
	else:
		stand_buffer = maxf(stand_buffer - delta, 0.0)
	traversal_age = minf(traversal_age + delta, 60.0)
	var speed := 0.0
	match traversal:
		Traversal.Mode.ROLL:
			var progress := Traversal.clock(traversal, traversal_age)
			speed = lerpf(5.2, 0.45, smoothstep(0.25, 0.98, progress))
		Traversal.Mode.DIVE:
			speed = lerpf(DIVE_PUSH, DIVE_COAST, smoothstep(0.10, 0.95, Traversal.clock(traversal, traversal_age)))
		Traversal.Mode.SETTLE:
			speed = DIVE_COAST * (1.0 - smoothstep(0.0, Traversal.SETTLE_TIME, traversal_age))
		Traversal.Mode.DOWN:
			if stand_buffer > 0.0 and is_on_floor():
				stand_buffer = 0.0
				if _place_for_rise():
					_set_traversal(Traversal.Mode.RISE)
		Traversal.Mode.RISE:
			if not _has_standing_clearance():
				_set_traversal(Traversal.Mode.DOWN)
	_set_stance()
	blast_drift = blast_drift.move_toward(Vector2.ZERO, 12.0 * delta)
	applied_drift = blast_drift
	velocity.x = traversal_stride.x * speed + applied_drift.x
	velocity.z = traversal_stride.z * speed + applied_drift.y
	velocity.y = minf(velocity.y, 0.0) - GRAVITY * delta if traversal != Traversal.Mode.DIVE else velocity.y - GRAVITY * delta
	move_and_slide()
	var landed := is_on_floor()
	match traversal:
		Traversal.Mode.ROLL:
			if traversal_age >= Traversal.ROLL_TIME:
				if _has_standing_clearance():
					_set_traversal(Traversal.Mode.NONE)
				else:
					_set_traversal(Traversal.Mode.DOWN)
		Traversal.Mode.DIVE:
			# A second press just before touchdown still shows the dive before impact.
			if landed and traversal_age >= Traversal.DIVE_POSE_TIME:
				_set_traversal(Traversal.Mode.SETTLE)
		Traversal.Mode.SETTLE:
			if traversal_age >= Traversal.SETTLE_TIME:
				_set_traversal(Traversal.Mode.DOWN)
		Traversal.Mode.RISE:
			if not _has_standing_clearance():
				_set_traversal(Traversal.Mode.DOWN)
			elif traversal_age >= Traversal.RISE_TIME:
				_set_traversal(Traversal.Mode.NONE)
	net_traversal = Vector2(traversal, traversal_age)
	net_position = position
	net_yaw = look_yaw
	net_pitch = look_pitch
	net_body_yaw = traversal_facing
	net_motion = get_real_velocity()
	net_speed = Vector2(net_motion.x, net_motion.z).length()
	net_sprinting = false
	net_grounded = landed
	net_vertical_speed = net_motion.y if not landed else 0.0
	net_bank = 0.0


# After a short low stance can approach nearer than the standing capsule,
# search only adjacent supported positions. Never grow the capsule in
# place into a wall, or sweep the prone body through solid geometry.
func _place_for_rise() -> bool:
	if _has_standing_clearance():
		return true
	var space := get_world_3d().direct_space_state
	var basis_yaw := Basis(Vector3.UP, traversal_facing)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = collider.shape
	query.collision_mask = collision_mask
	query.exclude = [get_rid()]
	query.transform.origin = global_position + Vector3.UP * (collider.position.y + 0.021)
	var heading := [Vector3.BACK, Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD,
		Vector3(1, 0, 1), Vector3(-1, 0, 1), Vector3(1, 0, -1), Vector3(-1, 0, -1)]
	for distance: float in [0.11, 0.19, 0.27]:
		for direction: Vector3 in heading:
			var offset := basis_yaw * direction.normalized() * distance
			var at := global_position + offset
			var support := space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.08,
				at + Vector3.DOWN * 0.14, collision_mask, [get_rid()]))
			if support.is_empty() or support.normal.y < 0.66:
				continue
			offset.y = support.position.y + safe_margin * 1.5 - global_position.y
			if not _standing_clear_at(global_position + offset):
				continue
			query.motion = offset
			if space.cast_motion(query)[0] < 0.995:
				continue
			global_position += offset
			return true
	return false


func _show_traversal() -> void:
	var base := Transform3D(Basis(Vector3.UP, traversal_facing), global_position)
	var frame := Traversal.frame(traversal, traversal_age, base, pose.rest)
	var turn := Vector2(clampf(angle_difference(traversal_facing, net_yaw), -0.75, 0.75),
		clampf(net_pitch, -0.35, 0.48))
	if traversal == Traversal.Mode.ROLL:
		turn *= 0.15
	pose.apply_frame(frame, turn)


# Turning on the elbows: the body follows the view once it leaves a comfortable range.
func _turn_on_elbows(delta: float) -> void:
	var offset := angle_difference(body_heading, look_yaw)
	if absf(offset) > Prone.TURN_FOLLOW and input_enabled and not critical:
		var step := signf(offset) * minf(absf(offset) - Prone.TURN_FOLLOW * 0.5, Prone.TURN_RATE * delta)
		body_heading = wrapf(body_heading + step, -PI, PI)
	net_body_yaw = body_heading
	net_grounded = true
	net_speed = 0.0
	net_motion = Vector3.ZERO
	net_position = position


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
	_sound_cues(delta)
	impact_age += delta
	if critical:
		critical_age += delta
		if critical_ground_age >= 0.0:
			critical_ground_age += delta
	if vision:
		vision.present(Damage.vision_dim(blood_loss), critical_age, critical_ground_age)
	stagger = stagger.lerp(Vector2.ZERO, 1.0 - exp(-9.0 * delta))
	if posture != Posture.UPRIGHT:
		_display_physical_pose(delta)
		_update_held(delta)
		_update_wounds()
		return
	pose.lean_axis = lean_axis
	pose.slide_weight = slide_weight
	pose.aim_weight = sight_weight
	if is_multiplayer_authority():
		pose.update_pose(delta, net_body_yaw, rotation.y, look_pitch, net_speed, net_grounded,
			net_vertical_speed, net_bank, stagger, crouched)
		if traversal != Traversal.Mode.NONE:
			_show_traversal()
		if camera:
			_update_camera(delta)
	else:
		_update_remote_model(delta)
		if traversal != Traversal.Mode.NONE:
			_show_traversal()
	_update_held(delta)
	_update_wounds()


# Hand animation stays punchy. Camera motion can be switched completely off;
# host gameplay dispersion is independent of this comfort preference.
static func shot_motion(kick: float, twist: float, sight: float, shake: float) -> Vector2:
	return Vector2(twist * 0.0055, 0.023) * kick * lerpf(1.0, 0.46, sight) * minf(1.0, shake * 2.0)


func _update_camera(delta: float) -> void:
	var look_blend := 1.0 - exp(-27.0 * delta)
	var kick := ItemMotion.kick_at(pistol_age) * shot_recoil
	shot_turn = shot_motion(kick, pistol_twist, sight_weight, camera_shake)
	view_yaw = wrapf(lerp_angle(view_yaw, look_yaw, look_blend), -PI, PI)
	view_pitch = lerpf(view_pitch, look_pitch, look_blend)

	var step_speed := net_speed if input_enabled and net_grounded and Limbs.supports(limb_mask) > 0 else 0.0
	step_speed *= 1.0 - slide_weight
	var run_amount := smoothstep(WALK_SPEED, SPRINT_SPEED, step_speed)
	var target_bob := smoothstep(0.10, WALK_SPEED, step_speed) * lerpf(0.021, 0.0336, run_amount)
	gait_amount = lerpf(gait_amount, target_bob, 1.0 - exp(-13.0 * delta))
	if step_speed > 0.10:
		gait_phase = fposmod(gait_phase + TAU * step_speed * 0.25 * delta, TAU)

	var lateral_speed := absf(net_motion.dot(Vector3.RIGHT.rotated(Vector3.UP, view_yaw)))
	var strafe := smoothstep(0.15, WALK_SPEED, lateral_speed) if step_speed > 0.10 else 0.0
	strafe_weight = lerpf(strafe_weight, strafe, 1.0 - exp(-10.0 * delta))
	var sway := sin(gait_phase)
	var rise := -cos(gait_phase * 2.0) * gait_amount
	landing_dip = lerpf(landing_dip, landing_impulse, 1.0 - exp(-32.0 * delta))
	landing_impulse *= exp(-11.0 * delta)
	camera_bank = lerpf(camera_bank, net_bank if input_enabled else 0.0, 1.0 - exp(-24.0 * delta))

	var shake := camera_shake * (1.0 - 0.80 * sight_weight)
	var camera_origin := previous_position.lerp(global_position, Engine.get_physics_interpolation_fraction())
	var sideways := Vector3.RIGHT.rotated(Vector3.UP, view_yaw) * (sway * gait_amount * (0.53 + 0.37 * strafe_weight) - camera_bank * 0.023)
	eye_height = lerpf(eye_height, inventory_eye_height(), 1.0 - exp(-16.0 * delta))
	if crouched:
		eye_height = minf(eye_height, inventory_eye_height() + 0.045)
	blast_feedback.advance(delta)
	_update_shock_fov(delta)
	camera.fov = aimed_fov()
	throw_recoil = move_toward(throw_recoil, 0.0, delta * 5.2)
	var height := eye_height + shake * (rise - landing_dip - absf(camera_bank) * 0.022)
	var roll := -sway * gait_amount * (0.65 + 0.37 * strafe_weight) * (1.0 - absf(camera_bank)) + deg_to_rad(3.0) * camera_bank
	var shock_offset := Basis(Vector3.UP, view_yaw) * blast_feedback.displacement
	var target_position := camera_origin + Vector3.UP * height + (sideways + shock_offset) * shake + _lean_offset(lean_axis)
	var look_angles := Vector3(view_pitch + shot_turn.y, view_yaw + shot_turn.x, 0.0)
	var camera_motion := Vector3(-landing_dip * 0.43 + throw_recoil * 0.025 + stagger.x * 0.45,
		0.0, roll + stagger.y * 0.44 + pistol_twist * kick * 0.005 * camera_shake)
	var target_rotation := look_angles + shake * (camera_motion + blast_feedback.rotation_kick + _point_camera_kick())
	target_rotation.z -= deg_to_rad(10.0) * lean_axis + deg_to_rad(4.0) * slide_weight * shake
	if traversal != Traversal.Mode.NONE:
		var stunt := Traversal.camera_values(traversal, traversal_age)
		if traversal == Traversal.Mode.RISE and crouched:
			stunt.x -= CROUCH_DROP * Traversal.clock(traversal, traversal_age)
		var heading := Vector3.FORWARD.rotated(Vector3.UP, traversal_facing)
		var offset := heading * clampf((1.57 - stunt.x) * 0.12, 0.0, 0.16)
		# Keep the optics inside the collision envelope even beside walls.
		var eye_offset := offset + Vector3.UP * stunt.x
		var wall := get_world_3d().direct_space_state.intersect_ray(
			PhysicsRayQueryParameters3D.create(camera_origin + Vector3.UP * 0.17, camera_origin + eye_offset, 1))
		target_position = camera_origin + eye_offset if wall.is_empty() else wall.position + wall.normal * 0.048
		target_rotation.x = clampf(view_pitch + stunt.y * camera_shake, -1.32, 1.32)
		target_rotation.z = stunt.z * camera_shake
	camera_return *= exp(-12.0 * delta)
	var blend := (1.0 - exp(-27.0 * delta)) if traversal != Traversal.Mode.NONE else 1.0 - camera_return
	view_xform.origin = view_xform.origin.lerp(target_position, blend)
	view_xform.basis = view_xform.basis.slerp(Basis.from_euler(target_rotation), blend).orthonormalized()
	_place_camera(delta)


# Only unscoped items use the older camera narrowing. A rifle scope zooms its glass only.
func aimed_fov() -> float:
	var narrowing := 0.0 if Catalog.has_scope(held_kind, held_optic) or (Catalog.uses_dot(held_kind, held_optic) and not third_person) else AIM_NARROWING * sight_weight
	return maxf(24.0, base_fov - narrowing - shock_fov + 5.0 * slide_weight * (1.0 - sight_weight))


func _update_shock_fov(delta: float) -> void:
	var target := 11.0 * camera_shake * smoothstep(0.12, 1.0, blast_feedback.impairment) if not critical else 0.0
	shock_fov = lerpf(shock_fov, target, 1.0 - exp(-delta * (10.0 if target > shock_fov else 5.0)))
	if shock_fov < 0.01:
		shock_fov = 0.0


func set_camera_shake(value: float) -> void:
	camera_shake = clampf(value, 0.0, 1.0) if is_finite(value) else DEFAULT_CAMERA_SHAKE
	if camera_shake == 0.0:
		shock_fov = 0.0


func set_base_fov(value: float) -> void:
	base_fov = clampf(roundf(value), MIN_FOV, MAX_FOV)
	if not camera:
		return
	camera.fov = aimed_fov() if posture == Posture.UPRIGHT or posture == Posture.PRONE else base_fov
	# Keep hands and items where they sit at the default angle: scaling the
	# view model across the screen axes matches the projection of 77°.
	var spread := tan(deg_to_rad(base_fov) * 0.5) / tan(deg_to_rad(DEFAULT_FOV) * 0.5)
	held_view.scale = Vector3(spread, spread, 1.0)


func _update_remote_model(delta: float) -> void:
	if net_life != arena_life or net_body_epoch != body_epoch:
		return
	var pose_blend := 1.0 - exp(-14.0 * delta)
	position = position.lerp(net_position, pose_blend)
	# Track the time represented by the displayed root with the same blend.
	if net_pose_tick > 0:
		if displayed_pose_tick == 0.0:
			displayed_pose_tick = float(net_pose_tick)
		displayed_pose_tick = lerpf(displayed_pose_tick, float(net_pose_tick), pose_blend)
	rotation.y = wrapf(lerp_angle(rotation.y, net_yaw, pose_blend), -PI, PI)
	display_bank = lerpf(display_bank, clampf(net_bank, -1.0, 1.0), pose_blend)
	pose.update_pose(delta, net_body_yaw, rotation.y, clampf(net_pitch, -MAX_PITCH, MAX_PITCH),
		clampf(net_speed, 0.0, SPRINT_SPEED), net_grounded, net_vertical_speed, display_bank, stagger, net_crouched)


func inventory_eye_height() -> float:
	return EYE_HEIGHT - stance_drop()


func present_item(data: Dictionary) -> void:
	if int(data.serial) < held_serial:
		return
	if int(data.serial) != held_serial:
		held_age = data.age
		cue_age = held_age
	held_serial = data.serial
	held_optic = int(data.get("optic", -1))
	held_kind = data.kind
	held_phase = data.phase
	held_aim = data.aim
	held_magazine = int(data.get("mag", Catalog.MAG_LOADED | Catalog.MAG_HAD))


func firing_hand() -> int:
	return Prone.gun_hand(limb_mask) if posture == Posture.PRONE else Limbs.throwing_hand(limb_mask)


func has_two_hands() -> bool:
	return Limbs.loss(limb_mask, Limbs.Limb.LEFT_ARM) == Limbs.Loss.INTACT 		and Limbs.loss(limb_mask, Limbs.Limb.RIGHT_ARM) == Limbs.Loss.INTACT


func wants_item_sight() -> bool:
	return input_enabled and not net_sprinting and (posture == Posture.PRONE or is_on_floor()) and can_use_items() and Catalog.is_firearm(held_kind) \
		and held_phase == Catalog.Phase.READY and Controls.held("weapon_aim")


func head_concussion() -> void:
	if camera and blast_feedback:
		blast_feedback.begin_head_impact()


func point_flinch(impulse: Vector3) -> void:
	if pose and posture == Posture.UPRIGHT:
		var body_local := Basis(Vector3.UP, net_body_yaw).inverse() * impulse
		pose.hit_react(body_local.normalized(), body_local.length() / 2.45)
	if not camera:
		return
	var local := Basis(Vector3.UP, view_yaw).inverse() * impulse
	impact_turn = Vector3(-local.z * 0.034 - local.y * 0.025, local.x * 0.018, -local.x * 0.053)
	impact_age = 0.0


func _point_camera_kick() -> Vector3:
	if impact_age >= 0.26:
		return Vector3.ZERO
	var attack := sin(minf(impact_age / 0.034, 1.0) * PI * 0.5)
	return impact_turn * attack * exp(-impact_age * 14.0) * cos(impact_age * 25.0)



func pistol_kick(recoil := 0.0, kind := Catalog.Kind.NONE) -> void:
	pistol_age = 0.0
	last_shot_kind = held_kind if kind == Catalog.Kind.NONE else kind
	pistol_twist = -pistol_twist
	shot_recoil = recoil


func _update_held(delta: float) -> void:
	cue_age = held_age
	held_age += delta
	_item_cues()
	pistol_age += delta
	# Don't replay a residual pulse on a newly selected prop.
	var kick := ItemMotion.kick_at(pistol_age) if held_kind == last_shot_kind else 0.0
	var hand := firing_hand()
	var can_present := can_hold(held_kind)
	var show_item := can_present and held_phase != Catalog.Phase.EMPTY
	var aiming := wants_item_sight() if camera else held_aim and net_grounded
	sight_weight = move_toward(sight_weight, 1.0 if show_item and aiming else 0.0, delta / Catalog.aim_seconds(held_kind, held_optic))
	var stay_ready := (mobile_fire or is_passenger()) and Catalog.is_firearm(held_kind)
	lower_weight = lerpf(lower_weight, 1.0 if not stay_ready and (net_sprinting or not net_grounded) else 0.0, 1.0 - exp(-17.0 * delta))
	var view := ItemMotion.carry(held_kind, held_phase, held_age, hand, sin(gait_phase) * gait_amount,
		sight_weight, kick * shot_recoil * (1.0 if has_two_hands() else 1.25), lower_weight, pistol_twist, held_optic)
	var weight := Catalog.carry_weight(held_phase, held_age)
	var shot_age := pistol_age if held_kind == last_shot_kind else 999.0
	pose.present_item(held_kind, view, hand, show_item, weight, held_phase, held_age, kick, held_magazine, shot_age, held_optic)
	if held_view:
		# First-person hands only; in third person the body model shows the item.
		var first_person := not third_person and boom_weight < 0.5
		if first_person and traversal != Traversal.Mode.NONE:
			optic.deactivate()
			held_view.present_traversal(traversal, traversal_age, limb_mask)
			return
		var scoped := Catalog.has_scope(held_kind, held_optic)
		var scoped_first_person := first_person and scoped
		var hands := Optic.align_view(view, sight_weight, Catalog.RIFLE_SIGHT_GRIP) if scoped_first_person else view
		held_view.present(held_kind, _sway_hands(hands, delta), hand, has_two_hands(), show_item and first_person, held_phase, held_age, kick, held_magazine, shot_age, held_optic)
		if held_kind == Catalog.Kind.RIFLE:
			held_view.set_optic_stock_visible(not first_person or sight_weight < 0.54)
		if scoped_first_person and show_item and aiming and sight_weight > 0.70:
			optic.present(camera, held_view.item, shot_eye(), aim_look(), smoothstep(0.70, 0.93, sight_weight))
		elif first_person and Catalog.uses_dot(held_kind, held_optic) and show_item and aiming and sight_weight > 0.67:
			optic.present_collimator(camera, held_view.item, shot_eye(), aim_look(), smoothstep(0.67, 0.96, sight_weight))
		else:
			optic.deactivate()



func set_critical(headshot: bool, age: float) -> void:
	if critical:
		return
	_reset_mobility()
	critical = true
	critical_age = age
	net_sprinting = false
	net_crouched = false
	if headshot and age == 0.0 and blast_feedback:
		blast_feedback.begin(0.20, {})


func is_passenger() -> bool:
	return shoulder_carried or dragged_by_ally


func is_carrier() -> bool:
	return shoulder_carrying or (carrying_pilot and transport_partner != 0)


func can_use_items() -> bool:
	if critical or traversal != Traversal.Mode.NONE:
		return false
	if is_passenger():
		return Limbs.throwing_hand(limb_mask) >= 0
	if carrying_pilot and not is_carrier():
		return false
	if posture == Posture.PRONE:
		return Prone.gun_hand(limb_mask) >= 0
	return posture == Posture.UPRIGHT and Limbs.supports(limb_mask) > 0 and Limbs.throwing_hand(limb_mask) >= 0


func can_heal_while_carried() -> bool:
	return is_passenger() and can_use_items()


func can_hold(kind: int) -> bool:
	if not can_use_items():
		return false
	if is_carrier() or is_passenger():
		return kind in Catalog.SECONDARY or (is_passenger() and kind == Catalog.Kind.MEDKIT)
	return posture != Posture.PRONE or Catalog.usable_prone(kind)


func apply_orb(motion: Vector3) -> void:
	if not motion.is_finite() or posture != Posture.UPRIGHT or critical or motion.is_zero_approx():
		return
	slide_left = 0.0
	blast_drift = (blast_drift + Vector2(motion.x, motion.z)).limit_length(10.0)
	if motion.y > 0.1:
		controlled_jump = true
		velocity.y = maxf(velocity.y, minf(motion.y, 8.2))


func soft_ricochet() -> void:
	if blast_feedback and not critical:
		blast_feedback.begin(0.05, {})


func receive_impact(impulse: Vector3, strength: float, echo: Dictionary, use_character: bool) -> void:
	if use_character:
		var local := Basis(Vector3.UP, net_body_yaw).inverse() * impulse
		stagger += Vector2(-local.z, -local.x).limit_length(7.5) * 0.045
		stagger = stagger.limit_length(0.36)
		if is_multiplayer_authority():
			blast_drift = (blast_drift + Vector2(impulse.x, impulse.z)).limit_length(10.0)
			if not net_grounded:
				velocity.y += impulse.y * 0.45
	if blast_feedback:
		blast_feedback.begin(strength, echo)


func set_body_phase(epoch: int, mode: int, frame: Array[Transform3D], at: Vector3, facing: float) -> void:
	if epoch < body_epoch:
		return
	_reset_mobility()
	displayed_pose_tick = 0.0
	controlled_jump = false
	_set_traversal(Traversal.Mode.NONE)
	if mode == Posture.UPRIGHT:
		posture = mode
		physical_frame.clear()
		target_frame.clear()
		pose.restore_rest()
		global_position = at
		previous_position = at
		net_position = at
		rotation.y = facing
		net_body_yaw = facing
		look_yaw = facing
		net_yaw = facing
		net_speed = 0.0
		net_motion = Vector3.ZERO
		net_grounded = true
		camera_return = 0.92
		if frame.size() == Limbs.PART_COUNT:
			pose.apply_frame(frame, Vector2.ZERO)
		_set_stance()
	elif mode == Posture.PRONE:
		if physical_frame.size() != Limbs.PART_COUNT:
			physical_frame = frame.duplicate()
		posture = mode
		target_frame = frame.duplicate()
		global_position = at
		previous_position = at
		net_position = at
		rotation.y = 0.0
		body_heading = facing
		net_body_yaw = facing
		net_grounded = true
		net_speed = 0.0
		net_motion = Vector3.ZERO
		prone_raise = 0.0
		collider.set_deferred("disabled", true)
	else:
		if posture == Posture.UPRIGHT:
			body_heading = facing
			physical_frame = frame.duplicate()
		posture = mode
		target_frame = frame.duplicate()
		collider.set_deferred("disabled", true)
	velocity = Vector3.ZERO
	blast_drift = Vector2.ZERO
	applied_drift = Vector2.ZERO
	body_epoch = epoch
	if is_multiplayer_authority():
		net_body_epoch = epoch
	settled_body = false
	pose.support_locked = posture == Posture.PRONE
	pose.set_loadout(limb_mask, charge_selected and posture == Posture.UPRIGHT)


func queue_body_frame(epoch: int, frame: Array[Transform3D], settled: bool) -> void:
	if epoch == body_epoch and posture != Posture.UPRIGHT:
		target_frame = frame
		settled_body = settled


func arena_frame() -> Array[Transform3D]:
	var frame := pose.frame()
	if posture == Posture.UPRIGHT and not is_multiplayer_authority() and net_life == arena_life:
		var correction := net_position - global_position
		for index in range(frame.size()):
			frame[index].origin += correction
	return frame


func _display_physical_pose(delta: float) -> void:
	if posture == Posture.PRONE:
		_display_prone(delta)
		return
	if target_frame.size() != Limbs.PART_COUNT:
		return
	var blend := 1.0 - exp(-24.0 * delta)
	for part in range(target_frame.size()):
		physical_frame[part] = physical_frame[part].interpolate_with(target_frame[part], blend)
	var yaw := look_yaw if is_multiplayer_authority() else net_yaw
	var pitch := look_pitch if is_multiplayer_authority() else net_pitch
	var turn := Vector2(clampf(angle_difference(body_heading, yaw), -1.02, 1.02),
		clampf(pitch, -0.75, 0.65))
	if critical:
		turn = Vector2.ZERO
	if settled_body:
		# Neck flexion gives a resting pilot a view out into the room.
		turn.y = clampf(turn.y + physical_frame[Limbs.Part.HEAD].basis.z.y * 0.42, -0.94, 0.91)
	pose.apply_frame(physical_frame, turn if settled_body else turn * 0.18)
	if not camera:
		return
	blast_feedback.advance(delta)
	_update_shock_fov(delta)
	camera.fov = lerpf(camera.fov, maxf(24.0, base_fov - shock_fov), blend)
	shot_turn = Vector2.ZERO
	var helmet := pose.parts[Limbs.Part.HEAD].global_transform
	if is_passenger() and not critical:
		# Follow the carried helmet, not the avatar's root at the pickup
		# position. Keep the horizon upright even if the body is sideways.
		view_yaw = yaw
		view_pitch = pitch
		shot_turn = shot_motion(ItemMotion.kick_at(pistol_age) * shot_recoil,
			pistol_twist, sight_weight, camera_shake)
		var heading := Basis.from_euler(Vector3(pitch + shot_turn.y, yaw + shot_turn.x, 0.0))
		view_xform.origin = shot_eye()
		view_xform.basis = heading
		_place_camera(delta)
		return
	# Keep control relative to the resting helmet, with less roll during the tumble.
	# Network-interpolated ragdoll transforms can carry tiny basis drift.
	var helmet_rotation := helmet.basis.orthonormalized()
	var desired := helmet_rotation if settled_body or critical else Basis.from_euler(Vector3(pitch * 0.45, yaw, 0)).slerp(helmet_rotation, 0.40)
	var gaze := -desired.z
	if settled_body and absf(gaze.y) < 0.98:
		desired = desired.slerp(Basis.looking_at(gaze, Vector3.UP), 0.32).orthonormalized()
	var eye := helmet * Vector3(0, 0.157, -0.18)
	eye.y = maxf(0.085, eye.y)
	var origin := helmet * Vector3(0, 0.14, 0.0)
	var query := PhysicsRayQueryParameters3D.create(origin, eye, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		eye = hit.position + hit.normal * 0.045
	view_xform.origin = view_xform.origin.lerp(eye + desired * blast_feedback.displacement * camera_shake, blend)
	var horizon := Basis.from_euler(Vector3(pitch * 0.50, yaw, 0.0))
	var camera_basis := horizon.slerp(desired, lerpf(0.20, 1.0, camera_shake)).orthonormalized()
	camera_basis *= Basis.from_euler((blast_feedback.rotation_kick + _point_camera_kick()) * camera_shake)
	view_xform.basis = view_xform.basis.orthonormalized().slerp(camera_basis.orthonormalized(), blend).orthonormalized()
	_place_camera(delta)


func _display_prone(delta: float) -> void:
	if not is_multiplayer_authority():
		body_heading = net_body_yaw
	var showing := Catalog.usable_prone(held_kind) and held_phase != Catalog.Phase.EMPTY and can_use_items()
	prone_raise = lerpf(prone_raise, Catalog.carry_weight(held_phase, held_age) if showing else 0.0, 1.0 - exp(-10.0 * delta))
	target_frame = Prone.frame(Transform3D(Basis(Vector3.UP, body_heading), global_position), pose.rest, limb_mask, prone_raise)
	if physical_frame.size() != Limbs.PART_COUNT:
		physical_frame = target_frame.duplicate()
	var blend := 1.0 - exp(-18.0 * delta)
	for part in range(target_frame.size()):
		physical_frame[part] = physical_frame[part].interpolate_with(target_frame[part], blend)
	var yaw := look_yaw if is_multiplayer_authority() else net_yaw
	var pitch := look_pitch if is_multiplayer_authority() else net_pitch
	var turn := Vector2(clampf(angle_difference(body_heading, yaw), -Prone.MAX_TURN, Prone.MAX_TURN),
		clampf(pitch, Prone.PITCH_DOWN, Prone.PITCH_UP))
	if critical:
		turn = Vector2.ZERO
	pose.support_locked = true
	pose.apply_frame(physical_frame, turn)
	if not camera:
		return
	blast_feedback.advance(delta)
	_update_shock_fov(delta)
	view_yaw = yaw
	view_pitch = pitch
	camera.fov = aimed_fov()
	var kick := ItemMotion.kick_at(pistol_age) * shot_recoil
	shot_turn = shot_motion(kick, pistol_twist, sight_weight, camera_shake)
	var eye := shot_eye()
	var origin := pose.parts[Limbs.Part.HEAD].global_position
	var query := PhysicsRayQueryParameters3D.create(origin, eye, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		eye = hit.position + hit.normal * 0.045
	var view := Basis.from_euler(Vector3(pitch + shot_turn.y, yaw + shot_turn.x, pistol_twist * kick * 0.005 * camera_shake))
	view_xform.origin = view_xform.origin.lerp(eye + view * blast_feedback.displacement * camera_shake, blend)
	view_xform.basis = view_xform.basis.slerp(view * Basis.from_euler((blast_feedback.rotation_kick + _point_camera_kick()) * camera_shake), blend).orthonormalized()
	_place_camera(delta)


# Where the eyes are for aiming: the helmet when lying on the elbows, the
# standing or kneeling eye height otherwise.
func shot_eye() -> Vector3:
	if is_passenger() and posture == Posture.RAGDOLL:
		var head := pose.parts[Limbs.Part.HEAD].global_position
		var point := head + Vector3.UP * .12
		var hit := get_world_3d().direct_space_state.intersect_ray(
			PhysicsRayQueryParameters3D.create(head, point, 1))
		if not hit.is_empty():
			return hit.position + hit.normal * .025
		return point
	if posture == Posture.PRONE:
		return Prone.eye(pose.parts[Limbs.Part.HEAD].global_transform)
	return arena_position() + Vector3.UP * inventory_eye_height() + _lean_offset(lean_axis)


func _set_stance() -> void:
	var shape := collider.shape as CapsuleShape3D
	var height := STANDING_HEIGHT - stance_drop()
	shape.radius = CAPSULE_RADIUS
	if traversal != Traversal.Mode.NONE:
		shape.radius = 0.24
		match traversal:
			Traversal.Mode.ROLL: height = 0.68
			Traversal.Mode.RISE: height = lerpf(0.58, height, smoothstep(0.20, 1.0, Traversal.clock(traversal, traversal_age)))
			_: height = 0.58
	shape.height = height
	collider.position.y = height * 0.5
	collider.set_deferred("disabled", posture != Posture.UPRIGHT)


func stance_drop() -> float:
	return maxf(Limbs.height_drop(limb_mask), CROUCH_DROP if crouched else 0.0)


func _set_crouched(value: bool) -> void:
	if crouched != value:
		crouched = value
		_set_stance()


func _has_standing_clearance() -> bool:
	return _standing_clear_at(global_position)


func _standing_clear_at(at: Vector3) -> bool:
	standing_clearance.height = STANDING_HEIGHT - Limbs.height_drop(limb_mask)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = standing_clearance
	query.collision_mask = collision_mask
	query.exclude = [get_rid()]
	# Lift the test capsule slightly to avoid treating floor contact as an obstruction.
	query.transform.origin = at + Vector3.UP * (standing_clearance.height * 0.5 + safe_margin * 2.0)
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()



func _sync_wounds(old: int, mask: int, renewed: bool) -> void:
	for limb in range(Limbs.COUNT):
		if not renewed and Limbs.loss(old, limb) == Limbs.loss(mask, limb):
			continue
		if wound_emitters.has(limb):
			var previous := wound_emitters[limb]
			remove_child(previous)
			previous.queue_free()
			wound_emitters.erase(limb)
		if Limbs.loss(mask, limb) != Limbs.Loss.INTACT and Limbs.loss(mask, limb) != Limbs.loss(sealed_stump_mask, limb):
			var wound := Node3D.new()
			wound.top_level = true
			add_child(wound)
			wound.global_position = pose.wound_position(limb)
			wound_emitters[limb] = wound
			Blood.add_drips(wound)


func active_bleed_rate() -> float:
	return Damage.bleed_rate(limb_mask, punctures.bleeding_count(), sealed_stump_mask)


func apply_medkit_wounds(mask: int, treated_id: int) -> void:
	punctures.treat_through(treated_id)
	if sealed_stump_mask == mask:
		return
	sealed_stump_mask = mask
	_sync_wounds(limb_mask, limb_mask, true)


func _update_wounds() -> void:
	for limb in wound_emitters:
		wound_emitters[limb].global_position = pose.wound_position(limb)



func apply_arena_state(mask: int, life: int, held: bool) -> void:
	var old := limb_mask
	var renewed := life > arena_life
	limb_mask = mask
	charge_selected = held
	if renewed:
		arena_life = life
		displayed_pose_tick = 0.0
		posture = Posture.UPRIGHT
		controlled_jump = false
		_set_traversal(Traversal.Mode.NONE)
		pose.support_locked = false
		prone_raise = 0.0
		body_epoch = 0
		net_body_epoch = 0
		physical_frame.clear()
		target_frame.clear()
		settled_body = false
		stagger = Vector2.ZERO
		camera_return = 0.0
		held_kind = Catalog.Kind.NONE
		held_phase = Catalog.Phase.EMPTY
		held_serial = -1
		held_aim = false
		net_sprinting = false
		_reset_mobility()
		slide_cooldown = 0.0
		net_crouched = false
		crouched = false
		sight_weight = 0.0
		lower_weight = 0.0
		pistol_age = 10.0
		shot_recoil = 0.0
		shot_turn = Vector2.ZERO
		impact_age = 2.0
		impact_turn = Vector3.ZERO
		punctures.clear()
		sealed_stump_mask = 0
		part_severity = PackedFloat32Array()
		blood_loss = 0.0
		critical = false
		critical_age = -1.0
		critical_ground_age = -1.0
		net_motion = Vector3.ZERO
		pose.restore_rest()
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
		strafe_weight = 0.0
		carrying_pilot = false
		dragged_by_ally = false
		transport_partner = 0
		shoulder_carrying = false
		shoulder_carried = false
		shock_fov = 0.0
		camera_bank = 0.0
		display_bank = 0.0
		if blast_feedback:
			blast_feedback.clear()
			vision.present(0.0, -1.0, -1.0)
			camera.global_position = global_position + Vector3.UP * EYE_HEIGHT
			camera.global_rotation = Vector3(0.0, view_yaw, 0.0)
			view_xform = camera.global_transform
			boom_length = 0.0
			camera.fov = base_fov
	_set_stance()
	pose.set_loadout(mask, held and posture == Posture.UPRIGHT)
	_sync_wounds(old, mask, renewed)
	punctures.set_mask(mask)


func arena_position() -> Vector3:
	if posture != Posture.UPRIGHT and not physical_frame.is_empty():
		return physical_frame[Limbs.Part.PELVIS].origin
	return global_position if is_multiplayer_authority() or net_life != arena_life or net_body_epoch != body_epoch else net_position



# --- third-person view ---

func set_third_person(enabled: bool) -> void:
	third_person = enabled
	_update_visibility()


func _update_visibility() -> void:
	if not camera:
		return
	# The own body shows once the camera is clear of the helmet.
	model.visible = third_person and boom_length > 0.55


func _place_camera(delta: float) -> void:
	var use_boom := third_person and not critical
	boom_weight = lerpf(boom_weight, 1.0 if use_boom else 0.0, 1.0 - exp(-11.0 * delta))
	if not use_boom and boom_weight < 0.002:
		boom_weight = 0.0
	if boom_weight <= 0.0:
		boom_length = 0.0
		camera.global_transform = view_xform
		_update_visibility()
		return
	var offset := view_xform.basis * BOOM_OFFSET.lerp(BOOM_AIM_OFFSET, sight_weight)
	var wanted := offset.length() * boom_weight
	var free := _boom_room(view_xform.origin, offset.normalized() * wanted)
	# Pull in at once when a wall is in the way, ease back out afterwards.
	if free < boom_length:
		boom_length = free
	else:
		boom_length = lerpf(boom_length, free, 1.0 - exp(-7.0 * delta))
	camera.global_transform = Transform3D(view_xform.basis, view_xform.origin + offset.normalized() * boom_length)
	_update_visibility()


func _boom_room(origin: Vector3, motion: Vector3) -> float:
	if motion.length_squared() < 0.0001:
		return 0.0
	boom_query.transform.origin = origin
	boom_query.motion = motion
	var space := get_world_3d().direct_space_state
	if not space.intersect_shape(boom_query, 1).is_empty():
		return 0.0
	return motion.length() * space.cast_motion(boom_query)[0]


# Direction the shot and pickups follow, as yaw and pitch. In third person it
# points from the pilot's eyes at whatever the crosshair covers, so the host
# still traces the shot from the eyes and it lands under the crosshair.
func aim_look() -> Vector2:
	var look := Vector2(view_yaw + shot_turn.x, view_pitch + shot_turn.y)
	if not camera or boom_weight < 0.1:
		return look
	# Resolve the third-person aim using a steady boom. Cosmetic shake
	# must not change the direction used for a shot.
	var eye := shot_eye()
	var steady := Basis.from_euler(Vector3(look.y, look.x, 0.0))
	var boom := steady * BOOM_OFFSET.lerp(BOOM_AIM_OFFSET, sight_weight)
	var boom_motion := boom * boom_weight
	var reach := minf(boom_motion.length(), _boom_room(eye, boom_motion))
	if reach < 0.3:
		return look
	var point := _crosshair_from(eye + boom.normalized() * reach, -steady.z)
	if eye.distance_to(point) < 0.9:
		return look
	var direction := eye.direction_to(point)
	return Vector2(atan2(-direction.x, -direction.z), asin(clampf(direction.y, -1.0, 1.0)))


func crosshair_point() -> Vector3:
	return _crosshair_from(camera.global_position, -camera.global_basis.z)


func _crosshair_from(from: Vector3, forward: Vector3) -> Vector3:
	# Walls and other pilots' capsules, never the own one.
	var ray := PhysicsRayQueryParameters3D.create(from, from + forward * AIM_REACH, 3, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	return hit.position if not hit.is_empty() else from + forward * AIM_REACH


# Start and direction of the pickup ray.
func interaction_ray() -> Array:
	if boom_length < 0.3:
		return [camera.global_position, -camera.global_basis.z]
	var eye := shot_eye()
	return [eye, eye.direction_to(crosshair_point())]


# --- body state ---

func set_part_severity(bytes: PackedByteArray) -> void:
	if bytes.is_empty():
		return
	var values := PackedFloat32Array()
	for value in bytes:
		values.append(float(value) / 100.0)
	part_severity = values


func severity_of(part: int) -> float:
	return part_severity[part] if part < part_severity.size() else 0.0


func wounds_on(part: int) -> int:
	var total := 0
	for entry: Dictionary in punctures.entries.values():
		if int(entry.part) == part:
			total += 1
	return total


# --- sound cues: derived from the replicated state on every peer ---

func hurt_sound() -> void:
	if hurt_cooldown > 0.0 or critical:
		return
	hurt_cooldown = 0.7
	if randf() < 0.8:
		RoomSound.play("pain", pose.head.global_position + Vector3.UP * 0.12)


var was_sliding := false
signal audible_move(at: Vector3, radius: float)


func _sound_cues(delta: float) -> void:
	hurt_cooldown = maxf(0.0, hurt_cooldown - delta)
	if posture != Posture.UPRIGHT or net_life != arena_life:
		stride_before = pose.stride_phase
		was_grounded = true
		return
	var grounded := net_grounded
	var local := is_multiplayer_authority() and camera != null
	var sliding := grounded and slide_weight > 0.35
	if sliding and not was_sliding:
		RoomSound.play("step_slide", global_position, 0.0, local)
		audible_move.emit(global_position, 14.0)
	was_sliding = sliding
	var vertical := net_vertical_speed
	if was_grounded and not grounded and vertical > 1.0:
		RoomSound.play("jump", global_position + Vector3.UP * 0.2)
	if not grounded:
		airborne_low = minf(airborne_low, vertical)
	elif not was_grounded:
		if airborne_low < -2.2:
			RoomSound.play("land", global_position, linear_to_db(clampf(-airborne_low / 6.0, 0.35, 1.4)), local)
			audible_move.emit(global_position, 13.0)
		airborne_low = 0.0
	was_grounded = grounded
	# A footfall each time the stride passes a contact (0 and half a cycle).
	var phase := pose.stride_phase
	var speed := net_speed
	var stepped := false
	if traversal == Traversal.Mode.NONE and slide_weight < 0.08 and grounded and speed > 0.35 and pose.stride_amount > 0.08:
		var half_before := floori(stride_before / PI)
		var half_now := floori(phase / PI)
		stepped = half_before != half_now
	if stepped:
		var cue := "step_walk"
		if net_crouched or Limbs.full_legs(limb_mask) == 0:
			cue = "step_crouch"
		elif net_sprinting or speed > 4.4:
			cue = "step_run"
		var foot := pose.boots[floori(phase / PI) % 2]
		var at: Vector3 = foot.global_position if foot.visible else global_position
		var floor_id := RoomSound.surface_at(get_world_3d().direct_space_state, at)
		RoomSound.step(cue, at, linear_to_db(clampf(speed / WALK_SPEED, 0.45, 1.2)), local, floor_id)
		audible_move.emit(at, 16.0 if cue == "step_run" else (4.0 if cue == "step_crouch" else 10.0))
	stride_before = phase


func _item_cues() -> void:
	if not Catalog.is_firearm(held_kind):
		return
	var at := shot_eye() - Vector3.UP * 0.32
	match held_phase:
		Catalog.Phase.RELOAD:
			if Catalog.is_pulse(held_kind):
				_cue_at(Catalog.reload_eject(held_kind), "pickup", at, -3.0)
				_cue_at(Catalog.reload_insert(held_kind), "pulse_ready", at)
				return
			_cue_at(0.24, "mag_release", at)
			if held_magazine & Catalog.MAG_HAD:
				_cue_at(Catalog.reload_eject(held_kind), "mag_eject", at)
			_cue_at(Catalog.reload_insert(held_kind) - (0.0 if held_kind == Catalog.Kind.RIFLE else 0.08), "mag_insert", at)
			var rack_at := Catalog.reload_duration(held_kind) - 0.26
			if held_kind == Catalog.Kind.RIFLE:
				# The authored 2.44 s bolt-lock pose in the 3.30 s source clip.
				var insert := Catalog.reload_insert(held_kind)
				rack_at = lerpf(insert, Catalog.reload_duration(held_kind), (2.44 - 1.92) / (3.30 - 1.92))
			_cue_at(rack_at, "slide_rack", at)
		Catalog.Phase.DRAW:
			_cue_at(0.04, "pickup", at, -8.0)


func _cue_at(moment: float, cue: String, at: Vector3, gain := 0.0) -> void:
	if cue_age < moment and held_age >= moment:
		RoomSound.play(cue, at, gain)


# --- nickname ---

func display_name() -> String:
	return Profile.display_name(net_nickname, str(name).to_int())


# Hands trail the view a little when it turns, dip on each step and on
# landing. An aimed stance steadies the hands only while standing still.
func _sway_hands(view: Transform3D, delta: float) -> Transform3D:
	if delta <= 0.0:
		return view
	var turn := Vector2(angle_difference(sway_yaw, view_yaw), view_pitch - sway_pitch) / delta
	sway_yaw = view_yaw
	sway_pitch = view_pitch
	var target := Vector2(clampf(turn.x * 0.0045, -0.035, 0.035), clampf(turn.y * 0.0045, -0.03, 0.03))
	hand_sway = hand_sway.lerp(target, 1.0 - exp(-9.0 * delta))
	var steady := 1.0 - 0.85 * sight_weight
	var step := absf(sin(gait_phase)) * gait_amount
	var offset := Vector3(-hand_sway.x * 0.6, hand_sway.y * 0.5 - step * 0.45 - landing_dip * 0.30, 0.0) * steady
	var tilt := Vector3(hand_sway.y * 1.1, hand_sway.x * 1.3, hand_sway.x * 1.6) * steady
	# Both hands and the held model move together. No extra rotation is sent
	# into the aim direction; the effect eases to zero when gait stops.
	var aimed_step := gait_amount * sight_weight
	offset += Vector3(sin(gait_phase) * (0.32 + 0.35 * strafe_weight),
		-cos(gait_phase * 2.0) * 0.60, absf(sin(gait_phase)) * 0.25) * aimed_step
	return Transform3D(Basis.from_euler(tilt * camera_shake), offset * camera_shake) * view
