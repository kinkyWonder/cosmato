extends Node

signal rooms_changed(rooms: Array)
signal scan_state_changed(state: int)

enum ScanState { SEARCHING, READY, FAILED }

const Maps := preload("res://game/maps/map_catalog.gd")
const Interfaces := preload("res://game/network/lan_interfaces.gd")
const AndroidWifi := preload("res://game/mobile/android_wifi.gd")
const PORT := 7001
const PROBE := "roomlink/2?"
const RESPONSE := "roomlink/2"
# Bump only when the RPC/spawn schema or other wire data becomes incompatible.
const GAMEPLAY_PROTOCOL := "21"
const PROTOCOL_SEPARATOR := "+net."
const EXPIRY_MS := 3600
const SCAN_SECONDS := 1.0
const FALLBACK_BROADCAST := "255.255.255.255"

var player_count := 1
var max_players := 2
var map_id := Maps.DEFAULT
var team_mode := false
var relay_mode := false
var duel_mode := false
var room_name := ""
var rooms: Dictionary = {}

var listener := PacketPeerUDP.new()
var probes: Dictionary[String, PacketPeerUDP] = {}
var host_id := ""
var browsing := false
var probe_remaining := 0.0
var scan_remaining := 0.0
var scan_state := ScanState.SEARCHING
var local_addresses := PackedStringArray()
var mask_thread := Thread.new()
var mask_addresses := PackedStringArray()
var subnet_masks: Dictionary = {}
var suspended := false


static func game_version() -> String:
	return str(ProjectSettings.get_setting("application/config/version"))


static func wire_version() -> String:
	return game_version() + PROTOCOL_SEPARATOR + GAMEPLAY_PROTOCOL


static func release_label(version: String) -> String:
	return version.get_slice(PROTOCOL_SEPARATOR, 0)


static func is_compatible(version: String) -> bool:
	var fields := version.split(PROTOCOL_SEPARATOR)
	return fields.size() == 2 and not fields[0].is_empty() and fields[1] == GAMEPLAY_PROTOCOL


func start_browser() -> void:
	stop()
	browsing = true
	AndroidWifi.hold_multicast(true)
	refresh_now()


func refresh_now() -> void:
	if not browsing or suspended:
		return
	_refresh_interfaces()
	probe_remaining = SCAN_SECONDS
	if probes.is_empty():
		scan_remaining = 0.0
		_set_scan_state(ScanState.FAILED)
		return
	scan_remaining = SCAN_SECONDS
	_set_scan_state(ScanState.SEARCHING)
	_send_probes()


func _set_scan_state(value: int) -> void:
	scan_state = value
	scan_state_changed.emit(value)


func start_host(capacity := 2, selected_map := Maps.DEFAULT, teams := false, relay := false, duel := false) -> Error:
	stop()
	var result := listener.bind(PORT, "0.0.0.0")
	if result != OK:
		return result
	AndroidWifi.hold_multicast(true)
	host_id = Crypto.new().generate_random_bytes(8).hex_encode()
	room_name = _room_name(host_id)
	max_players = capacity
	map_id = selected_map
	team_mode = teams
	duel_mode = duel and not teams and capacity == 2
	relay_mode = (relay or duel_mode) and not teams
	return OK


func stop() -> void:
	listener.close()
	for socket: PacketPeerUDP in probes.values():
		socket.close()
	probes.clear()
	local_addresses.clear()
	host_id = ""
	player_count = 1
	max_players = 2
	map_id = Maps.DEFAULT
	team_mode = false
	relay_mode = false
	duel_mode = false
	browsing = false
	probe_remaining = 0.0
	scan_remaining = 0.0
	AndroidWifi.hold_multicast(false)
	if not rooms.is_empty():
		rooms.clear()
		rooms_changed.emit([])


# While the app is in the background the lock is released; on return the
# lock comes back and sockets are rebuilt for the current network.
func suspend(value: bool) -> void:
	if suspended == value:
		return
	suspended = value
	var active := browsing or not host_id.is_empty()
	if not active:
		return
	AndroidWifi.hold_multicast(not value)
	if not value and browsing:
		for socket: PacketPeerUDP in probes.values():
			socket.close()
		probes.clear()
		local_addresses.clear()
		probe_remaining = 0.0


func _exit_tree() -> void:
	if mask_thread.is_started():
		mask_thread.wait_to_finish()


func _process(delta: float) -> void:
	if not host_id.is_empty():
		_answer_probes()
	if not browsing or suspended:
		return
	probe_remaining -= delta
	if probe_remaining <= 0.0:
		probe_remaining = SCAN_SECONDS
		_refresh_interfaces()
		if probes.is_empty():
			if scan_state != ScanState.FAILED:
				scan_remaining = 0.0
				_set_scan_state(ScanState.FAILED)
		else:
			if scan_state == ScanState.FAILED:
				scan_remaining = SCAN_SECONDS
				_set_scan_state(ScanState.SEARCHING)
			_send_probes()

	var changed := false
	var now := Time.get_ticks_msec()
	for socket: PacketPeerUDP in probes.values():
		for packet in range(mini(socket.get_available_packet_count(), 32)):
			var data := socket.get_packet()
			if data.size() <= 120 and socket.get_packet_port() == PORT:
				if _receive_room(data.get_string_from_ascii(), socket.get_packet_ip(), now):
					changed = true
	for id in rooms.keys():
		if now - int(rooms[id].seen) > EXPIRY_MS:
			rooms.erase(id)
			changed = true
	if changed:
		rooms_changed.emit(rooms.values())
	if scan_remaining > 0.0:
		scan_remaining = maxf(0.0, scan_remaining - delta)
		if scan_remaining == 0.0:
			_set_scan_state(ScanState.READY)


