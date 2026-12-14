# Changelog

## Unreleased

### Merged with the Godot 4.7.2 authoring tools

- The **World** tab is the grid World Editor. The scene validator this branch
  called the World Editor is now the **Scene Check** tab, added last in the
  workspace.
- Hitscan:
  - Weapons with authored `projectile_offsets` fire one ray per offset around
    a single spread roll.
  - `pellets_per_shot` still rolls spread per pellet.
  - Both paths trace the whole volley before applying damage, and both skip
    trigger volumes and the shooter's own hurtboxes.
- Perks: `Perk.definition_issues` holds the full validation (ranks, costs,
  self-references, contradictions and effects). `PerkSystem.validate_perk`
  calls it.
- Items: `ItemComponent.move_to_inventory` drops the item when the target has
  no inventory. It refuses a move when the target is out of item slots or
  over its weight limit.
- Fixed: script cycles that leaked scripts at exit on Godot 4.7:
  - `PerkSystem` with `CombatAction`.
  - `CovenSystem` with `CovensComponent`.
- Fixed: `SKLTOnCondition` broke the editor's deep reload of loot scenes. It
  now looks up autoloads at run time.
- The dialogue preview context keeps test values with `set_test_value` and
  implements the continuity-value API.

### World and instance loading

- World loads report real progress. `SKSceneLoadTask` now uses the engine's
  threaded loader and gains `progress()` and `failed()`. `WorldLoader` emits
  the new `load_progress_updated` signal (the misspelt
  `load_scene_progess_updated` still fires). Before, progress jumped straight
  from 0 to 100 %.
- New `WorldLoader` API:
  - Preloading: `preload_world`, `is_world_preloaded`, `release_preloads`
    and `max_preloaded_worlds`. Doors can warm their destination with
    `preload_destination`.
  - Signals `world_unloading(world_id)` and `world_changed(previous, current)`.
  - Queries `get_active_world()` and `is_world_active(id)`.
- Fixed: a player teleport within the current world reloaded the whole
  world. It now moves the player at once.
- Fixed: players ignored a door's arrival rotation (only NPCs used it).
  - `TeleportComponent.teleport` takes an optional facing.
  - New `PuppetSpawnerComponent.set_puppet_rotation`, an alias of
    `set_arrival_rotation`.
  - New `PlayerComponent.arrived` signal.
- `SKEntityManager`:
  - Fixed: a scene whose root is not an `SKEntity` caused a script error
    (in `add_entity`) or leaked a node (when loading from a save). It now
    fails cleanly.
  - `entities_path` falls back to `res://entities`.
  - New `prefetch(ids)` / `clear_prefetch()` warm entity scenes in the
    background.
- `Door` now runs its base `_ready`, so it takes part in world-object
  message broadcasting like other world objects.

### World Editor

- New **World** bottom panel:
  - Lists every world on disk; double-click to open one.
  - Lists what the open world places (world entities, doors, loose
    entities), with a filter and click-to-select.
  - Validates the open world and lists errors and warnings. Problems found
    include unsynced, misplaced or duplicate entities; doors with missing,
    broken or stale data; one-way doors (optional deep check); loose
    entities; and a world root not named after its file.
  - **Sync all** fixes every entity and door in one go.
  - **Place entity…** adds a marker; this can be undone.
- New `SKWorldAuthoring` holds the panel's logic without editor dependencies:
  `scan_worlds`, `collect`, `validate`, `sync_world_entity`, `sync_all` and
  `sync_door`. `WorldLoader` uses the same world scan, so the editor and the
  game agree on world ids.
- Fixed in `SKWorldEntity`:
  - Sync now saves the entity scene to disk and records rotation. Before, it
    only changed the scene in memory, so synced positions were lost on
    restart.
  - Changing the entity could delete a node the author placed under the
    marker; only the preview is now replaced.
  - Clearing the entity now clears the preview.
  - Non-entity scenes no longer leak.
- Fixed in the door inspector:
  - "Jump to door location" matched worlds by substring ("town" could open
    "town_hall" or a `.import` file).
- Fixed: the Coven Relationship Matrix raised script errors when opened in
  the editor, because it called a method on a non-tool resource.
- Example: the demo world's three world entity markers sat at the origin
  instead of where their entities live. The World Editor's validation found
  this.
  - It crashed on doors with no destination.
  - "Set position data" crashed when `instance` was empty and ignored
    rotation.

### Companions and enemy AI

