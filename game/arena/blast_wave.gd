extends RefCounted

const Room := preload("res://game/arena/room.gd")
const RADIUS := 21.0
const DURATION := 0.18
const SPEED := RADIUS / DURATION
# Direct blast damage on an exposed body part falls off with distance from the
# charge. A charge under the feet removes exposed legs, the lethal core reaches
# the helmet only when it is almost directly below or beside it.
const DAMAGE_RADIUS := 7.0
const DAMAGE_PEAK := 8.0
const DAMAGE_FALLOFF := 1.6


const PLATEAU := 3.0
# A solid obstacle between the charge and the listener leaves this share of
# the direct shock. Reflections add on the side that faces the wall.
const SHADOWED := 0.38
const REFLECTION_GAIN := 0.62
const COVER_REFLECTION_GAIN := 0.48
# Arena units and render timing; the fragmentation preset has its own reach.
const FRAGMENT_SHOCK_RADIUS := 24.0
const FRAGMENT_REACH := 14.0
const FRAGMENT_TRAVEL_SPEED := 146.0
const FRAGMENT_FLECKS := 8
const FRAGMENT_TRIES := 7
const FRAGMENT_HITS := 2
const FRAGMENT_WALL_CUES := 6

const Limbs := preload("res://game/player/pilot_limbs.gd")
const Rig := preload("res://game/player/pilot_ragdoll.gd")
const Projectile := preload("res://game/arena/arena_projectile.gd")


# Bounded seeded arcade traces. The game samples candidate silhouettes, then
# stops at the actual first cover surface or first touched segment. These are
# balance values for RoomLink, not a reconstruction of physical fragments.
# Fictional arena shock left in the immediate cover shadow. It is
# deliberately weak, cannot spawn cuts, and disappears rapidly with range.
static func cover_shock_damage(distance: float, body_exposure: float) -> float:
	var near := 1.0 - smoothstep(0.65, 2.9, distance)
	var shadow := 1.0 - clampf(body_exposure, 0.0, 1.0)
	return 0.48 * near * shadow


static func fragment_contacts(space: PhysicsDirectSpaceState3D, source: Vector3,
		peer_id: int, frame: Array[Transform3D], mask: int, random: RandomNumberGenerator,
		wall_cues: Array[Vector3] = []) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	if frame.size() != Limbs.PART_COUNT:
		return found
	if source.distance_squared_to(frame[Limbs.Part.TORSO].origin) > FRAGMENT_REACH * FRAGMENT_REACH:
		return found
	var candidates := PackedInt32Array()
	for part in range(Limbs.PART_COUNT):
		if Limbs.has_part(mask, part):
			candidates.append(part)
	var targets: Array[Dictionary] = [{"peer": peer_id, "mask": mask, "frame": frame}]
	for _attempt in range(FRAGMENT_TRIES):
		if candidates.is_empty() or found.size() >= FRAGMENT_HITS:
			break
		var candidate := random.randi_range(0, candidates.size() - 1)
		var part := candidates[candidate]
		candidates.remove_at(candidate)
		var aim := frame[part] * (Vector3(Rig.PADDING[part]) + Vector3(
			random.randf_range(-0.14, 0.14), random.randf_range(-0.12, 0.12),
			random.randf_range(-0.10, 0.10)))
		var distance := source.distance_to(aim)
		var difficulty := lerpf(0.52, 0.12, smoothstep(0.8, FRAGMENT_REACH, distance))
		if distance < 0.025 or distance > FRAGMENT_REACH or random.randf() >= difficulty:
			continue
		var direction := source.direction_to(aim)
		var ray := PhysicsRayQueryParameters3D.create(source, aim + direction * 0.23, 1)
		ray.hit_from_inside = true
		var wall := space.intersect_ray(ray) if space else {}
		var reach := minf(FRAGMENT_REACH, distance + 0.23)
		if not wall.is_empty():
			reach = minf(reach, source.distance_to(wall.position))
		if reach <= 0.01:
			continue
		var hit := Projectile._nearest(targets, source, direction, reach)
		if hit.is_empty():
			if not wall.is_empty() and reach < distance:
				_record_wall_cue(wall_cues, wall.position)
			continue
		var duplicate := false
		for previous in found:
			if previous.part == hit.part:
				duplicate = true
				break
		if duplicate:
			continue
		hit.direction = direction
		hit.amount = lerpf(0.69, 0.26, clampf(float(hit.enter) / FRAGMENT_REACH, 0.0, 1.0))
		found.append(hit)
	return found

