# Covens (factions)

Covens are Skelerealms' faction system. The odd name comes from the game
Skelerealms was first built for. A coven is a `Coven` resource; entities join
it through a `CovensComponent`. Covens are loaded at game start from the
covens folder in the plugin settings (`skelerealms/covens_path`, default
`res://covens`).

Covens drive:

- How NPCs judge other entities (`NPCComponent.determine_opinion_of`), and
  therefore threat response, guard confrontations and persuasion.
- Crime tracking: crimes against a member are crimes against their covens.
- Ownership: who may take an item without stealing.
- Dialogue gates and effects: reputation, membership and rank.

## Defining a coven

| Property | Meaning |
|---|---|
| `coven_id` | Unique id, also the translation key for the name. |
| `other_coven_opinions` | Opinion of other covens, -100..100. |
| `member_opinion` | How the coven regards its own members (default 0, neutral). Set it to `friendly_at` or above if members should trust each other. |
| `ranks` | Rank ladder, rank number → translation key (e.g. `1: "Apprentice", 5: "Adept"`). |
| `hostile_below`, `friendly_at`, `allied_at` | Disposition thresholds (defaults -25, 25, 60). |
| `track_crime`, `ignore_crimes_against_*` | Crime behaviour. |

The **Coven matrix** editor panel edits all opinions in one grid. Diagonal
cells edit `member_opinion`, and a "(rep)" column edits each coven's starting
reputation with the player.

## The player and reputation

The player is always a member of the player coven
(`skelerealms/player_coven`, default `Player`), even without a
`CovensComponent`. A coven's opinion of that coven is the player's
**reputation** with it:

```gdscript
CovenSystem.change_reputation(&"guards", -20)   # clamped to -100..100
CovenSystem.get_reputation(&"guards")            # -20
CovenSystem.get_reputation_disposition(&"guards") # Coven.Disposition.NEUTRAL
```

## Opinions and dispositions

```gdscript
CovenSystem.set_opinion(&"guards", &"bandits", -80)
CovenSystem.change_mutual_opinion(&"guards", &"merchants", 10)
CovenSystem.get_disposition(&"guards", &"bandits")  # HOSTILE
CovenSystem.are_hostile(&"bandits", &"guards")      # either side hostile
```

`opinion_changed(of, what, old, new)` fires on every change, and
`disposition_changed(of, what, old, new)` fires only when a threshold is
crossed. Use the second one for "the guild now considers you an ally" messages.

### Judging an entity

`CovenSystem.coven_opinion_of(coven, entity)` combines the coven's opinions of
every coven the entity is in: any negative opinion wins, otherwise the best one
counts. It then adds the crime penalty (`-10 ×` the worst unpunished crime
severity against this coven). `entity_opinion_of(observer, target)` and
`is_hostile_to(observer, target)` apply the same rule across all of the
observer's covens.

`NPCComponent.determine_opinion_of` uses each of the NPC's covens'
`coven_opinion_of` plus its personal `npc_opinions`, combined by
`opinion_mode` (minimum, maximum or average). Zero entries are skipped, so
"no opinion" never masks a real one.

## Membership and ranks

```gdscript
CovenSystem.join(player, &"mages")          # lowest rank; adds a CovensComponent if needed
var cc := player.get_component("CovensComponent") as CovensComponent
cc.promote(&"mages")                        # next rank on the ladder
cc.demote(&"mages")
CovenSystem.get_rank(player, &"mages")
CovenSystem.leave(player, &"mages")
CovenSystem.get_members(&"mages")
```

Members are also put in a scene group named after the coven. `CovensComponent`
emits `joined_coven`, `left_coven` and `rank_changed`, and every change is
mirrored on `CovenSystem.membership_changed(ref_id, coven, old_rank, new_rank)`;
leaving reports rank 0. Membership is saved per entity. A `CovensComponent`
added at runtime is recreated when the save loads.

## Ownership

`ItemComponent.item_owner` may name an entity or a coven:

- **Faction-owned** (`item_owner = &"mages"`): members, and anyone the coven
  regards as friendly or better, may take it. Stealing it is a crime against
  that coven.
- **Entity-owned**: taking it is not theft when one of the owner's covens
  regards the taker as friendly or better.

## Bounties

`CrimeMaster` records each reported crime once per coven, even when several
witnesses report it in different frames. Bounties come from
`SKConfig.bounty_amounts` (or `CrimeMaster.bounty_amount`). A severity missing
from the table uses the nearest lower listed severity, so custom crime types
always carry a bounty.

```gdscript
CrimeMaster.bounty_for_coven(&"player", &"guards")  # one coven
CrimeMaster.total_bounty(&"player")                 # every coven
CrimeMaster.covens_wanting(&"player")               # covens holding a bounty
CrimeMaster.pay_bounty(&"player", &"guards", inv)   # pays in the default currency
CrimeMaster.punish_crimes_of(&"player", &"guards")  # jail time: clears one perp only
```

`pay_bounty` charges the full amount or nothing. `punish_crimes(coven)` still
clears every perpetrator's crimes against a coven.

## Dialogue

The `faction_min`, `faction_member` and `faction_rank_min` conditions and the
`faction_delta`, `faction_join`, `faction_leave`, `faction_promote` and
`faction_demote` effects are described in [dialogue.md](dialogue.md). Validation
reports `missing_faction` when one of them has no `faction_id`.

## Saves

`CovenSystem` saves every coven's opinions, and `reset_data()` restores the
authored values. Mods adjust opinions at load time with `CovenOpinionOverride`
in their manifest.
