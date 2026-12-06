extends CanvasLayer

signal host_requested(color_id: int)
signal join_requested(address: String, color_id: int)
signal cancel_requested
signal resume_requested
signal exit_requested

const Models := preload("res://models.gd")
const TEXT := Color("#edf5f8")
const MUTED := Color("#a5bac6")
const ACCENT := Color("#b7c8d6")
const INK := Color("#101d28")
const PANEL := Color("#162632")
const BORDER := Color("#375162")

var selected_color := 0
var color_buttons: Array[Button] = []
var preview: Node3D
var preview_model: Node3D
var main_menu: Control
var overlay: Control
var hud: Control
var address: LineEdit
var status: Label
var connection_info: Label
var host_button: Button
var join_button: Button
var cancel_button: Button
var pause_info: Label


func _ready() -> void:
	_build_menu()
	_build_hud()
	_build_overlay()
	_choose_color(0)
	show_menu()


func _process(delta: float) -> void:
	if main_menu.visible and preview_model:
		preview_model.rotate_y(delta * 0.48)


func show_menu(message := "") -> void:
	main_menu.show()
	hud.hide()
	overlay.hide()
	set_linking(false, message)


func set_linking(linking: bool, message: String) -> void:
	status.text = message
	host_button.disabled = linking
	join_button.disabled = linking
	address.editable = not linking
	cancel_button.visible = linking
	for button in color_buttons:
		button.disabled = linking


func enter_game(info: String) -> void:
	connection_info.text = info
	pause_info.text = info
	main_menu.hide()
	hud.show()
	overlay.hide()


func show_pause(paused: bool) -> void:
	overlay.visible = paused


func _choose_color(index: int) -> void:
	selected_color = index
	if preview_model:
		preview.remove_child(preview_model)
		preview_model.queue_free()
	preview_model = Models.build(index)
	preview_model.rotation.y = -0.5
	preview.add_child(preview_model)
	for button_index in range(color_buttons.size()):
		color_buttons[button_index].set_pressed_no_signal(button_index == index)


func _build_menu() -> void:
	main_menu = _layer()
	_shade(main_menu, Color("#0a1422c4"))
	var center := CenterContainer.new()
	main_menu.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 20)
	center.add_child(columns)
	var menu := _card(columns, 390)
	var title := _label(menu, "Room Link", 50)
	title.add_theme_color_override("font_color", ACCENT)
	_label(menu, "Одна комната на двоих по Wi-Fi", 17, MUTED)
	_gap(menu, 10)
	_label(menu, "Цвет костюма", 20)
	var choices := HBoxContainer.new()
	choices.add_theme_constant_override("separation", 8)
	menu.add_child(choices)
	for index in range(Models.COLOR_NAMES.size()):
		var button := _button(choices, Models.COLOR_NAMES[index])
		button.toggle_mode = true
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_choose_color.bind(index))
		color_buttons.append(button)
	_gap(menu, 10)

	host_button = _button(menu, "Создать комнату", true)
	host_button.pressed.connect(func(): host_requested.emit(selected_color))
	var join_row := HBoxContainer.new()
	join_row.add_theme_constant_override("separation", 8)
	menu.add_child(join_row)
	address = LineEdit.new()
	address.placeholder_text = "IPv4 хоста"
	address.max_length = 15
	address.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	address.add_theme_font_size_override("font_size", 16)
	address.add_theme_color_override("font_color", TEXT)
	address.add_theme_color_override("font_placeholder_color", MUTED)
	address.add_theme_stylebox_override("normal", _style(INK, BORDER))
	address.add_theme_stylebox_override("read_only", _style(INK, BORDER))
	address.text_submitted.connect(func(_text: String): _request_join())
	join_row.add_child(address)
	join_button = _button(join_row, "Подключиться")
	join_button.pressed.connect(_request_join)
	cancel_button = _button(menu, "Отмена")
	cancel_button.pressed.connect(func(): cancel_requested.emit())
	status = _label(menu, "", 15, ACCENT)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.custom_minimum_size.y = 44

	var gallery := _card(columns, 382)
	_label(gallery, "Пилот", 20)
	_build_preview(gallery)
	_label(gallery, "WASD — движение   /   Мышь — обзор\nShift — бег   /   Пробел — прыжок", 15, MUTED)


