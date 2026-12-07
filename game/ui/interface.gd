extends CanvasLayer

signal host_requested(color_id: int)
signal join_requested(room_id: String, color_id: int)
signal direct_requested(address: String, color_id: int)
signal cancel_requested
signal resume_requested
signal respawn_requested
signal exit_requested
signal sensitivity_changed(value: float)
signal fov_changed(value: float)
signal binding_changed(action: String, code: int)
signal bindings_reset

const LanDiscovery := preload("res://game/network/lan_discovery.gd")
const Catalog := preload("res://game/items/item_catalog.gd")
const Inventory := preload("res://game/items/room_inventory.gd")
const Controls := preload("res://game/ui/room_controls.gd")
const SLOT_SIZE := 46.0
const SLOT_GAP := 8
const RoomChatView := preload("res://game/ui/room_chat_view.gd")
const Models := preload("res://game/player/models.gd")
const ItemIcon := preload("res://game/ui/item_icon.gd")
const AmmoView := preload("res://game/ui/ammo_view.gd")
const Player := preload("res://game/player/player.gd")
const EDGE := 20.0
const TEXT := Color("#edeff0")
const MUTED := Color("#aeb5b6")
const ACCENT := Color("#a7bdb7")
const INK := Color("#1b1e20")
const PANEL := Color("#272b2e")
const BORDER := Color("#41484b")

var selected_color := 0
var selected_ears := false
var ears_toggle: CheckButton
var color_buttons: Array[Button] = []
var preview: Node3D
var preview_model: Node3D
var main_menu: Control
var overlay: Control
var hud: Control
var room_list: ItemList
var aim_dot: Panel
var hotbar: HBoxContainer
var slot_panels: Array[Panel] = []
var slot_icons: Array[ItemIcon] = []
var ammo_view: AmmoView
var slot_counts: Array[Label] = []
var slot_keys: Array[Label] = []
var inactive_slot_style: StyleBoxFlat
var active_slot_style: StyleBoxFlat
var direct_toggle: Button
var direct_row: HBoxContainer
var direct_address: LineEdit
var direct_button: Button
var linking_room := false
var status: Label
var chat_view: RoomChatView
var host_button: Button
var join_button: Button
var cancel_button: Button
var sensitivity_slider: HSlider
var sensitivity_value: Label
var settings_layer: Control
var settings_categories: Control
var controls_page: Control
var binding_status: Label
var binding_cancel: Button
var binding_buttons: Dictionary[String, Button] = {}
var binding_action := ""
var controls_hint: Label
var video_page: Control
var fov_slider: HSlider
var fov_value: Label
var menu_columns: BoxContainer
# Cards remember the width they were designed for and shrink in narrow windows.
var cards: Dictionary[Control, float] = {}
var preview_view: SubViewportContainer
var binding_scroll: ScrollContainer


func _ready() -> void:
	_build_menu()
	_build_hud()
	_build_overlay()
	_build_settings()
	get_viewport().size_changed.connect(_relayout)
	_relayout()
	_choose_color(0)
	set_rooms([])
	show_menu()


func _process(delta: float) -> void:
	if main_menu.visible and preview_model:
		preview_model.rotate_y(delta * 0.48)


func show_menu(message := "") -> void:
	_close_settings()
	main_menu.show()
	hud.hide()
	overlay.hide()
	set_linking(false, message)


func set_linking(linking: bool, message: String) -> void:
	status.text = message
	status.visible = not message.is_empty()
	linking_room = linking
	host_button.disabled = linking
	ears_toggle.disabled = linking
	direct_toggle.disabled = linking
	direct_row.visible = not linking and direct_toggle.button_pressed
	direct_address.editable = not linking
	_update_join_button()
	cancel_button.visible = linking
	for button in color_buttons:
		button.disabled = linking


func set_rooms(rooms: Array) -> void:
	var selected := _selected_room()
	room_list.clear()
	if rooms.is_empty():
		room_list.add_item("Поиск комнат в Wi-Fi и VPN…", null, false)
		room_list.set_item_custom_fg_color(0, MUTED)
	else:
		rooms.sort_custom(func(a: Dictionary, b: Dictionary):
			if a.seats != b.seats:
				return a.seats < b.seats
			if a.name != b.name:
				return a.name.naturalnocasecmp_to(b.name) < 0
			return a.id < b.id)
		for room: Dictionary in rooms:
			var compatible: bool = room.version == LanDiscovery.game_version()
			var title := "%s   ·   %d/2" % [room.name, room.seats]
			if not compatible:
				title += "   ·   v%s" % room.version
			var index := room_list.add_item(title)
			room_list.set_item_metadata(index, room.id)
			room_list.set_item_disabled(index, room.seats >= 2 or not compatible)
			if room.id == selected and compatible and room.seats < 2:
				room_list.select(index)
	_update_join_button()


