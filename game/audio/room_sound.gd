extends Node

# Positional sound for the room. Every peer plays the same cues from the
# replicated state (shots, blasts, hits, steps), the local pilot's own shots
# play at once without waiting for the host. Streams are loaded at startup so
# the first use never stalls, and players come from a fixed pool.

const POOL_SIZE := 40
const HISTORY := 256
const DIR := "res://assets/sounds/"
const MAX_CUTOFF := 20500.0
# name: variants, volume dB, unit size, max distance, random pitch spread, max dB.
const CUES := {
	"gunshot": [["gunshot_0", "gunshot_1", "gunshot_2", "gunshot_far"], 1.0, 10.0, 80.0, 0.025, 1.0],
	"automatic": [["automatic_0", "automatic_1", "automatic_2", "automatic_3", "automatic_far"], -2.0, 12.0, 80.0, 0.018, -2.0],
	"dry_fire": [["dry_fire"], -6.0, 2.0, 14.0, 0.05, 0.0],
	"explosion": [["explosion"], 5.0, 16.0, 120.0, 0.025, 5.0],
	"blast_echo": [["blast_echo"], 0.0, 12.0, 80.0, 0.05, 3.0],
	"step_walk": [["step_walk_0", "step_walk_1", "step_walk_2", "step_walk_3"], -9.0, 2.6, 26.0, 0.09, -2.0],
	"step_run": [["step_run_0", "step_run_1", "step_run_2", "step_run_3"], -5.0, 3.2, 32.0, 0.08, 0.0],
	"step_crouch": [["step_crouch_0", "step_crouch_1", "step_crouch_2", "step_crouch_3"], -15.0, 1.8, 16.0, 0.08, -6.0],
	"jump": [["jump"], -9.0, 2.5, 20.0, 0.06, -3.0],
	"land": [["land"], -2.0, 3.0, 30.0, 0.06, 2.0],
	"mag_release": [["mag_release"], -8.0, 1.8, 14.0, 0.04, -2.0],
	"mag_eject": [["mag_eject"], -6.0, 1.8, 14.0, 0.04, -2.0],
	"mag_insert": [["mag_insert"], -4.0, 2.0, 16.0, 0.03, 0.0],
	"slide_rack": [["slide_rack"], -4.0, 2.0, 16.0, 0.03, 0.0],
	"mag_drop": [["mag_drop"], -6.0, 2.0, 18.0, 0.08, -2.0],
	"casing": [["casing_0", "casing_1", "casing_2"], -12.0, 1.6, 12.0, 0.08, -6.0],
	"pickup": [["pickup"], -6.0, 2.0, 14.0, 0.05, -2.0],
	"item_drop": [["item_drop"], -5.0, 2.2, 18.0, 0.07, -2.0],
	"throw": [["throw"], -6.0, 2.2, 16.0, 0.06, -2.0],
	"fuse": [["fuse"], -10.0, 2.0, 16.0, 0.0, -4.0],
	"charge_bounce": [["charge_bounce"], -6.0, 2.4, 20.0, 0.1, -2.0],
	"hit_body": [["hit_body_0", "hit_body_1"], 0.0, 3.0, 30.0, 0.07, 2.0],
	"hit_wall": [["hit_wall_0", "hit_wall_1"], -1.0, 3.4, 40.0, 0.08, 2.0],
	"pain": [["pain_0", "pain_1"], -4.0, 2.4, 22.0, 0.06, -1.0],
	"breath": [["breath_heavy"], -14.0, 1.4, 10.0, 0.0, -6.0],
}
const LOOPS := ["fuse", "breath_heavy", "tinnitus"]

static var instance
static var streams: Dictionary[String, AudioStream] = {}

var pool: Array[AudioStreamPlayer3D] = []
var next_player := 0
var ui_player := AudioStreamPlayer.new()
var ring := AudioStreamPlayer.new()
# Recent cues for tests: {cue, at, time, local}.
var history: Array[Dictionary] = []
var world_bus := -1
var muffle: AudioEffectLowPassFilter
var concussion := 0.0


func _enter_tree() -> void:
	instance = self
	load_streams()
	_build_buses()


