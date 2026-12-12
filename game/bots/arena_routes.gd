extends RefCounted
## One walk graph per room, shared by every AI. Built from the current map's
## solid geometry, not from enemy positions. The controller still walks the
## ordinary capsule along these waypoints. No position or velocity warps.
const Player := preload("res://game/player/player.gd")
const CELL := 0.72
const MASK := 1
const BATCH := 200
const CARDINALS := [Vector2i.LEFT, Vector2i.UP]

var graph := AStar3D.new()
var cells: Dictionary[Vector2i, int] = {}
var bounds := Vector2i(23, 21)
var cursor := 0
var complete := false
var location := ""
var probe := PhysicsShapeQueryParameters3D.new()
var patrol: Array[Vector3] = []


func _init(room: Node3D, map_id: String) -> void:
	location = map_id
	var shape := CapsuleShape3D.new()
	shape.height = Player.STANDING_HEIGHT
	shape.radius = Player.CAPSULE_RADIUS + 0.045
	probe.shape = shape
	probe.collision_mask = MASK
	for seat in range(8):
		var spawn: Vector3 = room.spawn_transform(seat).origin
		patrol.append(spawn)
		bounds = bounds.max(Vector2i(ceili(absf(spawn.x) / CELL) + 4, ceili(absf(spawn.z) / CELL) + 4))
	graph.reserve_space((2 * bounds.x + 1) * (2 * bounds.y + 1))


func build(space: PhysicsDirectSpaceState3D) -> void:
	if complete:
		return
	var width := bounds.x * 2 + 1
	var total := width * (2 * bounds.y + 1)
	var end := mini(cursor + BATCH, total)
	# Caps work per tick even in Cafeteria. No bot may sprint into a wall
	# while the cells are still being created.
	while cursor < end:
		var cell := Vector2i(cursor % width, floori(float(cursor) / width)) - bounds
		cursor += 1
		var point := Vector3(cell.x * CELL, 0.0, cell.y * CELL)
		probe.transform = Transform3D(Basis.IDENTITY, point + Vector3.UP * (0.04 + Player.STANDING_HEIGHT * .5))
		if not space.intersect_shape(probe, 1).is_empty():
			continue
		if space.intersect_ray(PhysicsRayQueryParameters3D.create(
				point + Vector3.UP * .09, point - Vector3.UP * .10, MASK)).is_empty():
			continue
		var index := graph.get_point_count()
		cells[cell] = index
		graph.add_point(index, point)
		for direction: Vector2i in CARDINALS:
			if cells.has(cell + direction):
				graph.connect_points(index, cells[cell + direction])
		# Only diagonals with both adjacent cardinal cells free.
		var left := cell + Vector2i.LEFT
		var top := cell + Vector2i.UP
		var corner := top + Vector2i.LEFT
		if cells.has(left) and cells.has(top) and cells.has(corner):
			graph.connect_points(index, cells[corner])
			graph.connect_points(cells[top], cells[left])
	if cursor == total:
		if location == "zenith":
			_both_floors()
		complete = true


func _both_floors() -> void:
	# Two routes through x=0: greenhouse bridge and the open path below.
	# Explicit second floor, not a 2D nav projection connecting through it.
	var last := nearest(Vector3(-12.65, 0, 0))
	var finish := nearest(Vector3(12.65, 0, 0))
	if last < 0 or finish < 0:
		return
	for i in range(-19, 20):
		var x := 0.63 * i
		var y := 2.8 * clampf((11.9 - absf(x)) / 7.1, 0.0, 1.0)
		var node := graph.get_point_count()
		graph.add_point(node, Vector3(x, y, 0))
		graph.connect_points(last, node)
		last = node
	graph.connect_points(last, finish)


func nearest(at: Vector3) -> int:
	if graph.get_point_count() == 0:
		return -1
	var cell := Vector2i(roundi(at.x / CELL), roundi(at.z / CELL))
	if at.y < 0.38 and cells.has(cell):
		return cells[cell]
	return graph.get_closest_point(at)


func path(start: Vector3, destination: Vector3) -> PackedVector3Array:
	if not complete:
		return PackedVector3Array()
	var a := nearest(start)
	var b := nearest(destination)
	if a == -1 or b == -1:
		return PackedVector3Array()
	return graph.get_point_path(a, b, true)


func visible(space: PhysicsDirectSpaceState3D, origin: Vector3, target: Vector3) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(origin, target, MASK)
	ray.hit_from_inside = true
	return space.intersect_ray(ray).is_empty()


func cover(space: PhysicsDirectSpaceState3D, at: Vector3, danger: Vector3,
		healing: bool, prefer_side: float) -> Dictionary:
	# Seek a reachable corner shielding the body from the last observed
	# direction. A combat corner needs a neighbouring *walkable* opening.
	var away := Vector3(at.x - danger.x, 0.0, at.z - danger.z).normalized()
	var best := -INF
	var found := {}
	if at.y > .48:
		return found
	var origin := Vector2i(roundi(at.x / CELL), roundi(at.z / CELL))
	for j in range(16):
		var heading := away.rotated(Vector3.UP, j * TAU / 16.0)
		var side := heading.cross(away).y * prefer_side
		for distance in ([3.0, 5.2, 7.9] if healing else [1.35, 2.75, 4.2]):
			var cell := origin + Vector2i(roundi(heading.x * distance / CELL), roundi(heading.z * distance / CELL))
			if not cells.has(cell):
				continue
			var node := cells[cell]
			var point := graph.get_point_position(node)
			var score: float = heading.dot(away) * (2.1 if healing else 0.45) + side * .45 - distance * .25
			if score <= best or visible(space, danger, point + Vector3.UP * 1.15):
				continue
			var peek := Vector3.INF
			if not healing:
				for neighbor in graph.get_point_connections(node):
					var edge := graph.get_point_position(neighbor)
					if visible(space, danger, edge + Vector3.UP * 1.35):
						peek = edge
						break
				if peek == Vector3.INF:
					continue
			# Don't choose the wrong side of a long wall just because it is
			# geometrically near. This is only done on decisions, not frames.
			var route := path(at, point)
			if route.is_empty() or route[-1].distance_squared_to(point) > .3 or route.size() > 5 + distance * 2.6:
				continue
			best = score
			found = {"shelter": point, "peek": peek}
	return found
