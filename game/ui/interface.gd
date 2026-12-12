extends CanvasLayer

signal host_requested(color_id: int, map_id: String, max_players: int, infinite_magazines: bool)
signal join_requested(room_id: String, color_id: int)
signal direct_requested(address: String, color_id: int)
signal cancel_requested
signal resume_requested
signal respawn_requested
signal room_refresh_requested
signal exit_requested
signal sensitivity_changed(value: float)
signal fov_changed(value: float)
signal camera_shake_changed(value: float)
signal graphics_changed(preset: int)
signal binding_changed(action: String, code: int)
signal bindings_reset
signal touch_layout_changed(value: Dictionary)
signal touch_settings_changed(look_sensitivity: float, button_scale: float, opacity: float)
signal audio_changed(master: float, effects: float)
signal third_person_changed(enabled: bool)
signal nickname_submitted(text: String)
signal theme_changed(theme_id: String)
signal loadout_changed(value: Dictionary)
signal appearance_changed(color_id: int, headgear: int, avatar: int)

const Maps := preload("res://game/maps/map_catalog.gd")
const RoomRules := preload("res://game/session/room_rules.gd")
const LanDiscovery := preload("res://game/network/lan_discovery.gd")
const Catalog := preload("res://game/items/item_catalog.gd")
const Inventory := preload("res://game/items/room_inventory.gd")
const Controls := preload("res://game/ui/room_controls.gd")
const Deck := preload("res://game/ui/menu_deck.gd")
const MenuSkin := preload("res://game/ui/menu_chrome.gd")
const Graphics := preload("res://game/ui/render_quality.gd")
const SLOT_SIZE := 46.0
const SLOT_GAP := 8
const RoomChatView := preload("res://game/ui/room_chat_view.gd")
const Models := preload("res://game/player/models.gd")
const AmmoGauge := preload("res://game/ui/ammo_gauge.gd")
const ItemIcon := preload("res://game/ui/item_icon.gd")
const MobileInterface := preload("res://game/mobile/mobile_interface.gd")
const TouchControls := preload("res://game/mobile/touch_controls.gd")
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
var selected_headgear := 0
var selected_avatar := 0
var selected_loadout := Catalog.DEFAULT_LOADOUT.duplicate()
var deck: Deck
var settings_scroll: ScrollContainer
var settings_docked := false
var rooms_snapshot: Array = []
var settings_entries: Array[Control] = []
var ears_toggle: CheckButton
var color_buttons: Array[Button] = []
var preview: Node3D
var preview_model: Node3D
var main_menu: Control
var overlay: Control
var hud: Control
var room_list: ItemList
var room_refresh: Button
var room_scan_state := LanDiscovery.ScanState.SEARCHING
var aim_dot: Panel
var hit_indicator: Control
var hit_fade: Tween
var hotbar: HBoxContainer
var ammo_gauge: AmmoGauge
var healing_panel: PanelContainer
var healing_bar: ProgressBar
var score_panel: PanelContainer
var score_names: Array[Label] = []
var score_counts: Array[Label] = []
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
var host_setup: Control
var host_card: PanelContainer
var host_map: OptionButton
var host_map_hint: Label
var host_capacity: LineEdit
var host_bot_count: OptionButton
var host_bot_skill: OptionButton
var host_open_slots: Label
var host_art := TextureRect.new()
var host_thumbnail := TextureRect.new()
var host_unlimited: CheckButton
var host_mode: OptionButton
var host_rule_buttons: Dictionary[String, CheckButton] = {}
var host_regular_capacity := 2
var host_team_hint: Label
var host_grid: GridContainer
var host_confirm: Button
var host_cancel: Button
var join_button: Button
var cancel_button: Button
var sensitivity_slider: HSlider
var sensitivity_value: Label
var settings_layer: Control
var settings_categories: Control
var controls_page: Control
var video_page: Control
var quality_options: OptionButton
var quality_caption: Label
var fov_slider: HSlider
var fov_value: Label
var camera_shake_slider: HSlider
var camera_shake_value: Label
var binding_status: Label
var binding_cancel: Button
var binding_buttons: Dictionary[String, Button] = {}
var binding_action := ""
var controls_hint: Label
var menu_columns: BoxContainer
var scroll_centers: Array[CenterContainer] = []
# Phone layer (game/mobile/). Null on PC, where the desktop HUD and key/mouse
# controls are used as they are; gameplay is the same code on both.
var mobile: MobileInterface
# Touch controls of the phone layer, kept here for the session code.
var touch: TouchControls
var settings_center: CenterContainer
var settings_category_list: VBoxContainer
var video_category: Button
var settings_pages: Array[Control] = []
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
var mobile_theme := "ocean"
var touch_values := [-1.0, -1.0, -1.0]
var preview_view: SubViewportContainer


func _ready() -> void:
	_build_menu()
	_build_hud()
	_build_overlay()
	_build_settings()
	_connect_settings_deck()
	_build_loading()
	_choose_color(0)
	set_rooms([])
	show_menu()
	get_viewport().size_changed.connect(_fit_layout)
	if Controls.touch_preview():
		Input.emulate_touch_from_mouse = true
	if Controls.touch_supported():
		enable_touch()
	_fit_layout.call_deferred()


