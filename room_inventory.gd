extends Node3D

signal slots_changed(slots: PackedInt32Array, selected: int)
signal selected_changed(slot: int)

const Player := preload("res://player.gd")
const DropScene := preload("res://dropped_item.tscn")
const Drop := preload("res://dropped_item.gd")
const SLOT_COUNT := 3
const DYNAMITE_ITEM := -1
const EMPTY_SLOTS := [DYNAMITE_ITEM, 0, 0]
const PICKUP_REACH := 2.0
const DROP_REACH := 0.75
const MIN_DROP_REACH := 0.38
const HAND_HEIGHT := 1.15
const ITEM_RADIUS := 0.15
const WORLD_AND_ITEMS := 5

enum Action { PICKUP, DROP, THROW }

@onready var arena = $"../Arena"
@onready var players: Node3D = $"../Players"
@onready var drops: Node3D = $Drops
@onready var spawner: MultiplayerSpawner = $DropSpawner

var local_player: Player
var selected_slot := 0
var local_slots := PackedInt32Array(EMPTY_SLOTS)
var inventories: Dictionary[int, PackedInt32Array] = {}
var world_items: Dictionary[int, Drop] = {}
var next_item_id := 1

var clearance := SphereShape3D.new()
var local_actions: Array[Vector2i] = []
var requested_actions: Array[Vector4i] = []
var departing_players: Array[Dictionary] = []


func _ready() -> void:
	spawner.spawn_function = _make_drop
	clearance.radius = ITEM_RADIUS


func enter(player: Player) -> void:
	local_player = player
	selected_slot = 0
	local_slots = PackedInt32Array(EMPTY_SLOTS)
	slots_changed.emit(local_slots, selected_slot)


func add_player(peer_id: int) -> void:
	inventories[peer_id] = PackedInt32Array(EMPTY_SLOTS)


func remove_player(peer_id: int, player: Player) -> void:
	var slots: PackedInt32Array = inventories.get(peer_id, PackedInt32Array())
	inventories.erase(peer_id)
	if slots.count(0) + slots.count(DYNAMITE_ITEM) == slots.size():
		return
	departing_players.append({"slots": slots, "position": player.net_position, "yaw": player.net_yaw})


func stop() -> void:
	local_player = null
	local_actions.clear()
	requested_actions.clear()
	departing_players.clear()
	inventories.clear()
	world_items.clear()
	for drop in drops.get_children():
		drops.remove_child(drop)
		drop.queue_free()
	next_item_id = 1


func handle_input(event: InputEvent) -> bool:
	if not local_player.can_use_items():
		return false
	if event.is_action_pressed("inventory_throw") and local_slots[selected_slot] == DYNAMITE_ITEM:
		local_actions.append(Vector2i(Action.THROW, selected_slot))
		return true
	for slot in range(SLOT_COUNT):
		if event.is_action_pressed("inventory_slot_%d" % (slot + 1)):
			_select(slot)
			return true
	if event.is_action_pressed("inventory_previous"):
		_select(posmod(selected_slot - 1, SLOT_COUNT))
		return true
	if event.is_action_pressed("inventory_next"):
		_select(posmod(selected_slot + 1, SLOT_COUNT))
		return true
	if event.is_action_pressed("inventory_pickup"):
		local_actions.append(Vector2i(Action.PICKUP, selected_slot))
		return true
	if event.is_action_pressed("inventory_drop"):
		if local_slots[selected_slot] > 0:
			local_actions.append(Vector2i(Action.DROP, selected_slot))
		return true
	return false


func _select(slot: int) -> void:
	selected_slot = slot
	slots_changed.emit(local_slots, selected_slot)
	selected_changed.emit(selected_slot)


func _physics_process(_delta: float) -> void:
	if not multiplayer.has_multiplayer_peer():
		return
	if is_instance_valid(local_player) and local_player.input_enabled:
		for action in local_actions:
			var item_id := 0
			if action.x == Action.PICKUP:
				item_id = _aimed_item()
				if item_id <= 0:
					continue
			else:
				item_id = local_slots[action.y]
			if multiplayer.is_server():
				_apply_action(1, action.x, action.y, item_id)
			else:
				request_action.rpc_id(1, action.x, action.y, item_id)
	local_actions.clear()

	if multiplayer.is_server():
		for action in requested_actions:
			_apply_action(action.x, action.y, action.z, action.w)
		requested_actions.clear()
		_release_departing_items()


func _aimed_item() -> int:
	var camera := local_player.camera
	var start := camera.global_position
	var ray := PhysicsRayQueryParameters3D.create(start, start - camera.global_basis.z * PICKUP_REACH, WORLD_AND_ITEMS)
	var result := get_world_3d().direct_space_state.intersect_ray(ray)
	var target := result.get("collider") as Drop
	return target.item_id if target else 0


@rpc("any_peer", "call_remote", "reliable")
func request_action(action: int, slot: int, item_id: int) -> void:
	var peer_id := multiplayer.get_remote_sender_id()
	if multiplayer.is_server() and inventories.has(peer_id):
		requested_actions.append(Vector4i(peer_id, action, slot, item_id))


