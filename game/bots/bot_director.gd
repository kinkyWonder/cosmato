extends RefCounted
## Only the host owns these brains. Admission and scoring continue to use
## distinct seat/actor IDs, never the multiplayer authority as identity.
const Models := preload("res://game/player/models.gd")
const Brain := preload("res://game/bots/pilot_brain.gd")
const Routes := preload("res://game/bots/arena_routes.gd")
const Catalog := preload("res://game/items/item_catalog.gd")
const Charge := preload("res://game/arena/arena_charge.gd")
const ID_BASE := 2147483640
const NAMES := ["Иней", "Комета", "Уголёк", "Шип", "Лотос", "Пломбир", "Метеор"]
const MAINS := [Catalog.Kind.AUTOMATIC, Catalog.Kind.HELIX, Catalog.Kind.AUTOMATIC, Catalog.Kind.RIFLE]
var brains: Dictionary[int, Brain] = {}
var routes: Routes
var sounds: Array[Dictionary] = []


func start(game: Node) -> bool:
	clear()
	var count := int(game.room_rules.bot_count)
	if count == 0:
		return true
	if count < 0 or count >= game.max_players or count > NAMES.size():
		return false
	routes = Routes.new(game.room, game.map_id)
	for i in range(count):
		var id := ID_BASE + i
		var seat := i + 1
		var data: Dictionary = game._spawn_data(id, seat, (seat + 1) % Models.COLORS.size(),
			seat % Models.HEADGEAR_COUNT, "Бот " + NAMES[i], i % 2)
		data.bot = true
		var pilot: Node = game.spawner.spawn(data)
		if not pilot:
			return false
		game.arena.track_spawn(pilot)
		var primary: int = MAINS[i % MAINS.size()]
		var loadout := {"primary": primary, "secondary": Catalog.SECONDARY[i % Catalog.SECONDARY.size()],
			"optics": 1 << primary if primary != Catalog.Kind.RIFLE else 0,
			"charge": (i + 1) % Charge.Effect.size()}
		game.inventory.add_player(id, seat, loadout)
		brains[id] = Brain.new(id, int(game.room_rules.bot_skill), pilot)
	return true


func clear() -> void:
	brains.clear()
	routes = null
	sounds.clear()


func hear(at: Vector3, radius: float, source_id: int) -> void:
	if brains.is_empty() or not at.is_finite() or sounds.size() >= 32:
		return
	sounds.append({"at": at, "distance": radius, "source": source_id})


func advance(delta: float, game: Node) -> void:
	var space: PhysicsDirectSpaceState3D = game.room.get_world_3d().direct_space_state
	if not routes.complete:
		routes.build(space)
		sounds.clear()
		return
	var roster: Array[Node] = game.players.get_children()
	var pending := sounds
	sounds = []
	for brain in brains.values():
		for sound in pending:
			if brain.id != sound.source and not game.arena.teammates(brain.id, sound.source):
				brain.hear(sound.at, sound.distance, space, routes)
		brain.advance(delta, game, space, routes, roster)
