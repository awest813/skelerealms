## World Editor panel and SKWorldAuthoring: world discovery, validation,
## syncing world entities and doors, placing entities.
extends GutTest


const WorldEditorScript := preload("res://addons/skelerealms/tools/world_check_panel.gd")
const DoorConnectScript := preload("res://addons/skelerealms/tools/door_connect.gd")
const DIR := "user://world_editor_test"

var _old_manager: SKEntityManager


func before_each() -> void:
	_rm_rf(DIR)
	DirAccess.make_dir_recursive_absolute(DIR.path_join("worlds/interiors"))
	DirAccess.make_dir_recursive_absolute(DIR.path_join("entities"))
	# World entity markers query the entity manager at runtime; keep them inert.
	_old_manager = SKEntityManager.instance
	SKEntityManager.instance = null


func after_each() -> void:
	SKEntityManager.instance = _old_manager
	_rm_rf(DIR)


func _rm_rf(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	for f in dir.get_files():
		dir.remove(f)
	for d in dir.get_directories():
		_rm_rf(path.path_join(d))
	DirAccess.remove_absolute(path)


func _touch(path: String) -> void:
	FileAccess.open(path, FileAccess.WRITE).store_string("x")


## Save an entity scene to disk and load it back.
func _entity_scene(ref: String, world := "", pos := Vector3.ZERO, unique := true) -> PackedScene:
	var e := SKEntity.new()
	e.name = ref
	e.form_id = StringName(ref)
	e.world = world
	e.position = pos
	e.unique = unique
	var packed := PackedScene.new()
	packed.pack(e)
	e.free()
	var path := DIR.path_join("entities/%s.tscn" % ref)
	assert_eq(ResourceSaver.save(packed, path), OK)
	return ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE) as PackedScene


func _world(id: String) -> Node3D:
	var root := Node3D.new()
	root.name = id
	add_child_autofree(root)
	return root


func _marker(root: Node, scene: PackedScene, pos: Vector3, label := "") -> SKWorldEntity:
	var m := SKWorldEntity.new()
	if not label.is_empty():
		m.name = label
	root.add_child(m, true)
	m.global_position = pos
	m.entity = scene
	return m


func _door(root: Node, pos: Vector3, dest_world: String, dest_pos: Vector3, own_world := "") -> Door:
	var d := Door.new()
	root.add_child(d, true)
	d.global_position = pos
	if not own_world.is_empty():
		d.instance = DoorInstance.new()
		d.instance.world = StringName(own_world)
		d.instance.position = pos
	if not dest_world.is_empty():
		d.destination_instance = DoorInstance.new()
		d.destination_instance.world = StringName(dest_world)
		d.destination_instance.position = dest_pos
	return d


func _types(issues: Array) -> Array:
	return issues.map(func(i: Dictionary) -> String: return i.type)


# ── Discovery ────────────────────────────────────────────────────────────


func test_scan_worlds_matches_loader_ids_exactly() -> void:
	_touch(DIR.path_join("worlds/town.tscn"))
	_touch(DIR.path_join("worlds/town_hall.tscn"))
	_touch(DIR.path_join("worlds/town.tscn.import"))
	_touch(DIR.path_join("worlds/notes.gd"))
	_touch(DIR.path_join("worlds/interiors/cellar.scn"))
	_touch(DIR.path_join("worlds/interiors/vault.tscn.remap"))
	var map := SKWorldAuthoring.scan_worlds(DIR.path_join("worlds"))
	assert_eq(map.size(), 4, str(map))
	assert_eq(map["town"], DIR.path_join("worlds/town.tscn"))
	assert_eq(map["cellar"], DIR.path_join("worlds/interiors/cellar.scn"))
	assert_eq(map["vault"], DIR.path_join("worlds/interiors/vault.tscn"), "Exported remaps resolve to the scene path.")
	assert_false(map.has("notes"))
	assert_eq(DoorConnectScript._find_world(DIR.path_join("worlds"), "town"), DIR.path_join("worlds/town.tscn"),
		"Door jumps match the exact world, not a prefix (town_hall).")
	assert_eq(DoorConnectScript._find_world(DIR.path_join("worlds"), "tow"), "")


# ── World entities ───────────────────────────────────────────────────────


func test_collect_and_summarize() -> void:
	var root := _world("meadow")
	var holder := Node3D.new()
	root.add_child(holder)
	_marker(holder, _entity_scene("rabbit", "meadow"), Vector3.ZERO)
	_door(root, Vector3(5, 0, 0), "meadow", Vector3.ZERO)
	var s := SKWorldAuthoring.summarize(root)
	assert_eq(s, {"world_entities": 1, "doors": 1, "entities": 0})


