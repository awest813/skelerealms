# FPS Player Controller

This guide explains how to wire Skelerealms' **FPS player puppet** into your project.

## Overview

Skelerealms separates player data (the `SKEntity` + components) from the physical in-scene representation (the *puppet*). The `FPSPlayerPuppet` script drives a first-person `CharacterBody3D` that is spawned by `PuppetSpawnerComponent` and connected to the player entity automatically.

```
PlayerEntity (SKEntity)
├── PlayerComponent         — entity sync, damage routing
├── PuppetSpawnerComponent  — spawns/despawns the puppet
│   └── FPSPuppet.tscn      ← your CharacterBody3D scene
├── TeleportComponent       — world-to-world teleport
├── VitalsComponent         — health, stamina, magicka
├── DamageableComponent     — receives DamageInfo events
└── InventoryComponent      — carried items and currency
```

---

## 1. Create the player entity

Use **`player_entity_template.tscn`** as your starting point. Duplicate it into `res://entities/` and rename it (e.g. `player.tscn`). The entity name becomes the player's RefID (`"Player"` by convention).

Set the entity's `world` property to the world the player starts in, and `position` to the spawn point.

---

## 2. Build the FPS puppet scene

Create a new scene with a **`CharacterBody3D`** root. Then add:

| Child node | Type | Required? | Notes |
|---|---|---|---|
| `Camera3D` | `Camera3D` | **Yes** | Name it `Camera3D` or set the path export |
| `StandingCollisionShape` | `CollisionShape3D` | **Yes** | Capsule shape for standing |
| `CrouchingCollisionShape` | `CollisionShape3D` | Optional | Shorter capsule for crouching |
| `SKFootstepPlayer` | `SKFootstepPlayer` | Optional | Surface-aware footstep audio |

Attach **`res://addons/skelerealms/scripts/puppets/fps_player_puppet.gd`** to the root node.

### Required input actions

Add these to your project's **Input Map** (Project → Project Settings → Input Map):

| Action | Suggested key |
|---|---|
| `move_forward` | W |
| `move_back` | S |
| `move_left` | A |
| `move_right` | D |
| `jump` | Space |
| `sprint` | Left Shift |
| `crouch` | Left Ctrl |
| `interact` | E |
| `look_left`, `look_right`, `look_up`, `look_down` *(optional)* | Right stick |

---

## 3. Attach the puppet to the entity

1. Save your puppet scene (e.g. `res://puppets/fps_puppet.tscn`).
2. Open `player.tscn`.
3. Select `PuppetSpawnerComponent`.
4. Instance `fps_puppet.tscn` as a child of `PuppetSpawnerComponent`. The component treats this child as the pre-built puppet for when the entity is in-scene.

---

## 4. HUD integration (optional)

The puppet will call `show_interaction_prompt`, `hide_interaction_prompt`, and `set_crosshair_state` on whatever node is assigned to its **HUD Path** export — as long as that node responds to those methods.

Assign the path to your `SKHUDShell` subclass in the Inspector, or leave it blank to skip HUD updates.

---

## 5. Stamina during sprinting

`FPSPlayerPuppet` reads the `VitalsComponent` from the parent entity and drains
`moxie` (stamina) while the player sprints: only when actually moving on the
ground, so holding Shift while standing or jumping costs nothing. Tune
**Sprint Moxie Drain** (units/second; `0` disables) and **Jump Moxie Cost**
(`0` = free jumps). The `sprint_cost` perk stat scales both.

Running out of stamina makes the player *winded*: `VitalsComponent.is_winded`
stays true until stamina climbs back to `exhaustion_recovery` (default 25%)
of its maximum. The puppet will not sprint or jump while winded, so sprint does
not stutter on and off at an empty bar. `exhausted` emits once per exhaustion.

`VitalsComponent` regeneration:

| Export | Default | Description |
|---|---|---|
| `moxie_recharge_rate` / `will_recharge_rate` | 2 / 1 | Units per second. The `moxie_regen` / `will_regen` perk stats scale them. |
| `moxie_regen_delay` / `will_regen_delay` | 0.75 / 0 | Seconds after a spend before regeneration starts. |
| `exhaustion_recovery` | 0.25 | Fraction of max stamina that clears `is_winded`. |

