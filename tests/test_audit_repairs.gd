extends GutTest
## Regression coverage for the November 2026 source audit repairs (Milestone 1):
## - P0: vigilance runs as a main-thread state machine (no worker threads).
## - P1: save integrity enforcement, backup recovery, slot validation.
## - P1: inventory/equipment transaction rules (negatives, duplicates, ownership).
## - P1: transactional crafting with rollback; SKEntityManager.create_entity.
## - Barter money flow uses sign-aware atomic transfers.


const ThreatModule := preload("res://scripts/ai/Modules/default_threat_response.gd")
const StealthDetector := preload("res://scripts/ai/Modules/default_stealth_detection.gd")


# ── Fixtures ─────────────────────────────────────────────────────────────


class _ManagerFixture extends SKEntityManager:
	func _ready() -> void:
		pass


class _EntityFixture extends SKEntity:
	func _process(_delta: float) -> void:
		pass
	func get_component(type: String) -> SKEntityComponent:
		return get_node_or_null(type) as SKEntityComponent


## NPC component used only as a threatening presence on target entities.
class _NpcPresence extends NPCComponent:
	func _ready() -> void:
		pass
	func _process(_delta: float) -> void:
		pass


class _CountingThreat extends ThreatModule:
	var decision_count:int = 0
	func _vigilance_tick() -> void:
		decision_count += 1
		super._vigilance_tick()


## Inventory stub for pure money/transfer logic (no tree dependencies).
class _StubInventory extends InventoryComponent:
	func _ready() -> void:
		pass


## Entity stub with an injectable component map (barter-style).
class _StubEntity extends SKEntity:
	var _components: Dictionary = {}
	func _enter_tree() -> void:
		pass
	func _process(_delta: float) -> void:
		pass
	func get_component(comp_name: String) -> SKEntityComponent:
		return _components.get(comp_name, null)


## Save-group member whose payload changes between saves.
class _SaveMarker extends Node:
	var value: int = 1
	func save() -> Dictionary:
		return {"value": value}
	func load_data(data: Dictionary) -> void:
		value = int(data.get("value", value))
	func reset_data() -> void:
		value = 1


var _manager: SKEntityManager
var _freed_manually: Array = []


func before_each() -> void:
	GameInfo.is_loading = false
	_manager = _ManagerFixture.new()
	add_child_autofree(_manager)
	SaveSystem.strict_integrity = true


func after_each() -> void:
	GameInfo.is_loading = false
	SaveSystem.strict_integrity = true
	SaveSystem._snapshot = {}
	for obj in _freed_manually:
		if is_instance_valid(obj):
			obj.free()
	_freed_manually.clear()
	# Remove any save files created by these tests.
	for f in ["audit_slot.dat", "audit_slot.dat.bak", "audit_primary.dat", "audit_primary.dat.bak"]:
		var path := "user://saves/%s" % f
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	if FileAccess.file_exists("user://audit_widget.tscn"):
		DirAccess.remove_absolute("user://audit_widget.tscn")


func _track(obj: Object) -> Object:
	_freed_manually.append(obj)
	return obj


func _make_entity(id: String, world: String = "audit_world") -> _EntityFixture:
	var e := _EntityFixture.new()
	e.name = id
	e.world = world
	_manager._add_entity_raw(e)
	return e


func _make_item(id: String, form_id: StringName, worth: int = 0) -> _EntityFixture:
	var e := _make_entity(id)
	e.form_id = form_id
	var ic := ItemComponent.new()
	ic.worth = worth
	e.add_child(ic)
	return e


## Build an NPC stub (outside the tree) wired to a parent entity.
func _make_npc(id: String) -> NPCComponent:
	var npc := NPCComponent.new()
	_track(npc)
	var body := _make_entity(id)
	npc.parent_entity = body
	return npc


func _make_module(npc: NPCComponent) -> Node:
	var module := ThreatModule.new()
	_track(module)
	module.link(npc)
	return module


