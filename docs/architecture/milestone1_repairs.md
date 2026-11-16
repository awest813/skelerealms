# Milestone 1 — Stability and correctness repairs

Implemented against Godot 4.4.1 and GUT 9.4.0, 2026-11-15. This pass acts on the
November 2026 source audit. It fixes the audit's P0/P1/P2 code findings, adds 40
regression tests, and localizes the long-standing shutdown crash. It is a
source-and-runtime pass: the full GUT suite was executed (not a static review).

## Result

- **488 tests passing / 1,742 assertions** (448 pre-existing + 40 new), zero failures.
- New coverage: `tests/test_audit_repairs.gd`.
- **The framework test process now exits cleanly (exit code 0).** The long-standing
  shutdown access violation was root-caused to a cyclic global-class reference in
  the behaviour-tree bases and fixed (see below).

## P0 — NPC vigilance no longer uses a worker thread

`scripts/ai/Modules/default_threat_response.gd`

- Removed `vigilant_thread` / `pull_out_of_thread` and the `while true` busy-loop
  that read NPC/entity/world state from a `Thread`. Vigilance is now a
  main-thread state machine driven by `_process`, with a configurable
  `vigilance_interval` (default 0.15 s). Scene-tree and gameplay state are only
  touched on the main thread.
- `_add_enemy()` now stores **stable entity RefIDs (`StringName`)** consistently.
  Previously one branch appended the entity object while another seeded the list
  with a name, corrupting GOAP memory. This matches `default_crime_report.gd`.
- Hardened null paths: `_aggress()` ignores a missing attacker, the `hit_by`
  hookup guards a missing manager, and perception-memory reads use `.get()`.

`scripts/components/npc_component.gd`

- **`ai_modules` was never assigned**, so `_exit_tree()` never ran any module's
  `_clean_up()` (the vigilance thread was never joined). It is now populated in
  `_ready()`.
- `determine_opinion_of()` returns neutral for an unknown entity instead of
  dereferencing null.

## P1 — Save integrity is enforced

`scripts/system/save_system.gd`

- New `strict_integrity` export (**default true**): a checksum mismatch now
  rejects the snapshot instead of silently restoring inconsistent data. Set
  false for the legacy warn-and-continue behavior.
- New `save_corrupted(path)` signal for explicit reporting.
- **Backup recovery:** `save()` keeps the previous *known-good* save as
  `<slot>.dat.bak` (only if it still passes integrity, so corruption never
  overwrites a good backup). `load_game()` falls back to the backup when the
  primary is missing, unparseable, or corrupt.
- **Slot-name validation** on `save()`/`load_slot()` (letters, digits, `_`, `-`;
  no path separators). `list_saves()` now returns only completed `.dat` slots.
- Checksum validation is **indent-setting independent**: it accepts both the
  compact and tab-indented serializations the saver has ever produced, so
  toggling `skelerealms/savegame_indents` cannot invalidate an intact save.

`scripts/system/game_info.gd`

- Fixed a runtime crash in `reset_data()`: assigning an untyped `Dictionary` to
  the typed `world_time: Dictionary[StringName, int]`. Now uses `.assign()`.
  This was hit whenever a snapshot without GameInfo data was restored.

## P1 — Inventory / equipment / item transactions

`scripts/components/inventory_component.gd`

- `add_money()` / `remove_money()` **reject negative amounts**; `remove_money()`
  also rejects overdrafts (no silent clamp). Both return `bool`.
- `add_to_inventory()` rejects duplicate RefIDs and keeps the item's
  `contained_inventory` pointer consistent with the array.
- New atomic `transfer_item_to()` and `transfer_money_to()` with validation and
  rollback.

`scripts/components/equipment_component.gd`

- `equip()` now validates **ownership**: an actor with an `InventoryComponent`
  may only equip items it holds. Actors without an inventory (default gear) are
  exempt.

`scripts/components/item_component.gd`

- `move_to_inventory()` validates the destination before committing and drops
  the item rather than losing it on an invalid target; removed unguarded
  null-chains. `drop()` guards a missing container/puppet spawner.

`scripts/barter/barter.gd`

- `accept_barter()` moves money with the new **sign-aware atomic transfers**
  (it previously relied on passing negative amounts to `add_money`/`remove_money`).

## P1 — Crafting is transactional; missing `create_entity` implemented

`scripts/entities/entity_manager.gd`

