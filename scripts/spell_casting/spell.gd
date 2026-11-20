class_name Spell
extends Resource
## This the base class for any spell that NPCs can cast.
## This essentially a blank slate, and as this is a GDScript file, a spell can do literally anything, sky is the limit.
## However, with great control comes great responsibility, my uncle once told me. This means you need to deal with basic stuff, like willpower drain, yourself.
## Despite that, it includes a number of helper methods to do the simple stuff. See [method _find_spell_targets_in_range].


## Spell's ID for translation.
@export var spell_name:String
## Custom assets for this spell; particles, floating hand models, whatever.
## You can pack it all in here so you don't have to use load(), but you can still do that if you want to.
@export var spell_assets:Dictionary
## An array of spell effects we can apply to something we hit.
@export var spell_effects:Array[StringName]
## Whether being hit by this spell is to be considered an attack.
@export var aggressive:bool = false
## The spell caster.
var _caster:SpellHand


## When the spell is first cast.
func on_spell_cast() -> void:
	pass


## Called every frame as the spell is being held by the player; eg. as the button is being held to blast flames.
## You can use the delta to drain willpower, or whatever.
func on_spell_held(delta:float) -> void:
	pass


## When the spell is released; eg. when the button is released.
## This doesn't just have to cancel the spell, though; perhaps the player needs to hold a spell to choose a target or charge a kamehameha, and then release to cast.
func on_spell_released() -> void:
	pass


## Called when the spell needs to be reset to cast again, and also when it is loaded for the first time; so this is also like a _ready() function.
## Only reset your own variables; the variables defined in this parent class will not be re-initialized.
func reset() -> void:
	pass


func process(delta:float) -> void:
	pass


func physics_process(delta:float) -> void:
	pass


## Find all nodes in a range of a point, with the results in a dictionary matching a physics query (like raycasting). 
## You can use this for an AOE attack.
## With ignore_self, excludes the actor subtree selected by SpellHand.collision_root (or the nearest collision ancestor).
## Only returns 32 results max.
func _find_spell_targets_in_range(pos:Vector3, radius:float, ignore_self:bool = false) -> Array:
	if not is_instance_valid(_caster) or not _caster.is_inside_tree() or radius <= 0.0:
		return []
	# create query
	var query = PhysicsShapeQueryParameters3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = radius
	query.shape = sphere
	# create query position
	var t = Transform3D()
	t.origin = pos
	query.transform = t
	# make query
	await _caster.get_tree().physics_frame
	if not is_instance_valid(_caster) or not _caster.is_inside_tree():
		return []
	if ignore_self:
		query.exclude = _caster.get_collision_exclusions()
	return _caster.get_world_3d().direct_space_state.intersect_shape(query)


## Apply a spell effect to an object.
## Only works if target is of type [SpellTargetComponent] or [SpellTargetObject].
func _apply_spell_effect_to(target:Variant, effect:StringName) -> void:
	# return early if invalid object
	if not target is SpellTargetComponent and not target is SpellTargetObject:
		return
	if target is SpellTargetObject:
		target.apply_effect(effect)
	else:
		target.add_effect(effect)


## Casts a ray, and returns anything it hits, with the results in a dictionary matching a physics query (like raycasting). The dictionary is empty if it hits nothing.
## With ignore_self, excludes the actor subtree selected by SpellHand.collision_root (or the nearest collision ancestor).
func _raycast(from:Vector3, direction:Vector3, distance:float, ignore_self:bool = false) -> Dictionary:
	if not is_instance_valid(_caster) or not _caster.is_inside_tree() or distance <= 0.0 or direction.is_zero_approx():
		return {}
	var to = from + (direction.normalized() * distance)
	var ray = PhysicsRayQueryParameters3D.create(from, to)
	await _caster.get_tree().physics_frame
	if not is_instance_valid(_caster) or not _caster.is_inside_tree():
		return {}
	if ignore_self:
		ray.exclude = _caster.get_collision_exclusions()
	return _caster.get_world_3d().direct_space_state.intersect_ray(ray)
