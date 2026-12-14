@tool
class_name NPCComponent
extends SKEntityComponent
## The brain for an NPC. Handles AI behavior, scheduling, combat, dialogue interactions.
## The component itself is a blank slate, being comprised largely of state trackers and utility functions, and will likely do nothing without an [AIModule] to determine its behavior.
## It also has aobut a million signals that AI modules, the GOAP system, animation controllers, dialogue systems, etc. can hook into. Think of them as an API.
## @tutorial(In-depth look at the NPC system): https://github.com/SlashScreen/skelerealms/wiki/NPCs
## @tutorial(In-depth view of opinion system): https://github.com/SlashScreen/skelerealms/wiki/NPCs#opinions-and-how-the-npc-determines-its-opinions


@export_category("Flags")
## Whether this NPC is essential to the story, and them dying would screw things up.
@export var essential:bool = true
## Whether this NPC is a ghost.
@export var ghost:bool
## Whether this NPC can't take damage.
@export var invulnerable:bool
## Whether this NPC is unique.
@export var unique:bool = true
## Whether this NPC affects the stealth meter when it sees you.
@export var affects_stealth_meter:bool = true
## Whether you can interact with this NPC.
@export var interactive:bool = true
@export_category("AI")
## NPC relationships.
@export var relationships:Array[Relationship]
## Component types that the AI will looks for to determine threats. 
@export var threatening_enemy_types:Array[String] = [
	"NPCComponent",
	"PlayerComponent",
]
## Opinions of entities. StringName:float
@export var npc_opinions:Dictionary[StringName, float] = {}
## Loyalty of this NPC. Determines weights of opinion calculations.
@export_enum("None", "Covens", "Self") var loyalty:int = 0
## How the opinion of something is calculated.
@export_enum("Minimum", "Maximum", "Average") var opinion_mode:int = 0
## Enemies farther than this (or in another world) are given up on, and combat
## ends when none remain in reach. 0 = chase forever.
@export var combat_leash_distance:float = 0.0

#* Public
var player_opinion:int
var visibility_threshold:float = 0.3
## Stores data of interest for GOAP to access.
var goap_memory:Dictionary[String, Variant] = {}
#* Properties
var in_combat:bool:
	get:
		return in_combat
	set(val):
		if val and not in_combat: # these checks prevent spamming
			printe("entering combat")
			entered_combat.emit()
		elif not val and in_combat:
			printe("leaving combat")
			left_combat.emit()
		in_combat = val
var _current_target_point:NavPoint:
	set(val):
		_current_target_point = val
		if _puppet and val:
			_puppet.set_movement_target(val.position)
	get:
		return _current_target_point
var ai_modules:Array[AIModule] = []
## Keeps track of entities and vision data. Used for stealth mechanics. Pattern is ref_id:StringName -> data:Variant.
var perception_memory:Dictionary[StringName, Variant] = {}
## Cache mapping perceived Object -> SKEntity to avoid repeated tree walking.
var _entity_ref_cache:Dictionary[Object, SKEntity] = {}
#* Private
## Navigator.
var _nav_component:NavigatorComponent
## Puppet manager component.
var _puppet_component:PuppetSpawnerComponent
## Interactive component.
var _interactive_component:InteractiveComponent
## Behavior planner.
var _goap_component:GOAPComponent
## The schedule event the NPC is following, if applicable.
var _current_schedule_event:ScheduleEvent
## Scheduler node.
var _schedule:Schedule
## Simulation level of the npc.
var _sim_level:SimulationLevel = SimulationLevel.FULL
## Indexes of the doors in the current path. THis is important to keeo track of due to the nature of doors going between worlds.
var _doors_in_path:Array[int] = []
## How close to a path marker the NPC must be to have reached it.
@export var _path_follow_end_distance:float = 1
## Off-world navigation walk speed (m/s).
@export var _walk_speed:float = 1
## Puppet root node.
var _puppet:NPCPuppet
## Target entity during combat.
var _combat_target:String
## Seconds between combat target validity checks.
var _combat_check_elapsed:float = 0.0
## Navigation path.
var _path:Array[NavPoint]
## Whether this character is in dialogue or a cutscene or in combat. Will stop/continue the puppet's pathfinding if applicable (not in combat).
var _busy:bool:
	get:
		return _busy or in_combat # is also busy if in combat
	set(val):
		if val and _puppet:
			_puppet.pause_nav()
		elif not val and _puppet:
			_puppet.continue_nav()
		_busy = val