func _ready() -> void:
	for index in range(POOL_SIZE):
		var player := AudioStreamPlayer3D.new()
		player.bus = &"World"
		player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		player.attenuation_filter_cutoff_hz = 6500.0
		player.attenuation_filter_db = -18.0
		player.top_level = true
		add_child(player)
		pool.append(player)
	ui_player.bus = &"UI"
	ui_player.stream = streams.get("ui_click")
	ui_player.volume_db = -10.0
	add_child(ui_player)
	ring.bus = &"Ring"
	ring.stream = streams.get("tinnitus")
	ring.volume_db = -80.0
	add_child(ring)


func _exit_tree() -> void:
	ring.stop()
	for player in pool:
		player.stop()
	if instance == self:
		instance = null


static func load_streams() -> void:
	if not streams.is_empty():
		return
	var dir := DirAccess.open(DIR)
	var names := PackedStringArray()
	for cue: String in CUES:
		for variant: String in CUES[cue][0]:
			names.append(variant)
	names.append_array(["tinnitus", "ui_click"])
	for file_name in names:
		var stream := load(DIR + file_name + ".wav") as AudioStream
		if stream == null:
			push_warning("missing sound %s" % file_name)
			continue
		if file_name in LOOPS and stream is AudioStreamWAV:
			var wave := stream as AudioStreamWAV
			wave.loop_mode = AudioStreamWAV.LOOP_FORWARD
			wave.loop_begin = 0
			wave.loop_end = int(wave.get_length() * wave.mix_rate) - 1
		streams[file_name] = stream
	if dir == null:
		push_warning("sound folder missing")


# World: room reverb with a short slapback from the walls of the 24 × 18 m
# room and a low-pass used for concussion. Ring carries the tinnitus so it
# stays clear above the muffled world. A limiter keeps loud cues clean.
func _build_buses() -> void:
	if AudioServer.get_bus_index(&"World") >= 0:
		world_bus = AudioServer.get_bus_index(&"World")
		muffle = AudioServer.get_bus_effect(world_bus, 2) as AudioEffectLowPassFilter
		return
	var limiter := AudioEffectHardLimiter.new()
	limiter.ceiling_db = -0.3
	limiter.pre_gain_db = 0.0
	AudioServer.add_bus_effect(0, limiter)
	for bus_name in [&"World", &"Ring", &"UI"]:
		AudioServer.add_bus()
		var index := AudioServer.bus_count - 1
		AudioServer.set_bus_name(index, bus_name)
		AudioServer.set_bus_send(index, &"Master")
	world_bus = AudioServer.get_bus_index(&"World")
	var reverb := AudioEffectReverb.new()
	reverb.room_size = 0.62
	reverb.damping = 0.45
	reverb.spread = 0.8
	reverb.predelay_msec = 22.0
	reverb.predelay_feedback = 0.25
	reverb.hipass = 0.12
	reverb.dry = 1.0
	reverb.wet = 0.24
	AudioServer.add_bus_effect(world_bus, reverb)
	var slap := AudioEffectDelay.new()
	slap.dry = 1.0
	slap.tap1_active = true
	slap.tap1_delay_ms = 62.0
	slap.tap1_level_db = -15.0
	slap.tap1_pan = -0.3
	slap.tap2_active = true
	slap.tap2_delay_ms = 94.0
	slap.tap2_level_db = -19.0
	slap.tap2_pan = 0.35
	slap.feedback_active = false
	AudioServer.add_bus_effect(world_bus, slap)
	muffle = AudioEffectLowPassFilter.new()
	muffle.cutoff_hz = MAX_CUTOFF
	muffle.resonance = 0.6
	AudioServer.add_bus_effect(world_bus, muffle)
	AudioServer.set_bus_effect_enabled(world_bus, 2, false)


# Master and effects volume from Settings → Sound, both linear 0..1.
static func set_volumes(master: float, effects: float) -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(0.0001, master)))
	AudioServer.set_bus_mute(0, master <= 0.001)
	for bus_name in [&"World", &"Ring"]:
		var index := AudioServer.get_bus_index(bus_name)
		if index >= 0:
			AudioServer.set_bus_volume_db(index, linear_to_db(maxf(0.0001, effects)))
			AudioServer.set_bus_mute(index, effects <= 0.001)


