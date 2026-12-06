extends Node

signal rooms_changed(rooms: Array)

const PORT := 7001
const PROBE := "roomlink/1?"
const RESPONSE := "roomlink/1"
const EXPIRY_MS := 3600
const MAX_NAME_LENGTH := 32

var occupied := false
var room_name := ""
var rooms: Dictionary = {}

var socket := PacketPeerUDP.new()
var host_id := ""
var probe_remaining := 0.0


func start_browser() -> Error:
	stop()
	var result := socket.bind(0, "0.0.0.0")
	if result == OK:
		socket.set_broadcast_enabled(true)
	return result


func start_host() -> Error:
	stop()
	var result := socket.bind(PORT, "0.0.0.0")
	if result != OK:
		return result
	host_id = Crypto.new().generate_random_bytes(8).hex_encode()
	room_name = _clean_name(OS.get_environment("COMPUTERNAME").replace("|", " "))
	if room_name.is_empty():
		room_name = "Комната Room Link"
	return OK


func stop() -> void:
	socket.close()
	host_id = ""
	occupied = false
	probe_remaining = 0.0
	if not rooms.is_empty():
		rooms.clear()
		rooms_changed.emit([])


func _process(delta: float) -> void:
	if not socket.is_bound():
		return

	if host_id.is_empty():
		probe_remaining -= delta
		if probe_remaining <= 0.0:
			probe_remaining = 1.0
			_send("255.255.255.255", PORT, PROBE)
			_send("127.0.0.1", PORT, PROBE)

	var changed := false
	var now := Time.get_ticks_msec()
	for packet in range(mini(socket.get_available_packet_count(), 48)):
		var data := socket.get_packet()
		if data.size() > 180:
			continue
		var text := data.get_string_from_utf8()
		var address := socket.get_packet_ip()
		var sender_port := socket.get_packet_port()
		if host_id.is_empty():
			if sender_port == PORT and _receive_room(text, address, now):
				changed = true
		elif text == PROBE:
			var seats := "2" if occupied else "1"
			_send(address, sender_port, "%s|%s|%s|%s" % [RESPONSE, host_id, seats, room_name])

	for id in rooms.keys():
		if now - int(rooms[id].seen) > EXPIRY_MS:
			rooms.erase(id)
			changed = true
	if changed:
		rooms_changed.emit(rooms.values())


func _receive_room(text: String, address: String, now: int) -> bool:
	var fields := text.split("|", true, 3)
	if fields.size() != 4 or fields[0] != RESPONSE:
		return false
	var id := fields[1]
	if id.length() != 16 or not id.is_valid_hex_number() or fields[2] not in ["1", "2"]:
		return false
	var name := _clean_name(fields[3])
	if name.is_empty():
		return false
	var seats := int(fields[2])

	if rooms.has(id):
		var room: Dictionary = rooms[id]
		var next_address: String = room.address
		# Prefer loopback when both interfaces report the same local host.
		if address == "127.0.0.1" or now - int(room.address_seen) > EXPIRY_MS:
			next_address = address
		if next_address == address:
			room.address_seen = now
		room.seen = now
		if room.address == next_address and room.name == name and room.seats == seats:
			return false
		room.address = next_address
		room.name = name
		room.seats = seats
		return true

	if rooms.size() >= 64:
		return false
	rooms[id] = {"id": id, "address": address, "name": name, "seats": seats,
		"seen": now, "address_seen": now}
	return true


func _clean_name(value: String) -> String:
	return value.strip_escapes().strip_edges().left(MAX_NAME_LENGTH)


func _send(address: String, port: int, text: String) -> void:
	if socket.set_dest_address(address, port) == OK:
		socket.put_packet(text.to_utf8_buffer())