- Companions now fight for the player:
  - They engage anyone who targets or hurts the player, and join fights the
    player starts against NPCs that fight back or are hostile. They stay out
    of stray hits on bystanders.
  - New: `CompanionSystem.assist_player`, `combat_assist`, `assist_range`,
    the `companion_assisting` signal, `is_companion` and `watch_player`.
  - Player friendly fire no longer turns a companion hostile. It costs a
    rate-limited point of affinity instead. Companions ignore each other's
    hits.
  - Fixed: a companion fighting when the player fast-travelled stayed behind
    in combat forever. It now breaks off and catches up.
  - Fixed: dead companions kept teleporting after the player.
  - Fixed: companions kept walking into the player after arriving.
- Enemy AI (default threat response):
  - Fixed: corpses retaliated when hit.
  - Fixed: the "Friend" friendly-fire setting tolerated hits forever. It now
    turns on a friend after `friendly_fire_tolerance` hits within
    `friendly_fire_window` seconds, as documented.
  - Fixed: the `assistance` setting did nothing. Attacked NPCs now call nearby
    allies for help (`help_radius`, `called_for_help`).
  - New morale: `flee_health_fraction`.
  - Fleeing no longer re-triggers on every hit and ends when the NPC is safe
    (`flee_safe_distance`, `is_fleeing`, `stop_fleeing`, `stopped_fleeing`).
- `NPCComponent`: new `combat_leash_distance`, `add_enemy` and `forget_enemy`.

### Framework audit

- Status effects:
  - Re-applying an active effect now calls the new `StatusEffect.on_reapply`
    hook. Timed effects refresh their duration by default; `reapply_mode`
    also offers Extend (capped by `max_duration`) and Ignore. Previously a
    second application was silently dropped, so a fresh poison never
    restarted its timer.
  - `add_effect` returns whether the effect is active afterwards.
  - New host signals `effect_added`, `effect_reapplied` and `effect_removed`.
  - New helpers `get_effect`, `get_effects_with_tag`,
    `remove_effects_with_tag` and `clear_effects`. `EffectsComponent` gains
    `has_effect`, `has_effect_with_tag` and `remove_effects_with_tag`.
- Crime:
  - Fixed: a crime reported again in a later frame (a second witness) was
    recorded, and charged, twice.
  - Fixed: crime severities missing from the bounty table carried no bounty.
    They now use the nearest lower listed severity.
  - Witnesses are no longer duplicated, and `reset_data` clears the queue.
  - New: `total_bounty`, `covens_wanting`, `punish_crimes_of` (clears one
    perpetrator only) and `pay_bounty` (all or nothing).
- Companions: dead NPCs cannot be recruited, and FRACTURED companions refuse
  to rejoin until their affinity recovers (`refuse_fractured`). New
  `can_recruit` returns the reason.
- Attributes:
  - Fixed: `save()` returned the live dictionary, so later changes rewrote
    the snapshot.
  - Fixed: whole numbers reloaded from JSON as floats.
  - New: `get_attribute`, `set_attribute`, `modify_attribute`,
    `get_effective_attribute` (perk stat `attr_<name>`) and the
    `attribute_changed` signal.
- Barter: haggle tolerance is clamped to 0–0.95, so a misconfigured vendor
  can no longer haggle prices to zero or below.
- Lifecycle:
  - `GOAPComponent` now runs the base component `_ready`, so it receives
    scene enter/exit hooks.
  - A component placed outside an entity no longer crashes in `_ready`.

### Loot, corpse looting and crafting

