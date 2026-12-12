extends Node3D
## Cosmetic skinned shell. Game collision, hit anchors, and held-item IK remain
## on the original pivots. The shell follows their pose in both physics modes.

const PIVOTS := [
	"Hips", "Hips/Torso", "Hips/Torso/Head",
	"Hips/Torso/ArmLeft", "Hips/Torso/ArmLeft/Elbow", "Hips/Torso/ArmLeft/Elbow/Hand",
	"Hips/Torso/ArmRight", "Hips/Torso/ArmRight/Elbow", "Hips/Torso/ArmRight/Elbow/Hand",
	"Hips/ThighLeft", "Hips/ThighLeft/Knee", "Hips/ThighLeft/Knee/Boot",
	"Hips/ThighRight", "Hips/ThighRight/Knee", "Hips/ThighRight/Knee/Boot",
]
const PART_FOR_BONE := {
	"Root": -1, "Hips": 0, "Spine": 1, "Chest": 1, "UpperChest": 1, "Neck": 1, "Head": 2,
	"LeftShoulder": 1, "LeftUpperArm": 3, "LeftLowerArm": 4, "LeftHand": 5,
	"RightShoulder": 1, "RightUpperArm": 6, "RightLowerArm": 7, "RightHand": 8,
	"LeftUpperLeg": 9, "LeftLowerLeg": 10, "LeftFoot": 11, "LeftToes": 11,
	"RightUpperLeg": 12, "RightLowerLeg": 13, "RightFoot": 14, "RightToes": 14,
}

# Only two authored shells and a finite choice of suit colours exist.
# Keep shared overrides alive while instances are removed/replaced.
static var _palette: Dictionary[String, StandardMaterial3D] = {}

var pilot: Node3D
var skeleton: Skeleton3D
var _source_player: AnimationPlayer
var _proxies: Array[Node3D] = []
var _segments: Dictionary[int, MeshInstance3D] = {}
var _bind_to_proxy: Array[Transform3D] = []
var _global_pose: Array[Transform3D] = []
var _part_for_index := PackedInt32Array()
var _current_pivots: Array[Transform3D] = []
var _base_pivot: Array[Transform3D] = []
var _body_motion: Dictionary[StringName, Dictionary] = {}
var _last_position := Vector3.ZERO
var _speed := 0.0
var _clock := 0.0
var _blink: MeshInstance3D


