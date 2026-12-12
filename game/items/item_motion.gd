extends RefCounted

const Catalog := preload("res://game/items/item_catalog.gd")
const Charge := preload("res://game/arena/arena_charge.gd")

const MAIN_GRIP := Vector3(0, -0.051, -0.021)
const SUPPORT_GRIP := Vector3(-0.031, -0.035, -0.066)
const AUTO_SUPPORT_GRIP := Vector3(-0.041, -0.031, -0.204)
const MAG_SEAT := Vector3(0, -0.108, -0.022)
const SIGHT := Vector3(0.0, -Catalog.REAR.y, -Catalog.SIGHT_DEPTH)
const CHARGE_READY := Vector3(0.22, -0.24, -0.48)
const CHARGE_IGNITION := Vector3(0.19, -0.36, -0.56)
const CHARGE_RELEASE := Vector3(0.16, -0.18, -0.45)
const CHARGE_READY_YAW := -0.40
const CHARGE_IGNITION_PITCH := 0.36
const RIFLE_CYCLE_TIME := Catalog.RIFLE_INTERVAL
# Center of the visible round knob, in the animated BoltHandle mesh's space.
const RIFLE_KNOB := Vector3(0.056, -0.023, 0.002)
const RIFLE_PALM_CLEARANCE := Vector3(0.022, -0.009, 0.0)
const AUTHORED_SWAP := {Catalog.Kind.PISTOL: Vector3(0.42, 1.18, 1.66),
	Catalog.Kind.AUTOMATIC: Vector3(0.46, 1.48, 2.04), Catalog.Kind.RIFLE: Vector3(0.84, 1.92, 2.15)}


