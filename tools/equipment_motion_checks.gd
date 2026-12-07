extends SceneTree

const Catalog := preload("res://game/items/item_catalog.gd")
const Motion := preload("res://game/items/item_motion.gd")
var failures := 0


func expect(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		printerr("CHECK FAILED: ", label)


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	for kind in [Catalog.Kind.PISTOL, Catalog.Kind.AUTOMATIC]:
		var item := Catalog.build(kind)
		root.add_child(item)
		var clip := item.get_node("Magazine") as Node3D
		var loose := item.get_node("LooseMagazine") as Node3D
		var slide := item.get_node("Slide") as Node3D
		var handle := slide.get_node_or_null("ChargingHandle") as Node3D if kind == Catalog.Kind.AUTOMATIC else null
		var moving := handle if handle else slide
		var home := moving.transform
		var home_in_item := item.to_local(moving.global_position)
		for hand in [0, 1]:
			var ready := Motion.carry(kind, Catalog.Phase.READY, 0, hand, 0.0)
			var raised := Motion.carry(kind, Catalog.Phase.DRAW, Catalog.DRAW_TIME, hand, 0.0)
			expect(raised.is_equal_approx(ready), "draw ends at the normal hold")
			var reload_end := Motion.carry(kind, Catalog.Phase.RELOAD, Catalog.RELOAD_TIME, hand, 0.0)
			expect(reload_end.is_equal_approx(ready), "reload returns to hold")
			var last_up := Vector3.ZERO
			for i in range(160):
				var age := float(i) * Catalog.RELOAD_TIME / 159.0
				var targets := Motion.arm_targets(Transform3D.IDENTITY, kind, hand, Catalog.Phase.RELOAD, age)
				if i > 0:
					expect(last_up.distance_to(targets[1]) < 0.047, "offhand moves without snapping through phases")
				last_up = targets[1]
				expect(targets[0].is_finite() and targets[1].is_finite(), "finite hand targets")
			Motion.move_pistol_parts(item, Catalog.Phase.RELOAD, 0.335, hand, 0, Catalog.MAG_HAD, kind)
			expect(not clip.visible and loose.visible, "original magazine visibly leaves the seat")
			Motion.move_pistol_parts(item, Catalog.Phase.RELOAD, 0.50, hand, 0, Catalog.MAG_HAD, kind)
			expect(not clip.visible and not loose.visible, "displaced magazine no longer held after eject")
			Motion.move_pistol_parts(item, Catalog.Phase.RELOAD, 0.77, hand, 0, Catalog.MAG_HAD, kind)
			expect(not clip.visible and loose.visible, "new magazine comes into view")
			Motion.move_pistol_parts(item, Catalog.Phase.RELOAD, Catalog.RELOAD_INSERT + 0.001, hand, 0, Catalog.MAG_HAD, kind)
			expect(clip.visible and not loose.visible, "insert event swaps appearance exactly once")
			Motion.move_pistol_parts(item, Catalog.Phase.RELOAD, 1.22, hand, 0, Catalog.MAG_HAD, kind)
			expect(item.to_local(moving.global_position).distance_to(home_in_item) > 0.01,
				"authored reload motion moves actual imported part, including a handle nested under the slide")
			Motion.move_pistol_parts(item, Catalog.Phase.READY, 0, hand, 0, Catalog.MAG_LOADED, kind)
			expect(moving.transform.is_equal_approx(home)
				and item.to_local(moving.global_position).is_equal_approx(home_in_item), "motion never accumulates a transform offset")
		item.queue_free()
	print("COSMATO_EQUIPMENT_MOTION_OK" if failures == 0 else "COSMATO_EQUIPMENT_MOTION_FAILED")
	quit(0 if failures == 0 else 1)