# Adds the phone layer: on-screen controls, the touch settings page and the
# phone layout. Called on touch devices at startup; tests call it directly.
func enable_touch() -> void:
	if mobile:
		return
	mobile = MobileInterface.attach(self)
	touch = mobile.touch
	if touch_values[0] >= 0.0:
		mobile.set_touch_settings(touch_values[0], touch_values[1], touch_values[2])
	mobile.set_theme(mobile_theme)
	mobile_theme = mobile.theme_id
	deck.is_touch = true
	deck.settings_nav[0].text = "Видео"
	deck.add_settings_choice("Сенсорное", _show_docked_page.bind(mobile.page))
	_restyle_settings()
	refresh_bindings()
	_fit_layout()


func menu_layers() -> Array[Control]:
	return [main_menu, overlay, settings_layer, loading_layer]


func show_menu(message := "") -> void:
	close_host_setup()
	_close_settings()
	main_menu.show()
	hud.hide()
	overlay.hide()
	set_linking(false, message)


func set_linking(linking: bool, message: String) -> void:
	status.text = message
	status.visible = not message.is_empty()
	deck.set_linking(linking)
	linking_room = linking
	host_button.disabled = linking
	room_refresh.disabled = linking
	if ears_toggle:
		ears_toggle.disabled = linking
	direct_toggle.disabled = linking
	direct_row.visible = not linking and direct_toggle.button_pressed
	direct_address.editable = not linking
	_update_join_button()
	cancel_button.visible = linking
	for button in color_buttons + deck.headgear_buttons + deck.avatar_buttons:
		button.disabled = linking


func set_rooms(rooms: Array) -> void:
	rooms_snapshot = rooms.duplicate(true)
	var selected := _selected_room()
	var scrollbar := room_list.get_v_scroll_bar()
	var scroll := scrollbar.value
	room_list.clear()
	if rooms.is_empty():
		_show_room_placeholder()
	else:
		rooms.sort_custom(func(a: Dictionary, b: Dictionary):
			if a.seats != b.seats:
				return a.seats < b.seats
			if a.name != b.name:
				return a.name.naturalnocasecmp_to(b.name) < 0
			return a.id < b.id)
		for room: Dictionary in rooms:
			var compatible: bool = LanDiscovery.is_compatible(room.version)
			var capacity := int(room.get("max_players", 2))
			var title := "%s   /   %d/%d" % [room.name, room.seats, capacity]
			if not compatible:
				title += "   /   v%s (несовместима)" % LanDiscovery.release_label(room.version)
			var index := room_list.add_item(title)
			room_list.set_item_metadata(index, room.id)
			room_list.set_item_disabled(index, room.seats >= capacity or not compatible)
			if room.id == selected and compatible and room.seats < capacity:
				room_list.select(index)
		room_list.force_update_list_size()
		scrollbar.value = scroll
	_update_join_button()
	deck.show_rooms(rooms_snapshot, _selected_room(), _empty_room_text())


func set_room_scan_state(state: int) -> void:
	room_scan_state = state
	room_refresh.text = "Ищем…" if state == LanDiscovery.ScanState.SEARCHING else "Обновить"
	if room_list.item_count == 0 or (room_list.item_count == 1 and room_list.get_item_metadata(0) == null):
		_show_room_placeholder()
		deck.placeholder.text = _empty_room_text()


func _empty_room_text() -> String:
	var message := "Нет доступных серверов"
	if room_scan_state == LanDiscovery.ScanState.SEARCHING:
		message = "Ищем комнаты…"
	elif room_scan_state == LanDiscovery.ScanState.FAILED:
		message = "Ошибка поиска комнат"
	return message


func _show_room_placeholder() -> void:
	var message := _empty_room_text()
	if room_list.item_count == 0:
		room_list.add_item(message, null, false)
		room_list.set_item_custom_fg_color(0, MUTED)
	else:
		room_list.set_item_text(0, message)


func _selected_room() -> String:
	var selection := room_list.get_selected_items()
	if selection.is_empty():
		return ""
	return str(room_list.get_item_metadata(selection[0]))


func _update_join_button() -> void:
	join_button.disabled = linking_room or _selected_room().is_empty()
	direct_button.disabled = linking_room or direct_address.text.strip_edges().is_empty()


func enter_game() -> void:
	_undock_settings()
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


func show_confirmed_hit() -> void:
	if not hud.visible or overlay.visible:
		return
	if hit_fade:
		hit_fade.kill()
	hit_indicator.modulate.a = 0.96
	hit_fade = create_tween()
	hit_fade.tween_interval(0.06)
	hit_fade.tween_property(hit_indicator, "modulate:a", 0.0, 0.14)


func show_sight(aiming: bool) -> void:
	aim_dot.visible = not overlay.visible and not aiming


func set_loadout(value: Dictionary) -> void:
	selected_loadout = Catalog.normalize_loadout(value)
	deck.set_loadout(selected_loadout)


func set_appearance(color: int, headgear: int, avatar := 0) -> void:
	selected_color = clampi(color, 0, Models.COLORS.size() - 1)
	selected_headgear = clampi(headgear, 0, Deck.HEADGEAR.size() - 1)
	selected_ears = selected_headgear == 1
	selected_avatar = Models.normalize_avatar(avatar)
	deck.set_appearance(selected_color, selected_headgear, selected_avatar)


func _choose_color(index: int) -> void:
	set_appearance(index, selected_headgear, selected_avatar)


func _fit_layout() -> void:
	if not deck:
		return
	if mobile:
		mobile.fit_menus()
	deck.fit()
	_fit_deck_actions()
	for center in scroll_centers:
		_fit_center(center)
	_fit_hud()


# The desktop HUD is anchored in the scene; the phone layer moves it clear of
# the touch controls and the safe area.
func _fit_hud() -> void:
	if mobile:
		mobile.fit_hud()
		_place_magazines()
	_place_status()


