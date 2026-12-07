extends Control
## One translucent white magazine silhouette per magazine the pilot owns.
## The first silhouette is the magazine in the pistol and fills by rounds left.

const Catalog := preload("res://game/items/item_catalog.gd")
const MAG_SIZE := Vector2(18, 44)
const GAP := 10.0
const OUTLINE := Color(1, 1, 1, 0.62)
const EMPTY := Color(1, 1, 1, 0.10)
const FULL := Color(1, 1, 1, 0.46)

## Rounds in the loaded magazine, or -1 when the pistol holds none.
var loaded := -1
var spare := 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_state(rounds: int, spare_magazines: int) -> void:
	if rounds == loaded and spare_magazines == spare:
		return
	loaded = rounds
	spare = spare_magazines
	queue_redraw()


func _draw() -> void:
	var fills: Array[float] = []
	if loaded >= 0:
		fills.append(clampf(float(loaded) / Catalog.MAGAZINE, 0.0, 1.0))
	for index in range(spare):
		fills.append(1.0)
	var x := size.x
	for fill in fills:
		x -= MAG_SIZE.x
		_draw_magazine(Vector2(x, size.y - MAG_SIZE.y), fill)
		x -= GAP


func _draw_magazine(at: Vector2, fill: float) -> void:
	# Slight forward rake like a pistol magazine, with a wider base plate.
	var body := PackedVector2Array([
		at + Vector2(3, 0), at + Vector2(MAG_SIZE.x, 0),
		at + Vector2(MAG_SIZE.x - 2, MAG_SIZE.y - 5), at + Vector2(1, MAG_SIZE.y - 5)])
	draw_colored_polygon(body, EMPTY)
	if fill > 0.0:
		var height := MAG_SIZE.y - 5
		var top := height * (1.0 - fill)
		var shift := 2.0 * top / height
		var level := PackedVector2Array([
			at + Vector2(3 - shift, top), at + Vector2(MAG_SIZE.x - shift, top),
			at + Vector2(MAG_SIZE.x - 2, height), at + Vector2(1, height)])
		draw_colored_polygon(level, FULL)
	var closed := body.duplicate()
	closed.append(body[0])
	draw_polyline(closed, OUTLINE, 1.5, true)
	draw_rect(Rect2(at + Vector2(-1, MAG_SIZE.y - 5), Vector2(MAG_SIZE.x + 1, 5)), OUTLINE)