func test_validate_world_entities_reports_and_sync_fixes() -> void:
	var root := _world("meadow")
	var bear := _entity_scene("bear", "meadow", Vector3(1, 0, 1))
	var wolf := _entity_scene("wolf", "forest", Vector3.ZERO)
	_marker(root, bear, Vector3(1, 0, 1), "BearOk")
	var moved := _marker(root, _entity_scene("deer", "meadow", Vector3.ZERO), Vector3(20, 0, 0), "DeerMoved")
	_marker(root, wolf, Vector3(3, 0, 0), "Wolf")
	_marker(root, bear, Vector3(1, 0, 1), "BearAgain")
	_marker(root, null, Vector3.ZERO, "Empty")
	var issues := SKWorldAuthoring.validate_world_entities(root)
	var types := _types(issues)
	assert_true(types.has("world_entity_unsynced"), str(types))
	assert_true(types.has("world_entity_wrong_world"))
	assert_true(types.has("duplicate_world_entity"))
	assert_true(types.has("world_entity_without_scene"))
	assert_eq(types.size(), 4, str(issues))
	var dup: Dictionary = issues.filter(func(i): return i.type == "duplicate_world_entity")[0]
	assert_eq(dup.node, "BearAgain")
	assert_eq(dup.severity, "error")

	moved.rotation_degrees = Vector3(0, 90, 0)
	root.get_node("BearAgain").free()
	var result := SKWorldAuthoring.sync_all(root)
	assert_eq(result.synced, 3)
	assert_true(SKWorldAuthoring.validate_world_entities(root).filter(func(i): return i.type != "world_entity_without_scene").is_empty(),
		"Synced entities are clean.")
	var on_disk := ResourceLoader.load(DIR.path_join("entities/deer.tscn"), "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	var deer := on_disk.instantiate() as SKEntity
	assert_almost_eq(deer.position, Vector3(20, 0, 0), Vector3.ONE * 0.001, "Sync saves the scene file.")
	assert_eq(deer.world, "meadow")
	assert_true(deer.rotation.is_equal_approx(Quaternion.from_euler(Vector3(0, PI / 2, 0))), "Rotation is synced too.")
	deer.free()


func test_non_unique_entities_may_repeat() -> void:
	var root := _world("meadow")
	var crate := _entity_scene("crate", "meadow", Vector3.ZERO, false)
	_marker(root, crate, Vector3.ZERO)
	_marker(root, crate, Vector3.ZERO)
	assert_false(_types(SKWorldAuthoring.validate_world_entities(root)).has("duplicate_world_entity"))


# ── Doors ────────────────────────────────────────────────────────────────


func test_validate_doors() -> void:
	var root := _world("town")
	var worlds := {"town": "", "cellar": ""}
	_door(root, Vector3.ZERO, "", Vector3.ZERO, "town")
	_door(root, Vector3(1, 0, 0), "nowhere", Vector3.ZERO, "town")
	_door(root, Vector3(2, 0, 0), "cellar", Vector3.ZERO, "elsewhere")
	var stale := _door(root, Vector3(3, 0, 0), "cellar", Vector3.ZERO, "town")
	stale.instance.position = Vector3(30, 0, 0)
	_door(root, Vector3(4, 0, 0), "cellar", Vector3.ZERO)
	var types := _types(SKWorldAuthoring.validate_doors(root, worlds))
	for t in ["door_without_destination", "door_unknown_world", "door_instance_wrong_world", "door_instance_unsynced", "door_without_instance"]:
		assert_true(types.has(t), "%s in %s" % [t, types])
	assert_eq(types.size(), 5)
	assert_true(SKWorldAuthoring.sync_door(stale, "town"))
	assert_eq(stale.instance.position, stale.global_position)


func test_deep_check_finds_one_way_doors() -> void:
	# The cellar has a door standing at (10,0,0), so a town door arriving there
	# has a way back; one arriving at (50,0,0) does not.
	var cellar := Node3D.new()
	cellar.name = "cellar"
	var back := Door.new()
	back.name = "Back"
	back.instance = DoorInstance.new()
	back.instance.world = &"cellar"
	back.instance.position = Vector3(10, 0, 0)
	cellar.add_child(back)
	back.owner = cellar
	var packed := PackedScene.new()
	packed.pack(cellar)
	cellar.free()
	var cellar_path := DIR.path_join("worlds/cellar.tscn")
	assert_eq(ResourceSaver.save(packed, cellar_path), OK)
	var root := _world("town")
	_door(root, Vector3.ZERO, "cellar", Vector3(10.5, 0, 0), "town")
	var one_way := _door(root, Vector3(1, 0, 0), "cellar", Vector3(50, 0, 0), "town")
	var worlds := {"town": "", "cellar": cellar_path}
	assert_false(_types(SKWorldAuthoring.validate_doors(root, worlds)).has("one_way_door"), "Only the deep check loads other worlds.")
	var issues := SKWorldAuthoring.validate_doors(root, worlds, "", true)
	var one_ways := issues.filter(func(i): return i.type == "one_way_door")
	assert_eq(one_ways.size(), 1)
	assert_eq(one_ways[0].node, String(one_way.name))


func test_validate_flags_unknown_world_and_loose_entities() -> void:
	# Validated as an unopened scene: at runtime a loose entity removes itself.
	var root := Node3D.new()
	root.name = "Node3D"
	var loose := SKEntity.new()
	loose.name = "guard"
	root.add_child(loose)
	var types := _types(SKWorldAuthoring.validate(root, {"town": ""}))
	root.free()
	assert_true(types.has("world_not_found"))
	assert_true(types.has("loose_entity"))
	assert_eq(_types(SKWorldAuthoring.validate(null, {})), ["no_world"])


func test_world_root_must_match_file_and_ui_scenes_are_quiet() -> void:
	var menu := _world("MainMenu")
	assert_true(SKWorldAuthoring.validate(menu, {"town": ""}).is_empty(), "Scenes without world content are not worlds.")
	var town := _world("Node3D")
	town.scene_file_path = DIR.path_join("worlds/town.tscn")
	var issues := SKWorldAuthoring.validate(town, {"town": DIR.path_join("worlds/town.tscn")})
	assert_eq(_types(issues), ["world_root_misnamed"])
	assert_eq(issues[0].severity, "error")


# ── Panel ────────────────────────────────────────────────────────────────


func _panel(root: Node, worlds: Dictionary) -> Control:
	var panel = WorldEditorScript.new()
	panel.root_override = root
	panel.worlds_override = worlds
	add_child_autofree(panel)
	return panel


func test_panel_lists_validates_and_selects() -> void:
	var root := _world("town")
	_marker(root, _entity_scene("smith", "town", Vector3(9, 0, 9)), Vector3.ZERO, "Smith")
	_door(root, Vector3(1, 0, 0), "", Vector3.ZERO, "town")
	var panel := _panel(root, {"town": "res://town.tscn", "cellar": "res://cellar.tscn"})
	watch_signals(panel)
	panel.refresh()
	assert_signal_emitted(panel, "refreshed")
	var summary: Dictionary = get_signal_parameters(panel, "refreshed")[0]
	assert_eq(summary.world, "town")
	assert_eq(summary.world_entities, 1)
	assert_eq(summary.doors, 1)
	assert_eq(summary.worlds, 2)
	assert_eq(panel._worlds_tree.get_root().get_child_count(), 2)
	var issues: Array = panel.validate()
	assert_eq(issues[0].severity, "error", "Errors are listed first.")
	assert_eq(panel._issues_list.item_count, issues.size())
	assert_eq(panel.select_node("Smith"), root.get_node("Smith"))
	assert_null(panel.select_node("Missing"))
	var result: Dictionary = panel.sync_all()
	assert_eq(result.synced, 1)
	assert_eq(result.doors, 1)
	assert_false(_types(panel.issues).has("world_entity_unsynced"), "Sync re-validates.")


func test_panel_filter_and_empty_state() -> void:
	var panel := _panel(null, {"alpha": "a", "beta": "b"})
	panel._filter.text = "alp"
	panel.refresh()
	assert_eq(panel._worlds_tree.get_root().get_child_count(), 1)
	assert_eq(panel._summary.text, "No world open")
	panel.validate()
	assert_eq(panel.issues.size(), 1)
	assert_eq(panel.sync_all().synced, 0)


func test_place_entity_adds_named_marker() -> void:
	var root := _world("town")
	var scene := _entity_scene("baker", "town")
	var panel := _panel(root, {"town": ""})
	var first: SKWorldEntity = panel.place_entity(scene, Vector3(2, 0, 3))
	var second: SKWorldEntity = panel.place_entity(scene)
	assert_eq(String(first.name), "baker")
	assert_eq(String(second.name), "baker2")
	assert_eq(first.owner, root, "Placed markers are saved with the world.")
	assert_eq(first.position, Vector3(2, 0, 3))
	assert_eq(first.entity, scene)


func test_world_entity_preview_never_removes_author_children() -> void:
	var m := SKWorldEntity.new()
	add_child_autofree(m)
	var mine := Node3D.new()
	m.add_child(mine)
	var preview := Node3D.new()
	preview.set_meta(SKWorldEntity.PREVIEW_META, true)
	m.add_child(preview)
	m._clear_preview()
	assert_true(is_instance_valid(mine) and mine.get_parent() == m)
	assert_eq(m.get_child_count(), 1)
