extends Control

const Relay := preload("res://game/arena/relay.gd")
const Rules := preload("res://game/arena/relay_rules.gd")
const Chrome := preload("res://game/ui/menu_chrome.gd")

var _background: StyleBoxFlat
var _text: Label
var _heading := Vector2.UP
var _progress := 0.0
var _accent := Relay.CYAN
var _arrow := false
var _font_size := 14


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_background = Chrome.style(Color("#101932eb"), Relay.CYAN, 10, 0)
	_text = Chrome.label("", 14)
	_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_text.clip_text = true
	_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	add_child(_text)
	hide()


func present(state: Rules, pilot: Node3D, seat: int, names: PackedStringArray, scoreboard: Control) -> void:
	if not state or not pilot:
		hide()
		return
	show()
	size = Vector2(scoreboard.size.x, 33.0)
	position = scoreboard.position + Vector2(0, scoreboard.size.y + 5.0)
	_progress = float(state.progress) / state.hold_ticks
	_accent = Relay.MAGENTA if state.contested else (Relay.ORANGE if state.owner >= 0 else Relay.CYAN)
	var letter := "ABCDEF".substr(state.slot, 1)
	var seconds := ceili(state.remaining * Rules.STEP_SECONDS)
	var caption := ""
	_arrow = state.winner < 0
	if state.winner >= 0:
		var result := names[state.winner] if state.winner < names.size() else ""
		if seat == state.winner:
			result = "Ты"
		if result.is_empty():
			result = "Пилот %d" % (state.winner + 1)
		caption = "Победа · %s · %d с" % [result, seconds]
		_accent = Relay.ORANGE
	else:
		var offset := state.center() - pilot.global_position
		var distance := roundi(offset.length())
		var camera := get_viewport().get_camera_3d()
		if camera and distance > 0:
			# Compass uses yaw, not pitch. Looking down or up should not reverse
			# the arrow when the pad is on another floor.
			var right := camera.global_basis.x
			right.y = 0.0
			right = right.normalized()
			var back := right.cross(Vector3.UP)
			_heading = Vector2(offset.dot(right), offset.dot(back)).normalized()
			if _heading.is_zero_approx():
				_heading = Vector2.UP
		else:
			_heading = Vector2.UP
		var verb := ("До 7" if state.duel else "Реле") if size.x > 228 else ""
		if state.waiting:
			caption = "Дуэль · ждём второго" if state.duel else "Реле · ждём игроков"
		else:
			if state.contested:
				verb = "Спор"
			elif state.owner == seat:
				verb = "Твоё ×2" if state.bonus == seat else "Твоё"
			elif state.bonus == seat:
				verb = "Шанс ×2" if state.duel else "Заряд ×2"
			elif state.owner >= 0:
				verb = "Занято"
			var level := " ↑" if offset.y > 1.4 else (" ↓" if offset.y < -1.4 else "")
			caption = "%s %s%s · %d м · %d с" % [verb, letter, level, distance, seconds]
	_background.border_color = _accent.darkened(0.35)
	_text.text = caption
	_text.position = Vector2(27.0 if _arrow else 7.0, 0.0)
	_text.size = size - Vector2(_text.position.x + 7.0, 4.0)
	var target_size := 12 if size.x < 212 else 14
	if _font_size != target_size:
		_font_size = target_size
		_text.add_theme_font_size_override("font_size", _font_size)
	queue_redraw()


func _draw() -> void:
	draw_style_box(_background, Rect2(Vector2.ZERO, size))
	if _arrow:
		var center := Vector2(16.5, 15.0)
		var side := _heading.orthogonal() * 6.0
		draw_colored_polygon(PackedVector2Array([center + _heading * 9.0,
			center - _heading * 6.0 + side, center - _heading * 3.0, center - _heading * 6.0 - side]), _accent)
	if _progress > 0.0:
		var start := Vector2(12.0, size.y - 3.5)
		draw_line(start, start + Vector2.RIGHT * (size.x - 24.0) * _progress, _accent, 3.0, true)
