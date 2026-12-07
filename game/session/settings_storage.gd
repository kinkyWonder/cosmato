extends RefCounted

# A partial/corrupt primary must not contaminate the previous snapshot.
static func read(settings: ConfigFile, path: String) -> Error:
	settings.clear()
	var result := settings.load(path)
	if result == OK:
		return OK
	settings.clear()
	var backup := path + ".bak"
	if FileAccess.file_exists(backup) and settings.load(backup) == OK:
		return OK
	settings.clear()
	return result


static func write(settings: ConfigFile, path: String, keep_previous := false) -> Error:
	var temporary := "%s.tmp.%d" % [path, OS.get_process_id()]
	var result := settings.save(temporary)
	if result != OK:
		_remove_temporary(temporary)
		return result
	var primary := ProjectSettings.globalize_path(path)
	var backup := primary + ".bak"
	# POSIX rename replaces an existing file in one operation. Godot's Windows
	# implementation removes the target before renaming: keep a valid backup
	# available if a crash or file lock interrupts that replacement.
	var protect := keep_previous or OS.has_feature("windows")
	if protect and FileAccess.file_exists(path) and ConfigFile.new().load(path) == OK:
		result = DirAccess.copy_absolute(primary, backup)
	if result == OK:
		result = DirAccess.rename_absolute(ProjectSettings.globalize_path(temporary), primary)
		if result != OK and protect and not FileAccess.file_exists(primary) and FileAccess.file_exists(backup):
			DirAccess.copy_absolute(backup, primary)
	if result != OK:
		_remove_temporary(temporary)
	return result


static func _remove_temporary(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
