@tool
class_name SKEntity
extends Node
## An entity for the pseudo-ecs. Contains [SKEntityComponent]s.
## These allow constructs such as NPCs and Items to persist even when not in the scene.


@export var form_id: StringName ## This is what [i]kind[/i] of entity it is. For example, Item "awesome_sword" has a form ID of "iron_sword".
@export var world: String ## The world this entity is in.
@export var position:Vector3 ## The entity's position in the world it lives within.
@export var rotation: Quaternion = Quaternion.IDENTITY ## The entity's rotation.
@export var unique:bool = true ## Whether this is the only entity of this setup. Usually used for named NPCs and the like.
## An internal timer of how long this entity has gone without being modified or referenced.
## One it's beyond a certain point, the [SKEntityManager] will mark it for cleanup after a save.
var stale_timer:float
## This is used to prevent items from spawning, even if they are supposed to be in scene.
## For example, items in invcentories should not spawn despite technically being "in the scene".
var supress_spawning:bool
## Cached actor fade distance squared, refreshed once.
var _actor_fade_dist_sq:float = -1.0


## Drop the cached fade distance so the next check re-reads
## skelerealms/actor_fade_distance (worldspace entry).
func refresh_fade_cache() -> void:
	_actor_fade_dist_sq = -1.0
## Whether this entity is in the scene or not.
var in_scene: bool:
	get:
		return in_scene
	set(val):
		if in_scene && !val: # if was in scene and now not
			left_scene.emit()
		if !in_scene && val: # if was not in scene and now is
			entered_scene.emit()
		in_scene = val


## Emitted when an entity leaves a scene.
signal left_scene
## Emitted when an entity enters a scene.
signal entered_scene
## This signal is emitted when all components have been added once [SKEntityManager.add_entity] is called.
## Await this when you want to connect with other nodes.
signal instantiated
## Emitted after the entity and all of its component data have been restored.
signal data_restored


func _init() -> void:
	pass


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	add_to_group("savegame_entity")
	# Children are fully constructed and ready here (unlike _init), so lifecycle
	# hooks can safely query sibling components, connect signals and initialize
	# state such as poise.
	for c in get_children():
		if c is SKEntityComponent:
			c.notify_entity_ready()
	instantiated.emit()


func _enter_tree() -> void:
	if Engine.is_editor_hint():
		return
	if not get_parent() is SKEntityManager:
		push_error("SKEntity '%s' must be a child of SKEntityManager, not '%s'. Removing." % [name, get_parent().name if get_parent() else "null"])
		queue_free()


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	_should_be_in_scene()
	# If we aren't in the scene, start counting up. Otherwise, we are still in the scene with the player and shouldn't depsawn.
	if not in_scene:
		stale_timer += delta
	else:
		stale_timer = 0


## Determine that this entity should be in scene
func _should_be_in_scene() -> void:
	if supress_spawning:
		in_scene = false
		return
	# A player puppet must not cull itself while moving away from an old anchor.
	if has_component("PlayerComponent") and world == str(GameInfo.world):
		in_scene = true
		return
	# if not in correct world
	if GameInfo.world != world:
		in_scene = false
		return
	# Cache squared distance threshold once
	if _actor_fade_dist_sq < 0.0:
		var d:float = ProjectSettings.get_setting("skelerealms/actor_fade_distance")
		_actor_fade_dist_sq = d * d
	# if we are outside of actor fade distance
	var origin := GameInfo.world_origin
	if not is_instance_valid(origin):
		in_scene = false
		return
	if position.distance_squared_to(origin.global_position) > _actor_fade_dist_sq:
		in_scene = false
		return
	in_scene = true


func _on_set_position(p:Vector3) -> void:
	position = p


func _on_set_rotation(q:Quaternion) -> void:
	rotation = q


## Gets a component by the string name.
## Example: [codeblock]
## (e.get_component("NPCComponent") as NPCComponent).kill()
## [/codeblock]
func get_component(type:String) -> SKEntityComponent:
	var n = get_node_or_null(type)
	if n == null:
		push_warning("SKEntity '%s': component '%s' not found." % [name, type])
	return n


## Whether it has a component type or not. Useful for checking the capabilities of an entity.
func has_component(type:String) -> bool:
	return get_node_or_null(type) != null


func add_component(c:SKEntityComponent) -> void:
	add_child(c)
	# Runtime-added components get the same lifecycle hook as authored children.
	if is_inside_tree():
		c.notify_entity_ready()
	# Deprecated ScriptComponents keep a cached component map; refresh it after
	# each runtime addition without holding a long-lived signal connection.
	for child in get_children():
		if child is ScriptComponent and child.has_method("_collect_components"):
			child.call("_collect_components")


