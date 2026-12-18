extends Node
## Reliable local persistence for player progress.
## - JSON with a version field, written to a temp file then swapped in.
## - Keeps the previous good save as a backup and falls back to it if the main
##   file is missing or corrupted.
## - On web, user:// is backed by IndexedDB; on Android by app-private storage.
##   Both are accessed through FileAccess, so no platform-specific paths here.

const SAVE_PATH := "user://savegame.json"
const BACKUP_PATH := "user://savegame.backup.json"
const TMP_PATH := "user://savegame.tmp"
const SAVE_VERSION := 1

var last_error := ""

func save_data(data: Dictionary) -> bool:
	var payload := {"version": SAVE_VERSION, "saved_at": Time.get_unix_time_from_system(), "data": data}
	var text := JSON.stringify(payload)
	var f := FileAccess.open(TMP_PATH, FileAccess.WRITE)
	if f == null:
		last_error = "open tmp failed: %s" % FileAccess.get_open_error()
		push_warning(last_error)
		return false
	f.store_string(text)
	f.close()
	# Verify what we wrote before replacing the real save.
	if _read_json(TMP_PATH).is_empty():
		last_error = "verification failed"
		return false
	var dir := DirAccess.open("user://")
	if dir == null:
		return false
	if FileAccess.file_exists(SAVE_PATH):
		if FileAccess.file_exists(BACKUP_PATH):
			dir.remove(BACKUP_PATH.get_file())
		dir.rename(SAVE_PATH.get_file(), BACKUP_PATH.get_file())
	var err := dir.rename(TMP_PATH.get_file(), SAVE_PATH.get_file())
	if err != OK:
		last_error = "rename failed: %s" % err
		return false
	return true

## Returns the stored data dictionary, or {} when nothing usable exists.
func load_data() -> Dictionary:
	for path in [SAVE_PATH, BACKUP_PATH]:
		var payload := _read_json(path)
		if payload.is_empty():
			continue
		if typeof(payload.get("data")) != TYPE_DICTIONARY:
			continue
		if int(payload.get("version", 0)) > SAVE_VERSION:
			push_warning("Save from a newer version; loading what we understand.")
		if path == BACKUP_PATH:
			push_warning("Main save unreadable — restored from backup.")
		return payload["data"]
	return {}

func has_save() -> bool:
	return not _read_json(SAVE_PATH).is_empty() or not _read_json(BACKUP_PATH).is_empty()

func delete_save() -> void:
	var dir := DirAccess.open("user://")
	if dir:
		for p in [SAVE_PATH, BACKUP_PATH, TMP_PATH]:
			if FileAccess.file_exists(p):
				dir.remove(p.get_file())

func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var text := f.get_as_text()
	f.close()
	if text.strip_edges().is_empty():
		return {}
	var json := JSON.new()
	if json.parse(text) != OK:
		push_warning("Corrupted save %s: %s" % [path, json.get_error_message()])
		return {}
	if typeof(json.data) != TYPE_DICTIONARY:
		return {}
	return json.data
