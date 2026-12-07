extends Control

# On-screen controls for phones, tablets and touch screens: a floating
# joystick on the left, look drag on the right and round buttons for every
# gameplay action. Buttons press the same input actions as the keyboard, so
# the player, inventory and session code do not know where input came from.
# Every finger is tracked by its touch index, so moving, looking and pressing
# buttons work at the same time.

signal look_dragged(turn: Vector2)
signal chat_close_requested
signal interaction_changed(held: bool)
signal drag_changed(held: bool)
signal teammate_heal_requested

var teammate_heal_allowed := false:
	set(value):
		teammate_heal_allowed = value
		queue_redraw()

const Layout := preload("res://game/mobile/touch_layout.gd")
const Controls := preload("res://game/ui/room_controls.gd")
const Catalog := preload("res://game/items/item_catalog.gd")
const TEXT := Color("#edeff0")
const INK := Color("#1b1e20")
const ACCENT := Color("#a7bdb7")
const DEFAULT_OPACITY := 0.6
const DEFAULT_SCALE := 1.0
const MIN_SCALE := 0.7
const MAX_SCALE := 1.5
const MARGIN := 14.0
const STICK_RADIUS := 70.0
const STICK_DEADZONE := 0.12
const TOP_ROW := 88.0
const ICON_DIR := "res://assets/ui/touch_icons/"

enum Mode { HOLD, TOGGLE, TAP }
enum Corner { BOTTOM_RIGHT, BOTTOM_LEFT, TOP_RIGHT }

# Offsets are measured from a corner of the safe area at button scale 1.
const BUTTONS := [
	{"id": "fire", "icon": "fire", "action": "inventory_throw", "text": "Огонь", "mode": Mode.HOLD,
		"corner": Corner.BOTTOM_RIGHT, "at": Vector2(-220, -221), "radius": 54.0},
	{"id": "aim", "icon": "aim", "action": "weapon_aim", "text": "Прицел", "mode": Mode.TOGGLE,
		"corner": Corner.BOTTOM_RIGHT, "at": Vector2(-104, -262), "radius": 38.0},
	{"id": "interact", "icon": "interact", "text": "Взаимодействие", "mode": Mode.HOLD,
		"corner": Corner.BOTTOM_RIGHT, "at": Vector2(-104, -128), "radius": 41.0},
	{"id": "drag", "icon": "drag", "text": "Тащить", "mode": Mode.HOLD,
		"corner": Corner.BOTTOM_RIGHT, "at": Vector2(-327, -257), "radius": 39.0},
	{"id": "quick_throw", "icon": "throw", "action": "quick_throw", "text": "Динамит", "mode": Mode.HOLD,
		"corner": Corner.BOTTOM_RIGHT, "at": Vector2(-103, -360), "radius": 28.0},
	{"id": "jump", "icon": "jump", "action": "jump", "text": "Прыжок", "mode": Mode.HOLD,
		"corner": Corner.BOTTOM_RIGHT, "at": Vector2(-228, -82), "radius": 40.0},
	{"id": "crouch", "icon": "crouch", "action": "crouch", "text": "Присесть", "mode": Mode.TOGGLE,
		"corner": Corner.BOTTOM_RIGHT, "at": Vector2(-344, -62), "radius": 32.0},
	{"id": "drop", "icon": "drop", "action": "inventory_drop", "text": "Сбросить", "mode": Mode.HOLD,
		"corner": Corner.BOTTOM_RIGHT, "at": Vector2(-212, -336), "radius": 28.0},
	{"id": "sprint", "icon": "sprint", "action": "sprint", "text": "Бег", "mode": Mode.TOGGLE,
		"corner": Corner.BOTTOM_LEFT, "at": Vector2(174, -292), "radius": 32.0},
	{"id": "pause", "icon": "pause", "action": "game_pause", "text": "II", "mode": Mode.TAP,
		"corner": Corner.TOP_RIGHT, "at": Vector2(-38, 38), "radius": 26.0},
	{"id": "chat", "icon": "chat", "action": "chat_open", "text": "Чат", "mode": Mode.TAP,
		"corner": Corner.TOP_RIGHT, "at": Vector2(-104, 38), "radius": 26.0},
	{"id": "view", "icon": "view", "action": "camera_toggle", "text": "Вид", "mode": Mode.TAP,
		"corner": Corner.TOP_RIGHT, "at": Vector2(-170, 38), "radius": 26.0},
]

var playing := false
var chat_mode := false
var drag_available := false
var opacity := DEFAULT_OPACITY
var button_scale := DEFAULT_SCALE
var layout_scale := DEFAULT_SCALE
var layout_overrides: Dictionary = {}
var stick_scale := 1.0
var hotbar: Control
var fire_text := "Огонь"
var fire_icon := "fire"
var icons: Dictionary[String, Texture2D] = {}
# The body panel in the top-left corner: a tap there opens or closes it.
var status_panel: Control
# Replaces the display safe area when set (headless layout checks).
var safe_override := Rect2()

