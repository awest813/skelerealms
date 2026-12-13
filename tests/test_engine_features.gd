extends GutTest

class TestManager extends SKEntityManager:
	func _ready() -> void:
		pass

var manager:SKEntityManager


func before_each() -> void:
	manager = TestManager.new()
	add_child_autofree(manager)


func _actor(ref:StringName, components:Array[Node]) -> SKEntity:
	var actor := SKEntity.new()
	actor.name = ref
	actor.set_process(false)
	for component in components:
		actor.add_child(component)
	manager._add_entity_raw(actor)
	return actor


func test_inventory_browser_transfers_selected_reference_and_enforces_capacity() -> void:
	var source := InventoryComponent.new()
	var target := InventoryComponent.new()
	target.item_capacity = 0
	_actor(&"owner", [source])
	_actor(&"recipient", [target])
	var item := ItemComponent.new()
	_actor(&"useful_part", [item])
	assert_true(source.add_to_inventory("useful_part"))
	var browser := SKInventoryBrowser.new()
	add_child_autofree(browser)
	browser.bind_inventory(source, target)
	assert_eq(browser._list.item_count, 1)
	browser._list.select(0)
	browser._transfer_selected()
	assert_true(source.has_item("useful_part"))
	assert_eq(item.contained_inventory, &"owner")
	target.item_capacity = 1
	browser._transfer_selected()
	assert_true(target.has_item("useful_part"))
	assert_eq(browser._list.item_count, 0)
	assert_eq(item.contained_inventory, &"recipient")


