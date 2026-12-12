# Ability art, painted textures and proc consequences

Every combat ability has a **glyph** in the HUD and inventory and a **signature** in the world. Player
abilities use their selected `ActionInk` pages, `PlayerFlightRibbon` trails, and
bespoke baked school sculptures (`assets/vfx/cast_meshes.res` +
`assets/vfx/action_ink.res`), while enemy rites, hostile clones and upgrade
consequences share Blender-authored solid meshes (`mesh_vfx.gd`), crisp noise
erosion and three-stop HDR colour ramps. The Ranger's separate performance
AnimationLibrary still owns the gesture; rebuilding spell art does not overwrite
the character GLB.

## 1. The icons

`tools/icon_forge.py` is the only source of `assets/ui/abilities/*.png`.

```
python tools/icon_forge.py                  # all icons at 256 px
python tools/icon_forge.py --only fireball,dash --master
python tools/icon_forge.py --sheet --preview 26
```

Each icon is rendered, not drawn: a **signed distance field** per shape is shaded
into a lit piece of a material. That is what separates this set from the first
flat one.

- **Form.** Every shape's distance field is turned into a height profile - a
  beveled edge rising into a lens-shaped body - and the normal of that profile is
  lit. A blade therefore has a bevelled spine, a bright edge and a dark fuller
  because the light says so, not because three polygons were stacked.
- **One light.** A warm key from the upper left and a cool fill from the lower
  right, with a Fresnel rim on every piece. Warm-over-cool is what lets a steel
  edge, a gold guard and a leather grip read as three substances in one picture.
- **Materials are data.** `MATERIALS` holds core/body/edge albedo, roughness,
  metalness, grain direction, specular and rim strength, emissive and ink. A new
  material is one dictionary entry.
- **A shared ground.** Every icon sits on the same lacquer disc with a
  family-coloured rim and a low family glow.
  The disc is inset so the HUD tile's own frame still shows around it.
- **Boldness is a size decision.** Every mark is at least ~3.5% of the canvas
  wide so it remains legible on a small HUD tile. Details that only exist at
  256 px are kept for the 96 px card; nothing load-bearing is thin.
- **The set is the catalog.** Every combat skill, the bandage and the healing
  potion have separate artwork. The Armory's
  starter pedestals display the same glyph as the passive ability tiles.

`tests/ability_fx_regression.gd` checks for missing, unloadable, wrongly sized or shared icons.

Godot must import the PNGs (`.import` beside each file, plus a `.uid` for every
new script). Adding art outside the editor needs one import pass -
`.runtime/godot/Godot_v4.7.2-stable_win64_console.exe --headless --editor --quit --path .`
- before `AbilityRules.icon_texture` answers a texture.

## 2. Shared stylized mesh foundation

`mesh_vfx.gd` composes five synchronized layers: a 65 ms star flash, a thick
churning core, a continuous extrusion or ground shockwave, fast GPU shards,
and a 200 ms floor-light burst. Heavy supported impacts also leave a brief
ground rune. Projectiles punch through `0 → 1.15 → 1`; decay uses hard noise
erosion, not a whole-volume alpha fade. Cast, contact and damage remain separate.

| Shared shader | Surface and controls |
| --- | --- |
| `vfx_erode_volume.gdshader` | Solid imported cores; periodic 3D NORMAL displacement, scrolling UV noise, Fresnel rim, white-hot/saturated/dark ramp and `dissolve_progress`. |
| `vfx_ribbon_trail.gdshader` | A closed six-sided Blender extrusion follows up to 16 solved path samples. Thick head, pointed tail, scrolling streaks; never camera-facing quads or dotted gaps. |
| `vfx_shockwave_ring.gdshader` | Ground-parallel rings, crisp radial boundaries and end erosion; terrain-fitted rings retain their authored radius. |
| `vfx_hit_flash.gdshader` | A 50 ms HDR-white target overlay, coupled only to paid HP damage, with a shader-local punch. Full blocks, dodges and ward-only absorption do not flash health. |

`python tools/prepare_vfx_noise.py` produces the deterministic 128×128 periodic
RGBA noise texture and validation metadata. Import as linear data with mipmaps.
Both Forest and Cave environments retain restrained bloom; the foundation
regression measures the halo and unchanged distant background on a real renderer.