func _fit_center(center: CenterContainer) -> void:
	var scroll := center.get_parent() as ScrollContainer
	if scroll:
		center.custom_minimum_size = Vector2(scroll.size.x, 0.0) if settings_docked and center == settings_center else scroll.size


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
	deck = Deck.new()
	main_menu.add_child(deck)
	deck.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	deck.tab_changed.connect(_on_deck_tab)
	deck.nickname_submitted.connect(func(value: String): nickname_submitted.emit(value))
	deck.loadout_changed.connect(func(value: Dictionary):
		set_loadout(value)
		loadout_changed.emit(selected_loadout.duplicate()))
	deck.appearance_changed.connect(func(color: int, hat: int, avatar: int):
		set_appearance(color, hat, avatar)
		appearance_changed.emit(selected_color, selected_headgear, selected_avatar))
	deck.play_requested.connect(func(room_id: String):
		join_requested.emit(room_id, selected_color))
	deck.room_picked.connect(_select_room_by_id)
	color_buttons = deck.color_buttons
	preview_view = deck.viewport_box
	menu_name = deck.nickname

	# The hidden model keeps the existing selection, navigation and tests
	# independent of how room rows are drawn in the new deck.
	room_list = ItemList.new()
	room_list.size = Vector2(260, 100)
	room_list.add_theme_constant_override("v_separation", 13)
	main_menu.add_child(room_list)
	room_list.hide()
	join_button = Button.new()
	main_menu.add_child(join_button)
	join_button.hide()
	join_button.pressed.connect(_request_join)
	controls_hint = Label.new()
	main_menu.add_child(controls_hint)
	controls_hint.hide()

	room_refresh = MenuSkin.button("Обновить")
	deck.play_header.add_child(room_refresh)
	room_refresh.pressed.connect(func():
		RoomSound.ui_click()
		room_refresh_requested.emit())
	host_button = MenuSkin.button("Создать сервер", true)
	host_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host_button.add_theme_font_size_override("font_size", 20)
	deck.actions.add_child(host_button)
	host_button.pressed.connect(_open_host_setup)
	direct_toggle = MenuSkin.button("Войти по IP")
	direct_toggle.toggle_mode = true
	deck.actions.add_child(direct_toggle)
	direct_row = HBoxContainer.new()
	direct_row.visible = false
	direct_row.add_theme_constant_override("separation", 7)
	deck.actions.get_parent().add_child(direct_row)
	deck.actions.get_parent().move_child(direct_row, deck.actions.get_index() + 1)
	direct_toggle.toggled.connect(func(enabled: bool):
		direct_row.visible = enabled and not linking_room
		if enabled:
			direct_address.grab_focus()
			if mobile:
				direct_address.edit())
	direct_address = LineEdit.new()
	direct_address.placeholder_text = "IPv4 хоста"
	direct_address.max_length = 15
	direct_address.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	direct_address.add_theme_stylebox_override("normal", MenuSkin.style(MenuSkin.INK, MenuSkin.EDGE))
	direct_address.text_changed.connect(func(_value: String): _update_join_button())
	direct_address.text_submitted.connect(func(_value: String): _request_direct())
	direct_row.add_child(direct_address)
	direct_button = MenuSkin.button("Войти", true)
	direct_row.add_child(direct_button)
	direct_button.pressed.connect(_request_direct)
	cancel_button = MenuSkin.button("Отмена")
	deck.actions.add_child(cancel_button)
	cancel_button.pressed.connect(func(): cancel_requested.emit())
	status = deck.status
	_build_host_setup()
	deck.map_banner.selected.connect(_select_host_map)
	deck.practice.pressed.connect(func():
		if linking_room:
			return
		host_mode.select(0)
		host_regular_capacity = 4
		_update_host_capacity()
		host_bot_count.select(3)
		_validate_host_input()
		_open_host_setup())


func _select_host_map(id: String) -> void:
	for i in range(host_map.item_count):
		if host_map.get_item_metadata(i) == id:
			host_map.select(i)
			_update_host_capacity()
			break


