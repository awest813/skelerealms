# Starlane Frontier — space travel, combat and ship fitting

A single-player arcade spaceflight example integrated with Skelerealms entities,
damage, streamed cells and schema-3 saves. Windows / Godot 4.6.3.

```powershell
./tools/prepare_example.ps1
./.local/godot-4.6.3/Godot_v4.6.3-stable_win64_console.exe --headless --path .local/example --editor --import
./.local/godot-4.6.3/Godot_v4.6.3-stable_win64_console.exe --path .local/example res://space.tscn
```

Start docked at Astra Anchorage with 450 credits. Buy modules or paint in the
hangar, then launch. Brake, open the chart and jump to the debris belt. Destroy
its two pirates, approach the derelict and recover the black box. Continue to
the relay, clear both pirates and activate it. Return through the belt to the
anchorage and dock slowly to claim the 250-credit contract. Flight remains
available after completion; rewards and salvage pay once per run.

| Controls | Action |
|---|---|
| W/S, A/D, R/F | Forward/reverse, lateral and vertical thrust |
| Mouse, Z/C | Pitch/yaw and roll |
| Shift, Space | Energy-consuming boost and braking |
| LMB | Energy cannon; hold for repeated shots |
| Q, RMB | Cycle target, fire guided missile after one second of clear lock |
| M, J | Connected route chart, cancel charging jump |
| E | Launch, dock or interact within mission proximity |
| H | Hangar while docked |
| F5/F9, Enter | Save/load, restart the whole run |
| Escape | Close overlay, then pause; focus loss also pauses |

Shields absorb damage and recharge after four seconds without hits. Hull damage
requires paid repair. Cannons and boost share reactor energy; missiles are a
finite six-round pool. Solid rocks, station structures and ships block beams,
locks and swept missiles. High-speed impacts damage your ship.

Jumps require a directly connected route, speed at most 15, sufficient fuel and
no living pirate within 350 metres. Charging takes 2.5 seconds. Damage, approach
by a hostile or J cancels it without charging fuel. Successful arrival commits
fuel once; a failed cell mount returns to the prior sector. Dock within 35 metres
of the anchorage at speed at most 8. Each sector has a 1,400-metre flight boundary.
Fuel is finite: use the route costs when planning, refuel at home, and preserve
a save before a long detour. F9 or Enter recovers a stranded/destroyed run.

The hangar contains nine modules across engine, weapon, shield and hull slots.
The 14-unit power budget prevents fitting every high-power option together.
Mass affects cruise speed, boost and acceleration. Purchasing charges only the
first time; owned modules can be refitted without another fee. Fits preserve
existing damage and resource pools. Hull repairs, refuelling and missile rearming
charge credits. Four paint options and reinforced hull/heavy gun geometry update
the actual ship model. The UI displays derived stats and purchase failures.

The `starlane_frontier` save slot includes ownership, fit, paint, credits, ship
pose/velocity, hull/shields/recharge, energy, fuel, missiles/cooldowns, sector,
charging travel, pirate damage/deaths and mission/reward flags. Loading clears
held input, target locks and transient projectiles. The initial snapshot restores
the complete run on Enter. Old Flight Lab prototype saves use a separate format.

`scripts/space/` provides optional `ShipModuleDefinition`, `StarshipLoadout`,
`StarshipComponent` and `StarshipMissile`. Ships use `DamageableComponent` and
`CombatantComponent` without humanoid vitals or character locomotion. The catalog,
balance, AI, routes and contract are example policy. Stars use a shared MultiMesh;
only the current sector has scenery and pirate puppets, over five stable actors.

Run `tools/verify_framework.ps1` for regressions and real input playback;
`tools/verify_space_soak.ps1 -Seconds 1800` exercises repeated live combat, fitting,
jumps, services, contracts, saves, death rewind and restart. The exported example
pack runs `res://space.tscn` and includes the input harness, excluding soak scripts.
See [release scope](../docs/architecture/space_readiness.md).

This bounded graybox does not implement orbital mechanics, fleet command,
multiplayer, seamless planets, a galaxy economy or finished art/audio. The
independent [Flight Lab](../flight_sandbox/README.md) remains a separate prototype.
