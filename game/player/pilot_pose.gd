extends RefCounted

const PilotLeg := preload("res://game/player/pilot_leg.gd")
const Limbs := preload("res://game/player/pilot_limbs.gd")
const Catalog := preload("res://game/items/item_catalog.gd")
const ItemMotion := preload("res://game/items/item_motion.gd")
const MAX_HEAD_YAW := deg_to_rad(56.0)

var model: Node3D
var hips: Node3D
var torso: Node3D
var head: Node3D
var arms: Array[Node3D] = []
var elbows: Array[Node3D] = []
var hands: Array[Node3D] = []
var parts: Array[Node3D] = []
var rest: Array[Transform3D] = []
var thighs: Array[Node3D] = []
var knees: Array[Node3D] = []
var boots: Array[Node3D] = []
var held_visual := Node3D.new()
var held_kind := Catalog.Kind.NONE
var limb_mask := 0
var sleeve_rigs: Array[Skeleton3D] = []
# Lying on the elbows, the free arm keeps supporting the chest.
var support_locked := false

var rest_hips_height: float
var rest_foot_height: float
var displayed_body_yaw: float
var stride_phase := 0.0
var stride_amount := 0.0
var was_grounded := true
var jumped := false
var previous_vertical_speed := 0.0
var landing_force := 0.0
var landing_weight := 0.0
# Animation state of the procedural body (v0.15 animation branch).
var clock := 0.0
var acceleration := 0.0
var previous_speed := 0.0
var crouch_weight := 0.0
# Set by the player from its sight blend: aiming steadies the body.
var aim_weight := 0.0
var reaction := Vector3.ZERO
var reaction_velocity := Vector3.ZERO


func _init(pilot: Node3D, body_yaw: float) -> void:
	model = pilot
	model.add_child(held_visual)
	hips = model.get_node("Hips")
	torso = hips.get_node("Torso")
	head = torso.get_node("Head")
	for side in ["Left", "Right"]:
		var thigh := hips.get_node("Thigh" + side) as Node3D
		var knee := thigh.get_node("Knee") as Node3D
		var arm := torso.get_node("Arm" + side) as Node3D
		arms.append(arm)
		elbows.append(arm.get_node("Elbow"))
		hands.append(elbows[-1].get_node("Hand"))
		thighs.append(thigh)
		knees.append(knee)
		boots.append(knee.get_node("Boot"))
		sleeve_rigs.append(thigh.get_node("SleeveRig"))
	parts.assign([hips, torso, head,
		arms[0], elbows[0], elbows[0].get_node("Hand"),
		arms[1], elbows[1], elbows[1].get_node("Hand"),
		thighs[0], knees[0], boots[0], thighs[1], knees[1], boots[1]])
	for part in parts:
		rest.append(part.transform)
	rest_hips_height = hips.position.y
	rest_foot_height = model.to_local(boots[0].global_position).y
	displayed_body_yaw = body_yaw


func set_loadout(mask: int, _held: bool) -> void:
	limb_mask = mask
	for part in range(Limbs.Part.LEFT_ARM, parts.size()):
		parts[part].visible = Limbs.has_part(mask, part)
	for side in range(2):
		var leg_state := Limbs.loss(mask, side + Limbs.Limb.LEFT_LEG)
		thighs[side].get_node("Sleeve").visible = leg_state <= Limbs.Loss.TIP
		thighs[side].get_node("ShortSleeve").visible = leg_state == Limbs.Loss.LOWER


