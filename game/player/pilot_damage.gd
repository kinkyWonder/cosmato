extends RefCounted

# Host-side damage rules for one pilot life. Every value stays on the host; the
# outcome (limb mask, punctures, blood loss, critical state) is replicated.

const Limbs := preload("res://game/player/pilot_limbs.gd")
const Rig := preload("res://game/player/pilot_ragdoll.gd")
const Wave := preload("res://game/arena/blast_wave.gd")

# Damage one part can absorb before a loss becomes likely. Hands and feet are
# the most fragile segments, the trunk never detaches.
const TOUGHNESS := [4.2, 5.0, 2.2, 2.6, 2.1, 1.3, 2.6, 2.1, 1.3, 3.0, 2.5, 1.5, 3.0, 2.5, 1.5]
# A blast this strong on an exposed helmet is a critical head injury.
const HEAD_BLAST_CRITICAL := 2.4
# Accumulated head damage beyond this share of its toughness is critical too.
const HEAD_SEVERITY_CRITICAL := 1.35
# Keep the fall visible and allow the screen to close before respawning.
const CRITICAL_RESPAWN := 7.6
const CRITICAL_FALL_LIMIT := 2.4
const CRITICAL_BLACK_AT := 5.9
const CRITICAL_BLACK_HOLD := 0.35
# Bleeding speed per active wound, in wound-seconds per second.
const PUNCTURE_BLEED := 1.0
const STUMP_BLEED := [0.0, 1.2, 1.7, 2.3]
# Abstract arena balance units, not a medical model.
const TOTAL_BLEED := 120.0
const BLEED_CAP := 3.0
# Keep incapacitation and walking penalties at their existing point, but
# give the match more time to recover a downed player before the fade.
const INCAPACITATED_AT := 68.4
const VISION_ONSET := 8.0
const VISION_SCALE := 95.0
const VISION_LIMIT := 0.82
# Display scale of the blood bar: about two thirds left when vision is half dark.
const BLOOD_DISPLAY_SCALE := 240.0

var life := -1
var damage := PackedFloat32Array()
var blood_loss := 0.0
var sent_loss := 0.0
var critical := false
var critical_left := 0.0
var critical_age := 0.0
var critical_ground_age := -1.0
var critical_headshot := false
var death_confirmed := false
var killer_seat := -1
var bleeding_attacker_seat := -1
var immobile := false


func reset(next_life: int) -> void:
	life = next_life
	damage = PackedFloat32Array()
	damage.resize(Limbs.PART_COUNT)
	blood_loss = 0.0
	sent_loss = 0.0
	critical = false
	critical_left = 0.0
	critical_age = 0.0
	critical_ground_age = -1.0
	critical_headshot = false
	death_confirmed = false
	killer_seat = -1
	bleeding_attacker_seat = -1
	immobile = false


func damaged() -> bool:
	for value in damage:
		if value > 0.001:
			return true
	return false


# Severity of every part in hundredths of its toughness, for the body panel.
func encoded_severity() -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(Limbs.PART_COUNT)
	for part in range(mini(damage.size(), Limbs.PART_COUNT)):
		bytes[part] = clampi(roundi(severity(part) * 100.0), 0, 255)
	return bytes


# Share of blood the pilot still has, for display only.
static func blood_level(loss: float) -> float:
	return clampf(exp(-maxf(0.0, loss) / BLOOD_DISPLAY_SCALE), 0.0, 1.0)


func add(part: int, amount: float) -> float:
	damage[part] += maxf(0.0, amount)
	return damage[part]


func severity(part: int) -> float:
	return damage[part] / float(TOUGHNESS[part])


static func limb_of(part: int) -> int:
	return -1 if part < Limbs.Part.LEFT_ARM else floori(float(part - Limbs.Part.LEFT_ARM) / 3.0)


# Loss state that removes this segment and everything distal to it.
static func state_of(part: int) -> int:
	return Limbs.Loss.WHOLE - (part - Limbs.Part.LEFT_ARM) % 3


static func point_amount(profile: Dictionary, hit: Dictionary) -> float:
	var deposit := 1.0 if int(hit.get("result", 0)) == 0 else 0.72
	return float(profile.get("caliber", 1.0)) * float(hit.get("energy", 1.0)) * deposit


# Where along the segment the round entered: 0 at the proximal joint, 1 at the
# distal one. Returns the joint that is closer and how close it is (1 = on it).
static func nearest_joint(part: int, entry: Vector3) -> Dictionary:
	var length := float(Rig.LENGTHS[part])
	var along := clampf(-entry.y / maxf(0.01, length), 0.0, 1.0)
	var distal := along > 0.5 and (part - Limbs.Part.LEFT_ARM) % 3 < 2
	var proximity := absf(along - 0.5) * 2.0
	return {"state": state_of(part) - (1 if distal else 0), "proximity": proximity}


