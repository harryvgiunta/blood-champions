# Blood Champions

A wave-based action roguelite on the Ironwood engine. You spawn into the walled
town of Hearthstead, kit up inside the Armory, and step through the Start Run
Portal into a twenty-stage run: **Forest (1–10), then Cave (11–20)**. Each biome
ends with a boss whose keys open the armory. Claim every final boss reward to
win; a party wipe ends the run early.

There is no campaign to name, list or load. **PLAY** opens the one world on this
machine, resumes its save when there is one, and hosts it; **JOIN GAME** puts a
friend in the same town. The world is the lobby, and the portal is the game.

**Windows build:** extract `dist/Blood-Champions-win64.zip` and run **Blood Champions.exe** beside its `.pck`. No Godot installation, import, or network download is needed to play the export. From source, run `Play.cmd`.

**First run:** choose **Play**, walk to the blue arch by the fire, press **G**, then select **Enter the Briarwood**. The bow and hatchet are already equipped; **Tab** swaps them. Clear the first wave, claim your skill from the chest, then take a gate.

After three quiet seconds on the ground, your character lowers their weapon.
Moving or attacking brings it back into play immediately; there's no draw delay.

**To change gear:** walk east from the hearth, between Brann and Vey, into the Armory. A cloudy plasma field covers each weapon your personal ledger hasn’t unlocked. Press **G** at its stand to pay the listed key price and equip it; the field lifts. Open weapons cost no keys to equip.

Either set can hold any unlocked weapon. Equipping in town replaces **the weapon in hand**, not the one in the other set. To carry a bow and a staff from the starter kit, leave the bow in Set 1, press **Tab** to raise the hatchet, then equip the staff. **Choose your weapons before leaving town:** markets and shops no longer offer replacements. Tab still switches between the two sets you brought.

**To dual-wield:** at a one-handed weapon stand, press **G** to equip the **main hand** or **Shift+G** to equip the **off-hand**. Mix one-handed weapons or equip the same weapon in both hands. If the raised set needs two hands, off-hand selection raises the other compatible set; if both sets need two hands, equip a one-hander first. The pair travels into the run together and **Tab** swaps the whole set.

**To change your starter:** wield the weapon and walk to **Starter Rites** at the back of the Armory. Cyan and amber offer the family's default and alternate; the **amethyst DISCIPLINE** pedestal offers a technique for the weapon itself. A longbow gets Heron Flight; a crossbow gets Belfry Bolt. Press **G** to choose for free. The crowned technique goes on your bar. A fitted shield has its own three choices. Each mercenary remembers the pick for each weapon.

[Watch all ten weapon disciplines in combat](media/weapon-disciplines.mp4) · [Icons and in-game effects](media/weapon-disciplines.webp) · [See a weapon unlock](media/armory-starter-rites.webp)

[Compare the old and new strike footwork](media/strike-footwork.mp4) · [Head clearance during moving, rolling and dual-wielded chops](media/overhead-clearance.webp)

[Watch the rebuilt performances against the previous edition](media/ability-performances.mp4) · [Individual films and stills](media/ability-performances/) · [Chapter index and gameplay receipts](media/ability-performances.json). Each of the 52 combat skills has its own body performance, as do both medicines and the ordinary greatsword overhead. [Motion and effects briefs](tools/action_direction/briefs.json).

A fresh band has 50 gold for provisions. A linen bandage costs 6; a healing draught costs 25. Existing saves keep their balance.

[Walk through the Armory, equip a greatsword, strike a dummy and see a mercenary revive the player](media/hearthstead-armory.mp4)

[Bestiary, Double Jump and optional Greed ledger — live gameplay](media/bestiary-and-compacts.mp4)

[Player hair and beard: matched views before and after](media/hearthstead-groom.webp)

[Watchers: matched portraits and field view before and after](media/watcher-heads.webp)

[Greatsword idle, guard and cut: matched gameplay views](media/greatsword-grip.webp)

[Spellbook footage](media/spellbook.mp4) · [Spell effects before and after](media/spell-schools.webp) · [All fifteen elite attacks](media/elite-encounters.mp4) · [Maw Matriarch birth](media/maw-matriarch.mp4) · [Breakables and field combat](media/field-combat.mp4) · [Run overview](media/gameplay-preview.mp4)