# Concussion muffles the world and adds a ringing tone; 0 clears it.
func set_concussion(amount: float) -> void:
	amount = clampf(amount, 0.0, 1.0)
	if is_equal_approx(amount, concussion):
		return
	concussion = amount
	var heavy := smoothstep(0.0, 0.75, amount)
	if world_bus >= 0 and muffle:
		muffle.cutoff_hz = lerpf(MAX_CUTOFF, 380.0, heavy)
		AudioServer.set_bus_effect_enabled(world_bus, 2, amount > 0.01)
	if amount > 0.02:
		ring.volume_db = linear_to_db(0.03 + 0.42 * heavy)
		if not ring.playing:
			ring.play()
	elif ring.playing:
		ring.stop()


static func play(cue: String, at: Vector3, gain_db := 0.0, local := false) -> AudioStreamPlayer3D:
	if not instance:
		return null
	return instance._play(cue, at, gain_db, local)


func _play(cue: String, at: Vector3, gain_db: float, local: bool) -> AudioStreamPlayer3D:
	var spec: Array = CUES.get(cue, [])
	if spec.is_empty():
		return null
	var variants: Array = spec[0]
	var camera := get_viewport().get_camera_3d()
	var is_shot := cue in ["gunshot", "automatic"]
	var far := not local and camera != null and camera.global_position.distance_to(at) >= 10.0
	var index := randi() % (variants.size() - 1 if is_shot else variants.size())
	if is_shot and far:
		index = variants.size() - 1
	var stream: AudioStream = streams.get(variants[index])
	history.append({"cue": cue, "at": at, "time": Time.get_ticks_msec(), "local": local})
	if history.size() > HISTORY:
		history.pop_front()
	if stream == null:
		return null
	var player := _take_player()
	var blocked := false
	if not local and camera and (is_shot or cue == "explosion"):
		var ray := PhysicsRayQueryParameters3D.create(camera.global_position, at, 1)
		var contact := camera.get_world_3d().direct_space_state.intersect_ray(ray)
		blocked = not contact.is_empty() and Vector3(contact.position).distance_to(at) > 0.15
	if blocked:
		gain_db -= 8.0
	player.attenuation_filter_cutoff_hz = 1550.0 if blocked else 6500.0
	player.stream = stream
	player.volume_db = float(spec[1]) + gain_db
	player.unit_size = float(spec[2])
	player.max_distance = float(spec[3])
	player.max_db = float(spec[5]) + maxf(0.0, gain_db)
	var spread := float(spec[4])
	player.pitch_scale = 1.0 + randf_range(-spread, spread)
	player.global_position = at
	player.play()
	return player


func _take_player() -> AudioStreamPlayer3D:
	for attempt in range(POOL_SIZE):
		var player := pool[(next_player + attempt) % POOL_SIZE]
		if not player.playing:
			next_player = (next_player + attempt + 1) % POOL_SIZE
			return player
	# All busy: reuse the oldest one.
	var oldest := pool[next_player]
	next_player = (next_player + 1) % POOL_SIZE
	oldest.stop()
	return oldest


# A looping emitter that follows its parent, such as a burning fuse.
static func loop(parent: Node3D, cue: String) -> AudioStreamPlayer3D:
	var spec: Array = CUES.get(cue, [])
	var player := AudioStreamPlayer3D.new()
	player.bus = &"World"
	player.stream = streams.get(spec[0][0]) if not spec.is_empty() else null
	if not spec.is_empty():
		player.volume_db = float(spec[1])
		player.unit_size = float(spec[2])
		player.max_distance = float(spec[3])
		player.max_db = float(spec[5])
	parent.add_child(player)
	return player


static func ui_click() -> void:
	if instance and instance.ui_player.stream:
		instance.ui_player.play()


# Test helper: cues of one kind played since a tick time.
static func count(cue: String, since_msec := 0) -> int:
	if not instance:
		return 0
	var total := 0
	for entry in instance.history:
		if entry.cue == cue and int(entry.time) >= since_msec:
			total += 1
	return total
