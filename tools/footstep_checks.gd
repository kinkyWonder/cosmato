extends SceneTree

const Sound := preload("res://game/audio/room_sound.gd")
const PlayerScene := preload("res://game/player/player.tscn")

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func expect(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("CHECK FAILED: ", message)


func run() -> void:
	var sound := Sound.new()
	root.add_child(sound)
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.position = Vector3(0, 1.5, 0)
	camera.make_current()
	var wall := StaticBody3D.new()
	wall.position = Vector3(1.0, 1.0, 0.0)
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.3, 3.0, 2.0)
	collision.shape = shape
	wall.add_child(collision)
	root.add_child(wall)
	await physics_frame
	await physics_frame
	var variants := {"step_walk": 0.194, "step_run": 0.159, "step_crouch": 0.218}
	for cue: String in variants:
		var previous := ""
		for sample in Sound.CUES[cue][0]:
			var stream := Sound.streams.get(sample) as AudioStreamWAV
			expect(stream != null and absf(stream.get_length() - variants[cue]) < 0.002,
				"new concrete WAV imported: %s" % sample)
		for _attempt in range(7):
			var emitter := Sound.play(cue, Vector3(0, 0.05, 0), 0.0, true)
			var sample: String = sound.history[-1].variant
			expect(emitter != null and emitter.bus == Sound.FOREGROUND_BUS and sample != previous,
				"local sole noises take the dry bus and vary")
			previous = sample
		var occluded := Sound.play(cue, Vector3(3.0, 0.05, 0.0))
		expect(occluded != null and occluded.bus == Sound.FOREGROUND_BUS and sound.history[-1].blocked,
			"a wall softens remote steps without adding slapback")
		expect(occluded != null and is_equal_approx(occluded.attenuation_filter_cutoff_hz, Sound.WALL_CUTOFF)
			and occluded.volume_db <= Sound.CUES[cue][1] - 8.0, "wall attenuation is retained")
	expect(Sound.CUES["step_walk"][1] <= -11.0 and Sound.CUES["step_run"][1] <= -8.0
		and Sound.CUES["step_crouch"][1] <= -17.0, "the softer sole samples are deliberately mixed quieter")
	var combat_samples := {"gunshot_0": 0.26, "gunshot_far": 0.35, "automatic_0": 0.21,
		"automatic_far": 0.35, "rifle_0": 0.30, "rifle_far": 0.39, "explosion": 1.28, "blast_echo": 0.67}
	for cue: String in combat_samples:
		var combat := Sound.streams.get(cue) as AudioStreamWAV
		expect(combat != null and absf(combat.get_length() - combat_samples[cue]) < 0.003,
			"new authored game cue imported: %s" % cue)
	for cue in ["gunshot", "automatic", "rifle"]:
		var near_report := Sound.play(cue, Vector3(0, 1.5, 0), 0.0, true)
		expect(near_report != null and near_report.bus == Sound.FOREGROUND_BUS
			and not str(sound.history[-1].variant).ends_with("_far"), "near reports remain separate and dry")
		var far_report := Sound.play(cue, Vector3(0, 1.5, -12))
		expect(far_report != null and far_report.bus == &"World"
			and str(sound.history[-1].variant).ends_with("_far"), "distant reports retain range and position")
		var blocked_report := Sound.play(cue, Vector3(3.0, 1.5, 0))
		expect(blocked_report != null and blocked_report.bus == &"World" and sound.history[-1].blocked,
			"reports behind walls stay filtered")
	var blocked_boom := Sound.play("explosion", Vector3(3.0, 0.4, 0))
	expect(blocked_boom != null and blocked_boom.bus == &"World" and sound.history[-1].blocked,
		"the new blast still uses world mixing and wall occlusion")
	expect(not Sound.CUES.has("breath") and not Sound.streams.has("breath_heavy"),
		"bleeding breath has no cue or runtime stream")

	var floor_body := StaticBody3D.new()
	root.add_child(floor_body)
	for i in range(3):
		var tile := CollisionShape3D.new()
		tile.shape = BoxShape3D.new()
		tile.position = Vector3(i * 2 - 2, -0.5, -2.0)
		tile.set_meta(&"foley", Sound.FLOORS[i])
		floor_body.add_child(tile)
	await physics_frame
	await physics_frame
	for i in range(3):
		var at := Vector3(i * 2 - 2, 0, -2)
		var surface := Sound.surface_at(root.world_3d.direct_space_state, at)
		expect(surface == Sound.FLOORS[i], "different surfaces on one body use the actual supporting tile")
		var last := ""
		for j in range(5):
			var voice := Sound.step("step_run", at, 0.0, false, surface)
			var sample: String = sound.history[-1].variant
			expect(voice != null and sample.begins_with("sole_" + surface) and sample != last
				and voice.pitch_scale > 1.12 and voice.panning_strength > 1.3, "surface-specific moving emitter")
			last = sample
	var rear := Sound.step("step_walk", Vector3(0, 0.1, 3.0), 0.0, false, "wood")
	expect(sound.history[-1].behind and rear.attenuation_filter_cutoff_hz < Sound.CLEAR_CUTOFF, "rear cue softens")
	var self_step := Sound.step("step_walk", Vector3.ZERO, 0.0, true, "deck")
	expect(self_step.volume_db < rear.volume_db and self_step.panning_strength < 0.25, "local feet leave pan space")
	var pilot = PlayerScene.instantiate()
	root.add_child(pilot)
	pilot.set_process(false)
	pilot.set_physics_process(false)
	pilot.net_grounded = true
	pilot.net_speed = 2.7
	pilot.blood_loss = 50.0
	pilot.pose.stride_amount = 1.0
	pilot.pose.stride_phase = PI * 1.25
	pilot.stride_before = 0.0
	pilot._sound_cues(0.015)
	var footstep: Dictionary = sound.history[-1]
	expect(footstep.cue == "step_walk" and footstep.local and footstep.bus == Sound.FOREGROUND_BUS,
		"the real wounded-player step emits the new dry local walking cue, not breathing")
	# Keep the listener and emitters alive until the longest new sample
	# has retired on the dummy audio thread before freeing scene nodes.
	await create_timer(1.50).timeout
	floor_body.queue_free()
	pilot.queue_free()
	camera.queue_free()
	wall.queue_free()
	sound.queue_free()
	await create_timer(0.20).timeout
	print("COSMATO_FOOTSTEPS_OK" if failures == 0 else "COSMATO_FOOTSTEPS_FAILED")
	quit(0 if failures == 0 else 1)