func _make_raider(id: String, pos: Vector3) -> _EntityFixture:
	var raider := _make_entity(id)
	raider.position = pos
	raider.add_child(_NpcPresence.new()) # threatening component type
	return raider


func _arm_vigilance(npc: NPCComponent, module: Node, raider_id: String) -> void:
	npc.npc_opinions[StringName(raider_id)] = -100.0
	npc.perception_memory[StringName(raider_id)] = {
		&"visibility": 1.0,
		&"last_seen_position": Vector3.ZERO,
	}
	module._handle_perception_info(StringName(raider_id), StealthDetector.FSM.AWARE_VISIBLE)


# ── P0: vigilance state machine ──────────────────────────────────────────


func test_vigilance_has_no_worker_thread() -> void:
	var npc := _make_npc("npc_threadless")
	var module := _make_module(npc)
	var raider := _make_raider("raider_threadless", Vector3(0, 0, 15))
	_arm_vigilance(npc, module, "raider_threadless")
	assert_null(module.get("vigilant_thread"), "Thread-based vigilance must be gone.")
	assert_null(module.get("pull_out_of_thread"))
	assert_eq(module._vigilant_target, &"raider_threadless")
	module._clean_up()
	assert_eq(module._vigilant_target, &"")


func test_vigilance_warns_once_then_attacks() -> void:
	var npc := _make_npc("npc_warn")
	var module := _make_module(npc)
	var raider := _make_raider("raider_warn", Vector3(0, 0, 15)) # between rings
	_arm_vigilance(npc, module, "raider_warn")
	watch_signals(npc)
	module._process(0.15)
	assert_signal_emitted(npc, "warning")
	assert_false(npc.in_combat, "Between the rings the NPC only warns.")
	module._process(0.15)
	assert_signal_emit_count(npc, "warning", 1, "Warning is issued only once.")
	# Target closes into the attack ring.
	raider.position = Vector3(0, 0, 5)
	module._process(0.15)
	assert_true(npc.in_combat)
	assert_eq(module._vigilant_target, &"", "Vigilance ends when combat starts.")
	var enemies: Array = npc.goap_memory["enemies"]
	assert_eq(enemies.size(), 1)
	assert_eq(enemies[0], &"raider_warn")


func test_vigilance_decisions_are_interval_gated() -> void:
	var npc := _make_npc("npc_gate")
	var module := _make_module(npc)
	var raider := _make_raider("raider_gate", Vector3(0, 0, 15))
	_arm_vigilance(npc, module, "raider_gate")
	module.vigilance_interval = 0.15
	module._process(0.01) # first decision happens on the next frame
	assert_true(module._warned)
	raider.position = Vector3(0, 0, 5)
	module._process(0.05) # 0.06s since last decision — too soon
	assert_false(npc.in_combat)
	module._process(0.10) # 0.16s — decision fires
	assert_true(npc.in_combat)


func test_vigilance_disengages_out_of_range() -> void:
	var npc := _make_npc("npc_range")
	var module := _make_module(npc)
	_make_raider("raider_range", Vector3(0, 0, 25)) # beyond warn radius
	_arm_vigilance(npc, module, "raider_range")
	module._process(0.15)
	assert_false(npc.in_combat)
	assert_eq(module._vigilant_target, &"")


func test_vigilance_invalid_intervals_cannot_busy_loop() -> void:
	var npc := _make_npc("npc_interval")
	var module := _make_module(npc)
	_make_raider("raider_interval", Vector3(0, 0, 15))
	_arm_vigilance(npc, module, "raider_interval")
	watch_signals(npc)
	for interval in [0.0, -1.0]:
		module.vigilance_interval = interval
		module._process(0.15)
		assert_true(module._vigilance_elapsed >= 0.0)
		assert_true(module._vigilance_elapsed < 0.05)
	assert_signal_emit_count(npc, "warning", 1)


