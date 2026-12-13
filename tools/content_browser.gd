@tool
extends VBoxContainer
## Project-wide index of standalone Skelerealms records.

signal open_requested(record:Resource)
signal world_location_requested(world:WorldspaceDefinition, coords:Variant)
signal records_changed

const References := preload("res://addons/skelerealms/tools/content_references.gd")
const LinkAudit := preload("res://addons/skelerealms/tools/content_link_audit.gd")
const WorldAudit := preload("res://addons/skelerealms/tools/world_project_audit.gd")
const GraphRecoveryBrowser := preload("res://addons/skelerealms/tools/graph_recovery_browser.gd")
const EntityScenes := preload("res://addons/skelerealms/tools/entity_scene_authoring.gd")
const ModExport := preload("res://addons/skelerealms/tools/mod_export.gd")
const PerkTree := preload("res://addons/skelerealms/tools/perk_tree_editor.gd")
const SCRIPTS := "res://addons/skelerealms/scripts/"
const WORLD_SCRIPT := "world/worldspace_definition.gd"
const TYPES := [
	{label = "Worldspace", script = WORLD_SCRIPT, id = &"id"},
	{label = "Quest", script = "quests/quest_definition.gd", id = &"id", title = &"quest_name", domain = &"quest"},
	{label = "Dialogue", script = "dialogue/dialogue_definition.gd", id = &"id", domain = &"dialogue"},
	{label = "Faction (Coven)", script = "covens/coven.gd", id = &"coven_id", domain = &"faction"},
	{label = "Weapon", script = "weapons/weapon_definition.gd", id = &"id", title = &"display_name"},
	{label = "Settlement Blueprint", script = "settlements/settlement_blueprint.gd", id = &"id", title = &"display_name"},
	{label = "Ship Module", script = "space/ship_module_definition.gd", id = &"id", title = &"display_name"},
	{label = "Mod Manifest", script = "mods/mod_manifest.gd", id = &"mod_id", title = &"mod_name", domain = &"mod"},
	{label = "Spell", script = "spell_casting/spell.gd", create = "spell_casting/effect_spell.gd", id = &"spell_name"},
	{label = "Status Effect", script = "misc/status_effect.gd", create = "misc/vital_rate_effect.gd", id = &"name"},
	{label = "Perk", script = "progression/perk.gd", id = &"id", title = &"perk_name"},
]

const SCAN_BUDGET_USEC := 3000

var _records:Array[Dictionary] = []
var _pending_records:Array[Dictionary] = []
var _paths:PackedStringArray
var _reference_sources:PackedStringArray
var _cursor := 0
var _needs_scan := true
var _index_requested := false
var _search:LineEdit
var _category:OptionButton
var _issues_only:CheckButton
var _id_counts:Dictionary[String, int] = {}
var _tree:Tree
var _open:Button
var _inspect:Button
var _locate:Button
var _copy:Button
var _where_used:Button
var _add_to_story_button:Button
var _register_button:Button
var _perk_tree:PerkTree
var _export_mod_button:Button
var _mod_export:ModExport
var _references:References
var _link_audit:LinkAudit
var _world_audit:WorldAudit
var _graph_recovery:GraphRecoveryBrowser
var _summary:Label
var _notice:Label
var _selected_path := ""