## The loop

```
Hearthstead
  ├─ Armory .............. gear, Starter Rites, ability lectern and practice dummies
  ├─ vendors ............. the band's medicine: bandages and healing draughts
  └─ Start Run Portal .... begin level 1

levels 1..5   fight a wave
level  6      MARKET LEVEL - the stalls and gates are safe; Blood Spawn hunt
              around the perimeter
levels 7..8   fight a wave
level  9      SHOP LEVEL - a protected stall, a reward chest and the
              travelling armorer stand together; the gates lead to the boss
level 10      BOSS - the faction's boss, and its escort
levels 11..20 repeat the cadence in the Cave; claim the level-20 hoard for VICTORY
```

On a boss floor, defeat the **faction boss** to clear the encounter. Its remaining escort and unborn brood leave without paying extra kills. Each player's keys are banked immediately. Claim **all** the Forest boss rewards to reveal **one Cave transition portal**; claim all the Cave boss rewards to win and return to Hearthstead. There is no level 21.

A cleared level drops a reward chest that keeps the gate's promise: a **chest
surface** and a **tier** were chosen at the gate, and every body takes what that
surface pays.

| Surface | What it pays |
| --- | --- |
| Weapons | upgrades to the weapon types your hands fit (bow, staff, sword, two-hand, dagger, shield) |
| Damage / Health / Stamina / Speed / Luck / Critical | any upgrade that acts on that, whatever its family |
| Ability | **a skill**: three offered from what this run has not opened, one kept for the run - and the first chest of every island is one |
| Attack | basic attacks: shots, swings, on-hit procs and the marks they leave |
| Key | a key, a tier a chest, and the rack spends them |
| Gear | armour: a piece a tier, off a set floor the tier raises |

A card surface lays out three rows a body from that surface at exactly the
promised tier, and the body keeps one. **Every chest is stood for one soul**: a
co-op level stands a box a player, each with that player's name on its plate and
its own three cards, and nobody can open anybody else's. A harder gate can
promise a **2X chest** - the same promise twice, so a party of two under a swarm
gate walks up to four boxes. Every chest pays gold. The chest is the run's only
growth surface: there is no separate upgrade node, and an AI squadmate takes one
of its cards at random off the host the moment the level clears. Opening the
first reward chest revives downed players at half health. When you open a choice chest,
glowing 3D items rise from its lid. Look at one with the crosshair to read its
name and effect, then confirm with **G**, **left click** or **pad A**. Esc/B
leaves the box for later. Only when the party has **claimed all its floor
chests** do exits appear, on trading floors too. Optional enemy loot needn't be
collected. Before a combat stage, three gates promise different rewards and
trials (open, elite or swarm) in the current run biome. A seeded **50% chance**
replaces exactly one with a **Blood Pit** detour; it does not change your Forest
or Cave progress. Markets, shops and bosses have **one current-biome gate**;
the Forest-to-Cave transition is also a single gate and never a Blood Pit.
Portal frames show the destination, while their glow shows the **reward type**,
not rarity: weapons steel-blue, damage red, health green, stamina teal, speed
blue, luck lime, critical pink, ability violet, attack orange, keys gold, gear
ice-blue, hoards salmon, mixed caches lavender and untyped card rewards ivory. The written promise still
names rarity. Elite raises the reward tier and swarm doubles the box. Greed
rows arrive from the boss's hoard and the stall; there is no totem bargain.

