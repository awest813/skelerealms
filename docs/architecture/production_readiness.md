# Production readiness contract — 1.6.0

This release provides a validated framework baseline for **single-player fantasy
and post-apocalyptic/modern/zombie/sci-fi RPGs on Windows with Godot 4.7.2**. Tests use **GUT 9.6.1** and PowerShell 7.
The plugin supplies systems and contracts; game content, platform certification,
art, input feel, animation and large-world budgets belong to the consuming game.

The [API stability tiers](api_stability.md) still apply. Beta interfaces may be
used in production when pinned to a tested version; pin the framework and engine
instead of silently updating either beneath a shipped save format.

## Release gates

| Gate | Required evidence |
|---|---|
| Import | Headless editor import exits 0 with no script failures |
| Editor lifecycle | Setup on a project without autoloads, clean first import with calendar defaults, and 10 real disable/re-enable checks that preserve authored settings |
| Framework | 829 tests / 5,459 assertions, all passing in repeated complete runs |
| Diagnostics | Actual process exit 0; no script errors, leaked instances or retained-resource warnings |
| Legacy example | Travel/save/load smoke reports 0 failures |
| Player input | Keyboard/mouse playback exercises selection, attacks, block, movement, travel and save/load |
| Fantasy combat | Sword, physical arrows, magic, resource costs, block, death, loot and restart regressions |
| Firearms | Item-specific ammunition/condition, callback-safe shots/reloads, valid definitions, dead-owner and resource-cost guards |
| Post-apocalyptic integration | Finite-ammo raiders, cover, scavenge/extraction, needs and supplies, pause/focus loss, fresh-scene saves |
| Modern integration | Two item-backed guns, automatic/burst/semi fire, finite armor, intel, civilian escort/failure, extraction proximity and fresh-scene restore |
| Zombie integration | Bounded melee hordes, sound/sight pursuit, bite infection, finite treatment/noisemakers, medical samples, one-time reinforcements, timed evacuation and fresh-scene restore |
| Sci-fi integration | Owned energy guns, per-gun heat/overheat, ion/shield absorption and recharge, oxygen/breach exposure, reactor/chart/jump, sentry navigation and fresh-scene restore |
| Spaceflight integration | Six-axis arcade flight, collision damage, beams/guided missiles, interrupted connected jumps, fuel commitment, paid module/paint fitting and fresh-scene ship restore |
| Persistence | 500 changed actors, fresh-scene weapon restore, effect timers, deletion history and earlier-slot restoration |
| Streaming | 1,000 room transitions with eviction; out-of-order loads, shared requests and explicit draining |
| Navigation | Real agent crosses adjacent streamed regions; navigation disappears on unload and reconnects on return |
| Commerce | Ownership, replacement signals, equipped transfers, refusal rollback, duplicate references and reentrant barter |
| Post-apocalyptic soak | Real-time 30-minute combat/stream/save/needs/restart run, bounded memory/nodes, exact runtime fingerprint, exit 0 |
| Modern soak | Real-time 30-minute loadout/combat/armor/escort/extraction/rewind run with bounded memory/nodes and an exact runtime fingerprint |
| Zombie soak | Real-time 30-minute horde/noise/infection/samples/reinforcement/evacuation/rewind run with bounded memory/nodes and an exact runtime fingerprint |
| Sci-fi soak | Real-time 30-minute heat/shield/suit/reactor/chart/jump/rewind run with bounded memory/nodes and an exact runtime fingerprint |
| Spaceflight soak | Real-time 30-minute flight/combat/fitting/travel/contract/service/rewind run with bounded memory/nodes and an exact runtime fingerprint |
| Distribution | Packaged runtime check and a source-fingerprinted addon archive with license and SHA-256 manifest |

The console logs intentionally contain expected validation errors from negative
tests. GUT 9.6.1 explicitly asserts these expected diagnostics. Unexpected script
errors and persistent engine-object leaks fail the external gate even if GUT
reports passing assertions. A bounded post-run hook drains queued deletion and
navigation/physics synchronization; it neither frees unknown orphans nor hides
diagnostics.

