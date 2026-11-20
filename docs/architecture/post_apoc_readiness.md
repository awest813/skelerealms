# Post-apocalyptic production profile — 1.2.0

Target: single-player Windows, Godot 4.6.3, supplied default physics settings,
GUT 9.6.1 and PowerShell 7. The reusable framework and integration contracts are
the release target. [Dead Signal](../../example/POST_APOC_README.md) is a
procedural graybox demonstrating those contracts.

## Contracts required by a consuming game

| Concern | Required integration |
|---|---|
| Item-backed firearms | Put `WeaponDataComponent` under the item's `ItemComponent`, carry that item in the owner's inventory and use `equip_from_item()`. |
| New weapons | `loaded=true` initializes ammunition once for a new item. Subsequent equips restore the item's magazine/chamber/condition. Data-only `equip_weapon()` is an explicit spawn/initialization API, not an inventory swap API. |
| Reserve ammunition | Link `WeaponComponent` to the owner's `InventoryComponent`. Transfers of a gun move its loaded rounds; spare reserve stays with its owner unless explicitly transferred. |
| Saves | Keep actor/item RefIDs stable. Restore items and inventories before `try_restore_equipped()`. ItemComponent's `weapon_runtime` save key is an optional schema-3 addition; old saves initialize absent item state on first equip. |
| Shots | Resolve from `WeaponController.shot_fired` once per released shot, using the controller or bridge. HitPipeline also remains available for custom attacks. |
| Costs and callbacks | Valid actions pay stamina/mana only for a committed shot. Definition/ownership/death checks reject unavailable shots. Use `queue_free()` for scene destruction requested from callbacks. |
| Physics and cover | Use the same physics world/layers for cover, target hurtboxes and shot delivery. Configure the NPC's puppet spawner for external or separate-viewport puppets. |
| Load/focus/pause | Cancel transient trigger/aim state; `reset_transient()` is provided. The example pause menu owns and releases its pause, including on encounter destruction. |
| Survival | Needs decay per in-game minute from `GameInfo`. Rates/thresholds are authored data; game effects such as starvation damage and radiation remain game policy. |
| Rewards | Commit quest/economy side effects on completed transactions. Intermediate inventory signals may describe a transaction that later rolls back. |
| World exit | Await `CellStreamer.stop_and_wait()` before replacing its owner. The global resource-load service joins abandoned jobs at shutdown. |

`UNAVAILABLE` is appended to `WeaponComponent.FireResult`; existing enum values
retain their numbers. `state_restored` cancels linked controller transients.
Directly changing public component/resource fields still requires the caller to
honor the documented invariants; the supported operations validate definitions
and normalize loaded state.

The weapon API remains **Beta**, pinned to 1.2.0 for this profile. Earlier usage
that repeatedly equipped an item to replenish ammunition or repair condition is
deprecated and no longer supported. Do not depend on that accidental behavior.

## Evidence and reproduction

```powershell
./tools/verify_framework.ps1 -Repeats 3
./tools/verify_editor_plugin.ps1
./tools/verify_distribution.ps1
./tools/verify_post_apoc_soak.ps1 -Seconds 1800
./tools/package_addon.ps1 -RequirePostApocSoak
```

The framework gate covers 713 tests / 4,710 assertions across 44 scripts. It
checks editor import, clean native termination, original/fantasy/post-apocalyptic
input smoke tests and complete repeated suites. The production regressions
exercise callback swaps, item transfers, partial ammo refusal, actual wall
interception during drops, scene/ownership changes while awaiting physics,
legacy corpse restore order and isolated puppet physics worlds.

The real-time soak runs live AI, ammo/reload decisions and player shots while
alternating streamed sectors. It scavenges corpses, saves/restores needs and
supplies, checks dead actors/currency, and resets the encounter periodically to
keep combat active. Samples record memory, nodes, objects and actor count.
After warm-up, the gate allows at most 32 MiB of static-memory growth and a
24-node variation budget for living/dead puppet/marker combinations. Actual
results, native exit codes and runtime hashes live in the reports; these limits
are release checks, not a claimed game-scale performance budget.

## Consuming-game release work

The profile does not certify thousands of NPCs, a 12 km² terrain, navigation
generated from an authored world, advanced cover/squad tactics, multiplayer,
console/mobile platforms, localization, accessibility, art/audio or game balance.
Define and measure those on the actual game. The addon has no mandatory terrain,
vehicle or weather implementation. Pin the engine/framework and retain upgrade
save fixtures rather than treating this baseline as a certification of every
possible post-apocalyptic game.
