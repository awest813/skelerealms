# Combat System

Skelerealms ships a full combat subsystem under `scripts/combat/` that provides
Skyrim-style melee, Fallout-style hitscan, and RPG ability/spell hit resolution.
The system is data-driven, modular, and integrates with the existing
`DamageableComponent`, `VitalsComponent`, and `NPCComponent` signals.

For equipped weapons with ammunition, reloads, fire modes, condition and NPC
weapon decisions, use the [weapon layer](weapons.md) on top of this combat stack.

---

## Architecture overview

| File | Class | Role |
|---|---|---|
| `damage_packet.gd` | `DamagePacket` | Extends `DamageInfo`; adds crit flags, hit reaction, weapon source, and gameplay tags. |
| `combat_action.gd` | `CombatAction` | `Resource` declaring a single attack/spell: timing, costs, damage template, combo links. |
| `combatant_component.gd` | `CombatantComponent` | `SKEntityComponent` tracking poise, resistances, and block/parry/invincibility state. |
| `combat_state_machine.gd` | `CombatStateMachine` | Extends `FSMMachine`; drives Idle → Attack/Cast → Stagger → Knockdown → Death flow. |
| `hit_pipeline.gd` | `HitPipeline` | Stateless resolver for melee and hitscan hits. |
| `hitbox.gd` | `SKHitbox` | `Area3D` on weapon/projectile; deduplicates hits per swing. |
| `hurtbox.gd` | `SKHurtbox` | `Area3D` on entity body; routes hits to `DamageableComponent`. |
| `combat_action_module.gd` | `CombatActionModule` | `AIModule` that picks which `CombatAction` an NPC executes. |

---

## Setting up combat for an entity

### 1. Add `CombatantComponent`

Add a `CombatantComponent` node as a child of the entity.  Configure the exports:

| Property | Description |
|---|---|
| `max_poise` | Poise pool (depleted by hits; reaching 0 triggers stagger). |
| `poise_regen_rate` | Poise units recovered per second after `poise_regen_delay` seconds since last hit. |
| `resistances` | Dictionary of `StringName` damage-type → multiplier. `0.5` = half damage, `0.0` = immune. |
| `block_damage_multiplier` | Fraction of damage absorbed while blocking (default `0.25`). |
| `block_poise_multiplier` | Fraction of poise damage absorbed while blocking (default `0.5`). |

### 2. Add `CombatStateMachine`

Add a `CombatStateMachine` node and call `initialize(entity)` in your puppet's `_ready`:

```gdscript
func _ready() -> void:
    $CombatStateMachine.initialize(get_parent() as SKEntity)
```

Connect the machine's signals to your animation controller:

```gdscript
$CombatStateMachine.attack_started.connect(func(a): $AnimationPlayer.play(a.animation))
$CombatStateMachine.hitbox_active.connect(func(active): $Hitbox.active = active)
$CombatStateMachine.entity_died.connect(_on_death)
```

### 3. Add hitboxes and hurtboxes

- Place an `SKHitbox` `Area3D` on the weapon bone.  Set `owner_entity_ref` to the entity's name.
- Place one or more `SKHurtbox` `Area3D` nodes on body regions.  Set `owner_entity_ref` and optionally `damage_multiplier` for locational damage (e.g. `2.0` for head).

Connect the hitbox:

```gdscript
$Weapon/SKHitbox.hit_registered.connect(func(hurtbox):
    HitPipeline.resolve_hit($Weapon/SKHitbox, hurtbox, current_action, entity.name, &"iron_sword")
)
```

---

## Defining combat actions

Create a `CombatAction` resource (`.tres`):

| Property | Description |
|---|---|
| `id` | Unique `StringName` (e.g. `&"heavy_swing"`). |
| `action_type` | `MELEE`, `RANGED`, or `SPELL`. |
| `startup_duration` | Wind-up seconds before the hit window opens. |
| `active_duration` | Seconds the hitbox is active. |
| `recovery_duration` | Cooldown seconds after the hit; combo input accepted here. |
| `stamina_cost` / `mana_cost` | Resource cost deducted on execution. |
| `base_damage` | Dictionary of damage type → float (e.g. `{&"blunt": 20.0}`). |
| `poise_damage` | Poise removed from the target per hit. |
| `hit_reaction` | `&"flinch"`, `&"stagger"`, or `&"knockdown"`. |
| `crit_chance` / `crit_multiplier` | Probability and multiplier for critical hits. |
| `combo_links` | Array of action IDs that can chain from this one during recovery. |

---

## Executing an action

```gdscript
# Player presses attack button
if $CombatStateMachine.execute_action(heavy_swing_action):
    pass  # machine handles the rest
```

`execute_action` returns `false` if the entity is not in `Idle` state or cannot
afford the action's resource cost.

---

## Combos

Queue a follow-up during the recovery phase:

```gdscript
# During recovery of heavy_swing_action:
$CombatStateMachine.queue_combo(uppercut_action)
# Uppercut will chain automatically when recovery ends.
```