func test_map_click_writes_waypoint_and_minimap_centres_player() -> void:
	var map := SKMapManager.new()
	add_child_autofree(map)
	var view := SKMapView.new()
	view.manager = map
	view.world_id = &"region"
	view.size = Vector2(400, 200)
	view.world_bounds = Rect2(-100, -100, 200, 200)
	add_child_autofree(view)
	var click := InputEventMouseButton.new()
	click.pressed = true
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = Vector2(300, 50)
	view._gui_input(click)
	assert_eq(map.get_waypoint(&"region"), Vector3(50, 0, -50))
	var player := Node3D.new()
	add_child_autofree(player)
	player.position = Vector3(13, 2, 55)
	var mini := SKMinimap.new()
	mini.player = player
	mini.size = Vector2(160, 160)
	add_child_autofree(mini)
	assert_eq(mini.world_to_map(player.position), Vector2(80, 80))
	assert_eq(mini.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	var restored := SKMapManager.new()
	autofree(restored)
	restored.load_data(map.save())
	assert_eq(restored.get_waypoint(&"region"), Vector3(50, 0, -50))


func test_dialogue_camera_restores_original_even_if_speaker_is_removed() -> void:
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	add_child_autofree(viewport)
	var original := Camera3D.new()
	viewport.add_child(original)
	original.fov = 77
	original.make_current()
	var speaker := Node3D.new()
	speaker.position = Vector3(1, 0, -4)
	viewport.add_child(speaker)
	var camera := SKDialogueCamera.new()
	camera.transition_seconds = 0
	viewport.add_child(camera)
	assert_true(camera.focus(speaker))
	await get_tree().process_frame
	assert_ne(viewport.get_camera_3d(), original)
	assert_eq(viewport.get_camera_3d().fov, 42.0)
	assert_eq(original.fov, 77.0)
	camera._on_dialogue_ended(&"test")
	assert_eq(viewport.get_camera_3d(), original)
	assert_true(camera.focus(speaker))
	speaker.free()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_eq(viewport.get_camera_3d(), original)


func test_settlement_rejects_duplicate_payment_and_restores_build_after_dismantle() -> void:
	var payer := InventoryComponent.new()
	_actor(&"builder", [payer])
	payer.add_money(15, &"coins")
	var settlement := SKSettlement.new()
	var sockets := Node3D.new()
	settlement.add_child(sockets)
	settlement.sockets = sockets
	var anchor := Marker3D.new()
	anchor.name = "A"
	sockets.add_child(anchor)
	var kit := SKSettlementBlueprint.new()
	kit.id = &"bench"
	kit.currency = &"coins"
	kit.cost = 10
	var prop := Node3D.new()
	kit.scene = PackedScene.new()
	kit.scene.pack(prop)
	prop.free()
	settlement.blueprints = [kit]
	add_child_autofree(settlement)
	assert_false(settlement.build(&"WrongSocket", &"bench", payer))
	assert_true(settlement.build(&"A", &"bench", payer))
	assert_false(settlement.build(&"A", &"bench", payer))
	assert_eq(payer.currencies[&"coins"], 5)
	var saved := settlement.save()
	assert_true(settlement.dismantle(&"A"))
	assert_false(settlement.build(&"A", &"bench", payer))
	settlement.load_data(saved)
	assert_eq(settlement.building_at(&"A"), &"bench")
	assert_eq(anchor.get_child_count(), 1)
	assert_eq(payer.currencies[&"coins"], 5)


func test_follower_gear_honours_capacity_and_recruited_roster_survives_stale_cleanup() -> void:
	var inventory := InventoryComponent.new()
	_actor(&"player_fixture", [inventory])
	var cargo := InventoryComponent.new()
	var component := CompanionComponent.new()
	component.carry_capacity = 0
	var follower := _actor(&"follower_fixture", [cargo, component])
	_actor(&"kit", [ItemComponent.new()])
	inventory.add_to_inventory("kit")
	assert_true(CompanionSystem.recruit(follower.name))
	assert_false(CompanionSystem.transfer_gear(follower.name, inventory, &"kit", true))
	component.carry_capacity = 1
	assert_true(CompanionSystem.transfer_gear(follower.name, inventory, &"kit", true))
	assert_true(cargo.has_item("kit"))
	follower.stale_timer = 10000
	manager._cleanup_stale_entities()
	assert_true(CompanionSystem.get_party().has(follower.name))
	assert_true(CompanionSystem.transfer_gear(follower.name, inventory, &"kit", false))
	assert_true(inventory.has_item("kit"))


func test_discovery_layers_gate_markers_tracking_and_waypoints() -> void:
	var map := SKMapManager.new()
	add_child_autofree(map)
	assert_true(map.register_discovery_region(&"region", &"village", Rect2(-5, -5, 10, 10)))
	assert_true(map.register_discovery_region(&"region", &"pass", Rect2(20, 20, 10, 10)))
	map.add_marker(&"village", Vector3.ZERO, &"poi", "Village", &"region")
	var pass_position := Vector3(25, 0, 25)
	map.add_marker(&"pass", pass_position, &"poi", "Pass", &"region")
	var player := Node3D.new()
	add_child_autofree(player)
	player.position = pass_position
	var view := SKMapView.new()
	var mini := SKMinimap.new()
	for widget:SKMapView in [view, mini]:
		widget.manager = map
		widget.world_id = &"region"
		widget.player = player
		widget.size = Vector2(200, 200)
		add_child_autofree(widget)
	map.discover(&"region", &"village")
	assert_eq(map.get_revealed_regions(&"region"), [Rect2(-5, -5, 10, 10)])
	assert_eq(view.get_visible_markers().map(func(marker): return marker.id), [&"village"])
	assert_false(view.is_player_position_visible())
	assert_false(mini.is_player_position_visible())
	assert_eq(mini.visible_bounds(), mini.world_bounds)
	assert_false(map.set_waypoint(&"region", pass_position))
	assert_true(map.set_waypoint(&"region", Vector3.ZERO))
	assert_false(map.set_waypoint(&"region", pass_position))
	assert_eq(view.get_visible_waypoint(), Vector3.ZERO)

	assert_eq(map.discover_at_position(&"region", pass_position), 1)
	assert_eq(map.discover_at_position(&"region", pass_position), 0)
	assert_true(view.is_player_position_visible())
	assert_true(mini.is_player_position_visible())
	assert_eq(mini.visible_bounds().get_center(), Vector2(25, 25))
	assert_true(map.set_waypoint(&"region", pass_position))
	assert_eq(view.get_visible_waypoint(), pass_position)
	assert_eq(mini.get_visible_waypoint(), pass_position)

	var save := map.save()
	map.reset_data()
	assert_eq(view.get_visible_markers(), [])
	assert_null(mini.get_visible_waypoint())
	map.load_data(save)
	assert_eq(mini.get_visible_waypoint(), pass_position)
	assert_true(mini.is_player_position_visible())
	save.discovered.region = ["village"]
	map.load_data(save)
	assert_null(view.get_visible_waypoint(), "An older pin on unrevealed ground is discarded.")
	map.discover(&"region", &"pass")
	assert_null(view.get_visible_waypoint(), "Discovering the region does not revive a discarded pin.")


func test_map_restore_notifies_explicit_worlds_that_lose_or_gain_exploration() -> void:
	var map := SKMapManager.new()
	add_child_autofree(map)
	map.discover(&"old_region", &"landmark")
	var updated:Array[StringName] = []
	map.exploration_changed.connect(func(world:StringName): updated.append(world))
	map.load_data({"discovered": {"new_region": ["landmark"]}})
	assert_has(updated, &"old_region")
	assert_has(updated, &"new_region")
	assert_false(map.is_discovered(&"old_region", &"landmark"))
	assert_true(map.is_discovered(&"new_region", &"landmark"))
