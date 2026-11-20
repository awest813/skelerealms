class_name WeaponDataComponent
extends ItemDataComponent
## Item data component that marks an item as a weapon and carries its
## [WeaponDefinition]. Attach under an item's [ItemComponent] alongside
## [EquippableDataComponent] so the item can be equipped and fired.
##
## Genre-agnostic: the definition's data (ammo, fire mode, handling) determines
## whether the item behaves as a rifle, bow, blade or energy weapon.


## The weapon definition this item uses when equipped.
@export var weapon_definition: WeaponDefinition

## Per-item magazine/chamber/condition, separate from the owner's reserve ammo.
## ItemComponent persists this state. Empty means a newly authored item.
var runtime_state:Dictionary = {}


func get_type() -> String:
	return "WeaponDataComponent"
