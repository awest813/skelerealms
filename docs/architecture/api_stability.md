# API Stability

> Status: applies to plugin `1.0` and post-1.0 additions.
>
> This document classifies public Skelerealms surface area into stability
> tiers so consumers can tell at a glance what they can rely on between
> minor releases.

Skelerealms `1.0` has shipped, so the **Stable** tier is a semver commitment.
Post-1.0 surfaces that have not been promoted yet are listed under **Beta**.
Anything not explicitly listed is **Internal** and may change in any release.
If a class or method is missing from this page, treat it as unsupported.

---

## Tiers

| Tier | Meaning | SemVer behaviour |
|---|---|---|
| **Stable** | Public API. Method signatures, signal signatures, and resource schemas will not change without a major version bump. | MAJOR bump required for breaking change. |
| **Beta** | Public API but still settling. Breaking changes require a MINOR bump, a changelog entry and a deprecation notice. | MINOR bump plus deprecation notice. |
| **Internal** | Not intended for consumer code. May change in any release, no notice. | No guarantees, ever. |

If a method or class is not listed below, treat it as **Internal**.

---

## Stable

### Autoloads and their core entry points

- `GameInfo`
  - `pause_game(silent: bool = false)`, `unpause_game()`, `toggle_pause()`
  - `start_game()`
  - Signals: `pause`, `unpause`, `game_started`,
    `minute_incremented`, `hour_incremented`, `day_incremented`,
    `week_incremented`, `month_incremented`, `year_incremented`
  - Fields: `world`, `world_time`, `continuity_flags`, `paused`, `is_game_started`

- `SaveSystem`
  - `save(slot_name: String = "") -> bool` (1.2 adds the commit-success result;
    existing callers may continue ignoring it).
  - `load_most_recent()`, `load_game(path: String)`, `load_slot(slot_name: String) -> bool`
  - `list_saves() -> Array[String]`
  - `register_migration(from_version: int, migration: Callable)`
  - Signals: `save_complete`, `load_complete`
  - Constant: `SAVE_SCHEMA_VERSION`

- `CovenSystem`
  - `get_coven(coven: StringName) -> Coven`
  - `add_coven(c: Coven)`, `remove_coven(id: StringName)`
  - `change_opinion(of: StringName, what: StringName, amount: int)`
  - `get_opinion`, `set_opinion`, `change_mutual_opinion`, `get_disposition`,
    `are_hostile` (1.3)
  - `player_coven`, `get_reputation`, `change_reputation`,
    `get_reputation_disposition` (1.3)
  - `find_player`, `is_player`, `covens_of`, `get_rank`, `join`, `leave`,
    `get_members`, `coven_opinion_of`, `coven_disposition_of`,
    `entity_opinion_of`, `is_hostile_to` (1.3)
  - Signals: `opinion_changed`, `disposition_changed`, `membership_changed` (1.3)
  - Constants: `OPINION_MIN`, `OPINION_MAX`

- `CrimeMaster`
  - `add_crime(crime: Crime, witness: StringName)`
  - `punish_crimes(coven: StringName)`
  - `max_crime_severity(id, coven) -> int`
  - `bounty_for_coven(id, coven) -> int`
  - `total_bounty`, `covens_wanting`, `punish_crimes_of`, `pay_bounty`,
    static `bounty_for_severity` (1.7)
  - Signals: `crime_committed`, `crimes_against_covens_updated`

- `QuestSystem`
  - `register_quest(definition: QuestDefinition)`
  - `activate_quest(quest_id: StringName) -> bool`
  - `get_quest_status(quest_id) -> String`
  - `apply_event(event: QuestEvent)`
  - `report_kill`, `report_pickup`, `report_talk`, `report_custom`
  - `validate_quest(quest_id) -> QuestGraphEngine.QuestValidationReport`
  - Signals: `quest_activated`, `quest_completed`, `quest_updated`

- `DialogueSystem`
  - `register_dialogue(definition: DialogueDefinition)`
  - `start_dialogue(dialogue_id, context = null) -> DialogueNodeView`
  - `choose(choice_id) -> DialogueAdvanceResult`
  - `end_dialogue()`, `is_in_dialogue() -> bool`, `has_dialogue(id) -> bool`
  - Signals: `dialogue_started`, `dialogue_ended`, `choice_made`

- `SKEntityManager` (via `SKEntityManager.instance`)
  - `get_entity(id: StringName) -> SKEntity`
  - `add_entity(scene: PackedScene) -> SKEntity`
  - `remove_entity(rid: StringName)`

### Core classes

- `SKEntity` — `get_component`, `has_component`, `add_component`,
  `save`, `load_data`, `reset_data`, `broadcast_message`, `printe`
- `SKEntityComponent` — `dirty`, `save()`, `load_data()`, `reset_data()`,
  `_entity_ready()`, `on_generate()`, `gather_debug_info()`