Every wave is a level. The wood and the caves stand their whole wave on the map
the level opens - every body of it, spread across the ground - so the level is
cleared by sweeping the map; the pit keeps a queue and feeds its duellists in
one at a time. Each biome is ten stages; **every stage rebuilds the ground**,
choosing from five layouts without repeating that biome's previous shape.
The depth curve is shared by all destinations. Watchers are the yardstick, demons
carry far more pool and a heavier blow between crowds of spawns, and the blood
clones fight with a ranger's kit - a light one on the first levels, the great
blades and plate only once the party is deep enough to answer them. Their brain
is a dial of its own: **six clone tiers** (Very Easy, Easy, Medium, Hard, Very
Hard, Fuck you) in `scripts/clone_ai.gd`, `Hard` by default, each one setting the
swing cadence, the guard share, the reaction, the sidestep, the pace, the turn,
the sight, the bow's lead and the weight of a landed blow - and every body from
**Medium** up rolls one item skill of its own (a double slash, a barrage, a
fireball) and performs it in the fight. The band's own AI allies are on the same
table: `SquadDrive` fights on the `Hard` rung, so a hired body and a blood clone
are one duellist in two colours. Every market and shop level also stands a
**recruiter**: three bodies for sale - a ranged archer, a tank and a melee body,
re-rolled per level, kit and all - bought for gold, sworn in the gear the board
sold them and with one rolled skill. A bought body spends no place in the
deployment cap, adds nothing to the waves' pools, cannot be re-dressed, and does
not come back when it falls: ten seconds on its chest to be picked up, a second
blow or the clock ending it for good, and the kit it was sold in leaving the field
with it. **Hearthstead stands the same desk**, at level one:
three bodies in rung-0 kit (a twig bow, makeshift steel, bark and rags), bought
whole and locked whole, on the same card and the same one rolled skill. A town
oath is not a run's hire, though - it takes a place on the field and goes down on
its chest like any other name - and neither comes back once the ten seconds run
out: the man is gone and the desk is the way to field another. A sworn body's kit
is the band's, so it falls where he fell and is only a walk back to the corpse
away; nothing but a better hire ever changes the kit a body was sworn in. A wipe
or victory after the Cave's final reward returns the party to Hearthstead.
Each player gets a local run ledger with the floor, biome, kills, keys earned, purse and personal
depth record. Closing it does not pause the party or pay the rewards again.

A living free mercenary can now pick up a downed player, including a co-op guest. The merc must reach the body and hold the five-second rescue. A wall, a hit on the rescuer or an immediate threat interrupts it; a distant enemy no longer prevents the attempt.

## Upgrades, unlocks, keys

- **Upgrades are for the run.** There are 191 rows: 150 ready for ordinary selection, ten opt-in Greed compacts, and 31 unfinished designs excluded from play. A **Luck** card can earn follow-up strikes or personal upgrade drops; **Rich Ground** adds safe relic sites to future combat floors. Markets and shops show both sides of a compact before you pay. [Full terms and stacking](docs/upgrade-pool.md).
- **Weapon unlocks belong to the player.** The Armory displays locked weapons as well as open ones. Its label shows the key price before you select a locked piece. Pay once: the unlock survives a wipe, a reload, and a fresh band. Selecting an open weapon equips it without another key payment. The war bow, makeshift hatchet, ember staff and ironwood shiv start open.
  Armor and offhands have their own plinths; the band can buy an unowned wearable with gold. Supplies use the medicine economy; a trophy is a specimen, not an equippable weapon. Medicine is **Z** (bandage) or **V** (draught). **What the body wears is what the run carries.** The portal takes both weapon sets and the body's armor. Nothing is invented: a
  weapon sitting in the stash that the player never wears is never carried.
