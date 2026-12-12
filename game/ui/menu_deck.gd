extends Control

signal tab_changed(tab: int)
signal room_picked(room_id: String)
signal play_requested(room_id: String)
signal loadout_changed(value: Dictionary)
signal nickname_submitted(value: String)
signal appearance_changed(color: int, headgear: int, avatar: int)

const Banner := preload("res://game/ui/arena_banner.gd")
const Maps := preload("res://game/maps/map_catalog.gd")
const Chrome := preload("res://game/ui/menu_chrome.gd")
const Profile := preload("res://game/session/profile.gd")
const Models := preload("res://game/player/models.gd")
const Stage := preload("res://game/ui/menu_stage.gd")
const Discovery := preload("res://game/network/lan_discovery.gd")
const Sound := preload("res://game/audio/room_sound.gd")
const Catalog := preload("res://game/items/item_catalog.gd")
const Preview := preload("res://game/ui/gear_preview.gd")
const Charge := preload("res://game/arena/arena_charge.gd")
const SLOTS := ["pilot", "primary", "secondary", "charge"]
const SLOT_LABELS := ["Пилот", "Основное", "Запасное", "Граната"]
const HEADGEAR := ["Базовый", "Ушки", "Кепка", "Гарнитура", "Капюшон"]

var stage: Node3D
var viewport_box: SubViewportContainer
var stage_viewport: SubViewport
var header: PanelContainer
var content_box: PanelContainer
var content: VBoxContainer
var pages: Array[Control] = []
var tabs: Array[Button] = []
var nickname: Label
var nickname_input: LineEdit
var nickname_feedback: Label
var brand: Label
var actions: HBoxContainer
var map_banner := Banner.new()
var play_footer: PanelContainer
var play_header: HBoxContainer
var play_scroll: ScrollContainer
var room_rows: VBoxContainer
var placeholder: Label
var empty_rooms := VBoxContainer.new()
var practice := Chrome.button("Тренировка с ботами", false, 44)
var gear_page: ScrollContainer
var profile_page := VBoxContainer.new()
var locker := VBoxContainer.new()
var locker_button := Chrome.button("Внешность пилота", false, 53)
var locker_back := Chrome.button("‹  Назад", false, 40)
var locker_tabs: Array[Button] = []
var slot_rows: Array[Control] = []
var tiles := GridContainer.new()
var tile_previews: Array[Preview] = []
var tile_names: Array[Label] = []
var tile_details: Array[Label] = []
var kit_summary: Array[Button] = []
var active_slot := 0
var inspect_card := Chrome.panel(Color("#171e30eb"), 14, 14.0, Chrome.EDGE)
var preview := Preview.new()
var gear_title := Chrome.label("", 20)
var gear_role := Chrome.label("", 14, Color("#93dee6"))
var gear_stats := Chrome.label("", 15, Chrome.TEXT)
var optic_row := HFlowContainer.new()
var optic_buttons: Array[Button] = []
var settings_page: VBoxContainer
var settings_tabs: HFlowContainer
var settings_host: Control
var settings_sidebar: VBoxContainer
var settings_nav: Array[Button] = []
var color_buttons: Array[Button] = []
var headgear_buttons: Array[Button] = []
var avatar_buttons: Array[Button] = []
var loadout_buttons: Array[Button] = []
var selected_loadout := Catalog.DEFAULT_LOADOUT.duplicate()
var row_buttons: Dictionary[String, Button] = {}
var room_nodes: Dictionary[String, PanelContainer] = {}
var status: Label
var tab := 0
var selection := ""
var links_locked := false
var is_touch := false
var compact := false


func _ready() -> void:
	_build()
	visibility_changed.connect(_sync_stage)
	_sync_stage()
	resized.connect(fit)
	fit.call_deferred()


func _sync_stage() -> void:
	var active := is_visible_in_tree()
	stage.process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED
	stage_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE if active else SubViewport.UPDATE_DISABLED


