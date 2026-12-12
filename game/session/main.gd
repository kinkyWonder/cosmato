extends Node

const Catalog := preload("res://game/items/item_catalog.gd")
const Models := preload("res://game/player/models.gd")
const Graphics := preload("res://game/ui/render_quality.gd")
const LanDiscovery := preload("res://game/network/lan_discovery.gd")
const Player := preload("res://game/player/player.gd")
const PlayerScene := preload("res://game/player/player.tscn")
const Room := preload("res://game/arena/room.gd")
const Maps := preload("res://game/maps/map_catalog.gd")
const RelayHUD := preload("res://game/ui/relay_hud.gd")
const BotDirector := preload("res://game/bots/bot_director.gd")
const RoomRules := preload("res://game/session/room_rules.gd")
const Controls := preload("res://game/ui/room_controls.gd")
const SETTINGS_PATH := "user://settings.cfg"
const SettingsStorage := preload("res://game/session/settings_storage.gd")
const SETTINGS_SAVE_DELAY := 0.30
const PORT := 7000
const JOIN_TIMEOUT := 9.0
const MobileSettings := preload("res://game/mobile/mobile_settings.gd")
const RoomSound := preload("res://game/audio/room_sound.gd")
const Prewarm := preload("res://game/session/effect_prewarm.gd")
const Profile := preload("res://game/session/profile.gd")

enum Session { MENU, HOST, JOINING, GUEST }

@onready var players: Node3D = $Players
@onready var spawner: MultiplayerSpawner = $Spawner
@onready var room = $Room
@onready var default_room: Room = $Room
@onready var menu_camera: Camera3D = $Room/MenuCamera
@onready var inventory = $Inventory
@onready var arena = $Arena
@onready var chat = $Chat
@onready var ui = $Interface
@onready var settings_save_timer := Timer.new()
@onready var discovery := LanDiscovery.new()
@onready var sound := RoomSound.new()
@onready var relay_hud := RelayHUD.new()

var session := Session.MENU
var local_player
var paused := false
var chat_open := false
var settings := ConfigFile.new()
var controls := Controls.new()
var sensitivity := Player.DEFAULT_SENSITIVITY
var field_of_view := Player.DEFAULT_FOV
var camera_shake := Player.DEFAULT_CAMERA_SHAKE
var camera_shake_dirty := false
var settings_dirty := false
var graphics_quality := Graphics.Preset.HIGH
# Phone settings; stored on PC too so a shared config keeps them.
var mobile := MobileSettings.new()
var join_remaining := 0.0
var guest_color := 0
var guest_headgear := 0
var master_volume := 1.0
var effects_volume := 1.0
var third_person := false
var body_expanded := false
var nickname := ""
var loading := false
var prewarm: Prewarm
var map_id := "arena"
var max_players := 2
var room_prepared := false
var bots := BotDirector.new()
var room_rules := RoomRules.normalize({})
var touch_interaction_pending := false
var touch_drag_held := false
var touch_drag_pending := false
var touch_drag_started := false
var touch_drag_scan := 0.0
var desktop_drag_pending := false
const SHOULDER_TAP_MS := 350
var desktop_drag_tap_ms := -1000
var touch_drag_tap_ms := -1000
var desktop_shoulder_target := -1
var touch_shoulder_pending := false

var admissions: Dictionary[int, Dictionary] = {}


func _ready() -> void:
	relay_hud.name = "RelayHUD"
	ui.hud.add_child(relay_hud)
	settings_save_timer.one_shot = true
	settings_save_timer.ignore_time_scale = true
	settings_save_timer.process_mode = Node.PROCESS_MODE_ALWAYS
	settings_save_timer.timeout.connect(_save_settings)
	add_child(settings_save_timer)
	sound.name = "Sound"
	add_child(sound)
	spawner.spawn_function = _make_player
	spawner.spawned.connect(_on_player_spawned)
	multiplayer.connected_to_server.connect(_request_spawn)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	get_window().focus_exited.connect(_on_focus_exited)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.peer_connected.connect(_reserve_simulated_actors)
	inventory.audible_shot.connect(bots.hear)
	arena.audible_decoy.connect(bots.hear)
	ui.host_requested.connect(_host_from_dialog)
	ui.join_requested.connect(_join_room)
	ui.direct_requested.connect(_join_direct)
	ui.cancel_requested.connect(_leave_room)
	ui.resume_requested.connect(_set_paused.bind(false))
	ui.respawn_requested.connect(arena.respawn_local)
	arena.respawned.connect(_on_arena_respawn)
	ui.exit_requested.connect(_leave_room)
	ui.sensitivity_changed.connect(_set_sensitivity)
	ui.fov_changed.connect(_set_fov)
	ui.camera_shake_changed.connect(_set_camera_shake)
	ui.graphics_changed.connect(_set_graphics_quality)
	ui.binding_changed.connect(_save_binding)
	ui.bindings_reset.connect(_reset_bindings)
	ui.audio_changed.connect(_set_audio)
	ui.third_person_changed.connect(_set_third_person)
	ui.nickname_submitted.connect(_set_nickname)
	ui.appearance_changed.connect(_save_appearance)
	ui.loadout_changed.connect(_save_loadout)
	ui.theme_changed.connect(_set_mobile_theme)
	ui.chat_view.submitted.connect(_send_chat)
	ui.touch_settings_changed.connect(_set_touch_settings)
	ui.touch_layout_changed.connect(_set_touch_layout)
	if ui.touch:
		_connect_touch()
	chat.history_received.connect(ui.chat_view.replace_history)
	chat.message_received.connect(ui.chat_view.show_message)
	_load_settings()
	inventory.slots_changed.connect(ui.set_inventory)
	inventory.magazines_changed.connect(ui.set_magazines)
	inventory.healing_changed.connect(ui.set_healing)
	arena.local_hit_confirmed.connect(ui.show_confirmed_hit)
	discovery.rooms_changed.connect(ui.set_rooms)
	discovery.scan_state_changed.connect(ui.set_room_scan_state)
	ui.room_refresh_requested.connect(discovery.refresh_now)
	add_child(discovery)
	_browse_rooms()


