extends RefCounted

# Phone and tablet look for the menus: bigger type, tall touch targets, more
# spacing and a choice of colour themes. Desktop never calls this, so its
# interface keeps the original look.

const THEMES := [
	{"id": "ocean", "name": "Океан", "accent": Color("#4fc3c9"), "panel": Color("#16242b"), "ink": Color("#0d171c"),
		"border": Color("#2b4651"), "shade": Color("#081014e6"), "text": Color("#eaf6f7"), "muted": Color("#93b3b9")},
	{"id": "ember", "name": "Янтарь", "accent": Color("#f0a04b"), "panel": Color("#2a1f19"), "ink": Color("#18110d"),
		"border": Color("#55402f"), "shade": Color("#120b08e6"), "text": Color("#f8efe6"), "muted": Color("#c2aa94")},
	{"id": "moss", "name": "Мох", "accent": Color("#9ccc65"), "panel": Color("#1c2619"), "ink": Color("#10160e"),
		"border": Color("#3a4c33"), "shade": Color("#0a0f08e6"), "text": Color("#eef5e9"), "muted": Color("#a3b79a")},
	{"id": "violet", "name": "Сирень", "accent": Color("#b39ddb"), "panel": Color("#211d2c"), "ink": Color("#13111a"),
		"border": Color("#433a58"), "shade": Color("#0c0a12e6"), "text": Color("#f1eef8"), "muted": Color("#aea6c2")},
]
const DEFAULT_THEME := "ocean"
const FONT_SCALE := 1.4
const MIN_FONT := 19
const BUTTON_HEIGHT := 64.0
const FIELD_HEIGHT := 58.0
const SLIDER_HEIGHT := 56.0
const SEPARATION := 16
const CARD_MARGIN := 30.0
const RADIUS := 14


static func theme_of(id: String) -> Dictionary:
	for entry: Dictionary in THEMES:
		if entry.id == id:
			return entry
	return THEMES[0]


static func valid(id: String) -> bool:
	for entry: Dictionary in THEMES:
		if entry.id == id:
			return true
	return false


static func style(background: Color, outline: Color, width := 2) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = background
	box.border_color = outline
	box.set_border_width_all(width)
	box.set_corner_radius_all(RADIUS)
	box.content_margin_left = 20.0
	box.content_margin_right = 20.0
	box.content_margin_top = 10.0
	box.content_margin_bottom = 10.0
	return box


static func knob(color: Color, size: int) -> ImageTexture:
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var center := Vector2(size, size) * 0.5
	for y in range(size):
		for x in range(size):
			var d := Vector2(x + 0.5, y + 0.5).distance_to(center)
			var alpha := clampf(size * 0.5 - d, 0.0, 1.0)
			image.set_pixel(x, y, Color(color, alpha))
	return ImageTexture.create_from_image(image)


# Restyle every control below root. Base font sizes are remembered on first
# use, so the theme can be switched again without compounding the scale.
static func apply(root: Node, colors: Dictionary) -> void:
	var grab := knob(colors.text, 34)
	var grab_lit := knob(colors.accent, 34)
	for node in [root] + root.find_children("*", "", true, false):
		_restyle(node, colors, grab, grab_lit)


static func _font_size(control: Control, key: String, fallback: int) -> int:
	var meta := "mobile_base_" + key
	if not control.has_meta(meta):
		control.set_meta(meta, control.get_theme_font_size(key) if control.has_theme_font_size_override(key) else fallback)
	return maxi(MIN_FONT, roundi(int(control.get_meta(meta)) * FONT_SCALE))