func _build_preview(parent: Container) -> void:
	var view := SubViewportContainer.new()
	view.custom_minimum_size = Vector2(382, 338)
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.stretch = true
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(view)
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	viewport.msaa_3d = Viewport.MSAA_4X
	view.add_child(viewport)
	preview = Node3D.new()
	viewport.add_child(preview)
	var environment := WorldEnvironment.new()
	var settings := Environment.new()
	settings.background_mode = Environment.BG_COLOR
	settings.background_color = Color("#192e3d")
	settings.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	settings.ambient_light_color = Color("#d0e8ff")
	settings.ambient_light_energy = 0.75
	environment.environment = settings
	preview.add_child(environment)
	Models.box(preview, Vector3(1.63, 0.11, 1.45), Vector3(0, 0.03, 0), Color("#3d424a"))
	Models.box(preview, Vector3(1.42, 0.020, 1.23), Vector3(0, 0.096, 0), Color("#272b32"))
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-42, 154, 0)
	light.light_energy = 1.25
	light.shadow_enabled = true
	preview.add_child(light)
	var camera := Camera3D.new()
	camera.fov = 38.0
	camera.position = Vector3(0, 1.57, -3.55)
	preview.add_child(camera)
	camera.look_at(Vector3(0, 0.91, 0))
	camera.make_current()


func _build_hud() -> void:
	hud = _layer()
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var left := PanelContainer.new()
	left.position = Vector2(20, 20)
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_theme_stylebox_override("panel", _style(INK, BORDER))
	hud.add_child(left)
	connection_info = _label(left, "", 15)
	var cross := Label.new()
	cross.text = "+"
	cross.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cross.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cross.add_theme_font_size_override("font_size", 22)
	cross.add_theme_color_override("font_color", Color("#e0fffce0"))
	cross.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(cross)
	cross.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _build_overlay() -> void:
	overlay = _layer()
	_shade(overlay, Color("#0a1422bf"))
	var center := CenterContainer.new()
	overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var menu := _card(center, 325)
	_label(menu, "Пауза", 36)
	pause_info = _label(menu, "", 16, MUTED)
	_gap(menu, 8)
	_button(menu, "Продолжить", true).pressed.connect(func(): resume_requested.emit())
	_button(menu, "Выйти из комнаты").pressed.connect(func(): exit_requested.emit())


func _request_join() -> void:
	if not join_button.disabled:
		join_requested.emit(address.text.strip_edges(), selected_color)


func _layer() -> Control:
	var root := Control.new()
	add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return root


func _shade(parent: Control, color: Color) -> void:
	var shade := ColorRect.new()
	shade.color = color
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _card(parent: Container, width: float) -> VBoxContainer:
	var panel := PanelContainer.new()
	var style := _style(PANEL, BORDER)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, 25.0)
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = width
	column.add_theme_constant_override("separation", 11)
	panel.add_child(column)
	return column


func _label(parent: Container, value: String, size: int, color := TEXT) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label


func _gap(parent: Container, height: float) -> void:
	var space := Control.new()
	space.custom_minimum_size.y = height
	parent.add_child(space)


func _button(parent: Container, value: String, primary := false) -> Button:
	var button := Button.new()
	button.text = value
	button.custom_minimum_size.y = 44
	button.add_theme_font_size_override("font_size", 16)
	button.add_theme_color_override("font_color", INK if primary else TEXT)
	button.add_theme_color_override("font_hover_color", INK if primary else TEXT)
	button.add_theme_color_override("font_pressed_color", INK)
	button.add_theme_stylebox_override("normal", _style(ACCENT if primary else INK, BORDER))
	button.add_theme_stylebox_override("hover", _style(Color("#cddce8") if primary else Color("#294355"), ACCENT))
	button.add_theme_stylebox_override("pressed", _style(ACCENT, ACCENT))
	button.add_theme_stylebox_override("hover_pressed", _style(Color("#cddce8"), ACCENT))
	button.add_theme_stylebox_override("focus", _style(Color.TRANSPARENT, ACCENT))
	button.add_theme_stylebox_override("disabled", _style(PANEL, BORDER))
	parent.add_child(button)
	return button


func _style(background: Color, outline: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = outline
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 12.0
	style.content_margin_right = 12.0
	style.content_margin_top = 6.0
	style.content_margin_bottom = 6.0
	return style
