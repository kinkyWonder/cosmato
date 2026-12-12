extends Node3D

const VIEWMODEL_LAYER := preload("res://game/player/pilot_optic.gd").HELD_VIEW_LAYER

const Catalog := preload("res://game/items/item_catalog.gd")
const Models := preload("res://game/player/models.gd")
const Motion := preload("res://game/items/item_motion.gd")
const Traversal := preload("res://game/player/pilot_traversal.gd")
const Limbs := preload("res://game/player/pilot_limbs.gd")

var item: Node3D
var kind := Catalog.Kind.NONE
var optic := -1
var eye_cup: MeshInstance3D
var sleeves: Array[MeshInstance3D] = []
var forearms: Array[MeshInstance3D] = []
var hands: Array[MeshInstance3D] = []
var charge_grips: Array[Node3D] = []
var optic_stock: Array[Node3D] = []


func build(color_id: int, avatar := 0) -> void:
	var color := Models.avatar_color(color_id, avatar)
	var glove := Models.DARK if Models.normalize_avatar(avatar) == 0 else color.darkened(0.31)
	for side in range(2):
		sleeves.append(Models.capsule(self, 0.048, 0.28, Vector3.ZERO, color))
		forearms.append(Models.capsule(self, 0.043, 0.27, Vector3.ZERO, color))
		hands.append(Models.sphere(self, 0.041, Vector3.ZERO, glove))
		charge_grips.append(_build_charge_grip(side, glove))
	_hide_shadows(self)


func present(next_kind: int, pose: Transform3D, hand: int, two_hands: bool, visible_item: bool, phase: int, age: float, kick: float,
		magazine := Catalog.MAG_LOADED | Catalog.MAG_HAD, shot_age := 999.0, next_optic := -1) -> void:
	if next_kind != kind or next_optic != optic:
		if item:
			remove_child(item)
			item.queue_free()
		kind = next_kind
		optic = next_optic
		item = Catalog.build(kind, optic)
		add_child(item)
		eye_cup = null
		optic_stock.clear()
		if kind == Catalog.Kind.RIFLE:
			# Only the presentation rig swaps the near-intersecting geometry.
			# The original clip still advances on hidden bones for a smooth exit.
			eye_cup = Catalog.Orbit.mount(item, "EyeCup", 0.26)
			eye_cup.hide()
			for part in ["Stock", "ButtPad", "Bolt", "SafetyLever", "Trigger"]:
				var mesh := item.get_node_or_null(part) as Node3D
				if mesh:
					optic_stock.append(mesh)
		_hide_shadows(item)
	visible = visible_item and kind != Catalog.Kind.NONE and hand >= 0
	if not visible:
		return
	item.visible = true
	item.transform = pose
	if kind == Catalog.Kind.DYNAMITE:
		Motion.show_held_charge(item, phase, age)
	elif kind == Catalog.Kind.MEDKIT:
		Motion.show_medkit(item, phase, age)
	elif Catalog.is_firearm(kind):
		Motion.move_pistol_parts(item, phase, age, hand, kick, magazine, kind, shot_age, true)
	var targets := Motion.presented_arm_targets(item, item.transform, kind, hand, phase, age, shot_age)
	for side in range(2):
		var main := side == hand
		var active := main or (two_hands and (Catalog.is_firearm(kind) or kind == Catalog.Kind.MEDKIT))
		var gripping := main and kind == Catalog.Kind.DYNAMITE and phase != Catalog.Phase.THROW_RECOVER
		charge_grips[side].visible = gripping
		if gripping:
			charge_grips[side].transform = pose
		hands[side].visible = active and not gripping
		forearms[side].visible = active
		sleeves[side].visible = active
		if not active:
			continue
		var sign := side * 2.0 - 1.0
		var shoulder := Vector3(sign * 0.255, -0.365, 0.025)
		var wrist := targets[0 if main else 1]
		var elbow := Motion.elbow_at(shoulder, wrist, Vector3(sign * 0.38, -1.0, 0.25), 0.265, 0.26)
		_fit(sleeves[side], shoulder, elbow, 0.26)
		_fit(forearms[side], elbow, wrist, 0.25)
		hands[side].position = wrist
		hands[side].rotation = Vector3.ZERO


func set_optic_stock_visible(show_stock: bool) -> void:
	# The local eye moves past these parts during ADS. The world model
	# still draws them; never let the near-clipped viewmodel cover the scene.
	for part in optic_stock:
		part.visible = show_stock
	if eye_cup:
		eye_cup.visible = not show_stock


