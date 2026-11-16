class_name SpellHand
extends Node3D
## Spell casting origin. This is a Node3D, and in general, it should be placed underneath a hand bone, or the top of a staff, or something like that.
## You gotta connect these to inputs yourself.


## What spell is active right now.
var _active_spell:Spell
## The SKEntity this hand is attached to.
var entity:SKEntity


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
	if sp == null:
		_active_spell = null
		return
	# Spells are Resources; duplicate so two hands never share caster state.
	_active_spell = sp.duplicate(true) as Spell
	_active_spell._caster = self
	_active_spell.reset()