func _build() -> void:
	viewport_box = SubViewportContainer.new()
	viewport_box.stretch = true
	viewport_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(viewport_box)
	viewport_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var viewport := SubViewport.new()
	stage_viewport = viewport
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	viewport_box.add_child(viewport)
	stage = Stage.new()
	viewport.add_child(stage)

	header = Chrome.panel(Color("#191c2bf8"), 0, 12.0, Color("#373d52"))
	add_child(header)
	var nav := HBoxContainer.new()
	nav.add_theme_constant_override("separation", 9)
	header.add_child(nav)
	brand = Chrome.label("COSMATO    /    " + str(ProjectSettings.get_setting("application/config/version")).replace("-alpha.", "a"), 15)
	brand.custom_minimum_size.x = 184
	nav.add_child(brand)
	for title in ["Играть", "Шкафчик", "Настройки"]:
		var button := Chrome.button(title)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var index := tabs.size()
		button.pressed.connect(func():
			Sound.ui_click()
			show_tab(index))
		nav.add_child(button)
		tabs.append(button)
	nickname = Chrome.label("Пилот", 16, Chrome.MUTED)
	nickname.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nickname.custom_minimum_size.x = 140
	nickname.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	nav.add_child(nickname)

	content_box = Chrome.panel()
	add_child(content_box)
	content = VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	content_box.add_child(content)
	_build_play()
	_build_gear()
	_build_settings()
	show_tab(0, false)


func _build_play() -> void:
	var page := VBoxContainer.new()
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 10)
	content.add_child(page)
	pages.append(page)
	page.add_child(map_banner)
	play_header = HBoxContainer.new()
	play_header.add_theme_constant_override("separation", 12)
	page.add_child(play_header)
	var title := Chrome.label("Серверы рядом", 23)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	play_header.add_child(title)
	var headings := HBoxContainer.new()
	headings.add_theme_constant_override("separation", 13)
	page.add_child(headings)
	var server_heading := Chrome.label("СЕРВЕР", 13, Chrome.MUTED)
	server_heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	headings.add_child(server_heading)
	headings.add_child(Chrome.label("ИГРОКИ", 13, Chrome.MUTED))
	var join_gutter := Control.new()
	join_gutter.custom_minimum_size.x = 77.0
	headings.add_child(join_gutter)
	play_scroll = _scroll(page)
	play_scroll.custom_minimum_size.y = 56
	room_rows = VBoxContainer.new()
	room_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	room_rows.size_flags_vertical = Control.SIZE_EXPAND_FILL
	room_rows.add_theme_constant_override("separation", 7)
	play_scroll.add_child(room_rows)
	empty_rooms.alignment = BoxContainer.ALIGNMENT_CENTER
	empty_rooms.size_flags_vertical = Control.SIZE_EXPAND_FILL
	empty_rooms.add_theme_constant_override("separation", 13)
	room_rows.add_child(empty_rooms)
	placeholder = Chrome.label("Ищем комнаты…", 18, Chrome.MUTED)
	placeholder.custom_minimum_size.y = 30
	placeholder.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	placeholder.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	empty_rooms.add_child(placeholder)
	practice.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	practice.add_theme_color_override("font_color", Color("#93ecd8"))
	practice.tooltip_text = "Открыть настройки игры против трёх ботов"
	empty_rooms.add_child(practice)
	# Host and direct-IP actions are in a separate strip, outside the server card.
	play_footer = Chrome.panel(Color("#202432ed"), 11, 6.0)
	add_child(play_footer)
	var footer := VBoxContainer.new()
	footer.add_theme_constant_override("separation", 4)
	play_footer.add_child(footer)
	actions = HBoxContainer.new()
	actions.add_theme_constant_override("separation", 7)
	footer.add_child(actions)
	status = Chrome.label("", 15, Chrome.MUTED)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.hide()
	footer.add_child(status)
	play_footer.minimum_size_changed.connect(fit)


