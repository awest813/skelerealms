extends AIModule


@export var view_dist:float = 30


func _process(delta: float) -> void:
	_update_fsm(_npc.perception_memory, delta)


func _update_fsm(data:Dictionary, delta:float) -> void:
	var origin := _npc.parent_entity.position
	if is_instance_valid(_npc._puppet):
		origin = _npc._puppet.global_position
	for ref_id:StringName in data:
		var info: Dictionary = data[ref_id]
		var last_seen: Vector3 = info.get(&"last_seen_position", origin)
		var dist := origin.distance_to(last_seen)
		if has_node(NodePath(ref_id)):
			(get_node(NodePath(ref_id)) as FSM).update(info, delta, dist)
		else:
			var fsm := FSM.new()
			fsm.name = ref_id
			fsm.state_changed.connect(func(s:int) -> void:
				_npc.awareness_state_changed.emit(ref_id, s)
				)
			add_child(fsm)
			fsm.update(info, delta, dist)


class FSM:
	extends Node
	
	
	enum {
		UNAWARE,
		AWARE_VISIBLE,
		AWARE_INVISIBLE,
		WARY
	}
	
	
	const LOSE_TIMER_MAX := 120.0
	
	var state:int = UNAWARE
	var seek_timer:float = INF
	
	signal state_changed(new_state:int)
	
	
	func update(data:Dictionary, delta:float, dist:float) -> void:
		var vis:float = data.get(&"visibility", 0.0)
		var in_view_cone:bool = not is_zero_approx(vis)
		var previous_state := state
		
		match state:
			UNAWARE, WARY:
				if in_view_cone:
					state = AWARE_VISIBLE
			AWARE_VISIBLE:
				if is_zero_approx(vis):
					state = AWARE_INVISIBLE
					seek_timer = LOSE_TIMER_MAX
			AWARE_INVISIBLE:
				if not is_zero_approx(vis):
					state = AWARE_VISIBLE
				else: 
					seek_timer -= delta
					if seek_timer <= 0.0:
						state = WARY
		if state != previous_state:
			state_changed.emit(state)
	
