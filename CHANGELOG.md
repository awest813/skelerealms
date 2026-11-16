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

- `ItemComponent.drop()` referenced a nonexistent `SKEntity.quaternion`.
- A one-round burst could fire twice.
- Re-linking a `WeaponController` left old reload connections active.
- Saving after an intentional unequip could restore the weapon on load.
- Legacy weapon-only reserve ammo was lost when the weapon was already equipped
  before restore.
- Optional component lookups no longer spam warnings on component-light entities.

### Verification

- 552 tests / 1,980 assertions across 30 scripts, exit code 0, zero leaked
  instances and zero retained resources (2026-11-15).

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
