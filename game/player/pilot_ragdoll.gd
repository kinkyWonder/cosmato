extends Node3D

const Limbs := preload("res://game/player/pilot_limbs.gd")
const Models := preload("res://game/player/models.gd")
const MASS := [12.0, 20.0, 4.5, 2.4, 1.65, 0.6, 2.4, 1.65, 0.6, 6.5, 3.6, 1.0, 6.5, 3.6, 1.0]
const PADDING := [
	Vector3(0, 0.02, 0), Vector3(0, 0.285, 0), Vector3(0, 0.153, 0),
	Vector3(0, -0.105, 0), Vector3(0, -0.085, -0.005), Vector3.ZERO,
	Vector3(0, -0.105, 0), Vector3(0, -0.085, -0.005), Vector3.ZERO,
	Vector3(0, -0.155, 0), Vector3(0, -0.14, 0), Vector3(0, -0.050, -0.048),
	Vector3(0, -0.155, 0), Vector3(0, -0.14, 0), Vector3(0, -0.050, -0.048),
]
const RADII := [0.125, 0.167, 0.181, 0.073, 0.063, 0.069, 0.073, 0.063, 0.069,
	0.091, 0.082, 0.08, 0.091, 0.082, 0.08]
const LENGTHS := [0.40, 0.55, 0.37, 0.236, 0.205, 0.14, 0.236, 0.205, 0.14,
	0.34, 0.31, 0.18, 0.34, 0.31, 0.18]
const FOOT_SIZE := Vector3(0.18, 0.137, 0.245)

var bodies: Array[RigidBody3D] = []
var joints: Array[Joint3D] = []
var rest: Array[Transform3D]
var mask := 0
var still := 0.0
var mass_ready_at := 0
var queued_impacts: Array[Dictionary] = []


func build(frame: Array[Transform3D], base_rest: Array[Transform3D], initial_mask: int, motion: Vector3) -> void:
	mask = initial_mask
	rest = base_rest
	mass_ready_at = Engine.get_physics_frames() + 2
	bodies.resize(Limbs.PART_COUNT)
	joints.resize(Limbs.PART_COUNT)
	var surface := PhysicsMaterial.new()
	surface.friction = 0.71
	surface.bounce = 0.04
	for part in range(Limbs.PART_COUNT):
		if not Limbs.has_part(mask, part):
			continue
		var body := RigidBody3D.new()
		body.name = "Body%d" % part
		body.mass = MASS[part]
		body.collision_layer = 0
		body.collision_mask = 1
		if part in [Limbs.Part.TORSO, Limbs.Part.HEAD]:
			body.contact_monitor = true
			body.max_contacts_reported = 4
		body.continuous_cd = true
		body.linear_damp = 0.32
		body.angular_damp = 2.15
		body.physics_material_override = surface
		body.add_child(part_shape(part, Transform3D.IDENTITY))
		body.get_child(0).position = Vector3.ZERO
		body.transform = frame[part].translated_local(PADDING[part])
		add_child(body)
		body.linear_velocity = motion
		bodies[part] = body
		if part != Limbs.Part.PELVIS:
			_link(part, frame)


func _link(part: int, frame: Array[Transform3D]) -> void:
	var parent: int = Limbs.PARENTS[part]
	var joint: Joint3D
	var pivot := frame[part]
	if part in [Limbs.Part.LEFT_FOREARM, Limbs.Part.RIGHT_FOREARM, Limbs.Part.LEFT_SHIN, Limbs.Part.RIGHT_SHIN]:
		var hinge := HingeJoint3D.new()
		var bend := (frame[parent].basis.inverse() * pivot.basis).get_euler().x
		var knee := part in [Limbs.Part.LEFT_SHIN, Limbs.Part.RIGHT_SHIN]
		var low := -2.35 if knee else -0.12
		var high := 0.12 if knee else 2.18
		hinge.set_flag(HingeJoint3D.FLAG_USE_LIMIT, true)
		# Godot's hinge uses local Z. Reverse the axis so the limits describe
		# the animated local X bend relative to the pose at activation.
		pivot.basis = frame[parent].basis * Basis(Vector3.UP, -PI * 0.5)
		hinge.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, low - bend)
		hinge.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, high - bend)
		joint = hinge
	else:
		var cone := ConeTwistJoint3D.new()
		var large := part in [Limbs.Part.LEFT_ARM, Limbs.Part.RIGHT_ARM, Limbs.Part.LEFT_THIGH, Limbs.Part.RIGHT_THIGH]
		pivot.basis *= Basis(Vector3.BACK, -PI * 0.5)
		cone.set_param(ConeTwistJoint3D.PARAM_SWING_SPAN, 1.02 if large else 0.43)
		cone.set_param(ConeTwistJoint3D.PARAM_TWIST_SPAN, 0.57 if large else 0.31)
		joint = cone
	joint.transform = pivot
	add_child(joint)
	joint.node_a = joint.get_path_to(bodies[parent])
	joint.node_b = joint.get_path_to(bodies[part])
	joints[part] = joint


