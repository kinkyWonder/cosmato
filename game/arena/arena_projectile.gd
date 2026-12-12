extends RefCounted

const Limbs := preload("res://game/player/pilot_limbs.gd")
const Rig := preload("res://game/player/pilot_ragdoll.gd")

enum Result { EMBEDDED, THROUGH }

# Values describe only the room game's damage budget and animation response.
# caliber scales the damage one round deposits in a body part.
const AUTOMATIC := {"id": "automatic", "range": 34.0, "trace_range": 85.0, "energy": 1.15, "caliber": 1.25, "penetration": 0.47, "motion": 2.85}
const COMPACT := {"id": "compact", "range": 24.0, "trace_range": 60.0, "energy": 0.80, "caliber": 0.85, "penetration": 0.33, "motion": 2.25}
const PISTOL := {"id": "pistol", "range": 30.0, "trace_range": 65.0, "energy": 1.0, "caliber": 1.0, "penetration": 0.39, "motion": 2.45}
const HELIX := {"id": "helix", "range": 40.0, "trace_range": 75.0, "energy": 1.16, "caliber": 1.12, "penetration": 0.0, "motion": 3.1}
const WISP := {"id": "wisp", "range": 28.0, "trace_range": 60.0, "energy": 1.22, "caliber": 1.16, "penetration": 0.0, "motion": 2.0}
const RIFLE := {"id": "rifle", "range": 59.0, "trace_range": 115.0, "energy": 1.0, "caliber": 1.0, "penetration": 0.39, "motion": 2.45}


static func trace(space: PhysicsDirectSpaceState3D, targets: Array[Dictionary], eye: Vector3,
		muzzle: Vector3, aim: Vector3, profile: Dictionary) -> Dictionary:
	if not eye.is_finite() or not muzzle.is_finite() or not aim.is_finite() or aim.is_zero_approx():
		var origin := eye if eye.is_finite() else Vector3.ZERO
		return {"muzzle": origin, "direction": Vector3.ZERO, "surface": {}, "hit": {}, "end": origin}
	aim = aim.normalized()
	var cover := _wall(space, eye, muzzle)
	if not cover.is_empty():
		return {"muzzle": eye.lerp(cover.position, 0.90), "direction": aim, "surface": cover, "hit": {}, "end": cover.position}
	var range_limit := float(profile.get("trace_range", profile.range))
	var wanted := eye + aim * range_limit
	var sight_wall := _wall(space, eye, wanted)
	var sight_distance := range_limit if sight_wall.is_empty() else eye.distance_to(sight_wall.position)
	var sight_body := _nearest(targets, eye, aim, sight_distance)
	if not sight_body.is_empty():
		# Converge *inside* the visible chord, including narrow silhouette
		# edges where a fixed offset would already be behind the avatar.
		var entry := float(sight_body.enter)
		var chord := minf(float(sight_body.leave), sight_distance) - entry
		wanted = eye + aim * (entry + minf(0.065, chord * 0.5))
	elif not sight_wall.is_empty():
		wanted = sight_wall.position + aim * 0.015
	# At touching distance the visual item may extend beyond the target.
	# The eye-to-item obstruction check above always takes precedence.
	if (wanted - muzzle).dot(aim) <= 0.001:
		muzzle = eye
	var direction := muzzle.direction_to(wanted)
	if direction.is_zero_approx():
		direction = aim
	var wall := _wall(space, muzzle, muzzle + direction * range_limit)
	var limit := range_limit if wall.is_empty() else muzzle.distance_to(wall.position)
	var hit := _nearest(targets, muzzle, direction, limit)
	if not hit.is_empty():
		var depth := float(hit.leave) - float(hit.enter)
		var penetration := float(profile.penetration)
		var through := _thin(hit.part, depth) and penetration > depth * 1.65 and float(hit.leave) < limit
		hit.result = Result.THROUGH if through else Result.EMBEDDED
		hit.energy = float(profile.energy) * damage_scale(eye.distance_to(hit.world), float(profile.range))
		hit.remaining = maxf(0.0, penetration - depth * 1.65) if through else 0.0
		hit.profile = profile.id
		hit.direction = direction
		if not through:
			wall = {}
	var endpoint := muzzle + direction * range_limit
	if not wall.is_empty():
		endpoint = wall.position
		# One short, purely cosmetic bounce for shallow glancing hits.
		var normal: Vector3 = wall.normal
		var incidence := absf(direction.dot(normal))
		if incidence > 0.035 and incidence < 0.32:
			var start: Vector3 = endpoint + normal * 0.035
			var desired := start + direction.bounce(normal) * 2.4
			var stop := _wall(space, start, desired)
			wall.ricochet = stop.get("position", desired)
	elif not hit.is_empty():
		endpoint = hit.world
	return {"muzzle": muzzle, "direction": direction, "hit": hit, "surface": wall, "end": endpoint}