func _build_gear() -> void:
	gear_page = _scroll(content)
	pages.append(gear_page)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 14)
	gear_page.add_child(box)
	box.add_child(profile_page)
	profile_page.add_theme_constant_override("separation", 13)
	var profile := _gear_block(profile_page, "НИК ПИЛОТА")
	nickname_input = LineEdit.new()
	nickname_input.placeholder_text = "Имя по умолчанию"
	nickname_input.max_length = Profile.MAX_LENGTH
	nickname_input.custom_minimum_size = Vector2(158.0, 46.0)
	nickname_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	profile.add_child(nickname_input)
	var save_name := Chrome.button("Сохранить", false, 46)
	profile.add_child(save_name)
	nickname_feedback = Chrome.label("", 14, Chrome.MUTED)
	nickname_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	profile_page.add_child(nickname_feedback)
	nickname_feedback.hide()
	nickname_input.text_submitted.connect(func(value: String): nickname_submitted.emit(value))
	save_name.pressed.connect(func():
		Sound.ui_click()
		nickname_submitted.emit(nickname_input.text))
	tiles.columns = 3
	tiles.add_theme_constant_override("h_separation", 10)
	tiles.add_theme_constant_override("v_separation", 10)
	profile_page.add_child(tiles)
	for i in range(1, SLOTS.size()):
		_build_tile(i)
	profile_page.add_child(locker_button)
	locker_button.pressed.connect(func():
		Sound.ui_click()
		open_locker(0))
	box.add_child(locker)
	locker.add_theme_constant_override("separation", 9)
	locker.hide()
	var nav := HFlowContainer.new()
	nav.add_theme_constant_override("h_separation", 6)
	nav.add_theme_constant_override("v_separation", 6)
	locker.add_child(nav)
	nav.add_child(locker_back)
	locker_back.pressed.connect(func():
		Sound.ui_click()
		close_locker())
	for i in range(SLOTS.size()):
		var button := Chrome.button(SLOT_LABELS[i], false, 40)
		button.add_theme_font_size_override("font_size", 15)
		button.pressed.connect(func():
			Sound.ui_click()
			open_locker(i))
		nav.add_child(button)
		locker_tabs.append(button)
	var pilot := VBoxContainer.new()
	pilot.add_theme_constant_override("separation", 9)
	locker.add_child(pilot)
	slot_rows.append(pilot)
	_build_pilot(pilot)
	_build_loadout(locker)


func _build_tile(slot: int) -> void:
	var button := Chrome.button("", false, 207)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.pressed.connect(func():
		Sound.ui_click()
		open_locker(slot))
	tiles.add_child(button)
	kit_summary.append(button)
	var stack := VBoxContainer.new()
	stack.mouse_filter = MOUSE_FILTER_IGNORE
	button.add_child(stack)
	stack.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	stack.offset_left = 12
	stack.offset_right = -12
	stack.offset_top = 10
	stack.offset_bottom = -10
	var heading := Chrome.label("%02d   %s" % [slot, SLOT_LABELS[slot].to_upper()], 13, Color("#90ecd6"))
	stack.add_child(heading)
	var model := Preview.new()
	model.static_card = true
	model.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tile_previews.append(model)
	stack.add_child(model)
	var title := Chrome.label("", 21)
	var detail := Chrome.label("", 14, Chrome.MUTED)
	for label in [heading, title, detail]:
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	for label in [title, detail]:
		stack.add_child(label)
	tile_names.append(title)
	tile_details.append(detail)


func _build_pilot(box: VBoxContainer) -> void:
	var avatars := _gear_block(box, "Персонаж")
	for index in range(Models.AVATAR_COUNT):
		var button := Chrome.button(Models.AVATARS[index], false, 52)
		button.custom_minimum_size.x = 110
		button.pressed.connect(func():
			Sound.ui_click()
			appearance_changed.emit(_picked_color(), _picked_headgear(), index))
		avatars.add_child(button)
		avatar_buttons.append(button)
	var suits := _gear_block(box, "Цвет")
	for index in range(Models.COLORS.size()):
		var button := Chrome.button(Models.COLOR_NAMES[index], false, 52)
		button.tooltip_text = Models.COLOR_NAMES[index]
		button.custom_minimum_size.x = 68
		button.pressed.connect(func():
			Sound.ui_click()
			appearance_changed.emit(index, _picked_headgear(), _picked_avatar()))
		suits.add_child(button)
		color_buttons.append(button)
	var hats := _gear_block(box, "Головной убор")
	for key in range(HEADGEAR.size()):
		var button := Chrome.button(HEADGEAR[key], false, 72)
		button.icon = _helmet_icon(key)
		button.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.add_theme_constant_override("h_separation", 6)
		button.pressed.connect(func():
			Sound.ui_click()
			appearance_changed.emit(_picked_color(), key, _picked_avatar()))
		hats.add_child(button)
		headgear_buttons.append(button)


func update_nickname(value: String) -> void:
	var changed := nickname_input.text != value or nickname_input.has_focus()
	nickname_input.text = value
	nickname.text = value if not value.is_empty() else "Пилот"
	if changed or nickname_feedback.visible:
		nickname_feedback.text = "Имя по умолчанию" if value.is_empty() else "Сохранено"
		nickname_feedback.add_theme_color_override("font_color", Chrome.MUTED)
		nickname_feedback.show()
	if nickname_input.has_focus():
		nickname_input.release_focus()