## Signal emitted when this NPC enters combat.
signal entered_combat
## Signal emitted when this NPC leaved combat.
signal left_combat
## Signal emitted when it starts to see the player.
signal start_saw_player
## Signal emitted when it stops seeing the player.
signal end_saw_player
## Signal emitted when it reaches its target destination.
signal destination_reached
## Signal emitted when its schedule has been updated.
signal schedule_updated(ev:ScheduleEvent)
## Signal emitted when this NPC enters dialogue.
signal start_dialogue
## Signal emitted when the awareness state changes on an entity. Used for stealth mechanics.
signal awareness_state_changed(ref_id:String, state:int)
## Signal emitted when it wants to flee from an entity. Passes ref id of who it is warning.
signal flee(ref_id:String)
## Signal emitted when the NPC issues a warning to an entity (e.g., "stay back!").
signal warning(ref_id:String)
## Signal emitted when it hears an audio event.
signal heard_something(emitter:AudioEventEmitter)
## Signal emitted when this NPC is interacted with.
signal interacted(refID:String)
## Signal emitted when this NPC reacts to being hit by a friendly entity.
signal friendly_fire_response
## Signal emitted when the NPC wants to draw weapons.
signal draw_weapons
## Signal emitted when the NPC wants to put away its weapons.
signal put_away_weapons
## Signal emitted when the NPC is hit by somebody.
signal hit_by(who:String)
## Signal emitted when the NPC is hit with a particular damage effect - blunt, piercing, magic, etc.
signal damaged_with_effect(effect:StringName)
## Signal emitted when the NPC is added to a conversation.
signal added_to_conversation
## Signal emitted when the NPC is removed from a conversation.
signal removed_from_conversation
## Signal emitted when a crime is witnessed
signal crime_witnessed
## Signal emitted when the NPC begins investigating a location.
signal investigate_started(target_position: Vector3)
## Signal emitted when the NPC finishes investigating (nothing found).
signal investigate_ended
## Signal emitted when this NPC confronts an entity about a crime.
signal crime_confrontation(perpetrator_ref_id: String, crime: Crime)
signal updated(delta:float)
signal puppet_request_move(puppet:NPCPuppet)
signal puppet_request_raise_weapons(puppet:NPCPuppet)
signal puppet_request_lower_weapons(puppet:NPCPuppet)
## Signal emitted when this NPC interacts with a door.
signal door_interacted(door: Door)


## Shorthand to get an npc component for an entity by ID.
static func get_npc_component(id:StringName) -> NPCComponent:
	var eop = SKEntityManager.instance.get_entity(id)
	if not eop:
		return null
	var icop = eop.get_component("NPCComponent")
	if icop:
		return icop
	else:
		return null


#region perception


## Wrapper for stealth providers' get_visible_objects. Empty if there is no puppet. 
## See the docs section on stealth providers for more info.
func get_visible_objects() -> Dictionary:
	if _puppet == null:
		return {}
	if _puppet.eyes == null:
		return {}
	return _puppet.eyes.get_visible_objects()


#endregion perception

#region overrides


func _init() -> void:
	name = "NPCComponent"


func _ready() -> void:
	if Engine.is_editor_hint():
		return 
	
	super._ready()
	
	# Initialize all AI Modules
	var modules:Array[AIModule] = []
	for module:Node in get_children():
		if not module is AIModule:
			continue
		modules.append(module)
	ai_modules = modules # tracked so _exit_tree can run each module's _clean_up

	_nav_component = parent_entity.get_component("NavigatorComponent") as NavigatorComponent
	# Puppet manager component.
	_puppet_component = parent_entity.get_component("PuppetSpawnerComponent") as PuppetSpawnerComponent
	# Interactive component.
	_interactive_component = parent_entity.get_component("InteractiveComponent") as InteractiveComponent
	# Behavior planner.
	_goap_component = parent_entity.get_component("GOAPComponent") as GOAPComponent
	if _interactive_component:
		_interactive_component.interacted.connect(func(x:String): interacted.emit(x))
	
	# sync nav agent
	if _puppet_component:
		_puppet_component.spawned_puppet.connect(func(x:Node):
			_puppet = x as NPCPuppet
			if _goap_component and _puppet:
				_goap_component._agent = _puppet.navigation_agent
			# A puppet spawned mid-route resumes walking toward the current point.
			if _puppet and _current_target_point:
				_puppet.set_movement_target(_current_target_point.position)
			)
		_puppet_component.despawned_puppet.connect(func():
			_puppet = null
			if _goap_component:
				_goap_component._agent = null
			)
	# schedule
	var s := get_node_or_null("Schedule")
	if s:
		_schedule = s
	else:
		var n := Schedule.new()
		n.name = "Schedule"
		add_child(n)
		_schedule = n
	# misc setup
	if _interactive_component:
		_interactive_component.translation_callback = get_translated_name.bind()
	
	GameInfo.minute_incremented.connect(_calculate_new_schedule.bind())
	for a:AIModule in modules:
		a.initialize()


