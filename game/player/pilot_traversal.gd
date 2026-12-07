extends RefCounted

## Stylized suit traversal. Pose anchors are authored in floor-local space.
## Limb lengths and hinge sides come from the rig, never from a blend between
## independently oriented world-space parts.

const Limbs := preload("res://game/player/pilot_limbs.gd")
const Prone := preload("res://game/player/pilot_prone.gd")

enum Mode { NONE, ROLL, DIVE, SETTLE, DOWN, RISE }

const ROLL_TIME := 0.66
const SETTLE_TIME := 0.28
const RISE_TIME := 0.86
const DIVE_POSE_TIME := 0.27

# Eased keyframes: x = normalized age, y = eye height, z = pitch.
const ROLL_CAMERA := [
	Vector3(0, 1.57, 0), Vector3(0.20, 1.02, -0.19), Vector3(0.46, 0.58, -0.25),
	Vector3(0.67, 0.63, -0.055), Vector3(0.85, 1.04, 0.055), Vector3(1, 1.57, 0)]
const DIVE_CAMERA := [
	Vector3(0, 1.57, 0), Vector3(0.25, 1.45, -0.04), Vector3(0.72, 0.68, -0.32),
	Vector3(1, 0.39, -0.13)]
const SETTLE_CAMERA := [Vector3(0, 0.39, -0.13), Vector3(0.28, 0.34, -0.17), Vector3(1, 0.39, 0)]
const RISE_CAMERA := [
	Vector3(0, 0.39, 0), Vector3(0.19, 0.44, -0.13), Vector3(0.36, 0.61, -0.17),
	Vector3(0.56, 0.97, -0.10), Vector3(0.79, 1.37, 0.035), Vector3(1, 1.57, 0)]
# Hip shifts over the palms, then the leading foot; the rear leg catches up
# only after the chest is upright enough to take weight off that boot.
const RISE_PELVIS := [
	[0.0, Vector3(0, 0.18, 0.06)], [0.18, Vector3(0.015, 0.20, -0.035)],
	[0.33, Vector3(-0.035, 0.28, -0.09)], [0.52, Vector3(-0.09, 0.42, -0.045)],
	[0.73, Vector3(-0.054, 0.63, -0.035)], [1.0, Vector3(0, 0.79, 0)]]
const RISE_ANGLES := [
	[0.0, Vector3(-1.39, -1.05, 0.035)], [0.22, Vector3(-1.31, -1.12, -0.09)],
	[0.37, Vector3(-0.89, -0.80, -0.12)], [0.58, Vector3(-0.47, -0.45, -0.12)],
	[0.79, Vector3(-0.19, -0.20, 0.014)], [1.0, Vector3.ZERO]]


static func clock(mode: int, age: float) -> float:
	match mode:
		Mode.ROLL: return clampf(age / ROLL_TIME, 0.0, 1.0)
		Mode.DIVE: return clampf(age / DIVE_POSE_TIME, 0.0, 1.0)
		Mode.SETTLE: return clampf(age / SETTLE_TIME, 0.0, 1.0)
		Mode.RISE: return clampf(age / RISE_TIME, 0.0, 1.0)
	return 0.0


static func sample(keys: Array, t: float) -> Vector2:
	var converted: Array = []
	for key: Vector3 in keys:
		converted.append([key.x, Vector3(key.y, key.z, 0)])
	var value := curve(converted, t)
	return Vector2(value.x, value.y)


# Monotone cubic keys keep motion through consecutive passing poses
# without overshoot, and only stop at track ends or direction changes.
static func curve(keys: Array, t: float) -> Vector3:
	for i in range(1, keys.size()):
		var a: Array = keys[i - 1]
		var b: Array = keys[i]
		var end := float(b[0])
		if t > end:
			continue
		var start := float(a[0])
		var span := end - start
		var u := clampf((t - start) / span, 0.0, 1.0)
		var u2 := u * u
		var u3 := u2 * u
		var m0 := _tangent(keys, i - 1) * span
		var m1 := _tangent(keys, i) * span
		return (2.0 * u3 - 3.0 * u2 + 1.0) * Vector3(a[1]) + (u3 - 2.0 * u2 + u) * m0 \
			+ (-2.0 * u3 + 3.0 * u2) * Vector3(b[1]) + (u3 - u2) * m1
	return keys[-1][1]


