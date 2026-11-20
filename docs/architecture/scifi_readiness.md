# Sci-fi / space-opera integration profile — 1.5.0

Target: single-player Windows, Godot 4.6.3, GUT 9.6.1 and PowerShell 7.
[Starward Relay](../../example/SCIFI_README.md) exercises shipboard energy combat,
suit survival and mission persistence over the generic framework.

| Contract | Evidence |
|---|---|
| Loadouts | Two owned item-backed energy guns, separate cell reserves, magazine/chamber conservation and condition through swapping/reload/restore. |
| Heat | Per-gun heat, delayed cooling, automatic-fire cancellation at 100, unlock at 35, finite coolant and canonical restored lock state. |
| Shields | Finite absorption, double ion shield drain, overflow to health, delayed regeneration, dead-owner and invincibility guards, saved recharge timers. |
| Suit | Local breach exposure, bounded oxygen, exact depletion/health timing, shield-bypassing asphyxiation, canisters and repair-controlled air recovery. |
| Mission | Powered reactor, cleared sentries, navigation chart, proximity-gated jump and once-only stores. |
| Lifecycle | Seven stable actor/item IDs through 100 airlocks, disposable puppets, compact cached navigation, world-cover beam blocking and actual sentry movement/fire. |
| Restore | Fresh-scene weapon, heat, shield/delay, oxygen, supply, death and mission state; restart and completed-save rewind. |
| Input/distribution | Actual keyboard/mouse playback from source and exported pack, alongside every earlier genre. |
| Endurance | Four separate real-time 30-minute genre reports, current runtime fingerprints, bounded memory/nodes and clean native exits. |

The complete suite covers **783 tests / 5,141 assertions across 47 scripts**.
The sci-fi scene contributes 24 tests / 131 assertions. Native editor lifecycle,
packed contents and input playback are additional gates.

`tools/package_addon.ps1 -RequireScifiSoak` implies the zombie, modern and
post-apocalyptic production gates, and also requires the current sci-fi report.
It embeds all four reports, current framework/editor/distribution evidence,
the source fingerprint and archive SHA-256 in its manifest. A short or stale
measurement cannot qualify as production evidence.

Sci-fi measurements/logs are under `.local/scifi_soak_logs`; each run uses a
fresh host under `.local/scifi_soak/run-*`. Keep runtime source fixed while
measuring. Create `.local/scifi_soak_logs/cancel.request` to cancel an owned run,
then remove it before the next run. Memory checks exclude the first minute,
cap final static growth at 32 MiB and allow 40 nodes for living/dead puppets.

The harness heals at phase boundaries and resets the operator shield for a
deliberate damage check. It does not establish difficulty. Shields and heat are
example policy, not new mandatory framework components. Firearm APIs retain
their pinned Beta tier. Ship navigation reuses the validated clearance-mask
compression strategy with an independent two-layout cache.
Snapshot assertions suspend encounter physics briefly to compare the saved
instant before cooling resumes. A regression verifies that loading just above
35 heat preserves the lock, and the next simulation step legitimately clears it.

The profile certifies a bounded shipboard graybox integration. It does not
certify flight/orbital/fleet or galaxy simulation, zero gravity, multiplayer,
other platforms/engines, large crowds, finished assets, accessibility or game
balance. Production consumers must validate those budgets and systems themselves.
