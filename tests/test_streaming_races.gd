extends GutTest
## Deterministic out-of-order async origin updates, without timing assumptions.

class _Gate extends RefCounted:
	signal released

class _GatedSource extends SKChunkSource:
	var gates:Dictionary = {}
	func load_chunk(coords:Vector2i, _cancelled:SKCancelToken = null) -> Variant:
		var gate := _Gate.new()
		gates[coords] = gate
		await gate.released
		return {"coords": coords}

class _Adapter extends SKChunkAdapter:
	var mounted:Array[String] = []
	func mount(chunk:SKChunk) -> void:
		mounted.append(chunk.key)
	func unmount(chunk:SKChunk) -> void:
		mounted.erase(chunk.key)

func _manager() -> SKChunkManager:
	var manager := SKChunkManager.new()
	manager.active_radius = 0
	manager.preload_radius = 0
	manager.source = _GatedSource.new()
	manager.adapter = _Adapter.new()
	add_child_autofree(manager)
	return manager

func _update(manager:SKChunkManager, origin:Vector3, completed:Array) -> void:
	await manager.update(origin)
	completed.append(true)

func test_latest_origin_wins_when_old_load_finishes_last() -> void:
	var manager := _manager()
	var source := manager.source as _GatedSource
	var adapter := manager.adapter as _Adapter
	var completed:Array = []
	_update(manager, Vector3.ZERO, completed)
	_update(manager, Vector3(1024, 0, 0), completed)
	source.gates[Vector2i(4, 0)].released.emit()
	assert_eq(adapter.mounted, ["4,0"])
	source.gates[Vector2i.ZERO].released.emit()
	assert_eq(adapter.mounted, ["4,0"], "Old completion must not remount the old origin.")
	assert_eq(manager.get_active_chunks()[0].coords, Vector2i(4, 0))
	assert_eq(completed.size(), 2)

func test_same_origin_update_shares_inflight_load_and_mounts_once() -> void:
	var manager := _manager()
	var source := manager.source as _GatedSource
	var adapter := manager.adapter as _Adapter
	var completed:Array = []
	_update(manager, Vector3.ZERO, completed)
	_update(manager, Vector3.ZERO, completed)
	assert_true(completed.is_empty(), "Both callers await the shared in-flight load.")
	source.gates[Vector2i.ZERO].released.emit()
	await get_tree().process_frame
	assert_eq(adapter.mounted, ["0,0"])
	assert_eq(completed.size(), 2)
	assert_eq(source.gates.size(), 1)

func test_empty_origin_request_supersedes_pending_load() -> void:
	var manager := _manager()
	var source := manager.source as _GatedSource
	var adapter := manager.adapter as _Adapter
	var completed:Array = []
	_update(manager, Vector3.ZERO, completed)
	var empty:Array[Vector3] = []
	await manager.update_multi(empty)
	source.gates[Vector2i.ZERO].released.emit()
	assert_true(adapter.mounted.is_empty())
	assert_true(manager.get_active_chunks().is_empty())
	assert_eq(completed.size(), 1)

func test_dispose_while_waiting_for_shared_load_releases_both_callers() -> void:
	var manager := _manager()
	var source := manager.source as _GatedSource
	var completed:Array = []
	_update(manager, Vector3.ZERO, completed)
	_update(manager, Vector3.ZERO, completed)
	manager.dispose()
	source.gates[Vector2i.ZERO].released.emit()
	await get_tree().process_frame
	assert_eq(completed.size(), 2)
	assert_true(manager.get_mounted_chunks().is_empty())

func _drain(manager:SKChunkManager, done:Array) -> void:
	await manager.wait_for_idle()
	done.append(true)

func test_explicit_shutdown_waits_for_cancelled_load_worker() -> void:
	var manager := _manager()
	var source := manager.source as _GatedSource
	var completed:Array = []
	var drained:Array = []
	_update(manager, Vector3.ZERO, completed)
	manager.dispose()
	_drain(manager, drained)
	assert_true(drained.is_empty())
	source.gates[Vector2i.ZERO].released.emit()
	await get_tree().process_frame
	assert_eq(drained.size(), 1)
	assert_eq(manager._pending_batches, 0)