# Arcade balance curve in scene units. At short range the previous
# damage is unchanged; long shots drop smoothly to the same floor.
static func damage_scale(distance: float, range_limit: float = 36.0) -> float:
	var first := range_limit * 0.085
	return lerpf(1.0, 0.38, smoothstep(first, range_limit, distance))


static func _wall(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3) -> Dictionary:
	if from == to:
		return {}
	var ray := PhysicsRayQueryParameters3D.create(from, to, 1)
	ray.hit_from_inside = true
	var result := space.intersect_ray(ray)
	if result.is_empty():
		return {}
	return {"position": result.position, "normal": result.normal}


static func _nearest(targets: Array[Dictionary], from: Vector3, direction: Vector3, limit: float) -> Dictionary:
	var best: Dictionary = {}
	for target in targets:
		var frame: Array[Transform3D] = target.frame
		for part in range(frame.size()):
			if not Limbs.has_part(target.mask, part):
				continue
			var segment := frame[part]
			if not segment.is_finite() or is_zero_approx(segment.basis.determinant()):
				continue
			var center := Vector3(Rig.PADDING[part])
			var size := _half_extent(part)
			var inverse := segment.affine_inverse()
			var local_from := inverse * from
			var local_direction := inverse.basis * direction
			var first := (local_from - center) / size
			var tangent := local_direction / size
			var a := tangent.length_squared()
			if a <= 0.000001:
				continue
			# Closest approach in the pose's local unit sphere. Unlike a
			# quadratic discriminant this avoids subtracting two large,
			# nearly equal values at the edge of a distant avatar.
			var along := -first.dot(tangent) / a
			var span := 1.0 - (first + tangent * along).length_squared()
			if span <= 0.0:
				continue
			var spread := sqrt(span / a)
			var leave := along + spread
			var enter := maxf(0.0, along - spread)
			if leave <= 0.0 or enter >= limit:
				continue
			limit = enter
			var entry := local_from + local_direction * enter
			var exit := local_from + local_direction * leave
			best = {"peer": target.peer, "part": part, "enter": enter, "leave": leave,
				"world": segment * entry, "entry": entry, "exit": exit,
				"inner": ((entry - center) / (size * size)).normalized(),
				"outer": ((exit - center) / (size * size)).normalized()}
	return best


static func _thin(part: int, depth: float) -> bool:
	if part in [Limbs.Part.LEFT_HAND, Limbs.Part.RIGHT_HAND, Limbs.Part.LEFT_FOOT, Limbs.Part.RIGHT_FOOT]:
		return true
	return depth < 0.113 and part in [Limbs.Part.LEFT_FOREARM, Limbs.Part.RIGHT_FOREARM, Limbs.Part.LEFT_SHIN, Limbs.Part.RIGHT_SHIN]


static func _half_extent(part: int) -> Vector3:
	match part:
		Limbs.Part.PELVIS:
			return Vector3(0.215, 0.115, 0.154)
		Limbs.Part.TORSO:
			return Vector3(0.211, 0.277, 0.165)
		Limbs.Part.HEAD:
			return Vector3(0.215, 0.212, 0.211)
		Limbs.Part.LEFT_FOOT, Limbs.Part.RIGHT_FOOT:
			return Rig.FOOT_SIZE * 0.54
	var width := float(Rig.RADII[part]) * 1.12
	return Vector3(width, float(Rig.LENGTHS[part]) * 0.52, width)
