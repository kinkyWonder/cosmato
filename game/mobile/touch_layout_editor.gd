extends Control

signal applied(layout: Dictionary)

const Chrome := preload("res://game/ui/menu_chrome.gd")
const Layout := preload("res://game/mobile/touch_layout.gd")
const Touch := preload("res://game/mobile/touch_controls.gd")
const ORANGE := Color("#ffa767")
const TEXT := Color("#e8eaf2")
const MUTED := Color("#a6abbc")
const DARK_BOX := Color("#151925")
const BAR_MARGIN := 6.0

var canvas: Control
var toolbar: PanelContainer
var title_row: HBoxContainer
var edit_tools: HFlowContainer
var size_tools: HFlowContainer
var preview_toggle: Button
var size_toggle: Button
var choose: OptionButton
var slider: HSlider
var amount: Label
var instruction: Label
var bounds := Rect2()
var defaults: Dictionary = {}
var textures: Dictionary = {}
var draft: Dictionary = {}
var geometry: Dictionary = {}
var sample_layout: Callable
var opacity := 0.6
var selected := "fire"
var pointer := -2
var grab_offset := Vector2.ZERO
var grip_mode := false
var grip_points: Dictionary[int, Vector2] = {}
var grip_elements: Dictionary[int, String] = {}
var grip_stick_center := Vector2.ZERO


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	canvas = Control.new()
	canvas.name = "Preview"
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(canvas)
	canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	canvas.draw.connect(_draw_preview)
	canvas.resized.connect(canvas.queue_redraw)
	toolbar = Chrome.panel(Color("#1e2231f5"), 15, 8.0)
	toolbar.name = "Tools"
	add_child(toolbar)
	toolbar.minimum_size_changed.connect(func(): _fit_toolbar.call_deferred())
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	toolbar.add_child(column)
	title_row = HBoxContainer.new()
	title_row.alignment = BoxContainer.ALIGNMENT_CENTER
	title_row.add_theme_constant_override("separation", 8)
	column.add_child(title_row)
	preview_toggle = _button(title_row, "Проверить хват", func(): set_grip_mode(not grip_mode))
	preview_toggle.name = "GripPreview"
	edit_tools = HFlowContainer.new()
	edit_tools.alignment = FlowContainer.ALIGNMENT_CENTER
	edit_tools.add_theme_constant_override("h_separation", 6)
	edit_tools.add_theme_constant_override("v_separation", 6)
	title_row.add_child(edit_tools)
	# HFlow shares the remaining width, wrapping the actions if a cutout or a
	# square window leaves less space than a normal landscape phone.
	edit_tools.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_toggle = _button(edit_tools, "Размер", _toggle_size)
	size_toggle.name = "Size"
	_button(edit_tools, "Сброс", reset_draft).name = "Reset"
	_button(edit_tools, "Отмена", close)
	_button(edit_tools, "Сохранить", save)
	size_tools = HFlowContainer.new()
	size_tools.name = "SizeTools"
	size_tools.alignment = FlowContainer.ALIGNMENT_CENTER
	size_tools.add_theme_constant_override("h_separation", 7)
	size_tools.add_theme_constant_override("v_separation", 5)
	column.add_child(size_tools)
	choose = OptionButton.new()
	choose.custom_minimum_size = Vector2(158, 54)
	for id: String in Layout.LABELS:
		var index := choose.item_count
		choose.add_item(Layout.LABELS[id])
		choose.set_item_metadata(index, id)
	choose.item_selected.connect(func(index: int): select_element(str(choose.get_item_metadata(index))))
	size_tools.add_child(choose)
	slider = HSlider.new()
	slider.custom_minimum_size.x = 130
	slider.min_value = Layout.MIN_SIZE
	slider.max_value = Layout.MAX_SIZE
	slider.step = 0.05
	slider.value_changed.connect(resize_selected)
	size_tools.add_child(slider)
	Chrome.theme_slider(slider, true)
	amount = Chrome.label("100%", 15, MUTED)
	amount.custom_minimum_size.x = 45
	size_tools.add_child(amount)
	_button(size_tools, "Сброс элемента", reset_selected)
	instruction = Chrome.label("Перетащи элемент или выбери его размер.", 13, MUTED)
	instruction.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	instruction.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(instruction)
	size_tools.hide()
	hide()


