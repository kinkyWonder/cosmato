extends PanelContainer

signal applied(layout: Dictionary)

const Chrome := preload("res://game/ui/menu_chrome.gd")
const Layout := preload("res://game/mobile/touch_layout.gd")
const ORANGE := Color("#ffa767")
const TEXT := Color("#e8eaf2")
const MUTED := Color("#a6abbc")
const LIGHT_BOX := Color("#2d3346")
const DARK_BOX := Color("#151925")

var canvas: Control
var choose: OptionButton
var slider: HSlider
var amount: Label
var instruction: Label
var bounds := Rect2()
var defaults: Dictionary = {}
var textures: Dictionary = {}
var draft: Dictionary = {}
var selected := "fire"
var pointer := -2
var grab_offset := Vector2.ZERO


func _ready() -> void:
	var backdrop := StyleBoxFlat.new()
	backdrop.bg_color = Color("#10131e")
	backdrop.set_content_margin_all(12)
	add_theme_stylebox_override("panel", backdrop)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	add_child(column)
	var bar := HBoxContainer.new()
	column.add_child(bar)
	bar.add_theme_constant_override("separation", 8)
	var title := Label.new()
	title.text = "Раскладка HUD"
	title.add_theme_font_size_override("font_size", 22)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(title)
	_button(bar, "Сбросить", reset_draft)
	_button(bar, "Отмена", close)
	_button(bar, "Сохранить", save)
	canvas = Control.new()
	canvas.name = "Preview"
	canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas.custom_minimum_size.y = 96
	column.add_child(canvas)
	canvas.draw.connect(_draw_preview)
	canvas.resized.connect(canvas.queue_redraw)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	column.add_child(row)
	choose = OptionButton.new()
	choose.custom_minimum_size = Vector2(158, 60)
	for id: String in Layout.LABELS:
		var index := choose.item_count
		choose.add_item(Layout.LABELS[id])
		choose.set_item_metadata(index, id)
	choose.item_selected.connect(func(index: int): select_element(str(choose.get_item_metadata(index))))
	row.add_child(choose)
	var caption := Label.new()
	caption.text = "Размер"
	row.add_child(caption)
	slider = HSlider.new()
	slider.custom_minimum_size = Vector2(126, 60)
	slider.min_value = Layout.MIN_SIZE
	slider.max_value = Layout.MAX_SIZE
	slider.step = 0.05
	slider.value_changed.connect(resize_selected)
	row.add_child(slider)
	amount = Label.new()
	amount.custom_minimum_size.x = 50
	row.add_child(amount)
	_button(row, "Сброс элемента", reset_selected)
	instruction = Label.new()
	instruction.text = "Перетащи элемент. Размер меняется отдельно."
	instruction.add_theme_color_override("font_color", MUTED)
	instruction.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(instruction)
	hide()


func _button(parent: Container, title: String, action: Callable) -> void:
	var button := Chrome.button(title, title == "Сохранить")
	button.custom_minimum_size = Vector2(72, 60)
	parent.add_child(button)
	button.pressed.connect(action)


func begin(safe: Rect2, initial: Dictionary, atlas: Dictionary, value: Dictionary) -> void:
	bounds = safe
	position = safe.position
	size = safe.size
	defaults = initial
	textures = atlas
	draft = Layout.sanitize(value)
	pointer = -2
	show()
	select_element(selected)
	_fit_after_flow.call_deferred()


func _fit_after_flow() -> void:
	await get_tree().process_frame
	if visible:
		size = bounds.size
		canvas.queue_redraw()


func close() -> void:
	pointer = -2
	hide()


func save() -> void:
	applied.emit(Layout.sanitize(draft))
	close()


func reset_draft() -> void:
	draft.clear()
	select_element(selected)


func reset_selected() -> void:
	draft.erase(selected)
	select_element(selected)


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
	instruction.text = "Точка остаётся по центру, чтобы обозначать направление выстрела." if id == "reticle" \
		else "Перетащи элемент. Размер меняется отдельно."
	canvas.queue_redraw()


func resize_selected(value: float) -> void:
	var entry: Dictionary = draft.get(selected, {})
	entry.size = value
	draft[selected] = entry
	amount.text = "%d%%" % roundi(value * 100.0)
	canvas.queue_redraw()


func preview_region() -> Rect2:
	if not bounds.has_area():
		return Rect2()
	var room := canvas.size - Vector2(12, 12)
	var scale := minf(room.x / bounds.size.x, room.y / bounds.size.y)
	var dimensions := bounds.size * maxf(0.01, scale)
	return Rect2((canvas.size - dimensions) * 0.5, dimensions)


