# Inventory

An entity carries things with an `InventoryComponent`. It holds four kinds of
contents:

| Kind | Storage | Use for |
|---|---|---|
| Items | `inventory` (ref ids of item entities) | Anything with its own state: weapons, armour, keys, unique loot. |
| Stacks | `stacks` (form id → count) | Interchangeable units: crafting materials, consumables, junk. |
| Ammo | `ammo` (ammo type → rounds) | Weapon reserve rounds (see [Weapons](weapons.md)). |
| Money | `currencies` (currency → amount) | Gold, caps, credits. |

Every item is an entity with an `ItemComponent` (`worth`, `weight`,
`category`, `quest_item`, `item_owner`). Stacks avoid creating one entity per
herb or nail.

## Items

```gdscript
inventory.add_to_inventory(&"iron_sword_01")      # false if unknown, already held, or too heavy
inventory.remove_from_inventory(&"iron_sword_01")  # false if not held; unequips it
inventory.transfer_item_to(chest_inventory, &"iron_sword_01")  # atomic, rolls back
item.move_to_inventory(&"Player")                  # true when it arrived; a refused pickup stays on the ground
item.drop()                                        # in front of the holder
```

Queries for UI:

```gdscript
inventory.get_items_sorted("worth", true)   # "name", "worth", "weight", "category"
inventory.get_items_in_category(&"aid")
inventory.get_items_of_form("iron_ingot")
inventory.count_item_by_data("iron_ingot")  # item entities + stacked units
```

## Stacks

```gdscript
inventory.add_stack(&"iron_ingot", 5)       # returns how many were accepted
inventory.remove_stack(&"iron_ingot", 2)    # returns how many were removed
inventory.count_stack(&"iron_ingot")
inventory.transfer_stack_to(other, &"iron_ingot", 3)  # all or nothing
```

`stack_changed(form_id, total)` fires on every change. Crafting counts stacked
units and spends them before item entities.

## Weight and encumbrance

| Export | Default | Description |
|---|---|---|
| `max_weight` | 0 | Carry capacity (0 = unlimited). The `carry_weight` perk stat raises it. |
| `refuse_when_full` | off | Refuse what would exceed capacity instead of becoming overencumbered. |
| `ammo_weight` | {} | Weight per round, by ammo type. |
| `stack_weight` | {} | Weight per unit, by stack form id. |

```gdscript
inventory.get_total_weight()     # items + ammo + stacks
inventory.get_max_weight()       # after perks
inventory.is_overencumbered()
inventory.can_carry_weight(4.5)
inventory.encumbrance_changed.connect(func(over): hud.show_overloaded(over))
```

By default an inventory accepts anything and reports encumbrance; in this
case, `FPSPlayerPuppet` moves at `encumbered_speed_multiplier` (0.5) and
cannot sprint or jump. With `refuse_when_full`, `add_to_inventory` refuses
heavy items, `add_stack` and `add_ammo` accept only what fits, and a world
pickup that does not fit stays where it lies.

## Quest items

Items with `quest_item` set are protected:

- `transfer_item_to` refuses them unless called with `force = true`.
- `ItemComponent.drop()` leaves them in the inventory unless `drop(true)`.
- Barter will not sell them.
- Crafting never spends them.
- A respawning chest keeps them when it restocks.

Death loot (`LootDropComponent`) does drop them, so the player can recover a
quest item from a fallen carrier.

## Equipment

`EquipmentComponent` maps slots to item refs. Items need an
`EquippableDataComponent` listing their `valid_slots`, and must be in the
actor's inventory.

```gdscript
equipment.equip(&"iron_sword_01", &"main_hand")
equipment.is_equipped(&"iron_sword_01")
equipment.get_slot_of(&"iron_sword_01")    # &"main_hand"
equipment.get_item_in_slot(&"main_hand")
equipment.get_equipped_items()             # {slot: item}
```

Removing an item from the inventory unequips it. Crafting spends unequipped
copies of an ingredient before equipped ones.

## Loot and money

An `SKLootTable` child is rolled by `on_generate()`. Rolled money is added to
the existing balance with `merge_currencies()`, which accepts untyped or
JSON-loaded dictionaries. `add_money`, `remove_money` and `transfer_money_to`
reject negative amounts and overdrafts.

## Saving

`save()` stores items, currencies, ammo and stacks. `load_data` accepts JSON
floats for every count and skips invalid entries. Item weights are cached
per ref and re-read lazily after a load.

## Crafting

An `SKCraftingStation` node holds `SKRecipe` resources:

| Recipe field | Description |
|---|---|
| `ingredients` | Form id → count. Stacked units are spent first, then unequipped items, then equipped ones; never quest items. |
| `output_item`, `output_count` | What is made. Item outputs need an entity template. |
| `output_as_stack` | Make the output as a quantity stack (arrows, potions); no template needed. |
| `required_tools` | Forms that must be held (item or stack) but are not used up. |
| `required_skill`, `required_skill_level` | Checked against the effective skill (perk bonuses count). |
| `required_perk` | A perk the crafter must hold. |
| `money_cost`, `currency` | Paid per craft. |
| `skill_xp`, `xp_skill` | Skill XP per craft (`xp_skill` defaults to `required_skill`). |

```gdscript
station.check_recipe(recipe, player)     # &"" or a reason for the UI
station.max_craftable(&"potion", player) # how many can be made now
station.craft(&"potion", player)         # transactional: failures roll back
station.craft_many(&"potion", player, 5) # stops at the first failure
station.get_available_recipes(player)
```

`craft_failed(recipe, reason, crafter)` reasons: `no_inventory`,
`invalid_output`, `skill_too_low`, `missing_perk`, `missing_tools`,
`missing_ingredients`, `insufficient_funds`, `no_entity_manager`,
`unknown_output`, `inventory_full`, `output_failed`. A failed craft never loses
materials or money.