func _build_host_setup() -> void:
	host_setup = Control.new()
	main_menu.add_child(host_setup)
	host_setup.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	host_setup.add_child(host_art)
	host_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	host_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	host_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shade(host_setup, Color("#0d101bbd"))
	var center := _scroll_center(host_setup)
	host_card = MenuSkin.panel(Color("#171e2bfa"), 15, 20.0)
	center.add_child(host_card)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 9)
	host_card.add_child(column)
	var title := HBoxContainer.new()
	column.add_child(title)
	var main_title := MenuSkin.label("Создать сервер", 26)
	main_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_child(main_title)
	host_open_slots = MenuSkin.label("", 15, Color("#95e5c7"))
	host_open_slots.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	host_open_slots.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	host_open_slots.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_child(host_open_slots)
	column.add_child(HSeparator.new())
	host_grid = GridContainer.new()
	host_grid.add_theme_constant_override("h_separation", 20)
	host_grid.add_theme_constant_override("v_separation", 12)
	column.add_child(host_grid)
	var setup := VBoxContainer.new()
	var rules := VBoxContainer.new()
	for stack: VBoxContainer in [setup, rules]:
		stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		stack.add_theme_constant_override("separation", 7)
		host_grid.add_child(stack)
	setup.add_child(MenuSkin.label("01    АРЕНА", 15, Color("#93ecd8")))
	rules.add_child(MenuSkin.label("02    СОСТАВ", 15, Color("#93ecd8")))
	host_map = OptionButton.new()
	MenuSkin.set_button_style(host_map)
	host_map.add_theme_font_size_override("font_size", 17)
	host_map.fit_to_longest_item = false
	setup.add_child(host_thumbnail)
	host_thumbnail.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	host_thumbnail.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	host_thumbnail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host_thumbnail.custom_minimum_size.y = 98
	setup.add_child(host_map)
	for id: String in Maps.LABELS:
		var index := host_map.item_count
		host_map.add_item(Maps.LABELS[id])
		host_map.set_item_metadata(index, id)
	host_map_hint = MenuSkin.label("", 14, MenuSkin.MUTED)
	host_map_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	setup.add_child(host_map_hint)
	host_map.item_selected.connect(func(_index: int):
		RoomSound.ui_click()
		_update_host_capacity())
	setup.add_child(MenuSkin.label("Режим", 15, MenuSkin.MUTED))
	host_mode = OptionButton.new()
	MenuSkin.set_button_style(host_mode)
	host_mode.add_theme_font_size_override("font_size", 17)
	host_mode.add_item("Каждый за себя", 0)
	host_mode.add_item("Команды 2×2", 1)
	host_mode.add_item("Реле до 12 очков", 2)
	setup.add_child(host_mode)
	host_mode.item_selected.connect(func(_index: int):
		RoomSound.ui_click()
		_update_host_capacity())
	setup.add_child(MenuSkin.label("Максимум игроков с хостом и ботами", 15, MenuSkin.MUTED))
	host_capacity = LineEdit.new()
	host_capacity.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	host_capacity.placeholder_text = "От 2 до 8"
	host_capacity.add_theme_font_size_override("font_size", 19)
	host_capacity.add_theme_stylebox_override("normal", MenuSkin.style(MenuSkin.INK, MenuSkin.EDGE))
	host_capacity.add_theme_stylebox_override("read_only", MenuSkin.style(Color("#262a37"), Color("#494e60")))
	host_capacity.add_theme_stylebox_override("focus", MenuSkin.style(Color.TRANSPARENT, MenuSkin.ACCENT))
	host_capacity.text_changed.connect(_capacity_edited)
	setup.add_child(host_capacity)
	rules.add_child(MenuSkin.label("Боты", 15, MenuSkin.MUTED))
	host_bot_count = OptionButton.new()
	host_bot_skill = OptionButton.new()
	for option: OptionButton in [host_bot_count, host_bot_skill]:
		MenuSkin.set_button_style(option)
		option.add_theme_font_size_override("font_size", 17)
		option.fit_to_longest_item = false
		rules.add_child(option)
	host_bot_count.item_selected.connect(func(_index: int):
		RoomSound.ui_click()
		_validate_host_input())
	for entry in ["Новичок", "Опытный", "Эксперт"]:
		host_bot_skill.add_item(entry)
	host_bot_skill.select(1)
	host_bot_skill.item_selected.connect(func(_index: int): RoomSound.ui_click())
	rules.add_child(HSeparator.new())
	rules.add_child(MenuSkin.label("03    ПРАВИЛА", 15, Color("#93ecd8")))
	host_unlimited = CheckButton.new()
	host_unlimited.text = "Бесконечные магазины"
	host_unlimited.add_theme_font_size_override("font_size", 17)
	MenuSkin.set_button_style(host_unlimited)
	rules.add_child(host_unlimited)
	var hint := MenuSkin.label("Перезарядка остаётся обязательной.", 14, MenuSkin.MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rules.add_child(hint)
	_add_host_rule(rules, "infinite_grenades", "Бесконечные гранаты")
	_add_host_rule(rules, "mobile_fire", "Стрельба в прыжке и на бегу")
	_add_host_rule(rules, "regrow_limbs", "Аптечка может отращивать конечности")
	host_team_hint = MenuSkin.label("Четыре места, две команды. Урон по своим включён.", 14, MenuSkin.MUTED)
	host_team_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	setup.add_child(host_team_hint)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 9)
	column.add_child(actions)
	host_cancel = MenuSkin.button("Отмена")
	host_confirm = MenuSkin.button("Начать игру", true)
	for button in [host_cancel, host_confirm]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		actions.add_child(button)
	host_cancel.pressed.connect(func():
		RoomSound.ui_click()
		close_host_setup())
	host_confirm.pressed.connect(func():
		if not host_setup.visible or not _validate_host_input():
			return
		var selected_map := _selected_host_map()
		var capacity := int(host_capacity.text)
		var unlimited := host_unlimited.button_pressed
		close_host_setup()
		RoomSound.ui_click()
		host_requested.emit(selected_color, selected_map, capacity, unlimited))
	_update_host_capacity()
	host_setup.hide()


func _selected_host_map() -> String:
	return str(host_map.get_item_metadata(host_map.selected)) if host_map.selected >= 0 else Maps.DEFAULT


func _add_host_rule(column: VBoxContainer, key: String, caption: String) -> void:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	column.add_child(row)
	var title := MenuSkin.label(caption, 16)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title)
	var button := CheckButton.new()
	button.tooltip_text = caption
	MenuSkin.set_button_style(button)
	row.add_child(button)
	host_rule_buttons[key] = button
	title.mouse_filter = Control.MOUSE_FILTER_STOP
	title.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			button.button_pressed = not button.button_pressed)
	button.toggled.connect(func(_value: bool): RoomSound.ui_click())