func remove_parts(next_mask: int) -> void:
	for part in range(bodies.size() - 1, Limbs.Part.HEAD, -1):
		if is_instance_valid(bodies[part]) and not Limbs.has_part(next_mask, part):
			remove_child(joints[part])
			joints[part].queue_free()
			joints[part] = null
			remove_child(bodies[part])
			bodies[part].queue_free()
			bodies[part] = null
	mask = next_mask


func strike(point: Vector3, motion: Vector3, broad: bool) -> void:
	still = 0.0
	queued_impacts.append({"point": point, "motion": motion, "broad": broad})


func _physics_process(_delta: float) -> void:
	# A fresh body's inverse mass is initialized on the first solver step.
	if queued_impacts.is_empty() or Engine.get_physics_frames() < mass_ready_at:
		return
	for hit in queued_impacts:
		_apply_impulse(hit.point, hit.motion, hit.broad)
	queued_impacts.clear()


func _apply_impulse(point: Vector3, motion: Vector3, broad: bool) -> void:
	if motion.is_zero_approx() or not motion.is_finite() or not point.is_finite():
		return
	# Limit repeated launches. Broad arcade pulses carry the whole suit
	# in a smooth arc rather than tearing it into an elastic chain.
	motion = motion.limit_length(12.0)
	still = 0.0
	var nearest := bodies[Limbs.Part.TORSO]
	if not broad:
		for body in bodies:
			if is_instance_valid(body) and body.position.distance_squared_to(point) < nearest.position.distance_squared_to(point):
				nearest = body
	for body in bodies:
		if is_instance_valid(body):
			body.sleeping = false
			var drift := motion * (0.82 if broad else 0.26)
			if broad:
				var arc := minf(1.7, motion.length() * 0.16)
				drift.y += arc * (0.8 if motion.y > 0.0 else 0.35)
				var axis := Vector3.UP.cross(motion).normalized()
				body.angular_velocity = (body.angular_velocity + axis * arc).limit_length(7.5)
			var final_speed := (body.linear_velocity + drift).limit_length(14.5)
			body.apply_central_impulse((final_speed - body.linear_velocity) * body.mass)
	var offset := (point - nearest.position).limit_length(0.27)
	if broad:
		offset = (offset + Vector3.UP * 0.13).limit_length(0.27)
	nearest.apply_impulse(motion * nearest.mass * (0.61 if broad else 1.65), offset)




func place_on_shoulder(poses: Array[Transform3D]) -> void:
	still = 0.0
	queued_impacts.clear()
	for part in range(bodies.size()):
		var body := bodies[part]
		if not is_instance_valid(body):
			continue
		if not body.freeze:
			body.linear_velocity = Vector3.ZERO
			body.angular_velocity = Vector3.ZERO
			body.collision_mask = 0
			body.freeze = true
		body.global_transform = poses[part].translated_local(PADDING[part])


func release_shoulder(motion: Vector3) -> void:
	still = 0.0
	for body in bodies:
		if not is_instance_valid(body):
			continue
		body.freeze = false
		body.collision_mask = 1
		body.sleeping = false
		body.linear_velocity = motion


func available_for_drag(space: PhysicsDirectSpaceState3D) -> bool:
	var hips := bodies[Limbs.Part.PELVIS]
	if not is_instance_valid(hips) or hips.linear_velocity.length_squared() >= 0.85:
		return false
	# Measure above the supporting floor, not above the world's ground plane.
	var at := hips.global_position
	return not space.intersect_ray(PhysicsRayQueryParameters3D.create(at, at - Vector3.UP * 0.62, 1)).is_empty()