func _on_enter_scene() -> void:
	_sim_level = SimulationLevel.FULL


func _on_exit_scene() -> void:
	_sim_level = SimulationLevel.GRANULAR


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if in_combat:
		_combat_check_elapsed += delta
		if _combat_check_elapsed >= 0.5:
			_combat_check_elapsed = 0.0
			_update_combat_state()
	#* Section 1: Path following
	# If in scene, use navmesh agent.
	if _current_target_point and not _companion_controls_movement():
		if parent_entity.in_scene:
			if _puppet and _puppet.target_reached: # If puppet reached target
				_advance_path()
		else: # If not in scene, move between points.
			_follow_path_off_scene(delta)
	
	var seen_this_frame:Dictionary = {}
	if _puppet:
		if _puppet.eyes:
			var d:Dictionary = _puppet.eyes.get_visible_objects()
			for obj:Object in d:
				if obj is not Node:
					continue
				# Use cached entity reference to avoid tree walking every frame
				var e:SKEntity
				if _entity_ref_cache.has(obj) and is_instance_valid(_entity_ref_cache[obj]):
					e = _entity_ref_cache[obj]
				else:
					_entity_ref_cache.erase(obj) # clear stale/invalid entries
					e = SkeleRealmsGlobal.get_entity_in_tree(obj)
					if e:
						_entity_ref_cache[obj] = e
				if not e:
					continue 
				seen_this_frame[e.name] = true
				
				if perception_memory.has(e.name):
					perception_memory[e.name][&"visibility"] = d[obj][&"visibility"]
					perception_memory[e.name][&"last_seen_position"] = d[obj][&"last_seen_position"]
				else:
					perception_memory[e.name] = {
						&"visibility": d[obj][&"visibility"],
						&"last_seen_position": d[obj][&"last_seen_position"],
					}
	
	# Memory keeps last-seen data, but visibility is per-frame. Zero anything not
	# seen this frame so can_see_entity() and the awareness FSM stop treating a
	# target behind a wall or out of the scene as still visible.
	for ref in perception_memory:
		if seen_this_frame.has(ref):
			continue
		var memory:Variant = perception_memory[ref]
		if memory is Dictionary:
			memory[&"visibility"] = 0.0

	updated.emit(delta)


func get_dependencies() -> Array[String]:
	return [
		"InteractiveComponent",
		"PuppetSpawnerComponent",
		"NavigatorComponent",
		"GOAPComponent",
	]


func _exit_tree() -> void:
	for m in ai_modules:
		m._clean_up()


#endregion overrides

#region dialogue


## Make this NPC Leave dialogue.
func leave_dialogue() -> void:
	_busy = false


## Ask this NPC to interact with something.
func interact_with(refID:String) -> void:
	goap_memory["interact_target"] = refID
	add_objective ( # Add goal to interact with an object.
		{"interacted" : true},
		true,
		2
	)


func add_to_conversation() -> void:
	added_to_conversation.emit()


func remove_from_conversation() -> void:
	removed_from_conversation.emit()


#endregion dialogue

#region pathfinding


## Calculate this NPC's path to a [NavPoint].
func set_destination(dest:NavPoint) -> void:
	if _nav_component == null:
		push_warning("NPCComponent: '%s' has no NavigatorComponent." % parent_entity.name)
		return
	# Recalculate path
	_doors_in_path.clear()
	_path = _nav_component.calculate_path_to(dest)
	# if no path calculated, try to set it to the destination for the navigation master
	if parent_entity.in_scene and _path.size() == 0 and dest.world == parent_entity.world:
		_current_target_point = dest
		return
	# detect any doors
	for i in range(_path.size() - 1):
		if not _path[i].world == _path[i + 1].world: # if next world that isnt this world then it is a door
			_doors_in_path.append(i)
	# set current point
	_next_point()