# Cosmetic only: close contacts share a single spark and each burst has a hard
# visual budget. No extra physics casts or uncapped effects are created.
static func _record_wall_cue(cues: Array[Vector3], position: Vector3) -> void:
	if cues.size() >= FRAGMENT_WALL_CUES:
		return
	for existing in cues:
		if existing.distance_squared_to(position) < 0.18 * 0.18:
			return
	cues.append(position)


# Sparse decorative flecks stop at the first piece of arena geometry;
# they never affect collision or damage and do not add replicated nodes.
static func fragment_flecks(space: PhysicsDirectSpaceState3D, source: Vector3,
		seed: int) -> PackedVector3Array:
	var ends := PackedVector3Array()
	var random := RandomNumberGenerator.new()
	random.seed = seed
	var phase := random.randf_range(0.0, TAU)
	for index in range(FRAGMENT_FLECKS):
		var angle := phase + TAU * float(index) / float(FRAGMENT_FLECKS) + random.randf_range(-0.15, 0.15)
		var direction := Vector3(cos(angle), random.randf_range(0.08, 0.25), sin(angle)).normalized()
		var end := source + direction * random.randf_range(FRAGMENT_REACH * 0.72, FRAGMENT_REACH)
		if space:
			var ray := PhysicsRayQueryParameters3D.create(source, end, 1)
			ray.hit_from_inside = true
			var wall := space.intersect_ray(ray)
			if not wall.is_empty():
				end = Vector3(wall.position) - direction * 0.025
		if (end - source).dot(direction) >= 0.13:
			ends.append(end)
	return ends


static func fragment_flight_time(distance: float) -> float:
	return maxf(0.044, distance / FRAGMENT_TRAVEL_SPEED)


static func charge_radius(impulse_only: bool) -> float:
	return RADIUS if impulse_only else FRAGMENT_SHOCK_RADIUS


static func strength_at(distance: float, radius := RADIUS) -> float:
	return 1.0 - smoothstep(PLATEAU, radius, distance)


static func damage_at(distance: float) -> float:
	if distance >= DAMAGE_RADIUS:
		return 0.0
	var fade := 1.0 - smoothstep(DAMAGE_RADIUS * 0.75, DAMAGE_RADIUS, distance)
	return DAMAGE_PEAK * exp(-maxf(0.0, distance) / DAMAGE_FALLOFF) * fade


static func wall_contacts(source: Vector3) -> Array[Dictionary]:
	var contacts: Array[Dictionary] = []
	for wall in _walls():
		var normal: Vector3 = wall.normal
		var distance := float(wall.offset) - source.dot(normal)
		if distance <= RADIUS:
			contacts.append({"point": source + normal * distance, "normal": -normal,
				"delay": maxf(distance, 0.0) / SPEED, "strength": lerpf(1.0, 0.24, maxf(distance, 0.0) / RADIUS)})
	return contacts