# Host drives the physical suit by a bounded pull, never teleporting the body.
func pull_toward(goal: Vector3) -> void:
	var hips := bodies[Limbs.Part.PELVIS]
	if not is_instance_valid(hips):
		return
	var desired := (goal - hips.global_position)
	desired.y = 0.0
	var motion := (desired * 6.0).limit_length(2.5)
	var horizontal := Vector3(hips.linear_velocity.x, 0.0, hips.linear_velocity.z)
	hips.sleeping = false
	hips.apply_central_force((motion - horizontal) * hips.mass * 17.0)
	still = 0.0


# The fatal-only variants are separated pieces of a fictional pilot suit.
# Its parts remain in the regular pose stream; there are no extra bodies.
func split_fatal_suit(variant: int) -> void:
	var seam := joints[Limbs.Part.TORSO]
	if not is_instance_valid(seam):
		return
	remove_child(seam)
	seam.queue_free()
	joints[Limbs.Part.TORSO] = null
	var torso := bodies[Limbs.Part.TORSO]
	var waist := bodies[Limbs.Part.PELVIS]
	var direction := torso.global_basis.orthonormalized().x
	if variant == 1:
		direction = torso.global_basis.orthonormalized().y
	torso.sleeping = false
	waist.sleeping = false
	torso.linear_velocity += direction * (0.75 if variant == 1 else 1.05)
	waist.linear_velocity -= direction * 0.55
	if variant == 2:
		torso.angular_velocity += Vector3(0.35, 1.35, -0.75)
		waist.angular_velocity += Vector3(-0.25, -0.7, 0.45)


func frame() -> Array[Transform3D]:
	var transforms: Array[Transform3D] = []
	for part in range(bodies.size()):
		if is_instance_valid(bodies[part]):
			transforms.append(bodies[part].transform.translated_local(-Vector3(PADDING[part])))
		else:
			transforms.append(transforms[Limbs.PARENTS[part]] * rest[part])
	return transforms


func settled(delta: float) -> bool:
	var hips := bodies[Limbs.Part.PELVIS]
	var torso := bodies[Limbs.Part.TORSO]
	var on_floor := hips.position.y < 0.66 and torso.position.y < 0.80
	var linear_quiet := hips.linear_velocity.length_squared() < 0.12 and torso.linear_velocity.length_squared() < 0.12
	var angular_quiet := hips.angular_velocity.length_squared() < 1.0 and torso.angular_velocity.length_squared() < 1.0
	var slow := on_floor and linear_quiet and angular_quiet
	still = still + delta if slow else 0.0
	return still >= 0.30


func has_ground_contact() -> bool:
	for part in [Limbs.Part.TORSO, Limbs.Part.HEAD]:
		var body := bodies[part]
		if body.position.y <= 0.38 and body.get_contact_count() > 0:
			return true
	return false


static func part_shape(part: int, local: Transform3D) -> CollisionShape3D:
	var node := CollisionShape3D.new()
	if part in [Limbs.Part.LEFT_FOOT, Limbs.Part.RIGHT_FOOT]:
		var box := BoxShape3D.new()
		box.size = FOOT_SIZE
		node.shape = box
	else:
		var capsule := CapsuleShape3D.new()
		capsule.radius = RADII[part]
		capsule.height = LENGTHS[part]
		node.shape = capsule
	node.transform = local.translated_local(PADDING[part])
	if part == Limbs.Part.PELVIS:
		node.rotate_object_local(Vector3.BACK, PI * 0.5)
	return node


static func fragment_mesh(root: Node3D, part: int, local: Transform3D, suit: Color) -> void:
	var pivot := Node3D.new()
	pivot.transform = local
	root.add_child(pivot)
	if part in [Limbs.Part.LEFT_FOOT, Limbs.Part.RIGHT_FOOT]:
		Models.box(pivot, FOOT_SIZE, PADDING[part], Models.DARK)
	else:
		var color := Models.DARK if part in [Limbs.Part.LEFT_HAND, Limbs.Part.RIGHT_HAND] else suit
		Models.capsule(pivot, RADII[part], LENGTHS[part], PADDING[part], color)
