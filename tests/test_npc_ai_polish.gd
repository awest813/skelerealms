## Regression tests for the NPC AI / schedule / navigation / lighting polish pass.
extends GutTest


class _ManagerFixture extends SKEntityManager:
	func _ready() -> void:
		pass


class _EntityFixture extends SKEntity:
	func _process(_delta: float) -> void:
		pass

	func get_component(type: String) -> SKEntityComponent:
		return get_node_or_null(type) as SKEntityComponent


class _CountingEvent extends ScheduleEvent:
	var started: int = 0
	var ended: int = 0
	func on_event_started() -> void:
		started += 1
	func on_event_ended() -> void:
		ended += 1


class _CountingPuppet extends Node3D:
	var calls: int = 0
	var movement_target_position := Vector3(999, 999, 999)
	func set_movement_target(pos: Vector3) -> void:
		calls += 1
		movement_target_position = pos


var _manager: SKEntityManager
var _old_time: Dictionary


func before_each() -> void:
	_manager = _ManagerFixture.new()
	add_child_autofree(_manager)
	_old_time = GameInfo.world_time.duplicate()
	GameInfo.world_time[&"hour"] = 9
	GameInfo.world_time[&"minute"] = 0


func after_each() -> void:
	GameInfo.world_time = _old_time


func _make_npc(ref: StringName, pos: Vector3, world: StringName, packages: Array = []) -> SKEntity:
	var e := _EntityFixture.new()
	e.name = ref
	e.form_id = &"npc"
	e.world = world
	e.position = pos
	var npc := NPCComponent.new()
	var mover := preload("res://addons/skelerealms/scripts/ai/Modules/package_movement_module.gd").new()
	npc.add_child(mover)
	e.add_child(npc)
	e.add_child(NavigatorComponent.new())
	e.add_child(PuppetSpawnerComponent.new())
	e.add_child(InteractiveComponent.new())
	e.add_child(GOAPComponent.new())
	var pack := PackageComponent.new()
	for pkg in packages:
		pack.packages.append(pkg)
	e.add_child(pack)
	for c in e.get_children():
		(c as Node).set_process(false)
		(c as Node).set_physics_process(false)
	_manager._add_entity_raw(e)
	return e


func _npc_of(e: SKEntity) -> NPCComponent:
	return e.get_component("NPCComponent") as NPCComponent


func _stamp(hour: int, minute: int) -> Timestamp:
	var t := Timestamp.new()
	t.hour = hour
	t.minute = minute
	t.compare = 3 # minute | hour
	return t


# ── Schedules ────────────────────────────────────────────────────────────


func test_equal_bounds_cover_the_whole_day() -> void:
	var from := _stamp(0, 0)
	var to := _stamp(0, 0)
	for hour in [0, 5, 12, 23]:
		assert_true(_stamp(hour, 30).is_in_between(from, to), "00:00 -> 00:00 must mean all day (hour %d)." % hour)


func test_schedule_gap_ends_previous_event_once() -> void:
	var e := _make_npc(&"sched", Vector3.ZERO, &"w")
	var npc := _npc_of(e)
	var ev := _CountingEvent.new()
	ev.from = _stamp(8, 0)
	ev.to = _stamp(10, 0)
	npc._schedule.add_child(ev)
	npc._schedule.events = [ev]
	watch_signals(npc)
	npc._calculate_new_schedule()
	assert_eq(ev.started, 1, "Event must start inside its window.")
	assert_eq(npc._current_schedule_event, ev)
	GameInfo.world_time[&"hour"] = 11
	npc._calculate_new_schedule()
	npc._calculate_new_schedule()
	npc._calculate_new_schedule()
	assert_eq(ev.ended, 1, "Leaving the window must end the event exactly once.")
	assert_null(npc._current_schedule_event)
	assert_signal_emit_count(npc, "schedule_updated", 2, "Gaps must report once, not every minute.")


# ── Path following ───────────────────────────────────────────────────────


