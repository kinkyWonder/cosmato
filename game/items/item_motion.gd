extends RefCounted

const Catalog := preload("res://game/items/item_catalog.gd")
const Charge := preload("res://game/arena/arena_charge.gd")

const MAIN_GRIP := Vector3(0, -0.051, -0.021)
const SUPPORT_GRIP := Vector3(-0.031, -0.035, -0.066)
const MAG_SEAT := Vector3(0, -0.108, -0.022)
const SIGHT := Vector3(0.0, -Catalog.REAR.y, -Catalog.SIGHT_DEPTH)
# Slightly closer to the helmet, but always outside the near plane.
const PISTOL_EYE_RELIEF := 0.275
const CHARGE_READY := Vector3(0.22, -0.24, -0.48)
const CHARGE_IGNITION := Vector3(0.19, -0.36, -0.56)
const CHARGE_RELEASE := Vector3(0.16, -0.18, -0.45)
const CHARGE_READY_YAW := -0.40
const CHARGE_IGNITION_PITCH := 0.36


static func carry(kind: int, phase: int, age: float, hand: int, stride: float,
		aim := 0.0, kick := 0.0, lowered := 0.0, twist := 1.0) -> Transform3D:
	var side := 1.0 if hand == 1 else -1.0
	var weight := Catalog.carry_weight(phase, age)
	var up := Vector3(Catalog.HIP.x * side, Catalog.HIP.y, Catalog.HIP.z)
	if kind == Catalog.Kind.DYNAMITE:
		if phase >= Catalog.Phase.THROW_WINDUP:
			return _charge_throw(phase, age, side)
		up = CHARGE_READY * Vector3(side, 1, 1)
	var rest := Vector3(0.27 * side, -0.58, -0.25)
	var advance := Catalog.eased(age / Catalog.DROP_TIME) if phase == Catalog.Phase.DROP else 0.0
	var focus := smoothstep(0.0, 1.0, aim) * weight if Catalog.is_firearm(kind) else 0.0
	var sight := Vector3(SIGHT.x, SIGHT.y, -PISTOL_EYE_RELIEF) if kind == Catalog.Kind.PISTOL else SIGHT
	var ingress := sin(focus * PI)
	var base := rest.lerp(up, weight).lerp(sight, focus)
	base += Vector3(0.025 * side, -0.023, 0.024) * ingress
	base += Vector3(stride * 0.038, stride * 0.018, -advance * 0.23) * (1.0 - focus * 0.87)
	base += Vector3(0.047 * side, -0.16, 0.04) * lowered
	var angle := Vector3(-0.44 * (1.0 - weight) - advance * 0.34 - 0.51 * lowered,
		0.16 * side * (1.0 - weight), 0.19 * side * (1.0 - weight) + lowered * 0.19 * side)
	angle += Vector3(-0.085, 0.033 * side, 0.07 * side) * ingress
	if kind == Catalog.Kind.DYNAMITE:
		angle += Vector3(0.0, CHARGE_READY_YAW * side, -0.18 * side)
	if phase == Catalog.Phase.RELOAD:
		var dip := Catalog.eased(age / 0.28) * (1.0 - Catalog.eased((age - 1.10) / 0.43))
		base += Vector3(-0.109 * side, 0.089, -0.106) * dip
		angle += Vector3(0.13, -0.35 * side, 0.40 * side) * dip
	base += Vector3(twist * 0.009, 0.016, 0.053) * kick
	angle += Vector3(0.28, 0.035 * twist, 0.060 * twist) * kick
	return Transform3D(Basis.from_euler(angle), base)


static func _charge_throw(phase: int, age: float, side: float) -> Transform3D:
	var position: Vector3
	var angle: float
	var yaw := -0.04
	match phase:
		Catalog.Phase.THROW_WINDUP:
			var progress := Catalog.eased(age / Catalog.THROW_WINDUP_TIME)
			position = CHARGE_READY.lerp(CHARGE_IGNITION, progress)
			angle = CHARGE_IGNITION_PITCH * progress
			yaw = lerpf(CHARGE_READY_YAW, -0.25, progress)
		Catalog.Phase.THROW_LIT:
			var progress := Catalog.eased(age / Catalog.THROW_LIT_TIME)
			position = CHARGE_IGNITION.lerp(CHARGE_RELEASE, progress)
			position.y += sin(progress * PI) * 0.13
			angle = lerpf(CHARGE_IGNITION_PITCH, 0.05, progress)
			yaw = lerpf(-0.25, -0.04, progress)
		_:
			var progress := Catalog.eased(age / Catalog.THROW_RECOVER_TIME)
			position = CHARGE_RELEASE.lerp(Vector3(0.27, -0.56, -0.32), progress)
			position.z -= sin(progress * PI) * 0.10
			angle = lerpf(0.05, -0.32, progress)
	position.x *= side
	return Transform3D(Basis.from_euler(Vector3(angle, yaw * side, -0.18 * side)), position)