The old painted flipbook sheets are not used by spell cores or proc particles.
Combat stains are separate from the particle sheets. `assets/vfx/blood/` holds
the three ground splats, three cloth soaks, death pool and footprint that used
to be rasterized on world entry. Rebuild the original seeded images with
`Godot --headless --path . --script res://tools/bake_blood.gd`. They use
lossless, mipmapped imports with straight alpha (CC BY-NC-SA 4.0, LICENSE.md §3).

`combat_warmup.gd` draws the combat programs, landscape programs, hit materials
and damage-number glyphs **behind the opaque title in the main window** while
Hearthstead loads. This prepares the actual window's render target and font scale,
not only a texture viewport. The renderer sees daylight and the Hollow's fogged lighting
before a skill uses them. Play and Join remain cancelable. Warming uses no combat
actors, sounds, damage or RNG. Headless and direct-world launches skip the title
pass. `tools/cast_hitch.py` measures the actual immediate-Play path.

Enemy, elite and proc geometry comes from `assets/vfx/enemy_meshes/*.glb`.
Player abilities load their baked geometry from `assets/vfx/action_ink.res` and
`assets/vfx/cast_meshes.res` (rebuilt via `tools/bake_cast_meshes.gd`).
After changing a garment, bind skeleton or fitted skin, regenerate its hit-surface
data with `tools/bake_blood_profiles.gd` (the same headless invocation).

## 3. Ability signatures

`scripts/ability_signatures.gd` dispatches performed beats by **catalog ID**, not by shared icon, weapon class or legacy signature alias.

- **Entry points.** `cue(parent, rig, definition, cue_name, index, forward, aim)`
  draws one beat and answers whether that id is dressed; `consume(parent, rig,
  kind)` draws the two consumables' completion. `missing_signatures()` names any
  catalog skill without a signature.
- **Source and socket.** An arrow wake starts at the actual nock; a physical
  shaft carries its own plumage. Barrage releases on the same simulation tick
  share one folded nock plume, not six copies. Blade schools read the
  fitted grip and the solved sector. Backstab prints the garment only when
  the teleport succeeds; its arrival is not a prediction of a hit.
- **A different action, not just a colour.** Crosscut draws intersecting diagonals;
  Knife Work punctures at three heights with an elbow return between beats. A
  buckler hooks with its edge; a tower board drives the ground under its rim.
  Medicines keep the roll or vial in the hands until the channel completes.
- **Ownership.** Place marks in world space, give each animated property one
  writer, and tie cleanup to either the effect's clock or the object carrying
  it. Effects may follow a cast clock; they must never advance it.

Air jumps leave a small grey energy cloud beneath the feet; the initial jump
from the ground does not. The cloud stays at the airborne takeoff point and
dissipates in under half a second. Holding Space or pressing it without an
available air jump does not produce another cloud.

Wide Sweep plays one planted two-hand pass through its existing 0.38 s contact,
not a retimed double slash. The iron javelin has separate forehand, backhand
and overhand strokes: `python tools/prepare_wide_sweep.py` bakes all four actions at 60 Hz
on the shipped Ranger. The spear uses its 98 mm rear station; the greatsword
uses its longer hilt. The caller owns the strike window and samples the steel.

### Authoring a performance

1. Read the action's **motion** and **VFX** in [`tools/action_direction/briefs.json`](../tools/action_direction/briefs.json).
   A brief is translated into actual keys, not put on a title card. Its matching
   `poses/<id>.json` selects a Ranger source clip, then keys source time, weight
   transfer, trunk and head rotation, boot placements, and reaching/turning hands.
   Times are normalized; the baker inserts the real release and contact times.
   For example, `knife_work.json` samples `Dagger_Quick_Stab` three times in
   0.36 seconds. The original arm path is *rewound* between punctures.
2. Rebuild from the imported project (managed Godot or `GODOT_PATH`):

   ```sh
   Godot --headless --path . --script res://tools/bake_action_performances.gd -- --report
   Godot --headless --path . --script res://tools/bake_performance_ink.gd
   ```

   The first command fits the keyed limbs to the 65-joint skeleton at 60 Hz,
   writes `assets/characters/action_performances.res`, reloads it and checks
   manual playback at authored landmarks. `--report` records metres and angles
   in `.runtime/action_performances.json`. A boot solve does not move the capsule;
   damage and the registry's physical travel remain authoritative.
3. Rebuild the Blender stock with the command in section 6 before integrating a
   new effect. `mesh_ability_vfx.gd` maps real catalog cues onto shared compositions;
   `action_socket.gd` resolves the fitted grip, rim, muzzle or signed pose. Each
   cast receives private animated materials over immutable imported meshes.
   Supported accents require actual terrain; confirmed hits dress their real
   contact. Charge's foot plants and brake use achieved travel, a blink never
   bridges two positions, and interruption retires the gather without a release.

