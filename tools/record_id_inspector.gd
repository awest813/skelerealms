@tool
extends EditorInspectorPlugin

const IDProperty := preload("res://addons/skelerealms/tools/record_id_property.gd")
const Browser := preload("res://addons/skelerealms/tools/content_browser.gd")

var browser:Browser


func _can_handle(object:Object) -> bool:
	return (object is DialogueChoiceCondition or object is DialogueChoiceEffect or object is DialogueScene
		or object is CovenOpinionOverride or object is InteractiveComponent)


func _parse_property(object:Object, type:Variant.Type, name:String, _hint:PropertyHint, _hint_string:String, _usage:int, _wide:bool) -> bool:
	if type != TYPE_STRING_NAME:
		return false
	var domain := _domain_for(object, name)
	if domain.is_empty():
		return false
	var editor := IDProperty.new()
	editor.domain = domain
	editor.browser = browser
	add_property_editor(name, editor)
	return true


func _domain_for(object:Object, name:String) -> StringName:
	if object is DialogueChoiceCondition or object is DialogueChoiceEffect:
		match name:
			"quest_id": return &"quest"
			"faction_id": return &"faction"
	elif (object is DialogueScene or object is InteractiveComponent) and name == "dialogue_id":
		return &"dialogue"
	elif object is CovenOpinionOverride and name in ["coven_id", "target_coven_id"]:
		return &"faction"
	return &""
