# The run — levels, markets, bosses, keys

A run is thirty stages: **Forest 1–10, Cave 11–20, Black Sanctuary 21–30**.
Kit up at the town Armory and take the Start Run Portal to the Forest. Claiming
all rewards after the Sanctuary boss wins the run.

> **Design record:** the Crab Champions-shaped loop — gate contracts, typed
> chests, trials, and the decisions behind them — is in
> [run-loop-design.md](run-loop-design.md). The gate contracts, typed chests,
> trials and the market below are playable. The wider feature research is in
> [crab-feature-backlog.md](crab-feature-backlog.md).
>
> **Pacing:** every counted level is a fight or a boss. Claiming a match's
> rewards reveals the next-level portals beside a small shop portal; the market
> is its own uncounted floor and holds the identical next-level portals rolled
> before the party chose to shop.

## The counters

| Counter | Meaning |
| --- | --- |
| `level` | the global stage, 1..30 |
| `wave` | the level inside its depth block, 1..10 |
| `stage_index` | the depth block, 0-based (`(level - 1) / 10`) |
| `shop_level` | true on the market floor — the trading floor with protected stalls, gear stall and training. Perimeter Blood Spawn need not be cleared. False on fights. |
| `market_level` | true on the uncounted market floor, which does not change `level` |
| `boss_level` | `level % 10 == 0` - the faction's boss and its escort |
| `level_cleared` | the objective is complete (wave swept or faction boss defeated) and the rewards stand on the ground |
| `active_contract` | the gate the party took: its trial, biome/faction and promised chest |
| `run_biome_id` | Forest (`wilderness`) for 1–10, Cave (`caves`) for 11–20, Black Sanctuary (`sanctuary`) for 21–30; a Blood Pit does not change it |
| `biome_id` | the current encounter ground, including a possible `arena` combat detour |

Each biome has fights at **waves 1–9** and a **boss at wave 10**: all thirty
counted levels are combat or boss stages. Claiming every floor reward reveals
the next routes. An ordinary combat stage offers three current-biome contracts;
a seeded **50% chance** replaces exactly one destination with the Blood Pit.
Bosses and biome transitions have one guaranteed current-biome gate. Claim every
reward on floor 10 to enter the Cave and on floor 20 to enter **Black
Sanctuary**. Neither transition can divert you to the Pit. Every floor rebuilds
the ground. Forest and Cave rotate through five layouts each. Black Sanctuary
has a fixed pentagram layout, with its own encounters, trials and final boss.

At the end of every cleared match, once every reward is settled, the board
stands the next-level portals beside a **small shop portal**. Taking the next
level's portal skips shopping and starts the next match. Taking the small
portal enters the **market**: a distinct floor that does not advance `level`.
The market keeps the **identical portals**
that were randomly selected for the next level before the party chose to shop —
same destinations, trials, promises and order — so shopping cannot reroll or
price the route forward. Its exits are those portals. The market carries the
main stall, the gear stall, training and 1–4 healing fountains, with a
protected hatch perimeter, and keeps no reward chest.

Each gate is a **contract**, not just a door: the biome, a trial, and the next
chest's surface and tier. The three trials:

| Trial | Enemy change | Chest promise |
| --- | --- | --- |
| `open` | none | the gate's own roll: one surface, one tier, one pick |
| `elite` | one extra elite; budget ×0.9 | the same promise, raised one rung (never below epic) |
| `double` | one of 20 challenges, shown before travel | the same promise, **2X** (two boxes a player) |

### Double gates

Read the large reward glyph in the swirl and the smaller destination seal below
it. The sign names the challenge, which stays on your HUD for that floor. Every
party member fights the same roll. Only **Swarm** adds the old wave surcharge.

Each destination draws from these **16 shared challenges** and **four local elites**:

| Challenge | What changes |
| --- | --- |
| Swarm | 50% more wave budget, +6 live cap |
| Enemy life / damage / speed | Three separate rolls: +50% health, hit damage or movement speed |
| Explosive rain | Every 3.5 seconds a falling explosive aims at each standing player. Leave the ring before the 1.6-second fuse ends. |
| Foes return once | Each faction enemy returns once through the spawn queue. Nests and summoned young do not repeat. |
| Explode on death | Faction kills leave a 1.2-second blast warning. Leave the marked ground. |
| Two extra elites | Two more ranked enemies on top of the normal wave |
| Blood Spawn +50% | Half again as many nest arrivals, up to four more at once |
| Volatile brood | Every ordinary adult Blood Spawn carries a fuse |
| Swift brood | Fast Blood Spawn with another 25% movement speed |
| Enemy regeneration | Living enemies recover 3% of maximum life per second |
| Elite life +100% | Double health for elites only |
| Glass cannons | Double enemy damage, 30% less life |
| Juggernauts | Double enemy life, 25% less movement speed |
| Frenzy | 30% more damage and movement speed |

A local elite roll **adds** the named foe without shrinking the normal roster:
Forest offers a runt, warden, archer or grimoire; Cave
offers a bat, hell beast, gargoyle or succubus. The Sanctuary adds a Brimstone
Ram or Ashen Gargoyle, including armoured and swift variants. The Pit adds an iron, swift or
vicious clone (+50% life, speed or damage respectively), or a veteran with the
next depth's kit. The Pit still sends one duelist at a time.

### The chest surfaces

A chest is a **surface** (the category) and a **tier** (the rarity), and both are
rolled per gate, so a party reads three different rewards at three prices before
it picks a door. `mod_catalog.gd` owns the table; a row belongs to every category
it improves. A drawback does not qualify a card for another chest category.

| Surface | Reads | Pays |
| --- | --- | --- |
| `weapons` | rows tagged with a weapon family (bow, staff, sword, two_hand, dagger, shield, melee, ranged) | cards |
| `damage` | direct damage, elemental oils, damage over time, counter and conditional bonuses, splashes and bursts | cards |
| `health` | max HP, heals, lifesteal, regen, damage taken, dodge, block | cards |
| `stamina` | Deep Reserves (+10% base maximum), Stamina on Kill and Victor's Breath (+20 per kill each), Efficient Attacks and Efficient Abilities (5% less cost), Efficient Skill (−8 stamina for F and G) | cards |
| `speed` | movement speed, air jumps, roll speed and distance, slide speed, duration and damage, spell casting speed and skill cooldown | cards |
| `luck` | luck, drops, chests, shop and gold | cards |
| `critical` | crit chance, crit multiplier, mega crit, crit bursts | cards |
| `ability` | no rows | **a skill**, three offered and one kept for the run |
| `attack` | basic attacks: the shot and hand families, shot shape, swings, on-hit procs and the marks they leave | cards |
| `key` | boss only; never a gate choice | 3 armory keys per player on the first open |
| `gear` | no rows | 1 / 2 / 3 armour pieces by tier, off a set floor the tier raises |

Gate frames identify the destination; the glow identifies the promised reward,
not its rarity. The same hue follows the promise onto its chest: weapons
steel-blue, damage red, health green, stamina teal, speed blue, luck lime,
critical pink, ability violet, attack orange, key gold, gear ice-blue, hoard
salmon and mixed cache lavender. Labels retain both category and rarity.

The tier is rolled on the biome's ladder with the party's best `luck`; the elite
trial raises it and the double trial pays two boxes. A promise is only offered
when the surface
can lay out a whole hand at that tier (`Mods.SURFACE_MIN_ROWS`, 3), so a chest
never promises three cards it cannot pay. Greed is never a promise: it arrives at
a boss's hoard and the stall.

A card surface offers up to three rows per body—one more per `Big Chests` stack
and one fewer per `Hoarder`—filtered by the promised category and tier, the
current weapon, and upgrade caps. A depleted shelf stays short or empty; it
never substitutes unrelated rewards. Selection rechecks the displayed reward's
identity and eligibility before awarding it.

**Ability chests** offer two level-ups and one new technique when possible. Your free starter counts as a known ability. If one category runs short, the chest fills the remaining slots from the other. Offers must fit your gear, never repeat a technique in the same hand and stop at rank 10. Ranks reset between runs.

When everyone can still gain an ability, each biome opens with an Ability chest, and in the fourth and seventh fights of each biome one of the three gates offers another (floors 4, 7, 14, 17, 24 and 27). Other gates can also roll Ability. The separate common Damage chest on floors 1, 11 and 21 offers **Level Up Skill** for both F and G unless they are already at level 11.

Speed Demon adds 5% movement speed per rank. Long Roll adds 0.5 m of travel
per rank without changing the roll's duration. Low Slide adds 7% slide duration
per rank. Featherstep is a **Health** reward: it gives a passive chance to dodge
incoming hits, starting at 12%, without requiring a movement input.

The wave budget is `13 × 1.26^island × 1.13^(wave-1)`. Reserve ten points for
the Forest boss on level 10, then scale the remaining population: **50% on levels
1–4**, **25% on levels 5–10**, and **100% from level 11**. Each additional
player adds 50% of the solo budget for that floor. The contract's trial
multiplies it again (`elite` ×0.9, `swarm` ×1.5). Enemy costs vary, so the
number of enemies can differ between waves with the same budget.

A live gate prepares only the chosen island, in a private physics/render world,
while the previous ground stays usable. The loading line reports progress. The
host changes the party's ground only after the new geometry and opening roster
are ready. A guest finishes its own preparation; it does not hold up the host or
apply a new-floor position against old colliders. Every stage, including a
same-biome gate, has fresh ground and its own loading identity.

How enemies arrive depends on the destination:

- **Forest and Black Sanctuary** field the rolled faction roster at entry.
- **Hollow fights** open with at most one bat or adult spider and up to two
  ground enemies solo, plus one more ground foe per extra player. The boss
  always joins the opening group on floor 20. While combat continues, the first
  reinforcement arrives after five seconds, then one every 2.5 seconds solo.
  Larger parties receive their larger reserves faster. No kills are required
  for the next arrival. Clearing the field brings the next enemy in immediately.
- **The pit still queues.** A clone is a duellist and a ring of them walked in
  together is a wall, so the arena keeps the drip: the first body after **five
  seconds**, then **4.5, four, 3.5, three, 2.5, two, 1.6, 1.1 and 0.5**, with
  every later body at the half-second tail. The live cap holds **ten** at the
  opening depth block (`+2` per block and per extra connected player, `+6` on a
  swarm contract) and a field with nothing on it pulls the next body in at once,
  so a clean fight sets its own pace. The frame budget (`BUDGET_SLOW_MS`,
  `BUDGET_FAST_MS`, `BUDGET_FLOOR`) is this queue's guard and nothing else: it
  thins a queued wave when the frame slips, and a level that already stands its
  whole crowd never asks it for leave.