func selected_host_rules() -> Dictionary:
	var result := {"team_mode": host_mode.get_selected_id() == 1, "relay_mode": host_mode.get_selected_id() == 2,
		"bot_count": host_bot_count.get_selected_id(), "bot_skill": host_bot_skill.get_selected_id()}
	for key in host_rule_buttons:
		result[key] = host_rule_buttons[key].button_pressed
	return RoomRules.normalize(result)


func _capacity_edited(_value: String) -> void:
	var capacity := _capacity_value()
	if capacity and host_capacity.editable:
		host_regular_capacity = capacity
		_fill_bots(capacity, host_bot_count.get_selected_id())
	_validate_host_input()


func _capacity_value() -> int:
	# Validate the actual edit text, not just its convertible prefix: an
	# invalid paste ("8 гостей", "12" etc.) must not silently launch.
	var text := host_capacity.text
	if text.length() != 1 or not text.is_valid_int():
		return 0
	var limit := int(Maps.CAPACITIES.get(_selected_host_map(), 2))
	return RoomRules.capacity_for(int(text), limit, host_mode.get_selected_id() == 1)


func _fill_bots(capacity: int, desired: int) -> void:
	host_bot_count.clear()
	host_bot_count.add_item("Без ботов", 0)
	for count in range(1, capacity):
		var ending := "бот" if count == 1 else ("бота" if count < 5 else "ботов")
		host_bot_count.add_item("%d %s" % [count, ending], count)
	host_bot_count.select(clampi(desired, 0, capacity - 1))


func _validate_host_input() -> bool:
	var capacity := _capacity_value()
	var count := host_bot_count.get_selected_id()
	var valid := capacity >= 2 and count >= 0 and count < capacity
	host_confirm.disabled = not valid
	host_bot_skill.disabled = count < 1
	host_open_slots.add_theme_color_override("font_color", Color("#95e5c7") if valid else Color("#ffad77"))
	if not valid:
		host_open_slots.text = "Введи число от 2 до %d" % int(Maps.CAPACITIES.get(_selected_host_map(), 2))
	else:
		var guests := capacity - 1 - count
		host_open_slots.text = "Мест для друзей: %d" % guests if guests else "Только ты и боты"
	return valid


func _update_host_capacity() -> void:
	deck.map_banner.choose(_selected_host_map())
	host_art.texture = deck.map_banner.art.texture
	host_thumbnail.texture = host_art.texture
	host_map_hint.text = Maps.DETAILS.get(_selected_host_map(), "")
	var team_mode := host_mode.get_selected_id() == 1
	var relay_mode := host_mode.get_selected_id() == 2
	var limit := int(Maps.CAPACITIES.get(_selected_host_map(), 2))
	host_capacity.editable = not team_mode
	host_team_hint.visible = team_mode or relay_mode
	host_team_hint.text = "Удерживай круг один. Первый захват следующего без потери жизни даёт ×2." if relay_mode else "В каждой команде по два игрока. Урон по своим включён."
	var capacity := RoomRules.TEAM_LIMIT if team_mode else clampi(host_regular_capacity, 2, limit)
	host_capacity.text = str(capacity)
	_fill_bots(capacity, host_bot_count.get_selected_id())
	_validate_host_input()


func set_host_defaults(selected_map: String, capacity: int, unlimited: bool, rules := {}) -> void:
	var chosen := selected_map if Maps.has_map(selected_map) else Maps.DEFAULT
	for index in range(host_map.item_count):
		if host_map.get_item_metadata(index) == chosen:
			host_map.select(index)
			break
	var clean := RoomRules.normalize(rules)
	host_regular_capacity = capacity
	host_mode.select(2 if clean.relay_mode else int(clean.team_mode))
	_update_host_capacity()
	_fill_bots(_capacity_value(), clean.bot_count)
	host_bot_skill.select(clean.bot_skill)
	_validate_host_input()
	host_unlimited.set_pressed_no_signal(unlimited)
	for key in host_rule_buttons:
		host_rule_buttons[key].set_pressed_no_signal(clean[key])


func _open_host_setup() -> void:
	if linking_room:
		return
	RoomSound.ui_click()
	deck.hide()
	host_setup.show()
	_fit_host_setup()
	if not mobile:
		host_map.grab_focus()


func close_host_setup() -> bool:
	if not is_instance_valid(host_setup) or not host_setup.visible:
		return false
	host_setup.hide()
	deck.show()
	return true


func _fit_host_setup() -> void:
	var wide := host_setup.size.x >= 720.0
	host_grid.columns = 2 if wide else 1
	host_thumbnail.visible = wide
	host_thumbnail.custom_minimum_size.y = 97 if mobile else 114
	host_card.custom_minimum_size.x = clampf(host_setup.size.x - 28.0, 0.0, 825.0 if wide else 480.0)
	var height := deck.touch_height() if mobile else 43.0
	host_capacity.custom_minimum_size.y = height
	for button: Button in [host_map, host_mode, host_bot_count, host_bot_skill, host_unlimited, host_confirm, host_cancel] + host_rule_buttons.values():
		button.custom_minimum_size.y = height
	for option: OptionButton in [host_map, host_mode, host_bot_count, host_bot_skill]:
		var popup := option.get_popup()
		popup.add_theme_constant_override("v_separation", roundi(height * 0.5))
		popup.add_theme_font_size_override("font_size", 17)


func _select_room_by_id(room_id: String) -> void:
	for index in range(room_list.item_count):
		if str(room_list.get_item_metadata(index)) == room_id:
			room_list.select(index)
			return