- Corpse looting: `LootDropComponent.mode = KEEP_ON_BODY` turns a dead body
  into a container.
  - Rolled loot and carried gear stay on the body.
  - New API: `is_lootable`, `get_loot`, `take_item`, `take_all` (respects the
    looter's carry limit), plus signals `looted` and `emptied`.
  - With an `InteractiveComponent`, a corpse shows "SEARCH". Interacting emits
    `loot_requested`, or takes everything with `take_all_on_interact`.
  - In the default drop mode, rolled money, stacks and ammo now stay on the
    body for looting.
- Loot tables:
  - Fixed: entries are read at every roll, so tables built in code (or
    entries added after `_ready`) roll. Previously they resolved to nothing.
  - Fixed: `SKLTXOfItem` always returned the first X entries in order. It now
    picks at random without repeats, and entries that roll nothing do not use
    up a pick.
  - Condition expressions can call `player_level()`, `player_skill()`,
    `has_perk()`, `quest_status()`, `player()` and `roll()`. Non-bool results
    are judged by truthiness rather than always true.
  - New entries `SKLTStack` and `SKLTAmmo`; `SKLTCurrency` gains `chance`.
    Results carry `stacks` and `ammo`.
  - New: `SKLootTable.validate()`; seedable `SKLootTable.rng`; and
    `InventoryComponent.add_loot(roll)` (refused spawned items are removed,
    not orphaned).
- Chests:
  - Fixed: chests never restocked. The looted time was never recorded, and the
    elapsed-time check ran backwards.
  - Chests now record when something is taken, save that clock, and restock
    after `reset_time_minutes` (never while in the scene). New `restock()` and
    `restocked`.
  - `owner_id` marks generated items as owned.
- Crafting:
  - Recipe outputs can be stacks (`output_as_stack`).
  - New recipe requirements: `required_tools` (held but not consumed),
    `required_perk` and `money_cost`.
  - `skill_xp` trains the crafting skill.
  - Station: `check_recipe()` returns the failure reason, plus
    `max_craftable` and `craft_many`.
  - A full inventory fails with `inventory_full` and rolls back materials and
    money.
- Dead Signal raider bodies use `KEEP_ON_BODY` corpse looting.

### Inventory

- Fixed: chests and inventories that rolled a loot table hit a script error
  when assigning the rolled currencies, which aborted every restock and
  generation. Rolled money now adds to the existing balance
  (`merge_currencies`).
- Fixed: JSON saves with currencies failed to load into the typed balance.
- Fixed: crafting could consume equipped gear and quest items. It now spends
  stacked units first, then unequipped copies, then equipped ones, and never
  quest items. Crafting skill checks count perk skill bonuses.
- Fixed: a respawning chest destroyed quest items stored in it, and left its
  ammo behind; restocks now keep quest items and clear stacks and ammo.
- Carry weight:
  - `ItemComponent.weight`.
  - `InventoryComponent.max_weight` (raised by the `carry_weight` perk stat),
    plus `ammo_weight` and `stack_weight`.
  - `get_total_weight`, `is_overencumbered` and the `encumbrance_changed`
    signal.
  - Optional `refuse_when_full`.
  - Overencumbered players move at half speed and cannot sprint or jump
    (`FPSPlayerPuppet.encumbered_speed_multiplier`).
- Quantity stacks (`add_stack`, `remove_stack`, `count_stack`,
  `transfer_stack_to`) for materials and consumables. Stacks are saved,
  counted by `count_item_by_data` and used by crafting.
- Quest items can no longer be dropped, transferred or sold unless a script
  forces it. Death loot still drops them.
- `move_to_inventory` returns whether the item arrived. A refused world pickup
  stays where it lies instead of being dropped in front of the player.
  Inventory-to-inventory moves go through `transfer_item_to`, so equipment and
  rollback rules apply.
- New queries:
  - `InventoryComponent`: `get_items_sorted`, `get_items_in_category`
    (`ItemComponent.category`), `get_spendable_items_of_form`.
  - `EquipmentComponent`: `is_equipped`, `get_slot_of`, `get_item_in_slot`,
    `get_equipped_items`.
- `remove_from_inventory` returns whether the item was there.
- New guide: docs/user guide/inventory.md.

### Stamina, ammo and camera

- Stamina:
  - Regeneration waits `moxie_regen_delay` (0.75 s) after a spend.
    Previously it paused for a single frame.
  - Running dry leaves the actor *winded* (`is_winded`) until stamina reaches
    `exhaustion_recovery` (25%), so sprint no longer flickers on and off at
    empty.
  - New: `spend_moxie(cost)`; `tick_regen(delta)`; `moxie_regen` and
    `will_regen` perk stats.
- Fixed in `VitalsComponent`:
  - `exhausted` and `drained` emitted on every regeneration tick until 1 point
    came back. They now emit once.
  - The dead regenerated stamina and will.
  - Non-finite values could poison vitals.
  - Loads did not clamp current values to their maximums or refresh the HUD.
  - `hurt` was never emitted; it now fires on health loss.
- `FPSPlayerPuppet` sprinting drains stamina only while moving on the ground.
  New: `jump_moxie_cost`, `can_sprint()`, `sprint_cost` perk stat.
- Camera:
  - Fixed: mouse look was inverted by default (mouse up looked down).
  - `FPSPlayerPuppet` now has recoil kick with recovery, damage screen shake
    that never moves aim, ADS zoom (`WeaponDefinition.ads_fov_multiplier`),
    a sprint FOV boost, ADS sensitivity, gamepad look actions and a pitch
    clamp.
  - Assign `puppet.weapon_controller`. New API: `set_look`, `get_look_pitch`,
    `add_trauma`.
  - `SKCameraFeel` holds the same logic for custom controllers.
- Ammo:
  - `InventoryComponent.ammo_capacity` caps each type (`ammo_space`).
  - `WeaponDefinition.ammo_per_shot`.
  - `reload_per_round`: shell-by-shell reloads, interrupted by firing.
  - New `WeaponComponent.unload()`, and signals `ammo_changed(ready, reserve)`
    and `round_loaded`.
- The shooter examples (modern, Dead Signal, zombie, sci-fi) use the puppet's
  camera feel in place of hand-rolled FOV lerps and permanent recoil kicks.
  Saves store the look pitch without recoil.

### Perks, skills and feats

- Perks have ranks. `max_rank` stacks effects and `level_per_rank` raises the
  level needed for each rank.
- Added feats and traits. Perks now come in three kinds: perks are bought with
  perk points; feats with feat points (`PerkComponent.feat_point_interval`, or
  awarded by the game); traits are never bought, only granted free.
- New requirements and grouping: `required_attributes`, mutually exclusive
  `excludes` (checked both ways), `cost`, and `tree` for UI grouping.
- New effects:
  - `stat_add` / `stat_mult` modify named stats.
  - `skill_bonus` raises effective skills.
  - `ability` grants an active ability with a cooldown and a vital cost
    (`can_use_ability`, `use_ability`, `ability_used`; cooldowns are saved).
- Combat and weapons read perk stats: outgoing and incoming damage in
  `HitPipeline` (by damage type, melee/ranged and action tag), reload speed,
  weapon spread and recoil, and stamina/mana costs of combat actions.
- `PerkSystem.revoke` reverses a rank and refunds it; it is refused while
  another perk depends on it. `respec` refunds every bought rank and keeps
  free grants. `grant_free` handles traits, origins and rewards.
- Skills:
  - New `get_skill` and `get_effective_skill`.
  - `skill_cap` (default 100).
  - `character_xp_per_skill_level` feeds character XP from skill level-ups.
  - Fixed: loading a JSON save could leave float skill levels and fail on the
    typed XP ledger.
- Dialogue skill checks now read the player's effective skill (previously
  always 0).