var centers: Dictionary[String, Vector2] = {}
var radii: Dictionary[String, float] = {}
var latched: Dictionary[String, bool] = {}
var finger_buttons: Dictionary[int, String] = {}
var stick_finger := -1
var stick_home := Vector2.ZERO
var stick_center := Vector2.ZERO
var stick_knob := Vector2.ZERO
var look_finger := -1


func _ready() -> void:
	for name in ["fire", "throw", "action", "aim", "interact", "jump", "crouch", "drop", "sprint", "pause", "chat", "close", "view", "drag", "medkit"]:
		var texture := load(ICON_DIR + name + ".svg") as Texture2D
		if texture:
			icons[name] = texture
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(layout)
	layout()


func configure(scale_value: float, opacity_value: float) -> void:
	button_scale = clampf(scale_value, MIN_SCALE, MAX_SCALE)
	opacity = clampf(opacity_value, 0.15, 1.0)
	layout()


# Gameplay buttons work only while playing; in chat only the chat button
# (to close it) and the pause button stay active.
func set_state(is_playing: bool, is_chat: bool) -> void:
	if playing == is_playing and chat_mode == is_chat:
		return
	playing = is_playing
	chat_mode = is_chat
	if not playing:
		drag_available = false
	release_all()
	queue_redraw()


func set_drag_available(available: bool) -> void:
	if drag_available == available:
		return
	drag_available = available
	queue_redraw()


func set_item(kind: int) -> void:
	if kind == Catalog.Kind.MEDKIT and latched.has("aim"):
		latched.erase("aim")
		Controls.touch_action("weapon_aim", false)
	fire_text = "Перевязка" if kind == Catalog.Kind.MEDKIT else "Огонь"
	fire_icon = "medkit" if kind == Catalog.Kind.MEDKIT else "fire"
	queue_redraw()


func release_all() -> void:
	if finger_buttons.values().has("interact"):
		interaction_changed.emit(false)
	if finger_buttons.values().has("drag"):
		drag_changed.emit(false)
	finger_buttons.clear()
	latched.clear()
	stick_finger = -1
	look_finger = -1
	stick_center = stick_home
	stick_knob = Vector2.ZERO
	Controls.release_touch()
	queue_redraw()


# The part of the screen free of notches, rounded corners and system bars,
# in this control's coordinates.
func safe_rect() -> Rect2:
	var full := Rect2(Vector2.ZERO, size if size.x > 0.0 else get_viewport_rect().size)
	if safe_override.has_area():
		return safe_override.intersection(full)
	if DisplayServer.get_name() == "headless":
		return full
	var window := Vector2(DisplayServer.window_get_size())
	var area := Rect2(DisplayServer.get_display_safe_area())
	if window.x <= 0.0 or window.y <= 0.0 or area.size.x <= 0.0 or area.size.y <= 0.0:
		return full
	var ratio := full.size / window
	var origin := Vector2(DisplayServer.window_get_position())
	var safe := Rect2((area.position - origin) * ratio, area.size * ratio).intersection(full)
	if safe.size.x < full.size.x * 0.5 or safe.size.y < full.size.y * 0.5:
		return full
	return safe


func set_layout_overrides(value: Dictionary) -> void:
	layout_overrides = Layout.sanitize(value)
	layout()


func layout() -> void:
	var safe := safe_rect().grow(-MARGIN)
	# Scale the bottom clusters together on narrow/square views. The user
	# preference remains intact when returning to a wider viewport.
	layout_scale = minf(button_scale, minf(safe.size.x / 590.0, safe.size.y / 440.0))
	for button: Dictionary in BUTTONS:
		var corner := safe.end
		match int(button.corner):
			Corner.BOTTOM_LEFT: corner = Vector2(safe.position.x, safe.end.y)
			Corner.TOP_RIGHT: corner = Vector2(safe.end.x, safe.position.y)
		var offset: Vector2 = button.at
		# Top-row buttons keep their size; only the gameplay buttons scale.
		var grow := 1.0 if int(button.corner) == Corner.TOP_RIGHT else layout_scale
		var update: Dictionary = layout_overrides.get(button.id, {})
		var diameter := Vector2.ONE * float(button.radius) * grow * 2.0
		var factor := Layout.factor(update, diameter * 1.12, safe)
		centers[button.id] = Layout.center(update, corner + offset * grow, diameter * factor * 1.12, safe)
		radii[button.id] = diameter.x * factor * 0.5
	var stick: Dictionary = layout_overrides.get("stick", {})
	var stick_default := Vector2(safe.position.x + 130.0 * layout_scale, safe.end.y - 130.0 * layout_scale)
	stick_scale = Layout.factor(stick, Vector2.ONE * 2.0 * STICK_RADIUS * layout_scale, safe)
	stick_home = Layout.center(stick, stick_default, Vector2.ONE * 2.0 * stick_radius(), safe)
	if stick_finger < 0:
		stick_center = stick_home
	queue_redraw()


