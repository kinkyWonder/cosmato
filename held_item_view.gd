extends Node3D

const Catalog := preload("res://item_catalog.gd")
const Models := preload("res://models.gd")
const Motion := preload("res://item_motion.gd")

var item: Node3D
var kind := Catalog.Kind.NONE
var sleeves: Array[MeshInstance3D] = []
var forearms: Array[MeshInstance3D] = []
var hands: Array[MeshInstance3D] = []


func build(color_id: int) -> void:
	var color: Color = Models.COLORS[color_id]
	for side in range(2):
		sleeves.append(Models.capsule(self, 0.048, 0.28, Vector3.ZERO, color))
		forearms.append(Models.capsule(self, 0.043, 0.27, Vector3.ZERO, color))
		hands.append(Models.sphere(self, 0.041, Vector3.ZERO, Models.DARK))
	_hide_shadows(self)


func present(next_kind: int, pose: Transform3D, hand: int, two_hands: bool, visible_item: bool, phase: int, age: float, kick: float) -> void:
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
	item.transform = pose
	Motion.move_pistol_parts(item, phase, age, hand, kick)
	var targets := Motion.arm_targets(pose, kind, hand, phase, age)
	for side in range(2):
		var main := side == hand
		var active := main or (two_hands and kind == Catalog.Kind.PISTOL)
		hands[side].visible = active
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


func _fit(mesh: MeshInstance3D, a: Vector3, b: Vector3, length: float) -> void:
	mesh.position = a.lerp(b, 0.5)
	mesh.basis = Motion.aim_down(b - a, Vector3.RIGHT).scaled_local(Vector3(1.0, maxf(0.2, a.distance_to(b) / length), 1.0))


func _hide_shadows(root: Node3D) -> void:
	for child in root.find_children("*", "MeshInstance3D", true, false):
		child.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
