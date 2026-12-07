extends RefCounted

# Player nickname rules, shared by the settings page, the host and the views.

const MIN_LENGTH := 2
const MAX_LENGTH := 16
const DEFAULT_HOST := "Хост"
const DEFAULT_GUEST := "Гость"

static var pattern: RegEx


# Returns the cleaned nickname, or "" when it cannot be used. Letters of any
# script, digits, spaces, dots, dashes and underscores; 2–16 characters.
static func sanitize(value: String) -> String:
	var text := " ".join(value.strip_escapes().strip_edges().split(" ", false))
	if text.length() < MIN_LENGTH or text.length() > MAX_LENGTH:
		return ""
	if not pattern:
		pattern = RegEx.create_from_string("^[\\p{L}\\p{N} ._\\-]+$")
	return text if pattern.search(text) else ""


static func display_name(nickname: String, peer_id: int) -> String:
	var clean := sanitize(nickname)
	if not clean.is_empty():
		return clean
	return DEFAULT_HOST if peer_id == 1 else DEFAULT_GUEST


# Local IPv4 addresses worth telling the other player, with a hint per range.
static func address_rows(addresses: PackedStringArray) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for address in addresses:
		if address.begins_with("127.") or address.begins_with("169.254."):
			continue
		var kind := "сеть"
		if address.begins_with("26."):
			kind = "Radmin VPN"
		elif address.begins_with("192.168.") or address.begins_with("10.") or _is_private_172(address):
			kind = "локальная сеть"
		elif address.begins_with("25."):
			kind = "Hamachi"
		rows.append({"address": address, "kind": kind})
	return rows


static func _is_private_172(address: String) -> bool:
	if not address.begins_with("172."):
		return false
	var second := address.get_slice(".", 1).to_int()
	return second >= 16 and second <= 31
