extends Control
## A small, interactive map selector painted with real in-engine captures.
## No second room, physics server or live render pass runs in the lobby.

signal selected(map_id: String)
const Maps := preload("res://game/maps/map_catalog.gd")
const Chrome := preload("res://game/ui/menu_chrome.gd")
const Sound := preload("res://game/audio/room_sound.gd")
var map_id := Maps.DEFAULT
var art := TextureRect.new()
var number := Chrome.label("", 14, Color("#93ffdf"))
var map_name := Chrome.label("", 33)
var blurb := Chrome.label("", 16)
var previous := Chrome.button("‹", false, 44)
var next := Chrome.button("›", false, 44)
var shade := TextureRect.new()


func _ready() -> void:
	custom_minimum_size.y = 151
	clip_contents = true
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	var overlay := GradientTexture2D.new()
	overlay.gradient = Gradient.new()
	overlay.gradient.offsets = PackedFloat32Array([0.0, 0.41, 0.76, 1.0])
	overlay.gradient.colors = PackedColorArray([
		Color("#0c1829ff"), Color("#0c192ce1"), Color("#0c1a3033"), Color("#121b2d80")])
	overlay.fill_to = Vector2(1, 0)
	shade.texture = overlay
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	for backdrop in [art, shade]:
		add_child(backdrop)
		backdrop.mouse_filter = MOUSE_FILTER_IGNORE
		backdrop.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var stripe := ColorRect.new()
	stripe.color = Color("#62e2c1")
	stripe.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(stripe)
	stripe.set_anchors_and_offsets_preset(PRESET_LEFT_WIDE)
	stripe.offset_right = 4
	for label in [number, map_name, blurb]:
		add_child(label)
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.add_theme_color_override("font_shadow_color", Color("#111627da"))
		label.add_theme_constant_override("shadow_offset_y", 1)
	blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	blurb.max_lines_visible = 2
	for button in [previous, next]:
		add_child(button)
		button.add_theme_font_size_override("font_size", 29)
		for state in ["normal", "hover", "pressed"]:
			var theme_box := button.get_theme_stylebox(state) as StyleBoxFlat
			theme_box.bg_color = Color("#131c30e3") if state == "normal" else Color("#bc5314ef")
			theme_box.border_color = Color("#f6f7fa88")
			theme_box.content_margin_top = 0
			theme_box.content_margin_bottom = 0
		button.tooltip_text = "Предыдущая карта" if button == previous else "Следующая карта"
		button.pressed.connect(_step.bind(-1 if button == previous else 1))
	resized.connect(fit)
	choose(map_id)


func choose(id: String) -> void:
	map_id = id if Maps.has_map(id) else Maps.DEFAULT
	if not is_node_ready():
		return
	art.texture = load("res://assets/outposts/" + map_id + ".jpg") as Texture2D
	map_name.text = Maps.LABELS[map_id]
	blurb.text = Maps.DETAILS[map_id]
	fit()


func fit() -> void:
	var tight := size.y < 123 or size.x < 460
	var side := 46.0 if size.y < 100 else 52.0
	var pad := 10.0 if tight else 16.0
	var space := maxf(size.x - 3.0 * pad - 2 * side - 8, 24)
	var serial := "%02d / %02d" % [Maps.PATHS.keys().find(map_id) + 1, Maps.PATHS.size()]
	number.text = serial if size.x < 360 else "КАРТА СЕРВЕРА    " + serial
	number.position = Vector2(pad, pad - 2)
	number.size = Vector2(space, 18)
	map_name.add_theme_font_size_override("font_size", 26 if tight else 36)
	map_name.position = Vector2(pad - 1, number.position.y + 20)
	map_name.size = Vector2(space, 36 if tight else 48)
	blurb.visible = not tight
	blurb.position = Vector2(pad, map_name.position.y + map_name.size.y + 4)
	blurb.size = Vector2(minf(size.x * 0.63, space), 47)
	previous.position = Vector2(size.x - pad - 8 - 2 * side, size.y - pad - side)
	next.position = Vector2(size.x - pad - side, size.y - pad - side)
	next.size = Vector2.ONE * side
	previous.size = next.size


func _step(direction: int) -> void:
	Sound.ui_click()
	var maps := Maps.PATHS.keys()
	choose(maps[posmod(maps.find(map_id) + direction, maps.size())])
	selected.emit(map_id)
