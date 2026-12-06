extends RigidBody3D

const Catalog := preload("res://game/items/item_catalog.gd")
const Focus := preload("res://game/items/item_focus.gdshader")

@export var net_transform := Transform3D.IDENTITY

var item_id := 0
var kind := Catalog.Kind.NONE
var start_motion := Vector3.ZERO
var glow: ShaderMaterial
var model: Node3D


func _ready() -> void:
	freeze = not is_multiplayer_authority()
	if freeze:
		transform = net_transform
	else:
		linear_velocity = start_motion
		angular_velocity = Vector3(2.6, -1.7, 1.15)
	$Mesh.hide()
	model = Catalog.build(kind)
	if kind == Catalog.Kind.PISTOL:
		model.position.z = 0.101
	add_child(model)
	glow = ShaderMaterial.new()
	glow.shader = Focus
	for child in model.find_children("*", "MeshInstance3D", true, false):
		child.material_overlay = glow
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.15, 0.16, 0.254) if kind != Catalog.Kind.NONE else Vector3.ONE * 0.17
	$Collision.shape = shape


func _physics_process(_delta: float) -> void:
	if not freeze:
		net_transform = transform


func _process(delta: float) -> void:
	if freeze:
		transform = transform.interpolate_with(net_transform, 1.0 - exp(-22.0 * delta))