static func carry(kind: int, phase: int, age: float, hand: int, stride: float,
		aim := 0.0, kick := 0.0, lowered := 0.0, twist := 1.0, optic := -1) -> Transform3D:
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
	var up := Catalog.muzzle_grip(kind, false, side)
	if kind == Catalog.Kind.DYNAMITE:
		if phase >= Catalog.Phase.THROW_WINDUP:
			return _charge_throw(phase, age, side)
		up = CHARGE_READY * Vector3(side, 1, 1)
	var rest := Vector3(0.27 * side, -0.58, -0.25)
	var advance := Catalog.eased(age / Catalog.DROP_TIME) if phase == Catalog.Phase.DROP else 0.0
	var focus := smoothstep(0.0, 1.0, aim) * weight if Catalog.is_firearm(kind) else 0.0
	var sight := Catalog.muzzle_grip(kind, true, side, optic)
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
				var beat := _reload_pose_age(age, kind)
				var dip := smoothstep(0.0, 0.26, beat) * (1.0 - smoothstep(1.13, Catalog.RELOAD_TIME, beat))
				var seat := _pulse(beat, Catalog.RELOAD_INSERT - 0.055, Catalog.RELOAD_INSERT, Catalog.RELOAD_INSERT + 0.16)
				var rack := _pulse(beat, 1.08, 1.21, 1.40)
				var lean := Vector3(-0.12 * side, 0.067, -0.055) if automatic else Vector3(-0.096 * side, 0.083, -0.102)
				base += lean * dip + Vector3(0, 0.025, -0.023) * seat
				angle += Vector3(0.14, -0.30 * side, (0.35 if automatic else 0.51) * side) * dip
				angle += Vector3(0.09, 0.04 * side, -0.12 * side) * seat
				angle += Vector3(-0.06, 0.065 * side, 0.025 * side) * rack
		# Distinct wind-up and reset silhouettes. Every accent goes to zero
		# at the phase boundary so a network correction cannot leave a tilt.
		var phase_length := Catalog.DRAW_TIME if phase == Catalog.Phase.DRAW else Catalog.HOLSTER_TIME
		if phase in [Catalog.Phase.DRAW, Catalog.Phase.HOLSTER]:
			var arc := sin(PI * clampf(age / phase_length, 0.0, 1.0))
			var reveal := 1.0 if phase == Catalog.Phase.DRAW else -1.0
			match kind:
				Catalog.Kind.HELIX:
					angle.z -= side * arc * 0.57 * reveal
					base += Vector3(-0.035 * side, 0.037, 0.015) * arc
				Catalog.Kind.WISP:
					angle.y -= side * arc * 0.42
					angle.z += side * arc * 0.27 * reveal
					base.y += arc * 0.06
				Catalog.Kind.COMPACT:
					angle.z -= side * arc * 0.33
					base.x -= side * arc * 0.026
		elif phase == Catalog.Phase.RELOAD and Catalog.is_pulse(kind):
			var t := clampf(age / Catalog.reload_duration(kind), 0.0, 1.0)
			var flourish := _pulse(t, 0.05, 0.52, 0.97)
			angle.z += side * flourish * (-0.62 if kind == Catalog.Kind.HELIX else 0.27)
			base.y += 0.024 * flourish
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
		var beat := _reload_pose_age(age, kind)
		var mag_grip := Vector3(-0.026 * side, -0.022, 0.019) if automatic else Vector3(-0.029 * side, -0.016, 0.021)
		var stage := Catalog.RELOAD_INSERT
		if beat < 0.31:
			var release := smoothstep(0.07, 0.31, beat)
			support = support.lerp(_magazine_seat(kind) + mag_grip, release)
			support += Vector3(-0.042 * side, -0.040, 0.024) * sin(release * PI)
		elif beat < stage:
			support = magazine_position(age, side, kind) + mag_grip
		else:
			var lever := Vector3(-0.045 * side, 0.068, -0.059) if automatic else Vector3(-0.029 * side, 0.077, -0.081)
			var grab := smoothstep(stage + 0.025, 1.16, beat)
			var return_to_grip := smoothstep(1.20, Catalog.RELOAD_TIME, beat)
			lever.z += _pulse(beat, 1.13, 1.22, 1.33) * 0.041
			support = (_magazine_seat(kind) + mag_grip).lerp(lever, grab).lerp(support, return_to_grip)
	elif phase == Catalog.Phase.DRAW:
		var close := smoothstep(0.0, Catalog.DRAW_TIME * (0.94 if automatic else 0.81), age)
		var waiting := Vector3(-0.12 * side, -0.13, 0.038)
		support = waiting.lerp(support, close)
	return [pose * MAIN_GRIP, pose * support]


static func presented_arm_targets(item: Node3D, pose: Transform3D, kind: int, hand: int,
		phase: int, age: float, shot_age: float) -> Array[Vector3]:
	var targets := arm_targets(pose, kind, hand, phase, age)
	if kind == Catalog.Kind.RIFLE:
		return _rifle_arm_targets(item, pose, hand, phase, age, shot_age, targets)
	if not item.get_meta("previous_authored_parts", []).is_empty():
		var control := item.get_node_or_null("Slide") as Node3D
		if control == null:
			return targets
		var side := 1.0 if hand == 1 else -1.0
		var local := control.position + Vector3(-0.027 * side, 0.008, 0.014)
		if phase == Catalog.Phase.RELOAD and age > Catalog.reload_insert(kind):
			var beat := _reload_pose_age(age, kind)
			var follow := smoothstep(Catalog.RELOAD_INSERT, 1.14, beat) * (1.0 - smoothstep(1.34, Catalog.RELOAD_TIME, beat))
			targets[1] = targets[1].lerp(pose * local, follow)
	return targets