`Archer` plays `performance/<id>` on the same manual AnimationPlayer that drives
the kit. The fitted sword, shield and cloth follow those joints; the bow solve
keeps the real shot on the reticle. A named gesture is separate even when two
skills borrow the same original clip. The ordinary greatsword uses its paid
hand clock. Unmodified ordinary cuts retain their
own quieter moving edge. No new animation clip or shader can apply damage.

With a greatsword or heavy branch, **unmodified wheel-down** springs off solid
ground. The greatsword samples `performance/greatsword_overhead` through the
loaded crown and bent-knee catch; the branch keeps `Sword_High_Chop`. Named
Heavy Swing, Ground Breaker, Fault Stamp, Meridian Fall and Executioner each
have a separate performance. A roof or a manual jump can deny takeoff without
cancelling the blow. Lateral cuts stay planted. The
player's one-handed wheel-down uses `Sword_Shoulder_Chop` beside the temple,
leaving the other shoulder free for a second blade. The precision hew and
Gut Hook keep their own strokes. Throws keep their original release motion.

For three seconds after stopping or finishing an action the one-handed sword
stays raised on its wielder’s right. Then the planted body eases into its
breathing idle: sidearms hang low, heavy blades lower in both hands, poles
stand upright, a bow hangs beside the leg, and the crossbow lowers across the
waist. Guarding, drawing, taking a hit, crouching and stepping aren't rest.
`guard_pose_regression` checks the alert grip against plate. To see every
family at ready, at rest and on the next press, run `python tools/weapon_rest_rehearsal.py`.

Ordinary high cuts route the held piece around the posed head, including the
guard and butt. During a roll, occupied hands carry the weapon alongside the
turning shoulders rather than following the unarmed tuck. Neither correction
moves the damage window. To inspect a real second-click chop, set
`IRONWOOD_OVERHEAD_CASE=hatchet-backhand` and `IRONWOOD_OVERHEAD_PROOF` to a
writable directory, then run `godot --path . --script res://tests/overhead_clearance_regression.gd`
with a display. It saves a full-body view, a close-up of the head and the
player’s shoulder view at closest approach.

`python tools/prepare_strike_choreography.py` rebuilds only that section of
the shipped GLB and its measured JSON; `--output .runtime/preview/ranger.glb`
writes a separate pair. The four `tools/strike_*_keys.py` files are the source.
To inspect the fighter instead of the spell, add `--views motion --movie` to
the rehearsal below. The fixed camera records the actor's feet, hip line, chest
line and capsule height beside the gameplay cues in `manifest.json`.

To rehearse the full set at its actual speed from both lenses:

```sh
python tools/spell_rehearsal.py --ids heron_flight,belfry_bolt,silk_reprise,meridian_fall,amber_hew,cairn_choir,moth_stitch,reedwake,orrery_seed,tidegate
```

The elemental set uses leaf green for Nature, amber and flame for Fire, blue and white for Ice, and crimson accents for Physical. To rehearse the new gestures and effects:

```sh
python tools/spell_rehearsal.py --ids thorn_lance,sporeburst,frost_shard,winter_star,sun_cinder,blood_needle,rime_fan,briar_volley,searing_arc,glacier_crash,viper_fangs,cinder_guard
```

### Reading a skill arrow in flight

Count the shafts that leave the weapon, not the flashes at the nock. These are
the base patterns before run upgrades:

| Release | Catalog ID and shaft count |
| --- | --- |
| One shaft | `snap_shot` (poison), `piercing_shot` and `skewer` (piercing arrows), `belfry_bolt` (piercing crossbow bolt) |
| One fan | `twin_nock` and `briar_volley` (2), `triple_volley` and `rime_fan` (3) |
| Several beats on the press | `barrage` (6), `rain_of_ash` (8) |
| Three successive releases | `heron_flight` (1 each at 0.00, 0.09 and 0.18 s) |

`WarbandAbilities._fire_arrows` and `RangerClone._cast_arrows` put the **catalog
ID** and pattern index on each shaft before adding it to the scene. Twin Nock
alternates gold and white; Triple Volley uses a green fan. A split, extra nock
or recast retains that skill's identity. Ordinary shots still carry the physical
shaft from `Bow.create_arrow_visual()` without a skill tracer. The credited
EverHeat release asset is the **sound**, not flight art.