func _fit_deck_actions() -> void:
	if not deck:
		return
	var tight := deck.size.x < 660
	direct_toggle.text = "По IP" if tight else "Войти по IP"
	host_button.text = "Создать" if tight else "Создать сервер"
	room_refresh.text = "Ищем…" if room_scan_state == LanDiscovery.ScanState.SEARCHING else ("Обновить" if not tight else "↻")
	for button: Button in [room_refresh, host_button, direct_toggle, direct_button, cancel_button]:
		button.custom_minimum_size.y = deck.touch_height() if mobile else 43.0
	direct_address.custom_minimum_size.y = deck.touch_height() if mobile else 38.0
	_fit_host_setup()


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
	hit_indicator = Control.new()
	hit_indicator.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(hit_indicator)
	hit_indicator.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	hit_indicator.modulate.a = 0.0
	hit_indicator.draw.connect(func():
		for x in [-1, 1]:
			for y in [-1, 1]:
				var diagonal := Vector2(x, y)
				hit_indicator.draw_line(diagonal * 5.0, diagonal * 10.0, Color(0.08, 0.10, 0.15), 3.2, true)
				hit_indicator.draw_line(diagonal * 5.0, diagonal * 10.0, Color(0.84, 0.97, 1.0), 1.55, true))
	_build_hotbar()
	ammo_gauge = AmmoGauge.new()
	hud.add_child(ammo_gauge)
	ammo_gauge.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	ammo_gauge.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	ammo_gauge.grow_vertical = Control.GROW_DIRECTION_BEGIN
	set_magazines(-1, PackedInt32Array(), 1)
	_build_score()
	_build_healing()


func _build_healing() -> void:
	healing_panel = PanelContainer.new()
	healing_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	healing_panel.add_theme_stylebox_override("panel", _style(INK, BORDER))
	hud.add_child(healing_panel)
	healing_panel.set_anchors_preset(Control.PRESET_CENTER)
	healing_panel.offset_left = -103.0
	healing_panel.offset_right = 103.0
	healing_panel.offset_top = 54.0
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	healing_panel.add_child(column)
	var caption := _label(column, "Перевязка", 15)
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	healing_bar = ProgressBar.new()
	healing_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	healing_bar.max_value = 1.0
	healing_bar.step = 0.0
	healing_bar.show_percentage = false
	healing_bar.custom_minimum_size.y = 7.0
	healing_bar.add_theme_stylebox_override("background", _style(PANEL, BORDER))
	healing_bar.add_theme_stylebox_override("fill", _style(ACCENT, ACCENT))
	column.add_child(healing_bar)
	healing_panel.hide()


func set_healing(active: bool, progress: float) -> void:
	healing_panel.visible = active
	if active:
		healing_bar.value = progress


func _build_score() -> void:
	score_panel = PanelContainer.new()
	score_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	score_panel.add_theme_stylebox_override("panel", _style(INK, BORDER))
	hud.add_child(score_panel)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 14)
	score_panel.add_child(row)
	for seat in range(2):
		var side := HBoxContainer.new()
		side.mouse_filter = Control.MOUSE_FILTER_IGNORE
		side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(side)
		var count := _label(side, "0", 18, ACCENT)
		count.mouse_filter = Control.MOUSE_FILTER_IGNORE
		score_counts.append(count)
		var pilot_name := _label(side, "", 14)
		pilot_name.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pilot_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pilot_name.clip_text = true
		pilot_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		score_names.append(pilot_name)


func set_score(names: PackedStringArray, score: PackedInt32Array, local_seat: int) -> void:
	# Two fields still fit on a phone: in larger rooms, show this pilot and
	# the highest-scoring other active pilot, without changing match scoring.
	var shown := PackedInt32Array([0, 1])
	if names.size() > 2:
		var other := -1
		for seat in range(mini(names.size(), score.size())):
			if seat != local_seat and not names[seat].is_empty() and (other < 0 or score[seat] > score[other]):
				other = seat
		shown = PackedInt32Array([local_seat, other])
	for index in range(shown.size()):
		var seat := shown[index]
		var pilot_name := names[seat] if seat >= 0 and seat < names.size() else ""
		if names.size() == 2 and pilot_name.is_empty():
			pilot_name = Profile.DEFAULT_HOST if index == 0 else Profile.DEFAULT_GUEST
		var value := str(score[seat]) if seat >= 0 and seat < score.size() else "–"
		if score_names[index].text != pilot_name:
			score_names[index].text = pilot_name
		if score_counts[index].text != value:
			score_counts[index].text = value


func _place_score() -> void:
	var safe := touch.safe_rect() if mobile else get_viewport().get_visible_rect()
	var body := body_status.get_rect()
	var left := maxf(safe.position.x + 12.0, body.end.x + 8.0)
	var right := safe.end.x - 12.0
	var top := safe.position.y + 16.0
	if mobile:
		for id in ["view", "chat", "pause"]:
			if touch.centers.has(id):
				right = minf(right, Vector2(touch.centers[id]).x - float(touch.radii[id]) * 1.12 - 8.0)
	if right - left < 160.0:
		left = safe.position.x + 12.0
		right = safe.end.x - 12.0
		top = body.end.y + 8.0
		if mobile:
			top = maxf(top, touch.top_row_bottom() + 8.0)
	var width := minf(276.0, maxf(0.0, right - left))
	var height := score_panel.get_combined_minimum_size().y
	var x := clampf(safe.get_center().x - width * 0.5, left, maxf(left, right - width))
	var hot := hotbar.get_rect()
	if Rect2(x, top, width, height).intersects(hot.grow(6.0)):
		top = hot.end.y + 8.0
	score_panel.position = Vector2(x, top)
	score_panel.size = Vector2(width, height)


