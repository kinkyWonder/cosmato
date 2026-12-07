extends Control

signal submitted(text: String)

const RoomChat := preload("res://game/network/room_chat.gd")
const Controls := preload("res://game/ui/room_controls.gd")
const TEXT := Color("#edeff0")

var preview_list: VBoxContainer
var history_panel: PanelContainer
var history_text: RichTextLabel
var entry: LineEdit
var has_history := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	position = Vector2(20, 20)
	size = Vector2(420, 270)

	var preview_clip := Control.new()
	preview_clip.size = size
	preview_clip.clip_contents = true
	preview_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(preview_clip)
	preview_list = VBoxContainer.new()
	preview_list.size.x = size.x
	preview_list.add_theme_constant_override("separation", 5)
	preview_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview_clip.add_child(preview_list)

	history_panel = PanelContainer.new()
	history_panel.size = size
	history_panel.add_theme_stylebox_override("panel", _background(Color("#202427f4")))
	history_panel.hide()
	add_child(history_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	history_panel.add_child(column)
	history_text = RichTextLabel.new()
	history_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	history_text.add_theme_color_override("default_color", TEXT)
	history_text.add_theme_font_size_override("normal_font_size", 15)
	history_text.scroll_following = true
	column.add_child(history_text)
	entry = LineEdit.new()
	entry.placeholder_text = "Сообщение"
	entry.max_length = RoomChat.MESSAGE_LIMIT
	entry.custom_minimum_size.y = 34.0
	entry.add_theme_stylebox_override("normal", _background(Color("#171a1c")))
	entry.add_theme_color_override("font_color", TEXT)
	entry.add_theme_font_size_override("font_size", 15)
	entry.text_submitted.connect(func(text: String): submitted.emit(text))
	column.add_child(entry)


func set_open(value: bool) -> void:
	history_panel.visible = value
	if value:
		_clear_previews()
		entry.grab_focus()
		# On touch screens start editing at once so the on-screen keyboard opens.
		if Controls.touch_active:
			entry.edit()
		history_text.scroll_to_line.call_deferred(maxi(0, history_text.get_line_count() - 1))
	else:
		entry.release_focus()
		entry.clear()


func replace_history(lines: PackedStringArray) -> void:
	_clear_previews()
	history_text.clear()
	has_history = not lines.is_empty()
	if has_history:
		history_text.add_text("\n".join(lines))


func show_message(line: String) -> void:
	history_text.add_text("\n" + line if has_history else line)
	has_history = true
	if history_panel.visible:
		return

	var row := PanelContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_stylebox_override("panel", _background(Color("#202427d9")))
	preview_list.add_child(row)
	preview_list.move_child(row, 0)
	var label := Label.new()
	label.text = line
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", 15)
	label.add_theme_color_override("font_color", TEXT)
	row.add_child(label)
	var fade := row.create_tween()
	fade.tween_interval(2.0)
	fade.tween_property(row, "modulate:a", 0.0, 1.0)
	fade.tween_callback(row.queue_free)


func _clear_previews() -> void:
	for row in preview_list.get_children():
		preview_list.remove_child(row)
		row.queue_free()


func _background(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = Color("#41484b")
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 12.0
	style.content_margin_right = 12.0
	style.content_margin_top = 7.0
	style.content_margin_bottom = 7.0
	return style