func test_vigilance_coalesces_missed_ticks_after_stall() -> void:
	var npc := _make_npc("npc_stall")
	var module := _CountingThreat.new()
	_track(module)
	module.link(npc)
	_make_raider("raider_stall", Vector3(0, 0, 15))
	_arm_vigilance(npc, module, "raider_stall")
	module._process(3600.0)
	assert_eq(module.decision_count, 1)
	assert_true(module._vigilance_elapsed < module.vigilance_interval)


func test_vigilance_disengages_on_world_change() -> void:
	var npc := _make_npc("npc_world")
	var module := _make_module(npc)
	var raider := _make_raider("raider_world", Vector3(0, 0, 15))
	_arm_vigilance(npc, module, "raider_world")
	module._process(0.15)
	assert_true(module._warned)
	raider.world = "some_other_world"
	module._process(0.15)
	assert_false(npc.in_combat)
	assert_eq(module._vigilant_target, &"")


func test_vigilance_disengages_when_target_removed() -> void:
	var npc := _make_npc("npc_gone")
	var module := _make_module(npc)
	_make_raider("raider_gone", Vector3(0, 0, 15))
	_arm_vigilance(npc, module, "raider_gone")
	_manager.remove_entity(&"raider_gone")
	module._process(0.15)
	assert_eq(module._vigilant_target, &"")
	assert_false(npc.in_combat)


func test_vigilance_stress_50_cycles_without_threads() -> void:
	var npc := _make_npc("npc_stress")
	var module := _make_module(npc)
	var raider := _make_raider("raider_stress", Vector3(0, 0, 15))
	for i in 50:
		_arm_vigilance(npc, module, "raider_stress")
		assert_eq(module._vigilant_target, &"raider_stress")
		module._process(0.15) # warn
		raider.position = Vector3(0, 0, 30)
		module._process(0.15) # disengage
		assert_eq(module._vigilant_target, &"", "Cycle %d left vigilance active." % i)
		assert_false(npc.in_combat)
		raider.position = Vector3(0, 0, 15)
	assert_null(module.get("vigilant_thread"))


func test_vigilance_50_simultaneous_npcs_cleanup_cleanly() -> void:
	var modules: Array = []
	for i in 50:
		var npc := _make_npc("npc_multi_%d" % i)
		var module := _make_module(npc)
		_make_raider("raider_multi_%d" % i, Vector3(0, 0, 15))
		_arm_vigilance(npc, module, "raider_multi_%d" % i)
		module._process(0.15)
		assert_null(module.get("vigilant_thread"))
		modules.append(module)
	for module in modules:
		module._clean_up()
		assert_eq(module._vigilant_target, &"")


func test_add_enemy_stores_refids_consistently() -> void:
	var npc := _make_npc("npc_enemies")
	var module := _make_module(npc)
	var a := _make_raider("raider_a", Vector3.ZERO)
	var b := _make_raider("raider_b", Vector3.ZERO)
	module._add_enemy(a)
	module._add_enemy(b)
	module._add_enemy(a) # duplicate
	var enemies: Array = npc.goap_memory["enemies"]
	assert_eq(enemies.size(), 2)
	for entry in enemies:
		assert_true(entry is StringName, "Enemies must be stable RefIDs, not objects.")
	assert_eq(enemies[0], &"raider_a")
	assert_eq(enemies[1], &"raider_b")


func test_hit_by_unknown_attacker_is_ignored() -> void:
	var npc := _make_npc("npc_hit")
	var module := _make_module(npc)
	module._aggress(null) # must not crash
	assert_false(npc.in_combat)


func test_hit_by_enemy_starts_combat() -> void:
	var npc := _make_npc("npc_hit2")
	var module := _make_module(npc)
	var raider := _make_raider("raider_hit2", Vector3.ZERO)
	npc.npc_opinions[&"raider_hit2"] = -100.0
	module._aggress(raider)
	assert_true(npc.in_combat)
	assert_eq(npc.goap_memory["enemies"], [&"raider_hit2"])


