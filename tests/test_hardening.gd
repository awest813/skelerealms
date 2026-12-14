extends GutTest
## Regression coverage for the second framework hardening pass: entity lifecycle,
## item containment, save rehydration/reset, loot bounds, poise/resistances,
## NPC combat state, damage types, progression persistence and schedule time.


const DefaultDamageModule := preload("res://scripts/ai/Modules/default_damage_module.gd")
const DefaultMovementModule := preload("res://scripts/ai/Modules/default_movement.gd")


class _ManagerFixture extends SKEntityManager:
	func _ready() -> void:
		pass


class _EntityFixture extends SKEntity:
	func _process(_delta: float) -> void:
		pass


class _LifecycleProbe extends SKEntityComponent:
	var calls: int = 0

	func _entity_ready() -> void:
		calls += 1


var _manager: SKEntityManager


func before_each() -> void:
	_manager = _ManagerFixture.new()
	add_child_autofree(_manager)
	SaveSystem._snapshot = {}


func after_each() -> void:
	SaveSystem._snapshot = {}
	SaveSystem.strict_integrity = true


func _pack(root: SKEntity) -> PackedScene:
	for child in root.get_children():
		child.owner = root
		for grandchild in child.get_children():
			grandchild.owner = root
	var scene := PackedScene.new()
	assert_eq(scene.pack(root), OK)
	return scene


func _entity(id: String) -> _EntityFixture:
	var e := _EntityFixture.new()
	e.name = id
	_manager._add_entity_raw(e)
	return e


func _item_scene(id: String) -> PackedScene:
	var root := SKEntity.new()
	root.name = id
	root.form_id = StringName(id)
	root.unique = true
	var interactive := InteractiveComponent.new()
	root.add_child(interactive)
	var item := ItemComponent.new()
	root.add_child(item)
	var scene := _pack(root)
	root.free()
	return scene


func test_scene_entity_lifecycle_runs_once_and_initializes_poise() -> void:
	var root := SKEntity.new()
	root.name = "lifecycle_entity"
	var probe := _LifecycleProbe.new()
	probe.name = "Probe"
	root.add_child(probe)
	var combatant := CombatantComponent.new()
	root.add_child(combatant)
	var scene := _pack(root)
	root.free()

	var entity := _manager.add_entity(scene)
	assert_not_null(entity)
	var live_probe := entity.get_node("Probe") as _LifecycleProbe
	var live_combatant := entity.get_node("CombatantComponent") as CombatantComponent
	assert_eq(live_probe.calls, 1, "Authored components get exactly one entity-ready call.")
	assert_eq(live_combatant.poise, live_combatant.max_poise, "Poise starts full without a manual workaround.")


func test_item_pickup_uses_lifecycle_wiring_and_updates_containment() -> void:
	var holder := _entity("Player")
	var inventory := InventoryComponent.new()
	holder.add_child(inventory)
	var item := _manager.add_entity(_item_scene("pickup_item"))
	assert_not_null(item)

	var interactive := item.get_component("InteractiveComponent") as InteractiveComponent
	var item_component := item.get_component("ItemComponent") as ItemComponent
	assert_not_null(interactive)
	assert_not_null(item_component)
	interactive.interact_by_player()

	assert_true(inventory.has_item("pickup_item"), "Item interaction moves the item into the holder inventory.")
	assert_eq(item_component.contained_inventory, &"Player")
	assert_true(item.supress_spawning)


func test_inventory_rejects_cross_inventory_duplicate_and_clears_removal() -> void:
	var holder_a := _entity("holder_a")
	var inv_a := InventoryComponent.new()
	holder_a.add_child(inv_a)
	var holder_b := _entity("holder_b")
	var inv_b := InventoryComponent.new()
	holder_b.add_child(inv_b)
	var item := _manager.add_entity(_item_scene("shared_item"))
	var item_component := item.get_component("ItemComponent") as ItemComponent

	assert_true(inv_a.add_to_inventory("shared_item"))
	assert_false(inv_b.add_to_inventory("shared_item"), "One RefID cannot belong to two inventories.")
	inv_a.remove_from_inventory("shared_item")
	assert_eq(item_component.contained_inventory, ItemComponent.NONE, "Removal clears the item pointer.")
	assert_false(item.supress_spawning)
	assert_true(inv_b.add_to_inventory("shared_item"))


