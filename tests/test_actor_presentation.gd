extends GutTest

class FixtureManager extends SKEntityManager:
	func _ready() -> void:
		pass


func _make_actor(starts_active:bool) -> SKEntity:
	var manager := FixtureManager.new()
	add_child_autofree(manager)
	var actor := SKEntity.new()
	actor.set_process(false)
	actor.name = "presentation_actor"
	actor.add_child(VitalsComponent.new())
	var presentation := SKActorPresentation.new()
	presentation.starts_active = starts_active
	actor.add_child(presentation)
	manager._add_entity_raw(actor)
	return actor


func _bind(presentation:SKActorPresentation) -> StaticBody3D:
	var puppet := StaticBody3D.new()
	puppet.collision_layer = 8
	puppet.collision_mask = 0x80000001
	var obstacle := CollisionShape3D.new()
	obstacle.shape = BoxShape3D.new()
	puppet.add_child(obstacle)
	var hit_area := Area3D.new()
	hit_area.collision_layer = 4
	hit_area.collision_mask = 2
	var hit_shape := CollisionShape3D.new()
	hit_shape.shape = BoxShape3D.new()
	hit_area.add_child(hit_shape)
	puppet.add_child(hit_area)
	var model := Node3D.new()
	model.name = "Model"
	puppet.add_child(model)
	var animation := AnimationPlayer.new()
	puppet.add_child(animation)
	var library := AnimationLibrary.new()
	for clip in [&"idle", &"death"]:
		var pose := Animation.new()
		pose.length = 1.0
		var track := pose.add_track(Animation.TYPE_VALUE)
		pose.track_set_path(track, NodePath("Model:position"))
		pose.track_insert_key(track, 0.0, Vector3.ZERO)
		pose.track_insert_key(track, 1.0, Vector3.RIGHT if clip == &"death" else Vector3.ZERO)
		library.add_animation(clip, pose)
	animation.add_animation_library(&"", library)
	add_child_autofree(puppet)
	presentation.bind_puppet(puppet, animation, [puppet, hit_area])
	return puppet


func test_death_and_load_restore_settled_pose_and_remove_obstructions() -> void:
	var actor := _make_actor(true)
	var presentation := actor.get_node("SKActorPresentation") as SKActorPresentation
	var vitals := actor.get_node("VitalsComponent") as VitalsComponent
	var puppet := _bind(presentation)
	var hurt := puppet.get_child(1) as Area3D
	var animation := presentation.animation_player
	var active_save := actor.save()
	var ray := PhysicsRayQueryParameters3D.create(Vector3(0, 0, 2), Vector3(0, 0, -2), 8 | 4)
	ray.collide_with_areas = true
	await get_tree().physics_frame
	assert_false(get_viewport().world_3d.direct_space_state.intersect_ray(ray).is_empty())

	vitals.set_health(0.0)
	assert_eq(animation.assigned_animation, &"death")
	assert_true(animation.is_playing(), "Death plays the transition at runtime.")
	assert_eq(puppet.collision_layer, 0)
	assert_eq(hurt.collision_layer, 0)
	var dead_save := actor.save()
	# Presentation must read vitals after all component blobs are applied.
	dead_save.components = {
		"SKActorPresentation": dead_save.components.SKActorPresentation,
		"VitalsComponent": dead_save.components.VitalsComponent
	}
	actor.load_data(active_save)
	assert_eq(animation.assigned_animation, &"idle")
	assert_eq(puppet.collision_mask, 0x80000001)
	assert_eq(hurt.collision_mask, 2)
	actor.load_data(dead_save)
	assert_true(puppet.visible)
	assert_eq(animation.assigned_animation, &"death")
	assert_false(animation.is_playing(), "Restoring death does not replay the transition.")
	assert_eq((puppet.get_node("Model") as Node3D).position, Vector3.RIGHT)
	assert_eq(puppet.collision_mask, 0)
	assert_eq(hurt.collision_mask, 0)
	await get_tree().physics_frame
	assert_true(get_viewport().world_3d.direct_space_state.intersect_ray(ray).is_empty())


func test_streamed_replacements_use_saved_activation_and_authored_collision() -> void:
	var actor := _make_actor(false)
	var presentation := actor.get_node("SKActorPresentation") as SKActorPresentation
	var dormant_save := actor.save()
	var puppet := _bind(presentation)
	assert_false(puppet.visible)
	presentation.set_active(true)
	assert_true(puppet.visible)
	assert_eq(puppet.collision_layer, 8)
	var live_save := actor.save()
	puppet.free()

	actor.load_data(dormant_save)
	var replacement := _bind(presentation)
	assert_false(replacement.visible)
	assert_eq(replacement.collision_layer, 0)
	actor.load_data(live_save)
	assert_true(replacement.visible)
	assert_eq(replacement.collision_layer, 8)
	assert_eq(presentation.animation_player.assigned_animation, &"idle")
	(actor.get_node("VitalsComponent") as VitalsComponent).set_health(0.0)
	replacement.free()
	var corpse := _bind(presentation)
	assert_true(corpse.visible)
	assert_eq(corpse.collision_layer, 0)
	assert_false(presentation.animation_player.is_playing())
	assert_eq((corpse.get_node("Model") as Node3D).position, Vector3.RIGHT)


func test_revived_actor_can_collide_and_replay_a_finished_live_clip() -> void:
	var actor := _make_actor(true)
	var presentation := actor.get_node("SKActorPresentation") as SKActorPresentation
	var vitals := actor.get_node("VitalsComponent") as VitalsComponent
	var puppet := _bind(presentation)
	vitals.set_health(0.0)
	assert_eq(puppet.collision_layer, 0)
	vitals.set_health(20.0)
	assert_eq(puppet.collision_layer, 8)
	assert_eq(presentation.animation_player.assigned_animation, &"idle")
	presentation.animation_player.advance(2.0)
	assert_false(presentation.animation_player.is_playing())
	presentation.play_clip(&"idle")
	assert_true(presentation.animation_player.is_playing())
	assert_eq(presentation.animation_player.current_animation_position, 0.0)