static func _rifle_arm_targets(item: Node3D, pose: Transform3D, hand: int,
		phase: int, age: float, shot_age: float, targets: Array[Vector3]) -> Array[Vector3]:
	var bolt := item.get_node_or_null("Bolt") as Node3D
	var handle := item.get_node_or_null("Bolt/BoltHandle") as Node3D
	if bolt == null or handle == null or item.get_meta("previous_authored_parts", []).is_empty():
		return targets
	var palm := pose * bolt.transform * handle.transform * (RIFLE_KNOB + RIFLE_PALM_CLEARANCE)
	var contact := 0.0
	if phase == Catalog.Phase.READY:
		# Approach before the clip lifts the handle; stay attached until it settles.
		var progress := shot_age / RIFLE_CYCLE_TIME
		contact = smoothstep(0.10, 0.19, progress) * (1.0 - smoothstep(0.69, 0.85, progress))
	elif phase == Catalog.Phase.RELOAD and age > Catalog.reload_insert(Catalog.Kind.RIFLE):
		var player := item.get_node_or_null("AnimationPlayer") as AnimationPlayer
		var length := player.get_animation("Reload").length
		var sample := _reload_sample_time(age, Catalog.Kind.RIFLE, AUTHORED_SWAP[Catalog.Kind.RIFLE], length)
		# The support hand seats the magazine; the main hand contacts the knob
		# for the closing motion while the support hand returns to the fore-end.
		contact = smoothstep(1.95, 2.19, sample) * (1.0 - smoothstep(2.48, 2.78, sample))
		var rest := arm_targets(pose, Catalog.Kind.RIFLE, hand)[1]
		var magazine_grip := pose * (_magazine_seat(Catalog.Kind.RIFLE)
			+ Vector3(-0.026 if hand == 1 else 0.026, -0.022, 0.019))
		targets[1] = magazine_grip.lerp(rest, smoothstep(1.92, 2.14, sample))
	targets[0] = targets[0].lerp(palm, contact)
	return targets


static func magazine_position(age: float, side: float, kind := Catalog.Kind.PISTOL) -> Vector3:
	age = _reload_pose_age(age, kind)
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
		magazine := Catalog.MAG_LOADED | Catalog.MAG_HAD, kind := Catalog.Kind.PISTOL, shot_age := 999.0,
		owns_mount := false) -> void:
	_sample_parts(item, phase, age, hand, kick, magazine, kind, shot_age, owns_mount)
	if kind == Catalog.Kind.PISTOL:
		var dot := item.get_node_or_null("Collimator") as Node3D
		if dot and dot.has_meta("slide_offset"):
			var slide := item.get_node("Slide") as Node3D
			dot.transform = slide.transform * Transform3D(dot.get_meta("slide_offset"))


