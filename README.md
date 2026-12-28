# Blood Champions

A wave-based action roguelite on the Ironwood engine. You spawn into the walled
town of Hearthstead, kit up inside the Armory, and step through the Start Run
Portal into a thirty-stage run: **Forest (1–10), Cave (11–20), then Black Sanctuary (21–30)**. Each biome
ends with a boss whose keys open the armory. Claim every final boss reward to
win; a party wipe ends the run early.

There is no campaign to name, list or load. **PLAY** opens the one world on this
machine, resumes its save when there is one, and hosts it; **JOIN GAME** puts a
friend in the same town. The world is the lobby, and the portal is the game.

**Windows build:** extract `dist/Blood-Champions-win64.zip` and run **Blood Champions.exe** beside its `.pck`. No Godot installation, import, or network download is needed to play the export. From source, run `Play.cmd`.

**First run:** choose **Play**, visit the Armory to fit your weapon, then press **R** at the blue arch by the fire and select **Enter the Briarwood**. Clear the wave, claim your personal reward chest and take a gate.

After three quiet seconds on the ground, your character lowers their weapon.
Moving or attacking brings it back into play immediately; there's no draw delay.

**To change gear:** walk east from the hearth, between Brann and Vey, into the Armory. Press **R** to fit a weapon in your main hand or a shield in your offhand. With a one-handed main weapon, **Shift+R** at any one-handed weapon stand fits it in the offhand. One personal key unlock covers either hand, even a matching pair.

**Dual wield:** left mouse swings the main weapon; right mouse swings the offhand. Hold either or both to repeat on each weapon's own clock. **With a shield instead**, hold right mouse toward incoming arrows, thrown weapons, or spells to block them. Blocking costs stamina and needs no skill. Bows, staves, and other two-handed weapons leave no offhand free.

**Stamina:** every committed attack costs stamina: daggers **8**, one-handed melee **14**, two-handed melee and physical staff swings **24**, bows/crossbows **12 per arrow**. Either Armory skill costs one basic attack. Spells use their listed ability cost. A triggered technique, shield counter or extra spell pays its own listed cost in addition to the initiating attack or block; unaffordable abilities do not activate. An unaffordable attack waits for stamina to recover, and cancelling a bow draw costs nothing.

**Equip skills on F and G:** press **R** at the teal **Skill Lectern** just inside the Armory on the right. Preview any of the 26 skills, then press **F** or **G** to choose its slot. **Enter** equips on F. Both choices work with any weapon and are saved separately from your Starter Rite. Each has its own cooldown. [Skill guide](docs/special-abilities.html)

