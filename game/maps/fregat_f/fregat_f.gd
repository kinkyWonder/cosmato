extends Node3D
## Imported frigate: geometry and fixed props are authored in the scene.

const SPAWN_ORDER := ["Spawn_East_Lower", "Spawn_West_Lower", "Spawn_North_Lower",
	"Spawn_South_Lower", "Spawn_East_Upper", "Spawn_West_Upper",
	"Spawn_North_Upper", "Spawn_South_Upper"]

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
	generate_cover()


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
