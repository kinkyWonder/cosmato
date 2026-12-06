extends RefCounted

enum Limb { LEFT_ARM, RIGHT_ARM, LEFT_LEG, RIGHT_LEG }
enum Loss { INTACT, LOWER, WHOLE }

const COUNT := 4
const NEAR_JOINT := 2.5
const NEAR_TIP := 5.0

const JOINTS := [
	Vector3(-0.25, 1.21, 0), Vector3(0.25, 1.21, 0),
	Vector3(-0.13, 0.76, 0), Vector3(0.13, 0.76, 0)]
const CUTS := [
	Vector3(-0.29, 0.98, 0), Vector3(0.29, 0.98, 0),
	Vector3(-0.13, 0.45, 0), Vector3(0.13, 0.45, 0)]
const TIPS := [
	Vector3(-0.31, 0.83, 0), Vector3(0.31, 0.83, 0),
	Vector3(-0.13, 0.23, 0), Vector3(0.13, 0.23, 0)]


static func loss(mask: int, limb: int) -> int:
	return (mask >> (limb * 2)) & 3


static func with_loss(mask: int, limb: int, state: int) -> int:
	var shift := limb * 2
	return (mask & ~(3 << shift)) | (state << shift)


static func full_legs(mask: int) -> int:
	return int(loss(mask, Limb.LEFT_LEG) == Loss.INTACT) + int(loss(mask, Limb.RIGHT_LEG) == Loss.INTACT)


static func throwing_hand(mask: int) -> int:
	if loss(mask, Limb.RIGHT_ARM) == Loss.INTACT:
		return Limb.RIGHT_ARM
	if loss(mask, Limb.LEFT_ARM) == Loss.INTACT:
		return Limb.LEFT_ARM
	return -1


static func hits(mask: int, origin: Vector3, yaw: float, point: Vector3) -> Array[Dictionary]:
	var candidates: Array[Dictionary] = []
	for limb in range(COUNT):
		var old := loss(mask, limb)
		if old == Loss.WHOLE:
			continue
		var joint: Vector3 = origin + JOINTS[limb].rotated(Vector3.UP, yaw)
		var cut: Vector3 = origin + CUTS[limb].rotated(Vector3.UP, yaw)
		var tip: Vector3 = origin + TIPS[limb].rotated(Vector3.UP, yaw)
		if joint.distance_to(point) <= NEAR_JOINT:
			var end := cut if old == Loss.LOWER else tip
			candidates.append({"limb": limb, "state": Loss.WHOLE, "old": old,
				"cut": joint, "at": joint.lerp(end, 0.53), "distance": joint.distance_to(point)})
		elif old == Loss.INTACT and tip.distance_to(point) <= NEAR_TIP:
			candidates.append({"limb": limb, "state": Loss.LOWER, "old": old,
				"cut": cut, "at": cut.lerp(tip, 0.72), "distance": tip.distance_to(point)})
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if not is_equal_approx(a.distance, b.distance):
			return a.distance < b.distance
		return a.limb < b.limb)
	return candidates.slice(0, 2)