# Called when the interface has touch controls: at startup on touch devices,
# or from tests after enabling them.
func _connect_touch() -> void:
	Controls.touch_active = true
	if not ui.touch.look_dragged.is_connected(_touch_look):
		ui.touch.look_dragged.connect(_touch_look)
		ui.touch.chat_close_requested.connect(_set_chat_open.bind(false))
		ui.touch.interaction_changed.connect(_touch_interaction)
		ui.touch.teammate_heal_requested.connect(func(): inventory.queue_teammate_heal())
		ui.touch.drag_changed.connect(_touch_drag)
	ui.set_touch_settings(mobile.look, mobile.button_scale, mobile.opacity)
	if ui.mobile:
		ui.mobile.set_layout(mobile.layout)


func _touch_look(drag: Vector2) -> void:
	if is_instance_valid(local_player):
		local_player.turn_view(mobile.look_turn(drag))



func _touch_interaction(held: bool) -> void:
	if held:
		touch_interaction_pending = true


func _touch_drag(held: bool) -> void:
	touch_drag_held = held
	if held:
		var now := Time.get_ticks_msec()
		touch_shoulder_pending = now - touch_drag_tap_ms <= SHOULDER_TAP_MS
		touch_drag_tap_ms = now
		touch_drag_pending = true
	else:
		touch_drag_scan = 0.0
		if touch_drag_started or (is_instance_valid(local_player) and local_player.carrying_pilot):
			touch_drag_started = false
			arena.set_local_drag(false)


func _physics_process(delta: float) -> void:
	if session == Session.HOST and not bots.brains.is_empty():
		bots.advance(delta, self)
	if desktop_shoulder_target >= 0:
		var target := desktop_shoulder_target
		desktop_shoulder_target = -1
		if is_instance_valid(local_player) and local_player.input_enabled:
			arena.set_local_shoulder(target)
	if desktop_drag_pending:
		desktop_drag_pending = false
		if is_instance_valid(local_player) and local_player.input_enabled:
			arena.set_local_drag(true)
	_update_touch_drag(delta)
	if not touch_interaction_pending:
		return
	touch_interaction_pending = false
	if not is_instance_valid(local_player) or not local_player.input_enabled:
		return
	if local_player.posture == Player.Posture.RAGDOLL:
		# The downed pilot can decline, but this request cannot start a drag.
		arena.set_local_drag(true, 0)
		return
	if local_player.can_use_items():
		var item: Dictionary = inventory.aimed_pickup()
		inventory.mobile_item_action(int(item.get("id", 0)))


func _update_touch_drag(delta: float) -> void:
	if not ui.touch:
		return
	if not ui.touch.playing or not is_instance_valid(local_player) or not local_player.input_enabled:
		ui.touch.set_drag_available(false)
		touch_drag_pending = false
		touch_drag_scan = 0.0
		return
	if touch_drag_pending:
		touch_drag_pending = false
		var carry_target := _shoulder_target(touch_shoulder_pending)
		touch_shoulder_pending = false
		if carry_target >= 0:
			touch_drag_tap_ms = -1000
			arena.set_local_shoulder(carry_target)
		elif touch_drag_held and local_player.can_use_items():
			var selected: Dictionary = arena.aimed_drag_target(local_player)
			if not selected.is_empty():
				touch_drag_started = true
				arena.set_local_drag(true, int(selected.id))
	if touch_drag_held or local_player.carrying_pilot or local_player.shoulder_carrying or local_player.is_passenger():
		ui.touch.set_drag_available(true)
		return
	touch_drag_scan -= delta
	if touch_drag_scan <= 0.0:
		# Poll a little slower than physics and always revalidate on button down.
		touch_drag_scan = 0.06
		ui.touch.set_drag_available(local_player.can_use_items() \
			and not arena.aimed_drag_target(local_player).is_empty())



