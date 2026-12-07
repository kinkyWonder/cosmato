extends SceneTree
# Renders preview shots of the Cafeteria map (needs a display, e.g. xvfb-run).
# godot --path . --rendering-driver opengl3 --resolution 1280x720 --script res://tools/maps/shot_cafeteria.gd -- <out_dir>

const MAP := "res://game/maps/cafeteria/cafeteria.tscn"
const SHOTS := {
	"main": [Vector3(-23.0, 4.2, 17.0), Vector3(6.0, 2.4, -8.0)],
	"bar": [Vector3(12.0, 2.2, 7.0), Vector3(28.0, 2.2, -2.0)],
	"gate": [Vector3(-12.0, 1.8, 9.0), Vector3(-30.0, 2.4, -1.0)],
	"floor": [Vector3(-4.0, 1.7, 20.0), Vector3(8.0, 1.6, -6.0)],
	"centre": [Vector3(10.0, 1.7, 10.0), Vector3(-6.0, 1.5, -6.0)],
	"dome": [Vector3(0.0, 1.7, 12.0), Vector3(14.0, 16.0, -20.0)],
	"iso": [Vector3(55.0, 60.0, 55.0), Vector3(0.0, 0.0, 0.0)],
	"top": [Vector3(0.0, 90.0, 0.1), Vector3(0.0, 0.0, 0.0)],
}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0] if args.size() > 0 else "/tmp"
	var only := args[1] if args.size() > 1 else ""
	var map: Node3D = (load(MAP) as PackedScene).instantiate()
	root.add_child(map)
	var cam := Camera3D.new()
	cam.fov = 70.0
	cam.far = 2000.0
	root.add_child(cam)
	cam.make_current()
	for name: String in SHOTS:
		if only != "" and name != only:
			continue
		var pose: Array = SHOTS[name]
		cam.position = pose[0]
		cam.look_at(pose[1], Vector3.UP)
		if name == "iso":
			map.get_node("Visuals").visible = true
		for i in range(6):
			await process_frame
		var img := root.get_texture().get_image()
		img.save_png("%s/%s.png" % [out, name])
		print("shot ", name)
	quit()
