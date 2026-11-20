extends GutTest

class _Probe extends StatusEffect:
	var ticks:float = 0
	var starts:int = 0
	var restores:int = 0
	var ends:int = 0
	var discards:int = 0
	func on_start_effect(_target:StatusEffectHost) -> void: starts += 1
	func on_restore_effect(_target:StatusEffectHost) -> void: restores += 1
	func on_end_effect(_target:StatusEffectHost) -> void: ends += 1
	func on_discard_effect(_target:StatusEffectHost) -> void: discards += 1
	func on_update(delta:float, _target:StatusEffectHost) -> void: ticks += delta
	func save_state() -> Dictionary: return {"ticks": ticks}
	func load_state(data:Dictionary) -> void: ticks = float(data.get("ticks", 0))

class _RemoveOther extends StatusEffect:
	func on_update(_delta:float, target:StatusEffectHost) -> void:
		target.remove_effect(&"second")

class _ReentrantEnd extends StatusEffect:
	var ends:int = 0
	func on_end_effect(target:StatusEffectHost) -> void:
		ends += 1
		target.remove_effect(&"recursive")

class _Timed extends TimedStatusEffect:
	var total:float = 0
	func on_effect_tick(delta:float, _target:StatusEffectHost) -> void: total += delta

var _registered:Array[StringName] = []

func _register(id:StringName, effect:StatusEffect) -> void:
	SkeleRealmsGlobal.status_effects[id] = effect
	_registered.append(id)

func _host() -> StatusEffectHost:
	var host := StatusEffectHost.new()
	add_child_autofree(host)
	host.set_process(false)
	return host

func after_each() -> void:
	for id in _registered: SkeleRealmsGlobal.status_effects.erase(id)
	_registered.clear()

func test_runtime_state_round_trip_does_not_repeat_start() -> void:
	var definition := _Probe.new()
	definition.tags = [&"magic"]
	_register(&"test_buff", definition)
	var host := _host()
	host.add_effect(&"test_buff")
	host._process(2.5)
	var saved:Dictionary = JSON.parse_string(JSON.stringify(host.save()))
	var old := host.effects[&"test_buff"] as _Probe
	assert_true(host.load_data(saved))
	var restored := host.effects[&"test_buff"] as _Probe
	assert_eq(old.discards, 1)
	assert_eq(old.ends, 0, "Loading must not reverse stat changes already saved elsewhere.")
	assert_eq(restored.ticks, 2.5)
	assert_eq(restored.starts, 0, "Loading must not apply the buff a second time.")
	assert_eq(restored.restores, 1)
	assert_true(host.has_effect_with_tag(&"magic"))
	assert_ne(restored, old)

func test_nonpersistent_effect_is_omitted() -> void:
	var effect := StatusEffect.new()
	effect.persistent = false
	_register(&"test_visual", effect)
	var host := _host()
	host.add_effect(&"test_visual")
	assert_true(host.save().effects.is_empty())

func test_legacy_empty_snapshot_clears_effects_and_tags() -> void:
	var effect := _Probe.new()
	effect.tags = [&"magic"]
	_register(&"test_buff", effect)
	var host := _host()
	host.add_effect(&"test_buff")
	var previous := host.effects[&"test_buff"] as _Probe
	assert_true(host.load_data({}))
	assert_true(host.effects.is_empty())
	assert_true(host.tag_map.is_empty())
	assert_eq(previous.discards, 1)

func test_malformed_envelope_does_not_clear_live_effects() -> void:
	_register(&"test_buff", StatusEffect.new())
	var host := _host()
	host.add_effect(&"test_buff")
	assert_false(host.load_data({"version": 999, "effects": {}}))
	assert_false(host.load_data({"version": 1, "effects": []}))
	assert_true(host.has_effect(&"test_buff"))

func test_removed_mod_or_invalid_state_is_skipped() -> void:
	_register(&"test_buff", _Probe.new())
	var host := _host()
	assert_true(host.load_data({"version": 1, "effects": {"missing_mod": {}, "test_buff": []}}))
	assert_true(host.effects.is_empty())

func test_effect_removed_during_update_is_not_ticked_after_removal() -> void:
	_register(&"first", _RemoveOther.new())
	_register(&"second", _Probe.new())
	var host := _host()
	host.add_effect(&"first")
	host.add_effect(&"second")
	var second := host.effects[&"second"] as _Probe
	host._process(1)
	assert_eq(second.ends, 1)
	assert_eq(second.ticks, 0.0)

func test_effect_can_remove_itself_in_end_callback_without_recursion() -> void:
	_register(&"recursive", _ReentrantEnd.new())
	var host := _host()
	host.add_effect(&"recursive")
	var effect := host.effects[&"recursive"] as _ReentrantEnd
	host.remove_effect(&"recursive")
	assert_eq(effect.ends, 1)
	assert_false(host.has_effect(&"recursive"))

func test_tag_negation_uses_registry_id_instead_of_resource_name() -> void:
	var first := StatusEffect.new()
	first.name = &"display_name"
	first.tags = [&"fire"]
	var second := StatusEffect.new()
	second.negates_tags = [&"fire"]
	_register(&"registered_fire", first)
	_register(&"wet", second)
	var host := _host()
	host.add_effect(&"registered_fire")
	host.add_effect(&"wet")
	assert_false(host.has_effect(&"registered_fire"))
	assert_false(host.has_effect_with_tag(&"fire"))
	assert_true(host.has_effect(&"wet"))

func test_timed_effect_caps_final_tick_and_expires() -> void:
	var effect := _Timed.new()
	effect.duration = 3
	_register(&"timed", effect)
	var host := _host()
	host.add_effect(&"timed")
	var active := host.effects[&"timed"] as _Timed
	host._process(1)
	host._process(10)
	assert_eq(active.total, 3.0)
	assert_eq(active.remaining, 0.0)
	assert_false(host.has_effect(&"timed"))

func test_timed_effect_restores_remaining_duration() -> void:
	var effect := _Timed.new()
	effect.duration = 10
	_register(&"timed", effect)
	var host := _host()
	host.add_effect(&"timed")
	host._process(4)
	var saved := host.save()
	assert_true(host.load_data(saved))
	assert_eq((host.effects[&"timed"] as _Timed).remaining, 6.0)
	host._process(6)
	assert_false(host.has_effect(&"timed"))

func test_invalid_timed_state_cannot_create_immortal_nan_effect() -> void:
	var effect := _Timed.new()
	effect.load_state({"remaining": "nan"})
	assert_eq(effect.remaining, 0.0)
	effect.load_state({"remaining": INF})
	assert_eq(effect.remaining, 0.0)
