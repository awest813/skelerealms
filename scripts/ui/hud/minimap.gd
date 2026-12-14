class_name SKMinimap
extends SKMapView
## Player-centred north-up view of the same map and waypoint data.

func _init() -> void:
	follow_player = true
	allow_waypoints = false
	show_labels = false
	custom_minimum_size = Vector2(160, 160)
