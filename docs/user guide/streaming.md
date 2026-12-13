# World Streaming

Exteriors stream; interiors load. A `WorldspaceDefinition` cuts an outdoor
area into a grid of `CellDefinition` squares that mount and unmount around
the player through the hardened `SKChunkManager` pipeline (radii, workers,
retries, LRU). Interiors stay door-loaded through `WorldLoader` — the cell
source skips interior cells and wilderness gaps mount as no-ops.

## Authoring cells

Each cell names a scene and a grid position. With cell size S, grid `(x, y)`
covers `[x*S, (x+1)*S)` by `[y*S, (y+1)*S)` on the XZ plane. **Author cell
content around the cell center** — the adapter places it at
`((x+0.5)*S, 0, (y+0.5)*S)` automatically. Keep cells small enough to
instantiate without hitches; the manager preloads ahead within
`preload_radius`.

```gdscript
var streamer := CellStreamer.new()
add_child(streamer)
streamer.start(preload("res://worlds/tundra.tres"))
await streamer.update_origin(player.global_position)  # call as the player moves
await streamer.stop_and_wait()  # cancel/join jobs before freeing the owner
```

Entering a worldspace applies its `actor_fade_distance` (and refreshes every
entity's cached value); leaving restores the previous one. Neighboring cells
load ahead inside the preload radius; only the active radius mounts.

Payload contract, for custom sources: the manager treats `null` as load
**error** (retried, then reported). Return `{}` for intentional emptiness.

## Player tracking, failures and shutdown

`start(space)` returns false for an invalid definition and retains an existing
stream. For ordinary walking or vehicle movement, optionally assign:

```gdscript
streamer.origin_node = player
streamer.origin_poll_interval = 0.1
streamer.origin_update_distance = 4.0
```

This checks movement on the main thread and coalesces automatic work while a
refresh is pending. Cell changes refresh even below the movement threshold. The
`origin_updated(position)` signal reports a completed automatic refresh; inspect
`get_diagnostics()` for `loading`, `mounted`, `loaded`, `failed` and
`automatic_update_pending`. Call `retry_failed_cells()` to clear exhausted
failures before an explicit refresh (or let automatic tracking retry).

For teleports, explicitly await `update_origin()` and keep actor movement disabled
until ground/collision has been mounted and synchronized with the physics server.
Overlapping updates preserve the newest request's mount decisions. Requests
needing the same in-flight scene wait for shared work instead of resuming early.

`stop()` cancels and disposes immediately. Before explicitly freeing a streamed
world or closing a game, prefer `await stop_and_wait()` while the owner remains in
the tree. The resource job registry also joins abandoned requests during global
shutdown. Workers load resources; all mounting, entity access and gameplay remain
on the main thread. Avoid game/scene-tree side effects in resource constructors.

## Door-loaded worlds

`WorldLoader` uses the same job service for door-loaded worlds.

- **Progress**: `load_progress_updated(percent)` reports real progress from
  the engine's threaded loader. Loading covers 0–90 %; instancing the world
  takes it to 100 %. The value never goes backwards. The old misspelt
  `load_scene_progess_updated` still fires with the same values.
- **Lifecycle**:
  - `world_unloading(world_id)` fires while the old world is still in the
    tree, so you can save or detach from it.
  - `world_changed(previous, current)` fires once the new world is live.
  - `get_active_world()` and `is_world_active(id)` query the current world.
- **Preloading**: `preload_world(id)` starts loading a world in the
  background so walking through a door later commits almost at once.
  - Doors do this themselves with `preload_destination = true`.
  - At most `max_preloaded_worlds` (2) stay warm; the oldest is dropped
    first.
  - `is_world_preloaded(id)` reports whether one is ready, and
    `release_preloads()` frees them.
- **Same-world travel**: a player teleport into the world already loaded (a
  door within a building, a scripted warp) moves the player at once. It no
  longer reloads the world.
- **Arrival facing**:
  - `TeleportComponent.teleport(world, position, facing)` takes an optional
    facing, as a `Quaternion` or as Euler angles like `DoorInstance.rotation`.
  - Doors pass their destination's rotation. Players now face the authored
    way too; before, only NPCs did.
  - Puppets with a `set_look(yaw, pitch)` method (the FPS player puppet) are
    turned through it.
  - `PlayerComponent.arrived(world, position)` fires when the player lands.

`SKEntityManager.prefetch(ids)` warms entity scenes the same way. A later
`get_entity` or `create_entity` for those ids then uses the loaded scene
instead of reading from disk.

## Verify world

`WorldValidator` runs the Creation-Kit-style checks headless — editor
tooling and content tests drive the same calls:

- `validate_doors(root, worlds)`: every `Door` needs a destination world
  present in the worlds map (same shape as `WorldLoader.world_paths`).
- `validate_cells(worldspace)` / `WorldspaceDefinition.validate()`:
  duplicate ids, grid collisions, missing scenes, bad entry/radii/sizes.
- `check_budgets(root, {max_meshes, max_lights})`: content counts vs limits.
- `validate_world(...)`: all three suites at once.
