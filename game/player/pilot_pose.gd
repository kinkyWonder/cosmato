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
	var primary := ItemMotion.arm_targets(world, kind, hand)[0]
	var shoulder_at := arms[hand].global_position
	var reach_at := primary - shoulder_at
	world.origin += reach_at.limit_length(0.391) - reach_at
	held_visual.global_transform = world
	if kind == Catalog.Kind.DYNAMITE:
		ItemMotion.show_held_charge(held_visual, phase, age)
	elif kind == Catalog.Kind.PISTOL:
		ItemMotion.move_pistol_parts(held_visual, phase, age, hand, kick, magazine)
	var targets := ItemMotion.arm_targets(world, kind, hand, phase, age)
	for side in range(2):
		if side != hand and (support_locked or kind != Catalog.Kind.PISTOL or Limbs.loss(limb_mask, side) != Limbs.Loss.INTACT):
			continue
		var shoulder := arms[side].global_position
		var target := targets[0 if side == hand else 1]
		var reach := target - shoulder
		var wrist := shoulder + reach.limit_length(0.392)
		var elbow := ItemMotion.elbow_at(shoulder, wrist, torso.global_basis * Vector3(side * 2.0 - 1.0, -0.8, 0.25), 0.215, 0.188)
		var arm_basis := ItemMotion.aim_down(elbow - shoulder, torso.global_basis.x)
		var elbow_basis := ItemMotion.aim_down(wrist - elbow, torso.global_basis.x)
		var grip: Node3D = elbows[side].get_node("Hand")
		arms[side].global_basis = arms[side].global_basis.slerp(arm_basis, weight).orthonormalized()
		elbows[side].global_basis = elbows[side].global_basis.slerp(elbow_basis, weight).orthonormalized()
		grip.global_basis = grip.global_basis.slerp(world.basis, weight).orthonormalized()



# World transform of the pistol's magazine seat, used for the ejected magazine.
func magazine_transform() -> Variant:
	if held_kind != Catalog.Kind.PISTOL or not held_visual.visible or not held_visual.is_inside_tree():
		return null
	var seat := held_visual.get_node_or_null("Magazine") as Node3D
	return seat.global_transform if seat else null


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



func update_pose(
		delta: float, body_yaw: float, look_yaw: float, look_pitch: float,
		speed: float, grounded: bool, vertical_speed: float, bank: float,
		stagger := Vector2.ZERO, crouched := false) -> void:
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
	var limping := legs < 2
	var low := legs == 0 and Limbs.supports(limb_mask) > 0
	var stride := smoothstep(0.12, 5.8, speed) if not limping else smoothstep(0.1, 1.65, speed) * 0.66
	if Limbs.supports(limb_mask) == 0:
		stride = 0.0
	stride_amount = lerpf(stride_amount, stride if grounded else 0.0, blend)
	if grounded and speed > 0.12:
		stride_phase = fposmod(stride_phase + TAU * speed * (0.50 if limping else 0.25) * delta, TAU)
	var gait := sin(stride_phase) * stride_amount
	var bounce := (1.0 - cos(stride_phase * 2.0)) * stride_amount * 0.008
	hips.rotation.x = lerpf(hips.rotation.x, stagger.x, blend)
	hips.rotation.z = lerpf(hips.rotation.z, stagger.y, blend)
	var hips_y := rest_hips_height - Limbs.height_drop(limb_mask) + bounce - landing_weight * 0.08
	var support_side := 1.0 if Limbs.loss(limb_mask, Limbs.Limb.LEFT_LEG) == Limbs.Loss.INTACT else -1.0
	var lean := (0.055 + 0.115 * absf(gait)) * support_side if limping else 0.0
	torso.rotation.z = lerpf(torso.rotation.z, bank * 0.18 + lean, blend)
	var crouch_lean := 0.26 if crouched and legs == 2 else 0.0
	torso.rotation.x = lerpf(torso.rotation.x, -(stride * 0.10 + landing_weight * 0.15) - crouch_lean, blend)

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
		if crouched and legs == 2:
			thigh = 1.12 + swing * 0.52
			knee = -2.24 + swing * 0.32
		elif low:
			# Knee walking: thighs swing around the kneeling angle, shins stay back along the floor.
			thigh = Limbs.KNEEL_THIGH + swing * 0.26
			knee = Limbs.KNEEL_SHIN_ANGLE - thigh + maxf(0.0, swing) * 0.06
			arm = 0.23 + swing * 0.46
		elif limping:
			var support := Limbs.loss(limb_mask, i + Limbs.Limb.LEFT_LEG) == Limbs.Loss.INTACT
			thigh = 0.38 * gait if support else 0.36 + 0.23 * gait
			knee = -absf(gait) * 0.28 if support else -0.56
			arm *= 0.75
		elif Limbs.supports(limb_mask) == 0:
			thigh = 0.58
			knee = -0.77
		thighs[i].rotation.x = lerpf(thighs[i].rotation.x, thigh, blend)
		knees[i].rotation.x = lerpf(knees[i].rotation.x, knee, blend)
		sleeve_rigs[i].set_bone_pose_rotation(PilotLeg.SHIN_BONE, knees[i].quaternion)
		boots[i].rotation.x = lerpf(boots[i].rotation.x, -(thigh + knee) if grounded else -knee * 0.40, blend)
		arms[i].rotation.x = lerpf(arms[i].rotation.x, arm, blend)
		elbows[i].rotation.x = lerpf(elbows[i].rotation.x, 0.12 + tuck * 0.42, blend)
		arms[i].rotation.z = side * (-0.13 - tuck * 0.09 - brace * 0.21)
	# Keep the lower ankle near its standing height through contacts, including crouched landings.
	var left_height := model.to_local(boots[0].global_position).y
	var right_height := model.to_local(boots[1].global_position).y
	var foot_height_from_hips := minf(left_height, right_height) - hips.position.y
	if limping:
		var support_index := 0 if support_side > 0.0 else 1
		foot_height_from_hips = model.to_local(boots[support_index].global_position).y - hips.position.y
	var floor_fit := rest_foot_height - foot_height_from_hips
	var target_hips := hips_y if low else maxf(hips_y, floor_fit - Limbs.height_drop(limb_mask)) if grounded else rest_hips_height
	if crouched and legs == 2:
		target_hips = floor_fit
	if low:
		# Track the floor with the lower knee through the whole crawl cycle.
		hips.position.y = Limbs.kneel_hips(thighs[0].rotation.x, thighs[1].rotation.x) - landing_weight * 0.03
		return
	hips.position.y = lerpf(hips.position.y, target_hips, blend)
