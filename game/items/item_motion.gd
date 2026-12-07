extends RefCounted

const Catalog := preload("res://game/items/item_catalog.gd")
const Charge := preload("res://game/arena/arena_charge.gd")

const MAIN_GRIP := Vector3(0, -0.051, -0.021)
const SUPPORT_GRIP := Vector3(-0.031, -0.035, -0.066)
const AUTO_SUPPORT_GRIP := Vector3(-0.041, -0.031, -0.204)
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
	if kind == Catalog.Kind.MEDKIT and phase == Catalog.Phase.HEAL:
		var reveal := smoothstep(0.0, 0.42, age)
		var pulse := sin((age - 0.45) * TAU * 1.15) * smoothstep(0.42, 0.85, age) \
			* (1.0 - smoothstep(Catalog.MEDKIT_TIME - 0.30, Catalog.MEDKIT_TIME, age))
		var at := Vector3(0.15 * side, -0.26, -0.42).lerp(
			Vector3(0.065 * side, -0.17, -0.42), reveal)
		at += Vector3(pulse * 0.027 * side, pulse * 0.016, absf(pulse) * -0.02)
		return Transform3D(Basis.from_euler(Vector3(-0.2 * reveal, 0.15 * side, pulse * 0.5 * side)), at)
	var up := Vector3(Catalog.HIP.x * side, Catalog.HIP.y, Catalog.HIP.z)
	if kind == Catalog.Kind.DYNAMITE:
		if phase >= Catalog.Phase.THROW_WINDUP:
			return _charge_throw(phase, age, side)
		up = CHARGE_READY * Vector3(side, 1, 1)
	var rest := Vector3(0.27 * side, -0.58, -0.25)
	var advance := Catalog.eased(age / Catalog.DROP_TIME) if phase == Catalog.Phase.DROP else 0.0
	var focus := smoothstep(0.0, 1.0, aim) * weight if Catalog.is_firearm(kind) else 0.0
	var sight := Vector3(SIGHT.x, SIGHT.y, -PISTOL_EYE_RELIEF) if kind == Catalog.Kind.PISTOL else SIGHT
	if Catalog.has_scope(kind):
		sight = Catalog.RIFLE_SIGHT_GRIP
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
	if Catalog.is_firearm(kind):
		var automatic := Catalog.has_long_grip(kind)
		match phase:
			Catalog.Phase.DRAW:
				var p := clampf(age / Catalog.DRAW_TIME, 0.0, 1.0)
				var lift := sin(p * PI)
				var settle := _pulse(p, 0.55, 0.76, 1.0)
				base += Vector3(side * (0.038 if automatic else 0.026), 0.036, -0.025) * lift
				angle += Vector3(-0.28 if automatic else -0.36, side * 0.11, side * 0.18) * lift
				angle.x += settle * (0.036 if automatic else 0.055)
			Catalog.Phase.HOLSTER:
				var p := clampf(age / Catalog.HOLSTER_TIME, 0.0, 1.0)
				var swing := sin(p * PI)
				base += Vector3(side * 0.050, -0.031, 0.034) * swing
				angle += Vector3(-0.16, side * 0.12, side * 0.17) * swing
			Catalog.Phase.RELOAD:
				var dip := smoothstep(0.0, 0.26, age) * (1.0 - smoothstep(1.13, Catalog.RELOAD_TIME, age))
				var seat := _pulse(age, Catalog.RELOAD_INSERT - 0.055, Catalog.RELOAD_INSERT, Catalog.RELOAD_INSERT + 0.16)
				var rack := _pulse(age, 1.08, 1.21, 1.40)
				var lean := Vector3(-0.12 * side, 0.067, -0.055) if automatic else Vector3(-0.096 * side, 0.083, -0.102)
				base += lean * dip + Vector3(0, 0.025, -0.023) * seat
				angle += Vector3(0.14, -0.30 * side, (0.35 if automatic else 0.51) * side) * dip
				angle += Vector3(0.09, 0.04 * side, -0.12 * side) * seat
				angle += Vector3(-0.06, 0.065 * side, 0.025 * side) * rack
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


static func show_medkit(item: Node3D, phase: int, age: float) -> void:
	var wrap := item.get_node_or_null("Wrap") as Node3D
	var case := item.get_node_or_null("Case") as Node3D
	if wrap and case:
		wrap.visible = phase == Catalog.Phase.HEAL and age >= 0.42
		case.visible = not wrap.visible
		wrap.rotation.y = clampf(age, 0.0, Catalog.MEDKIT_TIME) * 1.1


static func kick_at(age: float) -> float:
	if age < 0.039:
		return Catalog.eased(age / 0.039)
	if age >= 0.44:
		return 0.0
	var tail := age - 0.039
	return exp(-12.4 * tail) * (0.77 + 0.23 * cos(tail * 24.0))