static func _restyle(node: Node, c: Dictionary, grab: Texture2D, grab_lit: Texture2D) -> void:
	if node.has_meta("mobile_skip"):
		return
	if node is Button:
		var button := node as Button
		var primary: bool = button.get_meta("primary", false)
		button.add_theme_font_size_override("font_size", _font_size(button, "font_size", 16))
		if not button is CheckButton:
			button.custom_minimum_size.y = maxf(button.custom_minimum_size.y, BUTTON_HEIGHT)
			var fill: Color = c.accent if primary else c.ink
			button.add_theme_stylebox_override("normal", style(fill, c.border if not primary else c.accent))
			button.add_theme_stylebox_override("hover", style(fill.lightened(0.08), c.accent))
			button.add_theme_stylebox_override("pressed", style(c.accent, c.accent))
			button.add_theme_stylebox_override("hover_pressed", style(c.accent.lightened(0.1), c.accent))
			button.add_theme_stylebox_override("focus", style(Color.TRANSPARENT, c.accent, 3))
			button.add_theme_stylebox_override("disabled", style(c.panel, c.border))
			var on_fill: Color = c.ink if primary else c.text
			for key in ["font_color", "font_hover_color", "font_focus_color"]:
				button.add_theme_color_override(key, on_fill)
			button.add_theme_color_override("font_pressed_color", c.ink)
			button.add_theme_color_override("font_hover_pressed_color", c.ink)
			button.add_theme_color_override("font_disabled_color", c.muted)
		else:
			button.custom_minimum_size.y = maxf(button.custom_minimum_size.y, BUTTON_HEIGHT * 0.85)
			button.add_theme_color_override("font_color", c.text)
			button.add_theme_color_override("font_pressed_color", c.text)
			button.add_theme_color_override("font_hover_color", c.text)
	elif node is Label:
		var label := node as Label
		label.add_theme_font_size_override("font_size", _font_size(label, "font_size", 16))
		var role: String = label.get_meta("role", "text")
		label.add_theme_color_override("font_color", c.accent if role == "accent" else c.muted if role == "muted" else c.text)
	elif node is LineEdit:
		var field := node as LineEdit
		field.add_theme_font_size_override("font_size", _font_size(field, "font_size", 16))
		field.custom_minimum_size.y = maxf(field.custom_minimum_size.y, FIELD_HEIGHT)
		field.add_theme_stylebox_override("normal", style(c.ink, c.border))
		field.add_theme_stylebox_override("focus", style(c.ink, c.accent, 3))
		field.add_theme_color_override("font_color", c.text)
		field.add_theme_color_override("font_placeholder_color", c.muted)
	elif node is HSlider:
		var slider := node as HSlider
		slider.custom_minimum_size.y = maxf(slider.custom_minimum_size.y, SLIDER_HEIGHT)
		var track := style(c.ink, c.border)
		track.content_margin_top = 6.0
		track.content_margin_bottom = 6.0
		var filled := style(c.accent, c.accent)
		filled.content_margin_top = 6.0
		filled.content_margin_bottom = 6.0
		slider.add_theme_stylebox_override("slider", track)
		slider.add_theme_stylebox_override("grabber_area", filled)
		slider.add_theme_stylebox_override("grabber_area_highlight", filled)
		slider.add_theme_icon_override("grabber", grab)
		slider.add_theme_icon_override("grabber_highlight", grab_lit)
	elif node is ItemList:
		var list := node as ItemList
		list.add_theme_font_size_override("font_size", _font_size(list, "font_size", 16))
		list.add_theme_constant_override("v_separation", 22)
		list.custom_minimum_size.y = maxf(list.custom_minimum_size.y, 150.0)
		list.add_theme_stylebox_override("panel", style(c.ink, c.border))
		list.add_theme_stylebox_override("selected", style(c.accent.darkened(0.55), c.accent))
		list.add_theme_stylebox_override("selected_focus", style(c.accent.darkened(0.55), c.accent))
		list.add_theme_color_override("font_color", c.text)
		list.add_theme_color_override("font_selected_color", c.text)
	elif node is PanelContainer and node.has_meta("card"):
		var card := style(c.panel, c.border)
		for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
			card.set_content_margin(side, CARD_MARGIN)
		card.set_corner_radius_all(RADIUS + 6)
		(node as PanelContainer).add_theme_stylebox_override("panel", card)
	elif node is BoxContainer and node.has_meta("card_column"):
		(node as BoxContainer).add_theme_constant_override("separation", SEPARATION)
	elif node is ColorRect and node.has_meta("shade"):
		(node as ColorRect).color = c.shade if node.get_meta("shade") == "overlay" else Color(c.ink, 1.0)
	elif node is ProgressBar:
		var bar := node as ProgressBar
		bar.custom_minimum_size.y = 16.0
		var fill := style(c.accent, c.accent, 0)
		bar.add_theme_stylebox_override("fill", fill)
		bar.add_theme_stylebox_override("background", style(c.ink, c.border, 0))