func _ready() -> void:
	name = "SkelerealmsContentBrowser"
	custom_minimum_size.y = 330
	var toolbar := HBoxContainer.new()
	add_child(toolbar)
	_search = LineEdit.new()
	_search.placeholder_text = "Search by name, ID, or path…"
	_search.clear_button_enabled = true
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search.text_changed.connect(func(_query:String): _show_records())
	_search.text_submitted.connect(func(_query:String): _open_selected())
	toolbar.add_child(_search)
	_category = OptionButton.new()
	_category.add_item("All Types")
	_category.item_selected.connect(func(_index:int): _show_records())
	toolbar.add_child(_category)
	_issues_only = CheckButton.new()
	_issues_only.text = "ID Issues"
	_issues_only.tooltip_text = "Show records with missing or duplicate IDs within their type."
	_issues_only.toggled.connect(func(_pressed:bool): _show_records())
	toolbar.add_child(_issues_only)
	var create := MenuButton.new()
	create.text = "New Record"
	create.flat = false
	create.icon = EditorInterface.get_editor_theme().get_icon(&"Add", &"EditorIcons")
	for index in TYPES.size():
		_category.add_item(TYPES[index].label)
		create.get_popup().add_item(TYPES[index].label, index)
	var creation_menu := create.get_popup()
	creation_menu.add_separator()
	creation_menu.add_item("NPC Template", TYPES.size())
	creation_menu.add_item("Item Template", TYPES.size() + 1)
	creation_menu.id_pressed.connect(_choose_new_path)
	toolbar.add_child(create)
	_button(toolbar, "Refresh", invalidate)
	_button(toolbar, "Audit Links", _open_link_audit)
	_button(toolbar, "Audit Worlds", _open_world_audit)
	_perk_tree = PerkTree.new()
	_perk_tree.hide()
	add_child(_perk_tree)
	_button(toolbar, "Perk Tree…", func(): open_perk_tree())
	records_changed.connect(_refresh_perk_tree)
	_graph_recovery = GraphRecoveryBrowser.new()
	_graph_recovery.open_requested.connect(open_requested.emit)
	add_child(_graph_recovery)
	_button(toolbar, "Graph Drafts…", _graph_recovery.open)

	_tree = Tree.new()
	_tree.columns = 4
	_tree.hide_root = true
	_tree.column_titles_visible = true
	for index in _tree.columns:
		_tree.set_column_title(index, ["Name", "Type", "ID", "Project File"][index])
	_tree.set_column_expand_ratio(3, 2)
	_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tree.item_selected.connect(_selection_changed)
	_tree.nothing_selected.connect(_selection_changed)
	_tree.item_activated.connect(_open_selected)
	add_child(_tree)

	var actions := HBoxContainer.new()
	add_child(actions)
	_open = _button(actions, "Open", _open_selected)
	_inspect = _button(actions, "Inspect", _inspect_selected)
	_locate = _button(actions, "Show in Files", _locate_selected)
	_copy = _button(actions, "Copy ID", _copy_id)
	_where_used = _button(actions, "Where Used", _find_references)
	_add_to_story_button = _button(actions, "Add to Story", _add_selected_to_story)
	_add_to_story_button.name = "AddToStory"
	_add_to_story_button.tooltip_text = "Add this record to the project's startup story catalog and save the SKConfig."
	_register_button = _button(actions, "Register Effect", _register_selected_record)
	_register_button.tooltip_text = "Register this record by ID in the current project's saved SKConfig."
	_export_mod_button = _button(actions, "Inspect & Export Mod…", _export_selected_mod)
	_mod_export = ModExport.new()
	add_child(_mod_export)
	_summary = Label.new()
	_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	actions.add_child(_summary)
	_notice = Label.new()
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice.hide()
	add_child(_notice)
	_references = References.new()
	_references.resource_open_requested.connect(open_requested.emit)
	add_child(_references)
	_link_audit = LinkAudit.new()
	_link_audit.source_open_requested.connect(_open_audit_source)
	records_changed.connect(_start_link_audit)
	add_child(_link_audit)
	_world_audit = WorldAudit.new()
	_world_audit.world_open_requested.connect(_open_world_result)
	_world_audit.refresh_requested.connect(_refresh_world_audit)
	records_changed.connect(_start_world_audit)
	add_child(_world_audit)
	_selection_changed()
	visibility_changed.connect(_resume_if_visible)
	EditorInterface.get_resource_filesystem().filesystem_changed.connect(invalidate)
	_resume_if_visible()


func focus_search() -> void:
	_search.grab_focus()


func invalidate() -> void:
	_needs_scan = true
	_resume_if_visible()


func record_saved(record:Resource) -> void:
	if record is Perk:
		_perk_tree.record_saved(record)
	invalidate()


func _resume_if_visible() -> void:
	set_process((is_visible_in_tree() or _index_requested) and is_indexing())


func is_indexing() -> bool:
	return _needs_scan or _cursor < _paths.size()