@rpc("authority", "call_remote", "reliable")
func receive_slots(slots: PackedInt32Array) -> void:
	if slots.size() == SLOT_COUNT:
		local_slots = slots
		slots_changed.emit(local_slots, selected_slot)


func _apply_action(peer_id: int, action: int, slot: int, item_id: int) -> void:
	var pilot := players.get_node_or_null(str(peer_id)) as Player
	if not pilot or not pilot.can_use_items() or not inventories.has(peer_id) or slot < 0 or slot >= SLOT_COUNT:
		return
	var slots := inventories[peer_id]
	if action == Action.THROW:
		if slots[slot] == DYNAMITE_ITEM:
			arena.try_throw(peer_id)
		return
	if item_id <= 0:
		return
	var at := pilot.global_position if peer_id == 1 else pilot.net_position
	match action:
		Action.PICKUP:
			var free_slot := slot if slots[slot] == 0 else slots.find(0)
			var item: Drop = world_items.get(item_id)
			if free_slot < 0 or not item or not _can_reach(at + Vector3.UP * Player.EYE_HEIGHT, item):
				return
			world_items.erase(item_id)
			item.queue_free()
			slots[free_slot] = item_id
		Action.DROP:
			if slots[slot] != item_id:
				return
			var yaw := pilot.rotation.y if peer_id == 1 else pilot.net_yaw
			var position_to_drop: Variant = _drop_position(at, yaw)
			if not position_to_drop is Vector3 or not _spawn_drop(item_id, position_to_drop):
				return
			slots[slot] = 0
		_:
			return
	inventories[peer_id] = slots
	if peer_id == 1:
		receive_slots(slots)
	else:
		receive_slots.rpc_id(peer_id, slots)


func _can_reach(eyes: Vector3, item: Drop) -> bool:
	var toward := item.global_position - eyes
	var end := eyes + toward.limit_length(PICKUP_REACH)
	var ray := PhysicsRayQueryParameters3D.create(eyes, end, WORLD_AND_ITEMS)
	return get_world_3d().direct_space_state.intersect_ray(ray).get("collider") == item


func _drop_position(at: Vector3, yaw: float) -> Variant:
	var origin := at + Vector3.UP * HAND_HEIGHT
	var query := _clearance_query(origin)
	var space := get_world_3d().direct_space_state
	if not space.intersect_shape(query, 1).is_empty():
		return null
	var forward := Vector3.FORWARD.rotated(Vector3.UP, yaw)
	query.motion = forward * DROP_REACH
	var fractions := space.cast_motion(query)
	var distance := DROP_REACH
	if fractions[0] < 1.0:
		distance = DROP_REACH * fractions[0] - 0.02
	if distance < MIN_DROP_REACH:
		return null
	return origin + forward * distance


func _clearance_query(at: Vector3) -> PhysicsShapeQueryParameters3D:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = clearance
	query.collision_mask = WORLD_AND_ITEMS
	query.transform.origin = at
	return query


# Optional entry point for future room content and isolated tests.
func place_item(at: Vector3) -> int:
	if not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return 0
	var id := next_item_id
	next_item_id += 1
	return id if _spawn_drop(id, at) else 0


func _spawn_drop(item_id: int, at: Vector3) -> bool:
	return spawner.spawn({"id": item_id, "position": at}) != null


func _make_drop(data: Dictionary) -> Node:
	var item := DropScene.instantiate() as Drop
	item.item_id = data.id
	item.name = "Item%d" % item.item_id
	item.position = data.position
	item.net_transform = item.transform
	world_items[item.item_id] = item
	item.tree_exiting.connect(_forget_drop.bind(item.item_id, item))
	return item


func _forget_drop(item_id: int, item: Drop) -> void:
	if world_items.get(item_id) == item:
		world_items.erase(item_id)


func _release_departing_items() -> void:
	if departing_players.is_empty():
		return
	for departed in departing_players:
		var offset := 0.0
		var slots: PackedInt32Array = departed.slots
		for i in range(SLOT_COUNT):
			var item_id := slots[i]
			if item_id <= 0:
				continue
			var right := Vector3.RIGHT.rotated(Vector3.UP, departed.yaw)
			var at: Variant = _drop_position(departed.position + right * offset, departed.yaw)
			if not at is Vector3:
				at = _free_central_position()
			if at is Vector3 and _spawn_drop(item_id, at):
				slots[i] = 0
				offset += 0.36
		departed.slots = slots
	departing_players = departing_players.filter(func(departed: Dictionary):
		return departed.slots.count(0) + departed.slots.count(DYNAMITE_ITEM) < SLOT_COUNT)


func _free_central_position() -> Variant:
	var space := get_world_3d().direct_space_state
	for y in range(3):
		for z in range(-2, 3):
			for x in range(-2, 3):
				var at := Vector3(x * 0.42, 0.29 + y * 0.42, z * 0.42)
				if space.intersect_shape(_clearance_query(at), 1).is_empty():
					return at
	return null
