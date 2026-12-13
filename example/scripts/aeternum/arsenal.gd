extends RefCounted
## The First Row weapon slots. Existing saves use slot 0 for the rifle and 1 for the hatchet.

const RIFLE := 0
const HATCHET := 1
const PISTOL := 2
const SHOTGUN := 3
const NAMES := ["Salvaged rifle", "Fence hatchet", "Bunker sidearm", "Farm shotgun"]
const MODEL_IDS := {RIFLE: "rifle", PISTOL: "pistol", SHOTGUN: "shotgun"}
const FIRE_SOUNDS := {
	RIFLE: preload("res://aeternum_audio/rifle.wav"),
	PISTOL: preload("res://aeternum_audio/pistol.wav"),
	SHOTGUN: preload("res://aeternum_audio/shotgun.wav")
}
const NOISE_RADIUS := {RIFLE: 18.0, PISTOL: 11.0, SHOTGUN: 24.0}
const RESERVES := {PISTOL: 8, SHOTGUN: 4}
const SHOTGUN_PATTERN := [
	Vector2.ZERO, Vector2(0.078, 0), Vector2(0.02418, 0.0741), Vector2(-0.06318, 0.04602),
	Vector2(-0.06318, -0.04602), Vector2(0.02418, -0.0741)
]


static func make_gun(id:StringName, slot:int, ammo:StringName, magazine:int, reload:float,
	interval:float, reach:float, damage:float) -> WeaponComponent:
	var gun := WeaponComponent.new()
	gun.name = id
	var definition := WeaponDefinition.new()
	definition.id = StringName("aeternum_" + MODEL_IDS[slot])
	definition.display_name = NAMES[slot]
	definition.ammo_type = ammo
	definition.magazine_size = magazine
	definition.reload_time = reload
	definition.equip_time = 0
	definition.shot_interval = interval
	if slot == SHOTGUN:
		definition.projectile_offsets = PackedVector2Array(SHOTGUN_PATTERN)
	definition.attack_action = CombatAction.new()
	definition.attack_action.action_type = CombatAction.ActionType.RANGED
	definition.attack_action.hitscan_range = reach
	definition.attack_action.crit_chance = 0
	definition.attack_action.base_damage.assign({&"piercing": damage})
	gun.equip_weapon(definition)
	return gun
