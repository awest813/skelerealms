extends Node
## The savegame system.
## This should be autoloaded.
##
## Save format (full snapshot with incremental merge):
## Each save is a complete snapshot of all tracked entities and systems.
## When saving, the new snapshot is merged on top of this session's snapshot so
## that entities not currently loaded still keep their persisted state.
## This is a "hybrid snapshot with deltas" approach — every file is a full
## snapshot, but building it reuses data from the prior save for entities that
## are off-screen.
##
## Save schema layout:
##   schema_version  — int, for forward-compatible migrations
##   game_info       — global game state (world time, continuity flags, quest/crime/dialogue state)
##   entity_data     — per-entity state keyed by RefID; each entry contains
##                     entity_data (position, rotation, world, form_id, unique) and
##                     components (keyed by component name)
##   other_data      — anything else registered via the "savegame_other" group
##   checksum        — FNV-1a integrity check


## The current save schema version. Increment when the save format changes.
const SAVE_SCHEMA_VERSION: int = 3

## Called when the savegame is complete.
## Use this to, for example, freeze the game until complete, or tell the netity manager to clean up stale entities.
signal save_complete
## Called when the loading process is complete. See [signal save_complete].
signal load_complete
## Called when a save fails its checksum. [param path] is the file path, or
## "<snapshot>" when a bare dictionary was passed to [method restore_snapshot].
signal save_corrupted(path: String)


## When true (default), a checksum mismatch rejects the save instead of
## restoring data known to be inconsistent. Set false for legacy lenient
## loading (warn and continue).
@export var strict_integrity: bool = true

## Registered migration functions. Key is the version to migrate FROM (int -> Callable).
## Each callable receives a Dictionary and returns the migrated Dictionary.
var _migrations: Dictionary[int, Callable] = {}

## Guard flag — true while a save is in progress.
## Prevents concurrent or re-entrant saves that could corrupt the file.
var _saving: bool = false
## Last successful snapshot in this session (including the slot explicitly loaded).
var _snapshot: Dictionary = {}


func _ready() -> void:
	# Register built-in migrations
	register_migration(1, _migrate_v1_to_v2)
	register_migration(2, _migrate_v2_to_v3)


func _exit_tree() -> void:
	_snapshot.clear()
	_migrations.clear()
	_saving = false


## Register a migration that upgrades saves from [param from_version] to [code]from_version + 1[/code].
## The callable should accept a [Dictionary] and return the migrated [Dictionary].
func register_migration(from_version: int, migration: Callable) -> void:
	_migrations[from_version] = migration