func show_name_error(message: String) -> void:
	nickname_feedback.text = message
	nickname_feedback.add_theme_color_override("font_color", Color("#e7a07a"))
	nickname_feedback.show()


func _build_loadout(parent: VBoxContainer) -> void:
	_loadout_row(parent, "primary", Catalog.PRIMARY)
	_loadout_row(parent, "secondary", Catalog.SECONDARY)
	_loadout_row(parent, "charge", range(Charge.Effect.size()))
	parent.add_child(inspect_card)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	inspect_card.add_child(column)
	var title := HFlowContainer.new()
	title.add_theme_constant_override("h_separation", 14)
	column.add_child(title)
	title.add_child(gear_title)
	title.add_child(gear_role)
	column.add_child(preview)
	gear_stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(gear_stats)
	column.add_child(optic_row)
	optic_row.add_theme_constant_override("h_separation", 9)
	optic_row.add_theme_constant_override("v_separation", 6)
	optic_row.add_child(Chrome.label("Обвесы", 16, Chrome.MUTED))
	for i in range(2):
		var button := Chrome.button("Коллиматор 1×" if i else "Без обвеса", false, 42)
		button.toggle_mode = true
		button.pressed.connect(func():
			Sound.ui_click()
			_set_optic(i))
		optic_row.add_child(button)
		optic_buttons.append(button)
	set_loadout(selected_loadout)


func close_locker() -> bool:
	if not locker.is_visible_in_tree():
		return false
	locker.hide()
	profile_page.show()
	gear_page.scroll_vertical = 0
	return true


func open_locker(slot: int) -> void:
	active_slot = clampi(slot, 0, SLOTS.size() - 1)
	profile_page.hide()
	locker.show()
	for i in range(slot_rows.size()):
		slot_rows[i].visible = active_slot == i
		Chrome.set_button_style(locker_tabs[i], active_slot == i)
	inspect_card.visible = active_slot > 0
	gear_page.scroll_vertical = 0
	_update_preview()


func _loadout_row(parent: VBoxContainer, key: String, choices: Array) -> void:
	var grid := HFlowContainer.new()
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 7)
	parent.add_child(grid)
	slot_rows.append(grid)
	for option: int in choices:
		var title: String = Charge.LABELS[option] if key == "charge" else Catalog.NAMES[option]
		var button := Chrome.button(title, false, 42)
		button.toggle_mode = true
		button.set_meta("loadout_key", key)
		button.set_meta("loadout_option", option)
		button.pressed.connect(func():
			Sound.ui_click()
			var next := selected_loadout.duplicate()
			next[key] = option
			set_loadout(next)
			loadout_changed.emit(selected_loadout.duplicate()))
		grid.add_child(button)
		loadout_buttons.append(button)


func _set_optic(index: int) -> void:
	if active_slot not in [1, 2]:
		return
	var next := selected_loadout.duplicate()
	var kind := int(next[SLOTS[active_slot]])
	var bits := int(next.optics) & ~(1 << kind)
	next.optics = bits | (index << kind)
	set_loadout(next)
	loadout_changed.emit(selected_loadout.duplicate())


func _update_preview() -> void:
	if not locker.visible or active_slot == 0:
		return
	var kind := int(selected_loadout[SLOTS[active_slot]])
	var utility := active_slot == 3
	var dot := Catalog.optic_for(selected_loadout, kind)
	preview.show_item(kind, dot if not utility else 0, utility)
	optic_row.visible = not utility
	if utility:
		gear_title.text = Charge.LABELS[kind]
		gear_role.text = "%d за жизнь  /  %.1f с" % [Catalog.CHARGES_PER_LIFE, Charge.FUSE_SECONDS]
		gear_role.add_theme_color_override("font_color", Charge.TINT[kind])
		gear_stats.text = Charge.INFO[kind]
		return
	gear_title.text = "%s   %s" % [Catalog.SERIES[kind], Catalog.NAMES[kind]]
	gear_role.text = Catalog.ROLES[kind]
	gear_role.add_theme_color_override("font_color", Color("#93dee6"))
	gear_stats.text = "%d в магазине   /   %.1f/с   /   Перезарядка %.2f с   /   ADS %d мс" % [
		Catalog.magazine_size(kind), 1.0 / Catalog.fire_interval(kind),
		Catalog.reload_duration(kind), roundi(Catalog.aim_seconds(kind, dot) * 1000.0)]
	optic_buttons[0].text = "Оптика" if kind == Catalog.Kind.RIFLE else "Без обвеса"
	for i in range(optic_buttons.size()):
		optic_buttons[i].set_pressed_no_signal(i == dot)
		Chrome.set_button_style(optic_buttons[i], i == dot)