func _selected_room() -> String:
	var selection := room_list.get_selected_items()
	if selection.is_empty():
		return ""
	return str(room_list.get_item_metadata(selection[0]))


func _update_join_button() -> void:
	join_button.disabled = linking_room or _selected_room().is_empty()
	direct_button.disabled = linking_room or direct_address.text.strip_edges().is_empty()


func enter_game() -> void:
	_close_settings()
	main_menu.hide()
	hud.show()
	overlay.hide()


func show_pause(paused: bool) -> void:
	if not paused:
		_close_settings()
	overlay.visible = paused
	aim_dot.visible = not paused
	hotbar.visible = not paused


func show_sight(aiming: bool) -> void:
	aim_dot.visible = not overlay.visible and not aiming


func _choose_color(index: int) -> void:
	selected_color = index
	if preview_model:
		preview.remove_child(preview_model)
		preview_model.queue_free()
	preview_model = Models.build(index, selected_ears)
	preview_model.rotation.y = -0.5
	preview.add_child(preview_model)
	for button_index in range(color_buttons.size()):
		color_buttons[button_index].set_pressed_no_signal(button_index == index)


func _build_menu() -> void:
	main_menu = _layer()
	_shade(main_menu, Color("#121314cc"))
	var center := _scroll_center(main_menu)

	var columns := BoxContainer.new()
	columns.add_theme_constant_override("separation", 20)
	center.add_child(columns)
	menu_columns = columns
	var menu := _card(columns, 390)
	_label(menu, "Room Link", 44)
	_label(menu, "Игра вдвоём по локальной сети", 16, MUTED)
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
	ears_toggle = CheckButton.new()
	ears_toggle.text = "Ушки на шлеме"
	ears_toggle.add_theme_font_size_override("font_size", 15)
	menu.add_child(ears_toggle)
	ears_toggle.toggled.connect(func(enabled: bool):
		selected_ears = enabled
		_choose_color(selected_color))
	_gap(menu, 10)

	host_button = _button(menu, "Создать комнату", true)
	host_button.pressed.connect(func(): host_requested.emit(selected_color))
	_label(menu, "Локальные комнаты", 18)
	room_list = ItemList.new()
	room_list.custom_minimum_size = Vector2(0, 88)
	room_list.add_theme_font_size_override("font_size", 16)
	room_list.add_theme_color_override("font_color", TEXT)
	room_list.add_theme_stylebox_override("panel", _style(INK, BORDER))
	room_list.add_theme_stylebox_override("selected", _style(Color("#364742"), ACCENT))
	room_list.add_theme_stylebox_override("selected_focus", _style(Color("#364742"), ACCENT))
	room_list.add_theme_constant_override("v_separation", 9)
	room_list.item_selected.connect(func(_index: int): _update_join_button())
	room_list.item_activated.connect(func(_index: int): _request_join())
	menu.add_child(room_list)
	join_button = _button(menu, "Подключиться")
	join_button.pressed.connect(_request_join)
	direct_toggle = _button(menu, "Подключиться по IP")
	direct_toggle.flat = true
	direct_toggle.add_theme_color_override("font_pressed_color", TEXT)
	direct_toggle.custom_minimum_size.y = 31
	direct_toggle.toggle_mode = true
	direct_row = HBoxContainer.new()
	direct_row.visible = false
	direct_row.add_theme_constant_override("separation", 8)
	menu.add_child(direct_row)
	direct_toggle.toggled.connect(func(enabled: bool):
		direct_row.visible = enabled
		if enabled:
			direct_address.grab_focus())
	direct_address = LineEdit.new()
	direct_address.placeholder_text = "IPv4 из игры или Radmin VPN"
	direct_address.max_length = 15
	direct_address.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	direct_address.add_theme_stylebox_override("normal", _style(INK, BORDER))
	direct_address.text_changed.connect(func(_value: String): _update_join_button())
	direct_address.text_submitted.connect(func(_value: String): _request_direct())
	direct_row.add_child(direct_address)
	direct_button = _button(direct_row, "Войти")
	direct_button.pressed.connect(_request_direct)
	cancel_button = _button(menu, "Отмена")
	cancel_button.pressed.connect(func(): cancel_requested.emit())
	_button(menu, "Настройки").pressed.connect(_open_settings)
	status = _label(menu, "", 15, ACCENT)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.custom_minimum_size.y = 36

	var gallery := _card(columns, 360)
	_label(gallery, "Пилот", 20)
	_build_preview(gallery)
	_label(gallery, "Версия %s" % LanDiscovery.game_version(), 14, MUTED)
	controls_hint = _label(gallery, "", 15, MUTED)
	controls_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func _build_preview(parent: Container) -> void:
	var view := SubViewportContainer.new()
	view.custom_minimum_size = Vector2(360, 318)
	preview_view = view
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
	settings.background_color = Color("#292e32")
	settings.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	settings.ambient_light_color = Color("#eef0f1")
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
	chat_view = RoomChatView.new()
	hud.add_child(chat_view)
	aim_dot = Panel.new()
	aim_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var dot_style := StyleBoxFlat.new()
	dot_style.bg_color = Color.WHITE
	dot_style.set_corner_radius_all(2)
	aim_dot.add_theme_stylebox_override("panel", dot_style)
	hud.add_child(aim_dot)
	aim_dot.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	aim_dot.offset_left = -2.0
	aim_dot.offset_right = 2.0
	aim_dot.offset_top = -2.0
	aim_dot.offset_bottom = 2.0
	_build_hotbar()


