extends RefCounted

const TEXT := Color("#f3f2f6")
const MUTED := Color("#b5bccb")
const ACCENT := Color("#ff8b36")
const PANEL := Color("#202432ed")
const EDGE := Color("#5d647a")
const INK := Color("#2d3243")


static func style(fill: Color, outline: Color, radius := 12, margin := 12.0, stroke := 1) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = outline
	s.set_border_width_all(stroke)
	s.set_corner_radius_all(radius)
	s.content_margin_left = margin
	s.content_margin_right = margin
	s.content_margin_top = margin * 0.62
	s.content_margin_bottom = margin * 0.62
	return s


static func panel(fill := PANEL, radius := 19, margin := 18.0, outline := EDGE) -> PanelContainer:
	var node := PanelContainer.new()
	node.add_theme_stylebox_override("panel", style(fill, outline, radius, margin, 2))
	return node


static func button(value: String, primary := false, height := 47.0) -> Button:
	var b := Button.new()
	b.text = value
	b.custom_minimum_size.y = height
	b.add_theme_font_size_override("font_size", 17)
	set_button_style(b, primary)
	return b


static func set_button_style(b: Button, primary := false) -> void:
	var fill := Color("#d75713") if primary else INK
	var border := ACCENT if primary else EDGE
	b.add_theme_stylebox_override("normal", style(fill, border, 10, 14.0, 1))
	b.add_theme_stylebox_override("hover", style(fill.lightened(0.13), border, 10, 14.0, 2))
	b.add_theme_stylebox_override("pressed", style(Color("#ee7220"), Color("#ffb371"), 10, 14.0, 2))
	b.add_theme_stylebox_override("hover_pressed", style(Color("#f37b27"), Color("#ffc18a"), 10, 14.0, 2))
	b.add_theme_stylebox_override("focus", style(Color.TRANSPARENT, Color("#ffd299"), 10, 14.0, 2))
	b.add_theme_stylebox_override("disabled", style(Color("#262a37"), Color("#494e60"), 10, 14.0, 1))
	for key in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(key, Color.WHITE)
	b.add_theme_color_override("font_disabled_color", Color("#aaafbc"))


static func label(value: String, px: int, shade := TEXT) -> Label:
	var l := Label.new()
	l.text = value
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_color", shade)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func theme_slider(slider: HSlider, touchscreen: bool) -> void:
	var color := TEXT
	var diameter := 36 if touchscreen else 22
	var scale := slider.get_viewport().get_visible_rect().size.y / maxf(1.0, float(DisplayServer.window_get_size().y))
	slider.custom_minimum_size.y = clampf(ceilf(48.0 * scale), 58.0, 96.0) if touchscreen else 36.0
	var track := style(Color("#555b70"), Color.TRANSPARENT, 5, 0)
	track.content_margin_top = 4.5
	track.content_margin_bottom = 4.5
	var fill := style(ACCENT, Color.TRANSPARENT, 5, 0)
	fill.content_margin_top = 4.5
	fill.content_margin_bottom = 4.5
	slider.add_theme_stylebox_override("slider", track)
	slider.add_theme_stylebox_override("grabber_area", fill)
	slider.add_theme_stylebox_override("grabber_area_highlight", fill)
	var image := Image.create(diameter, diameter, false, Image.FORMAT_RGBA8)
	var center := Vector2(diameter, diameter) / 2.0
	for y in range(diameter):
		for x in range(diameter):
			var alpha := clampf(center.x - 0.6 - Vector2(x + 0.5, y + 0.5).distance_to(center), 0.0, 1.0)
			image.set_pixel(x, y, Color(color, alpha))
	var texture := ImageTexture.create_from_image(image)
	slider.add_theme_icon_override("grabber", texture)
	slider.add_theme_icon_override("grabber_highlight", texture)
