class_name ScriptComponent
extends SKEntityComponent
## This class can be bound to any entity and acts as a way to make ad-hoc components, to fill the role Papyrus plays in Creation Kit.
## To create a script for this, simply extend this class, and add it to the [RefData] or [InstanceData] of the appropriate object. 
## If you want to add a custom script to a world object instead, you can.... write a normal script...


## Stores references to all components of this entity, save for this one.
## Dictionary layout is "ComponentType" : SKEntityComponent.
## This is declared in _ready(), so be careful when overriding.
var _components:Dictionary[String, SKEntityComponent] = {}


func _init(sc:Script = null) -> void:
	name = "ScriptComponent"
	if sc == null:
		return
	# Reject scripts that do not actually inherit ScriptComponent instead of
	# replacing the component with an arbitrary Node-derived script.
	var inherited := sc.get_base_script()
	var valid := false
	while inherited != null:
		if inherited == get_script():
			valid = true
			break
		inherited = inherited.get_base_script()
	if not valid:
		push_warning("The script does not inherit ScriptComponent. Ignoring it.")
		return
	set_script(sc)


## Store refs to other components on this entity. Runtime-added components must
## not await the one-shot `instantiated` signal that already fired.
func _ready() -> void:
	super._ready()
	_collect_components()
	if not parent_entity.is_node_ready():
		parent_entity.instantiated.connect(_collect_components, CONNECT_ONE_SHOT)


func _collect_components() -> void:
	if parent_entity == null:
		return
	_components.clear()
	for c in parent_entity.get_children():
		if c == self:
			continue
		_components[c.name] = c