func _build_hotbar() -> void:
	inactive_slot_style = _style(Color("#1b1e20e8"), BORDER)
	active_slot_style = _style(Color("#252d2bec"), Color("#f2f5f4"))
	active_slot_style.set_border_width_all(2)
	# A dark halo keeps the light frame readable over bright walls and sky.
	active_slot_style.shadow_color = Color("#000000c0")
	active_slot_style.shadow_size = 3
	active_slot_style.expand_margin_left = 1
	active_slot_style.expand_margin_top = 1
	active_slot_style.expand_margin_right = 1
	active_slot_style.expand_margin_bottom = 1
	hotbar = HBoxContainer.new()
	hotbar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hotbar.add_theme_constant_override("separation", SLOT_GAP)
	hud.add_child(hotbar)
	hotbar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	var width := SLOT_SIZE * Inventory.SLOT_COUNT + SLOT_GAP * (Inventory.SLOT_COUNT - 1)
	hotbar.offset_left = -width / 2.0
	hotbar.offset_right = width / 2.0
	hotbar.offset_top = -20.0 - SLOT_SIZE
	hotbar.offset_bottom = -20.0

	for index in range(Inventory.SLOT_COUNT):
		var panel := Panel.new()
		panel.custom_minimum_size = Vector2(SLOT_SIZE, SLOT_SIZE)
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hotbar.add_child(panel)
		slot_panels.append(panel)
		var number := Label.new()
		number.text = str(index + 1)
		number.position = Vector2(6, 3)
		number.add_theme_font_size_override("font_size", 12)
		number.add_theme_color_override("font_color", MUTED)
		number.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(number)
		slot_keys.append(number)
		number.clip_text = true
		number.size.x = SLOT_SIZE - 12
		var icon := ItemIcon.new()
		panel.add_child(icon)
		# Leave the top-left corner to the key label.
		icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		icon.offset_left = 7
		icon.offset_top = 9
		icon.offset_right = -5
		icon.offset_bottom = -5
		slot_icons.append(icon)
		var count := Label.new()
		count.text = "∞"
		count.position = Vector2(29, 27)
		count.add_theme_color_override("font_outline_color", Color("#0b0d0e"))
		count.add_theme_constant_override("outline_size", 4)
		count.add_theme_font_size_override("font_size", 12)
		count.add_theme_color_override("font_color", MUTED)
		count.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(count)
		slot_counts.append(count)
	ammo_view = AmmoView.new()
	hud.add_child(ammo_view)
	ammo_view.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	ammo_view.offset_left = -160.0 - EDGE
	ammo_view.offset_top = -AmmoView.MAG_SIZE.y - EDGE - 1.0
	ammo_view.offset_right = -EDGE
	ammo_view.offset_bottom = -EDGE
	set_inventory(PackedInt32Array([0, 0, 0]), 0, PackedInt32Array([0, 0, 0]), 0)