# ── P1: inventory transaction rules ──────────────────────────────────────


func test_add_money_rejects_negative() -> void:
	var inv := _StubInventory.new()
	add_child_autofree(inv)
	inv.currencies[&"snails"] = 100
	assert_false(inv.add_money(-50, &"snails"))
	assert_eq(inv.currencies[&"snails"], 100)
	assert_true(inv.add_money(25, &"snails"))
	assert_eq(inv.currencies[&"snails"], 125)


func test_remove_money_rejects_negative() -> void:
	var inv := _StubInventory.new()
	add_child_autofree(inv)
	inv.currencies[&"snails"] = 100
	# A negative "removal" used to silently ADD money.
	assert_false(inv.remove_money(-50, &"snails"))
	assert_eq(inv.currencies[&"snails"], 100)
	assert_true(inv.remove_money(30, &"snails"))
	assert_eq(inv.currencies[&"snails"], 70)


func test_remove_money_rejects_overdraft() -> void:
	var inv := _StubInventory.new()
	add_child_autofree(inv)
	inv.currencies[&"snails"] = 10
	assert_false(inv.remove_money(11, &"snails"))
	assert_eq(inv.currencies[&"snails"], 10, "Balance must not be clamped or go negative.")
	assert_false(inv.remove_money(5, &"other_currency"))
	assert_true(inv.remove_money(10, &"snails"))
	assert_eq(inv.currencies[&"snails"], 0)


func test_add_to_inventory_rejects_duplicate() -> void:
	var inv := _StubInventory.new()
	add_child_autofree(inv)
	_make_item("item_dup", &"trinket")
	assert_true(inv.add_to_inventory("item_dup"))
	assert_false(inv.add_to_inventory("item_dup"))
	assert_eq(inv.inventory.size(), 1)


func test_add_to_inventory_syncs_containment() -> void:
	var holder := _make_entity("holder")
	var holder_ic := InventoryComponent.new()
	holder.add_child(holder_ic)
	var item := _make_item("item_contained", &"trinket")
	assert_true(holder_ic.add_to_inventory("item_contained"))
	var ic := item.get_component("ItemComponent") as ItemComponent
	assert_eq(ic.contained_inventory, &"holder")
	assert_true(item.supress_spawning, "Contained items must not spawn in the world.")


func test_transfer_item_moves_and_validates() -> void:
	var src := _StubInventory.new()
	var dst := _StubInventory.new()
	add_child_autofree(src)
	add_child_autofree(dst)
	_make_item("item_transfer", &"trinket")
	src.add_to_inventory("item_transfer")
	# Not owned by dst -> refused.
	assert_false(dst.transfer_item_to(src, "item_transfer"))
	# Owned transfer succeeds and is atomic.
	assert_true(src.transfer_item_to(dst, "item_transfer"))
	assert_false(src.has_item("item_transfer"))
	assert_true(dst.has_item("item_transfer"))
	# Duplicate at destination refused.
	assert_false(src.transfer_item_to(dst, "item_transfer"))
	# Unknown item refused.
	assert_false(src.transfer_item_to(dst, "no_such_item"))


func test_transfer_money_atomic() -> void:
	var src := _StubInventory.new()
	var dst := _StubInventory.new()
	add_child_autofree(src)
	add_child_autofree(dst)
	src.currencies[&"snails"] = 100
	dst.currencies[&"snails"] = 10
	assert_true(src.transfer_money_to(dst, 40, &"snails"))
	assert_eq(src.currencies[&"snails"], 60)
	assert_eq(dst.currencies[&"snails"], 50)
	assert_false(src.transfer_money_to(dst, 1000, &"snails"))
	assert_eq(src.currencies[&"snails"], 60, "Failed transfer must not touch balances.")
	assert_eq(dst.currencies[&"snails"], 50)
	assert_false(src.transfer_money_to(dst, -5, &"snails"))
	assert_true(src.transfer_money_to(dst, 0, &"snails"))


