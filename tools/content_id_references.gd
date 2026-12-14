@tool
extends RefCounted
## Inspects saved fields whose IDs are resolved by Skelerealms at runtime.

const ADDON := "res://addons/skelerealms/"
const ADDON_SCRIPTS := ADDON + "scripts/"
const MEMBERSHIP_SCRIPT := ADDON_SCRIPTS + "components/covens_component.gd"
const INTERACTION_SCRIPT := ADDON_SCRIPTS + "components/interactive_component.gd"
const SOURCES := {
	&"quest": ["dialogue/dialogue_choice_condition.gd", "dialogue/dialogue_choice_effect.gd"],
	&"dialogue": ["dialogue/dialogue_scene.gd", "components/interactive_component.gd"],
	&"faction": ["dialogue/dialogue_choice_condition.gd", "dialogue/dialogue_choice_effect.gd",
		"covens/coven.gd", "mods/coven_opinion_override.gd", "components/covens_component.gd"],
}

var _domain:StringName
var _id:StringName
var _matching_scripts:Dictionary[String, String]
var _source_path:String
var _visited:Dictionary[int, bool]
var _hits:Array[Dictionary] = []


func choose_target(path:String) -> bool:
	var identity := record_identity(path)
	_domain = identity.get("domain", &"")
	_id = identity.get("id", &"")
	_matching_scripts.clear()
	return not _id.is_empty()


static func record_identity(path:String) -> Dictionary:
	var target := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	if target is QuestDefinition:
		return {domain = &"quest", id = target.id}
	elif target is DialogueDefinition:
		return {domain = &"dialogue", id = target.id}
	elif target is Coven:
		return {domain = &"faction", id = target.coven_id}
	return {}


func links_in(path:String, dependencies:PackedStringArray) -> Array[Dictionary]:
	if not _could_contain_link(path, dependencies):
		return []
	_source_path = path
	_visited.clear()
	_hits = []
	var source := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	if source is PackedScene:
		_scan_scene(source.get_state())
	elif source:
		_scan_resource(source, "", [])
	return _hits


static func resolve_rule(source:Resource, link:Dictionary) -> Resource:
	var owner:Variant = source
	for step in link.route:
		if step is StringName and owner is Resource:
			owner = owner.get(step)
		elif step is int and owner is Array and step < owner.size():
			owner = owner[step]
		else:
			return null
	if owner is not Resource or owner.resource_scene_unique_id != link.owner_id:
		return null
	var owner_path:String = owner.resource_path
	if owner != source and not owner_path.begins_with(source.resource_path + "::"):
		return null
	var fields := _rule_fields(owner)
	if fields.get(link.property) == link.domain and owner.get(link.property) == link.id:
		return owner
	return null


static func inspect_rule(source:Resource, rule:Resource, field:StringName) -> void:
	if source != rule:
		EditorInterface.inspect_object(source)
	EditorInterface.inspect_object(rule, field)
	_focus_id_field.call_deferred(rule, field)


static func _focus_id_field(rule:Resource, field:StringName) -> void:
	var inspector := EditorInterface.get_inspector()
	if inspector.get_edited_object() != rule:
		return
	for editor:EditorProperty in inspector.find_children("*", "EditorProperty", true, false):
		if editor.get_edited_object() == rule and editor.get_edited_property() == field and editor.is_visible_in_tree():
			editor.select(0)
			inspector.ensure_control_visible(editor)
			return


func _could_contain_link(source:String, dependencies:PackedStringArray) -> bool:
	var optional_scene_fields := PackedStringArray()
	for dependency in dependencies:
		var path := dependency.get_slice("::", dependency.get_slice_count("::") - 1)
		if path.begins_with("uid://"):
			var uid := ResourceUID.text_to_id(path)
			if ResourceUID.has_id(uid):
				path = ResourceUID.get_id_path(uid)
		if path.get_extension() not in ["gd", "cs"]:
			continue
		if not _matching_scripts.has(path):
			_matching_scripts[path] = _link_script(path)
		var match_path := _matching_scripts[path]
		if source.get_extension().to_lower() == "tscn" and match_path in [MEMBERSHIP_SCRIPT, INTERACTION_SCRIPT]:
			optional_scene_fields.append("covens" if match_path == MEMBERSHIP_SCRIPT else "dialogue_id")
		elif not match_path.is_empty():
			return true
	return not optional_scene_fields.is_empty() and _has_saved_field(source, optional_scene_fields)


