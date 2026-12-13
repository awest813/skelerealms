extends Node
## Tracks all [Coven]s in the game, and answers faction questions:
## coven-to-coven opinions and dispositions, player reputation, membership,
## and how a coven (or an entity) regards a specific entity.
##
## Opinions are clamped to [constant OPINION_MIN]..[constant OPINION_MAX].
## The player is implicitly a member of the player coven
## ([code]skelerealms/player_coven[/code], default [code]Player[/code]):
## a coven's opinion of that coven is the player's reputation with it.


## A coven's opinion of another coven changed.
signal opinion_changed(of:StringName, what:StringName, old_value:int, new_value:int)
## A coven's disposition toward another coven crossed a threshold.
signal disposition_changed(of:StringName, what:StringName, old_disposition:int, new_disposition:int)
## An entity joined a coven, left it (rank 0), or changed rank.
signal membership_changed(ref_id:StringName, coven:StringName, old_rank:int, new_rank:int)

const OPINION_MIN := -100
const OPINION_MAX := 100
const DEFAULT_PLAYER_COVEN := &"Player"

var covens:Dictionary[StringName, Coven] = {}
var regex:RegEx
## Pristine opinions captured when a coven is registered, for reset/new game.
var _default_opinions:Dictionary[StringName, Dictionary] = {}


func _ready() -> void:
	add_to_group("savegame_gameinfo")
	GameInfo.game_started.connect(func():
		regex = RegEx.new()
		regex.compile("([^\\/\n\\r]+)\\.t?res")
		_cache_covens(ProjectSettings.get_setting("skelerealms/covens_path"))
		)


## Gets a [Coven] if it exists.
func get_coven(coven:StringName) -> Coven:
	return covens[coven] if covens.has(coven) else null


## Caches all covens in the project.
func _cache_covens(path:String) -> void:
	var dir = DirAccess.open(path)
	if dir:
		dir.list_dir_begin()
		var file_name = dir.get_next()
		while file_name != "":
			if '.remap' in file_name:
				file_name = file_name.trim_suffix('.remap')
			if dir.current_is_dir(): # if is directory, cache subdirectory
				_cache_covens("%s/%s" % [path, file_name])
			else: # if filename, cache
				var result = regex.search(file_name)
				if result:
					add_coven(load("%s/%s" % [path, file_name]) as Coven)
			file_name = dir.get_next()
		dir.list_dir_end()
	else:
		push_warning("CovenSystem: Could not open directory '%s'." % path)


## Add coven to system.
func add_coven(c:Coven) -> void:
	covens[c.coven_id] = c
	_default_opinions[c.coven_id] = c.other_coven_opinions.duplicate(true)


## Remove coven from system.
func remove_coven(id:StringName) -> void:
	covens.erase(id)
	_default_opinions.erase(id)


# ── Coven-to-coven ──────────────────────────────────────────────────────


## The opinion coven [param of] has of coven [param what]: its authored or
## changed value, its [member Coven.member_opinion] for itself, otherwise 0.
func get_opinion(of:StringName, what:StringName) -> int:
	var c := get_coven(of)
	if c == null:
		return 0
	return c.get_coven_opinions([what])[0]


## Set the opinion coven [param of] has of coven [param what] (clamped).
func set_opinion(of:StringName, what:StringName, value:int) -> void:
	var c := get_coven(of)
	if not c:
		return
	var old_value := get_opinion(of, what)
	var old_disposition := c.get_disposition(old_value)
	var new_value := clampi(value, OPINION_MIN, OPINION_MAX)
	c.other_coven_opinions[what] = new_value
	if new_value != old_value:
		opinion_changed.emit(of, what, old_value, new_value)
	var new_disposition := c.get_disposition(new_value)
	if new_disposition != old_disposition:
		disposition_changed.emit(of, what, old_disposition, new_disposition)


## Change the opinion a coven (of) has of another coven (what) by amount.
func change_opinion(of:StringName, what:StringName, amount:int) -> void:
	set_opinion(of, what, get_opinion(of, what) + amount)


