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
	var variants := {"step_walk": 0.157, "step_run": 0.135, "step_crouch": 0.185}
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
	expect(not Sound.CUES.has("breath") and not Sound.streams.has("breath_heavy"),
		"bleeding breath has no cue or runtime stream")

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
	pilot.queue_free()
	camera.queue_free()
	wall.queue_free()
	sound.queue_free()
	await create_timer(0.20).timeout
	print("COSMATO_FOOTSTEPS_OK" if failures == 0 else "COSMATO_FOOTSTEPS_FAILED")
	quit(0 if failures == 0 else 1)
