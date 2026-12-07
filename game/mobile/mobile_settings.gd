extends RefCounted

# Phone-only settings kept in the [touch] section of user://settings.cfg:
# look sensitivity for the drag area, button size and opacity, colour theme.
# The PC build loads and saves them unchanged, so one config can move between
# a phone and a PC without losing either side's values.

const Layout := preload("res://game/mobile/touch_layout.gd")
const TouchControls := preload("res://game/mobile/touch_controls.gd")
const DEFAULT_LOOK := 3.0
const LOOK_MIN := 0.5
const LOOK_MAX := 6.0
const OPACITY_MIN := 0.15
const OPACITY_MAX := 1.0
# A drag across the full screen height turns the view by this many radians
# at the default touch sensitivity.
const LOOK_RANGE := 2.6

var look := DEFAULT_LOOK
var button_scale := TouchControls.DEFAULT_SCALE
var opacity := TouchControls.DEFAULT_OPACITY
var theme := "ocean"
var layout: Dictionary = {}


# Configs before the Android port have no touch section; keep the defaults.
func load_from(settings: ConfigFile) -> void:
	look = _stored(settings, "look_sensitivity", look, LOOK_MIN, LOOK_MAX)
	button_scale = _stored(settings, "button_scale", button_scale, TouchControls.MIN_SCALE, TouchControls.MAX_SCALE)
	opacity = _stored(settings, "opacity", opacity, OPACITY_MIN, OPACITY_MAX)
	theme = str(settings.get_value("touch", "theme", theme))
	layout = Layout.sanitize(settings.get_value("touch", "layout", {}))


func set_values(look_value: float, scale_value: float, opacity_value: float) -> void:
	look = clampf(look_value, LOOK_MIN, LOOK_MAX)
	button_scale = clampf(scale_value, TouchControls.MIN_SCALE, TouchControls.MAX_SCALE)
	opacity = clampf(opacity_value, OPACITY_MIN, OPACITY_MAX)


func store(settings: ConfigFile) -> void:
	settings.set_value("touch", "look_sensitivity", snappedf(look, 0.1))
	settings.set_value("touch", "button_scale", snappedf(button_scale, 0.05))
	settings.set_value("touch", "opacity", snappedf(opacity, 0.05))
	settings.set_value("touch", "theme", theme)
	settings.set_value("touch", "layout", layout)


# Screen-relative drag (fraction of the height) to a view turn in radians.
func look_turn(drag: Vector2) -> Vector2:
	return drag * LOOK_RANGE * (look / DEFAULT_LOOK)


static func _stored(settings: ConfigFile, key: String, fallback: float, low: float, high: float) -> float:
	var stored: Variant = settings.get_value("touch", key, fallback)
	if (stored is float or stored is int) and is_finite(float(stored)):
		return clampf(float(stored), low, high)
	return fallback