func request_index() -> void:
	_index_requested = is_indexing()
	_resume_if_visible()


func choices_for(domain:StringName) -> Array[Dictionary]:
	var choices:Array[Dictionary] = []
	for row in _records:
		if TYPES[row.type].get("domain", &"") != domain or row.id.strip_edges().is_empty():
			continue
		var choice := row.duplicate()
		choice.ambiguous = _id_counts.get(_id_key(row), 0) > 1
		choices.append(choice)
	return choices


func _process(_delta:float) -> void:
	var filesystem := EditorInterface.get_resource_filesystem()
	if filesystem.is_scanning():
		_summary.text = "Waiting for Godot's file scan…"
		return
	if _needs_scan:
		_needs_scan = false
		_paths.clear()
		_reference_sources.clear()
		_collect_paths(filesystem.get_filesystem())
		_pending_records.clear()
		_cursor = 0
	var deadline := Time.get_ticks_usec() + SCAN_BUDGET_USEC
	while _cursor < _paths.size():
		_index_path(_paths[_cursor])
		_cursor += 1
		if Time.get_ticks_usec() >= deadline:
			break
	if _cursor < _paths.size():
		_summary.text = "Indexing %d / %d resources…" % [_cursor, _paths.size()]
	else:
		_records = _pending_records.duplicate()
		_id_counts.clear()
		for row in _records:
			var key := _id_key(row)
			_id_counts[key] = _id_counts.get(key, 0) + 1
		_records.sort_custom(func(left:Dictionary, right:Dictionary) -> bool:
			var order: int = left.title.naturalnocasecmp_to(right.title)
			return order < 0 if order != 0 else left.path < right.path
		)
		_show_records()
		_index_requested = false
		_resume_if_visible()
		records_changed.emit()


func _collect_paths(folder:EditorFileSystemDirectory) -> void:
	if not folder:
		return
	for index in folder.get_file_count():
		var extension := folder.get_file(index).get_extension().to_lower()
		var path := folder.get_file_path(index)
		if extension in ["tres", "res"]:
			_paths.append(path)
		if extension in ["tres", "res", "tscn", "scn"]:
			_reference_sources.append(path)
	for index in folder.get_subdir_count():
		_collect_paths(folder.get_subdir(index))


func _index_path(path:String) -> void:
	if not FileAccess.file_exists(path):
		return
	# Script dependencies also identify older .tres files without script_class metadata.
	var has_script := false
	for dependency in ResourceLoader.get_dependencies(path):
		var extension := dependency.get_slice("::", dependency.get_slice_count("::") - 1).get_extension()
		if extension in ["gd", "cs"]:
			has_script = true
			break
	if not has_script:
		return
	var record := ResourceLoader.load(path)
	if not record:
		return
	var script:Script = record.get_script()
	while script:
		for index in TYPES.size():
			if script.resource_path == SCRIPTS + TYPES[index].script:
				_pending_records.append(_describe(path, record, index))
				return
		script = script.get_base_script()


func _describe(path:String, record:Resource, type:int) -> Dictionary:
	var spec:Dictionary = TYPES[type]
	var title := str(record.get(spec.title)).strip_edges() if spec.has("title") else ""
	if title.is_empty():
		title = record.resource_name.strip_edges()
	if title.is_empty():
		title = path.get_file().get_basename().capitalize()
	var id := str(record.get(spec.id))
	var query := ("%s %s %s %s" % [title, spec.label, id, path]).to_lower()
	return {path = path, title = title, id = id, type = type, query = query}


func _id_key(row:Dictionary) -> String:
	return "%d:%s" % [row.type, row.id]


func _id_issue(row:Dictionary) -> String:
	if row.id.strip_edges().is_empty():
		return "Missing ID"
	if _id_counts.get(_id_key(row), 0) > 1:
		return "Duplicate ID within this record type"
	return ""