func _shoulder_target(double_tap: bool) -> int:
	if local_player.shoulder_carrying or local_player.shoulder_carried:
		return 0
	if not double_tap or not local_player.can_use_items():
		return -1
	if arena.team_for(multiplayer.get_unique_id()) == 0:
		return -1
	var ally: Dictionary = arena.aimed_drag_target(local_player, true)
	return int(ally.get("id", -1))


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_CLOSE_REQUEST:
			_flush_pending_settings()
		NOTIFICATION_APPLICATION_PAUSED:
			_flush_pending_settings()
			# The phone left the game: stop moving and open the pause menu. The
			# connection survives a short absence; ENet drops it after its timeout.
			if is_instance_valid(local_player) and not paused:
				_set_paused(true)
			Controls.release_touch()
			discovery.suspend(true)
		NOTIFICATION_APPLICATION_RESUMED:
			discovery.suspend(false)
		NOTIFICATION_WM_GO_BACK_REQUEST:
			_go_back()


# The Android back button closes the topmost screen like Esc does.
func _go_back() -> void:
	if ui.close_host_setup() or ui.deck.close_locker():
		return
	if ui.settings_layer.visible or ui.settings_docked:
		var escape := InputEventAction.new()
		escape.action = "ui_cancel"
		escape.pressed = true
		ui.handle_settings_input(escape)
	elif chat_open:
		_set_chat_open(false)
	elif is_instance_valid(local_player):
		_set_paused(not paused)
	elif session == Session.JOINING:
		_leave_room()
	else:
		get_tree().quit()


func _process(delta: float) -> void:
	if is_instance_valid(local_player):
		ui.show_sight((local_player.sight_weight > 0.54 and not local_player.third_person) or local_player.critical)
		ui.body_status.present(local_player)
		var names := PackedStringArray()
		names.resize(max_players)
		for player in players.get_children():
			var seat := _seat(player)
			names[seat] = player.display_name()
		if room_rules.team_mode:
			var totals := PackedInt32Array([0, 0])
			for seat in range(arena.score.size()):
				totals[seat % 2] += arena.score[seat]
			var ally := RoomRules.team_for_seat(_seat(local_player), true)
			var teams := PackedStringArray(["Синие", "Оранжевые"])
			teams[ally - 1] += " (ты)"
			ui.set_score(teams, totals, ally - 1)
			_update_ally_markers(ally)
		else:
			ui.set_score(names, arena.score, _seat(local_player))
		if room_rules.relay_mode:
			relay_hud.present(arena.relay.rules, local_player, _seat(local_player), names, ui.score_panel)
		sound.set_concussion(local_player.blast_feedback.impairment if local_player.blast_feedback else 0.0)
	else:
		sound.set_concussion(0.0)
	if session == Session.HOST:
		discovery.player_count = mini(max_players, multiplayer.get_peers().size() + 1 + bots.brains.size())
	elif session == Session.JOINING:
		join_remaining -= delta
		if join_remaining <= 0.0:
			_leave_room("Хост не ответил. Проверь общую сеть Wi-Fi или Radmin VPN.")


func _update_ally_markers(local_team: int) -> void:
	for pilot: Player in players.get_children():
		var ally: bool = pilot != local_player and arena.team_for(str(pilot.name).to_int()) == local_team
		var marker := pilot.get_node_or_null("LocalAllyMarker") as Label3D
		if ally and marker == null:
			marker = Label3D.new()
			marker.name = "LocalAllyMarker"
			marker.text = "◆"
			marker.font_size = 34
			marker.pixel_size = 0.0030
			marker.outline_size = 7
			marker.modulate = Color("#82dcdb")
			marker.outline_modulate = Color("#10242f")
			marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			pilot.add_child(marker)
		if marker:
			marker.visible = ally and not pilot.critical
			marker.position.y = pilot.inventory_eye_height() + 0.30


func _input(event: InputEvent) -> void:
	# A release must reach the match even if an overlay consumes subsequent input.
	if event.is_action_released("drag_body"):
		desktop_drag_pending = false
		if is_instance_valid(local_player):
			arena.set_local_drag(false)
	if event.is_action_pressed("ui_cancel") and (ui.close_host_setup() or ui.deck.close_locker()):
		get_viewport().set_input_as_handled()
		return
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
		elif event.is_action_pressed("camera_toggle"):
			get_viewport().set_input_as_handled()
			_set_third_person(not third_person)
		elif event.is_action_pressed("drag_body") and not event.is_echo():
			var now := Time.get_ticks_msec()
			var target := _shoulder_target(now - desktop_drag_tap_ms <= SHOULDER_TAP_MS)
			desktop_drag_tap_ms = now if target < 0 else -1000
			if target >= 0:
				desktop_drag_pending = false
				desktop_shoulder_target = target
			else:
				desktop_drag_pending = true
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("body_status"):
			get_viewport().set_input_as_handled()
			_set_body_expanded(not body_expanded)
		elif ui.body_status.scroll_report(event):
			get_viewport().set_input_as_handled()
		elif inventory.handle_input(event):
			get_viewport().set_input_as_handled()


func _host_from_dialog(color_id: int, selected_map: String, capacity: int, unlimited: bool) -> void:
	_host_room(color_id, selected_map, capacity, unlimited, ui.selected_host_rules())


