class_name NPCTemplateOption
extends Resource


@export var template:PackedScene
@export_range(0, 1) var chance:float = 1


func resolve() -> bool:
	var probability := roll_probability(template, chance)
	if probability <= 0.0:
		return false
	var roll := randf()
	return probability >= 1.0 or roll < probability


static func roll_probability(scene:PackedScene, probability:float) -> float:
	return clampf(probability, 0.0, 1.0) if scene and is_finite(probability) else 0.0
