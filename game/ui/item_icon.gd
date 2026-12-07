extends Control
## Inventory silhouette drawn in slot space, so it stays crisp at any UI scale.

const Catalog := preload("res://game/items/item_catalog.gd")
const FILL := Color("#e9ecebf0")
const SHADE := Color("#0b0d0ecc")
const FUSE := Color("#f0b46a")

var kind := Catalog.Kind.NONE:
	set(value):
		if kind != value:
			kind = value
			queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	if kind == Catalog.Kind.DYNAMITE:
		_draw_dynamite()
	elif kind == Catalog.Kind.PISTOL:
		_draw_pistol()


# Three upright sticks bound by a strap, with a fuse curling out of the middle one.
func _draw_dynamite() -> void:
	var unit := minf(size.x, size.y) / 24.0
	var origin := size / 2.0 - Vector2(12, 12) * unit
	var sticks := [Rect2(5, 9, 4.4, 12), Rect2(9.8, 8, 4.4, 13), Rect2(14.6, 9, 4.4, 12)]
	for pass_index in range(2):
		var grow := 1.0 if pass_index == 0 else 0.0
		var color := SHADE if pass_index == 0 else FILL
		for stick: Rect2 in sticks:
			var box := Rect2(origin + stick.position * unit - Vector2.ONE * grow,
				stick.size * unit + Vector2.ONE * grow * 2.0)
			draw_rect(box, color)
	var strap := Rect2(origin + Vector2(4.4, 14) * unit, Vector2(15.2, 2.2) * unit)
	draw_rect(strap, SHADE)
	var fuse := PackedVector2Array()
	for step in range(9):
		var t := step / 8.0
		fuse.append(origin + Vector2(12 + sin(t * 3.4) * 3.2, 8 - t * 6.0) * unit)
	draw_polyline(fuse, SHADE, 2.4 * unit, true)
	draw_polyline(fuse, FILL, 1.2 * unit, true)
	draw_circle(fuse[fuse.size() - 1], 1.5 * unit, FUSE)


# Side profile: slide, trigger and raked grip.
func _draw_pistol() -> void:
	var unit := minf(size.x, size.y) / 24.0
	var origin := size / 2.0 - Vector2(12, 12) * unit
	var outline := PackedVector2Array([
		Vector2(2, 6), Vector2(21.5, 6), Vector2(22, 7), Vector2(22, 10.5), Vector2(13.6, 10.5),
		Vector2(13, 13.4), Vector2(10.8, 13.4), Vector2(10.4, 11.6), Vector2(9.6, 11.6),
		Vector2(10.2, 19.5), Vector2(9.6, 20.4), Vector2(5.2, 20.4), Vector2(4.4, 19.6),
		Vector2(3.4, 11.4), Vector2(2, 10.2)
	])
	var points := PackedVector2Array()
	for point in outline:
		points.append(origin + point * unit)
	var closed := points.duplicate()
	closed.append(points[0])
	draw_polyline(closed, SHADE, 2.2 * unit, true)
	draw_colored_polygon(points, FILL)
	draw_line(origin + Vector2(3, 8.4) * unit, origin + Vector2(21, 8.4) * unit, SHADE, 0.8 * unit)