func _button(parent: Container, title: String, action: Callable) -> Button:
	var button := Chrome.button(title, title == "Сохранить", 52.0)
	button.add_theme_font_size_override("font_size", 15)
	parent.add_child(button)
	button.pressed.connect(action)
	return button


func begin(safe: Rect2, initial: Dictionary, atlas: Dictionary, value: Dictionary,
		sampler := Callable(), preview_opacity := 0.6) -> void:
	var continuing := visible
	bounds = safe
	defaults = initial
	textures = atlas
	sample_layout = sampler
	opacity = preview_opacity
	draft = Layout.sanitize(value)
	pointer = -2
	grip_points.clear()
	grip_elements.clear()
	show()
	if not continuing:
		size_tools.hide()
		set_grip_mode(false)
	select_element(selected)
	_refresh_geometry()
	_fit_toolbar()


func _toggle_size() -> void:
	size_tools.visible = not size_tools.visible
	_fit_toolbar()


func _fit_toolbar() -> void:
	if not is_visible_in_tree() or not bounds.has_area():
		return
	var desired_width := 142.0 if grip_mode else 606.0
	var usable := maxf(1.0, bounds.size.x - BAR_MARGIN * 2.0)
	toolbar.custom_minimum_size.x = minf(usable, desired_width)
	toolbar.reset_size()
	var top := bounds.position.y + BAR_MARGIN
	toolbar.position = Vector2(bounds.get_center().x - toolbar.size.x * 0.5, top)
	if grip_mode:
		for fraction in [0.30, 0.70, 0.50]:
			var x := bounds.position.x + bounds.size.x * float(fraction) - toolbar.size.x * 0.5
			var rect := Rect2(Vector2(x, top), toolbar.size)
			if not bounds.encloses(rect):
				continue
			var overlaps := false
			for id: String in geometry:
				if id != "chat_panel" and rect.intersects(preview_bounds(id).grow(4.0)):
					overlaps = true
					break
			if not overlaps:
				toolbar.position = rect.position
				break


func set_grip_mode(value: bool) -> void:
	grip_mode = value
	pointer = -2
	grip_points.clear()
	grip_elements.clear()
	edit_tools.visible = not value
	size_tools.hide()
	instruction.visible = not value
	preview_toggle.text = "К настройке" if value else "Проверить хват"
	_fit_toolbar()
	canvas.queue_redraw()


func close() -> void:
	pointer = -2
	grip_points.clear()
	grip_elements.clear()
	hide()


func save() -> void:
	applied.emit(Layout.sanitize(draft))
	close()


func reset_draft() -> void:
	draft.clear()
	select_element(selected)
	_refresh_geometry()


func reset_selected() -> void:
	draft.erase(selected)
	select_element(selected)
	_refresh_geometry()


func select_element(id: String) -> void:
	if not Layout.LABELS.has(id):
		return
	selected = id
	for index in range(choose.item_count):
		if choose.get_item_metadata(index) == id:
			choose.select(index)
			break
	slider.set_value_no_signal(float(Dictionary(draft.get(id, {})).get("size", 1.0)))
	amount.text = "%d%%" % roundi(slider.value * 100.0)
	instruction.text = "Точка прицела остаётся по центру." if id == "reticle" \
		else "Перетащи элемент или выбери его размер."
	canvas.queue_redraw()


func resize_selected(value: float) -> void:
	var entry: Dictionary = draft.get(selected, {})
	entry.size = value
	draft[selected] = entry
	amount.text = "%d%%" % roundi(value * 100.0)
	_refresh_geometry()


func preview_region() -> Rect2:
	return bounds


func preview_bounds(id: String) -> Rect2:
	return geometry.get(id, Rect2())


