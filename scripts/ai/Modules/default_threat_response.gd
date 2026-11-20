extends AIModule


# How many levels weaker something needs to be to be considered "weaker".
const THREAT_LEVEL_WEAKER_INTERVAL = 1
# How many levels greater to be considered "stronger".
const THREAT_LEVEL_GREATER_INTERVAL = 1
# How many levels greater to be considered "significantly stronger".
const THREAT_LEVEL_MUCH_GREATER_INTERVAL = 5

const StealthDetectorModule = preload("default_stealth_detection.gd")

@export_category("Combat info")
## Will this actor initiate combat? [br]
## Peaceful: Will not initiate combat. [br]
## Bluffing: Variant of peaceful, they will warn and try to act tough, but never attack. [br
## Aggressive: Will attack anything below the [member attack_threshold] on sight. [br]
## Frenzied: Will attack anything, ignoring opinion.
@export_enum("Peaceful", "Bluffing", "Aggressive", "Frenzied") var aggression:int = 2
## Agressive NPCs will attack any entity with an opinion below this threshold.
@export_range(-100, 100) var attack_threshold:int = -50
## Response to combat. [br]
## Coward: Flees from combat. [br]
## Cautious: Cautious: Will flee unless stronger than target. [br]
## Average: Will fight unless outmatched. [br]
## Brave: Will fight unless very outmatched. [br]
## Foolhardy: Will never flee.
@export_enum("Coward", "Cautious", "Average", "Brave", "Foolhardy") var confidence:int = 2
## Response to witnessing combat. [br]
## Helps Nobody: Does not help anybody. [br]
## Helps people: Helps people above [member assistance_threshold].
@export_enum("Helps nobody", "Helps people") var assistance:int = 1
## If [member assistance] is "Helps people", it will assist entities with an opinion above this threshold.
@export_range(-100, 100) var assistance_threshold:int = 0
## How NPCs behave when hit by friends. [br]
## Neutral: Aggro friends immediately when hit. [br]
## Friend: During combat, won't attack player unless hit a number of times in an amount of time. Outside of combat, it will aggro the friendly immediately. [br]
## Ally: During combat, will ignore all attacks from friend. Outside of combat, behaves in the same way is "Friend" in combat. [br]
@export_enum("Neutral", "Friend", "Ally") var friendly_fire_behavior:int = 1

@export var warn_radius:float = 20
@export var attack_radius:float = 8
## Seconds between vigilance decisions while watching a threat.
## Vigilance runs as a main-thread state machine driven by _process;
## no worker threads touch gameplay state.
@export_range(0.05, 1.0, 0.05) var vigilance_interval:float = 0.15

## RefID of the entity currently being watched, or empty when not vigilant.
var _vigilant_target:StringName = &""
## Accumulated time since the last vigilance decision.
var _vigilance_elapsed:float = 0.0
## Whether the watched entity has already been warned.
var _warned:bool = false
## Whether this NPC is currently investigating a position.
var _investigating: bool = false


func _ready() -> void:
	_npc.awareness_state_changed.connect(_handle_perception_info.bind())
	_npc.hit_by.connect(func(who): _aggress(SKEntityManager.instance.get_entity(who) if SKEntityManager.instance else null))


func _handle_perception_info(what:StringName, state:int) -> void:
	var opinion = _npc.determine_opinion_of(what)
	var memory:Dictionary = _npc.perception_memory.get(what, {})
	var last_seen:Vector3 = memory.get(&"last_seen_position", Vector3.ZERO)
	var below_attack_threshold = (opinion <= attack_threshold) or aggression == 3 # will be below attack threshold by default if frenzied

	match state:
		StealthDetectorModule.FSM.AWARE_INVISIBLE:
			if aggression == 0: # if peaceful
				return
			# if threat, seek last known position
			if below_attack_threshold:
				_npc.printe("seek last known position")
				_npc.goap_memory["last_seen_position"] = NavPoint.new(_npc.parent_entity.world, last_seen) # commit to memory
				_npc.add_objective({"enemy_sought" = true}, true, 10) # add goal to seek position
		StealthDetectorModule.FSM.AWARE_VISIBLE:
			if aggression == 0: # if peaceful
				return

			# Cancel any ongoing investigation since we found a target
			if _investigating:
				_cancel_investigate()

			if below_attack_threshold: # if attack threshold or frenzied
				if not _npc.in_combat:
					_npc.printe("start vigilance")
					var e = SKEntityManager.instance.get_entity(what)
					if not e:
						return

					# attack immediately if frenzied
					if aggression == 3:
						_begin_attack(e)
						return

					_start_vigilance(e)
				else:
					_npc.printe("needs to attack")
		StealthDetectorModule.FSM.WARY:
			# Awareness has fully decayed — return to patrol if was investigating
			if _investigating:
				_end_investigate()
			return
		StealthDetectorModule.FSM.UNAWARE:
			if aggression == 0: # if peaceful
				return

			# if threat, investigate last known position
			if below_attack_threshold:
				_begin_investigate(what, last_seen)
				return