# The body panel takes the top-left corner; the chat starts right below it.
func _place_status() -> void:
	var corner := status_corner()
	body_status.position = corner
	body_status.scale = Vector2.ONE
	chat_view.position = Vector2(corner.x, corner.y + body_status.size.y + 10.0)
	if score_panel:
		_place_score()
	if mobile:
		mobile.fit_widgets()


func status_corner() -> Vector2:
	if mobile:
		return mobile.status_corner()
	return Vector2(20, 20)


# Saved on PC too, so a config shared with a phone keeps its theme.
func set_mobile_theme(theme_id: String) -> void:
	mobile_theme = theme_id
	if mobile:
		mobile.set_theme(theme_id)
		mobile_theme = mobile.theme_id


func set_body_expanded(value: bool) -> void:
	body_status.set_expanded(value)
	_place_status()


func set_magazines(loaded: int, spares: PackedInt32Array, capacity: int) -> void:
	ammo_gauge.set_magazines(loaded, spares, capacity)
	_place_magazines()


func _place_magazines() -> void:
	if mobile:
		mobile.place_magazines(ammo_gauge)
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
		var medkit := slots[index] == Catalog.Kind.MEDKIT
		var firearm := Catalog.is_firearm(slots[index])
		slot_icons[index].set_kind(slots[index])
		slot_icons[index].visible = slots[index] != 0
		slot_counts[index].visible = medkit or firearm
		slot_counts[index].text = "—" if rounds[index] < 0 else str(rounds[index])
	if mobile and selected >= 0 and selected < slots.size():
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
	settings_center = center
	settings_scroll = settings_center.get_parent() as ScrollContainer
	var categories := _card(center, 325)
	settings_category_list = categories
	settings_categories = categories.get_parent()
	_label(categories, "Настройки", 36)
	_button(categories, "Управление", true).pressed.connect(func():
		settings_categories.hide()
		controls_page.show())
	video_category = _button(categories, "Видео")
	video_category.pressed.connect(func():
		settings_categories.hide()
		video_page.show())
	_button(categories, "Звук").pressed.connect(func():
		settings_categories.hide()
		audio_page.show())
	_button(categories, "Профиль и сеть").pressed.connect(func():
		settings_categories.hide()
		refresh_addresses()
		profile_page.show())
	_button(categories, "Назад").pressed.connect(_close_settings)

	var video := _card(center, 440)
	video_page = video.get_parent()
	_label(video, "Графика", 32)
	_label(video, "Качество графики", 16, MUTED)
	quality_options = OptionButton.new()
	quality_options.custom_minimum_size.y = 43.0
	quality_options.add_theme_font_size_override("font_size", 17)
	for index in range(Graphics.LABELS.size()):
		quality_options.add_item(Graphics.LABELS[index], index)
	var options_popup := quality_options.get_popup()
	options_popup.add_theme_constant_override("v_separation", 13)
	quality_options.item_selected.connect(func(index: int):
		graphics_changed.emit(quality_options.get_item_id(index)))
	video.add_child(quality_options)
	quality_caption = _label(video, "", 15, MUTED)
	quality_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	set_graphics_quality(Graphics.Preset.HIGH)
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
	var shake := _slider_row(video, "Тряска камеры", 0.0, 1.0, 0.01)
	camera_shake_slider = shake[0]
	camera_shake_value = shake[1]
	camera_shake_slider.scrollable = false
	camera_shake_slider.value_changed.connect(func(value: float):
		camera_shake_value.text = "%d%%" % roundi(value * 100.0)
		camera_shake_changed.emit(value))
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
	nickname_status = _label(profile, "Имя показывается в лобби и чате.", 14, MUTED)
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
	if main_menu.visible:
		deck.show_tab(2)
		return
	_undock_settings()
	var focused := get_viewport().gui_get_focus_owner()
	if focused:
		focused.release_focus()
	_show_settings_categories()
	settings_layer.show()


func _close_settings() -> void:
	if settings_docked:
		deck.show_tab(0)
	_undock_settings()
	settings_layer.hide()
	_cancel_binding()


func _show_settings_categories() -> void:
	if settings_docked:
		_show_docked_page(video_page)
		return
	_cancel_binding()
	controls_page.hide()
	video_page.hide()
	audio_page.hide()
	profile_page.hide()
	for extra in settings_pages:
		extra.hide()
	settings_categories.show()


# A platform layer adds its own settings page with a category button.
func register_settings_page(button: Button, settings_page: Control) -> void:
	settings_pages.append(settings_page)
	button.pressed.connect(func():
		settings_categories.hide()
		settings_page.show())


func _capture_binding(action: String) -> void:
	binding_action = action
	binding_cancel.show()
	binding_status.text = "Нажми клавишу, кнопку мыши или прокрути колесо"


func _cancel_binding() -> void:
	binding_action = ""
	binding_status.text = ""
	binding_cancel.hide()


func handle_settings_input(event: InputEvent) -> bool:
	if mobile and mobile.editor and mobile.editor.visible:
		if event.is_action_pressed("ui_cancel"):
			mobile.editor.close()
			return true
		return false
	if not settings_layer.visible and not settings_docked:
		return false
	if binding_action.is_empty():
		if not event.is_action_pressed("ui_cancel"):
			return false
		if settings_docked:
			deck.show_tab(0)
			return true
		if controls_page.visible or video_page.visible or audio_page.visible or profile_page.visible \
				or settings_pages.any(func(extra: Control): return extra.visible):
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


