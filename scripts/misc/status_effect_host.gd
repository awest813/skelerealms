class_name StatusEffectHost
extends Node


## This class holds and processes [class StatusEffect]s - Updating them, resolivng tag comflicts, so on. It can work by itself, but it's intended to be the child
## of some kind of "vessel", which can handle [signal message_broadcast] to carry out the will of status effects. That sounds philosophical, but it isn't (unless you want it to be).


## The effects applied to this host. Shape is {StringName:[class StatusEffect]}.
var effects:Dictionary[StringName, StatusEffect] = {}
## The effects are also organized by tag, for optimization purposes. The shape is {StringName:Array\[[class StatusEffect]\]}.
var tag_map:Dictionary[StringName, Array] = {}
## This signal is listened to by a host's vessel (by default, [class EffectsComponent] and [class EffectsObject]), which will relay the message to other nodes.
## THis is called from the effects if they want to make changes to the object they are attached to.
signal message_broadcast(what:StringName, args:Array)


func _process(delta: float) -> void:
	# Callbacks may negate/remove other effects. Never tick an instance that
	# was removed earlier in this frame, or a replacement inserted mid-frame.
	var snapshot := effects.duplicate()
	for id:StringName in snapshot:
		var effect:StatusEffect = snapshot[id]
		if effects.get(id) == effect:
			effect.on_update(maxf(delta, 0.0), self)


## Add an effect to this host. It will scan the registered effects (See [member SkeleRealmsGlobal.status_effects]) and add the registered effect.
## It will also resolve all tag conflicts as well. If it cannot add the effect due to a tag conflict, or if it already has that effect, it will silently fail. If no effect is found in the database,
## it will push an error.
func add_effect(what:StringName) -> void:
	# check if has already
	if effects.has(what):
		return
	
	if SkeleRealmsGlobal.status_effects.get(what) is StatusEffect:
		var ne:StatusEffect = (SkeleRealmsGlobal.status_effects[what] as StatusEffect).duplicate(true)
		# Check incompatibilities
		for x:StringName in ne.incompatible:
			if effects.has(x):
				return
		for x:StringName in ne.incompatible_tags:
			if tag_map.has(x) and not tag_map[x].is_empty():
				return
		# Check negates
		for x:StringName in ne.negates:
			if effects.has(x):
				remove_effect(x)
		for x:StringName in ne.negates_tags:
			if not tag_map.has(x):
				continue
			# Registry IDs are authoritative; resource display names can differ.
			var to_remove:Array = effects.keys().filter(func(id): return x in effects[id].tags)
			for i:StringName in to_remove:
				remove_effect(i)
		# Add effect and index its tags
		effects[what] = ne
		for tag:StringName in ne.tags:
			if not tag_map.has(tag):
				tag_map[tag] = []
			if not tag_map[tag].has(ne):
				tag_map[tag].append(ne)
		ne.on_start_effect(self)
	else:
		push_error("No status effect \"%s\" registered." % what)


## Remove an effect by its name. If there is no effect by this name, it will silently fail.
func remove_effect(e:StringName) -> void:
	if not effects.has(e):
		return
	var to_remove:StatusEffect = effects[e]
	# Unregister before callbacks, which may remove/reapply the same effect.
	effects.erase(e)
	for t:StringName in to_remove.tags:
		if tag_map.has(t):
			tag_map[t].erase(to_remove)
			if tag_map[t].is_empty():
				tag_map.erase(t)
	to_remove.on_end_effect(self)


## Serialize stable registry IDs plus per-instance runtime state.
func save() -> Dictionary:
	var state:Dictionary = {}
	for id:StringName in effects:
		if effects[id].persistent:
			state[str(id)] = effects[id].save_state()
	return {"version": 1, "effects": state}


## Replace effects without repeating on_start or reversing saved stat changes.
## Unknown definitions (e.g. a removed mod) are skipped. Invalid envelopes leave
## the current host unchanged. Empty data is the legacy no-effects snapshot.
func load_data(data:Dictionary) -> bool:
	if data.is_empty():
		_discard_all()
		return true
	if data.get("version") != 1 or not data.get("effects") is Dictionary:
		return false
	var restored:Dictionary[StringName, StatusEffect] = {}
	for raw_id in data.effects:
		var id := StringName(str(raw_id))
		var definition:Variant = SkeleRealmsGlobal.status_effects.get(id)
		if not definition is StatusEffect or not data.effects[raw_id] is Dictionary:
			continue
		var effect := definition.duplicate(true) as StatusEffect
		effect.load_state(data.effects[raw_id])
		restored[id] = effect
	_discard_all()
	# Index everything first so restore hooks can inspect other saved effects.
	effects.assign(restored)
	for effect:StatusEffect in effects.values():
		for tag:StringName in effect.tags:
			if not tag_map.has(tag): tag_map[tag] = []
			if not tag_map[tag].has(effect): tag_map[tag].append(effect)
	var snapshot := effects.duplicate()
	for id:StringName in snapshot:
		if effects.get(id) == snapshot[id]:
			(snapshot[id] as StatusEffect).on_restore_effect(self)
	return true


func _discard_all() -> void:
	var discarded := effects.values()
	effects.clear()
	tag_map.clear()
	for effect:StatusEffect in discarded:
		effect.on_discard_effect(self)


func _exit_tree() -> void:
	_discard_all()


## Used by status effects to broadcast messages to a hosts' node tree.
## For example, broadcasting "damage" from a host attached to an entity could cause it to be damaged,
## if it has a [class DamageableComponent].
func send_message(what:StringName, args:Array) -> void:
	message_broadcast.emit(what, args)


func has_effect_with_tag(tag:StringName) -> bool: 
	return tag_map.has(tag) and not tag_map[tag].is_empty()


func has_effect(effect:StringName) -> bool:
	return effects.has(effect)
