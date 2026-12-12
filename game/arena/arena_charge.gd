extends RigidBody3D

signal burned_out(charge: RigidBody3D)

const Models := preload("res://game/player/models.gd")
const RoomSound := preload("res://game/audio/room_sound.gd")
const FUSE_SECONDS := 3.0
const RED := Color("#b83c38")
const WRAP := Color("#462c2b")

@export var net_transform := Transform3D.IDENTITY
@export var remaining := FUSE_SECONDS
@export var settled_pose := Transform3D.IDENTITY

var owner_id := 0
enum Effect { SPARK, PULSE, VORTEX, LIFT, ECHO, BLOOM }
const LABELS := ["Искра", "Импульс", "Вихрь", "Трамплин", "Эхо", "Роса"]
const INFO := [
	"Классическая осколочная граната.",
	"Разбрасывает пилотов с усиленным толчком.",
	"Стягивает всех к центру. Не наносит урона.",
	"Подбрасывает пилотов, в том числе тебя. Без урона.",
	"Имитирует бег по окружению. Обмануть можно и ботов. Последний шаг выдаст ловушку.",
	"Останови кровотечение за 1,65 с внутри круга. Он действует 5 с и помогает даже соперникам.",
]
const TINT := [Color("#ff806d"), Color("#70e4d6"), Color("#bb9bff"), Color("#ffc368"), Color("#ff8bd6"), Color("#96f79e")]
var effect := Effect.SPARK
var impulse_only := false
var bundle: Node3D
var spark: MeshInstance3D
var fuse_players: AudioStreamPlayer3D
var touched_world := false
var contacts_before := 0
var impact_speed := 0.0
var last_bounce := 0


func _ready() -> void:
	freeze = not is_multiplayer_authority()
	if freeze:
		transform = net_transform
	else:
		contact_monitor = true
		max_contacts_reported = 4
	bundle = build_bundle(impulse_only, effect)
	add_child(bundle)
	update_fuse(bundle, remaining)
	spark = bundle.get_node("Spark")
	var glow := OmniLight3D.new()
	glow.light_color = TINT[effect]
	glow.light_energy = 0.46
	glow.omni_range = 1.25
	spark.add_child(glow)
	fuse_players = RoomSound.loop(self, "fuse")
	fuse_players.play()


func _physics_process(delta: float) -> void:
	if freeze or remaining <= 0.0:
		return
	net_transform = transform
	var contacts := get_contact_count()
	if contacts > 0 and contacts_before == 0 and linear_velocity.length() > 0.0:
		var power := clampf((impact_speed - 0.8) / 6.0, 0.0, 1.0)
		if power > 0.0 and Time.get_ticks_msec() - last_bounce > 90:
			last_bounce = Time.get_ticks_msec()
			bounced.rpc(power)
	contacts_before = contacts
	impact_speed = linear_velocity.length()
	if not touched_world and contacts > 0:
		touched_world = true
		linear_damp = 2.5
		angular_damp = 5.5
	if sleeping:
		settled_pose = transform
	remaining = maxf(0.0, remaining - delta)
	if remaining <= 0.0001:
		remaining = 0.0
		burned_out.emit(self)


func _process(_delta: float) -> void:
	if freeze:
		if settled_pose != Transform3D.IDENTITY:
			transform = settled_pose
		else:
			transform = transform.interpolate_with(net_transform, 1.0 - exp(-27.0 * _delta))
	var t := Time.get_ticks_msec() * 0.001
	update_fuse(bundle, remaining)
	spark.scale = Vector3.ONE * (0.72 + 0.36 * (0.5 + 0.5 * sin(t * 43.0)))
	if fmod(t, 0.065) < 0.018:
		var dot := Models.sphere(get_parent(), 0.012, spark.global_position, Color("#ffba58"), true)
		var tween := dot.create_tween().set_parallel(true)
		var drift := Vector3(randf_range(-0.26, 0.26), randf_range(0.05, 0.34), randf_range(-0.22, 0.22))
		tween.tween_property(dot, "global_position", dot.global_position + drift, 0.21)
		tween.tween_property(dot, "scale", Vector3.ZERO, 0.21)
		tween.chain().tween_callback(dot.queue_free)


