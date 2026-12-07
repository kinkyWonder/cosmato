extends Node3D

const Catalog := preload("res://game/items/item_catalog.gd")
const Models := preload("res://game/player/models.gd")
const Motion := preload("res://game/items/item_motion.gd")
const Traversal := preload("res://game/player/pilot_traversal.gd")
const Limbs := preload("res://game/player/pilot_limbs.gd")

var item: Node3D
var kind := Catalog.Kind.NONE
var sleeves: Array[MeshInstance3D] = []
var forearms: Array[MeshInstance3D] = []
var hands: Array[MeshInstance3D] = []
var charge_grips: Array[Node3D] = []


func build(color_id: int) -> void:
	var color: Color = Models.COLORS[color_id]
	for side in range(2):
		sleeves.append(Models.capsule(self, 0.048, 0.28, Vector3.ZERO, color))
		forearms.append(Models.capsule(self, 0.043, 0.27, Vector3.ZERO, color))
		hands.append(Models.sphere(self, 0.041, Vector3.ZERO, Models.DARK))
		charge_grips.append(_build_charge_grip(side))
	_hide_shadows(self)


func present(next_kind: int, pose: Transform3D, hand: int, two_hands: bool, visible_item: bool, phase: int, age: float, kick: float,
		magazine := Catalog.MAG_LOADED | Catalog.MAG_HAD) -> void:
	if next_kind != kind:
		if item:
			remove_child(item)
			item.queue_free()
		kind = next_kind
		item = Catalog.build(kind)
		add_child(item)
		_hide_shadows(item)
	visible = visible_item and kind != Catalog.Kind.NONE and hand >= 0
	if not visible:
		return
	item.visible = true
	item.transform = pose
	if kind == Catalog.Kind.DYNAMITE:
		Motion.show_held_charge(item, phase, age)
	elif Catalog.is_firearm(kind):
		Motion.move_pistol_parts(item, phase, age, hand, kick, magazine)
	var targets := Motion.arm_targets(pose, kind, hand, phase, age)
	for side in range(2):
		var main := side == hand
		var active := main or (two_hands and Catalog.is_firearm(kind))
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


func _build_charge_grip(side: int) -> Node3D:
	var sign := side * 2.0 - 1.0
	var glove := Node3D.new()
	add_child(glove)
	var palm := Models.sphere(glove, 0.044, Vector3(0.076 * sign, -0.042, 0.082), Models.DARK)
	palm.scale = Vector3(0.83, 0.60, 1.20)
	for finger in range(4):
		var curl := Models.capsule(glove, 0.012, 0.058,
			Vector3(0.059 * sign, -0.045, 0.111 - finger * 0.021), Models.DARK.lightened(0.13))
		curl.rotation.z = -1.05 * sign
	var thumb := Models.capsule(glove, 0.013, 0.065, Vector3(0.074 * sign, 0.019, 0.097), Models.DARK)
	thumb.rotation.z = 0.63 * sign
	return glove


func _fit(mesh: MeshInstance3D, a: Vector3, b: Vector3, length: float) -> void:
	mesh.position = a.lerp(b, 0.5)
	mesh.basis = Motion.aim_down(b - a, Vector3.RIGHT).scaled_local(Vector3(1.0, maxf(0.2, a.distance_to(b) / length), 1.0))


func _hide_shadows(root: Node3D) -> void:
	for child in root.find_children("*", "MeshInstance3D", true, false):
		child.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func present_traversal(mode: int, age: float, mask: int) -> void:
	visible = true
	if item:
		item.visible = false
	var t := Traversal.clock(mode, age)
	for side in range(2):
		var sign := side * 2.0 - 1.0
		var spread := 0.22
		var wrist := Vector3(sign * spread, -0.27, -0.40)
		match mode:
			Traversal.Mode.ROLL:
				wrist = Vector3(sign * (0.25 - sin(t * PI) * 0.08), -0.47 + sin(t * PI) * 0.23, -0.26 - sin(t * PI) * 0.12)
			Traversal.Mode.DIVE:
				wrist = Vector3(sign * 0.24, lerpf(-0.49, -0.22, smoothstep(0.0, 0.8, t)), lerpf(-0.26, -0.52, smoothstep(0.0, 0.8, t)))
			Traversal.Mode.SETTLE:
				wrist = Vector3(sign * 0.24, -0.22 - 0.055 * sin(t * PI), lerpf(-0.52, -0.40, smoothstep(0.0, 1.0, t)))
			Traversal.Mode.DOWN:
				wrist.y += sin(age * 2.4) * 0.006
			Traversal.Mode.RISE:
				var push := smoothstep(0.0, 0.43, t)
				wrist = Vector3(sign * (spread + 0.04 * push), lerpf(-0.27, -0.52, push), lerpf(-0.40, -0.26, push))
		var loss := Limbs.loss(mask, side)
		charge_grips[side].visible = false
		sleeves[side].visible = loss != Limbs.Loss.WHOLE
		forearms[side].visible = loss <= Limbs.Loss.TIP
		hands[side].visible = loss == Limbs.Loss.INTACT
		var shoulder := Vector3(sign * 0.25, -0.41, 0.02)
		var elbow := Motion.elbow_at(shoulder, wrist, Vector3(sign * 0.65, -1.0, 0.1), 0.265, 0.26)
		_fit(sleeves[side], shoulder, elbow, 0.26)
		_fit(forearms[side], elbow, wrist, 0.25)
		hands[side].position = wrist