func _refresh_geometry() -> void:
	# Ask the real HUD to resolve derived positions: moving the joystick can
	# change where the slots fit, and buttons/rectangular widgets have
	# different safe-area margins. The caller restores the live HUD before draw.
	geometry = sample_layout.call(draft) if not draft.is_empty() and sample_layout.is_valid() else defaults
	canvas.queue_redraw()


func _draw_preview() -> void:
	var box := preview_region()
	if not box.has_area():
		return
	canvas.draw_rect(Rect2(Vector2.ZERO, canvas.size), Color("#0a0d16"))
	canvas.draw_rect(box, DARK_BOX)
	if not grip_mode:
		canvas.draw_rect(box, Color("#555e78"), false, 1)
		for index in range(1, 10):
			var x := box.position.x + box.size.x * index / 10.0
			var y := box.position.y + box.size.y * index / 10.0
			canvas.draw_line(Vector2(x, box.position.y), Vector2(x, box.end.y), Color("#273048"))
			canvas.draw_line(Vector2(box.position.x, y), Vector2(box.end.x, y), Color("#273048"))
	# Panels are behind controls; the maximum chat rectangle is only a ghost.
	var active := "" if grip_mode else selected
	for id: String in geometry:
		if id != active and id != "stick" and not textures.has(id):
			_draw_element(id, false)
	for id: String in geometry:
		if id != active and (id == "stick" or textures.has(id)):
			_draw_element(id, false)
	if not active.is_empty():
		_draw_element(active, true)


func _draw_element(id: String, active: bool) -> void:
	var rect := preview_bounds(id)
	if not rect.has_area():
		return
	var is_lit := grip_mode and id in grip_elements.values()
	var hot := ORANGE if active else Color(Touch.TEXT, opacity * 0.8)
	if id == "reticle":
		canvas.draw_circle(rect.get_center(), maxf(1.0, rect.size.x * 0.5), TEXT, true, -1, true)
		if active:
			canvas.draw_circle(rect.get_center(), 10.0, hot, false, 1.4, true)
	elif id == "stick" or textures.has(id):
		var radius := minf(rect.size.x, rect.size.y) * 0.5
		var center := grip_stick_center if id == "stick" and is_lit else rect.get_center()
		canvas.draw_circle(center, radius, Color(Touch.ACCENT if is_lit else Touch.INK, opacity * (0.85 if is_lit else 0.5)), true, -1, true)
		canvas.draw_circle(center, radius, hot, false, 2.0, true)
		if id == "stick":
			var offset := Vector2.ZERO
			for index: int in grip_elements:
				if grip_elements[index] == id:
					offset = (grip_points[index] - center).limit_length(radius)
					break
			canvas.draw_circle(center + offset, radius * 0.42, Color(Touch.TEXT, opacity * 0.75), true, -1, true)
		else:
			var size := Vector2.ONE * radius * 1.08
			var ink := Color(Touch.INK if is_lit else Touch.TEXT, minf(1.0, opacity + 0.3))
			canvas.draw_texture_rect(textures[id], Rect2(center - size * 0.5, size), false, ink)
	elif id != "chat_panel" or not grip_mode:
		canvas.draw_rect(rect, Color("#30394dcb") if active else Color("#30394d91"))
		canvas.draw_rect(rect, hot, false, 2.0 if active else 1.0)
		var font := ThemeDB.fallback_font
		var font_size := clampi(int(rect.size.y * 0.38), 9, 15)
		var clipped := maxf(0.0, rect.size.x - 6.0)
		var title: String = {"status": "Тело", "magazines": "БК"}.get(id, Layout.LABELS[id])
		canvas.draw_string(font, Vector2(rect.position.x + 3.0, rect.get_center().y + font_size * 0.35),
			title, HORIZONTAL_ALIGNMENT_CENTER, int(clipped), font_size, TEXT)


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not bounds.has_area():
		return
	if event.is_action_pressed("ui_cancel"):
		if grip_mode:
			set_grip_mode(false)
		else:
			close()
		get_viewport().set_input_as_handled()
		return
	var handled := false
	if event is InputEventScreenTouch:
		var point: Vector2 = canvas.get_global_transform_with_canvas().affine_inverse() * event.position
		handled = _press(event.index, point) if event.pressed else _release(event.index)
	elif event is InputEventScreenDrag:
		handled = _move(event.index, canvas.get_global_transform_with_canvas().affine_inverse() * event.position)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION:
		var point: Vector2 = canvas.get_global_transform_with_canvas().affine_inverse() * event.position
		handled = _press(-1, point) if event.pressed else _release(-1)
	elif event is InputEventMouseMotion:
		handled = _move(-1, canvas.get_global_transform_with_canvas().affine_inverse() * event.position)
	if handled:
		get_viewport().set_input_as_handled()


