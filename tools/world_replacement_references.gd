@tool
extends RefCounted
## Finds stored links in the open cell that a prefab replacement could strand.

const LINK_TYPES := [TYPE_NIL, TYPE_OBJECT, TYPE_NODE_PATH, TYPE_ARRAY, TYPE_DICTIONARY]


static func find_blocker(root:Node, targets:Array[Node3D]) -> Dictionary:
	var replaced:Dictionary[Node, bool] = {}
	for target in targets:
		replaced[target] = true
	var remaining:Array[Node] = [root]
	while not remaining.is_empty():
		var node:Node = remaining.pop_back()
		if replaced.has(node):
			continue
		remaining.append_array(node.get_children())
		for property in node.get_property_list():
			if not property.usage & PROPERTY_USAGE_STORAGE or property.type not in LINK_TYPES:
				continue
			var affected := _find_link(node, node.get(property.name), replaced)
			if affected:
				return {node = node, property = property.name, target = affected}
	return {}


static func _find_link(node:Node, value:Variant, replaced:Dictionary[Node, bool]) -> Node:
	var pending:Array = [value]
	var containers:Array = []
	while not pending.is_empty():
		var entry:Variant = pending.pop_back()
		if typeof(entry) == TYPE_OBJECT and is_instance_valid(entry) and entry is Node:
			if _replaced_branch(entry, replaced):
				return entry
		elif entry is NodePath and not entry.is_empty():
			var referenced := node.get_node_or_null(entry)
			if referenced and (not replaced.has(referenced) or entry.get_subname_count() > 0) and _replaced_branch(referenced, replaced):
				return referenced
		elif entry is Array or entry is Dictionary:
			var seen := false
			for container in containers:
				if is_same(container, entry):
					seen = true
					break
			if seen:
				continue
			containers.append(entry)
			if entry is Array:
				pending.append_array(entry)
			else:
				pending.append_array(entry.keys())
				pending.append_array(entry.values())
	return null


static func _replaced_branch(node:Node, replaced:Dictionary[Node, bool]) -> bool:
	while node:
		if replaced.has(node):
			return true
		node = node.get_parent()
	return false
