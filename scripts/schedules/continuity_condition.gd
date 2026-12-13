class_name ContinuityCondition
extends ScheduleCondition
## Schedule condition that passes when a continuity flag holds [member value].
## Flags may be written as bools (dialogue), numbers or numeric strings; all
## compare numerically (true == 1, false == 0), so mixed writers never error.

@export var flag:String
@export var value:float

func evaluate() -> bool:
	# A missing flag never matches.
	if not GameInfo.continuity_flags.has(flag):
		return false
	var stored:Variant = GameInfo.continuity_flags[flag]
	var number := ContinuityFlags.to_number(stored, NAN)
	return not is_nan(number) and is_equal_approx(number, value)