A level is clear when nothing is owed and nothing is standing - `_queue` empty
and `_live_mobs()` zero - on either kind of map.

## The three biomes and Blood Pit

| Gate | Biome | Faction | Pool base | Blow base | Speed base | What it fights |
| --- | --- | --- | --- | --- | --- | --- |
| Watchers | `wilderness` | watchers | ×1.00 | ×1.00 | ×1.00 | runts, wardens, bowmen, cursed grimoires from level 2, and a dedicated caster from level 5 |
| Demons | `caves` | demons | ×1.45 | ×1.35 | ×1.05 | spawns, goats, succubi, beasts, gargoyles and screech bats |
| Black Sanctuary | `sanctuary` | Caldera Brood | ×1.45 | ×1.35 | ×1.05 | Brimstone Rams, Ashen Gargoyles and Magma Salamanders |
| Blood clones | `arena` | clones | ×0.85 | ×0.45 | ×1.00 | rangers with a rolled loadout - their damage is their kit, not a multiplier |

From **level two**, every Hollow **archer** in a wave draws one of the **ranged
fire rites** - Fireball, Ember Rain, or the Ember Staff's **Fire Ray** - in
addition to its bow. Hellfire Breath is left to the caster: its 7 m cone never
reaches the 8-16 m ring the archer holds. The rite runs on its own 11 s clock,
behind the same windup the player can answer; its damage is booked to the wood's
own family (91), and its beam takes every party body in the line. Below level
two an archer carries only the bow. The pick is rolled on the host and carried
in the wave spec, like the caster's, so every peer dresses the same archer.

The watchers' pool also gains a dedicated **caster** from level five: one body,
one rolled fire rite, carried for the whole meet. It costs 4.5 budget (a bowman and
then some) and opens only once the run reaches level five; waves one through
four never roll it. The rite is rolled on the host and travels in the wave spec,
so a co-op guest builds the same caster with the same spell. The beam is the
same `fire_ray.gd` node the player's spell spawns: a fixed 14 m line, 5 damage
every 0.2 s for 1.2 s (30 to every party body still standing in it), booked to
the camp's own damage family (90).

A pale border marks the threatened ground during windup. For the beam, the
floor line projects the aim from the windup socket up to cover; the released
beam still solves from the posed hand. Ember Rain changes from a moving warning
stroke to a bed of glowing cracks while the patch can still burn.

`FACTION_TUNING` is the base; the depth curve is one multiplier on top of it, so
the same gate gets harder as the party goes deeper and no gate is secretly a
harder island at the same level. Demons are the heavy faction - a beast carries
`130 × 1.45` before depth - and their crowd is mostly spawns (`cost 1.0`,
`weight 5` of 15) so there is chaff to crush between the brutes.

That base is **what a faction is worth at depth**, and the party's first island
is not at depth. `faction_scale` eases every dial that makes a gate harsher than
the watchers' in over the opening island (`faction_opening_ramp`, read off
`level`), and `FACTION_OPENING` is the floor each one opens on: the caves' pool opens at
`×0.90` and their blow at `×0.65`, against `×1.45 / ×1.35 / ×1.05` from level ten
on. Cadence is never eased - a softer opening is a shorter fight, not a slower
one - and a pit's `×0.45` blow is a body's own softness rather than a faction's
edge, so it is not ramped at all. Level one's caves therefore stand on the wood's
total pool (508 against 513 at level one, from 818) and inside a quarter of its
landed blows (41 a second against 33, from 87), with their crowd still the bigger
of the two - 14 bodies to the wood's 11 - and by level ten they are the heavy gate
the table promises (1.65x the pool, 2x the blows).

The clones are a ranger's own body, so they are priced and armed like one: a
clone costs **14** budget (a warden costs 3), so the base 13 buys one of them,
its pool is 85% of a ranger's and its blows 45% of one. `ranger_clone`
issues its kit by **depth block** - one rung
per ten levels (`DEPTH_KIT`, indexed by `depth - 1`) - and **a rung is every
earlier rung plus its own additions**: a kit is never retired, so the deeper the
pit the wider the array a wave rolls from, and four bodies in block 5 can still be
a dagger, a short bow, a great sword and a fire staff:

| Depth block | Levels | Adds to the armoury | Armour |
| --- | --- | --- | --- |
| 1 | 1–10 | short bow, short sword, dagger | leather, cloth |
| 2 | 11–20 | recurve bow, arming sword, bone staff | + mail |
| 3 | 21–30 | great sword | + plate |
| 4 | 31–40 | long bow | — |
| 5+ | 41+ | fire staff | — |

Rolled 300 bodies per block: block 5 fields all nine weapons in roughly even
share (`bow_long` 9%, `sword_great` 10%, `staff_fire` 11%, the rest 10–13%) and
leather/mail/plate/cloth all in the mix, so the pit stays an array of duellists
rather than a wall of great swords. A boss clone stands **one** block ahead of the
wave, not two: its pool is already `× 3.1`, and its kit should read as the next
block's rather than as a body from twenty levels deeper than the party. A clone's
pool carries no depth term of its own either: the run's `life` is the depth, and
counting it twice made a level-two clone worth two wardens. Measured against a
body that stands still and never dodges, the wood's sixteen down it in about
twelve seconds and the caves' twelve in about six. The pit is the duel of the
three gates, and **level one is always the wood**, so the first pit a gate can
hand a party is level two: two bodies where it stood four on an open gate, two
where three on an elite one, three where six on a swarm. The same halving holds
deeper - the island-0 boss closes its block with five clones behind it where it
stood ten - and each of those bodies carries a real kit, a dodge and a guard.

A clone's body is the run's - depth picks its kit, the gate picks its pool - and
its brain is the player's. `CloneAi` (`scripts/clone_ai.gd`) holds **six tiers**,
and every clone the pit spawns is born on `CloneAi.current_tier` (`set_tier`,
`cycle_tier`, `labels`); a body built in a lab may name its own with `ai_tier`
before `configure`, or retune itself live with `set_ai_tier`. A tier touches the
brain and the blow, never the pool, the kit or the rig.

| # | Tier | Swing | Blow | Guard | Reaction | Sidestep | Pace | Turn | Sight | Lead | Cast |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | Very Easy | 1.90 s | ×0.55 | 4% | 0.45 s | 3.2 s / 20% | ×0.82 | ×0.55 | ×0.70 | 0.20 | — |
| 2 | Easy | 1.55 s | ×0.72 | 8% | 0.30 s | 2.6 s / 45% | ×0.90 | ×0.70 | ×0.85 | 0.32 | — |
| 3 | Medium | 1.28 s | ×0.86 | 14% | 0.18 s | 2.0 s / 72% | ×0.95 | ×0.85 | ×0.92 | 0.44 | 11 s |
| 4 | **Hard** | 1.05 s | ×1.00 | 20% | 0.10 s | 1.6 s / 100% | ×1.00 | ×1.00 | ×1.00 | 0.55 | 8 s |
| 5 | Very Hard | 0.86 s | ×1.12 | 30% | 0.05 s | 1.25 s / 100% | ×1.06 | ×1.15 | ×1.10 | 0.68 | 6 s |
| 6 | Fuck you | 0.68 s | ×1.30 | 45% | 0.00 s | 0.9 s / 100% | ×1.12 | ×1.30 | ×1.25 | 0.85 | 4.5 s |

- **Swing** is the wait *between* committed blows. The telegraph and the strike
  are the rig's clip and stay as authored: a slow clone is a readable duellist,
  not a different animation. `Hard` sits at **1.05 s** where the pit shipped a
  flat **0.85 s** - a quarter longer between blows, because four bodies on that
  clock were the hardest melee in the game and the owner asked for a duellist's
  fight rather than a blender's.
- **Blow** multiplies what a landed hit takes off, on top of the gate's own
  `damage_scale` (×0.45 for clones). The kit is still the damage.
- **Guard** is the share of telegraphed wind-ups answered with the guard, rolled
  once per wind-up and never again while that swing is in the air, so a fast
  weapon buys no extra rolls. A pit that turned every wind-up into a block was a
  wall of blades a melee ranger could not get a sword through.
- **Reaction** is how much of an attacker's wind-up has to pass before the clone
  may answer it at all - guard or step. A body slower to notice never answers a
  short wind-up, which is what a heavy hand does to a slow opponent.
- **Sidestep** is the gap between steps and the share of answered threats spent on
  the feet rather than on the guard, one roll per telegraph.
- **Pace** scales every speed it keeps (closing run, circling walk, shot lane,
  patrol); **turn** scales how fast it comes about, which is how a shallow clone
  gets walked around; **sight** scales `aggro_range` and never the scene's leash;
  **lead** is the share of a moving target's travel its bow leads.
- **Cast** is a tier of its own: `Very Easy` and `Easy` perform no skill at all,
  and every body from `Medium` up rolls **one item skill** for itself when its kit
  is issued (11 s at `Medium`, 8 s at `Hard`, 6 s at `Very Hard`, 4.5 s at
  `Fuck you` between performances). The roll is seeded off the clone's own serial
  and depth like its kit, so a replica and a reload name the same beat, and it is
  filtered to what the body can actually perform: the kinds a mob can aim and land
  (`melee_arc`, `melee_ring`, `melee_wave`, `barrage`, `volley`,
  `piercing_shot`, `projectile`) on a hand that fits the skill (`fits_rig`), never
  a ward, a backstab or a travelling lunge. `AbilityRunner` owns the beat - its
  stamina cost, its pose and its cue clock - and the clone owns what a
  beat does: a blade beat is announced through `attacked` on the same road as its
  sword, so the ranger's guard, armour and blood stay the world's business, while
  an arrow is a real shaft and a spell a real orb, both authoritative. A ground
  beat's reach is the wider of the definition's radius and the clone's own blade.

Each additional player adds 50% of solo monster health and 25% of solo monster
damage. Two players face enemies with 1.5× health and 1.25× damage; three face
2× health and 1.5× damage. The health scale uses the depth curve: both watcher classes take
it as `pool_scale` (applied in `_ready`, after the runt rule, so a runt is always
a third of the pool it stands beside), a devil's `apply_difficulty` and a clone's
`apply_difficulty` answer it the same way; guests read the scaled pool from the
`mob` event and the entity stream.

