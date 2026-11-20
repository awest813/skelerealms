extends GutTest
## Runtime tests for the granular navigation graph (NavMaster/NavWorld/NavNode)
## and NavigatorComponent. The older navigation-maps suite only covers Godot
## navigation-region resolution, not this graph.


class _EntityFixture extends SKEntity:
	func _enter_tree() -> void:
		pass
	func _process(_delta: float) -> void:
		pass


func _make_master() -> NavMaster:
	var master := NavMaster.new()
	add_child_autofree(master)
	return master


func _make_entity(at: Vector3, world_name: String = "world") -> _EntityFixture:
	var entity := _EntityFixture.new()
	entity.name = "nav_entity"
	entity.world = world_name
	entity.position = at
	add_child_autofree(entity)
	return entity


func test_calculate_path_between_connected_nodes() -> void:
	var master := _make_master()
	var a := master.add_point("world", Vector3.ZERO)
	var b := master.add_point("world", Vector3(10, 0, 0))
	master.connect_nodes(a, b, 10.0)

	var path := master.calculate_path(
		NavPoint.new("world", Vector3.ZERO),
		NavPoint.new("world", Vector3(10, 0, 0)),
	)
	assert_eq(path.size(), 2, "Connected nodes produce a two-point path.")
	assert_eq(path[0].position, Vector3.ZERO)
	assert_eq(path[1].position, Vector3(10, 0, 0))


func test_calculate_path_returns_empty_for_unknown_world() -> void:
	var master := _make_master()
	master.add_point("world", Vector3.ZERO)
	var path := master.calculate_path(
		NavPoint.new("missing", Vector3.ZERO),
		NavPoint.new("world", Vector3.ZERO),
	)
	assert_eq(path.size(), 0, "An unloaded/unknown world has no path instead of crashing.")


func test_calculate_path_to_same_node_returns_that_point() -> void:
	var master := _make_master()
	master.add_point("world", Vector3(5, 0, 0))
	var path := master.calculate_path(
		NavPoint.new("world", Vector3(5, 0, 0)),
		NavPoint.new("world", Vector3(5, 0, 0)),
	)
	assert_eq(path.size(), 1, "A point to itself is a one-point path.")
	assert_eq(path[0].position, Vector3(5, 0, 0))


func test_calculate_path_returns_empty_when_disconnected() -> void:
	var master := _make_master()
	master.add_point("world", Vector3.ZERO)
	master.add_point("world", Vector3(10, 0, 0))
	var path := master.calculate_path(
		NavPoint.new("world", Vector3.ZERO),
		NavPoint.new("world", Vector3(10, 0, 0)),
	)
	assert_eq(path.size(), 0, "Unconnected nodes have no route.")


func test_calculate_path_prefers_cheaper_detour() -> void:
	var master := _make_master()
	var a := master.add_point("world", Vector3.ZERO)
	var b := master.add_point("world", Vector3(9, 0, 0))
	var c := master.add_point("world", Vector3(10, 0, 0))
	master.connect_nodes(a, c, 100.0)
	master.connect_nodes(a, b, 1.0)
	master.connect_nodes(b, c, 1.0)
	var path := master.calculate_path(
		NavPoint.new("world", Vector3.ZERO),
		NavPoint.new("world", Vector3(10, 0, 0)),
	)
	assert_eq(path.size(), 3, "A* must not settle for the expensive direct edge.")
	assert_eq(path[1].position, Vector3(9, 0, 0))


func test_nearest_point_uses_query_distance() -> void:
	var master := _make_master()
	var points := [
		Vector3(-1, -4, 1),
		Vector3(2, -3, -4),
		Vector3(-4, -5, 1),
		Vector3(3, -1, -5),
		Vector3(-2, 3, 3),
		Vector3(0, -1, -3),
		Vector3(-4, -1, -2),
	]
	for p in points:
		master.add_point("world", p)
	var nearest := master.nearest_point(NavPoint.new("world", Vector3(3.8145946, 5.3064867, 4.085552)))
	assert_eq(nearest.position, Vector3(-2, 3, 3), "Backtracking must find the true nearest node.")


func test_saved_dynamic_connections_restore_and_reset() -> void:
	var master := _make_master()
	var a := master.add_point("world", Vector3.ZERO)
	var b := master.add_point("world", Vector3(4, 0, 0))
	master.connect_nodes(a, b, 2.0)
	var snapshot := master.save()

	var fresh := _make_master()
	fresh.add_point("world", Vector3.ZERO)
	var restored_b := fresh.add_point("world", Vector3(4, 0, 0))
	fresh.load_data(snapshot)
	var restored_a := fresh.nearest_point(NavPoint.new("world", Vector3.ZERO))
	assert_true(restored_a.connections.has(restored_b), "Saved connections apply to a fresh graph.")
	fresh.reset_data()
	assert_false(restored_a.connections.has(restored_b), "Reset clears dynamic connections.")


func test_navigator_component_uses_master_path() -> void:
	var master := _make_master()
	var a := master.add_point("world", Vector3.ZERO)
	var b := master.add_point("world", Vector3(8, 0, 0))
	master.connect_nodes(a, b, 8.0)

	var entity := _make_entity(Vector3.ZERO)
	var navigator := NavigatorComponent.new()
	entity.add_child(navigator)

	var path := navigator.calculate_path_to(NavPoint.new("world", Vector3(8, 0, 0)))
	assert_eq(path.size(), 2, "NavigatorComponent delegates to the active NavMaster.")


func test_navigator_component_without_master_returns_empty() -> void:
	assert_null(NavMaster.instance)
	var entity := _make_entity(Vector3.ZERO)
	var navigator := NavigatorComponent.new()
	entity.add_child(navigator)
	assert_eq(
		navigator.calculate_path_to(NavPoint.new("world", Vector3(8, 0, 0))).size(),
		0,
		"Missing NavMaster is a no-route state, not a crash.",
	)


func test_clear_graph_breaks_refcounted_cycles() -> void:
	var master := _make_master()
	var a := master.add_point("world", Vector3.ZERO)
	var b := master.add_point("world", Vector3(10, 0, 0))
	master.connect_nodes(a, b, 10.0)
	assert_false(a.connections.is_empty())

	master.clear_graph()
	assert_true(master.worlds.is_empty(), "Worlds are released.")
	assert_true(master._node_lookup.is_empty(), "Node lookup is released.")
	assert_true(a.connections.is_empty(), "Bidirectional edge is broken.")
	assert_true(b.connections.is_empty(), "Bidirectional edge is broken on the peer.")
	assert_null(b.parent_node, "KD-tree parent link is broken.")
	assert_null(a.left_child)
	assert_null(a.right_child)