Run from the repository root with the pinned dependencies under `.local`:

```powershell
./tools/verify_framework.ps1 -Repeats 3
./tools/verify_editor_plugin.ps1
./tools/verify_distribution.ps1
./tools/verify_post_apoc_soak.ps1 -Seconds 1800
./tools/verify_modern_soak.ps1 -Seconds 1800
./tools/verify_zombie_soak.ps1 -Seconds 1800
./tools/verify_scifi_soak.ps1 -Seconds 1800
./tools/verify_space_soak.ps1 -Seconds 1800
./tools/package_addon.ps1 -RequireSpaceSoak
```

The verifiers use fresh hosts, separate application-data directories, a process
timeout, and a lock to prevent concurrent verifier runs. It records a source
fingerprint before running and rejects a source change during validation.
`package_addon.ps1` refuses a failed or stale report, verifies every archive entry
and missing-file coverage against its staged source, and includes the MIT license.
With `-RequirePostApocSoak`, it also refuses a missing, short, failed or stale
runtime soak, editor lifecycle report or distribution report, and embeds those
reports in the archive manifest. Distribution checks inspect the packed license,
exclude verification harnesses and run the baseline plus all five genre examples
from the actual pack. `-RequireModernSoak` additionally requires the current
30-minute modern report and includes it in the manifest.
`-RequireZombieSoak` additionally requires the current 30-minute zombie report
and includes it in the manifest. Its controlled harness conditions and limits
are specified in the [zombie profile](zombie_readiness.md).
`-RequireScifiSoak` also requires and embeds the current 30-minute sci-fi report;
see the [sci-fi profile](scifi_readiness.md) for shipboard scope and harness controls.
It creates local
artifacts under `.local/releases`; publishing them is a separate release action.

Keep the runtime source fixed during the soak. The runner verifies its manifest,
duration, failure list, actual process exit and diagnostics before accepting it.
The fixed log-directory lock prevents overlapping invocations; each run uses a
fresh host/cache under `.local/post_apoc_soak/run-*`. Reports and engine logs are
under `.local/post_apoc_soak_logs`. To cancel an owned run, create
`.local/post_apoc_soak_logs/cancel.request`; remove that file before another run.

The earlier fantasy soak can also be repeated separately. Keep its runtime source fixed
until it finishes; record its engine output and require a complete report with
an empty `failures` array and process exit 0:

```powershell
./tools/prepare_example.ps1 -OutputPath '.local/fantasy_soak'
$env:APPDATA = Join-Path (Get-Location) '.local/fantasy_soak_appdata'
$engine = './.local/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe'
& $engine --headless --path .local/fantasy_soak --editor --import
& $engine --headless --path .local/fantasy_soak -s fantasy_soak.gd -- --duration=1800
```

The report is `.local/fantasy_soak/soak-report.json`. Memory/node growth checks
exclude first-minute warm-up. The release evidence also records SHA-256 hashes
of the measured runtime and includes that manifest's hash in the soak report.

## Runtime contracts hardened in this release

**Persistence:** save schema 3 distinguishes permanent deletion from cache
eviction. Selecting a slot replaces its tombstones, so reloading an earlier slot
can restore consumed items. Later non-unique loot is removed when rewinding a
save. In-memory snapshots do not retain live inventory dictionaries.

**Magic:** status-effect IDs, timer state and custom runtime data persist.
Restoring an effect uses a separate restore hook instead of applying a buff a
second time. Spell helpers exclude actor collisions before querying, handle a
freed/unloaded caster and route legacy world-object effects correctly.

**Combat:** actions reject invalid timings/costs, state machines reject dead
actors, repeated death/initialization is idempotent, and load reconciliation
cancels transient attacks, clears temporary block/parry/invulnerability and
derives living/dead/staggered state from saved components. Continuous projectile
sweeps prevent arrows tunnelling through thin targets.