func _host_room(color_id: int, selected_map := Maps.DEFAULT, capacity := 2, unlimited := false, rules := {}) -> void:
	if session != Session.MENU:
		return
	var clean := RoomRules.normalize(rules)
	capacity = RoomRules.capacity_for(capacity, int(Maps.CAPACITIES.get(selected_map, 0)), clean.team_mode)
	if not _valid_room(selected_map, capacity) or clean.bot_count >= capacity:
		ui.show_menu("Эта карта или число игроков недоступны.")
		return
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(PORT, capacity - 1) != OK:
		ui.show_menu("Не удалось открыть UDP-порт %d. Возможно, комната уже запущена." % PORT)
		return
	if not _configure_room(selected_map, capacity, unlimited, clean):
		peer.close()
		ui.show_menu("Не удалось загрузить карту.")
		return
	_store_host_defaults(selected_map, capacity, unlimited, clean)
	room.generate_cover()
	# Direct IP remains available if another process owns the discovery port.
	if discovery.start_host(capacity, selected_map, clean.team_mode, clean.relay_mode) != OK:
		push_warning("LAN discovery port unavailable; direct IP still works.")
	session = Session.HOST
	multiplayer.multiplayer_peer = peer
	var player := spawner.spawn(_spawn_data(1, 0, color_id, ui.selected_headgear, nickname, ui.selected_avatar))
	arena.track_spawn(player)
	inventory.add_player(1, 0, ui.selected_loadout)
	if not bots.start(self):
		_leave_room("Не удалось создать ботов. Попробуй меньше участников.")
		return
	discovery.player_count = 1 + bots.brains.size()
	_enter_game(player)


func _reserve_simulated_actors(peer_id: int) -> void:
	# Never allow a transport peer to act as a simulated pilot. This also
	# protects the life/seat keys carried in signed Vector3i Relay packets.
	if session == Session.HOST and peer_id >= BotDirector.ID_BASE:
		multiplayer.multiplayer_peer.disconnect_peer(peer_id, true)


static func _valid_room(selected_map: String, capacity: int) -> bool:
	return Maps.has_map(selected_map) and capacity >= 2 and capacity <= int(Maps.CAPACITIES.get(selected_map, 0))


func _configure_room(selected_map: String, capacity: int, unlimited: bool, rules := {}) -> bool:
	var clean := RoomRules.normalize(rules)
	if not _valid_room(selected_map, capacity) or (clean.team_mode and capacity != RoomRules.TEAM_LIMIT) \
		or clean.bot_count >= capacity:
		return false
	if selected_map != map_id:
		var next_room := _instantiate_match_room(selected_map)
		if next_room == null:
			return false
		_install_room_scene(next_room)
	room.show()
	_apply_room_parameters(selected_map, capacity, unlimited, clean)
	return true


func _instantiate_match_room(selected_map: String) -> Node3D:
	return Maps.instantiate(selected_map)


func _install_room_scene(next_room: Node3D) -> void:
	if next_room == room:
		return
	remove_child(room)
	if room != default_room:
		room.queue_free()
	room = next_room
	room.name = "Room"
	add_child(room)


func _apply_room_parameters(selected_map: String, capacity: int, unlimited: bool, rules := {}) -> void:
	room_rules = RoomRules.normalize(rules)
	map_id = selected_map
	max_players = capacity
	spawner.spawn_limit = capacity
	arena.configure_capacity(capacity)
	arena.room = room
	arena.relay.configure(selected_map if room_rules.relay_mode else "")
	relay_hud.hide()
	inventory.infinite_magazines = unlimited
	inventory.infinite_grenades = room_rules.infinite_grenades
	inventory.mobile_fire = room_rules.mobile_fire
	for pilot in players.get_children():
		pilot.mobile_fire = room_rules.mobile_fire
	inventory.regrow_limbs = room_rules.regrow_limbs
	if ui.touch:
		ui.touch.teammate_heal_allowed = room_rules.team_mode
	_apply_graphics_quality()


func _seat(player: Node) -> int:
	return clampi(int(player.get_meta("seat", 0)), 0, max_players - 1)


func _free_guest_seat() -> int:
	var taken := PackedByteArray()
	taken.resize(max_players)
	for player in players.get_children():
		if not player.is_queued_for_deletion():
			taken[_seat(player)] = 1
	for pending: Dictionary in admissions.values():
		taken[pending.slot] = 1
	for slot in range(1, max_players):
		if not taken[slot]:
			return slot
	return -1


func _spawn_data(peer_id: int, slot: int, color_id: int, headgear: int, guest_name: String, avatar := 0) -> Dictionary:
	var placement := _spawn_transform(slot)
	return {"peer_id": peer_id, "slot": slot, "color_id": color_id, "headgear": headgear,
		"nickname": guest_name, "avatar": Models.normalize_avatar(avatar), "position": placement.origin,
		"yaw": placement.basis.get_euler().y, "team": RoomRules.team_for_seat(slot, room_rules.team_mode)}


func _spawn_transform(slot: int) -> Transform3D:
	if room.has_method("spawn_transform"):
		var marker := slot
		if room_rules.team_mode and map_id == "cafeteria_har":
			marker = [0, 1, 4, 5][clampi(slot, 0, 3)]
		return room.spawn_transform(marker)
	return Transform3D(Basis(Vector3.UP, Room.SPAWN_YAWS[slot]), Room.SPAWNS[slot])


