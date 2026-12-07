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
signal touch_settings_changed(look_sensitivity: float, button_scale: float, opacity: float)
signal audio_changed(master: float, effects: float)
signal third_person_changed(enabled: bool)
signal nickname_submitted(text: String)
signal theme_changed(theme_id: String)

const LanDiscovery := preload("res://game/network/lan_discovery.gd")
const Catalog := preload("res://game/items/item_catalog.gd")
const Inventory := preload("res://game/items/room_inventory.gd")
const Controls := preload("res://game/ui/room_controls.gd")
const SLOT_SIZE := 46.0
const SLOT_GAP := 8
const RoomChatView := preload("res://game/ui/room_chat_view.gd")
const Models := preload("res://game/player/models.gd")
const AmmoGauge := preload("res://game/ui/ammo_gauge.gd")
const ItemIcon := preload("res://game/ui/item_icon.gd")
const TouchControls := preload("res://game/ui/touch_controls.gd")
const MobileTheme := preload("res://game/ui/mobile_theme.gd")
const BodyStatus := preload("res://game/ui/body_status.gd")
const RoomSound := preload("res://game/audio/room_sound.gd")
const Profile := preload("res://game/session/profile.gd")
const Interfaces := preload("res://game/network/lan_interfaces.gd")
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
var ammo_gauge: AmmoGauge
var slot_panels: Array[Panel] = []
var slot_icons: Array[ItemIcon] = []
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
var video_page: Control
var fov_slider: HSlider
var fov_value: Label
var binding_status: Label
var binding_cancel: Button
var binding_buttons: Dictionary[String, Button] = {}
var binding_action := ""
var controls_hint: Label
var menu_columns: BoxContainer
var scroll_centers: Array[CenterContainer] = []
# Touch controls exist only on touch devices; desktop keeps the HUD as before.
var touch: TouchControls
var touch_page: Control
var touch_look_slider: HSlider
var touch_scale_slider: HSlider
var touch_opacity_slider: HSlider
var touch_look_value: Label
var touch_scale_value: Label
var touch_opacity_value: Label
var touch_category: Button
var body_status: BodyStatus
var audio_page: Control
var master_slider: HSlider
var effects_slider: HSlider
var master_value: Label
var effects_value: Label
var third_person_toggle: CheckButton
var loading_layer: Control
var loading_bar: ProgressBar
var loading_text: Label
var profile_page: Control
var nickname_edit: LineEdit
var nickname_status: Label
var address_rows: VBoxContainer
var menu_name: Label
var cards: Array[VBoxContainer] = []
var mobile_theme := MobileTheme.DEFAULT_THEME
var theme_buttons: Dictionary[String, Button] = {}
var preview_view: SubViewportContainer


func _ready() -> void:
	_build_menu()
	_build_hud()
	_build_overlay()
	_build_settings()
	_build_loading()
	_choose_color(0)
	set_rooms([])
	show_menu()
	get_viewport().size_changed.connect(_fit_layout)
	if Controls.touch_supported():
		enable_touch()
	_fit_layout.call_deferred()


func _process(delta: float) -> void:
	if main_menu.visible and preview_model:
		preview_model.rotate_y(delta * 0.48)
	if touch:
		_avoid_keyboard()


# Adds the on-screen controls, the touch settings page and the mobile HUD
# layout. Called on touch devices at startup; tests call it directly.
func enable_touch() -> void:
	if touch:
		return
	touch = TouchControls.new()
	touch.hotbar = hotbar
	touch.status_panel = body_status
	body_status.expanded_scale = 0.58
	body_status.list_width = 210.0
	body_status.set_expanded(body_status.expanded)
	hud.add_child(touch)
	for button: Button in theme_buttons.values():
		button.get_parent().show()
	set_mobile_theme(mobile_theme)
	touch_category.show()
	direct_address.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_URL
	chat_view.entry.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_DEFAULT
	refresh_bindings()
	_fit_layout()


# Lift the focused text field above the on-screen keyboard.
func _avoid_keyboard() -> void:
	var lift := 0.0
	var keyboard := DisplayServer.virtual_keyboard_get_height() if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD) else 0
	var focused := get_viewport().gui_get_focus_owner() as LineEdit
	if keyboard > 0 and focused and focused.is_visible_in_tree() and focused != chat_view.entry:
		var view := get_viewport().get_visible_rect().size
		var window := Vector2(DisplayServer.window_get_size())
		var covered := float(keyboard) * (view.y / maxf(1.0, window.y))
		var bottom := focused.get_global_rect().end.y - main_menu.position.y
		lift = clampf(bottom + 12.0 - (view.y - covered), 0.0, covered)
	if not is_equal_approx(main_menu.position.y, -lift):
		main_menu.position.y = -lift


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
	body_status.visible = not paused
	ammo_gauge.visible = not paused and ammo_gauge.magazine_count() > 0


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


