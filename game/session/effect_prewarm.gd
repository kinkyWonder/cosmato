extends Node3D

# Draws every effect once while a loading screen covers the view, so the
# renderer compiles their shader variants (lights, alpha, unshaded, the blast
# shell and focus shaders, blood, particles) before the first real explosion.
# Runs once per process; later sessions reuse the compiled pipelines.

signal progressed(fraction: float, text: String)
signal finished

const Effects := preload("res://game/arena/arena_fx.gd")
const PistolFx := preload("res://game/items/pistol_fx.gd")
const Blood := preload("res://game/arena/arena_blood.gd")
const Wave := preload("res://game/arena/blast_wave.gd")
const Limbs := preload("res://game/player/pilot_limbs.gd")
const Catalog := preload("res://game/items/item_catalog.gd")
const Focus := preload("res://game/items/item_focus.gdshader")
const RoomSound := preload("res://game/audio/room_sound.gd")
const BlastFeedback := preload("res://game/arena/blast_feedback.gd")
const Vision := preload("res://game/player/pilot_vision.gd")
const HOLD_FRAMES := 14

static var done := false

var frame_count := 0
var camera: Camera3D
var timings: Dictionary[String, float] = {}
var feedback: BlastFeedback
var vision: Vision


func start(view: Camera3D) -> void:
	camera = view
	set_process(true)


func _ready() -> void:
	set_process(camera != null)


func _process(_delta: float) -> void:
	frame_count += 1
	match frame_count:
		1:
			progressed.emit(0.1, "Загрузка звуков")
			_time("sounds", func(): RoomSound.load_streams())
		2:
			progressed.emit(0.3, "Подготовка взрыва")
			_time("explosion", _explode)
		3:
			progressed.emit(0.5, "Подготовка выстрелов")
			_time("shots", _shots)
		4:
			progressed.emit(0.65, "Подготовка крови и осколков")
			_time("blood", _blood)
		5:
			progressed.emit(0.8, "Подготовка экранных эффектов")
			_time("screen", _screen)
	if frame_count > 5:
		progressed.emit(lerpf(0.8, 1.0, float(frame_count - 5) / HOLD_FRAMES), "Компиляция шейдеров")
	if frame_count >= 5 + HOLD_FRAMES:
		set_process(false)
		done = true
		print("PREWARM done ", timings)
		finished.emit()
		queue_free()


func _time(label: String, step: Callable) -> void:
	var started := Time.get_ticks_usec()
	step.call()
	timings[label] = (Time.get_ticks_usec() - started) / 1000.0


# Effects sit in front of the camera so they are drawn and lit like in play.
func _front(distance: float, side := 0.0) -> Vector3:
	var basis := camera.global_basis
	var at := camera.global_position - basis.z * distance + basis.x * side
	at.y = maxf(0.25, at.y - 0.6)
	return at


func _explode() -> void:
	var origin := _front(3.2)
	Effects.explosion(self, origin, Wave.charge_radius(false))
	Effects.fragment_flecks(self, origin, PackedVector3Array([_front(2.4, 0.9), _front(3.8, -1.2)]))


func _shots() -> void:
	var forward := -camera.global_basis.z
	PistolFx.shot(self, _front(1.6, 0.3), forward, true)
	PistolFx.shot(self, _front(1.6, -0.3), forward, false)
	PistolFx.surface(self, _front(2.4), -forward, false)
	var item := Catalog.build(Catalog.Kind.PISTOL)
	add_child(item)
	item.global_position = _front(1.4, -0.5)
	var glow := ShaderMaterial.new()
	glow.shader = Focus
	for child in item.find_children("*", "MeshInstance3D", true, false):
		(child as MeshInstance3D).material_overlay = glow
	var charge := Catalog.build(Catalog.Kind.DYNAMITE)
	add_child(charge)
	charge.global_position = _front(1.4, 0.5)


func _blood() -> void:
	var marks := Blood.new()
	add_child(marks)
	marks.set_mark({"id": 0, "point": _front(2.0) * Vector3(1, 0, 1) + Vector3.UP * 0.01, "size": 0.2})
	var drips := Node3D.new()
	add_child(drips)
	drips.global_position = _front(1.8)
	Blood.add_drips(drips)
	var start := Transform3D(Basis(), _front(2.2, 0.4))
	Effects.fragment(self, {"first": Limbs.Part.LEFT_FOREARM,
		"frames": [start, start.translated(Vector3.DOWN * 0.2)]}, 0, Vector3.UP)


func _screen() -> void:
	feedback = BlastFeedback.new()
	add_child(feedback)
	feedback.begin(0.05, {})
	vision = Vision.new()
	add_child(vision)
	vision.present(0.05, 0.30, -1.0)
	var tag := Label3D.new()
	tag.text = "Пилот"
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.outline_size = 12
	add_child(tag)
	tag.global_position = _front(2.5) + Vector3.UP
