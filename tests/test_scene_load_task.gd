extends GutTest

const SceneTask := preload("res://scripts/system/scene_load_task.gd")
const PATH := "user://production_scene_task.tscn"

func before_each() -> void:
	var node := Node3D.new()
	var packed := PackedScene.new()
	assert_eq(packed.pack(node), OK)
	node.free()
	assert_eq(ResourceSaver.save(packed, PATH), OK)

func after_each() -> void:
	SceneTask.drain_all()
	DirAccess.remove_absolute(PATH)
	await get_tree().process_frame

func test_duplicate_paths_share_one_worker_and_return_instantiable_scene() -> void:
	var first := SceneTask.request(PATH)
	var second := SceneTask.request(PATH)
	# A cached request can finish immediately. Otherwise both callers share
	# one active job; neither can start a duplicate load of the same resource.
	if first._joined:
		assert_eq(first.get_scene(), second.get_scene())
	else:
		assert_eq(first, second)
	while not first.poll(): await get_tree().process_frame
	assert_not_null(first.get_scene())
	assert_true(first.get_scene().can_instantiate())
	assert_false(SceneTask.active_tasks.has(first))

func test_uid_and_path_aliases_resolve_to_the_same_scene() -> void:
	var uid := ResourceUID.create_id()
	ResourceUID.add_id(uid, PATH)
	var first := SceneTask.request(PATH)
	var second := SceneTask.request(ResourceUID.id_to_text(uid))
	while not first.poll() or not second.poll(): await get_tree().process_frame
	assert_eq(first.get_scene(), second.get_scene())
	ResourceUID.remove_id(uid)

func test_missing_scene_returns_finished_failure_without_engine_task() -> void:
	var missing := SceneTask.request("user://production_scene_missing.tscn")
	assert_true(missing.poll())
	assert_null(missing.get_scene())
	assert_false(SceneTask.active_tasks.has(missing))

func test_explicit_shutdown_joins_all_requests() -> void:
	var task := SceneTask.request(PATH)
	SceneTask.drain_all()
	assert_true(task.poll())
	assert_not_null(task.get_scene())
	assert_true(SceneTask.active_tasks.is_empty())
