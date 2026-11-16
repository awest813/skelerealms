# Chunk Loading

Skelerealms includes a generic, engine-agnostic chunk loading system under
`scripts/chunks/`.  It manages a grid of independently loadable world tiles
(chunks) around one or more origins (e.g. the player), with async loading,
LRU eviction, and cancellation support.

---

## Class overview

| Class | File | Role |
|---|---|---|
| `SKChunkManager` | `sk_chunk_manager.gd` | Central manager. Tracks active and preloaded chunks, drives load/unload lifecycle. |
| `SKChunk` | `sk_chunk.gd` | Data class representing a single chunk (coordinates, state, loaded data). |
| `SKChunkSource` | `sk_chunk_source.gd` | **Abstract.** Override to load chunk data for a given coordinate. |
| `SKChunkAdapter` | `sk_chunk_adapter.gd` | **Abstract.** Override to mount/unmount a loaded chunk into the scene. |
| `SKChunkUtils` | `sk_chunk_utils.gd` | Coordinate helpers (world-to-chunk, distance, neighbour enumeration). |
| `SKCancelToken` | `sk_cancel_token.gd` | Cooperative cancellation token for async loads. |
| `SKChunkDebugDraw` | `sk_chunk_debug_draw.gd` | `ImmediateMesh` visualiser for active/preload radii (editor & runtime). |
| `ExampleChunkSource` | `example_chunk_source.gd` | Reference implementation showing how to implement `SKChunkSource`. |
| `ExampleChunkAdapter` | `example_chunk_adapter.gd` | Reference implementation showing how to implement `SKChunkAdapter`. |

---

## Concepts

### Coordinates

Chunks are addressed by integer 2-D grid coordinates (`Vector2i`).  World
positions are converted to chunk coordinates with `SKChunkUtils.world_to_chunk_coords`.

### Active and preload radii

- **Active radius** — chunks within this distance are fully loaded and mounted.
- **Preload radius** — chunks between active and preload radius are loaded but
  not yet mounted, so they are ready to snap into the scene instantly.

### LRU eviction

The manager maintains an LRU cache.  When the cache exceeds its capacity, the
least recently used non-active chunk is unloaded.

### Multi-origin

Call `update_multi(origins)` to support split-screen or co-op, where multiple
players each pull chunks into the active radius.

---

## Implementing a chunk source

```gdscript
class_name MyChunkSource
extends SKChunkSource

func load_chunk(coords: Vector2i, cancelled: SKCancelToken = null) -> Variant:
    # Load from disk, generate procedurally, etc.
    # Check cancelled.is_cancelled periodically for long operations.
    if cancelled and cancelled.is_cancelled:
        return null
    var scene_path := "res://chunks/chunk_%d_%d.tscn" % [coords.x, coords.y]
    if not ResourceLoader.exists(scene_path):
        return null
    return ResourceLoader.load(scene_path)
```

---

## Implementing a chunk adapter

The adapter receives the whole [SKChunk] record — its `coords`, loaded
`data`, and state flags. Mount/unmount decisions are driven by the manager;
the adapter only handles scene representation.

```gdscript
class_name MyChunkAdapter
extends SKChunkAdapter

var chunk_size: float = 256.0
var _mounted: Dictionary = {}  # chunk key -> instance

func mount(chunk: SKChunk) -> void:
    if not chunk.data is PackedScene:
        return
    var instance := (chunk.data as PackedScene).instantiate()
    instance.position = Vector3(chunk.coords.x * chunk_size, 0, chunk.coords.y * chunk_size)
    instance.set_meta("chunk_coord", chunk.coords)
    _mounted[chunk.key] = instance
    # Add to your world root, e.g.:
    # world_root.add_child(instance)


func unmount(chunk: SKChunk) -> void:
    var instance: Node = _mounted.get(chunk.key)
    if instance:
        instance.queue_free()
        _mounted.erase(chunk.key)
```

---

## Wiring up the manager

```gdscript
@onready var chunk_manager: SKChunkManager = $SKChunkManager

func _ready() -> void:
    chunk_manager.chunk_size = 64.0        # world units per chunk
    chunk_manager.active_radius = 2         # chunks in each direction
    chunk_manager.preload_radius = 3
    chunk_manager.load_concurrency = 4
    chunk_manager.max_load_retries = 2
    chunk_manager.use_circular_radius = true
    chunk_manager.source = MyChunkSource.new()
    var adapter := MyChunkAdapter.new()
    adapter.chunk_size = chunk_manager.chunk_size
    chunk_manager.adapter = adapter
    await chunk_manager.update(player.global_position)  # first tick
```

Call `update(origin)` or `update_multi(origins)` each frame (or whenever the
origin moves more than a chunk). Both are coroutines — `await` them when you
need loads to finish before continuing:

```gdscript
func _process(_delta: float) -> void:
    chunk_manager.update(player.global_position)
```

---

## Debug visualiser

Add an `SKChunkDebugDraw` node as a child of the chunk manager to see active
and preload radii drawn with `ImmediateMesh` in the viewport:

```gdscript
var debug := SKChunkDebugDraw.new()
chunk_manager.add_child(debug)
```

Configure `active_color` and `preload_color` for distinct visual feedback.

---

## Load lifecycle events

`SKChunkManager` emits a single signal for every lifecycle transition:

```gdscript
signal chunk_event(type: String, chunk: SKChunk)
```

| `type` | When |
|---|---|
| `created` | A chunk record was created for the preload radius. |
| `load-start` | A load attempt began. |
| `load-retry` | A failed load is being retried. |
| `load-error` | A load attempt failed (see `chunk.error`). |
| `loaded` | Chunk data finished loading. |
| `mount-start` | The adapter is about to mount the chunk. |
| `mounted` | The chunk was mounted into the scene. |
| `activated` | The chunk entered the active radius. |
| `unmount-start` | The adapter is about to unmount the chunk. |
| `unmounted` | The chunk was removed from the scene. |
| `deactivated` | The chunk left the active radius. |
| `unloaded` | Chunk data was freed from memory. |

---

## GUT tests

See `tests/test_chunk_manager.gd` for unit tests covering async loading, active
radius clamping, LRU eviction, cancellation, and multi-origin updates.
