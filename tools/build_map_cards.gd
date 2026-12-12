extends SceneTree
## Capture the real authored arenas. Run with a graphics driver, e.g.
## godot --path . --resolution 920x360 --script res://tools/build_map_cards.gd

const Maps := preload("res://game/maps/map_catalog.gd")
const VIEWS := {
	"parcel": [Vector3(-12.2, 2.45, -8.45), Vector3(1, 2.87, 0)],
	"lagoon": [Vector3(10, 4.5, 2), Vector3(0, 3.92, 0)],
	"rift": [Vector3(-8.75, 4.5, 7.9), Vector3(0, 3.25, 0)],
	"zenith": [Vector3(-11, 4.4, 7.7), Vector3(1.0, 2.81, -2.0)],
	"cafeteria_har": [Vector3(-10.2, 3.1, -8.1), Vector3(1, 3.0, 0.0)]
}


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("A real rendering driver is required for cards.")
		quit(1)
		return
	root.msaa_3d = Viewport.MSAA_4X
	var path := ProjectSettings.globalize_path("res://assets/outposts")
	DirAccess.make_dir_recursive_absolute(path)
	for id: String in VIEWS:
		var arena := Maps.instantiate(id)
		root.add_child(arena)
		var view := Camera3D.new()
		view.fov = 62.0
		arena.add_child(view)
		view.make_current()
		view.global_position = VIEWS[id][0]
		view.look_at(VIEWS[id][1])
		if id in ["parcel", "lagoon"]:
			arena.set_process(false)
			arena._process(5.5 if id == "parcel" else 4.2)
		for j in range(4):
			await process_frame
		await RenderingServer.frame_post_draw
		var frame := root.get_texture().get_image()
		if frame.save_jpg(path.path_join(id + ".jpg"), 0.91) != OK:
			quit(2)
			return
		arena.queue_free()
		await process_frame
	quit()
