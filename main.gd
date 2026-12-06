extends Node

const Models := preload("res://models.gd")
const LanDiscovery := preload("res://lan_discovery.gd")
const PlayerScene := preload("res://player.tscn")
const Room := preload("res://room.gd")
const PORT := 7000
const JOIN_TIMEOUT := 9.0

enum Session { MENU, HOST, JOINING, GUEST }

@onready var players: Node3D = $Players
@onready var spawner: MultiplayerSpawner = $Spawner
@onready var menu_camera: Camera3D = $Room/MenuCamera
@onready var inventory = $Inventory
@onready var ui = $Interface

var session := Session.MENU
var local_player
var paused := false
var join_remaining := 0.0
var guest_color := 0
var active_room := ""
var discovery := LanDiscovery.new()


func _ready() -> void:
	spawner.spawn_function = _make_player
	spawner.spawned.connect(_on_player_spawned)
	multiplayer.connected_to_server.connect(_request_spawn)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	get_window().focus_exited.connect(_on_focus_exited)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	ui.host_requested.connect(_host_room)
	ui.join_requested.connect(_join_room)
	ui.direct_requested.connect(_join_direct)
	ui.cancel_requested.connect(_leave_room)
	ui.resume_requested.connect(_set_paused.bind(false))
	ui.exit_requested.connect(_leave_room)
	inventory.slots_changed.connect(ui.set_inventory)
	discovery.rooms_changed.connect(ui.set_rooms)
	add_child(discovery)
	_browse_rooms()


func _process(delta: float) -> void:
	if session == Session.HOST:
		discovery.occupied = not multiplayer.get_peers().is_empty()
	elif session == Session.JOINING:
		join_remaining -= delta
		if join_remaining <= 0.0:
			_leave_room("Хост не ответил. Проверь общую сеть Wi-Fi или Radmin VPN.")


func _unhandled_input(event: InputEvent) -> void:
	if not is_instance_valid(local_player):
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_set_paused(not paused)
	elif not paused and inventory.handle_input(event):
		get_viewport().set_input_as_handled()


func _host_room(color_id: int) -> void:
	if session != Session.MENU:
		return
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(PORT, 1) != OK:
		ui.show_menu("Не удалось открыть UDP-порт %d. Возможно, комната уже запущена." % PORT)
		return
	var advertised := discovery.start_host() == OK
	session = Session.HOST
	multiplayer.multiplayer_peer = peer
	active_room = discovery.room_name if advertised else "Комната · вход по IP"
	var player := spawner.spawn({"peer_id": 1, "slot": 0, "color_id": color_id})
	inventory.add_player(1)
	_enter_game(player, active_room)


func _join_room(room_id: String, color_id: int) -> void:
	if session != Session.MENU:
		return
	var room: Dictionary = discovery.rooms.get(room_id, {})
	if room.is_empty() or room.seats >= 2:
		ui.show_menu("Эта комната больше недоступна.")
		return
	if room.version != LanDiscovery.game_version():
		ui.show_menu("У комнаты другая версия игры.")
		return
	_connect_to_room(room.address, room.name, color_id)


func _join_direct(address: String, color_id: int) -> void:
	if session != Session.MENU:
		return
	if not address.is_valid_ip_address() or ":" in address:
		ui.show_menu("Введи IPv4 хоста, который виден в игре или в Radmin VPN.")
		return
	_connect_to_room(address, "Прямое подключение", color_id)


func _connect_to_room(address: String, title: String, color_id: int) -> void:
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client(address, PORT) != OK:
		ui.show_menu("Не удалось начать подключение. Проверь доступность хоста.")
		return
	session = Session.JOINING
	join_remaining = JOIN_TIMEOUT
	guest_color = color_id
	active_room = title
	discovery.stop()
	multiplayer.multiplayer_peer = peer
	ui.set_linking(true, "Подключение…")


func _request_spawn() -> void:
	if session == Session.JOINING:
		register_guest.rpc_id(1, guest_color, LanDiscovery.game_version())


@rpc("any_peer", "call_remote", "reliable")
func register_guest(color_id: int, client_version: String) -> void:
	if session != Session.HOST:
		return
	var peer_id := multiplayer.get_remote_sender_id()
	if peer_id <= 1 or players.has_node(str(peer_id)):
		return
	if client_version != LanDiscovery.game_version():
		join_rejected.rpc_id(peer_id, LanDiscovery.game_version())
		return
	if color_id < 0 or color_id >= Models.COLOR_NAMES.size():
		color_id = 0
	inventory.add_player(peer_id)
	spawner.spawn({"peer_id": peer_id, "slot": 1, "color_id": color_id})


@rpc("authority", "call_remote", "reliable")
func join_rejected(host_version: String) -> void:
	if session == Session.JOINING:
		_leave_room("У хоста версия %s. Запусти одинаковую версию на обоих ПК." % host_version)


func _make_player(data: Dictionary) -> Node:
	var player := PlayerScene.instantiate()
	var slot: int = data.slot
	player.name = str(data.peer_id)
	player.color_id = data.color_id
	player.position = Room.SPAWNS[slot]
	player.rotation.y = Room.SPAWN_YAWS[slot]
	player.net_position = player.position
	player.net_yaw = player.rotation.y
	player.net_body_yaw = player.rotation.y
	player.set_multiplayer_authority(data.peer_id)
	return player


func _on_player_spawned(player: Node) -> void:
	if session == Session.JOINING and player.is_multiplayer_authority():
		session = Session.GUEST
		_enter_game(player, active_room)


func _on_peer_disconnected(peer_id: int) -> void:
	if session == Session.HOST:
		var player := players.get_node_or_null(str(peer_id))
		if player:
			inventory.remove_player(peer_id, player)
			player.queue_free()


func _on_connection_failed() -> void:
	if session == Session.JOINING:
		_leave_room("Не удалось подключиться. Возможно, комната уже закрыта или занята.")


func _on_server_disconnected() -> void:
	if session == Session.GUEST or session == Session.JOINING:
		_leave_room("Соединение с хостом закрыто.")


func _on_focus_exited() -> void:
	if is_instance_valid(local_player) and not paused:
		_set_paused(true)


func _enter_game(player: Node, info: String) -> void:
	local_player = player
	inventory.enter(player)
	var addresses := PackedStringArray()
	if session == Session.HOST:
		addresses = LanDiscovery.Interfaces.ipv4_addresses()
		addresses.remove_at(addresses.find("127.0.0.1"))
	ui.enter_game(info, addresses)
	_set_paused(false)


func _leave_room(message := "") -> void:
	session = Session.MENU
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	local_player = null
	inventory.stop()
	for player in players.get_children():
		players.remove_child(player)
		player.queue_free()
	paused = false
	menu_camera.make_current()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	ui.show_menu(message)
	_browse_rooms()


func _browse_rooms() -> void:
	if discovery.start_browser() != OK:
		ui.show_menu("Не удалось начать поиск локальных комнат.")


func _set_paused(value: bool) -> void:
	if not is_instance_valid(local_player):
		return
	paused = value
	local_player.input_enabled = not value
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if value else Input.MOUSE_MODE_CAPTURED
	ui.show_pause(value)