# Menus fill the window at any aspect ratio. A narrow window stacks the menu
# blocks and every page scrolls when it does not fit, so buttons stay reachable.
func _fit_layout() -> void:
	if not menu_columns:
		return
	var width := get_viewport().get_visible_rect().size.x
	var needed := 24.0 + float(menu_columns.get_theme_constant("separation"))
	for child in menu_columns.get_children():
		needed += (child as Control).get_combined_minimum_size().x
	var stack := width < needed or touch != null
	if menu_columns.vertical != stack:
		menu_columns.vertical = stack
	if touch:
		_fit_mobile_menus()
	for center in scroll_centers:
		_fit_center(center)
	_fit_hud()


# On touch screens the HUD keeps clear of the controls and the safe area:
# slots stay bottom centre above the system bar, the magazines move to the
# top-right corner under the pause and chat buttons.
func _fit_hud() -> void:
	if not touch:
		return
	touch.layout()
	var view := get_viewport().get_visible_rect().size
	var safe := touch.safe_rect()
	var bottom_inset := view.y - safe.end.y
	var width := SLOT_SIZE * Inventory.SLOT_COUNT + SLOT_GAP * (Inventory.SLOT_COUNT - 1)
	var gap: Vector2 = touch.bottom_gap(SLOT_SIZE + 20.0 + 10.0)
	var middle := safe.get_center().x
	if gap.y - gap.x >= width + 16.0:
		# Bottom centre when it fits, else centred in the free span.
		middle = clampf(middle, gap.x + 8.0 + width / 2.0, gap.y - 8.0 - width / 2.0)
		hotbar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		hotbar.offset_top = -20.0 - SLOT_SIZE - bottom_inset
		hotbar.offset_bottom = -20.0 - bottom_inset
	else:
		# Narrow screens: no room between the thumbs, so the slots go to the top.
		hotbar.set_anchors_preset(Control.PRESET_CENTER_TOP)
		hotbar.offset_top = touch.top_row_bottom() - TouchControls.TOP_ROW + 10.0
		hotbar.offset_bottom = hotbar.offset_top + SLOT_SIZE
	hotbar.offset_left = middle - view.x * 0.5 - width / 2.0
	hotbar.offset_right = hotbar.offset_left + width
	_place_status()
	_place_magazines()


func _fit_center(center: CenterContainer) -> void:
	var scroll := center.get_parent() as ScrollContainer
	if scroll:
		center.custom_minimum_size = scroll.size


func _scroll_center(parent: Control) -> CenterContainer:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.follow_focus = true
	parent.add_child(scroll)
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	scroll.add_child(center)
	scroll.resized.connect(_fit_center.bind(center))
	scroll_centers.append(center)
	return center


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
			direct_address.grab_focus()
			if touch:
				direct_address.edit())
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

	var gallery := _card(columns, 340)
	_label(gallery, "Пилот", 20)
	_build_preview(gallery)
	_label(gallery, "Версия %s" % LanDiscovery.game_version(), 14, MUTED)
	menu_name = _label(gallery, "", 14, MUTED)
	controls_hint = _label(gallery, "", 15, MUTED)
	controls_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func _build_preview(parent: Container) -> void:
	var view := SubViewportContainer.new()
	preview_view = view
	view.custom_minimum_size = Vector2(340, 300)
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
	body_status = BodyStatus.new()
	hud.add_child(body_status)
	body_status.resized.connect(_place_status)
	_place_status.call_deferred()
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
	ammo_gauge = AmmoGauge.new()
	hud.add_child(ammo_gauge)
	ammo_gauge.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	ammo_gauge.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	ammo_gauge.grow_vertical = Control.GROW_DIRECTION_BEGIN
	set_magazines(-1, PackedInt32Array())


