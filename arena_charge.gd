extends RigidBody3D

signal burned_out(charge: RigidBody3D)

const Models := preload("res://models.gd")
const FUSE_SECONDS := 5.0
const RED := Color("#b83c38")
const WRAP := Color("#462c2b")

@export var net_transform := Transform3D.IDENTITY
@export var remaining := FUSE_SECONDS

var owner_id := 0
var spark: MeshInstance3D
var wick: MeshInstance3D
var fuse_players: AudioStreamPlayer3D


func _ready() -> void:
	freeze = not is_multiplayer_authority()
	if freeze:
		transform = net_transform
	add_child(build_bundle(true))
	wick = Models.box(self, Vector3(0.028, 0.028, 0.135), Vector3(0.025, 0.025, -0.22), Color("#5d4533"))
	spark = Models.sphere(self, 0.036, Vector3(0.025, 0.025, -0.29), Color("#ffa14e"), true)
	var glow := OmniLight3D.new()
	glow.light_color = Color("#ff9046")
	glow.light_energy = 0.46
	glow.omni_range = 1.25
	spark.add_child(glow)
	fuse_players = AudioStreamPlayer3D.new()
	fuse_players.stream = _fuse_sound()
	fuse_players.volume_db = -13
	fuse_players.max_distance = 13.0
	add_child(fuse_players)
	if DisplayServer.get_name() != "headless":
		fuse_players.play()


func _physics_process(delta: float) -> void:
	if freeze or remaining <= 0.0:
		return
	net_transform = transform
	remaining = maxf(0.0, remaining - delta)
	if remaining <= 0.0001:
		remaining = 0.0
		burned_out.emit(self)


func _process(_delta: float) -> void:
	if freeze:
		transform = transform.interpolate_with(net_transform, 1.0 - exp(-27.0 * _delta))
	var t := Time.get_ticks_msec() * 0.001
	var length_left := lerpf(0.026, 0.135, remaining / FUSE_SECONDS)
	wick.scale.z = length_left / 0.135
	wick.position.z = -0.165 - length_left * 0.5
	spark.position = Vector3(0.025, 0.025, -0.165 - length_left)
	spark.scale = Vector3.ONE * (0.72 + 0.36 * (0.5 + 0.5 * sin(t * 43.0)))
	if fmod(t, 0.065) < 0.018:
		var dot := Models.sphere(get_parent(), 0.012, spark.global_position, Color("#ffba58"), true)
		var tween := dot.create_tween().set_parallel(true)
		var drift := Vector3(randf_range(-0.26, 0.26), randf_range(0.05, 0.34), randf_range(-0.22, 0.22))
		tween.tween_property(dot, "global_position", dot.global_position + drift, 0.21)
		tween.tween_property(dot, "scale", Vector3.ZERO, 0.21)
		tween.chain().tween_callback(dot.queue_free)


static func build_bundle(full_size := false) -> Node3D:
	var model := Node3D.new()
	for offset in [Vector2(-0.047, -0.032), Vector2(0.047, -0.032), Vector2(0, 0.045)]:
		var stick := Models.capsule(model, 0.048, 0.32, Vector3(offset.x, offset.y, 0), RED)
		stick.rotation.x = PI * 0.5
	for z in [-0.074, 0.071]:
		Models.box(model, Vector3(0.198, 0.065, 0.036), Vector3(0, -0.025, z), WRAP)
		Models.box(model, Vector3(0.129, 0.044, 0.036), Vector3(0, 0.055, z), WRAP)
	Models.box(model, Vector3(0.084, 0.012, 0.051), Vector3(0, 0.094, -0.009), Color("#ecd7b0"))
	if not full_size:
		model.scale = Vector3.ONE * 0.72
	return model


static func _fuse_sound() -> AudioStreamWAV:
	var sample := AudioStreamWAV.new()
	sample.mix_rate = 22050
	sample.format = AudioStreamWAV.FORMAT_16_BITS
	var bytes := PackedByteArray()
	bytes.resize(4400 * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 8505
	var last := 0.0
	for i in range(4400):
		var noise := rng.randf_range(-1.0, 1.0)
		var hiss := (noise - last) * (0.17 + 0.10 * sin(float(i) * 0.043) ** 2)
		last = noise
		bytes.encode_s16(i * 2, int(hiss * 32767))
	sample.data = bytes
	sample.loop_mode = AudioStreamWAV.LOOP_FORWARD
	sample.loop_end = 4400
	return sample
