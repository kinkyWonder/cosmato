extends Node

signal message_received(line: String)
signal history_received(lines: PackedStringArray)

const MESSAGE_LIMIT := 240

@onready var players: Node3D = $"../Players"

var history := PackedStringArray()


func send(text: String) -> void:
	text = text.strip_escapes().strip_edges().left(MESSAGE_LIMIT)
	if text.is_empty() or not multiplayer.has_multiplayer_peer():
		return
	if multiplayer.is_server():
		_accept_message(1, text)
	else:
		submit_message.rpc_id(1, text)


func send_history(peer_id: int) -> void:
	receive_history.rpc_id(peer_id, history)


func clear() -> void:
	history.clear()
	history_received.emit(history)


@rpc("any_peer", "call_remote", "reliable")
func submit_message(text: String) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if multiplayer.is_server() and sender > 1 and players.has_node(str(sender)):
		_accept_message(sender, text.strip_escapes().strip_edges().left(MESSAGE_LIMIT))


func _accept_message(sender: int, text: String) -> void:
	if text.is_empty():
		return
	var pilot := players.get_node_or_null(str(sender))
	var author: String = pilot.display_name() if pilot and pilot.has_method("display_name") else ("Хост" if sender == 1 else "Гость")
	var line := "%s: %s" % [author, text]
	receive_message(line)
	for peer_id in multiplayer.get_peers():
		if players.has_node(str(peer_id)):
			receive_message.rpc_id(peer_id, line)


@rpc("authority", "call_remote", "reliable")
func receive_message(line: String) -> void:
	history.append(line)
	message_received.emit(line)


@rpc("authority", "call_remote", "reliable")
func receive_history(lines: PackedStringArray) -> void:
	history = lines
	history_received.emit(history)