func _join_room(room_id: String, color_id: int) -> void:
	if session != Session.MENU:
		return
	var room: Dictionary = discovery.rooms.get(room_id, {})
	if room.is_empty() or room.seats >= int(room.get("max_players", 2)):
		ui.show_menu("Эта комната больше недоступна.")
		return
	if not LanDiscovery.is_compatible(room.version):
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
	room_prepared = false
	join_remaining = JOIN_TIMEOUT
	guest_color = color_id
	guest_headgear = ui.selected_headgear
	discovery.stop()
	multiplayer.multiplayer_peer = peer
	ui.set_linking(true, "Подключение…")


func _request_spawn() -> void:
	if session == Session.JOINING:
		register_guest.rpc_id(1, guest_color, LanDiscovery.wire_version(), guest_headgear, nickname,
			ui.selected_avatar, ui.selected_loadout)


@rpc("any_peer", "call_remote", "reliable")
func register_guest(color_id: int, client_version: String, headgear := 0, guest_name := "",
		avatar := 0, loadout: Variant = {}) -> void:
	if session != Session.HOST:
		return
	var peer_id := multiplayer.get_remote_sender_id()
	if peer_id <= 1 or peer_id >= BotDirector.ID_BASE or players.has_node(str(peer_id)) or admissions.has(peer_id):
		return
	if not LanDiscovery.is_compatible(client_version):
		join_rejected.rpc_id(peer_id, LanDiscovery.wire_version())
		return
	var slot := _free_guest_seat()
	if slot < 1:
		room_unavailable.rpc_id(peer_id)
		return
	admissions[peer_id] = {"slot": slot, "color": clampi(color_id, 0, Models.COLOR_NAMES.size() - 1),
		"headgear": clampi(headgear, 0, Models.HEADGEAR_COUNT - 1), "nickname": Profile.sanitize(guest_name),
		"avatar": Models.normalize_avatar(avatar), "loadout": Catalog.normalize_loadout(loadout)}
	prepare_room.rpc_id(peer_id, map_id, max_players, inventory.infinite_magazines, room_rules)


@rpc("authority", "call_remote", "reliable")
func prepare_room(selected_map: String, capacity: int, unlimited: bool, rules: Dictionary) -> void:
	if session != Session.JOINING or room_prepared:
		return
	if not _configure_room(selected_map, capacity, unlimited, rules):
		_leave_room("Не удалось загрузить карту сервера.")
		return
	room_prepared = true
	room_ready.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func room_ready() -> void:
	if session != Session.HOST:
		return
	var peer_id := multiplayer.get_remote_sender_id()
	if not admissions.has(peer_id):
		return
	var pending := admissions[peer_id]
	admissions.erase(peer_id)
	# Capture cover at admission, not when the request arrived, so the joining
	# client gets any gameplay updates occurring while its map was loading.
	receive_cover.rpc_id(peer_id, room.cover_layout, room.cover_states)
	var player := spawner.spawn(_spawn_data(peer_id, pending.slot, pending.color, pending.headgear, pending.nickname, pending.avatar))
	if not player:
		room_unavailable.rpc_id(peer_id)
		return
	inventory.add_player(peer_id, pending.slot, pending.loadout)
	arena.track_spawn(player)
	arena.send_roster(peer_id)
	inventory.send_roster(peer_id)
	chat.send_history(peer_id)


@rpc("authority", "call_remote", "reliable")
func room_unavailable() -> void:
	if session == Session.JOINING:
		_leave_room("На сервере больше нет свободных мест.")


@rpc("authority", "call_remote", "reliable")
func receive_cover(layout: PackedVector3Array, cover_states: PackedByteArray) -> void:
	if session == Session.JOINING or session == Session.GUEST:
		room.set_cover(layout, cover_states)


@rpc("authority", "call_remote", "reliable")
func join_rejected(host_version: String) -> void:
	if session == Session.JOINING:
		_leave_room("Несовместимый сетевой протокол. У хоста %s, у тебя %s. Запусти совместимые сборки Cosmato."
			% [host_version, LanDiscovery.wire_version()])


func _make_player(data: Dictionary) -> Node:
	var player := PlayerScene.instantiate()
	var slot: int = data.slot
	player.name = str(data.peer_id)
	player.mobile_fire = room_rules.mobile_fire
	player.color_id = data.color_id
	player.headgear_id = clampi(int(data.get("headgear", 0)), 0, Models.HEADGEAR_COUNT - 1)
	player.ears_enabled = player.headgear_id == 1
	player.avatar_id = Models.normalize_avatar(int(data.get("avatar", 0)))
	player.net_nickname = Profile.sanitize(str(data.get("nickname", "")))
	player.set_meta("seat", slot)
	# Existing player spawns may arrive before the first room metadata RPC.
	var team := clampi(int(data.get("team", 0)), 0, 2)
	if team != 0:
		var peer_id := int(data.peer_id)
		arena.teams[peer_id] = team
		player.tree_exiting.connect(func():
			if is_instance_valid(arena):
				arena.teams.erase(peer_id))
	if data.has("position"):
		player.position = data.position
		player.rotation.y = float(data.yaw)
	else:
		var placement := _spawn_transform(slot)
		player.position = placement.origin
		player.rotation.y = placement.basis.get_euler().y
	player.net_position = player.position
	player.net_yaw = player.rotation.y
	player.net_body_yaw = player.rotation.y
	player.arena_spawn_at = player.position
	player.arena_spawn_yaw = player.rotation.y
	player.is_bot = data.get("bot", false)
	player.set_multiplayer_authority(1 if player.is_bot else data.peer_id)
	if session == Session.HOST and room_rules.bot_count > 0:
		player.audible_move.connect(bots.hear.bind(int(data.peer_id)))
	if ui.touch and int(data.peer_id) == multiplayer.get_unique_id():
		player.roll_started.connect(ui.touch.consume_crouch_toggle)
	return player


