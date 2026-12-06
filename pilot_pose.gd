extends RefCounted

const PilotLeg := preload("res://pilot_leg.gd")
const Limbs := preload("res://pilot_limbs.gd")
const Charge := preload("res://arena_charge.gd")
const MAX_HEAD_YAW := deg_to_rad(56.0)

var model: Node3D
var hips: Node3D
var torso: Node3D
var head: Node3D
var arms: Array[Node3D] = []
var thighs: Array[Node3D] = []
var knees: Array[Node3D] = []
var boots: Array[Node3D] = []
var held_bundles: Array[Node3D] = []
var limb_mask := 0
var sleeve_rigs: Array[Skeleton3D] = []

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


func _init(pilot: Node3D, body_yaw: float) -> void:
	model = pilot
	hips = model.get_node("Hips")
	torso = hips.get_node("Torso")
	head = torso.get_node("Head")
	for side in ["Left", "Right"]:
		var thigh := hips.get_node("Thigh" + side) as Node3D
		var knee := thigh.get_node("Knee") as Node3D
		var arm := torso.get_node("Arm" + side) as Node3D
		arms.append(arm)
		var bundle := Charge.build_bundle()
		arm.get_node("Hand").add_child(bundle)
		bundle.position = Vector3(0, 0.015, -0.075)
		bundle.rotation.x = PI * 0.5
		bundle.hide()
		held_bundles.append(bundle)
		thighs.append(thigh)
		knees.append(knee)
		boots.append(knee.get_node("Boot"))
		sleeve_rigs.append(thigh.get_node("SleeveRig"))
	rest_hips_height = hips.position.y
	rest_foot_height = model.to_local(boots[0].global_position).y
	displayed_body_yaw = body_yaw


func set_loadout(mask: int, held: bool) -> void:
	limb_mask = mask
	var hand := Limbs.throwing_hand(mask) if held and Limbs.full_legs(mask) > 0 else -1
	for side in range(2):
		var arm_state := Limbs.loss(mask, side)
		arms[side].visible = arm_state != Limbs.Loss.WHOLE
		arms[side].get_node("FullSleeve").visible = arm_state == Limbs.Loss.INTACT
		arms[side].get_node("ShortSleeve").visible = arm_state == Limbs.Loss.LOWER
		arms[side].get_node("Hand").visible = arm_state == Limbs.Loss.INTACT
		held_bundles[side].visible = hand == side

		var leg_state := Limbs.loss(mask, side + Limbs.Limb.LEFT_LEG)
		thighs[side].visible = leg_state != Limbs.Loss.WHOLE
		thighs[side].get_node("Sleeve").visible = leg_state == Limbs.Loss.INTACT
		thighs[side].get_node("ShortSleeve").visible = leg_state == Limbs.Loss.LOWER
		knees[side].visible = leg_state == Limbs.Loss.INTACT