func present_item(kind: int, view: Transform3D, hand: int, visible_item: bool, weight: float, phase: int, age: float, kick: float,
		magazine := Catalog.MAG_LOADED | Catalog.MAG_HAD) -> void:
	if kind != held_kind:
		model.remove_child(held_visual)
		held_visual.queue_free()
		held_visual = Catalog.build(kind)
		held_kind = kind
		model.add_child(held_visual)
	held_visual.visible = visible_item and kind != Catalog.Kind.NONE and hand >= 0
	if not held_visual.visible:
		return
	var world := head.global_transform.translated_local(Vector3(0, 0.155, -0.035)) * view
	# Place the visible item where both arms can reach its authored contacts.
	# This affects only the model held by the suit, not the shot trace.
	var anchors := ItemMotion.arm_targets(Transform3D.IDENTITY, kind, hand, phase, age)
	var shoulder_at := arms[hand].global_position - world.basis * anchors[0]
	var offhand := 1 - hand
	var two_handed_item := Catalog.is_firearm(kind) or kind == Catalog.Kind.MEDKIT
	var coordinated := not support_locked and two_handed_item \
		and Limbs.loss(limb_mask, offhand) == Limbs.Loss.INTACT
	var off_at := arms[offhand].global_position - world.basis * anchors[1]
	for pass_index in range(4 if coordinated else 1):
		world.origin = shoulder_at + (world.origin - shoulder_at).limit_length(0.385)
		if coordinated:
			world.origin = off_at + (world.origin - off_at).limit_length(0.385)
	held_visual.global_transform = world
	if kind == Catalog.Kind.DYNAMITE:
		ItemMotion.show_held_charge(held_visual, phase, age)
	elif kind == Catalog.Kind.MEDKIT:
		ItemMotion.show_medkit(held_visual, phase, age)
	elif Catalog.is_firearm(kind):
		ItemMotion.move_pistol_parts(held_visual, phase, age, hand, kick, magazine, kind)
	var targets := ItemMotion.arm_targets(world, kind, hand, phase, age)
	var grip_basis := world.basis.orthonormalized()
	for side in range(2):
		if side != hand and (support_locked or not two_handed_item or Limbs.loss(limb_mask, side) != Limbs.Loss.INTACT):
			continue
		var shoulder := arms[side].global_position
		var target := targets[0 if side == hand else 1]
		var reach := target - shoulder
		var wrist := shoulder + reach.limit_length(0.392)
		var elbow := ItemMotion.elbow_at(shoulder, wrist, torso.global_basis * Vector3(side * 2.0 - 1.0, -0.8, 0.25), 0.215, 0.188)
		var arm_basis := ItemMotion.aim_down(elbow - shoulder, torso.global_basis.x)
		var elbow_basis := ItemMotion.aim_down(wrist - elbow, torso.global_basis.x)
		var grip := hands[side]
		arms[side].global_basis = arms[side].global_basis.orthonormalized().slerp(arm_basis.orthonormalized(), weight).orthonormalized()
		elbows[side].global_basis = elbows[side].global_basis.orthonormalized().slerp(elbow_basis.orthonormalized(), weight).orthonormalized()
		grip.global_basis = grip.global_basis.orthonormalized().slerp(grip_basis, weight).orthonormalized()



# Take the falling visual from the same world pose as the support hand.
func magazine_transform(hand: int, kind: int) -> Variant:
	if held_kind != kind or not Catalog.is_firearm(kind) or not held_visual.visible or not held_visual.is_inside_tree():
		return null
	var side := 1.0 if hand == 1 else -1.0
	var at := ItemMotion.magazine_position(Catalog.RELOAD_EJECT, side, kind)
	return held_visual.global_transform.translated_local(at)


func frame() -> Array[Transform3D]:
	var transforms: Array[Transform3D] = []
	for part in parts:
		transforms.append(part.global_transform)
	return transforms


func apply_frame(transforms: Array[Transform3D], head_turn: Vector2) -> void:
	for index in range(parts.size()):
		if Limbs.has_part(limb_mask, index):
			parts[index].global_transform = transforms[index]
	var orientation := Basis.from_euler(Vector3(head_turn.y, head_turn.x, 0.0))
	head.global_basis = transforms[Limbs.Part.HEAD].basis * orientation
	for side in range(2):
		sleeve_rigs[side].set_bone_pose_rotation(PilotLeg.SHIN_BONE, knees[side].quaternion)


func wound_position(limb: int) -> Vector3:
	var cut := Limbs.cut_part(limb, Limbs.loss(limb_mask, limb))
	return parts[Limbs.PARENTS[cut]].global_transform * rest[cut].origin


func restore_rest() -> void:
	model.transform = Transform3D.IDENTITY
	for index in range(parts.size()):
		parts[index].transform = rest[index]
	landing_weight = 0.0
	landing_force = 0.0
	reaction = Vector3.ZERO
	reaction_velocity = Vector3.ZERO
	crouch_weight = 0.0
	acceleration = 0.0
	previous_speed = 0.0
	previous_vertical_speed = 0.0
	was_grounded = true
	stride_amount = 0.0
	stride_phase = 0.0