static func build_bundle(impulse := false, style := Effect.SPARK) -> Node3D:
	var model := Node3D.new()
	if style >= Effect.VORTEX:
		var tint: Color = TINT[style]
		Models.sphere(model, 0.107, Vector3.ZERO, Color("#354360"))
		Models.sphere(model, 0.075, Vector3(0, 0.035, -0.051), tint, true)
		if style == Effect.BLOOM:
			for u in range(4):
				var leaf := Models.sphere(model, .033, Vector3.ZERO, tint, true)
				leaf.position = Vector3.UP.rotated(Vector3.FORWARD, u * PI * .5) * .082 + Vector3.FORWARD * .106
				leaf.scale.y = 2.25
				leaf.rotation.z = u * PI * .5
		for index in (3 if style == Effect.ECHO else 2):
			var ring := MeshInstance3D.new()
			var hoop := TorusMesh.new()
			hoop.inner_radius = 0.108
			hoop.outer_radius = 0.129
			hoop.rings = 24
			hoop.ring_segments = 6
			ring.mesh = hoop
			var mat := StandardMaterial3D.new()
			mat.albedo_color = tint
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			ring.material_override = mat
			ring.rotation.x = index * PI * 0.5
			if style == Effect.ECHO:
				ring.rotation.x = -.3
				ring.position.y = (index - 1) * .067
				ring.scale *= 1.15 - absf(index - 1) * .32
			elif style == Effect.BLOOM:
				ring.rotation.x = PI * .5
				ring.scale *= 1.2 - .15 * index
			model.add_child(ring)
		var pin := Node3D.new()
		pin.name = "Wick"
		model.add_child(pin)
		var beacon := Models.sphere(model, 0.028, Vector3(0, 0.112, 0), tint, true)
		beacon.name = "Spark"
		return model
	for offset in [Vector2(-0.047, -0.032), Vector2(0.047, -0.032), Vector2(0, 0.045)]:
		var stick := Models.capsule(model, 0.048, 0.32, Vector3(offset.x, offset.y, 0), Color("#47787d") if impulse else RED)
		stick.rotation.x = PI * 0.5
	for z in [-0.074, 0.071]:
		Models.box(model, Vector3(0.198, 0.065, 0.036), Vector3(0, -0.025, z), WRAP)
		Models.box(model, Vector3(0.129, 0.044, 0.036), Vector3(0, 0.055, z), WRAP)
	Models.box(model, Vector3(0.084, 0.012, 0.051), Vector3(0, 0.094, -0.009), Color("#ecd7b0"))
	var wick := Models.box(model, Vector3(0.014, 0.014, 0.135),
		Vector3(0.025, 0.071, -0.23), Color("#8d704f"))
	wick.name = "Wick"
	var spark := Models.sphere(model, 0.025, Vector3(0.025, 0.071, -0.30), Color("#ffa14e"), true)
	spark.name = "Spark"
	spark.hide()
	return model


static func update_fuse(model: Node3D, remaining_seconds: float) -> void:
	var wick := model.get_node("Wick") as Node3D
	var tip := model.get_node("Spark") as Node3D
	var lit := remaining_seconds >= 0.0
	if not wick is MeshInstance3D:
		tip.visible = lit
		return
	var length_left := lerpf(0.026, 0.135, clampf(remaining_seconds / FUSE_SECONDS, 0.0, 1.0)) if lit else 0.135
	wick.scale.z = length_left / 0.135
	wick.position.z = -0.165 - length_left * 0.5
	tip.visible = lit
	tip.position.z = -0.165 - length_left


@rpc("authority", "call_local", "unreliable")
func bounced(power: float) -> void:
	RoomSound.play("charge_bounce", global_position, linear_to_db(maxf(0.05, power)))
