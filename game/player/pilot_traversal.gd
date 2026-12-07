extends RefCounted

## Stylized suit traversal. The camera follows its own tracks so the roll
## reads in first person without tumbling the entire horizon upside down.

const Limbs := preload("res://game/player/pilot_limbs.gd")
const Prone := preload("res://game/player/pilot_prone.gd")

enum Mode { NONE, ROLL, DIVE, SETTLE, DOWN, RISE }

const ROLL_TIME := 0.66
const SETTLE_TIME := 0.28
const RISE_TIME := 0.71
const DIVE_POSE_TIME := 0.27

# Eased keyframes: x = normalized age, y = eye height, z = pitch.
const ROLL_CAMERA := [
	Vector3(0, 1.57, 0), Vector3(0.20, 1.06, -0.17), Vector3(0.48, 0.54, -0.29),
	Vector3(0.72, 0.72, 0.075), Vector3(1, 1.57, 0)]
const DIVE_CAMERA := [
	Vector3(0, 1.57, 0), Vector3(0.28, 1.38, -0.10), Vector3(0.70, 0.66, -0.32),
	Vector3(1, 0.37, -0.12)]
const SETTLE_CAMERA := [Vector3(0, 0.37, -0.12), Vector3(0.34, 0.32, -0.18), Vector3(1, 0.39, 0)]
const RISE_CAMERA := [
	Vector3(0, 0.39, 0), Vector3(0.24, 0.49, -0.16), Vector3(0.56, 1.04, -0.08),
	Vector3(0.81, 1.43, 0.045), Vector3(1, 1.57, 0)]


static func clock(mode: int, age: float) -> float:
	match mode:
		Mode.ROLL: return clampf(age / ROLL_TIME, 0.0, 1.0)
		Mode.DIVE: return clampf(age / DIVE_POSE_TIME, 0.0, 1.0)
		Mode.SETTLE: return clampf(age / SETTLE_TIME, 0.0, 1.0)
		Mode.RISE: return clampf(age / RISE_TIME, 0.0, 1.0)
	return 0.0


static func sample(keys: Array, t: float) -> Vector2:
	for i in range(1, keys.size()):
		var a: Vector3 = keys[i - 1]
		var b: Vector3 = keys[i]
		if t <= b.x:
			return Vector2(a.y, a.z).lerp(Vector2(b.y, b.z), smoothstep(a.x, b.x, t))
	var last: Vector3 = keys[-1]
	return Vector2(last.y, last.z)


static func camera_values(mode: int, age: float) -> Vector3:
	var t := clock(mode, age)
	var key := Vector2(0.39, 0)
	var bank := 0.0
	match mode:
		Mode.ROLL:
			key = sample(ROLL_CAMERA, t)
			bank = -sin(t * PI) * 0.19
		Mode.DIVE:
			key = sample(DIVE_CAMERA, t)
			bank = sin(t * PI) * 0.065
		Mode.SETTLE:
			key = sample(SETTLE_CAMERA, t)
		Mode.RISE:
			key = sample(RISE_CAMERA, t)
			bank = -sin(t * PI) * 0.075
		Mode.DOWN:
			key.x += sin(age * 2.4) * 0.006
	return Vector3(key.x, key.y, bank)


static func frame(mode: int, age: float, base: Transform3D, rest: Array[Transform3D], mask: int,
		ordinary: Array[Transform3D], tuck: Array[Transform3D]) -> Array[Transform3D]:
	var t := clock(mode, age)
	if mode == Mode.ROLL:
		# Tuck, rotate through one full forward somersault, then uncurl.
		var wrap := smoothstep(0.02, 0.25, t) * (1.0 - smoothstep(0.80, 1.0, t))
		var angle := -TAU * smoothstep(0.09, 0.88, t)
		var rot := base.basis * Basis(Vector3.RIGHT, angle) * base.basis.inverse()
		var pivot := base.origin + Vector3.UP * 0.60
		var compact: Array[Transform3D] = []
		for part in tuck:
			compact.append(Transform3D((rot * part.basis).orthonormalized(), pivot + rot * (part.origin - pivot) * 0.88))
		return blend(ordinary, compact, wrap)

	var low := Prone.frame(base, rest, mask, 0)
	if mode == Mode.DIVE:
		var carry := smoothstep(0.0, 0.93, t)
		var reach := sin(t * PI) * 0.18
		for i in range(Limbs.Part.LEFT_ARM, Limbs.Part.RIGHT_HAND + 1):
			low[i].origin += -base.basis.z * reach
		return blend(ordinary, low, carry)
	if mode == Mode.SETTLE:
		var recoil := sin(t * PI) * (1.0 - t) * 0.065
		for i in range(low.size()):
			low[i].origin.y += recoil
	if mode == Mode.DOWN:
		for i in range(Limbs.Part.TORSO, Limbs.Part.HEAD + 1):
			low[i].origin.y += sin(age * 2.4) * 0.006
	if mode == Mode.RISE:
		var knee := smoothstep(0.08, 0.52, t)
		var stand := smoothstep(0.47, 1.0, t)
		return blend(blend(low, tuck, knee), ordinary, stand)
	return low


static func blend(a: Array[Transform3D], b: Array[Transform3D], weight: float) -> Array[Transform3D]:
	var result: Array[Transform3D] = []
	for i in range(a.size()):
		result.append(a[i].interpolate_with(b[i], weight))
	return result


static func rest_frame(base: Transform3D, rest: Array[Transform3D], tucked: bool) -> Array[Transform3D]:
	var result: Array[Transform3D] = []
	for i in range(rest.size()):
		var local := rest[i]
		if tucked:
			match i:
				Limbs.Part.PELVIS:
					local.origin.y -= 0.30
					local.basis *= Basis(Vector3.RIGHT, -0.20)
				Limbs.Part.TORSO: local.basis *= Basis(Vector3.RIGHT, -0.22)
				Limbs.Part.HEAD: local.basis *= Basis(Vector3.RIGHT, -0.15)
				Limbs.Part.LEFT_ARM, Limbs.Part.RIGHT_ARM: local.basis *= Basis(Vector3.RIGHT, -0.95)
				Limbs.Part.LEFT_FOREARM, Limbs.Part.RIGHT_FOREARM: local.basis *= Basis(Vector3.RIGHT, -0.63)
				Limbs.Part.LEFT_THIGH, Limbs.Part.RIGHT_THIGH: local.basis *= Basis(Vector3.RIGHT, -0.66)
				Limbs.Part.LEFT_SHIN, Limbs.Part.RIGHT_SHIN: local.basis *= Basis(Vector3.RIGHT, 1.26)
		var parent: int = Limbs.PARENTS[i]
		result.append((base if parent < 0 else result[parent]) * local)
	return result