# The body panel takes the top-left corner; the chat starts right below it.
func _place_status() -> void:
	var corner := status_corner()
	if touch and body_status.expanded:
		# On narrow phones the slots sit at the top; open the panel below them.
		var hot := Rect2(hotbar.position, hotbar.size)
		if Rect2(corner, body_status.size).intersects(hot.grow(6.0)):
			corner.y = hot.end.y + 10.0
	body_status.position = corner
	chat_view.position = Vector2(corner.x, corner.y + body_status.size.y + 10.0)


func status_corner() -> Vector2:
	if touch:
		return touch.safe_rect().position + Vector2(20, 20)
	return Vector2(20, 20)


# Phones: menus fill the safe area, cards take the safe width up to a
# comfortable maximum, and the pilot preview shrinks to leave room.
func _fit_mobile_menus() -> void:
	var safe := touch.safe_rect()
	for layer in [main_menu, overlay, settings_layer, loading_layer]:
		layer.set_anchors_preset(Control.PRESET_TOP_LEFT)
		layer.position = safe.position
		layer.size = safe.size
	var width := clampf(safe.size.x - 2.0 * MobileTheme.CARD_MARGIN - 32.0, 280.0, 640.0)
	for column in cards:
		column.custom_minimum_size.x = width
	if preview_view:
		preview_view.custom_minimum_size = Vector2(minf(width, 340.0), clampf(safe.size.y * 0.28, 140.0, 260.0))
	for center in scroll_centers:
		_fit_center(center)


func set_mobile_theme(theme_id: String) -> void:
	mobile_theme = theme_id if MobileTheme.valid(theme_id) else MobileTheme.DEFAULT_THEME
	for id: String in theme_buttons:
		theme_buttons[id].set_pressed_no_signal(id == mobile_theme)
	if not touch:
		return
	var colors := MobileTheme.theme_of(mobile_theme)
	for layer in [main_menu, overlay, settings_layer, loading_layer]:
		MobileTheme.apply(layer, colors)
	chat_view.set_meta("mobile_skip", true)
	_fit_layout()


func set_body_expanded(value: bool) -> void:
	body_status.set_expanded(value)
	_place_status()


func set_magazines(loaded: int, spares: PackedInt32Array) -> void:
	ammo_gauge.set_magazines(loaded, spares)
	_place_magazines()


func _place_magazines() -> void:
	if touch:
		var view := get_viewport().get_visible_rect().size
		var safe := touch.safe_rect()
		ammo_gauge.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		ammo_gauge.offset_right = safe.end.x - view.x - 28.0
		ammo_gauge.offset_left = ammo_gauge.offset_right - ammo_gauge.custom_minimum_size.x
		ammo_gauge.offset_top = touch.top_row_bottom()
		ammo_gauge.offset_bottom = ammo_gauge.offset_top + ammo_gauge.custom_minimum_size.y
		return
	# Keep the gauge pinned to the bottom-right corner whatever its width.
	ammo_gauge.offset_right = -28.0
	ammo_gauge.offset_bottom = -22.0
	ammo_gauge.offset_left = -28.0 - ammo_gauge.custom_minimum_size.x
	ammo_gauge.offset_top = -22.0 - ammo_gauge.custom_minimum_size.y


func _build_hotbar() -> void:
	inactive_slot_style = _style(Color("#1b1e20e0"), Color("#5a6366"))
	# A bright inner edge with a dark halo keeps the selection visible on light and dark scenes.
	active_slot_style = _style(Color("#2c3533f0"), Color("#f4f7f6"))
	active_slot_style.set_border_width_all(2)
	active_slot_style.shadow_color = Color("#000000c0")
	active_slot_style.shadow_size = 3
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
		# Leave the top-left corner to the key label and the bottom-right to the count.
		icon.position = Vector2(6, 14)
		icon.size = ItemIcon.BOX
		slot_icons.append(icon)
		var count := Label.new()
		count.text = "∞"
		count.position = Vector2(27, 29)
		count.size = Vector2(16, 14)
		count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		count.add_theme_font_size_override("font_size", 12)
		count.add_theme_color_override("font_color", TEXT)
		count.add_theme_color_override("font_outline_color", INK)
		count.add_theme_constant_override("outline_size", 3)
		count.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(count)
		slot_counts.append(count)
	set_inventory(PackedInt32Array([0, 0, 0]), 0, PackedInt32Array([0, 0, 0]))


