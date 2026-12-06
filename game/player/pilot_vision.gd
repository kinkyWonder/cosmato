extends CanvasLayer

# Local view effects that depend on the pilot's body: dimming from blood loss
# and the slow eyelid closing after a critical head injury.

const VisionShader := preload("res://game/player/pilot_vision.gdshader")
const CRITICAL_HOLD := 2.0
# Two slow blinks, then the lids close and the screen goes fully dark.
const LID_KEYS := [
	Vector2(0.0, 0.0), Vector2(2.0, 0.0), Vector2(2.65, 0.72), Vector2(3.15, 0.22),
	Vector2(3.9, 0.86), Vector2(4.4, 0.38), Vector2(5.2, 1.0),
]
const BLACK_START := 4.9
const BLACK_END := 5.3

var overlay := ColorRect.new()
var material := ShaderMaterial.new()
var darkness := 0.0
var lids := 0.0
var black := 0.0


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
	return smoothstep(BLACK_START, BLACK_END, age)


func present(dim: float, critical_age: float) -> void:
	darkness = clampf(dim, 0.0, 1.0)
	lids = lids_at(critical_age) if critical_age >= 0.0 else 0.0
	black = black_at(critical_age) if critical_age >= 0.0 else 0.0
	_apply()


func _apply() -> void:
	material.set_shader_parameter("darkness", darkness)
	material.set_shader_parameter("lids", lids)
	material.set_shader_parameter("black", black)
	overlay.visible = darkness > 0.002 or lids > 0.002 or black > 0.002
