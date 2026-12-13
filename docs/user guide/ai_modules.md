# AI Modules

NPC AI is made of two parts: AI Modules and GOAP Actions. This article covers the AI Modules. AI Modules determine *what* the NPC wants to do, and the GOAP Actions determine *how* to do it.  

AI Modules are rough equivalents to Creation Engine's AI Packages, minus the schedules. They are nodes that are direct children (also see [tools](/docs/user%20guide/tools.md) for `NodeBundler`) of NPCs that inform the NPCs behavior. Without any modules, the NPC will do absolutely nothing.  
AI Modules are expected to function largely autonomously from the NPC. The intended design is to hook into one of the NPC's many, many signals and change behavior in response. To get a better idea of how this looks, take a look at some of the exaples that come with Skelerealms, such as [movement](../../scripts/ai/Modules/default_movement.gd) for a simple example, or [threat response](../../scripts/ai/Modules/default_threat_response.gd) for a more complex one.  

As with anything else, code documentation can be found in the in-engine documentation.

## Threat response

The default threat response module (`default_threat_response.gd`) decides how
an NPC reacts to threats and to being hit.

- **`aggression`**: whether the NPC starts fights.
  - Peaceful never attacks.
  - Bluffing warns, then backs off.
  - Aggressive attacks anyone whose opinion is at or below `attack_threshold`
    once they come inside `attack_radius`.
  - Frenzied attacks anyone.
- **`confidence`**: fight or flee when hit, by comparing levels.
- **Morale**: set `flee_health_fraction` (for example 0.25) and a hit at or
  below that share of max health makes the NPC flee. Foolhardy NPCs never
  flee.
- **Fleeing**: the NPC emits `flee` once, not on every hit. It calms down
  (`stopped_fleeing`, and the flee objective is removed) when the threat dies,
  leaves the world, or is farther than `flee_safe_distance`.
  `is_fleeing()` and `stop_fleeing()` are public.
- **Friendly fire**: Neutral retaliates at once.
  - "Friend" tolerates `friendly_fire_tolerance` hits within
    `friendly_fire_window` seconds during combat. The next hit in that window
    is treated as deliberate.
  - "Ally" never retaliates.
- **Calling for help**: when an NPC is attacked, nearby NPCs within
  `help_radius` may join the fight. They join only if their own module has
  `assistance = "Helps people"`, they like the victim above their
  `assistance_threshold` and more than the attacker, and they are not
  peaceful. `called_for_help(attacker, helpers)` reports who answered.
- **Dead NPCs** ignore hits.

`NPCComponent.combat_leash_distance` (0 = off) makes an NPC give up on
enemies that get that far away or leave the world. Combat ends when none
remain in reach. Other combat API on `NPCComponent`:

- `add_enemy(ref)` adds an enemy without switching the current target.
- `forget_enemy(ref)` drops one, switches to the next living enemy, or ends
  combat if none remain.
