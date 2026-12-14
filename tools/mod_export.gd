@tool
extends ConfirmationDialog

var _manifest:ModManifest
var _files := PackedStringArray()
var _summary:TextEdit


func _ready() -> void:
	title = "Inspect and Export Mod"
	ok_button_text = "Export PCK…"
	_summary = TextEdit.new()
	_summary.editable = false
	_summary.custom_minimum_size = Vector2(500, 310)
	add_child(_summary)
	confirmed.connect(_choose_destination)


func inspect_manifest(manifest:ModManifest) -> Dictionary:
	var directory := String(ProjectSettings.get_setting("skelerealms/mods_path", "res://mods")).trim_suffix("/")
	var mod_root := directory.path_join(String(manifest.mod_id))
	var errors := PackedStringArray()
	var files := PackedStringArray()
	if not String(manifest.mod_id).is_valid_identifier() or not manifest.resource_path.begins_with(mod_root + "/"):
		errors.append("Use an identifier for Mod ID and save the manifest in %s/<mod_id>/." % directory)
	else:
		_collect_files(manifest.resource_path, mod_root, directory, manifest.dependencies, files, errors)
	var manifests := SKModLoadPlan.discover(directory)
	var covens:Array[Coven] = []
	var coven_dir := String(ProjectSettings.get_setting("skelerealms/covens_path", "res://covens"))
	_collect_covens(coven_dir, covens)
	var config_path := String(ProjectSettings.get_setting("skelerealms/config_path", ""))
	var config := ResourceLoader.load(config_path) as SKConfig if ResourceLoader.exists(config_path) else null
	var plan := SKModLoadPlan.resolve(manifests, [], SKModLoadPlan.base_records(config, covens))
	if plan.blocked.has(manifest.mod_id):
		errors.append(plan.blocked[manifest.mod_id])
	var record_ids := {}
	for key in SKModLoadPlan.record_keys(manifest):
		if key.ends_with("/") or record_ids.has(key):
			errors.append("Empty or repeated record ID in %s." % key)
		record_ids[key] = true
	return {errors = errors, files = files, plan = plan}


func open_manifest(manifest:ModManifest) -> void:
	_manifest = manifest
	var review := inspect_manifest(manifest)
	_files = review.files
	var lines := PackedStringArray(["Mod · " + String(manifest.mod_id),
		"Requires · " + (", ".join(manifest.dependencies) if not manifest.dependencies.is_empty() else "None")])
	var load_order := PackedStringArray()
	for entry:ModManifest in review.plan.order:
		load_order.append(String(entry.mod_id))
	lines.append("Load order · " + " → ".join(load_order))
	for change in review.plan.changes:
		if change.mod == manifest.mod_id or (change.overrides == manifest.mod_id and change.record in SKModLoadPlan.record_keys(manifest)):
			lines.append("%s · %s · %s" % [change.mod, change.record,
				"Adds record" if String(change.overrides).is_empty() else "Overrides " + String(change.overrides)])
	lines.append("Pack files · %d" % _files.size())
	for danger in review.errors:
		lines.append("Resolve before export · " + danger)
	_summary.text = "\n".join(lines)
	get_ok_button().disabled = not review.errors.is_empty() or _files.is_empty()
	popup_centered_clamped(Vector2i(680, 440))


func _choose_destination() -> void:
	var picker := EditorFileDialog.new()
	picker.access = FileDialog.ACCESS_FILESYSTEM
	picker.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	picker.title = "Export Mod PCK"
	picker.filters = PackedStringArray(["*.pck ; Godot resource pack"])
	picker.current_file = String(_manifest.mod_id) + ".pck"
	picker.file_selected.connect(_export)
	picker.confirmed.connect(picker.queue_free)
	picker.canceled.connect(picker.queue_free)
	get_parent().add_child(picker)
	picker.popup_centered_clamped.call_deferred(Vector2i(760, 490))


func _export(path:String) -> void:
	var result := write_pack(path, inspect_manifest(_manifest))
	var response := AcceptDialog.new()
	response.title = "Export Mod"
	response.dialog_text = "Exported to %s" % path if result == OK else "Export failed (%s). Choose a new .pck destination and check the manifest." % error_string(result)
	response.confirmed.connect(response.queue_free)
	get_parent().add_child(response)
	response.popup_centered.call_deferred()


static func write_pack(path:String, review:Dictionary) -> Error:
	if not review.errors.is_empty() or review.files.is_empty() or not path.is_absolute_path() or path.get_extension().to_lower() != "pck":
		return ERR_INVALID_PARAMETER
	if FileAccess.file_exists(path):
		return ERR_ALREADY_EXISTS
	var temporary := path + ".%d.partial" % Time.get_ticks_usec()
	var packer := PCKPacker.new()
	var result := packer.pck_start(temporary)
	if result == OK:
		for file:String in review.files:
			result = packer.add_file(file, file)
			if result != OK:
				break
	if result == OK:
		result = packer.flush()
	packer = null
	if result == OK:
		result = ERR_ALREADY_EXISTS if FileAccess.file_exists(path) else DirAccess.rename_absolute(temporary, path)
	if result != OK and FileAccess.file_exists(temporary):
		DirAccess.remove_absolute(temporary)
	return result


static func _collect_files(path:String, mod_root:String, mods_dir:String, dependencies:Array[StringName],
		files:PackedStringArray, errors:PackedStringArray) -> void:
	if files.has(path):
		return
	if path.get_extension().to_lower() not in ["tres", "res", "tscn", "scn"] or not FileAccess.file_exists(path):
		errors.append("Unsupported or missing mod resource: " + path)
		return
	files.append(path)
	for reference in ResourceLoader.get_dependencies(path):
		var dependency := ""
		for part in reference.split("::"):
			if part.begins_with("res://"):
				dependency = part.simplify_path()
		if dependency.is_empty() or not ResourceLoader.exists(dependency):
			errors.append("Could not resolve dependency %s from %s." % [reference, path])
		elif dependency.begins_with(mod_root + "/"):
			_collect_files(dependency, mod_root, mods_dir, dependencies, files, errors)
		elif dependency.begins_with(mods_dir + "/") and StringName(dependency.trim_prefix(mods_dir + "/").get_slice("/", 0)) not in dependencies:
			errors.append("Declare the mod dependency for %s." % dependency)


static func _collect_covens(directory:String, covens:Array[Coven]) -> void:
	if not DirAccess.dir_exists_absolute(directory):
		return
	for file in DirAccess.get_files_at(directory):
		if file.get_extension() in ["tres", "res"]:
			var resource := ResourceLoader.load(directory.path_join(file))
			if resource is Coven:
				covens.append(resource)
	for folder in DirAccess.get_directories_at(directory):
		_collect_covens(directory.path_join(folder), covens)
