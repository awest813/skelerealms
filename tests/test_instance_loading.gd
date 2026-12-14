## World and entity instance loading: progress, preloading, lifecycle signals,
## same-world travel, arrival facing and type-safe entity instantiation.
extends GutTest


class _ManagerFixture extends SKEntityManager:
	func _ready() -> void:
		pass


class _EntityFixture extends SKEntity:
	func _process(_delta: float) -> void:
		pass

	func get_component(type: String) -> SKEntityComponent:
		return get_node_or_null(type) as SKEntityComponent


class _LookPuppet extends Node3D:
	var look := Vector2.INF
	func set_arrival_rotation(orientation: Quaternion) -> void:
		var euler := orientation.get_euler()
		look = Vector2(euler.y, euler.x)
		quaternion = orientation


const SceneTask := preload("res://scripts/system/scene_load_task.gd")
const DIR := "user://instance_loading_test"

var _manager: SKEntityManager


func before_each() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	GameInfo.is_loading = false
	GameInfo.unpause_game()
	DirAccess.make_dir_recursive_absolute(DIR)
	_manager = _ManagerFixture.new()
	add_child_autofree(_manager)


func after_each() -> void:
	SceneTask.drain_all()
	GameInfo.is_loading = false
	GameInfo.unpause_game()
	var dir := DirAccess.open(DIR)
	if dir:
		for f in dir.get_files():
			dir.remove(f)
	DirAccess.remove_absolute(DIR)


func _save_scene(node: Node, file: String) -> String:
	var packed := PackedScene.new()
	assert_eq(packed.pack(node), OK)
	node.free()
	var path := DIR.path_join(file)
	assert_eq(ResourceSaver.save(packed, path), OK)
	return path


func _world_scene(id: String) -> String:
	var root := Node3D.new()
	root.name = id
	return _save_scene(root, "%s.tscn" % id)


func _make_loader(ids: Array) -> WorldLoader:
	var loader := WorldLoader.new()
	loader.name = "WorldLoader"
	var old := Node3D.new()
	old.name = "start"
	loader.add_child(old)
	add_child_autofree(loader)
	for id in ids:
		loader.world_paths[id] = _world_scene(id)
	return loader


func _wait_for_loader(loader: WorldLoader) -> void:
	for i in 300:
		await get_tree().process_frame
		if not loader._request_active:
			return
	fail_test("World load timed out.")


# ── Scene load tasks ─────────────────────────────────────────────────────


func test_scene_task_progress_is_monotonic_and_finishes() -> void:
	var path := _world_scene("progress_world")
	var task := SceneTask.request(path)
	var last := 0.0
	for i in 300:
		var done: bool = task.poll()
		assert_true(task.progress() >= last, "Progress never goes backwards.")
		last = task.progress()
		if done:
			break
		await get_tree().process_frame
	assert_eq(task.progress(), 1.0)
	assert_false(task.failed())
	assert_not_null(task.get_scene())
	var missing := SceneTask.request(DIR.path_join("nope.tscn"))
	assert_true(missing.failed())
	assert_eq(missing.progress(), 1.0)


# ── WorldLoader ──────────────────────────────────────────────────────────


func test_world_load_reports_progress_and_lifecycle() -> void:
	var loader := _make_loader(["dungeon"])
	assert_eq(loader.active_world_id, "start")
	watch_signals(loader)
	var progress: Array = []
	loader.load_progress_updated.connect(func(p: float) -> void: progress.append(p))
	var start := loader.get_active_world()
	assert_true(loader.load_world("dungeon"))
	await _wait_for_loader(loader)
	assert_signal_emitted_with_parameters(loader, "world_unloading", ["start"])
	assert_signal_emitted_with_parameters(loader, "world_changed", ["start", "dungeon"])
	assert_false(progress.is_empty())
	assert_eq(progress[0], 0.0)
	assert_eq(progress.back(), 1.0)
	for i in range(1, progress.size()):
		assert_true(progress[i] >= progress[i - 1], "Progress is monotonic: %s" % [progress])
	assert_signal_emit_count(loader, "load_scene_progess_updated", progress.size(), "Legacy signal still fires.")
	assert_true(loader.is_world_active("dungeon"))
	assert_false(loader.is_world_active("start"))
	assert_eq(String(loader.get_active_world().name), "dungeon")
	assert_ne(loader.get_active_world(), start)


func test_preload_world_warms_and_is_bounded() -> void:
	var loader := _make_loader(["a", "b", "c"])
	loader.max_preloaded_worlds = 2
	assert_false(loader.preload_world("missing"))
	assert_true(loader.preload_world("a"))
	assert_true(loader.preload_world("b"))
	assert_true(loader.preload_world("c"))
	assert_eq(loader._preloads.size(), 2, "Oldest preload is released.")
	assert_false(loader._preloads.has("a"))
	for i in 300:
		if loader.is_world_preloaded("b") and loader.is_world_preloaded("c"):
			break
		await get_tree().process_frame
	assert_true(loader.is_world_preloaded("c"))
	assert_true(loader.load_world("c"))
	await _wait_for_loader(loader)
	assert_true(loader.is_world_active("c"))
	assert_false(loader._preloads.has("c"), "The live world is not kept warm twice.")
	loader.release_preloads()
	assert_true(loader._preloads.is_empty())