func configure(pilot_node: Node3D, source: PackedScene, suit: Color) -> bool:
	pilot = pilot_node
	_blink = pilot.get_node_or_null("Hips/Torso/Head/Blink")
	name = "AvatarRig"
	process_priority = 25
	var shell := source.instantiate() as Node3D
	add_child(shell)
	var rigs := shell.find_children("*", "Skeleton3D", true, false)
	var players := shell.find_children("*", "AnimationPlayer", true, false)
	if rigs.size() != 1 or players.size() != 1:
		return false
	skeleton = rigs[0] as Skeleton3D
	_source_player = players[0] as AnimationPlayer
	_source_player.stop()
	_source_player.active = false
	for path: String in PIVOTS:
		var proxy := pilot.get_node_or_null(NodePath(path)) as Node3D
		if not proxy:
			return false
		_proxies.append(proxy)
		_base_pivot.append(_relative_to_pilot(proxy))
		_current_pivots.append(Transform3D.IDENTITY)
	for child in shell.find_children("Part*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		var token := String(mesh.name).trim_prefix("Part")
		if not token.is_valid_int():
			continue
		_segments[int(token)] = mesh
		# A rest-pose AABB is wrong after bending the knees or lifting the arms.
		mesh.extra_cull_margin = 1.15
		_stylize(mesh, suit)
	if _segments.size() != PIVOTS.size():
		return false
	_build_bind_offsets()
	_read_clip(&"Idle", "Chest")
	_read_clip(&"Walk", "Spine")
	sync_pose(0.0)
	return true


func _ready() -> void:
	_last_position = pilot.global_position


func _process(delta: float) -> void:
	if not pilot.is_visible_in_tree():
		_last_position = pilot.global_position
		_speed = 0.0
		return
	sync_pose(delta)


func sync_pose(delta: float) -> void:
	if not skeleton:
		return
	if is_inside_tree() and delta > 0.0:
		var position_delta := pilot.global_position - _last_position
		_last_position = pilot.global_position
		var speed := Vector2(position_delta.x, position_delta.z).length() / delta
		_speed = lerpf(_speed, minf(speed, 7.0) if speed < 20.0 else 0.0, 1.0 - exp(-10.0 * delta))
	_clock = fposmod(_clock + delta, 48.0)
	if _blink:
		var cycle := fposmod(_clock + 0.43, 4.0)
		_blink.scale.y = lerpf(0.08, 1.0, smoothstep(0.0, 0.095, absf(cycle - 3.72)))
	for part in range(_proxies.size()):
		_current_pivots[part] = _relative_to_pilot(_proxies[part])
		var shown := _proxies[part].visible
		# Godot's skin nodes do not inherit visibility from the gameplay pivots.
		var cursor := _proxies[part].get_parent() as Node3D
		while shown and cursor != pilot and cursor != null:
			shown = cursor.visible
			cursor = cursor.get_parent() as Node3D
		_segments[part].visible = shown
	var amount := smoothstep(0.16, 2.3, _speed)
	var upper_body := _authored_sway(&"Idle", 0.16 * (1.0 - amount)) * _authored_sway(&"Walk", 0.11 * amount)
	# Minor authored upper-body movement only; held contacts/foot placement
	# remain driven by the existing procedural pose and its multiplayer state.
	for index in range(skeleton.get_bone_count()):
		var part := _part_for_index[index]
		var desired := _bind_to_proxy[index]
		if part >= 0:
			desired = _current_pivots[part] * desired
		if part == 1 and not upper_body.is_equal_approx(Quaternion.IDENTITY):
			desired.basis = desired.basis * Basis(upper_body)
		var parent_index := skeleton.get_bone_parent(index)
		var local_pose := desired if parent_index < 0 else _global_pose[parent_index].affine_inverse() * desired
		_global_pose[index] = desired
		skeleton.set_bone_pose(index, local_pose)


func _build_bind_offsets() -> void:
	for index in range(skeleton.get_bone_count()):
		var bone_name := String(skeleton.get_bone_name(index))
		var part := int(PART_FOR_BONE.get(bone_name, -1))
		var local_pose := skeleton.get_bone_rest(index)
		# Skin is authored in a T pose, while game arms have their -Y axis
		# pointed at the elbow. Establish the corresponding game rest pose.
		if bone_name == "LeftUpperArm":
			local_pose.basis = Basis(Vector3.BACK, PI * 0.5 + _proxies[3].rotation.z)
		elif bone_name == "RightUpperArm":
			local_pose.basis = Basis(Vector3.BACK, -PI * 0.5 + _proxies[6].rotation.z)
		var parent_index := skeleton.get_bone_parent(index)
		var rest := local_pose if parent_index < 0 else _global_pose[parent_index] * local_pose
		_global_pose.append(rest)
		_part_for_index.append(part)
		_bind_to_proxy.append(rest if part < 0 else _base_pivot[part].affine_inverse() * rest)


func _relative_to_pilot(node: Node3D) -> Transform3D:
	var result := node.transform
	var cursor := node.get_parent() as Node3D
	while cursor != pilot and cursor != null:
		result = cursor.transform * result
		cursor = cursor.get_parent() as Node3D
	return result


func _read_clip(clip_name: StringName, body_bone: String) -> void:
	if not _source_player.has_animation(clip_name):
		return
	var clip := _source_player.get_animation(clip_name)
	for track in range(clip.get_track_count()):
		if clip.track_get_type(track) != Animation.TYPE_ROTATION_3D:
			continue
		var target := String(clip.track_get_path(track))
		if target.ends_with(":" + body_bone):
			_body_motion[clip_name] = {"clip": clip, "track": track,
				"base": clip.rotation_track_interpolate(track, 0.0)}
			return


func _authored_sway(clip_name: StringName, weight: float) -> Quaternion:
	if weight <= 0.00001 or not _body_motion.has(clip_name):
		return Quaternion.IDENTITY
	var entry: Dictionary = _body_motion[clip_name]
	var clip: Animation = entry.clip
	var base: Quaternion = entry.base
	var sample := clip.rotation_track_interpolate(int(entry.track), fposmod(_clock, clip.length))
	return Quaternion.IDENTITY.slerp((base.inverse() * sample).normalized(), weight)


static func primary_albedo(suit: Color) -> Color:
	return suit.lerp(Color.WHITE, 0.10)


func _stylize(mesh: MeshInstance3D, suit: Color) -> void:
	for slot in range(mesh.mesh.get_surface_count()):
		var original := mesh.mesh.surface_get_material(slot) as StandardMaterial3D
		if not original:
			continue
		var key := "%s:%s" % [original.get_instance_id(), suit.to_rgba32()]
		if _palette.has(key):
			mesh.set_surface_override_material(slot, _palette[key])
			continue
		var material := original.duplicate() as StandardMaterial3D
		var label := original.resource_name.to_lower()
		material.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT_WRAP
		if label == "suit" or label == "skin":
			material.albedo_color = primary_albedo(suit)
			material.roughness = 0.76
		elif label == "suitdark" or label == "aliendark":
			material.albedo_color = suit.darkened(0.56).lerp(Color("#333744"), 0.30)
			material.roughness = 0.82
		elif label == "visor" or label == "eye":
			material.roughness = 0.30
			material.metallic = 0.12
		_palette[key] = material
		mesh.set_surface_override_material(slot, material)