# ── P1: equipment ownership ──────────────────────────────────────────────


func _make_equippable_item(id: String) -> _EntityFixture:
	var item := _make_item(id, &"sword")
	var ic := item.get_component("ItemComponent") as ItemComponent
	var ec := EquippableDataComponent.new()
	ec.valid_slots = [&"hand"]
	ic.add_child(ec)
	return item


func _make_actor(id: String, with_inventory: bool) -> _EntityFixture:
	var actor := _make_entity(id)
	if with_inventory:
		actor.add_child(InventoryComponent.new())
	actor.add_child(EquipmentComponent.new())
	return actor


func test_equip_requires_ownership() -> void:
	var actor := _make_actor("actor_own", true)
	_make_equippable_item("sword_own")
	var eq := actor.get_component("EquipmentComponent") as EquipmentComponent
	assert_false(eq.equip(&"sword_own", &"hand"), "Actor does not hold the item.")
	assert_false(eq.is_slot_occupied(&"hand").some())


func test_equip_succeeds_when_owned() -> void:
	var actor := _make_actor("actor_own2", true)
	_make_equippable_item("sword_own2")
	var inv := actor.get_component("InventoryComponent") as InventoryComponent
	var eq := actor.get_component("EquipmentComponent") as EquipmentComponent
	inv.add_to_inventory("sword_own2")
	assert_true(eq.equip(&"sword_own2", &"hand"))
	assert_true(eq.is_item_equipped(&"sword_own2", &"hand"))


func test_equip_without_inventory_component_allowed() -> void:
	# Creatures/NPCs without inventories may still carry default gear.
	var actor := _make_actor("actor_noinv", false)
	_make_equippable_item("sword_noinv")
	var eq := actor.get_component("EquipmentComponent") as EquipmentComponent
	assert_true(eq.equip(&"sword_noinv", &"hand"))


func test_equip_rejects_invalid_slot() -> void:
	var actor := _make_actor("actor_slot", true)
	_make_equippable_item("sword_slot")
	var inv := actor.get_component("InventoryComponent") as InventoryComponent
	var eq := actor.get_component("EquipmentComponent") as EquipmentComponent
	inv.add_to_inventory("sword_slot")
	assert_false(eq.equip(&"sword_slot", &"foot"))


# ── P1: transactional crafting + create_entity ───────────────────────────


func _register_widget_template() -> void:
	var root := SKEntity.new()
	root.name = "widget"
	root.form_id = &"widget"
	root.world = "audit_world"
	root.unique = false
	var ic := ItemComponent.new()
	root.add_child(ic)
	ic.owner = root
	var scene := PackedScene.new()
	assert_eq(scene.pack(root), OK)
	ResourceSaver.save(scene, "user://audit_widget.tscn")
	root.free()
	_manager.disk_assets[&"widget"] = "user://audit_widget.tscn"


func _make_crafter_with_scraps(count: int) -> _EntityFixture:
	var crafter := _make_entity("crafter")
	crafter.add_child(InventoryComponent.new())
	var inv := crafter.get_component("InventoryComponent") as InventoryComponent
	for i in count:
		var scrap := _make_item("scrap_%d" % i, &"scrap")
		inv.add_to_inventory(scrap.name)
	return crafter


func _make_station(recipe: SKRecipe) -> SKCraftingStation:
	var station := SKCraftingStation.new()
	add_child_autofree(station)
	station.recipes.append(recipe)
	return station


func _widget_recipe(output_count: int = 1) -> SKRecipe:
	var recipe := SKRecipe.new()
	recipe.id = &"widget"
	recipe.ingredients = {&"scrap": 2}
	recipe.output_item = &"widget"
	recipe.output_count = output_count
	return recipe