The dial opens 30% under its own line (`OPENING_HEALTH_SCALE`) and is back on it
by level 10, because level one is the first wave a new player swings at: level
one spawns at `0.70 × 1.055 = 0.739`, level 5 at `0.833 × 1.275 = 1.06`, and from
the second depth block on the curve is the bare formula above. The crowd's speed
and swing cadence are not eased - the opening is a shorter fight, not a slower
one.

## One currency, and it is gold

| Purse | What it is |
| --- | --- |
| `Warband.gold()` | the party's shared gold, spent at town vendors, the altar and island stalls. Each new run starts with 50 gold. |
| `Roguelite.keys` | personal, permanent boss rewards; banked as before, but not required for Armory access in the development build |

A hostile pays **gold and nothing else**. It drops no steel, wears no loot and is
not searchable: `run_director._on_enemy_defeated` books the kill, pays the
profile's reward through `world._pay_kill` (the same funnel the campaign uses, so
the band's counter is the one number) and leaves the body on the ground empty.
Ordinary enemies pay half their bounty, rounded up. Bosses pay 2.5×. Blood Spawn
and spiderlings pay one coin on a credited kill, nothing for a self-burst.
Full reward chests start at 24/32/40/48/56 by grade and hoards at 60. They gain
as much gold per floor as a common item's sale price does. Mini chests pay 8.
Add 6 in the Cave. Kill, clear and chest payouts all benefit from gold bonuses.
Armory keys are paid separately, when a boss's Key chest is opened.

The market offers five goods. It initially reserves two places
for Collector's Bounty and Special Delivery unless capped. Every Special Delivery
rank adds another half-price offer immediately, favoring legal copies of held
items. Removing and re-equipping the perk does not reroll them. Ring of Value
reduces non-Greed prices by 4% per rank, including training and deliveries.

A **DPS dummy** stands to the right of the main counter at each market, inside the
protected area. Its meter shows the party's combined damage per second over the
last two seconds. Practice hits don't grant gold or loot.

At the market, press **R** at the blue **Gear Stall** to the left of the
main counter. It shares stock, sales and re-roll prices with **Gear Shop** at
the main counter. Each shelf
rolls makeshift or leather armor for all five slots. Common pieces have two
stats. One or two pieces are Uncommon with a third stat. Buying equips the
displayed piece and drops any replaced owned gear at your feet.

**Selling:** right-click an owned item or rank in inventory to drop it, close
inventory and hold **X** for 0.8 seconds near the piece. Aim at one drop to
select it over its neighbours. Release early to cancel. Selling removes only
that copy, never the whole pile. The displayed quote goes into the shared purse
with no earnings multipliers. All items of the same rarity on the current floor
pay 25% of the undiscounted shop price. Ordinary ungraded items and lessons are
Common. A chest reward keeps its displayed grade; the newest earned ability
rank drops first. A free starter, issued gear or a bound compact cannot be dropped.

**Re-roll** refreshes only the current shelf, including sold spaces. It costs
20 gold, doubling each time you re-roll that shelf. Wares and Gear Shop prices
are personal and reset at the next stop, not when you close the window.
Training allowances and Greed compacts are unchanged. Gold is shared.

Training buys one rank of an equipped starter, learned skill or usable carried
upgrade. Each player has two lessons per market visit. Lessons
cost the item's list price (common for skills) plus 12 gold per rank already
held beyond the first. All skills and upgrades stop at 10 except the one-time
signed compacts. A capped item drops out of training and ordinary offers.

## Level flow

1. The gate brings the party onto fresh ground. The Forest and Sanctuary open
   with a full encounter. Hollow and Blood Pit reinforcements arrive in stages.
2. On an ordinary combat floor, spend the faction queue and finite Blood Spawn hatch and defeat the posted enemies. A crowded floor waits for a clear spawn rather than placing two bodies on the same post. Trading floors are not gated on the brood. On a boss floor, defeating the faction boss ends the encounter without clearing every add.

   Wave mobs keep pursuing a standing party member when they lose sight. On the high road and tower spans, they use the ramps to reach the same level as their quarry. If a hunter stops gaining ground, it can follow a wall away from the player to get out of a pocket, or scramble over a shallow pit lip with clear headroom and a walkable landing. Attacks still need a usable position; reaching the spot directly below a player on a bridge is not melee contact.
3. `_clear_level` pays gold, stands the **contracted chest** (surface and tier
   from the gate taken; a boss leaves personal hoards and one shared Key chest)
   and extra chests in a cluster a few paces wide. No portal is created yet. A
   `2X` contract stands the same promise twice. Each personal chest carries its
   owner's name and rewards; only that player can open it.
