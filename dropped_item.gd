extends RigidBody3D

@export var net_transform := Transform3D.IDENTITY

var item_id := 0


func _ready() -> void:
	freeze = not is_multiplayer_authority()
	if freeze:
		transform = net_transform


func _physics_process(_delta: float) -> void:
	if not freeze:
		net_transform = transform


func _process(delta: float) -> void:
	if freeze:
		transform = transform.interpolate_with(net_transform, 1.0 - exp(-22.0 * delta))
