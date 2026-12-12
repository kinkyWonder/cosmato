extends SceneTree

const Sound := preload("res://game/audio/room_sound.gd")
var capture := AudioEffectCapture.new()


func _initialize() -> void:
	run.call_deferred()


func _energy(at: Vector3) -> Vector2:
	capture.clear_buffer()
	Sound.step("step_run", at, 0.0, false, "deck")
	await create_timer(0.42).timeout
	var samples := capture.get_buffer(capture.get_frames_available())
	var energy := Vector2.ZERO
	for frame: Vector2 in samples:
		energy += frame * frame
	return energy


func run() -> void:
	var sound := Sound.new()
	root.add_child(sound)
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.position = Vector3(0, 1.5, 0)
	camera.make_current()
	capture.buffer_length = 1.0
	AudioServer.add_bus_effect(sound.foreground_bus, capture)
	await create_timer(0.25).timeout
	var left := await _energy(Vector3(-3.0, 0, -2.0))
	var right := await _energy(Vector3(3.0, 0, -2.0))
	camera.rotation.y = PI
	await create_timer(0.12).timeout
	var reversed := await _energy(Vector3(3.0, 0, -2.0))
	print("COSMATO_STEREO left=", left, " right=", right, " reversed=", reversed)
	var ok := left.x > left.y * 1.5 and right.y > right.x * 1.5 and reversed.x > reversed.y * 1.5
	AudioServer.remove_bus_effect(sound.foreground_bus, AudioServer.get_bus_effect_count(sound.foreground_bus) - 1)
	await create_timer(0.1).timeout
	quit(0 if ok else 1)