Skill arrows carry a pointed Blender core, mesh accents and a continuous
six-sided trail attached to the actual displayed tip. Redirects cut the old
path; simultaneous Barrage releases share one muzzle. Contact receipts reproduce
both friendly and hostile impacts exactly once, even after the shaft retires.

On a guest, the existing `shaft_fx` launch gives the visual-only copy the
same ID, index and velocity. A redirect moves that copy; the nock cue and
the ordinary projectile scan do not launch another one. `splinter_bolt` is
a staff spell, Thorn Nova's splinters are proc projectiles, and Fortune draws
a short shaft at the end of its raycast. None is a bow-skill release.

Retained ordinary and skill arrows use the victim's posed garment profiles, not
the radius of the movement capsule. The host transmits the bone and the lodged
point in that bone's local space. A guest can show a late-arriving contact
without launching a second arrow, and keeps only the remaining lifetime.
Shields and training fixtures retain their own contact and attachment paths.

### Staff and ward schools

Fireball carries a compact mass of molten lobes; Cinder Lance is a narrow needle
with aligned collars. Bone Spear has an articulated ivory spine and swept barbs;
Splinter Bolt is a crooked bundle of wood fragments. Grave Bloom opens a petal
pod, while Orrery Seed carries a gold heart inside tilted violet orbits. Thin
flight trails leave these silhouettes visible rather than hiding them in the
same broad glow. Each has its own gather, release and contact motion; a
continuing pierce does not play the terminal burst.
A shot goes from the exposed staff head to the reticle. Cover can retract the
muzzle; a timeout has no hit to dress. Grave Bloom's ground tendrils require floor-like
terrain. Fire Ray fits its unscaled muzzle and stretched core to the solved ray;
it cannot paint the maximum-range endpoint as a wall weld.

Persistent wards are fitted children of the wearer's actual visibility token,
not standalone spell timers. Focus uses crossed hoops, Energy Shield open ribs,
Stone Skin flank plates, and Ember Ward a gorget and articulated arm cuffs.
Refresh keeps the same surfaces and materials; expiration follows authoritative
ward time, without another opening flash or stacked vest.

In co-op, the host sends staff presentation beats through the director's
`staff_fx` event. The guest attaches the gather to the seated ranger, draws
flight between beats, and takes bounce corrections and impact position, normal
and size from the host. Fire Ray follows replicated aim between snapshots.
None of these guest visuals spends a hit or starts a second ward.

**Live capture cases** (use the equipped staff skill in the warband; capture a
sequence from the shoulder, then repeat from the side). Times below are for
the base definitions; trigger captures relative to the actual cue/contact if
the cast clock differs. The isolated cue lookbook cannot show flight or hits.

| Cast | Frames to compare | What should read |
| --- | --- | --- |
| Fireball | Palms → scoop → pier | Cupped magma, a single burning projectile and the spray on the struck face. |
| Cinder Lance | Retract → plunge → wall | One white-hot pointed brand, short welding sparks on contact. |
| Bone Spear | Ear-level load → cast → impact | Shards lock into a harpoon; the free arm balances the throw. |
| Grave Bloom | Crooked lift → release → contact | A closed petal pod opens into a flower; ground tendrils stay off walls and unsupported air. |
| Fire Ray | Wall → open air → interrupt | A continuous white core, no weld in air, one brief remnant on interruption. |
| Ember Ward | Gather → vest → expiration | Fire follows the palm to the shoulder; the mantle belongs to the wearer. |

Also interrupt a projectile cast before `cast`, then start a new one: the old
seal must disappear without drawing a release, shot or impact. Aim into clear
sky and let a missile expire; it must leave no contact print. For overlapping
casts, compare one seal starting while another opens (independent phases).

## 4. Proc consequences

`scripts/roguelite/proc_fx.gd` (one-shots) and `proc_aura.gd` (a standing field
that pulses and frees itself) own the art of the upgrade engine's decisions.

