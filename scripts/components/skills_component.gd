class_name SkillsComponent
extends SKEntityComponent
## Component holding the skills of this entity. 
## Examples in Skyrim would be Destruction, Sneak, Alteration, Smithing.


## The skills of this SKEntity.
## It is in a dictionary so you can add, remove, and customize at will.
@export var skills:Dictionary:
	get:
		return skills
	set(val):
		skills = val
		dirty = true
## Highest level a skill can reach through XP (0 = uncapped).
@export var skill_cap:int = 100
## Character XP awarded each time a skill levels up (Bethesda-style
## "skills raise the character"). 0 keeps the two tracks independent.
@export var character_xp_per_skill_level:int = 0
## Character level of this character
var level:int = 0
## Used to determine how to save levels.
var _manually_set_level:bool = false
var skill_xp:Dictionary[StringName, int] = {}
var character_xp:int = 0

signal skill_levelled_up(skill:StringName, new_level:int)
signal character_levelled_up(new_level:int)


func _init() -> void:
	name = "SkillsComponent"


func save() -> Dictionary:
	dirty = false
	return {
		"skills": skills,
		"level": level,
		"skill_xp": skill_xp,
		"character_xp": character_xp,
	}


func load_data(data:Dictionary) -> void:
	# JSON saves deliver numbers as floats; keep skills and XP integral so
	# level comparisons, "+= 1" and typed ledgers behave after a load.
	var saved_skills:Variant = data.get("skills", null)
	if saved_skills is Dictionary:
		var loaded := {}
		for k in saved_skills:
			loaded[StringName(str(k))] = int(saved_skills[k])
		skills = loaded
	var l = data.get("level", -1)
	if l is float:
		l = int(l)
	if l >= 0:
		level = l
		_manually_set_level = true
	var saved_xp:Variant = data.get("skill_xp", null)
	if saved_xp is Dictionary:
		skill_xp.clear()
		for k in saved_xp:
			skill_xp[StringName(str(k))] = maxi(int(saved_xp[k]), 0)
	character_xp = maxi(int(data.get("character_xp", character_xp)), 0)
	dirty = false


## Base level of a skill (0 when unknown).
func get_skill(skill:StringName) -> int:
	return int(skills.get(skill, 0))


## Skill level including perk bonuses ([code]skill_bonus[/code] effects).
## Use for skill checks; requirements use the base level.
func get_effective_skill(skill:StringName) -> int:
	var base := get_skill(skill)
	if parent_entity:
		base += PerkSystem.skill_bonus(parent_entity, skill)
	return base


func gather_debug_info() -> String:
	return """
[b]SkillsComponent[/b]
	Skills:
%s
""" % [
	JSON.stringify(skills, '\t').indent("\t\t")
]


func add_skill_xp(skill:StringName, amount:int) -> void:
	if not skills.has(skill):
		push_warning("SKEntity %s has no skill %s." % [parent_entity.name, skill])
		return
	# The xp ledger starts empty even for known skills; read defensively.
	var gain := maxi(0, amount)
	if parent_entity:
		gain = int(round(gain * PerkSystem.skill_xp_rate(parent_entity, skill)))
	skill_xp[skill] = int(skill_xp.get(skill, 0)) + gain
	if SkeleRealmsGlobal.config == null:
		return
	var target:int = SkeleRealmsGlobal.config.compute_skill(int(skills[skill]))
	while target > 0 and skill_xp[skill] >= target:
		if skill_cap > 0 and int(skills[skill]) >= skill_cap:
			skill_xp[skill] = 0 # capped skills bank nothing
			return
		skill_xp[skill] -= target
		skills[skill] = int(skills[skill]) + 1
		skill_levelled_up.emit(skill, skills[skill])
		if character_xp_per_skill_level > 0:
			add_character_xp(character_xp_per_skill_level)
		target = SkeleRealmsGlobal.config.compute_skill(int(skills[skill]))


func add_character_xp(amount:int) -> void:
	character_xp += maxi(0, amount)
	if SkeleRealmsGlobal.config == null:
		return
	var target:int = SkeleRealmsGlobal.config.compute_character(level)
	while target > 0 and character_xp >= target:
		character_xp -= target
		level += 1
		character_levelled_up.emit(level)
		target = SkeleRealmsGlobal.config.compute_character(level)