static func arm_targets(pose: Transform3D, kind: int, hand: int,
		phase := Catalog.Phase.READY, age := 0.0) -> Array[Vector3]:
	var side := 1.0 if hand == 1 else -1.0
	if kind == Catalog.Kind.DYNAMITE:
		return [pose * Vector3(0.102 * side, -0.057, 0.086), pose.origin]
	if kind == Catalog.Kind.MEDKIT:
		var wrap := sin(age * TAU * 1.15) * smoothstep(0.3, 0.75, age) if phase == Catalog.Phase.HEAL else 0.0
		return [pose * Vector3(0.030 * side, -0.028, 0.028),
			pose * Vector3((-0.076 + wrap * 0.030) * side, 0.010 + wrap * 0.026, -0.008)]
	var automatic := Catalog.has_long_grip(kind)
	var rest := AUTO_SUPPORT_GRIP if automatic else SUPPORT_GRIP
	if kind == Catalog.Kind.RIFLE:
		rest = Vector3(-0.027, -0.035, -0.224)
	elif kind == Catalog.Kind.COMPACT:
		rest *= Catalog.COMPACT_SCALE
	var support := Vector3(rest.x * side, rest.y, rest.z)
	if phase == Catalog.Phase.RELOAD:
		var mag_grip := Vector3(-0.026 * side, -0.022, 0.019) if automatic else Vector3(-0.029 * side, -0.016, 0.021)
		var stage := Catalog.RELOAD_INSERT
		if age < 0.31:
			var release := smoothstep(0.07, 0.31, age)
			support = support.lerp(_magazine_seat(kind) + mag_grip, release)
			support += Vector3(-0.042 * side, -0.040, 0.024) * sin(release * PI)
		elif age < stage:
			support = magazine_position(age, side, kind) + mag_grip
		else:
			var lever := Vector3(-0.045 * side, 0.068, -0.059) if automatic else Vector3(-0.029 * side, 0.077, -0.081)
			var grab := smoothstep(stage + 0.025, 1.16, age)
			var return_to_grip := smoothstep(1.20, Catalog.RELOAD_TIME, age)
			lever.z += _pulse(age, 1.13, 1.22, 1.33) * 0.041
			support = (_magazine_seat(kind) + mag_grip).lerp(lever, grab).lerp(support, return_to_grip)
	elif phase == Catalog.Phase.DRAW:
		var close := smoothstep(0.0, Catalog.DRAW_TIME * (0.94 if automatic else 0.81), age)
		var waiting := Vector3(-0.12 * side, -0.13, 0.038)
		support = waiting.lerp(support, close)
	return [pose * MAIN_GRIP, pose * support]


static func magazine_position(age: float, side: float, kind := Catalog.Kind.PISTOL) -> Vector3:
	var automatic := Catalog.has_long_grip(kind)
	var pocket := Vector3(-0.18 * side, -0.23, -0.005) if automatic else Vector3(-0.17 * side, -0.19, -0.031)
	var seat := _magazine_seat(kind)
	var clear := seat + Vector3(-0.035 * side, -0.081, 0.030)
	if age < 0.58:
		var remove := smoothstep(0.31, Catalog.RELOAD_EJECT, age)
		return seat.lerp(clear, remove).lerp(pocket, smoothstep(Catalog.RELOAD_EJECT, 0.58, age))
	var fetch := smoothstep(0.62, 0.88, age)
	var align := smoothstep(0.88, Catalog.RELOAD_INSERT, age)
	return pocket.lerp(clear, fetch).lerp(seat, align)


static func _magazine_seat(kind: int) -> Vector3:
	if kind == Catalog.Kind.RIFLE:
		return Catalog.RIFLE_MAGAZINE_ANCHOR
	return MAG_SEAT * Catalog.COMPACT_SCALE if kind == Catalog.Kind.COMPACT else MAG_SEAT


static func move_pistol_parts(item: Node3D, phase: int, age: float, hand: int, kick: float,
		magazine := Catalog.MAG_LOADED | Catalog.MAG_HAD, kind := Catalog.Kind.PISTOL) -> void:
	var clip := item.get_node_or_null("Magazine") as Node3D
	var loose := item.get_node_or_null("LooseMagazine") as Node3D
	var slide := item.get_node_or_null("Bolt" if kind == Catalog.Kind.RIFLE else "Slide") as Node3D
	if slide == null and kind == Catalog.Kind.RIFLE:
		slide = item.get_node_or_null("Slide") as Node3D
	if not clip or not slide or not loose:
		return
	var reloading := phase == Catalog.Phase.RELOAD
	var automatic := Catalog.has_long_grip(kind)
	var had := magazine & Catalog.MAG_HAD != 0
	if reloading:
		clip.visible = (age < 0.31 and had) or age >= Catalog.RELOAD_INSERT
		loose.visible = (had and age >= 0.31 and age < Catalog.RELOAD_EJECT) \
			or (age >= 0.63 and age < Catalog.RELOAD_INSERT)
	else:
		clip.visible = magazine & Catalog.MAG_LOADED != 0
		loose.visible = false
	var side := 1.0 if hand == 1 else -1.0
	if loose.visible:
		loose.position = magazine_position(age, side, kind)
		var roll := _pulse(age, 0.31, 0.345, Catalog.RELOAD_EJECT) + _pulse(age, 0.60, 0.77, Catalog.RELOAD_INSERT)
		loose.rotation = Vector3(-0.24 * roll, -0.16 * side * roll, 0.46 * side * roll)
	var fitted_handle := slide.get_node_or_null("ChargingHandle") as Node3D if automatic else null
	var animated := fitted_handle if fitted_handle else slide
	var action := kick * (0.018 if automatic else 0.029)
	if reloading:
		action += (0.027 if automatic else 0.024) * _pulse(age, 1.13, 1.22, 1.33)
	_move_visual_z(animated, action)
	var trigger := item.get_node_or_null("Trigger") as Node3D
	if trigger:
		var base: Transform3D = _visual_rest(trigger)
		base.basis *= Basis(Vector3.RIGHT, -kick * 0.13)
		trigger.transform = base


static func _pulse(t: float, start: float, top: float, end: float) -> float:
	return smoothstep(start, top, t) * (1.0 - smoothstep(top, end, t))


static func _visual_rest(node: Node3D) -> Transform3D:
	if not node.has_meta("equipment_visual_rest"):
		node.set_meta("equipment_visual_rest", node.transform)
	return node.get_meta("equipment_visual_rest")


static func _move_visual_z(node: Node3D, distance: float) -> void:
	var base := _visual_rest(node)
	base.origin.z += distance
	node.transform = base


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