func _on_player_spawned(player: Node) -> void:
	arena.track_spawn(player)
	if session == Session.JOINING and room_prepared and player.is_multiplayer_authority():
		session = Session.GUEST
		_enter_game(player)


func _on_peer_disconnected(peer_id: int) -> void:
	if session == Session.HOST and peer_id < BotDirector.ID_BASE:
		admissions.erase(peer_id)
		var player := players.get_node_or_null(str(peer_id))
		if player:
			var died: bool = arena.untrack(peer_id)
			inventory.remove_player(peer_id, died)
			player.queue_free()


func _on_connection_failed() -> void:
	if session == Session.JOINING:
		_leave_room("Не удалось подключиться. Возможно, комната уже закрыта или занята.")


func _on_server_disconnected() -> void:
	if session == Session.GUEST or session == Session.JOINING:
		_leave_room("Соединение с хостом закрыто.")


func _on_focus_exited() -> void:
	_flush_pending_settings()
	if is_instance_valid(local_player) and not paused:
		_set_paused(true)


func _enter_game(player: Node) -> void:
	local_player = player
	local_player.mouse_sensitivity = sensitivity
	local_player.set_base_fov(field_of_view)
	local_player.set_camera_shake(camera_shake)
	local_player.set_third_person(third_person)
	inventory.enter(player)
	ui.enter_game()
	_set_paused(false)
	# The dummy renderer has no shaders to compile and cannot draw the
	# translucent effects. Real desktop/mobile renderers still warm them.
	if DisplayServer.get_name() != "headless" and not Prewarm.done and not is_instance_valid(prewarm):
		_start_prewarm()


# The first session in this process draws every effect once behind the
# loading screen; input stays off until the shaders are ready.
func _start_prewarm() -> void:
	loading = true
	_update_player_input()
	prewarm = Prewarm.new()
	prewarm.name = "Prewarm"
	add_child(prewarm)
	prewarm.progressed.connect(ui.show_loading)
	prewarm.finished.connect(_finish_prewarm)
	ui.show_loading(0.0, "Подготовка эффектов")
	prewarm.start(get_viewport().get_camera_3d())


func _finish_prewarm() -> void:
	loading = false
	ui.hide_loading()
	if is_instance_valid(local_player):
		_update_player_input()


func _leave_room(message := "") -> void:
	if ui.mobile and ui.mobile.editor.visible:
		ui.mobile.editor.close()
	session = Session.MENU
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	local_player = null
	touch_interaction_pending = false
	touch_drag_held = false
	touch_drag_pending = false
	touch_drag_started = false
	touch_drag_scan = 0.0
	desktop_drag_pending = false
	desktop_drag_tap_ms = -1000
	touch_drag_tap_ms = -1000
	desktop_shoulder_target = -1
	touch_shoulder_pending = false
	if is_instance_valid(prewarm):
		prewarm.queue_free()
		_finish_prewarm()
	bots.clear()
	sound.stop_world()
	inventory.stop()
	arena.clear()
	arena.teams.clear()
	admissions.clear()
	room_prepared = false
	chat_open = false
	ui.chat_view.set_open(false)
	chat.clear()
	for player in players.get_children():
		players.remove_child(player)
		player.queue_free()
	paused = false
	if ui.touch:
		ui.touch.set_state(false, false)
	_install_room_scene(default_room)
	_apply_room_parameters("arena", 2, false)
	room.set_cover(PackedVector3Array())
	menu_camera.make_current()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	ui.show_menu(message)
	_browse_rooms()


func _exit_tree() -> void:
	# Android may suspend the scene, and a normal close can arrive before debounce.
	if settings_dirty:
		SettingsStorage.write(settings, SETTINGS_PATH)
	if is_instance_valid(default_room) and default_room.get_parent() == null:
		default_room.free()


func _browse_rooms() -> void:
	# The hangar owns a separate world; don't draw the old arena behind it.
	default_room.hide()
	discovery.start_browser()


func _on_arena_respawn(peer_id: int) -> void:
	inventory.respawn(peer_id)
	if multiplayer.get_unique_id() == peer_id and paused:
		_set_paused(false)


func _set_paused(value: bool) -> void:
	if value and is_instance_valid(local_player):
		arena.set_local_drag(false)
	if not is_instance_valid(local_player):
		return
	paused = value
	if paused and chat_open:
		_set_chat_open(false)
	_update_player_input()
	ui.show_pause(value)


func _set_chat_open(value: bool) -> void:
	if value and is_instance_valid(local_player):
		arena.set_local_drag(false)
	chat_open = value
	_update_player_input()
	ui.chat_view.set_open(value)


