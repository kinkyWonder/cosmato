extends Node3D
## Imported frigate: geometry and fixed props are authored in the scene.

const SPAWN_ORDER := ["Spawn_East_Lower", "Spawn_West_Lower", "Spawn_North_Lower",
	"Spawn_South_Lower", "Spawn_East_Upper", "Spawn_West_Upper",
	"Spawn_North_Upper", "Spawn_South_Upper"]

const Stage := preload("res://game/maps/drift/stage_builder.gd")
const BlastProps := preload("res://game/maps/blast_props.gd")
var breakables := BlastProps.new()

var cover_layout := PackedVector3Array()
var cover_states := PackedByteArray()


func _ready() -> void:
	# Baked geometry includes solid glass. Only the sun casts dynamic shadows:
	# six shadow-casting lights on an orbit map were needlessly heavy on phones.
	$SunLight.add_to_group(&"cosmato_quality_shadow")
	for light in find_children("*", "SpotLight3D", true, false):
		light.shadow_enabled = false

	_install_wayfinding()
	add_child(breakables)
	# Only independent crates. Never erase the lower half of a stack or
	# remove any permanent storage container.
	for prop: Node3D in $Props.get_children():
		if not prop is StaticBody3D or not String(prop.name).begins_with("CrateB_"):
			continue
		var supports_another := false
		for other: Node3D in $Props.get_children():
			var off := other.position - prop.position
			if off.y > 0.20 and off.y < 1.30 and Vector2(off.x, off.z).length() < 0.84:
				supports_another = true
				break
		if not supports_another:
			breakables.add_authored(prop as StaticBody3D, prop.get_node_or_null("Box_00") as CollisionShape3D)
	_batch_stationary_props()
	generate_cover()


func _batch_stationary_props() -> void:
	# Never merge the independent breakables. Static crates retain their own
	# physics nodes; only their opaque, matching surfaces share a draw.
	var batches := {}
	for prop: Node3D in $Props.get_children():
		if prop in breakables.props:
			continue
		for source: MeshInstance3D in prop.find_children("*", "MeshInstance3D", true, false):
			if not source.mesh or source.material_override or source.material_overlay:
				continue
			if not batches.has(source.mesh):
				batches[source.mesh] = []
			batches[source.mesh].append(source)
	var index := 0
	for mesh: Mesh in batches:
		var copies: Array = batches[mesh]
		if copies.size() < 3:
			continue
		var shared := MultiMesh.new()
		shared.transform_format = MultiMesh.TRANSFORM_3D
		shared.mesh = mesh
		shared.instance_count = copies.size()
		var to_root := global_transform.affine_inverse()
		for slot in range(copies.size()):
			var source: MeshInstance3D = copies[slot]
			shared.set_instance_transform(slot, to_root * source.global_transform)
			source.hide()
		var visual := MultiMeshInstance3D.new()
		visual.multimesh = shared
		visual.name = "StaticCargo%d" % index
		index += 1
		add_child(visual)
	for source: MeshInstance3D in $Space.find_children("*", "MeshInstance3D", true, false):
		# The orbital backdrop is outside the playable hull.
		source.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func spawn_transform(slot: int) -> Transform3D:
	var marker: Marker3D = $SpawnPoints.get_node(SPAWN_ORDER[posmod(slot, SPAWN_ORDER.size())])
	var at := marker.position
	at.y += 0.035
	return Transform3D(Basis.looking_at(Vector3(-at.x, 0.0, -at.z)), at)


func generate_cover() -> void:
	cover_layout = breakables.layout
	cover_states = breakables.states


func set_cover(_layout: PackedVector3Array, snapshot := PackedByteArray()) -> void:
	breakables.load_states(snapshot)
	cover_states = breakables.states


func active_cover_layout() -> PackedVector3Array:
	return breakables.active_layout()


func cover_blast_changes(space: PhysicsDirectSpaceState3D, origin: Vector3) -> Array[Vector2i]:
	return breakables.blast_changes(space, origin)


func apply_cover_change(id: int, state: int) -> void:
	breakables.apply_change(id, state)
	cover_states = breakables.states


# Each wing is recognizable by both a letter and a colour. The lower deck
# has an extra short offset console on every wing, leaving the ramps open.
func _install_wayfinding() -> void:
	var s := Stage.new(self, "fregat")
	var swatches := [Color("#55f5ea"), Color("#f8af51"), Color("#83aaff"), Color("#f684b3")]
	for wing in range(4):
		var accent: Color = swatches[wing]
		s.stamp = Transform3D(Basis(Vector3.UP, wing * PI * 0.5), Vector3.ZERO)
		var heading := Label3D.new()
		heading.name = "Deck%d" % wing
		heading.text = ["A  01", "B  02", "C  03", "D  04"][wing]
		heading.font_size = 100
		heading.outline_size = 9
		heading.outline_modulate = Color("#132437")
		heading.modulate = accent
		heading.pixel_size = 0.012
		heading.transform = s.stamp * Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(17.81, 5.57, 0))
		heading.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(heading)
		s.block(Vector3(17.89, 5.57, 0), Vector3(0.1, 1.65, 4.25), Color("#203442"), false, Stage.Finish.TILE)
		s.block(Vector3(17.82, 4.78, 0), Vector3(0.1, 0.062, 4.26), accent, false, Stage.Finish.LIGHT)
		s.block(Vector3(14.03, 0.57, -3.64), Vector3(1.02, 1.14, 2.26), Color("#385263"), true, Stage.Finish.TILE)
		s.block(Vector3(14.03, 1.0, -3.64), Vector3(1.055, 0.072, 2.295), accent, false, Stage.Finish.LIGHT)
		for hand in [-1, 1]:
			s.block(Vector3(12.54, 2.48, hand * 2.0), Vector3(0.145, 0.41, 0.86), accent, false, Stage.Finish.LIGHT)
			s.block(Vector3(10.03, 4.31, hand * 1.72), Vector3(4.89, 0.047, 0.168), accent, false, Stage.Finish.LIGHT)
			s.block(Vector3(5.0, 0.018, hand * 1.34), Vector3(3.77, 0.022, 0.071), accent, false, Stage.Finish.LIGHT)
			s.block(Vector3(15.17, 0.018, hand * 1.34), Vector3(4.56, 0.022, 0.071), accent, false, Stage.Finish.LIGHT)
			for j in range(3):
				s.block(Vector3(4.34 + j * 0.56, 0.015, hand * 0.25), Vector3(0.08, 0.018, 0.62),
					accent, false, Stage.Finish.LIGHT, hand * -0.5)
		s.block(Vector3(0, 7.07, 0), Vector3(0.084, 0.21, 4.02), accent, false, Stage.Finish.LIGHT)
	s.stamp = Transform3D.IDENTITY
	s.ring(Vector3(0, 7.0, 0), 2.35, 0.35, 0.49, Color("#242d44"), Stage.Finish.PAINT, 24)
	s.ring(Vector3(0, 6.71, 0), 2.30, 0.12, 0.09, Color("#7fffe5"), Stage.Finish.LIGHT, 24)
	s.ring(Vector3(0, 0.011, 0), 2.12, 0.049, 0.011, Color("#abd3d9"), Stage.Finish.LIGHT, 24)
	s.flush()