## Change both covens' opinions of each other (wars, treaties).
func change_mutual_opinion(a:StringName, b:StringName, amount:int) -> void:
	change_opinion(a, b, amount)
	change_opinion(b, a, amount)


## Disposition of coven [param of] toward coven [param what], judged by
## [param of]'s thresholds. Unknown covens are neutral.
func get_disposition(of:StringName, what:StringName) -> Coven.Disposition:
	var c := get_coven(of)
	if c == null:
		return Coven.Disposition.NEUTRAL
	return c.get_disposition(get_opinion(of, what))


## Whether either coven is hostile toward the other.
func are_hostile(a:StringName, b:StringName) -> bool:
	return get_disposition(a, b) == Coven.Disposition.HOSTILE \
		or get_disposition(b, a) == Coven.Disposition.HOSTILE


# ── Player reputation ───────────────────────────────────────────────────


## The coven id that stands for the player (project setting
## [code]skelerealms/player_coven[/code]).
func player_coven() -> StringName:
	return StringName(str(ProjectSettings.get_setting("skelerealms/player_coven", DEFAULT_PLAYER_COVEN)))


## The player's reputation with a coven: that coven's opinion of the player coven.
func get_reputation(coven:StringName) -> int:
	return get_opinion(coven, player_coven())


## Adjust the player's reputation with a coven (clamped).
func change_reputation(coven:StringName, amount:int) -> void:
	change_opinion(coven, player_coven(), amount)


## How a coven regards the player, by its own thresholds.
func get_reputation_disposition(coven:StringName) -> Coven.Disposition:
	return get_disposition(coven, player_coven())


# ── Membership and entities ─────────────────────────────────────────────


func _entity(who:Variant) -> SKEntity:
	if who is SKEntity:
		return who
	if SKEntityManager.instance == null:
		return null
	return SKEntityManager.instance.get_entity(StringName(str(who)))


## The player entity: the first registered entity with a PlayerComponent.
func find_player() -> SKEntity:
	if SKEntityManager.instance == null:
		return null
	var cached := SKEntityManager.instance.entities.get(&"Player") as SKEntity
	if cached and is_instance_valid(cached) and cached.has_component("PlayerComponent"):
		return cached
	for ref in SKEntityManager.instance.entities:
		var e:SKEntity = SKEntityManager.instance.entities[ref]
		if e and is_instance_valid(e) and e.has_component("PlayerComponent"):
			return e
	return null


## Whether [param who] (an [SKEntity] or ref id) is the player.
func is_player(who:Variant) -> bool:
	var e := _entity(who)
	return e != null and e.has_component("PlayerComponent")


## Coven ids [param who] belongs to. The player always counts as a member of
## the player coven, even without a [CovensComponent].
func covens_of(who:Variant) -> Array[StringName]:
	var out:Array[StringName] = []
	var e := _entity(who)
	if e == null:
		return out
	var cc := e.get_node_or_null(^"CovensComponent") as CovensComponent
	if cc:
		out.assign(cc.covens.keys())
	if e.has_component("PlayerComponent") and not out.has(player_coven()):
		out.append(player_coven())
	return out


## The rank [param who] holds in [param coven], or 0 when not a member.
func get_rank(who:Variant, coven:StringName) -> int:
	var e := _entity(who)
	if e == null:
		return 0
	var cc := e.get_node_or_null(^"CovensComponent") as CovensComponent
	if cc:
		return cc.get_coven_rank(coven)
	return 1 if coven == player_coven() and e.has_component("PlayerComponent") else 0


