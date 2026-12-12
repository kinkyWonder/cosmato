extends RefCounted

const TEAM_LIMIT := 4
const FLAGS := ["infinite_grenades", "mobile_fire", "regrow_limbs", "team_mode", "relay_mode"]


static func normalize(value: Variant) -> Dictionary:
	var source: Dictionary = value if value is Dictionary else {}
	var result := {}
	for key: String in FLAGS:
		var enabled: Variant = source.get(key, false)
		result[key] = enabled is bool and enabled
	if result.team_mode:
		result.relay_mode = false
	var count: Variant = source.get("bot_count", 0)
	var skill: Variant = source.get("bot_skill", 1)
	result.bot_count = clampi(count, 0, 7) if count is int else 0
	result.bot_skill = clampi(skill, 0, 2) if skill is int else 1
	return result


static func capacity_for(capacity: int, maximum: int, team_mode: bool) -> int:
	if team_mode:
		return TEAM_LIMIT if maximum >= TEAM_LIMIT else 0
	return capacity if capacity >= 2 and capacity <= maximum else 0


static func team_for_seat(seat: int, team_mode: bool) -> int:
	return seat % 2 + 1 if team_mode and seat >= 0 and seat < TEAM_LIMIT else 0
