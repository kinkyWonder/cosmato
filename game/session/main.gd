extends Node

const Models := preload("res://game/player/models.gd")
const LanDiscovery := preload("res://game/network/lan_discovery.gd")
const Player := preload("res://game/player/player.gd")
const PlayerScene := preload("res://game/player/player.tscn")
const Room := preload("res://game/arena/room.gd")
const Controls := preload("res://game/ui/room_controls.gd")
const SETTINGS_PATH := "user://settings.cfg"
const PORT := 7000
const JOIN_TIMEOUT := 9.0

enum Session { MENU, HOST, JOINING, GUEST }

@onready var players: Node3D = $Players
@onready var spawner: MultiplayerSpawner = $Spawner
@onready var room: Room = $Room
@onready var menu_camera: Camera3D = $Room/MenuCamera
@onready var inventory = $Inventory
@onready var arena = $Arena
@onready var chat = $Chat
@onready var ui = $Interface

var session := Session.MENU
var local_player
var paused := false
var chat_open := false
var settings := ConfigFile.new()
var controls := Controls.new()
var sensitivity := Player.DEFAULT_SENSITIVITY
var field_of_view := Player.DEFAULT_FOV
var join_remaining := 0.0
var guest_color := 0
var guest_ears := false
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
	ui.respawn_requested.connect(arena.respawn_local)
	arena.respawned.connect(_on_arena_respawn)
	ui.exit_requested.connect(_leave_room)
	ui.sensitivity_changed.connect(_set_sensitivity)
	ui.fov_changed.connect(_set_fov)
	ui.binding_changed.connect(_save_binding)
	ui.bindings_reset.connect(_reset_bindings)
	ui.chat_view.submitted.connect(_send_chat)
	chat.history_received.connect(ui.chat_view.replace_history)
	chat.message_received.connect(ui.chat_view.show_message)
	_load_settings()
	inventory.slots_changed.connect(ui.set_inventory)
	inventory.magazines_changed.connect(ui.set_magazines)
	discovery.rooms_changed.connect(ui.set_rooms)
	add_child(discovery)
	_browse_rooms()


func _process(delta: float) -> void:
	if is_instance_valid(local_player):
		ui.show_sight(local_player.sight_weight > 0.54 or local_player.critical)
	if session == Session.HOST:
		discovery.occupied = not multiplayer.get_peers().is_empty()
	elif session == Session.JOINING:
		join_remaining -= delta
		if join_remaining <= 0.0:
			_leave_room("Хост не ответил. Проверь общую сеть Wi-Fi или Radmin VPN.")


func _input(event: InputEvent) -> void:
	if ui.handle_settings_input(event):
		get_viewport().set_input_as_handled()
		return
	if ui.settings_layer.visible:
		return
	if is_instance_valid(local_player) and not paused and not chat_open:
		Controls.track_wheel(event)
	if chat_open and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_set_chat_open(false)
	elif is_instance_valid(local_player) and paused and event.is_action_pressed("game_pause"):
		get_viewport().set_input_as_handled()
		_set_paused(false)


func _unhandled_input(event: InputEvent) -> void:
	if not is_instance_valid(local_player) or chat_open or ui.settings_layer.visible:
		return
	if event.is_action_pressed("game_pause"):
		get_viewport().set_input_as_handled()
		_set_paused(not paused)
	elif not paused:
		if event.is_action_pressed("chat_open"):
			get_viewport().set_input_as_handled()
			_set_chat_open(true)
		elif inventory.handle_input(event):
			get_viewport().set_input_as_handled()


func _host_room(color_id: int) -> void:
	if session != Session.MENU:
		return
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(PORT, 1) != OK:
		ui.show_menu("Не удалось открыть UDP-порт %d. Возможно, комната уже запущена." % PORT)
		return
	discovery.start_host()
	session = Session.HOST
	multiplayer.multiplayer_peer = peer
	room.generate_cover()
	var player := spawner.spawn({"peer_id": 1, "slot": 0, "color_id": color_id, "ears": ui.selected_ears})
	arena.track_spawn(player)
	inventory.add_player(1)
	_enter_game(player)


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
	_connect_to_room(room.address, color_id)


func _join_direct(address: String, color_id: int) -> void:
	if session != Session.MENU:
		return
	if not address.is_valid_ip_address() or ":" in address:
		ui.show_menu("Введи IPv4 хоста из ipconfig или Radmin VPN.")
		return
	_connect_to_room(address, color_id)


func _connect_to_room(address: String, color_id: int) -> void:
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client(address, PORT) != OK:
		ui.show_menu("Не удалось начать подключение. Проверь доступность хоста.")
		return
	session = Session.JOINING
	join_remaining = JOIN_TIMEOUT
	guest_color = color_id
	guest_ears = ui.selected_ears
	discovery.stop()
	multiplayer.multiplayer_peer = peer
	ui.set_linking(true, "Подключение…")


func _request_spawn() -> void:
	if session == Session.JOINING:
		register_guest.rpc_id(1, guest_color, LanDiscovery.game_version(), guest_ears)


