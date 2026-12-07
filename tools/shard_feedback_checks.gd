extends SceneTree
# Checks Cosmato's bounded, cosmetic wall cues against the arcade cover state.
# godot --headless --path . --script res://tools/shard_feedback_checks.gd

const Wave := preload("res://game/arena/blast_wave.gd")
const Room := preload("res://game/arena/room.gd")
const Models := preload("res://game/player/models.gd")
const Pose := preload("res://game/player/pilot_pose.gd")
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func expect(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		printerr("CHECK FAILED: ", label)


func run() -> void:
	var room := Room.new()
	var camera := Camera3D.new()
	camera.name = "MenuCamera"
	room.add_child(camera)
	root.add_child(room)
	var layout := PackedVector3Array([Vector3(0, 1.2, 0), Vector3(3.0, 2.4, 0.30)])
	room.set_cover(layout)
	var model := Models.build(0)
	model.position = Vector3(0, 0.035, 1.75)
	root.add_child(model)
	var pose := Pose.new(model, 0.0)
	var source := Vector3(0, 0.42, -1.7)
	for frame in range(3):
		await physics_frame
	var space := root.world_3d.direct_space_state
	var protected := pose.frame()
	var rng := RandomNumberGenerator.new()
	var expected: Array[Vector3] = []
	for seed_value in range(48):
		rng.seed = seed_value
		expect(Wave.fragment_contacts(space, source, 2, protected, 0, rng, expected).is_empty(),
			"standing behind intact cover shields all sampled game traces")
	expect(expected.size() > 0 and expected.size() <= Wave.FRAGMENT_WALL_CUES, "wall feedback is visible and capped")
	for point in expected:
		expect(absf(point.z + 0.15) <= 0.005, "no cosmetic impact beyond the near face")
	var repeated: Array[Vector3] = []
	for seed_value in range(48):
		rng.seed = seed_value
		Wave.fragment_contacts(space, source, 2, protected, 0, rng, repeated)
	expect(repeated == expected, "identical state and seed repeat wall feedback")
	room.apply_cover_change(0, Room.CoverState.CRACKED)
	for frame in range(2):
		await physics_frame
	var cracked: Array[Vector3] = []
	for seed_value in range(48):
		rng.seed = seed_value
		expect(Wave.fragment_contacts(space, source, 2, protected, 0, rng, cracked).is_empty(),
			"cracked cover stays protective")
	expect(cracked == expected, "crack does not change ray contact before the breach")
	# Resolve the pending state first: this burst must still see intact geometry.
	expect(room.cover_blast_changes(space, source) == [Vector2i(0, Room.CoverState.BREACHED)], "breach is pending")
	var pending: Array[Vector3] = []
	for seed_value in range(48):
		rng.seed = seed_value
		Wave.fragment_contacts(space, source, 2, protected, 0, rng, pending)
	expect(pending == expected, "the bursting event does not see its own breach")
	room.apply_cover_change(0, Room.CoverState.BREACHED)
	for frame in range(2):
		await physics_frame
	var unshielded := 0
	var breached: Array[Vector3] = []
	for seed_value in range(48):
		rng.seed = seed_value
		unshielded += Wave.fragment_contacts(space, source, 2, protected, 0, rng, breached).size()
	expect(breached.is_empty() and unshielded > 0, "breach has no phantom sparks and opens the game line")
	if failures == 0:
		print("COSMATO_SHARD_FEEDBACK_CHECKS_OK")
	quit(1 if failures else 0)