- `Coven` resource schema — `coven_id`, `coven_name`, `member_opinion`,
  `other_coven_opinions`, `ranks`, `track_crime`, disposition thresholds
  (`hostile_below`, `friendly_at`, `allied_at`); helpers `min_rank`,
  `max_rank`, `step_rank`
- `CovensComponent` — `add_to_coven`, `remove_from_coven` (returns bool),
  `is_in_coven`, `get_coven_rank`, `set_rank`, `promote`, `demote`;
  signals `joined_coven`, `left_coven`, `rank_changed`

### Combat

- `HitPipeline` — `resolve_hit`, `resolve_hitscan` (including the optional
  `damage_scale` and `collision_mask` arguments), `cast_shot_ray`,
  `is_shot_pass_through`, and the `HitResult` enum.

### Save schema

- Top-level keys: `schema_version`, `game_info`, `entity_data`,
  `other_data`, `checksum`; schema 3 adds `removed_entities` (array of RefID strings).
- Per-entity format: `{ "entity_data": {...}, "components": {...} }`
- `SAVE_SCHEMA_VERSION` and the migration callback contract

### Project-setting keys

All keys under `skelerealms/*` listed in `ROADMAP.md` are Stable.
Renaming or removing one requires a migration (see
`docs/architecture/migration_tooling.md`).

### Group names

- `savegame_entity`, `savegame_gameinfo`, `savegame_other` — all
  stable; the save system iterates these and is unlikely to change them.
- `audio_listener` — stable; consumed by `AudioEmitter`.

---

## Beta

- Optional space APIs (1.6): `ShipModuleDefinition` fields and `validate()`;
  `StarshipLoadout` catalog/fitted state, `valid_configuration`, `apply`, `derive`;
  `StarshipComponent` pools, `step`, `refit`, `reconcile_ownership`, firing/energy
  methods, damage signals and save/load; `StarshipMissile` target reference and
  turn rate. Example routes, fitting transactions, AI and contract UI are Internal.

APIs that work but may still change before being promoted to Stable. Use them, but
pin the plugin version you developed against.

- **Fantasy runtime (1.1.0)**
  - `StatusEffect` lifecycle plus `persistent`, `save_state`, `load_state`,
    `on_restore_effect`, `on_discard_effect`; `TimedStatusEffect` duration,
    remaining time and `on_effect_tick`.
  - `EffectsComponent` / `StatusEffectHost` save/load contracts.
  - `StatusEffect.on_reapply`, `TimedStatusEffect.reapply_mode`/`max_duration`,
    host signals `effect_added`/`effect_reapplied`/`effect_removed` and tag
    helpers (1.7).
  - `CombatAction.validate`, `CombatStateMachine.initialize`, `execute_action`,
    `can_act`, `die`, `synchronize_after_load`, stagger and combo entry points.
  - `CombatProjectile` configuration, `launch`, `impacted`, `expired`; projectiles
    remain transient game-owned nodes.
  - `HitPipeline.resolve_collision` (the older hit/hitscan methods remain Stable).
  - `CellStreamer.start` (returns success), explicit/automatic origin updates,
    `get_diagnostics`, `retry_failed_cells`, `stop`, `stop_and_wait`.

- **Weapon framework (post-1.0)**
  - `WeaponDefinition` exported data fields (`id`, `weapon_class`,
    `attack_action`, ammo, fire mode, handling, condition, presentation ids, meta).
  - `WeaponComponent` public state and methods: `equipped`, `magazine_ammo`,
    `equipped_item_ref` (empty for data-only/natural weapons),
    `chambered`, `reserve_ammo`, `condition`, `equip_weapon`, `equip_from_item`,
    `unequip`, `try_fire`, `can_fire`, `start_reload`, `get_reserve_ammo`,
    `add_ammo`, `repair`, `save`, `load_data`, `try_restore_equipped`.
  - `WeaponController` — `setup`, trigger/aim methods, `compute_spread`,
    `resolve_shot`, `reset_transient`, and its signals.
  - `WeaponDataComponent.runtime_state`, persisted by the owning ItemComponent;
    per-item magazine/chamber/condition and definition ID, without owner reserve.
  - `WeaponComponent.FireResult.UNAVAILABLE` and `state_restored` (1.2 additions).
  - `WeaponPuppetBridge` — `setup`, muzzle/exclusion helpers, `resolve_shot`, and
    presentation signals.
  - `WeaponCombatModule` — decision exports, `add_suppression`,
    `line_of_sight_blocked` and `request_shot`.
  - `InventoryComponent` ammo API: `ammo`, `add_ammo`, `remove_ammo`, `count_ammo`,
    `has_ammo`, `transfer_ammo_to`, `ammo_changed`.
  - `LootDropComponent` — `loot_dropped`, `drop_loot`, `was_dropped`, and its saved
    dropped flag.