func test_create_entity_unknown_form_returns_empty() -> void:
	assert_eq(_manager.create_entity(&"no_such_form"), &"")
	assert_eq(_manager.create_entity(&""), &"")


func test_create_entity_spawns_registered_form() -> void:
	_register_widget_template()
	var id := _manager.create_entity(&"widget")
	assert_ne(id, &"")
	var e := _manager.get_entity(id)
	assert_not_null(e)
	assert_eq(e.form_id, &"widget")


func test_craft_unknown_output_preserves_ingredients() -> void:
	# The audit acceptance test: a failed output must never eat materials.
	var crafter := _make_crafter_with_scraps(2)
	var inv := crafter.get_component("InventoryComponent") as InventoryComponent
	var station := _make_station(_widget_recipe())
	watch_signals(station)
	assert_false(station.craft(&"widget", crafter))
	assert_signal_emitted(station, "craft_failed")
	assert_eq(inv.inventory.size(), 2, "Ingredients must survive a failed craft.")
	assert_eq(inv.count_item_by_data("scrap"), 2)


func test_craft_missing_ingredients_fails() -> void:
	_register_widget_template()
	var crafter := _make_crafter_with_scraps(1)
	var inv := crafter.get_component("InventoryComponent") as InventoryComponent
	var station := _make_station(_widget_recipe())
	assert_false(station.craft(&"widget", crafter))
	assert_eq(inv.inventory.size(), 1)


func test_craft_success_consumes_and_delivers() -> void:
	_register_widget_template()
	var crafter := _make_crafter_with_scraps(2)
	var inv := crafter.get_component("InventoryComponent") as InventoryComponent
	var station := _make_station(_widget_recipe())
	watch_signals(station)
	assert_true(station.craft(&"widget", crafter))
	assert_signal_emitted(station, "craft_succeeded")
	assert_eq(inv.count_item_by_data("scrap"), 0)
	assert_eq(inv.count_item_by_data("widget"), 1)
	# Crafted output is contained, not loose in the world.
	for ref_id in inv.inventory:
		var ic := ItemComponent.get_item_component(StringName(ref_id))
		assert_eq(ic.contained_inventory, &"crafter")


func test_craft_multi_output() -> void:
	_register_widget_template()
	var crafter := _make_crafter_with_scraps(2)
	var inv := crafter.get_component("InventoryComponent") as InventoryComponent
	var station := _make_station(_widget_recipe(3))
	assert_true(station.craft(&"widget", crafter))
	assert_eq(inv.count_item_by_data("widget"), 3)


# ── P1: save integrity and recovery ──────────────────────────────────────


func _valid_snapshot() -> Dictionary:
	var data := {
		"schema_version": SaveSystem.SAVE_SCHEMA_VERSION,
		"game_info": {},
		"entity_data": {},
		"other_data": {},
	}
	# Normalize through JSON exactly like save() does, so the checksum matches
	# the representation the loader validates (ints become floats, etc.).
	var normalized: Dictionary = SaveSystem._deserialize(SaveSystem._serialize(data))
	normalized["checksum"] = SaveSystem._compute_checksum(SaveSystem._serialize(normalized))
	return normalized


func _corrupt(snapshot: Dictionary) -> Dictionary:
	var bad := snapshot.duplicate(true)
	bad["game_info"]["injected"] = {"value": 1} # content changed, checksum stale
	return bad


func test_strict_integrity_rejects_corrupted_snapshot() -> void:
	SaveSystem.strict_integrity = true
	watch_signals(SaveSystem)
	assert_false(SaveSystem.restore_snapshot(_corrupt(_valid_snapshot())))
	assert_signal_emitted(SaveSystem, "save_corrupted")
	assert_signal_not_emitted(SaveSystem, "load_complete")
	preload("res://tests/gut_compat.gd").push_errors(self, 1)