- Origins grant starting perks through `grant_free`, so exclusions apply,
  ranks are tracked and respec keeps them.
- `PerkSystem.validate_perk` also checks ranks, costs, contradictions, stats,
  skills and abilities.

### Faction support

- Dead Signal now plays its factions. Raiders and the Wardens are covens, and
  killing raiders earns Warden reputation. At Friendly, Ivo trades; at Allied,
  he recruits you, and extraction promotes you. Shooting him turns the Wardens
  hostile and he fights back. Reputation, membership and kill credit survive
  save/load and reset on restart, and the game unregisters its covens when it
  closes.
- Fixed: player reputation never affected NPC behaviour. Reputation is a
  coven's opinion of the player coven, but the player was only judged through a
  `CovensComponent`, which the player usually lacks. The player now always
  belongs to the player coven (`skelerealms/player_coven`, default `Player`).
- Fixed: in `determine_opinion_of`, a zero crime entry was always added. In
  minimum mode every positive faction opinion read as 0, and average mode
  truncated by integer division. Crimes now also count against a target with
  no covens.
- Fixed: the theft check asked the taker's covens about the owner. The
  owner's covens now decide whether the taker is trusted.
- Added faction-owned items (`item_owner` set to a coven id): members and
  friends of the coven may take them, and stealing one is a crime against the
  coven.
- `CovenSystem`:
  - Opinions are clamped to -100..100.
  - New: `get_opinion`, `set_opinion`, `change_mutual_opinion`,
    `get_disposition`, `are_hostile`.
  - Reputation helpers: `get_reputation`, `change_reputation`,
    `get_reputation_disposition`.
  - Entity queries: `covens_of`, `coven_opinion_of`, `entity_opinion_of`,
    `is_hostile_to`, `find_player`.
  - Membership: `join`, `leave`, `get_rank`, `get_members`.
  - Signals: `opinion_changed`, `disposition_changed` (only on threshold
    crossings) and `membership_changed`.
- `Coven.member_opinion` (how a coven regards its own members) and rank-ladder
  helpers. `CovensComponent` gains `set_rank`, `promote`, `demote` and the
  `joined_coven`, `left_coven` and `rank_changed` signals.
- Factions joined at runtime survive save/load (the component is recreated).
  Loading drops groups for covens that were left. A `CovenRankData` without a
  coven is skipped instead of crashing.
- Dialogue: `faction_member` and `faction_rank_min` conditions;
  `faction_join`, `faction_leave`, `faction_promote` and `faction_demote`
  effects; validation reports `missing_faction`.
- The Coven matrix editor edits `member_opinion` on the diagonal, has a player
  reputation column, and clamps values to ±100.

### NPC AI, schedules, navigation, lighting and chunks audit

- Fixed: `LightEstimation` read 0 everywhere. Its cameras' cull mask (layers
  10–20) also culled every light on the default layer, and its cameras live
  inside SubViewports, which do not inherit the probe transform, so it sampled
  the world origin. The new `light_layers` mask (default layer 1) is added to
  the camera masks; a rendered check now reads 0.61 in sun and 0.00 under a roof.
  Concurrent requests no longer move the probe mid-render, and a headless
  renderer reports fully lit instead of crashing on a null image.
