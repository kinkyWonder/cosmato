extends RefCounted

const ACTIONS := {
	"move_forward": "Вперёд",
	"move_back": "Назад",
	"move_left": "Влево",
	"move_right": "Вправо",
	"sprint": "Бег",
	"jump": "Прыжок",
	"crouch": "Присесть",
	"inventory_slot_1": "Слот 1",
	"inventory_slot_2": "Слот 2",
	"inventory_slot_3": "Слот 3",
	"inventory_previous": "Предыдущий слот",
	"inventory_next": "Следующий слот",
	"inventory_pickup": "Подобрать предмет",
	"inventory_drop": "Сбросить предмет",
	"inventory_throw": "Действие с предметом",
	"weapon_aim": "Прицелиться",
	"weapon_reload": "Перезарядить",
	"camera_toggle": "Вид от 3-го лица",
	"body_status": "Состояние тела",
	"chat_open": "Открыть чат",
	"game_pause": "Пауза",
}

# Godot reports wheel motion as a button event. Give held actions a brief
# lifetime so a wheel binding can move, crouch or aim without sticking.
const WHEEL_HOLD_MS := 180
static var wheel_until: Dictionary[int, int] = {}
# Touch controls feed the same actions: buttons hold actions here and the
# virtual joystick sets a movement vector. Both stay empty on desktop.
static var touch_held: Dictionary[String, bool] = {}
static var touch_move := Vector2.ZERO
static var touch_active := false

var defaults: Dictionary[String, Array] = {}


func load_bindings(config: ConfigFile) -> void:
	var saved: Dictionary[String, int] = {}
	for action: String in ACTIONS:
		defaults[action] = InputMap.action_get_events(action)
		var code: Variant = config.get_value("bindings", action, 0)
		if code is int and _binding_event(code) != null:
			saved[action] = code
			InputMap.action_erase_events(action)
	for action: String in saved:
		if not conflict(action, saved[action]).is_empty():
			for key: String in defaults:
				InputMap.action_erase_events(key)
				for event: InputEvent in defaults[key]:
					InputMap.action_add_event(key, event)
			return
		assign(action, saved[action])


func restore_defaults(config: ConfigFile) -> void:
	for action: String in ACTIONS:
		Input.action_release(action)
		InputMap.action_erase_events(action)
		for event: InputEvent in defaults[action]:
			InputMap.action_add_event(action, event)
	if config.has_section("bindings"):
		config.erase_section("bindings")


static func event_code(event: InputEvent) -> int:
	if event is InputEventKey:
		return event.physical_keycode
	if event is InputEventMouseButton:
		return -event.button_index
	return 0


static func conflict(action: String, code: int) -> String:
	if _binding_event(code) == null:
		return "Недопустимая клавиша или кнопка"
	for other: String in ACTIONS:
		if other == action:
			continue
		for event: InputEvent in InputMap.action_get_events(other):
			if event_code(event) == code:
				return "Уже назначено: %s" % ACTIONS[other]
	return ""


static func assign(action: String, code: int) -> void:
	Input.action_release(action)
	InputMap.action_erase_events(action)
	InputMap.action_add_event(action, _binding_event(code))


static func binding_text(action: String) -> String:
	var names := PackedStringArray()
	for event: InputEvent in InputMap.action_get_events(action):
		var code := event_code(event)
		if code > 0:
			var label := code
			if DisplayServer.get_name() != "headless":
				var mapped := DisplayServer.keyboard_get_keycode_from_physical(code)
				if mapped != KEY_NONE:
					label = mapped
			names.append(OS.get_keycode_string(label))
		else:
			match -code:
				MOUSE_BUTTON_LEFT: names.append("ЛКМ")
				MOUSE_BUTTON_RIGHT: names.append("ПКМ")
				MOUSE_BUTTON_MIDDLE: names.append("СКМ")
				MOUSE_BUTTON_WHEEL_UP: names.append("Колесо ↑")
				MOUSE_BUTTON_WHEEL_DOWN: names.append("Колесо ↓")
				MOUSE_BUTTON_WHEEL_LEFT: names.append("Колесо ←")
				MOUSE_BUTTON_WHEEL_RIGHT: names.append("Колесо →")
				_: names.append("Мышь %d" % -code)
	return " / ".join(names)


static func track_wheel(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and _is_wheel(event.button_index):
		wheel_until[event.button_index] = Time.get_ticks_msec() + WHEEL_HOLD_MS


static func held(action: String) -> bool:
	if touch_held.get(action, false):
		return true
	var events := InputMap.action_get_events(action)
	if events.size() == 1 and events[0] is InputEventMouseButton:
		var button: int = events[0].button_index
		if _is_wheel(button):
			return Time.get_ticks_msec() < wheel_until.get(button, 0)
	return Input.is_action_pressed(action)


static func movement() -> Vector2:
	var keys := Vector2(
		int(held("move_right")) - int(held("move_left")),
		int(held("move_back")) - int(held("move_forward"))
	)
	if touch_move.is_zero_approx():
		return keys.limit_length()
	return (keys + touch_move).limit_length()


# Press or release an action from a touch button. The action event goes
# through the normal input path, so event handlers and just_pressed checks
# behave exactly as with a key, whatever the key binding is.
static func touch_action(action: String, pressed: bool) -> void:
	if touch_held.get(action, false) == pressed:
		return
	if pressed:
		touch_held[action] = true
	else:
		touch_held.erase(action)
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	event.strength = 1.0 if pressed else 0.0
	Input.parse_input_event(event)


static func release_touch() -> void:
	for action: String in touch_held.keys():
		touch_action(action, false)
	touch_move = Vector2.ZERO


# Use arguments after "--": the same desktop editor can preview the phone UI.
static func touch_preview() -> bool:
	return OS.get_cmdline_user_args().has("--touch-preview")


static func touch_supported() -> bool:
	if OS.has_feature("android") or OS.has_feature("ios"):
		return true
	return touch_preview() or (not OS.get_cmdline_user_args().has("--desktop-preview") and DisplayServer.is_touchscreen_available())


static func _is_wheel(button: int) -> bool:
	return button >= MOUSE_BUTTON_WHEEL_UP and button <= MOUSE_BUTTON_WHEEL_RIGHT


static func _binding_event(code: int) -> InputEvent:
	if code > 0 and not OS.get_keycode_string(code).is_empty():
		var key := InputEventKey.new()
		key.physical_keycode = code
		return key
	if code <= -MOUSE_BUTTON_LEFT and code >= -MOUSE_BUTTON_XBUTTON2:
		var mouse := InputEventMouseButton.new()
		mouse.button_index = -code
		return mouse
	return null