func _press(index: int, point: Vector2) -> bool:
	if toolbar.get_rect().has_point(point):
		return false
	if grip_mode:
		grip_points[index] = point
		var id := _element_at(point, 0.0, true)
		if id.is_empty() and not "stick" in grip_elements.values():
			var safe := preview_region()
			var stick := preview_bounds("stick")
			var radius := stick.size.x * 0.5
			var travel_top := safe.position.y + Touch.MARGIN + Touch.TOP_ROW
			var right_edge := safe.position.x + safe.size.x * 0.42
			var fixed := Dictionary(draft.get("stick", {})).has("at")
			var over_widgets := preview_bounds("hotbar").has_point(point) or preview_bounds("status").has_point(point)
			var accepts := point.distance_to(stick.get_center()) <= radius * 1.18 if fixed \
				else point.x < right_edge and point.y > travel_top
			if accepts and not over_widgets:
				id = "stick"
				var sprint_bottom := travel_top if draft.has("sprint") \
					else preview_bounds("sprint").end.y + preview_bounds("sprint").size.y * 0.06
				grip_stick_center = stick.get_center() if fixed else Vector2(
					clampf(point.x, safe.position.x + radius, maxf(safe.position.x + radius, right_edge - radius)),
					clampf(point.y, minf(safe.end.y - radius, maxf(travel_top, sprint_bottom) + radius), safe.end.y - radius))
		if not id.is_empty():
			grip_elements[index] = id
		canvas.queue_redraw()
		return true
	return begin_move(index, point)


func _release(index: int) -> bool:
	if grip_mode and grip_points.has(index):
		grip_points.erase(index)
		grip_elements.erase(index)
		canvas.queue_redraw()
		return true
	return end_move(index)


func _move(index: int, point: Vector2) -> bool:
	if grip_mode and grip_points.has(index):
		grip_points[index] = point
		canvas.queue_redraw()
		return true
	if pointer != index:
		return false
	drag_to(point)
	return true


func _element_at(point: Vector2, padding: float, controls_only := false) -> String:
	var hit := ""
	var nearest := INF
	for id: String in geometry:
		var rect := preview_bounds(id)
		var distance := point.distance_squared_to(rect.get_center())
		var is_control := id == "stick" or textures.has(id)
		if controls_only and (not is_control or id == "stick"):
			continue
		var max_distance := rect.size.x * (0.5 if id == "stick" else 0.56) + padding
		var contains := distance <= max_distance * max_distance if is_control else rect.grow(padding).has_point(point)
		if contains and distance < nearest:
			hit = id
			nearest = distance
	return hit


func begin_move(index: int, point: Vector2) -> bool:
	if pointer != -2 or not preview_region().has_point(point):
		return pointer != -2
	var hit := _element_at(point, 6.0)
	if not hit.is_empty():
		select_element(hit)
		pointer = index
		grab_offset = point - preview_bounds(hit).get_center()
	return true


func drag_to(point: Vector2) -> void:
	if selected == "reticle":
		return
	var is_control := selected == "stick" or textures.has(selected)
	var box := preview_region().grow(-Touch.MARGIN if is_control else -4.0)
	if not box.has_area():
		return
	var entry: Dictionary = draft.get(selected, {})
	entry.at = ((point - grab_offset - box.position) / box.size).clamp(Vector2.ZERO, Vector2.ONE)
	draft[selected] = entry
	_refresh_geometry()


func end_move(index: int) -> bool:
	if pointer != index:
		return false
	pointer = -2
	return true