func test_off_scene_path_steps_through_doors_and_reports_arrival() -> void:
	var e := _make_npc(&"walker", Vector3.ZERO, &"outside")
	var npc := _npc_of(e)
	npc._walk_speed = 4.0
	var path: Array[NavPoint] = [
		NavPoint.new(&"outside", Vector3(2, 0, 0)),
		NavPoint.new(&"inside", Vector3(100, 0, 100)),
		NavPoint.new(&"inside", Vector3(102, 0, 100)),
	]
	npc._path = path
	npc._next_point()
	watch_signals(npc)
	for i in 40:
		if npc._current_target_point == null:
			break
		npc._follow_path_off_scene(0.25)
		assert_true(e.world != &"inside" or e.position.x >= 99.0,
			"Entering another world must land on its side of the door, not walk across coordinate spaces.")
	assert_eq(e.world, &"inside")
	assert_almost_eq(e.position, Vector3(102, 0, 100), Vector3.ONE * 0.01)
	assert_null(npc._current_target_point, "Finished routes must clear the target.")
	assert_signal_emit_count(npc, "destination_reached", 1)


func test_clearing_target_with_puppet_does_not_crash() -> void:
	var e := _make_npc(&"clear", Vector3.ZERO, &"w")
	var npc := _npc_of(e)
	var stub := _CountingPuppet.new()
	add_child_autofree(stub)
	npc._puppet = null
	npc._current_target_point = NavPoint.new(&"w", Vector3(5, 0, 0))
	npc._current_target_point = null
	assert_null(npc._current_target_point)


func test_in_scene_far_path_advances_instead_of_stalling() -> void:
	var e := _make_npc(&"far", Vector3.ZERO, &"w")
	var npc := _npc_of(e)
	e.in_scene = true
	var path: Array[NavPoint] = [
		NavPoint.new(&"w", Vector3(10, 0, 0)),
		NavPoint.new(&"w", Vector3(5000, 0, 0)),
	]
	npc._path = path
	npc._next_point()
	assert_eq(npc._current_target_point.position, Vector3(10, 0, 0), "A distant destination must be followed point by point.")
	npc._next_point()
	assert_eq(npc._current_target_point.position, Vector3(5000, 0, 0))


func test_in_scene_near_door_targets_the_door_itself() -> void:
	var e := _make_npc(&"door", Vector3.ZERO, &"w")
	var npc := _npc_of(e)
	e.in_scene = true
	var path: Array[NavPoint] = [
		NavPoint.new(&"w", Vector3(1, 0, 0)),
		NavPoint.new(&"w", Vector3(3, 0, 0)), # door, this side
		NavPoint.new(&"room", Vector3(50, 0, 50)), # door, far side
		NavPoint.new(&"room", Vector3(52, 0, 50)),
	]
	npc._path = path
	npc._doors_in_path.assign([1])
	npc._next_point()
	assert_eq(npc._current_target_point.position, Vector3(3, 0, 0), "The door point (not the one before it) must be the target.")
	assert_eq(npc._path.size(), 2)
	assert_true(npc._doors_in_path.is_empty(), "Passed doors must leave the door index list.")


# ── Package movement ─────────────────────────────────────────────────────


func _module_of(e: SKEntity) -> Node:
	for child in _npc_of(e).get_children():
		if child.has_method("get_type") and child.get_type() == "PackageMovementModule":
			return child
	return null


func test_package_movement_does_not_repath_every_frame() -> void:
	var visit := AIPackage.new()
	visit.id = &"v"
	visit.activity = &"visit"
	visit.target_position = Vector3(20, 0, 0)
	var e := _make_npc(&"steer", Vector3.ZERO, &"w", [visit])
	(e.get_component("PackageComponent") as PackageComponent).evaluate()
	var stub := _CountingPuppet.new()
	add_child_autofree(stub)
	(e.get_component("PuppetSpawnerComponent") as PuppetSpawnerComponent).puppet = stub
	var module := _module_of(e)
	for i in 10:
		module._on_updated(0.016)
	assert_eq(stub.calls, 1, "An unchanged destination must be pathed once, not every frame.")
	for i in 70:
		module._on_updated(0.016)
	assert_eq(stub.calls, 2, "An unchanged destination is re-issued about once a second.")
	visit.target_position = Vector3(30, 0, 0)
	module._on_updated(0.016)
	assert_eq(stub.calls, 3, "A moved destination must re-path immediately.")
	assert_eq(stub.movement_target_position, Vector3(30, 0, 0))


