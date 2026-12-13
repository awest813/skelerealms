class_name SKCameraFeel
extends RefCounted
## Camera feel state for first-person puppets: recoil kick with recovery,
## trauma-based screen shake and smoothed field of view.
##
## Pure state with no node dependencies, so it is testable headless and
## reusable by custom controllers. [FPSPlayerPuppet] owns one and applies it:
## recoil is a pitch/yaw offset added on top of the player's look (so shots
## follow the kick and the view settles back), while shake is applied through
## [member Camera3D.h_offset] / [member Camera3D.v_offset], which moves the
## view without turning the camera, so it never disturbs aim.


## Degrees the view climbs per unit of [member WeaponDefinition.recoil].
var recoil_kick_degrees: float = 1.2
## Random horizontal kick as a fraction of the vertical kick.
var recoil_yaw_ratio: float = 0.3
## Degrees per second the recoil offset settles back toward the aim point.
var recoil_return_speed: float = 9.0
## Cap on the accumulated recoil pitch offset, in degrees (0 = uncapped).
var max_recoil_pitch: float = 12.0
## Trauma lost per second (trauma runs 0..1; shake scales with trauma²).
var trauma_decay: float = 1.6
## View offset at full trauma, in metres.
var max_shake_offset: float = 0.08
## Shake oscillation speed.
var shake_frequency: float = 24.0
## Field of view smoothing rate (higher is snappier).
var fov_smoothing: float = 10.0

## Current recoil offset, in degrees (pitch up is positive).
var recoil_pitch: float = 0.0
var recoil_yaw: float = 0.0
## Current trauma, 0..1.
var trauma: float = 0.0
## Current smoothed field of view (0 until the first [method step_fov]).
var fov: float = 0.0
## Shake view offset for this frame (x = horizontal, y = vertical).
var shake_offset: Vector2 = Vector2.ZERO

var _time: float = 0.0
var _rng := RandomNumberGenerator.new()


## Seed the yaw jitter, for deterministic replays and tests.
func seed_rng(value: int) -> void:
	_rng.seed = value


## Kick the view for a shot with [param recoil] (weapon recoil units).
func kick(recoil: float) -> void:
	if not is_finite(recoil) or recoil <= 0.0:
		return
	var pitch := recoil * recoil_kick_degrees
	recoil_pitch += pitch
	if max_recoil_pitch > 0.0:
		recoil_pitch = minf(recoil_pitch, max_recoil_pitch)
	recoil_yaw += _rng.randf_range(-1.0, 1.0) * pitch * recoil_yaw_ratio


## Add screen shake (0..1, clamped). Explosions ~0.6, hits ~0.2-0.4.
func add_trauma(amount: float) -> void:
	if is_finite(amount) and amount > 0.0:
		trauma = clampf(trauma + amount, 0.0, 1.0)


## Advance recoil recovery and shake by [param delta] seconds.
func step(delta: float) -> void:
	if not is_finite(delta) or delta <= 0.0:
		return
	_time += delta
	var settle := recoil_return_speed * delta
	recoil_pitch = move_toward(recoil_pitch, 0.0, settle)
	recoil_yaw = move_toward(recoil_yaw, 0.0, settle * maxf(recoil_yaw_ratio, 0.1))
	trauma = maxf(trauma - trauma_decay * delta, 0.0)
	var strength := trauma * trauma * max_shake_offset
	if strength <= 0.0:
		shake_offset = Vector2.ZERO
	else:
		# Two incommensurate sines per axis: cheap, smooth, non-repeating enough.
		var t := _time * shake_frequency
		shake_offset = Vector2(
			sin(t * 1.0) * 0.6 + sin(t * 2.37 + 1.3) * 0.4,
			sin(t * 1.21 + 0.7) * 0.6 + sin(t * 2.93 + 2.1) * 0.4) * strength


## Move the smoothed field of view toward [param target] and return it.
func step_fov(target: float, delta: float) -> float:
	if not is_finite(target) or target <= 0.0:
		return fov
	if fov <= 0.0 or not is_finite(delta) or delta <= 0.0:
		fov = target if fov <= 0.0 else fov
		return fov
	fov = lerpf(fov, target, clampf(fov_smoothing * delta, 0.0, 1.0))
	if absf(fov - target) < 0.01:
		fov = target
	return fov


## Drop all recoil and shake (after a load, teleport or death).
func reset() -> void:
	recoil_pitch = 0.0
	recoil_yaw = 0.0
	trauma = 0.0
	shake_offset = Vector2.ZERO


## Target field of view for [param base_fov] given ADS progress (0..1),
## the weapon's ADS multiplier and a sprint boost (degrees, 0 when walking).
static func target_fov(base_fov: float, ads_progress: float, ads_multiplier: float, sprint_boost: float) -> float:
	var ads := clampf(ads_progress if is_finite(ads_progress) else 0.0, 0.0, 1.0)
	var zoom := lerpf(1.0, clampf(ads_multiplier, 0.05, 1.0) if is_finite(ads_multiplier) else 1.0, ads)
	# Sprinting while aimed should not widen the sight picture.
	return clampf(base_fov * zoom + sprint_boost * (1.0 - ads), 1.0, 179.0)