func save() -> Dictionary:
	var data:Dictionary = {
		"entity_data": {
			"form_id" = str(form_id),
			"world" = str(world),
			"position" = [position.x, position.y, position.z],
			"rotation" = [rotation.x, rotation.y, rotation.z, rotation.w],
			"unique" = unique,
		},
		"components": {}
	}
	for c in get_children().filter(func(x): return x is SKEntityComponent):
		data["components"][c.name] = (c as SKEntityComponent).save()
	# A snapshot must not retain live component dictionaries (inventories,
	# attributes, etc.), or later gameplay silently mutates an earlier save.
	return data.duplicate(true)


func load_data(data:Dictionary) -> void:
	var ed:Dictionary = data.get("entity_data", {})
	world = ed.get("world", world)
	# Position: accept [x, y, z] array (v2+) or fall back to current value
	var pos_data = ed.get("position", null)
	if pos_data is Array and pos_data.size() >= 3:
		position = Vector3(float(pos_data[0]), float(pos_data[1]), float(pos_data[2]))
	# Rotation: accept [x, y, z, w] array (v2+) or fall back to current value
	var rot_data = ed.get("rotation", null)
	if rot_data is Array and rot_data.size() >= 4:
		rotation = Quaternion(float(rot_data[0]), float(rot_data[1]), float(rot_data[2]), float(rot_data[3]))
	unique = ed.get("unique", unique)
	if ed.has("form_id") and not str(ed["form_id"]).is_empty():
		form_id = StringName(ed["form_id"])

	var components_data:Dictionary = data.get("components", {})
	for d in components_data:
		var comp = get_node_or_null(NodePath(str(d)))
		if comp == null and str(d) == "CovensComponent":
			# Joined a faction at runtime (CovenSystem.join adds the component):
			# recreate it so membership survives a load.
			comp = CovensComponent.new()
			add_component(comp)
		if comp:
			(comp as SKEntityComponent).load_data(components_data[d])
		else:
			push_warning("SKEntity '%s': saved component '%s' not found on entity." % [name, d])

	data_restored.emit()


func reset_data() -> void:
	var manager := SKEntityManager.instance
	if manager == null:
		return
	var asset_id := form_id if form_id != &"" else StringName(name)
	var asset_path := manager.get_disk_data_for_entity(asset_id)
	if asset_path.is_empty():
		push_warning("SKEntity '%s': no disk data found, cannot reset." % name)
		return
	var template_scene := ResourceLoader.load(asset_path) as PackedScene
	if template_scene == null:
		push_warning("SKEntity '%s': template '%s' is not a valid scene." % [name, asset_path])
		return
	var template := template_scene.instantiate() as SKEntity
	if template == null:
		return
	world = template.world
	position = template.position
	rotation = template.rotation
	unique = template.unique
	form_id = template.form_id
	supress_spawning = template.supress_spawning
	stale_timer = 0
	# Restore each component to the template's initial serialized state. This
	# replaces the old _init() re-entry, which duplicated signal connections and
	# never reset component data.
	for c in get_children():
		if not c is SKEntityComponent:
			continue
		var template_component := template.get_node_or_null(String(c.name)) as SKEntityComponent
		if template_component:
			c.load_data(template_component.save())
	template.free()
	data_restored.emit()


func reset_stale_timer() -> void:
	stale_timer = 0


func broadcast_message(msg:String, args:Array = []) -> void:
	for c in get_children():
		if c.has_method(msg):
			c.callv(msg, args)


func dialogue_command(command:String, args:Array) -> void:
	for c in get_children():
		c._try_dialogue_command(command, args)


## Get a preview scene tree from this entity, if applicable. This is used for getting previews for [class SKWorldEntity].
func get_world_entity_preview() -> Node:
	for c:Node in get_children():
		if c.has_method(&"get_world_entity_preview"):
			return c.get_world_entity_preview()
	return null


## Call this when an entity is generated for the first time; eg. a non-unique Spider enemy is spawned.
func generate() -> void:
	for c:Node in get_children():
		c.on_generate()


func gather_debug_info() -> PackedStringArray:
	var info := PackedStringArray()
	info.push_back("""
[b]SKEntity[/b]
	RefID: %s
	FormID: %s
	World: %s
	Position: x%s y%s z%s
	Rotation: x%s y%s z%s
	In scene: %s
""" % [
	name,
	form_id,
	world,
	position.x,
	position.y,
	position.z,
	rotation.x,
	rotation.y,
	rotation.z,
	in_scene
])
	
	for c in get_children():
		var i:String = (c as SKEntityComponent).gather_debug_info()
		if not i.is_empty():
			info.push_back(i)
	
	return info


func _to_string() -> String:
	return "\n".join(gather_debug_info())


## Prints a rich text message to the console prepended with the entity name. Used for easier debugging. 
func printe(text:String, show_stack:bool = true) -> void:
	print_rich("[b]%s[/b]: %s\n%s" % [name, text, _format_stack_trace() if show_stack else ""])


func _format_stack_trace() -> String:
	var trace:Array = get_stack()
	var output := "[indent]"
	for d:Dictionary in trace:
		output += "%s: [url]%s:%d[/url]\n" % [d.function, d.source, d.line]
	return output
