extends Node

# Phone and touch-screen interface. Physics, items, damage and networking are
# the same code as on PC; this node only adds what a phone needs on top of the
# shared interface: on-screen controls, the touch settings page, colour themes
# and the phone layout of menus and HUD. interface.gd creates it on touch
# devices (tests call attach() directly); the PC build never does, so the
# desktop interface and its key/mouse controls stay untouched.

const Layout := preload("res://game/mobile/touch_layout.gd")
const LayoutEditor := preload("res://game/mobile/touch_layout_editor.gd")
const TouchControls := preload("res://game/mobile/touch_controls.gd")
const MobileTheme := preload("res://game/mobile/mobile_theme.gd")
const Inventory := preload("res://game/items/room_inventory.gd")

const LOOK_MIN := 0.5
const LOOK_MAX := 6.0
const OPACITY_MIN := 0.15
const OPACITY_MAX := 1.0

# interface.gd; untyped so this layer only depends on its public members.
var ui
var touch: TouchControls
var page: Control
var category: Button
var look_slider: HSlider
var scale_slider: HSlider
var opacity_slider: HSlider
var look_value: Label
var scale_value: Label
var opacity_value: Label
var theme_buttons: Dictionary[String, Button] = {}
var theme_id := MobileTheme.DEFAULT_THEME
var editor: LayoutEditor
var layout_overrides: Dictionary = {}


static func attach(interface) -> Node:
	var mobile := new()
	mobile.name = "MobileInterface"
	mobile.ui = interface
	interface.add_child(mobile)
	mobile._build()
	return mobile


func _build() -> void:
	touch = TouchControls.new()
	touch.hotbar = ui.hotbar
	touch.status_panel = ui.body_status
	ui.body_status.expanded_scale = 0.58
	ui.body_status.list_width = 220.0
	ui.body_status.set_touch_summary()
	ui.body_status.set_expanded(ui.body_status.expanded)
	ui.hud.add_child(touch)
	_build_settings_page()
	editor = LayoutEditor.new()
	editor.name = "TouchLayoutEditor"
	editor.z_index = 45
	ui.add_child(editor)
	editor.applied.connect(func(value: Dictionary):
		set_layout(value)
		ui.touch_layout_changed.emit(layout_overrides))
	ui.direct_address.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_URL
	ui.chat_view.entry.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_DEFAULT


func _process(_delta: float) -> void:
	_avoid_keyboard()


# --- Settings ---------------------------------------------------------------

