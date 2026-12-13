extends GutTest

class LegacyListener extends Node3D:
	var calls := 0

	func heard_audio(_emitter:AudioEventEmitter) -> void:
		calls += 1


func _ears(parent:Node, point:Vector3, world:StringName) -> PerceptionEars:
	var ears := PerceptionEars.new()
	ears.position = point
	ears.world_id = world
	if parent == self:
		add_child_autofree(ears)
	else:
		parent.add_child(ears)
	watch_signals(ears)
	return ears


func test_noise_filters_world_range_and_enabled_state() -> void:
	var emitter := AudioEventEmitter.new()
	emitter.position = Vector3(40, 0, 0)
	emitter.world_id = &"mine"
	add_child_autofree(emitter)
	var edge := _ears(self, Vector3(2, 0, 0), &"mine")
	var distant := _ears(self, Vector3(2.1, 0, 0), &"mine")
	var wrong_world := _ears(self, Vector3.ZERO, &"town")
	var disabled := _ears(self, Vector3.ZERO, &"mine")
	disabled.enabled = false
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	add_child_autofree(viewport)
	var isolated := _ears(viewport, Vector3.ZERO, &"mine")

	emitter.emit_noise_at(Vector3.ZERO, 2, &"lure")
	assert_signal_emitted_with_parameters(edge, "noise_heard", [emitter, Vector3.ZERO, 2.0, &"lure"])
	assert_signal_not_emitted(distant, "noise_heard")
	assert_signal_not_emitted(wrong_world, "noise_heard")
	assert_signal_not_emitted(disabled, "noise_heard")
	assert_signal_not_emitted(isolated, "noise_heard")
	emitter.emit_noise_at(Vector3(INF, 0, 0), 2)
	emitter.emit_noise_at(Vector3.ZERO, INF)
	emitter.emit_noise_at(Vector3.ZERO, -2)
	assert_signal_emit_count(edge, "noise_heard", 1)


func test_legacy_and_typed_listeners_receive_play_event() -> void:
	var emitter := AudioEventEmitter.new()
	add_child_autofree(emitter)
	var child := _ears(emitter, Vector3.ZERO, &"")
	var ears := _ears(self, Vector3.ZERO, &"")
	var legacy := LegacyListener.new()
	add_child_autofree(legacy)
	legacy.add_to_group(&"audio_listener")
	emitter.ignore_self = true
	emitter.send_play_event(1)
	assert_signal_emitted_with_parameters(ears, "heard_something", [emitter])
	assert_signal_emitted_with_parameters(ears, "noise_heard", [emitter, Vector3.ZERO, 1.0, &""])
	assert_signal_not_emitted(child, "noise_heard")
	assert_eq(legacy.calls, 1)
	remove_child(ears)
	emitter.send_play_event(1)
	assert_signal_emit_count(ears, "noise_heard", 1)


func test_footstep_can_alert_ai_without_an_audio_sample() -> void:
	var footstep := SKFootstepPlayer.new()
	add_child_autofree(footstep)
	var emitter := AudioEventEmitter.new()
	footstep.add_child(emitter)
	footstep.noise_emitter = emitter
	footstep.walk_noise_radius = 2
	footstep.sprint_noise_radius = 5
	var ears := _ears(self, Vector3(3, 0, 0), &"")
	footstep.play_footstep()
	footstep.play_footstep_crouch()
	assert_signal_not_emitted(ears, "noise_heard")
	footstep.play_footstep_sprint()
	assert_signal_emitted_with_parameters(ears, "noise_heard", [emitter, Vector3.ZERO, 5.0, &"footstep"])


func test_ignore_self_covers_sibling_ears_under_the_emitting_body() -> void:
	var body := CharacterBody3D.new()
	add_child_autofree(body)
	var shoe := Node3D.new()
	body.add_child(shoe)
	var emitter := AudioEventEmitter.new()
	emitter.ignore_self = true
	shoe.add_child(emitter)
	var own_ears := _ears(body, Vector3.ZERO, &"")
	var other_ears := _ears(self, Vector3.RIGHT, &"")
	emitter.emit_noise_at(Vector3.ZERO, 2.0, &"footstep")
	assert_signal_not_emitted(own_ears, "noise_heard")
	assert_signal_emitted(other_ears, "noise_heard")
