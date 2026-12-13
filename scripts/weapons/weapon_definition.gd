class_name WeaponDefinition
extends Resource
## Genre-agnostic data definition for a weapon.
##
## A weapon is described by its [member attack_action] (the damage/timing
## template resolved by the existing combat stack) plus weapon-specific state
## rules: ammunition, fire mode, handling, and condition. Genres differ by
## [i]data[/i], not code — a post-apoc rifle, a sci-fi energy cell, a fantasy bow
## and a modern pistol are all [WeaponDefinition]s consumed by the same
## [WeaponComponent] and [WeaponController].
##
## Ammunition model (see [WeaponComponent]):
## [br]- [member ammo_type] empty → no ammo (melee, spell focus).
## [br]- [member magazine_size] > 0 → detachable magazine + one chambered round.
## [br]- [member magazine_size] == 0 with ammo → single-shot, chambered straight
##   from the reserve each reload (bow, musket, revolver-style).


## Unique identifier for this weapon definition.
@export var id: StringName = &""
## Human-readable name for UI display.
@export var display_name: String = ""
## Free-form weapon class tag. Suggested: &"firearm", &"energy", &"bow",
## &"melee", &"spell_focus", &"thrown". Not an enum so genres can extend it.
@export var weapon_class: StringName = &"firearm"
## The combat action resolved when this weapon fires (damage, range, crit, tags).
@export var attack_action: CombatAction
## Whether the weapon occupies both hands.
@export var two_handed: bool = false

@export_category("Ammunition")
## Ammo item form id / caliber tag. Empty means the weapon needs no ammo.
@export var ammo_type: StringName = &""
## Magazine capacity, NOT counting the chambered round. 0 = no magazine
## (single-shot weapons chamber directly from the reserve).
@export var magazine_size: int = 0
## Seconds to reload.
@export var reload_time: float = 1.5

@export_category("Fire mode")
## How the trigger cycles shots.
enum FireMode {
	SINGLE,    ## One shot per trigger pull (melee, bolt-action, bow).
	SEMI_AUTO, ## One shot per pull, self-loading.
	FULL_AUTO, ## Continuous fire while the trigger is held.
	BURST,     ## A fixed burst per pull.
}
@export var fire_mode: FireMode = FireMode.SEMI_AUTO
## Minimum seconds between shots (1 / rate of fire).
@export var shot_interval: float = 0.12
## Shots per burst when [member fire_mode] is BURST.
@export var burst_count: int = 3

@export_category("Hitscan")
## Local horizontal and vertical slopes for the rays in one shot. An empty
## pattern fires one straight ray through the weapon's regular aim spread.
## Each entry deals the attack action's damage once if it hits.
@export var projectile_offsets:PackedVector2Array

@export_category("Handling")
## Base hip-fire spread in degrees.
@export var spread: float = 2.0
## Spread while aiming down sights, in degrees.
@export var ads_spread: float = 0.5
## Recoil impulse applied per shot (genre/controller interprets it).
@export var recoil: float = 1.0
## Seconds to transition into/out of aiming down sights.
@export var ads_time: float = 0.2
## Seconds to equip/swap to this weapon.
@export var equip_time: float = 0.4

@export_category("Condition")
## Maximum condition (durability). 0 disables condition mechanics.
@export var max_condition: float = 100.0
## Condition lost per shot.
@export var condition_wear_per_shot: float = 0.5
## Damage multiplier at zero condition (1.0 = condition never affects damage).
@export var condition_min_damage_multiplier: float = 0.6

@export_category("Presentation")
## Animation requested on the shooter's puppet when this weapon fires. Empty
## skips the animation hook. The game maps the id to its own animation library.
@export var fire_animation: StringName = &"fire"
## Sound id requested when this weapon fires. Empty skips the sound hook.
@export var fire_sound: StringName = &""
## Animation requested while reloading. Empty skips the animation hook.
@export var reload_animation: StringName = &"reload"
## Sound id requested when a reload starts. Empty skips the sound hook.
@export var reload_sound: StringName = &""
## Animation requested on a dry fire. Empty skips the animation hook.
@export var empty_animation: StringName = &"empty"
## Sound id requested on a dry fire. Empty skips the sound hook.
@export var empty_sound: StringName = &""

@export_category("Meta")
## Attachment slot tags this weapon supports (genre-agnostic).
@export var attachment_slots: Array[StringName] = []
## Gameplay tags (e.g. &"silent", &"automatic", &"two_handed").
@export var tags: Array[StringName] = []


## Whether this weapon consumes ammunition.
func uses_ammo() -> bool:
	return ammo_type != &""


## Whether this weapon has a detachable magazine (vs. single-shot).
func has_magazine() -> bool:
	return uses_ammo() and magazine_size > 0


## Whether condition/durability mechanics apply.
func uses_condition() -> bool:
	return max_condition > 0.0


## Damage scale from condition: 1.0 at full, [member condition_min_damage_multiplier]
## at zero. Returns 1.0 when condition is disabled.
func condition_damage_scale(condition: float) -> float:
	if not uses_condition():
		return 1.0
	var ratio := clampf(condition / max_condition, 0.0, 1.0)
	return lerpf(condition_min_damage_multiplier, 1.0, ratio)


## Validate the definition. Returns an array of issue strings (empty = valid).
func validate() -> Array[String]:
	var issues: Array[String] = []
	if id == &"":
		issues.append("missing_id")
	if attack_action == null:
		issues.append("missing_attack_action")
	elif not attack_action.validate().is_empty():
		issues.append("invalid_attack_action")
	if uses_ammo():
		if magazine_size < 0:
			issues.append("negative_magazine_size")
		if reload_time <= 0.0:
			issues.append("nonpositive_reload_time")
	if not HitPipeline.valid_hitscan_pattern(projectile_offsets):
		issues.append("invalid_projectile_offsets")
	if shot_interval < 0.0:
		issues.append("negative_shot_interval")
	if fire_mode == FireMode.BURST and burst_count <= 0:
		issues.append("nonpositive_burst_count")
	if fire_mode < FireMode.SINGLE or fire_mode > FireMode.BURST:
		issues.append("invalid_fire_mode")
	for field in ["reload_time", "shot_interval", "spread", "ads_spread", "recoil", "ads_time", "equip_time", "max_condition", "condition_wear_per_shot"]:
		var value:float = get(field)
		if not is_finite(value) or value < 0:
			issues.append("invalid_" + field)
	if spread >= 90 or ads_spread >= 90:
		issues.append("spread_outside_forward_cone")
	if not is_finite(condition_min_damage_multiplier) or condition_min_damage_multiplier < 0 or condition_min_damage_multiplier > 1:
		issues.append("invalid_condition_multiplier")
	return issues