static func _tangent(keys: Array, at: int) -> Vector3:
	if at <= 0 or at >= keys.size() - 1:
		return Vector3.ZERO
	var a: Array = keys[at - 1]
	var b: Array = keys[at]
	var c: Array = keys[at + 1]
	var before := (Vector3(b[1]) - Vector3(a[1])) / (float(b[0]) - float(a[0]))
	var after := (Vector3(c[1]) - Vector3(b[1])) / (float(c[0]) - float(b[0]))
	var slope := Vector3.ZERO
	for axis in range(3):
		if before[axis] * after[axis] > 0.0000001:
			slope[axis] = 2.0 * before[axis] * after[axis] / (before[axis] + after[axis])
	return slope

static func camera_values(mode: int, age: float) -> Vector3:
	var t := clock(mode, age)
	var key := Vector2(0.39, 0)
	var bank := 0.0
	match mode:
		Mode.ROLL:
			key = sample(ROLL_CAMERA, t)
			bank = -sin(t * PI) * 0.16
		Mode.DIVE:
			key = sample(DIVE_CAMERA, t)
			bank = sin(t * PI) * 0.052
		Mode.SETTLE:
			key = sample(SETTLE_CAMERA, t)
		Mode.RISE:
			key = sample(RISE_CAMERA, t)
			bank = 0.095 * sin(t * TAU) * sin(t * PI)
		Mode.DOWN:
			key.x += sin(age * 2.4) * 0.006
	return Vector3(key.x, key.y, bank)


static func frame(mode: int, age: float, base: Transform3D, rest: Array[Transform3D]) -> Array[Transform3D]:
	var t := clock(mode, age)
	var result: Array[Transform3D]
	match mode:
		Mode.ROLL:
			result = _roll(t, rest)
		Mode.DIVE:
			var air := smoothstep(0, 1, t)
			var reach := sin(t * PI)
			result = _reach_pose(air, reach, 0.0, rest)
		Mode.SETTLE:
			var recoil := sin(t * PI) * (1.0 - t) * 0.054
			result = _reach_pose(1.0, 0.0, -recoil, rest)
		Mode.DOWN:
			result = _reach_pose(1.0, 0.0, sin(age * 2.4) * 0.006, rest)
		Mode.RISE:
			result = _rise(t, rest)
		_:
			result = _rest(rest)
	for i in range(result.size()):
		result[i] = base * result[i]
	return result


static func _roll(t: float, rest: Array[Transform3D]) -> Array[Transform3D]:
	# Fold each joint in its own local frame before carrying the whole
	# skeleton around the shoulder. The knee only closes in flexion.
	var tuck := smoothstep(0.02, 0.24, t) * (1.0 - smoothstep(0.72, 1.0, t))
	var close := smoothstep(0.06, 0.29, t) * (1.0 - smoothstep(0.70, 0.92, t))
	var angle := -TAU * smoothstep(0.13, 0.89, t)
	var roll := Basis.from_euler(Vector3(angle, sin(t * PI) * 0.14, sin(t * PI) * -0.16))
	var result: Array[Transform3D] = []
	for i in range(rest.size()):
		var local := rest[i]
		var part_angle := 0.0
		match i:
			Limbs.Part.PELVIS:
				local.origin += Vector3(-0.035 * tuck, -0.29 * tuck, -0.035 * tuck)
				local.basis = roll * Basis(Vector3.RIGHT, -0.20 * tuck)
			Limbs.Part.TORSO: part_angle = -0.37 * tuck
			Limbs.Part.HEAD: part_angle = -0.27 * tuck
			Limbs.Part.LEFT_ARM: part_angle = 1.07 * close
			Limbs.Part.RIGHT_ARM: part_angle = 0.82 * close
			Limbs.Part.LEFT_FOREARM, Limbs.Part.RIGHT_FOREARM: part_angle = 1.48 * tuck
			Limbs.Part.LEFT_THIGH: part_angle = 1.42 * tuck
			Limbs.Part.RIGHT_THIGH: part_angle = 1.12 * tuck
			Limbs.Part.LEFT_SHIN: part_angle = -1.92 * tuck
			Limbs.Part.RIGHT_SHIN: part_angle = -1.78 * tuck
			Limbs.Part.LEFT_FOOT, Limbs.Part.RIGHT_FOOT: part_angle = 0.25 * tuck
		local.basis *= Basis(Vector3.RIGHT, part_angle)
		var parent: int = Limbs.PARENTS[i]
		result.append(local if parent < 0 else result[parent] * local)
	# Keep the tucked helmet, elbows and heels above the contact plane, even
	# through the inverted part of the roll. Lift the whole rig, not joints.
	var lowest := INF
	for i in range(result.size()):
		var clearance := 0.085
		if i == Limbs.Part.HEAD:
			lowest = minf(lowest, (result[i] * Vector3(0, 0.165, 0)).y - 0.221)
			continue
		if i in [Limbs.Part.LEFT_FOOT, Limbs.Part.RIGHT_FOOT]:
			clearance = 0.14
		lowest = minf(lowest, result[i].origin.y - clearance)
	var lift := maxf(-lowest, 0.0)
	for i in range(result.size()):
		result[i].origin.y += lift
	return result


