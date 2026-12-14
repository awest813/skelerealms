class_name CovensComponent
extends SKEntityComponent
## Allows an SKEntity to be part of a [Coven].
## Covens in this context are analagous to Bethesda games' Factions- groups of NPCs that behave in a similar way.
## Coven membership is also reflected in groups that the entity is in.
## Membership changes are announced here and on [signal CovenSystem.membership_changed].


## Joined a coven at [param rank].
signal joined_coven(coven:StringName, rank:int)
## Left a coven.
signal left_coven(coven:StringName)
## Rank in a coven changed while staying a member.
signal rank_changed(coven:StringName, old_rank:int, new_rank:int)

## IDs of covens this entity is a member of.
## This dictionary is of type StringName:Int, where key is the coven, and int is the rank of this member.
@export var covens:Dictionary[StringName, int] = {}


func _init(coven_list:Array[CovenRankData] = []) -> void:
	name = "CovensComponent"
	if coven_list.is_empty():
		return
	# Load rank info
	for crd in coven_list:
		if crd == null or crd.coven == null:
			push_warning("CovensComponent: skipping CovenRankData without a coven.")
			continue
		covens[crd.coven.coven_id] = crd.rank


func _ready() -> void:
	super._ready()
	# Add corresponding covens.
	for c in covens:
		parent_entity.add_to_group(c)


## Add this entity to a coven, or change its rank if already a member.
func add_to_coven(coven:StringName, rank:int = 1) -> void:
	if coven == &"":
		return
	var was_member := covens.has(coven)
	var old_rank:int = covens.get(coven, 0)
	covens[coven] = rank
	dirty = true
	if parent_entity:
		parent_entity.add_to_group(coven)
	if not was_member:
		joined_coven.emit(coven, rank)
	elif old_rank != rank:
		rank_changed.emit(coven, old_rank, rank)
	if old_rank != rank:
		_announce(coven, old_rank, rank)


## Remove this entity from the coven. Returns whether it was a member.
func remove_from_coven(coven:StringName) -> bool:
	if not covens.has(coven):
		return false
	var old_rank:int = covens[coven]
	covens.erase(coven)
	dirty = true
	if parent_entity:
		parent_entity.remove_from_group(coven)
	left_coven.emit(coven)
	_announce(coven, old_rank, 0)
	return true


## Whether the entity is in a coven or not.
func is_in_coven(coven:StringName) -> bool:
	return covens.has(coven)


## Get this entity's rank in a coven. Returns 0 if they aren't in the coven.
func get_coven_rank(coven:StringName) -> int:
	return covens[coven] if covens.has(coven) else 0


## Set the rank in a coven the entity already belongs to. Returns false when
## not a member (use [method add_to_coven] to join).
func set_rank(coven:StringName, rank:int) -> bool:
	if not covens.has(coven):
		return false
	add_to_coven(coven, rank)
	return true


## Move one step up the coven's rank ladder ([member Coven.ranks]; plain +1
## without a ladder). Returns the new rank, or 0 when not a member.
func promote(coven:StringName) -> int:
	return _step(coven, 1)


## Move one step down the coven's rank ladder. Returns the new rank, or 0
## when not a member.
func demote(coven:StringName) -> int:
	return _step(coven, -1)


func _step(coven:StringName, step:int) -> int:
	if not covens.has(coven):
		return 0
	var system := _coven_system()
	var c:Coven = system.get_coven(coven) if system else null
	var rank:int = covens[coven]
	var next := c.step_rank(rank, step) if c else maxi(rank + step, 1)
	set_rank(coven, next)
	return next


func _announce(coven:StringName, old_rank:int, new_rank:int) -> void:
	var system := _coven_system()
	if parent_entity and system:
		system.membership_changed.emit(StringName(parent_entity.name), coven, old_rank, new_rank)


## The CovenSystem autoload, looked up at run time: naming the autoload here
## would make a script cycle with it (it creates CovensComponents), which
## leaks both scripts at exit.
static func _coven_system() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(^"CovenSystem") if tree and tree.root else null


func save() -> Dictionary:
	dirty = false
	# Convert StringName keys to strings for JSON serialization
	var out := {}
	for c in covens:
		out[str(c)] = covens[c]
	return {
		"covens": out,
	}


func load_data(data:Dictionary) -> void:
	var coven_data = data.get("covens", null)
	if coven_data is Dictionary:
		var old_covens := covens.keys()
		covens = {}
		for c in coven_data:
			covens[StringName(c)] = int(coven_data[c])
		# Re-sync groups with loaded coven data, dropping covens left since
		# the template was authored.
		if parent_entity:
			for c in old_covens:
				if not covens.has(c) and parent_entity.is_in_group(c):
					parent_entity.remove_from_group(c)
			for c in covens:
				if not parent_entity.is_in_group(c):
					parent_entity.add_to_group(c)
	dirty = false
