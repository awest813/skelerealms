# Roadmap

This is the combined roadmap and framework-status document for Skelerealms.
`FRAMEWORK_STATUS.md` is kept only as a compatibility alias.

## Current snapshot

- **Plugin version:** `1.6.0`
- **Development status:** active
- **Stability:** API and save-schema tiers are defined in
  [`docs/architecture/api_stability.md`](docs/architecture/api_stability.md);
  Stable surfaces are semver commitments.
- **Post-1.0 work:** Phase 12 complete - stability/correctness repairs, the
  genre-agnostic weapon framework, teardown cleanup, a documentation overhaul and
  full-framework mechanic hardening.
- **Target release profile:** Windows, Godot 4.7.2, GUT 9.6.1. The release gate
  runs import, repeated full suites, diagnostic checks and the original smoke
  test; see [production readiness](docs/architecture/production_readiness.md).
- **Verification:** 806 framework tests / 5,290 assertions, including the
  fantasy/post-apocalyptic/modern/zombie/sci-fi/spaceflight slices, navigation seams, timed effects and
  commerce integrity.
  Historical flight verification remains 355/355 checks on 4.4.1.
- **Current focus:** production fantasy/post-apocalyptic/modern/zombie/sci-fi/spaceflight integration,
  item-backed loadouts, civilian escort, survival persistence and versioned
  release verification.

## Framework status

### Autoloads

| Singleton Name       | Script Path                                            | Purpose                                               |
|----------------------|--------------------------------------------------------|-------------------------------------------------------|
| `SkeleRealmsGlobal`  | `scripts/sk_global.gd`                                 | Core utilities, entity tree helpers, status-effect registry, SKConfig holder |
| `CovenSystem`        | `scripts/covens/coven_system.gd`                       | Loads and tracks all factions (Covens); manages inter-faction opinions |
| `GameInfo`           | `scripts/system/game_info.gd`                          | World-time clock, current world, continuity flags, pause state |
| `SaveSystem`         | `scripts/system/save_system.gd`                        | Serialize/deserialize game state to `user://saves/`   |
| `CrimeMaster`        | `scripts/crime/crime_master.gd`                        | Tracks crimes committed against Covens; bounty calculation |
| `DeviceNetwork`      | `scripts/misc/device_network.gd`                       | Broadcasts puzzle/device state changes (signals only) |
| `QuestSystem`        | `scripts/quests/quest_system.gd`                       | Quest graph runtime, aliases, stages, journal, save integration |
| `RadiantSystem`      | `scripts/radiant/radiant_system.gd`                    | Story Manager: event-driven instanced radiant quests, cooldowns |
| `DialogueSystem`     | `scripts/dialogue/dialogue_system.gd`                  | Dialogue sessions, conditions, effects, save integration |
| `BarkSystem`         | `scripts/dialogue/bark_system.gd`                      | One-liner barks for game events, cooldown-gated picking |
| `CompanionSystem`    | `scripts/companions/companion_system.gd`               | Companion roster, follow orders, affinity + milestones |
| `PerkSystem`         | `scripts/progression/perk_system.gd`                   | Perk registry, grant rules, live effect queries |
| `SpawnTrackerManager`| `scripts/system/spawn_tracker_manager.gd`              | Persists spawn point state across save/load cycles    |
| `ModLoader`          | `scripts/mods/mod_loader.gd`                           | Discovers and applies mod manifests at game-start     |
| `SKUIManager`        | `scripts/ui/ui_manager.gd`                             | UI layer stack, menu management, input mode routing   |

> `PluginMigrationRegistry` (`scripts/system/plugin_migration_registry.gd`) is **not** an autoload. It is a `RefCounted` helper instantiated once from `skelerealms.gd:_enter_tree()` to run project-level version migrations.

### Project settings

| Key                                         | Default   | Description                                                  |
|---------------------------------------------|-----------|--------------------------------------------------------------|
| `skelerealms/actor_fade_distance`           | `100.0`   | Distance (meters) at which entities enter/leave the scene    |
| `skelerealms/entity_cleanup_timer`          | `300.0`   | Seconds before a stale, off-screen entity is freed after a save |
| `skelerealms/granular_navigation_sim_distance` | `1000.0` | Distance at which off-screen NPC simulation stops entirely  |
| `skelerealms/seconds_per_minute`            | `2.0`     | Real seconds per in-game minute |
| `skelerealms/minutes_per_hour`               | `31.0`    | In-game minutes per hour        |
| `skelerealms/hours_per_day`                 | `15.0`    | In-game hours per day           |
| `skelerealms/days_per_week`                 | `8`       | Days per week                   |
| `skelerealms/weeks_in_month`                | `4`       | Weeks per month                 |
| `skelerealms/months_in_year`                | `8`       | Months per year                 |
| `skelerealms/worlds_path`                   | `res://worlds`        | Directory scanned for world scenes (`.tscn`)                |
| `skelerealms/entities_path`                 | `res://entities`      | Directory scanned for entity scenes (`.tscn`)               |
| `skelerealms/covens_path`                   | `res://covens`        | Directory scanned for Coven resources (`.tres`/`.res`)      |
| `skelerealms/doors_path`                    | `res://doors`         | Directory for door data (referenced in settings; usage TBD) |
| `skelerealms/networks_path`                 | `res://networks`      | Directory scanned for granular-navigation Network resources |
| `skelerealms/config_path`                  | `res://sk_config.res` | Path to the project's `SKConfig` resource                   |
| `skelerealms/mods_path`                     | `res://mods`  | Directory scanned for `ModManifest` resources (`.tres`/`.res`)     |
| `skelerealms/savegame_indents`              | `true`  | Whether JSON save files are pretty-printed with indentation   |
| `skelerealms/entity_archetypes`             | (array) | Default NPC and item template scene paths shown in the editor |

### Required folders

| Path                | When Read              | Notes                                                  |
|---------------------|------------------------|--------------------------------------------------------|
| `res://worlds`      | `WorldLoader._ready`   | Must contain at least one `.tscn` world scene          |
| `res://entities`    | `SKEntityManager._ready` | All entity `.tscn` files discovered recursively      |
| `res://covens`      | `CovenSystem` on game-start | Coven `.tres`/`.res` resources                    |
| `res://networks`    | `NavMaster.load_all_networks` on game-start | Granular-navigation Network `.tres` resources |
| `res://doors`       | Referenced in settings | Scanning not yet implemented in code (see TODOs)       |
| `user://saves/`     | `SaveSystem` on first save | Created automatically by `DirAccess.make_dir_recursive_absolute` |

### Hard-coded assumptions

