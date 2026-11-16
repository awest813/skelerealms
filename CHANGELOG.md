# Changelog

## Unreleased (post-1.0)

### Added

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
