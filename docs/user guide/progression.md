# Character Progression

Levels, skills, perks, and origins. XP flows through `SkillsComponent`
(skill XP and character XP, both with carryover remainders), perks gate on
levels/skills/other perks, and origins package starting stats. Formulas live
in `SKConfig` (`skill_xp_formula`, `character_xp_formula`) so every game
tunes its own curve without code.

## Earning XP

```gdscript
skills.add_skill_xp(&"sneak", 25)   # levels sneak, emits skill_levelled_up
skills.add_character_xp(100)        # levels the character, emits character_levelled_up
```

XP sources are game wiring, not framework magic. The three standard hooks:

- **Quest XP**: `QuestSystem.quest_completed.connect(func(id, xp): player_skills.add_character_xp(xp))`
- **Skill use**: call `add_skill_xp` from harvest/hit/craft callbacks.
- **Kills**: combat resolution calls `add_skill_xp` on the victor.

Unknown skills warn and bank nothing; negative awards clamp to zero; awards
without a loaded `SKConfig` bank safely instead of crashing.

## Skills

`SkillsComponent` holds base skill levels. Read them with `get_skill(id)`;
skill checks should use `get_effective_skill(id)`, which adds perk
`skill_bonus` effects. `DialogueContext.get_skill_level` returns the
player's effective skill, so dialogue skill checks work out of the box.

| Export | Default | Description |
|---|---|---|
| `skill_cap` | 100 | Highest level XP can raise a skill to (0 = uncapped). A capped skill banks no XP. |
| `character_xp_per_skill_level` | 0 | Character XP awarded on every skill level-up (skills raise the character). |

Saves loaded from JSON keep levels and XP integral.

## Perks, feats and traits

A `Perk` resource is one of three kinds:

| Kind | Bought with | Notes |
|---|---|---|
| `PERK` | perk points | One per character level (`PerkComponent.perk_points_per_level`). |
| `FEAT` | feat points | One every `feat_point_interval` levels (0 = never; award them yourself with `add_points(&"feat", n)`). |
| `TRAIT` | — | Never bought; granted free with `grant_free` (character creation, origins). |

Create a **Perk** from **Content Browser → New Record** and open **Perk
Tree…** to view the project's prerequisites. Drag from a prerequisite's
output to the perk it unlocks. Select a perk to inspect it, remove a
prerequisite, or save its graph edits. **Validate** finds missing IDs,
unresolved links, and circular chains.

Set level and skill gates and effects in the Inspector. Save the record,
then select **Register Perk** from the Content Browser to install it at
game startup. The graph includes standalone perks before registration so
you can design the chain first.

A `Perk` resource declares requirements and effects:

| Field | Description |
|---|---|
| `cost` | Points per rank (0 = free to take once qualified). |
| `max_rank` / `level_per_rank` | Ranks stack effects; rank N needs `required_level + (N-1) × level_per_rank`. |
| `required_level` / `required_skills` / `required_attributes` / `required_perks` | Character level, base skill minimums, attribute minimums, perk chain. |
| `excludes` | Mutually exclusive perks (checked both ways). |
| `tree` | Free-form grouping for UI (`get_perks(kind, tree)`). |
| `effects` | See below; every effect scales with rank. |

### Effects

| Type | Fields | Effect |
|---|---|---|
| `vital_max` | `vital`, `amount` | Raise a max vital (and heal by the same). Reversed on revoke. |
| `skill_xp_rate` | `skill_id` (blank = all), `multiplier` | Skill XP multiplier. |
| `skill_bonus` | `skill_id`, `amount` | Added to the effective skill. |
| `stat_add` / `stat_mult` | `stat`, `amount` / `multiplier` | Modify a named stat: `(base + Σadd) × Πmult`. |
| `ability` | `ability`, `cooldown`, `cost_vital`, `cost_amount` | Grants an active ability (see below). |
| `flag` | `flag` | A marker for game checks (`has_flag`). |

Stats are just names. Read your own with `PerkSystem.get_stat(entity, &"carry_weight", 100.0)`
or `PerkSystem.multiplier(entity, &"barter_prices")`. The framework reads these:

| Stat | Read by |
|---|---|
| `damage_dealt`, `damage_dealt_<type>`, `damage_dealt_melee` / `_ranged`, `damage_dealt_<action tag>` | `HitPipeline`, the attacker's outgoing damage. |
| `damage_taken`, `damage_taken_<type>` | `HitPipeline`, the target's incoming damage. |
| `reload_speed` | `WeaponComponent.get_reload_time` (2.0 = twice as fast). |
| `weapon_spread`, `weapon_recoil` | `WeaponComponent.describe_shot`. |
| `stamina_cost`, `mana_cost` | `CombatAction.can_afford` / `pay_cost`. |
| `moxie_regen`, `will_regen` | `VitalsComponent` regeneration rates. |
| `sprint_cost` | `FPSPlayerPuppet` sprint drain and jump cost. |
| `carry_weight` | `InventoryComponent.get_max_weight` (use `stat_add`). |

```gdscript
PerkSystem.register_perk(preload("res://perks/gunslinger.tres"))
var check := PerkSystem.can_take(player, &"gunslinger")  # {ok, reason} for UI
PerkSystem.grant(player, &"gunslinger")                  # spends points, adds a rank
PerkSystem.grant_free(player, &"night_owl")              # traits, rewards
PerkSystem.get_rank(player, &"gunslinger")
PerkSystem.has_flag(player, &"can_smith_ebony")
```

### Revoke and respec

`revoke(entity, id)` removes one rank, reverses `vital_max` and refunds
what was paid for that rank. It refuses to drop the last rank while another
granted perk requires it (`dependents()` lists them). `respec(entity)`
refunds every bought rank, dependents first, and keeps free grants such as
traits and origin perks.

### Active abilities

An `ability` effect makes a perk or feat an active skill:

```gdscript
if PerkSystem.can_use_ability(player, &"war_cry").ok:
	PerkSystem.use_ability(player, &"war_cry")  # pays cost, starts cooldown
PerkSystem.ability_used.connect(func(ref, ability): ...)  # the game applies the effect
```

Cooldowns tick on `PerkComponent` and are saved; `ability_ready` fires when
one ends.

Grants, ranks, payments, points and cooldowns live on `PerkComponent`
(saved with the entity); the system keeps no save data. Validate content
with `PerkSystem.validate_perk()`.

## Origins

An `Origin` resource (race, background, upbringing) applies once at
character creation:

```gdscript
origin.apply_to(player)  # attributes stack, skills set minimums, perks grant free (grant_free)
```

Requires `AttributesComponent` and `SkillsComponent`; starting perks need a
`PerkComponent` (warns without one). Origin perks go through
`grant_free`: exclusions apply, no points are spent, effects apply
immediately and respec keeps them. Unregistered ids are kept as markers.