# Repeated hits raise the accumulated damage, hits close to a joint and rounds
# with more penetration raise the chance that the joint gives way.
static func point_loss_chance(severity_value: float, proximity: float, profile: Dictionary) -> float:
	var joint := lerpf(0.55, 1.7, clampf(proximity, 0.0, 1.0))
	var pierce := 0.7 + float(profile.get("penetration", 0.3))
	return clampf(pow(maxf(0.0, severity_value), 1.3) * joint * pierce * 0.36, 0.0, 0.95)


static func head_critical_chance(distance: float, head_severity: float, profile: Dictionary) -> float:
	# Pistol balance, in arena units. Clean hits at medium range are usually
	# survivable; repeated head damage still raises the danger without bypassing the cap.
	var kind := str(profile.get("id"))
	# Keep the original precision profile's balance without reporting its
	# impacts as a sidearm; Wisp also uses the capped arcade curve.
	if kind in ["pistol", "compact", "rifle", "wisp"]:
		var base := lerpf(0.45, 0.045, smoothstep(1.75, 12.0, distance))
		var chance := minf(0.66, base + minf(maxf(0.0, head_severity) * 0.075, 0.19))
		return chance * 0.75 if kind == "compact" else chance
	var close := lerpf(0.9, 0.22, smoothstep(2.0, 28.0, distance))
	close *= clampf(0.75 + float(profile.get("penetration", 0.3)) * 0.65, 0.5, 1.0)
	return clampf(close + head_severity * 0.25, 0.0, 0.97)


static func blast_loss_chance(severity_value: float) -> float:
	return smoothstep(0.55, 1.35, severity_value)


# Sample points on one segment in world space. Large segments use more points
# so a wall edge can cover a part of the trunk and leave the rest exposed.
static func samples(frame: Array[Transform3D], part: int) -> PackedVector3Array:
	var segment := frame[part]
	var center := Vector3(Rig.PADDING[part])
	var points := PackedVector3Array([segment * center])
	var reach := float(Rig.LENGTHS[part]) * 0.36
	match part:
		Limbs.Part.TORSO, Limbs.Part.PELVIS:
			var width := float(Rig.RADII[part]) * 0.9
			for offset in [Vector3(width, reach, 0), Vector3(-width, reach, 0), Vector3(width, -reach, 0), Vector3(-width, -reach, 0)]:
				points.append(segment * (center + offset))
		Limbs.Part.HEAD:
			var radius := float(Rig.RADII[part]) * 0.8
			for offset in [Vector3(0, radius, 0), Vector3(radius, 0, 0), Vector3(-radius, 0, 0), Vector3(0, -radius, 0)]:
				points.append(segment * (center + offset))
		Limbs.Part.LEFT_HAND, Limbs.Part.RIGHT_HAND, Limbs.Part.LEFT_FOOT, Limbs.Part.RIGHT_FOOT:
			pass
		_:
			points.append(segment * (center + Vector3(0, reach, 0)))
			points.append(segment * (center - Vector3(0, reach, 0)))
	return points


# Fraction of the segment's sample points that the blast reaches directly.
static func exposure(space: PhysicsDirectSpaceState3D, origin: Vector3, frame: Array[Transform3D], part: int) -> float:
	var points := samples(frame, part)
	var open := 0
	for point in points:
		var ray := PhysicsRayQueryParameters3D.create(origin, point, 1)
		if space.intersect_ray(ray).is_empty():
			open += 1
	return float(open) / float(points.size())


# Per-part blast report: distance, exposure and direct damage for every part
# that is still attached.
static func blast_parts(space: PhysicsDirectSpaceState3D, origin: Vector3, frame: Array[Transform3D], mask: int) -> Array[Dictionary]:
	var report: Array[Dictionary] = []
	for part in range(Limbs.PART_COUNT):
		if not Limbs.has_part(mask, part):
			continue
		var center := frame[part] * Vector3(Rig.PADDING[part])
		var distance := center.distance_to(origin)
		if distance >= Wave.DAMAGE_RADIUS:
			continue
		var open := exposure(space, origin, frame, part)
		report.append({"part": part, "distance": distance, "exposure": open,
			"amount": Wave.damage_at(distance) * open})
	return report


static func vision_dim(loss: float) -> float:
	return VISION_LIMIT * (1.0 - exp(-maxf(0.0, loss - VISION_ONSET) / VISION_SCALE))


static func bleed_rate(mask: int, punctures: int, sealed_mask := 0) -> float:
	var rate := float(punctures) * PUNCTURE_BLEED
	for limb in range(Limbs.COUNT):
		var state := Limbs.loss(mask, limb)
		if state != Limbs.loss(sealed_mask, limb):
			rate += float(STUMP_BLEED[state])
	return rate



static func blood_mobility(loss: float) -> float:
	return 1.0 - 0.46 * smoothstep(25.0, INCAPACITATED_AT, loss)