Check the combo window:

```gdscript
if $CombatStateMachine.is_in_combo_window():
    show_combo_prompt()
```

---

## Hitscan (ranged / firearms)

```gdscript
var result := HitPipeline.resolve_hitscan(
    get_world_3d().direct_space_state,
    muzzle.global_position,
    -muzzle.global_transform.basis.z,
    rifle_action,
    entity.name,
    &"rifle",
    [get_rid()]  # exclude shooter
)
```

---

## Stateful weapons

`HitPipeline.resolve_hitscan()` is the stateless primitive. When a weapon has
ammunition, reloads, condition, spread or fire modes, drive it through
`WeaponComponent` and `WeaponController` instead of calling `resolve_hitscan()`
directly. The controller applies spread and condition scaling, and
`WeaponPuppetBridge` supplies the muzzle transform and shooter exclusions.

See [Weapons](weapons.md) for the full integration guide and
[Weapon framework](../architecture/weapon_framework.md) for the contract.

## NPC combat AI

Add a `CombatActionModule` node under `NPCComponent`.  Export-assign an array of
`CombatAction` resources.  The module selects an action each frame based on
distance-to-target, available resources, and target state, then calls
`CombatStateMachine.execute_action()` on the NPC's machine.

## Physical arrows and spell projectiles

`CombatProjectile` sweeps each movement segment against bodies and area hurtboxes,
so a fast arrow cannot skip a thin target between physics ticks. It delegates
impact to `HitPipeline.resolve_collision()`, preserving the existing block,
parry, resistance and poise path. The game supplies its visual child nodes:

```gdscript
var arrow := CombatProjectile.new()
arrow.speed = 40.0
arrow.gravity = 9.8
add_child(arrow)
arrow.global_position = muzzle.global_position
arrow.impacted.connect(_on_arrow_impact)
if not arrow.launch(action, str(actor.name), -muzzle.global_basis.z, shooter_rids, &"bow"):
    arrow.queue_free()
```

`launch()` validates the action/direction and can only launch a node once.
`lifetime` and the action's `hitscan_range` bound travel; here the legacy range
field means maximum travelled path length. An impact emits `impacted(result,
position)` once, then frees the projectile; a miss that expires emits `expired`.
The action is copied at launch, so changing an equipped resource later cannot
change an arrow already in flight. Supply every shooter collision RID to exclude.
Clear transient projectiles on world travel or save restoration, as the example
does; the framework does not serialize their scene-owned flight state.

## Combat save/load lifecycle

`CombatStateMachine.initialize(entity)` is idempotent and wires death from vitals.
It rejects invalid actions, actors already dead, and resource costs without a
vitals component. Load completion cancels an in-flight action, disables its
hitboxes and clears transient block/parry/invulnerability. Saved health and broken
poise derive Death, Stagger or Idle, so loading a living save after death restores
the ability to act without replaying a kill reward. Custom controllers may call
`synchronize_after_load()` after applying their own snapshots.

`CombatActionModule` skips missing/dead/cross-world targets, null action entries,
unaffordable actions and attacks outside their engagement range. Game-specific
line-of-sight, navigation and tactics still belong in the consuming AI modules.

---

## Signals quick-reference

### `CombatStateMachine`
| Signal | When |
|---|---|
| `attack_started(action)` | Attack/cast begins. |
| `attack_finished(action)` | All three phases complete without interrupt. |
| `hitbox_active(active)` | Active phase starts/ends — toggle hitbox. |
| `animation_requested(anim_name)` | Play this animation. |
| `entity_died` | Death state entered. |
| `combat_state_changed(state_name)` | Any state transition. |

### `CombatantComponent`
| Signal | When |
|---|---|
| `poise_broken` | Poise reaches zero — should trigger stagger. |
| `poise_restored` | Poise refilled after stagger recovery. |
| `block_hit(hitbox)` | A blocked hit landed — attacker recoil / sound. |
| `parry_landed(hitbox)` | A parried hit — attacker stagger / feedback. |
| `invincibility_changed(active)` | I-frame window opened/closed. |

## Actor presentation

Attach `SKActorPresentation` and `VitalsComponent` to the same entity. Set
the idle and death clip names, whether the actor starts active, and whether
a defeated actor stays visible. When a puppet spawns, call
`bind_puppet(puppet, animation_player, live_collision_objects)` with the
body and hurtboxes that should work only while the actor is alive and
active. A streamed scene can do this from `PuppetSpawnerComponent.spawned_puppet`.

Use `set_active(true)` to wake an actor and `play_clip()` for live animation
changes such as a hit reaction. On death, the component disables the
bound collision layers and masks while the death clip plays. Saving
records activation on the entity. On load or when the puppet is replaced,
a live actor resumes its idle clip, a dormant actor stays hidden, and
a visible corpse is posed at the end of its death clip. Transient attacks
and emergence effects are rebuilt by the game.