- **Loot and crafting**
  - `LootDropComponent.mode`, `take_all_on_interact`, `search_verb`,
    `is_lootable`, `is_empty`, `get_loot`, `take_item`, `take_all`,
    `loot_requested`, `looted`, `emptied`.
  - `SKLootTable.rng`, `validate`, `roll*` helpers; `SKLTStack`, `SKLTAmmo`;
    result `stacks`/`ammo`; `InventoryComponent.add_loot`.
  - `ChestComponent.restock`, `restocked`, `is_due_for_restock`,
    `looted_at_minute`.
  - `SKRecipe` `output_as_stack`, `required_tools`, `required_perk`,
    `money_cost`, `currency`, `skill_xp`, `xp_skill`, `max_craftable`;
    `SKCraftingStation.check_recipe`, `max_craftable`, `craft_many`.
- **Inventory**
  - `InventoryComponent` stacks (`add_stack`, `remove_stack`, `count_stack`,
    `transfer_stack_to`, `stack_changed`), weight (`max_weight`,
    `refuse_when_full`, `ammo_weight`, `stack_weight`, `get_total_weight`,
    `get_max_weight`, `is_overencumbered`, `can_carry_weight`,
    `encumbrance_changed`), `merge_currencies`, `is_quest_item`,
    `get_items_sorted`, `get_items_in_category`,
    `get_spendable_items_of_form`; `transfer_item_to(..., force)`;
    `remove_from_inventory` returns bool.
  - `ItemComponent.weight`, `category`, `move_to_inventory` returns bool,
    `drop(force)`; `EquipmentComponent.is_equipped`, `get_slot_of`,
    `get_item_in_slot`, `get_equipped_items`.
- **Stamina, ammo and camera**
  - `VitalsComponent` `moxie_regen_delay`, `will_regen_delay`,
    `exhaustion_recovery`, `is_winded`, `spend_moxie`, `tick_regen`.
  - `FPSPlayerPuppet` camera exports, `weapon_controller`, `add_look`,
    `set_look`, `get_look_pitch`, `add_trauma`, `can_sprint`; `SKCameraFeel`.
  - `WeaponDefinition.ammo_per_shot`, `reload_per_round`,
    `ads_fov_multiplier`; `WeaponComponent.unload`, `ammo_changed`,
    `round_loaded`; `InventoryComponent.ammo_capacity`, `ammo_space`.
- **Progression (perks/skills/feats)**
  - `Perk` fields (`kind`, `cost`, `max_rank`, `level_per_rank`,
    `required_attributes`, `excludes`, `tree`) and `PerkEffect` types
    (`stat_add`, `stat_mult`, `skill_bonus`, `ability`).
  - `PerkSystem` `grant_free`, `revoke`, `respec`, `dependents`, `get_rank`,
    `get_perks`, `get_stat`, `multiplier`, `damage_multiplier`,
    `modify_damage`, ability methods and the `perk_revoked` / `ability_used`
    signals. Framework stat names may still grow.
  - `PerkComponent` ranks, payments, feat points and cooldowns;
    `SkillsComponent.get_skill`, `get_effective_skill`, `skill_cap`,
    `character_xp_per_skill_level`.
- `ModManifest` / `ModLoader`
  - `ModLoader.load_mod(manifest)`
  - `ModManifest` fields (`covens`, `quests`, `dialogues`,
    `coven_opinion_overrides`)
- `NPCComponent` public surface (`kill()`, `is_dead`,
  `crime_confrontation`, `door_interacted`, `investigate_started`,
  `investigate_ended`)
- Barter system (`BarterSystem`, haggle API, signals)
- Granular navigation: `NavMaster`, `NavWorld`, `NavNode` — core
  behaviour is stable but the `RefCounted` refactor may still shift.
- Runtime debug overlays (`AIStateOverlay`, `NavDebugDraw`,
  `PerceptionDebugDraw`, `QuestStateInspector`) — input keys and
  exported flags may still change.

---

## Internal

Treat everything below as implementation detail. Don't call it, don't
subclass it, don't rely on its signal signatures.

- `scripts/fsm/*`
- `scripts/ai/Modules/default_*` — the default AI modules are intentionally
  replaceable; use them as reference but fork before shipping.
- `scripts/network/*` — granular navigation authoring layer
- `QuestGraphEngine._node_maps`, `_successor_maps`, and any other
  underscore-prefixed field
- `SaveSystem._serialize` / `_deserialize` / `_compute_checksum` /
  `_apply_migrations` / `_get_most_recent_savegame` — override point for
  custom formats exists, but the exact shape of the internal pipeline may
  change.
- `DialogueEngine.DialogueSessionSnapshot.serialize/deserialize` — kept
  internal until the dialogue schema settles.
- All `@tool` editor helpers under `tools/`

---

## Deprecation policy

This policy applies from `1.0` onward:

1. A breaking change on a **Stable** surface requires a major bump and
   a migration note in `docs/user guide/migrating.md`.
2. A breaking change on a **Beta** surface requires a minor bump, a
   `@deprecated` annotation one minor ahead, and a migration note.
3. **Internal** surfaces may change in any release; do not file bugs
   about them breaking.

Pre-1.0 releases could break anything and are documented as historical notes.