## Off-scene path following: walk toward the current point in world space and
## step through doors instantly (the two sides of a door live in different
## worlds, so walking between them would cross coordinate spaces).
func _follow_path_off_scene(delta:float) -> void:
	var target := _current_target_point
	if target.world != parent_entity.world:
		parent_entity.world = target.world
		parent_entity.position = target.position
	var step := delta * _walk_speed
	if parent_entity.position.distance_to(target.position) <= maxf(_path_follow_end_distance, step):
		parent_entity.position = target.position
		_advance_path()
	else:
		parent_entity.position = parent_entity.position.move_toward(target.position, step)


## The current point was reached: move on to the next one, or finish the route.
func _advance_path() -> void:
	if _path.is_empty():
		_current_target_point = null
		_doors_in_path.clear()
		destination_reached.emit()
		return
	_next_point()


## Make the npc go to the next point in its path
func _next_point() -> void:
	# return early if the path has no elements
	if _path.size() == 0:
		return

	if not parent_entity.in_scene: # if we arent in scene, we follow the path exactly
		_current_target_point = _pop_path()
		return

	# we do this rigamarole because it will look weird if an NPC follows the granular path exactly
	if _doors_in_path.size() > 0: # if we have doors
		var next_door:int = _doors_in_path[0] # get next door
		if _path[next_door].position.distance_to(parent_entity.position) < ProjectSettings.get_setting("skelerealms/actor_fade_distance"):
			# if the next door is close enough, just go to it next because it will look awkward following the path
			# skip all until door: pop up to and including the door point so
			# the door itself becomes the target.
			var door_point:NavPoint = null
			for i in range(next_door + 1):
				door_point = _pop_path()
			_current_target_point = door_point
			# Interact with the nearest door to teleport the NPC through it
			_interact_with_nearest_door(parent_entity.position)
			return
	else: # if we dont have doors (we can assume that the destination is in same world
		if _path.back().position.distance_to(parent_entity.position) < ProjectSettings.get_setting("skelerealms/actor_fade_distance"):
			# if the last point is close enough, skip all until until last
			_current_target_point = _path.back()
			# clear path
			_path.clear()
			_doors_in_path.clear()
			return
	# The door or destination is still far away: follow the path point by
	# point rather than stalling on the point we already reached.
	_current_target_point = _pop_path()


## Gets the length of a slice of the path in meters. Doors are considered to be 0 distance, since they are different sides of the same object, at least theoretically.
func _get_path_length(slice:Array[NavPoint]) -> float:
	if slice.size() < 2: # if 0 or 1 length is 0
		return 0
	# else total everything
	var accum:float = 0
	for i in range(slice.size() - 1):
		if slice[i].world == slice[i + 1].world:
			accum += slice[i].position.distance_to(slice[i + 1].position)
	# maybe square root everything after, and use distance_to_squared?
	return accum


## Pop the next path value. Also shifts [member _doors_in_path] to match that.
func _pop_path() -> NavPoint:
	# shift doors forward and remove ones that have passed (assign keeps the
	# Array[int] type; map() returns an untyped Array)
	_doors_in_path.assign(_doors_in_path\
						.map(func(x:int): return x-1)\
						.filter(func(x:int): return x >= 0))
	return _path.pop_front() # may be reversed, i dont remember


## Find the nearest [Door] node in the scene and interact with it to teleport
## the NPC through. Searches the current scene tree for Door instances near
## [param near_position].
func _interact_with_nearest_door(near_position: Vector3) -> void:
	var doors := _find_doors_in_scene()
	if doors.is_empty():
		return

	# Find the closest door to the NPC's position
	var best_door: Door = null
	var best_dist: float = INF
	for door: Door in doors:
		var dist: float = door.global_position.distance_to(near_position)
		if dist < best_dist:
			best_dist = dist
			best_door = door

	if best_door and best_door.interactible:
		best_door.interact(parent_entity.name)
		door_interacted.emit(best_door)


## Collect all [Door] nodes currently in the scene tree.
func _find_doors_in_scene() -> Array[Door]:
	var result: Array[Door] = []
	if not parent_entity.in_scene:
		return result
	var tree := parent_entity.get_tree()
	if not tree:
		return result
	for node in tree.get_nodes_in_group("doors"):
		if node is Door:
			result.append(node)
	# Fallback: walk the scene tree if no "doors" group is used
	if result.is_empty():
		_collect_doors(tree.current_scene, result)
	return result


## Recursively collect [Door] nodes under [param root].
func _collect_doors(root: Node, out: Array[Door]) -> void:
	if root == null: # no current scene (scene change in progress, tool runs)
		return
	if root is Door:
		out.append(root)
	for child in root.get_children():
		_collect_doors(child, out)