func _has_saved_field(path:String, fields:PackedStringArray) -> bool:
	# Skip templates whose optional links were never serialized.
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		return false
	while not file.eof_reached():
		if file.get_line().get_slice("=", 0).strip_edges() in fields:
			return true
	return false


func _link_script(path:String) -> String:
	if path.begins_with(ADDON):
		return path if _is_link_script(path) else ""
	# Derivations in the project can store the same fields as the built-in types.
	if ResourceLoader.exists(path, "Script"):
		var script := ResourceLoader.load(path, "Script") as Script
		while script:
			if _is_link_script(script.resource_path):
				return script.resource_path
			script = script.get_base_script()
	return ""


func _is_link_script(path:String) -> bool:
	var relative := path.trim_prefix(ADDON_SCRIPTS)
	if not _domain.is_empty():
		return relative in SOURCES[_domain]
	for candidates in SOURCES.values():
		if relative in candidates:
			return true
	return false


func _scan_scene(state:SceneState) -> void:
	for index in state.get_node_count():
		var node_path := str(state.get_node_path(index))
		var prefix := (str(state.get_node_name(index)) if node_path == "." else node_path) + "."
		var script:Script = null
		var membership := {}
		var dialogue_id := &""
		for property in state.get_node_property_count(index):
			var name := state.get_node_property_name(index, property)
			var value:Variant = state.get_node_property_value(index, property)
			if name == &"script":
				script = value as Script
			elif name == &"covens" and value is Dictionary:
				membership = value
			elif name == &"dialogue_id" and value is StringName:
				dialogue_id = value
			_scan_value(value, prefix + str(name))
		if not membership.is_empty() and _has_script_base(script, MEMBERSHIP_SCRIPT):
			for id:StringName in membership:
				_report(&"faction", id, prefix + "covens")
		if not dialogue_id.is_empty() and _has_script_base(script, INTERACTION_SCRIPT):
			_report(&"dialogue", dialogue_id, prefix + "dialogue_id")


func _has_script_base(script:Script, path:String) -> bool:
	while script:
		if script.resource_path == path:
			return true
		script = script.get_base_script()
	return false


func _scan_resource(resource:Resource, prefix:String, route:Variant) -> void:
	var path := resource.resource_path
	if not path.is_empty() and path != _source_path and not path.begins_with(_source_path + "::"):
		return
	var instance_id := resource.get_instance_id()
	if _visited.has(instance_id):
		return
	_visited[instance_id] = true

	var fields := _rule_fields(resource)
	for property:StringName in fields:
		var locator := {}
		if route is Array and (route.is_empty() or not resource.resource_scene_unique_id.is_empty()):
			locator = {route = route, property = property, owner_id = resource.resource_scene_unique_id}
		_report(fields[property], resource.get(property), prefix + str(property), locator)
	if resource is Coven:
		for id:StringName in resource.other_coven_opinions:
			_report(&"faction", id, prefix + "other_coven_opinions")

	for property in resource.get_property_list():
		if property.usage & PROPERTY_USAGE_STORAGE and property.name != &"script":
			var value:Variant = resource.get(property.name)
			if value is Resource or value is Array or value is Dictionary:
				var next:Variant = route + [StringName(property.name)] if route is Array else null
				_scan_value(value, prefix + str(property.name), next)


static func _rule_fields(resource:Resource) -> Dictionary:
	if resource is DialogueChoiceCondition:
		match resource.type:
			"quest_status": return {&"quest_id": &"quest"}
			"faction_min": return {&"faction_id": &"faction"}
	elif resource is DialogueChoiceEffect:
		match resource.type:
			"activate_quest": return {&"quest_id": &"quest"}
			"faction_delta": return {&"faction_id": &"faction"}
	elif resource is DialogueScene:
		return {&"dialogue_id": &"dialogue"}
	elif resource is CovenOpinionOverride:
		return {&"coven_id": &"faction", &"target_coven_id": &"faction"}
	return {}


func _report(domain:StringName, id:StringName, field:String, locator:Dictionary = {}) -> void:
	if not _domain.is_empty() and (_domain != domain or _id != id):
		return
	var hit := {domain = domain, id = id, field = field}
	hit.merge(locator)
	_hits.append(hit)


func _scan_value(value:Variant, location:String, route:Variant = null) -> void:
	if value is Resource and not value is Script:
		_scan_resource(value, location + ".", route)
	elif value is Array:
		for index in value.size():
			var next:Variant = route + [index] if route is Array else null
			_scan_value(value[index], "%s[%d]" % [location, index], next)
	elif value is Dictionary:
		for key in value:
			_scan_value(value[key], "%s[%s]" % [location, key])
