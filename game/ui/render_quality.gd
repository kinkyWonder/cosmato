extends RefCounted

enum Preset { LOW, MEDIUM, HIGH }

const LABELS := ["Низкое", "Среднее", "Высокое"]
const DETAILS := [
	"Без сглаживания и динамических теней. Для слабых устройств.",
	"MSAA 2× и динамические тени. Баланс для телефона.",
	"MSAA 4× и детальные тени. На ПК дополнительно рендер до 120%.",
]
const SHADOW_GROUP := &"cosmato_quality_shadow"


static func normalize(value: int) -> int:
	return clampi(value, Preset.LOW, Preset.HIGH)


static func default_for_phone(phone: bool) -> int:
	return Preset.MEDIUM if phone else Preset.HIGH


# Both the lobby's independent SubViewport and the world viewport need AA.
# Keep the GL Compatibility renderer for older Windows hardware and Android.
static func desktop_scale(size: Vector2) -> float:
	# Keep text at native resolution. Cap the extra 3D work around 1440p,
	# even when a window is moved to a different display during a round.
	return clampf(sqrt(3686400.0 / maxf(1.0, size.x * size.y)), 1.0, 1.20)


static func _resize(view: Viewport) -> void:
	if view.get_meta(&"supersample", false):
		view.scaling_3d_scale = desktop_scale(view.get_visible_rect().size)


static func apply(level: int, game_view: Viewport, menu_view: SubViewport, tree: SceneTree, phone := false) -> void:
	var p := normalize(level)
	var msaa := Viewport.MSAA_DISABLED
	if p == Preset.MEDIUM:
		msaa = Viewport.MSAA_2X
	elif p == Preset.HIGH:
		msaa = Viewport.MSAA_4X
	var atlas := 4096 if p == Preset.HIGH else (2048 if p == Preset.MEDIUM else 0)
	if phone and p == Preset.MEDIUM:
		atlas = 1024
	# Scale the world's 3D framebuffer, not the HUD or on-screen controls.
	var ratio := 1.0
	if phone and p != Preset.HIGH:
		ratio = 0.70 if p == Preset.LOW else 0.85
	for viewport: Viewport in [game_view, menu_view]:
		if not viewport:
			continue
		var supersample := not phone and p == Preset.HIGH
		viewport.set_meta(&"supersample", supersample)
		var resize := _resize.bind(viewport)
		if not viewport.size_changed.is_connected(resize):
			viewport.size_changed.connect(resize)
		viewport.scaling_3d_scale = desktop_scale(viewport.get_visible_rect().size) if supersample else ratio
		viewport.msaa_3d = msaa
		viewport.positional_shadow_atlas_size = atlas
		viewport.positional_shadow_atlas_16_bits = p != Preset.HIGH
		# Two static ceiling lights in the arena: reserve large tiles for them.
		viewport.set_positional_shadow_atlas_quadrant_subdiv(0, Viewport.SHADOW_ATLAS_QUADRANT_SUBDIV_1)
		viewport.set_positional_shadow_atlas_quadrant_subdiv(1, Viewport.SHADOW_ATLAS_QUADRANT_SUBDIV_1)
	RenderingServer.directional_shadow_atlas_set_size(maxi(1024, atlas), p != Preset.HIGH)
	# Filtering is backend-dependent, so resolution and light coverage above
	# matter even on Compatibility where some soft filters can be unavailable.
	var filter := RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM if p == Preset.HIGH else RenderingServer.SHADOW_QUALITY_SOFT_LOW
	RenderingServer.directional_soft_shadow_filter_set_quality(filter)
	RenderingServer.positional_soft_shadow_filter_set_quality(filter)
	for candidate in tree.get_nodes_in_group(SHADOW_GROUP):
		if candidate is Light3D:
			candidate.shadow_enabled = p != Preset.LOW
			candidate.shadow_blur = 1.58 if p == Preset.HIGH else 1.23
			if candidate is DirectionalLight3D:
				_apply_sun(candidate, phone and p == Preset.MEDIUM)


static func _apply_sun(sun: DirectionalLight3D, reduced: bool) -> void:
	# The playspace fits in one projection; rendering four overlapping
	# shadow cascades for a phone is especially costly in dense rooms.
	if not sun.has_meta(&"authored_shadow_mode"):
		sun.set_meta(&"authored_shadow_mode", sun.directional_shadow_mode)
		sun.set_meta(&"authored_shadow_span", sun.directional_shadow_max_distance)
	var span := float(sun.get_meta(&"authored_shadow_span"))
	sun.directional_shadow_max_distance = minf(span, 39.0) if reduced else span
	if reduced:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	else:
		sun.directional_shadow_mode = sun.get_meta(&"authored_shadow_mode")
