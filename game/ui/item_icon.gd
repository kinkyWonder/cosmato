extends Control

# Inventory slot silhouette drawn from polygons, so items differ by shape and
# stay readable without relying on colour. Shapes are defined in a 34×24 box.

const Catalog := preload("res://game/items/item_catalog.gd")
const BOX := Vector2(34, 24)
const FILL := Color("#e9eeec")
const EDGE := Color("#0e1012")
const DETAIL := Color("#2a2f33")

var kind := Catalog.Kind.NONE


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_kind(next_kind: int) -> void:
	if next_kind != kind:
		kind = next_kind
		queue_redraw()


static func stick(at: Vector2, length: float, thickness: float, angle: float) -> PackedVector2Array:
	var axis := Vector2.RIGHT.rotated(angle)
	var normal := axis.orthogonal()
	var points := PackedVector2Array()
	var half := thickness * 0.5
	for index in range(7):
		var a := PI * 0.5 + PI * index / 6.0
		points.append(at + axis * (half * cos(a)) + normal * (half * sin(a)))
	for index in range(7):
		var a := -PI * 0.5 + PI * index / 6.0
		points.append(at + axis * (length + half * cos(a)) + normal * (half * sin(a)))
	return points


# Bundle of three sticks with a tape band and a curled fuse with a spark.
static func dynamite_shapes() -> Dictionary:
	var angle := -0.42
	var sticks: Array[PackedVector2Array] = []
	for offset in [Vector2(3.0, 20.0), Vector2(5.5, 14.5), Vector2(8.0, 9.0)]:
		sticks.append(stick(offset, 18.0, 6.2, angle))
	var axis := Vector2.RIGHT.rotated(angle)
	var normal := axis.orthogonal()
	var band_center := Vector2(5.5, 14.5) + axis * 9.0
	var band := PackedVector2Array([band_center - axis * 2.2 - normal * 9.5, band_center + axis * 2.2 - normal * 9.5,
		band_center + axis * 2.2 + normal * 9.5, band_center - axis * 2.2 + normal * 9.5])
	var tip := Vector2(8.0, 9.0) + axis * 21.0
	var fuse := PackedVector2Array([tip, tip + Vector2(2.0, -1.0), tip + Vector2(3.0, -3.0), tip + Vector2(2.2, -4.4)])
	return {"parts": sticks, "band": band, "fuse": fuse, "spark": fuse[fuse.size() - 1]}


# Pistol in profile, muzzle to the right: slide, frame, angled grip, guard.
static func pistol_shapes() -> Dictionary:
	var slide := PackedVector2Array([Vector2(4, 3), Vector2(32, 3), Vector2(33, 4.5), Vector2(33, 9.5), Vector2(4, 9.5), Vector2(3, 8)])
	var frame := PackedVector2Array([Vector2(5, 9.5), Vector2(31, 9.5), Vector2(31, 12.5), Vector2(19, 12.5),
		Vector2(17, 13.5), Vector2(13.5, 13.5), Vector2(12.5, 12.5), Vector2(11.5, 12.5)])
	var grip := PackedVector2Array([Vector2(5, 9.5), Vector2(12.5, 9.5), Vector2(12.0, 13.0), Vector2(10.5, 22.5),
		Vector2(9.5, 23.5), Vector2(3.5, 23.5), Vector2(2.5, 22.5), Vector2(4.5, 12.0)])
	var guard := PackedVector2Array([Vector2(19.5, 12.5), Vector2(19.3, 15.6), Vector2(17.2, 17.2), Vector2(13.6, 17.0), Vector2(12.2, 14.5)])
	var serrations: Array[PackedVector2Array] = []
	for index in range(3):
		var x := 7.0 + index * 2.2
		serrations.append(PackedVector2Array([Vector2(x, 4.2), Vector2(x + 0.9, 4.2), Vector2(x + 0.9, 8.4), Vector2(x, 8.4)]))
	return {"parts": [grip, frame, slide], "guard": guard, "details": serrations,
		"sight": PackedVector2Array([Vector2(29, 3), Vector2(31, 3), Vector2(31, 1.6), Vector2(29.6, 1.6)])}


