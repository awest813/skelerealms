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
## Rounds consumed per shot (energy weapons, double-barrel volleys). A shot
## needs this many ready rounds.
@export var ammo_per_shot: int = 1
## Load one round per [member reload_time] (shotgun tubes, revolvers, bows
## with quivers) instead of a whole magazine. Pulling the trigger with a round
## chambered interrupts the reload and fires.
@export var reload_per_round: bool = false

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
## Each entry deals the attack action's damage once if it hits. A non-empty
## pattern replaces [member pellets_per_shot] (the pattern is the volley).
@export var projectile_offsets:PackedVector2Array

@export_category("Handling")
## Base hip-fire spread in degrees.
@export var spread: float = 2.0
## Spread while aiming down sights, in degrees.
@export var ads_spread: float = 0.5
## Recoil impulse applied per shot (genre/controller interprets it).
@export var recoil: float = 1.0
## Projectiles/rays released per shot (shotgun pellets). Each pellet rolls its
## own spread and deals the attack action's full damage, so author per-pellet
## damage on [member attack_action]. One round of ammo is consumed per shot.
@export var pellets_per_shot: int = 1
## Seconds to transition into/out of aiming down sights.
@export var ads_time: float = 0.2
## Field of view multiplier while fully aimed (1.0 = no zoom, 0.3 = scope).
## Read by [FPSPlayerPuppet].
@export var ads_fov_multiplier: float = 0.7
## Seconds to equip/swap to this weapon.
@export var equip_time: float = 0.4

@export_category("Range")
## Distance at which damage starts to fall off. Ignored while
## [member falloff_end] is 0.
@export var falloff_start: float = 0.0
## Distance at which damage reaches [member falloff_min_multiplier]. 0 disables
## falloff (full damage out to the action's hitscan range).
@export var falloff_end: float = 0.0
## Damage multiplier at and beyond [member falloff_end].
@export var falloff_min_multiplier: float = 0.5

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


## Damage multiplier for a hit at [param distance] from the muzzle.
func falloff_scale(distance: float) -> float:
	return falloff_multiplier(distance, falloff_start, falloff_end, falloff_min_multiplier)


## Linear range falloff: 1.0 up to [param start], [param minimum] from
## [param end] on. [param end] <= 0 disables falloff.
static func falloff_multiplier(distance: float, start: float, end: float, minimum: float) -> float:
	if end <= 0.0 or not is_finite(distance):
		return 1.0
	if end <= start:
		return 1.0 if distance < end else minimum
	return lerpf(1.0, minimum, clampf(inverse_lerp(start, end, distance), 0.0, 1.0))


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
		if ammo_per_shot < 1:
			issues.append("nonpositive_ammo_per_shot")
		elif has_magazine() and ammo_per_shot > magazine_size + 1:
			issues.append("ammo_per_shot_exceeds_capacity")
		elif not has_magazine() and ammo_per_shot > 1:
			issues.append("ammo_per_shot_exceeds_capacity")
	if not is_finite(ads_fov_multiplier) or ads_fov_multiplier <= 0.0 or ads_fov_multiplier > 1.0:
		issues.append("invalid_ads_fov_multiplier")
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
	for field in ["falloff_start", "falloff_end"]:
		var value: float = get(field)
		if not is_finite(value) or value < 0:
			issues.append("invalid_" + field)
	if falloff_end > 0.0 and falloff_end < falloff_start:
		issues.append("falloff_end_before_start")
	if not is_finite(falloff_min_multiplier) or falloff_min_multiplier < 0 or falloff_min_multiplier > 1:
		issues.append("invalid_falloff_multiplier")
	if pellets_per_shot < 1:
		issues.append("nonpositive_pellets_per_shot")
	if spread >= 90 or ads_spread >= 90:
		issues.append("spread_outside_forward_cone")
	if not is_finite(condition_min_damage_multiplier) or condition_min_damage_multiplier < 0 or condition_min_damage_multiplier > 1:
		issues.append("invalid_condition_multiplier")
	return issues
