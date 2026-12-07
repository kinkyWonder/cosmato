extends Node3D

const Limbs := preload("res://game/player/pilot_limbs.gd")
const Blood := preload("res://game/arena/arena_blood.gd")
const Projectile := preload("res://game/arena/arena_projectile.gd")
const Models := preload("res://game/player/models.gd")
const LIMIT := 24

var entries: Dictionary[int, Dictionary] = {}
var visuals: Dictionary[int, Array] = {}
var scope_mask := 0
var latest_id := 0
var treated_through := 0


func record(data: Dictionary, parts: Array[Node3D]) -> void:
	var id := int(data.id)
	var part := int(data.part)
	if entries.has(id) or not Limbs.has_part(scope_mask, part):
		return
	if entries.size() >= LIMIT:
		_erase(entries.keys()[0])
	entries[id] = data
	latest_id = maxi(latest_id, id)
	var segment := parts[part]
	var marks: Array = [_mark(segment, data.entry, data.inner, 0.019)]
	if int(data.result) == Projectile.Result.THROUGH:
		marks.append(_mark(segment, data.exit, data.outer, 0.022))
	visuals[id] = marks
	if not is_bleeding(id):
		_stop_drips(marks)


func set_mask(mask: int) -> void:
	scope_mask = mask
	for id in entries.keys():
		if not Limbs.has_part(mask, entries[id].part):
			_erase(id)


func clear() -> void:
	for id in entries.keys():
		_erase(id)
	scope_mask = 0
	latest_id = 0
	treated_through = 0


func is_bleeding(id: int) -> bool:
	return id > treated_through


func bleeding_count() -> int:
	var count := 0
	for id in entries:
		if is_bleeding(id):
			count += 1
	return count


func treat_through(id: int) -> void:
	if id <= treated_through:
		return
	treated_through = id
	for prior in visuals:
		if not is_bleeding(prior):
			_stop_drips(visuals[prior])


func _stop_drips(marks: Array) -> void:
	for mark: Dictionary in marks:
		var emitter := mark.drips.get_child(0) as CPUParticles3D
		emitter.emitting = false


func bleeding_sources() -> Array[Node3D]:
	var sources: Array[Node3D] = []
	for id in visuals:
		if not is_bleeding(id):
			continue
		for mark: Dictionary in visuals[id]:
			sources.append(mark.drips)
	return sources


func _process(_delta: float) -> void:
	for marks in visuals.values():
		for mark: Dictionary in marks:
			mark.drips.global_position = mark.mesh.global_position


func _mark(segment: Node3D, at: Vector3, normal: Vector3, radius: float) -> Dictionary:
	var patch := Models.sphere(segment, radius, at + normal * 0.007, Color("#6c2931"))
	var right := Vector3.RIGHT.slide(normal)
	if right.length_squared() < 0.002:
		right = Vector3.FORWARD.slide(normal)
	right = right.normalized()
	patch.basis = Basis(right, normal, right.cross(normal)).scaled_local(Vector3(1.0, 0.30, 0.82))
	patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var drips := Node3D.new()
	drips.top_level = true
	add_child(drips)
	drips.global_position = patch.global_position
	Blood.add_drips(drips)
	drips.get_child(0).amount = 4
	return {"mesh": patch, "drips": drips}


func _erase(id: int) -> void:
	for mark: Dictionary in visuals[id]:
		mark.mesh.hide()
		mark.mesh.queue_free()
		remove_child(mark.drips)
		mark.drips.queue_free()
	visuals.erase(id)
	entries.erase(id)