## Add a Goap objective.
func add_objective(goals:Dictionary, remove_after_satisfied:bool, priority:float) -> void:
	_goap_component.add_objective(goals, remove_after_satisfied, priority)


## Remove objectives that have a set of goals. Goals must match exactly.
func remove_objective_by_goals(goals:Dictionary) -> void:
	_goap_component.remove_objective_by_goals(goals)


#endregion pathfinding

#region schedule


## Ask this NPC to go to its schedule point.
func go_to_schedule_point() -> void:
	if _companion_controls_movement():
		return
	# Resolve schedule
	_calculate_new_schedule()
	if _current_schedule_event == null:
		return

	# Don't recalculate if we are already at point
	if _current_schedule_event.satisfied_at_location(parent_entity):
		return

	# Go to the schedule point
	var loc = _current_schedule_event.get_event_location()
	if loc:
		_current_target_point = loc


## Get the current schedule for this NPC.
func _calculate_new_schedule() -> void:
	if _companion_controls_movement():
		return
	# Don't do this if we are not being simulated.
	if _sim_level == SimulationLevel.NONE:
		return

	var ev = _schedule.find_schedule_activity_for_current_time() # Scan schedule
	if ev.some():
		if not ev.unwrap() == _current_schedule_event:
			if _current_schedule_event:
				_current_schedule_event.on_event_ended()

			_current_schedule_event = ev.unwrap()

			if _current_schedule_event.has_method("attach_npc"):
				_current_schedule_event.attach_npc(self)
			_current_schedule_event.on_event_started()
			schedule_updated.emit(_current_schedule_event)
	elif _current_schedule_event:
		# No schedule covers this time period: end the previous event so its
		# objectives (idle points, sandboxing) are released, then report once.
		var ended = _current_schedule_event
		_current_schedule_event = null
		ended.on_event_ended()
		schedule_updated.emit(null)


func _companion_controls_movement() -> bool:
	if not is_instance_valid(parent_entity) or in_combat:
		return false
	var companion := parent_entity.get_node_or_null("CompanionComponent") as CompanionComponent
	return companion != null and companion.recruited


#endregion schedule 

#region misc


## Get a relationship this NPC has of [RelationshipType]. Pass in the type's key. Returns the relationship if found, none if none found.
func get_relationship_of_type(key:String) -> Option:
	var res = relationships.filter(func(r:Relationship): return r.relationship_type and r.relationship_type.relationship_key == key)
	if res.is_empty():
		return Option.none()
	return Option.from(res[0])


## Gets this NPC's relationship with someone by ref id. Returns the relationship if found, none if none found.
func get_relationship_with(ref_id:String) -> Option:
	var res = relationships.filter(func(r:Relationship): return r.relationship_type and r.other_person == ref_id)
	if res.is_empty():
		return Option.none()
	return Option.from(res[0])


## Determines the opinion of some entity. See the tutorial in the class docs for a more in-depth look at NPC opinions.
func determine_opinion_of(id:StringName) -> float:
	var e:SKEntity = SKEntityManager.instance.get_entity(id)
	if not e:
		return 0.0 # unknown entity — neutral

	if not threatening_enemy_types.any(func(x:String): return e.has_component(x)): # if it doesn't have any components that are marked as threatening, return neutral.
		return 0

	var opinions:Array[float] = []

	# Faction view: each of our covens' opinion of the target's covens (the
	# player counts as a member of the player coven), with crime penalties.
	# Zero entries are skipped so "no opinion" never masks a real one in
	# minimum/maximum modes.
	for coven in CovenSystem.covens_of(parent_entity):
		if CovenSystem.get_coven(coven) == null:
			continue
		var o := CovenSystem.coven_opinion_of(coven, e)
		if o != 0:
			opinions.append(float(o))
	# if has an opinion of the player, take into account
	if npc_opinions.has(id) and not npc_opinions[id] == 0:
		opinions.append(float(npc_opinions[id]))
	# Return weighted average
	match opinion_mode:
		0:
			var o:Variant = opinions.min()
			return 0.0 if o == null else o
		1:
			var o:Variant = opinions.max()
			return 0.0 if o == null else o
		2:
			if opinions.is_empty():
				return 0.0
			return opinions.reduce(func(sum, next): return sum + next, 0.0) / float(opinions.size())
		_:
			return 0.0