func test_loot_x_of_item_terminates_with_empty_children() -> void:
	var x_of := SKLTXOfItem.new()
	var table := SKLootTable.new()
	var empty := SKLTItemChance.new()
	empty.chance = 0.0
	table.add_child(empty)
	x_of.add_child(table)
	add_child_autofree(x_of)
	assert_eq(x_of.resolve().size(), 0, "Empty child results must not spin forever.")


func test_generated_inventory_accepts_loot_currency_dictionary() -> void:
	var entity := _entity("generated_merchant")
	var inventory := InventoryComponent.new()
	var table := SKLootTable.new()
	var currency := SKLTCurrency.new()
	currency.currency = &"silver"
	currency.amount_min = 4
	currency.amount_max = 4
	table.add_child(currency)
	inventory.add_child(table)
	entity.add_child(inventory)
	inventory.currencies[&"old_tokens"] = 1
	inventory.on_generate()
	assert_eq(inventory.currencies[&"silver"], 4)
	assert_eq(inventory.currencies[&"old_tokens"], 1, "Rolled money adds to the purse.")


func test_hitbox_deduplicates_by_owner_entity() -> void:
	var hitbox := SKHitbox.new()
	hitbox.owner_entity_ref = &"attacker"
	var head := SKHurtbox.new()
	head.owner_entity_ref = &"target"
	var torso := SKHurtbox.new()
	torso.owner_entity_ref = &"target"
	var count := [0]
	hitbox.hit_registered.connect(func(_hurtbox: SKHurtbox) -> void: count[0] += 1)
	hitbox.active = true
	hitbox._on_area_entered(head)
	hitbox._on_area_entered(torso)
	assert_eq(count[0], 1, "Multiple hurtboxes on one body are one hit per swing.")
	hitbox.free()
	head.free()
	torso.free()


func test_combatant_json_load_restores_typed_resistances_and_break_latch() -> void:
	var combatant := CombatantComponent.new()
	combatant.resistances[&"fire"] = 0.5
	combatant.poise = 0.0
	combatant.apply_poise_damage(1.0)
	var data: Dictionary = JSON.parse_string(JSON.stringify(combatant.save()))
	var fresh := CombatantComponent.new()
	fresh.load_data(data)
	assert_almost_eq(fresh.get_resistance(&"fire"), 0.5, 0.001)
	assert_false(fresh.apply_poise_damage(1.0), "A restored broken poise stays broken.")
	combatant.free()
	fresh.free()


func test_npc_combat_target_tracks_living_enemy_and_ends_when_gone() -> void:
	var body := _entity("combat_npc")
	var npc := NPCComponent.new()
	body.add_child(npc)
	var enemy := _entity("combat_enemy")
	var vitals := VitalsComponent.new()
	enemy.add_child(vitals)

	npc.set_combat_target(enemy.name)
	assert_true(npc.in_combat)
	assert_eq(npc.get_combat_target(), &"combat_enemy")
	_manager.remove_entity(enemy.name)
	assert_eq(npc.refresh_combat_target(), &"", "A removed target clears combat.")
	assert_false(npc.in_combat)
	assert_false(npc.get_combat_target() != &"")


func test_default_damage_module_applies_ballistic_damage() -> void:
	var body := _entity("damage_target")
	var damageable := DamageableComponent.new()
	body.add_child(damageable)
	var vitals := VitalsComponent.new()
	body.add_child(vitals)
	var npc := NPCComponent.new()
	body.add_child(npc)
	var module := DefaultDamageModule.new()
	module.link(npc)
	module.initialize()

	damageable.damage(DamagePacket.new("attacker", {&"ballistic": 10.0}))
	assert_almost_eq(vitals.vitals["health"], 90.0, 0.001, "Unknown/ballistic damage types use full damage.")
	module.free()


func test_default_movement_connects_to_puppet_request() -> void:
	var body := _entity("movement_npc")
	var npc := NPCComponent.new()
	body.add_child(npc)
	var module := DefaultMovementModule.new()
	module.link(npc)
	module.initialize()
	assert_true(npc.puppet_request_move.is_connected(module.move))
	module.free()


func test_skills_component_persists_level() -> void:
	var skills := SkillsComponent.new()
	skills.level = 4
	skills.character_xp = 12
	var fresh := SkillsComponent.new()
	fresh.load_data(JSON.parse_string(JSON.stringify(skills.save())))
	assert_eq(fresh.level, 4)
	assert_eq(fresh.character_xp, 12)
	skills.free()
	fresh.free()


