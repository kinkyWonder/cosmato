extends RefCounted

const Catalog := preload("res://item_catalog.gd")

const MAIN_GRIP := Vector3(0, -0.051, -0.021)
const SUPPORT_GRIP := Vector3(-0.031, -0.035, -0.066)


static func carry(kind: int, phase: int, age: float, hand: int, stride: float) -> Transform3D:
	var side := 1.0 if hand == 1 else -1.0
	var weight := Catalog.carry_weight(phase, age)
	var up := Vector3(Catalog.HIP.x * side, Catalog.HIP.y, Catalog.HIP.z)
	if kind == Catalog.Kind.DYNAMITE:
		up = Vector3(0.23 * side, -0.22, -0.35)
	var rest := Vector3(0.27 * side, -0.58, -0.25)
	var advance := Catalog.eased(age / Catalog.DROP_TIME) if phase == Catalog.Phase.DROP else 0.0
	var position := rest.lerp(up, weight) + Vector3(0, stride * 0.018, -advance * 0.23)
	var angle := Vector3(-0.44 * (1.0 - weight) - advance * 0.34, 0.16 * side * (1.0 - weight),
		0.19 * side * (1.0 - weight))
	return Transform3D(Basis.from_euler(angle), position)


static func arm_targets(pose: Transform3D, kind: int, hand: int) -> Array[Vector3]:
	var spread := 1.0 if hand == 1 else -1.0
	if kind == Catalog.Kind.DYNAMITE:
		return [pose * Vector3(0, -0.041, 0.021), pose * Vector3(-0.11 * spread, -0.07, 0.019)]
	return [pose * MAIN_GRIP, pose * Vector3(SUPPORT_GRIP.x * spread, SUPPORT_GRIP.y, SUPPORT_GRIP.z)]


static func elbow_at(from: Vector3, to: Vector3, pole: Vector3, upper: float, lower: float) -> Vector3:
	var ray := to - from
	var direction := ray.normalized()
	var distance := clampf(ray.length(), absf(upper - lower) + 0.005, upper + lower - 0.005)
	var along := (upper * upper + distance * distance - lower * lower) / (2.0 * distance)
	var bend := pole.slide(direction).normalized()
	return from + direction * along + bend * sqrt(maxf(0.0, upper * upper - along * along))


static func aim_down(direction: Vector3, lateral: Vector3) -> Basis:
	if direction.length_squared() < 0.00001:
		return Basis.IDENTITY
	var y := -direction.normalized()
	var x := lateral.slide(y)
	if x.length_squared() < 0.001:
		x = Vector3.UP.slide(y)
	x = x.normalized()
	return Basis(x, y, x.cross(y)).orthonormalized()
