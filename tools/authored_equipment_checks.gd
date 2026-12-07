extends SceneTree

const Catalog := preload("res://game/items/item_catalog.gd")
const Motion := preload("res://game/items/item_motion.gd")
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("AUTHORED EQUIPMENT FAILED: ", message)


func _run() -> void:
	for kind in [Catalog.Kind.PISTOL, Catalog.Kind.AUTOMATIC, Catalog.Kind.RIFLE]:
		var item := Catalog.build(kind)
		root.add_child(item)
		var player := item.get_node_or_null("AnimationPlayer") as AnimationPlayer
		_expect(player != null and player.has_animation("Reload"), "embedded Reload exists")
		if not player or not player.has_animation("Reload"):
			item.queue_free()
			continue
		var magazine := item.get_node("Magazine") as Node3D
		var loose := item.get_node("LooseMagazine") as Node3D
		var bolt := item.get_node("Bolt" if kind == Catalog.Kind.RIFLE else "Slide") as Node3D
		var rest := bolt.transform
		var base := Transform3D(Basis.IDENTITY, Vector3(1, 2, 3))
		var eject := Catalog.reload_eject(kind)
		var insert := Catalog.reload_insert(kind)
		var duration := Catalog.reload_duration(kind)
		var times := [eject * 0.55, eject - 0.02, eject + 0.02, lerpf(eject, insert, 0.72),
			insert + 0.001, lerpf(insert, duration, 0.38), duration]
		if kind == Catalog.Kind.RIFLE:
			_expect(duration > player.get_animation("Reload").length and is_equal_approx(duration, 3.65),
				"rifle reload is slower than the authored clip")
		for stage in range(times.size()):
			var time: float = times[stage]
			item.transform = base
			Motion.move_pistol_parts(item, Catalog.Phase.RELOAD, time, 1, 0.0, Catalog.MAG_HAD, kind, 999.0, true)
			var moving := not item.transform.is_equal_approx(base)
			_expect(moving or stage == 6, "authored whole-item animation: %s %s" % [kind, time])
			if stage == 1:
				_expect(loose.visible and not magazine.visible, "exactly one old magazine before ejection")
			elif stage == 2:
				_expect(not loose.visible and not magazine.visible, "old magazine not duplicated after ejection")
			elif stage == 3:
				_expect(loose.visible and not magazine.visible, "exactly one approaching fresh magazine")
				_expect(loose.scale.length_squared() > 0.1, "fresh magazine is not scaled away")
			elif stage == 4:
				_expect(not loose.visible and magazine.visible, "exactly one fresh magazine")
				_expect(magazine.scale.length_squared() > 0.1, "fresh magazine is not scaled away")
		if kind == Catalog.Kind.RIFLE:
			_expect(player.has_animation("BoltCycle"), "embedded BoltCycle exists")
			if not player.has_animation("BoltCycle"):
				item.queue_free()
				continue
			_expect(is_equal_approx(Catalog.RIFLE_INTERVAL, 1.40) and Catalog.RIFLE_INTERVAL > player.get_animation("BoltCycle").length,
				"rifle bolt cycle is slower than the authored clip")
			item.transform = base
			Motion.move_pistol_parts(item, Catalog.Phase.READY, 20.0, 1, 0.0, Catalog.MAG_LOADED, kind, Catalog.RIFLE_INTERVAL * 0.43)
			_expect(bolt.position.distance_to(rest.origin) > 0.055, "bolt travels backward in the authored clip")
			_expect(item.get_node("Casing").visible, "authored casing visible during bolt travel")
			item.transform = base
			Motion.move_pistol_parts(item, Catalog.Phase.READY, 20.0, 1, 0.0, Catalog.MAG_LOADED, kind, Catalog.RIFLE_INTERVAL)
			_expect(bolt.transform.is_equal_approx(rest), "bolt returns to rest by next available shot")
			_expect(not item.get_node("Casing").visible, "authored casing hides at end")
		item.queue_free()
	await process_frame
	if failures == 0:
		print("COSMATO_AUTHORED_EQUIPMENT_OK")
	quit(1 if failures else 0)
