extends Control

# One translucent white magazine silhouette per magazine the pilot still has.
# The loaded magazine is drawn first and fills by its share of rounds left.

const Catalog := preload("res://game/items/item_catalog.gd")
const MAG_SIZE := Vector2(20, 50)
const GAP := 10.0
const SHELL := Color(1, 1, 1, 0.20)
const OUTLINE := Color(1, 1, 1, 0.55)
const FILL := Color(1, 1, 1, 0.74)

var loaded := -1
var capacity := Catalog.MAGAZINE
var spares := PackedInt32Array()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_magazines(loaded_rounds: int, spare_rounds: PackedInt32Array, magazine_capacity := Catalog.MAGAZINE) -> void:
	capacity = maxi(1, magazine_capacity)
	loaded = loaded_rounds
	spares = spare_rounds
	var count := magazine_count()
	custom_minimum_size = Vector2(maxf(0.0, count * MAG_SIZE.x + maxf(0, count - 1) * GAP), MAG_SIZE.y)
	visible = count > 0
	queue_redraw()


func magazine_count() -> int:
	return int(loaded >= 0) + spares.size()


# Fill fractions in drawing order, the loaded magazine first.
func fills() -> PackedFloat32Array:
	var values := PackedFloat32Array()
	if loaded >= 0:
		values.append(clampf(float(loaded) / capacity, 0.0, 1.0))
	for rounds in spares:
		values.append(0.0 if rounds == -1 else clampf(float(rounds) / capacity, 0.0, 1.0))
	return values


static func silhouette(origin: Vector2, scale: float) -> PackedVector2Array:
	# Slightly curved box magazine with a wider base plate.
	var points := PackedVector2Array([
		Vector2(0.18, 0.0), Vector2(0.86, 0.0), Vector2(0.90, 0.08), Vector2(0.84, 0.10),
		Vector2(0.94, 0.86), Vector2(1.0, 0.88), Vector2(1.0, 1.0), Vector2(0.0, 1.0),
		Vector2(0.0, 0.88), Vector2(0.10, 0.86), Vector2(0.16, 0.10), Vector2(0.10, 0.08),
	])
	var out := PackedVector2Array()
	for point in points:
		out.append(origin + point * MAG_SIZE * scale)
	return out


func _draw() -> void:
	var values := fills()
	for index in range(values.size()):
		var origin := Vector2(index * (MAG_SIZE.x + GAP), 0)
		var shape := silhouette(origin, 1.0)
		draw_colored_polygon(shape, SHELL)
		var level := values[index]
		if level > 0.0:
			var top := origin.y + MAG_SIZE.y * (1.0 - level)
			var band := PackedVector2Array([Vector2(origin.x - 1, top), Vector2(origin.x + MAG_SIZE.x + 1, top),
				Vector2(origin.x + MAG_SIZE.x + 1, origin.y + MAG_SIZE.y + 1), Vector2(origin.x - 1, origin.y + MAG_SIZE.y + 1)])
			for piece in Geometry2D.intersect_polygons(shape, band):
				draw_colored_polygon(piece, FILL)
		var closed := shape.duplicate()
		closed.append(shape[0])
		draw_polyline(closed, OUTLINE if index > 0 or loaded < 0 else Color(1, 1, 1, 0.85), 1.5, true)

		var spare_index := index - int(loaded >= 0)
		if spare_index >= 0 and spares[spare_index] == -1:
			var font := get_theme_default_font()
			var glyph := "∞"
			var width := font.get_string_size(glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
			draw_string(font, origin + Vector2((MAG_SIZE.x - width) * 0.5, 28.0),
				glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color.WHITE)