func _show_records() -> void:
	var query := _search.text.strip_edges().to_lower()
	var type := _category.selected - 1
	var previous := _selected_path
	_tree.clear()
	var root := _tree.create_item()
	var count := 0
	var issue_count := 0
	var selected:TreeItem
	for row in _records:
		var issue := _id_issue(row)
		if not issue.is_empty():
			issue_count += 1
		elif _issues_only.button_pressed:
			continue
		if type >= 0 and row.type != type:
			continue
		if not query.is_empty() and not row.query.contains(query):
			continue
		var item := _tree.create_item(root)
		item.set_text(0, row.title)
		item.set_tooltip_text(0, row.title)
		item.set_text(1, TYPES[row.type].label)
		item.set_metadata(1, row.type)
		item.set_text(2, row.id)
		item.set_metadata(2, row.id)
		item.set_tooltip_text(2, row.id)
		if not issue.is_empty():
			item.set_icon(2, get_theme_icon(&"StatusWarning", &"EditorIcons"))
			item.set_tooltip_text(2, ("%s\n%s" % [row.id, issue]) if not row.id.is_empty() else issue)
		item.set_text(3, row.path.trim_prefix("res://"))
		item.set_tooltip_text(3, row.path)
		item.set_metadata(0, row.path)
		if row.path == previous:
			selected = item
		count += 1
	if selected:
		selected.select(0)
	elif count == 1:
		root.get_first_child().select(0)
	_selection_changed()
	_summary.text = "%d of %d records" % [count, _records.size()]
	if issue_count > 0:
		_summary.text += "   ·   %d ID issues" % issue_count


func _selection_changed() -> void:
	var item := _tree.get_selected()
	_selected_path = item.get_metadata(0) if item else ""
	for button in [_open, _inspect, _locate, _where_used]:
		button.disabled = not item
	_copy.disabled = not item or str(item.get_metadata(2)).strip_edges().is_empty()
	var domain:StringName = TYPES[item.get_metadata(1)].get("domain", &"") if item else &""
	_add_to_story_button.visible = domain in [&"quest", &"dialogue"]
	var script_path:String = TYPES[item.get_metadata(1)].script if item else ""
	_register_button.visible = script_path in ["misc/status_effect.gd", "progression/perk.gd"]
	_register_button.text = "Register Perk" if script_path == "progression/perk.gd" else "Register Effect"
	_register_button.disabled = _copy.disabled
	_export_mod_button.visible = domain == &"mod"
	_add_to_story_button.disabled = _copy.disabled


func _open_selected() -> void:
	var record := _load_selection()
	if record:
		open_requested.emit(record)


func _inspect_selected() -> void:
	var record := _load_selection()
	if record:
		EditorInterface.inspect_object(record)


func _export_selected_mod() -> void:
	var manifest := _load_selection() as ModManifest
	if manifest:
		_mod_export.open_manifest(manifest)


func _add_selected_to_story() -> void:
	var record := _load_selection()
	if not (record is QuestDefinition or record is DialogueDefinition):
		return
	var id := StringName(record.get("id"))
	if id.is_empty():
		_show_notice("Give the story record an ID before adding it.")
		return
	var path := str(ProjectSettings.get_setting("skelerealms/config_path", ""))
	var config := ResourceLoader.load(path) as SKConfig if not path.is_empty() and ResourceLoader.exists(path) else null
	if not config or not path.begins_with("res://") or path.contains("::"):
		_show_notice("Set skelerealms/config_path to a saved SKConfig in this project.")
		return
	var field := &"quests" if record is QuestDefinition else &"dialogues"
	var original:Array = config.get(field)
	for existing:Resource in original:
		if existing and existing.get("id") == id:
			if existing.resource_path == record.resource_path:
				_show_notice("%s is already in the Story catalog." % id)
			else:
				var source := existing.resource_path.get_file() if not existing.resource_path.is_empty() else "an embedded record"
				_show_notice("The Story catalog already uses %s for %s." % [id, source])
			return
	var updated := original.duplicate()
	updated.append(record)
	config.set(field, updated)
	var result := ResourceSaver.save(config, path)
	if result != OK:
		config.set(field, original)
		_show_notice("Could not save the Story catalog (%s)." % error_string(result))
		return
	config.emit_changed()
	_show_notice("Added %s to the Story catalog in %s." % [id, path.get_file()])