# The free horizontal span along the bottom edge, between the joystick and
# the button cluster, for a strip of the given height.
func bottom_gap(band: float) -> Vector2:
	var safe := safe_rect()
	var top := safe.end.y - band
	var left := stick_home.x + stick_radius()
	var right := safe.end.x
	for button: Dictionary in BUTTONS:
		var id: String = button.id
		var center := centers[id]
		var radius := radii[id] * 1.12
		if center.y + radius < top:
			continue
		if center.x < safe.get_center().x:
			left = maxf(left, center.x + radius)
		else:
			right = minf(right, center.x - radius)
	return Vector2(left, right)


# Height of the top button row below the top of the safe area.
func top_row_bottom() -> float:
	return safe_rect().position.y + MARGIN + TOP_ROW


func stick_radius() -> float:
	return STICK_RADIUS * layout_scale * stick_scale


func button_at(point: Vector2) -> String:
	var best := ""
	var best_distance := INF
	for id: String in centers:
		if not _button_enabled(id):
			continue
		var distance := point.distance_to(centers[id])
		if distance <= radii[id] * 1.12 and distance < best_distance:
			best = id
			best_distance = distance
	return best


func slot_at(point: Vector2) -> int:
	if not hotbar or not hotbar.is_visible_in_tree():
		return -1
	var local_origin := get_global_transform() * point
	var count := hotbar.get_child_count()
	for index in range(count):
		var slot := hotbar.get_child(index) as Control
		var rect := Rect2(Vector2.ZERO, slot.size).grow(6.0)
		if rect.has_point(slot.get_global_transform().affine_inverse() * local_origin):
			return index
	return -1


func _status_rect() -> Rect2:
	var origin := get_global_transform().affine_inverse() * status_panel.global_position
	return Rect2(origin, status_panel.get_global_rect().size).grow(8.0)


func icon_name(id: String) -> String:
	if id == "fire":
		return fire_icon
	if id == "aim" and fire_icon == "medkit":
		return ""
	if id == "chat" and chat_mode:
		return "close"
	return str(_button(id).get("icon", ""))


func _button_enabled(id: String) -> bool:
	if chat_mode:
		return id == "chat"
	if id == "aim" and fire_icon == "medkit":
		return playing and teammate_heal_allowed
	if id == "drag":
		return playing and (drag_available or finger_buttons.values().has("drag"))
	return playing


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventScreenTouch:
		var point: Vector2 = get_global_transform().affine_inverse() * event.position
		if event.pressed:
			if _touch_began(event.index, point):
				get_viewport().set_input_as_handled()
		elif _touch_ended(event.index):
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var point: Vector2 = get_global_transform().affine_inverse() * event.position
		if _touch_moved(event.index, point, event.relative):
			get_viewport().set_input_as_handled()


func _touch_began(index: int, point: Vector2) -> bool:
	var id := button_at(point)
	if not id.is_empty():
		_press_button(index, id)
		return true
	if not playing:
		return false
	if status_panel and status_panel.is_visible_in_tree() and _status_rect().has_point(point):
		Controls.touch_action("body_status", true)
		Controls.touch_action("body_status", false)
		return true
	var slot := slot_at(point)
	if slot >= 0:
		var action := "inventory_slot_%d" % (slot + 1)
		Controls.touch_action(action, true)
		Controls.touch_action(action, false)
		return true
	var safe := safe_rect()
	var fixed := Dictionary(layout_overrides.get("stick", {})).has("at")
	var radius := stick_radius()
	var stick_hit := point.distance_to(stick_home) <= radius * 1.18 if fixed \
		else point.x < safe.position.x + safe.size.x * 0.42 and point.y > top_row_bottom()
	if stick_finger < 0 and stick_hit:
		stick_finger = index
		if fixed:
			stick_center = stick_home
		else:
			# Keep the ordinary floating joystick when the user has not moved it.
			var right_edge := safe.position.x + safe.size.x * 0.42
			var sprint_bottom: float = centers["sprint"].y + radii["sprint"] * 1.12 if not layout_overrides.has("sprint") else top_row_bottom()
			stick_center = Vector2(clampf(point.x, safe.position.x + radius, maxf(safe.position.x + radius, right_edge - radius)),
				clampf(point.y, minf(safe.end.y - radius, maxf(top_row_bottom(), sprint_bottom) + radius), safe.end.y - radius))
		_move_stick(point)
		return true
	if look_finger < 0:
		look_finger = index
		return true
	return false