func preview_bounds(id: String) -> Rect2:
	var baseline: Rect2 = defaults.get(id, Rect2())
	var box := preview_region()
	var entry: Dictionary = draft.get(id, {})
	var portion := box.size / bounds.size
	var dimensions := baseline.size * Layout.factor(entry, baseline.size, bounds)
	var center := Layout.center(entry, baseline.get_center(), dimensions, bounds)
	return Rect2(box.position + (center - bounds.position - dimensions * 0.5) * portion, dimensions * portion)


func _draw_preview() -> void:
	var box := preview_region()
	if not box.has_area():
		return
	canvas.draw_rect(box, DARK_BOX)
	canvas.draw_rect(box, Color("#555e78"), false, 1)
	for index in range(1, 10):
		var x := box.position.x + box.size.x * index / 10.0
		var y := box.position.y + box.size.y * index / 10.0
		canvas.draw_line(Vector2(x, box.position.y), Vector2(x, box.end.y), Color("#273048"))
		canvas.draw_line(Vector2(box.position.x, y), Vector2(box.end.x, y), Color("#273048"))
	# Preview panels behind the controls, so e.g. the chat's maximum
	# rectangle does not dim the sprint button drawn over it.
	for id: String in defaults:
		if id != selected and id != "stick" and not textures.has(id):
			_draw_element(id, false)
	for id: String in defaults:
		if id != selected and (id == "stick" or textures.has(id)):
			_draw_element(id, false)
	_draw_element(selected, true)


func _draw_element(id: String, active: bool) -> void:
	if not defaults.has(id):
		return
	var rect := preview_bounds(id)
	var hot := ORANGE if active else Color("#76809a")
	if id == "reticle":
		canvas.draw_circle(rect.get_center(), maxf(1.0, rect.size.x * 0.5), TEXT, true, -1, true)
		if active:
			canvas.draw_circle(rect.get_center(), 10.0, hot, false, 1.4, true)
	elif id == "stick" or textures.has(id):
		var radius := minf(rect.size.x, rect.size.y) * 0.5
		canvas.draw_circle(rect.get_center(), radius, LIGHT_BOX, true, -1, true)
		canvas.draw_circle(rect.get_center(), radius, hot, false, 2.0 if active else 1.0, true)
		if id == "stick":
			canvas.draw_circle(rect.get_center(), radius * 0.40, MUTED, true, -1, true)
		else:
			var size := Vector2.ONE * radius * 1.18
			canvas.draw_texture_rect(textures[id], Rect2(rect.get_center() - size * 0.5, size), false, TEXT)
	else:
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
	var handled := false
	if event is InputEventScreenTouch:
		var point: Vector2 = canvas.get_global_transform_with_canvas().affine_inverse() * event.position
		handled = begin_move(event.index, point) if event.pressed else end_move(event.index)
	elif event is InputEventScreenDrag and event.index == pointer:
		drag_to(canvas.get_global_transform_with_canvas().affine_inverse() * event.position)
		handled = true
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION:
		var point: Vector2 = canvas.get_global_transform_with_canvas().affine_inverse() * event.position
		handled = begin_move(-1, point) if event.pressed else end_move(-1)
	elif event is InputEventMouseMotion and pointer == -1:
		drag_to(canvas.get_global_transform_with_canvas().affine_inverse() * event.position)
		handled = true
	if handled:
		get_viewport().set_input_as_handled()


func begin_move(index: int, point: Vector2) -> bool:
	if pointer != -2 or not preview_region().has_point(point):
		return pointer != -2
	var hit := ""
	var nearest := INF
	for id: String in defaults:
		var rect := preview_bounds(id)
		var distance := point.distance_squared_to(rect.get_center())
		if rect.grow(6.0).has_point(point) and distance < nearest:
			hit = id
			nearest = distance
	if not hit.is_empty():
		select_element(hit)
		pointer = index
		grab_offset = point - preview_bounds(hit).get_center()
	return true


func drag_to(point: Vector2) -> void:
	if selected == "reticle":
		return
	var box := preview_region()
	var entry: Dictionary = draft.get(selected, {})
	entry.at = ((point - grab_offset - box.position) / box.size).clamp(Vector2.ZERO, Vector2.ONE)
	draft[selected] = entry
	canvas.queue_redraw()


func end_move(index: int) -> bool:
	if pointer != index:
		return false
	pointer = -2
	return true