Start with **Throw** on F and **Fan of Knives** on G. Try **Ambush** before launching **Big Arrow** from behind, or **Fly** to reach a perch for **Pyromancer**. **Level Up Skill** raises both skills together, up to level 11. [Skill upgrades](docs/upgrade-pool.md#skill-upgrades)

**Bow right-click:** hold to draw and repeat a **three-arrow volley**, costing **36 stamina** before discounts—exactly three single shots. These are basic arrows, not replacement techniques; each deals 80% normal damage under the existing multi-nock rule. Right-click takes priority while both attack buttons are held; left-click keeps ordinary shots and wheel-selected nocks.

**Mouse wheel by weapon:** while drawing a bow, scroll up to nock another arrow (up to four total), or down to remove one. Each extra arrow reduces every arrow's damage by 10%: two arrows deal 90% each, three 80%, four 70%. The shot fans out in an arc and spends the extra nocks; scroll again for the next volley. With dual weapons, scroll down for a one-second melee guard. Scroll up for a **fast stab** with a main-hand dagger, or the same guard with any other main weapon. With a staff, either direction performs a physical overhead swing. With a two-handed melee weapon, either direction performs an overhead for **double damage**; it has no quick stab. One-handed melee keeps wheel-up stab / wheel-down overhead. **Ctrl + wheel** still zooms without attacking.

**1-HP grace:** a hit that leaves you standing at 1 HP or less grants **0.5 seconds of immunity to further damage**, once every **60 seconds per player**. Healing and reviving do not reset that cooldown. This protects against follow-up hits, not a blow that takes you straight to zero.

At **Starter Rites**, press **R** to select a technique for the main weapon. A main-hand attack can trigger its technique. **Dual wielding** replaces the middle choice with **Three Strike**. With a staff, **left click alternates two-handed high and low sweeps at greatsword speed** and **right click casts the selected spell**; hold either to repeat. The wheel keeps the overhead swing. Physical staff swings can also trigger the starter and learned spells, alongside a two-handed melee technique. Shields give no starter. Earned shield techniques roll as counters when the shield blocks a hit, not when you raise it or swing your weapon.

[Watch all ten weapon disciplines in combat](media/weapon-disciplines.mp4) · [Icons and in-game effects](media/weapon-disciplines.webp) · [See a weapon unlock](media/armory-starter-rites.webp)

[Compare strike footwork](media/strike-footwork.mp4).

[Watch the earlier performance comparison](media/ability-performances.mp4) · [Individual films and stills](media/ability-performances/) · [Chapter index and gameplay receipts](media/ability-performances.json). The current set includes twelve new elemental techniques. [Motion and effects briefs](tools/action_direction/briefs.json).

A fresh band has 50 gold for provisions. A linen bandage costs 6; a healing draught costs 25. You can spend leftover gold in town, but **each new run starts with 50 shared gold**.

[Bestiary, Double Jump and optional Greed ledger — live gameplay](media/bestiary-and-compacts.mp4)

[Player hair and beard: matched views before and after](media/hearthstead-groom.webp)

[Watchers: matched portraits and field view before and after](media/watcher-heads.webp)

[Greatsword idle, guard and cut: matched gameplay views](media/greatsword-grip.webp)

[Spellbook footage](media/spellbook.mp4) · [Spell effects before and after](media/spell-schools.webp) · [All fifteen elite attacks](media/elite-encounters.mp4) · [Maw Matriarch birth](media/maw-matriarch.mp4) · [Breakables and field combat](media/field-combat.mp4) · [Run overview](media/gameplay-preview.mp4)

## The loop

```
Hearthstead
  ├─ Armory .............. gear, Skill Lectern, Starter Rites and practice dummies
  ├─ vendors ............. the band's medicine: bandages and healing draughts
  └─ Start Run Portal .... begin level 1

levels 1..9   fight a wave; after the rewards are claimed the board offers the
              next level's portals plus a small shop portal
level 10      BOSS - the faction's boss, and its escort
levels 11..19 repeat in the Cave; level 20 CAVE BOSS
levels 21..29 BLACK SANCTUARY; level 30 FINAL BOSS - claim all rewards for VICTORY
```

The **market** is its own distinct floor and does not count as a level. Taking
the small shop portal at the end of any match opens it without advancing the
level counter. It keeps the identical next-level portals that were randomly
selected before you chose to shop, so buying wares or changing a stat cannot
reroll the way forward. Its stalls, gear counter, training and protected
perimeter stand on fresh ground; it keeps no reward chest.

Defeat the **faction boss** to clear its floor. Its remaining escort and unborn brood leave without paying extra kills. Each player gets a hoard, and the party gets one shared Key chest. Claim **all** the boss rewards to open the next biome at levels 11 and 21. Only the final claim on level 30 wins the run and returns you to Hearthstead.

A cleared level drops a reward chest that keeps the gate's promise: a **chest
surface** and a **tier** were chosen at the gate, and every body takes what that
surface pays. Clearing the first stage of each biome (floors **1** and **11**) also gives each player a common **Damage chest** alongside their opening Ability reward.

| Surface | What it pays |
| --- | --- |
| Weapons | upgrades to the weapon types your hands fit (bow, staff, sword, two-hand, dagger, shield) |
| Damage / Health / Stamina / Speed / Luck / Critical | upgrades that improve that category; a drawback alone does not qualify |
| Ability | learn a compatible automatic ability or raise one you already own for this run |
| Attack | basic attacks: shots, swings, on-hit procs and the marks they leave |
| Key (boss only) | three armory keys per player when anyone opens the shared chest; never a portal reward |
| Gear | choose one of two armor pieces or a ring/amulet. Higher tiers improve the set and add stats. Neither hand changes. |

Stamina chests offer **Deep Reserves** (+10% base maximum stamina), **Stamina
on Kill** and **Victor's Breath** (+20 stamina per kill each). **Efficient Attacks**
and **Efficient Abilities** cut their respective costs by 5% per rank. **Efficient Skill**
subtracts 8 stamina per rank from each skill after discounts, down to zero. **Heavy Skill**
from Damage chests doubles base skill damage at rank one but adds 20% of the base
cooldown per rank. Kill refunds add together but cannot overfill the bar.

A card surface offers up to three eligible rows per body at exactly the promised
category and tier, and the body keeps one. If gear or capped upgrades leave fewer
choices, it offers fewer—not unrelated replacements. Co-op players receive their
own named reward boxes and cannot open another player's box. **A gold arrow marks
your unopened chests in co-op.** The shared boss Key chest has no arrow. A harder gate can
promise a **2X chest** — the same promise twice, so a party of two walks up
to four boxes. Every chest pays gold. The first floor reward chest
revives downed players at half health. When you open a choice chest,
glowing 3D items rise from its lid. Look at one with the crosshair to read its
name and effect, then confirm with **R**, **left click** or **pad A**. Esc/B
leaves the box for later. Only when the party has **claimed all its floor
chests** do exits appear, on trading floors too. Optional enemy loot needn't be
collected. The end of every match reveals its next-level routes beside the small
shop portal. An ordinary combat stage offers three gates promising different
rewards and trials (open, elite or 2X) in the current run biome. A seeded
**50% chance** replaces exactly one with a **Blood Pit** detour; it does not
change your campaign biome. Bosses and transitions between biomes have one
guaranteed gate and never divert you to the Pit. Taking the small shop portal
instead enters the market, whose exits are those same rolled portals.
Taking a gate preserves your current health and fully restores your stamina.
A floating metal emblem in the storm shows the **reward type**. The smaller
seal below it marks the destination. The glow matches the reward,
not rarity: weapons steel-blue, damage red, health green, stamina teal, speed
blue, luck lime, critical pink, ability violet, attack orange, keys gold, gear
ice-blue, hoards salmon, mixed caches lavender and untyped card rewards ivory. The written promise still
names rarity. Elite raises the reward tier. Each **2X** gate names one of
[20 possible challenges](docs/run.md#double-gates) before you enter, from an
extra elite bat in the Cave to explosive rain. It lasts for that floor only. Greed
rows arrive from the boss's hoard and the stall; there is no totem bargain.

**Ability chests** offer up to two level-ups and a new technique when possible.
Look for the purple Ability gate in the first, fourth and seventh fights of each
biome. The first floor of each biome (1, 11 and 21) also offers **Level Up Skill**
in its Damage chest to raise both F and G. At the market, open **Training** to
buy a rank of a compatible skill or item you already have. Each market visit
sells two lessons per player. That's enough to master a starter without drawing
a duplicate. Signed Greed compacts remain one-time deals.

**Gear Stall:** at the market, press **R** at the blue counter to the left
of the main stall. Browse five random pieces of makeshift or leather armor.
Common pieces have two stats; one or two Uncommon pieces have three. Buying
equips the piece. The main stall's **Gear Shop** opens the same shelf. **Re-roll**
refreshes the current shelf for 20 gold, then 40, 80 and so on. Wares and gear
have separate prices per player, reset at each market visit.

**Investing early:** markets reserve space for **Collector's Bounty** (+15%
earned gold per rank) and **Special Delivery** (one extra half-price offer per
rank, starting right away). Deliveries favor copies of your own upgrades. **Ring
of Value** takes another 4% off wares and training per rank, except Greed. Gold
is shared in co-op; offers and lesson limits are personal.

Each biome lasts ten stages. The Forest and Cave rotate layouts without repeats.
At level 21 cross the southern causeway into **Black Sanctuary**, a gilded
pentagram above magma. Its **Caldera Brood** holds the three
wings. Roll across a Brimstone Ram's glowing lane, cut under the slow-turning
embers of an Ashen Gargoyle, and keep off the pools left by Magma Salamanders.
The depth curve is shared by all destinations. Watchers are the yardstick, demons
carry far more pool and a heavier blow between crowds of spawns, and the blood
clones fight with a ranger's kit - a light one on the first levels, the great
blades and plate only once the party is deep enough to answer them. Their brain
is a dial of its own: **six clone tiers** (Very Easy, Easy, Medium, Hard, Very
Hard, Fuck you) in `scripts/clone_ai.gd`, `Hard` by default, each one setting the
swing cadence, the guard share, the reaction, the sidestep, the pace, the turn,
the sight, the bow's lead and the weight of a landed blow - and every body from
**Medium** up rolls one item skill of its own (a double slash, a barrage, a
fireball) and performs it in the fight. You play alone or alongside other humans.
A wipe or victory after the Sanctuary's final reward returns the party to Hearthstead.
Each player gets a local run ledger with the floor, biome, kills, keys earned, purse and personal
depth record. Closing it does not pause the party or pay the rewards again.

## Upgrades, unlocks, keys

- **Upgrades are for the run.** A Luck card can earn follow-up strikes or personal upgrade drops; Rich Ground adds safe relic sites to future combat floors. The market shows both sides of an optional Greed compact before you pay. [Full terms and stacking](docs/upgrade-pool.md).
- **The development Armory starts fully unlocked.** Every weapon and shield is available to new and existing players, including co-op guests, without keys or admin commands. Select a practice piece at its stand; existing keys and purchased rights are preserved.
- **Armory issues are not loot.** Your selected weapons or weapon and shield go into the run. Worn and carried field loot is cleared on returning to town; your practice selections, keys and unlocks are kept. Armor and utility offhands still come from the field. Medicine is **Z** (bandage) or **V** (draught).
- **Press `I` to review your upgrades and gear in the inventory.** **Damage Mods** improve your hits. **Abilities** are techniques, spells, and extra attacks. **Upgrades** cover speed, defense, health, and other bonuses. **Gear** shows what you wear and what you carry. The selected item's full description and available actions are on the right.
  Gear chests raise three items above the lid; choose one with **R**, **left click** or **pad A**. Gear you choose or pick up equips immediately. Anything you own that it replaces drops to the ground. To swap without dropping gear, use **Equip** or **Replace** on a carried item in **Gear**. **Right-click an item** or choose **Drop** to leave one transferable item or rank on the ground. Armory issues, the free starter rank and bound Greed rewards cannot be traded this way.
- **Sell loose loot:** close inventory, stand near a drop and **hold X** for 0.8 seconds. Aim to pick one piece out of a pile. Release early to cancel. Gear, items, upgrades and ability ranks pay the same gold for the same rarity and current floor: 25% of shop list price, straight into the shared purse. No shop visit needed.
- **Gear has its own stats, not upgrade ranks.** Gloves and rings add base damage, boots add speed, and leg armor adds stamina plus an attack bonus. Look for **Stampede** to hit harder while moving or **Last Stand** to fight below half life. [Slot bonuses and rolls](docs/run.md#the-gear-chests-armour) apply only while worn.
- **Boss Key chests still bank keys.** Each of the three bosses leaves three keys per player, kept through a wipe or victory. The development build does not charge keys for Armory access. Elites pay gold, not keys.
- **Abilities are run rewards.** An Ability chest offers up to three choices that fit your current weapon class and gear, including explicitly universal abilities. Choose a new ability or rank up an existing one. At its rank cap it is no longer offered. A short eligible pool stays short. Shop upgrades also respect your equipped kit.
- **Techniques trigger in combat.** Each committed main-hand swing or shot can trigger a weapon technique. Each successful shield block can trigger a learned shield counter. At most one melee technique wins each roll: highest rank first, then catalog order. A staff's right-click cast guarantees its selected spell starter. Physical swings roll spell starters instead. Other successful spells fire alongside either attack without replacing the swing. Staves qualify for two-handed melee and spell upgrades. The HUD and inventory show current chance and power. Run ranks reset in town.
  A rank-1 performed technique has a 15% roll and 1× power. Rank 10 gives a double step: ordinary techniques reach 23% and 2× power, high-output attacks 23% and 1.7×. Starter spells reach 2.5× power with an 18% swing chance.
- At a chest, aim at an offer and confirm with **R**, **left click** or **pad A**. **Esc** or **pad B** leaves it unspent.
- **Arrows are unlimited.** There is no quiver to buy, count or empty; a bow is
  never refused. The ranger keeps the bow up between shots, reaching back to
  the quiver and bringing the next arrow to the string. Magical Nock skips the reach.
  Arrow skills leave short streaks along the actual shafts’ paths, including
  each arrow in a fan. Both crossbows fire at full power on click. Hold to fire
  again after each reload. The Heavy Crossbow hits for 90 base damage at 200 m/s;
  the Automatic Crossbow trades power for a much shorter reload.
  [When an arrow lodges in a fighter](media/arrow-embedding.webp), its tip sits inside the struck garment and
  follows that bone through turns and crouches. Co-op guests receive that socket;
  they do not roll a second hit.
- **Staff bolts fly along the reticle line.** The shot leaves the posed staff
  head at its own speed. If that head crosses a wall, the bolt strikes the near
  face; a held Fire Ray stops there too. A pierce makes a short chip rather
  than sounding like another explosion.
  [Watch and hear the four projectile spells](media/staff-casts.mp4).
  Right-click casts work even at close range; left-click and wheel attacks strike with the staff itself.
- **Build around an element.** Basic hits are Physical. Skills have their own elements. Poison slows, Burn deals the most damage over time, Cold exposes enemies to all damage and can freeze them, and Bleed exposes them to physical damage. Look below an enemy's health bar for stacks. Damage chests offer elemental oils and **Lingering Pain** (+15% damage over time per rank). [Stacking and combinations](docs/run.md#elemental-hits).
- **Every skill is drawn twice.** Each combat skill and both medicines
  has its own icon in `assets/ui/abilities/` and a visible cue in the world. Cinder Lance draws molten
  glass into a single point; Grave Bloom opens a waxy trumpet on the struck
  surface; a shield bash fractures from the face of the board. Upgrade procs
  still draw their own consequences, tinted by rarity. See the [live capture
  cases](docs/vfx.md#staff-and-ward-schools).

## The three biomes and the Blood Pit

| Island | Art | Faction | Bodies |
| --- | --- | --- | --- |
| **The Briarwood** | Wind through layered groves, meadow trails and mossy outcrops | Watchers | hollow runts, wardens, high wardens with bows (casting a random fire rite from level 2), and from level 5 a dedicated caster |
| **The Hollow Beneath** | Five vaulted chambers with tunnels, dripstone and luminous fungus | Demons | spawn, hell goats, succubi, beasts, gargoyles, screech bats, ocular spiders |
| **Black Sanctuary** | Obsidian causeway, a central pentagram and three wings above lava | Caldera Brood | Brimstone Rams, Ashen Gargoyles, Magma Salamanders |
| **The Blood Pit** | Ember-lit colonnade, gibbets, cages and an outer bank of slag | Blood Clones | ranger clones, warden archers |

All four destinations also field **Blood Spawn**. The Gullet is nearly all mouth;
the Hook has one clawed arm; the Strider runs on four extra legs; the Crown
has three reaching claws. A gold, swollen sac marks a volatile individual
in any of the four forms. They charge directly at the band. Strafe clear of a bite
after it commits, or lure a volatile into a pack: when its warning ring runs
out, the blast hurts *every* exposed faction within reach. Killing it during
the fuse prevents the blast. Hearthstead itself does not hatch a brood.
Blocked followers look for an open flank instead of pushing straight into the
spawn ahead. Slow bodies pursue at 4.225 m/s and fast ones at 6.825 m/s before
level tuning. Their walk/run animation retains its 40% playback rate;
attack windows and charge distance are unchanged.

The ordinary bite alternates with a form-specific attack: the Gullet bucks
forward, the Hook cuts inward, the Strider rakes sideways, and the Crown
drops its dorsal hook. Watch the load rather than the colour: the fast and
slow variants use the same contact cues at different tempos.

Faction elites are **30% larger**, move **12% faster**, have **90% more health**
and deal **35% more damage** with their basic attacks than their ordinary
counterparts on the same floor. Each gets three of its faction's five major
spells. Look for the gaps in radial beams, wait for the suspended ice shards
to aim before strafing, and leave the patch when a black acid cloud forms.
Bosses get the full five-spell book. Elite and boss windups are shorter: once a spell launches, its caster can chase and attack while the effect runs its full course. The [encounter guide](docs/run.md#elite-encounters)
lists all fifteen attacks and how to avoid them.

On selected combat floors and boss floors, the **Maw Matriarch** opens her
mouth and delivers **up to ten small Blood Spawn**. They crawl out as living enemies;
killing her during the delivery stops the ones that haven't emerged.

**Breakables are part of combat.** A powder keg deals 35 base damage to nearby
enemies and 16 to party members, including its breaker. Walls block the blast; nearby kegs can chain.
Each combat floor has a flat **25% chance** of one well, equally likely to restore
health or stamina; Rich Ground does not add extra wells. Break the well to release
its pulse, or crack the guild coffer for party gold. The violet **breach seal** is not an exit: breaking it
during combat calls a cluster of the island's elites, which count toward the
clear. Leaving scenery intact never blocks the rewards.

**The market (after any cleared match)** has **1–4 breakable health fountains** near the stalls. Break one to restore 35 HP to each nearby player within 4 m.

The Forest fields watchers, the Cave fields demons, and an optional Blood Pit
combat detour fields clones without changing biome progression. **Levels 1–4**
use half the normal population, **levels 5–10** use a quarter, and the Cave
returns to normal at level 11. This scales the enemies around the boss, not the
boss itself. Forest spiders petrify you for **0.5 seconds** instead of 1.25.

Each additional player adds **50% more enemies, 50% more enemy health and 25%
more enemy damage** relative to solo play. Enemy counts vary with the mix of
monsters and guaranteed encounters. With three players, for example, the wave
budget and monster health double, while monster damage increases by 50%.

Hollow fights start with at most one bat or adult spider alongside the opening
ground troops. In solo play, the next enemy arrives after five seconds, then
one every 2.5 seconds while you fight. Enemies keep arriving whether or not
you kill the earlier ones. The total roster is unchanged.

Blood Pit clones arrive one at a time: the first after five seconds,
then 4.5, four, 3.5, three, 2.5, two, 1.6,
1.1 and 0.5 seconds, with any deeper queue at the half-second tail. A field
with nothing on it pulls the next body in immediately.

Forest and Cave each draw from [five layouts](docs/run.md#arena-ground-and-biome-dressing).
Visit all five before the next set begins. Neither Black Sanctuary nor a Blood
Pit detour spends a layout. Rock banks guard the rotating layouts. The Blood Pit
still has a walkable warning band: heed `RETURN TO THE FIGHT` within six seconds
or return to the middle at a cost of 30% of your remaining life.

## Controls

| Input | In the town / the run |
| --- | --- |
| `WASD`, mouse | walk and look |
| `Shift` | sprint |
| Hold `Q` or `E` | strafe left (`Q`) or right (`E`) relative to the camera. Keep holding to keep moving. |
| `Space` | jump; press again in midair for a second jump. Hold a `WASD` direction to launch that way, or release the movement keys to jump straight up. Landing restores your air jumps. |
| `Shift` + `Space` | roll on the ground; in midair, use an available air jump instead. |
| Hold `Q` or `E`, then press `Shift` + `Space` | dive left (`Q`) or right (`E`) on the ground to dodge a projectile. Keep the strafe key held as you press the combo. |
| `C` | toggle crouch; press while sprinting to slide |
| `Z` | bandage |
| `V` | healing potion |
| Hold left click | repeat melee swings (including staves) or ranged shots. Bows auto-release at full draw; release earlier for a partial shot. Crossbows fire immediately and repeat after reloading. |
| Shift + hold left click | the shortsword keeps alternating right and left cuts, even while sprinting. Other single-wielded one-handed blades use rising returns; two-handed melee weapons use hewing cuts. |
| Right click | hold for three-arrow bow volleys (3x stamina), cast with a staff (hold to repeat), swing an offhand weapon, guard, or quick-loot the ground; in the inventory, drop the clicked transferable item |
| `R` | interact or select: use a pedestal, gate, chest or shop; hold near a downed ally to revive |
| `F` | skill 1 (Throw by default) |
| `G` | skill 2 (Fan of Knives by default); with Grapple Hook on either slot, hold to cling and release to launch |
| `Middle Click` / `B` | drop a 3D world ping visible to all teammates (marks threats, loot, or ground) |
| `X` | tap to swap shoulders, hold to sell one loose drop, or cancel an active co-op gate countdown |
| `K` | collect the selected piece into your personal pack |
| `I` | inspect, equip, replace or drop items from your inventory |
| `ESC` | close the open window, then the menu |
| `F9` | Admin console (host only). In **Gear**, click a piece to equip it or choose **Equip Set** for a full armor set. Drag the figure to inspect it. In **Bestiary**, choose a creature, a living player's body, rank and count, then **Spawn Practice Threats**. |
| `F12` | performance overlay |

Crouch during a sprint to slide. A slope changes the distance, not the slide's
duration: uphill costs momentum, and downhill carries it farther. A wall or an
open ledge ends the slide. Under a low overhang the body stays crouched until
the standing capsule fits; at a tight corner the shoulder camera pulls in as
soon as its near plane would clip, then eases back out.

## Running it

Windows, from the repository root:

```powershell
Setup.cmd     # once: fetches the pinned Godot 4.7.2 runtime into .runtime/
Play.cmd      # opens the game
```

`Play.cmd` imports the project first, then launches it. A machine that has never
played gets a fresh world; `PLAY` makes its one save slot and seeds the starter
band. Later `PLAY` presses resume that world.

To rebuild the portable game, use Python 3.11+ and run `python tools/build_windows.py --fetch-templates`. The first build fetches the [official Godot 4.7.2 templates](https://github.com/godotengine/godot-builds/releases/tag/4.7.2-stable) and checks their SHA-512. With the matching templates already installed, omit the switch; for an offline build use `--template-pack path/to/Godot_v4.7.2-stable_export_templates.tpz`. The build imports only the runtime tree into a fresh cache and writes the executable, resource pack, game/asset/engine notices and shareable zip under `dist/`.

A save is a **sealed container**, not a text file: the warband, the purse, the
player's ledger and the campaign index all go through `scripts/save_file.gd` -
magic `BCSV`, a HMAC-SHA256 counter-mode keystream over a binary payload, and an
HMAC tail over the nonce and the ciphertext. Editing one in Notepad or a hex
editor is refused rather than loaded (`problem = "tampered"`), so a rewritten
purse or key count is not a win. Settings are not sealed and stay editable.

Settings are remembered per machine and shared by every world: the mix lives in
`user://audio_settings.json` and the display mode in `user://settings.json`
(see [docs/settings.md](docs/settings.md)). The title's Escape window and the
campaign's quick menu offer the same SOUND, DISPLAY and KEYS controls.

Several instances can share one desktop. The pointer is captured only after a
click in the window that is in front, and released on focus loss or `Esc`
(`scripts/pointer_gate.gd`), so an instance that merely comes up never moves the
cursor. A run that must never touch the mouse at all - an automated check beside
someone working - is launched with `Play.cmd -- --no-mouse-capture` (or
`IRONWOOD_MOUSE_CAPTURE=0`).

## Multiplayer

One player hosts; friends join the host's world and spawn in the same town. The
host owns the seed, the levels, the mobs and the reward rolls; guests send
actions and receive the host's resulting movement, attacks, rewards and equipment.
Every player has the full practice Armory from the start in this development
build. Personal keys, purchased rights and chosen starter techniques remain separate.

Use the **same game build** on the host and every guest. Joining checks that both games agree on player data and gear bonuses. If you see **Version mismatch**, update both games to the same build and restart them.

Set your name and UDP port on the title screen before pressing **PLAY**. Your portrait uses that name even when you resume an existing world. To join a friend, paste `host:port` / `[ipv6]:port` into **JOIN GAME**. While hosting, open **Esc** to copy your detected Tailscale/UPnP/LAN join address, switch room privacy (**Open**, **Solo (Locked)**, or **Password**), inspect guest ping/loss, or kick a player. Automatic **UPnP** UDP forwarding runs in the background when supported by your router; for Tailscale play on Windows, double-click **`Allow Tailscale Host.cmd`** beside `Blood Champions.exe` to configure Windows Firewall automatically.

Guest movement and basic combat (swings, guards, bow draws, crossbow bursts, staff casts, throws) predict locally on Frame 0 while the host remains authoritative. Each input packet names the body it was meant for and repeats unacknowledged frames, and time-critical combat receipts, enemy telegraphs, VFX, and state streams travel on separate ENet channels to eliminate head-of-line blocking.

**One human, one character.** Playing alone fields just your character. Returning guests are recognized by their local game profile, not just their display name. If a guest disconnects mid-run and rejoins the same run, their character's run build (weapon, mods, abilities, and armor) is restored automatically. Two guests on different profiles can both be named Ranger and reconnect in either order. Keep your local game data to retain that identity. Neither player can drive the other's body or claim their chest.

A guest still loading a floor cannot be targeted or hurt there, and never causes a false wipe if other teammates go down while they mount the island. In co-op, pressing **R** at a portal starts a 5-second cancelable ready-check countdown (`R` to ready up immediately, `X` to cancel), and the HUD displays a live **Party Status** panel with off-screen directional arrows pointing to any downed ally. Press **Middle Click** or **`B`** to place a 3D world ping for your party.

The run is host-authoritative: any player can start or ready up on a gate vote while the host runs the floor transition. The town is the
lobby and a party may fight in it, so the square keeps its own: a body knocked
down on town ground is not finished, does not bleed out, and stands back up when
the clock runs out - or after the other soul's five seconds - for host and guest
alike. On the island a downed body waits for the level's chest, and a soul whose
character has fallen watches the party until the run is over.

## Verifying

```powershell
.runtime/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path . `
  --script tests/roguelite_regression.gd
```

Run the headless attack matrix separately from campaign progression:

```powershell
python tools/run_tests.py --attacks
```

This exercises the ability catalog through real combat, projectile collision and
damage paths, plus repeat-proc eligibility, interactions and recursion guards.
Random branches use deterministic seeds and attacks use simulated clocks.
Failures name the ability or interaction; rerun one regression with `--only NAME`.


`tests/roguelite_regression.gd` covers the player ledger (zero-key access to every
practice piece, existing purchased rights and key preservation), the armory,
the stacking curves, the town's two run fixtures, a full level clear, the chest's revive, the upgrade draft, the
per-soul chest and its owner, the gate contracts and their trials, the typed
chest and its three offers, the 2X promise under one player and under two, the
uncounted market with the same next-level portals, the Forest boss and its Cave
transition, and closing back onto the square. `tests/biome_progression_regression.gd` plays the
full thirty-stage clear/claim/travel lifecycle with two reward owners, guest
state, seeded Blood Pit frequency, promised reward hues and final victory.

Run both regression sets (including the two-process co-op checks) with:

```powershell
python tools/run_tests.py --all
```

For level art review, run `python tools/arena_lookbook.py` with Pillow and a
display. It uses a temporary profile to photograph levels 1–30 and the Blood Pit.
Each `.runtime/arena-lookbook/` take includes gameplay frames, ground and skyline
views, motion samples, contact sheets and a seed/instance manifest.

For visual verification, `python tools/armory_rehearsal.py` exercises equipped weapons at both roster height extremes. `python tools/creature_rehearsal.py` exercises the Bestiary's selectable ID/rank combinations. Both save poses, paid-contact samples and host/replica frames under `.runtime/`; use `--metrics-only` (armory) or `--headless` (creatures) to skip the images.

For hair and beard review, `python tools/groom_lookbook.py` captures the dressed heads from the front, three-quarter and rear, plus a head turn, a reversed key light, a helmet and the HUD bust. `--all-fits` covers every shipped face/beard pairing; the shorter default covers every cut and beard. To compare revisions, first capture the old exported game with `--pack PATH_TO_PCK`, then run the imported project with `--compare PATH_TO_OLD_TAKE`. Both runs use disposable profiles; full-resolution images, labeled sheets and the identity manifest stay in `.runtime/groom/`.

### Frame pacing and throughput

**F12** shows mean FPS and frame time, P50/P95/P99, the slowest frame, and how
many of the last 240 frames missed the 60 and 30 Hz budgets. The call tree and
renderer counters cover the shorter refresh interval. Close F12 for normal play.

For **a single bad combat frame**, use the cold-cast gate rather than average FPS:

```powershell
python tools/cast_hitch.py --skills fireball fire_ray piercing_shot quick_cut
```

Each skill gets a fresh process and disposable saves. The replay presses **Play** on the
first title draw, seats the host, and measures a real weapon attack into a live body at
60 Hz, from the frame before the press through a second after the last hit or recovery.
It repeats when the skill is ready. A missed hit, missing cue, or **any** cast frame over
25 ms fails. `--baseline PATH` compares an imported project or PCK with the same driver;
`--out DIR` keeps ordered timings, worst phase, damage, idle reference and Play-to-world
time. First cast means first in the process, not a reset of the OS or driver disk cache.
Use `--phases` in a separate diagnostic replay to distinguish physics work,
cue calls, idle work and renderer submission within a slow interval.

Two other replays separate steady play from loading a different floor:

```powershell
python tools/benchmark.py --via-play --runs 1 --hitch-ms 33.33 --output .runtime/playing.json
python tools/benchmark.py --gates --runs 1 --hitch-ms 33.33 --output .runtime/gates.json
```

The first checks every measured frame in four areas. The second times the actual
start portal, successive fresh stages, biome transition, Pit gate and return to town. It gates
**both** the slowest frame through activation and the slowest frame after it, not
just how quickly the button returned. Use `--scopes` separately for diagnosis.
Run wall-time tests serially on a quiet display; raw intervals are machine-specific.

The town buildings and armory goods keep their finished meshes in the export. After
changing their recipes, run `tools/bake_town_buildings.gd` and `tools/bake_armory_goods.gd`
with `Godot --headless --path . --script res://tools/<baker>.gd`. Cast art and fitted
hit surfaces have separate [bake commands](docs/vfx.md#2-the-painted-effects-textures).

To compare builds, use the **same machine, window size, engine and display
driver**. Import each project first, then run the same harness on both:

```powershell
python tools/benchmark.py --output .runtime/before.json
# After the change:
python tools/benchmark.py --output .runtime/after.json --compare .runtime/before.json
```

Use `--pack "path/to/Blood Champions.pck"` instead of `--project` to measure
an exported build. It runs in an empty project directory; each replay records
the SHA-256 of the pack it measured.

This opens the real town, Briarwood, Hollow and Blood Pit at 1280×800. Each
replay uses the same seed, camera pan and timed staff inputs, 150 warm-up ticks
and 480 measured ticks per scene. Physics stays at 60 Hz; only presentation is
uncapped. The benchmark uses disposable saves and never captures the pointer.
The comparison requires **at least 1.8× median FPS in every scene** and no
regression in median P99 frame time across the three replays. Raw reference
measurements are in `tools/benchmarks/`; they are not hardware-independent FPS
targets. Use `--scopes` separately for diagnosis, or `--captures DIR` for an
untimed PNG of each scene.

For a freeze on entry rather than a low average FPS, add `--activation` to
**both** runs. The separate `activation` report times synchronous setup and
the complete first visible frame for town, the opening run, the Hollow, and
the Pit. The first frame **includes** setup; don't add the two. Ordered wall
times and the worst subsequent warm-up frame are retained, even for a spike
too rare to move P99. This replay enters the world directly, not via Play:
it does not include time spent loading or pre-rendering effects on the title.

On the GTX 1080 / Ryzen 9 9950X at 1280×800, the median first rendered
frame across three fresh-process `--activation` replays changed as follows:

| Entry | Before | After |
| --- | ---: | ---: |
| Hearthstead (direct world boot) | 5,189 ms | 5,020 ms |
| Briarwood | 513 ms | 276 ms |
| Hollow | 1,037 ms | 526 ms |
| Blood Pit | 152 ms | 149 ms |

[Raw before](tools/benchmarks/gtx1080-entry-before.json) · [Raw after](tools/benchmarks/gtx1080-entry-after.json).
These are transition improvements, not a blanket FPS gain: warm Hollow P99
went from 5.37 to 6.23 ms, and the Pit's adaptive crowd varied between runs.
The normal title also starts reading Hearthstead after its first draw and
keeps Play/Join cancelable during the read. World instantiation still takes
place on the main thread.

The staff pass also measured resource allocation independently of FPS. Building
Hearthstead retained 3,113 village source meshes before and 12 after: sized
rods and hoops now live only as long as the structure being assembled. A batch
of 180 spark, flame and smoke emitters apiece used 540 quad meshes and 540
materials before; it now uses three of each, with independent tint and scale.
Across three matched 1280×800 faction replays against `36331df134`, median
FPS changed by −1.4% to +0.7% depending on the area; this was a reduction in
allocation, not a general FPS gain. [Checkpoint replays](tools/benchmarks/gtx1080-staff-flow-before.json) · [Updated replays](tools/benchmarks/gtx1080-staff-flow-after.json).

The original GTX 1080 / Ryzen 9 9950X workload, with the same faction counts
before and after, improved **1.82× in town, 2.77× in the Briarwood, 1.91× in
the Hollow and 1.99× in the Pit**. Median P99 improved in all four areas.
`gtx1080-before.json` and `gtx1080-after.json` are this historical pair.
To repeat the original faction load against the baseline, add `--workload faction`:
the harness excludes the later horde and destructibles, not faction fighters or
their attacks. The normal `game` replay keeps everything. Do not interpret
the bigger encounter as a matched speedup. These figures cover warm rendered
frames, not first load, network latency or minimum hardware.

The same desktop replayed the original game (`4618de2`) and the Windows pack
with the revised collision, camera and spell effects:

| Area | Median FPS, before → after | Throughput | P99 frame time, before → after |
| --- | ---: | ---: | ---: |
| Hearthstead | 463 → 844 | 1.82× | 4.28 → 2.22 ms |
| Briarwood | 302 → 984 | 3.26× | 7.13 → 2.09 ms |
| Hollow | 400 → 893 | 2.23× | 6.78 → 2.83 ms |
| Blood Pit | 467 → 1,126 | 2.41× | 5.86 → 1.88 ms |

Raw [original](tools/benchmarks/gtx1080-volume-before.json), [pre-physics checkpoint](tools/benchmarks/gtx1080-volume.json)
and [updated Windows pack](tools/benchmarks/gtx1080-kinetics.json) replays.
In Hearthstead the ground collider is unchanged. Smaller render tiles limit which ground is
lit by each lantern, and triangles wholly beneath the opaque paving aren't
drawn a second time.

The run uses the [Blender arena workflow](docs/run.md#rebuilding-the-layouts).
Rebuild the floating portal emblems and their storm texture with
`python tools/build_portal_seals.py` (Blender 5.1, NumPy and Pillow), then
reimport the project in Godot. Set `IRONWOOD_BLENDER` for a custom Blender path.

The following tools are only for the separate Weeping Hollow room library,
not the run's five cave maps. After changing that library's plan or cave recipe,
regenerate in order with the imported project:

```
Godot --headless --path . --script res://tools/bake_cave_floors.gd
Godot --headless --path . --script res://tools/bake_cave_plan.gd
Godot --headless --path . --script res://tools/bake_cave_stands.gd
```

Append `-- --check` to compare each artifact with its recipe without writing
it. The stand comparison includes dense poses, sparse vertex/LOD buffers and
the posts and drip tips from the same growth stream.

## License

See [LICENSE.md](LICENSE.md).