func test_package_movement_walks_off_scene_actors() -> void:
	var visit := AIPackage.new()
	visit.id = &"v"
	visit.activity = &"visit"
	visit.target_position = Vector3(10, 0, 0)
	var e := _make_npc(&"ghost", Vector3.ZERO, &"w", [visit])
	(e.get_component("PackageComponent") as PackageComponent).evaluate()
	_npc_of(e)._walk_speed = 2.0
	var module := _module_of(e)
	module._on_updated(1.0)
	assert_almost_eq(e.position.x, 2.0, 0.001, "Puppet-less actors must still walk their day.")
	for i in 10:
		module._on_updated(1.0)
	assert_true(e.position.distance_to(Vector3(10, 0, 0)) <= module.ARRIVAL_RADIUS, "Walking must stop at the arrival radius.")


# ── Movement ─────────────────────────────────────────────────────────────


const Movement := preload("res://addons/skelerealms/scripts/ai/Modules/default_movement.gd")


func test_planar_steering_ignores_height() -> void:
	var v := Movement.planar_steering_velocity(Vector3.ZERO, Vector3(3, 50, 4), 10.0)
	assert_almost_eq(v, Vector3(6, 0, 8), Vector3.ONE * 0.001, "Path height must not lift actors off the ground.")
	assert_eq(Movement.planar_steering_velocity(Vector3.ZERO, Vector3(0, 5, 0), 3.0), Vector3.ZERO, "Straight up/down is no horizontal motion.")


func test_facing_yaw_points_minus_z_along_velocity() -> void:
	var yaw := Movement.facing_yaw(Vector3(1, 0, 0), 0.0)
	var forward := -Basis(Vector3.UP, yaw).z
	assert_almost_eq(forward, Vector3(1, 0, 0), Vector3.ONE * 0.001)
	assert_eq(Movement.facing_yaw(Vector3.ZERO, 1.25), 1.25, "Standing still keeps the current facing.")


# ── Granular navigation ──────────────────────────────────────────────────


func _depth(n: NavNode) -> int:
	if n == null:
		return 0
	return 1 + maxi(_depth(n.left_child), _depth(n.right_child))


func test_nearest_point_is_exact() -> void:
	var master := NavMaster.new()
	add_child_autofree(master)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1234
	var pts: Array[Vector3] = []
	for i in 300:
		var p := Vector3(rng.randf_range(-100, 100), rng.randf_range(-5, 5), rng.randf_range(-100, 100))
		pts.append(p)
		master.add_point(&"w", p)
	for q in 200:
		var goal := Vector3(rng.randf_range(-120, 120), rng.randf_range(-5, 5), rng.randf_range(-120, 120))
		var best := pts[0]
		for p in pts:
			if p.distance_squared_to(goal) < best.distance_squared_to(goal):
				best = p
		var found := master.nearest_point(NavPoint.new(&"w", goal))
		assert_almost_eq(found.position.distance_to(goal), best.distance_to(goal), 0.0001)


func test_balanced_insertion_keeps_sorted_networks_shallow() -> void:
	var master := NavMaster.new()
	add_child_autofree(master)
	var positions: Array = []
	for i in 1023:
		positions.append(Vector3(i, 0, 0)) # a straight road, already sorted
	var pts: Array[NavPoint] = []
	for p in positions:
		pts.append(NavPoint.new(&"road", p))
	master.construct_tree(pts)
	var root: NavNode = (master.worlds[&"road"] as NavWorld).root
	assert_lte(_depth(root), 32, "A sorted road must not degrade into a linked list.")
	var found := master.nearest_point(NavPoint.new(&"road", Vector3(511.4, 0, 0)))
	assert_eq(found.position, Vector3(511, 0, 0))


