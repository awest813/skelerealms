# Skelerealms

![Skelerealms logo](skelerealms_logo.png)

**A genre-agnostic open-world RPG framework for Godot.**

Production validation targets **Windows, Godot 4.7.2 and GUT 9.6.1**. See the
[production readiness contract](docs/architecture/production_readiness.md) for
the supported scope, verification gates and release artifacts.

Skelerealms supplies the framework layer behind persistent, simulated RPGs:
entities that survive scene changes, NPCs that live on schedules, cross-scene
navigation, chunk-based world streaming, quests and dialogue, combat and weapons,
inventory and progression, and a save system with a versioned contract.

The playable [Ashen Ward fantasy](example/FANTASY_README.md),
[Dead Signal post-apocalyptic FPS](example/POST_APOC_README.md),
[Clear Line modern tactical](example/MODERN_README.md),
[Last Light zombie survival](example/ZOMBIE_README.md) and
[Starward Relay sci-fi](example/SCIFI_README.md) and
[Starlane Frontier spaceflight](example/SPACE_README.md) examples exercise
the integration contracts. A finished game's story, balance, art, audio and
content belong in its own repository. The framework is
deliberately genre-agnostic: post-apocalyptic, sci-fi, fantasy, modern and
RPG-heavy shooters consume the same components and differ by **data**.

The framework also does not include a terrain/LOD or rendering/art pipeline, and it
is single-player-first; see the
[multiplayer-readiness audit](docs/architecture/multiplayer_audit.md). Chunk
streaming is generic and game-agnostic rather than a terrain system.

## Design rules

1. **Framework, not game.** Systems, contracts and authoring tools only. Content,
   feel, balance and story stay in the game project.
2. **Data over code.** Weapons, loot, quests, dialogue, factions and schedules are
   resources and components. Genres extend data, not framework branches.
3. **Entities all the way down.** Actors, items, markers and world objects are
   `SKEntity` trees made of optional components. Nothing is mandatory unless a
   system actually needs it.
4. **Persistence is a contract.** Cross-scene state and saves are first-class:
   schema versioning, migrations, integrity checks and backup recovery.
5. **Headless verification.** Behaviour is covered by GUT suites that run without
   a window, so systems stay testable and teardown-clean.

## Framework vs game

| Layer | Skelerealms owns | Your game owns |
|---|---|---|
| World | Entity persistence, worlds, doors, streaming, granular navigation | Maps, encounters, level design, art |
| Simulation | NPC modules, GOAP, behaviour trees, schedules, packages, perception, factions, crime, companions | Personalities, quest logic, dialogue writing, faction content |
| RPG systems | Vitals, attributes, skills, perks, origins, inventory, equipment, crafting, barter, loot tables | Progression curves, item catalogs, economy, balance |
| Combat | Damage packets, hit pipeline, hit/hurtboxes, poise/resistances, combat state machine | Attack content, animation, timing feel, enemy design |
| Weapons | Weapon state, ammo accounting, fire modes, condition, hit delivery, NPC fire decisions | Specific guns, recoil patterns, animation/audio assets, tactics |
| Narrative | Quest graphs, aliases, stages, radiant events, dialogue runtime, barks, mod manifests | Story, quests, dialogue, voice, cinematics |
| UI | Manager, theme, HUD/menu shells, widget and menu contracts | Screens, visual design, input bindings |
| Persistence | Save schema, migrations, slots, integrity, restore hooks | What your game chooses to save |

## What's inside

### World, persistence and streaming

- Persistent entities that survive scene transitions, including dropped items and
  off-screen actors.
- World ownership, scene enter/leave lifecycle, door transitions and spawn-state
  persistence.
- Save/load with named slots, schema versioning, migration hooks, checksums,
  `.bak` recovery and strict integrity defaults.
- Generic chunk streaming with async loading, worker-pool limits, cooperative
  cancellation and LRU eviction.
- Granular cross-scene navigation for off-screen actors (experimental; register
  `NavMaster` in your game and see the [navigation guide](docs/user%20guide/navigation.md)).

### Characters and simulation

- `NPCComponent` plus replaceable AI modules, GOAP actions, behaviour trees and a
  shared blackboard.