func _draw() -> void:
	var scale := minf(size.x / BOX.x, size.y / BOX.y)
	var origin := (size - BOX * scale) * 0.5
	var transform := Transform2D(0.0, Vector2.ONE * scale, 0.0, origin)
	draw_set_transform_matrix(transform)
	match kind:
		Catalog.Kind.DYNAMITE:
			var shapes := dynamite_shapes()
			draw_polyline(shapes.fuse, EDGE, 2.6, true)
			draw_polyline(shapes.fuse, FILL, 1.2, true)
			for part: PackedVector2Array in shapes.parts:
				_outlined(part)
			_outlined(shapes.band, DETAIL)
			draw_circle(shapes.spark, 2.1, EDGE)
			draw_circle(shapes.spark, 1.3, Color("#ffd27a"))
		Catalog.Kind.MEDKIT:
			_outlined(PackedVector2Array([Vector2(7, 5), Vector2(26, 5), Vector2(29, 8),
				Vector2(29, 17), Vector2(26, 20), Vector2(7, 20), Vector2(4, 17), Vector2(4, 8)]))
			var cross_color := Color("#a53b4c")
			draw_rect(Rect2(15, 8, 3, 9), cross_color)
			draw_rect(Rect2(12, 11, 9, 3), cross_color)
		Catalog.Kind.HELIX:
			_outlined(PackedVector2Array([Vector2(3,8),Vector2(21,8),Vector2(30,10),
				Vector2(31,13),Vector2(20,15),Vector2(12,15),Vector2(10,20),Vector2(5,20),Vector2(7,14),Vector2(3,14)]))
			for i in range(3):
				draw_line(Vector2(15+i*5,6), Vector2(11+i*5,17), Catalog.pulse_tint(Catalog.Kind.HELIX), 2.4, true)
		Catalog.Kind.WISP:
			_outlined(PackedVector2Array([Vector2(4,8),Vector2(18,8),Vector2(23,6),Vector2(32,6),
				Vector2(25,11),Vector2(32,16),Vector2(20,15),Vector2(14,14),Vector2(11,20),Vector2(5,20),Vector2(8,14),Vector2(4,14)]))
			draw_circle(Vector2(19,11), 3.4, Catalog.pulse_tint(Catalog.Kind.WISP))
		Catalog.Kind.RIFLE:
			_outlined(PackedVector2Array([Vector2(1, 12), Vector2(9, 9), Vector2(19, 9),
				Vector2(19, 10), Vector2(34, 10), Vector2(34, 12), Vector2(20, 12),
				Vector2(16, 16), Vector2(12, 16), Vector2(9, 13), Vector2(2, 16)]))
			draw_line(Vector2(11, 6), Vector2(20, 6), FILL, 3.2, true)
			draw_line(Vector2(14, 7), Vector2(14, 10), FILL, 1.4, true)
		Catalog.Kind.COMPACT:
			_outlined(PackedVector2Array([Vector2(3, 10), Vector2(10, 9), Vector2(22, 9),
				Vector2(22, 10), Vector2(30, 10), Vector2(30, 13), Vector2(21, 13),
				Vector2(19, 17), Vector2(15, 17), Vector2(15, 14), Vector2(11, 14),
				Vector2(10, 18), Vector2(6, 18), Vector2(8, 13), Vector2(3, 14)]))
			draw_line(Vector2(19, 11), Vector2(22, 11), Color("#5dafa0"), 1.4, true)
		Catalog.Kind.AUTOMATIC:
			# Compact arcade silhouette, readable without colour.
			_outlined(PackedVector2Array([Vector2(1, 8), Vector2(8, 8), Vector2(12, 6), Vector2(25, 6),
				Vector2(26, 8), Vector2(33, 8), Vector2(33, 11), Vector2(25, 11),
				Vector2(25, 13), Vector2(20, 13), Vector2(21, 20), Vector2(16, 20),
				Vector2(15, 13), Vector2(12, 13), Vector2(10, 18), Vector2(7, 17),
				Vector2(8, 12), Vector2(1, 14)]))
			draw_line(Vector2(17, 8), Vector2(23, 8), DETAIL, 1.1, true)
		Catalog.Kind.PISTOL:
			var shapes := pistol_shapes()
			draw_polyline(shapes.guard, EDGE, 3.0, true)
			draw_polyline(shapes.guard, FILL, 1.4, true)
			for part: PackedVector2Array in shapes.parts:
				_outlined(part)
			_outlined(shapes.sight)
			for line: PackedVector2Array in shapes.details:
				draw_colored_polygon(line, DETAIL)
	draw_set_transform_matrix(Transform2D.IDENTITY)


func _outlined(points: PackedVector2Array, color := FILL) -> void:
	var closed := points.duplicate()
	closed.append(points[0])
	draw_polyline(closed, EDGE, 1.6, true)
	draw_colored_polygon(points, color)