static func show_held_charge(item: Node3D, phase: int, age: float) -> void:
	item.visible = phase != Catalog.Phase.THROW_RECOVER
	var bundle := item.get_node("Bundle") as Node3D
	var remaining := Charge.FUSE_SECONDS - age if phase == Catalog.Phase.THROW_LIT else -1.0
	Charge.update_fuse(bundle, remaining)


static func kick_at(age: float) -> float:
	if age < 0.039:
		return Catalog.eased(age / 0.039)
	if age >= 0.44:
		return 0.0
	var tail := age - 0.039
	return exp(-12.4 * tail) * (0.77 + 0.23 * cos(tail * 24.0))


static func arm_targets(pose: Transform3D, kind: int, hand: int,
		phase := Catalog.Phase.READY, age := 0.0) -> Array[Vector3]:
	var spread := 1.0 if hand == 1 else -1.0
	if kind == Catalog.Kind.DYNAMITE:
		return [pose * Vector3(0.102 * spread, -0.057, 0.086), pose.origin]
	var support := Vector3(SUPPORT_GRIP.x * spread, SUPPORT_GRIP.y, SUPPORT_GRIP.z)
	if phase == Catalog.Phase.RELOAD:
		if age < 0.31:
			support = support.lerp(MAG_SEAT, Catalog.eased(age / 0.31))
		elif age < 1.07:
			support = magazine_position(age, spread) - Vector3(0.031 * spread, 0.0, 0.0)
		else:
			support = MAG_SEAT.lerp(support, Catalog.eased((age - 1.07) / 0.37))
	return [pose * MAIN_GRIP, pose * support]


static func magazine_position(age: float, side: float) -> Vector3:
	var pocket := Vector3(-0.20 * side, -0.19, -0.053)
	var clear := MAG_SEAT + Vector3(-0.045 * side, -0.11, 0.02)
	if age < 0.59:
		var remove := Catalog.eased((age - 0.31) / 0.19)
		return MAG_SEAT.lerp(clear, remove).lerp(pocket, Catalog.eased((age - 0.45) / 0.14))
	var reach := pocket.lerp(clear, Catalog.eased((age - 0.65) / 0.23))
	return reach.lerp(MAG_SEAT, Catalog.eased((age - 0.87) / 0.12))


static func move_pistol_parts(item: Node3D, phase: int, age: float, hand: int, kick: float,
		magazine := Catalog.MAG_LOADED | Catalog.MAG_HAD) -> void:
	var clip := item.get_node_or_null("Magazine") as Node3D
	if not clip:
		return
	var loose := item.get_node("LooseMagazine") as Node3D
	var slide := item.get_node("Slide") as Node3D
	var reloading := phase == Catalog.Phase.RELOAD
	var had := magazine & Catalog.MAG_HAD != 0
	if reloading:
		# The old magazine is pulled and dropped, the spare comes from the pocket.
		clip.visible = (age < 0.31 and had) or age >= Catalog.RELOAD_INSERT
		loose.visible = (had and age >= 0.31 and age < Catalog.RELOAD_EJECT) \
			or (age >= 0.64 and age < Catalog.RELOAD_INSERT)
	else:
		clip.visible = magazine & Catalog.MAG_LOADED != 0
		loose.visible = false
	if loose.visible:
		loose.position = magazine_position(age, 1.0 if hand == 1 else -1.0)
		loose.rotation.z = sin(clampf((age - 0.31) / 0.68, 0.0, 1.0) * PI) * (0.32 if hand == 1 else -0.32)
	slide.position.z = kick * 0.037
	if phase == Catalog.Phase.RELOAD:
		slide.position.z += 0.020 * (Catalog.eased((age - 1.02) / 0.10) - Catalog.eased((age - 1.15) / 0.14))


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