func test_timestamp_compare_flags_and_overnight_window() -> void:
	var stamp := Timestamp.build_from_world_timestamp()
	assert_true(stamp.use_minute)
	assert_true(stamp.use_hour)

	var from := Timestamp.new()
	from.compare = 0b00011
	from.hour = 22
	from.minute = 0
	var to := Timestamp.new()
	to.compare = 0b00011
	to.hour = 6
	to.minute = 0
	var current := Timestamp.new()
	current.compare = 0b00011
	current.hour = 23
	current.minute = 0
	assert_true(current.is_in_between(from, to), "Overnight windows must wrap.")
	current.hour = 7
	assert_false(current.is_in_between(from, to))


func test_non_unique_saved_entity_rehydrates_with_saved_refid() -> void:
	var root := SKEntity.new()
	root.name = "widget_template"
	root.form_id = &"widget"
	root.unique = false
	var inventory := InventoryComponent.new()
	root.add_child(inventory)
	var scene := _pack(root)
	root.free()
	var path := "user://hardening_widget.tscn"
	assert_eq(ResourceSaver.save(scene, path), OK)
	_manager.disk_assets[&"widget"] = path

	SaveSystem._snapshot = {
		"entity_data": {
			"saved_widget": {
				"entity_data": {
					"form_id": "widget",
					"world": "test_world",
					"position": [1.0, 2.0, 3.0],
					"rotation": [0.0, 0.0, 0.0, 1.0],
					"unique": false,
				},
				"components": {
					"InventoryComponent": {"inventory": ["kept"], "currencies": {}, "ammo": {}},
				},
			},
		},
	}
	var restored := _manager.get_entity(&"saved_widget")
	assert_not_null(restored, "A saved non-unique entity must rehydrate under its saved RefID.")
	assert_eq(restored.name, "saved_widget")
	assert_eq(restored.form_id, &"widget")
	assert_true(restored.get_component("InventoryComponent").has_item("kept"))
	DirAccess.remove_absolute(path)


func test_reset_data_restores_template_component_state() -> void:
	var root := SKEntity.new()
	root.name = "resettable"
	root.form_id = &"resettable"
	var inventory := InventoryComponent.new()
	root.add_child(inventory)
	var scene := _pack(root)
	root.free()
	var path := "user://hardening_reset.tscn"
	assert_eq(ResourceSaver.save(scene, path), OK)
	_manager.disk_assets[&"resettable"] = path

	var entity := _manager.add_entity(scene)
	var live_inventory := entity.get_component("InventoryComponent") as InventoryComponent
	live_inventory.add_money(10, &"credits")
	entity.reset_data()
	assert_eq(live_inventory.currencies.get(&"credits", 0), 0, "Reset returns component state to the template.")
	DirAccess.remove_absolute(path)


func test_removed_entity_does_not_resurrect() -> void:
	var entity := _entity("gone_entity")
	assert_not_null(entity)
	_manager.remove_entity("gone_entity")
	assert_null(_manager.get_entity(&"gone_entity"), "Removed entities stay gone for the session.")


func test_crime_round_trip_through_json() -> void:
	CrimeMaster.crimes.clear()
	var saved := {
		"crime": {
			"test_coven": {
				"punished": [],
				"unpunished": [{
					"crime_type": "theft",
					"perpetrator": "perp",
					"victim": "victim",
					"witnesses": ["witness"],
				}],
			},
		},
	}
	CrimeMaster.load_data(JSON.parse_string(JSON.stringify(saved)))
	assert_eq(CrimeMaster.max_crime_severity(&"perp", &"test_coven"), 1)
	assert_eq(CrimeMaster.bounty_for_coven(&"perp", &"test_coven"), 500)
	CrimeMaster.crimes.clear()


func test_puppet_spawner_is_idempotent() -> void:
	var body := _entity("spawner_owner")
	var spawner := PuppetSpawnerComponent.new()
	body.add_child(spawner)
	var template := Node3D.new()
	template.name = "Puppet"
	var packed := PackedScene.new()
	assert_eq(packed.pack(template), OK)
	template.free()
	spawner.prefab = packed

	spawner.spawn()
	spawner.spawn()
	assert_eq(spawner.get_child_count(), 1, "A second spawn request reuses the puppet.")
	assert_not_null(spawner.puppet)


func test_recipe_skill_requirement_reads_skill_dictionary() -> void:
	var recipe := SKRecipe.new()
	recipe.required_skill = &"smithing"
	recipe.required_skill_level = 50
	var attributes := AttributesComponent.new()
	attributes.attributes[&"smithing"] = 1
	assert_false(recipe.meets_skill_requirement(attributes))
	attributes.attributes[&"smithing"] = 60
	assert_true(recipe.meets_skill_requirement(attributes))
	attributes.free()