| Location | Assumption | Impact |
|---|---|---|
| `scripts/constants.gd` | Default currency key is `&"snails"` (`SKConstants.DE_FACTO_CURRENCY`) | Any code that reads this const uses the literal string `snails` |
| `scripts/crime/crime_master.gd` | Bounty amounts: `{0:0, 1:500, 2:10000, 5:100000}` | Crime severity → gold mapping is fixed |
| `scripts/system/game_info.gd` | World-time timer fires every real second (`$Timer.start(1)`) | Timer granularity is 1 s regardless of `seconds_per_minute` |
| `scripts/system/game_info.gd` | `Input.MOUSE_MODE_CAPTURED` on `_ready` | Overrides mouse mode unconditionally at startup |
| `scripts/entities/entity.gd` | Component lookup uses child node name == class name string | Entity component naming is a strict contract |
| `scripts/components/player_component.gd` | Hardcoded sibling paths `$"../TeleportComponent"` and `$"../DamageableComponent"` | Player entity must include both components as siblings |
| `scripts/components/npc_component.gd` | Off-screen walk speed `_walk_speed = 1` (m/s) | All NPCs move at the same speed when not in scene |
| `scripts/components/npc_component.gd` | Path follow end distance `_path_follow_end_distance = 1` (m) | Snap-to-point threshold is fixed |
| `scripts/components/npc_component.gd` | `visibility_threshold = 0.3` | NPC ignores targets below this light/visibility level |
| `scripts/ai/perception_eyes.gd` | Perception tick interval `perception_interval = 0.25` s | Fixed perception rate for all NPC eyes |
| `scripts/skelerealms.gd` | Editor ray length `RAY_LENGTH = 500`, snap distance `SNAP_DISTANCE = 0.1` | Editor network-point placement constants |
| `scripts/system/save_system.gd` | Named save slots now supported via `save(slot_name)` and `load_slot(slot_name)` | Save path is no longer hard-coded |
| `scripts/entities/entity_manager.gd` | Entity ref-ID == scene filename (without extension) | File naming is a strict contract for entity identity |

### Known incomplete systems

- Game-scale outdoor integration, rendered performance budgets and the remaining
  engine phases below.

### Engine phases after 1.6

| Phase | Current scope | Completion evidence |
| --- | --- | --- |
| Outdoor streaming and persistence | Burnside exercises terrain, foliage LOD, collision, navigation, entity death, consumed loot and quest saves. The 192-cell option adds a diagonal traversal stress case. | Run an authored exterior with imported terrain and physical vehicles. Verify unloaded state, navigation reconnection and save recovery from a fresh process. |
| Performance budgets | The district verifier reports frame interval percentiles, draw calls, memory and mounted or cached cells. | Agree on target hardware and frame-time budgets. Profile authored terrain, NPC crowds and repeatable streaming spikes against those budgets. |
| Ground combat and NPC coordination | Framework weapons and individual ranged decisions are present. Cover selection checks occlusion, a clear firing position and reachable streamed navigation. | Use the cover selector in a full squad encounter with repositioning, reload and recovery from an unloaded route. |
| Reusable space systems | Ship state and fittings are reusable. Starlane Frontier owns flight, travel and hangar policy. | Build a second scenario from authored hull, sector, route and service resources. Verify failed travel rollback and save compatibility. |
| Player UI and input | HUD, pause and example screen contracts exist. | Exercise remapping, controller focus, UI scaling and shared settings and save screens across ground and flight scenes. |
| Content validation | Quest and dialogue editors supply local validation. | Run editor and CI checks across world, quest, spawn and localization references. |
| Exploration and environment | Burnside saves cell discovery and a per-world waypoint with direction and distance. Time hooks supply an environment integration point. | Add navigation-based route guidance and verify restored weather effects. |
| Shipping and save upgrades | Windows addon and example pack have release checks. | Launch standalone builds and verify older saves and settings on each chosen target. |

## Roadmap overview

The framework is past the "missing core systems" phase. The remaining work is mostly packaging and polish before 1.0.

### Recently completed foundation work

- Quest system with graph validation, template variables, and save integration
- Dialogue system with branching choices, effects, session state, and save integration
- Save-system overhaul with named slots, schema versioning, migration hooks, and integrity checks
- Faction disposition thresholds and coven-aware theft detection
- AI investigation behavior, guard challenge, and expanded crime response
- GOAP planning fixes, objective tracking fixes, and performance caching
- Spawn tracker persistence and world-loader abort handling
- NPC door interaction across world boundaries
- Generalized vitals, perception coverage, player damage handling, and barter haggling
- Furniture animation hooks, multi-user sub-points, and network edge costs
- Audio emitter refactor to non-physics distance checks
- Performance profiling and hot-path optimization for large worlds
- Debug, audit, and polish passes across Phases 0-9
- Runtime debugging overlays, editor inspectors, and save-file tooling
- Behaviour tree system, `SKBlackboard`, and external inspiration integration
- Combat subsystem and UI framework
- Chunk loading system with async loading, LRU caching, and multi-origin support
- Godot 4.4 modernization, typed dictionaries, and safer file I/O

### Current priorities

- 1.0 release stabilization and maintenance

### Next steps toward 1.0

- Keep API and save-schema changes documented in the architecture docs
- Preserve the current stability assumptions now that 1.0 is reached
- Focus upcoming work on additive, backwards-compatible improvements


---

## Camelot Integration History

