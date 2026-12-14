class_name SKActorPresentation
extends SKEntityComponent
## Applies persistent activation and vitals to the actor's current puppet.
## Recreated puppets start in the stable pose for their restored state.

@export var starts_active:bool = true
@export var show_corpse:bool = true
@export var idle_clip:StringName = &"idle"
@export var death_clip:StringName = &"death"
@export var death_blend:float = 0.14

var active:bool:
	get:
		return _active
var animation_player:AnimationPlayer:
	get:
		return _animation

var _active:bool
var _was_dead:bool
var _puppet:Node3D
var _animation:AnimationPlayer
var _vitals:VitalsComponent
var _live_collision:Dictionary[CollisionObject3D, Vector2i] = {}


func _init() -> void:
	name = "SKActorPresentation"


func _entity_ready() -> void:
	_active = starts_active
	_vitals = parent_entity.get_node_or_null("VitalsComponent") as VitalsComponent
	if _vitals:
		_was_dead = _vitals.is_dead
		_vitals.vitals_updated.connect(_on_vitals_updated)
	parent_entity.data_restored.connect(restore_pose)


## Bind the puppet and the collision objects that should work only while alive
## and active. Pass the objects with their authored layer and mask assigned.
func bind_puppet(puppet:Node3D, animation:AnimationPlayer, live_collision:Array[CollisionObject3D]) -> void:
	if puppet != _puppet:
		_live_collision.clear()
	var defaults:Dictionary[CollisionObject3D, Vector2i] = {}
	for collider in live_collision:
		if is_instance_valid(collider):
			defaults[collider] = _live_collision.get(collider, Vector2i(collider.collision_layer, collider.collision_mask))
	_live_collision = defaults
	_puppet = puppet
	_animation = animation
	restore_pose()


## Change activation at runtime. Vitals remain the authority for death.
func set_active(value:bool) -> void:
	if _active == value:
		return
	_active = value
	dirty = true
	restore_pose()


## Play an authored live animation. Transient clips are rebuilt by the game
## from live movement or combat after loading.
func play_clip(clip:StringName, blend:float = 0.12) -> void:
	if not _active or _is_dead() or not _has_clip(clip):
		return
	if _animation.assigned_animation == clip and _animation.is_playing():
		return
	_animation.play(clip, blend)
	_animation.advance(0.0)


## Apply a stable pose and collision state after a load or puppet bind.
func restore_pose() -> void:
	_apply_pose(true)


func _on_vitals_updated(_data:Dictionary) -> void:
	var dead := _is_dead()
	if dead != _was_dead:
		_apply_pose(not dead)


func _is_dead() -> bool:
	return is_instance_valid(_vitals) and _vitals.is_dead


func _has_clip(clip:StringName) -> bool:
	return is_instance_valid(_animation) and clip != &"" and _animation.has_animation(clip)


func _apply_pose(restoring:bool) -> void:
	var dead := _is_dead()
	_was_dead = dead
	if not is_instance_valid(_puppet):
		return
	var live := _active and not dead
	_puppet.visible = live or (dead and show_corpse)
	for collider in _live_collision:
		if not is_instance_valid(collider):
			continue
		var authored := _live_collision[collider]
		# Widen signed Vector2i masks back to the 32-bit Godot layer range.
		collider.collision_layer = (authored.x & 0xffffffff) if live else 0
		collider.collision_mask = (authored.y & 0xffffffff) if live else 0
	if not is_instance_valid(_animation):
		return
	var clip := death_clip if dead and show_corpse else idle_clip if live else &""
	if restoring or not _has_clip(clip):
		_animation.stop()
	if not _has_clip(clip):
		return
	_animation.play(clip, 0.0 if restoring else death_blend)
	_animation.advance(0.0)
	if dead and restoring:
		_animation.seek(_animation.get_animation(clip).length, true)
		_animation.pause()


func save() -> Dictionary:
	dirty = false
	return {"active": _active}


func load_data(data:Dictionary) -> void:
	var value:Variant = data.get("active", starts_active)
	_active = value if value is bool else starts_active
	dirty = false