func set_inventory(slots: PackedInt32Array, selected: int, rounds: PackedInt32Array, spare := 0) -> void:
	var loaded := -1
	for index in range(slot_panels.size()):
		slot_panels[index].add_theme_stylebox_override(
			"panel", active_slot_style if index == selected else inactive_slot_style)
		var dynamite := slots[index] == Catalog.Kind.DYNAMITE
		var pistol := slots[index] == Catalog.Kind.PISTOL
		slot_icons[index].kind = slots[index]
		slot_counts[index].visible = dynamite or pistol
		slot_counts[index].text = "∞" if dynamite else ("—" if rounds[index] < 0 else str(rounds[index]))
		# The selected pistol drives the gauge; otherwise the first one carried.
		if pistol and (loaded == -1 or index == selected):
			loaded = rounds[index]
	ammo_view.set_state(loaded, spare)


func _build_overlay() -> void:
	overlay = _layer()
	_shade(overlay, Color("#121314c9"))
	var center := _scroll_center(overlay)
	var menu := _card(center, 325)
	_label(menu, "Пауза", 36)
	_button(menu, "Продолжить", true).pressed.connect(func(): resume_requested.emit())
	_button(menu, "Настройки").pressed.connect(_open_settings)
	_button(menu, "Возродиться").pressed.connect(func(): respawn_requested.emit())
	_button(menu, "Выйти из комнаты").pressed.connect(func(): exit_requested.emit())


