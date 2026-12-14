extends GutTest


func test_dependencies_take_priority_over_alphabetical_order() -> void:
	var base := _manifest(&"z_base")
	var patch := _manifest(&"a_patch", [base.mod_id])
	var first := QuestDefinition.new()
	first.id = &"supply_run"
	base.quests = [first]
	patch.quests = [first.duplicate() as QuestDefinition]
	var plan := SKModLoadPlan.resolve([patch, base], [], {"Quest/supply_run": "Base game"})
	assert_eq(plan.order, [base, patch])
	assert_eq(plan.changes[0].overrides, "Base game")
	assert_eq(plan.changes[1].overrides, base.mod_id)
	assert_eq(plan.providers["Quest/supply_run"], patch.mod_id)


func test_unavailable_cyclic_and_duplicate_mods_are_blocked() -> void:
	var loops := _manifest(&"loops", [&"mutual"])
	var mutual := _manifest(&"mutual", [&"loops"])
	var missing := _manifest(&"missing", [&"unavailable"])
	var duplicate := _manifest(&"duplicate")
	var independent := _manifest(&"independent")
	var plan := SKModLoadPlan.resolve([duplicate, missing, independent, loops, mutual, _manifest(duplicate.mod_id)], [], {})
	assert_eq(plan.order, [independent])
	assert_true(plan.blocked.has(loops.mod_id))
	assert_true(plan.blocked.has(mutual.mod_id))
	assert_true(plan.blocked.has(missing.mod_id))
	assert_eq(plan.blocked[duplicate.mod_id], "Duplicate mod ID")


func _manifest(id:StringName, dependencies:Array[StringName] = []) -> ModManifest:
	var manifest := ModManifest.new()
	manifest.mod_id = id
	manifest.dependencies = dependencies
	return manifest