func set_loadout(value: Dictionary) -> void:
	selected_loadout = Catalog.normalize_loadout(value)
	for button in loadout_buttons:
		var selected: bool = selected_loadout[button.get_meta("loadout_key")] == button.get_meta("loadout_option")
		button.set_pressed_no_signal(selected)
		Chrome.set_button_style(button, selected)
	for i in range(kit_summary.size()):
		var kind := int(selected_loadout[SLOTS[i + 1]])
		var title: String = Charge.LABELS[kind] if i == 2 else Catalog.NAMES[kind]
		var attachment := 0 if i == 2 else Catalog.optic_for(selected_loadout, kind)
		var detail: String
		if i == 2:
			detail = "%d за жизнь" % Catalog.CHARGES_PER_LIFE
		elif attachment:
			detail = "Коллиматор 1×"
		elif kind == Catalog.Kind.RIFLE:
			detail = "Оптика"
		else:
			detail = Catalog.ROLES[kind]
		tile_previews[i].show_item(kind, attachment, i == 2)
		tile_names[i].text = title
		tile_details[i].text = detail
		kit_summary[i].tooltip_text = "%s: %s (%s)" % [SLOT_LABELS[i + 1], title, detail]
		kit_summary[i].accessibility_name = kit_summary[i].tooltip_text
	_update_preview()


func _helmet_icon(id: int) -> Texture2D:
	var accent := "#ff923f"
	var hat := ""
	match id:
		1:
			hat = '<path fill="#bac4d7" d="M12 19L10 3L24 13M31 13L44 3L42 19"/>'
		2:
			hat = '<path fill="%s" d="M9 22 Q9 4 25 4 Q43 5 43 20 L50 22 Q51 27 38 26L12 26Z"/>' % accent
		3:
			hat = '<path stroke="#b1bed5" stroke-width="3" d="M42 25L47 8"/><circle cx="47" cy="8" r="3" fill="%s"/><rect x="6" y="24" width="7" height="14" rx="3" fill="#758296"/>' % accent
		4:
			hat = '<path stroke="#93a2b9" stroke-width="5" fill="none" d="M8 40 Q2 6 24 6 Q48 6 48 38 L46 43"/>'
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="44" height="40" viewBox="0 0 52 48"><path d="M8 38C2 21 12 10 26 10C41 10 50 21 46 36C42 49 15 50 8 38Z" fill="#e1e3e9"/>' + hat + '<path d="M17 33q-1-12 15-12q14 1 11 12q-4 9-16 7q-8 0-10-7Z" fill="#272f42"/><path d="M24 28q4-3 10-3" stroke="#7186ad" stroke-width="2" fill="none"/></svg>'
	var image := Image.new()
	image.load_svg_from_string(svg)
	return ImageTexture.create_from_image(image)


func _gear_block(box: VBoxContainer, title: String) -> HFlowContainer:
	var card := Chrome.panel(Color("#303544ce"), 14, 14, Color("#52596f"))
	box.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 9)
	card.add_child(v)
	v.add_child(Chrome.label(title, 20))
	var grid := HFlowContainer.new()
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	v.add_child(grid)
	return grid


func _build_settings() -> void:
	settings_page = VBoxContainer.new()
	settings_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	settings_page.add_theme_constant_override("separation", 8)
	content.add_child(settings_page)
	pages.append(settings_page)
	settings_page.add_child(Chrome.label("Настройки", 26))
	settings_tabs = HFlowContainer.new()
	settings_tabs.add_theme_constant_override("h_separation", 7)
	settings_tabs.add_theme_constant_override("v_separation", 6)
	settings_page.add_child(settings_tabs)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	settings_page.add_child(body)
	settings_sidebar = VBoxContainer.new()
	settings_sidebar.add_theme_constant_override("separation", 6)
	settings_sidebar.custom_minimum_size.x = 178
	settings_sidebar.hide()
	body.add_child(settings_sidebar)
	settings_host = Control.new()
	settings_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	settings_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(settings_host)


