extends SceneTree

const Models := preload("res://game/player/models.gd")
const Pose := preload("res://game/player/pilot_pose.gd")
const Catalog := preload("res://game/items/item_catalog.gd")
const Motion := preload("res://game/items/item_motion.gd")
const Limbs := preload("res://game/player/pilot_limbs.gd")
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func expect(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		printerr("CHECK FAILED: ", label)


func tick(pose: Pose, kind: int, hand: int, aim: float, phase: int, speed := 0.0, pitch := 0.0) -> void:
	pose.aim_weight = aim
	pose.update_pose(1.0 / 60.0, 0, 0, pitch, speed, true, 0, 0)
	var view := Motion.carry(kind, phase, 0.4, hand, 0, aim)
	pose.present_item(kind, view, hand, true, 1, phase, 0.4, 0)


func run() -> void:
	for avatar in range(Models.AVATAR_COUNT):
		var body := Models.build(0, false, 0, avatar)
		root.add_child(body)
		var pose := Pose.new(body, 0.0)
		for hand in [0, 1]:
			var sign := -1.0 if hand == 0 else 1.0
			for kind in [Catalog.Kind.AUTOMATIC, Catalog.Kind.RIFLE]:
				pose.restore_rest()
				for step in range(14):
					tick(pose, kind, hand, 0, Catalog.Phase.READY)
				var pad := Pose.RIFLE_BUTT if kind == Catalog.Kind.RIFLE else Pose.AUTO_BUTT
				for step in range(32):
					tick(pose, kind, hand, 1, Catalog.Phase.READY)
				var butt := pose.held_visual.global_transform * pad
				var shoulder: Vector3 = pose.arms[hand].global_position
				var pocket := shoulder + pose.torso.global_basis * Vector3(-0.109 * sign,
					0.060 if kind == Catalog.Kind.RIFLE else 0.102, -0.077)
				expect(butt.distance_to(pocket) < 0.043, "stock sits against the shoulder in either hand")
				expect(shoulder.distance_to(butt) < 0.18, "weapon isn't held away from suit")
				expect(sign * pose.head.rotation.z < -0.17 and pose.head.position.y < pose.rest[Limbs.Part.HEAD].origin.y - 0.05,
					"helmet dips and tilts toward selected shoulder")
				var last := pose.held_visual.global_position
				for step in range(45):
					tick(pose, kind, hand, 1, Catalog.Phase.READY, 2.2, sin(step * 0.13) * 0.22)
					expect(pose.held_visual.global_position.distance_to(last) < 0.085, "walking and pitch adjustments stay smooth")
					last = pose.held_visual.global_position
				for step in range(28):
					tick(pose, kind, hand, 0, Catalog.Phase.RELOAD)
				expect(absf(pose.head.rotation.z) < 0.012, "reload releases head tilt")
			for step in range(30):
				tick(pose, Catalog.Kind.PISTOL, hand, 1, Catalog.Phase.READY)
			expect(pose.brace_weight < 0.01 and absf(pose.head.rotation.z) < 0.012, "pistol unchanged")
		body.queue_free()
		await process_frame
	print("COSMATO_SHOULDER_STANCE_OK" if failures == 0 else "COSMATO_SHOULDER_STANCE_FAILED")
	quit(0 if failures == 0 else 1)
