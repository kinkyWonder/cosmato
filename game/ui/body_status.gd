extends Control

# Top-left body panel: a back-view silhouette of the pilot with every part
# coloured by its state, and the blood level below. The compact view is
# always on; the expanded view adds a line of text per affected part.

const Limbs := preload("res://game/player/pilot_limbs.gd")
const Damage := preload("res://game/player/pilot_damage.gd")
const BASE := Vector2(100, 182)
const COMPACT_SCALE := 0.52
const EXPANDED_SCALE := 0.95
const LIST_WIDTH := 236.0
const BAR_HEIGHT := 6.0
const PAD := 8.0
const HEALTHY := Color(1, 1, 1, 0.34)
const BRUISED := Color("#e9d36a")
const SEVERE := Color("#f0913c")
const BLEEDING := Color("#e2404c")
const LOST := Color(0.08, 0.08, 0.09, 0.55)
const LOST_EDGE := Color(1, 1, 1, 0.30)
const CRITICAL := Color("#ff2a3a")
const PART_NAMES := ["Таз", "Корпус", "Голова",
	"Левое плечо", "Левое предплечье", "Левая кисть",
	"Правое плечо", "Правое предплечье", "Правая кисть",
	"Левое бедро", "Левая голень", "Левая стопа",
	"Правое бедро", "Правая голень", "Правая стопа"]
# Back view, so the pilot's left is on the left. Rect2 per part in BASE units;
# the head is a circle given by its bounding box.
const SHAPES := [
	Rect2(36, 82, 28, 15), Rect2(33, 31, 34, 52), Rect2(37, 3, 26, 26),
	Rect2(20, 33, 12, 29), Rect2(18, 62, 11, 26), Rect2(16, 88, 12, 11),
	Rect2(68, 33, 12, 29), Rect2(71, 62, 11, 26), Rect2(72, 88, 12, 11),
	Rect2(37, 97, 12, 36), Rect2(38, 133, 10, 33), Rect2(35, 166, 14, 9),
	Rect2(51, 97, 12, 36), Rect2(52, 133, 10, 33), Rect2(51, 166, 14, 9),
]

const LIMB_NAMES := ["Левая рука", "Правая рука", "Левая нога", "Правая нога"]
const TOUCH_REPORT_HEIGHT := 122.0

var expanded := false
var touch_summary := false
# Touch screens use a tighter expanded panel so it stays clear of the buttons.
var expanded_scale := EXPANDED_SCALE
var list_width := LIST_WIDTH
var mask := 0
var severity := PackedFloat32Array()
var wounds := PackedInt32Array()
var open_wounds := PackedInt32Array()
var sealed_stump_mask := 0
var blood := 1.0
var bleed_rate := 0.0
var critical := false
var font: Font
var pulse := 0.0
var report_scroll: ScrollContainer
var report_label: Label


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	font = get_theme_default_font()
	wounds.resize(Limbs.PART_COUNT)
	open_wounds.resize(Limbs.PART_COUNT)
	report_scroll = ScrollContainer.new()
	report_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(report_scroll)
	report_label = Label.new()
	report_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	report_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	report_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	report_label.add_theme_font_size_override("font_size", 13)
	report_label.add_theme_constant_override("line_spacing", 4)
	report_scroll.add_child(report_label)
	_update_report()
	_fit()


func _process(delta: float) -> void:
	if critical or bleed_rate > 0.0:
		pulse = fmod(pulse + delta, 1.0)
		queue_redraw()


func set_expanded(value: bool) -> void:
	expanded = value
	_fit()
	queue_redraw()


func set_touch_summary() -> void:
	touch_summary = true
	report_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	report_scroll.mouse_filter = Control.MOUSE_FILTER_IGNORE
	report_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	report_label.add_theme_constant_override("line_spacing", 1)
	_update_report()
	_fit()


func _fit() -> void:
	var scale_value := expanded_scale if expanded else COMPACT_SCALE
	var figure := BASE * scale_value
	var width := figure.x + PAD * 2.0 + (list_width if expanded else 0.0)
	var height := figure.y + PAD * 3.0 + BAR_HEIGHT + (14.0 if expanded else 0.0)
	if expanded and touch_summary:
		height = maxf(height, TOUCH_REPORT_HEIGHT + 2.0 * PAD)
	custom_minimum_size = Vector2(width, height)
	size = custom_minimum_size
	report_scroll.visible = expanded
	report_scroll.position = Vector2(PAD * 2.0 + figure.x, PAD)
	report_scroll.size = Vector2(list_width - PAD, height - PAD * 2.0)


