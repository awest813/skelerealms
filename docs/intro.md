# Skelerealms documentation

> Windows / Godot 4.6.3 · plugin `1.6.0` · 806 tests / 5,290
> assertions verified on 2026-11-20.

Skelerealms is an extensible, genre-agnostic framework for persistent open-world
RPGs. It provides the world simulation, character, combat, narrative, UI and
persistence layers behind games such as post-apocalyptic, sci-fi, fantasy, modern
and RPG-heavy shooters. Ashen Ward, Dead Signal, Clear Line, Last Light and Starward Relay exercise
the integration contracts; a finished game's content and presentation remain
the consuming project's responsibility.

These pages cover concepts, setup, systems and architecture. Class methods and
properties are documented in-engine as doc comments; open the class in the Godot
editor or use the built-in help.

## Start here

| If you want to... | Read |
|---|---|
| Set up a project in minutes | [Quick start](user%20guide/quick_start.md) |
| Check the production contract and release gates | [Production readiness](architecture/production_readiness.md) |
| Understand the core model | [Entities and components](concepts/entities.md), [Worlds](concepts/worlds.md) |
| Build a character or NPC | [Components](user%20guide/components.md), [Entities](user%20guide/entities.md), [NPCs](user%20guide/npcs.md) |
| Build combat and firearms | [Combat](user%20guide/combat.md), [Weapons](user%20guide/weapons.md) |
| Build a fantasy RPG with melee, bows and magic | [Fantasy games](user%20guide/fantasy_games.md) |
| Build items, loot and progression | [Inventory](user%20guide/inventory.md), [Loot tables](user%20guide/loot_tables.md), [Progression](user%20guide/progression.md) |
| Build quests and dialogue | [Quests](user%20guide/quests.md), [Dialogue](user%20guide/dialogue.md) |
| Ship a save system | [Save system](user%20guide/save_system.md) |
| Work on the framework itself | [Architecture index](#architecture-and-audits), [API stability](architecture/api_stability.md), [tests/README.md](../tests/README.md) |

## What Skelerealms is, and is not

**Is:** an addon that solves the hard framework problems behind a Bethesda-style
open-world RPG - cross-scene persistence, cross-scene navigation, simulated NPCs,
saves, quests, dialogue, combat, inventories and authoring tools.

**Is not:** a game template, a content pack, or a finished gameplay loop. It also
does not include a terrain/LOD or rendering pipeline, and it is single-player-first
(see the [multiplayer-readiness audit](architecture/multiplayer_audit.md)). It does
not force a genre: a rifle, an energy cell weapon, a bow and a sword are data
variations of the same weapon framework.

Skelerealms is inspired by Creation Engine but is not tied to its assumptions.
Most systems are optional: an entity only needs the components that its role
requires, and a game can replace default AI modules, UI and content freely.

## Design rules

1. **Framework, not game.** Content, feel and balance live in the game repository.
2. **Data over code.** Weapons, loot, quests, dialogue, factions and schedules are
   resources. Genres extend data instead of branching framework code.
3. **Composable entities.** `SKEntity` trees with optional components keep actors,
   items, markers and world objects uniform and persistent.
4. **Persistence is a contract.** Saves are versioned, migrated and integrity
   checked; new state is added through component `save()`/`load_data()` hooks.
5. **Headless verification.** Behaviour is covered by GUT suites that assert clean
   teardown, so systems stay testable without a window.

## Documentation map

### Getting started

- [Quick start](user%20guide/quick_start.md) - prepare the example, use the
  template, or add the addon to an existing project.
- [Components](user%20guide/components.md) - what components are, how dependencies
  and lifecycle hooks work, and how to write your own.
- [Entities](user%20guide/entities.md) - authoring and using `SKEntity` scenes.
- [Tools](user%20guide/tools.md) - editor plugins for quests, dialogue, schedules,
  covens, doors and save inspection.

### Core concepts

- [Entities and components](concepts/entities.md) - the persistence model and
  entity lifecycle.
- [Worlds](concepts/worlds.md) - what makes a scene a world and how ownership
  works.

### Characters and simulation

- [NPCs](user%20guide/npcs.md) - the component that ties AI, schedules, factions,
  perception and navigation together.
- [AI modules](user%20guide/ai_modules.md) - replaceable decision layers.
- [AI packages](user%20guide/ai_packages.md) - civilian daily routines.
- [GOAP actions](user%20guide/goap_actions.md) - goal-oriented action planning.
- [Behaviour trees](user%20guide/behaviour_trees.md) - the complementary BT runtime.
- [Schedules](user%20guide/schedules.md) - daily routines and schedule events.
- [Navigation](user%20guide/navigation.md) - the granular cross-scene navigation
  system.
- [Covens](user%20guide/covens.md) - factions, disposition and crime integration.
- [Companions](user%20guide/companions.md) - recruitment, follow orders, affinity
  and party management.
- [Creatures](user%20guide/creatures.md) - non-humanoid bodies and steering.
- [Inventory](user%20guide/inventory.md) - items, stacks, weight, quest items and equipment.
- [Progression](user%20guide/progression.md) - skills, levels, perks and origins.
- [Stealth provider](user%20guide/stealth_provider.md) - the extension point for
  game-specific visibility and detection.

### Combat and items

- [Combat](user%20guide/combat.md) - actions, damage packets, hitboxes, poise,
  resistances and the combat state machine.
- [Weapons](user%20guide/weapons.md) - the genre-agnostic weapon layer: definitions,
  ammo, fire modes, condition, player/NPC integration, presentation and restore.
- [Loot tables](user%20guide/loot_tables.md) - weighted tables, chances, currency
  and entity results.

### World, streaming and persistence

- [World streaming](user%20guide/streaming.md) - worldspaces, cells, interiors and
  streamer policy.
- [Chunk loading](user%20guide/chunk_loading.md) - the generic async chunk manager.
- [Save system](user%20guide/save_system.md) - slots, schema versions, migrations,
  checksums and restore.
- [Migrating](user%20guide/migrating.md) - upgrading to 1.0, plugin and save
  migrations, and historical beta notes.

### Narrative and content

- [Quests](user%20guide/quests.md) - graphs, aliases, stages, journal and events.
- [Radiant Story Manager](user%20guide/radiant.md) - event-driven repeatable quests.
- [Dialogue](user%20guide/dialogue.md) - branching dialogue, conditions, effects and
  scenes.
- [Mods](user%20guide/mods.md) - manifest-driven covens, quests and dialogue.

### Player, interaction and UI

- [FPS player controller](user%20guide/fps_controller.md) - wiring the first-person
  puppet.
- [Interactive objects](user%20guide/interactive_objects.md) - doors, buttons,
  keypads and animated objects.

### Architecture and audits

- [Weapon framework](architecture/weapon_framework.md) - layering, ammo ownership,
  NPC gating and the save contract.
- [API stability](architecture/api_stability.md) - Stable, Beta and Internal
  surface tiers and the deprecation policy.
- [Milestone 1 repairs](architecture/milestone1_repairs.md) - the November 2026
  stability and correctness audit.
- [Baseline repairs](architecture/baseline_repairs.md) - the Godot 4.4 test and
  flight-host baseline.
- [Migration tooling](architecture/migration_tooling.md) - plugin upgrades versus
  save-schema migrations.
- [Thread safety](architecture/thread_safety.md) - the framework's threading rules
  and worker-pool usage.
- [Multiplayer-readiness audit](architecture/multiplayer_audit.md) - a survey of
  what would be required, not an implementation plan.
- [Space game readiness](architecture/space_game_readiness.md) - readiness audit for
  the flight prototype.
- [Flight polish audit](architecture/flight_polish_audit.md) - follow-up audit of
  the flight sandbox.
- [Creation Engine plan](architecture/creation_engine_plan.md) - the long-range
  design plan for the framework.

### Reference and status

- [ROADMAP.md](../ROADMAP.md) - canonical autoloads, project settings, assumptions,
  roadmap and verification numbers.
- [CHANGELOG.md](../CHANGELOG.md) - release and post-release notes.
- [FRAMEWORK_STATUS.md](../FRAMEWORK_STATUS.md) - compatibility alias for the
  roadmap.
- [tests/README.md](../tests/README.md) - test inventory and exact validation
  commands.

## How these docs are organized

- **Concepts** explain the mental model and vocabulary.
- **User guide** pages are task-oriented integration guides.
- **Architecture** pages describe internals, contracts and audit snapshots. Audits
  are historical records tied to a date and commit; they are not live API docs.
- **ROADMAP.md** is the single source of truth for autoloads, project settings and
  current status.
- **In-engine doc comments** are the API reference. GDScript doc comments appear in
  the Godot help panel and in the Inspector.

## Current state

- **Plugin version:** `1.6.0`.
- **Production engine:** Godot 4.6.3 on Windows, with GUT 9.6.1.
- **Tests:** 806 tests / 5,290 assertions across 48 scripts, exit code 0 with no
  leaked-instance or retained-resource warnings (2026-11-20). See the
  [production readiness contract](architecture/production_readiness.md) for evidence and limitations.
- **Post-1.0 work:** Phase 12 is complete - stability/correctness repairs, the
  genre-agnostic weapon framework, teardown cleanup, a documentation overhaul and
  a full-framework mechanic hardening pass.
- **Stability:** API and save-schema tiers are defined in
  [API stability](architecture/api_stability.md). Anything not listed as Stable or
  Beta is Internal.

Development is driven by a real game project: framework fixes and hardening flow
back upstream as they are proven in use. Game-specific content and balance belong
in that game's repository, not here.

Spaceflight: [Starlane Frontier](../example/SPACE_README.md) and the [space release profile](architecture/space_readiness.md).