static func _sample_parts(item: Node3D, phase: int, age: float, hand: int, kick: float,
		magazine: int, kind: int, shot_age: float, owns_mount: bool) -> void:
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
	var beat := _reload_pose_age(age, kind) if reloading else age
	var player := item.get_node_or_null("AnimationPlayer") as AnimationPlayer
	var has_clip := AUTHORED_SWAP.has(kind) and player != null and player.has_animation("Reload")
	if has_clip:
		_reset_authored_parts(item)
		if kind == Catalog.Kind.RIFLE and reloading:
			var shell := item.get_node_or_null("Casing") as Node3D
			if shell:
				shell.hide()
		if reloading:
			var data := player.get_animation("Reload")
			var marks: Vector3 = AUTHORED_SWAP[kind]
			var at := _reload_sample_time(age, kind, marks, data.length)
			var root_offset := _sample_authored_parts(item, player, data, at)
			if owns_mount:
				item.transform *= root_offset
			# The authoritative dropped magazine is the only old magazine
			# after eject; never show the authored falling duplicate.
			var fresh := beat >= 0.63 and age < Catalog.reload_insert(kind)
			clip.visible = (had and beat < 0.31) or age >= Catalog.reload_insert(kind)
			var authored_basis := clip.basis
			clip.transform = _visual_rest(clip)
			loose.visible = fresh or (had and beat >= 0.31 and age < Catalog.reload_eject(kind))
			if loose.visible:
				loose.position = magazine_position(age, 1.0 if hand == 1 else -1.0, kind)
				var rest_basis: Basis = _visual_rest(loose).basis
				# Ignore baked scale/translation from the non-interactive demo:
				# this detached visual follows the same grasp as the hands.
				loose.basis = authored_basis.orthonormalized().scaled_local(rest_basis.get_scale()) \
					if fresh and absf(authored_basis.determinant()) > 0.00001 else rest_basis
			return
		elif kind == Catalog.Kind.RIFLE:
			var casing := item.get_node_or_null("Casing") as Node3D
			if casing:
				casing.visible = false
			if shot_age >= 0.0 and shot_age < RIFLE_CYCLE_TIME and phase == Catalog.Phase.READY and player.has_animation("BoltCycle"):
				var data := player.get_animation("BoltCycle")
				var offset := _sample_authored_parts(item, player, data, shot_age / RIFLE_CYCLE_TIME * data.length)
				# Existing camera and optic alignment continue to own the
				# shot kick. Only use whole-item authored movement after recoil.
				var blend := smoothstep(0.14, 0.26, shot_age)
				if owns_mount:
					item.transform *= Transform3D.IDENTITY.interpolate_with(offset, blend)
				if casing:
					casing.visible = casing.scale.length_squared() > 0.00001
			clip.visible = magazine & Catalog.MAG_LOADED != 0
			loose.visible = false
			return
	if reloading:
		clip.visible = (beat < 0.31 and had) or age >= Catalog.reload_insert(kind)
		loose.visible = (had and beat >= 0.31 and age < Catalog.reload_eject(kind)) \
			or (beat >= 0.63 and age < Catalog.reload_insert(kind))
	else:
		clip.visible = magazine & Catalog.MAG_LOADED != 0
		loose.visible = false
	var side := 1.0 if hand == 1 else -1.0
	if loose.visible:
		loose.position = magazine_position(age, side, kind)
		var roll := _pulse(beat, 0.31, 0.345, Catalog.RELOAD_EJECT) + _pulse(beat, 0.60, 0.77, Catalog.RELOAD_INSERT)
		loose.rotation = Vector3(-0.24 * roll, -0.16 * side * roll, 0.46 * side * roll)
	if Catalog.is_pulse(kind):
		# Both views sample absolute transforms. An interrupted reload, a
		# dropped packet or switching hands cannot accumulate extra rotation.
		var rest := _visual_rest(slide)
		var pulse := clampf(shot_age / Catalog.fire_interval(kind), 0.0, 1.0)
		var flash := _pulse(pulse, 0.0, 0.22, 1.0) if phase == Catalog.Phase.READY else 0.0
		var draw := _pulse(age / Catalog.DRAW_TIME, 0, 0.56, 1) if phase == Catalog.Phase.DRAW else 0.0
		var recharge := _pulse(beat, 0.16, 0.86, 1.49) if reloading else 0.0
		if kind == Catalog.Kind.HELIX:
			var spin := smoothstep(0, 1, pulse) * TAU / 3.0 if phase == Catalog.Phase.READY and pulse < 1.0 else 0.0
			if reloading:
				spin = TAU * smoothstep(0.2, 1.45, beat)
			rest.basis *= Basis(Vector3.BACK, side * (spin + draw * 0.65))
			rest.origin.z += 0.036 * flash + 0.04 * recharge
		else:
			var flare := maxf(flash, maxf(recharge, draw * 0.65))
			rest.basis = rest.basis.scaled_local(Vector3(1.0 + 0.36 * flare, 1.0, 1.0))
			rest.basis *= Basis(Vector3.BACK, side * (0.32 * flash + 0.65 * recharge))
			rest.origin.y += 0.009 * flare
		slide.transform = rest
		return
	var fitted_handle := slide.get_node_or_null("ChargingHandle") as Node3D if automatic else null
	var animated := fitted_handle if fitted_handle else slide
	var action := kick * (0.018 if automatic else 0.029)
	if reloading:
		action += (0.027 if automatic else 0.024) * _pulse(beat, 1.13, 1.22, 1.33)
	_move_visual_z(animated, action)
	var trigger := item.get_node_or_null("Trigger") as Node3D
	if trigger:
		var base: Transform3D = _visual_rest(trigger)
		base.basis *= Basis(Vector3.RIGHT, -kick * 0.13)
		trigger.transform = base


