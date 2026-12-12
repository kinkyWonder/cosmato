extends Node3D
## Deterministic breakable geometry shared by all procedural maps.
const Stage := preload("res://game/maps/drift/stage_builder.gd")
const BlastProps := preload("res://game/maps/blast_props.gd")
const F := Stage.Finish

var breakables := BlastProps.new()
var cover_layout := PackedVector3Array()
var cover_states := PackedByteArray()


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