func _touch_moved(index: int, point: Vector2, relative: Vector2) -> bool:
	if index == stick_finger:
		_move_stick(point)
		return true
	if index == look_finger:
		var height := maxf(1.0, size.y)
		look_dragged.emit(relative / height)
		return true
	return finger_buttons.has(index)


func _touch_ended(index: int) -> bool:
	if index == stick_finger:
		stick_finger = -1
		stick_center = stick_home
		stick_knob = Vector2.ZERO
		Controls.touch_move = Vector2.ZERO
		# Running stops with the thumb, as when the run key is let go.
		if latched.get("sprint", false):
			latched.erase("sprint")
			Controls.touch_action("sprint", false)
		queue_redraw()
		return true
	if index == look_finger:
		look_finger = -1
		return true
	if finger_buttons.has(index):
		var id: String = finger_buttons[index]
		finger_buttons.erase(index)
		var button := _button(id)
		if int(button.mode) == Mode.HOLD and not finger_buttons.values().has(id):
			if id == "interact":
				interaction_changed.emit(false)
			elif id == "drag":
				drag_changed.emit(false)
			else:
				Controls.touch_action(button.action, false)
		queue_redraw()
		return true
	return false


func consume_crouch_toggle() -> void:
	if latched.erase("crouch"):
		Controls.touch_action("crouch", false)
		queue_redraw()


func _press_button(index: int, id: String) -> void:
	if id == "aim" and fire_icon == "medkit":
		finger_buttons[index] = id
		teammate_heal_requested.emit()
		queue_redraw()
		return
	var button := _button(id)
	match int(button.mode):
		Mode.HOLD:
			var first := not finger_buttons.values().has(id)
			finger_buttons[index] = id
			if id == "interact":
				if first:
					interaction_changed.emit(true)
			elif id == "drag":
				if first:
					drag_changed.emit(true)
			else:
				Controls.touch_action(button.action, true)
		Mode.TOGGLE:
			finger_buttons[index] = id
			var on: bool = not latched.get(id, false)
			if on:
				latched[id] = true
			else:
				latched.erase(id)
			Controls.touch_action(button.action, on)
		Mode.TAP:
			finger_buttons[index] = id
			if id == "chat" and chat_mode:
				chat_close_requested.emit()
			else:
				Controls.touch_action(button.action, true)
				Controls.touch_action(button.action, false)
	queue_redraw()


func _move_stick(point: Vector2) -> void:
	var radius := stick_radius()
	stick_knob = (point - stick_center).limit_length(radius)
	var vector := stick_knob / radius
	Controls.touch_move = Vector2.ZERO if vector.length() < STICK_DEADZONE else vector
	queue_redraw()


func _button(id: String) -> Dictionary:
	for button: Dictionary in BUTTONS:
		if button.id == id:
			return button
	return {}


func is_lit(id: String) -> bool:
	return latched.get(id, false) or finger_buttons.values().has(id)


func _draw() -> void:
	if not playing and not chat_mode:
		return
	var font := ThemeDB.fallback_font
	if playing:
		var radius := stick_radius()
		draw_circle(stick_center, radius, Color(INK, opacity * 0.45))
		draw_arc(stick_center, radius, 0.0, TAU, 48, Color(TEXT, opacity * 0.7), 2.0, true)
		draw_circle(stick_center + stick_knob, radius * 0.42, Color(TEXT, opacity * 0.75))
	for button: Dictionary in BUTTONS:
		var id: String = button.id
		if not _button_enabled(id):
			continue
		var center := centers[id]
		var radius := radii[id]
		var lit := is_lit(id)
		draw_circle(center, radius, Color(ACCENT if lit else INK, opacity * (0.85 if lit else 0.5)))
		draw_arc(center, radius, 0.0, TAU, 40, Color(TEXT, opacity * 0.8), 2.0, true)
		var color := Color(INK if lit else TEXT, minf(1.0, opacity + 0.3))
		var icon: Texture2D = icons.get(icon_name(id))
		if icon:
			var side := radius * 1.08
			draw_texture_rect(icon, Rect2(center - Vector2(side, side) * 0.5, Vector2(side, side)), false, color)
			continue
		var text: String = fire_text if id == "fire" else (("Закрыть" if chat_mode else "Чат") if id == "chat" else button.text)
		if id == "aim" and fire_icon == "medkit":
			text = "Союзник"
		var font_size := int(clampf(radius * 0.36, 10.0, 18.0))
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size).x
		draw_string(font, center + Vector2(-width * 0.5, font_size * 0.35), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