func gather_debug_info() -> String:
	return """
[b]NPCComponent[/b]
	Visibility threshold: %s
	In combat: %s
	Busy: %s
	GOAP Memory: %s
	Current Target Point: %s
	Path: %s
	Simulation Level: %s
""" % [
	visibility_threshold,
	in_combat,
	_busy,
	goap_memory,
	_current_target_point,
	_path,
	_sim_level
]


func get_translated_name() -> String:
	var t = tr(parent_entity.name)
	if t == parent_entity.name:
		if parent_entity.form_id.is_empty():
			return parent_entity.name
		else:
			return tr(parent_entity.form_id)
	else:
		return t


## Returns true if this NPC can currently see the entity identified by [param ref_id].
## Checks perception memory for a non-zero visibility value.
func can_see_entity(ref_id: StringName) -> bool:
	if not perception_memory.has(ref_id):
		return false
	var vis: float = perception_memory[ref_id].get(&"visibility", 0.0)
	return not is_zero_approx(vis)


## Enter combat against [param ref]. Sets the target used by weapon/combat AI
## modules and emits [signal entered_combat] through the [member in_combat] setter.
func set_combat_target(ref: StringName) -> void:
	if ref == &"":
		return
	var changed := _combat_target != String(ref)
	_combat_target = String(ref)
	in_combat = true
	# Recruited companions defend the player against anyone who turns on them.
	if changed:
		var companions = CompanionSystem
		if companions and CovenSystem.is_player(ref) and is_instance_valid(parent_entity):
			companions.assist_player(parent_entity.name)


## Add [param ref] to the enemy list without switching the current target.
func add_enemy(ref: StringName) -> void:
	if ref == &"":
		return
	var enemies:Array = goap_memory.get("enemies", [])
	if not enemies.has(ref):
		enemies.append(ref)
	goap_memory["enemies"] = enemies


## Drop [param ref] from the enemy list (fled, forgiven, out of reach). Ends
## combat when no living enemy remains.
func forget_enemy(ref: StringName) -> void:
	if goap_memory.has("enemies"):
		(goap_memory["enemies"] as Array).erase(ref)
		(goap_memory["enemies"] as Array).erase(String(ref))
	if StringName(_combat_target) == ref:
		_combat_target = ""
	if in_combat:
		_update_combat_state()


## Leave combat and clear the current target/enemy list.
func end_combat() -> void:
	if not in_combat and _combat_target == "":
		return
	_combat_target = ""
	if goap_memory.has("enemies"):
		goap_memory.erase("enemies")
	in_combat = false


## The current combat target RefID, or an empty StringName.
func get_combat_target() -> StringName:
	return StringName(_combat_target)


## Re-evaluate the enemy list and return the current target. Modules can call
## this before deciding so they do not act on a dead/despawned target between
## the slower NPCComponent validity ticks.
func refresh_combat_target() -> StringName:
	if in_combat:
		_update_combat_state()
	return get_combat_target()


## Keep [member _combat_target] pointed at a living enemy while combat is active.
## Ends combat when every recorded enemy is dead or gone.
func _update_combat_state() -> void:
	var target := _living_enemy_ref()
	if target == &"":
		end_combat()
	else:
		_combat_target = String(target)


## Whether [param e] escaped: in another world or past [member combat_leash_distance].
func _beyond_leash(e: SKEntity) -> bool:
	if combat_leash_distance <= 0.0 or not is_finite(combat_leash_distance) or not is_instance_valid(parent_entity):
		return false
	if e.world != parent_entity.world:
		return true
	return parent_entity.position.distance_to(e.position) > combat_leash_distance


func _living_enemy_ref() -> StringName:
	var manager := SKEntityManager.instance
	if manager == null:
		return &""
	var candidates: Array = []
	if _combat_target != "":
		candidates.append(StringName(_combat_target))
	for ref: Variant in goap_memory.get("enemies", []):
		var sid := StringName(ref)
		if not candidates.has(sid):
			candidates.append(sid)
	for ref: StringName in candidates:
		var e := manager.get_entity(ref)
		if e == null:
			continue
		var vitals := e.get_node_or_null("VitalsComponent") as VitalsComponent
		if vitals and vitals.is_dead:
			continue
		if _beyond_leash(e):
			continue
		return ref
	return &""

#endregion misc

## Current simulation level for an NPC.
enum SimulationLevel {
	FULL, ## When the actor is in the scene.
	GRANULAR, ## When the actor is outside of the scene. Will still follow a schedule and go from point to point, but will not walk around using the navmesh, interact with things in the world, or do anything that involves the puppet.
	NONE, ## When the actor is outside of the simulation distance. It will not do anything.
}