static func _reload_pose_age(age: float, kind: int) -> float:
	if kind != Catalog.Kind.RIFLE and not Catalog.is_pulse(kind):
		return age
	var eject := Catalog.reload_eject(kind)
	var insert := Catalog.reload_insert(kind)
	if age < eject:
		return remap(clampf(age, 0.0, eject), 0.0, eject, 0.0, Catalog.RELOAD_EJECT)
	if age < insert:
		return remap(age, eject, insert, Catalog.RELOAD_EJECT, Catalog.RELOAD_INSERT)
	var duration := Catalog.reload_duration(kind)
	return remap(minf(age, duration), insert, duration, Catalog.RELOAD_INSERT, Catalog.RELOAD_TIME)


static func _reload_sample_time(age: float, kind: int, marks: Vector3, length: float) -> float:
	if kind == Catalog.Kind.RIFLE:
		var eject := Catalog.reload_eject(kind)
		var insert := Catalog.reload_insert(kind)
		if age < eject:
			return remap(clampf(age, 0.0, eject), 0.0, eject, 0.0, marks.x)
		if age < insert:
			return remap(age, eject, insert, marks.x, marks.y)
		var duration := Catalog.reload_duration(kind)
		return remap(minf(age, duration), insert, duration, marks.y, length)
	if age < Catalog.RELOAD_EJECT:
		return remap(clampf(age, 0.0, Catalog.RELOAD_EJECT), 0.0, Catalog.RELOAD_EJECT, 0.0, marks.x)
	if age < Catalog.RELOAD_INSERT:
		return remap(age, Catalog.RELOAD_EJECT, Catalog.RELOAD_INSERT, marks.x, marks.y)
	if age < 1.22:
		return remap(age, Catalog.RELOAD_INSERT, 1.22, marks.y, marks.z)
	return remap(minf(age, Catalog.RELOAD_TIME), 1.22, Catalog.RELOAD_TIME, marks.z, length)


static func _reset_authored_parts(item: Node3D) -> void:
	if not item.has_meta("previous_authored_parts"):
		return
	for node: Node3D in item.get_meta("previous_authored_parts"):
		node.transform = _visual_rest(node)
	item.remove_meta("previous_authored_parts")


static func _sample_authored_parts(item: Node3D, player: AnimationPlayer, data: Animation, at: float) -> Transform3D:
	var transforms := {}
	var clip_root := player.get_node(player.root_node)
	var offset := Transform3D.IDENTITY
	for track in range(data.get_track_count()):
		var target := clip_root.get_node_or_null(data.track_get_path(track)) as Node3D
		if target == null:
			continue
		var value: Transform3D = offset if target == item else transforms.get(target, _visual_rest(target))
		match data.track_get_type(track):
			Animation.TYPE_POSITION_3D:
				value.origin = data.position_track_interpolate(track, at)
			Animation.TYPE_ROTATION_3D:
				value.basis = Basis(data.rotation_track_interpolate(track, at)).scaled_local(value.basis.get_scale())
			Animation.TYPE_SCALE_3D:
				value.basis = value.basis.orthonormalized().scaled_local(data.scale_track_interpolate(track, at))
			_:
				continue
		if target == item:
			offset = value
		else:
			transforms[target] = value
	for target: Node3D in transforms:
		target.transform = transforms[target]
	item.set_meta("previous_authored_parts", transforms.keys())
	return offset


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