func set_inventory(slots: PackedInt32Array, selected: int, rounds: PackedInt32Array) -> void:
	for index in range(slot_panels.size()):
		slot_panels[index].add_theme_stylebox_override(
			"panel", active_slot_style if index == selected else inactive_slot_style)
		var dynamite := slots[index] == Catalog.Kind.DYNAMITE
		var pistol := slots[index] == Catalog.Kind.PISTOL
		slot_icons[index].set_kind(slots[index])
		slot_icons[index].visible = slots[index] != 0
		slot_counts[index].visible = dynamite or pistol
		slot_counts[index].text = "∞" if dynamite else ("—" if rounds[index] < 0 else str(rounds[index]))
	if touch and selected >= 0 and selected < slots.size():
		touch.set_item(slots[selected])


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
	touch_category = _button(categories, "Сенсорное управление")
	touch_category.hide()
	touch_category.pressed.connect(func():
		settings_categories.hide()
		touch_page.show())
	_button(categories, "Звук").pressed.connect(func():
		settings_categories.hide()
		audio_page.show())
	_button(categories, "Профиль и сеть").pressed.connect(func():
		settings_categories.hide()
		refresh_addresses()
		profile_page.show())
	_button(categories, "Назад").pressed.connect(_close_settings)

	var touch_card := _card(center, 440)
	touch_page = touch_card.get_parent()
	_label(touch_card, "Сенсорное управление", 32)
	var look := _slider_row(touch_card, "Чувствительность обзора", 0.5, 6.0, 0.1)
	touch_look_slider = look[0]
	touch_look_value = look[1]
	var scale := _slider_row(touch_card, "Размер кнопок", TouchControls.MIN_SCALE, TouchControls.MAX_SCALE, 0.05)
	touch_scale_slider = scale[0]
	touch_scale_value = scale[1]
	var fade := _slider_row(touch_card, "Непрозрачность кнопок", 0.15, 1.0, 0.05)
	touch_opacity_slider = fade[0]
	touch_opacity_value = fade[1]
	for slider: HSlider in [touch_look_slider, touch_scale_slider, touch_opacity_slider]:
		slider.value_changed.connect(func(_value: float):
			_show_touch_values()
			touch_settings_changed.emit(touch_look_slider.value, touch_scale_slider.value, touch_opacity_slider.value))
	_label(touch_card, "Цветовая тема", 16, MUTED)
	var themes := HFlowContainer.new()
	themes.add_theme_constant_override("h_separation", 10)
	themes.add_theme_constant_override("v_separation", 10)
	touch_card.add_child(themes)
	for entry: Dictionary in MobileTheme.THEMES:
		var choice := _button(themes, entry.name)
		choice.toggle_mode = true
		choice.custom_minimum_size.x = 150
		var id: String = entry.id
		choice.pressed.connect(func():
			set_mobile_theme(id)
			theme_changed.emit(id))
		theme_buttons[id] = choice
	_label(touch_card, "Левый палец — джойстик движения, правая часть экрана — обзор.\nБег, присед и прицел включаются и выключаются касанием.", 14, MUTED).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_button(touch_card, "Назад").pressed.connect(_show_settings_categories)

	var video := _card(center, 440)
	video_page = video.get_parent()
	_label(video, "Видео", 32)
	var fov_row := HBoxContainer.new()
	video.add_child(fov_row)
	var fov_caption := _label(fov_row, "Поле зрения (по вертикали)", 16, MUTED)
	fov_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fov_value = _label(fov_row, "77°", 16, ACCENT)
	fov_slider = HSlider.new()
	fov_slider.min_value = 37.0
	fov_slider.max_value = 117.0
	fov_slider.step = 1.0
	fov_slider.value = 77.0
	fov_slider.custom_minimum_size.y = 25.0
	fov_slider.value_changed.connect(func(value: float):
		fov_value.text = "%d°" % int(value)
		fov_changed.emit(value))
	video.add_child(fov_slider)
	_label(video, "При прицеливании обзор сужается на 9°.", 14, MUTED)
	third_person_toggle = CheckButton.new()
	third_person_toggle.text = "Вид от третьего лица"
	third_person_toggle.add_theme_font_size_override("font_size", 16)
	third_person_toggle.toggled.connect(func(enabled: bool): third_person_changed.emit(enabled))
	video.add_child(third_person_toggle)

	var audio := _card(center, 440)
	audio_page = audio.get_parent()
	_label(audio, "Звук", 32)
	var master := _slider_row_audio(audio, "Общая громкость")
	master_slider = master[0]
	master_value = master[1]
	var effects := _slider_row_audio(audio, "Эффекты")
	effects_slider = effects[0]
	effects_value = effects[1]
	for slider: HSlider in [master_slider, effects_slider]:
		slider.value_changed.connect(func(_value: float):
			_show_audio_values()
			audio_changed.emit(master_slider.value, effects_slider.value))
	_button(audio, "Назад").pressed.connect(_show_settings_categories)

	var profile := _card(center, 440)
	profile_page = profile.get_parent()
	_label(profile, "Профиль и сеть", 32)
	_label(profile, "Имя игрока", 16, MUTED)
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 8)
	profile.add_child(name_row)
	nickname_edit = LineEdit.new()
	nickname_edit.max_length = Profile.MAX_LENGTH
	nickname_edit.placeholder_text = "Хост или Гость по умолчанию"
	nickname_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nickname_edit.add_theme_stylebox_override("normal", _style(INK, BORDER))
	nickname_edit.text_submitted.connect(func(text: String): nickname_submitted.emit(text))
	name_row.add_child(nickname_edit)
	_button(name_row, "Сохранить").pressed.connect(func(): nickname_submitted.emit(nickname_edit.text))
	nickname_status = _label(profile, "Имя видно второму игроку над головой и в чате.", 14, MUTED)
	nickname_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label(profile, "Мои IP-адреса для прямого входа", 16, MUTED)
	address_rows = VBoxContainer.new()
	address_rows.add_theme_constant_override("separation", 6)
	profile.add_child(address_rows)
	_button(profile, "Обновить адреса").pressed.connect(refresh_addresses)
	_button(profile, "Назад").pressed.connect(_show_settings_categories)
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
	touch_page.hide()
	audio_page.hide()
	profile_page.hide()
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
		if controls_page.visible or video_page.visible or touch_page.visible or audio_page.visible or profile_page.visible:
			_show_settings_categories()
		else:
			_close_settings()
		return true
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT \
			and binding_cancel.get_global_rect().has_point(event.position):
		return false
	# A tap on a touch screen also arrives as an emulated left click; let it
	# reach the buttons instead of binding the left mouse button.
	if event is InputEventMouse and event.device == InputEvent.DEVICE_ID_EMULATION:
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
	if third_person_toggle:
		set_third_person(third_person_toggle.button_pressed)
	if touch:
		controls_hint.text = "Левый джойстик — движение, правая часть экрана — обзор.\nКасание слота выбирает предмет."
		return
	controls_hint.text = "%s — слоты   /   %s — действие с предметом\n%s — прицел   /   %s — перезарядка\n%s — вид от 3-го лица   /   %s — состояние тела" % [
		" · ".join([Controls.binding_text("inventory_slot_1"), Controls.binding_text("inventory_slot_2"),
			Controls.binding_text("inventory_slot_3")]),
		Controls.binding_text("inventory_throw"), Controls.binding_text("weapon_aim"),
		Controls.binding_text("weapon_reload"), Controls.binding_text("camera_toggle"),
		Controls.binding_text("body_status"),
	]