# ── Travel ───────────────────────────────────────────────────────────────


func _player(world: String) -> SKEntity:
	var e := _EntityFixture.new()
	e.name = &"Player"
	e.world = world
	var tc := TeleportComponent.new()
	e.add_child(tc)
	var pc := PlayerComponent.new()
	e.add_child(pc)
	var spawner := PuppetSpawnerComponent.new()
	e.add_child(spawner)
	for c in e.get_children():
		(c as Node).set_process(false)
	_manager._add_entity_raw(e)
	return e


func test_same_world_teleport_is_immediate_and_faces_arrival() -> void:
	var loader := _make_loader(["far"])
	GameInfo.world = &"start"
	var player := _player("start")
	var puppet := _LookPuppet.new()
	add_child_autofree(puppet)
	(player.get_node("PuppetSpawnerComponent") as PuppetSpawnerComponent).puppet = puppet
	var pc := player.get_node("PlayerComponent") as PlayerComponent
	watch_signals(pc)
	watch_signals(loader)
	(player.get_node("TeleportComponent") as TeleportComponent).teleport("start", Vector3(5, 0, 5), Vector3(0, PI / 2, 0))
	assert_false(loader._request_active, "Same-world travel never reloads the world.")
	assert_signal_not_emitted(loader, "begin_world_loading")
	assert_eq(player.position, Vector3(5, 0, 5))
	assert_eq(puppet.position, Vector3(5, 0, 5))
	assert_almost_eq(puppet.look.x, PI / 2, 0.001, "Arrival yaw goes through the puppet's own look.")
	assert_true(player.rotation.is_equal_approx(Quaternion.from_euler(Vector3(0, PI / 2, 0))))
	assert_signal_emitted_with_parameters(pc, "arrived", ["start", Vector3(5, 0, 5)])


func test_cross_world_teleport_applies_facing_after_load() -> void:
	var loader := _make_loader(["far"])
	GameInfo.world = &"start"
	var player := _player("start")
	var pc := player.get_node("PlayerComponent") as PlayerComponent
	watch_signals(pc)
	(player.get_node("TeleportComponent") as TeleportComponent).teleport("far", Vector3(1, 2, 3), Quaternion.from_euler(Vector3(0, 1.0, 0)))
	assert_true(loader._request_active)
	assert_signal_not_emitted(pc, "arrived")
	await _wait_for_loader(loader)
	assert_eq(String(player.world), "far")
	assert_eq(player.position, Vector3(1, 2, 3))
	assert_almost_eq(player.rotation.get_euler().y, 1.0, 0.001)
	assert_signal_emitted(pc, "arrived")


func test_npc_teleport_faces_and_ignores_bad_rotation() -> void:
	var e := _EntityFixture.new()
	e.name = &"npc_t"
	var tc := TeleportComponent.new()
	e.add_child(tc)
	_manager._add_entity_raw(e)
	tc.teleport("w", Vector3.ONE, Vector3(0, PI, 0))
	assert_almost_eq(absf(e.rotation.get_euler().y), PI, 0.001)
	var before := e.rotation
	tc.teleport("w", Vector3.ZERO, Vector3(NAN, 0, 0))
	assert_eq(e.rotation, before, "Invalid facing keeps the current rotation.")
	assert_null(TeleportComponent.to_rotation("north"))


func test_door_preloads_destination() -> void:
	var loader := _make_loader(["cellar"])
	var door := Door.new()
	door.destination_instance = DoorInstance.new()
	door.destination_instance.world = &"cellar"
	add_child_autofree(door)
	assert_true(door._preload_destination())
	assert_true(loader._preloads.has("cellar"))
	door.destination_instance.world = &"start"
	assert_false(door._preload_destination(), "No preload for the world we are already in.")


# ── Entity manager ───────────────────────────────────────────────────────


func test_add_entity_rejects_non_entity_scene() -> void:
	var path := _save_scene(Node3D.new(), "not_entity.tscn")
	var scene := load(path) as PackedScene
	assert_null(_manager.add_entity(scene))
	assert_push_error("did not produce a valid entity")
	assert_eq(_manager.get_child_count(), 0, "Nothing is leaked or registered.")


func test_prefetch_warms_entity_scenes() -> void:
	var e := SKEntity.new()
	e.name = "barrel"
	e.unique = false
	var path := _save_scene(e, "barrel.tscn")
	_manager.disk_assets[&"barrel"] = path
	assert_eq(_manager.prefetch([&"barrel", &"unknown", ""]), 1)
	assert_true(_manager._prefetched.has(&"barrel"))
	var ref := _manager.create_entity(&"barrel")
	assert_ne(ref, &"")
	assert_false(_manager._prefetched.has(&"barrel"), "A used prefetch is consumed.")
	assert_true(_manager.entities.has(ref))
	_manager.prefetch([&"barrel"])
	_manager.clear_prefetch()
	assert_true(_manager._prefetched.is_empty())
