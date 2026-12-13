@tool
class_name SKModLoadPlan
extends RefCounted


static func discover(directory:String) -> Array[ModManifest]:
	var manifests:Array[ModManifest] = []
	if not DirAccess.dir_exists_absolute(directory):
		return manifests
	for file in DirAccess.get_files_at(directory):
		var path := directory.path_join(file.trim_suffix(".remap"))
		if path.get_extension() in ["tres", "res"]:
			var resource := ResourceLoader.load(path)
			if resource is ModManifest and not manifests.has(resource):
				manifests.append(resource)
	for subfolder in DirAccess.get_directories_at(directory):
		manifests.append_array(discover(directory.path_join(subfolder)))
	return manifests


static func resolve(manifests:Array[ModManifest], installed:Array[StringName], base_records:Dictionary) -> Dictionary:
	var pending:Dictionary[StringName, ModManifest] = {}
	var blocked:Dictionary[StringName, String] = {}
	var ready := installed.duplicate()
	for manifest in manifests:
		var id := manifest.mod_id
		if id.is_empty() or ready.has(id):
			continue
		if pending.has(id):
			blocked[id] = "Duplicate mod ID"
		else:
			pending[id] = manifest
	var ids := pending.keys()
	ids.sort()
	var ordered:Array[ModManifest] = []
	var changes:Array[Dictionary] = []
	var providers := base_records.duplicate()
	var progressed := true
	while progressed:
		progressed = false
		for id in ids:
			if id in ready or blocked.has(id):
				continue
			var manifest := pending[id]
			var missing := manifest.dependencies.filter(func(dependency:StringName): return not ready.has(dependency))
			if not missing.is_empty():
				continue
			ready.append(id)
			ordered.append(manifest)
			progressed = true
			append_record_changes(manifest, changes, providers)
	for id in ids:
		if not ready.has(id) and not blocked.has(id):
			var waiting_on := pending[id].dependencies.filter(func(dependency:StringName): return not ready.has(dependency))
			blocked[id] = "Unavailable or cyclic dependencies: " + ", ".join(waiting_on)
	return {order = ordered, blocked = blocked, changes = changes, providers = providers}


static func append_record_changes(manifest:ModManifest, changes:Array[Dictionary], providers:Dictionary) -> void:
	for key in record_keys(manifest):
		changes.append({record = key, mod = manifest.mod_id, overrides = providers.get(key, "")})
		providers[key] = manifest.mod_id


static func record_keys(manifest:ModManifest) -> PackedStringArray:
	var keys := PackedStringArray()
	for record in manifest.covens:
		if record:
			keys.append("Faction/" + String(record.coven_id))
	for record in manifest.quests:
		if record:
			keys.append("Quest/" + String(record.id))
	for record in manifest.dialogues:
		if record:
			keys.append("Dialogue/" + String(record.id))
	return keys


static func base_records(config:SKConfig, covens:Array) -> Dictionary:
	var baseline := ModManifest.new()
	baseline.covens.assign(covens)
	if config:
		baseline.quests = config.quests
		baseline.dialogues = config.dialogues
	var records := {}
	for key in record_keys(baseline):
		records[key] = "Base game"
	return records
