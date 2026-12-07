extends RefCounted

# Android drops broadcast and multicast packets on Wi-Fi unless the app holds
# a WifiManager.MulticastLock (permission CHANGE_WIFI_MULTICAST_STATE). The
# lock is taken through the AndroidRuntime singleton and JavaClassWrapper.
# Anywhere else, or when the Java side is unavailable, nothing happens and
# discovery falls back to direct join by IP.

static var lock: Object = null
static var failed := false


static func hold_multicast(enabled: bool) -> bool:
	if not OS.has_feature("android") or failed:
		return false
	if enabled and lock == null:
		lock = _create_lock()
		if lock == null:
			failed = true
			push_warning("RoomLink: Wi-Fi multicast lock unavailable; LAN discovery may not see rooms.")
			return false
	if lock == null:
		return false
	if enabled:
		lock.call("acquire")
	elif bool(lock.call("isHeld")):
		lock.call("release")
	return true


static func _create_lock() -> Object:
	if not Engine.has_singleton("AndroidRuntime"):
		return null
	var runtime := Engine.get_singleton("AndroidRuntime")
	var context: Variant = runtime.call("getApplicationContext")
	if not context is Object or context == null:
		return null
	var wifi: Variant = context.call("getSystemService", "wifi")
	if not wifi is Object or wifi == null:
		return null
	var created: Variant = wifi.call("createMulticastLock", "roomlink-discovery")
	if not created is Object or created == null:
		return null
	created.call("setReferenceCounted", false)
	return created
