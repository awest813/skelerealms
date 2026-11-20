extends GutTest

class _Manager extends SKEntityManager:
	func _ready() -> void: pass

var manager:SKEntityManager
var path:String = "user://production_entity.tscn"

func before_each() -> void:
	manager = _Manager.new()
	add_child_autofree(manager)
	SaveSystem._snapshot = {}
	var entity := SKEntity.new()
	entity.name = "template"
	entity.form_id = &"template"
	entity.unique = false
	var inventory := InventoryComponent.new()
	entity.add_child(inventory)
	inventory.owner = entity
	var effects := EffectsComponent.new()
	entity.add_child(effects)
	effects.owner = entity
	var packed := PackedScene.new()
	assert_eq(packed.pack(entity), OK)
	entity.free()
	assert_eq(ResourceSaver.save(packed, path), OK)
	manager.disk_assets[&"template"] = path

func after_each() -> void:
	SaveSystem._snapshot = {}
	DirAccess.remove_absolute(path)
	for suffix in [".dat", ".dat.bak"]:
		DirAccess.remove_absolute("user://saves/production_deletions" + suffix)
		DirAccess.remove_absolute("user://saves/production_effects" + suffix)
	SkeleRealmsGlobal.status_effects.erase(&"production_clock")
	await get_tree().process_frame

func _actor(id:String) -> SKEntity:
	var actor := (load(path) as PackedScene).instantiate() as SKEntity
	actor.name = id
	return manager._add_entity_raw(actor)

func _snapshot() -> Dictionary:
	var entities:Dictionary = {}
	for id in manager.entities:
		entities[str(id)] = manager.entities[id].save()
	return {"schema_version": 3, "entity_data": entities, "game_info": {}, "other_data": {}, "removed_entities": []}

func test_loading_earlier_save_restores_deleted_entity_with_same_id_in_same_frame() -> void:
	var actor := _actor("ingredient")
	actor.get_node("InventoryComponent").add_money(17, &"gold")
	var old_save := _snapshot()
	manager.remove_entity(&"ingredient")
	assert_null(manager.get_entity(&"ingredient"))
	assert_true(SaveSystem.restore_snapshot(old_save))
	var restored := manager.get_entity(&"ingredient")
	assert_not_null(restored)
	if restored:
		assert_eq(restored.name, &"ingredient")
		assert_eq(restored.get_node("InventoryComponent").currencies.get(&"gold", -1), 17)
	assert_false(manager.removed_entities.has(&"ingredient"))

func test_runtime_entities_created_after_save_are_removed_on_load() -> void:
	_actor("original")
	var snapshot := _snapshot()
	_actor("new_loot")
	assert_true(SaveSystem.restore_snapshot(snapshot))
	assert_true(manager.entities.has(&"original"))
	assert_false(manager.entities.has(&"new_loot"), "Later generated loot must not survive rewinding a save.")

func test_cache_eviction_rehydrates_saved_entity_without_marking_deleted() -> void:
	var actor := _actor("offscreen")
	actor.stale_timer = 10000
	SaveSystem._snapshot = _snapshot()
	manager._cleanup_stale_entities()
	assert_false(manager.entities.has(&"offscreen"))
	assert_false(manager.removed_entities.has(&"offscreen"))
	var restored := manager.get_entity(&"offscreen")
	assert_not_null(restored)
	if restored: assert_eq(restored.name, &"offscreen")

func test_tombstone_survives_disk_save_and_blocks_template_resurrection() -> void:
	_actor("template")
	manager.remove_entity(&"template")
	SaveSystem.save("production_deletions")
	var saved := SaveSystem._deserialize(FileAccess.get_file_as_string("user://saves/production_deletions.dat"))
	assert_has(saved.removed_entities, "template")
	assert_false(saved.entity_data.has("template"))
	manager.removed_entities.clear()
	assert_true(SaveSystem.load_slot("production_deletions"))
	assert_null(manager.get_entity(&"template"))

func test_deletion_snapshot_removes_an_already_loaded_unique_template() -> void:
	var actor := _actor("template")
	actor.unique = true
	var snapshot := _snapshot()
	snapshot.entity_data.erase("template")
	snapshot.removed_entities = ["template"]
	assert_true(SaveSystem.restore_snapshot(snapshot))
	assert_false(manager.entities.has(&"template"))
	assert_null(manager.get_entity(&"template"))

func test_conflicting_or_malformed_tombstones_rejected_before_mutation() -> void:
	_actor("kept")
	var snapshot := _snapshot()
	snapshot.removed_entities = ["kept"]
	assert_false(SaveSystem._valid_snapshot(snapshot))
	snapshot.removed_entities = [12]
	assert_false(SaveSystem._valid_snapshot(snapshot))
	snapshot.removed_entities = "kept"
	assert_false(SaveSystem._valid_snapshot(snapshot))
	assert_true(manager.entities.has(&"kept"))

func test_v2_migration_adds_empty_tombstones_without_losing_entities() -> void:
	_actor("kept")
	var snapshot := _snapshot()
	snapshot.schema_version = 2
	snapshot.erase("removed_entities")
	var migrated := SaveSystem._apply_migrations(snapshot)
	assert_eq(migrated.schema_version, 3)
	assert_eq(migrated.removed_entities, [])
	assert_true(migrated.entity_data.has("kept"))

func test_in_memory_entity_snapshot_does_not_follow_live_inventory_changes() -> void:
	var actor := _actor("kept")
	var inventory := actor.get_node("InventoryComponent") as InventoryComponent
	inventory.add_money(10, &"gold")
	var snapshot := actor.save()
	inventory.add_money(20, &"gold")
	assert_eq(snapshot.components[&"InventoryComponent"].currencies[&"gold"], 10)
	actor.load_data(snapshot)
	assert_eq(inventory.currencies.get(&"gold", -1), 10)

func test_timed_effect_survives_actual_entity_disk_round_trip() -> void:
	var effect := TimedStatusEffect.new()
	effect.duration = 10
	SkeleRealmsGlobal.status_effects[&"production_clock"] = effect
	var actor := _actor("enchanted")
	var effects := actor.get_node("EffectsComponent") as EffectsComponent
	effects.host.set_process(false)
	effects.add_effect(&"production_clock")
	effects.host._process(3)
	SaveSystem.save("production_effects")
	effects.host._process(7)
	assert_false(effects.host.has_effect(&"production_clock"))
	assert_true(SaveSystem.load_slot("production_effects"))
	assert_true(effects.host.has_effect(&"production_clock"))
	var restored := effects.host.effects.get(&"production_clock") as TimedStatusEffect
	assert_not_null(restored)
	if restored: assert_eq(restored.remaining, 7.0)
