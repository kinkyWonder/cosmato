extends Node

const PlayerScene := preload("res://player.tscn")
const Room := preload("res://room.gd")

@onready var players: Node3D = $Players
@onready var ui = $Interface

var local_player
var paused := false


func _ready() -> void:
	ui.host_requested.connect(_start_local)
	ui.resume_requested.connect(_set_paused.bind(false))
	ui.exit_requested.connect(_exit_room)


func _unhandled_input(event: InputEvent) -> void:
	if local_player and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_set_paused(not paused)


func _start_local(model_id: int) -> void:
	var player := PlayerScene.instantiate()
	player.model_id = model_id
	player.position = Room.SPAWNS[0]
	player.rotation.y = Room.SPAWN_YAWS[0]
	players.add_child(player)
	local_player = player
	ui.enter_game("Комната")
	_set_paused(false)


func _exit_room() -> void:
	players.remove_child(local_player)
	local_player.queue_free()
	local_player = null
	$Room/MenuCamera.make_current()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	ui.show_menu()


func _set_paused(value: bool) -> void:
	paused = value
	local_player.input_enabled = not value
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if value else Input.MOUSE_MODE_CAPTURED
	ui.show_pause(value)
