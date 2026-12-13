class_name VitalRateEffect
extends TimedStatusEffect
## Restores or drains a vital while the timed effect is active.

enum Vital { HEALTH, MOXIE, WILL }

const MESSAGES := [&"change_health", &"change_moxie", &"change_will"]

@export var vital:Vital = Vital.HEALTH
@export var amount_per_second:float = 5.0


func on_effect_tick(delta:float, target:StatusEffectHost) -> void:
	if int(vital) >= 0 and int(vital) < MESSAGES.size() and is_finite(amount_per_second):
		target.message_broadcast.emit(MESSAGES[vital], [amount_per_second * delta])
