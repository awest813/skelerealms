class_name NPCPuppet
extends CharacterBody3D
## Puppet "brain" for an NPC.


@onready var movement_target_position: Vector3 = position # No world because this agent only works in the scene.
## This is a stealth provider. See the "Sealth Provider" article i nthe documentation for details.
@export var eyes:Node 
var npc_component:NPCComponent
var puppeteer:PuppetSpawnerComponent
var view_dir:ViewDirectionComponent
var movement_speed: float = 1.0
var target_reached:bool:
	get:
		return navigation_agent.is_navigation_finished()

## Called every frame to update the entity's position.
signal change_position(Vector3)

var movement_paused:bool = false
## The navigation agent.
@onready var navigation_agent: NavigationAgent3D = $NavigationAgent3D
var _terrabrush_nav_node: Node = null


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	call_deferred("_actor_setup")
	add_to_group("perception_target")
	var owner_entity := get_parent().get_parent() as SKEntity
	if owner_entity:
		change_position.connect(owner_entity._on_set_position.bind())
	puppeteer = get_node_or_null("../../PuppetSpawnerComponent") as PuppetSpawnerComponent
	npc_component = get_node_or_null("../../NPCComponent") as NPCComponent
	view_dir = get_node_or_null("../../ViewDirectionComponent") as ViewDirectionComponent
	if npc_component:
		if puppeteer:
			puppeteer.printe("Connecting percieved event")
		npc_component.entered_combat.connect(draw_weapons.bind())
		npc_component.left_combat.connect(lower_weapons.bind())
	else:
		push_warning("NPC Puppet not a child of an entity with an NPCComponent. Perception turned off.")


func get_puppeteer() -> PuppetSpawnerComponent:
	return puppeteer


## Finds the closest point to this puppet, and jumps to it. 
## This is to avoid getting stuck in things that it may have phased into while navigating out-of-scene.
func snap_to_navmesh() -> void:
	var map_rid := SKNavigationMaps.get_navigation_map_rid(self)
	if not map_rid.is_valid() or NavigationServer3D.map_get_iteration_id(map_rid) == 0:
		return
	position = NavigationServer3D.map_get_closest_point(map_rid, position)


func _apply_world_navigation_map() -> void:
	var map_rid := SKNavigationMaps.get_navigation_map_rid(self)
	if map_rid.is_valid():
		navigation_agent.set_navigation_map(map_rid)


func _connect_terrabrush_nav_reload() -> void:
	if _terrabrush_nav_node != null:
		return
	var tb := SKNavigationMaps.find_terrabrush_node(get_tree())
	if tb == null:
		return
	var cb := Callable(self, "_on_terrabrush_nav_reload")
	for sig in [&"terrain_loaded", &"TerrainLoaded"]:
		if tb.has_signal(sig):
			tb.connect(sig, cb)
			_terrabrush_nav_node = tb
			break


func _on_terrabrush_nav_reload() -> void:
	_apply_world_navigation_map()
	await get_tree().physics_frame
	snap_to_navmesh()


func _exit_tree() -> void:
	if not is_instance_valid(_terrabrush_nav_node):
		_terrabrush_nav_node = null
		return
	var cb := Callable(self, "_on_terrabrush_nav_reload")
	for sig in [&"terrain_loaded", &"TerrainLoaded"]:
		if _terrabrush_nav_node.has_signal(sig) and _terrabrush_nav_node.is_connected(sig, cb):
			_terrabrush_nav_node.disconnect(sig, cb)
	_terrabrush_nav_node = null


## Set up navigation.
func _actor_setup()  -> void:
	# Wait for the first physics frame so the NavigationServer can sync.
	await get_tree().physics_frame
	if self._uses_navigation():
		_apply_world_navigation_map()
		snap_to_navmesh() # snap to mesh
		_connect_terrabrush_nav_reload()
	# Now that the navigation map is no longer empty, set the movement target.
	set_movement_target(movement_target_position)


## Whether this body participates in the navmesh stack. Flyers override this.
func _uses_navigation() -> bool:
	return true


## Set the target for the NPC.
func set_movement_target(movement_target: Vector3) -> void:
	movement_target_position = movement_target
	navigation_agent.set_target_position(movement_target)


func pause_nav() -> void:
	movement_paused = true


func continue_nav() -> void:
	movement_paused = false


func _physics_process(delta) -> void:
	if npc_component == null or movement_paused:
		return
	npc_component.puppet_request_move.emit(self)


func _process(delta) -> void:
	change_position.emit(position)
	if view_dir:
		view_dir.view_rot = rotation


func draw_weapons() -> void:
	npc_component.puppet_request_raise_weapons.emit(self)


func lower_weapons() -> void:
	npc_component.puppet_request_lower_weapons.emit(self)