# Reads the pilot's replicated state: limb mask, wounds, damage and blood.
func present(pilot) -> void:
	if pilot == null:
		return
	var next_wounds := PackedInt32Array()
	var next_open := PackedInt32Array()
	next_wounds.resize(Limbs.PART_COUNT)
	next_open.resize(Limbs.PART_COUNT)
	for id: int in pilot.punctures.entries:
		var part := int(pilot.punctures.entries[id].part)
		if part >= 0 and part < Limbs.PART_COUNT:
			next_wounds[part] += 1
			if pilot.punctures.is_bleeding(id):
				next_open[part] += 1
	var next_blood: float = Damage.blood_level(pilot.blood_loss)
	var next_rate: float = pilot.active_bleed_rate()
	var report_changed: bool = pilot.limb_mask != mask or next_wounds != wounds or next_open != open_wounds \
		or pilot.part_severity != severity or pilot.critical != critical or sealed_stump_mask != pilot.sealed_stump_mask
	if not report_changed and is_equal_approx(next_blood, blood) and is_equal_approx(next_rate, bleed_rate):
		return
	mask = pilot.limb_mask
	wounds = next_wounds
	open_wounds = next_open
	sealed_stump_mask = pilot.sealed_stump_mask
	severity = pilot.part_severity.duplicate()
	blood = next_blood
	bleed_rate = next_rate
	critical = pilot.critical
	if report_changed:
		_update_report()
	queue_redraw()


func _update_report() -> void:
	report_label.text = "\n".join(compact_report() if touch_summary else report())


func scroll_report(event: InputEvent) -> bool:
	if touch_summary or not expanded or not event is InputEventKey or not event.pressed:
		return false
	var direction := 0
	if event.physical_keycode == KEY_PAGEDOWN or event.keycode == KEY_PAGEDOWN:
		direction = 1
	elif event.physical_keycode == KEY_PAGEUP or event.keycode == KEY_PAGEUP:
		direction = -1
	if direction == 0:
		return false
	report_scroll.scroll_vertical += direction * roundi(report_scroll.size.y * 0.85)
	return true


func part_severity(part: int) -> float:
	return severity[part] if part < severity.size() else 0.0


# The last remaining segment of a limb that lost its distal part bleeds at its end.
func is_stump(part: int) -> bool:
	var limb := Damage.limb_of(part)
	if limb < 0:
		return false
	var state := Limbs.loss(mask, limb)
	return state != Limbs.Loss.INTACT and part == Limbs.cut_part(limb, state) - 1


func part_state(part: int) -> String:
	if not Limbs.has_part(mask, part):
		return "lost"
	if part == Limbs.Part.HEAD and critical:
		return "critical"
	if open_wounds[part] > 0:
		return "bleeding"
	var value := part_severity(part)
	if value >= 0.6:
		return "severe"
	if value >= 0.12:
		return "bruised"
	return "ok"


func part_color(part: int) -> Color:
	match part_state(part):
		"lost":
			return LOST
		"critical":
			return CRITICAL.lerp(Color.WHITE, 0.35 * (0.5 + 0.5 * sin(pulse * TAU)))
		"bleeding":
			return BLEEDING
		"severe":
			return SEVERE
		"bruised":
			return BRUISED
	return HEALTHY


# The phone shows each limb as one row. The silhouette still identifies
# the precise segment, and marks wounds separately from missing parts.
func compact_report() -> PackedStringArray:
	var lines := PackedStringArray()
	for part in [Limbs.Part.HEAD, Limbs.Part.TORSO, Limbs.Part.PELVIS]:
		var status := _short_status(part)
		if not status.is_empty():
			lines.append("%s: %s" % [PART_NAMES[part], status])
	for limb in range(Limbs.COUNT):
		var loss := Limbs.loss(mask, limb)
		var status := ""
		if loss != Limbs.Loss.INTACT:
			if loss == Limbs.Loss.WHOLE:
				status = "отсутствует"
			else:
				var tip := ["нет кисти", "нет кисти", "нет стопы", "нет стопы"]
				var lower := ["нет предплечья", "нет предплечья", "нет голени", "нет голени"]
				status = tip[limb] if loss == Limbs.Loss.TIP else lower[limb]
			if loss != Limbs.loss(sealed_stump_mask, limb):
				status += " • кровь"
		else:
			var first := Limbs.cut_part(limb, Limbs.Loss.WHOLE)
			var rank := 0
			for part in range(first, first + 3):
				var candidate := _short_status(part)
				var priority := ["", "ушиб", "травма", "перевязано", "ранение"].find(candidate)
				if priority > rank:
					rank = priority
					status = candidate
		if not status.is_empty():
			lines.append("%s: %s" % [LIMB_NAMES[limb], status])
	if lines.is_empty():
		lines.append("Без повреждений")
	return lines


