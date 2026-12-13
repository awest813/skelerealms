class_name SKEnvironmentController
extends Node
## Base class for day/night environment controllers.
##
## Extend this class and implement [method _apply_time] to drive
## [WorldEnvironment], [DirectionalLight3D] (sun angle/color), or any
## other scene nodes based on the current world time.
##
## The controller connects to [GameInfo]'s time signals automatically.
## The first call to [method _apply_time] happens in [method _ready] using the
## current world time so the environment is correct on game load.
##
## ## Typical Usage
## ```gdscript
## class_name MyEnvironment
## extends SKEnvironmentController
##
## @export var sun: DirectionalLight3D
## @export var sky: WorldEnvironment
##
## func _apply_time(progress: float) -> void:
##     # progress is 0.0 (midnight) → 1.0 (midnight next day)
##     var sun_angle := lerpf(-90.0, 270.0, progress)
##     sun.rotation_degrees.x = sun_angle
## ```


## Emitted whenever [method _apply_time] is called.
## [param progress] is the fractional progress through the in-game day (0.0–1.0).
signal time_applied(progress: float)

## Update every frame (interpolating within the current minute) instead of
## once per in-game minute. With the default 2 s minutes a per-minute sun
## visibly steps; enable this for smooth shadows and sky colour.
@export var continuous: bool = false
## Skip a continuous update when progress moved less than this (saves
## re-applying identical values every frame while paused).
@export var min_progress_step: float = 0.00001

var _last_progress: float = -1.0


func _ready() -> void:
	# Connect to minute-level time signals so the environment updates every in-game minute.
	if not Engine.is_editor_hint():
		GameInfo.minute_incremented.connect(_on_time_changed)
		# Loading a save jumps the clock: re-apply instead of waiting a minute.
		GameInfo.game_loaded.connect(_on_time_changed)
		# Apply immediately on startup so the environment reflects a loaded save.
		_on_time_changed()
	set_process(continuous and not Engine.is_editor_hint())


func _process(_delta: float) -> void:
	if not continuous:
		set_process(false)
		return
	if absf(_day_progress() - _last_progress) >= min_progress_step:
		_on_time_changed()


## Called every in-game minute. Override [method _apply_time] rather than this.
func _on_time_changed() -> void:
	var progress := _day_progress()
	_last_progress = progress
	_apply_time(progress)
	time_applied.emit(progress)


## Override this in a subclass to drive environment nodes.
## [param progress] is a normalised float from 0.0 (start of day) to 1.0 (end of day).
func _apply_time(_progress: float) -> void:
	pass


## Compute the fractional progress through the current in-game day (0.0–1.0).
func _day_progress() -> float:
	var hours_per_day: float = ProjectSettings.get_setting("skelerealms/hours_per_day", 24.0)
	var minutes_per_hour: float = ProjectSettings.get_setting("skelerealms/minutes_per_hour", 60.0)
	var total_minutes: float = hours_per_day * minutes_per_hour
	return day_progress_for(GameInfo.hour, GameInfo.minute, GameInfo.time_fraction, hours_per_day, minutes_per_hour)


## Pure day-progress math, extracted for tests. [param fraction] is the
## progress through the current minute; it is clamped below 1 because the
## clock timer can lag a frame behind the minute boundary, which would
## otherwise make the sun jump forward and snap back.
static func day_progress_for(hour: float, minute: float, fraction: float, hours_per_day: float, minutes_per_hour: float) -> float:
	var total_minutes: float = hours_per_day * minutes_per_hour
	if total_minutes <= 0.0:
		return 0.0
	var current_minutes: float = hour * minutes_per_hour + minute + clampf(fraction, 0.0, 0.999)
	return clampf(current_minutes / total_minutes, 0.0, 1.0)