- Fixed: `EyesPerception` without a light probe never perceived anything; it now
  treats targets as lit. Sight and coverage rays exclude the viewer's own body,
  `get_thing_under_sight()` measures range from the eyes' global position,
  light is sampled at the target's bounds centre rather than its feet,
  coverage AABBs respect target rotation/scale, and slow sweeps no longer stack.
- Fixed: NPC routes containing a door raised a script error (`Array[int]`
  assignment) and targeted the point before the door instead of the door.
  In-scene routes whose door or destination was far away stalled forever.
  Off-scene NPCs crossing a door walked across coordinate spaces; they now step
  through. `destination_reached` is emitted, the target is cleared on arrival,
  clearing it no longer crashes, and a puppet spawned mid-route resumes walking.
- Fixed: leaving every schedule window never called `on_event_ended()` (a
  `SandboxSchedule` idle objective leaked) and emitted `schedule_updated(null)`
  every minute. Equal window bounds (00:00 → 00:00) now mean all day.
- Fixed: `PackageMovementModule` re-pathed the puppet every frame; it now paths
  on destination changes and about once a second. Off-scene NPCs walk toward
  their package targets.
- `DefaultMovementModule` steers horizontally, applies gravity (`use_gravity`)
  and turns the puppet to face its movement (`turn_speed`).
- Granular navigation: A* re-pushes improved open nodes (stale heap order could
  return a costlier route), the cross-world heuristic is zero instead of an
  inadmissible 1000, `nearest_point()` is an exact iterative search, networks
  build balanced KD-trees, and the broken unused `construct_tree()` works.
- `SKEnvironmentController` gains `continuous` (smooth per-frame sun instead of
  2 s steps), re-applies after a save loads, and clamps the minute fraction;
  `day_progress_for()` is exposed for tests.
- Chunk manager: added a regression test that per-frame `update()` calls with
  multi-frame loads still mount (they do).

### Example game readiness

- Added a title screen (`launcher.tscn`, now the run scene) listing all seven
  games; pause menus gain "Main menu", the fantasy arena gains the shared pause
  menu, and Esc in the district returns to the title. `launcher_playback.tscn`
  opens every game twice in one process and is part of the framework and
  distribution gates.
- Enemy riflemen in the post-apocalyptic, modern and sci-fi games no longer hit
  every shot in lockstep: they aim inside a 6° cone (wider against a moving
  player), wait 0.7 s after gaining sight, and jitter their fire interval. An idle
  player previously dropped to 10 HP in eight seconds in Dead Signal.

### Dialogue and choice-flag audit

- Fixed: schedule `ContinuityCondition` compared flags with `==` against a float,
  a script error for the bool flags dialogue writes. Flags now coerce through
  `ContinuityFlags` (bools as 1/0, numeric strings parsed).
- Fixed: conversations restored from a save used a default `DialogueContext`,
  losing the game's inventory/skill rules. `DialogueSystem.context_factory` now
  builds contexts for default starts and restores.
- Fixed: a snapshot pointing at a removed node left an active-but-empty session.
- Fixed: a failed `consume_item` still applied the choice's other effects.
  Payments are now taken first, all-or-nothing, with refunds.
- Fixed: unknown condition/effect types could not be extended despite the docs;
  they now delegate to `evaluate_custom_condition()` / `apply_custom_effect()`.
- Added value flags: `value_compare`, `flag_set` and `any_of` conditions, `negate`
  and player-facing `blocked_text` on every condition; `set_value`, `add_value`
  and `clear_flag` effects.
- Added `DialogueChoice.once` (spent by persuasion attempts too, so failed rolls
  cannot be rerolled) and `hide_when_unavailable`.
- Added router nodes for flag-based openings and branches.
- Added `GameInfo.set_continuity_flag()`, `clear_continuity_flag()`,
  `get_continuity_flag()` and the `continuity_flag_changed` signal.
- Validation reports unreachable nodes, router side effects, unknown compare
  operators, empty `any_of` groups, empty flag keys and empty slots.

### Gun combat audit

- Automatic fire now holds `shot_interval` at any frame rate: cooldown overshoot
  carries into the next shot (at most one owed shot after a hitch) and fast
  weapons may release several shots per frame. Previously the rate rounded up to
  whole frames (0.1 s at 60 fps fired every 0.117 s).
- A shot's spread no longer includes its own recoil (first-shot accuracy), and
  accumulated recoil is capped by `WeaponController.max_recoil`.
