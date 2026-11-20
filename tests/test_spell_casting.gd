extends GutTest
## Fantasy spell regression coverage, including real physics queries.


class _SpellProbe extends Spell:
	var frame_time:float = 0.0
	var physics_time:float = 0.0

	func process(delta:float) -> void:
		frame_time += delta

	func physics_process(delta:float) -> void:
		physics_time += delta


class _EffectsProbe extends EffectsObject:
	var received:StringName = &""

	func _ready() -> void:
		pass

	func add_effect(effect:StringName) -> void:
		received = effect


func _body(pos:Vector3, parent:Node = self) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	var shape := CollisionShape3D.new()
	shape.shape = SphereShape3D.new()
	shape.shape.radius = 0.5
	body.add_child(shape)
	parent.add_child(body)
	return body


func _hand(parent:Node) -> SpellHand:
	var hand := SpellHand.new()
	parent.add_child(hand)
	hand.load_spell(Spell.new())
	return hand


func test_hand_drives_spell_frame_and_physics_callbacks() -> void:
	var hand := SpellHand.new()
	add_child_autofree(hand)
	hand.load_spell(_SpellProbe.new())
	hand._process(0.25)
	hand._physics_process(0.5)
	assert_eq(hand._active_spell.frame_time, 0.25)
	assert_eq(hand._active_spell.physics_time, 0.5)


func test_replacing_or_unloading_detaches_previous_caster() -> void:
	var hand := SpellHand.new()
	add_child_autofree(hand)
	hand.load_spell(Spell.new())
	var previous := hand._active_spell
	hand.load_spell(Spell.new())
	assert_null(previous._caster)
	var current := hand._active_spell
	hand.load_spell(null)
	assert_null(current._caster)
	assert_null(hand._active_spell)


func test_raycast_excludes_actor_before_querying_and_honors_flag() -> void:
	var actor = autofree(_body(Vector3.ZERO))
	# A sibling body blocks the ray unless the whole actor is excluded.
	_body(Vector3(0, 0, -1), actor)
	var target = autofree(_body(Vector3(0, 0, -4)))
	var hand := _hand(actor)
	await get_tree().physics_frame
	var hit:Dictionary = await hand._active_spell._raycast(Vector3.ZERO, Vector3(0, 0, -1), 8.0, true)
	assert_eq(hit.get("collider"), target, "Actor colliders must not mask the target.")
	hit = await hand._active_spell._raycast(Vector3.ZERO, Vector3(0, 0, -1), 8.0, false)
	assert_ne(hit.get("collider"), target, "ignore_self=false keeps actor collisions.")
	assert_false(hit.is_empty())


func test_raycast_normalizes_direction_and_respects_distance() -> void:
	var root := Node3D.new()
	add_child_autofree(root)
	var hand := _hand(root)
	var target = autofree(_body(Vector3(0, 0, -4)))
	await get_tree().physics_frame
	var hit:Dictionary = await hand._active_spell._raycast(Vector3.ZERO, Vector3(0, 0, -10), 2.0)
	assert_true(hit.is_empty(), "Direction magnitude must not extend spell range.")
	hit = await hand._active_spell._raycast(Vector3.ZERO, Vector3(0, 0, -10), 8.0)
	assert_eq(hit.get("collider"), target)


func test_area_query_excludes_all_actor_bodies() -> void:
	var actor = autofree(_body(Vector3.ZERO))
	_body(Vector3(1, 0, 0), actor)
	var target = autofree(_body(Vector3(0, 0, -2)))
	var hand := _hand(actor)
	await get_tree().physics_frame
	var hits:Array = await hand._active_spell._find_spell_targets_in_range(Vector3.ZERO, 5.0, true)
	assert_eq(hits.size(), 1)
	if not hits.is_empty():
		assert_eq(hits[0].collider, target)
	hits = await hand._active_spell._find_spell_targets_in_range(Vector3.ZERO, 5.0, false)
	assert_eq(hits.size(), 3)


func test_explicit_collision_root_excludes_sibling_bodies() -> void:
	var actor := Node3D.new()
	add_child_autofree(actor)
	var first := _body(Vector3.ZERO, actor)
	var second := _body(Vector3(1, 0, 0), actor)
	var hand := _hand(actor)
	hand.collision_root = actor
	var exclusions := hand.get_collision_exclusions()
	assert_has(exclusions, first.get_rid())
	assert_has(exclusions, second.get_rid())
	assert_eq(exclusions.size(), 2)


func test_queries_without_live_caster_are_empty() -> void:
	var spell := Spell.new()
	assert_eq(await spell._raycast(Vector3.ZERO, Vector3.FORWARD, 8.0), {})
	assert_eq(await spell._find_spell_targets_in_range(Vector3.ZERO, 5.0), [])
	var hand := SpellHand.new()
	spell._caster = hand
	hand.free()
	assert_eq(await spell._raycast(Vector3.ZERO, Vector3.FORWARD, 8.0), {})
	assert_eq(await spell._find_spell_targets_in_range(Vector3.ZERO, 5.0), [])


func test_pending_query_handles_hand_unloaded_during_physics_wait() -> void:
	var hand := SpellHand.new()
	add_child_autofree(hand)
	hand.load_spell(Spell.new())
	var spell := hand._active_spell
	# Queue unloading before the helper resumes on the next physics frame.
	get_tree().physics_frame.connect(func(): hand.load_spell(null), CONNECT_ONE_SHOT)
	assert_eq(await spell._raycast(Vector3.ZERO, Vector3.FORWARD, 8.0), {})


func test_spell_effect_reaches_world_object() -> void:
	var target := SpellTargetObject.new()
	var effects := _EffectsProbe.new()
	effects.name = "EffectsObject"
	target.add_child(effects)
	add_child_autofree(target)
	Spell.new()._apply_spell_effect_to(target, &"burning")
	assert_eq(effects.received, &"burning")


func test_spell_target_without_optional_effects_is_safe() -> void:
	var target = autofree(SpellTargetComponent.new())
	Spell.new()._apply_spell_effect_to(target, &"burning")
	target.remove_effect(&"burning")
	assert_null(target.status_effect)
