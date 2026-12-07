extends SceneTree

const Models := preload("res://game/player/models.gd")
const Pose := preload("res://game/player/pilot_pose.gd")
const Catalog := preload("res://game/items/item_catalog.gd")
const Motion := preload("res://game/items/item_motion.gd")
const View := preload("res://game/items/held_item_view.gd")
const RIFLE := Catalog.Kind.RIFLE
const READY := Catalog.Phase.READY

# Independent values measured from the actual GLB pad and knob meshes.
const KNOB := Vector3(0.056, -0.023, 0.002)
const PAD_X := [-0.028, 0.028]
const PAD_Y := [-0.106, 0.036]
const PAD_Z := [0.322, 0.343]
var failures := 0
var max_world_miss := 0.0
var max_view_miss := 0.0
var rear_pad := -1.0


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("RIFLE PRESENTATION FAILED: ", message)


func _tick(pose: Pose, hand: int, aim: float, phase: int, age: float,
		shot: float, pitch := 0.0, turn := 0.0, speed := 0.0) -> void:
	var kick := Motion.kick_at(shot)
	pose.aim_weight = aim
	pose.update_pose(1.0 / 60.0, 0.0, turn, pitch, speed, true, 0.0, 0.0)
	var view := Motion.carry(RIFLE, phase, age, hand, pose.stride_amount * sin(pose.stride_phase), aim, kick)
	pose.present_item(RIFLE, view, hand, true, 1.0, phase, age, kick, Catalog.MAG_LOADED, shot)


func _check_stock(pose: Pose) -> void:
	for x: float in PAD_X:
		for y: float in PAD_Y:
			for z: float in PAD_Z:
				rear_pad = maxf(rear_pad, pose.torso.to_local(pose.held_visual.to_global(Vector3(x, y, z))).z)


func _check_knob(item: Node3D, palm: Node3D, viewmodel: bool) -> void:
	var handle := item.get_node_or_null("Bolt/BoltHandle") as Node3D
	_check(handle != null, "authored bolt handle available")
	if handle == null:
		return
	var distance := palm.global_position.distance_to(handle.to_global(KNOB))
	if viewmodel:
		max_view_miss = maxf(max_view_miss, distance)
	else:
		max_world_miss = maxf(max_world_miss, distance)


func _run() -> void:
	var reload_insert := Catalog.reload_insert(RIFLE)
	var reload_end := Catalog.reload_duration(RIFLE)
	var closing := [lerpf(reload_insert, reload_end, 0.24), lerpf(reload_insert, reload_end, 0.34)]
	for avatar in range(Models.AVATAR_COUNT):
		var body := Models.build(0, false, 0, avatar)
		root.add_child(body)
		var pose := Pose.new(body, 0.0)
		var view := View.new()
		root.add_child(view)
		view.build(0, avatar)
		for hand in [0, 1]:
			for aim in [0.0, 1.0]:
				pose.restore_rest()
				for frame in range(48):
					_tick(pose, hand, aim, READY, 2.0, 999.0)
				var previous_knob := Vector3.ZERO
				var knob_travel := 0.0
				for frame in range(86):
					var shot := frame / 60.0
					var pitch := sin(frame * 0.057) * 0.22
					var turn := sin(frame * 0.038) * 0.26
					_tick(pose, hand, aim, READY, 2.0, shot, pitch, turn, 2.0)
					_check_stock(pose)
					var mount := Motion.carry(RIFLE, READY, 2.0, hand, 0.0, aim, Motion.kick_at(shot))
					view.present(RIFLE, mount, hand, true, true, READY, 2.0, Motion.kick_at(shot), Catalog.MAG_LOADED, shot)
					var progress := shot / Catalog.RIFLE_INTERVAL
					if progress >= 0.19 and progress <= 0.68:
						_check_knob(pose.held_visual, pose.hands[hand], false)
						_check_knob(view.item, view.hands[hand], true)
						var knob := (view.item.get_node("Bolt/BoltHandle") as Node3D).to_global(KNOB)
						knob = view.item.to_local(knob)
						if previous_knob == Vector3.ZERO:
							previous_knob = knob
						knob_travel = maxf(knob_travel, previous_knob.distance_to(knob))
				_check(knob_travel > 0.06, "glove follows moving knob, not static pivot")
			for frame in range(220):
				var age := frame / 60.0
				_tick(pose, hand, 0.0, Catalog.Phase.RELOAD, age, 999.0)
				_check_stock(pose)
				if age < closing[0] or age > closing[1]:
					continue
				var mount := Motion.carry(RIFLE, Catalog.Phase.RELOAD, age, hand, 0.0)
				view.present(RIFLE, mount, hand, true, true, Catalog.Phase.RELOAD, age, 0.0)
				_check_knob(pose.held_visual, pose.hands[hand], false)
				_check_knob(view.item, view.hands[hand], true)
		body.queue_free()
		view.queue_free()
		await process_frame
	print("Rifle markers: worst rear corner %.4f, palm-to-knob world %.4f / first-person %.4f" 		% [rear_pad, max_world_miss, max_view_miss])
	_check(rear_pad < -0.012, "all stock corners remain in front of torso center plane")
	_check(max_world_miss > 0.001 and max_world_miss < 0.055, "world glove keeps contact during cycling and reload")
	_check(max_view_miss > 0.001 and max_view_miss < 0.030, "first-person glove keeps contact during cycling and reload")
	if failures == 0:
		print("COSMATO_RIFLE_PRESENTATION_OK")
	quit(0 if failures == 0 else 1)