func test_astar_repushes_improved_open_nodes() -> void:
	# b is first discovered over a costly direct edge (f=31), then improved
	# through a (f~11.2). A decoy route through c reaches the goal at cost 15.
	# If the improved b is not re-pushed, the stale f=31 entry lets the decoy
	# goal entry (f=15) pop first.
	var master := NavMaster.new()
	add_child_autofree(master)
	var s := master.add_point(&"w", Vector3(0, 0, 0))
	var a := master.add_point(&"w", Vector3(5, 0, 1))
	var b := master.add_point(&"w", Vector3(10, 0, 0))
	var c := master.add_point(&"w", Vector3(5, 0, -1))
	var goal := master.add_point(&"w", Vector3(11, 0, 0))
	s.connect_nodes(a, 5.1)
	s.connect_nodes(b, 30.0)
	a.connect_nodes(b, 5.1)
	b.connect_nodes(goal, 1.0)
	s.connect_nodes(c, 5.1)
	c.connect_nodes(goal, 9.9)
	var path := master.calculate_path(NavPoint.new(&"w", s.position), NavPoint.new(&"w", goal.position))
	var positions := path.map(func(p: NavPoint) -> Vector3: return p.position)
	assert_eq(positions, [s.position, a.position, b.position, goal.position], "The cheapest route (via a, b) must win.")


# ── Lighting ─────────────────────────────────────────────────────────────


func test_day_progress_clamps_minute_fraction() -> void:
	assert_almost_eq(SKEnvironmentController.day_progress_for(12, 0, 0.0, 24, 60), 0.5, 0.0001)
	var late := SKEnvironmentController.day_progress_for(12, 0, 1.6, 24, 60)
	assert_lt(late, SKEnvironmentController.day_progress_for(12, 1, 0.0, 24, 60), "A lagging clock must not overshoot the next minute.")
	assert_eq(SKEnvironmentController.day_progress_for(1, 0, 0, 0, 60), 0.0, "Degenerate calendars must not divide by zero.")


func test_light_probe_moves_its_viewport_nodes() -> void:
	var probe := (load("res://addons/skelerealms/light_probe.tscn") as PackedScene).instantiate() as LightEstimation
	add_child_autofree(probe)
	var cam_top := probe.get_node("SViewportTop/Camera3D") as Camera3D
	var offset := cam_top.position
	probe.place_probe_nodes(Vector3(40, 2, -7))
	assert_almost_eq(cam_top.global_position, Vector3(40, 2, -7) + offset, Vector3.ONE * 0.001,
		"SubViewport children do not inherit the probe transform; they must be placed explicitly.")
	assert_almost_eq((probe.get_node("SViewportTop/ProbeOct") as Node3D).global_position, Vector3(40, 2, -7), Vector3.ONE * 0.001)


func test_eyes_without_probe_still_see_and_ignore_own_body() -> void:
	var body := CharacterBody3D.new()
	var capsule := CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = 0.5
	shape.height = 2.0
	capsule.shape = shape
	body.add_child(capsule)
	var eyes := EyesPerception.new()
	eyes.position = Vector3(0, 0.6, 0) # inside the head of the capsule
	body.add_child(eyes)
	add_child_autofree(body)
	var target := StaticBody3D.new()
	var box := CollisionShape3D.new()
	var bshape := BoxShape3D.new()
	box.shape = bshape
	target.add_child(box)
	target.position = Vector3(0, 0.6, -5)
	add_child_autofree(target)
	await wait_physics_frames(2)
	var res = await eyes.check_sees_collider(target)
	assert_gt(res.visibility, 0.0, "Eyes without a light probe must treat targets as lit, and their own body must not block sight.")