- Automatic/burst pulls on an empty weapon now click (`dry_fire`) and auto-reload
  like semi-auto; running dry ends the hold, so bursts no longer resume after a
  reload.
- Semi/single pulls made just before the shot interval ends are buffered
  (`trigger_buffer_time`) instead of dropped. Optional
  `interrupt_reload_to_fire`.
- Added `WeaponDefinition.pellets_per_shot` (shotguns) and a seedable
  `WeaponController.rng` for spread.
- Hitscan and `CombatProjectile` pass through trigger/perception areas, the
  shooter's own hurtboxes and bodies that own hurtboxes, instead of stopping dead
  on them. `resolve_hitscan()` takes an optional `collision_mask`; projectiles
  take a `damage_scale` (weapon condition).
- NPCs reload when empty even while suppressed or out of range, fire automatic
  weapons in bursts at the weapon's rate (`auto_burst_shots`, `burst_count`), and
  can resolve shots through `WeaponCombatModule.resolve_shot()` with pellets,
  condition, falloff and NPC inaccuracy (`accuracy_spread_multiplier`,
  `suppression_spread`).
- Added range falloff (`falloff_start`, `falloff_end`, `falloff_min_multiplier`).
- `WeaponController.resolve_shot()` reports per-ray impacts (`last_impacts`,
  `shot_impacted`) with position, normal and collider for decals and hit markers;
  `resolve_shot_rays()`, `spread_direction()` and `best_result()` are static
  helpers shared with NPCs.
- `WeaponComponent.get_shot_cooldown()` / `is_reloading()` accessors; removed the
  unused `_wear_condition()`.

## 1.6.0 — 2026-11-20

- Added optional ship module definitions, four-slot power/mass fitting, persistent
  hull/shield/energy/fuel/missile state and swept guided projectiles using the
  existing damage/hitscan framework.
- Added Starlane Frontier: six-axis arcade flight, impact damage, pirate combat,
  three streamed sectors, interrupted fuel-cost jumps and a salvage/relay/return
  contract that preserves sandbox flight after completion.
- Added dockside purchases, owned refits, four paint options and paid repair,
  refuel and rearm services. Fitting preserves damage and resource pools.
- Added 23 regressions / 149 assertions, source/export input playback, a real-time
  space endurance gate and cumulative `-RequireSpaceSoak` release packaging.
  Space scenery batches stars and retains five actors with at most two pirate
  puppets. Flight Lab remains a separate prototype with its own save format.


## 1.5.0 — 2026-11-20

### Sci-fi / space-opera shipboard integration

- Add Starward Relay, an independent command/engineering encounter with owned
  pulse and ion weapons, finite cell reserves, heat and automatic-fire overheat
  cancellation, delayed cooling, finite coolant and canonical restored locks.
- Add saved per-actor shields, ion shield stripping, health overflow, delayed
  regeneration and dead/invincible guards. Add suit oxygen, a breached compartment,
  asphyxiation, canisters and reactor-controlled air recovery.
- Add ship stores, reactor repair, a powered navigation chart and jump-console
  completion, compact ship navigation and disposable sentry puppets.
- Add 24 scene tests / 131 assertions and actual input playback from source and
  pack. Add a runtime-fingerprinted sci-fi soak and require all four 30-minute
  genre gates for sci-fi production packaging. Gameplay policy stays in examples.

## 1.4.2 — 2026-11-19

### Measured zombie performance improvements

- Compress the existing clearance mask into shared-cut navigation polygons:
  up to 66 polygons / 132 vertices per sector instead of 1,878 / 3,249.
  Preserve every original walkable tile and the existing navigation lifecycle.
- Cache immutable meshes for two geometry layouts. Reuse per-puppet sight-query
  objects, skip out-of-range sight rays and avoid retargeting unchanged paths.
- Add a repeatable native benchmark and geometry/query-lifetime regressions.
  Initial three-run measurements reduce warm cell-construction CPU about 73%
  and six-infected AI CPU about 33–35%; synchronized travel time remains flat.
  See the performance guide for measurement boundaries and reproduction steps.

## 1.4.1 — 2026-11-19

### Zombie navigation and restore hardening

- Generate streamed navigation polygons from the same obstacle footprints used
  for world collision, with clearance for infected bodies. Navigation agents
  now route around cover toward visible or last-heard targets.
- Wait for the navigation server to mount the destination and retire the old
  sector before resuming gameplay; restored agents rebuild their routes.
- Preserve bite cooldowns across disk restores and sector changes instead of
  granting a fresh attack delay every time puppets are recreated.
- Add actual barrier traversal, navigation unload/restore and bite-timer
  regressions. The full gate now covers 756 tests / 4,996 assertions.
- Isolate the post-apocalyptic exact-value restore assertion from live minute
  ticks; the endurance test continues exercising real-time needs decay.