func _refresh_interfaces() -> void:
	var addresses := Interfaces.ipv4_addresses()
	if addresses != local_addresses:
		for address in probes.keys():
			if not addresses.has(address):
				probes[address].close()
				probes.erase(address)
		local_addresses = addresses
	for address in addresses:
		if probes.has(address):
			continue
		var socket := PacketPeerUDP.new()
		if socket.bind(0, address) == OK:
			socket.set_broadcast_enabled(true)
			probes[address] = socket

	if mask_thread.is_started() and not mask_thread.is_alive():
		subnet_masks = mask_thread.wait_to_finish()
	if OS.has_feature("windows") and not mask_thread.is_started() and mask_addresses != addresses:
		if mask_thread.start(Interfaces.windows_masks) == OK:
			mask_addresses = addresses


func _send_probes() -> void:
	var message := PROBE.to_ascii_buffer()
	for address in probes:
		var socket: PacketPeerUDP = probes[address]
		if address == "127.0.0.1":
			_send(socket, address, PORT, message)
			continue
		_send(socket, FALLBACK_BROADCAST, PORT, message)
		var broadcast := Interfaces.subnet_broadcast(address, subnet_masks.get(address, Interfaces.assumed_mask(address)))
		if not broadcast.is_empty() and broadcast != FALLBACK_BROADCAST:
			_send(socket, broadcast, PORT, message)


func _answer_probes() -> void:
	var response := "%s|%s|%d|%s|%d|%s|%d" % [RESPONSE, host_id, player_count, wire_version(), max_players, map_id, 3 if duel_mode else (2 if relay_mode else int(team_mode))]
	var data := response.to_ascii_buffer()
	for packet in range(mini(listener.get_available_packet_count(), 64)):
		var query := listener.get_packet()
		if query.size() == PROBE.length() and query.get_string_from_ascii() == PROBE:
			_send(listener, listener.get_packet_ip(), listener.get_packet_port(), data)


func _receive_room(text: String, address: String, now: int) -> bool:
	# Keep legacy discovery rows visible as incompatible. Join uses the host's
	# authoritative room RPC, never the broadcast's map/capacity.
	var fields := text.split("|", true, 7)
	if fields.size() not in [4, 6, 7] or fields[0] != RESPONSE:
		return false
	var id := fields[1]
	if id.length() != 16 or not id.is_valid_hex_number() or not fields[2].is_valid_int():
		return false
	var version := fields[3]
	var version_number := version.get_slice("-", 0)
	if version.length() > 32 or not version_number.replace(".", "").is_valid_int():
		return false
	var seats := int(fields[2])
	var capacity := 2
	var selected_map := Maps.DEFAULT
	if fields.size() >= 6:
		if not fields[4].is_valid_int() or not Maps.has_map(fields[5]):
			return false
		selected_map = fields[5]
		capacity = int(fields[4])
	if seats < 1 or capacity < 2 or seats > capacity or capacity > int(Maps.CAPACITIES.get(selected_map, 0)):
		return false
	var team_room := false
	var relay_room := false
	var duel_room := false
	if fields.size() == 7:
		if fields[6] not in ["0", "1", "2", "3"]:
			return false
		team_room = fields[6] == "1"
		duel_room = fields[6] == "3"
		relay_room = fields[6] == "2" or duel_room
		if (duel_room and capacity != 2) or (team_room and capacity != 4):
			return false

	if rooms.has(id):
		var room: Dictionary = rooms[id]
		var next_address: String = room.address
		# Prefer loopback when both interfaces report the same local host.
		if address == "127.0.0.1" or now - int(room.address_seen) > EXPIRY_MS:
			next_address = address
		if next_address == address:
			room.address_seen = now
		room.seen = now
		if room.address == next_address and room.version == version and room.seats == seats \
			and room.max_players == capacity and room.map_id == selected_map and room.team_mode == team_room and room.relay_mode == relay_room and room.duel_mode == duel_room:
			return false
		room.address = next_address
		room.version = version
		room.seats = seats
		room.max_players = capacity
		room.map_id = selected_map
		room.team_mode = team_room
		room.relay_mode = relay_room
		room.duel_mode = duel_room
		return true

	if rooms.size() >= 64:
		return false
	rooms[id] = {"id": id, "address": address, "name": _room_name(id), "version": version,
		"seats": seats, "max_players": capacity, "map_id": selected_map, "team_mode": team_room, "relay_mode": relay_room, "duel_mode": duel_room, "seen": now, "address_seen": now}
	return true


func _room_name(id: String) -> String:
	return "Комната %s" % id.right(4).to_upper()


func _send(socket: PacketPeerUDP, address: String, port: int, data: PackedByteArray) -> void:
	if socket.set_dest_address(address, port) == OK:
		socket.put_packet(data)
