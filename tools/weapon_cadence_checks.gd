extends SceneTree

const Catalog := preload("res://game/items/item_catalog.gd")
const Controls := preload("res://game/ui/room_controls.gd")
const Prewarm := preload("res://game/session/effect_prewarm.gd")
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func expect(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("CHECK FAILED: ", message)


func frames(count: int) -> void:
	for i in range(count):
		await physics_frame
		await process_frame


func action(game: Node, action_name: String) -> void:
	var event := InputEventAction.new()
	event.action = action_name
	event.pressed = true
	game._unhandled_input(event)


func run() -> void:
	var game := preload("res://game/session/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.discovery.stop()
	Prewarm.done = true
	var preset := {"primary": Catalog.Kind.RIFLE, "secondary": Catalog.Kind.COMPACT, "impulse_only": false}
	game.ui.set_loadout(preset)
	game.ui.host_requested.emit(0, "cafeteria_har", 2, false)
	await frames(36)
	if not is_instance_valid(game.local_player) or game.local_player.held_kind != Catalog.Kind.RIFLE:
		printerr("CHECK FAILED: rifle equipped via real room start")
		quit(1)
		return
	var inventory = game.inventory
	action(game, "inventory_throw")
	await frames(2)
	expect(inventory.local_rounds[0] == 7, "first rifle shot consumes one round")
	await frames(23)
	action(game, "inventory_throw")
	await frames(2)
	expect(inventory.local_rounds[0] == 7, "press during rifle cycle does not fire")
	await frames(60)
	action(game, "inventory_throw")
	await frames(2)
	expect(inventory.local_rounds[0] == 6, "rifle accepts a new shot after 1.40 seconds")
	action(game, "weapon_reload")
	await frames(32)
	expect(inventory.local_rounds[0] == 6 and game.local_player.held_phase == Catalog.Phase.RELOAD,
		"rifle reload begins without dropping the magazine early")
	await frames(30)
	expect(inventory.local_rounds[0] == -1, "rifle ejects its magazine at the late authored milestone")
	await frames(71)
	expect(inventory.local_rounds[0] == 8 and game.local_player.held_phase == Catalog.Phase.RELOAD,
		"rifle inserts the magazine before the animation and reload have finished")
	await frames(80)
	expect(game.local_player.held_phase == Catalog.Phase.RELOAD, "rifle is still reloading shortly before 3.65 s")
	await frames(10)
	expect(game.local_player.held_phase == Catalog.Phase.READY, "rifle is ready after 3.65 s reload")
	action(game, "inventory_slot_2")
	await frames(48)
	expect(game.local_player.held_kind == Catalog.Kind.COMPACT and game.local_player.held_phase == Catalog.Phase.READY,
		"compact is ready in the second slot")
	if Controls.touch_active:
		Controls.touch_action("inventory_throw", true)
	else:
		Input.action_press("inventory_throw")
	await frames(34)
	if Controls.touch_active:
		Controls.touch_action("inventory_throw", false)
	else:
		Input.action_release("inventory_throw")
	await frames(2)
	expect(inventory.local_rounds[1] >= 16 and inventory.local_rounds[1] <= 18,
		"compact holds a 6–8 round burst over 34 ticks; left=%d" % inventory.local_rounds[1])
	game._leave_room()
	game.queue_free()
	await process_frame
	print("COSMATO_WEAPON_CADENCE_OK" if failures == 0 else "COSMATO_WEAPON_CADENCE_FAILED")
	quit(0 if failures == 0 else 1)