func add_settings_choice(title: String, select: Callable) -> Button:
	var b := Chrome.button(title, false, touch_height() if is_touch else 42.0)
	b.pressed.connect(func():
		Sound.ui_click()
		select.call()
		for other in settings_nav:
			Chrome.set_button_style(other, b == other))
	(settings_sidebar if settings_sidebar.visible else settings_tabs).add_child(b)
	settings_nav.append(b)
	return b


func _scroll(parent: Container) -> ScrollContainer:
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	sc.follow_focus = true
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(sc)
	return sc


func show_tab(value: int, notify := true) -> void:
	if links_locked and value != 0:
		return
	if tab == 1 and value != 1:
		close_locker()
	tab = clampi(value, 0, 2)
	play_footer.visible = tab == 0
	fit()
	for index in range(pages.size()):
		pages[index].visible = index == tab
		_style_tab(tabs[index], index == tab)
	if notify:
		tab_changed.emit(tab)


func _style_tab(button: Button, active: bool) -> void:
	Chrome.set_button_style(button, active)
	if not compact:
		for key in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
			var style := button.get_theme_stylebox(key) as StyleBoxFlat
			style.skew = Vector2(0.16, 0.0)


func show_rooms(rooms: Array, selected: String, message: String) -> void:
	var old_scroll := play_scroll.scroll_vertical
	for child in room_rows.get_children():
		if child != empty_rooms:
			room_rows.remove_child(child)
			child.queue_free()
	room_nodes.clear()
	row_buttons.clear()
	empty_rooms.visible = rooms.is_empty()
	placeholder.visible = rooms.is_empty()
	placeholder.text = message
	selection = selected
	for room: Dictionary in rooms:
		var id := str(room.id)
		var capacity := int(room.get("max_players", 2))
		var acceptable: bool = int(room.seats) < capacity and Discovery.is_compatible(str(room.version))
		var panel := Chrome.panel(Color("#343a4b"), 11, 9.0, Chrome.EDGE)
		room_rows.add_child(panel)
		room_nodes[id] = panel
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		panel.add_child(row)
		var map_label := str(Maps.LABELS.get(str(room.get("map_id", Maps.DEFAULT)), Maps.LABELS[Maps.DEFAULT]))
		var server := "%s / %s" % [room.name, map_label]
		if bool(room.get("team_mode", false)):
			server += " / 2×2"
		elif bool(room.get("relay_mode", false)):
			server += " / Реле"
		var title := Chrome.label(server, 18)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		title.tooltip_text = server
		row.add_child(title)
		var detail := "%d/%d" % [int(room.seats), capacity]
		if not Discovery.is_compatible(str(room.version)):
			detail = "Другая версия"
		var count := Chrome.label(detail, 14, Chrome.MUTED)
		row.add_child(count)
		var join := Chrome.button("Играть", true, touch_height() if is_touch else 42.0)
		join.disabled = links_locked or not acceptable
		join.set_meta("available", acceptable)
		join.pressed.connect(func():
			Sound.ui_click()
			room_picked.emit(id)
			play_requested.emit(id))
		row.add_child(join)
		row_buttons[id] = join
	_restyle_rows()
	play_scroll.set_deferred("scroll_vertical", old_scroll)


func _restyle_rows() -> void:
	for id in room_nodes:
		var panel := room_nodes[id]
		panel.add_theme_stylebox_override("panel", Chrome.style(
			Color("#4d392f") if selection == id else Color("#2d3243"),
			Chrome.ACCENT if selection == id else Color("#535a72"), 11, 9.0, 2))


func set_linking(locked: bool) -> void:
	links_locked = locked
	practice.disabled = locked
	map_banner.next.disabled = locked
	map_banner.previous.disabled = locked
	for id in row_buttons:
		var button := row_buttons[id]
		button.disabled = locked or not bool(button.get_meta("available", false))
	for index in range(1, tabs.size()):
		tabs[index].disabled = locked


