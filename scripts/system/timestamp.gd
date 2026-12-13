class_name Timestamp
extends Resource


# SO much repetitive code

@export_flags("Minute:1", "Hour:2", "Day:4", "Week:8", "Month:16", "Year:32") var compare:int = 0b00010
var use_minute:bool:
	get:
		return compare & 1 == 1
@export var minute:int
var use_hour:bool:
	get:
		return compare & 2 == 2
@export var hour:int
var use_day:bool:
	get:
		return compare & 4 == 4
@export var day:int
var use_week:bool:
	get:
		return compare & 8 == 8
@export var week:int
var use_month:bool:
	get:
		return compare & 16 == 16
@export var month:int
var use_year:bool:
	get:
		return compare & 32 == 32
@export var year:int


static func build_from_world_timestamp() -> Timestamp:
	var stamp:Timestamp = Timestamp.new()
	
	# Set using: compare every field. is_in_between uses the bounds' compare mask
	# so an event that only specifies hours still compares only hours.
	stamp.compare = 0b111111
	
	# Set times
	stamp.minute = GameInfo.minute
	stamp.hour = GameInfo.hour
	stamp.day = GameInfo.day
	stamp.week = GameInfo.week
	stamp.month = GameInfo.month
	stamp.year = GameInfo.year
	
	return stamp

func is_in_between(from:Timestamp, to:Timestamp) -> bool:
	var mask:int = from.compare & to.compare
	if mask == 0:
		return true
	var start := _compare_value(from, mask)
	var end := _compare_value(to, mask)
	var current := _compare_value(self, mask)
	if start == end:
		# Equal bounds (e.g. 00:00 -> 00:00) mean "the whole cycle", not "never".
		return true
	if start < end:
		return start <= current and current < end
	# Overnight/end-of-week wrap: e.g. 22:00 -> 06:00.
	return current >= start or current < end


func _compare_value(stamp:Timestamp, mask:int) -> int:
	var minutes_per_hour := int(ProjectSettings.get_setting("skelerealms/minutes_per_hour", 60))
	var hours_per_day := int(ProjectSettings.get_setting("skelerealms/hours_per_day", 24))
	var days_per_week := int(ProjectSettings.get_setting("skelerealms/days_per_week", 7))
	var weeks_per_month := int(ProjectSettings.get_setting("skelerealms/weeks_in_month", 4))
	var months_per_year := int(ProjectSettings.get_setting("skelerealms/months_in_year", 12))
	var value := 0
	if mask & 1:
		value += stamp.minute
	if mask & 2:
		value += stamp.hour * minutes_per_hour
	if mask & 4:
		value += stamp.day * hours_per_day * minutes_per_hour
	if mask & 8:
		value += stamp.week * days_per_week * hours_per_day * minutes_per_hour
	if mask & 16:
		value += stamp.month * weeks_per_month * days_per_week * hours_per_day * minutes_per_hour
	if mask & 32:
		value += stamp.year * months_per_year * weeks_per_month * days_per_week * hours_per_day * minutes_per_hour
	return value


## If timestamp is less than or equal to
func lte(to:Timestamp) -> bool:
	# if we are using the minute and the minute is less than to.minute
	# Ditto for all fields.
	if use_minute and not (minute <= to.minute):
		return false
	if use_hour and not (hour <= to.hour):
		return false
	if use_day and not (day <= to.day):
		return false
	if use_week and not (week <= to.week):
		return false
	if use_month and not ( month <= to.month):
		return false
	if use_year and not (year <= to.year):
		return false
	
	return true


## If timestamp is greater than or equal to
func gte(to:Timestamp) -> bool:
	# if we are using the minute and the minute is less than to.minute
	# Ditto for all fields.
	if use_minute and not (minute >= to.minute):
		return false
	if use_hour and not (hour >= to.hour):
		return false
	if use_day and not (day >= to.day):
		return false
	if use_week and not (week >= to.week):
		return false
	if use_month and not ( month >= to.month):
		return false
	if use_year and not (year >= to.year):
		return false
	
	return true


func time_since(other:Timestamp) -> Dictionary:
	return {
		&"year": other.year - year,
		&"month": other.month - month,
		&"week": other.week - week,
		&"day": other.day - day,
		&"hour": other.hour - hour,
		&"minute": other.minute - minute
	}


## Convert a dictionary time, like produced by [method time_since], to minutes.
static func dict_to_minutes(t:Dictionary) -> int:
	var my:int = t.year * ProjectSettings.get_setting("skelerealms/months_in_year") # months from years
	var wm: int = (t.month + my) * ProjectSettings.get_setting("skelerealms/weeks_in_month") # weeks from months
	var dw: int = (t.week + wm) * ProjectSettings.get_setting("skelerealms/days_per_week") # days from weeks
	var hd: int = (t.day + dw) * ProjectSettings.get_setting("skelerealms/hours_per_day") # hours from days
	var mh: int = (t.hour + hd) * ProjectSettings.get_setting("skelerealms/minutes_per_hour") # minutes from hours
	return t.minute + mh