func set_audio(master: float, effects: float) -> void:
	master_slider.set_value_no_signal(master)
	effects_slider.set_value_no_signal(effects)
	_show_audio_values()


func _show_audio_values() -> void:
	master_value.text = "%d%%" % roundi(master_slider.value * 100.0)
	effects_value.text = "%d%%" % roundi(effects_slider.value * 100.0)


func set_nickname(value: String) -> void:
	nickname_edit.text = value
	nickname_status.text = "Сохранено: %s. Имя видно второму игроку над головой и в чате." % (value if not value.is_empty() else "имя по умолчанию")
	nickname_status.add_theme_color_override("font_color", MUTED)
	if menu_name:
		menu_name.text = "Имя: %s" % (value if not value.is_empty() else "по умолчанию (Хост / Гость)")


func show_nickname_error(message: String) -> void:
	nickname_status.text = message
	nickname_status.add_theme_color_override("font_color", Color("#e7a07a"))


# One row per local IPv4 address with a copy button.
func refresh_addresses(addresses := PackedStringArray()) -> void:
	if addresses.is_empty():
		addresses = Interfaces.ipv4_addresses()
	for child in address_rows.get_children():
		address_rows.remove_child(child)
		child.queue_free()
	var rows := Profile.address_rows(addresses)
	if rows.is_empty():
		_label(address_rows, "Сетевые адаптеры не найдены", 15, MUTED)
		return
	for row: Dictionary in rows:
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 8)
		address_rows.add_child(line)
		var text := _label(line, "%s   ·   %s" % [row.address, row.kind], 16)
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var copy := _button(line, "Копировать")
		var address: String = row.address
		copy.pressed.connect(func():
			DisplayServer.clipboard_set(address)
			copy.text = "Скопировано")


