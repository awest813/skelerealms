extends Node
## OBEY THE CRIME MASTER[br]
## This keeps track of any crimes committed against various [Coven]s.


## Bounty amounts for various crime severity levels.
const bounty_amount:Dictionary = {
	0 : 0,
	1 : 500,
	2 : 10000,
	5 : 100000,
}


## Tracked crimes.
## [codeblock]
## {
##		coven: {
##			"punished" : []
##			"unpunished": []
##		}
## }
## [/codeblock]
var crimes:Dictionary[StringName, Dictionary] = {}
## This is a has set. All crimes reported will go into this set to be processed in the next frame.
## This is so that the same crime doesn't get reported over and over again. 
var crime_queue:Dictionary[Crime, bool] = {}
signal crimes_against_covens_updated(affected:Array[StringName])
signal crime_committed(crime:Crime, position:Vector3)


func _ready() -> void:
	add_to_group("savegame_gameinfo")


## Move all unpunished crimes to punished crimes.
## [annotation @rpc] — authority-only: only the server should mark crimes as punished.
@rpc("authority", "reliable")
func punish_crimes(coven:StringName) -> void:
	if not crimes.has(coven):
		return
	crimes[coven]["punished"].append_array(crimes[coven]["unpunished"])
	crimes[coven]["unpunished"].clear()
	crimes_against_covens_updated.emit([coven])


## Report a crime. The caller is also added as a witness.
## [annotation @rpc] — any peer can report witnessing a crime; server processes it.
@rpc("any_peer", "call_local", "reliable")
func add_crime(crime:Crime, witness:StringName) -> void:
	if crime == null:
		return
	crime_queue[crime] = true
	if witness != &"" and not crime.witnesses.has(witness):
		crime.witnesses.append(witness)


func _process(_delta: float) -> void:
	if crime_queue.is_empty():
		return
	_process_crime_queue()


func _process_crime_queue() -> void:
	for crime in crime_queue:
		if crime.victim == "":
			continue
		# add crime to covens: the victim's covens, or the coven itself when the
		# victim is a faction (faction-owned property).
		var victim_covens:Array = []
		var victim_coven := CovenSystem.get_coven(StringName(crime.victim))
		if victim_coven:
			victim_covens = [victim_coven.coven_id]
		else:
			var victim_entity = SKEntityManager.instance.get_entity(crime.victim) if SKEntityManager.instance else null
			if not victim_entity:
				continue
			var cc = victim_entity.get_node_or_null(^"CovensComponent")
			if cc:
				victim_covens = (cc as CovensComponent).covens.keys()
		if not victim_covens.is_empty():
			var affected:Array[StringName] = []
			for coven: StringName in victim_covens:
				## Skip if the coven is not loaded or doesn't track crime
				var coven_data := CovenSystem.get_coven(coven)
				if not coven_data or not coven_data.track_crime:
					continue

				if crimes.has(coven):
					# A crime reported again in a later frame (another witness)
					# must not be recorded - and charged - twice.
					if crimes[coven]["unpunished"].has(crime) or crimes[coven]["punished"].has(crime):
						continue
					crimes[coven]["unpunished"].append(crime)
				else: # if coven doesnt have crimes against it, initialize table
					crimes[coven] = {
						"punished" : [],
						"unpunished" : [crime]
					}
				affected.append(coven)
			if not affected.is_empty():
				crimes_against_covens_updated.emit(affected)
	crime_queue.clear()


## Returns the max wanted level for crimes against a Coven.
func max_crime_severity(id:StringName, coven:StringName) -> int:
	if not crimes.has(coven):
		return 0
	var cr = crimes[coven]["unpunished"]\
		.filter(func(x:Crime): return x.perpetrator == id)\
		.map(func(x:Crime): return x.severity)
	return 0 if cr.is_empty() else cr.max()