func _connect_settings_deck() -> void:
	for entry in [["Графика", video_page], ["Звук", audio_page],
			["Управление", controls_page], ["Профиль и сеть", profile_page]]:
		deck.add_settings_choice(entry[0], _show_docked_page.bind(entry[1]))
	_restyle_settings()


func _on_deck_tab(tab: int) -> void:
	if tab != 2:
		_undock_settings()
		return
	settings_docked = true
	settings_layer.hide()
	settings_scroll.reparent(deck.settings_host, false)
	settings_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	settings_scroll.resized.connect(_fit_docked_cards, CONNECT_REFERENCE_COUNTED)
	_show_docked_page(video_page)
	_fit_docked_cards.call_deferred()


func _undock_settings() -> void:
	if not settings_docked:
		return
	_cancel_binding()
	settings_docked = false
	if settings_scroll.resized.is_connected(_fit_docked_cards):
		settings_scroll.resized.disconnect(_fit_docked_cards)
	settings_scroll.reparent(settings_layer, false)
	settings_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for card in cards:
		if card.has_meta("restored_width"):
			card.custom_minimum_size.x = float(card.get_meta("restored_width"))
	_show_settings_categories()


func _fit_docked_cards() -> void:
	if not settings_docked:
		return
	_fit_center(settings_center)
	for card in cards:
		if not settings_center.is_ancestor_of(card):
			continue
		if not card.has_meta("restored_width"):
			card.set_meta("restored_width", card.custom_minimum_size.x)
		card.custom_minimum_size.x = maxf(120.0, settings_scroll.size.x - 42.0)


func _show_docked_page(page: Control) -> void:
	_cancel_binding()
	settings_categories.hide()
	for candidate in [video_page, audio_page, controls_page, profile_page] + settings_pages:
		candidate.visible = candidate == page
	for i in range(deck.settings_nav.size()):
		var options := [video_page, audio_page, controls_page, profile_page] + settings_pages
		MenuSkin.set_button_style(deck.settings_nav[i], i < options.size() and options[i] == page)
	settings_scroll.scroll_vertical = 0
	if page == profile_page:
		refresh_addresses()
		_restyle_settings()


func _restyle_settings() -> void:
	if not settings_scroll:
		return
	for node in settings_scroll.find_children("*", "", true, false):
		if node is HSlider:
			MenuSkin.theme_slider(node, mobile != null)
		elif node is PanelContainer and node.has_meta("card"):
			node.add_theme_stylebox_override("panel", MenuSkin.style(Color("#303547"), Color("#565c74"), 12, 14.0, 1))
		elif node is Button:
			MenuSkin.set_button_style(node, bool(node.get_meta("primary", false)))
			if mobile:
				node.custom_minimum_size.y = maxf(50.0, node.custom_minimum_size.y)
		elif node is LineEdit:
			node.add_theme_stylebox_override("normal", MenuSkin.style(MenuSkin.INK, MenuSkin.EDGE))
			if mobile:
				node.custom_minimum_size.y = maxf(53.0, node.custom_minimum_size.y)
				node.add_theme_font_size_override("font_size", 22)
		elif node is Label and mobile:
			node.add_theme_font_size_override("font_size", maxi(22, node.get_theme_font_size("font_size")))
	if mobile:
		quality_options.custom_minimum_size.y = deck.touch_height()
		var popup := quality_options.get_popup()
		popup.add_theme_font_size_override("font_size", 23)
		popup.add_theme_constant_override("v_separation", maxi(22, int(deck.touch_height()) - 25))
	for nav in deck.settings_nav:
		nav.custom_minimum_size.y = deck.touch_height() if mobile else 43.0
		nav.add_theme_font_size_override("font_size", 20 if mobile else 17)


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
	if mobile:
		controls_hint.text = mobile.controls_hint()
		return
	controls_hint.text = "%s — слоты   /   %s — действие с предметом\n%s — прицел   /   %s — перезарядка\n%s — вид от 3-го лица   /   %s — состояние тела" % [
		" / ".join([Controls.binding_text("inventory_slot_1"), Controls.binding_text("inventory_slot_2"),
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
	nickname_status.text = "Сохранено: %s. Имя показывается в лобби и чате." % (value if not value.is_empty() else "имя по умолчанию")
	nickname_status.add_theme_color_override("font_color", MUTED)
	if deck:
		deck.update_nickname(value)


func show_nickname_error(message: String) -> void:
	if deck and deck.tab == 1:
		deck.show_name_error(message)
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
		var text := _label(line, "%s   /   %s" % [row.address, row.kind], 16)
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


func set_graphics_quality(level: int) -> void:
	var preset := Graphics.normalize(level)
	quality_options.select(preset)
	quality_caption.text = Graphics.DETAILS[preset]


func set_fov(value: float) -> void:
	fov_slider.set_value_no_signal(value)
	fov_value.text = "%d°" % int(value)


func set_camera_shake(value: float) -> void:
	camera_shake_slider.set_value_no_signal(value)
	camera_shake_value.text = "%d%%" % roundi(camera_shake_slider.value * 100.0)


# Kept on PC as well so the values survive in a config shared with a phone.
func set_touch_settings(look_sensitivity: float, button_scale: float, opacity: float) -> void:
	touch_values = [look_sensitivity, button_scale, opacity]
	if mobile:
		mobile.set_touch_settings(look_sensitivity, button_scale, opacity)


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