## 1.4.0 — 2026-11-18

### Zombie survival integration

- Add Last Light, a separate two-sector zombie survival graybox with finite
  ammunition, silent stamina-funded melee, caches and medical-sample recovery.
- Add world-collision infected pursuit with sight and expiring sound memory,
  gunshot/noisemaker attraction, close-range HitPipeline bites, progressive
  infection, finite antidotes and healing. Cover and invincibility block bites.
- Add a ten-second proximity-gated evacuation and one final reinforcement wave
  that reuses six stable slots once. Persist hearing, infection, supplies,
  objectives, wave/death state and evacuation through fresh-scene saves.
- Add 21 zombie integration tests, real input playback from source and pack,
  and a fingerprinted 30-minute horde/evacuation/save/rewind soak.
  Zombie production packaging requires all three current genre endurance gates.
- Keep zombie gameplay policy in the example layer; the reusable framework
  runtime retains the same genre-independent APIs.

## 1.3.0 — 2026-11-18

### Modern tactical integration

- Add Clear Line, an independent modern urban scenario with two owned firearm
  items, separate calibers, automatic/burst carbine modes and a semi-auto sidearm.
- Add example-local finite ballistic armor, armor plates and bandages, aid
  stations, intel recovery, a collision-based civilian escort and extraction
  that requires the living civilian to reach its beacon. Civilian death fails
  the mission and can be rewound through a prior save.
- Persist both gun states, condition, armor, supplies, fire mode and mission
  state across fresh-scene saves. Keep all eight actor/item IDs stable through
  streamed scenery/puppet changes.
- Add modern integration and actual input playback checks to framework and
  exported-pack verification, plus a fingerprinted 30-minute modern soak.
  Modern production packaging requires that gate and the existing genre gates.
- Allow the shared example pause menu to display an encounter-specific title;
  the existing Dead Signal default remains unchanged. No modern-specific
  dependency is added to the reusable framework runtime.

## 1.2.0 — 2026-11-17

### Post-apocalyptic production hardening

- Validate firearm data and action costs before use. Dead/unavailable owners
  cannot fire/reload; released shots retain damage/condition/source context across
  callbacks, recursive shots are rejected, and interrupted reloads refund ammo.
- Preserve per-item magazines, chambers and condition across swaps, transfers
  and saves. Deprecated accidental ammunition/repair replenishment by repeated
  item equip is removed. `UNAVAILABLE` appends to FireResult without renumbering.
- Reset controller trigger/aim/recoil state on restore/relink/death/equipment
  changes; latch burst pulls until release. NPC decisions reject cross-world/dead
  targets and query/exclude external puppets in their actual physics world.
- Roll back refused/partial ammo transfers. Item drops respect owner-world walls,
  unloads and new ownership; legacy corpse loot defers death checks until all
  components restore and cannot leak into a later living snapshot.
- Isolate need snapshots, restore threshold bookkeeping silently and tolerate
  callback mutation/nonfinite rates. Dead Signal now demonstrates food, water,
  starvation/dehydration, pause/focus handling and save/load menu feedback.
- `SaveSystem.save()` adds a boolean commit result; I/O failure preserves the
  previous slot. Existing callers can ignore the result.
- Add fresh-host verification, a fingerprinted 30-minute post-apocalyptic soak
  runner and production packaging that requires its passing report. Runtime
  platform remains Windows / Godot 4.6.3; see the production profile for limits.
- Make editor autoload registration idempotent, preserve authored settings through
  plugin disable/re-enable, and synchronize the installed-version marker. Add
  native lifecycle checks and cold-export/packed-content/input verification.

## 1.1.0 — 2026-11-17

### Production fantasy-RPG hardening

- Save schema 3: durable deletion history, cache-eviction separation, earlier-slot
  recovery of consumed items, stale runtime-loot removal and isolated snapshots.
- Persistent status effects with explicit restore/discard hooks and reusable
  timed effects; safe spell targeting and frame callback dispatch.
- Swept-collision projectiles, combat lifecycle reconciliation and action-data
  validation, item-backed weapon ownership and standing-clearance safeguards.
- Canonical-path shared scene jobs with tracked worker-pool loading, main-thread
  mounting, cancellation draining, origin following and streaming diagnostics.
- Inventory/equipment/trade rollback and reentrancy fixes, plus malformed-recipe
  rejection and equipped-weapon consistency.
- Playable Ashen Ward fantasy example, navigation seam integration tests,
  1,000-transition and 500-actor checks, real-time soak tooling, strict verification,
  Windows CI configuration and source-fingerprinted addon packaging.
- Production validation profile: Windows, Godot 4.6.3 and GUT 9.6.1. See
  [the readiness contract](docs/architecture/production_readiness.md).