## Save the game and write it to user://saves directory.
## [param slot_name]: optional name for the save slot (e.g. "quicksave", "slot_1").
## If empty, falls back to a datetime string.
## Returns true only after the new slot is committed. False preserves the prior
## slot when validation, a concurrent save, a world transition or I/O rejects it.
func save(slot_name: String = "") -> bool:
	if _saving or GameInfo.is_loading:
		push_warning("SaveSystem: save() called during a save or world transition. Ignoring.")
		return false
	if not slot_name.is_empty() and not _valid_slot_name(slot_name):
		push_error("SaveSystem: invalid save slot name '%s'. Use letters, digits, '_' or '-'." % slot_name)
		return false
	_saving = true

	var save_data = {
		"schema_version": SAVE_SCHEMA_VERSION,
		"game_info" : {}, # info about the game, like playtime, quests, etc
		"entity_data" : {}, # savegame info from entities
		"other_data" : {} # anything else
	}

	# collect savegame data from entities
	for sd in get_tree().get_nodes_in_group("savegame_entity"):
		save_data["entity_data"][sd.name] = sd.save()
	# collect savegame data from game info
	for sd in get_tree().get_nodes_in_group("savegame_gameinfo"):
		save_data["game_info"][sd.name] = sd.save()
	# collect anything else
	for sd in get_tree().get_nodes_in_group("savegame_other"):
		save_data["other_data"][sd.name] = sd.save()

	# Preserve unloaded entities from this session, never from an unrelated newer slot.
	var entities: Dictionary = _snapshot.get("entity_data", {}).duplicate(true)
	entities.merge(save_data["entity_data"], true)
	# Deletions are durable: once an entity is removed, a stale snapshot entry
	# must not resurrect it on the next save/load cycle.
	if SKEntityManager.instance:
		for rid: StringName in SKEntityManager.instance.removed_entities:
			entities.erase(rid)
		save_data["removed_entities"] = SKEntityManager.instance.removed_entities.keys().map(func(id): return str(id))
	save_data["entity_data"] = entities

	# Always stamp with current schema version after merge
	save_data["schema_version"] = SAVE_SCHEMA_VERSION

	var save_text:String = _serialize(save_data) # serialize

	# Compute and embed checksum (FNV-1a 32-bit)
	# Normalize through JSON so integer/float and StringName conversions match
	# the representation that the loader will validate.
	save_data["checksum"] = _compute_checksum(_serialize(_deserialize(save_text)))
	save_text = _serialize(save_data)

	DirAccess.make_dir_recursive_absolute("user://saves/")
	# Determine filename
	var file_name: String
	if slot_name.is_empty():
		file_name = "%s.dat" % Time.get_datetime_string_from_system().replace(":", "")
	else:
		file_name = "%s.dat" % slot_name

	# Write to a temporary file first, then rename to the final path.
	# This ensures a crash or error during writing cannot corrupt an existing
	# save file — the final .dat is only replaced once the write is complete.
	var tmp_name: String = file_name.replace(".dat", ".tmp")
	var file = FileAccess.open("user://saves/%s" % tmp_name, FileAccess.WRITE)
	if not file:
		push_error("SaveSystem: Failed to open tmp file for writing: 'user://saves/%s'." % tmp_name)
		_saving = false
		return false
	file.store_string(save_text)
	file.flush()
	var flush_ok := file.get_error() == OK
	if not flush_ok:
		push_error("SaveSystem: flush() failed for 'user://saves/%s'." % tmp_name)
	file.close()
	if not flush_ok:
		_saving = false
		return false

	# Atomically rename .tmp -> .dat, replacing any existing save for this slot.
	var dir := DirAccess.open("user://saves/")
	if not dir:
		push_error("SaveSystem: Failed to open saves directory for rename operation.")
		_saving = false
		return false
	# Keep the previous known-good save as a one-generation backup so a
	# corrupted slot can be recovered by load_game(). Only back up a file
	# that still passes integrity, so corruption never overwrites a good backup.
	var final_path := "user://saves/%s" % file_name
	if FileAccess.file_exists(final_path):
		var previous := _read_save_file(final_path)
		if not previous.is_empty() and _checksum_valid(previous) and _valid_snapshot(previous):
			var backup_err := dir.copy_absolute(final_path, final_path + ".bak")
			if backup_err != OK:
				push_warning("SaveSystem: could not write backup for '%s' (error %d)." % [file_name, backup_err])
	var err := dir.rename(tmp_name, file_name)
	if err != OK:
		push_error("SaveSystem: Failed to rename '%s' to '%s' (error %d)." % [tmp_name, file_name, err])
		_saving = false
		return false

	_snapshot = save_data.duplicate(true)
	_saving = false
	save_complete.emit()
	return true


## Load the most recent savegame, if applicable.
func load_most_recent() -> void:
	var most_recent = _get_most_recent_savegame()
	# only load most recent if there are some
	if most_recent.some():
		load_game(most_recent.unwrap())


## Load a game from a filepath. If the primary file is missing, unparseable,
## or fails its checksum, falls back to the slot's one-generation backup
## ([code]<path>.bak[/code]) written by [method save].
func load_game(path:String) -> bool:
	if GameInfo.is_loading:
		return false
	var save_data := _read_save_file(path)
	if not save_data.is_empty() and _checksum_valid(save_data):
		if restore_snapshot(save_data):
			return true
		push_warning("SaveSystem: primary save '%s' is structurally invalid; trying backup." % path)

	# Primary failed — report why, then try the backup.
	if save_data.is_empty():
		push_error("SaveSystem: Failed to open or parse save file '%s'." % path)
	else:
		push_error("SaveSystem: Checksum mismatch. Save '%s' is corrupted." % path)
		save_corrupted.emit(path)
	var backup_path := path + ".bak"
	if FileAccess.file_exists(backup_path):
		var backup_data := _read_save_file(backup_path)
		if not backup_data.is_empty() and _checksum_valid(backup_data):
			push_warning("SaveSystem: recovered '%s' from backup '%s'." % [path, backup_path])
			return restore_snapshot(backup_data)
		push_error("SaveSystem: backup '%s' is also unreadable or corrupted." % backup_path)
	return false