## Begin watching [param e] on the main thread. Decisions are made every
## [member vigilance_interval] seconds by [method _vigilance_tick].
func _start_vigilance(e:SKEntity) -> void:
	if not e:
		return
	if _npc.in_combat: # don't watch if already in combat
		_add_enemy(e)
		return
	_enter_vigilant_stance()
	_vigilant_target = e.name
	_warned = false
	# Decide on the next frame rather than waiting a full interval.
	_vigilance_elapsed = vigilance_interval


func _stop_vigilance() -> void:
	_vigilant_target = &""
	_vigilance_elapsed = 0.0
	_warned = false


func _process(delta:float) -> void:
	if _vigilant_target == &"":
		return
	# Inspector ranges do not constrain script assignments. Clamp invalid
	# intervals, and coalesce missed ticks after a stall into one current decision.
	var interval := maxf(vigilance_interval, 0.05)
	_vigilance_elapsed += maxf(delta, 0.0)
	if _vigilance_elapsed >= interval:
		_vigilance_elapsed = fmod(_vigilance_elapsed, interval)
		_vigilance_tick()


## One vigilance decision. Runs on the main thread; keeps watch until the
## target is out of range, leaves the world, or a fight starts. TODO: Visibility?
func _vigilance_tick() -> void:
	var e:SKEntity = SKEntityManager.instance.get_entity(_vigilant_target) if SKEntityManager.instance else null
	if not e or not is_instance_valid(e):
		_stop_vigilance()
		_enter_normal_state()
		return
	if _npc.in_combat: # combat started elsewhere while watching
		_stop_vigilance()
		_add_enemy(e)
		return
	# check if out of world
	if not _npc.parent_entity.world == e.world:
		_stop_vigilance()
		_enter_normal_state()
		return
	# range checks
	var distance_to_e = _npc.parent_entity.position.distance_squared_to(e.position)
	# check if out of range
	if distance_to_e > warn_radius ** 2:
		_stop_vigilance()
		_enter_normal_state()
		return
	# frenzied NPCs attack anything inside the warn ring;
	# everyone else attacks once inside the attack ring.
	if aggression == 3 or distance_to_e <= attack_radius ** 2:
		_npc.printe("in attack distance")
		_stop_vigilance()
		_begin_attack(e)
		return
	# between the rings: warn once, keep watching
	if not _warned:
		_npc.printe("become warned")
		_warn(e)
		_warned = true


func _begin_attack(e:SKEntity) -> void:
	# figure out response to confrontation
	_npc.printe("beginning attack")
	match aggression:
		0: # Peaceful
			_npc.printe("peaceful response")
			return
		1: # Bluffing
			_npc.printe("bluffing response")
			_flee(e)
		2, 3:
			# Add to goap memory
			_npc.printe("aggressive/frenzied response")
			_npc.set_combat_target(e.name)
			_add_enemy(e)
			# This will begin combat, because NPCs have a recurring goal where all enemies must be dead


## Record an enemy in GOAP memory. Enemies are always stored as stable
## entity RefIDs (StringName), matching [default_crime_report.gd].
func _add_enemy(e:SKEntity) -> void:
	if not e:
		return
	if _npc._combat_target != e.name:
		_npc._combat_target = e.name
	if _npc.goap_memory.has("enemies"):
		if not _npc.goap_memory["enemies"].has(e.name):
			_npc.printe("Adding enemy %s" % e.name)
			_npc.goap_memory["enemies"].append(e.name)
	else:
		_npc.goap_memory["enemies"] = [e.name]
		_npc.printe("Adding enemy %s" % e.name)
		if _npc._goap_component:
			_npc._goap_component.interrupt() # interrupt current task if entering combat


func _warn(e:SKEntity) -> void:
	# Issue warning to entity
	_npc.printe("warning!")
	_npc.warning.emit(e.name)


func _enter_normal_state() -> void:
	# undo vigilant stance
	_npc.printe("exit vigilant stance")


func _enter_vigilant_stance() -> void:
	# draw weapons, turn towards threat
	_npc.printe("enter vigilant stance")


func _flee(e:SKEntity) -> void:
	# tell GOAP to flee from enemies
	_npc.printe("flee")
	_npc.add_objective({"flee_from_enemies" : true}, true, 10)
	_npc.flee.emit(e.name)