### Added

- Dead Signal: independent post-apocalyptic FPS example with a semi-auto carbine,
  crowbar, ranged raiders and cover, scavenging, radiation treatment, two streamed
  sectors, power-cell extraction objective and persistent saves. Includes real
  input playback, fresh-scene restore and 100-transition integration regressions.

- Genre-agnostic weapon framework: `WeaponDefinition`, `WeaponComponent`,
  `WeaponController`, `WeaponPuppetBridge`, `WeaponCombatModule` and
  `WeaponDataComponent`.
- Quantity-based ammo stacks on `InventoryComponent`, used as the authoritative
  reserve for linked weapons, with save/load and transfer support.
- `LootDropComponent` for once-only death loot through `SKLootTable`, including
  carried-inventory drops and a persisted dropped flag.
- NPC line-of-sight/cover raycasts, `line_of_sight_blocked`, and suppression
  hold/decay in `WeaponCombatModule`.
- `WeaponComponent.try_restore_equipped()` and legacy reserve migration.
- Documentation overhaul: rewritten README and docs home, new
  [weapons guide](docs/user%20guide/weapons.md), expanded quick start, refreshed
  API-stability tiers and cross-links.

### Changed

- `reserve_ammo` is now an authoritative property when an inventory is linked,
  with a standalone fallback for creatures and tests.
- Weapon condition scaling flows through `HitPipeline` via an optional
  `damage_scale` argument.

### Fixed

- Entity-ready lifecycle hooks now run after all authored components are ready
  (poise, item interaction, spell targets and needs were previously never wired).
- Non-unique saved entities rehydrate under their saved RefIDs; entity removal is
  durable; `reset_data()` restores template state instead of re-running `_init()`.
- Default AI modules initialize correctly; NPC combat targets and schedules are
  maintained; perception visibility clears when a target leaves view.
- Item containment is transactional across inventories; interaction no longer
  emits false theft crimes; loot generation handles empty/null entries; `X-of`
  loot cannot spin forever.
- Hitboxes de-duplicate per entity across body regions; combatant resistances
  survive JSON saves; vitals emit `dies` once at zero health.
- Weapon auto-reload works for full-auto/burst; ballistics/energy damage is no
  longer ignored by the default NPC damage module.
- Status effects apply/remove and index tags correctly; message arguments are
  spread into entity handlers; effects objects collect siblings.
- Quest template parameters no longer mutate the registered template and survive
  save/restore.
- `ItemComponent.drop()` referenced a nonexistent `SKEntity.quaternion`.
- A one-round burst could fire twice.
- Re-linking a `WeaponController` left old reload connections active.
- Saving after an intentional unequip could restore the weapon on load.
- Legacy weapon-only reserve ammo was lost when the weapon was already equipped
  before restore.
- Optional component lookups no longer spam warnings on component-light entities.
- Navigation graphs release their RefCounted cycles; chunk updates are fenced by
  generation; flight audio releases cleanly.
- Player/FPS, spell, door, keypad, furniture, spawn-point, puppet and crafting
  edge cases found by the full-framework audit.
- Runtime-added `ScriptComponent`s populate their component map without a
  long-lived signal connection; quest implicit activation respects authored start
  nodes; crime resolution punishes the victim's covens.
- Navigation saved connections restore/reset cleanly; TerraBrush detection handles
  script classes; canceled threaded cell loads are drained.
- Locked interactive objects surface their configured hints; door destinations
  apply authored rotation; unique spawn points no longer duplicate entities.

### Verification

- 588 tests / 2,080 assertions across 32 scripts, exit code 0, zero leaked
  instances and zero retained resources across four consecutive runs.
- Example smoke: 0 failures. Flight: 355/355 checks with zero leaks.

## 1.0

- Added Phase 11 AssetLib-ready minimal example project under `example/`.
- Added standalone demo content: worlds, entities, coven, quest, and dialogue resources.
- Added quick-save (`F5`) and quick-load (`F9`) demo flow in the example startup script.
- Updated quick-start docs to include local example workflow.
- Updated roadmap/status to mark the minimal example project complete.

## beta 0.9

- Added plugin migration registry and architecture-hardening documentation.
- Ported behaviour tree framework and `SKBlackboard`.
- Added combat subsystem and UI framework foundations.
- Added chunk loading, external inspiration integrations, and broad audit/perf fixes.

## beta 0.8

- Added architecture hardening docs (multiplayer, thread safety, API stability).
- Added migration tooling documentation and test coverage.

## beta 0.7

- Added quest system, dialogue system, save-system enhancements, and mod loader.
- Added GOAP, crime-response, persistence, polish, and performance work from Camelot integration phases.
