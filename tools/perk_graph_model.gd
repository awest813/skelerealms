@tool
extends RefCounted
## Resolves prerequisite links and computes a layout for the project's perks.


static func analyze(records:Array[Perk]) -> Dictionary:
	var by_id:Dictionary[StringName, Perk] = {}
	var counts:Dictionary[StringName, int] = {}
	var issues:Array[Dictionary] = []
	for perk in records:
		var id := perk.id
		for issue in Perk.definition_issues(perk):
			issue.node_id = id
			issues.append(issue)
		if not String(id).strip_edges().is_empty():
			counts[id] = counts.get(id, 0) + 1
			by_id[id] = perk
	for id in counts:
		if counts[id] > 1:
			by_id.erase(id)
			issues.append({type = "duplicate_id", node_id = id, detail = "%d perks use '%s'. Assign distinct IDs." % [counts[id], id]})
	var incoming:Dictionary[StringName, int] = {}
	var outgoing:Dictionary[StringName, Array] = {}
	var ranks:Dictionary[StringName, int] = {}
	var queue:Array[StringName] = []
	for perk in records:
		var seen := {}
		var linked := 0
		for id in perk.required_perks:
			if seen.has(id):
				issues.append({type = "repeated_prerequisite", node_id = perk.id, detail = "'%s' is listed more than once." % id})
				continue
			seen[id] = true
			if not by_id.has(id):
				var detail := "No project perk has ID '%s'." % id if not counts.has(id) else "Multiple perks have ID '%s'." % id
				issues.append({type = "unresolved_prerequisite", node_id = perk.id, detail = detail})
			elif by_id.has(perk.id):
				var dependents:Array = outgoing.get_or_add(id, [])
				dependents.append(perk.id)
				linked += 1
		if by_id.has(perk.id):
			incoming[perk.id] = linked
			ranks[perk.id] = 0
			if linked == 0:
				queue.append(perk.id)
	var cursor := 0
	var last_rank := 0
	while cursor < queue.size():
		var id := queue[cursor]
		cursor += 1
		last_rank = maxi(last_rank, ranks[id])
		for dependent:StringName in outgoing.get(id, []):
			ranks[dependent] = maxi(ranks[dependent], ranks[id] + 1)
			incoming[dependent] -= 1
			if incoming[dependent] == 0:
				queue.append(dependent)
	for id in incoming:
		if incoming[id] > 0:
			ranks[id] = last_rank + 1
			issues.append({type = "blocked_by_cycle", node_id = id, detail = "A circular prerequisite chain blocks this perk. Break an edge in the chain."})
	return {records = by_id, ranks = ranks, issues = issues}


static func would_cycle(records:Dictionary, dependent:StringName, prerequisite:StringName) -> bool:
	var pending:Array[StringName] = [prerequisite]
	var visited := {}
	while not pending.is_empty():
		var id:StringName = pending.pop_back()
		if id == dependent:
			return true
		if not visited.has(id) and records.has(id):
			visited[id] = true
			pending.append_array(records[id].required_perks)
	return false
