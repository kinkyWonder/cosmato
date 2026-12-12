extends SceneTree
## Run through the actual host screen. Only the occlusion fixture places
## actors manually. Subsequent fight and healing use normal physics/actions.
const Main := preload("res://game/session/main.tscn")
const Rules := preload("res://game/session/room_rules.gd")
const Director := preload("res://game/bots/bot_director.gd")
const Brain := preload("res://game/bots/pilot_brain.gd")
const Limbs := preload("res://game/player/pilot_limbs.gd")
const Player := preload("res://game/player/player.gd")
const Catalog := preload("res://game/items/item_catalog.gd")
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func expect(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		printerr("BOT_FAILED ", label)


func run() -> void:
	var game := Main.instantiate()
	root.add_child(game)
	await process_frame
	var ui = game.ui
	expect(Rules.normalize({"bot_count": "7", "bot_skill": true}) == Rules.normalize({}),
		"invalid bot settings are not silently enabled")
	expect(Rules.normalize({"bot_count": 50, "bot_skill": -3}).bot_count == 7, "bounded slots")
	expect(ui.deck.tabs[1].text == "Шкафчик" and ui.deck.kit_summary.size() == 3, "locker tiles")
	ui.deck.map_banner.next.pressed.emit()
	expect(ui._selected_host_map() == ui.deck.map_banner.map_id, "banner forwards map selection")
	for level in 3:
		ui.set_host_defaults("parcel", 2, false, {"bot_count": 1, "bot_skill": level})
		ui.host_button.pressed.emit()
		ui.host_confirm.pressed.emit()
		var brain: Brain = game.bots.brains[Director.ID_BASE]
		brain.rng.seed = 734500 + level
		expect(brain.skill == level and brain.pilot.is_bot and not brain.pilot.input_enabled, "skill and separate control")
		for i in 16:
			await physics_frame
		var space: PhysicsDirectSpaceState3D = game.room.get_world_3d().direct_space_state
		var roster: Array[Node] = game.players.get_children()
		var routes = game.bots.routes
		var human: Player = game.local_player
		var bot: Player = brain.pilot
		bot.global_position = Vector3(7.7, .03, 0)
		bot.look_yaw = PI * .5
		bot.look_pitch = 0.0
		bot.velocity = Vector3.ZERO
		human.global_position = Vector3(2.4, .03, 0)
		brain._reset()
		brain._scan(game, space, routes, roster)
		expect(brain.focus == 0 and brain.last_seen == Vector3.INF, "solid wall blocks sight")
		brain.hear(human.global_position, 2.0, space, routes)
		expect(brain.heard == Vector3.INF, "short-range sound inaudible behind cover")
		brain.hear(human.global_position, 26.0, space, routes)
		expect(brain.focus == 0 and brain.heard != Vector3.INF and brain.heard != human.global_position,
			"loud sound = approximate lead, not target")
		human.global_position = Vector3(6, .03, 0)
		brain._scan(game, space, routes, roster)
		var historical := brain.last_seen
		expect(brain.focus == 1 and brain.reaction > brain.clock + .15, "real reaction interval")
		human.global_position = Vector3(2.4, .03, 1)
		brain._scan(game, space, routes, roster)
		expect(brain.focus == 0 and brain.sight == Vector3.INF and brain.last_seen == historical, "no wall tracking")
		human.global_position = Vector3(11, .03, 0)
		brain._scan(game, space, routes, roster)
		expect(not brain.focus, "no eyes behind head")
		if level == 2:
			human.global_position = Vector3(-14.0, .03, -9.8)
			var cuts: Array[Dictionary] = [{"limb": Limbs.Limb.LEFT_ARM, "state": Limbs.Loss.TIP}]
			game.arena.apply_hit(bot, bot.global_position, Vector3.ZERO, cuts, 0.0, false)
			var medkit: int = game.inventory.inventories[brain.id][2]
			for i in 530:
				await physics_frame
				if game.inventory.items[medkit].ammo < Catalog.MEDKITS_PER_LIFE:
					break
			expect(brain.actions.retreat > 0 and brain.actions.heal > 0 and bot.active_bleed_rate() == 0.0
				and game.inventory.items[medkit].ammo < Catalog.MEDKITS_PER_LIFE, "bot used real supplies to stop bleeding")
		game._leave_room()
		await physics_frame
		await physics_frame
		await process_frame
	ui.set_host_defaults("parcel", 8, false, {"bot_count": 7, "bot_skill": 2})
	ui.host_button.pressed.emit()
	ui.host_confirm.pressed.emit()
	expect(game.players.get_child_count() == 8 and game._free_guest_seat() == -1, "full eight-pilot room")
	for actor: Brain in game.bots.brains.values():
		actor.rng.seed = 73 + actor.id
	for i in 800:
		await physics_frame
	var totals := {}
	for actor: Brain in game.bots.brains.values():
		expect(actor.pilot.global_position.is_finite(), "finite actor")
		for action in actor.actions:
			totals[action] = int(totals.get(action, 0)) + int(actor.actions[action])
	print("BOT_ACTIONS ", totals)
	expect(totals.shots > 0 and totals.lost > 0 and totals.listen > 0, "real engagement and hearing")
	expect(totals.peek > 0 and totals.jump > 0, "expert movement decisions")
	game._leave_room()
	game.queue_free()
	await create_timer(.18).timeout
	if not failures:
		print("COSMATO_BOT_OK")
	quit(1 if failures else 0)