## Calculate the bounty a Coven has for an entity.
func bounty_for_coven(id:StringName, coven:StringName) -> int:
	if not crimes.has(coven):
		return 0
	var ba:Dictionary = bounty_amount
	if SkeleRealmsGlobal.config and not SkeleRealmsGlobal.config.bounty_amounts.is_empty():
		ba = SkeleRealmsGlobal.config.bounty_amounts
	return crimes[coven]["unpunished"]\
		.filter(func(x:Crime): return x.perpetrator == id)\
		.reduce(func(sum:int, x:Crime): return sum + bounty_for_severity(x.severity, ba), 0)


## Bounty for one crime of [param severity]. Severities missing from the table
## use the nearest lower listed severity, so custom crimes are never free.
static func bounty_for_severity(severity:int, table:Dictionary = bounty_amount) -> int:
	if table.has(severity):
		return int(table[severity])
	var best_key := -1
	for k in table:
		var ki := int(k)
		if ki <= severity and ki > best_key:
			best_key = ki
	if best_key < 0:
		return 0
	for k in table:
		if int(k) == best_key:
			return int(table[k])
	return 0


## Total unpunished bounty on [param id] across every coven.
func total_bounty(id:StringName) -> int:
	var total := 0
	for coven:StringName in crimes:
		total += bounty_for_coven(id, coven)
	return total


## Covens that currently hold an unpunished crime by [param id].
func covens_wanting(id:StringName) -> Array[StringName]:
	var out:Array[StringName] = []
	for coven:StringName in crimes:
		for c:Crime in crimes[coven]["unpunished"]:
			if c.perpetrator == id:
				out.append(coven)
				break
	return out


## Mark only [param id]'s unpunished crimes against [param coven] as punished
## (paid bounty, served jail time). Returns how many crimes were cleared.
func punish_crimes_of(id:StringName, coven:StringName) -> int:
	if not crimes.has(coven):
		return 0
	var keep:Array = []
	var moved := 0
	for c:Crime in crimes[coven]["unpunished"]:
		if c.perpetrator == id:
			crimes[coven]["punished"].append(c)
			moved += 1
		else:
			keep.append(c)
	if moved > 0:
		crimes[coven]["unpunished"].clear()
		crimes[coven]["unpunished"].append_array(keep)
		crimes_against_covens_updated.emit([coven] as Array[StringName])
	return moved


## Pay [param id]'s bounty with [param coven] from [param inventory] in
## [param currency]. Clears the crimes and returns true only if the full amount
## could be paid.
func pay_bounty(id:StringName, coven:StringName, inventory:InventoryComponent, currency:StringName = &"") -> bool:
	var amount := bounty_for_coven(id, coven)
	if amount <= 0:
		punish_crimes_of(id, coven)
		return true
	if inventory == null:
		return false
	var cur := currency if currency != &"" else SkeleRealmsGlobal.get_default_currency()
	if int(inventory.currencies.get(cur, 0)) < amount or not inventory.remove_money(amount, cur):
		return false
	punish_crimes_of(id, coven)
	return true


func save() -> Dictionary:
	var data := {}
	for coven: StringName in crimes:
		var entry: Dictionary = crimes[coven]
		data[str(coven)] = {
			"punished": (entry["punished"] as Array).map(func(c: Crime) -> Dictionary: return c.serialize()),
			"unpunished": (entry["unpunished"] as Array).map(func(c: Crime) -> Dictionary: return c.serialize()),
		}
	return {
		"crime" : data
	}


func load_data(data:Dictionary) -> void:
	crimes.clear()
	var saved: Variant = data.get("crime", {})
	if not saved is Dictionary:
		return
	for key: Variant in saved:
		var coven := StringName(str(key))
		var entry: Variant = saved[key]
		if not entry is Dictionary:
			continue
		var punished: Array[Crime] = []
		var unpunished: Array[Crime] = []
		for raw: Variant in entry.get("punished", []):
			if raw is Dictionary:
				punished.append(Crime.deserialize(raw))
		for raw: Variant in entry.get("unpunished", []):
			if raw is Dictionary:
				unpunished.append(Crime.deserialize(raw))
		crimes[coven] = {
			"punished": punished,
			"unpunished": unpunished,
		}


func reset_data() -> void:
	crimes = {}
	crime_queue.clear()


func _exit_tree() -> void:
	crimes = {}
	crime_queue.clear()
