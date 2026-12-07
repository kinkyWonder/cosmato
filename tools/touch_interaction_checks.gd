extends SceneTree

const Main := preload("res://game/session/main.tscn")
const Player := preload("res://game/player/player.gd")
const Catalog := preload("res://game/items/item_catalog.gd")
const Limbs := preload("res://game/player/pilot_limbs.gd")
const Move := preload("res://game/player/pilot_traversal.gd")
const Controls := preload("res://game/ui/room_controls.gd")
const Drop := preload("res://game/items/dropped_item.gd")

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func expect(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func frames(count: int) -> void:
	for tick in range(count):
		await physics_frame


func touch_tap(touch: Control, button: String, finger: int) -> void:
	touch._touch_began(finger, touch.centers[button])
	await frames(2)
	touch._touch_ended(finger)
	await frames(2)


func screen_edge(touch: Control, button: String, finger: int, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = finger
	event.position = touch.get_global_transform() * touch.centers[button]
	event.pressed = pressed
	touch.get_viewport().push_input(event, true)


func aim(player: Player, at: Vector3) -> void:
	var direction := player.camera.global_position.direction_to(at)
	player.look_pitch = asin(direction.y)
	player.view_pitch = player.look_pitch
	player.look_yaw = atan2(-direction.x, -direction.z)
	player.view_yaw = player.look_yaw
	player.camera.look_at(at, Vector3.UP)


func run() -> void:
	var game := Main.instantiate()
	root.add_child(game)
	await process_frame
	game.discovery.stop()
	game.multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	var ui: Node = game.ui
	expect(ui.touch != null, "touch preview is enabled")
	if not ui.touch:
		quit(1)
		return
	var touch: Control = ui.touch
	var host: Player = game._make_player({"peer_id": 1, "slot": 0, "color_id": 0})
	var other: Player = game._make_player({"peer_id": 2, "slot": 1, "color_id": 1})
	game.players.add_child(host)
	game.players.add_child(other)
	game.arena.track_spawn(host)
	game.arena.track_spawn(other)
	host.global_position = Vector3(0, 0.03, 4)
	other.global_position = Vector3(1.05, 0.03, 4)
	other.net_position = other.global_position
	game.local_player = host
	game.ui.enter_game()
	game.inventory.add_player(1, 0)
	game.inventory.enter(host)
	host.input_enabled = true
	touch.set_state(true, false)
	await frames(9)
	expect(not touch.drag_available and touch.button_at(touch.centers.drag) != "drag", "drag hides before anyone is incapacitated")

	var inv: Node = game.inventory
	var id: int = inv.place_item(Vector3(0, 0.18, 3.2), Catalog.Kind.PISTOL)
	var item: Drop = inv.world_items[id]
	item.freeze = true
	item.transform = Transform3D(Basis.IDENTITY, Vector3(0, 0.18, 3.2))
	item.net_transform = item.transform
	await frames(4)
	var target := Vector3(0.14, 0.18, 3.2)
	aim(host, target)
	var from := host.camera.global_position
	var ray := PhysicsRayQueryParameters3D.create(from, from + from.direction_to(target) * 2.0, 4)
	expect(host.get_world_3d().direct_space_state.intersect_ray(ray).is_empty(), "edge aim misses the old physical shape")
	expect(int(inv.aimed_pickup().get("id", 0)) == id, "expanded area accepts the same edge aim")

	var item_wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.85, 2.3, 0.09)
	shape.shape = box
	item_wall.add_child(shape)
	item_wall.position = Vector3(0, 0.85, 3.67)
	game.room.add_child(item_wall)
	await frames(3)
	aim(host, target)
	expect(inv.aimed_pickup().is_empty(), "world surface blocks expanded target")
	item_wall.queue_free()
	await frames(4)

	var old_id: int = inv.inventories[1][0]
	inv.inventories[1][0] = 0
	# Clear the fixture-only equipped reference before deleting its entry.
	# Live gameplay removes entries via the inventory action path instead.
	if inv.equipment[1].id == old_id:
		inv._begin(1, inv.equipment[1], Catalog.Phase.EMPTY, 0, 0.0)
	inv.items.erase(old_id)
	var point: Vector2 = touch.centers.interact
	aim(host, target)
	expect(touch._touch_began(6, point) and touch._touch_ended(6), "real interaction button accepts quick tap")
	await frames(4)
	expect(inv.inventories[1][0] == id and not inv.world_items.has(id), "interaction picks up without a reload")

	inv._select(1)
	await create_timer(1.25).timeout
	var pistol: Dictionary = inv.items[inv.inventories[1][1]]
	pistol.ammo = 2
	host.net_grounded = true
	aim(host, Vector3(0, 1.4, 1.0))
	touch._touch_began(6, point)
	touch._touch_ended(6)
	await frames(5)
	expect(inv.equipment[1].phase == Catalog.Phase.RELOAD, "interaction with no target starts reload")

	var cuts: Array[Dictionary] = [
		{"limb": Limbs.Limb.LEFT_ARM, "state": Limbs.Loss.WHOLE},
		{"limb": Limbs.Limb.RIGHT_ARM, "state": Limbs.Loss.WHOLE},
		{"limb": Limbs.Limb.LEFT_LEG, "state": Limbs.Loss.WHOLE},
		{"limb": Limbs.Limb.RIGHT_LEG, "state": Limbs.Loss.WHOLE},
	]
	game.arena.apply_hit(other, other.global_position, Vector3.ZERO, cuts, 0.0, true)
	await create_timer(2.0).timeout
	var at: Vector3 = game.arena._current_frame(2, other)[Limbs.Part.TORSO].origin
	aim(host, at)
	expect(int(game.arena.aimed_drag_target(host).get("id", 0)) == 2, "mobile aims at downed pilot")
	await frames(5)
	expect(touch.drag_available and touch.button_at(touch.centers.drag) == "drag", "living downed pilot reveals dedicated drag control")
	screen_edge(touch, "interact", 6, true)
	await frames(3)
	expect(not host.carrying_pilot, "generic touch interaction never starts a drag")
	screen_edge(touch, "interact", 6, false)
	screen_edge(touch, "drag", 7, true)
	await frames(4)
	expect(host.carrying_pilot, "contextual touch drag captures the targeted pilot")
	expect(touch.button_at(touch.centers.drag) == "drag", "drag control remains active during carry")
	screen_edge(touch, "drag", 7, false)
	await frames(4)
	expect(not host.carrying_pilot, "releasing the contextual control lets go")
	expect(not touch.centers.has("pickup") and not touch.centers.has("reload"), "legacy duplicate buttons removed")
	expect(touch.centers.sprint.x > touch.stick_home.x, "sprint moved to the right of joystick centre")

	aim(host, Vector3(9, 1.56, 4))
	Controls.touch_move = Vector2(0, -1.0)
	await touch_tap(touch, "sprint", 20)
	await touch_tap(touch, "crouch", 21)
	expect(host.traversal == Move.Mode.ROLL and not touch.latched.has("crouch"), "phone roll consumes crouch toggle")
	Controls.touch_move = Vector2.ZERO
	await touch_tap(touch, "sprint", 20)
	await frames(48)
	await touch_tap(touch, "jump", 22)
	await touch_tap(touch, "jump", 22)
	await frames(55)
	expect(host.traversal == Move.Mode.DOWN, "double-tapping the phone jump button dives")
	await touch_tap(touch, "jump", 22)
	await frames(60)
	expect(host.traversal == Move.Mode.NONE, "jump touch gets up again")

	await create_timer(0.65).timeout
	aim(host, host.global_position + Vector3(3.0, 1.0, -5.0))
	screen_edge(touch, "quick_throw", 8, true)
	await frames(3)
	expect(game.inventory.throw_held and game.inventory.throw_preview.visible
		and not game.arena.has_active_charge(1), "held phone grenade control previews without launching")
	screen_edge(touch, "quick_throw", 8, false)
	await frames(3)
	expect(game.arena.has_active_charge(1) and not game.inventory.throw_preview.visible,
		"released phone grenade control launches and dismisses the guide")

	# Seed an authoritative carry to isolate the decline edge, without keeping
	# an unrelated second ragdoll simulation running during this input test.
	host.posture = Player.Posture.RAGDOLL
	game.arena.drags[2] = {"target": 1, "carrier_life": other.arena_life}
	screen_edge(touch, "interact", 12, true)
	game._physics_process(0.0)
	screen_edge(touch, "interact", 12, false)
	expect(not game.arena.drags.has(2), "a carried pilot can decline with phone interaction")
	game._leave_room()
	game.queue_free()
	await process_frame
	await process_frame
	print("COSMATO_TOUCH_INTERACTION_OK" if failures == 0 else "COSMATO_TOUCH_INTERACTION_FAILED")
	quit(0 if failures == 0 else 1)
