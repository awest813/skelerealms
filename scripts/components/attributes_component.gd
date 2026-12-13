class_name AttributesComponent
extends SKEntityComponent
## Holds the attributes of an SKEntity, such as the D&D abilities - Charisma, Dexterity, etc.


## The attributes of this SKEntity.
## It is in a dictionary so you can add, remove, and customize at will.
@export var attributes:Dictionary:
	get:
		return attributes
	set(val):
		attributes = val
		dirty = true
# I yearn for Ruby's symbols, but StingName is an adequate substitute.
# I yearn for ruby just in general.

func _init() -> void:
	name = "AttributesComponent"


## Emitted when an attribute changes through [method set_attribute] / [method modify_attribute].
signal attribute_changed(attribute:StringName, old_value:Variant, new_value:Variant)


## Value of [param attribute], or [param default] when absent.
func get_attribute(attribute:StringName, default:Variant = 0) -> Variant:
	if attributes.has(attribute): return attributes[attribute]
	if attributes.has(String(attribute)): return attributes[String(attribute)]
	return default


## Attribute value plus the matching PerkSystem stat bonus ("attr_<name>").
func get_effective_attribute(attribute:StringName) -> float:
	var raw:Variant = get_attribute(attribute, 0)
	var base := float(raw) if (raw is int or raw is float) else 0.0
	var ps := get_node_or_null(^"/root/PerkSystem")
	if ps and parent_entity and ps.has_method(&"get_stat"):
		return float(ps.get_stat(parent_entity, StringName("attr_%s" % attribute), base))
	return base


func set_attribute(attribute:StringName, value:Variant) -> void:
	var key:Variant = String(attribute) if attributes.has(String(attribute)) and not attributes.has(attribute) else attribute
	var old:Variant = attributes.get(key)
	if old == value and attributes.has(key): return
	attributes[key] = value
	dirty = true
	attribute_changed.emit(attribute, old, value)


## Add [param amount] to a numeric attribute (missing counts as 0).
func modify_attribute(attribute:StringName, amount:float) -> void:
	var cur:Variant = get_attribute(attribute, 0)
	if not (cur is int or cur is float) or not is_finite(amount): return
	var next:Variant = cur + int(amount) if cur is int and amount == floorf(amount) else float(cur) + amount
	set_attribute(attribute, next)


func save() -> Dictionary:
	dirty = false
	# Copy so later edits never mutate a snapshot that is already in a save file.
	return attributes.duplicate(true)


func load_data(data:Dictionary) -> void:
	# JSON loads every number as a float; restore whole numbers as ints so
	# int comparisons/formatting keep working after a reload.
	var restored := {}
	for k in data:
		var v:Variant = data[k]
		if v is float and is_finite(v) and v == floorf(v) and absf(v) < 9.0e15:
			v = int(v)
		restored[k] = v
	attributes = restored
	dirty = false


func gather_debug_info() -> String:
	return """
[b]AttributesComponent[/b]
	Attributes: 
%s
""" % [
	JSON.stringify(attributes, '\t').indent("\t\t")
]