The phases below document the work ported from [Camelot](https://github.com/awest813/Camelot) into SkeleRealms.

Camelot is a TypeScript/Babylon.js browser RPG framework. Its headless framework layer
(`src/framework/`) contains engine-agnostic systems for quests, dialogue, factions,
saves, and mods — all well-tested. The algorithms and architectural patterns translate
directly to GDScript even though the runtime is different.
---

## Phase 1 — New Systems (HIGH value, fills the biggest stated gaps) ✅

### ~~1A  Quest System~~ ✅
**Source:** `src/framework/quests/quest-graph-engine.ts`

~~SkeleRealms explicitly lists "Quests" as missing in its README.~~ Camelot's
`QuestGraphEngine` provides:

- Directed-acyclic-graph quest structure with prerequisites and `next_node_ids`.
- `activate_quest` / `apply_event` / `get_snapshot` / `restore_snapshot` API.
- Built-in `validate_graph()` — BFS reachability, dead-end detection, cycle detection.
- Kill / Fetch / Talk / Custom trigger types with progress counters and XP rewards.

**Implementation:**
- `QuestNodeDefinition`, `QuestDefinition`, `QuestEvent` resource classes created.
- `QuestGraphEngine` — core engine with `register_quest`, `activate_quest`, `apply_event`, `validate_graph`, snapshot/restore.
- `QuestSystem` — autoload singleton that loads quest definitions and wires save integration.

| File | Purpose |
|---|---|
| `scripts/quests/quest_node_definition.gd` | Resource class for quest node definitions |
| `scripts/quests/quest_definition.gd` | Resource class for quest definitions |
| `scripts/quests/quest_event.gd` | Resource class for quest events |
| `scripts/quests/quest_graph_engine.gd` | Core engine — `register_quest`, `activate_quest`, `apply_event`, `validate_graph`, snapshot/restore |
| `scripts/quests/quest_system.gd` | Autoload singleton — loads quest definitions, wires save integration |

### ~~1B  Dialogue System~~ ✅
**Source:** `src/framework/dialogue/dialogue-engine.ts`

~~Also explicitly missing from SkeleRealms.~~ Camelot's `DialogueEngine` provides:

- Branching dialogue trees with typed conditions (reputation, flags, items, skills)
  and effects (set flag, adjust reputation, give/consume items, activate quest).
- Session-based API so dialogue data stays decoupled from runtime state.
- Snapshot/restore for save integration.

**Implementation:**
- `DialogueNode`, `DialogueChoice`, `DialogueDefinition`, `DialogueChoiceCondition`,
  `DialogueChoiceEffect`, `DialogueContext`, `DialogueSession` resource/utility classes created.
- `DialogueEngine` — core engine with `register_dialogue`, `create_session`, session `choose()` / snapshot.
- `DialogueSystem` — autoload singleton that loads definitions and coordinates with other systems.

| File | Purpose |
|---|---|
| `scripts/dialogue/dialogue_node.gd` | Resource class for dialogue nodes |
| `scripts/dialogue/dialogue_choice.gd` | Resource class for dialogue choices |
| `scripts/dialogue/dialogue_choice_condition.gd` | Typed conditions for dialogue choices |
| `scripts/dialogue/dialogue_choice_effect.gd` | Effects triggered by dialogue choices |
| `scripts/dialogue/dialogue_context.gd` | Context data for dialogue evaluation |
| `scripts/dialogue/dialogue_definition.gd` | Resource class for full dialogue trees |
| `scripts/dialogue/dialogue_session.gd` | Runtime session for active dialogue |
| `scripts/dialogue/dialogue_engine.gd` | Core engine — `register_dialogue`, `create_session`, session `choose()` / snapshot |
| `scripts/dialogue/dialogue_system.gd` | Autoload singleton — loads definitions, coordinates with other systems |

---

## Phase 2 — Bug Fixes & Enhancements (MEDIUM-HIGH value) ✅

### ~~2A  GOAP BFS Fix~~ ✅
**Source:** Camelot's `validateGraph()` BFS pattern

~~SkeleRealms' `_build_graph` in `goap_component.gd` is documented as broken
depth-first in the old roadmap/status split.~~ Rewritten to BFS (explicit queue,
visited set) so action plans are cost-optimal.

### ~~2B  Save System Enhancements~~ ✅
**Source:** `src/framework/save/save-engine.ts`, `save-migration-registry.ts`

All three enhancements implemented:
- **Named save slots** — `save(slot_name)` and `load_slot(slot_name)` API; file
  becomes `user://saves/<slot_name>.dat` (falls back to datetime).
- **Schema versioning** — `SAVE_SCHEMA_VERSION = 2` embedded in every save;
  registered migrations run in order on load via `register_migration()`.
- **FNV-1a checksum** — detects corruption before attempting to parse.

Also added: `load_complete` signal, safe dictionary access throughout
deserialization, inventory/equipment/covens persistence.

### ~~2C  Faction Disposition Thresholds~~ ✅
**Source:** `src/framework/factions/faction-engine.ts`

Added per-coven configurable `hostile_below`, `friendly_at`, `allied_at` threshold
exports and a `get_disposition()` helper returning `HOSTILE / NEUTRAL / FRIENDLY / ALLIED`
(via `Coven.Disposition` enum). Also fixed the coven NPC-opinion lookup from the
old roadmap/status split.

---

## Phase 3 — Feature Ideas (MEDIUM value, future work)

### 3A  AI Investigate State
**Source:** Camelot AI description

~~Complete the investigate stub in `default_threat_response.gd`:
on losing sight → record `last_known_position` → navigate there → if nothing
found, return to patrol.~~ ✅

**Implementation:**
- When `UNAWARE` state fires and target is below attack threshold, NPC records last
  known position in GOAP memory and adds `{"area_investigated": true}` objective.
- When `AWARE_VISIBLE` fires during investigation, the investigation is cancelled
  (target found).
- When `WARY` fires (awareness fully decayed), the investigation ends and NPC
  returns to patrol.
- Added `investigate_started` and `investigate_ended` signals to `NPCComponent`.
- Also implemented friendly-fire response based on `friendly_fire_behavior` export.

### 3B  Guard Challenge / Crime Response
**Source:** Camelot's Guard Challenge Modal

~~Complete `default_crime_report.gd` with four response branches:
pay fine, serve jail time, resist arrest, attempt persuasion.~~ ✅

**Implementation:**
- `DefaultCrimeReportModule` now checks coven membership to determine whether to
  report crimes (own covens vs. other covens via `report_crimes_against_other_covens`).
- On witnessing a crime above `confront_severity_threshold`, the NPC stores
  confrontation data in GOAP memory and adds `{"crime_confronted": true}` objective.
- Four resolution methods: `resolve_pay_fine()`, `resolve_serve_time()`,
  `resolve_resist_arrest()`, `resolve_persuasion()`.
- `crime_confrontation` signal added to `NPCComponent` for UI/dialogue integration.
- Added `can_see_entity()` helper to `NPCComponent`.

### ~~3C  Mod-Friendly Data Architecture~~ ✅
**Source:** `src/framework/mods/content-merge.ts`

~~Design coven resources, quest definitions, and entity templates with a
manifest-driven override system for mod support.~~ ✅

**Implementation:**
- `ModManifest` resource — declares covens, quests, dialogues, and
  `CovenOpinionOverride` entries a mod contributes.
- `CovenOpinionOverride` resource — declares an opinion delta from one coven
  toward another, applied via `CovenSystem.change_opinion()`.
- `ModLoader` autoload — scans `skelerealms/mods_path` (default `res://mods`)
  at game-start, loads every `.tres`/`.res` that is a `ModManifest`, and
  registers all declared content. Also exposes `load_mod(manifest)` for
  programmatic loading.
- `skelerealms/mods_path` project setting added to control the scan directory.

| File | Purpose |
|---|---|
| `scripts/mods/mod_manifest.gd` | Resource class — declares mod content |
| `scripts/mods/coven_opinion_override.gd` | Resource class — opinion delta entry |
| `scripts/mods/mod_loader.gd` | Autoload singleton — discovers and applies manifests |

---

## Phase 5 — World & Persistence (0.8 roadmap items) ✅

### ~~5A  Spawn Tracker Persistence~~ ✅
Serialized `NPCSpawnPoint.spawn_tracker` into the save file via a new
`SpawnTrackerManager` autoload that registers with the `savegame_other`
group. One-shot spawner state now survives game restarts.

**Implementation:**
- Created `SpawnTrackerManager` (`scripts/system/spawn_tracker_manager.gd`) —
  singleton that implements `save()`, `load_data()`, `reset_data()`.
- Integer dictionary keys are converted to strings for JSON compatibility.
- Registered as autoload in the plugin (`skelerealms.gd`).
- Removed the `# TODO: Save this` comment from `spawn_point.gd`.

| File | Purpose |
|---|---|
| `scripts/system/spawn_tracker_manager.gd` | Autoload singleton — persists `NPCSpawnPoint.spawn_tracker` via `savegame_other` group |

### ~~5B  World Loader Abort Handling~~ ✅
Replaced the silent `_abort()` stub with proper error handling.

**Implementation:**
- Added `world_loading_failed(error_message)` signal for UI integration.
- On failure, attempts to reload the previous world (`_previous_world_id`)
  using a synchronous `ResourceLoader.load()` fallback.
- If recovery also fails, pauses the game via `GameInfo.pause_game(true)` to
  prevent undefined state.
- Descriptive error messages propagated through `push_error()` and the signal.

### ~~5C  NPC Door Interaction~~ ✅
NPCs now interact with doors when their path crosses a world boundary.

**Implementation:**
- Added `_interact_with_nearest_door(near_position)` to `NPCComponent` —
  searches for the nearest `Door` node in the scene (via `doors` group or
  recursive tree walk) and calls `door.interact(entity_name)`.
- The `Door.on_interact` handler uses the entity's `TeleportComponent` to
  teleport the NPC to the destination world and position.
- Added `door_interacted(door)` signal to `NPCComponent` for animation/sound
  hooks.
- Removed the `# TODO: Interact with door?` comment.

---

## Phase 4 — Framework Fixes & Generalization (0.7 roadmap items) ✅

### ~~4A  GOAP Objective Assignment Fix~~ ✅
Moved `_current_objective` assignment before `_pop_action()` so the planner
correctly tracks which objective is active from the moment the plan starts.

### ~~4B  Granular Navigation Connection Persistence~~ ✅
Implemented `_load()` for deferred portal connections, added `save()`/`load_data()`
for connection persistence via the `savegame_other` group, fixed `portal_edges`
append bug, and added a node lookup table.

### ~~4C  Generalized VitalsComponent~~ ✅
Decoupled from player-only use. Added `is_player` and `dishonored_mode` exports
to gate player-specific mechanics. Recharge rates (`moxie_recharge_rate`,
`will_recharge_rate`) are now configurable via `@export`.

### ~~4D  Complete Perception FOV~~ ✅
Added vertical FOV check using pitch angle comparison against `fov_v` export.
Implemented AABB coverage percentage via 7-point raycast sampling (center + 6 face
centers). Horizontal check now uses proper `cos(deg_to_rad())` threshold.
Visibility = `light_level × coverage`.

### ~~4E  Fix Item Drop Direction~~ ✅
Replaced incorrect `get_euler().normalized()` with proper `-Basis(quaternion).z`
forward vector. Removed stale debug prints.

### ~~4F  Fix Barter `shop_will_accept_item`~~ ✅
Fixed type hint from `Resource` to `ShopComponent`. Replaced non-existent
`ic.data.tags` with `ItemDataComponent` children lookup via `get_type()`. Added
null safety for entity and component access.

---

## Phase 6 — Polish & Depth (0.6 roadmap items) ✅

### ~~6A  Barter Haggling~~ ✅
Added negotiation mechanics to the barter system.

**Implementation:**
- `haggle(skill_factor)` method with skill-factor-based success calculation using
  `ShopComponent.haggle_tolerance` (vendor willingness to negotiate).
- Configurable `max_haggle_attempts` export (default 3 rounds per session).
- Discount accumulates per successful haggle, capped at `1.0 - tolerance`.
- `haggle_succeeded(new_modifier)` and `haggle_failed` signals for UI integration.
- Haggle modifier automatically applied to buying prices in `accept_barter()`.

### ~~6B  Item Worth & Ownership~~ ✅
Completed theft logic, ownership checks, and item-drop-size compensation.

**Implementation:**
- Added `worth: int` export for monetary value (used by barter and theft severity).
- Added `item_radius: float` export for drop-position wall offset.
- `_is_theft_for(entity_ref)` checks coven disposition — items owned by entities
  sharing friendly/allied covens with the taker are not considered theft.
- Drop position now offsets by `item_radius` along hit normal when near walls.
- `stolen` and `worth` persisted across save/load.
- Fixed `transaction.gd` to use `ItemComponent.worth` directly (removed broken `.data.worth`).

### ~~6C  Furniture Animation & Multi-Use~~ ✅
Support richer NPC use points and multiple simultaneous users.

**Implementation:**
- `max_users: int` export (default 1) for concurrent occupancy.
- Child `IdlePoint` nodes act as sub-points for additional occupants.
- `play_animation(entity_name, anim)` signal emitted on occupy for animation hooks.
- `stop_animation(entity_name)` signal emitted on unoccupy.
- `occupy(who) -> bool` returns false when full; `unoccupy_entity(who)` frees a
  specific slot; `has_room() -> bool` checks availability.

### ~~6D  Player Damage Generalization~~ ✅
Extended the player damage pipeline beyond blunt-only handling.

**Implementation:**
- `on_damage()` now iterates all entries in `DamageInfo.damage_effects`.
- Per-type `damage_modifiers: Dictionary` export (StringName → float multiplier).
- Attribute damage types (`&"moxie"`, `&"will"`) handled separately via
  `change_moxie()`/`change_will()`.
- Spell effects applied via `SpellTargetComponent.add_effect()`.

### ~~6E  Network Edge Costs~~ ✅
Wired up cost computation in network graph operations.

**Implementation:**
- `dissolve_point()` sums costs from the two dissolved edges when reconnecting.
- `merge_points()` computes distance-based costs from the new merged node.
- `subdivide_edge()` splits the original edge cost in half for each new edge.

### ~~6F  Granular Navigation Memory Optimization~~ ✅
Reduced memory overhead in the navigation runtime.

**Implementation:**
- Converted `NavNode` from `Node3D` to `RefCounted` — eliminates Godot scene tree
  overhead (transforms, signals, groups, visibility) per navigation point.
- Converted `NavWorld` from `Node` to `RefCounted` — no longer part of scene tree.
- Added explicit `parent_node`, `position`, and `node_name` fields to `NavNode`
  (replacing inherited Node3D properties).
- `NavMaster` now manages worlds via Dictionary instead of child nodes.

### ~~6G  Audio Emitter Refactor~~ ✅
Replaced physics-based sound propagation with a direct approach.

**Implementation:**
- Removed `PhysicsShapeQueryParameters3D` / `SphereShape3D` sphere query.
- Iterates `audio_listener` group members directly via `get_tree().get_nodes_in_group()`.
- Distance check uses `global_position.distance_squared_to()` against range².
- No physics bodies required for audio event detection.

---

## Phase 7 — Quality, Audit & Performance ✅

### ~~7A  User-Guide Documentation~~ ✅
Added user-guide markdown files for every new Camelot-ported system.

**Implementation:**
- `docs/user guide/quests.md` — QuestGraphEngine setup, registration, events, save integration.
- `docs/user guide/dialogue.md` — DialogueEngine setup, conditions, effects, session lifecycle.
- `docs/user guide/save_system.md` — named slots, schema versioning, migrations, checksum.
- `docs/user guide/mods.md` — ModManifest format, coven-opinion overrides, programmatic loading.
- Updated `docs/intro.md` table of contents with links to all guide pages.

### ~~7B  Integration Test Coverage~~ ✅
GUT-compatible test suites added for every new Camelot system.

| File | Coverage |
|---|---|
| `tests/test_quest_graph_engine.gd` | Registration, activation, event advancement, partial progress, parallel nodes, snapshot/restore, graph validation |
| `tests/test_dialogue_engine.gd` | Session creation, choice conditions, effects, terminal nodes, snapshot/restore |
| `tests/test_barter.gd` | Haggle arithmetic, sell/buy toggling, cancel signals |
| `tests/test_coven_disposition.gd` | Disposition thresholds — HOSTILE / NEUTRAL / FRIENDLY / ALLIED boundaries |
| `tests/test_network_edge_costs.gd` | `dissolve_point()` cost sum, `merge_points()` distance cost, `subdivide_edge()` half-cost |
| `tests/test_save_system.gd` | Checksum computation, serialization round-trip, migration pipeline, v1→v2 migration |
| `tests/test_perf_optimizations.gd` | Binary heap ordering, GOAP dirty-flag tracking, action cache rebuild, entity fade-distance cache |

### ~~7C  QuestGraphEngine Performance~~ ✅
Eliminated repeated linear scans in hot paths.

**Implementation:**
- Added `_node_maps` dictionary (quest_id → node_id → `QuestNodeDefinition`) built at `register_quest` time.
- Added `_successor_maps` dictionary (quest_id → node_id → `Array[StringName]`) precomputed at registration.
- `_get_immediate_next_node_ids`, `_are_prerequisites_completed`, `_activate_implicit_nodes`, and
  `_get_all_successors` all reduced from O(n) per call to O(1) via cached dictionaries.

### ~~7D  NPC Damage Accumulation Bug~~ ✅
`DefaultDamageModule.process_damage()` used `=` (assignment) instead of `+=` for `accumulated_damage`,
meaning only the last damage type in a multi-type `DamageInfo` was applied.  Fixed to `+=`.

### ~~7E  Barter Null Safety~~ ✅
Added null checks on `vendor.parent_entity` in `start_barter()` and safe entity/component lookups
in `accept_barter()` item-move loops to prevent null reference errors.

### ~~7F  Debug Print Cleanup~~ ✅
Replaced bare `print()` calls throughout with entity-tagged `printe()` logging or `push_warning()`.

- `default_threat_response.gd` — 15+ bare `print()` → `_npc.printe()`.
- `world_loader.gd` — 7 debug `print()` removed; directory-error print → `push_warning()`.
- `coven_system.gd` — stray `print()` → `push_warning()`.
- `machine_perception.gd` — debug `print()` removed.
- `navigation_master.gd` — 6 remaining bare `print()` removed; deferred-connection message → `push_warning()`.

### ~~7G  GOAP Per-Frame Overhead~~ ✅
`GOAPComponent._process()` previously sorted objectives and rebuilt child action lists every frame.

**Implementation:**
- Objectives sorted only when `_objectives_dirty` flag is set (on add/remove).
- Child `GOAPAction` nodes cached in `_cached_actions`; rebuilt only when `_actions_dirty` is set.

### ~~7H  Entity Fade-Distance Caching~~ ✅
`SKEntity._should_be_in_scene()` called `ProjectSettings.get_setting()` every frame for every entity.
Now caches `actor_fade_distance²` in `_actor_fade_dist_sq` on first access.

### ~~7I  NPC Perception Entity-Reference Caching~~ ✅
`NPCComponent._process()` perception loop previously walked the scene tree via
`SkeleRealmsGlobal.get_entity_in_tree()` every frame per visible object.  Added
`_entity_ref_cache` dictionary mapping perceived `Object` → `SKEntity`; stale entries are
evicted when `is_instance_valid()` fails.

### ~~7J  A-Star Binary Heap~~ ✅
`NavMaster.calculate_path()` replaced per-iteration `Array.sort_custom()` (O(n log n) per step)
with a binary min-heap using `_heap_push()` / `_heap_pop()` static helpers (O(log n) per
insertion/extraction).  Closed-list membership check changed from `Array.has()` (O(n)) to
`Dictionary.has()` (O(1)).

### ~~7K  CrimeMaster Empty-Queue Early Exit~~ ✅
`CrimeMaster._process()` now returns immediately when `crime_queue` is empty, avoiding
function-call and loop-setup overhead every frame while the queue is idle.

### ~~7L  Audit Polish — `_determine_threat` Null Safety~~ ✅
`DefaultThreatResponseModule._determine_threat()` called `.some()` on `get_component()` return
values, which are `SKEntityComponent | null` (not `Option` objects).

**Implementation:**
- `e.get_component("PlayerComponent").some()` → `e.has_component("PlayerComponent")`.
- `e_sc = e.get_component("SkillsComponent")` guard → `if not e_sc:`.
- Added null guard for `_npc.parent_entity.get_component("SkillsComponent")` to prevent crash when
  the NPC itself has no `SkillsComponent`.

---

## Phase 0-4 Audit — Debug, Polish & Test Coverage ✅

A targeted audit pass over every system introduced in Phases 1–4 (Critical Fixes, Core Gameplay
Gaps, World & Persistence, Polish & Depth).

### ~~A  DefaultDamageModule vitals bypass~~ ✅
Direct dictionary mutations in `process_damage()` silently bypassed `VitalsComponent` clamping,
dirty-flag tracking, and all vital-change signals (`dies`, `exhausted`, `drained`, `vitals_updated`).

**Fix:**
- `vitals_component.vitals["moxie"] -= ...` → `vitals_component.change_moxie(-...)`
- `vitals_component.vitals["will"] -= ...` → `vitals_component.change_will(-...)`
- `vitals_component.vitals["health"] -= ...` → `vitals_component.change_health(-...)`
- Added `float` type annotation to the local `accumulated_damage` variable.

### ~~B  CrimeMaster bounty dict key crash~~ ✅
`bounty_for_coven()` used `bounty_amount[x.severity]` which would throw an unhandled key error
for any crime with a severity not present in the `bounty_amount` constant (e.g., if a new crime
type with severity 3 or 4 is added).

**Fix:** `bounty_amount[x.severity]` → `bounty_amount.get(x.severity, 0)`.

### ~~C  BarterSystem accept_barter currency key crash~~ ✅
`accept_barter()` used `vendor.currencies[currency]` and `customer.currencies[currency]` which
throw key errors when the currency has never been initialised for a participant.

**Fix:** Both direct accesses replaced with `.get(currency, 0)`.

### ~~D  Remaining bare print() cleanup~~ ✅
Four bare `print()` calls not covered by the Phase 7F pass:

- `scripts/mods/mod_loader.gd` — informational mod-load message removed (the `mod_loaded` signal already carries this information).
- `scripts/world_objects/door.gd` — debug teleport trace removed.
- `scripts/components/player_component.gd` — debug teleport trace removed.
- `scripts/loottable/items/lt_on_condition.gd` — three `print()` calls converted: parse error and execution failure → `push_error()`; non-boolean return type → `push_warning()`.

### ~~E  Skelesave stale TODO comments~~ ✅
Removed two `# TODO` markers from `scripts/misc/skelesave.gd` — both marked sections were already
fully implemented (array branch of `_decode_value`).

### ~~F  Test coverage~~ ✅
New and extended test suites covering the bugs fixed above.

| File | New coverage |
|---|---|
| `tests/test_crime_master.gd` | `bounty_for_coven` accumulation, `max_crime_severity`, `punish_crimes` |
| `tests/test_barter.gd` | `accept_barter` with uninitialised currency key |

---

## Phase 9 — Architecture Hardening (initial pass, 0.8 target) ✅

This phase inherits Camelot's framework-layer maturity (tests, docs, validators) and applies it to architectural concerns: who can touch what, when, from which thread, in which session. The first pass is documentation-led so the remaining 0.9 work has a clear map.

### ~~9A  Multiplayer-Readiness Audit~~ ✅
**Source:** Camelot's session-scoped framework design (every framework engine in Camelot accepts a session context)

**Implementation:**
- `docs/architecture/multiplayer_audit.md` catalogues every autoload, shared mutable resource, and player-singleton assumption.
- Risk column maps each autoload to **Critical / High / Medium / Low** so consumers planning a co-op fork can prioritise.
- Notes on `Coven.other_coven_opinions` being a shared mutable resource, `SKEntityManager.instance` static singleton blast radius, and absent `@rpc` annotations throughout.

### ~~9B  Thread-Safety Review~~ ✅
**Source:** Pure-function boundaries from Camelot's headless framework layer

**Implementation:**
- `docs/architecture/thread_safety.md` codifies the main-thread rule.
- Concrete hazards listed with file paths: `SaveSystem.save()` file-write race, `SKEntityManager` dictionary writes, `CrimeMaster.crime_queue` producer/consumer, `NavMaster` graph mutations under path queries, `ResourceLoader` shared-instance cache.
- Safe-to-thread operations enumerated (`QuestGraphEngine.validate_graph`, `NavMaster._heap_push/pop`, `SaveSystem._compute_checksum` on captured strings).

### ~~9C  API Stability Tiers~~ ✅
**Source:** Camelot's exported/internal module split

**Implementation:**
- `docs/architecture/api_stability.md` classifies every autoload entry point, core class, save-schema key, project-setting, and group name into **Stable / Beta / Internal**.
- Stable tier gets MAJOR-bump protection; Beta tier gets MINOR-bump notice; Internal has no guarantees.
- Post-1.0 deprecation policy spelled out.

### ~~9D  Plugin Packaging~~ ✅ (partial)
**Source:** Camelot's versioned release artifacts

**Implementation:**
- `plugin.cfg` version bumped to `beta 0.9`.
- `PLUGIN_VERSION` constant in `skelerealms.gd` so the migration registry and future tooling have a single source of truth.
- AssetLib-ready minimal example project deferred to post-0.9.

### ~~9E  Plugin Migration Registry~~ ✅
**Source:** `src/framework/save/save-migration-registry.ts` generalised beyond save files

**Implementation:**
- `PluginMigrationRegistry` (`scripts/system/plugin_migration_registry.gd`) — `RefCounted` helper that runs one-shot project-level migrations keyed by FROM-version.
- Installed version tracked under `skelerealms/__installed_version` and persisted via `ProjectSettings.save()`.
- Invoked from `skelerealms.gd:_enter_tree()` before any other plugin setup.
- Contract, examples, and fresh-install-vs-upgrade behaviour documented in `docs/architecture/migration_tooling.md`.
- GUT tests in `tests/test_plugin_migration_registry.gd` cover: fresh install stamping, no-op when up to date, single-step upgrade, chained multi-version upgrade, skipping migrations before the installed cursor.

| File | Purpose |
|---|---|
| `docs/architecture/multiplayer_audit.md` | Session-scoped state, player-singleton assumptions, RPC gaps |
| `docs/architecture/thread_safety.md` | Main-thread rule, per-autoload hazards, safe-to-thread operations |
| `docs/architecture/api_stability.md` | Stable / Beta / Internal tier classification and deprecation policy |
| `docs/architecture/migration_tooling.md` | Save-file vs plugin-level migration split and contract |
| `scripts/system/plugin_migration_registry.gd` | Plugin-version migration runner (project-level state) |
| `tests/test_plugin_migration_registry.gd` | GUT tests for the registry's run loop |

## Phase 10 — External Inspiration Integration ✅

This phase borrows ideas from three open-source Godot 4 addons, porting the most valuable patterns into Skelerealms' own codebase without introducing external dependencies.

### ~~10A  Behaviour Tree System~~ ✅
**Inspiration:** [BehaviourToolkit](https://github.com/ThePat02/BehaviourToolkit) (MIT) by ThePat02

Ported a self-contained behaviour tree framework designed to complement the existing GOAP system. GOAP selects *what* to do (high-level goals); behaviour trees handle *how* to do it (fine-grained action execution).

**Classes added:**

| File | Purpose |
|---|---|
| `scripts/ai/behaviour_tree/sk_bt_node.gd` | `SKBTNode` — base class with `Status` enum (`SUCCESS`, `FAILURE`, `RUNNING`) and `tick()` method |
| `scripts/ai/behaviour_tree/sk_bt_leaf.gd` | `SKBTLeaf` — leaf node for custom action/condition logic |
| `scripts/ai/behaviour_tree/sk_bt_composite.gd` | `SKBTComposite` — base for composite nodes with cached child list |
| `scripts/ai/behaviour_tree/sk_bt_decorator.gd` | `SKBTDecorator` — base for single-child wrapper nodes |
| `scripts/ai/behaviour_tree/sk_bt_root.gd` | `SKBTRoot` — tree root with idle/physics process, autostart, actor, and blackboard |
| `scripts/ai/behaviour_tree/composites/sk_bt_sequence.gd` | `SKBTSequence` — succeeds when all children succeed |
| `scripts/ai/behaviour_tree/composites/sk_bt_selector.gd` | `SKBTSelector` — succeeds when any child succeeds |
| `scripts/ai/behaviour_tree/composites/sk_bt_parallel.gd` | `SKBTParallel` — ticks all children; SUCCESS_ON_ALL or SUCCESS_ON_ONE policy |
| `scripts/ai/behaviour_tree/composites/sk_bt_random.gd` | `SKBTRandom` — randomly selects one child to execute |
| `scripts/ai/behaviour_tree/decorators/sk_bt_inverter.gd` | `SKBTInverter` — flips SUCCESS ↔ FAILURE |
| `scripts/ai/behaviour_tree/decorators/sk_bt_always_succeed.gd` | `SKBTAlwaysSucceed` — forces SUCCESS |
| `scripts/ai/behaviour_tree/decorators/sk_bt_always_fail.gd` | `SKBTAlwaysFail` — forces FAILURE |
| `scripts/ai/behaviour_tree/decorators/sk_bt_repeat.gd` | `SKBTRepeat` — repeats child N times |
| `scripts/ai/behaviour_tree/decorators/sk_bt_limiter.gd` | `SKBTLimiter` — limits child to N completions |

### ~~10B  SKBlackboard~~ ✅
**Inspiration:** BehaviourToolkit's `Blackboard` resource

| File | Purpose |
|---|---|
| `scripts/ai/sk_blackboard.gd` | `SKBlackboard` — shared key-value `Resource` with `set_value`, `get_value`, `has_value`, `erase_value`, `clear`, `serialize`/`deserialize`, and `changed` signal |

### ~~10C  Quest Template Variables~~ ✅
**Inspiration:** [Quest Weaver](https://github.com/undomick/godot_nexus_quest_weaver)'s `{target}`, `{amount}` placeholder system

- `QuestDefinition.parameters: Dictionary` — default placeholder values.
- `QuestGraphEngine.activate_quest_with_params(quest_id, params)` — merges overrides with defaults and resolves `{key}` in `quest_name`, `description`, and each node's `description` and `target_id`.
- `QuestSystem.activate_quest_with_params()` — wrapper for the autoload.
- Existing `activate_quest()` calls pass-through with empty params (fully backward-compatible).

### ~~10D  Quest "Any" Join Mode~~ ✅
**Inspiration:** Quest Weaver's parallel/synchronize flow nodes

- `QuestNodeDefinition.join_mode` enum (`ALL`, `ANY`).
- Default `ALL` preserves existing AND-join semantics (every prerequisite must be completed).
- `ANY` enables OR-join: the node activates as soon as any single prerequisite completes.
- `_are_prerequisites_completed()` updated to respect `join_mode`.

### ~~10E  Tests~~ ✅
| File | Purpose |
|---|---|
| `tests/test_behaviour_tree.gd` | GUT tests for SKBlackboard, all BT composites, and all BT decorators |
| `tests/test_quest_graph_engine.gd` | Extended with template variable and ANY/ALL join mode tests |

### GLoot — Reference Notes (no integration)
**Source:** [GLoot](https://github.com/peter-kish/gloot) by peter-kish

GLoot's inventory model (item stacking, weight/grid constraints, prototype inheritance) is architecturally incompatible with Skelerealms' entity-based item system. However, it serves as an excellent reference for future enhancements:

- **Item stacking** — `stack_size`/`max_stack_size` pattern could be adapted into `ItemComponent`.
- **Weight/capacity constraints** — could be added as optional exports on `InventoryComponent`.
- **Grid inventory** — Diablo/Resident Evil style 2D layout, useful reference if ever needed.
- **Prototype inheritance** — JSON prototree model is elegant for data-driven item definitions.

### Lootie — Reference & Integration
**Source:** [Lootie](https://github.com/ninetailsrabbit/lootie) by ninetailsrabbit

Lootie is a Godot 4 loot-table plugin offering weight-based, roll-tier, percentage-chance, and combined probability modes. Its core weight-selection algorithm inspired the `SKLTWeightedPool` / `SKLTWeightedItem` nodes added to `scripts/loottable/items/`:

- **`SKLTWeightedPool`** — picks N items from `SKLTWeightedItem` children using accumulated-weight selection; higher weight = proportionally higher chance.
- **`SKLTWeightedItem`** — a weighted entry node holding a `PackedScene` and a `weight` float.
- Lootie's `RollTier` rarity system (COMMON → DIVINE tiers with `min_roll`/`max_roll` ranges) is a candidate for a future `SKLTRarityPool` node if tiered rarity is needed.

---

## Phase 11 — AssetLib-Ready Minimal Example Project ✅

The final 1.0 blocker was delivering a self-contained, runnable minimal project that demonstrates Skelerealms with minimal custom content.

**Implementation:**
- Added a standalone Godot 4.4 project under `example/`.
- Added addon wiring at `example/addons/skelerealms` (symlink to the plugin root for local development).
- Added `example/main.tscn` and `example/scripts/main.gd` to bootstrap the demo.
- Added minimal content folders and assets:
  - `example/worlds/demo_world.tscn` and `example/worlds/demo_world_b.tscn`
  - `example/entities/player.tscn`, `example/entities/guard.tscn`, `example/entities/chest.tscn`
  - `example/covens/guards.tres`
  - `example/quests/demo_quest.tres`
  - `example/dialogue/guard_greeting.tres`
  - `example/sk_config.res`
- Added quick-save/quick-load demo bindings in the example project (`F5` / `F9`).
- Added release history file `CHANGELOG.md`.

| File | Purpose |
|---|---|
| `example/project.godot` | Standalone minimal example project setup |
| `example/main.tscn` | Demo root scene containing `WorldLoader` and `SKEntityManager` |
| `example/scripts/main.gd` | Demo bootstrap: world load, content registration, quick save/load |
| `example/worlds/demo_world.tscn` | Main demo world with door transition and world-entity placements |
| `example/worlds/demo_world_b.tscn` | Second room world reachable through doors |
| `example/entities/player.tscn` | Player entity with FPS puppet and core components |
| `example/entities/guard.tscn` | NPC guard entity with coven membership and default AI modules |
| `example/entities/chest.tscn` | Pickable quest item entity used by the fetch quest |
| `example/quests/demo_quest.tres` | One-node pickup quest for minimal quest flow |
| `example/dialogue/guard_greeting.tres` | Minimal guard greeting dialogue tree |
| `example/covens/guards.tres` | Demo coven resource |
| `example/sk_config.res` | Minimal SKConfig for the example project |

---

## Phase 12 — Stability Audit & Genre-Agnostic Weapon Framework ✅

Post-1.0 work driven by the November 2026 source audit. The governing rule is that
the framework stays genre-agnostic: post-apocalyptic, sci-fi, fantasy and modern
templates consume the same systems and differ by **data**, not framework code.

### ~~12A  Milestone 1 — Stability & Correctness~~ ✅
See [Milestone 1 repairs](docs/architecture/milestone1_repairs.md) for the full record.

- **P0 NPC vigilance** — replaced the worker-thread busy-loop in
  `default_threat_response.gd` with a main-thread, interval-driven state machine;
  standardized enemy memory on stable RefIDs; populated `NPCComponent.ai_modules`
  so module cleanup actually runs.
- **P1 save integrity** — strict checksum enforcement by default, one-generation
  `.bak` recovery, slot-name validation, `save_corrupted` signal,
  indent-independent checksums.
- **P1 transactions** — inventory rejects negative/duplicate/overdraft and offers
  atomic item/money transfers; equipment validates ownership; crafting is fully
  transactional with rollback; barter transfers are sign-aware.
- **Latent bugs** — implemented the missing `SKEntityManager.create_entity()`
  (crafting called it), fixed `GameInfo.reset_data()` typed-dictionary crash,
  fixed `add_entity()` generate-in-loop bug.
- **Shutdown crash** — root-caused the Windows access violation to a cyclic
  global-class reference between `SKBTComposite` and `SKBTDecorator`; both
  editor-warning checks now target the common `SKBTNode` base. Test process
  exits **0**; retained resources fell from 124 to 2.
- **Verification** — 488 tests / 1,742 assertions passing (40 new in
  `tests/test_audit_repairs.gd`).

### ~~12B  Milestone 2 — Weapon Framework~~ ✅
See [Weapon framework](docs/architecture/weapon_framework.md) for the layering and
integration guide.

- `WeaponDefinition` — data-only weapon resource (class tag, `CombatAction`,
  ammo model, fire mode, handling, condition, attachment slots, tags).
- `WeaponComponent` — runtime state: equip, magazine + chambered round (+1),
  reserve ammo, reload state machine, fire gating, condition wear/repair,
  condition-scaled damage packet, save/load.
- `WeaponController` — player input: single/semi/full-auto/burst, ADS, recoil,
  spread, and `resolve_shot()` through `HitPipeline`.
- `WeaponPuppetBridge` — scene glue for the controller: muzzle transform, shooter
  physics exclusions, `resolve_shot()`, and data-driven animation/audio signals.
- `WeaponCombatModule` — NPC AI counterpart: reload when empty, fire when ready
  and in range, LOS/cover raycast with `line_of_sight_blocked`, and suppression
  hold/decay.
- `WeaponDataComponent` — item bridge so weapons are inventory/equipment items;
  `try_restore_equipped()` re-resolves the saved weapon from equipment/inventory.
- `InventoryComponent.ammo` — quantity-based ammo stacks (add/remove/count/
  transfer/save) backing `WeaponComponent` reserve ammo for any genre ammo type.
- `LootDropComponent` — rolls an `SKLootTable` on death, drops the carried
  inventory, reports currencies, and persists its dropped flag across saves.
- `HitPipeline.resolve_hit`/`resolve_hitscan` gained an optional trailing
  `damage_scale` (backward compatible).
- **Verification** — 63 tests in `tests/test_weapons.gd`; full suite
  **588 tests / 2,080 assertions passing**, exit code 0, zero leaks.

### ~~12C  Teardown cleanup~~ ✅
The suite is now **completely leak-free**: 0 retained resources (was 124) and 0
orphans (was 19), verified with `--verbose`.

- `tools/schedule_box.gd` frees the placeholder `ScheduleEvent` (+ two
  `Timestamp`s) it created before a real event arrived, instead of orphaning it.
- `CellChunkSource` and `WorldLoader` drain failed threaded-load requests so
  Godot releases the failed load task (previously one `RefCounted` per failure).

**Genre plug-in examples:** post-apoc/modern/sci-fi firearms differ only in
`weapon_class`/`ammo_type`/magazine/fire-mode/condition data; fantasy uses
`&"bow"` (single-shot ammo), `&"melee"` (no ammo) or `SPELL` actions through the
same component and controller.

### ~~12D  Documentation overhaul~~ ✅

- Rewrote the README around the framework/game boundary, design rules, system map,
  quick start, repository layout, verification workflow and documentation index.
- Rebuilt `docs/intro.md` as the documentation home with a complete, grouped index
  and current verification numbers.
- Added [`docs/user guide/weapons.md`](docs/user%20guide/weapons.md): data setup,
  ammo ownership, player and NPC integration, presentation hooks, save/restore,
  death loot, genre examples and pitfalls.
- Expanded the quick-start guide with the prepared example, template and existing
  project paths, verification steps and troubleshooting.
- Refreshed API stability tiers (including the post-1.0 weapon framework), combat
  and loot cross-links, the changelog and the docs home.
- Current verification: **588 tests / 2,080 assertions**, exit code 0, zero leaks.

### ~~12E  Full-framework mechanic hardening~~ ✅

- Repaired entity lifecycle timing so authored/runtime components receive
  `_entity_ready()` after construction; restored poise, item interaction, spell
  target and needs wiring.
- Fixed save/entity semantics: non-unique rehydration under saved RefIDs, durable
  removal, real template reset, puppet pose restore, backup fallback and corrupt
  primary recovery.
- Hardened progression, crime, quest templates, NPC combat targets/schedules,
  perception memory, damage types and status effects.
- Fixed the granular-navigation RefCounted cycle leak and added path/nearest-node
  tests; added chunk-generation fences and deterministic audio shutdown.
- Fixed default AI module initialization, loot bounds/null entries, item
  containment invariants, hitbox per-entity dedupe, crafting consumption/skills,
  player/FPS guards, spell casting, doors/keypads, furniture occupancy and
  interactive-object behavior.
- Added `tests/test_hardening.gd` (23 tests) and `tests/test_granular_navigation.gd`
  (10 tests). Full suite: **588 tests / 2,080 assertions**, 32 scripts, verified
  across four consecutive runs with zero leaks; smoke 0 failures; flight 355/355.