- Schedules, AI packages, patrols, perception, investigation and stealth hooks.
- Covens (factions), disposition, crime tracking, guard response and companions.
- Creature profiles and non-humanoid steering, including flyers.
- Vitals, attributes, skills, perks, origins, status effects and spell casting.
- Inventory, equipment, item behaviours, crafting, barter and loot tables.

### Combat and weapons

- `CombatAction` resources, `DamagePacket`, poise/resistances, block/parry/i-frames
  and locational damage through `HitPipeline`.
- `CombatStateMachine` for melee, ranged and spell flows.
- Genre-agnostic weapon layer: `WeaponDefinition` data, `WeaponComponent` runtime
  state, `WeaponController` for players, `WeaponPuppetBridge` for scene glue and
  `WeaponCombatModule` for NPC decisions.
- Quantity-based ammo stacks in `InventoryComponent`, magazine + chambered round
  semantics, reload state, condition wear and condition-scaled damage.
- NPC line-of-sight/cover checks, suppression hold/decay and death loot through
  `LootDropComponent`.
- The same weapon classes cover a rifle, energy cell weapon, bow, musket or melee
  focus by data alone.

### Narrative and interaction

- Graph-based quests with DAG validation, aliases, stages, journal state and save
  integration.
- Radiant Story Manager for event-driven repeatable quests with cooldowns.
- Branching dialogue with typed conditions, effects, scenes and save integration.
- Cooldown-gated barks and a manifest-driven mod loader.
- Device/network state broadcasting for dungeon and environmental puzzles.

### UI, player and tooling

- `SKUIManager` layer/menu stack and input-mode routing.
- `SKTheme`, HUD shell, menu shell, and reusable menu/widget contracts.
- First-person `FPSPlayerPuppet` with sprint, crouch, jump, headbob and interaction
  raycasts.
- Interactive world objects: swing doors, animated objects, buttons and keypads.
- Surface-aware footstep audio.
- Editor tools for quest and dialogue graphs, schedules, coven matrices, door
  connections and save inspection.

## Quick start

### Try the bundled example

Requires Godot 4.7.2 and GUT 9.6.1 for the production baseline. From the repository root:

```powershell
./tools/prepare_example.ps1 -GutPath "<path-to-GUT>/addons/gut"
godot --headless --path .local/example --editor --import
godot --path .local/example
```

The prepared host lives in `.local/example` and links the addon without symlinks.
Running the project opens a title screen listing all seven bundled games (fantasy,
post-apocalyptic, modern, zombie, sci-fi, space and an open district); pick one with
the mouse or keys `1`–`7`. In game, `Esc` pauses (save, load, restart, main menu),
`F5`/`F9` save and load. Each game's README lists its controls, e.g.
[The Ashen Ward](example/FANTASY_README.md). The original framework demo world is
still available as `res://main.tscn`.

### Start a separate project

- Use the template repository:
  <https://github.com/SlashScreen/skelerealms-template>
- Or add this repository as an addon/submodule under `addons/skelerealms`, enable
  the plugin, and follow the folder and project-setting guidance in
  [`ROADMAP.md`](ROADMAP.md).

Start with [`docs/user guide/quick_start.md`](docs/user%20guide/quick_start.md).

## Repository layout

```text
scripts/          Framework source (entities, AI, combat, weapons, UI, systems)
tests/            GUT suites and verification notes
example/          Minimal demo project used by the prepared host
flight_sandbox/   Standalone space-flight prototype and stress scenario
tools/            Editor plugins and preparation scripts
docs/             Concepts, user guides, architecture and audits
ROADMAP.md        Canonical autoloads, project settings, status and roadmap
```

## Testing and verification

The framework suite runs headless against the prepared host:

```powershell
./tools/verify_framework.ps1 -Repeats 3
```

The Windows verification baseline passed **829 tests and 5,459 assertions**
per run, with exit code 0 and no leaked-instance or retained-resource warnings. See the
[production readiness contract](docs/architecture/production_readiness.md) for
scope, genre profiles and release gates.

Operational notes:

- Read the true exit code with the console executable via
  `Start-Process -PassThru`; a piped PowerShell "exit code 1" is a stderr artifact.