func _build_settings() -> void:
	settings_layer = _layer()
	_shade(settings_layer, Color("#121314"))
	var center := _scroll_center(settings_layer)
	var categories := _card(center, 325)
	settings_categories = categories.get_parent()
	_label(categories, "Настройки", 36)
	_button(categories, "Управление", true).pressed.connect(func():
		settings_categories.hide()
		controls_page.show())
	_button(categories, "Видео").pressed.connect(func():
		settings_categories.hide()
		video_page.show())
	_button(categories, "Назад").pressed.connect(_close_settings)

	var video := _card(center, 440)
	video_page = video.get_parent()
	_label(video, "Видео", 32)
	var fov_row := HBoxContainer.new()
	video.add_child(fov_row)
	var fov_caption := _label(fov_row, "Поле зрения (по вертикали)", 16, MUTED)
	fov_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fov_value = _label(fov_row, "77°", 16, ACCENT)
	fov_slider = HSlider.new()
	fov_slider.min_value = Player.MIN_FOV
	fov_slider.max_value = Player.MAX_FOV
	fov_slider.step = 1.0
	fov_slider.value = Player.DEFAULT_FOV
	fov_slider.custom_minimum_size.y = 25.0
	fov_slider.value_changed.connect(func(value: float):
		fov_value.text = "%d°" % int(value)
		fov_changed.emit(value))
	video.add_child(fov_slider)
	var fov_note := _label(video, "При прицеливании обзор сужается на %d°." % int(Player.SIGHT_ZOOM), 14, MUTED)
	fov_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_button(video, "По умолчанию (%d°)" % int(Player.DEFAULT_FOV)).pressed.connect(func():
		fov_slider.value = Player.DEFAULT_FOV)
	_button(video, "Назад").pressed.connect(_show_settings_categories)

	var menu := _card(center, 440)
	controls_page = menu.get_parent()
	_label(menu, "Управление", 32)
	var sensitivity_row := HBoxContainer.new()
	menu.add_child(sensitivity_row)
	var caption := _label(sensitivity_row, "Чувствительность мыши", 16, MUTED)
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sensitivity_value = _label(sensitivity_row, "3.0", 16, ACCENT)
	sensitivity_slider = HSlider.new()
	sensitivity_slider.min_value = 0.5
	sensitivity_slider.max_value = 6.0
	sensitivity_slider.step = 0.1
	sensitivity_slider.value = 3.0
	sensitivity_slider.custom_minimum_size.y = 25.0
	sensitivity_slider.value_changed.connect(func(value: float):
		sensitivity_value.text = "%.1f" % value
		sensitivity_changed.emit(value))
	menu.add_child(sensitivity_slider)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = 315
	binding_scroll = scroll
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	menu.add_child(scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(rows)
	for action: String in Controls.ACTIONS:
		var row := HBoxContainer.new()
		rows.add_child(row)
		_label(row, Controls.ACTIONS[action], 16).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var button := _button(row, "")
		button.custom_minimum_size.x = 150
		button.pressed.connect(_capture_binding.bind(action))
		binding_buttons[action] = button

	var status_row := HBoxContainer.new()
	menu.add_child(status_row)
	binding_status = _label(status_row, "", 15, ACCENT)
	binding_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	binding_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	binding_status.custom_minimum_size.y = 26
	binding_cancel = _button(status_row, "Отмена")
	binding_cancel.pressed.connect(_cancel_binding)
	_button(menu, "Восстановить назначения").pressed.connect(func(): bindings_reset.emit())
	_button(menu, "Назад").pressed.connect(_show_settings_categories)


func _open_settings() -> void:
	var focused := get_viewport().gui_get_focus_owner()
	if focused:
		focused.release_focus()
	_show_settings_categories()
	settings_layer.show()


func _close_settings() -> void:
	settings_layer.hide()
	_cancel_binding()


func _show_settings_categories() -> void:
	_cancel_binding()
	controls_page.hide()
	video_page.hide()
	settings_categories.show()


func _capture_binding(action: String) -> void:
	binding_action = action
	binding_cancel.show()
	binding_status.text = "Нажми клавишу, кнопку мыши или прокрути колесо"


func _cancel_binding() -> void:
	binding_action = ""
	binding_status.text = ""
	binding_cancel.hide()


func handle_settings_input(event: InputEvent) -> bool:
	if not settings_layer.visible:
		return false
	if binding_action.is_empty():
		if not event.is_action_pressed("ui_cancel"):
			return false
		if controls_page.visible or video_page.visible:
			_show_settings_categories()
		else:
			_close_settings()
		return true
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT \
			and binding_cancel.get_global_rect().has_point(event.position):
		return false
	var code := Controls.event_code(event)
	if code == 0:
		return false
	if event.is_pressed() and not event.is_echo():
		var error := Controls.conflict(binding_action, code)
		if error.is_empty():
			var action := binding_action
			Controls.assign(action, code)
			refresh_bindings()
			binding_changed.emit(action, code)
		else:
			show_settings_error(error)
	return true


func show_settings_error(message: String) -> void:
	binding_status.text = message


func refresh_bindings() -> void:
	_cancel_binding()
	for action: String in binding_buttons:
		binding_buttons[action].text = Controls.binding_text(action)
	for index in range(slot_keys.size()):
		slot_keys[index].text = Controls.binding_text("inventory_slot_%d" % (index + 1))
		slot_keys[index].tooltip_text = slot_keys[index].text
	controls_hint.text = "%s — слоты   /   %s — действие с предметом\n%s — прицел   /   %s — перезарядка" % [
		" · ".join([Controls.binding_text("inventory_slot_1"), Controls.binding_text("inventory_slot_2"),
			Controls.binding_text("inventory_slot_3")]),
		Controls.binding_text("inventory_throw"), Controls.binding_text("weapon_aim"),
		Controls.binding_text("weapon_reload"),
	]


func set_fov(value: float) -> void:
	fov_slider.set_value_no_signal(value)
	fov_value.text = "%d°" % int(value)


func set_sensitivity(value: float) -> void:
	sensitivity_slider.set_value_no_signal(value)
	sensitivity_value.text = "%.1f" % value


func _request_join() -> void:
	if not join_button.disabled:
		join_requested.emit(_selected_room(), selected_color)


func _request_direct() -> void:
	if direct_row.visible and not direct_button.disabled:
		direct_requested.emit(direct_address.text.strip_edges(), selected_color)


func _layer() -> Control:
	var root := Control.new()
	add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return root


# Centers content while it fits and scrolls it once the window is too small.
func _scroll_center(parent: Control) -> CenterContainer:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	parent.add_child(scroll)
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(center)
	return center


func _relayout() -> void:
	var area := get_viewport().get_visible_rect().size
	var room := maxf(220.0, area.x - 2.0 * EDGE - 52.0)
	for column: Control in cards:
		column.custom_minimum_size.x = minf(cards[column], room)
	var preview_width := minf(360.0, room)
	preview_view.custom_minimum_size = Vector2(preview_width, preview_width * 318.0 / 360.0)
	# Measure the side-by-side layout and stack the cards when it would not fit.
	menu_columns.vertical = false
	menu_columns.vertical = menu_columns.get_combined_minimum_size().x > area.x - 8.0
	# The bindings list gives up height first so the buttons below stay on screen.
	binding_scroll.custom_minimum_size.y = clampf(area.y - 420.0, 140.0, 315.0)
	for button: Button in binding_buttons.values():
		button.custom_minimum_size.x = 150.0 if room >= 400.0 else 110.0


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
	cards[column] = width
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
	button.add_theme_stylebox_override("hover", _style(Color("#bbcec8") if primary else Color("#343d3d"), ACCENT))
	button.add_theme_stylebox_override("pressed", _style(ACCENT, ACCENT))
	button.add_theme_stylebox_override("hover_pressed", _style(Color("#bbcec8"), ACCENT))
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