4. A card chest offers three rows from its promised surface and tier; each body
   takes one, so the chest is both the level's reward and its upgrade choice. A
   Key chest banks its keys. A Gear chest offers three pieces and grants only the
   chosen one, with a set floor raised by its tier (see [the Gear chest's armour](#the-gear-chests-armour)).
   The first floor reward lid raises the downed at half health. Card, skill and gear
   offers fan out above the actual chest. Stepping away or cancelling keeps
   the choice and does not repay the gold. `_owed_chests` tracks each floor
   reward until its owner settles the pick or collects the payout. Any standing
   player can claim the shared Key chest. Only then, with all rewards settled, do the next routes appear; disconnected owners don't
   strand survivors. Optional kill caches and leftover cards never block
   travel. The host chooses the next gate.
5. The settled board stands the next level's portals beside a **small shop
   portal**. Taking a next-level portal starts the next match immediately.
   Taking the small portal enters the **market** without advancing the level
   counter and on fresh ground. The market holds the **identical next-level
   portals** rolled before shopping — same contracts, promises and order — and
   its stalls, gear counter, training and **1–4 breakable health fountains**.
   Breaking a fountain restores 35 HP to each standing player within 4 m and in
   line of sight. Rich Ground doesn't change the count; the market keeps no
   reward chest and its portals are open at once. Its perimeter Blood Spawn
   need not be cleared.
6. Defeating each boss leaves a hoard for each player and one Key chest for the party. Opening the Key chest banks three unlock keys per player, once. Surviving escorts and pending births leave without extra kill income. Travel still waits for every floor reward claim, and the boss board still offers the small shop portal before the next match.
7. The Forest's final claim reveals one Cave portal to stage 11; the Cave's
   final claim reveals one Black Sanctuary portal to stage 21.

Nothing dead follows the party: `_begin_level` clears the field through
`_free_mobs`, which frees the living **and** the corpses they left, so a
five-minute corpse lies for the level it fell on and never into the next one.
The ragdoll keeps the creature's live size through the fall and the settled pose; the shared hold removes it intact at expiry. `CorpseHold` drops the `ELITE`/`BOSS` tag on death, not when the corpse expires.

Stage 30 is the finale: defeat the Sanctuary boss and claim all rewards to win. A
wipe — a live wave with nobody standing — ends the run early. Both return the
band to Hearthstead. The host sends the reached stage,
biome, total kills, keys earned and party purse before teardown. Each seat
books the result once and compares it to its own previous best. The ledger
closes locally or on the next run; an admin return to town records no loss.
On return, each player revives, loses run upgrades and wears their town gear again.
The final purse is available in town until the next run opens. Changing floors,
reviving or joining a run in progress does not reset the party's gold.
The HUD fills an existing, non-modal receipt;
it does not load the ledger skin or build the page on the last hit. In the
frame profiler, `wipe.restore` covers town and body restoration, and `wipe.recap`
covers delivery of the receipt, including the HUD's signal handler.

### Blood Spawn

Every run floor has a separate, finite hatch. It does not spend the faction's
budget or its random numbers. Packs of three arrive from 4–6 separated nests;
solo levels 1–4 budget 12 arrivals with six ordinary attackers at once. Levels
5–10 use a quarter of the normal hatch, including the trading perimeter and
boss floor. Ordinary Hollow floors keep their full hatch but release packs
at 1.5-second intervals, starting 1.5 seconds after entry. Each extra player
adds 50% of the solo arrivals. The town is not a run floor.

Slow bodies pursue at 4.225 m/s and fast ones at 6.825 m/s before level tuning.
A biter commits to a lane: its jaw tests range, height and cover at 60% of the
clip. The next attack uses the form's own baked contact path: forebody buck,
inward sickle, lateral rake or hammer-hook. A miss or stagger uses that turn;
it does not start a fresh attack on the next update. A volatile shows a gold blister and a ground ring for 1.05 s. Its 3.4 m
rupture hits exposed players, watchers, demons, clones and other Blood Spawn;
distance reduces damage. Only the host resolves it. Killing the body during
the tell cancels it. A self-detonation pays no gold.

`python tools/prepare_blood_spawn.py` rebuilds the four original meshes and
their motion atlases (Python, NumPy and Pillow). Each has seven movements baked
into 80 poses; contact paths, ranges, mesh counts, source hashes and per-pose bounds
are in `assets/characters/blood_spawn/blood_spawn.json`. The renderer shares
one instanced mesh per form. The shader animates the mesh; only the body's
collision and its state machine decide what it hits.

**Maw Matriarch.** From floor 3, non-trading floors divisible by three and
boss floors reserve one landing for a 3.2× Gullet. She plants her feet, draws
her jaw open, and holds it while up to ten 0.55× nonvolatile Blood Spawn crawl over
the lip in sequence. Her young come from the same finite floor budget. They
fight and count toward the clear; killing her early stops the remaining births.
The special litter can temporarily exceed the ordinary nest's live cap.

### Flying threats

Forest combat fields cursed grimoires from level 2. Screech bats appear only
in the Cave, starting at level 11. The regular flying allotment is one per
three global levels, rounded up, reduced to one on levels
5–10. Flying elites fill an allotment slot; a flying boss
does not replace its escorts. A reduced budget can shorten the group. The rest
of the roster stays grounded. The market and Blood Pit detours do not add
these groups.

**Cursed grimoires** are winged, leather-bound books with moving pages and an
ember-lit face. Each opening releases **2–3 different existing spells**, chosen
randomly from Fireball, Bone Spear, Cinder Lance, Grave Bloom, Fire Ray and Ember
Rain when their range and terrain requirements are met. Their **3× boss** releases
**4–6 different spells**, mixing larger and ordinary-sized effects. Projectile
lanes spread across the target region; rays and ground warnings lock before
release so they can be dodged. The Forest boss pool draws either the spellbow
warden or the grimoire. The former rune-disc missiles are gone.

**Screech bats** cross the arena in climbing, diving and banking passes instead
of keeping one hover ring. Hits to the inner wings count, so you don't have to
catch the torso dead center. After a half-second warning, each ordinary bat sprays
calls every **0.20–0.32 seconds** for **0.3–2 seconds**, then recovers. Its **5× boss**
sprays for **2.5–4 seconds**, sending a group of larger calls every **0.24–0.36
seconds** across a nearly full circle.
Thin, imperfect **orange rings** spread as they travel. A player, mob, wall or
pillar returns a weaker **green echo**;
the incident call lingers briefly, and overlapping fronts blend additively.
Echoes can reflect again, but every leg spends the same **100 m total path** and
loses energy. Farther rings grow broader, thinner and more dispersed until they
fade. Each original pulse can wound a party body only once; other mobs reflect
without taking friendly damage. Guests replay authoritative echo revisions,
including the current return front when joining late, and never deal damage.
The Cave boss pool draws either the gargoyle or the giant bat.

Both fly on real, hittable physics bodies; walls still block them. A dying bat
loses lift, buckles a wing, rolls and folds into a limp landing while its body
falls with its remaining flight momentum. Death immediately stops pending spray
and live spells; settled corpses never resume flight.
The host owns movement, shots and damage; guests replay the same casts without dealing
damage. These creatures retain their own attacks at every rank rather than
adding the ground factions' elite rites. F9 → BESTIARY → **Flying** can stand
either species at normal, elite or boss rank for practice.

The two models are original Blender-authored, UV-textured, skinned assets with
authored flight/cast/hit/death motion and a sustained-scream loop for the bat,
shared by their larger variants.
Rebuild with `python tools/build_flying_mobs.py all` (Blender 5.1; executable
override `IRONWOOD_BLENDER`). Runtime GLBs and measured metadata live in
`assets/characters/flying/`; deterministic source is `tools/prepare_flying_mobs.py`.
The supplied pictures are design references, not redistributed textures or
build inputs. Shipped assets use CC BY-NC-SA 4.0, as specified in `LICENSE.md`.
Their positional page/rune and screech cues have three original synthesized
takes each; `python tools/build_flying_audio.py` rebuilds them with the shared
Forge audio pipeline (NumPy, SciPy and FFmpeg).

### Ocular spiders

**Medium threat.** Ordinary ocular spiders enter Forest combat from level 4 and
also inhabit the Cave. They sprint on eight hairy, jointed legs and commit to
high, long leaps toward a warned landing in front of their quarry. The leap is
a colliding body under gravity: walls and ceilings interrupt its arc, and the
shockwave occurs on the actual landing, not a timer.

- **Vitreous Gaze:** the pupil dilates during the warning, then a sickly beam
  tracks at a limited turning speed. Cover stops it. Hits temporarily weaken
  armor, and the ground it crosses retains burning vitreous patches.
- **Petrifying Stare:** the lids peel back and the pupil constricts before a
  wide flash. Looking toward the spider within its cone and clear line of sight
  causes **0.5 seconds** of paralysis in the Forest and **1.25 seconds** in
  the Cave. Turn away or get behind cover to avoid it.
- **Leap:** a visible landing warning precedes the jump; move out before impact.
- **Impaling Skewer:** it rears and drives the front needle legs down into the
  announced strike. Range, elevation, cover and the player's defense still matter.
- **Bite:** a landed, undefended bite applies poison. Repeated bites refresh a
  dose rather than multiplying its damage rate by the size of the swarm.

From level 7, some adults carry a large white dorsal egg sac. Killing a carrier
releases **5–13 spiderlings in the Forest** or **20–50 in the Cave**. They sprint,
bite and jump. Babies never carry sacs or produce another generation. Every
newborn counts toward
clearing the floor. Dismissing an encounter or changing floors is not a kill
and cannot hatch a brood. New floors and revival clear hostile ailments.

F9 → BESTIARY → **Ocular** offers the ordinary adult, white-sac carrier and
spiderling. Co-op guests receive the chosen variant, individual births, physical
poses and attack effects from the host; they never apply their own damage or
roll another brood. All three use original Blender-authored textured assets in
`assets/characters/ocular/`, with deterministic source in
`tools/prepare_ocular_spider.py`. Rebuild with `python tools/build_ocular_spider.py`
and Blender 5.1 (`IRONWOOD_BLENDER` overrides its path). The reference image is
inspiration only and is not redistributed. Shipped art uses CC BY-NC-SA 4.0.

### Elite encounters

Relative to the same creature and floor, a faction elite is 1.30× the size,
1.12× the travel speed, 1.35× the ordinary hit and 1.9× the health. A boss
uses 1.50 / 1.15 / 1.65 / 3.1 instead; the ranks do not stack. The visual,
capsule, reach and aim are sized together while the physics root stays at
unit scale. The Matriarch and the flying bosses have their own physiology.

An elite draws three distinct attacks from its faction's school; a boss draws
all five. No more than two major rites run on a floor at once. There is a
short, interruptible warning before damage. Ranked casters use 45% of the ordinary windup. On release the caster can move and use its weapon again; the spell keeps its authored duration and footprint. Killing the caster retires its rite. Guests reconstruct the warning, release and retirement, not
the hit. Terrain clips the lanes; a character on another storey isn't hit
just for standing at the same X/Z.

| School | Attacks | What to watch |
| --- | --- | --- |
| Watchers | Sunspokes, Rime Javelins, Thorn Stair, Comet Steps, Lantern Cages | Spaced highlights mark the waiting spokes and wires; the active line has a continuous bright edge. Ice shards hang before they lock on. |
| Demons | Cinder Tempest, Vitriol Cloud, Slag Causeway, Black Bells, Kiln Jaws | The hot banks and jaws cool back to char. Leave the raised lip of the acid patch and watch for the pale moving rim of each bell. |
| Clones | Counterwheels, Returning Falx, Glass March, Scissor Gates, Gambler's Tiles | The falx leaves on a solid track and returns on a notched one. Look for missing gate panels and for tile faces that flip from dark with light pips to light with dark pips. |

`elite_rank_regression`, `brood_matriarch_regression` and `elite_rites_regression`
cover bodies, births, cast windows, cover, evasion and replica ownership.

## The admin console (`F9`)

The host's debug door onto the loop, never a rule of it. `F9` raises it in the
town or on an island, `F9` or `Escape` sets it down; it is a `LedgerFrame` over
the same page every other window uses. Every press is a call the loop already
makes - the console owns the window, not the state - so a granted row is the row
a chest pays and a re-stood gate is the gate `_spawn_gates` builds.

| Board | What it does | The call behind it |
| --- | --- | --- |
| THE ARENA | `KILL EVERYTHING` kills every hostile on the field, empties the inbound queue and lets the level clear; `GOD MODE` is `WarbandBody.god_mode` - a body under it takes no blow, is never put down, and pays no bounds price; the gates' and the chest's **re-spawn** stand last level's board again, the **roll** draws a new one | `admin_kill_all`, `admin_stand_gates`, `admin_stand_chests` |
| UPGRADES | Grant a compatible modifier to the selected player, up to its cap. | `admin_grant_mod` |
| WEAPONS | Unlock and fit a weapon as the player's single main weapon. | `admin_give_weapon` |
| GEAR | Click a piece to wear it in town or on a run. Filter by slot or search by name or set. Choose **Off-Hand** to pair two one-handed weapons. **Equip Set** fits all five armor pieces. Drag the figure to turn it. Base gear has no enchantments, costs nothing and grants no unlocks. Replaced owned gear returns to your pack. | `admin_equip_gear`, `admin_equip_armor_set` |
| ABILITIES | Grant a compatible automatic ability or raise its run rank. | `admin_give_ability` |
| BESTIARY | Search by name, role or family. Select a living possessed host or guest, rank, and 1–8 threats. They stand on clear connected ground near that body, in town or on the current floor. Dismiss clears training only. They are real opponents but pay no gold, keys, upgrade drops or floor credit. | `admin_spawn_mob`, `admin_clear_spawned` |
| TRAVEL | `TO HEARTHSTEAD` closes the run without booking a wipe; `NEXT LEVEL` and `NEXT BOSS` jump the counters; `VISIT MARKET` opens the uncounted market on the current floor's board; a floor box stands the party on any level. A jump across a depth block rebuilds the island, and the floor landed on carries the surface and tier the route rolls for that depth | `admin_goto_town`, `admin_goto_level`, `admin_goto_market` |

A re-stood chest is fresh: its books are cleared, so every box is stood again for
its soul with its own three cards and may be opened again. A **rolled** chest
re-rolls the promise itself and writes it back into `active_contract`, so the
level is paid by the box it now shows. A **rolled** gate bumps `_gate_salt`, the
one thing that moves the route board's seed, which is otherwise deterministic in
`run_seed` and the level.

The console is the **host's**: on a guest every arena press is refused with that
line rather than half-applied on a machine that does not own the level, the mobs
or the rolls. Guests can browse the catalogues but cannot equip or grant gear.

## Arena ground and biome dressing

Forest and Cave each start in the Open Bowl, then draw the four remaining
layouts in seeded order. A new set can't start with the shape just visited.
A Blood Pit detour doesn't spend either set. Returning to a familiar shape
brings different growth and detail, shared by host and guests.

| Shape | Fighting ground |
|---|---|
| Open Bowl | Broad octagonal clearing, gently raised perimeter and scattered boulders that break movement and spell sightlines. |
| Ring | Wide circular track around an impassable central spire; opponents must go around it. |
| Twin Islands | Two combat platforms with three wide causeways for flanking and funneling. |
| Terraced Amphitheater | Sunken pit, two high-ground tiers and walkable ramps between them. |
| Crossroads | Central hub, four alcoves and asymmetric cover clusters with open lanes. |

In the Briarwood, a worn trail leads from entry to the reward clearing and
the doors. Look for the split oak beyond the Bowl, the Ring's pine stands,
birches on Twin Islands, copper rowans above the Terraces and mixed wood at
the Crossroads. Leaves, ferns and meadow grass bend in the same gusts. The
light cools as the party approaches the descent.

The Hollow Beneath has its own versions of the five layouts, **10% smaller
across**, with two roofed rock tunnels per floor. Passages admit large enemies
without closing the reward clearing or portal approaches. The Bowl has an
amber-lit mushroom garden; a blue colonnade rises over the Ring. Look for
bats over the fractured Twin Islands, a hanging crown over the Terraces and
webs in the Crossroads vault. Glowworms hang from the ceilings.
The rock cover and tunnel walls stop bodies and direct spell flight; enemies
route around cover and through the passages on the matching navigation mesh.

A second bank of solid rock backs each rotating layout's rim, including the inner gaps.
Player entries, the safe return point, the reward clearing and three gate anchors
are authored with each layout. Enemy placement samples the actual mesh and the
capsule-eroded navigation surface, including holes, slopes and cover. Navigation
routes follow ramps and causeways; local steering still handles nearby bodies.

### Black Sanctuary · floors 21–30

From the south landing, cross the causeway to the obsidian pentagram. The
final boss starts on the central seal, with escort posts in the chain choir
(west), throne hall (north) and furnace (east). Follow the sapphire, ruby and
amber glass to tell them apart. The gilded edge is a ward: it stops both jumps
and projectiles. The magma below is scenery, not a second floor. Defeat the
boss and collect every hoard and the shared Key chest at the seal to win.

The **Caldera Brood** occupies the Sanctuary. Its flying group builds from
one Ashen Gargoyle to four, leaving room for ground enemies from floor 21.
Floor 30 crowns a Brimstone Ram or Ashen Gargoyle as the boss. Blood Spawn
still emerge from separate nests.

- **Brimstone Rams** lower their horns for just under a second. The glowing
  chevrons show the full lane, including the run past you. Roll **across**
  it, not away from the ram. It can't turn once it paints the stone.
- **Ashen Gargoyles** circle and throw two coals high overhead. The coals
  rise straight up, then bank slowly as they fall. Cross their path late:
  they can't double back. A small ring tracks each descending coal below it.
- **Magma Salamanders** vault over the gilded rim in waves. Their landing
  spots burn, and they shed another pool as they scuttle across the platform.
  The pools cool after three seconds. Jump clear or lead the swarm away.

To visit directly during a run, the host can open **F9 → Travel**, enter
**21** under **Floor** and choose **GO**. Enter **30** for the boss fight.

### Rebuilding the layouts

Requires Blender 5.1 and the project's managed Godot, or `GODOT_PATH`.
From the repository root, run the five paired generators and the standalone
finale. Repainting the sanctuary maps requires Python, NumPy and Pillow:

```powershell
$Blender = 'C:\Program Files\Blender Foundation\Blender 5.1\blender.exe'
foreach ($Shape in 'open_bowl','ring','twin_islands','terraces','crossroads') {
    & $Blender --background --python-exit-code 1 --python "tools/arena_$Shape.py"
    if ($LASTEXITCODE -ne 0) { throw "Arena build failed: $Shape" }
}
& $Blender --background --python-exit-code 1 --python tools/arena_black_sanctuary.py
python tools/sanctuary_glass.py
python tools/sanctuary_surfaces.py
$Godot = if ($env:GODOT_PATH) { $env:GODOT_PATH } else {
    '.\.runtime\godot\Godot_v4.7.2-stable_win64_console.exe'
}
& $Godot --headless --editor --path . --import
& $Godot --headless --path . --script res://tools/bake_arenas.gd
```

The GLBs, their measured metadata and baked navigation live in
`assets/world/arenas/`. Scripts and reused texture hashes are recorded beside each
asset. Blender is an authoring dependency only; shipped arenas load without it.

To review an art pass without rebuilding those surfaces, run
`python tools/arena_lookbook.py` on a display with Pillow installed. Compare
the play-camera plates for clear sightlines, the low views for ground contact
and the skyline views for breaks at the boundaries. The numbered motion frames
use a fixed eye. Each take has a separate folder under `.runtime/arena-lookbook/`.

The Blood Pit keeps its amphitheatre and outer band, now backed by solid slag.
Out-of-bounds recovery returns a stranded body to safe ground after six
seconds at a cost of 30% of its remaining health; it cannot kill the body.


## The Blood Pit

The arena island is dressed from the woodland's own kit (`CampKit`): gibbets with
hung cages between the columns, clootie trees, a charm web, wicker effigies, skull
stakes, an offering stone, a cold-burning cauldron and the blood of the last
fight on the sand. Everything merges into one mesh per prop and nothing hangs
lower than a standing head - a doodad that reaches into the band above the
shoulders would fold a fighter into a crouch mid-fight.


## Unlocks

`scripts/roguelite/roguelite_meta.gd` is the player's ledger
(`user://roguelite_meta.json`):

- this development build unlocks every Armory weapon and shield by default,
  for new profiles, existing saves and co-op guests; no key grind or admin
  command is required;
- existing keys and purchased rights are preserved, not spent or replaced;
- access supplies practice issues, never tradable spare copies;
- the key balance is global to the player, not the run;
- the run carries a fitted main weapon and, when compatible, a second one-handed weapon, shield, or utility offhand;
- `best_level` is the record.

The band's shared medicine is counted separately from personal gear. A bandage or draught spends one from `Warband.supplies`.

### What the keepers sell

Hearthstead is a sunlit mountain market. Look for the striped awnings to find
the traders, the kingfisher standards at the east hall for equipment, and
the glowing blue arch beside the fire to start a run. The waterfalls beyond
the treeline are scenery, not another route.

The town's four counters (`PlayerState.VENDORS`' three stalls and the
quartermaster's desk) sell **medicine and nothing else**: a linen bandage and a
healing draught, each out of the shared purse and into the band's medicine stock.
`Z` uses a bandage; `V` uses a draught. The keepers do not sell steel. Walk east between Brann and Vey
into the Armory; its open doorway connects the square directly to the aisles. Press **R** at a stand to fit any weapon or shield without keys. With a one-handed main weapon fitted, **Shift+R** at a one-handed weapon stand selects it for the offhand, including a pair of the same weapon. Two-handed weapons still require both hands. Armor and utility offhands are not issued here. Each practice dummy measures its own incoming damage over two seconds.

Each weapon has its own model, including the three axes and the throwing knife.
The same piece appears in either hand, on its stand, on the ground and in flight.
The four shields keep their original guard sizes. The new finishes and motion
change neither the attack clocks nor the equipment rules.

The armory mounts the stand nearest the local eye first, one per draw. The
hand specimens in `assets/props/armory_hands/` store the loose and mounted
versions separately, so a pickup or chest never acquires the display fork.
To rebuild the original weapon art and shared texture set, run
`python tools/prepare_weapons.py` (NumPy and Pillow) and import the project with
`Godot --headless --editor --path . --import`. Regenerate the displays with
`Godot --headless --path . --script res://tools/bake_armory_hands.gd` and the
arrow case with `Godot --headless --path . --script res://tools/bake_armory_goods.gd`.
`armory_exhibits_regression` compares these meshes to the equipped geometry.

All practice exhibits are unsealed in the development build. With a main weapon
in hand, walk to **Starter Rites** at the back of the gallery.
Cyan offers the default technique. With a weapon in each hand, the middle amber
pedestal offers **Three Strike** instead of Crosscut or Needle Rush. Stow the
second weapon to restore the original choice. The amethyst **Discipline**
pedestal is specific to the implement: swap a club for
an axe and Cairn Choir becomes Amber Hew. Press **R** at a pedestal to select
it for free. The crown and CHOSEN inscription mark the selection. Shields have no lesson or free skill rank.

### Worn slots

The campaign kit has five armor slots (head, chest, hands, legs and boots), a
main hand and an offhand. An expedition adds **one ring and one amulet**.
Both work with every weapon, including two-handed weapons, without using a hand.
Jewelry and rolled armor last only for that expedition.

The Armory issues practice gear, not transferable copies. Entering town clears that player's field loot and restores both selected practice hands. Selecting a two-handed weapon clears the offhand selection. Gold, keys, unlocks and medicine are not field gear.

## Upgrades

Cards and lessons grant **upgrade ranks** for the run. Worn gear contributes
separate stats. Taking off a piece never costs an earned rank, and gear cannot
fill an upgrade cap or unlock a lesson.

**Most chests are personal.** In co-op, look for the gold arrow above each of
**your** unclaimed chests, including caches and boss hoards. Other players’ boxes
and the shared Key chest have no arrow. Aim at a chest up close to see its
owner’s name and colour. Only that player can open it.

A box draws a row of cards **for the soul it stands for** (`RunPlayer.chest_draft`,
on that body's own engine rng, excluding what it has already maxed): up to three,
one more per `Big Chests` stack and one fewer per `Hoarder`, all from the surface
and tier the gate promised.
Changing equipment or exhausting that shelf can reduce the count, never widen
the category. Not one row the party shares. The table rides
the chest's payload as `offers`, so every machine shows its own body's cards and
a guest's `choose` names its own row. A body no peer is inside is AI: it has no
box of its own and takes a random one of its cards off the host the moment the
level clears (`_draft_ai`), booked like any other choice. The `2X` contract
repeats the whole box - gold and its own three cards - once more for every
player, so two players under a 2X gate walk up to four chests. A boss's hoard
keeps its auto-roll and is personal. The Key chest beside the hoards is shared:
one player opens it for everyone. A **cache a kill pays for** (`_spawn_wild_chest`)
lands where the body fell, a step apart for a party, each box with its own name
on the plate and its own press. It used to be one box for the whole
party - the only chest in the game two souls could both open - and it waited for
every soul's look before it went, which left it standing on every screen after
the first soul was paid.

A guest who takes a seat during a fight is included the next time chests are
dealt. Boxes already on the ground keep their owners. Picking a card spends
only that guest's box. For an ability, the host sends the resulting rank so the recipient sees the same chance and power as the host.

The pool spans five families and six grades (`mod_catalog.gd`), and a
tier is an acquisition rule rather than a colour: a gate spends a *promise* -
`Mods.roll_promise` settles the surface and the tier, `Mods.deal` lays that tier
out and nothing else. Only an unpromised shelf rolls the ladder
(`Mods.roll_shelf`; a cache can deal common, uncommon, rare or epic, with legendary from island
4 and ordinary Greed from island 2). A boss's hoard guarantees one legendary. The ordinary
stall sells all six grades from island 2, with [prices by level and rarity](upgrade-pool.md#what-a-tier-costs).
[`upgrade-pool.md`](upgrade-pool.md) is the design record, including
the remaining experimental rows marked `ready: false`, which are never offered.

### The Gear chest's armour

A Gear chest offers **two different armor slots and either a Blood Signet or an
Ember Amulet**. It never offers a weapon, shield or focus. Aim at a piece to
read its roll. **R**, **left click** or **pad A** equips just that piece;
cancelling and reopening keeps the same three offers. Replaced owned gear drops
at your feet. Armory loans never turn into loot.

Each piece has a base stat and a specialty. The specialty gives it its name.
**First Light** rewards keeping at least 75% stamina. **Stampede** adds damage
while moving, **Last Stand** below half life, and **Bloodrush** for four seconds
after a kill. These work with melee attacks, shots and spells.

| Slot | Always adds | Examples of specialties |
| --- | --- | --- |
| Head | Max life | Recover life on kills, reduce all damage taken |
| Chest | Flat reduction per hit | Extra life, stamina or percentage protection |
| Gloves | Base damage | Attack speed, crit chance, First Light |
| Legs | Max stamina | Base damage, Stampede, Last Stand |
| Boots | Move speed | Stamina recovery or stamina on kills |
| Ring | Base damage | Bloodrush, Last Stand, attack speed |
| Amulet | Crit chance | Crit damage, extra damage, First Light |

Flat stamina rolls add **80–200** capacity or restore **20–60** per kill.
**Tireless** adds **5–12%** of base maximum stamina. Capacity percentages add
together before flat capacity is added. They do not change kill refunds.
The **Skull of Death** restores **150** per kill while held in the off hand.

Common gear has at least two stats, epic at least three and legendary four.
Better materials and luck can add a stat, up to four. Later levels and higher
tiers improve the values. Any slot can roll protection against **all hits**.
Percentage reductions apply first, then flat reduction, down to a quarter of
incoming damage. Head or body guard applies separately. Raising a maximum
doesn't refill the bar, and removing a bonus clamps it to the new maximum.

A chest never rolls a lower armor set than the one worn in that slot. Island 1
starts with makeshift and leather; mail joins on island 2 and plate on island 4.
An epic Gear chest raises the minimum by one set, legendary by two, so even an
empty slot can get mail on the first island. Caches and boss hoards put one
rolled armor piece in your pack. Card and key chests give no gear.

In **Gear → Carried**, compare a spare with the current piece. Manual **Equip**
or **Replace** keeps displaced gear in your pack. **Unequip** puts a worn piece
away; **right-click** or choose **Drop** to leave one on the ground. Its stats
travel with it. Only the wearer gets the bonuses.

**Rebuilding the armour art.** Leather layers stamped hide over the Ranger's
road clothes. Mail uses interlocking rings, Warden plate has a crested sallet
and fluted steel, and Emberweave has a peaked hood and a split brocade skirt.
[Makeshift](forest-mobs.md#makeshift-gear) uses bark, hide and antler. The old
shirt and shorts are the unarmoured body, not a sixth suit.

From an imported checkout with Blender 5.1, Python, NumPy, Pillow and SciPy,
run the following in order. The final step needs a display. Neither of the
first two steps needs the original character downloads.

```powershell
python tools/build_armor.py
python tools/build_makeshift_armor.py
$Godot = if ($env:GODOT_PATH) { $env:GODOT_PATH } else { '.\.runtime\godot\Godot_v4.7.2-stable_win64_console.exe' }
& $Godot --headless --editor --path . --import
& $Godot --headless --path . --script res://tools/bake_armory_goods.gd -- --armor
& $Godot --path . playtest/item_studio.tscn -- --armor --no-mouse-capture
& $Godot --headless --editor --path . --import
```

### Equipped hands

In **Gear**, select a carried one-handed weapon and choose the main or off hand. Two owned copies are required to wear two of the same field weapon. A two-handed weapon clears the offhand and returns owned gear to the pack. With two weapons, **left mouse** swings the main hand and **right mouse** the offhand. Hold either button or both; each weapon has its own recovery. Offhand swings deal their own damage and apply on-hit effects, but do not cast the main weapon's starter.

Hold **right mouse** and face the incoming attack to block arrows, thrown weapons and directional spells with an equipped shield. The guard covers a 66-degree cone to either side of your aim. Each stopped hit costs 18 stamina; a shield never parries. Shots from behind and burning ground still hurt. A shield technique is never required to guard.

A successful parry flashes **Parry!** in gold above your crosshair. A full block, including a passive shield block, flashes **Blocked!** in teal. Raising your guard alone doesn't trigger either notice.

With a bow, hold **right mouse** to repeat **three-arrow basic volleys**. Each volley costs **36 stamina** before discounts, exactly three times a single shot, and each arrow deals **80%** damage. This volley does not roll a replacement technique. Right mouse takes priority while both buttons are held; left mouse retains ordinary shots and wheel-selected nocks.

At the **Skill Lectern** just inside the Armory on the right, press **R** to browse skills. Use the mouse or arrow keys to preview, **F** or **G** to equip to that key, **Enter** for F and **Esc** to cancel. Both slots use the same 26 choices with any weapon. Each has its own cooldown and charges, even if you bind the same skill twice. Both selections persist across runs and weapon swaps, independently of your Starter Rite. Saved choices stay in slot order. New characters start with **Throw** on F and **Fan of Knives** on G.

- **The Boys** summons one copy of your champion per skill level for 8 seconds. Copies attack and cast at twice the normal speed, use the other equipped skill and cannot summon more copies. They deal 25% damage and take four times normal damage. Recasting replaces the group.
- **Ambush** hides you and increases movement speed by 10% per skill level (+10% at level 1, +110% at level 11). Attacking ends both effects, even on a miss. The opening attack deals double damage to enemies facing away when you commit. A sharp snap and a violet flash mark the first bonus hit. Incoming area attacks can still hit you.
- **Fly** lifts you for 3 seconds at run speed. Look up or down while flying forward to climb or dive. Release movement to hover.
- **Avatar** turns you silver for 8 seconds. Attack at half speed, deal triple damage and take half damage.
- **Big Arrow** flies slowly for up to 90 m and stuns for 2 seconds. Its 250% weapon damage doubles after 20 m and triples after 40 m, scaling continuously with distance.
- **Pyromancer** roots you for 2.4 seconds. Track targets with the crosshair while five mortars launch in sequence. Each arcs for up to 0.8 seconds, then explodes and leaves fire for 3 seconds.
- **Grapple Hook** reaches 36 m and pulls you to the first foe or surface hit. A skewered foe takes 300% weapon damage. Hold the key to cling to scenery, release mid-pull to carry your momentum, or release from a wall to spring away.

**Throw** (default F) launches your main weapon at full speed. A throw can catch enemies up to 0.6 m beyond their outline. Each item deals **twice** the modified damage of a normal swing (including a staff sweep) or a fully drawn arrow or bolt. Hitting an enemy or scenery sends out a **1.5 m shockwave** for **40% damage**. It won't hit the same enemy twice, hurt allies or pass through walls. The **5-second cooldown** starts on launch and follows you across weapon swaps.

**Skill progression:** Level Up Skill from Damage rewards or shops raises both skills from level 1 to 11 during the run. Each choice grows differently. Fan of Knives gains two knives per level and unlocks a rotating triple fan at level 11. Meteor gains blast radius and damage. The Armory previews the growth of each skill.

**Skill modifiers** apply to both slots. Heavy Skill adds 100% damage and 20% of base cooldown per rank. Quick Skill subtracts 10% of the same base per rank. Efficient Skill saves 8 stamina per rank after attack discounts, down to zero. Repeats pay once and share one cooldown. See [Skill upgrades](upgrade-pool.md#skill-upgrades) for odds, elements and stacking.

Every committed attack needs its full stamina cost: **8** per dagger swing, **14** per one-handed melee swing, **24** per two-handed or physical staff swing, and **12 per arrow or bolt**. Skills on F and G each pay for one basic attack. Cancelling a draw is free. Each successful triggered technique or shield counter pays its listed ability price on top of the attack or block; every extra spell layer must pay separately. Without enough stamina, the base attack continues without that ability. Direct staff spells pay only their listed ability cost. **Efficient Attacks** and **Efficient Abilities** each reduce their respective costs by 5% per stack, up to ten stacks / 50%.

**Deep Reserves** adds 10% of base maximum stamina per stack. **Stamina on Kill** and **Victor's Breath** each restore 20 stamina per stack. Both pay once per enemy to the credited killer, never above maximum stamina. Each card stacks ten times.

## Abilities

Main-hand swings and ranged shots roll compatible performed weapon techniques, including a selected performed starter. At most one successful technique replaces the attack; the highest rank wins, then catalog order breaks ties. A shield rolls its learned offensive techniques on a successful shield block instead. Raising it into empty air or swinging the main weapon never triggers a shield counter.

With a staff, **left mouse alternates two-handed high and low sweeps at greatsword speed**, **right mouse casts the selected spell starter**, and either wheel direction keeps the physical overhead. The sweeping grip straddles the shaft's middle. Ordinary sweeps cover floor-level enemies as well as standing foes, without needing to aim into the ground; reach, walls and the two-target limit still apply. Hold either mouse button to repeat; right-click casting takes priority while both are held. The right-click base cast is guaranteed when its stamina cost is affordable. Physical swings roll spell starters and learned spells, and can perform a learned two-handed melee technique. Successful affordable spells run alongside the swing or cast without stealing its animation. Staves qualify for both two-handed melee and spell upgrades, so a build can specialize in close combat or ranged casting.

**Ember Edge** works on either key with any weapon. Activate it to ignite your attacks for **7 seconds**. Contacts add **18 fire damage** with a **0.7 m** splash at level 1, without a second hit on the primary victim. Each additional level adds 3 fire damage and 0.08 m of reach. Repeated casts from Double or Triple Skill multiply the fire damage, not the duration.

An existing character with the old Ember Edge starter moves it to slot 1 and keeps Fireball as the default staff spell.

An ability reward grants a compatible technique or raises an existing rank. **Abilities** shows spells, techniques and bonus attacks. **Damage Mods** shows outgoing damage effects; **Upgrades** holds speed, defense and other bonuses. The inspector gives the selected entry's full effect, chance and power. Dropping a tradable rank removes one rank; the starter supplied by a weapon and bound Greed bargains cannot be traded. Earned run ranks clear in town.


### Elemental hits

Ordinary swings, offhand attacks, throws and arrows deal **Physical** damage. A damaging ability uses its own element, even when fired alongside a different spell. Each hit that costs a hostile health adds a stack. A miss, a full block, a ward or a movement skill does not. The element on a defensive skill describes its school, not a hit.

| Element | What each hit adds | What it enables |
| --- | --- | --- |
| Nature | Poison deals 12% of the hit over 4 seconds | 25% slower movement while poisoned |
| Fire | Burn deals 32% over 4 seconds | Highest sustained damage from equal hits |
| Ice | Cold lasts 4 seconds | 15% slower movement and +4% damage taken from **all** sources per stack. Reaching 3 stacks freezes the enemy for 1 second. A new hit can freeze it again after 4 seconds. |
| Physical | Bleed deals 16% over 4 seconds | +3% physical damage taken per stack, including Bleed ticks |

The party shares up to **10 stacks of each** on a target. Each expires separately; at the cap, a new stack replaces the oldest. All four effects coexist. Only the strongest slow applies, and freezing stops movement and attacks without recalling shots already in flight. Cold and Bleed bonuses add together. They affect subsequent damage, not the hit that applied them. A lethal status tick credits its owner and can trigger kill rewards. The tick itself isn't an attack and doesn't add stacks.

Look below a wounded enemy's health bar for the four colored counts. In a chest or your inventory, a skill shows its trigger, base stamina cost, rank-specific result and status. Damage is before gear, run bonuses and enemy defenses. Arrows assume full draw. **Snap Shot** uses a special stacking Poison instead of the standard dose: 5 damage per second for 5 seconds at full draw and rank 1. **Ember Edge** adds a separate Fire portion to weapon hits and burns nearby enemies on splash.

**Damage chest** options stack up to rank 10. **Lingering Pain** adds 15% damage over time per rank. **Honed Steel** adds 10% physical damage. **Venom Oil**, **Cinder Oil** and **Rime Oil** each add 10% damage to their element and a 10% chance per rank to add its status on any attack hit. **Sanguine Shot** and **Flaying Edge** add a 10% chance per rank of another Bleed on bow and melee hits respectively. **Elemental Expert** adds 4% hit damage per rank for each distinct status already affecting the enemy.

**Fire Mastery**, **Ice Mastery** and **Nature Mastery** are common Damage cards. Each adds 15% damage per rank to its element, stacking with the matching oil. Mastery alone doesn't add a status to other hits.

Epic Damage chests can also teach **Flashover**, **Cold Snap** and **Rootburst**. Each has an independent **20% chance** when you kill an enemy with the matching status, even if an ally applied it or a damage tick landed the killing blow. Each burst hits enemies within **3 m** of the fallen enemy, benefits from your damage bonuses and applies its element's status to survivors. Ranks raise damage, not chance.

| Ability | Kill an enemy with | Damage per rank |
| --- | --- | --- |
| Flashover | Burn | A Fire explosion for 20% of the slain enemy's maximum health |
| Cold Snap | Cold | 5 Ice damage and one Cold stack, which can trigger a freeze |
| Rootburst | Poison | Tree tendrils deal 20 Nature damage and spread Poison |

### The ability catalog

Choose a compatible main-hand starter at Starter Rites. The remaining abilities are run rewards. Performed weapon techniques trigger on attacks and shield techniques on blocks. Bandages and draughts remain deliberate actions with their own timers.

| Family | Abilities |
| --- | --- |
| `unarmed` | Charge is an authored non-player action. Empty player hands cannot attack or proc. |
| `bow` | Snap Shot* / Twin Nock*, Barrage, Triple Fan Volley, Long Piercing Shot, Rain of Ash, Skewer, Rime Fan, Briar Volley |
| `sword` | Quick Cut* / Crosscut*, Double Slash, Lunging Thrust, Butcher's Cut, Gut Hook, Searing Arc |
| `two_hand` | Heavy Swing* / Fault Stamp*, Spin Slash, Ground Breaker, Wide Sweep, Executioner, Glacier Crash |
| `dagger` | Quick Stab* / Needle Rush*, Backstab, Knife Work, Viper Fangs |
| `staff` | Fireball* / Splinter Bolt*, Bone Spear, Cinder Lance, Fire Ray, Grave Bloom, Ember Ward, Thorn Lance, Sporeburst, Frost Shard, Winter Star, Sun Cinder, Blood Needle |
| `shield` | Shield Shove, Rim Hook, Headbutt, Shield Charge, Ground Shield Slam, Rebuke, Tidegate, Cinder Guard (all earned) |
| `any` | Focus, Energy Shield and Stone Skin; Dash and Three Strike require melee equipment. |

#### Weapon disciplines

| Held implement | Amethyst pedestal | What the key does |
| --- | --- | --- |
| Bow | Heron Flight | Three successive, feather-trailed arrows in a shallow fan. |
| Crossbow | Belfry Bolt | One accelerated quarrel that pierces the first body in line. |
| One-handed sword or cleaver | Silk Reprise | A light opening cut followed by a stronger return; each wave can reach two bodies. |
| Greatsword | Meridian Fall | Spring from solid ground and bring the greatsword down across the front rank. The hop does not spend an air jump. |
| Axe or hatchet | Amber Hew | Pivot through a full turn, plant, and hook nearby foes for a heavy stagger. |
| Club or heavy branch | Cairn Choir | Two radial impacts; cover blocks the shock. |
| Dagger or throwing knife | Moth Stitch | Two narrow punctures in quick succession. |
| Iron javelin | Reedwake | Step into a long, narrow thrust without throwing the weapon. |
| Staff | Orrery Seed | The seed passes through one foe, then unfolds into a blast on its stopping hit. |

### The ability upgrades

Ability modifiers adjust effects rather than granting techniques. Every modifier declares its supported weapon classes. Some also require a specific family or a shield. The tables in [`upgrade-pool.md`](upgrade-pool.md) describe their stacking and effects.

| Tag | Upgrades |
| --- | --- |
| `any` | Echo Cast, Focused Force, Overcharge, Chain Cast |
| `melee` | Broad Arc, Bloodletting, Bloodstorm |
| `sword` | Serrated Edge, Cleaving Steel |
| `two_hand` | Whirling Fury, Heavy Arc, Momentum, Whirlwind Edge |
| `dagger` | Opening Vein |
| `staff` | Arcane Focus, Heavy Robes, Spell Siphon, Piercing Hex, Ember Spread, Arcane Surge, Spellstorm |
| `shield` | Guardian's Instinct, Bulwark, Shield Force, Shield Wall |
| `bow` | Double Nock, Quick Draw, Piercing Points, Spiral Shot, Split Fletching, Bouncing Arrows, Homing Fletching, Magical Nock, Hunter's Focus |
| `ranged` | Long Flight, Ricochet Rounds |

Some examples: **Echo Cast** can queue a new, fully animated normal attack;
**Broad Arc** lets a melee ability reach one more body; **Ricochet Rounds** makes
a projectile fold to a second body; **Whirling Fury** can turn a two-hand hit
into a whirlwind; **Guardian's Instinct** blocks while the shield is not raised;
**Serrated Edge** opens a bleed; **Arcane Focus** raises spell damage;
**Spiral Shot**, **Split Fletching**,
**Double Nock**, **Quick Draw** and **Magical Nock** change the bow itself.

Performed skills start at 15% and 1× power. Ranks 2–9 add one step each; rank 10 adds two. Most skills finish at a 23% roll with 2× power (1.7× for high-output attacks and layered spells). Wards reach 1.6× duration; Dash reaches 1.3× distance. Staff starters reach 2.5× power: right-click bypasses the roll and melee swings reach an 18% chance.

Shortbow, Recurve (composite) and Longbow scale their entire attack cadence across
draw, release and re-nock. Their unmodified full draws are approximately **0.33 s**,
**0.89 s** and **2.0 s** respectively. Normal haste and the bonus-attack rate
compose on top. Longbow deals
**60 damage** at full draw. Twig Bow is no longer available; watchers and town
archers carry Shortbows instead.

Crossbows start loaded. Click to fire at full power, or hold to fire again after
each reload. Releasing the button stops repetition without firing another bolt.
The Heavy Crossbow deals **90 base damage** at **200 m/s** every **3.11 s**;
the Automatic Crossbow deals **16** at **70 m/s** every **0.46 s**. These are
base cycles before run modifiers and haste.

Iron Dagger keeps its fast wheel-up **Prison shank**: a **0.5 s** base forward
stab with **+200% attack speed**, resolving to **0.167 s** before other haste.
Its overhead remains **0.625 s** and its diagonal cut **0.525 s**.
Heavy Tree Branch deals **18 base damage**.

**Crescent Wave** has a fixed **10% chance on a landed melee hit** to activate
its swing projectiles for **5 seconds per stack**. Another successful activation
refreshes that duration. Its waves cannot activate it themselves.
**Lucky Charm** adds **5 percentage points of critical-hit chance per stack**,
alongside other crit bonuses and subject to the existing 85% total crit cap.

**Chance-based extra attacks are real normal attacks at exactly 5× the current
normal attack speed, including normal haste.** They perform the whole melee
swing, bow draw and release, crossbow shot and reload, or staff cast and recovery, using live aim
and the equipped weapon. They deal full normal damage through real arrows,
spells and ability cues, not copied damage or ghost hits. Every bonus attack
rolls normal abilities and all eligible on-hit effects again.

Echo Cast and Chain Cast share one chance pool, rolled once per accepted
damaging ability; Spell Siphon and Spellstorm add to that pool for staff spells.
A success queues one normal attack, not an immediate duplicate cue. Wards and
movement-only skills do not earn this roll. Double Nock and Hunter's Focus roll
once per draw or bow skill. Double Tap remains bow/crossbow-only. Lucky
Single/Pair/Triple roll on eligible direct melee and projectile contacts against
surviving hostiles, highest tier first; the first success queues one, two or
three attacks.

**Bonus chains are unrestricted.** Bonus attacks may earn more bonus attacks,
with no depth, generation, pending-count, total or per-root cap. They run one at
a time on the physics clock after the preceding attack's full recovery, never
through immediate recursive calls. Each remains 5× normal speed, never 25× or
faster from chaining. Secondary proc and status damage is not a new attack.
Stopping combat, menus, focus loss, gear changes, death or downing, authority or
floor loss, and stagger cancel pending and active bonuses. Releasing the
original held click does not release early or cancel a committed bonus bow.

Authored volleys and static split-projectile patterns keep their original cues
and damage shares. Each new attack gets its own normal split and cleave budgets;
an odd cleave bonus is preserved in full. Slow Cut defers its usual share once
per contact, including a bonus attack's Backstab.

#### Interaction classifications

Equipment compatibility and effect capability are separate requirements. A staff
may carry a projectile upgrade without that upgrade changing its ward or beam.
Authored delivery shapes determine capabilities; native blast radius, travel and
poison add independent traits. New shapes require explicit classification.

| Payload | Applicable ability modifiers |
| --- | --- |
| Melee arc, ring or wave | Damage, chance to queue a normal attack, opening-strike cleave |
| Backstab | Damage and chance to queue a normal attack; no cleave |
| Arrow | Damage, chance to queue a normal attack, static split, pierce, bounce, homing, spiral, flight speed |
| Spell projectile | Damage, chance to queue a normal attack, pierce, bounce, flight speed; radius only if it already explodes |
| Beam | Damage, chance to queue a normal attack and native width; no projectile-only modifiers |
| Ward, movement-only action, medicine | No attack modifiers |

A travelling strike has both movement and melee traits. A poisoned arrow has
projectile and periodic traits; its direct hit and later poison remain different
events. Family restrictions still apply: projectile capability alone does not
make a staff eligible for bow-only Double Tap or Double Nock.

| Damage event | Ordinary on-hit | Melee-only effects | Lucky follow-ups | Kill credit/effects |
| --- | --- | --- | --- | --- |
| Direct melee contact | Yes | Yes | Yes | Yes |
| Direct projectile contact | Yes | No | Yes | Yes |
| Blast or beam tick | Yes | No | No | Yes |
| Secondary proc or status damage | No | No | No | Yes |

Echo Cast repeats a real attack, including normal ability and hit rolls. A status or other secondary hit can earn its kill exactly once but cannot start another on-hit chain. An arrow or spell retains its element even if you swap weapons before it lands. See [Elemental hits](#elemental-hits).

**Fire Ray** is the one held spell: the cast spawns a beam that re-reads the
staff head and the live crosshair every frame, stops at terrain, and burns every
body its line crosses on a fifth-second tick. Its `damage_scale` is a share of
the staff's base **per second** rather than per hit - 50 damage a second off the
Ember Staff's 50 - for the 2.4 s base channel. Each tick adds Burn. Stepping out of the line avoids further hits but does not extinguish existing stacks.

An **axe** doubles every blade skill it performs (`AbilityRules.AXE_ABILITY_SCALE`,
keyed on the piece's class rather than its catalog id), but not its throws. Swords
and the blunt tier are untouched, and the dagger's own backstab is never doubled
by the other hand's axe.


## Multiplayer

The host owns the levels, enemies, loot rolls, grants and attack results. Guests send input and choices; the host validates each against its owner's current kit and replicates the result. A guest plays their own character, not an extra host-controlled body. Every human gets their own floor chest and casts no second local proc roll. Unlocks and keys remain personal.

**The town keeps its own.** A party may fight in the square, so the ground under
it has a rule of its own: a body knocked down on town ground is never finished,
its bleed clock stops killing, and when the clock runs out the town stands it back
up on the contract's revive share (`WarbandBody.home_ground`, set where the body
fell). The other soul's five-second channel still works there and is the fast way
up, and a party with every body on the floor in the square is not a wipe - the
checkpoint is not reloaded under the lobby. Off the square the campaign's rule is
unchanged: the clock kills, and the chest is the way back up on an island.


## The bars over a hostile

`mob_health_bars.gd` draws one bar with `health/max` beside it over every run
hostile that is **below its full pool**: a whole body is never marked, so a fresh
wave arrives clean and only the fight writes anything on the screen. It is one
`Control` and one `_draw()` for the whole island - two rectangles and a small
string per wounded mob - and it draws nothing for a body that is dead, behind the
camera, past 70 m, or on a frame where the draft or the shop is open.

## The furniture, and the cards

The props and the draft used to be `Geo.box` shapes with flat `StandardMaterial3D`
colours and a `Label3D` holding their name. They are now authored, textured
surfaces - two Blender pipelines, one command each.

**The chests** (`assets/props/chests/`, `python tools/build_reward_chests.py`):
three variants - `Chest_Island`, `Chest_Cache` and `Chest_Hoard` - built in
`tools/prepare_reward_chests.py` as planked bodies under a staved vault, bound
with riveted iron straps, corner brackets and ring handles, and locked under a
gilded hasp. Four materials are baked in Cycles from a dense displaced copy:
wood (2048), iron (1024, glTF metal 0.62), gilt (1024, metal 0.72) and the stone
(512) which is the only emissive surface. The maps are pigment and tangent relief
only - no light is baked into a colour map. The metals keep a dielectric floor on
purpose: a fully metallic trim has nothing but reflections to show and this wood
gives it none at night.

`scripts/roguelite/chest_visual.gd` instances the GLB, keeps the one variant the
prop asked for, tints the stone and its lamp to the promise's tier and breathes
them, so a legendary promise is readable from the entry line. Presentation only:
the director still owns the reward.

**The draft** (`world_draft.gd`): a compass locates chests this player can open.
Press **R** in reach. The offers rise above the lid and stay in the world; look
at a specimen with the character's crosshair to read it. Press and release **R**,
**left click** or **pad A** on that same specimen to take it. Esc, Tab or pad B
closes the draft without spending the chest. Other players do not see your draft.

Each upgrade or ability has its own silver, gold and crystal badge, forged
like the portal seals. The same shape and stone identify it on the ground,
on the HUD, in inventory and in the shop. Rank and rarity are separate from
the badge. [Rebuilding the badges](vfx.md#1-the-icons).

**The shop cards** (`assets/ui/cards/`, `python tools/build_reward_cards.py`):
the counter menu uses `RogueliteRewardCard` (`scripts/roguelite/reward_card.gd`). A card is the
rarity's rendered plate (9-sliced, 34 px border, edge strips averaged so a
stretched edge never smears) under the reward's portrait, with the name in
the display face, the hand and tier in small caps, the catalogue's description
wrapped under a rule, and the count or the price at the foot. `RogueliteCardArt`
reads `cards.json` once; a rarity with no render falls back to `neutral` rather
than drawing a blank plate.

**The gates** (`assets/props/gates/`, `python tools/build_gate_assets.py`):
the three doors the run opens - `Gate_Watchers` (coursed granite, corbels, a
keystone), `Gate_Demons` (broken basalt hung with skulls, talons and ribs,
toothed lintel) and `Gate_Clones` (a body turned inside out: swept columns, a
bone ribcage, a heart in an iron ring). Five baked materials: granite 2048,
basalt / bone / flesh / iron 1024, iron at glTF metal 0.55. The footprint is the
primitive gate's it replaced - posts on x = ±1.30, lintel at 3.4 m, an opening
2.2 × 2.9 m - so gate spacing, interaction framing and the plates above it did
not move. The sheet is not in the GLB: its colour is the biome's promise, so
`scripts/roguelite/gate_visual.gd` lays a quad in the opening and owns the lamp.

**In-world signs.** The chest's owner and the gate's biome and contract still
have signs you can read on approach. Shop samples, sealed fortunes and chest
choices are objects, not signs: their inscriptions appear on focus, and their
plate and lettering ignore depth so the opener's own body — standing in that
reading space at point blank — never hides the words. The same tier artwork
(`plaque_<rarity>.png`) backs the contextual details.

Rebuild either pipeline with its command, then reimport (`--headless --editor
--path . --import`). Both manifests carry the Blender version, the seed and the
digest of every output.

## Files

| File | Owns |
| --- | --- |
| `scripts/roguelite/run_director.gd` | levels, depth blocks, waves, bosses, market, props, gates, wire |
| `scripts/roguelite/run_player.gd` | one body's upgrades, stats, hand slot and hooks |
| `scripts/roguelite/roguelite_meta.gd` | the player's keys, unlocks and record |
| `scripts/roguelite/weapon_registry.gd` | every weapon's firing profile and unlock price |
| `scripts/roguelite/mod_catalog.gd` | the upgrade pool |
| `scripts/roguelite/ability_index.gd` | the merged active-skill + ability-upgrade index |
| `scripts/roguelite/proc_engine.gd` | stacking rules and the six event answers |
| `scripts/roguelite/roguelite_stage.gd` | The run's stages, the Blood Pit and its walkable warning band |
| `scripts/roguelite/arena_layout.gd`, `arena_land.gd` | The fighting surface, navigation and outer banks |
| `scripts/roguelite/arena_woodland.gd`, `arena_caverns.gd` | Forest trails, trees and meadows; cave landmarks, life and lighting |
| `scripts/roguelite/arena_drift.gd` | Falling leaves and brazier embers |
| `scripts/roguelite/roguelite_props.gd` | chest, shop, rack, gate signs and focused wares |
| `scripts/roguelite/chest_visual.gd` | the imported chest: variant, tier-tinted stone and lamp |
| `scripts/roguelite/gate_visual.gd` | the imported gate: variant, the biome's sheet and its lamp |
| `scripts/roguelite/reward_card.gd` | one upgrade or ware as a card |
| `scripts/roguelite/card_art.gd` | the card manifest: rarity frames and world plaques |
| `scripts/roguelite/roguelite_hud.gd`, `world_draft.gd`, `reward_specimen.gd` | the run HUD, shop board, world-space choice and 3D reward models |
| `scripts/dodge_roll.gd`, `scripts/dodge_step.gd`, `scripts/running_slide.gd` | the roll, the grounded side step and the sprint slide, each taking the run's Speed keys through `WarbandBody._tune_movement` |
| `scripts/roguelite/mob_health_bars.gd` | the thin bar and its numbers over a wounded hostile |
| `scripts/warband/town_armory.gd`, `armory_quartermaster.gd` | the gallery and personal starting weapon and shield selections; no armor stock |
| `scripts/roguelite/town_forge_panel.gd` | town departure panel |

## Verifying

```powershell
python tools/run_tests.py --attacks
```

The attack-only set covers catalog execution, forced repeat hits/misses,
eligibility, damage and status interactions, authority, and bounded proc chains
in headless physics scenes. It also includes the hostile caster and elite rites
regressions. It does not replace rendered VFX inspection or multiplayer testing.


```powershell
.runtime/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path . `
  --script tests/roguelite_regression.gd
.runtime/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path . `
  --script tests/mobile_fire_regression.gd
```

`mobile_fire_regression.gd` is the combat-on-the-move contract beside the run: a
draw started at a sprint or in the air is a draw, a draw held when the body jumps
is still a draw in the air, the shaft it looses leaves from the air, a bow draws
and looses at a run, a skill starts at a sprint and in the air, keeps the sprint
under it and survives the leap taken mid-skill, and a blade leaves the hand
immediately when thrown in the air.

The regression checks full zero-key Armory access and preservation of existing
ledgers, a full level clear, the gate contracts and their one-each trials, the typed chest and
its three promised offers, the uncounted market with the identical next-level
portals, the boss at 10 and its keys, the island change at 11, and the close
back onto the square. It also
holds the two contracts a run pays for: a spawned wave has no town safe ring, is
hunting the party from the frame it lands and lands a blow on a standing body,
and every gold figure on the plate is the shared purse the town's vendors spend.
