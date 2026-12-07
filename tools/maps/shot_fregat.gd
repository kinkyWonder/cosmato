extends SceneTree
# Renders preview shots of the Fregat map (needs a display, e.g. xvfb-run).
# godot --path . --rendering-driver opengl3 --resolution 1280x720 --script res://tools/maps/shot_fregat.gd -- <out_dir>

const MAP := "res://game/maps/fregat/fregat.tscn"
const SHOTS := {
	"hall": [Vector3(-0.5, 1.6, 7.3), Vector3(0.0, 2.2, -6.0)],
	"balcony": [Vector3(-6.7, 4.85, 6.7), Vector3(2.0, 1.2, -3.0)],
	"wing": [Vector3(6.5, 1.6, 2.6), Vector3(18.0, 1.4, -1.0)],
	"deck": [Vector3(13.0, 4.8, 3.2), Vector3(5.0, 3.6, -6.0)],
	"stair": [Vector3(3.5, 1.6, -3.5), Vector3(10.0, 2.4, 0.5)],
	"earth": [Vector3(-2.0, 4.9, 2.0), Vector3(8.0, 3.0, -8.0)],
	"sun": [Vector3(4.0, 4.9, 4.0), Vector3(-4.0, 7.5, -8.0)],
	"west": [Vector3(5.0, 4.9, 2.5), Vector3(-30.0, 12.0, -22.0)],
	"space": [Vector3(0.0, 14.0, 0.0), Vector3(250.0, -230.0, -240.0)],
	"space_sun": [Vector3(0.0, 14.0, 0.0), Vector3(-0.62, 14.30, -0.50)],
	"iso": [Vector3(34.0, 40.0, 34.0), Vector3(0.0, 0.0, 0.0)],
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