func _build_settings_page() -> void:
	category = ui._button(ui.settings_category_list, "Сенсорное управление")
	ui.settings_category_list.move_child(category, ui.video_category.get_index() + 1)
	var card: VBoxContainer = ui._card(ui.settings_center, 440)
	page = card.get_parent()
	ui.register_settings_page(category, page)
	ui._label(card, "Сенсорное управление", 32)
	var look: Array = ui._slider_row(card, "Чувствительность обзора", LOOK_MIN, LOOK_MAX, 0.1)
	look_slider = look[0]
	look_value = look[1]
	var size_row: Array = ui._slider_row(card, "Размер кнопок", TouchControls.MIN_SCALE, TouchControls.MAX_SCALE, 0.05)
	scale_slider = size_row[0]
	scale_value = size_row[1]
	var fade: Array = ui._slider_row(card, "Непрозрачность кнопок", OPACITY_MIN, OPACITY_MAX, 0.05)
	opacity_slider = fade[0]
	opacity_value = fade[1]
	for slider: HSlider in [look_slider, scale_slider, opacity_slider]:
		slider.value_changed.connect(func(_value: float):
			_show_values()
			ui.touch_settings_changed.emit(look_slider.value, scale_slider.value, opacity_slider.value))
	var editor_button: Button = ui._button(card, "Настроить раскладку HUD")
	editor_button.pressed.connect(open_editor)
	ui._label(card, "Цветовая тема", 16, ui.MUTED)
	var themes := HFlowContainer.new()
	themes.add_theme_constant_override("h_separation", 10)
	themes.add_theme_constant_override("v_separation", 10)
	card.add_child(themes)
	for entry: Dictionary in MobileTheme.THEMES:
		var choice: Button = ui._button(themes, entry.name)
		choice.toggle_mode = true
		choice.custom_minimum_size.x = 150
		var id: String = entry.id
		choice.pressed.connect(func():
			ui.set_mobile_theme(id)
			ui.theme_changed.emit(theme_id))
		theme_buttons[id] = choice
	var hint: Label = ui._label(card, "Левый палец — джойстик движения, правая часть экрана — обзор.\nБег, присед и прицел включаются и выключаются касанием.", 14, ui.MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ui._button(card, "Назад").pressed.connect(ui._show_settings_categories)
	page.hide()


func set_touch_settings(look_sensitivity: float, button_scale: float, opacity: float) -> void:
	look_slider.set_value_no_signal(look_sensitivity)
	scale_slider.set_value_no_signal(button_scale)
	opacity_slider.set_value_no_signal(opacity)
	_show_values()
	touch.configure(button_scale, opacity)
	ui._fit_hud()


func _show_values() -> void:
	look_value.text = "%.1f" % look_slider.value
	scale_value.text = "%d%%" % roundi(scale_slider.value * 100.0)
	opacity_value.text = "%d%%" % roundi(opacity_slider.value * 100.0)


func set_theme(id: String) -> void:
	theme_id = id if MobileTheme.valid(id) else MobileTheme.DEFAULT_THEME
	for key: String in theme_buttons:
		theme_buttons[key].set_pressed_no_signal(key == theme_id)
	var colors := MobileTheme.theme_of(theme_id)
	# Keep the new front deck consistent with desktop; the chosen theme
	# still applies to pause and other phone-specific legacy screens.
	for layer in [ui.overlay, ui.loading_layer]:
		MobileTheme.apply(layer, colors)
	ui._restyle_settings()
	ui.chat_view.set_meta("mobile_skip", true)
	ui._fit_layout()


func controls_hint() -> String:
	return "Левый джойстик — движение, правая часть экрана — обзор.\nКасание слота выбирает предмет."


# --- Layout -----------------------------------------------------------------

# Menus fill the safe area, cards take the safe width up to a comfortable
# maximum, and the pilot preview shrinks to leave room.
func fit_menus() -> void:
	var safe := touch.safe_rect()
	if editor and editor.visible:
		_refresh_editor.call_deferred()
	for layer: Control in ui.menu_layers():
		layer.set_anchors_preset(Control.PRESET_TOP_LEFT)
		layer.position = safe.position
		layer.size = safe.size
	var width := clampf(safe.size.x - 2.0 * MobileTheme.CARD_MARGIN - 32.0, 280.0, 640.0)
	for column: VBoxContainer in ui.cards:
		column.custom_minimum_size.x = width
	ui._fit_docked_cards()


# The HUD keeps clear of the controls and the safe area: slots stay bottom
# centre above the system bar, the magazines move to the top-right corner
# under the pause and chat buttons.
func fit_hud() -> void:
	touch.layout()
	var hotbar: Control = ui.hotbar
	hotbar.scale = Vector2.ONE
	var view: Vector2 = ui.get_viewport().get_visible_rect().size
	var safe := touch.safe_rect()
	var bottom_inset: float = view.y - safe.end.y
	var slot: float = ui.SLOT_SIZE
	var width: float = slot * Inventory.SLOT_COUNT + ui.SLOT_GAP * (Inventory.SLOT_COUNT - 1)
	var gap: Vector2 = touch.bottom_gap(slot + 20.0 + 10.0)
	var middle := safe.get_center().x
	if gap.y - gap.x >= width + 16.0:
		# Bottom centre when it fits, else centred in the free span.
		middle = clampf(middle, gap.x + 8.0 + width / 2.0, gap.y - 8.0 - width / 2.0)
		hotbar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		hotbar.offset_top = -20.0 - slot - bottom_inset
		hotbar.offset_bottom = -20.0 - bottom_inset
	else:
		# Narrow screens: no room between the thumbs, so the slots go to the top.
		hotbar.set_anchors_preset(Control.PRESET_CENTER_TOP)
		hotbar.offset_top = touch.top_row_bottom() - TouchControls.TOP_ROW + 10.0
		hotbar.offset_bottom = hotbar.offset_top + slot
	hotbar.offset_left = middle - view.x * 0.5 - width / 2.0
	hotbar.offset_right = hotbar.offset_left + width
	_apply_widget("hotbar", hotbar)
	_apply_widget("reticle", ui.aim_dot)


func status_corner() -> Vector2:
	var corner := touch.safe_rect().position + Vector2(20, 20)
	if ui.body_status.expanded:
		# On narrow phones the slots sit at the top; open the panel below them.
		var hot := Rect2(ui.hotbar.position, ui.hotbar.size)
		if Rect2(corner, ui.body_status.size).intersects(hot.grow(6.0)):
			corner.y = hot.end.y + 10.0
	return corner


func place_magazines(gauge: Control) -> void:
	gauge.scale = Vector2.ONE
	var view: Vector2 = ui.get_viewport().get_visible_rect().size
	var safe := touch.safe_rect()
	gauge.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	gauge.offset_right = safe.end.x - view.x - 28.0
	gauge.offset_left = gauge.offset_right - gauge.custom_minimum_size.x
	gauge.offset_top = touch.top_row_bottom()
	gauge.offset_bottom = gauge.offset_top + gauge.custom_minimum_size.y
	_apply_widget("magazines", gauge)


func set_layout(value: Dictionary) -> void:
	layout_overrides = Layout.sanitize(value)
	touch.set_layout_overrides(layout_overrides)
	ui._fit_hud()


func _widgets() -> Dictionary:
	return {
		"hotbar": ui.hotbar, "status": ui.body_status, "chat_panel": ui.chat_view,
		"magazines": ui.ammo_gauge, "score": ui.score_panel, "reticle": ui.aim_dot,
	}


func fit_widgets() -> void:
	var widgets := _widgets()
	for id in ["status", "chat_panel", "score"]:
		_apply_widget(id, widgets[id])


func _apply_widget(id: String, node: Control) -> void:
	node.scale = Vector2.ONE
	node.pivot_offset = Vector2.ZERO
	if not layout_overrides.has(id):
		return
	var safe := touch.safe_rect().grow(-4.0)
	var entry: Dictionary = layout_overrides[id]
	var factor := Layout.factor(entry, node.size, safe)
	if id == "reticle":
		node.pivot_offset = node.size * 0.5
	else:
		var baseline := node.position + node.size * 0.5
		var dimensions := node.size * factor
		node.position = Layout.center(entry, baseline, dimensions, safe) - dimensions * 0.5
	node.scale = Vector2.ONE * factor


func open_editor() -> void:
	# A fresh draft cannot leak into the live HUD until the user saves.
	_show_editor(layout_overrides)


func _refresh_editor() -> void:
	if editor.visible:
		_show_editor(editor.draft)


func _show_editor(draft: Dictionary) -> void:
	var icons := {}
	for id: String in touch.centers:
		var texture: Texture2D = touch.icons.get(touch.icon_name(id))
		if texture:
			icons[id] = texture
	editor.begin(touch.safe_rect(), _sample_editor_layout({}), icons, draft, _sample_editor_layout, touch.opacity)


func _sample_editor_layout(value: Dictionary) -> Dictionary:
	# Both preview and gameplay go through the same safe-area layout. This
	# temporary snapshot is restored before the engine draws or saves anything.
	var current := layout_overrides
	set_layout(value)
	var safe := touch.safe_rect()
	var shapes := {
		"stick": Rect2(touch.stick_home - Vector2.ONE * touch.stick_radius(), Vector2.ONE * touch.stick_radius() * 2.0),
	}
	for id: String in touch.centers:
		var radius: float = touch.radii[id]
		shapes[id] = Rect2(touch.centers[id] - Vector2.ONE * radius, Vector2.ONE * radius * 2.0)
	var widgets := _widgets()
	for id: String in widgets:
		var node: Control = widgets[id]
		var transform := node.get_global_transform_with_canvas()
		var rect := Rect2(transform.origin, transform * node.size - transform.origin)
		if id == "magazines" and rect.size.x < 10.0:
			rect = Rect2(safe.end.x - 78.0, touch.top_row_bottom(), 50.0, 50.0)
		shapes[id] = rect
	set_layout(current)
	return shapes


# Lift the focused text field above the on-screen keyboard.
func _avoid_keyboard() -> void:
	var safe := touch.safe_rect()
	var keyboard := DisplayServer.virtual_keyboard_get_height() if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD) else 0
	var focused := ui.get_viewport().gui_get_focus_owner() as LineEdit
	var view: Vector2 = ui.get_viewport().get_visible_rect().size
	var window := Vector2(DisplayServer.window_get_size())
	var covered := float(keyboard) * (view.y / maxf(1.0, window.y))
	for layer: Control in [ui.main_menu, ui.settings_layer]:
		var lift := 0.0
		if covered > 0.0 and focused and focused.is_visible_in_tree() and layer.is_ancestor_of(focused):
			var field_bottom_at_rest := focused.get_global_rect().end.y - layer.position.y + safe.position.y
			var visible_bottom := minf(safe.end.y, view.y - covered)
			lift = clampf(field_bottom_at_rest + 12.0 - visible_bottom, 0.0, covered)
		var y := safe.position.y - lift
		if not is_equal_approx(layer.position.y, y):
			layer.position.y = y
