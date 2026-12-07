extends CanvasLayer

# Local view effects that depend on the pilot's body: dimming from blood loss
# and the slow eyelid closing after a critical head injury.

const VisionShader := preload("res://game/player/pilot_vision.gdshader")
const Damage := preload("res://game/player/pilot_damage.gd")
# Two uneven blinks follow the first two seconds on the floor.
const LID_KEYS := [
	Vector2(0.0, 0.0), Vector2(2.0, 0.0), Vector2(2.55, 0.61), Vector2(3.10, 0.14),
	Vector2(3.95, 0.89), Vector2(4.52, 0.40), Vector2(5.82, 1.0),
]
const BLACK_START := 4.65

var overlay := ColorRect.new()
var material := ShaderMaterial.new()
var darkness := 0.0
var lids := 0.0
var black := 0.0
var tint := 0.0


func _ready() -> void:
	layer = 0
	material.shader = VisionShader
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.material = material
	add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_apply()


static func lids_at(age: float) -> float:
	if age <= 0.0:
		return 0.0
	for index in range(1, LID_KEYS.size()):
		var a: Vector2 = LID_KEYS[index - 1]
		var b: Vector2 = LID_KEYS[index]
		if age <= b.x:
			var t := (age - a.x) / maxf(0.001, b.x - a.x)
			return lerpf(a.y, b.y, t * t * (3.0 - 2.0 * t))
	return 1.0


static func black_at(age: float) -> float:
	return smoothstep(BLACK_START, Damage.CRITICAL_BLACK_AT, age)


func present(dim: float, critical_age: float, ground_age: float) -> void:
	var fade := smoothstep(0.35, BLACK_START, ground_age) * 0.38
	darkness = clampf(maxf(fade, dim), 0.0, 1.0)
	lids = lids_at(ground_age)
	black = black_at(ground_age)
	tint = 0.22 * smoothstep(0.0, 0.16, critical_age) * (1.0 - 0.45 * smoothstep(0.28, 1.7, critical_age))
	_apply()


func _apply() -> void:
	material.set_shader_parameter("darkness", darkness)
	material.set_shader_parameter("lids", lids)
	material.set_shader_parameter("black", black)
	material.set_shader_parameter("tint", tint)
	overlay.visible = darkness > 0.002 or lids > 0.002 or black > 0.002 or tint > 0.002
