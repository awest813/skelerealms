# Fantasy readiness audit — 2026-11-17

This is the historical audit trail. The later
[1.1.0 production readiness contract](production_readiness.md) supersedes its
test totals and outstanding navigation/soak checks.

This pass reconciles the supplied November source audit with the current checkout
(`a5b6f8a` plus this working-tree change). It audits the cited repairs and the
custom spell path; it is not a full production certification or playtest.

## Playable integration follow-up — November 17

[The Ashen Ward](../../example/FANTASY_README.md) is now a playable two-room
fantasy encounter in `example/fantasy.tscn`, with sword/bow/magic attacks,
stamina/mana costs, blocking, enemy pursuit, death, atomic gold looting, room
streaming, disk saves and encounter restart. Content stays in the example;
the reusable framework changes stay in the addon scripts.

The integration audit also found and repaired overlapping streaming requests:
an older batch could finish after a newer origin request and overwrite its
mount decisions. `SKChunkManager` now versions origin requests, protects the
newest preload set from eviction and only mounts for the current request.
Requests for the same loading cell await the shared load; clearing origins or
disposing the stream prevents late loads from reactivating old content.
Four deterministic gated-source tests cover those asynchronous cases.

Current runtime verification:

- **612 tests / 4,172 assertions / 35 scripts, all passing; exit 0.**
- Current headless editor import exits 0 with no stderr diagnostics; the
  original example's travel/save/load smoke test reports 0 failures, exit 0.
- No leaked-instance or retained-resource warnings in the full run. The same
  38 built-in StringName shutdown diagnostics remain in verbose output.
- **1,000 streamed room transitions**, with a one-cell cache to force repeated
  eviction/reload, preserve a dead, looted actor and keep three persistent actors.
- **500 changed entities** restore their individual health and gold from disk.
- The example survives fresh-scene save restoration with bow condition,
  chambered arrow and inventory reserve intact.
- A rendered 1280×720 OpenGL preview was visually inspected for the arena,
  HUD, target and controls. This is visual QA, not a manual gameplay playtest.
- Logs: `.local/fantasy-ready-full.out` / `.err`; isolated example regression
  logs: `.local/fantasy-isolated-final.out` / `.err`.

The isolated example suite drains queued scene deletion before teardown. Its
scratch save slots are separate from the player-facing `fantasy_arena` slot.

## Reconciliation

The pasted audit predates the implemented Milestone 1 repairs and weapon layer.
The current source already has main-thread vigilance, stable enemy RefIDs,
strict save integrity and backup recovery, inventory ownership/transaction
checks, crafting rollback, and corrected chunk-loading documentation. Their
existing regressions are included in the full test run below. Reimplementing
those features or adding firearm-specific content is not needed for this pass.

## Findings fixed

| Priority | Finding | Repair |
|---|---|---|
| P1 | A scripted zero or negative vigilance interval can make the replacement tick loop run forever; stalls cause redundant catch-up decisions | Clamp the effective interval to 0.05 seconds and coalesce missed ticks into one current decision per frame |
| P1 | Spell raycasts ignore the `ignore_self` flag and discard actor hits after querying, hiding targets behind actor collision bodies | Exclude actor collision RIDs before ray/area queries; support an explicit actor collision root and normalize ray direction to preserve range |
| P1 | Spell queries can resume after the hand has unloaded or been freed | Check caster validity/tree membership before and after the physics wait; detach the previous caster when replacing a spell |
| P1 | World-object spell effects call nonexistent `SpellTargetObject.add_effect()` | Route through `apply_effect()`; safely ignore effects on legacy entity targets without their optional `EffectsComponent` |
| P2 | `Spell.process()` and `physics_process()` have no driver in `SpellHand` | Forward both callbacks while a spell is loaded; document input and cleanup ownership |

New regression coverage: ten spell tests in `test_spell_casting.gd` and two
vigilance tests in `test_audit_repairs.gd`. Spell tests exercise real Godot
collision queries, actor/sibling exclusions, range, unloading during a pending
query, missing casters, per-frame callbacks and world-object effect delivery.

## Initial spell hardening verification — November 16

- Godot 4.4.1, GUT 9.4.0, prepared `.local/example` host.
- Full framework run: **600 tests, 2,110 assertions, 33 scripts; all passed;
  process exit 0**. No leaked-instance or retained-resource warnings in the run.
- Headless editor import: exit 0 with no stderr diagnostics. Example travel/save/
  load smoke test: **0 failures, exit 0**; its intentional invalid-scene probe
  emits a missing-resource error.
- Verbose shutdown still prints 38 unclaimed built-in `StringName`s. This pass
  does not claim to have eliminated every engine diagnostic.
- Tests intentionally exercise invalid resources and rejected operations, so
  expected missing-cell errors and validation warnings appear in the log.
- Logs: `.local/fantasy-final.out` and `.local/fantasy-final.err` (local artifacts,
  not committed).

For restricted Windows environments, use a writable application-data directory
before launching Godot. In PowerShell, from the repository root:

```powershell
$env:APPDATA = Join-Path (Get-Location) '.local/appdata'
./tools/prepare_example.ps1 -GutPath '.local/gut/Gut-9.4.0/addons/gut'
```

The first runtime attempts without this override crashed before test execution;
using the writable directory resolved that launch issue. Do not mistake a
blocked `user://` path for a failed test assertion. The preparation/import and
GUT invocation commands are in [tests/README.md](../../tests/README.md).

## Remaining game readiness work

Use the [fantasy integration guide](../user%20guide/fantasy_games.md) to build a
small melee/bow/magic encounter, village quest, shop and dungeon. Existing
framework tests do not establish animation timing, controller feel, complete
screens, balanced spells, projectile arrows, or enjoyable enemy behavior.

The two-room 1,000-transition and 500-entity checks now pass. Large outdoor-world
navigation, navigation seams and a real-time 30-minute performance soak remain
unverified. The example uses simple pursuit and hitscan attack delivery; authored
animation timing, physical arrows, environmental gameplay, advanced enemy tactics
and complete fantasy game content still belong to the consuming game. Active
custom spells and game-owned projectiles need their own persistence/cleanup.