## Make [param who] a member of [param coven] at [param rank] (the coven's
## lowest rank when 0), adding a [CovensComponent] if the entity has none.
## Returns false for unknown entities.
func join(who:Variant, coven:StringName, rank:int = 0) -> bool:
	var e := _entity(who)
	if e == null or coven == &"":
		return false
	var cc := e.get_node_or_null(^"CovensComponent") as CovensComponent
	if cc == null:
		cc = CovensComponent.new()
		e.add_component(cc)
	if rank <= 0:
		var c := get_coven(coven)
		rank = c.min_rank() if c else 1
	cc.add_to_coven(coven, rank)
	return true


## Remove [param who] from [param coven]. Returns whether they were a member.
func leave(who:Variant, coven:StringName) -> bool:
	var e := _entity(who)
	if e == null:
		return false
	var cc := e.get_node_or_null(^"CovensComponent") as CovensComponent
	return cc != null and cc.remove_from_coven(coven)


## Every registered entity in [param coven].
func get_members(coven:StringName) -> Array[SKEntity]:
	var out:Array[SKEntity] = []
	if SKEntityManager.instance == null:
		return out
	for ref in SKEntityManager.instance.entities:
		var e:SKEntity = SKEntityManager.instance.entities[ref]
		if e and is_instance_valid(e) and covens_of(e).has(coven):
			out.append(e)
	return out


## How coven [param coven] regards a specific entity: its opinions of each
## coven the entity belongs to (any negative opinion wins, otherwise the
## best), plus the crime penalty for that entity against this coven.
## Entities in no coven read as 0 before crimes.
func coven_opinion_of(coven:StringName, who:Variant) -> int:
	var c := get_coven(coven)
	var e := _entity(who)
	if c == null or e == null:
		return 0
	var values:Array[int] = c.get_coven_opinions(covens_of(e))
	var base := 0
	if not values.is_empty():
		var lowest:int = values.min()
		base = lowest if lowest < 0 else values.max()
	var crime := c.get_crime_modifier(StringName(e.name)) if c.track_crime else 0
	return clampi(base + crime, OPINION_MIN, OPINION_MAX)


## Disposition of [param coven] toward an entity, by the coven's thresholds.
func coven_disposition_of(coven:StringName, who:Variant) -> Coven.Disposition:
	var c := get_coven(coven)
	if c == null:
		return Coven.Disposition.NEUTRAL
	return c.get_disposition(coven_opinion_of(coven, who))


## How an entity's covens collectively regard another entity: the lowest
## opinion among the observer's covens if any is negative, otherwise the
## highest. 0 when the observer is in no known coven.
func entity_opinion_of(observer:Variant, target:Variant) -> int:
	var values:Array[int] = []
	for coven in covens_of(observer):
		if get_coven(coven) != null:
			values.append(coven_opinion_of(coven, target))
	if values.is_empty():
		return 0
	var lowest:int = values.min()
	return lowest if lowest < 0 else values.max()


## Whether the observer's covens treat the target as hostile (any coven of
## the observer, by that coven's own threshold).
func is_hostile_to(observer:Variant, target:Variant) -> bool:
	for coven in covens_of(observer):
		var c := get_coven(coven)
		if c and c.get_disposition(coven_opinion_of(coven, target)) == Coven.Disposition.HOSTILE:
			return true
	return false


func save() -> Dictionary:
	var data := {}
	for id: StringName in covens:
		data[str(id)] = covens[id].other_coven_opinions.duplicate(true)
	return {"opinions": data}


func load_data(data: Dictionary) -> void:
	var saved: Variant = data.get("opinions", {})
	if not saved is Dictionary:
		return
	for key: Variant in saved:
		var coven := get_coven(StringName(str(key)))
		if coven == null or not saved[key] is Dictionary:
			continue
		coven.other_coven_opinions.clear()
		for other: Variant in saved[key]:
			coven.other_coven_opinions[StringName(str(other))] = int(saved[key][other])


func reset_data() -> void:
	for id: StringName in covens:
		covens[id].other_coven_opinions.clear()
		if _default_opinions.has(id):
			covens[id].other_coven_opinions.assign(_default_opinions[id])


func _exit_tree() -> void:
	covens.clear()
	_default_opinions.clear()