@rpc("any_peer", "call_remote", "reliable")
func register_guest(color_id: int, client_version: String, ears := false) -> void:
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
	receive_cover.rpc_id(peer_id, room.cover_layout)
	inventory.add_player(peer_id)
	var player := spawner.spawn({"peer_id": peer_id, "slot": 1, "color_id": color_id, "ears": ears})
	arena.track_spawn(player)
	arena.send_roster(peer_id)
	inventory.send_roster(peer_id)
	chat.send_history(peer_id)


@rpc("authority", "call_remote", "reliable")
func receive_cover(layout: PackedVector3Array) -> void:
	if session == Session.JOINING or session == Session.GUEST:
		room.set_cover(layout)


@rpc("authority", "call_remote", "reliable")
func join_rejected(host_version: String) -> void:
	if session == Session.JOINING:
		_leave_room("У хоста версия %s. Запусти одинаковую версию на обоих ПК." % host_version)


func _make_player(data: Dictionary) -> Node:
	var player := PlayerScene.instantiate()
	var slot: int = data.slot
	player.name = str(data.peer_id)
	player.color_id = data.color_id
	player.ears_enabled = data.get("ears", false)
	player.position = Room.SPAWNS[slot]
	player.rotation.y = Room.SPAWN_YAWS[slot]
	player.net_position = player.position
	player.net_yaw = player.rotation.y
	player.net_body_yaw = player.rotation.y
	player.arena_spawn_at = player.position
	player.arena_spawn_yaw = player.rotation.y
	player.set_multiplayer_authority(data.peer_id)
	return player


func _on_player_spawned(player: Node) -> void:
	arena.track_spawn(player)
	if session == Session.JOINING and player.is_multiplayer_authority():
		session = Session.GUEST
		_enter_game(player)


func _on_peer_disconnected(peer_id: int) -> void:
	if session == Session.HOST:
		var player := players.get_node_or_null(str(peer_id))
		if player:
			inventory.remove_player(peer_id, player)
			arena.untrack(peer_id)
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


func _enter_game(player: Node) -> void:
	local_player = player
	local_player.mouse_sensitivity = sensitivity
	local_player.set_base_fov(field_of_view)
	inventory.enter(player)
	ui.enter_game()
	_set_paused(false)


func _leave_room(message := "") -> void:
	session = Session.MENU
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	local_player = null
	inventory.stop()
	arena.clear()
	room.set_cover(PackedVector3Array())
	chat_open = false
	ui.chat_view.set_open(false)
	chat.clear()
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


func _on_arena_respawn(peer_id: int) -> void:
	inventory.respawn(peer_id)
	if multiplayer.get_unique_id() == peer_id and paused:
		_set_paused(false)


func _set_paused(value: bool) -> void:
	if not is_instance_valid(local_player):
		return
	paused = value
	if paused and chat_open:
		_set_chat_open(false)
	_update_player_input()
	ui.show_pause(value)


func _set_chat_open(value: bool) -> void:
	chat_open = value
	_update_player_input()
	ui.chat_view.set_open(value)


func _update_player_input() -> void:
	var playable := not paused and not chat_open
	local_player.input_enabled = playable
	if not playable:
		inventory.cancel_controls()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if playable else Input.MOUSE_MODE_VISIBLE


func _send_chat(text: String) -> void:
	if chat_open:
		_set_chat_open(false)
		chat.send(text)


func _load_settings() -> void:
	if settings.load(SETTINGS_PATH) == OK:
		var stored: Variant = settings.get_value("controls", "mouse_sensitivity", Player.DEFAULT_SENSITIVITY)
		if (stored is float or stored is int) and is_finite(float(stored)):
			sensitivity = clampf(float(stored), 0.5, 6.0)
		# Configs from v0.14 have no video section; keep their values and use 77°.
		var fov: Variant = settings.get_value("video", "field_of_view", Player.DEFAULT_FOV)
		if (fov is float or fov is int) and is_finite(float(fov)):
			field_of_view = clampf(roundf(float(fov)), Player.MIN_FOV, Player.MAX_FOV)
	controls.load_bindings(settings)
	ui.refresh_bindings()
	ui.set_sensitivity(sensitivity)
	ui.set_fov(field_of_view)


func _set_sensitivity(value: float) -> void:
	sensitivity = value
	if is_instance_valid(local_player):
		local_player.mouse_sensitivity = value
	settings.set_value("controls", "mouse_sensitivity", value)
	_save_settings()


func _set_fov(value: float) -> void:
	field_of_view = clampf(roundf(value), Player.MIN_FOV, Player.MAX_FOV)
	if is_instance_valid(local_player):
		local_player.set_base_fov(field_of_view)
	settings.set_value("video", "field_of_view", int(field_of_view))
	_save_settings()


func _save_binding(action: String, code: int) -> void:
	settings.set_value("bindings", action, code)
	_save_settings()


func _reset_bindings() -> void:
	controls.restore_defaults(settings)
	ui.refresh_bindings()
	_save_settings()


func _save_settings() -> void:
	if settings.save(SETTINGS_PATH) != OK:
		ui.show_settings_error("Не удалось сохранить настройки")