func test_status_effect_host_applies_indexes_and_removes() -> void:
	var effect := StatusEffect.new()
	effect.name = &"burning"
	effect.tags = [&"fire"]
	SkeleRealmsGlobal.status_effects["burning"] = effect
	var host := StatusEffectHost.new()
	add_child_autofree(host)
	host.add_effect(&"burning")
	assert_true(host.has_effect(&"burning"))
	assert_true(host.has_effect_with_tag(&"fire"))
	host.remove_effect(&"burning")
	assert_false(host.has_effect(&"burning"))
	assert_false(host.has_effect_with_tag(&"fire"))
	SkeleRealmsGlobal.status_effects.erase("burning")


func test_effects_component_spreads_message_arguments() -> void:
	var body := _entity("effect_body")
	var damageable := DamageableComponent.new()
	body.add_child(damageable)
	var effects := EffectsComponent.new()
	body.add_child(effects)
	var captured: Array = []
	damageable.damaged.connect(func(info: DamageInfo) -> void: captured.append(info))
	effects.host.send_message(&"damage", [DamagePacket.new("attacker", {&"blunt": 5.0})])
	assert_eq(captured.size(), 1, "Status-effect damage args are spread into component handlers.")


func test_spell_hand_duplicates_shared_spell_resource() -> void:
	var spell := Spell.new()
	var first := SpellHand.new()
	var second := SpellHand.new()
	add_child_autofree(first)
	add_child_autofree(second)
	first.load_spell(spell)
	second.load_spell(spell)
	assert_eq(first._active_spell._caster, first)
	assert_eq(second._active_spell._caster, second)


func test_npc_spawn_point_uses_its_world_transform() -> void:
	var scene := _item_scene("spawned_npc")
	var point := NPCSpawnPoint.new()
	point.mode = 1
	point.position = Vector3(5, 0, 5)
	point.rotation.y = 0.25
	point.hide()
	var option := NPCTemplateOption.new()
	option.template = scene
	option.chance = 1.0
	var missing := NPCTemplateOption.new()
	var disabled := NPCTemplateOption.new()
	disabled.template = scene
	disabled.chance = 0.0
	point.templates = [null, missing, disabled, option]
	var previous_world := GameInfo.world
	GameInfo.world = &"test_world"
	var parent := Node3D.new()
	parent.position = Vector3(40, 2, -9)
	parent.rotation.y = 1.2
	add_child_autofree(parent)
	parent.add_child(point)
	assert_false(_manager.entities.has(&"spawned_npc"), "A hidden point waits until it becomes visible.")
	assert_false(disabled.resolve(), "A zero-chance option never passes.")
	point.show()
	var spawned := _manager.get_entity(&"spawned_npc")
	assert_not_null(spawned)
	assert_eq(spawned.position, point.global_position)
	assert_true(Basis(spawned.rotation).is_equal_approx(point.global_basis), "Spawns use the authored global facing.")
	assert_eq(spawned.world, "test_world")
	GameInfo.world = previous_world


func test_runtime_added_script_component_collects_components() -> void:
	var entity := _entity("script_host")
	var scripts := ScriptComponent.new()
	entity.add_component(scripts)
	var inventory := InventoryComponent.new()
	entity.add_component(inventory)
	await get_tree().process_frame
	assert_true(scripts._components.has("InventoryComponent"), "Runtime-added ScriptComponents see sibling components.")


func test_locked_interactive_objects_surface_hints() -> void:
	var animated := AnimatedInteractiveObject.new()
	animated.name = "animated_locked"
	animated.starts_open = true
	add_child_autofree(animated)
	assert_eq(animated.interact_verb, "Close", "starts_open must set the close verb.")
	animated.locked = true
	var hints: Array = []
	animated.locked_attempted.connect(func(id: String) -> void: hints.append(id))
	animated.interact("player")
	assert_eq(hints, ["player"], "Locked interaction is reported to the game.")

	var door := SwingDoorObject.new()
	door.name = "swing_locked"
	door.is_locked = true
	add_child_autofree(door)
	var door_hints: Array = []
	door.hint_requested.connect(func(text: String) -> void: door_hints.append(text))
	door.interact("player")
	assert_eq(door_hints, [door.locked_hint], "Locked doors surface their configured hint.")