func _update_player_input() -> void:
	var playable := not paused and not chat_open and not loading
	local_player.input_enabled = playable
	if not playable:
		touch_interaction_pending = false
		touch_drag_pending = false
		desktop_drag_pending = false
	if ui.touch:
		ui.touch.set_state(playable, chat_open and not paused)
	if not playable:
		inventory.cancel_controls()
	# Preview keeps the mouse visible so it can play the role of one finger.
	if OS.has_feature("mobile") or Controls.touch_preview():
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if playable else Input.MOUSE_MODE_VISIBLE


func _send_chat(text: String) -> void:
	if chat_open:
		_set_chat_open(false)
		chat.send(text)


func _load_settings() -> void:
	_flush_pending_settings()
	camera_shake = Player.DEFAULT_CAMERA_SHAKE
	graphics_quality = Graphics.default_for_phone(ui.touch != null)
	if settings_dirty or SettingsStorage.read(settings, SETTINGS_PATH) == OK:
		graphics_quality = int(_stored_float("video", "graphics_quality", graphics_quality, Graphics.Preset.LOW, Graphics.Preset.HIGH))
		var stored: Variant = settings.get_value("controls", "mouse_sensitivity", Player.DEFAULT_SENSITIVITY)
		if (stored is float or stored is int) and is_finite(float(stored)):
			sensitivity = clampf(float(stored), 0.5, 6.0)
		# Configs from v0.14 have no video section; keep their values and use 77°.
		var fov: Variant = settings.get_value("video", "field_of_view", Player.DEFAULT_FOV)
		if (fov is float or fov is int) and is_finite(float(fov)):
			field_of_view = clampf(roundf(float(fov)), Player.MIN_FOV, Player.MAX_FOV)
		camera_shake = snappedf(_stored_float("video", "camera_shake", Player.DEFAULT_CAMERA_SHAKE, 0.0, 1.0), 0.01)
		mobile.load_from(settings)
		# Configs before v0.15.0-alpha.5 have no audio or view keys; use defaults.
		master_volume = _stored_float("audio", "master_volume", 1.0, 0.0, 1.0)
		effects_volume = _stored_float("audio", "effects_volume", 1.0, 0.0, 1.0)
		var view: Variant = settings.get_value("video", "third_person", false)
		third_person = view is bool and view
		var panel: Variant = settings.get_value("hud", "body_expanded", false)
		body_expanded = panel is bool and panel
		nickname = Profile.sanitize(str(settings.get_value("profile", "nickname", "")))
	_apply_host_defaults()
	controls.load_bindings(settings)
	RoomSound.set_volumes(master_volume, effects_volume)
	ui.set_audio(master_volume, effects_volume)
	ui.set_third_person(third_person)
	ui.set_body_expanded(body_expanded)
	ui.set_nickname(nickname)
	var chosen_color := clampi(int(_stored_float("profile", "suit_color", min(4, Models.COLORS.size() - 1), 0.0, Models.COLORS.size() - 1)), 0, Models.COLORS.size() - 1)
	var chosen_hat := int(_stored_float("profile", "headgear", 0.0, 0.0, Models.HEADGEAR_COUNT - 1))
	var avatar := int(_stored_float("profile", "avatar", 0.0, 0.0, Models.AVATAR_COUNT - 1))
	ui.set_appearance(chosen_color, chosen_hat, avatar)
	ui.set_loadout(Catalog.normalize_loadout(settings.get_value("profile", "loadout", {})))
	ui.set_mobile_theme(mobile.theme)
	mobile.theme = ui.mobile_theme
	ui.refresh_bindings()
	ui.set_sensitivity(sensitivity)
	ui.set_fov(field_of_view)
	ui.set_camera_shake(camera_shake)
	if is_instance_valid(local_player):
		local_player.set_camera_shake(camera_shake)
	_apply_graphics_quality()
	ui.set_touch_settings(mobile.look, mobile.button_scale, mobile.opacity)
	if ui.mobile:
		ui.mobile.set_layout(mobile.layout)


func _apply_host_defaults() -> void:
	var selected_map := str(settings.get_value("host", "map_id", Maps.DEFAULT))
	if selected_map in ["fregat_fab", "fregat_har", "fregat", "cafeteria_gem"]:
		# Retire only the arena, not the player’s saved mode/rules.
		selected_map = Maps.DEFAULT
		settings.set_value("host", "map_id", Maps.DEFAULT)
	if not Maps.has_map(selected_map):
		ui.set_host_defaults(Maps.DEFAULT, 2, false)
		return
	var capacity := int(_stored_float("host", "capacity", 2, 2, int(Maps.CAPACITIES.get(selected_map, 2))))
	var unlimited: Variant = settings.get_value("host", "infinite_magazines", false)
	var stored := {}
	for key: String in RoomRules.FLAGS:
		stored[key] = settings.get_value("host", key, false)
	stored.bot_count = settings.get_value("host", "bot_count", 0)
	stored.bot_skill = settings.get_value("host", "bot_skill", 1)
	ui.set_host_defaults(selected_map, capacity, unlimited is bool and unlimited, RoomRules.normalize(stored))


