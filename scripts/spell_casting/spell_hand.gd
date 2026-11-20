class_name SpellHand
extends Node3D
## Spell casting origin. This is a Node3D, and in general, it should be placed underneath a hand bone, or the top of a staff, or something like that.
## You gotta connect these to inputs yourself.


## What spell is active right now.
var _active_spell:Spell
## The SKEntity this hand is attached to.
var entity:SKEntity
## Actor subtree excluded by spell queries with ignore_self enabled. If unset,
## the nearest CollisionObject3D ancestor (usually the character body) is used.
@export var collision_root:Node3D


func _process(delta:float) -> void:
	if _active_spell:
		_active_spell.process(delta)


func _physics_process(delta:float) -> void:
	if _active_spell:
		_active_spell.physics_process(delta)


## Collect all actor collision RIDs before querying, so a self hit cannot hide
## a valid target behind it. Explicit roots also support actors with sibling bodies.
func get_collision_exclusions() -> Array[RID]:
	var root:Node = collision_root
	if not is_instance_valid(root):
		root = get_parent()
		while root != null and not root is CollisionObject3D:
			root = root.get_parent()
	var exclusions:Array[RID] = []
	if root == null:
		return exclusions
	var pending:Array[Node] = [root]
	while not pending.is_empty():
		var node:Node = pending.pop_back()
		if node is CollisionObject3D:
			exclusions.append(node.get_rid())
		pending.append_array(node.get_children())
	return exclusions


func cast_spell() -> void:
	if not _active_spell:
		return
	_active_spell.reset()
	_active_spell.on_spell_cast()


func hold_spell(delta:float) -> void:
	if not _active_spell:
		return
	_active_spell.on_spell_held(delta)


func release_spell() -> void:
	if not _active_spell:
		return
	_active_spell.on_spell_released()


func load_spell(sp:Spell) -> void:
	if _active_spell:
		_active_spell._caster = null
	if sp == null:
		_active_spell = null
		return
	# Spells are Resources; duplicate so two hands never share caster state.
	_active_spell = sp.duplicate(true) as Spell
	_active_spell._caster = self
	_active_spell.reset()
