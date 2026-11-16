# Loot Tables

Skelerealms comes with an in-house loot table system inspired by that seen in Minecraft. It's created using a tree of `SKLootTableItem`s underneath an associated `SKLootTable`. A "resolved" (rolled) loot table creates a result consisting of:

- Generated items
- Unique items
- Currencies 

Each of these can be manipulated by creating a nested of various `SKLootTableItem`s. Some loot table items will affect the chances or number of child items, while others will instead contribute items to the output. These can be combined in ways to create complex results. [Consider the following](https://www.youtube.com/watch?v=uI_N2tLw-vI) loot table:

- SKLootTable
    - SKLTItem (Contains sword)
    - SKLTXOfItem (Set to between 1 and 3)
        - SKLTCurrency (Set to between 5 and 20 gold coins)

This loot table will always return a sword, and then will generate 5 to 20 coins 1 to 3 times. Not the most practical example, but hopefully you get the idea.  

You can put entities you've created (Unique items) into a loot table with `SKLTItemEntity`. Do note, however, that no matter how many times a unique item is rolled, it will only appear in the result once. Non-item entities will appear in the result, but `InventoryComponent` will not add non-item entities into its inventory. Also, the unique items should still be saved and stored within Skelerealms' entities path, as configured in the project settings.  

Loot tables are built into the following components:
- `InventoryComponent`, which will roll when the entity is `generate`d 
- `ChestComponent`, which will roll and fill an inventory whenever the chest refreshes
- `LootDropComponent`, which rolls once when the owning entity dies (see below)

## Dropping loot on death

`LootDropComponent` closes the combat loop. Add it to an entity with a
`VitalsComponent`, then add an `SKLootTable` as its child (or point
`loot_table_path` at one):

```text
Corpse (SKEntity)
├── VitalsComponent
├── InventoryComponent
├── LootDropComponent
│   └── SKLootTable
└── ...
```

On death the component:

1. Rolls the loot table once.
2. Spawns resolved item scenes at the corpse through `SKEntityManager`.
3. Drops the entity's carried inventory items when `drop_inventory` is true.
4. Emits `loot_dropped(items: Array[SKEntity], currencies: Dictionary)`.

Currency results are reported through that signal so the game can create its own
pickups; carried `InventoryComponent.currencies` stay on the entity. The dropped
flag is saved, so loading a save does not re-roll a corpse. Call `drop_loot()`
directly if you need to force a drop, and `was_dropped()` to inspect the flag.

For weapon-specific death loot and save/restore ordering, see
[Weapons](weapons.md).