static func _rest(rest: Array[Transform3D]) -> Array[Transform3D]:
	var result: Array[Transform3D] = []
	for i in range(rest.size()):
		var parent: int = Limbs.PARENTS[i]
		result.append(rest[i] if parent < 0 else result[parent] * rest[i])
	return result


static func _body(hip: Vector3, angles: Vector3, bank: float, rest: Array[Transform3D]) -> Array[Transform3D]:
	var result: Array[Transform3D] = []
	result.resize(Limbs.PART_COUNT)
	result[0] = Transform3D(Basis.from_euler(Vector3(angles.x, 0, bank * 0.60)), hip)
	result[1] = Transform3D(Basis.from_euler(Vector3(angles.y, 0, bank)), result[0] * rest[1].origin)
	result[2] = Transform3D(Basis.from_euler(Vector3(angles.z, 0, bank * 0.30)), result[1] * rest[2].origin)
	return result


static func _reach_pose(low: float, reach: float, bounce: float, rest: Array[Transform3D]) -> Array[Transform3D]:
	var upright := _rest(rest)
	var center := Vector3(rest[0].origin).lerp(RISE_PELVIS[0][1], low) + Vector3.UP * bounce
	var angles := Vector3.ZERO.lerp(RISE_ANGLES[0][1], low)
	var result := _body(center, angles, reach * 0.035, rest)
	for side in range(2):
		var sign := side * 2.0 - 1.0
		var arm: int = Limbs.FIRST[side]
		var leg: int = Limbs.FIRST[side + 2]
		var hands_up := Vector3(sign * 0.30, 0.09 + maxf(bounce, 0), -0.57)
		var feet_back := Vector3(sign * 0.165, 0.13, 0.63)
		var hand := upright[arm + 2].origin.lerp(hands_up, low) + Vector3(0, 0.08, -0.27) * reach
		var foot := upright[leg + 2].origin.lerp(feet_back, low) + Vector3(0, 0.14, 0.12) * reach
		var shoulder := result[1] * rest[arm].origin
		var hip := result[0] * rest[leg].origin
		var leg_pole := result[0].basis * Vector3(0.16 * sign, 0, -1)
		var arm_pole := Vector3(sign * 0.9, -0.45, 0.70)
		var palm := Basis(Vector3.RIGHT, low * -0.61 - reach * 0.30)
		var boot := Basis(Vector3.RIGHT, low * -1.16)
		_chain(result, rest, arm, shoulder, hand, arm_pole, palm)
		_chain(result, rest, leg, hip, foot, leg_pole, boot)
	return result


