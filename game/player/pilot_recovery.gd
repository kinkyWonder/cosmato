extends RefCounted

const Limbs := preload("res://game/player/pilot_limbs.gd")

var start: Array[Transform3D]
var turning: Array[Transform3D] = []
var brace: Array[Transform3D]
var supported: Array[Transform3D]
var finish: Array[Transform3D]
var destination: Vector3
var yaw: float
var elapsed := 0.0
var duration := 1.15
# Posture reached at the end: 0 stands up, 3 (prone) props the chest on the elbows.
var mode := 0


func _init(from: Array[Transform3D], rest: Array[Transform3D], mask: int, at: Vector3, facing: float, roll_side: float,
		target: Array[Transform3D] = [], target_mode := 0) -> void:
	start = from
	destination = at
	yaw = facing
	var feet := Limbs.full_legs(mask)
	var back := -from[Limbs.Part.TORSO].basis.z.y > 0.18
	if not target.is_empty():
		mode = target_mode
		duration = 0.85 + (0.25 if back else 0.0)
		if back:
			turning = _roll_onto_side(from, roll_side)
		brace = target
		supported = target
		finish = target
		return
	duration = (1.14 if feet == 2 else 1.36) + (0.19 if back else 0.0)
	var base := Transform3D(Basis(Vector3.UP, yaw), destination)
	if back:
		turning = _roll_onto_side(from, roll_side)
	var lean := -1.08
	brace = _stance(base, rest, mask, 0.27, lean, -0.20, true)
	supported = _stance(base, rest, mask, 0.41 if feet < 2 else 0.57, -0.44, -0.06, true)
	finish = _stance(base, rest, mask, rest[0].origin.y - Limbs.height_drop(mask), 0.0, 0.0, false)


func frame(t: float) -> Array[Transform3D]:
	if mode != 0:
		if turning.is_empty():
			return _blend(start, finish, smoother(clampf(t, 0.0, 1.0)))
		if t < 0.35:
			return _blend(start, turning, smoother(t / 0.35))
		return _blend(turning, finish, smoother(clampf((t - 0.35) / 0.65, 0.0, 1.0)))
	if t < 0.43:
		if turning.is_empty():
			return _blend(start, brace, smoother(t / 0.43))
		if t < 0.21:
			return _blend(start, turning, smoother(t / 0.21))
		return _blend(turning, brace, smoother((t - 0.21) / 0.22))
	if t < 0.72:
		return _blend(brace, supported, smoother((t - 0.43) / 0.29))
	return _blend(supported, finish, smoother(clampf((t - 0.72) / 0.28, 0.0, 1.0)))


static func _roll_onto_side(from: Array[Transform3D], side: float) -> Array[Transform3D]:
	var pelvis := from[Limbs.Part.PELVIS].origin
	var axis := from[Limbs.Part.TORSO].basis.y
	axis.y = 0.0
	if axis.length_squared() < 0.01:
		axis = Vector3.FORWARD
	var roll := Basis(axis.normalized(), side * 1.17)
	var lateral := axis.normalized().cross(Vector3.UP) * side * 0.09
	var pose: Array[Transform3D] = []
	for segment in from:
		pose.append(Transform3D(roll * segment.basis, pelvis + roll * (segment.origin - pelvis) + lateral))
	var head := pose[Limbs.Part.HEAD] * Vector3(0, 0.153, 0)
	var chest := pose[Limbs.Part.TORSO] * Vector3(0, 0.285, 0)
	var lift := maxf(0.0, 0.185 - minf(head.y, chest.y))
	for part in range(pose.size()):
		pose[part].origin.y += lift
	return pose



static func smoother(t: float) -> float:
	return t * t * t * (10.0 + t * (-15.0 + 6.0 * t))


static func _blend(a: Array[Transform3D], b: Array[Transform3D], weight: float) -> Array[Transform3D]:
	var pose: Array[Transform3D] = [a[0].interpolate_with(b[0], weight)]
	for part in range(1, a.size()):
		var parent: int = Limbs.PARENTS[part]
		var before := a[parent].affine_inverse() * a[part]
		var after := b[parent].affine_inverse() * b[part]
		pose.append(pose[parent] * before.interpolate_with(after, weight))
	return pose


static func _stance(base: Transform3D, rest: Array[Transform3D], mask: int, hip_height: float,
		lean: float, shift: float, planting: bool) -> Array[Transform3D]:
	var feet := Limbs.full_legs(mask)
	var pose: Array[Transform3D] = []
	for part in range(rest.size()):
		var local := rest[part]
		var turn := 0.0
		match part:
			Limbs.Part.PELVIS:
				local.origin = Vector3(0, hip_height, shift)
			Limbs.Part.TORSO:
				turn = lean
			Limbs.Part.HEAD:
				turn = -lean * 0.44
			Limbs.Part.LEFT_THIGH, Limbs.Part.RIGHT_THIGH:
				turn = 1.16 if planting else Limbs.KNEEL_THIGH if feet == 0 else 0.0
			Limbs.Part.LEFT_SHIN, Limbs.Part.RIGHT_SHIN:
				turn = -1.96 if planting else Limbs.KNEEL_SHIN_ANGLE - Limbs.KNEEL_THIGH if feet == 0 else 0.0
			Limbs.Part.LEFT_FOOT, Limbs.Part.RIGHT_FOOT:
				turn = 0.80 if planting else 0.0
			Limbs.Part.LEFT_ARM, Limbs.Part.RIGHT_ARM:
				turn = 0.48 if planting else 0.0
			Limbs.Part.LEFT_FOREARM, Limbs.Part.RIGHT_FOREARM:
				turn = 0.60 if planting else 0.12
		local.basis = local.basis * Basis(Vector3.RIGHT, turn)
		pose.append(base * local if part == 0 else pose[Limbs.PARENTS[part]] * local)
	if planting:
		for side in range(2):
			if Limbs.loss(mask, side) == Limbs.Loss.INTACT:
				var hand := base * Vector3((side * 2 - 1) * 0.32, 0.085, -0.46)
				_plant_hand(pose, rest, Limbs.FIRST[side], hand, base.basis.x)
	return pose


static func _plant_hand(pose: Array[Transform3D], rest: Array[Transform3D], arm: int, touch: Vector3, lateral: Vector3) -> void:
	var shoulder := pose[arm].origin
	var ray := touch - shoulder
	if ray.length_squared() < 0.001:
		return
	var upper := rest[arm + 1].origin.length()
	var forearm := rest[arm + 2].origin.length()
	var reach := clampf(ray.length(), absf(upper - forearm) + 0.01, upper + forearm - 0.012)
	var direction := ray.normalized()
	var along := (upper * upper + reach * reach - forearm * forearm) / (2.0 * reach)
	var pole := Vector3.UP.slide(direction)
	if pole.length_squared() < 0.001:
		pole = lateral.slide(direction)
	pole = pole.normalized()
	var elbow := shoulder + direction * along + pole * sqrt(maxf(0.0, upper * upper - along * along))
	var wrist := shoulder + direction * reach
	pose[arm].basis = _aim_down(elbow - shoulder, lateral)
	pose[arm + 1] = Transform3D(_aim_down(wrist - elbow, lateral), elbow)
	pose[arm + 2] = Transform3D(pose[arm + 1].basis, wrist)


static func _aim_down(direction: Vector3, lateral: Vector3) -> Basis:
	var up := -direction.normalized()
	var right := lateral.slide(up)
	if right.length_squared() < 0.001:
		right = Vector3.UP.slide(up)
	right = right.normalized()
	return Basis(right, up, right.cross(up)).orthonormalized()
