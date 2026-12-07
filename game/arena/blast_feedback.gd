extends CanvasLayer

const RoomSound := preload("res://game/audio/room_sound.gd")
const Vision := preload("res://game/arena/concussion.gdshader")
const BASE_VISION_SECONDS := 4.0
# A strong concussion distorts the view harder and up to this long.
const MAX_VISION_SECONDS := 9.5
const WHITE_SECONDS := 0.66

var displacement := Vector3.ZERO
var rotation_kick := Vector3.ZERO
var impairment := 0.0
var whiteout := 0.0

var overlay := ColorRect.new()
var material := ShaderMaterial.new()
var pulses: Array[Dictionary] = []
var reflections: Array[Dictionary] = []


func _ready() -> void:
	layer = 0
	material.shader = Vision
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.material = material
	add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.hide()


func begin(strength: float, echo: Dictionary) -> void:
	if strength <= 0.0:
		return
	var duration := vision_seconds(strength)
	pulses.append({"age": 0.0, "power": intensity(strength), "duration": duration,
		"shake": lerpf(0.18, 0.29, strength), "direct": true})
	if not echo.is_empty():
		reflections.append({"delay": echo.delay, "point": echo.point, "power": strength * echo.gain})
	_update_visuals()


func begin_head_impact() -> void:
	# Restart the local head-wound indication rather than stacking effects
	# across rapid hits. No bright flash; camera shake remains optional.
	for index in range(pulses.size() - 1, -1, -1):
		if bool(pulses[index].get("head_impact", false)):
			pulses.remove_at(index)
	pulses.append({"age": 0.0, "power": 0.56, "duration": 3.2,
		"shake": 0.17, "direct": false, "head_impact": true})
	_update_visuals()


static func vision_seconds(strength: float) -> float:
	var heavy := smoothstep(0.55, 1.0, strength)
	return lerpf(0.5, BASE_VISION_SECONDS, strength) + (MAX_VISION_SECONDS - BASE_VISION_SECONDS) * heavy


static func intensity(strength: float) -> float:
	return strength * (1.0 + 0.6 * smoothstep(0.6, 1.0, strength))


func advance(delta: float) -> void:
	if pulses.is_empty() and reflections.is_empty():
		return
	for index in range(reflections.size() - 1, -1, -1):
		var echo := reflections[index]
		echo.delay -= delta
		if echo.delay <= 0.0:
			reflections.remove_at(index)
			_play_reflection(echo)
	for index in range(pulses.size() - 1, -1, -1):
		var pulse := pulses[index]
		pulse.age += delta
		if pulse.age >= pulse.duration:
			pulses.remove_at(index)
	_update_visuals()


func clear() -> void:
	pulses.clear()
	reflections.clear()
	_update_visuals()


func _play_reflection(echo: Dictionary) -> void:
	var power := float(echo.power)
	pulses.append({"age": 0.0, "power": power * 0.45, "duration": 0.22 + power * 0.9,
		"shake": 0.18, "direct": false})
	RoomSound.play("blast_echo", echo.point, linear_to_db(maxf(0.001, power * 0.7)))


func _update_visuals() -> void:
	var loudest := 0.0
	var age_of_shake := 0.0
	impairment = 0.0
	whiteout = 0.0
	for pulse in pulses:
		var age: float = pulse.age
		var power: float = pulse.power
		var remaining := 1.0 - clampf(age / float(pulse.shake), 0.0, 1.0)
		var shake := power * remaining * remaining * remaining
		if shake > loudest:
			loudest = shake
			age_of_shake = age
		impairment = maxf(impairment, power * (1.0 - smoothstep(0.08, pulse.duration, age)) * (1.0 if pulse.direct else 0.8))
		if pulse.direct:
			whiteout = minf(0.3, maxf(whiteout, power * 0.24 * (1.0 - smoothstep(0.01, WHITE_SECONDS, age))))
	displacement = Vector3(sin(age_of_shake * 56.0) * 0.09, cos(age_of_shake * 45.0) * 0.10, 0.0) * loudest
	rotation_kick = Vector3(cos(age_of_shake * 48.0) * 0.074,
		sin(age_of_shake * 39.0) * 0.037, sin(age_of_shake * 52.0) * 0.087) * loudest
	material.set_shader_parameter("impairment", impairment)
	material.set_shader_parameter("whiteout", whiteout)
	overlay.visible = impairment > 0.001 or whiteout > 0.001
