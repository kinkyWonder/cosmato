extends SceneTree
const Models := preload("res://game/player/models.gd")
const Pose := preload("res://game/player/pilot_pose.gd")
const Limbs := preload("res://game/player/pilot_limbs.gd")
const Stage := preload("res://game/ui/menu_stage.gd")
const Held := preload("res://game/items/held_item_view.gd")
func _initialize() -> void:
	call_deferred("_run")
func _run() -> void:
	for avatar in range(2):
		var raw := (Models.AVATAR_SCENES[avatar] as PackedScene).instantiate()
		root.add_child(raw)
		var clip_player := raw.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
		var bones := raw.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
		assert(bones.get_bone_count() == 23 and clip_player.has_animation("Idle") and clip_player.has_animation("Walk"))
		clip_player.play("Walk")
		clip_player.advance(0.0)
		var walk0 := bones.get_bone_pose_rotation(bones.find_bone("LeftUpperLeg"))
		clip_player.advance(0.25)
		assert(not walk0.is_equal_approx(bones.get_bone_pose_rotation(bones.find_bone("LeftUpperLeg"))))
		clip_player.play("Idle")
		clip_player.advance(0.0)
		var idle0 := bones.get_bone_pose_rotation(bones.find_bone("Chest"))
		clip_player.advance(0.64)
		assert(not idle0.is_equal_approx(bones.get_bone_pose_rotation(bones.find_bone("Chest"))))
		raw.queue_free()
		var p := Models.build(0, false, 0, avatar)
		root.add_child(p)
		var rig := p.get_node("AvatarRig")
		assert(rig._segments.size() == 15 and rig._body_motion.size() == 2)
		var bone := rig.skeleton.find_bone("LeftHand") as int
		var before: Vector3 = rig.skeleton.get_bone_global_pose(bone).origin
		assert(before.y < 1.0, "Rest avatar has retained its T-pose")
		var pose := Pose.new(p, 0.0)
		pose.update_pose(0.2, 0.0, 0.0, 0.4, 3.2, true, 0.0, 0.0)
		rig.sync_pose(0.02)
		var after: Vector3 = rig.skeleton.get_bone_global_pose(bone).origin
		assert(before.distance_to(after) > 0.01)
		pose.set_loadout(Limbs.with_loss(0, Limbs.Limb.LEFT_ARM, Limbs.Loss.TIP), false)
		rig.sync_pose(0.0)
		assert(not (rig._segments[5] as MeshInstance3D).visible and (rig._segments[4] as MeshInstance3D).visible)
		var authored_color_found := false
		for mesh: MeshInstance3D in rig._segments.values():
			for slot in range(mesh.mesh.get_surface_count()):
				var material := mesh.get_surface_override_material(slot) as StandardMaterial3D
				if material.resource_name.to_lower() in ["suit","skin"]:
					assert(material.albedo_texture != null)
					assert(material.albedo_color.is_equal_approx(Models.avatar_color(0, avatar).lerp(Color.WHITE, 0.1)))
					authored_color_found = true
		assert(authored_color_found)
		var held := Held.new()
		root.add_child(held)
		held.build(0, avatar)
		if avatar == 1:
			var glove := held.hands[0].material_override as StandardMaterial3D
			assert(glove.albedo_color.is_equal_approx(Models.avatar_color(0, avatar).darkened(0.31)))
		held.queue_free()
		var stage := Stage.new()
		root.add_child(stage)
		stage.set_appearance(2, 3, avatar)
		var seated := stage.get_node("SeatedPilot/AvatarRig")
		assert(seated._segments.size() == 15 and stage._avatar_id == avatar)
		var seat_bone: int = seated.skeleton.find_bone("LeftLowerLeg")
		var seat_knee: Vector3 = seated.skeleton.get_bone_global_pose(seat_bone).origin
		assert(seat_knee.z < -0.22, "Rig did not inherit the seated pose")
		stage.queue_free()
		p.queue_free()
		print("PASS avatar ", avatar, " / authored clips, third-person anchored pose and limb loss, native gear pose, first-person color")
	await process_frame
	quit(0)