func _store_host_defaults(selected_map: String, capacity: int, unlimited: bool, rules := {}) -> void:
	if not _valid_room(selected_map, capacity):
		return
	settings.set_value("host", "map_id", selected_map)
	settings.set_value("host", "capacity", capacity)
	settings.set_value("host", "infinite_magazines", unlimited)
	var clean := RoomRules.normalize(rules)
	for key: String in RoomRules.FLAGS + ["bot_count", "bot_skill"]:
		settings.set_value("host", key, clean[key])
	_save_settings()


func _save_appearance(color_id: int, headgear_id: int, avatar := 0) -> void:
	settings.set_value("profile", "suit_color", color_id)
	settings.set_value("profile", "headgear", headgear_id)
	settings.set_value("profile", "avatar", Models.normalize_avatar(avatar))
	_save_settings()


func _save_loadout(value: Dictionary) -> void:
	settings.set_value("profile", "loadout", Catalog.normalize_loadout(value))
	_save_settings()


func _stored_float(section: String, key: String, fallback: float, low: float, high: float) -> float:
	var stored: Variant = settings.get_value(section, key, fallback)
	if (stored is float or stored is int) and is_finite(float(stored)):
		return clampf(float(stored), low, high)
	return fallback


func _set_touch_layout(value: Dictionary) -> void:
	mobile.layout = value
	mobile.store(settings)
	_save_settings()


func _set_touch_settings(look: float, button_scale: float, opacity: float) -> void:
	mobile.set_values(look, button_scale, opacity)
	if ui.touch:
		ui.touch.configure(mobile.button_scale, mobile.opacity)
		ui._fit_hud()
	mobile.store(settings)
	_save_settings()


func _set_audio(master: float, effects: float) -> void:
	master_volume = clampf(master, 0.0, 1.0)
	effects_volume = clampf(effects, 0.0, 1.0)
	RoomSound.set_volumes(master_volume, effects_volume)
	settings.set_value("audio", "master_volume", snappedf(master_volume, 0.05))
	settings.set_value("audio", "effects_volume", snappedf(effects_volume, 0.05))
	_save_settings()


# An empty name restores the default; anything else must pass Profile.sanitize.
func _set_nickname(text: String) -> bool:
	var clean := Profile.sanitize(text)
	if clean.is_empty() and not text.strip_edges().is_empty():
		ui.show_nickname_error("Имя: 2–16 символов — буквы, цифры, пробел, точка, дефис, подчёркивание")
		return false
	nickname = clean
	if is_instance_valid(local_player):
		local_player.net_nickname = nickname
	ui.set_nickname(nickname)
	settings.set_value("profile", "nickname", nickname)
	_save_settings()
	return true


func _set_mobile_theme(_theme_id: String) -> void:
	mobile.theme = ui.mobile_theme
	mobile.store(settings)
	_save_settings()


func _set_third_person(enabled: bool) -> void:
	third_person = enabled
	if is_instance_valid(local_player):
		local_player.set_third_person(enabled)
	ui.set_third_person(enabled)
	settings.set_value("video", "third_person", enabled)
	_save_settings()


func _set_body_expanded(enabled: bool) -> void:
	body_expanded = enabled
	ui.set_body_expanded(enabled)
	settings.set_value("hud", "body_expanded", enabled)
	_save_settings()


func _set_sensitivity(value: float) -> void:
	sensitivity = value
	if is_instance_valid(local_player):
		local_player.mouse_sensitivity = value
	settings.set_value("controls", "mouse_sensitivity", value)
	_save_settings()


func _set_graphics_quality(value: int) -> void:
	graphics_quality = Graphics.normalize(value)
	_apply_graphics_quality()
	settings.set_value("video", "graphics_quality", graphics_quality)
	_save_settings()


func _apply_graphics_quality() -> void:
	ui.set_graphics_quality(graphics_quality)
	Graphics.apply(graphics_quality, get_viewport(), ui.deck.stage_viewport, get_tree(), ui.mobile != null)


func _set_fov(value: float) -> void:
	field_of_view = clampf(roundf(value), Player.MIN_FOV, Player.MAX_FOV)
	if is_instance_valid(local_player):
		local_player.set_base_fov(field_of_view)
	settings.set_value("video", "field_of_view", int(field_of_view))
	_save_settings()


func _set_camera_shake(value: float) -> void:
	if not is_finite(value):
		return
	camera_shake = snappedf(clampf(value, 0.0, 1.0), 0.01)
	if is_instance_valid(local_player):
		local_player.set_camera_shake(camera_shake)
	settings.set_value("video", "camera_shake", camera_shake)
	camera_shake_dirty = true
	settings_dirty = true
	settings_save_timer.start(SETTINGS_SAVE_DELAY)


func _save_binding(action: String, code: int) -> void:
	settings.set_value("bindings", action, code)
	_save_settings()


func _reset_bindings() -> void:
	controls.restore_defaults(settings)
	ui.refresh_bindings()
	_save_settings()


func _flush_pending_settings() -> void:
	if settings_dirty:
		_save_settings()


func _save_settings() -> void:
	settings_dirty = true
	settings_save_timer.stop()
	if SettingsStorage.write(settings, SETTINGS_PATH) == OK:
		settings_dirty = false
		camera_shake_dirty = false
	else:
		ui.show_settings_error("Не удалось сохранить настройки")
