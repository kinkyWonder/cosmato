extends RefCounted

enum Limb { LEFT_ARM, RIGHT_ARM, LEFT_LEG, RIGHT_LEG }
enum Loss { INTACT, TIP, LOWER, WHOLE }
enum Part {
	PELVIS, TORSO, HEAD,
	LEFT_ARM, LEFT_FOREARM, LEFT_HAND, RIGHT_ARM, RIGHT_FOREARM, RIGHT_HAND,
	LEFT_THIGH, LEFT_SHIN, LEFT_FOOT, RIGHT_THIGH, RIGHT_SHIN, RIGHT_FOOT,
}

const COUNT := 4
const PART_COUNT := 15
const FIRST := [Part.LEFT_ARM, Part.RIGHT_ARM, Part.LEFT_THIGH, Part.RIGHT_THIGH]
const PARENTS := [-1, 0, 1, 1, 3, 4, 1, 6, 7, 0, 9, 10, 0, 12, 13]
const CUT_RANGE := [0.0, 4.5, 2.7, 1.5]


static func loss(mask: int, limb: int) -> int:
	return (mask >> (limb * 2)) & 3


static func with_loss(mask: int, limb: int, state: int) -> int:
	var shift := limb * 2
	return (mask & ~(3 << shift)) | (state << shift)


static func full_legs(mask: int) -> int:
	return int(loss(mask, Limb.LEFT_LEG) == Loss.INTACT) + int(loss(mask, Limb.RIGHT_LEG) == Loss.INTACT)


static func supports(mask: int) -> int:
	return int(loss(mask, Limb.LEFT_LEG) <= Loss.TIP) + int(loss(mask, Limb.RIGHT_LEG) <= Loss.TIP)


static func height_drop(mask: int) -> float:
	var feet := full_legs(mask)
	return 0.0 if feet == 2 else 0.09 if feet == 1 else 0.38


static func walking_speed(mask: int) -> float:
	var feet := full_legs(mask)
	return 3.4 if feet == 2 else 1.65 if feet == 1 else 0.85 if supports(mask) > 0 else 0.0


static func throwing_hand(mask: int) -> int:
	if loss(mask, Limb.RIGHT_ARM) == Loss.INTACT:
		return Limb.RIGHT_ARM
	if loss(mask, Limb.LEFT_ARM) == Loss.INTACT:
		return Limb.LEFT_ARM
	return -1


static func cut_part(limb: int, state: int) -> int:
	return FIRST[limb] + Loss.WHOLE - state


static func has_part(mask: int, part: int) -> bool:
	if part < Part.LEFT_ARM:
		return true
	var limb := floori(float(part - Part.LEFT_ARM) / 3.0)
	return part < cut_part(limb, loss(mask, limb))


static func wave_contacts(mask: int, frame: Array[Transform3D], at: Vector3) -> Array[Dictionary]:
	var candidates: Array[Dictionary] = []
	for limb in range(COUNT):
		for state in range(Loss.WHOLE, loss(mask, limb), -1):
			var distance := frame[cut_part(limb, state)].origin.distance_to(at)
			if distance <= CUT_RANGE[state]:
				candidates.append({"limb": limb, "state": state, "distance": distance})
				break
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if not is_equal_approx(a.distance, b.distance):
			return a.distance < b.distance
		return int(a.limb) < int(b.limb))
	var torso := frame[Part.TORSO] * Vector3(0, 0.29, 0)
	var distance := torso.distance_to(at)
	var budget := 4 if distance <= 1.5 else 3 if distance <= 2.5 else 2 if distance <= 3.3 else 1
	return candidates.slice(0, budget)


# Both area and point attacks submit joint contacts. Resolve each limb once and
# capture its still-attached segments so repeated hits cannot duplicate pieces.
static func resolve(mask: int, frame: Array[Transform3D], contacts: Array[Dictionary]) -> Dictionary:
	var cuts: Dictionary[int, int] = {}
	for contact in contacts:
		var limb := int(contact.limb)
		var state := int(contact.state)
		if limb >= 0 and limb < COUNT and state > loss(mask, limb) and state <= Loss.WHOLE:
			cuts[limb] = maxi(cuts.get(limb, 0), state)
	var fragments: Array[Dictionary] = []
	for limb in cuts:
		var state := cuts[limb]
		var first := cut_part(limb, state)
		var end := cut_part(limb, loss(mask, limb))
		fragments.append({"first": first, "frames": frame.slice(first, end)})
		mask = with_loss(mask, limb, state)
	return {"mask": mask, "fragments": fragments}