## Read and parse a save file. Returns an empty Dictionary on any failure.
func _read_save_file(path:String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		return {}
	return _deserialize(file.get_as_text())


## Whether a snapshot's embedded checksum (if any) matches its contents.
## Saves without a checksum (legacy) pass. The saver has only ever produced
## two serializations (compact or tab-indented, both sorted/full-precision),
## so both are tried — toggling skelerealms/savegame_indents can never
## invalidate an intact save.
func _checksum_valid(data:Dictionary) -> bool:
	if not data.has("checksum"):
		return true
	var check_data: Dictionary = data.duplicate(true)
	check_data.erase("checksum")
	var stored := str(data["checksum"])
	if _compute_checksum(JSON.stringify(check_data, "", true, true)) == stored:
		return true
	return _compute_checksum(JSON.stringify(check_data, "\t", true, true)) == stored


## Slot names must be non-empty and filesystem-safe (no path separators).
func _valid_slot_name(slot_name:String) -> bool:
	if slot_name.is_empty() or slot_name.length() > 64:
		return false
	var regex := RegEx.new()
	regex.compile("^[A-Za-z0-9_-]+$")
	return regex.search(slot_name) != null


## Restore an already prepared snapshot. Scene coordination belongs to the host.
## Keeping parsed data in memory avoids re-reading a file after scene preparation.
func restore_snapshot(save_data: Dictionary) -> bool:
	if GameInfo.is_loading:
		return false
	if not _valid_snapshot(save_data):
		push_error("SaveSystem: Invalid or unsupported save structure.")
		return false
	var manager := SKEntityManager.instance
	if manager == null:
		push_error("SaveSystem: no SKEntityManager in the active scene; cannot restore.")
		return false

	# Validate checksum if present. Strict mode (default) refuses to restore
	# data known to be inconsistent; lenient mode warns and continues.
	if save_data.has("checksum") and not _checksum_valid(save_data):
		save_corrupted.emit("<snapshot>")
		if strict_integrity:
			push_error("SaveSystem: Checksum mismatch. Refusing to restore corrupted snapshot (strict_integrity).")
			return false
		push_warning("SaveSystem: Checksum mismatch. Save may be corrupted; restoring anyway (strict_integrity disabled).")

	# Apply migrations if needed
	save_data = _apply_migrations(save_data)

	var entity_data:Dictionary = save_data.get("entity_data", {})
	var game_info_data:Dictionary = save_data.get("game_info", {})
	var other_data:Dictionary = save_data.get("other_data", {})

	# Entity resolution must use the requested slot, not the newest disk save.
	_snapshot = save_data.duplicate(true)
	# Tombstones belong to the selected snapshot, not the session being replaced.
	# In particular, loading an earlier save must restore consumed ingredients.
	manager.removed_entities.clear()
	for id:Variant in save_data.get("removed_entities", []):
		manager.removed_entities[StringName(str(id))] = true

	# Reset to default state if it doesn't have an entry in the save data
	for e in manager.entities.keys():
		if not entity_data.has(e):
			if manager.removed_entities.has(e) or not manager.entities[e].unique:
				manager._unload_entity(e)
			else:
				manager.entities[e].reset_data()
	# load entity data - loop through all data, get entity (spawning it if it isn't there), call load
	for data in entity_data:
		var entity = manager.get_entity(data)
		if entity:
			entity.load_data(entity_data[data])
			# A live puppet would otherwise sync its pre-load transform back onto
			# the entity on the next frame.
			var spawner := entity.get_node_or_null("PuppetSpawnerComponent") as PuppetSpawnerComponent
			if spawner:
				spawner.set_puppet_position(entity.position)
		else:
			push_warning("SaveSystem: Entity '%s' found in save but could not be loaded." % data)

	# load game info data
	for si in get_tree().get_nodes_in_group("savegame_gameinfo"):
		if game_info_data.has(si.name):
			si.load_data(game_info_data[si.name])
		elif si.name == "GameInfo":
			# Restoring a snapshot without a GameInfo section must not reset the
			# destination world that the host already loaded.
			var active_world := GameInfo.world
			si.reset_data()
			GameInfo.world = active_world
		else:
			si.reset_data()

	# load others data
	for so in get_tree().get_nodes_in_group("savegame_other"):
		if other_data.has(so.name):
			so.load_data(other_data[so.name])
		else:
			so.reset_data()

	_snapshot = save_data.duplicate(true)
	load_complete.emit()
	return true


## Validate before mutating any live entity or global state. Component-specific
## fields remain the responsibility of the component's schema/migration code.
func _valid_snapshot(data: Dictionary) -> bool:
	var version: Variant = data.get("schema_version", 0)
	if not (version is int or version is float):
		return false
	if version < 0 or version > SAVE_SCHEMA_VERSION or float(version) != floorf(float(version)):
		return false
	if data.has("checksum") and not data["checksum"] is String:
		return false
	for section in ["entity_data", "game_info"]:
		if not data.get(section) is Dictionary:
			return false
	if not data.get("other_data", {}) is Dictionary:
		return false
	if not data.get("removed_entities", []) is Array:
		return false
	for id:Variant in data.get("removed_entities", []):
		if not id is String or id.is_empty() or data["entity_data"].has(id):
			return false
	for section in ["game_info", "other_data"]:
		for value: Variant in data.get(section, {}).values():
			if not value is Dictionary:
				return false
	for entry: Variant in data["entity_data"].values():
		if not entry is Dictionary:
			return false
		if not entry.get("entity_data", {}) is Dictionary or not entry.get("components", {}) is Dictionary:
			return false
		for component: Variant in entry.get("components", {}).values():
			if not component is Dictionary:
				return false
	return true


## Load a named save slot. Convenience wrapper around [method load_game].
func load_slot(slot_name: String) -> bool:
	if not _valid_slot_name(slot_name):
		push_error("SaveSystem: invalid save slot name '%s'." % slot_name)
		return false
	var path := "user://saves/%s.dat" % slot_name
	if not FileAccess.file_exists(path):
		var backup := path + ".bak"
		if FileAccess.file_exists(backup):
			return load_game(backup)
		return false
	return load_game(path)


## List all save files. Returns an array of filenames (without path prefix).
## Only completed .dat slots are listed; .tmp writes and .bak backups are not.
func list_saves() -> Array[String]:
	var saves: Array[String] = []
	if not DirAccess.dir_exists_absolute("user://saves/"):
		return saves
	for file_name in DirAccess.get_files_at("user://saves/"):
		if file_name.ends_with(".dat"):
			saves.append(file_name)
	return saves


## Check if an entity is accounted for in the save system. Returns the save data blob if there is, else none.
## Use sparingly; could get memory intensive.
func entity_in_save(ref_id:String) -> Option:
	var manager := SKEntityManager.instance
	if manager and manager.removed_entities.has(StringName(ref_id)):
		return Option.none()
	if not _snapshot.is_empty():
		var entries: Dictionary = _snapshot.get("entity_data", {})
		return Option.from(entries[ref_id]) if entries.has(ref_id) else Option.none()
	var most_recent = _get_most_recent_savegame() # get most recent filepath
	# if there was no recent save, it isn't here
	if not most_recent.some():
		return Option.none()
	# deserialize
	var _save_file := FileAccess.open(most_recent.unwrap(), FileAccess.READ)
	if not _save_file:
		push_warning("SaveSystem: Could not open save file for entity lookup: '%s'." % most_recent.unwrap())
		return Option.none()
	var deserialized_data:Dictionary = _deserialize(_save_file.get_as_text())
	if not deserialized_data:
		return Option.none()
	var entity_data:Dictionary = deserialized_data.get("entity_data", {})
	if entity_data.has(ref_id):
		# if the data has it, return the blob
		return Option.from(entity_data[ref_id])
	else:
		# else, it's not here.
		return Option.none()


## Gets the filepath for the most recent savegame. It is sorted by file modification time.
func _get_most_recent_savegame() -> Option:
	if not DirAccess.dir_exists_absolute("user://saves/"):
		return Option.none()

	var dir_files:Array[String] = []
	for file_name in DirAccess.get_files_at("user://saves/"):
		if file_name.ends_with(".dat"):
			dir_files.append(file_name)
	# if no saves, we got none
	if dir_files.is_empty():
		return Option.none()
	# sort by modified time
	dir_files.sort_custom(func(a:String, b:String): return FileAccess.get_modified_time("user://saves/%s" % a) < FileAccess.get_modified_time("user://saves/%s" % b))
	var most_recent_file:String = dir_files.pop_back()
	# format
	return Option.from("user://saves/%s" % most_recent_file)


## Turn the save game blob into a string.
## You can change this to use whatever system you want. By default, it uses JSON because that comes with Godot.
func _serialize(data:Dictionary) -> String:
	return JSON.stringify(data, "\t" if ProjectSettings.get_setting("skelerealms/savegame_indents") else "", true, true)


## Turn a string into a data blob.
## Like with [method _serialize], you can write your own.
func _deserialize(text:String) -> Dictionary:
	var parser := JSON.new()
	if parser.parse(text) != OK:
		return {}
	return parser.data if parser.data is Dictionary else {}


## Apply registered migrations to bring a save up to [constant SAVE_SCHEMA_VERSION].
func _apply_migrations(data: Dictionary) -> Dictionary:
	var version: int = data.get("schema_version", 0)
	while version < SAVE_SCHEMA_VERSION:
		if _migrations.has(version):
			data = _migrations[version].call(data)
		version += 1
		data["schema_version"] = version
	return data


## Compute a FNV-1a 32-bit checksum for corruption detection.
func _compute_checksum(text: String) -> String:
	var hash_val: int = 0x811c9dc5
	for i in range(text.length()):
		hash_val = hash_val ^ text.unicode_at(i)
		# Multiply by FNV prime, keeping 32-bit unsigned
		hash_val = (hash_val * 0x01000193) & 0xFFFFFFFF
	# Format as zero-padded 8-char hex string
	return "%08x" % hash_val


## Migrate a v1 save to v2.
## v1 stored entity position/unique as raw Variant values that became strings
## after JSON round-trip. v2 stores position as [x,y,z] array, rotation as
## [x,y,z,w] array, and adds form_id.
func _migrate_v1_to_v2(data: Dictionary) -> Dictionary:
	var entity_data: Dictionary = data.get("entity_data", {})
	for entity_id in entity_data:
		var entry: Dictionary = entity_data[entity_id]
		if not entry.has("entity_data"):
			continue
		var ed: Dictionary = entry["entity_data"]

		# Convert position from string "(x, y, z)" to [x, y, z] array
		if ed.has("position") and ed["position"] is String:
			var pos_str: String = ed["position"]
			# Strip parentheses and parse
			pos_str = pos_str.replace("(", "").replace(")", "").strip_edges()
			var parts := pos_str.split(",")
			if parts.size() >= 3:
				ed["position"] = [parts[0].strip_edges().to_float(), parts[1].strip_edges().to_float(), parts[2].strip_edges().to_float()]

		# Convert unique from string "true"/"false" to bool
		if ed.has("unique") and ed["unique"] is String:
			ed["unique"] = ed["unique"].to_lower() == "true"

		# Add rotation if missing (identity quaternion)
		if not ed.has("rotation"):
			ed["rotation"] = [0.0, 0.0, 0.0, 1.0]

		# Add form_id if missing
		if not ed.has("form_id"):
			ed["form_id"] = ""

	# Migrate game_info key type: v1 used StringName &"world_time", v2 uses "world_time"
	var game_info: Dictionary = data.get("game_info", {})
	for node_name in game_info:
		var node_data: Dictionary = game_info[node_name]
		# If world_time was stored under a StringName key, re-key it as a string
		if node_data.has(&"world_time") and not node_data.has("world_time"):
			node_data["world_time"] = node_data[&"world_time"]
			node_data.erase(&"world_time")

	return data


## v3 persists deliberate entity deletion separately from cache eviction.
## Older saves contain no durable tombstone history to recover.
func _migrate_v2_to_v3(data:Dictionary) -> Dictionary:
	if not data.has("removed_entities"):
		data["removed_entities"] = []
	return data