| Effect kind | Art | Notes |
| --- | --- | --- |
| `arc` | `arc_blade` | thrown shard, afterimage trail, thrower flare |
| `nova` | `nova_ring` | solid radial shell and three-dimensional splinters |
| `chain` | `chain_web` | one forked leader per booked hop, bright return stroke along its channel and a cooling bead at the actual endpoint; no dynamic lights |
| `bomb` | `bomb_charge` | anticipation only; the actual carrier owns one confirmed detonation |
| `blast` | `blast_front` | pressure front, dome and radial spikes |
| `splash` | `splash_gout` | droplet arcs and a splat mark |
| `spike` | `spike_ring` | thorns rising in a ring, staggered |
| `whirlwind` | `whirl_vortex` | counter-rotating solid funnels |
| `shockwave` | `shockwave_arc` | solid crescent front on the committed travel line |
| `zone` | `zone_field` | `proc_aura.gd`, for exactly the field's duration |
| `heal` | `heal_motes` | motes rising into the body |
| `currency` | `gold_glints` | spinning coin chips under gravity |
| `bleed` | `bleed_drip` | growing splat and a drip emitter for the dose's clock |
| `wound` | `wound_sear` | two-pulse sear plus embers |
| `extra_attack` | normal weapon or ability animation and projectile | a new fully performed attack at 5× normal speed; no standalone echo flash |
| crit burst | `crit_star` | six-point star, then the front |
| `level_up` | `level_pillar` | light column and rising glyphs |
| elite/boss death | `kill_pop` | ring, ash and a dark flush, sized to the pool |

**Colour names the row.** `ProcEngine` tags a request with `mod` - the catalog
row that fired it - whenever exactly one row owns that trigger. `RunDirector._proc_colour`
mixes the kind's base hue with `Mods.RARITY_COLOUR` for that row, so two players
with different upgrades see different colours from the same hit.

**Host and guest draw the same thing.** Replicas receive committed carrier
velocity, radius, lifetime and homing corrections, plus explicit contacts and
terminal positions. A visual timer cannot manufacture a bomb impact. Fields
belong to their stage, and ground marks use actual support without moving the
damage centre. Duplicate contacts are rejected; cosmetics never book damage.

## 5. Verifying it

| Gate | Command |
| --- | --- |
| Unique icons, catalog coverage, imported GPU layers and transient cleanup | `Godot --headless --path . --script res://tests/ability_fx_regression.gd` |
| Attack procs, HUD/character details and medicine | `attack_proc_regression`, `chest_inventory_regression`, `warband_abilities_regression` |
| The arena's procs, host and guest paths | `roguelite_regression`, `warband_abilities_regression` |
| Arrow point inside deformed head/body while standing, turning and crouching; mirrored shaft identity, retained life and eviction | `hitbox_regression`, `warband_session_world_unit_regression` |
| Icons by eye, at 256 and at 26 | `python tools/icon_forge.py --sheet --preview 26` |
| Shared shader ramps, real bloom, full erosion, hit flash and continuous trails | `vfx_foundation_regression` on a display |
| Effects by eye | `tools/ui_theme/capture_fx.gd` renders one frame per effect from a fixed camera; `tools/ui_theme/capture_hud.gd` captures the live HUD |
| Live gameplay, both lenses | `python tools/spell_rehearsal.py` renders the equipped skills and medicines, including the chosen starter. `--ids twin_nock,crosscut,fault_stamp,needle_rush,splinter_bolt,rim_hook` isolates the six alternatives. |

For a matched build comparison, run the same rehearsal with `--pack PATH_TO_PCK`
and the same IDs, view and window size. The exported game runs against an empty
project directory; `source.json` records the pack and external driver's hashes.

**Historical performance comparison:** [55-chapter film](../media/ability-performances.mp4), [clips and paired stills](../media/ability-performances/), [frame/receipt index](../media/ability-performances.json), and [per-action review](../media/performance-audit.json). The film includes older controls and the unarmed Charge performance; it is not a guide to current player input. For a new comparison use two imported builds with the current attack API, plus Pillow, ffmpeg and ffprobe:

```sh
python tools/spell_rehearsal.py --energy-review --project PATH_TO_BEFORE --out .runtime/energy-before --no-sheets
python tools/spell_rehearsal.py --energy-review --out .runtime/energy-after --no-sheets
python tools/ability_energy_review.py .runtime/energy-before/take-ID .runtime/energy-after/take-ID
```

Use the printed `take-*` directories. Each side commits a weapon attack on a player-controlled body in the same seeded arena. Melee records paid hits on a standing
partner; projectiles record launches and masonry contacts; wards record their
active absorption; medicines record the completed heal. A held beam must hurt,
lose its wall contact and stop on interrupt. Each comparison starts in real
time, aligned to the press; short actions replay at half speed, explicitly
labelled and silent. The original-speed audio comes from the after take.

The regression is the contract; the captures are art direction. A green sheet
does not make a skill readable, which is why both capture scripts live in the
repository rather than in a scratch folder.

## 6. Reproducible Blender library and enemy coverage