func _register_selected_record() -> void:
	var record := _load_selection()
	if not (record is StatusEffect or record is Perk):
		return
	var id_property := &"name" if record is StatusEffect else &"id"
	var field := &"status_effects" if record is StatusEffect else &"perks"
	var id := StringName(record.get(id_property))
	if String(id).strip_edges().is_empty():
		_show_notice("Give this record an ID before registering it.")
		return
	var path := String(ProjectSettings.get_setting("skelerealms/config_path", ""))
	var config := ResourceLoader.load(path) as SKConfig if not path.is_empty() and ResourceLoader.exists(path) else null
	if not config or not path.begins_with("res://") or path.contains("::"):
		_show_notice("Set skelerealms/config_path to a saved SKConfig in this project.")
		return
	var previous:Array = config.get(field)
	for registered:Resource in previous:
		if registered and registered.get(id_property) == id:
			var label := registered.resource_path.get_file()
			_show_notice("%s is already registered in %s." % [id, label if not label.is_empty() else path.get_file()])
			return
	var updated := previous.duplicate()
	updated.append(record)
	config.set(field, updated)
	var result := ResourceSaver.save(config, path)
	if result != OK:
		config.set(field, previous)
		_show_notice("Could not save the startup registry (%s)." % error_string(result))
		return
	config.emit_changed()
	_show_notice("Registered %s in %s." % [id, path.get_file()])


func open_perk_tree(focus:Perk = null) -> void:
	var records := _perk_records()
	if focus and focus not in records:
		records.append(focus)
	_perk_tree.open_tree(records, focus)
	request_index()


func _refresh_perk_tree() -> void:
	if _perk_tree.visible:
		_perk_tree.set_records(_perk_records())


func _perk_records() -> Array[Perk]:
	var perks:Array[Perk] = []
	for row in _records:
		if TYPES[row.type].script == "progression/perk.gd" and ResourceLoader.exists(row.path):
			var perk := ResourceLoader.load(row.path) as Perk
			if perk:
				perks.append(perk)
	return perks


func _locate_selected() -> void:
	if not _selected_path.is_empty():
		EditorInterface.get_file_system_dock().navigate_to_path(_selected_path)


func _copy_id() -> void:
	var item := _tree.get_selected()
	if item:
		DisplayServer.clipboard_set(str(item.get_metadata(2)))


func _find_references() -> void:
	var item := _tree.get_selected()
	if item and not _selected_path.is_empty():
		var key := _id_key({type = item.get_metadata(1), id = item.get_metadata(2)})
		_references.browse(_selected_path, _reference_sources, _id_counts.get(key, 0) > 1)


func _open_link_audit() -> void:
	_link_audit.open_audit()
	request_index()
	if not is_indexing():
		_start_link_audit()


func _start_link_audit() -> void:
	if not _link_audit.waiting_for_catalog:
		return
	var targets := PackedStringArray()
	for row in _records:
		if TYPES[row.type].has("domain"):
			targets.append(row.path)
	_link_audit.start(targets, _reference_sources)


func _open_world_audit() -> void:
	_world_audit.open_audit()
	request_index()
	if not is_indexing():
		_start_world_audit()


func _start_world_audit() -> void:
	if not _world_audit.waiting_for_catalog:
		return
	var paths := PackedStringArray()
	for row in _records:
		if TYPES[row.type].script == WORLD_SCRIPT:
			paths.append(row.path)
	_world_audit.start(paths)


func _refresh_world_audit() -> void:
	EditorInterface.get_resource_filesystem().scan()
	invalidate()
	request_index()


func _open_world_result(path:String, coords:Variant) -> void:
	var world := ResourceLoader.load(path) as WorldspaceDefinition if FileAccess.file_exists(path) else null
	if world:
		world_location_requested.emit(world, coords)
	else:
		_show_notice("The source worldspace could not be opened. Refresh the catalog.")


func _open_audit_source(path:String) -> void:
	if not FileAccess.file_exists(path):
		_show_notice("The source file moved or was removed. Refresh the catalog.")
		return
	if path.get_extension().to_lower() in ["tscn", "scn"]:
		EditorInterface.open_scene_from_path(path)
	else:
		var record := ResourceLoader.load(path)
		if record:
			open_requested.emit(record)


