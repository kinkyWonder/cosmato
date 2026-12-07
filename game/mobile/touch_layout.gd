extends RefCounted

const MIN_SIZE := 0.65
const MAX_SIZE := 1.65
const LABELS := {
	"stick": "Джойстик", "fire": "Огонь", "interact": "Взаимодействие",
	"drag": "Тащить пилота", "quick_throw": "Быстрый бросок динамита",
	"aim": "Прицеливание", "jump": "Прыжок", "crouch": "Присед", "drop": "Выбросить",
	"sprint": "Бег", "pause": "Пауза", "chat": "Кнопка чата", "view": "Смена вида",
	"hotbar": "Слоты", "status": "Ранения", "chat_panel": "Окно чата",
	"magazines": "Боезапас", "score": "Счёт", "reticle": "Точка прицела",
}


static func sanitize(value: Variant) -> Dictionary:
	var result := {}
	if not value is Dictionary:
		return result
	for id: String in LABELS:
		var raw: Variant = value.get(id)
		if not raw is Dictionary:
			continue
		var point: Variant = raw.get("at")
		var factor: Variant = raw.get("size", 1.0)
		var entry := {}
		if id != "reticle" and point is Vector2 and point.is_finite():
			entry.at = point.clamp(Vector2.ZERO, Vector2.ONE)
		if (factor is int or factor is float) and is_finite(float(factor)):
			var size := clampf(float(factor), MIN_SIZE, MAX_SIZE)
			if not is_equal_approx(size, 1.0):
				entry.size = size
		if not entry.is_empty():
			result[id] = entry
	return result


static func center(entry: Dictionary, default_at: Vector2, dimensions: Vector2, safe: Rect2) -> Vector2:
	var want := safe.position + Vector2(entry.at) * safe.size if entry.has("at") else default_at
	var half := dimensions * 0.5
	var mid := safe.get_center()
	return want.clamp((safe.position + half).min(mid), (safe.end - half).max(mid))


static func factor(entry: Dictionary, baseline: Vector2, safe: Rect2) -> float:
	var limit := minf(safe.size.x / maxf(1.0, baseline.x), safe.size.y / maxf(1.0, baseline.y))
	return maxf(0.05, minf(float(entry.get("size", 1.0)), limit))
