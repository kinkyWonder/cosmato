extends "res://game/session/main.gd"

# Use deterministic fixtures for cover and player positions in the loopback
# diagnostics. Production uses MapCatalog scenes; server-room checks do too.
func _instantiate_match_room(_selected_map: String) -> Node3D:
	return default_room
