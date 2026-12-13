class_name SKCoverSelector
extends RefCounted
## Choose reachable authored cover in the actor's current navigation world.
## Call on an AI decision tick. Re-evaluate after a streamed region is removed.

const NAVIGATION_TOLERANCE := 0.35


static func find_cover(world:World3D, origin:Vector3, threat_eye:Vector3,
	candidates:Array[SKCoverPoint], radius:float, obstacle_mask:int = 1,
	exclusions:Array[RID] = []) -> SKCoverPoint:
	if world == null or not origin.is_finite() or not threat_eye.is_finite() or not is_finite(radius) or radius <= 0:
		return null
	var map := world.navigation_map
	if not map.is_valid() or NavigationServer3D.map_get_iteration_id(map) == 0:
		return null
	var query := PhysicsRayQueryParameters3D.new()
	query.collision_mask = obstacle_mask
	query.exclude = exclusions
	query.to = threat_eye
	var selected:SKCoverPoint
	var shortest := INF
	for point in candidates:
		if not is_instance_valid(point) or not point.is_inside_tree() or point.get_world_3d() != world:
			continue
		var cover := point.global_position
		if origin.distance_squared_to(cover) > radius * radius:
			continue
		query.from = cover + Vector3.UP * point.crouch_height
		if world.direct_space_state.intersect_ray(query).is_empty():
			continue
		var peek := point.peek_position()
		if not _is_reachable(map, cover, peek):
			continue
		query.from = peek + Vector3.UP * point.aim_height
		if not world.direct_space_state.intersect_ray(query).is_empty():
			continue
		var path := NavigationServer3D.map_get_path(map, origin, cover, true)
		if not _reaches(path, origin, cover):
			continue
		var length := 0.0
		for index in range(1, path.size()):
			length += path[index - 1].distance_to(path[index])
		if length < shortest:
			shortest = length
			selected = point
	return selected


static func _is_reachable(map:RID, start:Vector3, finish:Vector3) -> bool:
	return _reaches(NavigationServer3D.map_get_path(map, start, finish, true), start, finish)


static func _reaches(path:PackedVector3Array, start:Vector3, finish:Vector3) -> bool:
	return not path.is_empty() and path[0].distance_to(start) <= NAVIGATION_TOLERANCE \
		and path[-1].distance_to(finish) <= NAVIGATION_TOLERANCE
