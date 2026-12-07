extends RefCounted

# Pose of a pilot without legs who props the chest up on the elbows. The frame
# is computed the same way on the host and on every peer from the replicated
# position, body heading and how far the gun arm is raised.

const Limbs := preload("res://game/player/pilot_limbs.gd")
const PELVIS_HEIGHT := 0.15
const LIE := -PI * 0.5 + 0.12
const CHEST_RISE := 0.30
const SHOOT_RISE := 0.10
const UPPER_ARM := 0.215
const FOREARM := 0.188
const THIGH := 0.315
const SHIN := 0.293
const EYE := Vector3(0, 0.157, -0.18)
const MAX_TURN := 1.35
const TURN_FOLLOW := 0.8
const TURN_RATE := 1.4
const PITCH_DOWN := -0.55
const PITCH_UP := 0.7


# Leaning on elbows needs at least one forearm; losing every leg is the trigger.
static func can_prone(mask: int) -> bool:
	return Limbs.supports(mask) == 0 and (Limbs.loss(mask, Limbs.Limb.LEFT_ARM) <= Limbs.Loss.TIP \
		or Limbs.loss(mask, Limbs.Limb.RIGHT_ARM) <= Limbs.Loss.TIP)


# The most intact arm that can still hold a pistol: it needs the hand.
static func gun_hand(mask: int) -> int:
	return Limbs.throwing_hand(mask)


static func frame(base: Transform3D, rest: Array[Transform3D], mask: int, raise: float) -> Array[Transform3D]:
	var pose: Array[Transform3D] = []
	pose.resize(Limbs.PART_COUNT)
	var heading := base.basis.orthonormalized()
	var forward := -heading.z
	var right := heading.x
	var pelvis := Transform3D(heading * Basis(Vector3.RIGHT, LIE), base.origin + Vector3.UP * PELVIS_HEIGHT)
	pose[Limbs.Part.PELVIS] = pelvis
	var rise := CHEST_RISE + SHOOT_RISE * clampf(raise, 0.0, 1.0)
	var torso := pelvis * Transform3D(Basis(Vector3.RIGHT, rise), rest[Limbs.Part.TORSO].origin)
	pose[Limbs.Part.TORSO] = torso
	# Hold the helmet nearly level so the eyes look out along the floor.
	pose[Limbs.Part.HEAD] = Transform3D(heading * Basis(Vector3.RIGHT, -0.08), torso * rest[Limbs.Part.HEAD].origin)
	for side in range(2):
		var arm: int = Limbs.FIRST[side]
		var shoulder := torso * rest[arm].origin
		var sign := -1.0 if side == 0 else 1.0
		var elbow_target := Vector3(shoulder.x, base.origin.y + 0.105, shoulder.z) + forward * 0.05 - right * sign * 0.02
		var upper_direction := (elbow_target - shoulder).normalized()
		var elbow := shoulder + upper_direction * UPPER_ARM
		var along := (forward * 0.93 - right * sign * 0.33)
		along.y = 0.0
		along = along.normalized()
		pose[arm] = Transform3D(aim_down(upper_direction, right), shoulder)
		pose[arm + 1] = Transform3D(aim_down(along, right), elbow)
		pose[arm + 2] = Transform3D(pose[arm + 1].basis, elbow + along * FOREARM)
	for side in range(2):
		var thigh: int = Limbs.FIRST[side + 2]
		var hip := pelvis * rest[thigh].origin
		var back := (-forward + Vector3.DOWN * 0.08).normalized()
		var knee := hip + back * THIGH
		pose[thigh] = Transform3D(aim_down(back, right), hip)
		pose[thigh + 1] = Transform3D(pose[thigh].basis, knee)
		pose[thigh + 2] = Transform3D(pose[thigh].basis, knee + back * SHIN)
	return pose


static func eye(head: Transform3D) -> Vector3:
	return head * EYE


static func aim_down(direction: Vector3, lateral: Vector3) -> Basis:
	var up := -direction.normalized()
	var side := lateral.slide(up)
	if side.length_squared() < 0.001:
		side = Vector3.FORWARD.slide(up)
	side = side.normalized()
	return Basis(side, up, side.cross(up)).orthonormalized()
