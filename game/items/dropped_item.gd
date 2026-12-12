extends RigidBody3D

const Catalog := preload("res://game/items/item_catalog.gd")
const Focus := preload("res://game/items/item_focus.gdshader")
const RoomSound := preload("res://game/audio/room_sound.gd")

const PICKUP_LAYER := 16
const PICKUP_MARGIN := Vector3(0.25, 0.18, 0.22)

@export var net_transform := Transform3D.IDENTITY

var item_id := 0
var kind := Catalog.Kind.NONE
var optic := -1
var start_motion := Vector3.ZERO
var glow: ShaderMaterial
var model: Node3D
var last_height := 0.0
var fall_speed := 0.0


func _ready() -> void:
	freeze = not is_multiplayer_authority()
	if freeze:
		transform = net_transform
	else:
		linear_velocity = start_motion
		angular_velocity = Vector3(2.6, -1.7, 1.15)
	$Mesh.hide()
	model = Catalog.build(kind, optic)
	match kind:
		Catalog.Kind.RIFLE:
			model.position.z = 0.225
		Catalog.Kind.AUTOMATIC, Catalog.Kind.HELIX:
			model.position.z = 0.17
		Catalog.Kind.COMPACT:
			model.position.z = 0.122
		Catalog.Kind.PISTOL, Catalog.Kind.WISP:
			model.position.z = 0.101
	add_child(model)
	# A dedicated server has no visual pickup highlight. In Godot 4.7.2
	# the dummy renderer also cannot release an overlay on a shader mesh.
	if DisplayServer.get_name() != "headless":
		glow = ShaderMaterial.new()
		glow.shader = Focus
		for child in model.find_children("*", "MeshInstance3D", true, false):
			child.material_overlay = glow
	last_height = global_position.y
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.15, 0.16, 0.254) if kind != Catalog.Kind.NONE else Vector3.ONE * 0.17
	match kind:
		Catalog.Kind.RIFLE:
			shape.size.z = 1.14
		Catalog.Kind.AUTOMATIC, Catalog.Kind.HELIX:
			shape.size.z = 0.59
		Catalog.Kind.COMPACT:
			shape.size.z = 0.425
	$Collision.shape = shape
	# A wider target for aiming, not a larger solid body. Drop motion and
	# contact with floors, bullets and other objects keep their old shape.
	var target := Area3D.new()
	target.collision_layer = PICKUP_LAYER
	target.collision_mask = 0
	target.monitoring = false
	target.monitorable = false
	add_child(target)
	var hitbox := CollisionShape3D.new()
	var pickup_shape := BoxShape3D.new()
	pickup_shape.size = shape.size + PICKUP_MARGIN
	hitbox.shape = pickup_shape
	target.add_child(hitbox)


func _physics_process(delta: float) -> void:
	if not freeze:
		net_transform = transform
		_track_fall(delta)


func _process(delta: float) -> void:
	if freeze:
		transform = transform.interpolate_with(net_transform, 1.0 - exp(-22.0 * delta))
		_track_fall(delta)


# Every peer hears the item land from its own view of the motion.
func _track_fall(delta: float) -> void:
	if delta > 0.0:
		var speed := (last_height - global_position.y) / delta
		if speed > 0.3:
			fall_speed = speed
		else:
			if fall_speed > 1.3:
				RoomSound.play("item_drop", global_position, linear_to_db(clampf(fall_speed / 4.0, 0.4, 1.2)))
			fall_speed = 0.0
		last_height = global_position.y