func set_third_person(enabled: bool) -> void:
	third_person_toggle.set_pressed_no_signal(enabled)
	third_person_toggle.text = "Вид от третьего лица (%s)" % Controls.binding_text("camera_toggle")


func _slider_row_audio(parent: Container, caption: String) -> Array:
	var row := HBoxContainer.new()
	parent.add_child(row)
	_label(row, caption, 16, MUTED).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var value := _label(row, "100%", 16, ACCENT)
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.05
	slider.value = 1.0
	slider.custom_minimum_size.y = 30.0
	parent.add_child(slider)
	return [slider, value]


func _build_loading() -> void:
	loading_layer = _layer()
	_shade(loading_layer, Color("#121314"))
	var center := CenterContainer.new()
	loading_layer.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = 320
	column.add_theme_constant_override("separation", 12)
	center.add_child(column)
	_label(column, "Подготовка комнаты", 26)
	loading_text = _label(column, "", 15, MUTED)
	loading_bar = ProgressBar.new()
	loading_bar.min_value = 0.0
	loading_bar.max_value = 1.0
	loading_bar.show_percentage = false
	loading_bar.custom_minimum_size.y = 10.0
	var fill := StyleBoxFlat.new()
	fill.bg_color = ACCENT
	fill.set_corner_radius_all(4)
	var back := StyleBoxFlat.new()
	back.bg_color = INK
	back.set_corner_radius_all(4)
	loading_bar.add_theme_stylebox_override("fill", fill)
	loading_bar.add_theme_stylebox_override("background", back)
	column.add_child(loading_bar)
	loading_layer.hide()


func show_loading(fraction: float, text: String) -> void:
	loading_layer.show()
	loading_bar.value = fraction
	loading_text.text = text


func hide_loading() -> void:
	loading_layer.hide()


func set_fov(value: float) -> void:
	fov_slider.set_value_no_signal(value)
	fov_value.text = "%d°" % int(value)


func set_touch_settings(look_sensitivity: float, button_scale: float, opacity: float) -> void:
	touch_look_slider.set_value_no_signal(look_sensitivity)
	touch_scale_slider.set_value_no_signal(button_scale)
	touch_opacity_slider.set_value_no_signal(opacity)
	_show_touch_values()
	if touch:
		touch.configure(button_scale, opacity)
		_fit_hud()


func _show_touch_values() -> void:
	touch_look_value.text = "%.1f" % touch_look_slider.value
	touch_scale_value.text = "%d%%" % roundi(touch_scale_slider.value * 100.0)
	touch_opacity_value.text = "%d%%" % roundi(touch_opacity_slider.value * 100.0)


func _slider_row(parent: Container, caption: String, low: float, high: float, step: float) -> Array:
	var row := HBoxContainer.new()
	parent.add_child(row)
	_label(row, caption, 16, MUTED).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var value := _label(row, "", 16, ACCENT)
	var slider := HSlider.new()
	slider.min_value = low
	slider.max_value = high
	slider.step = step
	slider.custom_minimum_size.y = 36.0
	parent.add_child(slider)
	return [slider, value]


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


func _shade(parent: Control, color: Color) -> void:
	var shade := ColorRect.new()
	shade.color = color
	shade.set_meta("shade", "overlay" if color.a < 0.99 else "solid")
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _card(parent: Container, width: float) -> VBoxContainer:
	var panel := PanelContainer.new()
	var style := _style(PANEL, BORDER)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, 25.0)
	panel.add_theme_stylebox_override("panel", style)
	panel.set_meta("card", true)
	parent.add_child(panel)
	var column := VBoxContainer.new()
	column.set_meta("card_column", true)
	cards.append(column)
	column.custom_minimum_size.x = width
	column.add_theme_constant_override("separation", 11)
	panel.add_child(column)
	return column


func _label(parent: Container, value: String, size: int, color := TEXT) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.set_meta("role", "accent" if color == ACCENT else "muted" if color == MUTED else "text")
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
	button.pressed.connect(func(): RoomSound.ui_click())
	button.set_meta("primary", primary)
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