func _short_status(part: int) -> String:
	if part == Limbs.Part.HEAD and critical:
		return "критическое ранение"
	if open_wounds[part] > 0:
		return "ранение"
	if wounds[part] > 0:
		return "перевязано"
	if part_severity(part) >= 0.6:
		return "травма"
	if part_severity(part) >= 0.12:
		return "ушиб"
	return ""


# One readable line per affected part, for the expanded view and tests.
func report() -> PackedStringArray:
	var lines := PackedStringArray()
	if critical:
		lines.append("Критическое ранение головы")
	for limb in range(Limbs.COUNT):
		var state := Limbs.loss(mask, limb)
		if state != Limbs.Loss.INTACT:
			var first := Limbs.cut_part(limb, state)
			var status := "перевязано" if state == Limbs.loss(sealed_stump_mask, limb) else "кровотечение"
			lines.append("%s: потеря%s, %s" % [PART_NAMES[first], "" if state == Limbs.Loss.TIP else " и ниже", status])
	for part in range(Limbs.PART_COUNT):
		if not Limbs.has_part(mask, part):
			continue
		var details := PackedStringArray()
		if wounds[part] > 0:
			var status := "кровотечение" if open_wounds[part] > 0 else "перевязано"
			details.append("ранение ×%d, %s" % [wounds[part], status] if wounds[part] > 1 else "ранение, " + status)
		var value := part_severity(part)
		if value >= 0.6:
			details.append("тяжёлое повреждение")
		elif value >= 0.12:
			details.append("ушиб")
		if not details.is_empty():
			lines.append("%s: %s" % [PART_NAMES[part], ", ".join(details)])
	if lines.is_empty():
		lines.append("Без повреждений")
	return lines


func _draw() -> void:
	var scale_value := expanded_scale if expanded else COMPACT_SCALE
	var figure := BASE * scale_value
	var back := Rect2(Vector2.ZERO, size)
	draw_rect(back, Color(0.07, 0.08, 0.09, 0.42 if expanded else 0.28), true)
	var origin := Vector2(PAD, PAD)
	for part in range(Limbs.PART_COUNT):
		var shape: Rect2 = SHAPES[part]
		var rect := Rect2(origin + shape.position * scale_value, shape.size * scale_value)
		var color := part_color(part)
		if part == Limbs.Part.HEAD:
			var radius := rect.size.x * 0.5
			draw_circle(rect.get_center(), radius, color)
			draw_arc(rect.get_center(), radius, 0, TAU, 24, Color(0, 0, 0, 0.45), 1.0, true)
		else:
			draw_rect(rect, color, true)
			draw_rect(rect, Color(0, 0, 0, 0.45) if Limbs.has_part(mask, part) else LOST_EDGE, false, 1.0)
		if Limbs.has_part(mask, part) and is_stump(part):
			var joint := Vector2(rect.get_center().x, rect.end.y)
			var limb := Damage.limb_of(part)
			var treated := Limbs.loss(mask, limb) == Limbs.loss(sealed_stump_mask, limb)
			draw_circle(joint, maxf(2.0, 3.2 * scale_value), Color("#e6ebe7") if treated else BLEEDING)
		if wounds[part] > 0:
			draw_circle(rect.get_center(), maxf(1.6, 2.6 * scale_value), Color(1, 1, 1, 0.85))
	# Blood level bar.
	var bar := Rect2(PAD, PAD * 2.0 + figure.y, figure.x, BAR_HEIGHT)
	draw_rect(bar, Color(1, 1, 1, 0.16), true)
	var fill := Rect2(bar.position, Vector2(bar.size.x * blood, bar.size.y))
	var tone := BLEEDING.lerp(Color("#f3f5f4"), smoothstep(0.35, 0.95, blood))
	if bleed_rate > 0.0:
		tone = tone.lerp(Color.WHITE, 0.25 * (0.5 + 0.5 * sin(pulse * TAU)))
	draw_rect(fill, tone, true)
	draw_rect(bar, Color(1, 1, 1, 0.35), false, 1.0)
	if not expanded:
		return
	draw_string(font, Vector2(PAD, bar.end.y + 13.0), "Кровь %d%%" % roundi(blood * 100.0), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.8))