func test_lenient_integrity_restores_corrupted_snapshot() -> void:
	SaveSystem.strict_integrity = false
	watch_signals(SaveSystem)
	assert_true(SaveSystem.restore_snapshot(_corrupt(_valid_snapshot())))
	assert_signal_emitted(SaveSystem, "load_complete")


func test_valid_snapshot_restores_in_strict_mode() -> void:
	SaveSystem.strict_integrity = true
	assert_true(SaveSystem.restore_snapshot(_valid_snapshot()))


func test_checksum_survives_indent_toggle() -> void:
	var key := "skelerealms/savegame_indents"
	var original: Variant = ProjectSettings.get_setting(key)
	ProjectSettings.set_setting(key, true)
	var data := _valid_snapshot() # checksum computed with tab indentation
	ProjectSettings.set_setting(key, false)
	assert_true(SaveSystem._checksum_valid(data),
		"Changing indentation must not invalidate an intact save.")
	ProjectSettings.set_setting(key, original)


func _write_save_file(path: String, data: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute("user://saves/")
	var f := FileAccess.open(path, FileAccess.WRITE)
	assert_not_null(f)
	f.store_string(SaveSystem._serialize(data))
	f.close()


func test_load_game_recovers_from_backup() -> void:
	var good := _valid_snapshot()
	_write_save_file("user://saves/audit_primary.dat", _corrupt(good))
	_write_save_file("user://saves/audit_primary.dat.bak", good)
	watch_signals(SaveSystem)
	assert_true(SaveSystem.load_game("user://saves/audit_primary.dat"),
		"Corrupt primary must fall back to the known-good backup.")
	assert_signal_emitted(SaveSystem, "save_corrupted")
	assert_signal_emitted(SaveSystem, "load_complete")
	preload("res://tests/gut_compat.gd").push_errors(self, 1)


func test_load_game_fails_when_backup_also_corrupt() -> void:
	var bad := _corrupt(_valid_snapshot())
	_write_save_file("user://saves/audit_primary.dat", bad)
	_write_save_file("user://saves/audit_primary.dat.bak", bad)
	assert_false(SaveSystem.load_game("user://saves/audit_primary.dat"))
	preload("res://tests/gut_compat.gd").push_errors(self, 2)


func test_save_writes_known_good_backup() -> void:
	var marker := _SaveMarker.new()
	marker.name = "audit_marker"
	add_child_autofree(marker)
	marker.add_to_group("savegame_other")

	marker.value = 1
	SaveSystem.save("audit_slot")
	assert_true(FileAccess.file_exists("user://saves/audit_slot.dat"))
	assert_false(FileAccess.file_exists("user://saves/audit_slot.dat.bak"),
		"No backup on the first save of a slot.")

	marker.value = 2
	SaveSystem.save("audit_slot")
	assert_true(FileAccess.file_exists("user://saves/audit_slot.dat.bak"))

	var primary := SaveSystem._read_save_file("user://saves/audit_slot.dat")
	var backup := SaveSystem._read_save_file("user://saves/audit_slot.dat.bak")
	assert_eq(int(primary["other_data"]["audit_marker"]["value"]), 2)
	assert_eq(int(backup["other_data"]["audit_marker"]["value"]), 1,
		"Backup must hold the previous known-good save.")
	assert_true(SaveSystem._checksum_valid(primary))
	assert_true(SaveSystem._checksum_valid(backup))


func test_list_saves_excludes_backups_and_temp_files() -> void:
	SaveSystem.save("audit_slot")
	var f := FileAccess.open("user://saves/audit_leftover.tmp", FileAccess.WRITE)
	f.store_string("{}")
	f.close()
	var saves := SaveSystem.list_saves()
	assert_true(saves.has("audit_slot.dat"))
	assert_false(saves.has("audit_slot.dat.bak"))
	assert_false(saves.has("audit_leftover.tmp"))
	DirAccess.remove_absolute("user://saves/audit_leftover.tmp")


func test_invalid_slot_names_rejected() -> void:
	SaveSystem.save("../evil")
	assert_false(FileAccess.file_exists("user://saves/../evil.dat"))
	assert_false(SaveSystem.load_slot("../evil"))
	assert_false(SaveSystem.load_slot("a/b"))
	assert_false(SaveSystem.load_slot(""))
	assert_false(SaveSystem._valid_slot_name("has space"))
	assert_true(SaveSystem._valid_slot_name("quicksave_1-A"))
	preload("res://tests/gut_compat.gd").push_errors(self, 4)


# ── Barter: sign-aware atomic money flow ─────────────────────────────────


func _make_barter_pair(vendor_snails: int, customer_snails: int) -> Array:
	var vendor := _StubInventory.new()
	var customer := _StubInventory.new()
	add_child_autofree(vendor)
	add_child_autofree(customer)
	vendor.currencies[&"snails"] = vendor_snails
	customer.currencies[&"snails"] = customer_snails
	var vendor_entity := _StubEntity.new()
	vendor_entity.name = "vendor_entity"
	var customer_entity := _StubEntity.new()
	customer_entity.name = "customer_entity"
	vendor_entity._components["InventoryComponent"] = vendor
	customer_entity._components["InventoryComponent"] = customer
	vendor.parent_entity = vendor_entity
	customer.parent_entity = customer_entity
	_manager._add_entity_raw(vendor_entity)
	_manager._add_entity_raw(customer_entity)
	return [vendor, customer]


func test_accept_barter_buying_moves_money_to_vendor() -> void:
	var pair := _make_barter_pair(100, 100)
	var vendor: _StubInventory = pair[0]
	var customer: _StubInventory = pair[1]
	var item := _make_item("ware", &"ware", 50)
	assert_true(vendor.add_to_inventory("ware"))
	var bs := BarterSystem.new()
	add_child_autofree(bs)
	bs.current_transaction = Transaction.new(vendor, customer)
	bs.buy_item("ware") # customer buys -> negative total
	assert_true(bs.accept_barter(1.0, 1.0, &"snails"))
	assert_eq(vendor.currencies[&"snails"], 150)
	assert_eq(customer.currencies[&"snails"], 50)
	# Bought items move from the vendor to the customer.
	assert_true(customer.has_item("ware"))
	assert_false(vendor.has_item("ware"))
	var ic := item.get_component("ItemComponent") as ItemComponent
	assert_eq(ic.contained_inventory, &"customer_entity")


func test_accept_barter_selling_moves_money_to_customer() -> void:
	var pair := _make_barter_pair(100, 100)
	var vendor: _StubInventory = pair[0]
	var customer: _StubInventory = pair[1]
	_make_item("ware2", &"ware", 50)
	customer.add_to_inventory("ware2")
	var bs := BarterSystem.new()
	add_child_autofree(bs)
	bs.current_transaction = Transaction.new(vendor, customer)
	bs.sell_item("ware2") # customer sells -> positive total
	assert_true(bs.accept_barter(1.0, 1.0, &"snails"))
	assert_eq(vendor.currencies[&"snails"], 50)
	assert_eq(customer.currencies[&"snails"], 150)
	assert_true(vendor.has_item("ware2"))
	assert_false(customer.has_item("ware2"))


func test_accept_barter_rejects_unaffordable_purchase() -> void:
	var pair := _make_barter_pair(100, 10)
	var vendor: _StubInventory = pair[0]
	var customer: _StubInventory = pair[1]
	_make_item("ware3", &"ware", 50)
	assert_true(vendor.add_to_inventory("ware3"))
	var bs := BarterSystem.new()
	add_child_autofree(bs)
	bs.current_transaction = Transaction.new(vendor, customer)
	bs.buy_item("ware3")
	assert_false(bs.accept_barter(1.0, 1.0, &"snails"))
	assert_eq(vendor.currencies[&"snails"], 100, "Failed barter must not move money.")
	assert_eq(customer.currencies[&"snails"], 10)