## Response to being hit.
func _aggress(e:SKEntity) -> void:
	if not e or not is_instance_valid(e):
		return # attacker no longer exists
	# "Coward", "Cautious", "Average", "Brave", "Foolhardy"
	# Check friendly fire behavior first
	if _is_friendly(e):
		_handle_friendly_fire(e)
		return
	var threat = _determine_threat(e)
	match confidence:
		0: # Coward - flee
			_flee(e)
			return
		1: # Cautious - only attack if target weaker
			if threat == -1:
				_begin_attack(e)
				return
			else:
				_flee(e)
				return
		2: # Average - attack if evenly matched or stronger
			if threat <= 0:
				_begin_attack(e)
				return
			else:
				_flee(e)
				return
		3: # Brave - Fight unless significantly outmatched
			if threat <= 1:
				_begin_attack(e)
				return
			else:
				_flee(e)
				return
		4: # Foolhardy - always attack, no matter the threat
			_begin_attack(e)
			return


## Determines the threat level of another entity by conparing levels in a [SkillsComponent]. Returns: [br]
## -1: Weaker [br]
## 0: About the same or no skills component [br]
## 1: Stronger [br]
## 2: Significantly stronger [br]
## See [constant THREAT_LEVEL_WEAKER_INTERVAL], [constant THREAT_LEVEL_GREATER_INTERVAL], [constant THREAT_LEVEL_MUCH_GREATER_INTERVAL]
func _determine_threat(e:SKEntity) -> int:
	var e_sc = e.get_component("SkillsComponent")
	# if no skills component associated with the entity, default is 0
	if not e_sc:
		return 0

	var npc_sc = _npc.parent_entity.get_component("SkillsComponent")
	if not npc_sc:
		return 0
	var npc_level = npc_sc.level
	var e_level = e_sc.level
	var difference = e_level - npc_level # negative is weaker

	# Check if it's a bit weaker
	if difference < -THREAT_LEVEL_WEAKER_INTERVAL:
		return -1
	# Check for much greater
	if difference > THREAT_LEVEL_MUCH_GREATER_INTERVAL:
		return 2
	# Then check for a bit greater
	if difference > THREAT_LEVEL_GREATER_INTERVAL:
		return 1
	# Else about the same
	return 0


func _clean_up() -> void:
	_stop_vigilance()


func _exit_tree() -> void:
	_stop_vigilance()


## Begin investigating the last known position of a suspected threat.
## Records the position in GOAP memory and adds a high-priority objective.
func _begin_investigate(what: StringName, last_seen: Vector3) -> void:
	if _investigating:
		return # already investigating
	_investigating = true
	_npc.printe("investigating last known position of %s" % what)
	_npc.goap_memory["investigate_position"] = NavPoint.new(_npc.parent_entity.world, last_seen)
	_npc.add_objective({"area_investigated": true}, true, 5) # lower priority than combat/seek
	_npc.investigate_started.emit(last_seen)


## Cancel an ongoing investigation (e.g., because we found the target).
func _cancel_investigate() -> void:
	if not _investigating:
		return
	_investigating = false
	_npc.goap_memory.erase("investigate_position")
	_npc.remove_objective_by_goals({"area_investigated": true})


## End investigation because awareness fully decayed — return to patrol.
func _end_investigate() -> void:
	if not _investigating:
		return
	_investigating = false
	_npc.printe("investigation finished — nothing found, returning to patrol")
	_npc.goap_memory.erase("investigate_position")
	# The objective should already be removed since it was remove_after_satisfied,
	# but clean up in case it's still pending.
	_npc.remove_objective_by_goals({"area_investigated": true})
	_npc.investigate_ended.emit()


## Returns true if the given entity is considered friendly based on opinion.
func _is_friendly(e: SKEntity) -> bool:
	var opinion: float = _npc.determine_opinion_of(e.name)
	return opinion > attack_threshold


## Handle being hit by a friendly entity based on [member friendly_fire_behavior].
func _handle_friendly_fire(e: SKEntity) -> void:
	match friendly_fire_behavior:
		0: # Neutral — aggro immediately
			_begin_attack(e)
		1: # Friend — during combat ignore a few hits, outside combat aggro
			if _npc.in_combat:
				# During combat, tolerate friendly fire (don't retaliate)
				_npc.printe("friendly fire during combat from %s — tolerating" % e.name)
			else:
				# Outside combat, retaliate
				_npc.printe("friendly fire outside combat from %s — retaliating" % e.name)
				_begin_attack(e)
		2: # Ally — during combat ignore all, outside combat tolerate
			if _npc.in_combat:
				_npc.printe("ally friendly fire during combat from %s — ignoring" % e.name)
			else:
				_npc.printe("ally friendly fire outside combat from %s — tolerating" % e.name)
	_npc.friendly_fire_response.emit()


func get_type() -> String:
	return "DefaultThreatResponseModule"