func _load_selection() -> Resource:
	if _selected_path.is_empty():
		return null
	if ResourceLoader.exists(_selected_path):
		var record := ResourceLoader.load(_selected_path)
		if record:
			_notice.hide()
			return record
	_show_notice("The record could not be loaded. Refresh the browser after fixing the file.")
	return null


func _choose_new_path(type:int) -> void:
	var entity_template := type >= TYPES.size()
	var chooser := EditorFileDialog.new()
	if entity_template:
		var folder := EntityScenes.folder()
		if not folder.begins_with("res://") or DirAccess.make_dir_recursive_absolute(folder) != OK:
			_show_notice("Set a project folder for skelerealms/entities_path before creating a template.")
			chooser.free()
			return
		chooser.title = "New NPC Template" if type == TYPES.size() else "New Item Template"
	else:
		chooser.title = "New %s" % TYPES[type].label
	chooser.access = FileDialog.ACCESS_RESOURCES
	chooser.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	if entity_template:
		chooser.filters = PackedStringArray(["*.tscn ; Entity scene"])
		chooser.current_dir = EntityScenes.folder()
		chooser.file_selected.connect(_create_entity.bind(type == TYPES.size()))
	else:
		chooser.filters = PackedStringArray(["*.tres ; Godot resource"])
		chooser.file_selected.connect(_create_record.bind(type))
	chooser.confirmed.connect(chooser.queue_free)
	chooser.canceled.connect(chooser.queue_free)
	add_child(chooser)
	chooser.popup_centered_clamped(Vector2i(810, 520), 0.85)


func _create_record(path:String, type:int) -> void:
	if not path.begins_with("res://") or path.get_extension().to_lower() != "tres":
		_show_notice("Choose a .tres file inside this project.")
		return
	if FileAccess.file_exists(path):
		_show_notice("Choose a new filename. The existing record was preserved.")
		return
	var spec:Dictionary = TYPES[type]
	var script := load(SCRIPTS + spec.get("create", spec.script)) as GDScript
	var record:Resource = script.new()
	var basename := path.get_file().get_basename()
	var id := basename.to_snake_case()
	record.set(spec.id, id if record.get(spec.id) is String else StringName(id))
	if spec.has("title"):
		record.set(spec.title, basename.capitalize())
	var result := ResourceSaver.save(record, path)
	if result != OK:
		_show_notice("Could not save the record (%s)." % error_string(result))
		return
	record.take_over_path(path)
	EditorInterface.get_resource_filesystem().update_file(path)
	_notice.hide()
	invalidate()
	open_requested.emit(record)


func _create_entity(path:String, npc:bool) -> void:
	var basename := path.get_file().get_basename()
	if not EntityScenes.is_registered_path(path) or path.get_extension().to_lower() != "tscn":
		_show_notice("Save the template as a .tscn scene inside %s." % EntityScenes.folder())
		return
	if basename.is_empty() or basename != basename.validate_node_name():
		_show_notice("Choose a filename that can also be used as the entity's node name.")
		return
	var existing := EntityScenes.duplicate_file(EntityScenes.folder(), basename)
	if not existing.is_empty():
		_show_notice("That entity ID is already in use by %s. Choose a different filename." % existing)
		return
	var source := load(EntityScenes.NPC_TEMPLATE if npc else EntityScenes.ITEM_TEMPLATE) as PackedScene
	var result := EntityScenes.create(path, source)
	if result != OK:
		_show_notice("Could not save the entity template (%s)." % error_string(result))
		return
	EditorInterface.get_resource_filesystem().update_file(path)
	EditorInterface.open_scene_from_path(path)
	_show_notice("Created %s. Configure its components in the Inspector and save the scene." % path.get_file())


func _show_notice(message:String) -> void:
	_notice.text = message
	_notice.show()


func _button(parent:Control, label:String, action:Callable) -> Button:
	var button := Button.new()
	button.text = label
	button.pressed.connect(action)
	parent.add_child(button)
	return button