- **The stash is a run's bag, not a town hoard.** The square hands over no
  spares and no counter fills one, so a fresh warband's collective stash is
  empty: it holds only what a body picked up off the ground during play - a
  dropped blade, a corpse's kit. The character screen (`I`) is four pages over
  one body: **GEAR** is the portrait, the seven worn slots and the body's own
  numbers (with the band's medicine counted beside them) - clicking a slot lists
  the pieces the warband owns for it and puts one on, never taking one off, and a
  right-click's menu is where a piece is sold; **INVENTORY** is the stash as a
  grid of the game's own rendered item icons, with a hover card that says what a
  piece is; **SKILLS** is the bar and the book; **UPGRADES** is the whole upgrade
  pool, family by family, with what every row does and what the run has taken of
  it. Seven worn slots carry the kit:
  head, chest, hands, legs, feet, main hand and off hand. There is no neck and no
  ring - accessories are the run's upgrades, so nothing worn has to be managed in
  a slot the fight never reads.
- **Bosses and Key chests pay keys; weapon unlocks spend them.** An
  elite pays gold. Each of the two bosses pays three keys, banked immediately
  and kept through a wipe or victory.
- **Abilities are found in chests, and they are the run's.** An **ABILITY chest**
  offers up to three combat skills and the soul keeps one **for the length of the
  run**: it is a rare promise on the gates, and **the first chest of every
  island is one** while usable skills remain. Every offer works with at least one of that player's two carried weapon sets, including its offhand, on every floor. A short eligible pool gives fewer choices, never an unusable filler. Once the party has no usable skills left to find, future gates offer other rewards. Nothing about a skill is written to a player file; the
  set clears when the run ends, so the ABILITY BOOK lists what *this run*
  has opened and toggles it on and off a body whose hands fit one of its
  weapon-family tags; the bar shows the rows the weapon in hand can use.
  A compass marks chests you can claim. Press **G** at the chest, aim the
  crosshair at an offer, then press and release **G**, **left click** or **pad A**
  on that offer to take it. **Esc** or **pad B** leaves it unspent.
  The **52 active skills** include eight original starters, six family alternatives,
  ten weapon disciplines and 28 skills found in chests. Medicines are separate. The
  **42 live ability upgrades** are separate run cards. The 19 unfinished verb
  rows cannot be drafted or bought; the ability family pays live cards from a cache, the stall and the hoard.
  `scripts/roguelite/ability_index.gd` joins both catalogs under one
  `kind`/`category` lookup.
- **Arrows are unlimited.** There is no quiver to buy, count or empty; a bow is
  never refused.
  Arrow skills leave short streaks along the actual shafts’ paths, including
  each arrow in a fan. The repeating crossbow shoulders once while the trigger
  is held; each bolt recoils without replaying the whole raising animation.
  [When an arrow lodges in a fighter](media/arrow-embedding.webp), its tip sits inside the struck garment and
  follows that bone through turns and crouches. Co-op guests receive that socket;
  they do not roll a second hit.
- **Staff bolts fly along the reticle line.** The shot leaves the posed staff
  head at its own speed. If that head crosses a wall, the bolt strikes the near
  face; a held Fire Ray stops there too. A pierce makes a short chip rather
  than sounding like another explosion.
  [Watch and hear the four projectile spells](media/staff-casts.mp4).
  Left-click melee uses the shaft itself: a swing past the target at the wrong
  height misses, and hitting a wall draws the staff back without a sword shove.
- **Every skill is drawn twice.** Each of the 52 combat skills and both medicines
  has its own icon in `assets/ui/abilities/` and a visible cue in the world. Cinder Lance draws molten
  glass into a single point; Grave Bloom opens a waxy trumpet on the struck
  surface; a shield bash fractures from the face of the board. Upgrade procs
  still draw their own consequences, tinted by rarity. See the [live capture
  cases](docs/vfx.md#staff-and-ward-schools).

## The three islands

| Island | Art | Faction | Bodies |
| --- | --- | --- | --- |
| **The Briarwood** | `TreeKit` / `WorldStyle` wood | Watchers | hollow runts, wardens, high wardens with bows (casting a random fire rite from level 2), and from level 5 a dedicated caster |
| **The Hollow Beneath** | one fight-sized chamber of the Weeping Hollow's own floor plan (`cave_room.gd`): its rock, roof, dripstone, lights and props | Demons | spawn, hell goats, succubi, beasts, gargoyles |
| **The Blood Pit** | stone colonnade, gibbets, cages and the camp's witch-work | Blood Clones | ranger clones, warden archers |

All three islands also field **Blood Spawn**. The Gullet is nearly all mouth;
the Hook has one clawed arm; the Strider runs on four extra legs; the Crown
has three reaching claws. A gold, swollen sac marks a volatile individual
in any of the four forms. They charge directly at the band. Sidestep a bite
after it commits, or lure a volatile into a pack: when its warning ring runs
out, the blast hurts *every* exposed faction within reach. Killing it during
the fuse prevents the blast. Hearthstead itself does not hatch a brood.
Blocked followers look for an open flank instead of pushing straight into the
spawn ahead. Their walk/run cycle plays at 40% of its former rate; their speed,
charge distance and attack windows are unchanged.

The ordinary bite alternates with a form-specific attack: the Gullet bucks
forward, the Hook cuts inward, the Strider rakes sideways, and the Crown
drops its dorsal hook. Watch the load rather than the colour: the fast and
slow variants use the same contact cues at different tempos.

Faction elites are **30% larger**, move **12% faster**, have **90% more health**
and deal **35% more damage** with their basic attacks than their ordinary
counterparts on the same floor. Each gets three of its faction's five major
spells. Look for the gaps in radial beams, wait for the suspended ice shards
to aim before sidestepping, and leave the patch when a black acid cloud forms.
Bosses get the full five-spell book. Elite and boss windups are shorter: once a spell launches, its caster can chase and attack while the effect runs its full course. The [encounter guide](docs/run.md#elite-encounters)
lists all fifteen attacks and how to avoid them.

On selected combat floors and boss floors, the **Maw Matriarch** opens her
mouth and delivers **ten small Blood Spawn**. They crawl out as living enemies;
killing her during the delivery stops the ones that haven't emerged.

**Breakables are part of combat.** A powder keg deals 35 base damage to nearby
enemies and 16 to party members, including its breaker. Walls block the blast; nearby kegs can chain. Break a
life or wind fountain to restore health or stamina nearby, or crack the guild
coffer for party gold. The violet **breach seal** is not an exit: breaking it
during combat calls a cluster of the island's elites, which count toward the
clear. Leaving scenery intact never blocks the rewards.

The Forest fields watchers, the Cave fields demons, and an optional Blood Pit
combat detour fields clones without changing biome progression. The budget
grows with the biome and local stage; co-op scales it by +50%
for every player past the first. Every hostile's health is multiplied by the
number of human players in the run - two players, whether two guests or a host
and a guest, meet waves with twice the pool - and a body the AI drives, hired
merc or recruiter recruit, adds no pool to the island.

A level's bodies arrive one at a time: the first after five seconds, then 4.5,
four, 3.5, three, 2.5, two, 1.6, 1.1 and 0.5 - slow at the front, quicker at the
end - with any deeper queue's extra bodies at the half-second tail. `13` budget
(a level is `LEVEL_LENGTH` 0.5 of the tuned 26, so half the bodies and half the
clock: about five bodies at level one), and ten stand at once on the first block
(two more per block and per extra connected player). A field with nothing on it
pulls the next body in immediately.

The two open islands end in a treeline in heavy fog, not a wall: a body may walk
out past the fight ring, and the run answers with `RETURN TO THE FIGHT` and a six
second clock. A body that lets it run out is put in the middle of the map and
pays 30% of the life it has left. The Hollow Beneath is a sealed chamber of the
Hollow's own cave - its rock is the wall, and there is nowhere to walk out.

## Controls

| Input | In the town / the run |
| --- | --- |
| `WASD`, mouse | walk and look |
| `Shift` | sprint |
| `Z` | bandage |
| `V` | healing potion |
| `Space` | jump; press again in midair for a second jump. Hold a `WASD` direction to launch that way, or release the movement keys to jump straight up. Landing restores your air jumps. |
| `Shift` + `Space` | roll on the ground; in midair, use an available air jump instead. |
| Left click | attack (bow draw / melee swing / off-hand swing when dual-wielding); hold to keep firing the automatic crossbow |
| Shift + left click | rising return with a one-handed melee weapon, hewing cut with a two-hander; staff and dual-wield keep their normal controls |
| `1`..`5` | the five skill keys (`6`..`0` while a run's upgrade has bought more) |
| Right click | guard, main-hand swing when dual-wielding, or quick-loot the ground |
| `TAB` | swap between your two weapon sets, in town or on a run |
| `T` | throw the melee piece (throwing weapons have charges) |
| `G` | interact: select an Armory pedestal, read the lectern, use a gate, chest or shop |
| `Shift` + `G` | equip a one-handed Armory weapon in the off-hand for dual-wielding |
| `K` | loot a corpse or a drop |
| `I` | the character screen: GEAR, INVENTORY, SKILLS and UPGRADES |
| `O` | warband screen |
| `ESC` | close the open window, then the menu |
| `F9` | admin console. In **Bestiary**, search a creature, choose a living player's body, supported rank and count, then **Spawn Practice Threats**. Only the host can spawn or dismiss. |
| `F12` | performance overlay |

Staff spells and wards can be cast on the move. Keep sprinting, jump, roll, slide, or sidestep during the wind-up; you can also cast while guarding or swinging. Bolts leave the staff toward the reticle, and Fire Ray follows it as you move.

Only one hotbar skill can run at a time. Skills that spend stamina have no cooldown: once the skill finishes, you can use it again if you can pay for it. Bandages and healing potions keep their own timers.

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
requests (`start`, `use`, `choose`, `buy`, `rebind`, `swap`) and receive state,
props, mobs and flashes over the existing ENet session. Each player's unlocks
and keys are their own ledger on their own machine - a player who has never
fought a boss fields the four free pieces.

Use the **same game build** on the host and every guest. Guest movement takes
effect locally without waiting for the host. Each input packet names the body
it was meant for and repeats the last three unacknowledged inputs, so a short
loss does not erase a turn or a stop. The host steps one input per physics tick
and confirms the resulting position. In cover or while downed, the guest still
steers each tick but sees the host's movement instead of predicting its own.

**A joining player brings their own character.** The host swears a body for the
name they joined with - the pair a new game opens with, a place on the field
whatever the band's cap says - and seats their soul in that and nothing else. The
mercenaries the **Gold Recruiter** sells are the host's alone: the board is the
host's desk on every other machine, and no clue or free body ever walks a guest
into one. A guest who has played this campaign before is given back the character
they left; a character that falls is not replaced on the field, and the town
square is where a replacement is sworn.

The run is host-authoritative: the host's press takes the gate. The town is the
lobby and a party may fight in it, so the square keeps its own: a body knocked
down on town ground is not finished, does not bleed out, and stands back up when
the clock runs out - or after the other soul's five seconds - for host and guest
alike. On the island a downed body waits for the level's chest, and a soul whose
character has fallen watches the party until the run is over.

**A hireling gets none of that.** A body nobody's soul is inside - the band's AI
ally - lies for ten seconds wherever it fell, the square included, and any second
blow on it there finishes it. When the ten seconds run out it is dead for good:
no chest, no clear and no square stands it back up, the roster reaps the name, and
the desk is the way to field another. Nothing he wore hits the ground: a
mercenary's kit goes back into the shared stash when he dies, so the loss is the
man. A bought recruit's kit stays his and leaves the field with him.

## Verifying

```powershell
.runtime/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path . `
  --script tests/roguelite_regression.gd
```

`tests/roguelite_regression.gd` covers the player ledger (no keys, free pieces
only, a named unlock and its price), the armory, the stacking curves, the town's
two run fixtures, a full level clear, the chest's revive, the upgrade draft, the
per-soul chest and its owner, the gate contracts and their trials, the typed
chest and its three offers, the 2X promise under one player and under two, the
market at 6, the full shop at 9, the Forest boss and its Cave transition, and
closing back onto the square. `tests/biome_progression_regression.gd` plays the
full twenty-stage clear/claim/travel lifecycle with two reward owners, guest
state, seeded Blood Pit frequency, promised reward hues and final victory.

Run both regression sets (including the two-process co-op checks) with:

```powershell
python tools/run_tests.py --all
```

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
first title draw, seats the host, and measures a real numbered cast into a live body at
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

The Hollow culls its wall panels independently so a sconce on one wall need
not light every vertex around the hall. Repeated stone keeps its imported mesh
LODs; sparse pieces from the same formation atlas share local 32 m cell draws,
including the pool rubble and cave-ins. Neither the walkable grid nor the
encounter changes with the camera.

The Hollow ships the fixed plan, height features and sealed chamber geometry
baked. Only the selected chamber needs its floor mesh/contact patches, wall
panels and formation draws; the draws reuse the kit's original textures. After
changing the plan or cave recipe, regenerate in order with the imported project:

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