func update_pose(
		delta: float, body_yaw: float, look_yaw: float, look_pitch: float,
		speed: float, grounded: bool, vertical_speed: float, bank: float,
		stagger := Vector2.ZERO, crouched := false) -> void:
	var blend := 1.0 - exp(-17.0 * delta)
	var previous_body_yaw := displayed_body_yaw
	displayed_body_yaw = wrapf(lerp_angle(displayed_body_yaw, body_yaw, blend), -PI, PI)
	model.rotation.y = angle_difference(look_yaw, displayed_body_yaw)
	var head_yaw := clampf(angle_difference(displayed_body_yaw, look_yaw), -MAX_HEAD_YAW, MAX_HEAD_YAW)
	head.rotation.y = lerpf(head.rotation.y, head_yaw, blend)
	head.rotation.x = lerpf(head.rotation.x, look_pitch - torso.rotation.x * 0.6, blend)
	clock += delta

	if not grounded and was_grounded:
		jumped = vertical_speed > 0.5
	elif grounded and not was_grounded:
		landing_force = smoothstep(1.0, 6.5, -previous_vertical_speed)
	was_grounded = grounded
	previous_vertical_speed = vertical_speed
	landing_weight = lerpf(landing_weight, landing_force, 1.0 - exp(-26.0 * delta))
	landing_force *= exp(-10.0 * delta)
	# Speeding up leans the body into the motion, braking leans it back.
	if delta > 0.0:
		var change := clampf((speed - previous_speed) / delta, -30.0, 30.0)
		acceleration = lerpf(acceleration, change, 1.0 - exp(-8.0 * delta))
	previous_speed = speed
	_advance_reaction(delta)

	var legs := Limbs.full_legs(limb_mask)
	var limping := legs < 2
	var low := legs == 0 and Limbs.supports(limb_mask) > 0
	var can_crouch := crouched and legs == 2
	crouch_weight = lerpf(crouch_weight, 1.0 if can_crouch else 0.0, 1.0 - exp(-11.0 * delta))
	if legs < 2:
		crouch_weight = 0.0
	var run := smoothstep(3.6, 5.6, speed) if not limping else 0.0
	var stride := smoothstep(0.12, 5.8, speed) if not limping else smoothstep(0.1, 1.65, speed) * 0.66
	if Limbs.supports(limb_mask) == 0:
		stride = 0.0
	# Turning on the spot: a short shuffle of the feet follows the body.
	var turn_rate := absf(angle_difference(previous_body_yaw, displayed_body_yaw)) / maxf(delta, 0.001)
	var shuffle := smoothstep(1.2, 4.0, turn_rate) * (1.0 - smoothstep(0.3, 0.8, speed)) if grounded and not limping else 0.0
	stride_amount = lerpf(stride_amount, maxf(stride, shuffle * 0.22) if grounded else 0.0, blend)
	if grounded and speed > 0.12:
		stride_phase = fposmod(stride_phase + TAU * speed * (0.50 if limping else lerpf(0.25, 0.21, run)) * delta, TAU)
	elif shuffle > 0.05:
		stride_phase = fposmod(stride_phase + TAU * 1.4 * delta, TAU)
	var gait := sin(stride_phase) * stride_amount
	var lift := (1.0 - cos(stride_phase * 2.0)) * stride_amount
	var bounce := lift * lerpf(0.008, 0.026, run)
	var calm := 1.0 - smoothstep(0.05, 0.4, stride_amount)
	var breathing := sin(clock * 1.7) * 0.012 * calm
	var sway := sin(stride_phase) * stride_amount * (0.018 + 0.006 * run) * (1.0 - crouch_weight * 0.5)
	hips.position.x = lerpf(hips.position.x, 0.0 if limping or low else sway, blend)
	hips.rotation.x = lerpf(hips.rotation.x, stagger.x + reaction.x * 0.35, blend)
	hips.rotation.z = lerpf(hips.rotation.z, stagger.y - sway * 1.6, blend)
	# Hips turn with the leading leg and the chest turns the other way.
	var twist := gait * lerpf(0.10, 0.17, run) * (1.0 - aim_weight * 0.7)
	hips.rotation.y = lerpf(hips.rotation.y, 0.0 if limping or low else twist, blend)
	torso.rotation.y = lerpf(torso.rotation.y, (0.0 if limping or low else -twist * 1.2) + reaction.z, blend)
	var hips_y := rest_hips_height - Limbs.height_drop(limb_mask) + bounce - landing_weight * 0.08
	var support_side := 1.0 if Limbs.loss(limb_mask, Limbs.Limb.LEFT_LEG) == Limbs.Loss.INTACT else -1.0
	var limp_lean := (0.055 + 0.115 * absf(gait)) * support_side if limping else 0.0
	torso.rotation.z = lerpf(torso.rotation.z, bank * 0.18 + limp_lean + reaction.y, blend)
	var lean := clampf(acceleration * 0.018, -0.10, 0.13) * (1.0 - crouch_weight * 0.5)
	var aim_lean := aim_weight * 0.07
	torso.rotation.x = lerpf(torso.rotation.x, -(stride * 0.08 + run * 0.17 + landing_weight * 0.15 + lean + aim_lean)
		- 0.26 * crouch_weight + breathing + reaction.x, blend)

	var tuck := 0.0
	var brace := 0.0
	var launch := 0.0
	if not grounded:
		var descent := smoothstep(0.0, 4.4, -vertical_speed)
		if jumped:
			launch = smoothstep(1.4, 4.7, vertical_speed)
			tuck = (1.0 - launch) * (1.0 - descent)
		brace = descent if jumped else lerpf(0.45, 1.0, descent)

	var arm_swing := lerpf(0.36, 0.72, run) * (1.0 - aim_weight * 0.8)
	var upper_blend := 1.0 - exp(-lerpf(9.0, 17.0, run) * delta)
	var wrist_blend := 1.0 - exp(-11.0 * delta)
	var upper_energy := stride_amount * (1.0 - aim_weight * 0.66)
	for i in range(2):
		var side := 1.0 if i == 0 else -1.0
		var swing := gait * side
		var amplitude := lerpf(0.50, 0.78, run)
		var stride_thigh := -amplitude * swing
		# Unit phase of this leg: +1 fully behind, -1 fully in front.
		var reach := sin(stride_phase) * side
		var forward := -cos(stride_phase) * side
		# The knee folds while the leg swings through and straightens for the heel strike.
		var stride_knee := -lerpf(1.05, 1.55, run) * maxf(0.0, forward) * smoothstep(-0.7, 0.1, reach) * stride_amount \
			- 0.10 * maxf(0.0, -reach) * stride_amount - 0.05 * stride_amount
		var thigh := stride_thigh + tuck * (0.53 + 0.11 * side) + brace * 0.15 + landing_weight * 0.35
		var knee := stride_knee - tuck * (0.74 - 0.13 * side) - brace * 0.29 - landing_weight * 0.72
		# Stagger the peaks: shoulder leads, elbow follows, wrist follows last.
		var shoulder_wave := (sin(stride_phase - 0.19) + 0.18 * sin(stride_phase * 2.0 - 0.25)) * side
		var elbow_wave := sin(stride_phase - 0.48) * side
		var wrist_wave := sin(stride_phase - 0.73) * side
		var arm := shoulder_wave * stride_amount * arm_swing + launch * 0.24 * side + tuck * 0.26 + brace * 0.36
		var elbow := maxf(0.0, lerpf(0.16, 0.98, run) * stride_amount + 0.10 + tuck * 0.42
			+ (0.14 + 0.11 * run) * maxf(0.0, -elbow_wave) * upper_energy)
		var wrist_pitch := -0.10 * wrist_wave * upper_energy - landing_weight * 0.12
		var wrist_roll := -side * 0.12 * upper_energy * (0.54 + 0.46 * elbow_wave)
		var arm_roll := side * (-0.13 - tuck * 0.09 - brace * 0.21 - run * 0.05)
		arm_roll += (-bank * 0.14 + side * maxf(0.0, lean) * 0.16) * upper_energy
		var toe := 0.0
		if crouch_weight > 0.001:
			thigh = lerpf(thigh, 1.12 + swing * 0.48, crouch_weight)
			knee = lerpf(knee, -2.24 + swing * 0.30 - maxf(0.0, forward) * 0.18 * stride_amount, crouch_weight)
		if low:
			# Knee walking: thighs swing around the kneeling angle, shins stay back along the floor.
			thigh = Limbs.KNEEL_THIGH + swing * 0.26
			knee = Limbs.KNEEL_SHIN_ANGLE - thigh + maxf(0.0, swing) * 0.06
			arm = 0.23 + swing * 0.46
			elbow = 0.12
			wrist_pitch *= 0.5
			wrist_roll *= 0.5
		elif limping:
			var support := Limbs.loss(limb_mask, i + Limbs.Limb.LEFT_LEG) == Limbs.Loss.INTACT
			thigh = 0.38 * gait if support else 0.36 + 0.23 * gait
			knee = -absf(gait) * 0.28 if support else -0.56
			arm = swing * 0.30
			elbow = 0.12
		elif Limbs.supports(limb_mask) == 0:
			thigh = 0.58
			knee = -0.77
		elif grounded:
			# Heel strike in front, push off from the toes behind.
			toe = (0.20 * maxf(0.0, -reach) - 0.32 * maxf(0.0, reach) * maxf(0.0, forward)) * stride_amount * (1.0 - crouch_weight)
		thighs[i].rotation.x = lerpf(thighs[i].rotation.x, thigh, blend)
		knees[i].rotation.x = lerpf(knees[i].rotation.x, knee, blend)
		sleeve_rigs[i].set_bone_pose_rotation(PilotLeg.SHIN_BONE, knees[i].quaternion)
		boots[i].rotation.x = lerpf(boots[i].rotation.x, (-(thigh + knee) + toe) if grounded else -knee * 0.40, blend)
		arms[i].rotation.x = lerpf(arms[i].rotation.x, arm, upper_blend)
		elbows[i].rotation.x = lerpf(elbows[i].rotation.x, elbow, upper_blend)
		arms[i].rotation.z = lerpf(arms[i].rotation.z, arm_roll, upper_blend)
		hands[i].rotation.x = lerpf(hands[i].rotation.x, wrist_pitch, wrist_blend)
		hands[i].rotation.z = lerpf(hands[i].rotation.z, wrist_roll, wrist_blend)
	# Keep the lower ankle near its standing height through contacts, including crouched landings.
	var left_height := model.to_local(boots[0].global_position).y
	var right_height := model.to_local(boots[1].global_position).y
	var foot_height_from_hips := minf(left_height, right_height) - hips.position.y
	if limping:
		var support_index := 0 if support_side > 0.0 else 1
		foot_height_from_hips = model.to_local(boots[support_index].global_position).y - hips.position.y
	var floor_fit := rest_foot_height - foot_height_from_hips
	var target_hips := hips_y if low else maxf(hips_y, floor_fit - Limbs.height_drop(limb_mask)) if grounded else rest_hips_height
	if crouch_weight > 0.001:
		target_hips = lerpf(target_hips, floor_fit, crouch_weight)
	if low:
		# Track the floor with the lower knee through the whole crawl cycle.
		hips.position.y = Limbs.kneel_hips(thighs[0].rotation.x, thighs[1].rotation.x) - landing_weight * 0.03
		return
	hips.position.y = lerpf(hips.position.y, target_hips, blend)


# A point hit twists the chest away from the round and snaps the head,
# then a damped spring brings both back.
func hit_react(local_direction: Vector3, strength: float) -> void:
	var push := Vector3(-local_direction.z * 0.30, local_direction.x * -0.22, local_direction.x * 0.16) * clampf(strength, 0.2, 1.5)
	reaction_velocity += push * 14.0


func _advance_reaction(delta: float) -> void:
	# Critically damped spring, about a third of a second to settle.
	var stiffness := 160.0
	var damping := 2.0 * sqrt(stiffness) * 0.75
	reaction_velocity += (-reaction * stiffness - reaction_velocity * damping) * delta
	reaction += reaction_velocity * delta
	reaction = reaction.clamp(Vector3(-0.45, -0.4, -0.4), Vector3(0.45, 0.4, 0.4))