func _build_charge_grip(side: int, glove_color: Color) -> Node3D:
	var sign := side * 2.0 - 1.0
	var glove := Node3D.new()
	add_child(glove)
	var palm := Models.sphere(glove, 0.044, Vector3(0.076 * sign, -0.042, 0.082), glove_color)
	palm.scale = Vector3(0.83, 0.60, 1.20)
	for finger in range(4):
		var curl := Models.capsule(glove, 0.012, 0.058,
			Vector3(0.059 * sign, -0.045, 0.111 - finger * 0.021), glove_color.lightened(0.13))
		curl.rotation.z = -1.05 * sign
	var thumb := Models.capsule(glove, 0.013, 0.065, Vector3(0.074 * sign, 0.019, 0.097), glove_color)
	thumb.rotation.z = 0.63 * sign
	return glove


func _fit(mesh: MeshInstance3D, a: Vector3, b: Vector3, length: float) -> void:
	mesh.position = a.lerp(b, 0.5)
	mesh.basis = Motion.aim_down(b - a, Vector3.RIGHT).scaled_local(Vector3(1.0, maxf(0.2, a.distance_to(b) / length), 1.0))


func _hide_shadows(root: Node3D) -> void:
	for child in root.find_children("*", "MeshInstance3D", true, false):
		child.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		child.layers = VIEWMODEL_LAYER


func present_traversal(mode: int, age: float, mask: int) -> void:
	visible = true
	if item:
		item.visible = false
	var t := Traversal.clock(mode, age)
	for side in range(2):
		var sign := side * 2.0 - 1.0
		var palm := Vector3(sign * 0.235, -0.29, -0.415)
		var wrist := palm
		var palm_tilt := -0.48
		match mode:
			Traversal.Mode.ROLL:
				var fold := smoothstep(0.06, 0.28, t) * (1.0 - smoothstep(0.63, 1.0, t))
				var brace := sin(t * PI) * (1.0 if side == 0 else 0.82)
				wrist = Vector3(sign * (0.25 - fold * 0.075), -0.53 + brace * 0.29, -0.28 - 0.11 * fold)
				palm_tilt = lerpf(0.0, -0.78, fold)
			Traversal.Mode.DIVE:
				var reach := sin(t * PI)
				wrist = Vector3(sign * 0.245, -0.50, -0.22).lerp(
					palm + Vector3(0, 0.045, -0.085), smoothstep(0.04, 0.92, t))
				wrist += Vector3(sign * 0.022, 0.026, -0.11) * reach
				palm_tilt = -0.58 * t
			Traversal.Mode.SETTLE:
				var impact := sin(t * PI) * (1.0 - t)
				wrist = palm + Vector3(sign * 0.015, 0.045, -0.085) * (1.0 - smoothstep(0.05, 0.92, t))
				wrist.y -= impact * 0.085
			Traversal.Mode.DOWN:
				wrist.y += sin(age * 2.4) * 0.006
			Traversal.Mode.RISE:
				var press := smoothstep(0.03, 0.34, t)
				var lift := smoothstep(0.29, 0.66, t) if side == 0 else smoothstep(0.23, 0.56, t)
				var balance := sin(lift * PI)
				wrist += Vector3(sign * 0.026, -0.10, 0.014) * press
				wrist = wrist.lerp(Vector3(sign * 0.30, -0.59, -0.23), lift)
				wrist += Vector3(sign * 0.055, 0.12, -0.025) * balance
				palm_tilt = lerpf(-0.54, 0.20, lift)
		var loss := Limbs.loss(mask, side)
		charge_grips[side].visible = false
		sleeves[side].visible = loss != Limbs.Loss.WHOLE
		forearms[side].visible = loss <= Limbs.Loss.TIP
		hands[side].visible = loss == Limbs.Loss.INTACT
		var shoulder := Vector3(sign * 0.25, -0.41, 0.02)
		wrist = shoulder + (wrist - shoulder).limit_length(0.524)
		var elbow := Motion.elbow_at(shoulder, wrist, Vector3(sign * 0.82, -0.7, 0.2), 0.265, 0.26)
		_fit(sleeves[side], shoulder, elbow, 0.26)
		_fit(forearms[side], elbow, wrist, 0.25)
		hands[side].position = wrist
		hands[side].rotation = Vector3(palm_tilt, 0.0, sign * 0.09)
