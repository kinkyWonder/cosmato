extends RefCounted

const Room := preload("res://game/arena/room.gd")
const RADIUS := 15.5
const DURATION := 0.18
const SPEED := RADIUS / DURATION
# Direct blast damage on an exposed body part falls off with distance from the
# charge. A charge under the feet removes exposed legs, the lethal core reaches
# the helmet only when it is almost directly below or beside it.
const DAMAGE_RADIUS := 7.0
const DAMAGE_PEAK := 8.0
const DAMAGE_FALLOFF := 1.6


static func strength_at(distance: float) -> float:
	return 1.0 - smoothstep(2.2, RADIUS, distance)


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


static func _walls() -> Array[Dictionary]:
	return [
		{"normal": Vector3.RIGHT, "offset": Room.HALF_WIDTH},
		{"normal": Vector3.LEFT, "offset": Room.HALF_WIDTH},
		{"normal": Vector3.BACK, "offset": Room.HALF_DEPTH},
		{"normal": Vector3.FORWARD, "offset": Room.HALF_DEPTH},
	]
