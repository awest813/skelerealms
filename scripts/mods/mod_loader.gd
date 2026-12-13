extends Node
## Autoload singleton that discovers and loads [ModManifest] resources.
##
## On game-start the loader scans the directory configured by
## [code]skelerealms/mods_path[/code] (default [code]res://mods[/code])
## for [code].tres[/code] / [code].res[/code] files that are [ModManifest]
## resources, then calls [method load_mod] for each one found.
##
## Mods can also be loaded programmatically at any time by calling
## [method load_mod] directly with a [ModManifest] resource.


## IDs of all successfully loaded mods.
var loaded_mods: Array[StringName] = []
## The applied order and record history for this session, plus current startup blockers.
var last_load_report := _new_load_report()

## Emitted after a mod has been fully applied.
signal mod_loaded(mod_id: StringName, mod_name: String)
signal load_report_changed


static func _new_load_report() -> Dictionary:
	var order:Array[ModManifest] = []
	var changes:Array[Dictionary] = []
	var blocked:Dictionary[StringName, String] = {}
	return {order = order, blocked = blocked, changes = changes, providers = {}, pack_errors = PackedStringArray()}


func _ready() -> void:
	GameInfo.game_started.connect(_load_all_mods)


## Scan [code]skelerealms/mods_path[/code] and load every manifest found.
func _load_all_mods() -> void:
	var mods_path: String = ProjectSettings.get_setting(
		"skelerealms/mods_path", "res://mods"
	)
	last_load_report.pack_errors = _mount_packs()
	_update_base_records()
	var plan := SKModLoadPlan.resolve(SKModLoadPlan.discover(mods_path), loaded_mods, last_load_report.providers)
	last_load_report.blocked = plan.blocked
	for mod_id in plan.blocked:
		push_warning("ModLoader: %s · %s" % [mod_id, plan.blocked[mod_id]])
	for manifest:ModManifest in plan.order:
		_apply_mod(manifest)
	load_report_changed.emit()


func _update_base_records() -> void:
	var base := SKModLoadPlan.base_records(SkeleRealmsGlobal.config, CovenSystem.covens.values())
	last_load_report.providers.merge(base, false)


func _mount_packs() -> PackedStringArray:
	var failed := PackedStringArray()
	var directory: String = ProjectSettings.get_setting("skelerealms/mod_packs_path", "user://mods")
	if not DirAccess.dir_exists_absolute(directory):
		return failed
	var files := DirAccess.get_files_at(directory)
	files.sort()
	for file in files:
		if file.get_extension().to_lower() not in ["pck", "zip"]:
			continue
		var path := directory.path_join(file)
		if _mounted_packs.has(path):
			continue
		if ProjectSettings.load_resource_pack(ProjectSettings.globalize_path(path), false):
			_mounted_packs[path] = true
		else:
			failed.append(file)
	return failed


## Apply all content declared in [param manifest] to the running game.
##
## This is safe to call more than once; manifests with a [member ModManifest.mod_id]
## that has already been loaded are silently skipped.
func load_mod(manifest: ModManifest) -> void:
	_update_base_records()
	if _apply_mod(manifest):
		load_report_changed.emit()


func _apply_mod(manifest:ModManifest) -> bool:
	if manifest.mod_id == &"":
		push_warning("ModLoader: skipping manifest with empty mod_id ('%s')" % manifest.mod_name)
		return false

	if loaded_mods.has(manifest.mod_id):
		push_warning("ModLoader: mod '%s' already loaded — skipping" % manifest.mod_id)
		return false
	for dependency in manifest.dependencies:
		if not loaded_mods.has(dependency):
			push_warning("ModLoader: '%s' requires '%s'." % [manifest.mod_id, dependency])
			return false

	# Register covens
	for coven: Coven in manifest.covens:
		CovenSystem.add_coven(coven)

	# Apply coven opinion overrides
	for override: CovenOpinionOverride in manifest.coven_opinion_overrides:
		CovenSystem.change_opinion(override.coven_id, override.target_coven_id, override.delta)

	# Register quests
	for quest: QuestDefinition in manifest.quests:
		QuestSystem.register_quest(quest)

	# Register dialogues
	for dialogue: DialogueDefinition in manifest.dialogues:
		DialogueSystem.register_dialogue(dialogue)

	loaded_mods.append(manifest.mod_id)
	last_load_report.order.append(manifest)
	# Use the same record keys as the export plan, with the actual applied order.
	SKModLoadPlan.append_record_changes(manifest, last_load_report.changes, last_load_report.providers)
	last_load_report.blocked.erase(manifest.mod_id)
	mod_loaded.emit(manifest.mod_id, manifest.mod_name)
	return true


var _mounted_packs:Dictionary[String, bool] = {}