func update_pose(
		delta: float, body_yaw: float, look_yaw: float, look_pitch: float,
		speed: float, grounded: bool, vertical_speed: float, bank: float) -> void:
	var blend := 1.0 - exp(-17.0 * delta)
	displayed_body_yaw = wrapf(lerp_angle(displayed_body_yaw, body_yaw, blend), -PI, PI)
	model.rotation.y = angle_difference(look_yaw, displayed_body_yaw)
	var head_yaw := clampf(angle_difference(displayed_body_yaw, look_yaw), -MAX_HEAD_YAW, MAX_HEAD_YAW)
	head.rotation.y = lerpf(head.rotation.y, head_yaw, blend)
	head.rotation.x = lerpf(head.rotation.x, look_pitch - torso.rotation.x * 0.6, blend)

	if not grounded and was_grounded:
		jumped = vertical_speed > 0.5
	elif grounded and not was_grounded:
		landing_force = smoothstep(1.0, 6.5, -previous_vertical_speed)
	was_grounded = grounded
	previous_vertical_speed = vertical_speed
	landing_weight = lerpf(landing_weight, landing_force, 1.0 - exp(-26.0 * delta))
	landing_force *= exp(-10.0 * delta)

	var legs := Limbs.full_legs(limb_mask)
	var limping := legs == 1
	var stride := smoothstep(0.12, 5.8, speed) if not limping else smoothstep(0.1, 1.65, speed) * 0.66
	if legs == 0:
		stride = 0.0
	stride_amount = lerpf(stride_amount, stride if grounded else 0.0, blend)
	if grounded and speed > 0.12:
		stride_phase = fposmod(stride_phase + TAU * speed * (0.50 if limping else 0.25) * delta, TAU)
	var gait := sin(stride_phase) * stride_amount
	var bounce := (1.0 - cos(stride_phase * 2.0)) * stride_amount * 0.008
	var hips_y := rest_hips_height + bounce - landing_weight * 0.08
	var support_side := 1.0 if Limbs.loss(limb_mask, Limbs.Limb.LEFT_LEG) == Limbs.Loss.INTACT else -1.0
	var lean := (0.055 + 0.115 * absf(gait)) * support_side if limping else 0.0
	torso.rotation.z = lerpf(torso.rotation.z, bank * 0.18 + lean, blend)
	torso.rotation.x = lerpf(torso.rotation.x, -(stride * 0.10 + landing_weight * 0.15), blend)

	var tuck := 0.0
	var brace := 0.0
	var launch := 0.0
	if not grounded:
		var descent := smoothstep(0.0, 4.4, -vertical_speed)
		if jumped:
			launch = smoothstep(1.4, 4.7, vertical_speed)
			tuck = (1.0 - launch) * (1.0 - descent)
		brace = descent if jumped else lerpf(0.45, 1.0, descent)

	for i in range(2):
		var side := 1.0 if i == 0 else -1.0
		var swing := gait * side
		var stride_thigh := -0.54 * swing
		var stride_knee := -0.50 * maxf(0.0, -swing)
		var thigh := stride_thigh + tuck * (0.53 + 0.11 * side) + brace * 0.15 + landing_weight * 0.35
		var knee := stride_knee - tuck * (0.74 - 0.13 * side) - brace * 0.29 - landing_weight * 0.72
		var arm := swing * 0.40 + launch * 0.24 * side + tuck * 0.26 + brace * 0.36
		if limping:
			var support := Limbs.loss(limb_mask, i + Limbs.Limb.LEFT_LEG) == Limbs.Loss.INTACT
			thigh = 0.38 * gait if support else 0.36 + 0.23 * gait
			knee = -absf(gait) * 0.28 if support else -0.56
			arm *= 0.75
		elif legs == 0:
			thigh = 0.58
			knee = -0.77
		thighs[i].rotation.x = lerpf(thighs[i].rotation.x, thigh, blend)
		knees[i].rotation.x = lerpf(knees[i].rotation.x, knee, blend)
		sleeve_rigs[i].set_bone_pose_rotation(PilotLeg.SHIN_BONE, knees[i].quaternion)
		boots[i].rotation.x = lerpf(boots[i].rotation.x, -(thigh + knee) if grounded else -knee * 0.40, blend)
		arms[i].rotation.x = lerpf(arms[i].rotation.x, arm, blend)
		arms[i].rotation.z = side * (-0.13 - tuck * 0.09 - brace * 0.21)
	# Keep the lower ankle near its standing height through contacts, including crouched landings.
	var left_height := model.to_local(boots[0].global_position).y
	var right_height := model.to_local(boots[1].global_position).y
	var foot_height_from_hips := minf(left_height, right_height) - hips.position.y
	if limping:
		var support_index := 0 if support_side > 0.0 else 1
		foot_height_from_hips = model.to_local(boots[support_index].global_position).y - hips.position.y
	var floor_fit := rest_foot_height - foot_height_from_hips
	var target_hips := 0.34 if legs == 0 else maxf(hips_y, floor_fit) if grounded else rest_hips_height
	hips.position.y = lerpf(hips.position.y, target_hips, blend)