static func _rise(t: float, rest: Array[Transform3D]) -> Array[Transform3D]:
	var upright := _rest(rest)
	var angles := curve(RISE_ANGLES, t)
	var pelvis := curve(RISE_PELVIS, t)
	var bank := -sin(t * PI) * 0.12
	var result := _body(pelvis, angles, bank, rest)
	for side in range(2):
		var sign := side * 2.0 - 1.0
		var arm: int = Limbs.FIRST[side]
		var leg: int = Limbs.FIRST[side + 2]
		var shoulder := result[1] * rest[arm].origin
		var hip := result[0] * rest[leg].origin

		# Palms stay in place during the weight transfer. Release the rear
		# hand first, sweep it out for balance, then let both arms settle.
		var release := smoothstep(0.29, 0.55, t) if side == 0 else smoothstep(0.23, 0.49, t)
		var ease := smoothstep(0.56, 1.0, t)
		var hanging := shoulder + Vector3(sign * 0.11, -0.31, -0.16)
		hanging = hanging.lerp(upright[arm + 2].origin, ease)
		var hand := Vector3(sign * 0.30, 0.09, -0.57).lerp(hanging, release)
		var palm := Basis(Vector3.RIGHT, lerpf(-0.61, -0.13 * (1.0 - ease), release))
		_chain(result, rest, arm, shoulder, hand, Vector3(sign * 0.9, -0.45, 0.70), palm)

		var rear := Vector3(sign * 0.165, 0.13, 0.63)
		var stand_at := upright[leg + 2].origin
		var shoe_z := 0.0
		var ankle := rear
		if side == 0:
			# Leading sole plants while the rear knee is still down.
			var tap := smoothstep(0.13, 0.51, t)
			var planted := stand_at + Vector3(-0.013, 0, -0.225)
			ankle = rear.lerp(planted, tap) + Vector3(-0.085, 0.037, 0.0) * sin(PI * tap)
			var bring_in := smoothstep(0.80, 1, t)
			ankle = ankle.lerp(stand_at, bring_in) + Vector3.UP * (sin(PI * bring_in) * 0.045)
			shoe_z = -1.16 * (1.0 - tap)
		else:
			var tuck := smoothstep(0.13, 0.55, t)
			var step := smoothstep(0.54, 0.90, t)
			ankle = rear.lerp(Vector3(sign * 0.16, 0.17, 0.24), tuck).lerp(stand_at, step)
			ankle.y += sin(PI * step) * 0.062
			shoe_z = lerpf(-1.16, -0.62, tuck) * (1.0 - step)
		var knee_pole := result[0].basis * Vector3(0.16 * sign, 0, -1)
		_chain(result, rest, leg, hip, ankle, knee_pole, Basis(Vector3.RIGHT, shoe_z))
	# Exit is exactly the authored standing frame (including resting wrists).
	# Blend only rotations in parent space as the last contact is released.
	return _end_in_rest(result, upright, rest, smoothstep(0.87, 1.0, t))


static func _end_in_rest(active: Array[Transform3D], upright: Array[Transform3D], rest: Array[Transform3D],
		weight: float) -> Array[Transform3D]:
	if weight <= 0.0:
		return active
	var result: Array[Transform3D] = []
	for i in range(active.size()):
		var parent: int = Limbs.PARENTS[i]
		if parent < 0:
			result.append(active[i].interpolate_with(upright[i], weight))
			continue
		var a := active[parent].affine_inverse() * active[i]
		var turn := a.basis.slerp(rest[i].basis, weight).orthonormalized()
		var offset := a.origin.lerp(rest[i].origin, weight)
		offset = offset.normalized() * rest[i].origin.length() if offset.length_squared() > 0.00001 else offset
		result.append(result[parent] * Transform3D(turn, offset))
	return result


static func _chain(pose: Array[Transform3D], rest: Array[Transform3D], part: int, root: Vector3, goal: Vector3,
		pole: Vector3, terminal: Basis) -> void:
	var a := rest[part + 1].origin.length()
	var b := rest[part + 2].origin.length()
	var reach := goal - root
	var axis := reach.normalized()
	if axis.length_squared() < 0.001:
		axis = Vector3.DOWN
	var dist := clampf(reach.length(), absf(a - b) + 0.025, a + b - 0.0008)
	var bend := pole.slide(axis).normalized()
	if part >= Limbs.Part.LEFT_THIGH:
		# The knee hinge is across the suit. Derive forward from the
		# moving thigh-to-boot line; a projected static forward pole
		# changes sides when the foot passes underneath during a tuck.
		var sagittal := Vector3.RIGHT.cross(axis).normalized()
		var outward := Vector3.RIGHT.slide(axis).normalized()
		bend = (sagittal + outward * pole.x * 0.20).normalized()
	if bend.length_squared() < 0.001:
		bend = Vector3.FORWARD.slide(axis).normalized()
	var along := (a * a - b * b + dist * dist) / (2.0 * dist)
	var joint := root + axis * along + bend * sqrt(maxf(0.0, a * a - along * along))
	var end := root + axis * dist
	pose[part] = Transform3D(Prone.aim_down(joint - root, Vector3.RIGHT), root)
	pose[part + 1] = Transform3D(Prone.aim_down(end - joint, Vector3.RIGHT), joint)
	pose[part + 2] = Transform3D(terminal, end)


