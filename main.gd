extends Node

const Models := preload("res://models.gd")
const PlayerScene := preload("res://player.tscn")
const Room := preload("res://room.gd")
const PORT := 7000
const JOIN_TIMEOUT := 9.0

enum Session { MENU, HOST, JOINING, GUEST }

@onready var players: Node3D = $Players
@onready var spawner: MultiplayerSpawner = $Spawner
@onready var menu_camera: Camera3D = $Room/MenuCamera
@onready var ui = $Interface

var session := Session.MENU
var local_player
var paused := false
var join_remaining := 0.0
var guest_color := 0
var host_address := ""


func _ready() -> void:
	spawner.spawn_function = _make_player
	spawner.spawned.connect(_on_player_spawned)
	multiplayer.connected_to_server.connect(_request_spawn)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	get_window().focus_exited.connect(_on_focus_exited)
	ui.host_requested.connect(_host_room)
	ui.join_requested.connect(_join_room)
	ui.cancel_requested.connect(_leave_room)
	ui.resume_requested.connect(_set_paused.bind(false))
	ui.exit_requested.connect(_leave_room)


func _process(delta: float) -> void:
	if session == Session.JOINING:
		join_remaining -= delta
		if join_remaining <= 0.0:
			_leave_room("Комната не ответила. Проверь IPv4 хоста и подключение к Wi-Fi.")


func _unhandled_input(event: InputEvent) -> void:
	if is_instance_valid(local_player) and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_set_paused(not paused)


func _host_room(color_id: int) -> void:
	if session != Session.MENU:
		return
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(PORT, 1) != OK:
		ui.show_menu("Не удалось открыть UDP-порт %d. Возможно, комната уже запущена." % PORT)
		return
	session = Session.HOST
	multiplayer.multiplayer_peer = peer
	host_address = _local_ipv4()
	var player := spawner.spawn({"peer_id": 1, "slot": 0, "color_id": color_id})
	_enter_game(player, "Хост   /   IPv4 %s   /   UDP %d" % [host_address, PORT])


func _join_room(address: String, color_id: int) -> void:
	if session != Session.MENU:
		return
	if not address.is_valid_ip_address() or address.contains(":"):
		ui.show_menu("Введи локальный IPv4 хоста, например 192.168.1.24.")
		return
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client(address, PORT) != OK:
		ui.show_menu("Не удалось начать подключение. Проверь адрес и попробуй снова.")
		return
	session = Session.JOINING
	join_remaining = JOIN_TIMEOUT
	guest_color = color_id
	host_address = address
	multiplayer.multiplayer_peer = peer
	ui.set_linking(true, "Подключение к %s…" % host_address)


func _request_spawn() -> void:
	if session == Session.JOINING:
		register_guest.rpc_id(1, guest_color)


@rpc("any_peer", "call_remote", "reliable")
func register_guest(color_id: int) -> void:
	if session != Session.HOST:
		return
	var peer_id := multiplayer.get_remote_sender_id()
	if peer_id <= 1 or players.has_node(str(peer_id)):
		return
	if color_id < 0 or color_id >= Models.COLOR_NAMES.size():
		color_id = 0
	spawner.spawn({"peer_id": peer_id, "slot": 1, "color_id": color_id})


func _make_player(data: Dictionary) -> Node:
	var player := PlayerScene.instantiate()
	var slot: int = data.slot
	player.name = str(data.peer_id)
	player.color_id = data.color_id
	player.position = Room.SPAWNS[slot]
	player.rotation.y = Room.SPAWN_YAWS[slot]
	player.net_position = player.position
	player.net_yaw = player.rotation.y
	player.set_multiplayer_authority(data.peer_id)
	return player


func _on_player_spawned(player: Node) -> void:
	if session == Session.JOINING and player.is_multiplayer_authority():
		session = Session.GUEST
		_enter_game(player, "Гость   /   Хост %s" % host_address)


func _on_peer_disconnected(peer_id: int) -> void:
	if session == Session.HOST:
		var player := players.get_node_or_null(str(peer_id))
		if player:
			player.queue_free()


func _on_connection_failed() -> void:
	if session == Session.JOINING:
		_leave_room("Не удалось подключиться. Проверь, что хост запустил комнату.")


func _on_server_disconnected() -> void:
	if session == Session.GUEST or session == Session.JOINING:
		_leave_room("Соединение с хостом закрыто.")


func _on_focus_exited() -> void:
	if is_instance_valid(local_player) and not paused:
		_set_paused(true)


func _enter_game(player: Node, info: String) -> void:
	local_player = player
	ui.enter_game(info)
	_set_paused(false)


func _leave_room(message := "") -> void:
	session = Session.MENU
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	local_player = null
	for player in players.get_children():
		players.remove_child(player)
		player.queue_free()
	paused = false
	menu_camera.make_current()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	ui.show_menu(message)


func _set_paused(value: bool) -> void:
	if not is_instance_valid(local_player):
		return
	paused = value
	local_player.input_enabled = not value
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if value else Input.MOUSE_MODE_CAPTURED
	ui.show_pause(value)


func _local_ipv4() -> String:
	for address in IP.get_local_addresses():
		if address.is_valid_ip_address() and not address.contains(":"):
			var parts := address.split(".")
			if parts[0] == "192" and parts[1] == "168":
				return address
			if parts[0] == "10" or (parts[0] == "172" and int(parts[1]) in range(16, 32)):
				return address
	return "см. ipconfig"
