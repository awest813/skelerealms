# Loot Tables

Skelerealms comes with an in-house loot table system inspired by that seen in Minecraft. It's created using a tree of `SKLootTableItem`s underneath an associated `SKLootTable`. A "resolved" (rolled) loot table creates a result consisting of:

- Generated items (`items`: item scenes to spawn)
- Unique items (`entities`: existing entity ids)
- Currencies (`currencies`: name → amount)
- Quantity stacks (`stacks`: form id → count, see [Inventory](inventory.md))
- Ammunition (`ammo`: ammo type → rounds)

Each of these can be manipulated by creating a nested of various `SKLootTableItem`s. Some loot table items will affect the chances or number of child items, while others will instead contribute items to the output. These can be combined in ways to create complex results. [Consider the following](https://www.youtube.com/watch?v=uI_N2tLw-vI) loot table:

- SKLootTable
    - SKLTItem (Contains sword)
    - SKLTXOfItem (Set to between 1 and 3)
        - SKLootTable
            - SKLTCurrency (5 to 20 gold coins)
            - SKLTStack (2 to 4 bandages, 50% chance)
            - SKLTAmmo (10 to 20 arrows)

This loot table always returns a sword, then 1 to 3 different picks from the
inner table.

## Entries

| Entry | Rolls |
|---|---|
| `SKLTItem`, `SKLTItemEntry` | One item scene. |
| `SKLTItemChance` | One item scene with a `chance`. |
| `SKLTItemEntity` | A unique entity (appears once however often it is rolled). |
| `SKLTCurrency` | `amount_min`–`amount_max` of a currency, with a `chance`. |
| `SKLTStack` | `amount_min`–`amount_max` units of a stack form, with a `chance`. |
| `SKLTAmmo` | `amount_min`–`amount_max` rounds of an ammo type, with a `chance`. |
| `SKLTWeightedPool` | `picks` of its `SKLTWeightedItem` children by weight. |
| `SKLTXOfItem` | X (between `x_min` and `x_max`) entries of its child table, chosen at random without repeats until every entry has been used. Entries that roll nothing do not use up a pick. |
| `SKLTOnCondition` | Its child table, when `condition` (an `Expression`) is true. |

Conditions can call helpers: `player_level()`, `player_skill("lockpicking")`,
`has_perk("scrounger")`, `quest_status("main_03")`, `player()` and `roll()`:

```text
player_level() >= 10 and not has_perk("scrounger")
```

Tables read their children at every roll, so tables built or edited in code
work without entering the scene tree. `table.validate()` lists authoring
problems (empty tables, reversed ranges, missing sub-tables, conditions that do
not parse). Set `SKLootTable.rng` to a seeded `RandomNumberGenerator` for
deterministic rolls in tests and replays.

You can put entities you've created (Unique items) into a loot table with `SKLTItemEntity`. Do note, however, that no matter how many times a unique item is rolled, it will only appear in the result once. Non-item entities will appear in the result, but `InventoryComponent` will not add non-item entities into its inventory. Also, the unique items should still be saved and stored within Skelerealms' entities path, as configured in the project settings.

`inventory.add_loot(table.resolve())` puts a roll into an inventory: it spawns
the items, adds unique entities, and merges money, stacks and ammo. Loot tables
are built into the following components:
- `InventoryComponent`, which will roll when the entity is `generate`d
- `ChestComponent`, which will roll and fill an inventory whenever the chest restocks
- `LootDropComponent`, which rolls once when the owning entity dies (see below)

## Chests

`ChestComponent` fills its inventory from its loot table. With
`reset_time_minutes` set, it restocks that many in-game minutes after it was
last looted (anything taken out of it), but never while it is in the scene.
The looted time is saved. Quest items stored in a chest survive a restock.
`owner_id` marks generated items as owned (entity or coven id), so taking them
reads as stealing. `restocked` fires after each restock; `restock()` forces one.

## Loot on death and searching bodies

`LootDropComponent` closes the combat loop. Add it to an entity with a
`VitalsComponent`, then add an `SKLootTable` as its child (or point
`loot_table_path` at one):

```text
Corpse (SKEntity)
├── VitalsComponent
├── InventoryComponent
├── InteractiveComponent   (optional: makes the body searchable by interaction)
├── LootDropComponent
│   └── SKLootTable
└── ...
```

On death the component rolls the table once. Then `mode` decides where loot
goes:

| Mode | Behaviour |
|---|---|
| `DROP_TO_GROUND` (default) | Item scenes spawn at the corpse and carried items drop (`drop_inventory`). Rolled money, stacks and ammo go onto the body. |
| `KEEP_ON_BODY` | Everything rolled goes into the body's inventory, and carried gear stays. The corpse is a container. |

Either way, what remains on a dead body can be looted:

```gdscript
if loot.is_lootable():                    # dead and carrying something
	var contents := loot.get_loot()       # {items, stacks, ammo, currencies} for a UI
	loot.take_item(&"bandit_sword", &"Player")
	var taken := loot.take_all(&"Player")  # what moved, same shape
```

`take_all` takes what the looter can carry: with a `refuse_when_full`
inventory, items too heavy, and stack units and rounds that do not fit, stay
on the body. Quest items can be looted. The living cannot be robbed this way.

With an `InteractiveComponent`, the corpse's verb becomes `search_verb`
("SEARCH"). Interacting emits `loot_requested(looter)`, where you open the
loot UI, or takes everything when `take_all_on_interact` is set. An emptied
body stops offering the interaction.

Signals: `loot_dropped(items, currencies)` once after the roll,
`looted(looter, taken)` on each take, and `emptied` when the last thing goes.
The dropped flag is saved, so loading a save never re-rolls a corpse. Call
`drop_loot()` to force a drop and `was_dropped()` to inspect the flag.

For weapon-specific death loot and save/restore ordering, see
[Weapons](weapons.md).
