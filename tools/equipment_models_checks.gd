extends SceneTree

const Catalog := preload("res://game/items/item_catalog.gd")
const Held := preload("res://game/items/held_item_view.gd")
const Pose := preload("res://game/player/pilot_pose.gd")
const Models := preload("res://game/player/models.gd")
const Drop := preload("res://game/items/dropped_item.tscn")

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func expect(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("CHECK FAILED: ", message)


func run() -> void:
	for kind: int in [Catalog.Kind.PISTOL, Catalog.Kind.AUTOMATIC]:
		var expected := "Frame" if kind == Catalog.Kind.PISTOL else "Receiver"
		var item := Catalog.build(kind)
		expect(item.has_node(expected) and item.has_node("Slide"),
			"the authored model and a stable slide pivot are in the catalog")
		var art := item.get_node_or_null(expected) as MeshInstance3D
		if art:
			var embedded := art.mesh.surface_get_material(0) as BaseMaterial3D
			var surface := art.get_active_material(0) as ShaderMaterial
			expect(embedded != null and embedded.albedo_texture != null and embedded.normal_texture != null
				and surface != null and surface.get_shader_parameter("grain") == embedded.albedo_texture
				and surface.get_shader_parameter("relief_map") == embedded.normal_texture,
				"both embedded maps are sampled by the soft shader")
		var magazine := item.get_node_or_null("Magazine")
		var loose := item.get_node_or_null("LooseMagazine")
		expect(magazine != null and magazine.has_node("MagBody") and loose != null
			and loose.has_node("MagBody") and not loose.visible, "authored magazine and hidden detachable copy")
		if magazine != null:
			expect(magazine.position.is_equal_approx(Vector3(0, -0.108, -0.022)), "original magazine seat is unmodified")
		var second := Catalog.build(kind)
		if magazine != null:
			magazine.hide()
		expect(second.get_node("Magazine").visible, "each instance owns its cosmetic part state")
		root.add_child(item)
		item.queue_free()
		second.free()

		var held := Held.new()
		root.add_child(held)
		held.build(0)
		held.present(kind, Transform3D(Basis.IDENTITY, Vector3(0.18, -0.22, -0.38)),
			1, true, true, Catalog.Phase.READY, 0.1, 0.0)
		expect(held.item.has_node(expected) and held.item.visible, "first person displays the imported prop")
		held.queue_free()

		var pilot := Models.build(0)
		root.add_child(pilot)
		var pose := Pose.new(pilot, 0.0)
		pose.present_item(kind, Transform3D(Basis.IDENTITY, Vector3(0.18, -0.22, -0.38)),
			1, true, 1.0, Catalog.Phase.READY, 0.1, 0.0)
		expect(pose.held_visual.has_node(expected) and pose.held_visual.visible,
			"third person displays the imported prop")
		pilot.queue_free()

		var dropped := Drop.instantiate()
		dropped.kind = kind
		root.add_child(dropped)
		expect(dropped.model.has_node(expected) and dropped.get_node("Collision").shape is BoxShape3D,
			"world prop uses the imported visuals and retains the pickup shape")
		dropped.queue_free()

		var detached := Catalog.build_magazine(kind)
		expect(detached.has_node("MagBody") and detached.position == Vector3.ZERO,
			"standalone magazine uses the authored prop centered at its own pivot")
		detached.free()
		await process_frame
	print("COSMATO_EQUIPMENT_MODELS_OK" if failures == 0 else "COSMATO_EQUIPMENT_MODELS_FAILED")
	quit(0 if failures == 0 else 1)