func set_appearance(color: int, headgear: int, avatar := 0) -> void:
	set_meta("selected_color", color)
	set_meta("selected_headgear", headgear)
	var choice := Models.normalize_avatar(avatar)
	set_meta("selected_avatar", choice)
	stage.set_appearance(color, headgear, choice)
	for index in range(avatar_buttons.size()):
		Chrome.set_button_style(avatar_buttons[index], index == choice)
		avatar_buttons[index].text = ("✓  " if index == choice else "") + Models.AVATARS[index]
	for index in range(color_buttons.size()):
		var button := color_buttons[index]
		var suit := Models.avatar_albedo(index, choice)
		var title := Models.avatar_color_name(index, choice)
		button.text = ("✓  " if index == color else "") + title
		button.tooltip_text = title
		var ink := Color("#151823")
		var outline := ink if index == color else Chrome.EDGE
		button.add_theme_stylebox_override("normal", Chrome.style(suit, outline, 10, 12.0, 2))
		button.add_theme_stylebox_override("hover", Chrome.style(suit, ink, 10, 12.0, 2))
		button.add_theme_stylebox_override("pressed", Chrome.style(suit, ink, 10, 12.0, 3))
		button.add_theme_stylebox_override("hover_pressed", Chrome.style(suit, ink, 10, 12.0, 3))
		for state in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
			button.add_theme_color_override(state, ink)
	for index in range(headgear_buttons.size()):
		Chrome.set_button_style(headgear_buttons[index], headgear == index)


func _picked_color() -> int:
	return int(get_meta("selected_color", 0))


func _picked_headgear() -> int:
	return int(get_meta("selected_headgear", 0))


func _picked_avatar() -> int:
	return int(get_meta("selected_avatar", 0))


func fit() -> void:
	if not header:
		return
	compact = size.x < 620.0
	var portrait := size.x < 470.0 or size.x < size.y * 0.96
	var h := touch_height() + 14.0 if is_touch else 61.0
	header.position = Vector2.ZERO
	header.size = Vector2(size.x, h)
	brand.visible = size.x > 860
	nickname.visible = size.x > 760
	for i in range(tabs.size()):
		var t := tabs[i]
		var normal := t.get_theme_stylebox("normal") as StyleBoxFlat
		if normal.skew.is_zero_approx() == (not compact):
			_style_tab(t, i == tab)
		t.custom_minimum_size.y = touch_height() if is_touch else 44.0
		t.add_theme_font_size_override("font_size", 15 if compact else (22 if is_touch else 19))
	for c in color_buttons + avatar_buttons:
		c.custom_minimum_size.y = touch_height() if is_touch else 55.0
	for c in headgear_buttons:
		c.custom_minimum_size.y = maxf(62.0, touch_height()) if is_touch else 70.0
	for c in loadout_buttons:
		c.custom_minimum_size.y = touch_height() if is_touch else 46.0
	settings_host.custom_minimum_size.y = 110.0
	settings_tabs.add_theme_constant_override("h_separation", 5 if compact else 9)
	var left := 10.0 if portrait else clampf(size.x * (0.25 if is_touch else 0.31), 128.0, maxf(128.0, size.x - 420.0))
	var top := maxf(h + 90.0, size.y * 0.30) if portrait else h + 13.0
	content_box.position = Vector2(left, top)
	var width := maxf(230.0, size.x - left - 12.0)
	preview.custom_minimum_size.y = clampf(size.y - 415.0, 124.0, 310.0)
	tiles.columns = 3 if width >= 506 else 1
	for card in kit_summary:
		card.custom_minimum_size.y = clampf(size.y * 0.38, 193, 265) if tiles.columns == 3 else 186.0
	var footer_height := play_footer.get_combined_minimum_size().y if tab == 0 else 0.0
	var room_height := size.y - top - footer_height - 22
	practice.custom_minimum_size.y = touch_height() if is_touch else 44.0
	map_banner.visible = room_height >= 305
	map_banner.custom_minimum_size.y = clampf(room_height - 210, 77, clampf(size.y * 0.25, 144, 224))
	play_footer.position = Vector2(left, size.y - footer_height - 10.0)
	play_footer.size = Vector2(width, footer_height)
	content_box.size = Vector2(width, maxf(128.0, size.y - top - 12.0 - footer_height - (8.0 if tab == 0 else 0.0)))
	var desktop_settings := not is_touch and width >= 580.0
	if settings_sidebar.visible != desktop_settings:
		settings_sidebar.visible = desktop_settings
		settings_tabs.visible = not desktop_settings
		var target: Container = settings_sidebar if desktop_settings else settings_tabs
		for option in settings_nav:
			if option.get_parent() != target:
				option.reparent(target, false)
	if stage.has_method("set_compact_portrait"):
		stage.call("set_compact_portrait", portrait)

func touch_height() -> float:
	var scale := get_viewport().get_visible_rect().size.y / maxf(1.0, float(DisplayServer.window_get_size().y))
	return clampf(ceilf(44.0 * scale), 56.0, 94.0)