- **Implemented `SKEntityManager.create_entity(form_id)`** — it was *called* by
  the crafting station but did not exist, so every craft errored after consuming
  ingredients. It resolves the form's disk asset, loads the scene, and returns
  the new RefID (or `&""` on failure).
- Fixed `add_entity()` calling `generate()` inside the ID-collision loop.

`scripts/crafting/sk_crafting_station.gd`

- `craft()` is now **transactional**: it validates the output (manager present,
  output form registered, count > 0) *before* consuming ingredients, and rolls
  back consumed ingredients and any partial outputs on failure. Materials are
  never lost to a failed craft.

## P2 — Documentation corrected

- `docs/user guide/chunk_loading.md`: rewritten to the real API —
  `load_concurrency` (not `max_concurrent_loads`), `SKChunkSource.load_chunk` /
  `SKChunkAdapter.mount(SKChunk)` signatures, the single `chunk_event(type, chunk)`
  signal and its event types, `world_to_chunk_coords`, and removal of the
  non-existent `scene_root` / `chunk_to_world`.
- `ROADMAP.md`: removed the duplicated `PerkSystem` row.

## Shutdown crash — root-caused and FIXED

The audit's "resource leaks and crashes during shutdown" is now resolved: the
full suite exits **0** (stable across repeated runs), with all 488 tests passing.

### Diagnosis

- The **real process exit code** was `-1073741819` (`0xC0000005`, Windows
  **access violation**) during final resource cleanup *after* all tests passed.
  Earlier "exit code 1" readings were a PowerShell stderr-piping artifact; read
  the true code with the console executable
  (`Godot_v4.4.1-stable_win64_console.exe`) via `Start-Process -PassThru`.
- **Bisection** (subset test dirs run *sequentially* — concurrent Godot instances
  on one project corrupt the result) isolated the trigger to
  `test_behaviour_tree.gd`, then to merely *referencing the global class
  `SKBTDecorator`* (or any subclass) as a type.
- Minimal global-class probes showed the trigger is **not** the member type or
  the base class, but a **compile-time reference cycle between two global
  classes**: `SKBTComposite._get_configuration_warnings` referenced
  `SKBTDecorator`, and `SKBTDecorator._get_configuration_warnings` referenced
  `SKBTComposite`. Godot 4.4.1 mishandles this cyclic global-class dependency at
  teardown, leaking ~105 `GDScript` + 43 `RefCounted` + 23 `GDScriptNativeClass`
  instances and then use-after-freeing.

### Fix

`scripts/ai/behaviour_tree/sk_bt_composite.gd` and `sk_bt_decorator.gd`

- Both `_get_configuration_warnings()` now check `get_parent() is SKBTNode or
  get_parent() is SKBTRoot` instead of naming each other. `SKBTNode` is the common
  base of composites/decorators, so this **breaks the cycle** while preserving
  (and slightly generalizing) the editor placement validation. It is an
  editor-only change; runtime behaviour is unaffected.
- Result: exit code **0**, retained resources dropped from 124 → 7, and the
  access violation is gone.

### Shutdown hygiene — fully clean

Retained resources fell **124 → 0** and run orphans **19 → 0**. Beyond the crash fix:

- `test_progression`, `test_companions`, `test_ai_packages` save/load round-trips
  now `autofree()` their temporary component.
- `tools/schedule_box.gd` no longer leaks the placeholder `ScheduleEvent` node
  (+ its two `Timestamp`s) that `_ready()` created before `edit()` replaced it.
  It is now freed on replacement and on `_exit_tree`, and the schedule-editor
  tests release their scratch events in `after_each`.
- `CellChunkSource.load_chunk()` and `WorldLoader._process()` now **drain the
  threaded request** when a load reaches a terminal failed/invalid status.
  Without that, Godot keeps the failed load task alive and leaks a `RefCounted`
  per failure.

The suite now exits with exit code **0**, **no leaked instances**, and **no
retained resources**. Do **not** run multiple Godot instances against the same
`.local/example` project concurrently — they share the `.godot` cache and
`user://` data and produce spurious crashes.

## Reproducing

```powershell
./tools/prepare_example.ps1 -GutPath '<GUT checkout>/addons/gut'
# True exit code (console subsystem):
$p = Start-Process -FilePath '.local/godot/Godot_v4.4.1-stable_win64_console.exe' `
  -ArgumentList '--headless','--path','.local/example','-s','addons/gut/gut_cmdln.gd','-gdir=res://tests','-gexit' `
  -Wait -PassThru -NoNewWindow
$p.ExitCode   # 0 = clean; -1073741819 = the shutdown access violation
```