All spell families use the original `assets/vfx/enemy_meshes/*.glb` stock.
Rebuild it before importing the game:

```sh
"C:/Program Files/Blender Foundation/Blender 5.1/blender.exe" --background --python-exit-code 1 --python tools/prepare_enemy_vfx.py
Godot --headless --editor --path . --import
```

The generator has no downloaded inputs. It checks source geometry and exported
GLB accessors for finite positions/normals, noncollapsed UV triangles, bounds,
identity transforms and the 384-triangle ceiling per mesh. The seventeen shapes
cover crystals, spikes, spiral bolts, fractured orbs, rings, toruses, radial
shells, funnels, muzzle crowns, splinters, streaks, embers, slash arcs, impact
domes, flash stars, closed trail tubes and ground runes. Rings lie in XZ;
projectiles face −Z and sharp flight cores end at the actual collision tip.
The adjacent manifest records measured bounds, UVs, hashes and Blender version.
Assets are CC BY-NC-SA 4.0.

### Coverage and visual language

| Enemy route | Archetypes and cues |
| --- | --- |
| Watcher casters and spellbows | Fireball's fractured orange coal; Hellfire Breath's gold funnel and sector; Ember Rain's red descending spikes and fixed boundary; Fire Ray's pale spiral core and clipped lane. |
| Watcher elites/bosses | Sunspokes radial beams, cyan Rime Javelins, green Thorn Stair gaps, falling Comet Steps and violet Lantern Cages. |
| Demon elites/bosses, including the gargoyle | Cinder Tempest's separated fronts, lime Vitriol Cloud, Slag Causeway steps, violet Black Bells pressure waves and red Kiln Jaws. |
| Clone elites/bosses | Counterwheels, Returning Falx, Glass March, Scissor Gates and alternating Gambler's Tiles retain their committed routes and safe gaps. |
| Clone item skills | All seven AI-selectable shape families: six staff projectiles, special-arrow patterns, blade arcs, radial slams and sequential waves. Ordinary arrows and ordinary weapon swings retain their physical art. |
| Blood Spawn and Maw Matriarch | Crimson inward fuse/rising boundary, shard rupture and dissipating smoke; rose jaw charge, sustained summon and newborn arrival. |
| Native Cinder practice variants | STEP, SLIDE, LEAP and DIVE carry short ember wakes and grounded completion bursts without changing their movement or attack clocks. |

Native melee devils/forest mobs have no automatic fire kit. Their ranked rites
are separate. The current clone kit filter selects no hostile buff/ward;
player wards and procs still use the same shared shader and mesh foundation.

`mesh_vfx_materials.gd` caches immutable imported stock; `mesh_vfx.gd` owns
composition and bounded GPU process materials. `vfx_palette.gd` preserves
catalog identity even when several spells share damage simulation. Both factions
use the same catalog choreography. Boundaries remain visible throughout charge;
density and glow intensify before release. Contacts come from solved host samples,
never from a cosmetic timeout or an open beam's maximum-range endpoint.

Particles use one Blender draw pass, 30 Hz GPU simulation and at most 48 slots
per emitter. Secondary density drops during crowded waves; silhouettes and
boundaries are retained. At most four spell spill lights share the existing
ability-light budget, without shadows. One-shots free on `finished`; finite
compositions also have deadlines for headless or culled simulation.
Persistent streams belong to their caster, projectile or committed field.
Interrupting a charge cancels it without a release; co-op contacts are explicit,
and old/cancelled receipts cannot resurrect a cast.

### Verification and captures

```sh
python tools/run_tests.py --only enemy_spell_vfx_regression,demon_fire_regression,elite_rites_regression,staff_bolt_flight_regression,blood_spawn_regression,brood_matriarch_regression
```

The VFX gate checks imported geometry/UVs, all eligible signatures, GPU layer
ownership, zero-normal contacts, aged/cancelled/duplicate receipts and 24 waves
of overlapping impacts. The other gates exercise the actual attack owners and
their damage/replica contracts. With a real display, set
`IRONWOOD_ENEMY_VFX_PROOF=.runtime/enemy-vfx/forest` and
`IRONWOOD_ENEMY_VFX_BIOME=wilderness`, then run:

```sh
Godot --path . --fixed-fps 60 --script res://tests/enemy_spell_vfx_regression.gd
```

Repeat with biome `cave` and a separate output directory. The same production
effects are captured through windup, active and impact on the shipped arena
geometry, terrain materials and biome lighting. The displayed run also observes
real GPU completion and prints the small horde's wall-clock frame timings.