static func reflection(source: Vector3, listener: Vector3) -> Dictionary:
	var shortest := INF
	var point := Vector3.ZERO
	for wall in _walls():
		var normal: Vector3 = wall.normal
		var virtual_source := source + normal * 2.0 * (float(wall.offset) - source.dot(normal))
		var ray := virtual_source - listener
		var denominator := ray.dot(normal)
		if denominator <= 0.0001:
			continue
		var t: float = (wall.offset - listener.dot(normal)) / denominator
		if t < 0.0 or t > 1.0:
			continue
		var across := listener + ray * t
		if absf(across.x) > Room.HALF_WIDTH + 0.001 or absf(across.z) > Room.HALF_DEPTH + 0.001:
			continue
		var length := ray.length()
		if length < shortest:
			shortest = length
			point = across
	if is_inf(shortest):
		return {}
	return {"point": point, "delay": clampf(shortest / SPEED, 0.15, 0.32),
		"gain": lerpf(1.0, 0.34, clampf(shortest / (RADIUS * 1.65), 0.0, 1.0))}


# Strongest single bounce of the shock from an outer wall or a face of an inner
# cover wall that reaches the listener along an unobstructed path.
static func strongest_bounce(space: PhysicsDirectSpaceState3D, source: Vector3, listener: Vector3,
		cover: PackedVector3Array) -> Dictionary:
	var best := {}
	for face in faces(cover):
		var bounce := _bounce(space, source, listener, face)
		if not bounce.is_empty() and (best.is_empty() or float(bounce.power) > float(best.power)):
			best = bounce
	return best


static func faces(cover: PackedVector3Array) -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	for wall in _walls():
		var normal: Vector3 = wall.normal
		# Outer walls face inward, toward the room centre.
		list.append({"normal": -normal, "center": normal * float(wall.offset) + Vector3.UP * 2.9,
			"half": Vector2(maxf(Room.HALF_WIDTH, Room.HALF_DEPTH) + 0.5, 2.9), "gain": REFLECTION_GAIN})
	for index in range(0, cover.size() - 1, 2):
		var center := cover[index]
		var size := cover[index + 1]
		for axis in [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]:
			var across := absf(axis.x) * size.x + absf(axis.z) * size.z
			var along := absf(axis.z) * size.x + absf(axis.x) * size.z
			list.append({"normal": axis, "center": center + axis * across * 0.5,
				"half": Vector2(along * 0.5, size.y * 0.5), "gain": COVER_REFLECTION_GAIN})
	return list


static func _bounce(space: PhysicsDirectSpaceState3D, source: Vector3, listener: Vector3, face: Dictionary) -> Dictionary:
	var normal: Vector3 = face.normal
	var center: Vector3 = face.center
	var source_side := (source - center).dot(normal)
	var listener_side := (listener - center).dot(normal)
	if source_side <= 0.02 or listener_side <= 0.02:
		return {}
	var mirrored := source - normal * 2.0 * source_side
	var ray := mirrored - listener
	var t := listener_side / (listener_side + source_side)
	var point := listener + ray * t
	var tangent := Vector3.UP.cross(normal).normalized()
	var offset := point - center
	var half: Vector2 = face.half
	if absf(offset.dot(tangent)) > half.x or absf(offset.y) > half.y:
		return {}
	var lifted := point + normal * 0.03
	if space:
		for leg in [[source, lifted], [lifted, listener]]:
			var query := PhysicsRayQueryParameters3D.create(leg[0], leg[1], 1)
			if not space.intersect_ray(query).is_empty():
				return {}
	var length := ray.length()
	var power := strength_at(length) * float(face.gain)
	if power <= 0.01:
		return {}
	return {"point": point, "normal": normal, "power": power, "length": length,
		"delay": clampf(length / SPEED, 0.04, 0.32), "gain": power / maxf(0.01, strength_at(source.distance_to(listener)))}


static func _walls() -> Array[Dictionary]:
	return [
		{"normal": Vector3.RIGHT, "offset": Room.HALF_WIDTH},
		{"normal": Vector3.LEFT, "offset": Room.HALF_WIDTH},
		{"normal": Vector3.BACK, "offset": Room.HALF_DEPTH},
		{"normal": Vector3.FORWARD, "offset": Room.HALF_DEPTH},
	]
