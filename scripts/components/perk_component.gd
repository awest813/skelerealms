class_name PerkComponent
extends SKEntityComponent
## Tracks granted perks, feats and traits, their ranks, spendable points and
## ability cooldowns for one entity. Gains points on every sibling character
## level-up. Pair with PerkSystem, which enforces requirements and applies
## effects.


## Perk points awarded per character level.
@export var perk_points_per_level: int = 1
## Award one feat point every this many character levels (0 = never).
@export var feat_point_interval: int = 0

## Granted perk ids (any rank).
var granted: Array[StringName] = []
## Rank held per granted perk. Missing entries read as rank 1.
var ranks: Dictionary[StringName, int] = {}
## Points paid per perk, refunded by [method PerkSystem.revoke]. Free grants
## (origins, traits) have none.
var paid: Dictionary[StringName, int] = {}
## Unspent perk points.
var perk_points: int = 0:
	set(val):
		perk_points = maxi(val, 0)
		dirty = true
## Unspent feat points.
var feat_points: int = 0:
	set(val):
		feat_points = maxi(val, 0)
		dirty = true
## Seconds left before each ability can be used again.
var cooldowns: Dictionary[StringName, float] = {}


## Emitted when the perk point total changes.
signal perk_points_changed(count: int)
## Emitted when the feat point total changes.
signal feat_points_changed(count: int)
## Emitted when an ability's cooldown finishes.
signal ability_ready(ability: StringName)


func _init() -> void:
	name = "PerkComponent"


func _ready() -> void:
	super._ready()
	set_process(not cooldowns.is_empty())
	if parent_entity and parent_entity.has_component("SkillsComponent"):
		var skills := parent_entity.get_component("SkillsComponent") as SkillsComponent
		if skills and not skills.character_levelled_up.is_connected(_on_character_levelled_up):
			skills.character_levelled_up.connect(_on_character_levelled_up)


func _process(delta: float) -> void:
	tick_cooldowns(delta)


## Advance ability cooldowns. Called every frame; public for tests and for
## games that drive time themselves.
func tick_cooldowns(delta: float) -> void:
	if cooldowns.is_empty():
		set_process(false)
		return
	for ability in cooldowns.keys():
		var left := float(cooldowns[ability]) - maxf(delta, 0.0)
		if left <= 0.0:
			cooldowns.erase(ability)
			ability_ready.emit(ability)
		else:
			cooldowns[ability] = left


## Start an ability cooldown.
func start_cooldown(ability: StringName, seconds: float) -> void:
	if seconds <= 0.0:
		return
	cooldowns[ability] = seconds
	set_process(true)


## Seconds left on an ability's cooldown (0 when ready).
func cooldown_left(ability: StringName) -> float:
	return float(cooldowns.get(ability, 0.0))


## Rank held in a perk (0 when not granted).
func rank_of(perk_id: StringName) -> int:
	if not granted.has(perk_id):
		return 0
	return maxi(int(ranks.get(perk_id, 1)), 1)


## Unspent points in a pool (&"perk" or &"feat").
func points(pool: StringName) -> int:
	match pool:
		&"perk":
			return perk_points
		&"feat":
			return feat_points
	return 0


## Add (or with a negative amount, remove) points in a pool.
func add_points(pool: StringName, amount: int) -> void:
	match pool:
		&"perk":
			perk_points += amount
			perk_points_changed.emit(perk_points)
		&"feat":
			feat_points += amount
			feat_points_changed.emit(feat_points)


func _on_character_levelled_up(new_level: int) -> void:
	if perk_points_per_level != 0:
		add_points(&"perk", perk_points_per_level)
	if feat_point_interval > 0 and new_level > 0 and new_level % feat_point_interval == 0:
		add_points(&"feat", 1)


func save() -> Dictionary:
	dirty = false
	var rank_out := {}
	for k in ranks:
		rank_out[str(k)] = ranks[k]
	var paid_out := {}
	for k in paid:
		paid_out[str(k)] = paid[k]
	var cooldown_out := {}
	for k in cooldowns:
		cooldown_out[str(k)] = cooldowns[k]
	return {
		"granted": granted.duplicate(),
		"ranks": rank_out,
		"paid": paid_out,
		"perk_points": perk_points,
		"feat_points": feat_points,
		"cooldowns": cooldown_out,
	}


func load_data(data: Dictionary) -> void:
	granted.clear()
	for pid in (data.get("granted", []) as Array):
		var id := StringName(str(pid))
		if not granted.has(id):
			granted.append(id)
	ranks.clear()
	var saved_ranks: Variant = data.get("ranks", {})
	if saved_ranks is Dictionary:
		for k in saved_ranks:
			ranks[StringName(str(k))] = maxi(int(saved_ranks[k]), 1)
	paid.clear()
	var saved_paid: Variant = data.get("paid", {})
	if saved_paid is Dictionary:
		for k in saved_paid:
			paid[StringName(str(k))] = maxi(int(saved_paid[k]), 0)
	perk_points = int(data.get("perk_points", 0))
	feat_points = int(data.get("feat_points", 0))
	cooldowns.clear()
	var saved_cooldowns: Variant = data.get("cooldowns", {})
	if saved_cooldowns is Dictionary:
		for k in saved_cooldowns:
			var left := float(saved_cooldowns[k])
			if is_finite(left) and left > 0.0:
				cooldowns[StringName(str(k))] = left
	set_process(not cooldowns.is_empty())
	dirty = false