**Items:** equipping from an inventory requires ownership. Replacing a slot
notifies the previous item. Removing/transferring an equipped item clears gear
and its item-backed weapon. Failed transfers and trades restore items, money,
equipment and weapon state. Transactions reject duplicate/foreign references
and invalid price modifiers, and guard against committing again from callbacks.
Publish quest/reward side effects from successful craft/trade completion, not
from intermediate inventory presentation signals.

**Firearms:** weapon definitions reject nonfinite and negative handling/timing
data and invalid actions. Dead owners cannot fire/reload. Item-backed weapons
retain magazine/chamber/condition on swaps, drops and ownership transfers;
reserve ammunition belongs only to the current owner's inventory. Released shots
capture damage, condition, source and presentation before callbacks. Reentrant
shot callbacks cannot recursively fire; reload callbacks that change ownership
or equipment refund the original reserve. Controller input/aim transients reset
on load, relink, unequip and death. See the
[post-apocalyptic readiness profile](post_apoc_readiness.md) for integration rules.

**Survival and loot:** need snapshots are isolated, threshold bookkeeping restores
silently and callbacks can mutate definitions safely. Ammo transfers roll back
refused or partial acceptance. Item drops query the owner's physics world and
cancel stale continuations after a transfer/load; a disappearing puppet does not
invalidate the drop. Deferred legacy corpse loot checks death after every
component has restored, independent of component order.

**Save feedback:** `SaveSystem.save()` returns true only after committing the
new slot. The examples and pause menu report failure without claiming a save
succeeded. Disk-failure tests prove the previous slot remains unchanged.

**Editor lifecycle:** autoloads are registered only when absent. Plugin enable
sets missing defaults without overwriting authored values, and disable retains
game configuration. Custom autoload overrides are not removed on teardown.
The internal migration version matches `plugin.cfg`. Cold import/export with the
enabled plugin is part of distribution verification; retries do not waive errors.

**World lifecycle:** scene requests are coalesced by canonical path/UID and run
as tracked worker-pool resource loads. Only scene mounting and gameplay state run
on the main thread. Cached scenes need no new job, every job is joined, and the
global service drains abandoned requests at shutdown. `CellStreamer.stop_and_wait()`
is the preferred explicit world-unload path. Optional origin tracking and loading
diagnostics are available without forcing a particular terrain system.

## Engine and game limits

The older Godot 4.4.1 host exposed intermittent editor/export cleanup crashes;
it is retained as historical verification, not the production release target.
The initial loader also exposed zero-reference engine-object diagnostics during
repeated requests. The tracked/coalesced loader removes those failure paths from
the verified release workflow. Related upstream resource-loader reports are
[Godot issue 120661](https://github.com/godotengine/godot/issues/120661) and
[PR 121025](https://github.com/godotengine/godot/pull/121025); their reported engine
versions differ, so they are context rather than proof of this checkout's exact
native failure mechanism.

The two-sector/room soaks and 500-actor snapshot establish bounded integration cases.
They do not establish the budget for a 12 km² terrain world, complex authored
navigation, thousands of active NPCs, multiplayer, consoles, mobile devices or
other engine versions. Test those as consuming-game release targets. The
[Ashen Ward example](../../example/FANTASY_README.md) uses graybox presentation,
simple enemy pursuit and immediate attack timing; it demonstrates the framework
contracts rather than a finished commercial game's content.
The [Dead Signal example](../../example/POST_APOC_README.md) likewise uses
prototype presentation and direct pursuit; it is not an authored game's AI,
animation, audio, terrain, economy or balance certification.
The [Clear Line example](../../example/MODERN_README.md) demonstrates item-backed
loadouts and civilian escort, with the same presentation/navigation limits. See
the [modern profile](modern_readiness.md) for its bounded soak conditions.

Local reports and artifacts are under `.local/verification_logs`,
`.local/post_apoc_soak_logs`, `.local/fantasy_release_soak` and `.local/releases`. The source fingerprint and
soak runtime hash list tie those results to their measured inputs; logs from
earlier overlapping diagnostic runs are excluded from release evidence.