Use `vitals.spend_moxie(cost)` for dodges, power attacks and other stamina
actions: it refuses (and spends nothing) when winded or short. The dead do not
regenerate.

## Camera

The puppet owns pitch and applies camera feel on top of the player's look:

| Export | Default | Description |
|---|---|---|
| `mouse_sensitivity`, `invert_y` | 0.25, off | Degrees per pixel. Mouse up looks up unless inverted. |
| `max_pitch_degrees` | 89 | Pitch clamp. |
| `stick_look_speed` | 160 | Degrees/second at full stick, read from `look_left/right/up/down` actions when the Input Map has them. |
| `ads_sensitivity_multiplier` | 0.65 | Look sensitivity fully aimed. |
| `base_fov`, `sprint_fov_boost` | camera FOV, 6 | Sprinting widens the view (not while aimed). |
| `recoil_kick_degrees`, `recoil_return_speed` | 1.2, 9 | View climb per unit of weapon recoil, and how fast it settles. |
| `damage_shake` | 1.5 | Screen shake from losing a full health bar at once (scaled by the hit). |
| `camera_feel_enabled` | on | Off leaves the camera exactly where the look puts it. |

Give the puppet your `WeaponController` so shots kick the view and ADS zooms it
(by the weapon's `ads_fov_multiplier`):

```gdscript
puppet.weapon_controller = controller
puppet.add_trauma(0.6)                  # explosion
puppet.set_look(saved_yaw, saved_pitch) # restoring a save; clears recoil/shake
var pitch := puppet.get_look_pitch()    # save this, not camera.rotation.x
```

Recoil is applied on the next frame, so the shot being fired leaves along the
current aim; later shots follow the climb until it settles. Shake uses the
camera's `h_offset`/`v_offset`, which move the picture without turning the
camera, so it never disturbs aim. If a script turns the camera directly
(`look_at`, an old loader writing `rotation.x`), the puppet adopts it as the
new look: yaw moves onto the body and the view does not jump.
`SKCameraFeel` holds the recoil/shake/FOV math on its own for custom
controllers.

## 6. Footstep audio

Add an `SKFootstepPlayer` node as a child of your puppet. Then:

1. Add `AudioStreamPlayer3D` children to it, named after your surface groups (e.g. `stone`, `wood`, `grass`). Assign an `AudioStreamRandomizer` stream to each one with your sound files.
2. Add the `AudioStreamPlayer3D` named `default` as the fallback.
3. In your floors/terrain physics bodies, add matching **groups** (e.g. add group `stone` to your stone `StaticBody3D`).
4. Call `$SKFootstepPlayer.play_footstep()` from your puppet's movement logic on each step.

The simplest integration is a timer inside `_physics_process`:

```gdscript
var _footstep_timer: float = 0.0

func _physics_process(delta: float) -> void:
    # ... existing puppet physics ...
    
    if is_on_floor() and velocity.length() > 0.5:
        _footstep_timer -= delta
        if _footstep_timer <= 0.0:
            var interval := 0.3 if _is_sprinting else 0.6
            _footstep_timer = interval
            var fs := get_node_or_null("SKFootstepPlayer") as SKFootstepPlayer
            if fs:
                if _is_sprinting:
                    fs.play_footstep_sprint()
                elif _is_crouching:
                    fs.play_footstep_crouch()
                else:
                    fs.play_footstep()
```

---

## 7. World transitions

`TeleportComponent.teleport(world, position)` moves the entity to another world and fires the `teleporting` signal. `PlayerComponent` listens for this and calls `WorldLoader.load_world()` + sets the puppet position. The existing `Door` world-object handles the handoff automatically for scene-transition doors.

## AI hearing

Add an `AudioEventEmitter` to the scene and attach `PerceptionEars` to each
listener. Use matching `world_id` values when logical worlds share a viewport.
For example, call `emit_noise_at(hit_position, 12.0, &"lure")` at a lure's
landing point. Connect `noise_heard` to a reaction that uses the supplied
world-space position. Last Light investigates that position while Aeternum
uses gunshot events to wake dormant Husks.

Hearing uses distance within one physics world. Attach listeners to streamed
puppets so they leave the listener group when their cells unload. The game
decides which events trigger a reaction, and owns any investigation state it
needs to save. To make footsteps audible to AI, assign a `noise_emitter` to
`SKFootstepPlayer` and set its walk, sprint, and crouch noise radii.