- Rebuild the host with `tools/prepare_example.ps1` after source changes.
- New global classes need `godot --headless --path .local/example --editor --import`
  before tests can resolve them.
- Never run concurrent Godot instances against `.local/example`; the shared
  `.godot` cache and `user://` directory cause spurious failures.

See [`tests/README.md`](tests/README.md) for the full test inventory.

## Documentation

### Start here

- [`docs/intro.md`](docs/intro.md) - documentation home and complete index
- [`docs/user guide/quick_start.md`](docs/user%20guide/quick_start.md) - setup paths
- [`docs/concepts/entities.md`](docs/concepts/entities.md) - the entity/component model
- [`ROADMAP.md`](ROADMAP.md) - autoloads, settings, assumptions and roadmap

### Systems

- [Fantasy RPG integration](docs/user%20guide/fantasy_games.md)
- [Combat](docs/user%20guide/combat.md) and
  [Weapons](docs/user%20guide/weapons.md)
- [NPCs](docs/user%20guide/npcs.md),
  [AI modules](docs/user%20guide/ai_modules.md) and
  [Schedules](docs/user%20guide/schedules.md)
- [Components](docs/user%20guide/components.md),
  [Loot tables](docs/user%20guide/loot_tables.md) and
  [Progression](docs/user%20guide/progression.md)
- [Quests](docs/user%20guide/quests.md),
  [Dialogue](docs/user%20guide/dialogue.md) and
  [Radiant Story Manager](docs/user%20guide/radiant.md)
- [Save system](docs/user%20guide/save_system.md) and
  [World streaming](docs/user%20guide/streaming.md)
- [Inventory, maps, conversations, settlements and followers](docs/user%20guide/player_services.md)

### Architecture and status

- [Weapon framework](docs/architecture/weapon_framework.md) - weapon layering,
  ammo, NPC gating and the save contract
- [API stability](docs/architecture/api_stability.md) - Stable, Beta and Internal
  surface tiers
- [Milestone 1 repairs](docs/architecture/milestone1_repairs.md) - stability and
  correctness audit
- [CHANGELOG](CHANGELOG.md), [FRAMEWORK_STATUS](FRAMEWORK_STATUS.md) and
  [ROADMAP](ROADMAP.md)

The full documentation index lives in [`docs/intro.md`](docs/intro.md).

## Compatibility and status

- **Production engine:** Godot 4.7.2 on Windows. Earlier 4.4.1 verification is
  historical; it is not the release gate for this version.
- **Test runner:** GUT 9.6.1 (9.4.0 remains supported for older test hosts).
- **Plugin version:** `1.6.0`.
- **Save schema:** versioned with migration hooks and integrity checks.
- **Current milestone:** post-1.0 Phase 12 (stability audit and genre-agnostic
  weapon framework) complete; active work is additive framework hardening.

Godot 4.4 notes:

- Typed dictionaries are used throughout core data structures.
- 3D physics interpolation is supported; enable it per project for smoother NPC
  movement.
- `FileAccess.store_string()`/`flush()` errors are checked by the save system.
- `@export_file` now stores `uid://` paths; re-save custom resources after
  upgrading from 4.2/4.3. See
  [`docs/user guide/migrating.md`](docs/user%20guide/migrating.md).

## Contributing

- Keep framework changes genre- and game-agnostic. Content, balance and feel belong
  in the game repository or in data resources.
- Add or extend a headless test for behavioural changes, and keep teardown clean.
- Preserve the save schema or add a migration callback.
- Update in-engine class documentation and the relevant page under `docs/` when an
  API or contract changes.
- Rebuild the example host and run the full suite before opening a change.

## Attribution and license

Skelerealms is a fork of the original
[Skelerealms](https://github.com/SlashScreen/skelerealms) project by
[SlashScreen](https://github.com/SlashScreen). The original established the core
open-world RPG architecture for Godot 4: persistent entities, inter-scene
navigation, GOAP-based NPC AI, factions, inventory, equipment and the
component-driven entity model this fork continues to build on.

This fork extends the original with quests, dialogue, a save-system overhaul,
combat, a UI framework, mod support, a genre-agnostic weapon layer, performance
work, stability audits and expanded documentation.

MIT licensed. See [`LICENSE`](LICENSE).
