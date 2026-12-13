class_name ContinuityFlags
extends RefCounted
## Value rules shared by everything that reads continuity flags (dialogue,
## schedules, quests). Flags are written by different systems as bools,
## numbers or strings, and JSON saves turn ints into floats, so readers coerce
## instead of comparing raw Variants ([code]true == 1.0[/code] is a script
## error in Godot 4).


## Comparison operators accepted by [method compare].
const OPERATORS:Array[String] = ["==", "!=", "<", "<=", ">", ">="]


## Loose truthiness: bools as-is, numbers when non-zero, strings when non-empty,
## null as false, anything else as true.
static func is_truthy(value:Variant) -> bool:
	match typeof(value):
		TYPE_NIL: return false
		TYPE_BOOL: return value
		TYPE_INT, TYPE_FLOAT: return value != 0
		TYPE_STRING, TYPE_STRING_NAME: return not str(value).is_empty()
	return true


## Whether [param value] has a numeric reading (bool, int, float or a numeric
## string).
static func is_numeric(value:Variant) -> bool:
	match typeof(value):
		TYPE_BOOL, TYPE_INT, TYPE_FLOAT: return true
		TYPE_STRING, TYPE_STRING_NAME: return str(value).is_valid_float()
	return false


## Numeric view of a flag: bools as 1/0, numeric strings parsed, null and
## anything non-numeric as [param fallback].
static func to_number(value:Variant, fallback:float = 0.0) -> float:
	match typeof(value):
		TYPE_BOOL: return 1.0 if value else 0.0
		TYPE_INT, TYPE_FLOAT: return float(value)
		TYPE_STRING, TYPE_STRING_NAME:
			var text := str(value)
			return text.to_float() if text.is_valid_float() else fallback
	return fallback


## Compare a stored flag to [param expected] with one of [constant OPERATORS].
## Numeric when both sides read as numbers (missing flags read as 0); otherwise
## only == and != apply, comparing as strings. Unknown operators fail.
static func compare(stored:Variant, op:String, expected:Variant) -> bool:
	if not OPERATORS.has(op):
		return false
	var left:Variant = 0.0 if stored == null else stored
	if is_numeric(left) and is_numeric(expected):
		var a := to_number(left)
		var b := to_number(expected)
		match op:
			"==": return is_equal_approx(a, b)
			"!=": return not is_equal_approx(a, b)
			"<": return a < b and not is_equal_approx(a, b)
			"<=": return a <= b or is_equal_approx(a, b)
			">": return a > b and not is_equal_approx(a, b)
			">=": return a >= b or is_equal_approx(a, b)
	match op:
		"==": return str(left) == str(expected)
		"!=": return str(left) != str(expected)
	return false
