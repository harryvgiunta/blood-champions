class_name RunDirector
extends Node
const SkillRules = preload("res://scripts/skills/skill_rules.gd")
const SkillFeedback = preload("res://scripts/skills/skill_feedback.gd")
const ScreamingMeatball = preload("res://scripts/skills/screaming_meatball.gd")
const WarthogRecoil = preload("res://scripts/skills/warthog_recoil.gd")
const MaceKnockback = preload("res://scripts/skills/mace_knockback.gd")
const MobSenses = preload("res://scripts/mob_senses.gd")
const MobLod = preload("res://scripts/mob_lod.gd")
## The run director owns the expedition through Forest, Cave and Sanctuary, from the
## Start Run Portal to victory or a party wipe, with host-authoritative rewards.
##
## What it owns: the run seed, the island being fought on, the level counter and
## its budget, the mobs it spawns (their names, factions, elites and bosses), the
## gold a run pays, the unlock keys a boss drops, the reward chests, the shop
## stops, the portal on, and the downed/revive contract of co-op.
##
## What it does not own: damage (the shared `Combat` and the mob classes), health
## (the bodies), movement (the possession controller) or the upgrade engine (each
## player's `RoguelitePlayer`). It asks those systems and reports what happened.
##
## Co-op shape. The host runs the whole loop. Guests receive three kinds of
## reliable event - `state` (which level and island), `prop` (which chest, shop or
## portal exists, with its serial), and `mob` (a spawned hostile, named so the
## session's snapshots find it) - plus unreliable `fx` flashes. Their inputs
## arrive as requests: start, use a prop, choose a draft, buy a ware or train.
## No guest ever spawns a wave, rolls a chest or applies a
## proc.

signal state_changed
signal run_started
signal chest_stood(prop: Node3D)
## Emitted on each participating machine, after teardown. The receipt is the
## host's account of the fight; the previous record and purse of keys are local.
signal run_wiped(receipt: Dictionary, previous_best: int, banked_keys: int)

const Perf = preload("res://scripts/perf_probe.gd")
const StageScript = preload("res://scripts/roguelite/roguelite_stage.gd")
const GatePreparation = preload("res://scripts/roguelite/gate_preparation.gd")
const GateTrials = preload("res://scripts/roguelite/gate_trials.gd")
const TrialBlasts = preload("res://scripts/roguelite/trial_blasts.gd")
const Practice = preload("res://scripts/roguelite/admin_spawn_service.gd")
const TrainingDummy = preload("res://scripts/warband/training_dummy.gd")
const Wildkin = preload("res://scripts/roguelite/bestiary_wildkin.gd")
const PlayerScript = preload("res://scripts/roguelite/run_player.gd")
const Props = preload("res://scripts/roguelite/roguelite_props.gd")
const ProcFx = preload("res://scripts/roguelite/proc_fx.gd")
const ProcProjectile = preload("res://scripts/roguelite/proc_projectile.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const LecternTree = preload("res://scripts/roguelite/lectern_tree.gd")
const GearStats = preload("res://scripts/roguelite/gear_stats.gd")
const ShopStock = preload("res://scripts/roguelite/shop_stock.gd")
const ArmorLoot = preload("res://scripts/roguelite/armor_loot.gd")
const Weapons = preload("res://scripts/roguelite/weapon_registry.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const Elements = preload("res://scripts/elements.gd")
const State = preload("res://scripts/player_state.gd")
const ArmorData = preload("res://scripts/armor_data.gd")
const GearRules = preload("res://scripts/equipment_rules.gd")
const CombatScript = preload("res://scripts/combat.gd")
const CorpseHold = preload("res://scripts/corpse_hold.gd")
const ArrowScript = preload("res://scripts/arrow.gd")
const ThrownScript = preload("res://scripts/thrown_weapon.gd")
const WatcherScript = preload("res://scripts/warband/cage_watcher.gd")
const ArcherScript = preload("res://scripts/warband/watcher_archer.gd")
const CasterScript = preload("res://scripts/warband/watcher_caster.gd")
const LichScript = preload("res://scripts/warband/the_lich.gd")
const DemonFireScript = preload("res://scripts/warband/demon_fire.gd")
const DevilScript = preload("res://scripts/devil_mob.gd")
const FlyingScript = preload("res://scripts/flying_mob.gd")
const Sanctuary = preload("res://scripts/roguelite/black_sanctuary.gd")
const DrownedCauseway = preload("res://scripts/roguelite/drowned_causeway.gd")
const PaleGorge = preload("res://scripts/roguelite/pale_gorge.gd")
const DrownedCausewayTwistScript = preload("res://scripts/roguelite/drowned_causeway_twist.gd")
const PaleGorgeTwistScript = preload("res://scripts/roguelite/pale_gorge_twist.gd")
const SanctuaryMob = preload("res://scripts/sanctuary_mob.gd")
const AshenGargoyle = preload("res://scripts/ashen_gargoyle.gd")
const TidebornMob = preload("res://scripts/tideborn_mob.gd")
const SeaCaptainMob = preload("res://scripts/sea_captain_mob.gd")
const FrostboundMob = preload("res://scripts/frostbound_mob.gd")
const GlacierSovereignMob = preload("res://scripts/glacier_sovereign_mob.gd")
const FrostValkyrie = preload("res://scripts/frost_valkyrie.gd")
const OcularScript = preload("res://scripts/ocular_mob.gd")
const BloodSpawn = preload("res://scripts/roguelite/blood_spawn.gd")
const Brood = preload("res://scripts/roguelite/blood_spawn_brood.gd")
const FieldRelics = preload("res://scripts/roguelite/field_relics.gd")
const Fortune = preload("res://scripts/roguelite/fortune_pickup.gd")
const EliteConductor = preload("res://scripts/roguelite/elites/elite_conductor.gd")
const MobArchetypes = preload("res://scripts/roguelite/elites/mob_archetypes.gd")
const SuperbossFx = preload("res://scripts/roguelite/superboss_fx.gd")
const InfernalMirror = preload("res://scripts/roguelite/infernal_mirror.gd")
const CloneScript = preload("res://scripts/ranger_clone.gd")
const CloneAi = preload("res://scripts/clone_ai.gd")
const DamageNumbers = preload("res://scripts/damage_numbers.gd")
const CombatReceipts = preload("res://scripts/warband/combat_receipts.gd")

## Five stages per biome (4 combat floors + Biome Boss on floor 5).
## All 5 biomes are first-class main acts; a full 5-biome loop is 25 floors.
## Only the Blood Pit (`arena`) remains a non-advancing bonus side-detour.
const LEVELS_PER_ISLAND := 5
const RUN_BIOMES := ["wilderness", "caves", "drowned_causeway", "pale_gorge", "sanctuary"]
const DETOUR_BIOMES := ["arena"]
const EXTRA_DETOUR_BIOMES: Array[String] = []
const EXTRA_BIOME_PORTAL_CHANCE := 0.0
const FINAL_LEVEL := 25
const COMBAT_GATE_COUNT := 3
const FLOOR_SHAPES := 5
const BOSS_EVERY := LEVELS_PER_ISLAND
## Mid-act combat floors (Floor 3+) have a 20% chance to spawn a Wandering Mini-Boss.
const WANDERING_MINIBOSS_CHANCE := 0.20
## Cleared mid-act combat floors (Floor 3+) can spawn an opt-in Gilded Treasure Mound
## (poking the bear unleashes a mid-act Boss Ambush for an extra Boss Ascension Chest & Hoard).
const OPTIN_MOUND_CHANCE := 0.25
const OPTIN_MOUND_CHANCE_CAUSEWAY := 0.45
## On the flat reward patch, beyond interaction reach of the main counter.
const MARKET_FLANK := 4.2
const REROLL_BASE := 45
const REROLL_PER_LEVEL := 16
const REROLL_GROWTH := 1.45
## Post-clear Risk Shrine standing beside the exit portal(s): empowers the NEXT
## level with 2x/3x/4x/5x of its entire roster (monsters, elites, bosses & brood)
## paired with a Common, Uncommon, Rare, or Legendary Risk Shrine Chest on clear.
## Base spawn chance is 10% (upgradeable up to 100% via the Portals Lectern tree).
## Early floors are exclusively 2x; 3x/4x/5x unlock deeper in the run while 2x
## remains the most common roll unless upgraded in the Portals tree.
const RISK_SHRINE_CHANCE := 0.10
const RISK_TIERS := [
	{"mult": 2, "tier": Mods.RARITY_COMMON,    "min_next_level": 2,  "weight": 68},
	{"mult": 3, "tier": Mods.RARITY_UNCOMMON,  "min_next_level": 5,  "weight": 18},
	{"mult": 4, "tier": Mods.RARITY_RARE,      "min_next_level": 10, "weight": 9},
	{"mult": 5, "tier": Mods.RARITY_LEGENDARY, "min_next_level": 15, "weight": 5},
]
const MAX_INITIAL_CROWD := 36
## Optional Blood Arena portal randomly spawns beside the forward gate on cleared
## floors (base 25%, upgradeable up to 100% via the Portals Lectern tree).
const BLOOD_ARENA_PORTAL_CHANCE := 0.25
const BLOOD_ARENA_KILL_GOLD_MULT := 2.0
const BLOOD_ARENA_CLEAR_GOLD_MULT := 2.5
const BLOOD_ARENA_CHEST_GOLD_MULT := 1.75
## Only the Hollow's initial formation is limited. Its entire rolled queue
## arrives on the clock regardless of how many earlier enemies survived.
const CAVE_OPENING_GROUND := 2
const CAVE_ARRIVAL_SECONDS := 1.6
const CAVE_HATCH_SECONDS := 1.1
## How far in from a wall a body of that crowd is posted, and how much ground the
## party's own line keeps clear of it. A crowd that stood on the party's heads
## would be an ambush, not a map to clear.
const MAP_SWEEP_MARGIN := 5.0
const MAP_SWEEP_PARTY_CLEAR := 12.0

## The Pit's queue delivers one duellist at a time.
## The level's opening rhythm, one wait per body, as tuned: the first waits ten
## seconds, the next nine, down to one. The ten entries are the low-level wave;
## every body past the tenth comes at the tail. The waits keep the front of the
## queue slow and turn quick only at the end - not a straight ten-to-one ramp.
## These are the tuned seconds; `spawn_interval` scales them by `LEVEL_LENGTH`.
const SPAWN_STEPS := [4.5, 4.0, 3.6, 3.2, 2.8, 2.4, 2.0, 1.8, 1.4, 1.0]
const PLACEMENT_RETRY_SECONDS := 0.5
## A level is half the fight it was tuned as. `LEVEL_LENGTH` scales the bodies a
## level spends and the waits between them together, so the clock halves with the
## count: half the mobs arrive at the same press a second, and the level is simply
## twice as short. One number, because a shorter level that kept its old queue
## would be a shorter level only after the tenth body.
const LEVEL_LENGTH := 0.60
## The tail a queued wave settles at, after that scale: every body past the
## tenth comes at this wait. The opening wait is `SPAWN_STEPS[0]` at the same
## scale, and only a level that queues a wave ever asks for it.
const SPAWN_TAIL := 1.0 * LEVEL_LENGTH
## The most bodies a queued level keeps on the field at once: ten at the opening
## depth block, two more per block and per extra connected player. A field with
## nothing on it pulls the next body in at once (`_tick_spawn`), so this is the
## ceiling on pressure, not a metronome. Whole-map openings need no queue cap.
const LIVE_CAP_BASE := 10
const LIVE_CAP_PER_ISLAND := 2
const LIVE_CAP_PER_PLAYER := 2
## What a frame can pay for, which is the *other* half of the ceiling above: the
## depth figure is how hard the level means to press, and this is how many bodies
## the machine running it can keep on the floor while it does. Every body on the
## field costs every physics tick - its sweep, its sight, its feet - and when the
## frame slips the engine runs several ticks in a frame to catch up, each of them
## paying for the whole crowd again. That is the shape of a wave that collapses:
## forty bodies at 55 fps become seven, and it does not come back until the wave
## does. So the island measures its own frame and fields only the bodies it can
## afford, a body a beat, with the depth cap as the ceiling and `BUDGET_FLOOR` as
## least it will ever press with. The wave is unchanged - the queued bodies
## still arrive, in their turn, as the ones on the floor die - so a deep level is
## fought in waves that fit the frame rather than in a crowd that does not.
const BUDGET_SLOW_MS := 20.0
const BUDGET_FAST_MS := 14.0
const BUDGET_FLOOR := 6
const BUDGET_INTERVAL := 0.75
const INTERACT_REACH := 3.4
const RETARGET_INTERVAL := 0.9
## The island's bodies are given no town to be peaceful about. `MobSenses` reads a
## non-finite centre as "there is no ring here", so the wave fights on every metre
## of its island instead of standing off from the middle of it.
const NO_SAFE_RING := Vector3.INF
## The budget a level spends before the co-op multiplier. It grows with the island
## and with the level inside it, so the tenth level of the tenth island is a wall
## and the second body in the party does not fight the first body's wave. A level
## is `LEVEL_LENGTH` of the tuned 26, so it fields half the bodies it used to.
const LEVEL_BUDGET := 26.0 * LEVEL_LENGTH
const ISLAND_GROWTH := 1.26
const WAVE_GROWTH := 1.13
const ENEMY_COUNT_SCALE := 0.75
const OPENING_SPAWN_SCALE := 0.75
const LIGHT_FOREST_START := 4
const LIGHT_FOREST_SCALE := 0.75
const EARLY_SPAWN_MAX_LEVEL := 5
const EARLY_SPAWN_INTERVAL_MULT := 2.2
const STARTING_BANDAGES := 3
const EARLY_BROOD_PACK := 2
const EARLY_EMPTY_FIELD_WAIT := 0.75
const BOSS_COST := 10.0
## One regular flyer per three levels. The Caldera starts its own progression.
const FLYING_LEVEL_STEP := 3
## The run opens under its own line. Level one is the first wave a new player
## swings at, so the health dial starts 30% under the curve above and is back on
## it by the opening island's last level: the ramp is the first island's own
## length, so the next island keeps the curve untouched. Only the pool is eased -
## `rate` is not, because a soft opening is a shorter fight, not a slower one.
const OPENING_HEALTH_SCALE := 0.72

## The island's edge is not a wall. A body may walk out past the treeline into the
## fog - the ground runs `RogueliteStage.OUTER_DEPTH` further - and this is what
## answers for it: a warning first, and then the middle of the map and a share of
## whatever life the body has left. `BOUNDS_COST` is a share of the *current* pool,
## so it can never be the blow that kills somebody.
const BOUNDS_SECONDS := 6.0
const BOUNDS_COST := 0.3


## What every faction fields. `cost` is the budget a body
## spends; `kind` is which class builds it.
const FACTIONS := {
	"watchers": [
		{"kind": "watcher", "species": "hollow_runt", "cost": 1.0, "weight": 5},
		{"kind": "watcher", "species": "hollow_warden", "cost": 3.0, "weight": 4},
		{"kind": "archer", "species": "hollow_warden", "cost": 4.0, "weight": 2},
		# The Hollow's caster earns its place from level five: one random fire
		# rite, the new Fire Ray among them. It costs a bowman and then some -
		# a line spell is worth more than a single arrow - and it stays rare so
		# a wave still reads as the wood's bodies with a caster in it.
		{"kind": "caster", "species": "hollow_warden", "cost": 4.5,
			"weight": 3, "min_level": 5},
		{"kind": "flying", "species": "cursed_grimoire", "cost": 3.5,
			"weight": 2, "min_level": 2},
		{"kind": "ocular", "species": "ocular_spider", "cost": 6.0,
			"weight": 2, "min_level": 4, "egg_sac": false, "can_elite": false},
		{"kind": "ocular", "species": "ocular_spider", "cost": 9.0,
			"weight": 1, "min_level": 7, "egg_sac": true, "can_elite": false},
	],
	"demons": [
		{"kind": "devil", "species": "spawn", "cost": 1.0, "weight": 5},
		{"kind": "devil", "species": "hell_goat", "cost": 2.0, "weight": 4},
		{"kind": "devil", "species": "succubus", "cost": 3.0, "weight": 3},
		{"kind": "devil", "species": "beast", "cost": 3.5, "weight": 2},
		{"kind": "devil", "species": "gargoyle", "cost": 4.5, "weight": 1},
		{"kind": "flying", "species": "screech_bat", "cost": 2.5, "weight": 3},
		{"kind": "ocular", "species": "ocular_spider", "cost": 6.0,
			"weight": 2, "min_level": 4, "egg_sac": false, "can_elite": false},
		{"kind": "ocular", "species": "ocular_spider", "cost": 9.0,
			"weight": 1, "min_level": 7, "egg_sac": true, "can_elite": false},
	],
	"caldera": Sanctuary.ESCORT,
	"tideborn": [
		{"kind": "tideborn", "species": "anchor_brute", "cost": 5.5, "weight": 3},
		{"kind": "tideborn", "species": "reef_crab", "cost": 2.2, "weight": 6},
		{"kind": "tideborn", "species": "fin_stalker", "cost": 1.8, "weight": 5},
		{"kind": "tideborn", "species": "abyssal_mortar", "cost": 4.2, "weight": 4, "can_elite": false},
	],
	"frostbound": [
		{"kind": "frostbound", "species": "glacier_ram", "cost": 5.5, "weight": 3},
		{"kind": "frostbound", "species": "shard_hound", "cost": 1.6, "weight": 5, "can_elite": false},
		{"kind": "frostbound", "species": "rime_sapling", "cost": 2.4, "weight": 5},
		{"kind": "flying", "species": "frost_valkyrie", "cost": 3.2, "weight": 3},
	],
	# The pit fields only its own blood clones, never the open islands' flyers.
	# A clone costs a ranger's worth and then some - fourteen, so a base budget of
	# 26 buys two - because a real kit, a dodge and a guard are worth more than a
	# warden's club. At seven the first pit a gate can hand a party (level two,
	# the earliest door out of the wood) stood four bodies on an open gate and
	# melee still could not get through it; half the crowd is the pit as it reads.
	"clones": [
		{"kind": "clone", "species": "", "cost": 14.0, "weight": 5},
		{"kind": "clone", "species": "", "cost": 14.0, "weight": 5},
	],
}

## The faction's final wave draws its signature biome boss from its seeded pool.
const BOSSES := {
	"watchers": [
		{"kind": "lich", "species": "the_lich", "cost": BOSS_COST, "boss": true},
	],
	"demons": [
		{"kind": "devil", "species": "gargoyle", "cost": BOSS_COST, "boss": true},
		{"kind": "flying", "species": "screech_bat", "cost": BOSS_COST, "boss": true, "life": 1.6},
	],
	"caldera": [
		{"kind": "sanctuary", "species": "brimstone_ram", "cost": BOSS_COST, "boss": true},
		{"kind": "flying", "species": "ashen_gargoyle", "cost": BOSS_COST, "boss": true, "life": 2.2},
	],
	"tideborn": [
		{"kind": "tideborn", "species": "sea_captain", "cost": BOSS_COST, "boss": true},
	],
	"frostbound": [
		{"kind": "frostbound", "species": "glacier_sovereign", "cost": BOSS_COST, "boss": true},
	],
	"clones": [{"kind": "clone", "species": "", "cost": BOSS_COST, "boss": true}],
}

const BIOME_BOSS_NAMES := {
	"wilderness": "THE LICH",
	"caves": "THE HOLLOW LORD",
	"sanctuary": "THE CALDERA LORD",
	"drowned_causeway": "ROTTEN SEA CAPTAIN",
	"pale_gorge": "GLACIER SOVEREIGN",
}

## Mid-act Wandering Mini-Boss pool per biome (~20% chance on Floor 3+ combat floors).
## Uses only preloaded or biome-native non-flying heavy threats so zero hitching occurs.
const WANDERING_MINIBOSSES := {
	"wilderness": [
		{"kind": "ocular", "species": "ocular_spider", "egg_sac": true, "cost": 8.0, "miniboss": true, "elite": true, "life": 2.2, "title": "OCULAR MATRIARCH"},
		{"kind": "devil", "species": "gargoyle", "cost": 7.0, "miniboss": true, "elite": true, "life": 2.2, "title": "WANDERING GARGOYLE"},
		{"kind": "clone", "species": "", "cost": 10.0, "miniboss": true, "elite": true, "life": 2.1, "title": "BLOOD NEMESIS"},
	],
	"caves": [
		{"kind": "devil", "species": "gargoyle", "cost": 7.0, "miniboss": true, "elite": true, "life": 2.2, "title": "DREAD GARGOYLE"},
		{"kind": "devil", "species": "beast", "cost": 7.0, "miniboss": true, "elite": true, "life": 2.3, "title": "HELLHOUND ALPHA"},
		{"kind": "clone", "species": "", "cost": 10.0, "miniboss": true, "elite": true, "life": 2.1, "title": "BLOOD NEMESIS"},
	],
	"sanctuary": [
		{"kind": "sanctuary", "species": "brimstone_ram", "cost": 8.0, "miniboss": true, "elite": true, "life": 2.2, "title": "BRIMSTONE JUGGERNAUT"},
		{"kind": "clone", "species": "", "cost": 10.0, "miniboss": true, "elite": true, "life": 2.1, "title": "BLOOD NEMESIS"},
	],
	"drowned_causeway": [
		{"kind": "tideborn", "species": "anchor_brute", "cost": 8.0, "miniboss": true, "elite": true, "life": 2.3, "title": "DREAD ANCHOR-BRUTE"},
		{"kind": "clone", "species": "", "cost": 10.0, "miniboss": true, "elite": true, "life": 2.1, "title": "BLOOD NEMESIS"},
	],
	"pale_gorge": [
		{"kind": "frostbound", "species": "glacier_ram", "cost": 8.0, "miniboss": true, "elite": true, "life": 2.3, "title": "GLACIER BEHEMOTH"},
		{"kind": "clone", "species": "", "cost": 10.0, "miniboss": true, "elite": true, "life": 2.1, "title": "BLOOD NEMESIS"},
	],
}

## Loop 1+ cross-biome invasion rosters: mobile native foes from each realm that
## fight cleanly in any arena (mixing & matching biomes together on Loop 1+!).
const INVASION_POOLS := {
	"wilderness": [
		{"kind": "watcher", "species": "hollow_warden", "cost": 3.0, "weight": 3},
		{"kind": "archer", "species": "hollow_warden", "cost": 4.0, "weight": 2},
		{"kind": "caster", "species": "hollow_warden", "cost": 4.5, "weight": 3},
		{"kind": "flying", "species": "cursed_grimoire", "cost": 3.5, "weight": 2},
		{"kind": "ocular", "species": "ocular_spider", "cost": 6.0, "weight": 2, "egg_sac": false, "can_elite": false},
	],
	"caves": [
		{"kind": "devil", "species": "hell_goat", "cost": 2.0, "weight": 3},
		{"kind": "devil", "species": "succubus", "cost": 3.0, "weight": 3},
		{"kind": "devil", "species": "beast", "cost": 3.5, "weight": 3},
		{"kind": "devil", "species": "gargoyle", "cost": 4.5, "weight": 2},
		{"kind": "flying", "species": "screech_bat", "cost": 2.5, "weight": 3},
	],
	"sanctuary": [
		{"kind": "sanctuary", "species": "brimstone_ram", "cost": 5.5, "weight": 4},
		{"kind": "flying", "species": "ashen_gargoyle", "cost": 2.5, "weight": 3},
	],
	"drowned_causeway": [
		{"kind": "tideborn", "species": "anchor_brute", "cost": 5.5, "weight": 3},
		{"kind": "tideborn", "species": "reef_crab", "cost": 2.2, "weight": 4},
		{"kind": "tideborn", "species": "fin_stalker", "cost": 1.8, "weight": 4},
	],
	"pale_gorge": [
		{"kind": "frostbound", "species": "glacier_ram", "cost": 5.5, "weight": 3},
		{"kind": "frostbound", "species": "shard_hound", "cost": 1.6, "weight": 4, "can_elite": false},
		{"kind": "frostbound", "species": "rime_sapling", "cost": 2.4, "weight": 4},
		{"kind": "flying", "species": "frost_valkyrie", "cost": 3.2, "weight": 3},
	],
}

## Loop 1+ cross-biome roaming bosses: biome bosses from all 5 realms that invade
## regular Loop combat floors like elites AND team up as Superbosses on `/5` floors!
const LOOP_ROAMING_BOSSES := [
	{"kind": "lich", "species": "the_lich", "biome": "wilderness", "cost": BOSS_COST, "title": "THE LICH"},
	{"kind": "devil", "species": "gargoyle", "biome": "caves", "cost": BOSS_COST, "title": "HOLLOW GARGOYLE"},
	{"kind": "flying", "species": "screech_bat", "biome": "caves", "cost": BOSS_COST, "title": "DREAD SCREECH BAT"},
	{"kind": "sanctuary", "species": "brimstone_ram", "biome": "sanctuary", "cost": BOSS_COST, "title": "BRIMSTONE RAM"},
	{"kind": "flying", "species": "ashen_gargoyle", "biome": "sanctuary", "cost": BOSS_COST, "title": "ASHEN GARGOYLE"},
	{"kind": "tideborn", "species": "sea_captain", "biome": "drowned_causeway", "cost": BOSS_COST, "title": "ROTTEN SEA CAPTAIN"},
	{"kind": "frostbound", "species": "glacier_sovereign", "biome": "pale_gorge", "cost": BOSS_COST, "title": "GLACIER SOVEREIGN"},
]

## Ordinary combat offers three reward contracts in the current run biome.
## A seeded coin toss replaces exactly one destination with the Blood Pit.

## Double describes the payout. Its price is rolled into the gate's trial_params.
const TRIAL_OPEN := "open"
const TRIAL_ELITE := "elite"
const TRIAL_DOUBLE := "double"
const TRIALS := [TRIAL_OPEN, TRIAL_ELITE, TRIAL_DOUBLE]
## What a faction's bodies are worth before depth is asked for. These are the
## base values: the island and wave curve below is one multiplier on all of them,
## so the three gates are a choice of *kind*, and how deep the party has gone is
## the same wall behind every one.
## Watchers are the yardstick - a body and a club. Demons carry their own mass:
## far more pool and a heavier blow, bought with the small spawns that make up
## most of their crowd. Clones sit between and fight like a ranger.
##
## These are what a faction is worth *at depth*. The party's first island is not
## fought at depth: a gate taken at level one would otherwise hand a new band the
## caves' 45% heavier pool, 35% heavier blow and faster swing on its first wave,
## which is a wall in front of the one fight that teaches the game. `faction_scale`
## eases every "harsher than the yardstick" dial in over the opening island, so the
## three doors are one fight at level one and three characters by level ten.
const DEMON_TUNING := {"health": 1.45, "rate": 1.05, "damage": 1.35}
const FACTION_TUNING := {
	"watchers": {"health": 1.0, "rate": 1.0, "damage": 1.0},
	"demons": DEMON_TUNING,
	"caldera": DEMON_TUNING,
	"tideborn": {"health": 1.18, "rate": 1.04, "damage": 1.12},
	"frostbound": {"health": 1.15, "rate": 1.06, "damage": 1.12},
	# A clone is a ranger's body with a ranger's kit, so it does not need a
	# multiplier to be dangerous: its pool is 85% of a ranger's and its blows 45%
	# of one, and what it carries is what an early party can beat. A body left
	# standing in the pit's second wave falls in about ten seconds, the same
	# order as the wood; what makes the pit the hard gate is the kit and the AI.
	"clones": {"health": 0.85, "rate": 1.0, "damage": 0.45},
}
## Where a faction's dials *start* the run, before its own character is earned.
## A dial that is not listed opens on the yardstick's 1.0 - the same fight another
## gate would have stood - and the faction's `FACTION_TUNING` value is what it
## becomes by the last level of the opening island.
##
## Only a faction that is *harsher* than the yardstick needs an entry, and only
## where the yardstick alone would still be a wall. The caves are that gate: their
## crowd is the biggest of the three at any budget (their bodies are the cheapest
## per cost) and their bodies the heaviest, so a party taking that door on level one
## answered 1.6x the wood's total pool and two and a half times its landed blows - a
## level that cannot be played, not a level that is hard. A demon's blow therefore opens a
## third under its authored weight and the gate earns the whole of it by level ten,
## when the party has nine chests behind it; the pool opens a tenth under, because
## the caves' mass is the faction and a heavy body with a light fist is still the
## wrong body for this gate. Their cadence is not eased: a softer opening is a
## shorter fight, never a slower one.
const FACTION_OPENING := {
	"demons": {"health": 0.9, "damage": 0.65},
}
## Where the three gates stand: a tight arc right behind the Peddler, Skill Tree,
## and reward chests so players never have to hike across the whole arena after clearing.
const GATE_REACH := 9.0
const GATE_FAN := 0.62

var world = null
var stage = null
# A door is an uncommitted reservation, never a second gameplay field. The
# ticket names this host decision, including on a guest still building it.
var _next_ticket := 0
var _stage_ticket := 0
var _door: Dictionary = {}
var _work: GatePreparation
var _built := false
var _encounter_sent := false
var _held: Array[Dictionary] = [] # reliable receipts from the first blocked state onward
var _loading: Label
var _primed: Dictionary = {} # label -> detached, readied map-sweep body
var _opening: Dictionary = {} # unspent wave roll, RNG stamps and party reservation
var _guest_assembling := false
var _requester := 0
var _hint_expires := 0
const MAX_GATE_RECEIPTS := 8192
const RITE_SALT := 0x5bd1e995
var players: Dictionary = {}      # peer_id -> RoguelitePlayer
var run_active := false
var run_seed := 0
var _piece_serial := 0
## The island a level stands on, 0-based. It is `(level - 1) / LEVELS_PER_ISLAND`.
var stage_index := 0
var biome_id := "wilderness"
## The campaign biome remains locked while `biome_id` can visit the Blood Pit.
var run_biome_id := "wilderness"
## Main biomes already visited in the current 5-biome loop (never repeats until next loop).
var visited_biomes: Array = []
## Loop 1+ cross-biome invaders currently breaching this floor.
var _guest_biomes: Array = []
var stage_variation := 0
## Shapes already visited in this biome's current set of five. Merely
## preparing a door must never spend one or change the next draw.
var _variations: Dictionary = {}
## The level inside its island, 1..5. The global level is
## `stage_index * LEVELS_PER_ISLAND + wave`.
var wave := 0
var level := 0
## Endless ascension loop counter (0 = initial Floors 1..25 run; 1+ = Loop N).
var loop_count := 0
var wave_active := false
## The level has been fought out and its rewards stand on the dirt.
var level_cleared := false
var boss_level := false
# Settle the faction boss's spent casualty receipt outside the damage stack,
# after the wipe check (a final rupture can hit both sides).
var _boss_fell := false
## The uncounted market floor. `shop_level` means a trading floor is live (the
## market); `market_level` marks it as the market. Both are false on fights.
var shop_level := false
var market_level := false
## A guest's copy of the host's purse. The host reads its own `Warband` total;
## a guest cannot see that machine's `PlayerState`, so the wire carries the total
## after every change and this is what the plate reads.
var gold_mirror := 0
var total_kills := 0
var keys_earned := 0
var draft_offers: Dictionary = {} # serial -> {peer_id: Array[String]}
var shop_wares: Dictionary = {}   # serial -> {peer_id: Array[Dictionary]}
var market_dummy: TrainingDummy
var _lessons_used: Dictionary = {}  # player id -> purchases on this floor
var _shop_rolls: Dictionary[int, Vector2i] = {} # player id -> market, gear on this floor
var _focused_detail: Props.ItemDetail
var _focus_cover := PhysicsRayQueryParameters3D.new()
## The contract the current level was fought under: its trial and the chest it
## promised. Set at run start, then by the gate the party takes.
var active_contract: Dictionary = {}
var _trial: Dictionary = {}
var _trial_clock := 0.0
var _blasts := TrialBlasts.new()
## The crowd the frame has earned: how many bodies the island keeps on the floor
## right now, between `BUDGET_FLOOR` and the depth cap (`_live_cap`). 0 until the
## island has measured a frame, which reads as the depth cap.
var _earned_cap := 0
## Whether this world has already asked for the run's crowds (`_warm_every_crowd`).
var _crowd_asked := false
## The frame as the engine last drew it, milliseconds, smoothed.
var _frame_ms := 0.0
var _budget_clock := 0.0
## The route board rolls on its own generator so it cannot perturb the reward
## or mob rolls when code order changes.
var _route_rng := RandomNumberGenerator.new()
## A casting body's rite rolls on its own generator too: adding a spell to an
## archer must not shift the run's reward or mob sequence, which is the same
## reason the route board has its own.
var _rite_rng := RandomNumberGenerator.new()
## The admin console's gate roll counter. The route board is deterministic in
## `run_seed` and the level, so a "roll again" press is the one thing that has to
## move the seed: it is folded into the gate's own seed and reset with the run.
var _gate_salt := 0
## The exact next-level contracts rolled when a match settled. The market
## re-stands these portals instead of rolling again, so shopping never changes
## the destinations or promises waiting on the other side.
var _board_contracts: Array[Dictionary] = []
## Which bodies have already been paid the chest's gold/armour. A choice chest
## is opened again by the same body until it picks; the payout happens once.
var _chest_paid: Dictionary = {}
## Outstanding floor rewards: serial -> owner, or 0 for the party's Key chest.
## Opening a lid revives once; a settled pick or no-choice payout clears the debt.
## Wild caches and leftovers were not dealt for this floor and do not gate it.
var _owed_chests: Dictionary[int, int] = {}
## True once this level's first reward chest has raised the downed.
var _level_raised := false
## True once a player has touched any chest on this floor (unsealing exit portals
## immediately so players can rush ahead or skip unclaimed chests without ever getting stuck).
var _chest_touched := false
## Opt-in Risk Shrine state: pending arms the next floor through the portal;
## active reflects the multiplier running on the current floor.
var _pending_risk_mult := 0
var _pending_risk_tier := ""
var _risk_shrine_active := false
var _risk_chest_stood := false
var _floor_clear_paid := false
## Mid-act Wandering Mini-Boss state for the current combat floor.
var _miniboss_active := false
var _miniboss_title := ""
var _miniboss_slain := false
## Opt-in Gilded Treasure Mound Boss Ambush state on cleared mid-act floors:
## 0 = pending/none, 1 = ambush boss active, 2 = ambush boss defeated.
var _optin_boss_state := 0
var _optin_mound_serial := 0
var _floors_without_gear_chest := 0
var _risk_curse := ""
var _risk_mult := 0
var _risk_reward_tier := ""
var _risk_shrine_serial := 0
## Carrot-on-a-stick pity counter: floors elapsed since last high-tier pivot weapon drop.
var _floors_since_pivot := 0

var _rng := RandomNumberGenerator.new()
var _fortune_rng := RandomNumberGenerator.new()
var _saved: Dictionary = {}
## Return destinations survive disconnects independently of live bodies.
var _town_returns: Dictionary[int, bool] = {}
var _mobs: Array = []
## The bodies this level has already killed. A corpse leaves `_mobs` the frame it
## falls - it is no target - and leaves the world when the next level begins.
## Public because the session's death stream reads it: a body this director pulls
## out of `world.guards` the frame it dies is still a death every guest has to be
## told once, and a guest never told keeps its own copy standing with its health
## bar over a body that is already a corpse here.
var corpses: Array = []
var _mob_specs: Dictionary = {}   # instance id -> spec
var _mob_events: Dictionary = {}  # name -> live authoritative constructor event
var _replicas: Dictionary = {}  # label -> node, or null once terminal this floor
var _synced_living := -1
var _deferring_prop_gone := false
var _defer_prop_gone: Array[Dictionary] = []
var _brood: Brood
var practice: Practice
var field_relics: FieldRelics
var elite_rites: EliteConductor
var _fire_mirror := InfernalMirror.new()
var _fire_live: Dictionary = {} # caster name + cast serial -> most recent live phase
var _blood_serial := 0  # never advances the faction serial used to outfit clones
var _floor_serial := 0  # a same-level admin reload is a new field, too
var _props: Array = []
var _props_by_serial: Dictionary = {}
var _opened: Dictionary = {}
## Which peers have already taken a chest's offer. One box, one helping: a chest
## is stood for one soul and spends itself when that soul picks.
var _users: Dictionary = {}
var _queue: Array[Dictionary] = []
## Keep the original roll for the admin board, independent of arrival order.
var _roster: Array[Dictionary] = []
## The crowd's own generator: where a whole-map level's bodies stand. It is
## separate from `_rng` for the reason the route board is - posting a crowd must
## not move the roll that buys the chests - and it is seeded from the run and the
## level, so the same run stands the same crowd in the same places twice.
var _crowd_rng := RandomNumberGenerator.new()
var _spawn_clock := 0.0
var _placement_retry := 0.0 # Backpressure on a full floor, not the wave's clock.
## Bodies this level's queue has already fielded: the next wait comes off the
## queue's own progress (`spawn_interval`).
var _spawn_done := 0
var _retarget_clock := 0.0
var _archetype_clock := 0.0
var _vibrant_fx_clock := 0.0
var _hud_emit_cd := 0.0
var _serial := 0
var _mob_serial := 0
var _down_clock := 0.0
## The inventory and character bindings arrive on independent reliable streams.
var _pending_inventory: Dictionary = {} # peer -> latest absolute inventory receipt
## Standing damage fields: a shot's own aura, a thrown void, a body's shockwave.
## One list, ticked at four a second, so a zone costs a dictionary and not a node.
var _zones: Array = []
## Shared by all party members; each wound retains its own source for kills.
var elements := Elements.new()
var _proc_serial := 0
var _proc_visuals: Dictionary = {}
var _proc_received_serial := 0
## Whole percentage points toward the next Bonus Chests payout.
var _chest_progress := 0
## The shared clear has its own remainder; personal scraps follow the runner,
## not a transient peer number. Two one-gold kills at half rate pay one coin.
var _gold_remainder: Dictionary = {}
## One synchronous powder chain can kill a crowd. Keep every killer's scaled
## receipt, but seal the purse file and send the resulting field state once.
var _blast_gold := -1
var _blast_casualty := false
var _client := false
## `{peer: seconds}` - how long each run body has been standing outside the island's
## fight ring. Cleared the frame the body comes back in.
var _outside: Dictionary = {}
## How long since the warning last went out, so a stray is told once a second and
## not once a frame.
var _outside_notice := 0.0
## Maximum seconds a peer may remain `floor_pending` (invulnerable while mounting
## a floor) before the host releases them into play.
const FLOOR_PENDING_TIMEOUT := 20.0
var _pending_floor_clock: Dictionary = {}
## Disconnected guests' run builds keyed by `player_id` for mid-run reconnects.
var _suspended_builds: Dictionary = {}
## Coalesced per-tick non-structural state broadcast flag.
var _state_dirty := false
var _state_flush_queued := false
## Batching buffer for burst spawns (e.g. Ocular spiderling broods).
var _batching_mobs := false
var _mob_batch: Array = []
var _clearing_all := false
## Co-op gate ready-check countdown (`serial == 0` for town waygate, `> 0` for run portal).
const GATE_VOTE_SECONDS := 5.0
var _gate_vote: Dictionary = {}
var _gate_vote_mirror: Dictionary = {}


# --- lifecycle -------------------------------------------------------------

func setup(world_node: Node3D) -> void:
	world = world_node
	_client = bool(world.get("_client")) if world != null else false
	_warm_every_crowd()
	DevilScript.poll_creatures()
	field_relics = FieldRelics.new()
	field_relics.name = "FieldRelics"
	add_child(field_relics)
	field_relics.setup(self)
	elite_rites = EliteConductor.new(self)
	practice = Practice.new()
	practice.name = "FieldPractice"
	add_child(practice)
	practice.setup(self)


func is_running() -> bool:
	return run_active


func is_client() -> bool:
	return _client


func player_for(body) -> Variant:
	if body == null or not is_instance_valid(body):
		return null
	for peer in players:
		var run = players[peer]
		if run != null and is_instance_valid(run) and run.body == body:
			return run
	return null


func player_of_peer(peer_id: int):
	return players.get(peer_id)


## The run a body is inside, `null` when no live run owns it. The character
## screen reads the run's own armour through this: a chest's piece lives on the
## run, not in the roster, so the body inside it is the only place it exists.
func run_of_player(player_id: int) -> Variant:
	if player_id <= 0:
		return null
	for peer in players:
		var run = players[peer]
		if is_instance_valid(run) and run.player_id == player_id:
			return run
	return null


## Run armor temporarily takes precedence over the player's town gear.
func armor_for_player(player_id: int) -> Dictionary:
	var run = run_of_player(player_id)
	if run == null:
		return {}
	var raw: Variant = run.armor
	return raw if raw is Dictionary else {}




## The upgrades the run has taken on a body, in the pool's own order: one row per
## card with its stack count. Empty outside a run, which is what the screen says
## when no island is live.
func upgrades_for_player(player_id: int) -> Array[Dictionary]:
	var run = run_of_player(player_id)
	if run == null or run.engine == null:
		return []
	return run.engine.mod_list()


func local_peer() -> int:
	if world == null or world.get("controller") == null:
		return 1
	return int(world.controller.local_peer_id)


func party_size() -> int:
	# The first gate prepares before runners are bound. Once in the field,
	# count the actual players for both the wave and each enemy's stats.
	if not players.is_empty():
		return players.size()
	var session = _session()
	if session != null and session.has_method("peer_count"):
		return maxi(1, int(session.peer_count()))
	return 1


## BEGIN. Host only: starts a fresh seed, carries the party's own kit onto the
## island, stands level one under their feet and sends its wave. A guest's press
## is a request to the host.
func start_run() -> Dictionary:
	return _start(false)


func request_start_run() -> Dictionary:
	return _start(true)


func is_preparing() -> bool:
	return not _door.is_empty()


# The floor serial increases across runs, including same-ground levels. Zero
# is the campaign. Pose datagrams must not carry bodies across this boundary.
func pose_field() -> int:
	return _floor_serial if run_active else 0


static func is_detour_biome(id: String) -> bool:
	return id in DETOUR_BIOMES


static func is_optional_contract(contract: Dictionary) -> bool:
	return bool(contract.get("blood_arena", false)) or bool(contract.get("biome_detour", false)) \
		or bool(contract.get("optional", false))


func _request_door(biome: String, chosen_seed: int, index: int, target: int,
		variation: int, contract: Dictionary, market: bool = false) -> void:
	_next_ticket += 1
	var plan := {"t": "gate_prepare", "ticket": _next_ticket, "biome": biome,
		"seed": chosen_seed, "index": index, "level": target, "variation": variation}
	if market:
		plan["market"] = true
	if bool(contract.get("blood_arena", false)):
		plan["blood_arena"] = true
	if bool(contract.get("biome_detour", false)):
		plan["biome_detour"] = true
	if bool(contract.get("loop_advance", false)):
		plan["loop_advance"] = true
		plan["target_loop"] = int(contract.get("target_loop", loop_count + 1))
	elif loop_count > 0:
		plan["target_loop"] = loop_count
	_broadcast(plan)
	_prepare(plan, contract)


func _prepare(plan: Dictionary, contract: Dictionary = {}) -> void:
	_door = plan
	_built = false
	_hint_expires = Time.get_ticks_msec() + 30000
	var session = _session()
	if session != null:
		if session.has_signal("role_changed") and not session.role_changed.is_connected(_door_role_changed):
			session.role_changed.connect(_door_role_changed)
		if session.has_signal("peer_left") and not session.peer_left.is_connected(_door_peer_left):
			session.peer_left.connect(_door_peer_left)
	_work = GatePreparation.new()
	add_child(_work)
	_show_loading()
	var job := _work
	await job.prepare(plan.biome, plan.seed, plan.index, plan.variation, plan.level, int(plan.get("target_loop", loop_count)))
	if job != _work or not is_inside_tree() or world.is_queued_for_deletion():
		return
	_built = true
	if _client:
		# State may arrive before or after our last local build frame. Never
		# hold the host, and never rebuild synchronously to catch it.
		_mount_guest_if_ready()
		return
	await _prepare_crowd(plan, contract, job)
	if job != _work:
		return
	var party := _collect_party()
	var market: bool = bool(plan.get("market", false))
	var blood_arena: bool = bool(plan.get("blood_arena", false))
	var biome_detour: bool = bool(plan.get("biome_detour", false))
	var is_detour: bool = blood_arena or biome_detour
	var loop_advance: bool = bool(plan.get("loop_advance", false))
	var starting: bool = plan.level == 1 and not market and not is_detour and not loop_advance
	var stale := party.is_empty() or (starting and run_active)
	if not stale:
		if market:
			stale = not run_active or market_level or level != int(plan.level) \
				or run_seed != plan.seed or not level_cleared or not _opened.has("chest") \
				or _board_contracts.is_empty()
		elif is_detour:
			stale = not run_active or is_detour_biome(biome_id) or level != int(plan.level) \
				or run_seed != plan.seed or not (level_cleared or shop_level) or not _opened.has("chest")
		elif loop_advance:
			stale = not run_active or level != FINAL_LEVEL or not boss_level or not _boss_fell \
				or not level_cleared or not _opened.has("chest") or not _chests_unlocked_gates() \
				or run_seed != plan.seed
		elif not starting:
			stale = not run_active or level + 1 != plan.level or run_seed != plan.seed \
				or not (level_cleared or shop_level) or not _opened.has("chest")
	if stale:
		_cancel_door()
		return
	_stage_ticket = plan.ticket
	if starting:
		_open_run(plan.seed, party, job.stage)
	elif market:
		_enter_market(plan.biome, job.stage)
	else:
		_enter_level(plan.level, plan.index, plan.biome, contract, job.stage)
	_broadcast_gate_open()
	_release_door()


# This fence follows the last reliable opening prop or mob, not merely the
# first state. A fast guest and a slow guest mount the exact same encounter.
func _broadcast_gate_open() -> void:
	if _stage_ticket != 0:
		_broadcast({"t": "gate_open", "ticket": _stage_ticket, "seed": run_seed})

# Shape and dress each exact body on the private ground, then take it out of
# the tree immediately: no AI/pose clock, collision, group query or packet can
# see a half-formed wave. Its first live step is still after _field_crowd.
func _prepare_crowd(plan: Dictionary, contract: Dictionary, job: GatePreparation) -> void:
	var step := posmod(int(plan.level) - 1, LEVELS_PER_ISLAND) + 1
	if bool(plan.get("market", false)) or plan.biome not in RUN_BIOMES:
		return
	var dice := RandomNumberGenerator.new()
	var rites := RandomNumberGenerator.new()
	var is_loop_advance: bool = bool(plan.get("loop_advance", false))
	var target_loop: int = int(plan.get("target_loop", loop_count + 1 if is_loop_advance else loop_count))
	if plan.level == 1 and not is_loop_advance:
		dice.seed = plan.seed
		rites.seed = plan.seed ^ RITE_SALT
	else:
		dice.state = _rng.state
		rites.state = _rite_rng.state
	var params: Dictionary = contract.get("trial_params", {})
	var budget := _budget_at(plan.index, step, float(params.get("budget_mult", 1.0)), target_loop)
	var party := _collect_party()
	var skip := job.stage.entry_posts(party.size())
	_opening = {"dice": dice.state, "rites": rites.state, "budget": budget, "trial": params, "skip": skip}
	var rolls := _roll_wave(plan.level, plan.biome, budget, params, dice, rites, target_loop)
	var opening := _opening_pack(rolls, plan.biome, target_loop)
	var posts := _crowd_posts(job.stage, plan.seed, plan.level, opening, skip)
	_opening.merge({"rolls": rolls, "after_dice": dice.state, "after_rites": rites.state, "posts": posts})
	var serial := 0 if (plan.level == 1 and not is_loop_advance) else _mob_serial
	job.phase = "Mustering"
	await job._next_frame()
	for i in posts.size():
		var spec := opening[i]
		var label := _wave_label(_prefix_for(spec.kind), plan.index, serial + i + 1)
		var mob = _birth_sweep(spec, label, posts[i], 1.0, job.stage)
		if spec.kind == "watcher":
			# The real spawn still consumes the same arm roll. Staging the rig's
			# hand now avoids a second weapon submission on the opening frame.
			mob.arm(_watcher_arm(dice))
		_primed[label] = [mob, spec.kind, mob.mob_id, posts[i]]
		await job._draw_reserved(mob)
	for i in party.size():
		if is_instance_valid(party[i]): await job._draw_reserved(party[i], skip[i])



func _mount_guest_if_ready() -> void:
	if not _built or not _encounter_sent or _held.is_empty() or _guest_assembling:
		return
	_guest_assembling = true
	var job := _work
	job.phase = "Mustering"
	var first: Dictionary = _held[0]
	# All initial mob receipts precede the fence. More live receipts may be
	# appended meanwhile; they follow this opening batch during replay.
	var opening_count := _held.size()
	await job._next_frame()
	for i in opening_count:
		var e := _held[i]
		if e.t != "mob" or e.get("field") != first.field or e.get("seed") != first.seed or _primed.has(e.name):
			continue
		var mob = _build_replica(e, job.stage)
		_primed[e.name] = [mob]
		await job._draw_reserved(mob)
	if not _primed.is_empty() and _door.biome in RUN_BIOMES:
		var party := _collect_party()
		var seats := job.stage.entry_posts(party.size())
		for i in party.size():
			if is_instance_valid(party[i]): await job._draw_reserved(party[i], seats[i])
	var receipts := _held
	_held = []
	_stage_ticket = _door.ticket
	_apply_state(receipts[0], _work.stage)
	var ready_bodies := _primed
	_primed = {}
	_release_door()
	for index in range(1, receipts.size()):
		var e := receipts[index]
		if e.t == "mob" and _current_field(e) and ready_bodies.has(e.name) and not (boss_level and level_cleared):
			var mob = ready_bodies[e.name][0]
			ready_bodies.erase(e.name)
			world.add_child(mob)
			mob.global_position = e.at
			_register_replica(e, mob)
		else:
			apply_event(e)
	for row in ready_bodies.values():
		row[0].queue_free()
	if _current_field(first):
		_report_mounted()


## The host need not wait for a renderer. Only the visitor whose stage is
## still private stays out of the fight. Old tickets cannot release a new hold.
func _report_mounted() -> void:
	var session = _session()
	if session == null:
		return
	var actor = world.controller.active_actor
	if is_instance_valid(actor):
		# Do not repeat a movement history sampled on the previous ground.
		world.controller.cancel_attack()
		world._cancel_revive()
		actor.reset_field_motion()
	session.clear_predictions()
	send_request({"t": "mounted", "seed": run_seed, "field": _floor_serial, "ticket": _stage_ticket})


func _door_role_changed(_role: String) -> void:
	_cancel_door()


func _door_peer_left(peer: int) -> void:
	if peer == _requester:
		_cancel_door()


func _cancel_door() -> void:
	if not is_preparing():
		return
	if not _client and is_instance_valid(world) and is_inside_tree():
		_broadcast({"t": "gate_cancel", "ticket": _door.ticket, "seed": _door.seed})
	_release_door()


func _release_door() -> void:
	# On commit the stage was reparented; on cancellation it dies with its
	# private space. A later completion cannot claim this or any newer job.
	for row in _primed.values():
		row[0].queue_free()
	_primed.clear()
	_opening.clear()
	_guest_assembling = false
	_encounter_sent = false
	_door = {}
	_held.clear()
	_requester = 0
	_built = false
	if is_instance_valid(_work):
		_work.queue_free()
	_work = null
	if is_instance_valid(_loading):
		_loading.hide()
	set_process(false)


func _exit_tree() -> void:
	_release_door()
	_restore_town_seats()


func _show_loading() -> void:
	if not is_instance_valid(_loading):
		var layer := CanvasLayer.new()
		layer.layer = 30
		add_child(layer)
		_loading = Label.new()
		layer.add_child(_loading)
		_loading.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
		_loading.offset_top = 44
		_loading.grow_horizontal = Control.GROW_DIRECTION_BOTH
		_loading.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_loading.add_theme_constant_override("outline_size", 5)
	_loading.show()
	set_process(true)
	_process(0.0)


func _process(_delta: float) -> void:
	if not is_preparing():
		set_process(false)
		return
	# A hint can precede its state; keep at most one, for a bounded time. A
	# late authoritative state contains everything needed to restart it.
	if _client and _built and _held.is_empty() and Time.get_ticks_msec() >= _hint_expires:
		_cancel_door()
		return
	var door_title := ("LOOP %d  ·  %s" % [int(_door.get("target_loop", loop_count + 1)), floor_name(_door.biome)]) \
		if bool(_door.get("loop_advance", false)) else floor_name(_door.biome)
	_loading.text = "%s  ·  %s" % [door_title,
		"Waiting for the gate" if _client and _built and not _guest_assembling else _work.phase]

func _start(live: bool) -> Dictionary:
	if is_preparing():
		return {"ok": false, "message": "The gate is already opening."}
	if run_active:
		return {"ok": false, "message": "A run is already live."}
	if _client:
		send_request({"t": "start"})
		return {"ok": true, "message": "The host is opening a run."}
	if world == null or world.get("controller") == null:
		return {"ok": false, "message": "The run needs the world around it."}
	var built := _collect_party()
	if built.is_empty():
		return {"ok": false, "message": "No body to put in the run."}
	var chosen_seed := randi() & 0x7fffffff
	if live:
		_request_door(_first_biome(), chosen_seed, 0, 1, 0, {})
	else:
		_open_run(chosen_seed, built, null)
	return {"ok": true, "message": "The run opens."}


func _open_run(chosen_seed: int, built: Array, prepared: RogueliteStage) -> void:
	run_seed = chosen_seed
	_rng.seed = run_seed
	run_active = true
	# Commit once on the host, never on a pending portal request, floor
	# transition or late join. The opening state carries the fresh session balance
	# and empty run supplies.
	world.warband.reset_gold()
	world.warband.reset_supplies()
	world.warband.add_supply("bandage", STARTING_BANDAGES)
	gold_mirror = gold()
	run_started.emit()
	var start_biome := _first_biome(0, "", chosen_seed)
	stage_index = 0
	run_biome_id = start_biome
	visited_biomes = [start_biome]
	_variations.clear()
	wave = 1
	level = 1
	loop_count = 0
	level_cleared = false
	shop_level = false
	market_level = false
	boss_level = false
	total_kills = 0
	keys_earned = 0
	draft_offers.clear()
	shop_wares.clear()
	_lessons_used.clear()
	_shop_rolls.clear()
	_chest_paid.clear()
	_pending_risk_mult = 0
	_pending_risk_tier = ""
	_risk_shrine_active = false
	_risk_chest_stood = false
	_floor_clear_paid = false
	_miniboss_active = false
	_miniboss_title = ""
	_miniboss_slain = false
	_guest_biomes.clear()
	_optin_boss_state = 0
	_optin_mound_serial = 0
	_risk_curse = ""
	_risk_mult = 0
	_risk_reward_tier = ""
	_risk_shrine_serial = 0
	_floors_since_pivot = 0
	_floors_without_gear_chest = 0
	active_contract.clear() # The starter promise needs the entering players' equipment.
	_route_rng.seed = run_seed
	_rite_rng.seed = run_seed ^ RITE_SALT
	_fortune_rng.seed = run_seed ^ 0x4672746e
	_gate_salt = 0
	_board_contracts.clear()
	# The crowd the last run's frames earned is not this machine's answer for this
	# one: the island measures its own frame before it thins anything.
	_earned_cap = 0
	_frame_ms = 0.0
	_budget_clock = 0.0
	# A run's prop serials start at one again: a stale `_opened` from the last run
	# would spend this run's first chest before it was ever touched.
	_opened.clear()
	_outside.clear()
	_outside_notice = 0.0
	_pending_floor_clock.clear()
	_suspended_builds.clear()
	_clear_gate_vote(true)
	_state_dirty = false
	_serial = 0
	_mob_serial = 0
	_blood_serial = 0
	_begin_island(_first_biome(), built, prepared)
	_begin_level()
	_broadcast_state(true)


func _first_biome(for_loop: int = 0, exclude_biome: String = "", seed_override: int = -1) -> String:
	# Loop 0 always opens in The Briarwood so new builds ramp gently before branching.
	# Loop 1+ starts in a seeded random biome from all 5 (never repeating the Floor 25 biome just cleared).
	if for_loop <= 0:
		return "wilderness"
	var candidates: Array[String] = []
	for b: String in RUN_BIOMES:
		if b != exclude_biome:
			candidates.append(b)
	if candidates.is_empty():
		candidates.assign(RUN_BIOMES)
	var base_seed := run_seed if seed_override < 0 else seed_override
	var pick_rng := RandomNumberGenerator.new()
	pick_rng.seed = (int(base_seed) ^ (for_loop * 0x517cc1b7) ^ 0x100B10) & 0x7fffffff
	return candidates[pick_rng.randi_range(0, candidates.size() - 1)]


func optin_boss_active() -> bool:
	return _optin_boss_state == 1


func unvisited_biomes() -> Array[String]:
	var already: Array = visited_biomes.duplicate()
	if already.is_empty() and run_biome_id in RUN_BIOMES:
		already.append(run_biome_id)
	var out: Array[String] = []
	for b: String in RUN_BIOMES:
		if b not in already:
			out.append(b)
	return out


func _loop_guest_biomes(at_level: int, host_biome: String, at_loop: int = -1) -> Array[String]:
	var eff_loop := loop_count if at_loop < 0 else at_loop
	var out: Array[String] = []
	if eff_loop <= 0 or host_biome not in RUN_BIOMES:
		return out
	var others: Array[String] = []
	for b: String in RUN_BIOMES:
		if b != host_biome:
			others.append(b)
	if others.is_empty():
		return out
	var inv_rng := RandomNumberGenerator.new()
	inv_rng.seed = (int(run_seed) ^ (eff_loop * 0x85ebca6b) ^ (at_level * 0xc2b2ae35) ^ host_biome.hash()) & 0x7fffffff
	for i in range(others.size() - 1, 0, -1):
		var j := inv_rng.randi_range(0, i)
		var tmp := others[i]
		others[i] = others[j]
		others[j] = tmp
	var count := mini(others.size(), 1 if eff_loop == 1 else 2)
	for idx in count:
		out.append(others[idx])
	return out


func loop_roaming_boss_count(at_loop: int = -1, at_level: int = 1) -> int:
	var lp := loop_count if at_loop < 0 else at_loop
	if lp <= 0:
		return 0
	var depth_bonus := 1 if at_level >= 10 else 0
	return mini(4, lp + depth_bonus)


func _draw_invasion_spec(force_elite: bool, guest_biome: String, eff_lvl: int,
		dice: RandomNumberGenerator, rites: RandomNumberGenerator, allow_flying: bool, eff_loop: int) -> Dictionary:
	var pool: Array = INVASION_POOLS.get(guest_biome, [])
	var rows: Array[Dictionary] = []
	var total := 0.0
	for raw in pool:
		if force_elite and not raw.get("can_elite", true):
			continue
		if not allow_flying and str(raw.get("kind", "")) == "flying":
			continue
		var w := float(raw.get("weight", 1.0))
		rows.append(raw)
		total += w
	if rows.is_empty():
		return {}
	var roll := dice.randf_range(0.0, total)
	var chosen: Dictionary = rows[rows.size() - 1]
	for row in rows:
		roll -= float(row.get("weight", 1.0))
		if roll <= 0.0:
			chosen = row
			break
	chosen = chosen.duplicate(true)
	if str(chosen.get("kind", "")) == "ocular":
		chosen["seed"] = dice.randi()
	if force_elite:
		chosen["elite"] = true
		chosen["cost"] = float(chosen.get("cost", 2.0)) * 1.6
		if not chosen.has("archetype"):
			var arch := MobArchetypes.roll_for_elite(dice, eff_lvl, false, eff_loop)
			if not arch.is_empty():
				chosen["archetype"] = arch
	return _draw_rite(chosen, eff_lvl, rites)


func _roll_wandering_miniboss(at_level: int, biome: String, at_loop: int = -1) -> Dictionary:
	var eff_loop := loop_count if at_loop < 0 else at_loop
	var eff_lvl := effective_level(at_level, eff_loop)
	if eff_lvl < 3 or biome not in RUN_BIOMES:
		return {}
	if posmod(at_level - 1, LEVELS_PER_ISLAND) + 1 == BOSS_EVERY:
		return {}
	var mb_rng := RandomNumberGenerator.new()
	mb_rng.seed = (int(run_seed) ^ (eff_lvl * 0x9e3779b1) ^ (biome.hash() * 31) ^ (_gate_salt * 104729) ^ 0x4E3E515) & 0x7fffffff
	if mb_rng.randf() >= WANDERING_MINIBOSS_CHANCE:
		return {}
	var pool: Array = WANDERING_MINIBOSSES.get(biome, WANDERING_MINIBOSSES["wilderness"])
	if pool.is_empty():
		return {}
	var chosen: Dictionary = (pool[mb_rng.randi_range(0, pool.size() - 1)] as Dictionary).duplicate(true)
	chosen["archetype"] = MobArchetypes.roll_tagged(mb_rng)
	if str(chosen.get("kind", "")) == "ocular":
		chosen["seed"] = mb_rng.randi()
	return chosen


## Mount fresh ground and move the party for every stage, even in the same biome.
func _begin_island(new_biome: String, field: Array = [], prepared: RogueliteStage = null) -> void:
	biome_id = new_biome
	# A new island is a new edge: nothing counted outside the last one applies.
	_outside.clear()
	_outside_notice = 0.0
	_pending_floor_clock.clear()
	_clear_gate_vote(true)
	wave_active = false
	level_cleared = false
	shop_level = false
	market_level = false
	boss_level = false
	queue_clear()
	_clear_stage_props()
	_free_mobs()
	_build_stage(prepared)
	_move_party_in(field if not field.is_empty() else _collect_party())
	_spawn_runners()
	state_changed.emit()


## First the opening wood (melee, bow and caster can all share a skin), then
## the demon pool in table order. Never walk the admin catalogue or instantiate
## a body to discover its resources. Boss-only rows follow their faction.
func _warm_every_crowd() -> void:
	const WatcherVisual = preload("res://scripts/warband/watcher_visual.gd")
	if _crowd_asked:
		return
	_crowd_asked = true
	for faction in FACTIONS:
		# The Caldera, Tideborn, and Frostbound native meshes live with their
		# bespoke arenas, not the generic collection. GatePreparation loads them.
		if faction in ["caldera", "tideborn", "frostbound"]: continue
		var devils: Array[String] = []
		for row: Dictionary in FACTIONS[faction] + BOSSES.get(faction, []):
			var species := str(row.get("species", ""))
			match str(row.get("kind", "")):
				"watcher", "archer", "caster":
					if WatcherVisual.SPECIES.has(species):
						DevilScript.Visual.warm_fitted(WatcherVisual.SPECIES[species])
				"devil": devils.append(species)
				"flying":
					DevilScript.Visual.warm_native("res://assets/characters/flying/ironwood_" + species + ".glb")
				"ocular":
					for id in ["ocular_spider", "ocular_spiderling"]:
						DevilScript.Visual.warm_native("res://assets/characters/ocular/ironwood_" + id + ".glb")
		DevilScript.warm_creatures(devils)


## Begin the counted level the run's counters currently name. A combat level
## rolls its wave; the boss level rolls the boss and its escort. Only the opening
## group is posted immediately. The market has its own uncounted constructor.
func _begin_level() -> void:
	_floor_serial += 1
	level = stage_index * LEVELS_PER_ISLAND + wave
	var kind := _kind_for_level(level)
	var is_detour := is_detour_biome(biome_id) and bool(active_contract.get("blood_arena", false))
	market_level = false
	shop_level = false
	boss_level = kind == "boss" and not is_detour
	level_cleared = false
	wave_active = false
	queue_clear()
	_roster.clear()
	_spawn_done = 0
	_spawn_clock = spawn_interval(0)
	_clear_stage_props()
	_free_mobs()
	if active_contract.is_empty():
		active_contract = _starter_contract()
	_trial = active_contract.get("trial_params", {})
	_trial_clock = 0.0
	var carried_mult := int(_trial.get("risk_mult", 0))
	var carried_tier := str(_trial.get("risk_tier", ""))
	if carried_mult < 2 and _pending_risk_mult >= 2:
		carried_mult = _pending_risk_mult
		carried_tier = _pending_risk_tier
		_trial = _trial.duplicate(true)
		_trial["risk_mult"] = carried_mult
		_trial["risk_tier"] = carried_tier
	_pending_risk_mult = 0
	_pending_risk_tier = ""
	_risk_shrine_active = carried_mult >= 2
	_risk_chest_stood = false
	_floor_clear_paid = false
	_miniboss_active = false
	_miniboss_title = ""
	_miniboss_slain = false
	_guest_biomes = _loop_guest_biomes(level, biome_id, loop_count)
	_optin_boss_state = 0
	_optin_mound_serial = 0
	var mb_entry: Variant = _trial.get("wandering_miniboss", {})
	if mb_entry is Dictionary and not (mb_entry as Dictionary).is_empty() and not boss_level and not is_detour:
		_miniboss_active = true
		_miniboss_title = str((mb_entry as Dictionary).get("title", "WANDERING MINI-BOSS"))
	_risk_mult = clampi(carried_mult, 2, 5) if _risk_shrine_active else 0
	_risk_reward_tier = (carried_tier if not carried_tier.is_empty() else _risk_tier_for_mult(_risk_mult)) if _risk_shrine_active else ""
	_risk_curse = ("%d× Level" % _risk_mult) if _risk_shrine_active else ""
	_risk_shrine_serial = 0
	wave_active = true
	# State owns teardown on a guest. Announce the new field BEFORE its first
	# reliable mob event, or the following state discards the new map sweep.
	_broadcast_state()
	var budget := wave_budget()
	if not _opening.is_empty() and _opening.dice == _rng.state and _opening.rites == _rite_rng.state \
			and _opening.budget == budget and _opening.trial == _trial:
		_rng.state = _opening.after_dice
		_rite_rng.state = _opening.after_rites
		_queue = _opening.rolls
	else:
		_queue = _roll_wave(level, biome_id, budget, _trial, _rng, _rite_rng)
	_roster = _queue.duplicate()
	_prepare_brood()
	_mount_stage_twist()
	if biome_id in RUN_BIOMES:
		_field_crowd()
	_stand_camp_props()
	if field_relics != null:
		field_relics.begin_floor()
	# The combat plate owns the live count; a birth or rupture changes it.
	# Don't keep a stale opening faction tally beside the actual total.
	var order := "Sweep the ground and its nests."
	if _risk_shrine_active:
		var loop_prefix := ("LOOP %d  ·  " % loop_count) if loop_count > 0 else ""
		order = "%s%d× RISK LEVEL  ·  %d× MONSTERS, ELITES & BOSSES  ·  %s CHEST ON CLEAR!" % [
			loop_prefix, _risk_mult, _risk_mult, _risk_reward_tier.to_upper()]
	elif biome_id == "arena":
		if is_instance_valid(stage):
			Sfx.play("arena_horn", stage.global_position + Vector3.UP * 3.0)
		order = ("LOOP %d  ·  THE BLOOD ARENA  ·  %.1f× SWARMS & CHAMPION CLONES!" % [loop_count, loop_swarm_mult()]) \
			if loop_count > 0 else "THE BLOOD ARENA  ·  2× KILL GOLD & CHAMPION'S HOARD  ·  HOLD THE PIT!"
	elif _miniboss_active:
		order = "WANDERING MINI-BOSS  ·  %s STALKS FLOOR %d!  (+BONUS HOARD ON CLEAR)" % [_miniboss_title, level]
	elif biome_id == "drowned_causeway":
		order = "THE DROWNED CAUSEWAY  ·  TIME YOUR DASHES THROUGH CRASHING SURGE WAVES!"
	elif biome_id == "pale_gorge":
		order = "THE PALE GORGE  ·  SHATTER MONOLITHS & SLING ACROSS SHEER ICE!"
	elif loop_count > 0:
		order = "LOOP %d  ·  FLOOR %d  ·  %.1f× SWARMS & TAGGED CHAMPION HORDE!" % [loop_count, level, loop_swarm_mult()]
	elif not stands_whole_map():
		order = "Defeat the incoming waves and clear the nests."
	if boss_level and not _risk_shrine_active:
		var boss_title := str(BIOME_BOSS_NAMES.get(biome_id, "THE BIOME BOSS"))
		if loop_count > 0:
			_status("LOOP %d SUPERBOSS FLOOR  ·  %d× AMPLIFIED CROSS-REALM SUPERBOSSES DESCEND!" % [loop_count, loop_boss_count()], 6.0)
		else:
			_status("BOSS FLOOR  ·  DEFEAT %s FOR ITS HOARD & BOSS ASCENSION CHEST!" % boss_title, 5.0)
	elif loop_count > 0 and not _guest_biomes.is_empty() and not _risk_shrine_active and biome_id != "arena":
		var inv_names := PackedStringArray()
		for gb in _guest_biomes:
			inv_names.append(floor_name(str(gb)))
		_status("LOOP %d BREACH!  %s INVADES %s  ·  ROAMING BOSSES & %.1f× SWARMS!" % [
			loop_count, " & ".join(inv_names), floor_name(biome_id), loop_swarm_mult()], 5.5)
	else:
		_status(order, 5.0 if (_risk_shrine_active or loop_count > 0 or _miniboss_active) else 3.5)
	_broadcast_state()


# Both the private entry and a direct tool roll exactly this roster. Preview
# dice are independent: cancelling a door cannot spend the live field's RNG.
# A Risk Shrine multiplier (2x..5x) literally multiplies the entire level's
# monsters, flyers, elites, and bosses by rolling N full level copies.
func _roll_wave(at_level: int, biome: String, budget: float, params: Dictionary,
		dice: RandomNumberGenerator, rites: RandomNumberGenerator, at_loop: int = -1) -> Array[Dictionary]:
	var eff_loop := loop_count if at_loop < 0 else at_loop
	var risk_mult := clampi(int(params.get("risk_mult", 1)), 1, 5)
	if risk_mult <= 1 and eff_loop <= 0:
		return _roll_single_wave(at_level, biome, budget, params, dice, rites, eff_loop)
	var bosses_list: Array[Dictionary] = []
	var elites_list: Array[Dictionary] = []
	var regulars_list: Array[Dictionary] = []
	for _copy in risk_mult:
		for spec: Dictionary in _roll_single_wave(at_level, biome, budget, params, dice, rites, eff_loop):
			if bool(spec.get("boss", false)):
				bosses_list.append(spec)
			elif bool(spec.get("elite", false)):
				elites_list.append(spec)
			else:
				regulars_list.append(spec)
	var rolled: Array[Dictionary] = []
	rolled.append_array(bosses_list)
	rolled.append_array(elites_list)
	rolled.append_array(regulars_list)
	return rolled


func _roll_single_wave(at_level: int, biome: String, budget: float, params: Dictionary,
		dice: RandomNumberGenerator, rites: RandomNumberGenerator, at_loop: int = -1) -> Array[Dictionary]:
	var eff_loop := loop_count if at_loop < 0 else at_loop
	var eff_lvl := effective_level(at_level, eff_loop)
	var rolled: Array[Dictionary] = []
	var extra := int(params.get("extra_elites", 0))
	var step := posmod(at_level - 1, LEVELS_PER_ISLAND) + 1
	var faction := str(StageScript.biome(biome).faction)
	var sanctuary := biome == "sanctuary"
	var causeway := biome == "drowned_causeway"
	var gorge := biome == "pale_gorge"
	var escort: Array = FACTIONS[faction]
	var is_blood_arena := bool(params.get("blood_arena", false))
	var guest_biomes: Array = _loop_guest_biomes(at_level, biome, eff_loop) if (eff_loop > 0 and not is_blood_arena) else []
	if step == BOSS_EVERY and not is_blood_arena:
		var pool: Array = BOSSES[faction]
		var num_bosses := loop_boss_count(eff_loop)
		var used_sb: Array[String] = []
		var cross_boss_pool: Array[Dictionary] = []
		if eff_loop > 0:
			for rb: Dictionary in LOOP_ROAMING_BOSSES:
				if str(rb.get("biome", "")) != biome:
					cross_boss_pool.append(rb)
		for b_idx in num_bosses:
			var boss: Dictionary
			if eff_loop > 0 and b_idx > 0 and not cross_boss_pool.is_empty():
				var pick_idx := dice.randi_range(0, cross_boss_pool.size() - 1)
				boss = (cross_boss_pool[pick_idx] as Dictionary).duplicate(true)
				cross_boss_pool.remove_at(pick_idx)
				boss["boss"] = true
			else:
				boss = (pool[dice.randi_range(0, pool.size() - 1)] as Dictionary).duplicate(true)
			if eff_loop > 0:
				var sb_id := SuperbossFx.roll(dice, used_sb)
				used_sb.append(sb_id)
				boss["superboss"] = sb_id
				if b_idx > 0 or (eff_loop >= 2 and dice.randf() < 0.65):
					boss["archetype"] = MobArchetypes.roll_tagged(dice)
			rolled.append(_draw_rite(boss, eff_lvl, rites))
		budget -= BOSS_COST
	elif biome == "arena" or is_blood_arena:
		# Blood Arena fields full-kit red clones (cost 14 each). Early floors (1-4)
		# keep the pit to regular clones so early builds aren't flattened by elite/tagged
		# clones; champions ramp in cleanly from mid-game onward!
		if eff_lvl >= 21:
			extra += 3
		elif eff_lvl >= 14:
			extra += 2
		elif eff_lvl >= 5:
			extra += 1
		elif int(params.get("risk_mult", 1)) >= 2 and eff_lvl >= 4:
			extra += 1
	elif step >= 2 or int(params.get("risk_mult", 1)) >= 2 or eff_loop > 0:
		extra += 1
		if eff_lvl >= 3 and step != BOSS_EVERY:
			extra += 1
		if eff_lvl >= 10 and step != BOSS_EVERY:
			extra += 1
		if eff_lvl >= 16 and step != BOSS_EVERY and not sanctuary:
			extra += 1
		if eff_lvl >= 21 and step != BOSS_EVERY and not sanctuary:
			extra += 1
	# Reserve the normal flyer slots before charging the guaranteed elite.
	# On a small floor the elite can be the last spend across the budget,
	# rather than a costly elite randomly removing the first flying threat.
	var elite_cost := 0.0
	var flying_cap := ceili(float(step if (sanctuary or gorge) else at_level) / float(FLYING_LEVEL_STEP)) + eff_loop
	if eff_loop <= 0 and at_level >= LIGHT_FOREST_START and at_level <= LEVELS_PER_ISLAND:
		flying_cap = ceili(flying_cap * LIGHT_FOREST_SCALE)
	var elite_flyers := 0
	for _i in extra:
		var allow_fly_elite := (not sanctuary and not gorge) or (elite_flyers < flying_cap)
		var elite := _draw_spec(true, eff_lvl, biome, dice, rites, allow_fly_elite, eff_loop)
		if not elite.is_empty():
			if elite.kind == "flying":
				elite_flyers += 1
			rolled.append(elite)
			elite_cost += float(elite.cost)
	# Elites can fill a flying slot; a faction boss is a separate objective.
	# A full global allotment would spend the Sanctuary or Pale Gorge opener on
	# flyers before a single heavy ram or hound could take the field.
	var flying_left := flying_cap
	var ground_slot := 0
	for spec in rolled:
		if spec.kind == "flying" and not spec.get("boss", false):
			flying_left -= 1
		elif sanctuary and spec.species == Sanctuary.RAM.species and not spec.get("boss", false):
			ground_slot += 1
	# Share the allotment across eligible species instead of filling it with
	# only the first flyer in the faction's table.
	while flying_left > 0:
		var added_flying := false
		for row: Dictionary in escort:
			if flying_left <= 0:
				break
			if row.kind != "flying" or eff_lvl < int(row.get("min_level", 0)):
				continue
			var cost := float(row.cost)
			if budget < cost:
				continue
			var f_spec: Dictionary = row.duplicate(true)
			if eff_loop > 0 and dice.randf() < loop_champion_chance(eff_loop):
				f_spec["elite"] = true
				f_spec["archetype"] = MobArchetypes.roll_tagged(dice)
			rolled.append(f_spec)
			budget -= cost
			flying_left -= 1
			added_flying = true
		if not added_flying:
			break
	budget -= elite_cost
	var champ_chance := loop_champion_chance(eff_loop)
	var mortar_count := 0
	for existing_spec: Dictionary in rolled:
		if str(existing_spec.get("species", "")) == "abyssal_mortar":
			mortar_count += 1
	# Guarantee every Causeway / Pale Gorge floor showcases its native roster
	# without overspending early-act or boss-floor budgets.
	if causeway:
		var is_boss_step := step == BOSS_EVERY
		var core_tide: Array[Dictionary] = [
			{"kind": "tideborn", "species": "anchor_brute", "cost": 5.5},
			{"kind": "tideborn", "species": "abyssal_mortar", "cost": 4.2, "can_elite": false},
			{"kind": "tideborn", "species": "reef_crab", "cost": 2.2},
			{"kind": "tideborn", "species": "reef_crab", "cost": 2.2},
			{"kind": "tideborn", "species": "fin_stalker", "cost": 1.8},
			{"kind": "tideborn", "species": "fin_stalker", "cost": 1.8},
		]
		if not is_boss_step:
			core_tide.insert(2, {"kind": "tideborn", "species": "abyssal_mortar", "cost": 4.2, "can_elite": false})
			core_tide.append({"kind": "tideborn", "species": "reef_crab", "cost": 2.2})
		for row in core_tide:
			rolled.append(row.duplicate(true))
			budget -= float(row.cost)
			if row.species == "abyssal_mortar":
				mortar_count += 1
	elif gorge:
		var core_gorge: Array[Dictionary] = [
			{"kind": "frostbound", "species": "glacier_ram", "cost": 5.5},
			{"kind": "frostbound", "species": "rime_sapling", "cost": 2.4},
			{"kind": "frostbound", "species": "shard_hound", "cost": 1.6, "can_elite": false},
			{"kind": "frostbound", "species": "shard_hound", "cost": 1.6, "can_elite": false},
		]
		var has_valk := false
		for existing_spec: Dictionary in rolled:
			if str(existing_spec.get("species", "")) == "frost_valkyrie":
				has_valk = true
				break
		if not has_valk:
			core_gorge.insert(1, {"kind": "flying", "species": "frost_valkyrie", "cost": 3.2})
		for row in core_gorge:
			rolled.append(row.duplicate(true))
			budget -= float(row.cost)
	# A ram leads each clutch. Don't let a lucky draw fill the entire
	# pentagram with crossing lanes or remove the swarm on a solo run.
	# On Loop 1+, mix & match invading guest-biome forces right into every wave!
	var invade_chance := 0.0 if guest_biomes.is_empty() else (0.32 if eff_loop == 1 else 0.45)
	while budget > 0.0:
		var spec: Dictionary
		if invade_chance > 0.0 and dice.randf() < invade_chance:
			var g_biome: String = guest_biomes[dice.randi_range(0, guest_biomes.size() - 1)]
			spec = _draw_invasion_spec(false, g_biome, eff_lvl, dice, rites, false, eff_loop)
		elif sanctuary:
			spec = (Sanctuary.RAM if ground_slot % 5 == 0 else Sanctuary.SALAMANDER).duplicate()
			ground_slot += 1
		elif causeway:
			if ground_slot % 7 == 0:
				spec = {"kind": "tideborn", "species": "anchor_brute", "cost": 5.5}
			elif ground_slot % 7 == 2 or ground_slot % 7 == 5:
				spec = {"kind": "tideborn", "species": "abyssal_mortar", "cost": 4.2, "can_elite": false}
				mortar_count += 1
			elif ground_slot % 2 == 1:
				spec = {"kind": "tideborn", "species": "reef_crab", "cost": 2.2}
			else:
				spec = {"kind": "tideborn", "species": "fin_stalker", "cost": 1.8}
			ground_slot += 1
		elif gorge:
			if ground_slot % 6 == 0:
				spec = {"kind": "frostbound", "species": "glacier_ram", "cost": 5.5}
			elif ground_slot % 2 == 1:
				spec = {"kind": "frostbound", "species": "rime_sapling", "cost": 2.4}
			else:
				spec = {"kind": "frostbound", "species": "shard_hound", "cost": 1.6, "can_elite": false}
			ground_slot += 1
		else:
			spec = _draw_spec(false, eff_lvl, biome, dice, rites, false, eff_loop)
		if spec.is_empty():
			break
		if champ_chance > 0.0 and spec.get("can_elite", true) and spec.get("kind", "") != Brood.KIND \
				and not bool(spec.get("elite", false)) and dice.randf() < champ_chance:
			spec["elite"] = true
			spec["archetype"] = MobArchetypes.roll_tagged(dice)
		rolled.append(spec)
		budget -= maxf(0.5, float(spec.cost))
	# An advertised addition must not consume the ordinary roster's budget
	# or flyer slots. This same roll is used by private staging and live entry.
	for _i in int(params.get("bonus_elites", 0)) + loop_extra_elites(eff_loop):
		var bonus_elite: Dictionary
		if not guest_biomes.is_empty() and dice.randf() < 0.35:
			var g_biome: String = guest_biomes[dice.randi_range(0, guest_biomes.size() - 1)]
			bonus_elite = _draw_invasion_spec(true, g_biome, eff_lvl, dice, rites, true, eff_loop)
		else:
			bonus_elite = _draw_spec(true, eff_lvl, biome, dice, rites, true, eff_loop)
		if not bonus_elite.is_empty():
			rolled.append(bonus_elite)
	# Loop 1+ Chaos: cross-biome biome bosses invade regular combat floors like elites!
	if eff_loop > 0 and step != BOSS_EVERY and not is_blood_arena and biome in RUN_BIOMES:
		var roam_n := loop_roaming_boss_count(eff_loop, at_level)
		var roam_pool: Array[Dictionary] = []
		for rb: Dictionary in LOOP_ROAMING_BOSSES:
			if str(rb.get("biome", "")) in guest_biomes:
				roam_pool.append(rb)
				roam_pool.append(rb)
			else:
				roam_pool.append(rb)
		var picked_species := {}
		for _r in roam_n:
			if roam_pool.is_empty():
				break
			var chosen_rb: Dictionary = {}
			for _tries in 6:
				var cand: Dictionary = roam_pool[dice.randi_range(0, roam_pool.size() - 1)]
				if not picked_species.has(str(cand.species)):
					chosen_rb = cand.duplicate(true)
					picked_species[str(cand.species)] = true
					break
			if chosen_rb.is_empty():
				chosen_rb = (roam_pool[dice.randi_range(0, roam_pool.size() - 1)] as Dictionary).duplicate(true)
			chosen_rb["loop_boss_elite"] = true
			chosen_rb["elite"] = true
			chosen_rb["miniboss"] = true
			chosen_rb["life"] = 2.1
			chosen_rb["archetype"] = MobArchetypes.roll_tagged(dice)
			rolled.append(_draw_rite(chosen_rb, eff_lvl, rites))
	if params.has("champion"):
		var champion: Dictionary = params.champion.duplicate()
		champion["elite"] = true
		if eff_loop > 0 and not champion.has("archetype"):
			champion["archetype"] = MobArchetypes.roll_tagged(dice)
		if champion.get("veteran", false):
			champion["depth"] = 2 + int((at_level - 1) / LEVELS_PER_ISLAND) + eff_loop
		rolled.append(_draw_rite(champion, eff_lvl, rites))
	if params.get("wandering_miniboss") is Dictionary and not (params["wandering_miniboss"] as Dictionary).is_empty() \
			and step != BOSS_EVERY and not is_blood_arena:
		var mb: Dictionary = (params["wandering_miniboss"] as Dictionary).duplicate(true)
		mb["miniboss"] = true
		mb["elite"] = true
		if not mb.has("archetype"):
			mb["archetype"] = MobArchetypes.roll_tagged(dice)
		if str(mb.get("kind", "")) == "ocular" and not mb.has("seed"):
			mb["seed"] = dice.randi()
		rolled.append(_draw_rite(mb, eff_lvl, rites))
	return rolled


func _prepare_brood() -> void:
	if _client or not is_instance_valid(stage):
		return
	var fixtures: Array[Vector3] = []
	if shop_level:
		for prop in _props:
			if is_instance_valid(prop):
				fixtures.append(prop.global_position)
		if is_instance_valid(market_dummy): fixtures.append(market_dummy.global_position)
		# Reserve safe ground for the exits now, without creating any visible
		# doorway, label, lamp, collider or interaction before the chests settle.
		for slot in 3:
			fixtures.append(stage.gate_point(slot, GATE_FAN, GATE_REACH))
		fixtures.append_array(stage.entry_posts(maxi(1, players.size())))
	var seed_value := (run_seed ^ (effective_level() * 104729) ^ biome_id.hash()) & 0x7fffffff
	_brood = Brood.new(seed_value, effective_level(), boss_level, shop_level, _party_ground(), fixtures)
	var population := _floor_population(level) * _party_multiplier(0.5)
	_brood.total = roundi(_brood.total * population * 0.65)
	if biome_id == "caves" and wave_active and not boss_level:
		_brood.interval = CAVE_HATCH_SECONDS
		_brood.clock = _brood.interval
	var early_pace := 1.0 if loop_count > 0 else early_spawn_interval_mult(level)
	if early_pace > 1.0 and not shop_level:
		_brood.interval *= early_pace
		_brood.clock = _brood.interval
		if level <= EARLY_SPAWN_MAX_LEVEL:
			_brood.pack = EARLY_BROOD_PACK
	# Fewer at once in the opening; larger parties get more packs, not an
	# unbounded number of live bodies around the shop or boss.
	_brood.cap = mini(_brood.cap, roundi(_brood.cap * population))
	if loop_count > 0:
		_brood.total = roundi(float(_brood.total) * (1.0 + 0.75 * float(loop_count)))
		_brood.cap = mini(roundi(float(_brood.cap) * (1.0 + 0.5 * float(loop_count))), 24)
		_brood.interval /= minf(2.5, 1.0 + 0.45 * float(loop_count))
		_brood.clock = minf(_brood.clock, _brood.interval)
	if _trial.get("id") == "tide":
		_brood.total += int(_brood.total / 2)
		_brood.cap += 4
	if _risk_shrine_active and _risk_mult >= 2:
		_brood.total *= _risk_mult
		_brood.cap = mini(_brood.cap * _risk_mult, 24)
	# Both extra biomes field pure native fauna (Frostbound on Pale Gorge, Tideborn
	# + skittering Reef-Crabs on Drowned Causeway) — zero red Blood Spawn blobs!
	if biome_id in ["pale_gorge", "drowned_causeway"]:
		_brood.total = 0
		_brood.cap = 0


func stands_whole_map() -> bool:
	return biome_id in ["wilderness", "sanctuary", "drowned_causeway", "pale_gorge"]


func _mount_stage_twist() -> void:
	if not is_instance_valid(stage):
		return
	if is_instance_valid(stage.twist):
		stage.twist.clear()
		stage.twist.queue_free()
		stage.twist = null
	if biome_id == "drowned_causeway":
		var tw := DrownedCausewayTwistScript.new()
		tw.name = "DrownedCausewayTwist"
		stage.add_child(tw)
		stage.twist = tw
		tw.begin_floor(self, stage)
	elif biome_id == "pale_gorge":
		var tw := PaleGorgeTwistScript.new()
		tw.name = "PaleGorgeTwist"
		stage.add_child(tw)
		stage.twist = tw
		tw.begin_floor(self, stage)


## The roll reserves flyers first. Taking a simple prefix would still open with
## a flock. Select one special and a few ground troops without rerolling either.
## For huge 3x-5x risk or Loop floors on whole-map biomes, cap the initial
## simultaneous burst (keeping all bosses & elites upfront) and stream remaining
## reinforcements smoothly via _tick_spawn.
func _opening_pack(rolls: Array[Dictionary], biome: String, at_loop: int = -1) -> Array[Dictionary]:
	var eff_loop := loop_count if at_loop < 0 else at_loop
	if biome == "drowned_causeway":
		# Field the core Tideborn opening formation immediately (Brute, perched Mortars,
		# Fin-Stalkers, and surround Reef-Crabs), then stream remaining reinforcements
		# including extra mobile Abyssal Mortars and Reef-Crabs over time via _tick_spawn!
		var open_n := clampi(maxi(8, roundi(float(rolls.size()) * 0.72)), 8, MAX_INITIAL_CROWD)
		return rolls if rolls.size() <= open_n else rolls.slice(0, open_n)
	if biome != "caves":
		var crowd_cap := MAX_INITIAL_CROWD + mini(12, 6 * maxi(0, eff_loop))
		return rolls if rolls.size() <= crowd_cap else rolls.slice(0, crowd_cap)
	var pack: Array[Dictionary] = []
	var ground := CAVE_OPENING_GROUND + party_size() - 1
	var special_available := true
	for spec in rolls:
		if spec.species in ["screech_bat", "ocular_spider"]:
			if not special_available: continue
			special_available = false
		elif ground > 0:
			ground -= 1
		else:
			continue
		pack.append(spec)
		if not special_available and ground == 0: break
	return pack


func _field_crowd() -> void:
	if _queue.is_empty(): return
	var opening := _opening_pack(_queue, biome_id)
	var skip := _party_ground()
	var posts: Array[Vector3]
	if not _opening.is_empty() and _opening.posts.size() == opening.size() and _opening.skip == skip:
		posts = _opening.posts
	else:
		posts = _crowd_posts(stage, run_seed, level, opening, skip)
	for index in posts.size():
		_spawn_spec(opening[index], posts[index])
	_spawn_done = posts.size()
	# Only paid landings leave the queue. The cave opening is not a prefix;
	# leave its other members in rolled order, including any trial additions.
	if stands_whole_map():
		_queue = _queue.slice(posts.size())
		_spawn_clock = 0.0
	else:
		for index in posts.size(): _queue.erase(opening[index])


func _crowd_posts(ground, chosen_seed: int, target: int, rolls: Array[Dictionary], skip: Array[Vector3]) -> Array[Vector3]:
	_crowd_rng.seed = chosen_seed * 31 + target
	if not is_instance_valid(ground): return []
	if ground.is_sanctuary():
		return Sanctuary.posts(ground, _crowd_rng, rolls, skip, MAP_SWEEP_MARGIN, MAP_SWEEP_PARTY_CLEAR)
	if ground.is_causeway():
		return DrownedCauseway.posts(ground, _crowd_rng, rolls, skip, MAP_SWEEP_MARGIN, MAP_SWEEP_PARTY_CLEAR)
	if ground.is_gorge():
		return PaleGorge.posts(ground, _crowd_rng, rolls, skip, MAP_SWEEP_MARGIN, MAP_SWEEP_PARTY_CLEAR)
	return ground.spread_points(_crowd_rng, rolls.size(), skip, MAP_SWEEP_MARGIN, MAP_SWEEP_PARTY_CLEAR)


## The ground the party is already standing on when a level opens, which no body
## of a whole-map crowd is posted on top of.
func _party_ground() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for peer in players:
		var run = players[peer]
		if run == null or not is_instance_valid(run):
			continue
		var body = run.body
		if body == null or not is_instance_valid(body):
			continue
		out.append((body as Node3D).global_position)
	if out.is_empty() and stage != null and is_instance_valid(stage):
		out = stage.entry_posts(maxi(1, players.size()))
	return out


## The market is its own floor and never advances the level counter. It stands
## the stalls and the exact next-level portals already rolled when the match
## settled, so shopping cannot reroll the destinations or their promises.
func _enter_market(market_biome: String, prepared: RogueliteStage = null) -> void:
	_begin_island(market_biome, [], prepared)
	_begin_market()


func _begin_market() -> void:
	_floor_serial += 1
	# level, wave, stage_index and run_biome_id stay on the settled match.
	market_level = true
	shop_level = true
	boss_level = false
	level_cleared = false
	wave_active = false
	queue_clear()
	_roster.clear()
	_spawn_done = 0
	_trial = {}
	active_contract = {}
	_clear_stage_props()
	_free_mobs()
	# The market keeps no reward chest: its exits are the next level's own
	# portals, already open and unchanged from the cleared match's board.
	_opened["chest"] = true
	_broadcast_state()
	_stand_market()
	_stand_gates(_board_contracts)
	_prepare_brood()
	if field_relics != null:
		field_relics.begin_floor()
	_status("Kit up and break fountains, then take one of the same gates onward.", 5.0)


## Stand the market's counters before the optional perimeter hatch. Trading and
## the gates never depend on clearing it. The second counter points at the same
## personal gear shelf, never a second roll or receipt.
func _stand_market() -> void:
	var stock := {}
	for peer in player_peers():
		stock[peer] = _shop_wares(players[peer])
	var shop_payload := {
		"stock": stock,
		"market": true,
		"label": "THE MARKET",
	}
	var shop = _spawn_prop("shop", stage.reward_point(0, 4, 3.2), shop_payload)
	if shop != null:
		var serial := int(shop.get_meta("serial"))
		shop_wares[serial] = stock
		_broadcast_prop(shop, "shop", shop_payload)
		var gear_payload := {"shop_serial": serial, "label": "GEAR STALL"}
		var gear := _spawn_prop(Props.GEAR_STALL, shop.global_position + Vector3.LEFT * MARKET_FLANK, gear_payload)
		_broadcast_prop(gear, Props.GEAR_STALL, gear_payload)


func _build_stage(prepared: RogueliteStage = null, destination: int = 0) -> void:
	if stage != null and is_instance_valid(stage):
		stage.queue_free()
	if prepared == null:
		_stage_ticket = 0
		stage = StageScript.new()
		stage.name = "RogueliteIsland"
		stage.stage_index = stage_index
		stage.position = StageScript.centre_for(stage_index)
		world.add_child(stage)
	else:
		stage = prepared
		stage.reparent(world, false)
	# On a synchronous replica the old level/wave are still mounted while we
	# raise the new ground. Use the incoming level, just like a prepared gate.
	var number := destination if _client else stage_index * LEVELS_PER_ISLAND + wave
	stage_variation = stage_variation if _client else _next_variation(biome_id, number)
	if biome_id not in ["sanctuary", "drowned_causeway", "pale_gorge"]:
		var visited: Array = _variations.get_or_add(biome_id, [])
		if visited.size() == FLOOR_SHAPES: visited.clear()
		visited.append(stage_variation)
	if prepared == null:
		stage.floor_number = number
		stage.build(biome_id, run_seed, stage_index, stage_variation)
	# The host moves the whole party onto the lift in this call. A guest's
	# position snapshot arrives separately: let its camera cull the square
	# until that player's view has actually left town.
	if not _client and world != null and world.get("town") is Node3D:
		world.town.hide()
	if world != null and world.get("atmosphere") != null:
		stage.apply_lighting(world.atmosphere)


static func floor_name(biome: String) -> String:
	return str(StageScript.biome(biome).name)


## Independent of encounter/reward RNG and stable across reserved/direct builds.
func _next_variation(target: String, target_level: int) -> int:
	if target in ["sanctuary", "drowned_causeway", "pale_gorge"] or not _variations.has(target):
		return 0
	var visited: Array = _variations[target]
	var choices := range(FLOOR_SHAPES)
	if visited.size() == FLOOR_SHAPES:
		choices.erase(visited.back()) # Never repeat across a set boundary.
	else:
		for shape in visited: choices.erase(shape)
	return choices[hash([run_seed, target_level, target]) % choices.size()]


## Bring the whole field onto the island. A body's own world is the campaign's
## 1900 m square; an island is 136 m across, so the bound is lifted and the body
## is put on its entry post. The campaign seat is saved and restored on the way
## out, exactly as the arena ring does it.
func _collect_party() -> Array:
	var out: Array = []
	if world == null or world.get("controller") == null:
		return out
	for body in _world_bodies():
		if is_instance_valid(body) and _flag(body, "alive", true):
			out.append(body)
	return out


func _move_party_in(field: Array, posts: Array[Vector3] = []) -> void:
	if posts.is_empty():
		posts = stage.entry_posts(field.size())
	var yaw: float = stage.entry_yaw() if stage != null else 0.0
	for index in field.size():
		var body = field[index]
		if not is_instance_valid(body):
			continue
		# The seat to return to is the campaign's, saved on the first island and
		# never overwritten by an island post on the way through.
		if not _saved.has(body):
			_saved[body] = {
				"position": body.global_position,
				"bounds": _num(body, "bounds", 31.5),
				"mask": int(body.combat.target_mask) if body.combat != null else 2,
			}
		body.bounds = 6000.0
		# The island is nobody's home ground: the town's hold on a downed body is
		# the square's rule and stops at its stakes.
		body.home_ground = false
		if body.combat != null:
			body.combat.target_mask = 2
		var post: Vector3 = posts[index] if index < posts.size() else stage.floor_point(Vector2.ZERO)
		(body as Node3D).global_position = post
		(body as Node3D).rotation.y = yaw
		(body as Node3D).velocity = Vector3.ZERO
		body.clear_hostile_status()
		body.refill_stamina()
		if body.has_method("revive_from_downed") and _flag(body, "downed", false):
			body.revive_from_downed(1.0)
		var session = _session()
		if not _client and session != null and session.has_method("is_seated_guest") \
				and session.is_seated_guest(body.peer_id):
			world.controller.hold_for_floor(body)


## Players keep their run state across floors. A new connection starts its own
## inventory; no character or reward row is ever assigned a synthetic peer id.
func _spawn_runners() -> void:
	for peer in world.controller.possessing_peers():
		if not players.has(peer):
			_add_runner(int(peer))


func _add_runner(peer: int) -> void:
	var body = world.controller.body_for_peer(peer)
	var player_id := int(world.controller.player_for_peer(peer))
	# Spectators still possess their dead character, but cannot claim a chest.
	if not is_instance_valid(body) or not body.alive or player_id <= 0:
		return
	if not _client:
		var return_at: Vector3 = _saved.get(body, {}).get("position", body.global_position)
		if not world.is_field_point(return_at):
			_town_returns[player_id] = true
		world.warband.enter_field(player_id, true)
	var gear: Dictionary = world.warband.roster.equipped_of(player_id)
	var run := PlayerScript.new()
	world.add_child(run)
	run.bind(body, self, peer, player_id, str(gear.get("main", "")))
	players[peer] = run
	if body.combat != null:
		body.combat.ammo_gate = Callable()
	if not _client and _suspended_builds.has(player_id):
		var saved_build: Dictionary = _suspended_builds[player_id]
		_suspended_builds.erase(player_id)
		if int(saved_build.get("seed", -1)) == run_seed and saved_build.get("snapshot") is Dictionary:
			run.restore_inventory(saved_build.snapshot)
			_dress_weapon(body, player_id, run.weapon_id)
			run.apply_stats()
			var saved_hp := float(saved_build.get("health", -1.0))
			if saved_hp > 0.0:
				body.health = clampf(saved_hp, 1.0, float(body.max_health))
			_publish_inventory(run)
		else:
			_dress_weapon(body, player_id, run.weapon_id)
	else:
		run.ensure_weapon_piece()
		run.engine.set_worn(run.worn_all())
		run._sync_weapon_default_slots("")
		_dress_weapon(body, player_id, run.weapon_id)
	if _pending_inventory.has(peer):
		_receive_inventory(_pending_inventory[peer])


func peer_field_ready(peer: int) -> void:
	if not run_active or not is_instance_valid(stage) or players.has(peer):
		return
	_add_runner(peer)
	if not _client and players.has(peer):
		var entries: Array[Vector3] = stage.entry_posts(2 * players.size() - 1)
		var best := entries[0]
		var clearance := -1.0
		for post in entries:
			var nearest := INF
			for other in players:
				if other != peer:
					nearest = minf(nearest, post.distance_squared_to(players[other].body.global_position))
			if nearest > clearance:
				best = post
				clearance = nearest
		_move_party_in([players[peer].body], [best])
		for serial in shop_wares:
			var stock: Dictionary = shop_wares[serial]
			stock[peer] = _shop_wares(players[peer])
			_send_stock(serial, peer)
		_send_state_to(peer, true)


func peer_departed(peer: int) -> void:
	_pending_inventory.erase(peer)
	_pending_floor_clock.erase(peer)
	if not _gate_vote.is_empty():
		_clear_gate_vote(true)
	var run = players.get(peer)
	if not is_instance_valid(run):
		return
	if not _client and run_active and int(run.player_id) > 0:
		_suspended_builds[int(run.player_id)] = {
			"seed": run_seed,
			"snapshot": run.inventory_snapshot(),
			"health": float(run.body.health) if is_instance_valid(run.body) else -1.0,
		}
	players.erase(peer)
	_outside.erase(peer)
	if _town_returns.erase(run.player_id):
		world.warband.enter_town(run.player_id)
	elif not _client:
		world.warband.enter_field(run.player_id)
	if is_instance_valid(run.body):
		_saved.erase(run.body)
	run.unbind()
	run.queue_free()
	for stock: Dictionary in shop_wares.values():
		stock.erase(peer)
	_on_reward_owner_left(peer)
	state_changed.emit()


func refresh_runner_gear(body) -> bool:
	var run = player_for(body) if run_active else null
	if not is_instance_valid(run):
		return false
	var gear: Dictionary = world.warband.roster.equipped_of(run.player_id)
	var roster_main := str(gear.get("main", ""))
	if not _client and (run.weapon_piece.is_empty() or roster_main != str(run._roster_main_id)):
		var prev_roster := str(run._roster_main_id)
		run._roster_main_id = roster_main
		if run.weapon_piece.is_empty() or (roster_main != prev_roster and bool(run.weapon_piece.get("starter", false))):
			if roster_main != run.weapon_id:
				run.weapon_piece = {}
			run.set_weapon(roster_main)
			run.ensure_weapon_piece()
			run.engine.set_worn(run.worn_all())
			run.apply_stats()
	_dress_weapon(body, run.player_id, run.weapon_id)
	if not _client:
		_publish_inventory(run)
	return true


## Put one weapon in a body's hands while keeping everything else it wears. The
## roster is never written: a run's weapons are the run's, and the piece the
## campaign gave the body is still in its ledger when the island is done with it.
## An empty `weapon_id` is a bare hand, which is what a body whose kit carries no
## piece for that hand really holds.
func _dress_weapon(body, player_id: int, weapon_id: String) -> bool:
	if body == null or not is_instance_valid(body):
		return false
	if not weapon_id.is_empty() and not Weapons.has(weapon_id):
		return false
	var gear: Dictionary = {}
	if world != null and world.get("warband") != null and player_id > 0:
		gear = world.warband.roster.equipped_of(player_id)
	var off_id := str(gear.get("off", ""))
	var run = player_for(body)
	if is_instance_valid(run) and run.has_active_offhand():
		off_id = run.off_weapon_id
	var pieces := {}
	var starter_mask := 0
	for slot_idx in ArmorData.SLOTS.size():
		var armor_slot: String = ArmorData.SLOTS[slot_idx]
		var won: Dictionary = run.armor_piece(armor_slot) \
			if run != null and is_instance_valid(run) else {}
		if not won.is_empty():
			pieces[armor_slot] = int(won.get("set", ArmorData.NONE))
			continue
		var item_id := str(gear.get(armor_slot, ""))
		pieces[armor_slot] = int((State.ITEMS.get(item_id, {}) as Dictionary).get("set", ArmorData.NONE))
		if bool((State.ITEMS.get(item_id, {}) as Dictionary).get("starter_armor", false)):
			starter_mask |= 1 << slot_idx
	var loadout := State.build_loadout(weapon_id, off_id, pieces, starter_mask)
	if is_instance_valid(run):
		loadout["gear_stats"] = run.engine.gear_stats
	if world != null and world.get("warband") != null and player_id > 0:
		loadout["starter_choices"] = world.warband.starter_choices(player_id, weapon_id)
		# Preserve active run bindings (Lectern/hotkeys); only seed town defaults outside a live run.
		if not run_active or not is_instance_valid(run):
			body.skill_id = world.warband.skill_for(player_id)
			body.skill_f_id = world.warband.skill_for(player_id, true)
			if body.get("extra_skills") is Dictionary:
				body.extra_skills = {"rmb": "", "1": "", "2": "", "3": "", "4": ""}
	if is_instance_valid(body.rig):
		body.rig.apply_loadout(loadout)
		if is_instance_valid(run):
			run.apply_stats()
	if body.get("combat") != null:
		body.combat.stop()
	return true


## The world has authenticated the sender. Bind actions to that peer's live
## character, never to a character id or item descriptor supplied by a client.
func _inventory_owner(peer: int):
	var run = players.get(peer)
	if _client or not run_active or not is_instance_valid(run) or run.is_downed():
		return null
	if world.controller.body_for_peer(peer) != run.body or world.controller.player_for_peer(peer) != run.player_id:
		return null
	return run


func inventory_action(peer: int, verb: String, kind: String, key: String, expected: String = "") -> Dictionary:
	var run = _inventory_owner(peer)
	var refused := {"ok": false, "message": "That item is no longer available for this action."}
	if run == null:
		return refused
	var piece: Dictionary = {}
	var result := {"ok": true}
	if kind == "run_pack":
		piece = run.packed_armor.get(key, {})
		if piece.is_empty():
			return refused
		if verb == "equip":
			var slot := str(piece.slot)
			var permanent := str(world.warband.roster.equipped_of(run.player_id).get(slot, ""))
			if slot == GearStats.WEAPON_SLOT:
				var current_wep_id := str(run.weapon_piece.get("uid", run.weapon_id))
				if expected != current_wep_id and expected != run.weapon_id and not (expected.is_empty() and run.weapon_id.is_empty()):
					return refused
				run.equip_packed(key)
			elif slot == GearStats.SHIELD_SLOT and PlayerScript.is_shield_id(str(piece.get("item_id", ""))):
				var cur_off_id := str(run.off_weapon_piece.get("uid", str(world.warband.roster.equipped_of(run.player_id).get("off", ""))))
				if not expected.is_empty() and expected != cur_off_id and expected != run.off_weapon_id:
					return refused
				var sh_res: Dictionary = run.equip_shield_piece(piece, true, false)
				if not bool(sh_res.get("ok", false)):
					return sh_res
				result["message"] = str(sh_res.get("message", "Equipped shield."))
			else:
				var current_id := str(run.armor_piece(slot).get("uid", permanent))
				if expected != current_id and not (expected.is_empty() and run.armor_piece(slot).is_empty() and GearRules.bare_garment(permanent)):
					return refused
				run.equip_packed(key)
				if not permanent.is_empty() and not GearRules.bare_garment(permanent) and not world.warband.is_armory_issue(run.player_id, slot):
					world.warband.unequip_player(run.player_id, slot)
		elif verb == "equip_off":
			if str(piece.get("slot", "")) != GearStats.WEAPON_SLOT:
				return refused
			var cur_off_id := str(run.off_weapon_piece.get("uid", str(world.warband.roster.equipped_of(run.player_id).get("off", ""))))
			if not expected.is_empty() and expected != cur_off_id and expected != run.off_weapon_id:
				return refused
			var off_res: Dictionary = run.equip_offhand_piece(piece)
			if not bool(off_res.get("ok", false)):
				return off_res
			result["message"] = str(off_res.get("message", "Equipped Off Hand."))
		elif verb == "drop":
			run.packed_armor.erase(key)
		else:
			return refused
	elif kind == "run_worn" and verb in ["drop", "unequip"]:
		piece = run.remove_worn(key, expected, verb == "unequip")
		if piece.is_empty():
			return refused
	elif verb == "drop" and kind in ["ability", "mod"]:
		var rarity: String = run.upgrade_rarity(kind, key)
		if not run.drop_upgrade(kind, key): return refused
		result["drop"] = {"kind": kind, "key": key, "rarity": rarity}
		result["label"] = str(AbilityRules.by_id(key).name) if kind == "ability" else Mods.name_of(key)
		result["item_id"] = key
	else:
		return refused
	if not piece.is_empty():
		if kind == "run_worn" or verb in ["equip", "equip_off"]:
			_dress_weapon(run.body, run.player_id, run.weapon_id)
		if verb == "drop":
			result["drop"] = {"kind": "run_armor", "piece": piece}
			result["label"] = piece.name
			result["item_id"] = piece.item_id
	_publish_inventory(run)
	return result


## A permanent item won the explicit equip transaction. Move its run overlay
## back into the pack before the world's normal refresh dresses and publishes.
func uncover_armor(peer: int, slot: String) -> void:
	var run = _inventory_owner(peer)
	if run != null and run.armor.has(slot):
		run.remove_worn(slot, str(run.armor[slot].uid), true)


## Ground copies and chosen Gear rewards carry host-owned payloads. Remove a
## worn overlay before the roster's armed signal refreshes the live body.
func collect_inventory_drop(peer: int, item_id: String, payload: Dictionary) -> Dictionary:
	var run = _inventory_owner(peer)
	var refused := {"ok":false, "message":"Your current kit cannot take that item."}
	if run == null: return refused
	var band = world.warband
	if payload.is_empty():
		var slot := str(State.ITEMS[item_id].get("slot", ""))
		if slot in ArmorLoot.GearStats.JEWELRY: return refused
		if not run.armor.has(slot) or GearRules.bare_garment(item_id):
			return band.pickup_gear(run.player_id, item_id)
		var old: Dictionary = run.remove_worn(slot, run.armor[slot].uid, false)
		var swap: Dictionary = band.pickup_gear(run.player_id, item_id)
		swap.armor_drop = old
		return swap
	var result := {"ok":true, "message":"Collected."}
	match payload.kind:
		"run_armor":
			var piece: Dictionary = payload.piece
			if piece.item_id != item_id or not run.pack_armor(piece): return refused
			var slot := str(piece.slot)
			if slot == GearStats.WEAPON_SLOT:
				if not run.weapon_piece.is_empty() and not str(run.weapon_piece.get("uid", "")).is_empty():
					result.armor_drop = run.weapon_piece.duplicate(true)
				run.equip_packed(piece.uid, false)
				result.message = "Equipped %s." % GearStats.display_name(piece)
				_publish_inventory(run)
				return result
			if slot == GearStats.SHIELD_SLOT and PlayerScript.is_shield_id(item_id):
				if PlayerScript.is_one_hand_melee_id(run.weapon_id):
					if not run.off_weapon_piece.is_empty() and not str(run.off_weapon_piece.get("uid", "")).is_empty():
						result.armor_drop = run.off_weapon_piece.duplicate(true)
					run.equip_shield_piece(piece, false, true)
					result.message = "Equipped %s." % GearStats.display_name(piece)
				else:
					result.message = "Packed %s (equip a 1H weapon to wield it)." % GearStats.display_name(piece)
				_publish_inventory(run)
				return result
			if run.armor.has(slot): result.armor_drop = run.armor[slot]
			run.equip_packed(piece.uid, false)
			result.message = "Equipped %s." % piece.name
			var base := str(band.roster.find(run.player_id).equipped.get(slot, ""))
			if not base.is_empty() and not GearRules.bare_garment(base) and not band.is_armory_issue(run.player_id, slot):
				# This also refreshes the rig and publishes the new armor.
				band.take_player_drop(run.player_id, "worn", slot, base)
				result.displaced = {slot:base}
				return result
			_dress_weapon(run.body, run.player_id, run.weapon_id)
		"ability":
			if not run.gain_ability(payload.key, payload.rarity): return refused
		"mod":
			if not run.take_mod(payload.key).ok: return refused
		_:
			return refused
	_publish_inventory(run)
	return result


## What a body wears right now, in the shape the loot's floor reads. The rig is
## the truth: only an explicitly equipped piece sets the floor for future rolls.
func _worn_armor(run) -> Dictionary:
	var worn := {}
	for slot in ArmorData.SLOTS:
		worn[str(slot)] = ArmorData.NONE
	if run == null or not is_instance_valid(run) or run.body == null \
			or not is_instance_valid(run.body):
		return worn
	var rig = run.body.get("rig")
	if rig != null and is_instance_valid(rig) and rig.has_method("armor_piece"):
		for slot in ArmorData.SLOTS:
			worn[str(slot)] = int(rig.armor_piece(str(slot)))
	return worn


## Presentation only: ownership has already been settled.
func _pop_armor(piece: Dictionary, from: Vector3, run) -> void:
	var to := from
	var hover := from + Vector3.UP * 1.35
	if run != null and is_instance_valid(run) and run.body != null \
			and is_instance_valid(run.body) and run.body is Node3D:
		var body_at: Vector3 = (run.body as Node3D).global_position
		to = body_at + Vector3.UP * 1.25
		var toward := from.direction_to(body_at)
		toward.y = 0.0
		if toward.length_squared() > 0.001:
			hover += toward.normalized() * 0.35
	ProcFx.loot_pop(stage if is_instance_valid(stage) else world,
		from + Vector3.UP * 0.72, hover, to, str(piece.get("item_id", "")), ArmorLoot.colour_of(piece))


## Grants are transactions on the host. Peers replace the resulting inventory;
## they never roll a reward or run its grant hooks a second time on replay.
func _inventory_event(run) -> Dictionary:
	return {"t": "inventory", "seed": run_seed, "field": _floor_serial,
		"peer": run.peer_id, "player_id": run.player_id, "inventory": run.inventory_snapshot(),
		"lessons_used": _lessons_used.get(run.player_id, 0),
		"shop_rolls": _shop_rolls.get(run.player_id, Vector2i.ZERO)}


func _send_stock(serial: int, peer: int) -> void:
	var stock: Dictionary = shop_wares[serial]
	Props.payload_of(prop_for_serial(serial))["stock"] = stock
	_broadcast({"t": "stock", "serial": serial, "peer": peer, "wares": stock[peer],
		"field": _floor_serial, "seed": run_seed})


func _publish_inventory(run, sale_serial: int = 0) -> void:
	# Chest rewards, transfers and lessons can all change a live stall.
	for serial: int in shop_wares:
		var stock: Dictionary = shop_wares[serial]
		if not stock.has(run.peer_id):
			continue
		if serial == sale_serial:
			_send_stock(serial, run.peer_id)
	_broadcast(_inventory_event(run))
	_refresh_personal_stock(run.peer_id)
	state_changed.emit()


func _receive_inventory(event: Dictionary) -> void:
	if not _client or not _current_field(event):
		return
	var peer := int(event.peer)
	var run = players.get(peer)
	if not is_instance_valid(run):
		_pending_inventory[peer] = event
		return
	_pending_inventory.erase(peer)
	if int(event.player_id) != run.player_id:
		return
	_lessons_used[run.player_id] = int(event.get("lessons_used", 0))
	_shop_rolls[run.player_id] = event.get("shop_rolls", Vector2i.ZERO)
	if run.restore_inventory(event.inventory):
		_dress_weapon(run.body, run.player_id, run.weapon_id)
	_refresh_personal_stock(peer)
	if peer == local_peer() and is_instance_valid(world) and world.get("roguelite_hud") != null:
		var hud = world.roguelite_hud
		if hud.has_method("refresh_lectern"):
			hud.refresh_lectern()
		if hud.has_method("refresh_forge"):
			hud.refresh_forge()


# --- the frame -------------------------------------------------------------

func tick(delta: float) -> void:
	# Drain in town and on guests, before either early return. A caller that
	# drives the director without setup still gets the same one-time plan.
	if not _crowd_asked:
		_warm_every_crowd()
	DevilScript.poll_creatures()
	CaveKit.poll_room_loads()
	if practice != null: practice.step(delta)
	_tick_gate_vote(delta)
	if not run_active:
		MobLod.crowd_count = 0
		return
	var crowd_n := _mobs.size()
	var tree := get_tree()
	if tree != null:
		crowd_n += tree.get_node_count_in_group(&"skill_boys") + tree.get_node_count_in_group(&"raised_skeleton")
	MobLod.crowd_count = crowd_n
	_tick_throw_regen(delta)
	if elite_rites != null:
		elite_rites.step(delta)
	if wave_active and _blasts.active():
		_blasts.step(delta, [] if _client else _standing_bodies())
	if _client:
		state_changed.emit()
		return
	_tick_bounds(delta)
	_tick_zones(delta)
	_tick_archetypes(delta)
	if wave_active:
		SuperbossFx.step(self, delta)
	elements.advance(delta)
	if _boss_fell and wave_active:
		_tick_down_check(delta)
		if run_active:
			_dismiss_encounter()
			_clear_wave()
			state_changed.emit()
		return
	if _brood != null and (wave_active or shop_level):
		if wave_active and not shop_level and _queue.is_empty() and _live_mobs() == 0 \
				and _brood.pending() > 0 and _brood.clock > EARLY_EMPTY_FIELD_WAIT:
			_brood.clock = EARLY_EMPTY_FIELD_WAIT
		if _brood.beat_due(delta):
			# The pit still measures what its frame can hold. Spend that allowance
			# on the brood without ever borrowing the faction's one duel slot.
			var ceiling := _brood.cap
			if wave_active and biome_id == "arena":
				ceiling = mini(ceiling, _live_cap())
			_brood.hatch(stage, ceiling - _blood_live(), _party_ground(), _spawn_spec)
	if wave_active or shop_level:
		_retarget_clock += delta
		if _retarget_clock >= RETARGET_INTERVAL:
			_retarget_clock = 0.0
			_retarget_mobs()
	if level_cleared or shop_level:
		_tick_down_check(delta)
		_flush_dirty_state()
		_emit_state_throttled(delta)
		return
	if not wave_active:
		_flush_dirty_state()
		_emit_state_throttled(delta)
		return
	# An unpaid landing or a trial return keeps even a map sweep open.
	if not stands_whole_map():
		_tick_budget(delta)
	_tick_spawn(delta)
	_tick_trial(delta)
	_tick_down_check(delta)
	# A wipe ends the run in that call: the stage is gone, the party is unbound,
	# and `_clear_level` would stand its props on nothing.
	if not run_active:
		state_changed.emit()
		return
	if not boss_level and _queue.is_empty() and _brood_pending() == 0 and _live_mobs() == 0:
		_clear_wave()
	_flush_dirty_state()
	_emit_state_throttled(delta)


func _emit_state_throttled(delta: float) -> void:
	_hud_emit_cd -= delta
	if _hud_emit_cd <= 0.0:
		_hud_emit_cd = 0.10
		state_changed.emit()


## The island's edge, watched. The fight ring is the island's own turf; the band
## past it is walkable ground with a treeline in it, so a body that walks out is
## told to come back rather than stopped by an invisible wall. It has `BOUNDS_SECONDS`
## to do it. A body that does not is put in the middle of the map and pays
## `BOUNDS_COST` of the life it has left.
##
## The clock is per body, so two strays are two clocks, and a body that walks back
## in loses its clock entirely.
func _tick_bounds(delta: float) -> void:
	if stage == null or not is_instance_valid(stage):
		_outside.clear()
		return
	var soonest := INF
	for peer in players.keys():
		var run = players[peer]
		if run == null or not is_instance_valid(run):
			continue
		var body = run.body
		if body == null or not is_instance_valid(body) or not _flag(body, "alive", true) \
				or _flag(body, "downed", false) or body.get("floor_pending") == true:
			_outside.erase(peer)
			continue
		var point: Vector3 = (body as Node3D).global_position
		if stage.contains(point):
			_outside.erase(peer)
			continue
		var seconds := float(_outside.get(peer, 0.0)) + delta
		if seconds >= BOUNDS_SECONDS:
			_outside.erase(peer)
			_pull_back(body)
			continue
		_outside[peer] = seconds
		soonest = minf(soonest, BOUNDS_SECONDS - seconds)
	if not _outside.is_empty():
		_outside_notice += delta
		if _outside_notice >= 1.0 or _outside_notice == delta:
			_outside_notice = 0.0
			for peer in _outside.keys():
				var left := maxi(1, int(ceil(BOUNDS_SECONDS - float(_outside[peer]))))
				_notice_peer(int(peer), "RETURN TO THE FIGHT  ·  %d" % left, 1.2)
	else:
		_outside_notice = 0.0


## Put a stray back in the middle of the island and charge it for the walk. The
## price is a share of the *current* pool - a body on its last legs loses little -
## and it is taken before the body is moved, so the number the plate shows is the
## one the body paid.
func _pull_back(body) -> void:
	var paid := 0.0
	if body != null and is_instance_valid(body) and body.has_method("pay_cost"):
		paid = float(body.pay_cost(BOUNDS_COST))
	if body != null and is_instance_valid(body):
		(body as Node3D).global_position = stage.middle()
		(body as Node3D).velocity = Vector3.ZERO
		if body.has_method("accept_network_input"):
			body.accept_network_input(Vector2.ZERO, false)
	var peer := int(body.peer_id) if body != null and is_instance_valid(body) and "peer_id" in body else local_peer()
	_notice_peer(peer, "OUT OF THE FIGHT  ·  %d life gone  ·  the middle of the ring" % roundi(paid), 4.0)


func _tick_throw_regen(delta: float) -> void:
	if _client:
		return
	for peer in players:
		var run = players[peer]
		if run == null or not is_instance_valid(run):
			continue
		var previous: Vector2i = run.skill_charges
		run.regen_throws(delta)
		if run.skill_charges != previous:
			_publish_inventory(run)


func _tick_down_check(delta: float) -> void:
	var standing := 0
	var pending_alive := 0
	for peer in players:
		var run = players[peer]
		if run == null or not is_instance_valid(run):
			continue
		if is_instance_valid(run.body) and run.body.get("floor_pending") == true:
			var waited := float(_pending_floor_clock.get(peer, 0.0)) + maxf(delta, 0.0)
			_pending_floor_clock[peer] = waited
			if waited >= FLOOR_PENDING_TIMEOUT:
				run.body.set_floor_pending(false)
				_pending_floor_clock.erase(peer)
				_retarget_mobs()
				if not run.is_downed():
					standing += 1
			elif not run.is_downed():
				pending_alive += 1
		else:
			_pending_floor_clock.erase(peer)
			if not run.is_downed():
				standing += 1
	# A cleared island is not a wipe: bodies on the dirt are waiting for the
	# chest to raise them. A living teammate still mounting the floor keeps the
	# expedition alive until they land (or hit the floor_pending watchdog).
	if standing == 0 and pending_alive == 0 and not players.is_empty() and (wave_active or shop_level):
		_finish_run(false)


# --- levels ----------------------------------------------------------------

## All co-op bonuses add to the solo baseline, never to the previous party size.
func _party_multiplier(per_extra: float) -> float:
	return 1.0 + per_extra * (party_size() - 1)


static func early_spawn_interval_mult(at_level: int) -> float:
	if at_level <= 0:
		return 1.0
	if at_level <= 2:
		return EARLY_SPAWN_INTERVAL_MULT
	if at_level == 3:
		return 1.7
	if at_level == 4:
		return 1.3
	return 1.0


func effective_level(at_level: int = -1, at_loop: int = -1) -> int:
	var lv := level if at_level < 0 else at_level
	var lp := loop_count if at_loop < 0 else at_loop
	return maxi(0, lp) * FINAL_LEVEL + maxi(1, lv)


func loop_swarm_mult(at_loop: int = -1) -> float:
	var lp := loop_count if at_loop < 0 else at_loop
	if lp <= 0:
		return 1.0
	return minf(7.5, 3.2 + 1.4 * float(lp - 1))


func loop_health_mult(at_loop: int = -1) -> float:
	var lp := loop_count if at_loop < 0 else at_loop
	return 1.0 if lp <= 0 else pow(1.75, float(lp))


func loop_damage_mult(at_loop: int = -1) -> float:
	var lp := loop_count if at_loop < 0 else at_loop
	return 1.0 if lp <= 0 else pow(1.35, float(lp))


func loop_rate_mult(at_loop: int = -1) -> float:
	var lp := loop_count if at_loop < 0 else at_loop
	return 1.0 if lp <= 0 else minf(2.0, 1.0 + 0.16 * float(lp))


func loop_speed_mult(at_loop: int = -1) -> float:
	var lp := loop_count if at_loop < 0 else at_loop
	return 1.0 if lp <= 0 else minf(1.45, 1.0 + 0.10 * float(lp))


func loop_gold_mult(at_loop: int = -1) -> float:
	var lp := loop_count if at_loop < 0 else at_loop
	return 1.0 if lp <= 0 else 1.0 + 0.85 * float(lp)


func loop_champion_chance(at_loop: int = -1) -> float:
	var lp := loop_count if at_loop < 0 else at_loop
	if lp <= 0:
		return 0.0
	return minf(0.75, 0.35 + 0.15 * float(lp - 1))


func loop_extra_elites(at_loop: int = -1) -> int:
	var lp := loop_count if at_loop < 0 else at_loop
	return 0 if lp <= 0 else 4 + 3 * lp


func loop_boss_count(at_loop: int = -1) -> int:
	var lp := loop_count if at_loop < 0 else at_loop
	return 1 if lp <= 0 else 1 + mini(lp, 3)


func _floor_population(at_level: int, at_loop: int = -1) -> float:
	var lp := loop_count if at_loop < 0 else at_loop
	if lp > 0:
		return ENEMY_COUNT_SCALE * loop_swarm_mult(lp)
	var opening := 1.0 if at_level >= LIGHT_FOREST_START else OPENING_SPAWN_SCALE
	# Ramp monster density noticeably starting at Floor 4-5+ so mid/late floors feel longer and denser.
	var depth_ramp := 1.0 if at_level < 4 else (1.35 + 0.12 * float(mini(at_level - 4, 8)))
	return opening * ENEMY_COUNT_SCALE * depth_ramp


func wave_budget() -> float:
	return _budget_at(stage_index, wave, float(_trial.get("budget_mult", 1.0)), loop_count)


func _budget_at(index: int, step: int, trial_mult: float, at_loop: int = -1) -> float:
	var lp := loop_count if at_loop < 0 else at_loop
	var base := LEVEL_BUDGET * pow(ISLAND_GROWTH, float(maxi(0, index)))
	var growth := pow(WAVE_GROWTH, float(maxi(0, step - 1)))
	# Reserve the Forest boss before thinning its escort. The Cave keeps its
	# original budget, including its party and trial multipliers.
	var fixed := BOSS_COST if index == 0 and step == BOSS_EVERY else 0.0
	var population := _floor_population(index * LEVELS_PER_ISLAND + step, lp) * _party_multiplier(0.5)
	return fixed + (base * growth - fixed) * population * (1.0 + _party_stat("enemy_count_mult")) * trial_mult


func _pick_spec(force_elite: bool) -> Dictionary:
	return _draw_spec(force_elite, effective_level(), biome_id, _rng, _rite_rng, true, loop_count)


func _draw_spec(force_elite: bool, at_level: int, biome: String,
		dice: RandomNumberGenerator, rites: RandomNumberGenerator, allow_flying: bool = true,
		at_loop: int = -1) -> Dictionary:
	var eff_loop := loop_count if at_loop < 0 else at_loop
	var faction := str(StageScript.biome(biome).faction)
	var pool: Array = FACTIONS.get(faction, FACTIONS["watchers"])
	var rows: Array[Dictionary] = []
	var total := 0.0
	var depth_t := clampf(float(maxi(0, at_level - 4)) / 24.0, 0.0, 1.0)
	var loop_boost := float(maxi(0, eff_loop))
	for raw in pool:
		if force_elite and not raw.get("can_elite", true):
			continue
		if not allow_flying and raw.kind == "flying":
			continue
		var row: Dictionary = (raw as Dictionary).duplicate(true)
		# A row may open later than the island does: the Hollow's caster first
		# walks at level five, whatever gate the party took to get there.
		if at_level < int(row.get("min_level", 0)):
			continue
		# Taper tiny fodder sharply as depth and loops climb, while scaling big
		# heavy monsters (beasts, gargoyles, casters, ocular spiders) way up.
		var w := float(row.get("weight", 1.0))
		var cost := float(row.get("cost", 1.0))
		if row.kind != "flying" and (depth_t > 0.0 or loop_boost > 0.0):
			if cost <= 1.5:
				w *= maxf(0.08 if eff_loop > 0 else 0.20, 1.0 - depth_t * 0.78 - loop_boost * 0.45)
			elif cost <= 2.5:
				w *= maxf(0.25 if eff_loop > 0 else 0.45, 1.0 - depth_t * 0.48 - loop_boost * 0.30)
			elif cost >= 3.5:
				var heavy_bonus := 0.6 if cost >= 4.5 else 0.0
				w *= 1.0 + depth_t * (1.2 + heavy_bonus) + loop_boost * (1.5 + heavy_bonus * 1.5)
		row["_scaled_weight"] = w
		rows.append(row)
		total += w
	if rows.is_empty():
		return {}
	var roll := dice.randf_range(0.0, total)
	var chosen: Dictionary = rows[rows.size() - 1]
	for row in rows:
		roll -= float(row.get("_scaled_weight", row.get("weight", 1.0)))
		if roll <= 0.0:
			chosen = row
			break
	chosen = chosen.duplicate(true)
	chosen.erase("_scaled_weight")
	if chosen.kind == "ocular": chosen["seed"] = dice.randi()
	if force_elite:
		chosen["elite"] = true
		chosen["cost"] = float(chosen.get("cost", 2.0)) * 1.6
		if not chosen.has("archetype"):
			var arch := MobArchetypes.roll_for_elite(dice, at_level, biome == "arena", eff_loop)
			if not arch.is_empty():
				chosen["archetype"] = arch
	return _draw_rite(chosen, at_level, rites)


## Roll the fire rite a casting body carries, on the authority, into the spec:
## every peer builds the same body carrying the same spell. The Hollow's casters
## wait for level five; its archers begin casting at level two, so the second
## wave already answers a bow with a spell. A spec that is neither, or is below
## its level, is returned untouched.
func _assign_rite(spec: Dictionary) -> Dictionary:
	return _draw_rite(spec, level, _rite_rng)


func _draw_rite(spec: Dictionary, at_level: int, dice: RandomNumberGenerator) -> Dictionary:
	var spell_level := 0
	match str(spec.get("kind", "")):
		"caster": spell_level = 5
		"archer": spell_level = 2
	if spell_level <= 0 or at_level < spell_level:
		return spec
	var rites: Array = DemonFireScript.RITE_POOL
	# An archer holds a ring 8-16 m out. A rite that reaches less than its own
	# near edge would be a spell the body never gets to use, so the bow's pool is
	# the rites that reach at least that far.
	if str(spec.get("kind", "")) == "archer":
		var ranged: Array = []
		for rite in rites:
			var row: Dictionary = DemonFireScript.spell(str(rite))
			if float(row.get("range", 0.0)) >= float(ArcherScript.HOLD_NEAR):
				ranged.append(rite)
		if not ranged.is_empty():
			rites = ranged
	spec["spell"] = str(rites[dice.randi_range(0, rites.size() - 1)])
	return spec


## How many bodies the island keeps on the floor: the depth's own figure, capped
## by the crowd this machine has been able to run. `_earned_cap` is 0 until a
## frame has been measured, which is the depth cap.
func _live_cap() -> int:
	var depth := _depth_cap()
	if _earned_cap <= 0:
		return depth
	return mini(depth, _earned_cap)


## What this level means to press with, before the frame is asked (`_live_cap`).
func _depth_cap() -> int:
	var risk_add := 4 * maxi(0, _risk_mult - 1) if _risk_shrine_active else 0
	var loop_add := mini(24, 8 * maxi(0, loop_count))
	return LIVE_CAP_BASE + LIVE_CAP_PER_ISLAND * maxi(0, stage_index) \
		+ LIVE_CAP_PER_PLAYER * maxi(0, party_size() - 1) + int(_trial.get("live_cap_add", 0)) + risk_add + loop_add


## The frame's own say in the crowd above. `TIME_PROCESS` is the last drawn frame
## as the engine measured it - the only reading here that includes everything a
## frame pays for: the scripts, the renderer's setup and whatever the platform
## waits on. Smoothed, so one shader compile or one save is not a reason to thin
## the wave, and stepped once per `BUDGET_INTERVAL`, so a wave eases into what the
## machine can hold instead of snapping.
func _tick_budget(delta: float) -> void:
	var frame_ms := Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	if frame_ms > 0.0:
		_frame_ms = _frame_ms + (frame_ms - _frame_ms) * 0.15
	_budget_clock += delta
	if _budget_clock < BUDGET_INTERVAL:
		return
	_budget_clock = 0.0
	var depth := _depth_cap()
	if _earned_cap <= 0 or _earned_cap > depth:
		_earned_cap = depth
	elif _frame_ms > BUDGET_SLOW_MS and _earned_cap > BUDGET_FLOOR:
		# The worse the frame, the faster the crowd comes down: a frame twice the
		# budget loses two bodies a beat, four times loses four - so a collapse is
		# answered in a couple of seconds instead of half a minute, and a machine
		# that is merely a little slow still gives its wave time to be a wave.
		var over := 1 + int(_frame_ms / BUDGET_SLOW_MS)
		_earned_cap = maxi(BUDGET_FLOOR, _earned_cap - over)
	elif _frame_ms < BUDGET_FAST_MS and _earned_cap < depth:
		_earned_cap += 1


## Index zero sets the initial delay. After that the Pit ramps up while a
## Hollow floor keeps a steady reinforcement interval.
func spawn_interval(index: int) -> float:
	var early := 1.0 if loop_count > 0 else early_spawn_interval_mult(level)
	var loop_pace := 1.0 / minf(2.6, 1.0 + 0.55 * float(loop_count)) if loop_count > 0 else 1.0
	# Keep the initial wait even in co-op. Only subsequent arrivals
	# speed up to account for the extra players' larger roster.
	if index > 0 and biome_id == "caves":
		return CAVE_ARRIVAL_SECONDS * early * loop_pace / _party_multiplier(0.5)
	var tuned := float(SPAWN_STEPS[index]) if index >= 0 and index < SPAWN_STEPS.size() \
		else float(SPAWN_STEPS[SPAWN_STEPS.size() - 1])
	return tuned * LEVEL_LENGTH * early * loop_pace


func queue_clear() -> void:
	_blasts.clear()
	_queue.clear()
	_placement_retry = 0.0
	_brood = null


## Feed the island one body at a time. The level's first body waits out its lead;
## after that, a field with nothing on it pulls the next body in at once, because
## an empty field is no pressure at all. In the Hollow, the clock alone
## releases the next enemy. A slow kill must not hold up the rest of the wave.
func _tick_spawn(delta: float) -> void:
	if _queue.is_empty():
		return
	if _placement_retry > 0.0:
		_placement_retry = maxf(0.0, _placement_retry - delta)
		if _placement_retry > 0.0: return # Also gate the empty-field fast path.
	var empty := _mobs.is_empty()
	if biome_id != "caves":
		var live := 0
		for mob in _mobs:
			if is_instance_valid(mob) and not (mob is BloodSpawn) and _flag(mob, "alive", true):
				live += 1
		empty = live == 0
		var arena_cap := (mini(maxi(2, _risk_mult), 4) if boss_level else mini(maxi(1, _risk_mult), 3)) if _risk_shrine_active else (2 if boss_level else 1)
		var cap := arena_cap if biome_id == "arena" else _live_cap()
		if live >= cap: return
	_spawn_clock -= delta
	if _spawn_clock <= 0.0 or (empty and _spawn_done > 0):
		_spawn_next()


## Field one body in rolled order. No catch-up burst after a slow frame.
func _spawn_next() -> void:
	if _queue.is_empty() or _placement_retry > 0.0:
		return
	if not is_instance_valid(stage): return
	var held := _party_ground()
	# The world list also carries practice opponents; they occupy space but
	# are deliberately absent from the encounter's own alive/clear accounting.
	var guards: Array = world.guards if world != null and world.get("guards") is Array else _mobs
	for mob in guards:
		if is_instance_valid(mob) and _flag(mob, "alive", true): held.append(mob.global_position)
	for prop in _props:
		if is_instance_valid(prop): held.append(prop.global_position)
	if is_instance_valid(field_relics): field_relics.reserve_live_posts(held)
	var at := Vector3.INF
	if biome_id == "caves":
		# Recheck today's party and obstacles, not the gate's old entry line.
		# The crowd stream keeps delayed landings out of loot and roster rolls.
		var posts: Array[Vector3] = stage.spread_points(_crowd_rng, 1, held, MAP_SWEEP_MARGIN, MAP_SWEEP_PARTY_CLEAR)
		if not posts.is_empty(): at = posts[0]
	else:
		var dice_before := _rng.state
		at = stage.random_point(_rng, 6.0, held)
		if not at.is_finite(): _rng.state = dice_before
	if not at.is_finite():
		_placement_retry = PLACEMENT_RETRY_SECONDS
		return
	var spec: Dictionary = _queue.pop_front()
	_spawn_spec(spec, at)
	_spawn_done += 1
	_spawn_clock = spawn_interval(_spawn_done)


## Every hostile of this level still on its feet, for anything that draws over
## them (the health bars) or counts them. The count above is this list's length,
## read without building it.
func live_mobs() -> Array:
	var out: Array = []
	for mob in _mobs:
		if is_instance_valid(mob) and _flag(mob, "alive", true):
			out.append(mob)
	return out


func _live_mobs() -> int:
	var live := 0
	for mob in _mobs:
		if is_instance_valid(mob) and _flag(mob, "alive", true):
			live += 1
	return live


func live_hostile_count() -> int:
	if _client and _synced_living >= 0:
		return _synced_living
	return _live_mobs()


func _blood_live() -> int:
	var count := 0
	for mob in _mobs:
		if is_instance_valid(mob) and mob is BloodSpawn and mob.alive:
			count += 1
	return count


func _retarget_mobs() -> void:
	var bodies := _body_targets()
	for mob in _mobs:
		if not is_instance_valid(mob) or not _flag(mob, "alive", true):
			continue
		if _flag(mob, "replica", false):
			continue
		if "targets" in mob:
			mob.targets = bodies
		# Blood spawn select from the whole list themselves, excluding every
		# protected shop body even if it happens to be the nearest one.
		if mob is BloodSpawn or not mob.has_method("hunt"):
			continue
		# Wave hunting() reports a standing member of this roster, not a timer
		# or a last sighting. Keep that order through knockback and attack tells.
		if mob.has_method("hunting") and bool(mob.call("hunting")):
			continue
		var nearest = _nearest_body(mob.global_position)
		if nearest != null:
			mob.call("hunt", nearest)


## The bodies a typed mob can hold: `devil_mob.gd` declares its quarry list as
## `Array[CharacterBody3D]`, so an untyped array is a type error at the assignment,
## not a missing property.
func _body_targets() -> Array[CharacterBody3D]:
	var out: Array[CharacterBody3D] = []
	for body in _standing_bodies():
		if body is CharacterBody3D:
			out.append(body)
	return out


func _standing_bodies() -> Array:
	var out: Array = []
	for body in _world_bodies():
		if not is_instance_valid(body) or body.is_queued_for_deletion() or not _flag(body, "alive", true):
			continue
		if body.get("floor_pending") != true and not _flag(body, "downed", false) \
				and not (body.has_method("is_downed") and body.is_downed()):
			out.append(body)
	if is_instance_valid(world) and world.is_inside_tree():
		for group_name in [&"skill_boys", &"skill_skeletons"]:
			for ally in world.get_tree().get_nodes_in_group(group_name):
				if ally.alive and not ally.downed and not ally.is_queued_for_deletion() and world.is_ancestor_of(ally):
					out.append(ally)
	return out


func _nearest_body(at: Vector3):
	var best = null
	var best_distance := INF
	for body in _standing_bodies():
		if not MobSenses.can_target(body): continue
		var distance: float = (body as Node3D).global_position.distance_to(at)
		if distance < best_distance:
			best_distance = distance
			best = body
	return best


func _clear_wave() -> void:
	if _client or not run_active or not wave_active or level_cleared:
		return
	_clear_level()


# --- mob spawning ----------------------------------------------------------

## How far under the authored line the wave's health rides, by the level the run
## is on: `OPENING_HEALTH_SCALE` on level one, `1.0` from the tenth level on, and
## a straight line between them. This is read from the global `level`
## and never from `wave`: the ramp belongs to the opening island, not to the first
## level of every island.
func opening_health_scale() -> float:
	if loop_count > 0:
		return 1.0
	var played := float(maxi(0, level - 1)) / float(maxi(1, LEVELS_PER_ISLAND - 1))
	return lerpf(OPENING_HEALTH_SCALE, 1.0, clampf(played, 0.0, 1.0))


## The base values the current gate's faction fights on (`FACTION_TUNING`).
func faction_tuning() -> Dictionary:
	return FACTION_TUNING.get(str(StageScript.biome(biome_id).faction),
		FACTION_TUNING["watchers"])


## How much of its own character a gate has by the level being fought, 0..1: the
## first level of the run is the yardstick's fight whatever door was taken, and a
## faction is fully itself on its island's last level. Read off `level`, like
## `opening_health_scale`, so the ramp belongs to the opening island and not to the
## first level of every island.
func faction_opening_ramp() -> float:
	if loop_count > 0:
		return 1.0
	return clampf(float(maxi(0, level - 1)) / float(maxi(1, LEVELS_PER_ISLAND - 1)),
		0.0, 1.0)


## One dial of the gate's faction (`health`, `rate`, `damage`), eased in over the
## opening island by `faction_opening_ramp`. A dial at or under 1.0 is a body's
## authored softness and not a faction's edge - the pit's 45% blows are what make a
## clone a ranger's fight at every level - so it is returned untouched; only a dial
## that makes a gate harsher than the yardstick opens on `FACTION_OPENING` and waits
## for the depth to earn the rest.
func faction_scale(key: String) -> float:
	var value := float(faction_tuning().get(key, 1.0))
	if value <= 1.0:
		return value
	var opening: Dictionary = FACTION_OPENING.get(
		str(StageScript.biome(biome_id).faction), {})
	return lerpf(float(opening.get(key, 1.0)), value, faction_opening_ramp())


## Act HP scaling factor layered on top of base depth_health:
## - Act 1 (Floors 1..5):   0.90x -> 1.15x (fair against nerfed starter weapons)
## - Act 2 (Floors 6..10):  2.00x -> 2.50x (2x+ health jump)
## - Act 3 (Floors 11..15): 2.90x -> 3.50x (~3.2x health)
## - Act 4 (Floors 16..20): 3.90x -> 4.40x (~4.2x health)
## - Act 5 (Floors 21..25): 4.65x -> 5.00x (~5.0x health)
## - Loop 1+ (Floor 26+):   5.00x baseline carried into loop_health_mult().
static func act_health_mult(eff_level: int) -> float:
	var lv := maxi(1, eff_level)
	if lv <= 5:
		return lerpf(0.90, 1.15, float(lv - 1) / 4.0)
	if lv <= 10:
		return lerpf(2.00, 2.50, float(lv - 6) / 4.0)
	if lv <= 15:
		return lerpf(2.90, 3.50, float(lv - 11) / 4.0)
	if lv <= 20:
		return lerpf(3.90, 4.40, float(lv - 16) / 4.0)
	if lv <= 25:
		return lerpf(4.65, 5.00, float(lv - 21) / 4.0)
	return 5.00


## Smooth, strictly monotonic depth health curve across Floors 1..25 (5 Acts x 5 Floors)
## with 2x..5x health scaling across Acts 2..5. Monster damage stays untouched!
func depth_health() -> float:
	var eff := effective_level()
	var t := float(maxi(0, eff - 1))
	return (OPENING_HEALTH_SCALE + 0.125 * t + 0.0068 * t * t) * act_health_mult(eff) * loop_health_mult()


## Smooth enemy damage curve: gentler opening (0.85x on Floor 1) climbing to 1.85x at Floor 25,
## escalating steeply on Loop 1+.
func depth_damage() -> float:
	var t := float(maxi(0, effective_level() - 1))
	return (0.85 + 0.0417 * t) * loop_damage_mult()


func _spawn_spec(spec: Dictionary, at: Vector3) -> void:
	# The base is the faction's; the depth curve is one multiplier on top of it,
	# so a demon gate at level 12 is a harder island than the wood at level 12 and
	# both are easier than either at level 25. What a faction is worth is read
	# through `faction_scale`, so the opening island is fought on the yardstick and
	# the caves' own mass arrives with the depth that pays for it.
	var archetype := str(spec.get("archetype", ""))
	var arch_row: Dictionary = MobArchetypes.get_row(archetype)
	var superboss_id := str(spec.get("superboss", ""))
	var sb_row: Dictionary = SuperbossFx.get_row(superboss_id)
	var is_boss := bool(spec.get("boss", false))
	var is_loop_boss_elite := bool(spec.get("loop_boss_elite", false))
	var is_elite := bool(spec.get("elite", false)) or not arch_row.is_empty() or is_loop_boss_elite
	var life := depth_health() * faction_scale("health")
	var rate := (1.0 + 0.03 * float(stage_index) + 0.02 * float(wave)) \
		* faction_scale("rate") * loop_rate_mult()
	if is_boss:
		# Meaty multi-phase boss pools across 5 acts:
		# Act 1 (F5) = 9.0x -> Act 2 (F10) = 10.5x -> Act 3 (F15) = 12.0x -> Act 4 (F20) = 13.5x -> Act 5 (F25) = 15.0x.
		var boss_mult := 9.0 + 1.5 * float(mini(4, stage_index))
		if bool(spec.get("optin_boss", false)):
			boss_mult *= 0.85
		life *= boss_mult
	elif is_elite:
		life *= 2.1
		# The Brood's own configuration owns its scaled physique. Other
		# families adjust their actual travel and swing cadence in apply_rank.
		if spec.get("kind") == Brood.KIND:
			rate *= 1.12
	if not arch_row.is_empty():
		life *= float(arch_row.get("life_mult", 1.0))
		rate *= float(arch_row.get("rate_mult", 1.0))
	if not sb_row.is_empty():
		life *= float(sb_row.get("hp_mult", 1.45))
		rate *= float(sb_row.get("rate_mult", 1.25))
	life *= _party_multiplier(0.5)
	# The greed mods that make enemies crueller are the party's own: the worst
	# case of every player is what the island answers with.
	var enemy_damage := faction_scale("damage") * depth_damage()
	if not arch_row.is_empty():
		enemy_damage *= float(arch_row.get("damage_mult", 1.0))
	if not sb_row.is_empty():
		enemy_damage *= float(sb_row.get("damage_mult", 1.18))
	var enemy_speed := 1.0
	for peer in players:
		var run = players[peer]
		if run == null or not is_instance_valid(run):
			continue
		enemy_damage = maxf(enemy_damage, (1.0 + run.engine.stat("enemy_damage_mult")) * depth_damage())
		enemy_speed = maxf(enemy_speed, 1.0 + run.engine.stat("enemy_speed_mult"))
	rate *= enemy_speed
	# Double Trouble's own cost: every body arrives with a bigger pool.
	life *= 1.0 + _party_stat("enemy_health_mult")
	# Empowered Risk Shrine floors scale enemy toughness & threat alongside headcount
	# (+22% HP & +10% damage per extra x) so juiced totems stay genuinely dangerous.
	if _risk_shrine_active and _risk_mult >= 2:
		life *= 1.0 + 0.22 * float(_risk_mult - 1) + maxf(0.0, _party_stat("portal_risk_enemy_hp"))
		enemy_damage *= 1.0 + 0.10 * float(_risk_mult - 1)
	if is_boss:
		# Lower-level bosses (especially Rotten Sea Captain & Glacier Sovereign) deal
		# ~50% less damage on early floors so melee players can engage without getting
		# two-shot, ramping smoothly back to 100% by effective level 15+.
		var boss_early_dmg := clampf(0.48 + 0.04 * float(maxi(0, effective_level() - 2)), 0.48, 1.0)
		enemy_damage *= boss_early_dmg
	life *= float(_trial.get("life", 1.0)) * float(spec.get("life", 1.0))
	if is_elite:
		life *= float(_trial.get("elite_life", 1.0))
	var speed := float(_trial.get("speed", 1.0)) * float(spec.get("speed", 1.0)) \
		* (float(arch_row.get("speed_mult", 1.0)) if not arch_row.is_empty() else 1.0) \
		* (float(sb_row.get("speed_mult", 1.0)) if not sb_row.is_empty() else 1.0) \
		* loop_speed_mult()
	# The post-rank damage factor covers clones and elite spells as well as
	# regular attacks. Applying it to the faction profile too would double it.
	var damage := _party_multiplier(0.25) * float(_trial.get("damage", 1.0)) * float(spec.get("damage", 1.0))
	var mob = null
	match str(spec.get("kind", "watcher")):
		Brood.KIND:
			if _trial.get("id") == "volatile":
				spec["volatile"] = true
			elif _trial.get("id") == "hunters":
				spec["fast"] = true
				speed *= 1.25
			_blood_serial += 1
			var label := "RogueB_%08x_%04d" % [run_seed, _blood_serial]
			mob = _build_blood(spec, at, life, rate, enemy_damage, label, false)
		"devil", "flying", "ocular", "sanctuary", "lich", "tideborn", "frostbound", "gorge":
			mob = _build_devil(spec, at, life, rate, enemy_damage)
		"archer":
			mob = _build_watcher(spec, at, life, rate, enemy_damage, true)
		"caster":
			mob = _build_watcher(spec, at, life, rate, enemy_damage, false, true)
		"clone":
			mob = _build_clone(spec, at, life, rate)
		_:
			mob = _build_watcher(spec, at, life, rate, enemy_damage, false)
	if mob == null:
		return
	_mobs.append(mob)
	_mob_specs[mob.get_instance_id()] = spec
	if mob.has_signal("fire_stage"):
		mob.fire_stage.connect(_on_fire_stage.bind(mob))
	if world != null and world.get("guards") is Array:
		world.guards.append(mob)
	var event := {"t": "mob", "name": str(mob.name), "spec": spec,
		"at": mob.global_position, "life": life, "rate": rate, "damage": enemy_damage * damage,
		"seed": run_seed, "field": _floor_serial, "serial": _mob_serial, "living": _mobs.size()}
	_mob_events[str(mob.name)] = event
	if _batching_mobs:
		_mob_batch.append(event)
	else:
		_broadcast(event)
	if not arch_row.is_empty():
		mob.set_meta(&"mob_archetype", archetype)
		if float(arch_row.get("armor_dr", 0.0)) > 0.0:
			mob.set_meta(&"armor_dr", float(arch_row.armor_dr))
		if float(arch_row.get("regen_pct", 0.0)) > 0.0:
			mob.set_meta(&"vibrant_regen_pct", float(arch_row.regen_pct))
	var mb_title := str(spec.get("title", "")) if bool(spec.get("miniboss", false)) else ""
	if is_loop_boss_elite and "boss" in mob:
		mob.boss = true
	if is_elite or is_boss or not sb_row.is_empty():
		_mark_elite(mob, is_boss, archetype, mb_title, superboss_id, is_loop_boss_elite)
		var is_spelltwister := bool(arch_row.get("spelltwister", false))
		if elite_rites != null and not mob is LichScript:
			if is_spelltwister or (not mob is BloodSpawn and not mob is FlyingScript and not mob is OcularScript and not mob is SanctuaryMob and not mob is TidebornMob and not mob is SeaCaptainMob and not mob is FrostboundMob and not mob is GlacierSovereignMob):
				elite_rites.register(mob, str(StageScript.biome(biome_id).faction), is_boss, level, run_seed, is_spelltwister)
	if speed != 1.0 or damage != 1.0:
		mob.apply_trial(speed, damage)


# The marker must exist before _ready/node_added: network and combat hooks may
# bind there. Never put a practice receipt in the wave's constructor ledger.
func _attach_mob(root: Node3D, mob, spec: Dictionary) -> void:
	if spec.has("_name"):
		mob.name = spec._name
		if spec.has("variant_index"): mob.force_variant_index = int(spec.variant_index)
		mob.set_meta(&"admin_practice", true)
		mob.set_meta(&"admin_spawn_radius", float(spec.get("radius", Brood.BASE_RADIUS * Brood.MINI_SIZE)))
	root.add_child(mob)


func _build_blood(spec: Dictionary, at: Vector3, life: float, rate: float,
		damage: float, label: String, remote: bool, parent: Node3D = null):
	var mob := BloodSpawn.new()
	mob.name = label
	mob.configure(spec, life, rate, damage)
	mob.replica = remote
	var root: Node3D = parent if parent != null else world
	mob.position = root.to_local(at)
	_attach_mob(root, mob, spec)
	if not remote:
		mob.targets = _body_targets()
		if parent == null:
			if mob.matriarch:
				mob.hatchling_born.connect(_on_hatchling.bind(mob, _floor_serial))
			mob.ruptured.connect(_on_blood_ruptured)
			mob.defeated.connect(_on_enemy_defeated)
		_engage(mob, at)
	return mob


## A birth is an ordinary counted enemy constructor, not ten cosmetic blobs.
## Never carry a last queued emission across a wipe, clear or island reset.
func _on_hatchling(spec: Dictionary, at: Vector3, mother: BloodSpawn, field: int) -> void:
	if _client or not run_active or not wave_active or _boss_fell or level_cleared or shop_level or field != _floor_serial \
		or not is_instance_valid(mother) or not mother.alive or mother.is_queued_for_deletion() \
		or not _mob_specs.has(mother.get_instance_id()) or not at.is_finite() or _standing_bodies().is_empty():
		return
	_spawn_spec(spec, at)

## Every spiderling joins the counted roster before its mother leaves it.
func _on_ocular_brood(specs: Array[Dictionary], mother, field: int) -> void:
	if _client or _clearing_all or not run_active or not wave_active or _boss_fell or level_cleared or shop_level \
			or field != _floor_serial or not is_instance_valid(mother) or mother.is_queued_for_deletion() \
			or not _mob_specs.has(mother.get_instance_id()):
		return
	_batching_mobs = true
	_mob_batch.clear()
	for spec in specs:
		_spawn_spec(spec, spec.at)
	_batching_mobs = false
	if not _mob_batch.is_empty():
		var batch := _mob_batch
		_mob_batch = []
		if batch.size() == 1:
			_broadcast(batch[0])
		else:
			for start in range(0, batch.size(), 12):
				var slice := batch.slice(start, mini(start + 12, batch.size()))
				_broadcast({"t": "mob_batch", "seed": run_seed, "field": _floor_serial,
					"mobs": slice, "living": _mobs.size()})


## Local tell/release in real combat emits one reliable, presentation-only receipt.
func _on_fire_stage(event: Dictionary, mob: Node3D) -> void:
	if _client or not run_active or not _mob_specs.has(mob.get_instance_id()): return
	var payload := event.merged({"t": "infernal", "mob": String(mob.name), "field": _floor_serial,
		"seed": run_seed, "tick": Engine.get_physics_frames()})
	var key := "%s/%d" % [mob.name, int(event.cast)]
	if event.cue in ["end", "cancel"]:
		_fire_live.erase(key)
	else:
		_fire_live[key] = [payload, Engine.get_physics_frames()]
	_broadcast(payload)


func _on_blood_ruptured(enemy, at: Vector3, radius: float) -> void:
	if run_active and not _client and _mob_specs.has(enemy.get_instance_id()):
		_broadcast({"t": "mob_burst", "name": str(enemy.name), "at": at,
			"radius": radius, "field": _floor_serial, "seed": run_seed})


func _mob_name(prefix: String) -> String:
	_mob_serial += 1
	return _wave_label(prefix, stage_index, _mob_serial)


func _wave_label(prefix: String, index: int, serial: int) -> String:
	return "Rogue%s_%02d_%04d" % [prefix, index, serial]


## A Lich thrall is a counted, zero-bounty spectral runt cleared automatically if its master falls.
func _on_lich_thrall(spec: Dictionary, at: Vector3, master: LichScript, field: int) -> void:
	if _client or _clearing_all or not run_active or not wave_active or _boss_fell or level_cleared or shop_level \
			or field != _floor_serial or not is_instance_valid(master) or not master.alive \
			or master.is_queued_for_deletion() or not _mob_specs.has(master.get_instance_id()) \
			or not at.is_finite() or _standing_bodies().is_empty():
		return
	var before := _mobs.size()
	_spawn_spec(spec, at)
	if _mobs.size() > before:
		master.track_thrall(_mobs[-1])


func _prefix_for(kind: String) -> String:
	match kind:
		"devil", "native": return "D"
		"sanctuary": return "S"
		"tideborn": return "T"
		"frostbound", "gorge": return "G"
		"flying": return "F"
		"ocular": return "O"
		"caster": return "C"
		"archer": return "A"
		"lich": return "L"
	return "W"


# Both the staged host and an incoming guest must choose the same controller
# before _ready builds a rig or resolves the species profile.
func _creature(kind: String, species: String):
	match kind:
		"flying":
			if species == "ashen_gargoyle": return AshenGargoyle.new()
			if species == "frost_valkyrie": return FrostValkyrie.new()
			return FlyingScript.new()
		"sanctuary": return SanctuaryMob.new()
		"tideborn": return SeaCaptainMob.new() if species == "sea_captain" else TidebornMob.new()
		"frostbound", "gorge": return GlacierSovereignMob.new() if species == "glacier_sovereign" else FrostboundMob.new()
		"ocular": return OcularScript.new()
		"native": return Wildkin.new()
		"lich": return LichScript.new()
	return DevilScript.new()


func _birth_sweep(spec: Dictionary, label: String, at: Vector3, life: float, parent: Node3D,
		kind: String = ""):
	if kind.is_empty():
		kind = spec.get("kind", "watcher")
	var species := str(spec.get("species", "hell_goat" if kind == "devil" else "hollow_warden"))
	var row: Array = _primed.get(label, []) if parent == world else []
	var mob
	# If a seat, weapon mod or spawn serial changed while the door was open,
	# the committed roll wins. Never post a mismatched body on its behalf.
	if row.size() == 4 and row[1] == kind and row[2] == species and row[3].is_equal_approx(at):
		mob = row[0]
		_primed.erase(label)
		if "pool_scale" in mob and "health_pool" in mob:
			mob.pool_scale = maxf(0.05, life)
			mob.health_pool *= mob.pool_scale # private _ready ran at unit pool
			mob.max_health = maxf(mob.health_pool, 1.0)
			mob.health = mob.max_health
	else:
		match kind:
			"caster": mob = CasterScript.new()
			"archer": mob = ArcherScript.new()
			"devil", "flying", "sanctuary", "tideborn", "frostbound", "gorge", "ocular", "native", "lich": mob = _creature(kind, species)
			_: mob = WatcherScript.new()
		if mob is Wildkin:
			mob.configure(spec)
			mob.host = world
		elif mob is OcularScript:
			mob.configure(spec)
		else:
			mob.mob_id = species
		if "pool_scale" in mob and "health_pool" in mob:
			mob.pool_scale = maxf(0.05, life)
	mob.name = label
	mob.position = parent.to_local(at)
	_attach_mob(parent, mob, spec)
	return mob


func _build_watcher(spec: Dictionary, at: Vector3, life: float, rate: float,
		damage_scale: float, is_archer: bool, is_caster: bool = false, parent: Node3D = null):
	var kind := "caster" if is_caster else "archer" if is_archer else "watcher"
	var label: String = spec._name if parent != null else _mob_name(_prefix_for(kind))
	var mob = _birth_sweep(spec, label, at, life, parent if parent != null else world, kind)
	mob.global_position = at
	mob.home = at
	# The wave's own rite, after `_ready` has built the kit from its fallback.
	if is_caster and mob.has_method("set_caster_spell"):
		mob.set_caster_spell(str(spec.get("spell", "")))
	elif is_archer and mob.has_method("set_fire_spell"):
		mob.set_fire_spell(str(spec.get("spell", "")))
	# The island is an arena, not a town: it names no safe ring, so its centre is
	# not a sanctuary and the wave engages a ranger standing on it.
	mob.safe_center = NO_SAFE_RING
	mob.player = _nearest_body(at)
	mob.targets = _body_targets()
	if is_archer:
		mob.elite = bool(spec.get("elite", false)) or bool(spec.get("boss", false))
		mob.set_anchor(at)
		mob.host = world
	# The watcher's dials, after the body exists: the blow it lands and how often.
	if "blow_scale" in mob:
		mob.blow_scale = damage_scale
	if "swing_gap_scale" in mob:
		mob.swing_gap_scale = 1.0 / maxf(rate, 0.05)
	if "windup_scale" in mob:
		mob.windup_scale = 1.0 / maxf(rate, 0.12)
	# An archer is not a hidden ambusher in a run: it stands its watch on the
	# island, so `hunt` is allowed to hand it a quarry instead of the body
	# clearing its own target every frame until something hits it.
	if is_archer and mob.has_method("stand_watch"):
		mob.stand_watch()
	if mob.has_method("mob_wake"):
		mob.mob_wake()
	# The piece in a melee body's hand. An archer keeps the bow its own `_ready`
	# put there, and a caster's hands are empty: arming either took the fight out
	# of the body the wave paid for.
	if not is_archer and not is_caster and mob.has_method("arm"):
		if not spec.has("arm"): spec["arm"] = _watcher_arm()
		if mob.weapon_item != spec.arm:
			mob.arm(spec.arm)
	if spec.has("summoned_tint") and is_instance_valid(mob.get("_visual")) and mob._visual.has_method("set_tint"):
		mob._visual.set_tint(spec.summoned_tint)
	if parent == null: mob.defeated.connect(_on_enemy_defeated)
	if parent == null and world.has_method("_on_enemy_attack"):
		mob.attacked.connect(Callable(world, "_on_enemy_attack"))
	# Every body of the wave is put on the party the frame it lands, melee or bow:
	# a wave that had to find the player by sight alone stood facing whatever it
	# spawned against, and half an island is outside a 140-degree cone.
	_engage(mob, at)
	return mob


## Point a body the wave has just placed at the party. A wave is a fight the
## moment it lands: the nearest standing ranger is handed over as the quarry, so
## nothing stands facing the wall it spawned against waiting to be noticed.
func _engage(mob, at: Vector3) -> void:
	if _client or not is_instance_valid(mob) or mob.replica:
		return
	if mob is DevilScript or mob is CloneScript:
		mob.wave_pursuit = true
	var target = _nearest_body(at)
	if target == null or not mob.has_method("hunt"):
		return
	mob.hunt(target)


func _watcher_arm(dice: RandomNumberGenerator = null) -> String:
	var arms := ["club_makeshift", "axe_makeshift", "sword_short", "dagger_iron"]
	return str(arms[(dice if dice != null else _rng).randi_range(0, arms.size() - 1)])


func _build_devil(spec: Dictionary, at: Vector3, life: float, rate: float,
		damage_scale: float, parent: Node3D = null):
	var kind := str(spec.get("kind", "devil"))
	var label: String = spec._name if parent != null else _mob_name(_prefix_for(kind))
	var mob = _birth_sweep(spec, label, at, life, parent if parent != null else world, kind)
	# The mob class renames itself in `_ready`; the stream finds a body by name,
	# so the run's own name has to be the last word.
	mob.name = label
	mob.global_position = at
	mob.home = at
	mob.safe_center = NO_SAFE_RING
	mob.player = _nearest_body(at)
	mob.targets = _body_targets()
	if parent == null: mob.defeated.connect(_on_enemy_defeated)
	if parent == null and mob is OcularScript:
		if mob.mob_id == "ocular_spider" and level <= LEVELS_PER_ISLAND:
			mob.stare_seconds = 0.5
			mob.brood_scale = _floor_population(level)
		mob.brood_released.connect(_on_ocular_brood.bind(mob, _floor_serial))
	if parent == null and mob is LichScript:
		mob.thrall_born.connect(_on_lich_thrall.bind(mob, _floor_serial))
	if parent == null and world.has_method("_on_enemy_attack"):
		mob.attacked.connect(Callable(world, "_on_enemy_attack"))
	if mob.has_method("apply_difficulty"):
		mob.apply_difficulty(life, rate)
	if mob is LichScript:
		mob.spell_damage_scale = damage_scale
	if not is_equal_approx(damage_scale, 1.0) or mob is FlyingScript or mob is OcularScript or mob is LichScript:
		mob.profile["damage"] = float(mob.profile.get("damage", 8.0)) * damage_scale
	if mob is FlyingScript:
		if bool(spec.get("boss", false)) or bool(spec.get("elite", false)):
			mob.apply_rank(bool(spec.get("boss", false)))
		mob.place_in_flight(at)
	elif mob is SanctuaryMob and spec.has("vent"):
		mob.erupt_from(spec.vent, spec.delay)
	elif mob is TidebornMob and bool(spec.get("perched", false)):
		mob.configure_perch(float(spec.get("perch_yaw", 0.0)), true)
	_engage(mob, at)
	return mob


func _build_clone(spec: Dictionary, at: Vector3, life: float, rate: float, parent: Node3D = null):
	var mob := CloneScript.new()
	var root: Node3D = parent if parent != null else world
	_attach_mob(root, mob, spec)
	mob.name = spec._name if parent != null else _mob_name("C")
	# How hard it fights is the session's dial (`CloneAi`), not the wave's: the
	# depth already picks the kit and the gate already picks the pool, and the
	# third hand on this body is the player's own difficulty.
	mob.ai_tier = int(spec.get("ai_tier", CloneAi.current_tier))
	# One depth block above the wave for a boss, never two: the boss is already
	# three times the pool, and its kit should read as the next block's, not as a
	# body from twenty levels deeper than the party.
	mob.configure(int(spec.get("slot", _mob_serial)),
		int(spec.get("depth", stage_index + 1 + int(bool(spec.get("boss", false))))), true, "scene")
	if is_instance_valid(world.get("abilities")):
		world.abilities.bind_clone(mob)
	# What one of its blows is worth: the pit's base, on the same table the pool
	# and the speed come from. A clone carries a real kit; this is the hand that
	# holds it, not a second body.
	mob.damage_scale = faction_scale("damage") if parent == null else float(FACTION_TUNING.clones.damage)
	var facing := Vector3.FORWARD
	if is_instance_valid(stage): facing = at.direction_to(stage.global_position + Vector3.BACK)
	mob.spawn_at(at, facing)
	mob.targets = _body_targets()
	if parent == null: mob.defeated.connect(_on_enemy_defeated)
	if parent == null and world.has_method("_on_enemy_attack"):
		mob.attacked.connect(Callable(world, "_on_enemy_attack"))
	if mob.has_method("apply_difficulty"):
		mob.apply_difficulty(life, rate)
	mob.aggro_range = 120.0
	# The island is placed in world space; the frontier's origin-centred box
	# can be nowhere near it. Stage geometry owns the wave's footing.
	mob.bounds = INF
	_engage(mob, at)
	return mob


## Guest-side replica of a host spawn. The session's snapshot stream finds a body
## by name, so the copy must exist before the first state arrives; it runs no AI
## and writes nothing but what the wire says.
func _spawn_replica(event: Dictionary) -> void:
	var label := str(event.get("name", ""))
	# Sync is broadcast to every guest. A name belongs to one body for the
	# lifetime of this field, even after its short corpse has faded.
	if label.is_empty() or _replicas.has(label) or (boss_level and level_cleared):
		return
	var mob = _build_replica(event, world)
	_register_replica(event, mob)


func _register_replica(event: Dictionary, mob) -> void:
	_replicas[event.name] = mob
	if event.has("living"):
		_synced_living = int(event.living)
	_mobs.append(mob)
	if world.get("guards") is Array:
		world.guards.append(mob)


func _build_replica(event: Dictionary, parent: Node3D):
	var label := str(event.name)
	var spec: Dictionary = event.get("spec", {})
	var at: Vector3 = event.get("at", Vector3.ZERO)
	var mob = null
	var kind := str(spec.get("kind", "watcher"))
	if kind == Brood.KIND:
		mob = _build_blood(spec, at, float(event.life), float(event.rate),
			float(event.damage), label, true, parent)
	elif kind in ["native", "devil", "flying", "ocular", "sanctuary", "tideborn", "frostbound", "gorge", "lich"]:
		var species := str(spec.get("species", "hell_goat"))
		mob = _creature(kind, species)
		if kind in ["native", "ocular"]: mob.configure(spec)
		else: mob.mob_id = species
		if kind in ["flying", "ocular", "sanctuary", "tideborn", "frostbound", "gorge", "lich"]: mob.replica = true
		_attach_mob(parent, mob, spec)
		mob.global_position = at
		if mob is TidebornMob and bool(spec.get("perched", false)):
			mob.configure_perch(float(spec.get("perch_yaw", 0.0)), true)
		if mob.has_method("apply_difficulty"): mob.apply_difficulty(float(event.get("life", 1.0)), float(event.get("rate", 1.0)))
	elif kind == "clone":
		mob = CloneScript.new()
		_attach_mob(parent, mob, spec)
		mob.ai_tier = int(spec.get("ai_tier", CloneAi.current_tier))
		mob.configure(int(spec.get("slot", event.get("serial", 0))),
			int(spec.get("depth", stage_index + 1 + int(bool(spec.get("boss", false))))), false, "scene")
		mob.spawn_at(at)
		if mob.has_method("apply_difficulty"): mob.apply_difficulty(float(event.get("life", 1.0)), float(event.get("rate", 1.0)))
	else:
		if kind == "caster":
			mob = CasterScript.new()
			# The variant is seeded from the node's own ordinal, so a caster's
			# name has to be the run's name before `_ready`, exactly as on the
			# host. Its rite still arrives from the spec below.
			mob.name = label
		else:
			mob = (ArcherScript.new() if kind == "archer" else WatcherScript.new())
			mob.name = label
		# A species is read by `_ready`; a replica must be told before it enters
		# the tree, exactly as a host spawn is.
		mob.mob_id = str(spec.get("species", "hollow_warden"))
		# A replica is built at the host's own scale: the wave's life is the
		# health the guest must show, not one it rolls for itself. Both watcher
		# classes take it as the same dial.
		mob.pool_scale = maxf(0.1, float(event.get("life", 1.0)))
		_attach_mob(parent, mob, spec)
		mob.global_position = at
	if kind != "caster" and kind != Brood.KIND:
		mob.name = label
	# The rite travels in the spec, so a guest's caster or archer is the host's.
	if kind == "caster" and mob.has_method("set_caster_spell"):
		mob.set_caster_spell(str(spec.get("spell", "")))
	elif kind == "archer" and mob.has_method("set_fire_spell"):
		mob.set_fire_spell(str(spec.get("spell", "")))
	elif spec.has("arm") and mob.has_method("arm"):
		mob.arm(str(spec.arm))
	if spec.has("summoned_tint") and is_instance_valid(mob.get("_visual")) and mob._visual.has_method("set_tint"):
		mob._visual.set_tint(spec.summoned_tint)
	if mob.has_method("mark_replica"):
		mob.mark_replica()
	else:
		mob.set("replica", true)
	if kind != Brood.KIND and "safe_center" in mob:
		mob.safe_center = NO_SAFE_RING
	var r_arch := str(spec.get("archetype", ""))
	var r_mb := str(spec.get("title", "")) if bool(spec.get("miniboss", false)) else ""
	var r_sb := str(spec.get("superboss", ""))
	var r_loop_boss := bool(spec.get("loop_boss_elite", false))
	if bool(spec.get("elite", false)) or bool(spec.get("boss", false)) or MobArchetypes.valid(r_arch) or SuperbossFx.valid(r_sb):
		_mark_elite(mob, bool(spec.get("boss", false)), r_arch, r_mb, r_sb, r_loop_boss)
	if event.has("snapshot"): mob.apply_snapshot(event.snapshot)
	return mob


func _mark_elite(mob, boss: bool, archetype: String = "", miniboss_title: String = "",
		superboss_id: String = "", is_loop_boss_elite: bool = false) -> void:
	if mob == null or not is_instance_valid(mob):
		return
	var has_arch := MobArchetypes.valid(archetype)
	var has_superboss := SuperbossFx.valid(superboss_id)
	var is_miniboss := not boss and not miniboss_title.is_empty()
	mob.set_meta(&"elite_bar", true)
	if is_miniboss:
		mob.set_meta(&"miniboss", true)
	if is_loop_boss_elite:
		mob.set_meta(&"loop_boss_elite", true)
	if has_arch:
		mob.set_meta(&"mob_archetype", archetype)
		mob.set_meta(&"bar_color", MobArchetypes.bar_color_of(archetype))
		mob.set_meta(&"bar_tag", miniboss_title if is_miniboss else MobArchetypes.label_of(archetype))
	elif is_miniboss:
		mob.set_meta(&"bar_tag", miniboss_title)
	if "elite" in mob:
		mob.elite = true
	if (boss or is_loop_boss_elite) and "boss" in mob:
		mob.boss = true
	if mob.has_method("apply_rank"):
		mob.apply_rank(boss)
	if is_loop_boss_elite and not boss and not mob.has_meta(&"loop_boss_scaled"):
		mob.set_meta(&"loop_boss_scaled", true)
		mob.scale *= 1.15
	if has_superboss:
		SuperbossFx.dress(mob, superboss_id)
	var label := Label3D.new()
	label.name = CorpseHold.RANK_TAG
	var base_boss_tag := "THE LICH" if mob is LichScript else ("ROTTEN SEA CAPTAIN" if mob is SeaCaptainMob else ("GLACIER SOVEREIGN" if mob is GlacierSovereignMob else ("MAW MATRIARCH" if mob is BloodSpawn and mob.matriarch else "BOSS")))
	var tag_text := ""
	if has_superboss:
		tag_text = "SUPERBOSS  ·  %s %s" % [SuperbossFx.title_of(superboss_id), base_boss_tag]
	elif boss:
		tag_text = ("%s %s" % [MobArchetypes.label_of(archetype), base_boss_tag]) if has_arch else base_boss_tag
	elif is_miniboss:
		tag_text = ("%s %s" % [MobArchetypes.label_of(archetype), miniboss_title]) if has_arch else miniboss_title
	else:
		tag_text = MobArchetypes.label_of(archetype) if has_arch else "ELITE"
	var tag_color: Color = SuperbossFx.color_of(superboss_id) if has_superboss else (MobArchetypes.color_of(archetype) if has_arch else (Color(0.55, 0.92, 1.0) if mob is GlacierSovereignMob else (Color(0.32, 0.98, 0.78) if (mob is LichScript or mob is SeaCaptainMob) else (Color(1.0, 0.42, 0.26) if boss else (Color(1.0, 0.56, 0.24) if is_miniboss else Color(1.0, 0.78, 0.35))))))
	var glow_color: Color = SuperbossFx.color_of(superboss_id) if has_superboss else (MobArchetypes.light_of(archetype) if has_arch else (Color(0.36, 0.84, 1.0) if mob is GlacierSovereignMob else (Color(0.18, 0.94, 0.70) if (mob is LichScript or mob is SeaCaptainMob) else Color(1.0, 0.4, 0.2))))
	label.text = tag_text
	label.font_size = 82 if has_superboss else (64 if boss else (56 if is_miniboss else 44))
	label.pixel_size = 0.006
	label.modulate = tag_color
	label.outline_modulate = Color(0.05, 0.03, 0.02, 0.95)
	label.outline_size = 14
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.position.y = float(mob.rank_tag_height()) if mob.has_method("rank_tag_height") else 2.6
	mob.add_child(label)
	# Only true bosses carry a dynamic OmniLight3D so Level 50 champion packs
	# don't stack 25+ overlapping dynamic lights in OpenGL 3.3 Compatibility.
	if boss:
		var light := OmniLight3D.new()
		light.light_color = glow_color
		light.light_energy = 2.1 if has_arch else 1.6
		light.omni_range = 6.5 if has_arch else 6.0
		light.shadow_enabled = false
		light.position = Vector3(0.0, 2.0, 0.0)
		mob.add_child(light)


## Tick live champion archetype behaviours on the host (VIBRANT continuous HP regen & emerald pulse).
func _tick_archetypes(delta: float) -> void:
	if _client or _mobs.is_empty():
		return
	_archetype_clock += delta
	_vibrant_fx_clock += delta
	if _archetype_clock < 0.25:
		return
	var step := _archetype_clock
	_archetype_clock = 0.0
	var emit_fx := _vibrant_fx_clock >= 2.0
	if emit_fx:
		_vibrant_fx_clock = 0.0
	for mob in _mobs:
		if not is_instance_valid(mob) or mob.get("alive") != true:
			continue
		if mob.has_meta(&"vibrant_regen_pct"):
			var pct := float(mob.get_meta(&"vibrant_regen_pct", 0.0))
			var cur := float(mob.get("health"))
			var cap := float(mob.get("max_health"))
			if pct > 0.0 and cur > 0.0 and cur < cap:
				mob.health = minf(cap, cur + cap * pct * step)
				if emit_fx and is_instance_valid(stage) and mob is Node3D:
					ProcFx.ring(stage, (mob as Node3D).global_position, Color("38f27a"), 1.65)


func _free_mobs() -> void:
	if practice != null: practice.close()
	_boss_fell = false
	_synced_living = -1
	_dismiss_encounter()
	# The field's dead go with the field's living: a corpse belongs to the level
	# it fell on, and the hold that would have kept it for five minutes is not
	# worth carrying into the next level's clean ground.
	for corpse in corpses:
		if is_instance_valid(corpse):
			(corpse as Node).queue_free()
	corpses.clear()


# Unspent enemies leave without a death, kill income, or a corpse. Keep the
# actual casualties, personal loot and props in place until the next floor.
func _dismiss_encounter() -> void:
	elements.clear()
	if elite_rites != null: elite_rites.clear()
	_fire_mirror.clear()
	_fire_live.clear()
	_blasts.clear()
	# Arrows and clone spells fly as world siblings, not children of the
	# shooter. Don't let a paid boss's last shaft down the last chest owner.
	if is_instance_valid(world) and (not _mobs.is_empty() or not corpses.is_empty()):
		for shot in world.get_children():
			if not (shot is ArrowScript or shot is CloneScript.SpellProjectile) or not shot.flying:
				continue
			var shooter = shot.shooter
			if is_instance_valid(shooter) and (_mob_specs.has(shooter.get_instance_id()) or corpses.has(shooter)):
				shot.set_physics_process(false)
				shot.queue_free()
	for mob in _mobs:
		if is_instance_valid(mob):
			if world != null and world.get("guards") is Array and world.guards.has(mob):
				world.guards.erase(mob)
			# A guest can already have the death-stream pose of an escort.
			if _client and mob.get("alive") == false:
				corpses.append(mob)
				continue
			if mob is BloodSpawn and mob.matriarch:
				mob.cancel_brood()
			elif mob is DevilScript and not mob.replica:
				mob._release_fire()
			# queue_free is end-of-frame. No last strike or fuse on cleared ground.
			mob.process_mode = Node.PROCESS_MODE_DISABLED
			if mob is CollisionObject3D:
				mob.collision_layer = 0
				mob.collision_mask = 0
			mob.hide()
			mob.queue_free()
	_mobs.clear()
	_mob_specs.clear()
	_mob_events.clear()
	_replicas.clear()


func _count_remaining_bosses() -> int:
	var left := 0
	for raw_spec in _mob_specs.values():
		if raw_spec is Dictionary and bool((raw_spec as Dictionary).get("boss", false)):
			left += 1
	for q_spec: Dictionary in _queue:
		if bool(q_spec.get("boss", false)):
			left += 1
	return left


func _on_enemy_defeated(enemy, reward: int) -> void:
	if _client or not run_active or not is_instance_valid(enemy):
		return
	var id: int = (enemy as Node).get_instance_id()
	# Spending the live spec is the receipt. A second signal, or a signal from
	# a body awaiting deletion after a gate/teardown, has no receipt to spend.
	if not _mob_specs.has(id):
		return
	var spec: Dictionary = _mob_specs.get(id, {})
	_mob_specs.erase(id)
	if elite_rites != null: elite_rites.forget(enemy)
	for key: String in _fire_live.keys():
		var event: Dictionary = _fire_live[key][0]
		if event.mob == str(enemy.name):
			if event.spell != "ocular_death":
				event = event.duplicate()
				event.cue = "cancel"
				_broadcast(event)
			_fire_live.erase(key)
	_mob_events.erase(str(enemy.name))
	var blood := str(spec.get("kind", "")) == Brood.KIND
	var spiderling := str(spec.get("species", "")) == "ocular_spiderling"
	var summoned := bool(spec.get("summoned", false))
	var is_miniboss := bool(spec.get("miniboss", false))
	var is_loop_boss_elite := bool(spec.get("loop_boss_elite", false))
	var superboss_id := str(spec.get("superboss", ""))
	var main_boss := (boss_level or _optin_boss_state == 1) and wave_active and bool(spec.get("boss", false))
	if main_boss:
		if superboss_id == SuperbossFx.PLAGUE and is_instance_valid(stage):
			_warn_blast(enemy.global_position, false)
		var bosses_left := _count_remaining_bosses()
		if bosses_left <= 0:
			_boss_fell = true
		else:
			_status("Boss defeated  ·  %d boss%s remaining!" % [bosses_left, "" if bosses_left == 1 else "es"], 3.5)
	elif is_loop_boss_elite:
		var lb_name := str(spec.get("title", "ROAMING BOSS"))
		_status("ROAMING BOSS SLAIN  ·  %s FALLS!" % lb_name, 3.5)
	elif is_miniboss:
		_miniboss_slain = true
		var mb_name := str(spec.get("title", _miniboss_title))
		_status("WANDERING MINI-BOSS SLAIN  ·  %s FALLS!  (+BONUS HOARD ON CLEAR)" % mb_name, 4.5)
	# Faction deaths only. A nest, self-burst or summoned child must not
	# multiply into another litter or a chain of dozens of overlapping blasts.
	if wave_active and not blood and not spiderling and not summoned and not main_boss:
		match _trial.get("id"):
			"respawn":
				if not spec.get("returned", false):
					var echo := spec.duplicate()
					echo["returned"] = true
					if spec.kind == "clone": echo["slot"] = enemy.clone_id
					if spec.kind == "ocular": echo["egg_sac"] = false
					# A return has a fresh landing, not the original lava jump.
					echo.erase("vent")
					echo.erase("delay")
					_queue.append(echo)
			"rupture":
				_warn_blast(enemy.global_position, false)
	if blood or spiderling or main_boss:
		_broadcast({"t": "mob_dead", "name": str(enemy.name), "snapshot": enemy.snapshot(),
			"seed": run_seed, "field": _floor_serial})
	_mobs.erase(enemy)
	corpses.append(enemy)
	if not enemy.has_meta(&"admin_practice") and not (blood and enemy.state == "BURST"):
		enemy.add_to_group(&"skill_corpses")
	if world != null and world.get("guards") is Array and world.guards.has(enemy):
		world.guards.erase(enemy)
	total_kills += 1
	# The corpse isn't a container. Its killer's optional personal fortune
	# roll is separate from the wave's normal income.
	var killer = _killer_of(enemy)
	if killer != null and not enemy.has_meta(&"admin_practice") and not spiderling and not summoned and not (blood and enemy.state == "BURST"):
		Fortune.try_drop(self, killer, "mob_card_chance", Fortune.hunt_scale(spec), enemy.global_position)
	# Regular encounters contribute part of a purchase. Bosses still carry
	# the large bounty; wandering mini-bosses pay a hefty mid-act bounty;
	# swarms pay only for actual kills, never self-bursts.
	var bounty_mult := 2.2 if main_boss else (1.5 if is_loop_boss_elite else (1.35 if is_miniboss else 0.45))
	if SuperbossFx.valid(superboss_id):
		bounty_mult *= float(SuperbossFx.get_row(superboss_id).get("gold_mult", 1.5))
	var gain := ceili(maxf(1.0, float(reward)) * bounty_mult)
	if (main_boss or is_miniboss or is_loop_boss_elite or bool(spec.get("elite", false))) and killer != null and is_instance_valid(killer):
		gain += maxi(0, roundi(float(killer.engine.stat("gold_on_kill_flat"))))
	if blood:
		gain = 1 if reward > 0 and enemy.state != "BURST" else 0
	elif spiderling:
		gain = 2 if reward > 0 else 0
	elif summoned:
		gain = 0
	if is_detour_biome(biome_id) and gain > 0:
		var arena_mult := BLOOD_ARENA_KILL_GOLD_MULT * (1.0 + maxf(0.0, _party_stat("portal_arena_gold_mult")))
		gain = roundi(float(gain) * arena_mult)
	elif _risk_shrine_active and gain > 0:
		var risk_bonus := maxf(0.0, _party_stat("portal_risk_gold_mult"))
		if risk_bonus > 0.0:
			gain = roundi(float(gain) * (1.0 + risk_bonus))
	if loop_count > 0 and gain > 0:
		gain = roundi(float(gain) * loop_gold_mult())
	_earn_gold(gain, killer, GoldReceipt.CASUALTY)
	if bool(spec.get("elite", false)) or bool(spec.get("boss", false)):
		# An elite or a boss comes apart in a way a runt does not: a low ring, a
		# scatter of ashes and a moment of dark red, sized to the body's pool.
		var pool := float((enemy as Object).get("max_health")) \
			if (enemy as Object).get("max_health") != null else 120.0
		var pop_scale := clampf(pool / 120.0, 0.8, 3.0)
		var pop_color := Color(1.0, 0.7, 0.3)
		ProcFx.kill_pop(stage, (enemy as Node3D).global_position, pop_color, pop_scale)
		CombatReceipts.record_fx("kill_pop", (enemy as Node3D).global_position, [pop_color, pop_scale])
	# Count at the rate held on each kill. Equipping another stack cannot
	# retroactively multiply the progress earned by the party.
	if gain > 0 and not blood and not spiderling:
		_chest_progress += roundi(_party_stat("extra_chest_kills") * 100.0)
		if _chest_progress >= 100:
			_chest_progress -= 100
			_spawn_wild_chest((enemy as Node3D).global_position)
	if _blast_gold >= 0:
		_blast_casualty = true
		return
	state_changed.emit()
	# Coalesce rapid kills on the same physics tick into a single state packet.
	_mark_state_dirty()


func begin_blast_rewards() -> void:
	_blast_gold = 0
	_blast_casualty = false


func end_blast_rewards() -> void:
	var payment := _blast_gold
	var changed := _blast_casualty
	_blast_gold = -1
	_blast_casualty = false
	_award_gold(payment, true)
	if changed and run_active:
		state_changed.emit()
		_mark_state_dirty()


func _killer_of(enemy) -> Variant:
	var last := int(enemy.get("last_hitter")) if "last_hitter" in enemy else -1
	return _run_of_slot(last)


func roll_relic_fortune(source: int, at: Vector3) -> void:
	Fortune.try_drop(self, _run_of_slot(source), "relic_card_chance", 1.0, at)


func _run_of_slot(last: int) -> Variant:
	if last < 0:
		return null
	var found = null
	for peer in players:
		var run = players[peer]
		if not is_instance_valid(run) or not is_instance_valid(run.body) or run.body.is_queued_for_deletion():
			continue
		if int(run.body.get("slot")) == last:
			if found != null:
				return null # No receipt may be awarded to a guessed owner.
			found = run
	return found


enum GoldReceipt { REWARD, CONTACT, CASUALTY }

## An earn factor applies to income, never to a purchase or a landed-hit tithe.
## A shared receipt (such as the wave clear) uses the human party's mean.
func _earn_gold(base: float, runner = null, receipt := GoldReceipt.REWARD) -> int:
	if base <= 0.0 or _client:
		return 0
	var account := 0
	var factor := 1.0
	if is_instance_valid(runner):
		account = runner.get_instance_id()
		factor = runner.currency_multiplier()
	else:
		var sum := 0.0
		var souls := 0
		for peer in player_peers():
			var owner = players.get(peer)
			if is_instance_valid(owner):
				sum += float(owner.currency_multiplier())
				souls += 1
		if souls > 0:
			factor = sum / souls
	var earned := base * maxf(0.0, factor) + float(_gold_remainder.get(account, 0.0))
	var paid := floori(earned + 0.0000001)
	_gold_remainder[account] = maxf(0.0, earned - paid)
	if receipt == GoldReceipt.CASUALTY and _blast_gold >= 0:
		_blast_gold += paid
	else:
		_award_gold(paid, receipt != GoldReceipt.REWARD)
	return paid


## The purse every mode spends from. Gold lives in `PlayerState` behind the
## `Warband` autoload, so the town's vendors, the altar's purse and this island's
## stall all read one number: a kill on the island buys a piece at the rack.
func gold() -> int:
	if _client:
		return gold_mirror
	if world != null and world.get("warband") != null:
		return int(world.warband.gold()) + maxi(0, _blast_gold)
	return 0


func sale_price(rarity: String) -> int:
	return Mods.sell_price(rarity, effective_level() if run_active else 1)


## The world matched the sender's reach against this exact physical copy.
## Retire it before notifying purse listeners. Sales aren't perk-boosted income.
func sell_drop(peer: int, drop: WarbandPickup) -> bool:
	if _client or world.warband.lent or drop.collected or drop.claiming or has_gate_vote() \
			or is_preparing() or (run_active and _inventory_owner(peer) == null):
		return false
	var amount := sale_price(drop.rarity)
	if amount <= 0: return false
	var label := drop.label_text()
	drop.collect()
	_award_gold(amount, false)
	_notice_peer(peer, "Sold %s  ·  +%d gold" % [label, amount])
	return true


func _award_gold(amount: int, combat_receipt: bool) -> void:
	if amount <= 0:
		return
	# The world's own funnel is the one place a kill is paid, so the campaign's
	# strip and this plate can never drift: it writes the shared purse and
	# repaints the band's counter. Guests are told the resulting total rather
	# than the delta, so a lost or reordered event cannot leave two peers
	# counting different purses.
	if world != null and world.has_method("_pay_kill"):
		world.call("_pay_kill", amount, combat_receipt)
	gold_mirror = gold()
	_broadcast({"t": "gold", "total": gold_mirror})


func _award_keys(amount: int, reason: String) -> void:
	if amount <= 0:
		return
	keys_earned += amount
	var meta = get_node_or_null("/root/Roguelite")
	if meta != null and meta.has_method("award_keys"):
		meta.award_keys(amount, reason)
	_broadcast({"t": "keys", "amount": amount, "reason": reason, "earned": keys_earned,
		"field": _floor_serial, "seed": run_seed})


# The run total sequences reliable awards. A sync reports the total but does
# not bank history for a late joiner; only a new receipt credits their purse.
func _bank_key_receipt(event: Dictionary) -> void:
	var total := int(event.earned)
	if total > keys_earned:
		keys_earned = total
		get_node("/root/Roguelite").award_keys(int(event.amount), str(event.reason))


# --- the island's furniture ------------------------------------------------

func _spawn_prop(kind: String, at: Vector3, payload: Dictionary, serial: int = 0) -> Node3D:
	var node: Node3D = null
	match kind:
		"chest":
			node = Props.chest(stage, at, str(payload.get("style", "chest")), payload)
		"shop":
			var stock: Dictionary = payload.get("stock", {})
			node = Props.shop(stage, at, stock.get(local_peer(), []), payload)
			if shop_level:
				# The flat reward clearing faces the entry (+Z). Stay outside R
				# reach of the counter, with the foot flush to the actual floor.
				market_dummy = TrainingDummy.new()
				market_dummy.name = "MarketDummy_%d" % _floor_serial
				market_dummy.style = 1
				market_dummy.position = Vector3(MARKET_FLANK, -ArenaLayout.CONTACT_LIFT, 0.0)
				node.add_child(market_dummy)
		Props.GEAR_STALL:
			node = Props.shop(stage, at, gear_wares_for(int(payload.shop_serial), local_peer()), payload)
		Props.PEDDLER:
			node = Props.peddler(stage, at, payload)
		Props.LECTERN:
			node = Props.lectern(stage, at, payload)
		Props.RISK_SHRINE:
			node = Props.risk_shrine(stage, at, payload)
		Fortune.KIND:
			var card := Fortune.new()
			card.stand(self, at, payload)
			node = card
		"portal":
			if payload.get("biome") == "caves" and biome_id != "caves":
				CaveKit.begin_room_load()
			# The lintel carries the gate's own name (its faction and biome); the
			# destination is in the payload and the prompt line.
			node = Props.portal(stage, at, str(payload.get("biome", biome_id)),
				str(payload.get("title", payload.get("name", "GATE"))), payload)
	if node == null:
		return null
	if serial == 0:
		_serial += 1
		serial = _serial
	node.set_meta("serial", serial)
	_props.append(node)
	_props_by_serial[serial] = node
	if kind == "chest":
		chest_stood.emit(node)
	return node


func _broadcast_prop(node: Node3D, kind: String, payload: Dictionary) -> void:
	if node == null:
		return
	_broadcast({"t": "prop", "serial": int(node.get_meta("serial")), "kind": kind,
		"at": node.global_position, "payload": payload})


func _clear_stage_props() -> void:
	clear_item_focus()
	market_dummy = null # The stall owns its lifetime, not the enemy or interaction lists.
	if world != null and world.has_method("clear_run_inventory_drops"):
		world.clear_run_inventory_drops()
	if field_relics != null:
		field_relics.clear_floor()
	for prop in _props:
		if is_instance_valid(prop):
			(prop as Node).queue_free()
	_props.clear()
	_props_by_serial.clear()
	_opened.clear()
	_users.clear()
	draft_offers.clear()
	shop_wares.clear()
	_lessons_used.clear()
	_shop_rolls.clear()
	_chest_paid.clear()
	_owed_chests.clear()
	_level_raised = false
	_chest_touched = false
	_floor_clear_paid = false
	_miniboss_active = false
	_miniboss_title = ""
	_miniboss_slain = false
	_guest_biomes.clear()
	_optin_boss_state = 0
	_optin_mound_serial = 0
	_risk_chest_stood = false
	_risk_shrine_serial = 0
	_risk_mult = 0
	_risk_reward_tier = ""
	# A standing field belongs to the level that opened it: a new island is a new
	# set of coordinates and a fresh mob list.
	_zones.clear()
	_proc_visuals.clear()
	_proc_received_serial = 0
	if is_instance_valid(stage):
		for child in stage.get_children():
			if child is ProcFx.Aura or child is ProcProjectile:
				child.queue_free()


## The contract a fresh run opens under: Floor 1 rewards gold, supplies, and PoE gear.
func _starter_contract() -> Dictionary:
	var chest := {"surface": "", "tier": Mods.RARITY_COMMON, "mult": 1, "payout": Mods.PAYOUT_GEAR}
	return {
		"kind": "combat", "biome": "wilderness", "faction": "watchers",
		"trial": TRIAL_OPEN, "trial_params": {},
		"chest": chest, "label": "FLOOR 1", "next_level": 1,
	}


func _skill_promise(promise: Dictionary) -> Dictionary:
	var tier := str(promise.get("tier", Mods.RARITY_COMMON))
	if tier == Mods.RARITY_UNCOMMON:
		tier = Mods.RARITY_COMMON
	elif tier == Mods.RARITY_RARE:
		tier = Mods.RARITY_EPIC
	return Mods.promise(Mods.CHEST_ABILITY, tier)


## The elite tier is already priced into the promise. Only double changes
## the number of personal boxes, regardless of which challenge it drew.
func _contract_chest(trial: String, promise: Dictionary) -> Dictionary:
	return {"surface": str(promise.get("surface", "")),
		"tier": str(promise.get("tier", "")),
		"mult": 2 if trial == TRIAL_DOUBLE else 1}


## The line under a gate's lintel: what it promises and what it costs.
func _contract_label(chest: Dictionary, trial: String) -> String:
	var label := "%s  ·  %s" % [
		Mods.surface_label(str(chest.get("surface", ""))),
		str(chest.get("tier", Mods.RARITY_COMMON)).to_upper()]
	if int(chest.get("mult", 1)) > 1:
		label += "  ·  2X"
	return "%s  ·  %s" % [label, trial.to_upper()]


func _shuffle(items: Array) -> void:
	for index in range(items.size() - 1, 0, -1):
		var other := _route_rng.randi_range(0, index)
		var held = items[index]
		items[index] = items[other]
		items[other] = held


## Stand the mid-way Peddler + Arcane Lectern on every floor.
## Risk Shrines no longer spawn at level start: they appear next to exit portals after clear.
func _stand_camp_props() -> void:
	if not is_instance_valid(stage):
		return
	var posts: Array[Vector3] = stage.midway_camp_posts()
	var peddler_at: Vector3 = posts[0]
	var lectern_at: Vector3 = posts[1]
	var stock := {}
	for peer in player_peers():
		stock[peer] = _shop_wares(players[peer])
	var peddler_payload := {"stock": stock, "label": "Peddler", "yaw": 0.35}
	var peddler := _spawn_prop(Props.PEDDLER, peddler_at, peddler_payload)
	if peddler != null:
		var serial := int(peddler.get_meta("serial"))
		shop_wares[serial] = stock
		_broadcast_prop(peddler, Props.PEDDLER, peddler_payload)
	var lectern_payload := {"label": "Skill Tree", "yaw": -0.35}
	var lectern := _spawn_prop(Props.LECTERN, lectern_at, lectern_payload)
	if lectern != null:
		_broadcast_prop(lectern, Props.LECTERN, lectern_payload)


static func _risk_tier_for_mult(mult: int) -> String:
	for row: Dictionary in RISK_TIERS:
		if int(row.mult) == mult:
			return str(row.tier)
	return Mods.RARITY_COMMON


func _roll_risk_chest_tier(mult: int, next_level: int) -> String:
	var table: Array[Dictionary] = []
	match mult:
		2:
			if next_level <= LEVELS_PER_ISLAND:
				table = [
					{"tier": Mods.RARITY_COMMON, "w": 55},
					{"tier": Mods.RARITY_UNCOMMON, "w": 35},
					{"tier": Mods.RARITY_RARE, "w": 10},
				]
			else:
				table = [
					{"tier": Mods.RARITY_COMMON, "w": 35},
					{"tier": Mods.RARITY_UNCOMMON, "w": 38},
					{"tier": Mods.RARITY_RARE, "w": 22},
					{"tier": Mods.RARITY_LEGENDARY, "w": 5},
				]
		3:
			table = [
				{"tier": Mods.RARITY_UNCOMMON, "w": 45},
				{"tier": Mods.RARITY_RARE, "w": 40},
				{"tier": Mods.RARITY_LEGENDARY, "w": 15},
			]
		4:
			table = [
				{"tier": Mods.RARITY_RARE, "w": 60},
				{"tier": Mods.RARITY_LEGENDARY, "w": 40},
			]
		_:
			return Mods.RARITY_LEGENDARY
	var total := 0
	for row in table:
		total += int(row.w)
	var pick := _rng.randi_range(0, maxi(0, total - 1))
	var chosen_tier := str(table[0].tier)
	for row in table:
		pick -= int(row.w)
		if pick < 0:
			chosen_tier = str(row.tier)
			break
	# Portals tree `portal_chest_rarity` can promote a Risk Chest by +1 rarity tier.
	var upgrade_chance := clampf(_party_stat("portal_chest_rarity"), 0.0, 1.0)
	if upgrade_chance > 0.0 and _rng.randf() < upgrade_chance:
		match chosen_tier:
			Mods.RARITY_COMMON: chosen_tier = Mods.RARITY_UNCOMMON
			Mods.RARITY_UNCOMMON: chosen_tier = Mods.RARITY_RARE
			Mods.RARITY_RARE: chosen_tier = Mods.RARITY_LEGENDARY
	return chosen_tier


func effective_risk_shrine_chance() -> float:
	return clampf(RISK_SHRINE_CHANCE + maxf(0.0, _party_stat("portal_shrine_chance")), 0.0, 1.0)


func effective_blood_arena_chance() -> float:
	return clampf(BLOOD_ARENA_PORTAL_CHANCE + maxf(0.0, _party_stat("portal_arena_chance")), 0.0, 1.0)


func effective_extra_biome_chance() -> float:
	return 0.0


func _roll_risk_shrine_offer(at_level: int = -1) -> Dictionary:
	var cur_lvl := effective_level() if at_level < 0 else at_level
	var next_lvl := cur_lvl + 1
	var next_island := int(maxi(0, next_lvl - 1) / LEVELS_PER_ISLAND)
	var high_weight_mult := 1.0 + maxf(0.0, _party_stat("portal_high_risk_weight"))
	var total := 0
	var eligible: Array[Dictionary] = []
	var weights: Array[int] = []
	for row: Dictionary in RISK_TIERS:
		if next_lvl < int(row.get("min_next_level", 2)):
			continue
		var w := int(row.weight)
		if int(row.mult) == 4:
			w += next_island * 2
		elif int(row.mult) == 5:
			w += maxi(0, next_island - 1) * 3
		if int(row.mult) >= 3 and high_weight_mult > 1.0:
			w = maxi(w, roundi(float(w) * high_weight_mult))
		eligible.append(row)
		weights.append(w)
		total += w
	if eligible.is_empty():
		return {"mult": 2, "tier": _roll_risk_chest_tier(2, next_lvl)}
	var roll := _rng.randi_range(0, maxi(0, total - 1))
	var chosen: Dictionary = eligible[0]
	for idx in eligible.size():
		roll -= weights[idx]
		if roll < 0:
			chosen = eligible[idx]
			break
	var mult := int(chosen.mult)
	return {
		"mult": mult,
		"tier": _roll_risk_chest_tier(mult, next_lvl),
	}


## Spawn the post-clear Risk Shrine right beside the exit portal arch.
## Base chance is 10%, upgradeable up to 100% via the Portals skill tree,
## so players can invest in juicing floors with 2x/3x/4x/5x totems.
func _stand_portal_risk_shrine(centered: bool = false) -> Node3D:
	if _client or not is_instance_valid(stage) or shop_level or market_level \
			or level >= FINAL_LEVEL or _risk_shrine_serial != 0:
		return null
	if _rng.randf() >= effective_risk_shrine_chance():
		return null
	var offer := _roll_risk_shrine_offer()
	var at: Vector3 = stage.risk_shrine_point(1, GATE_FAN, GATE_REACH, centered)
	var shrine_payload := {
		"mult": int(offer.mult),
		"tier": str(offer.tier),
		"label": "%d× Risk Shrine" % int(offer.mult),
		"spent": false,
	}
	var shrine := _spawn_prop(Props.RISK_SHRINE, at, shrine_payload)
	if shrine != null:
		_risk_shrine_serial = int(shrine.get_meta("serial"))
		_broadcast_prop(shrine, Props.RISK_SHRINE, shrine_payload)
	return shrine


## Route board for the next floor:
## - Between biomes (Floors 6, 11, 16, 21): offer up to 2 portals to 2 different
##   unvisited biomes drawn randomly from the remaining pool (never repeating a
##   biome until the next loop!).
## - Within a biome (Floors 2-5 of an act): stay locked to `run_biome_id`, with
##   a guaranteed signature Biome Boss on every 5th floor, a ~20% Wandering
##   Mini-Boss on mid-act combat floors (Floor 3+), and an optional Blood Arena
##   side-portal (25% base + Portals tree) on mid-act combat floors.
func _gate_contracts(next_level: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if next_level < 1 or next_level > FINAL_LEVEL:
		return out
	# Biome transition after defeating an act boss (Floors 6, 11, 16, 21):
	# Offer 2 branching portals to 2 distinct unvisited biomes (or 1 for the 5th biome).
	if next_level > 1 and _opens_island(next_level):
		var remaining := unvisited_biomes()
		if remaining.is_empty():
			for b: String in RUN_BIOMES:
				if b != run_biome_id:
					remaining.append(b)
		var choice_rng := RandomNumberGenerator.new()
		choice_rng.seed = (int(run_seed) ^ (loop_count * 7919) ^ (next_level * 2654435761) ^ (_gate_salt * 104729) ^ 0xB103E5) & 0x7fffffff
		for i in range(remaining.size() - 1, 0, -1):
			var j := choice_rng.randi_range(0, i)
			var tmp := remaining[i]
			remaining[i] = remaining[j]
			remaining[j] = tmp
		var pick_count := mini(2, remaining.size())
		var act_num := int((next_level - 1) / LEVELS_PER_ISLAND) + 1
		for idx in pick_count:
			var dest: String = remaining[idx]
			out.append({
				"kind": "combat",
				"biome": dest,
				"faction": str(StageScript.biome(dest).faction),
				"trial": TRIAL_OPEN,
				"trial_params": {},
				"chest": {"surface": "", "tier": Mods.RARITY_COMMON, "mult": 1, "payout": Mods.PAYOUT_GEAR},
				"label": "ACT %d  ·  FLOOR %d" % [act_num, next_level],
				"next_level": next_level,
				"biome_choice": true,
			})
		return out
	var kind := _kind_for_level(next_level)
	var destination: String = run_biome_id if run_biome_id in RUN_BIOMES else RUN_BIOMES[0]
	var chest: Dictionary
	var label: String
	var tp: Dictionary = {}
	if kind == "boss":
		chest = {"surface": "", "tier": Mods.RARITY_LEGENDARY, "mult": 1, "payout": Mods.PAYOUT_GEAR}
		var boss_title := str(BIOME_BOSS_NAMES.get(destination, "BIOME BOSS"))
		label = "BOSS  ·  %s  ·  WARDEN'S HOARD" % boss_title
	else:
		chest = {"surface": "", "tier": Mods.RARITY_COMMON, "mult": 1, "payout": Mods.PAYOUT_GEAR}
		var mb := _roll_wandering_miniboss(next_level, destination, loop_count)
		if not mb.is_empty():
			tp["wandering_miniboss"] = mb
			label = "FLOOR %d  ·  WANDERING MINI-BOSS" % next_level
		else:
			label = "FLOOR %d" % next_level
	out.append({
		"kind": kind,
		"biome": destination,
		"faction": str(StageScript.biome(destination).faction),
		"trial": TRIAL_OPEN,
		"trial_params": tp,
		"chest": chest,
		"label": label,
		"next_level": next_level,
	})
	# Optional Blood Arena side-portal (right flank Gate2) on mid-act combat floors.
	# Never inside a detour biome, never replacing boss or biome-transition gates.
	if not is_detour_biome(biome_id) and next_level >= 2 and next_level <= FINAL_LEVEL \
			and (next_level % LEVELS_PER_ISLAND) not in [0, 1]:
		var arena_rng := RandomNumberGenerator.new()
		arena_rng.seed = (int(run_seed) ^ (next_level * 2654435761) ^ 0xB100D) & 0x7fffffff
		if arena_rng.randf() < effective_blood_arena_chance():
			out.append({
				"kind": "combat",
				"biome": "arena",
				"faction": str(StageScript.biome("arena").faction),
				"trial": TRIAL_OPEN,
				"trial_params": {"blood_arena": true, "label": "2× Gold Bonus"},
				"chest": {
					"surface": "",
					"tier": Mods.RARITY_LEGENDARY if stage_index >= 1 else Mods.RARITY_EPIC,
					"mult": 1,
					"payout": Mods.PAYOUT_GEAR,
				},
				"label": "OPTIONAL BONUS  ·  2× GOLD",
				"next_level": maxi(1, next_level - 1),
				"blood_arena": true,
				"optional": true,
			})
	return out


## Whether the level behind the gates is the first of a depth block.
func _opens_island(level_number: int) -> bool:
	return (int(level_number) - 1) % LEVELS_PER_ISLAND == 0


static func _rarity_order(rarity: String) -> int:
	if rarity == GearStats.RARITY_UNIQUE:
		return 5
	return maxi(0, Mods.STANDARD_TIERS.find(rarity))


static func _clamp_piece_rarity(piece: Dictionary, min_tier: String) -> void:
	if min_tier.is_empty():
		return
	var cur := str(piece.get("rarity", Mods.RARITY_COMMON))
	if _rarity_order(cur) < _rarity_order(min_tier):
		piece["rarity"] = min_tier


## Roll 3 focused, class-relevant PoE gear offers for a chest Gear Drop slide:
## 1) A weapon usable by the player's current class (with ilvl-gated bases + chest-only Unique odds).
## 2) An armor piece with PoE Normal/Magic/Rare mods + real junk dilution.
## 3) A shield (melee/dagger only), jewelry, second armor piece, or lucky Unique!
func _gear_offers(peer: int, tier: String, risk_bonus: bool = false, ilvl_bonus: int = 0) -> Dictionary:
	var run = players.get(peer)
	if not is_instance_valid(run):
		return {}
	var eff_lvl := effective_level()
	var drop_ilvl := maxi(1, eff_lvl + ilvl_bonus)
	var island := maxi(stage_index + 1 + loop_count * 2, GearStats.tier_for_level(drop_ilvl))
	var worn := _worn_armor(run)
	var luck := int(run.luck())
	var cur_weapon := str(run.weapon_id)
	var class_grp := GearStats.class_group(cur_weapon)
	var tier_idx := maxi(0, Mods.STANDARD_TIERS.find(tier))
	var portal_rar := maxf(0.0, float(run.engine.stat("portal_chest_rarity"))) if run.engine != null else 0.0
	var rank := 1 if (risk_bonus or boss_level or tier_idx >= 3 or loop_count >= 1) else 0
	if (risk_bonus and tier_idx >= 4) or loop_count >= 2 or (portal_rar > 0.0 and _rng.randf() < clampf(portal_rar, 0.0, 0.65)):
		rank += 1
	var slots := ArmorData.SLOTS.duplicate()
	_fisher_yates(slots)
	var jewels := ArmorLoot.GearStats.JEWELRY.keys()
	var jewel_slot: String = str(jewels[_rng.randi_range(0, jewels.size() - 1)])
	var descriptors := {}

	var wep := ArmorLoot.roll_class_weapon(_rng, drop_ilvl, island, cur_weapon, rank, true, luck, false)
	_piece_serial += 1
	wep["uid"] = "%d:%d" % [run_seed, _piece_serial]
	descriptors[wep.uid] = wep

	var arm := ArmorLoot.roll(_rng, drop_ilvl, island, worn, luck, rank, str(slots[0]), class_grp, false)
	_piece_serial += 1
	arm["uid"] = "%d:%d" % [run_seed, _piece_serial]
	descriptors[arm.uid] = arm

	var piece3: Dictionary
	var unique_armor_chance := ArmorLoot.chest_unique_chance(drop_ilvl, rank, luck)
	if drop_ilvl >= 16 and _rng.randf() < unique_armor_chance:
		piece3 = ArmorLoot.roll_unique_armor(_rng, drop_ilvl, cur_weapon, biome_id)
	if piece3.is_empty():
		var roll_p3 := _rng.randf()
		var can_shield := GearStats.slot_allowed_for_class(GearStats.SHIELD_SLOT, cur_weapon)
		var extra_slot: String = GearStats.SHIELD_SLOT if (can_shield and roll_p3 < 0.24) else (jewel_slot if roll_p3 < 0.72 else str(slots[1]))
		piece3 = ArmorLoot.roll(_rng, drop_ilvl, island, worn, luck, rank, extra_slot, class_grp, false)
	_piece_serial += 1
	piece3["uid"] = "%d:%d" % [run_seed, _piece_serial]
	descriptors[piece3.uid] = piece3
	return descriptors


## One shuffle on the run's own reward generator, so two boxes stood on the same
## seed deal the same hands.
func _fisher_yates(items: Array) -> void:
	for index in range(items.size() - 1, 0, -1):
		var other := _rng.randi_range(0, index)
		var held = items[index]
		items[index] = items[other]
		items[other] = held


func _chest_title(surface: String, tier: String, mult: int) -> String:
	var label := Mods.surface_label(surface)
	var rank := str(tier).to_upper()
	if not rank.is_empty() and rank != Mods.RARITY_COMMON.to_upper():
		label += "  ·  " + rank
	label += "  CHEST"
	if mult > 1:
		label = "2X  " + label
	return label


func _active_chest_spec() -> Dictionary:
	var chest: Variant = active_contract.get("chest", {})
	if chest is Dictionary and not (chest as Dictionary).is_empty():
		return chest
	return {"surface": "", "tier": Mods.RARITY_COMMON, "mult": 1, "payout": Mods.PAYOUT_GEAR}


# --- the level's boxes -----------------------------------------------------
#
# One box a soul. A co-op level does not stand one chest four bodies fight over:
# every player walks up to their own box, with their own name on it, and a 2X
# promise is a second box each. The rules that were about a shared prop - "the
# first main open raises the party", "the gates wait for the chest" - are still
# about the level, not the box.

## Stable iteration order for seeded reward deals.
func player_peers() -> Array[int]:
	var out: Array[int] = []
	out.assign(players.keys())
	out.sort()
	return out


## Use the session name first, then the player's saved character name.
func _peer_name(peer_id: int) -> String:
	if world != null and world.has_method("soul_name"):
		var named := str(world.call("soul_name", peer_id))
		if not named.is_empty():
			return named
	var run = players.get(peer_id)
	if is_instance_valid(run) and world != null and world.get("warband") != null:
		var character_name := str(world.warband.roster.name_of(run.player_id))
		if not character_name.is_empty():
			return character_name
	return "P%d" % peer_id


## The colour the owner plate is painted: the same one the body's ring and its
## name plate already wear, so a player learns "mine is the teal one" once.
func _peer_colour(peer_id: int) -> Color:
	var run = players.get(peer_id)
	var slot := -1
	if run != null and is_instance_valid(run) and run.body != null \
			and is_instance_valid(run.body):
		slot = int(run.body.get("slot"))
	if slot < 0:
		return WarbandBody.RING_COLOURS[0]
	return WarbandBody.RING_COLOURS[slot % WarbandBody.RING_COLOURS.size()]


## Reward chests stand every 5 floors (5, 10, 15, 20, 25, 30).
const REWARD_CHEST_EVERY := 5


static func is_reward_chest_level(at_level: int) -> bool:
	return at_level > 0 and at_level % REWARD_CHEST_EVERY == 0


## Roll 3 RNG Skill Chest options for `peer`:
## - CHEST_FIRST_SKILL (Floor 1): 3 usable active skills weighted toward starter weapon direction
## - CHEST_BOSS_UPGRADE (Boss extra box): 3 next-tier upgrade / ascension choices
## - CHEST_STANDARD: starter, known upgrade, and new fork/combo weighted by weapon & Attunement
func _skill_offers(peer: int, chest_mode: String = LecternTree.CHEST_STANDARD) -> Array[Dictionary]:
	var run = players.get(peer)
	if not is_instance_valid(run):
		return []
	var granted: Dictionary = run._granted_skills()
	var bonuses: Dictionary = run._gear_skill_bonuses()
	return LecternTree.roll_skill_chest_offers(_rng, run.lectern_ranks, granted, bonuses, str(run.weapon_id), run.practice_bias, chest_mode)


## ONE single personal slide-by-slide chest per player on every cleared floor:
## - Slide 1 (always): SKILL PATH — strictly 1 skill reward per floor (Floor 1 = usable active skill).
## - Slide 2 (when earned — Boss, Detour, Milestone every 5 floors, Mini-Boss, Risk Shrine, or Rift Plunder):
##   GEAR DROP (3 class-relevant PoE items with chest-only Unique lottery).
## - Slide 3 (optional bonus Gear Drop if multiple bonus sources stacked; capped at max 2 gear slides).
## All rewards live inside ONE chest walked through sequentially slide-by-slide!
func _stand_chests(_include_party_key: bool = false, extra_caches: int = 0, force_reward: bool = false, include_floor: bool = true, portal_bonus: int = 0) -> int:
	var slide_specs: Array[Dictionary] = []
	var is_detour := is_detour_biome(biome_id)
	var milestone := include_floor and (force_reward or boss_level or is_detour or is_reward_chest_level(level))
	if include_floor:
		var is_first_floor := level == 1 and loop_count == 0 and not boss_level and not is_detour
		# Strictly 1 skill reward per floor — never stack extra Boss/Superboss Skill Chests!
		slide_specs.append({
			"payout": Mods.PAYOUT_SKILLS,
			"tier": Mods.RARITY_EPIC if is_first_floor else Mods.RARITY_RARE,
			"label": "FIRST SKILL" if is_first_floor else "SKILL PATH",
			"offer_kind": "skill",
			"chest_mode": LecternTree.CHEST_FIRST_SKILL if is_first_floor else LecternTree.CHEST_STANDARD,
		})
	var gear_slides: Array[Dictionary] = []
	if include_floor and boss_level:
		_floors_without_gear_chest = 0
		gear_slides.append({
			"payout": Mods.PAYOUT_GEAR,
			"tier": Mods.RARITY_LEGENDARY if loop_count > 0 else Mods.RARITY_RARE,
			"label": "LOOP %d SUPERBOSS HOARD" % loop_count if loop_count > 0 else "WARDEN'S HOARD",
			"arena_hoard": loop_count > 0,
			"ilvl_bonus": 2,
			"contract": active_contract,
		})
	elif include_floor and is_detour:
		_floors_without_gear_chest = 0
		gear_slides.append({
			"payout": Mods.PAYOUT_GEAR,
			"tier": Mods.RARITY_RARE,
			"arena_hoard": true,
			"label": "BLOOD ARENA HOARD",
			"ilvl_bonus": 1,
			"contract": active_contract,
		})
	elif milestone:
		_floors_without_gear_chest = 0
		var floor_tier := Mods.RARITY_RARE if loop_count >= 1 else (Mods.RARITY_UNCOMMON if stage_index >= 1 else Mods.RARITY_COMMON)
		gear_slides.append({
			"payout": Mods.PAYOUT_GEAR,
			"tier": floor_tier,
			"label": "GEAR DROP",
			"ilvl_bonus": 0,
			"contract": active_contract,
		})
	if include_floor and _miniboss_slain and not boss_level and not is_detour:
		gear_slides.append({
			"payout": Mods.PAYOUT_GEAR,
			"tier": Mods.RARITY_RARE,
			"label": "MINI-BOSS HOARD",
			"ilvl_bonus": 1,
			"contract": active_contract,
		})
	if _risk_shrine_active and not _risk_chest_stood:
		_risk_chest_stood = true
		var r_tier := _risk_reward_tier if not _risk_reward_tier.is_empty() else Mods.RARITY_RARE
		gear_slides.append({
			"payout": Mods.PAYOUT_GEAR,
			"tier": r_tier,
			"risk": true,
			"risk_mult": maxi(2, _risk_mult),
			"ilvl_bonus": 1,
			"label": "%s RISK HOARD" % r_tier.to_upper(),
		})
	if include_floor and not is_detour and portal_bonus > 0:
		gear_slides.append({
			"payout": Mods.PAYOUT_GEAR,
			"tier": Mods.RARITY_UNCOMMON if stage_index >= 1 else Mods.RARITY_COMMON,
			"label": "RIFT PLUNDER DROP",
			"ilvl_bonus": 0,
		})
	if milestone and not is_detour and extra_caches > 0:
		gear_slides.append({
			"payout": Mods.PAYOUT_GEAR,
			"tier": Mods.RARITY_COMMON,
			"label": "BONUS GEAR DROP",
			"ilvl_bonus": 0,
		})
	# Cap at max 2 gear slides inside the unified chest to prevent loot inflation!
	var max_gear := mini(2, gear_slides.size())
	for gi in max_gear:
		slide_specs.append(gear_slides[gi])
	if slide_specs.is_empty():
		return 0
	var peers := player_peers()
	var total := peers.size()
	var ring := 0.0 if total <= 1 else minf(5.5, 2.8 + 0.8 * total)
	var is_elite_chest := boss_level or is_detour or _risk_shrine_active or _miniboss_slain
	for idx in total:
		var peer: int = peers[idx]
		var unified_box := {
			"unified": true,
			"slide_specs": slide_specs,
			"style": "elite" if is_elite_chest else "chest",
			"tier": Mods.RARITY_LEGENDARY if boss_level else (Mods.RARITY_RARE if gear_slides.size() > 0 else Mods.RARITY_COMMON),
			"label": "FLOOR REWARDS" if slide_specs.size() > 1 else str(slide_specs[0].get("label", "SKILL PATH")),
			"contract": active_contract,
		}
		_stand_reward_chest(unified_box, peer, stage.reward_point(idx, total, ring))
	return total


## Build one concrete rolled slide dictionary for `owner`.
func _build_slide(spec: Dictionary, owner: int) -> Dictionary:
	var tier := str(spec.get("tier", Mods.RARITY_COMMON))
	var raw_payout := str(spec.get("payout", Mods.PAYOUT_GEAR))
	var payout := Mods.PAYOUT_SKILLS if raw_payout == Mods.PAYOUT_SKILLS else (Mods.PAYOUT_HOARD if raw_payout == Mods.PAYOUT_HOARD else Mods.PAYOUT_GEAR)
	var is_risk := bool(spec.get("risk", false))
	var is_arena_hoard := bool(spec.get("arena_hoard", false))
	var ilvl_bonus := int(spec.get("ilvl_bonus", 0))
	var slide := {
		"payout": payout,
		"tier": tier,
		"risk": is_risk,
		"arena_hoard": is_arena_hoard,
		"ilvl_bonus": ilvl_bonus,
		"label": str(spec.get("label", "SKILL PATH" if payout == Mods.PAYOUT_SKILLS else ("SUPPLY & GOLD CHEST" if payout == Mods.PAYOUT_HOARD else "GEAR DROP"))),
	}
	if payout == Mods.PAYOUT_SKILLS:
		var chest_mode := str(spec.get("chest_mode", LecternTree.CHEST_STANDARD))
		var s_offers := _skill_offers(owner, chest_mode)
		var s_ids: Array[String] = []
		for row: Dictionary in s_offers:
			s_ids.append(str(row.id))
		slide["offer_kind"] = "skill"
		slide["chest_mode"] = chest_mode
		slide["skill_offers"] = s_offers
		slide["offers"] = {owner: s_ids}
	elif payout == Mods.PAYOUT_GEAR:
		var gear := _gear_offers(owner, tier, is_risk or is_arena_hoard, ilvl_bonus)
		slide["offer_kind"] = "gear"
		slide["gear"] = gear
		slide["offers"] = {owner: gear.keys()}
	return slide


## Mirror `payload.slides[payload.slide_index]` onto top-level chest fields so
## validation, drafting, and HUD/co-op code always read the active slide seamlessly.
static func _apply_slide_to_payload(payload: Dictionary, slide: Dictionary) -> void:
	payload["payout"] = str(slide.get("payout", Mods.PAYOUT_GEAR))
	payload["tier"] = str(slide.get("tier", Mods.RARITY_COMMON))
	payload["risk"] = bool(slide.get("risk", false))
	payload["arena_hoard"] = bool(slide.get("arena_hoard", false))
	payload["label"] = str(slide.get("label", "FLOOR REWARDS"))
	payload["surface"] = Mods.CHEST_ABILITY if payload["payout"] == Mods.PAYOUT_SKILLS else ""
	payload["offer_kind"] = str(slide.get("offer_kind", ""))
	payload.erase("skill_offers")
	payload.erase("chest_mode")
	payload.erase("gear")
	payload.erase("offers")
	if slide.has("skill_offers"):
		payload["skill_offers"] = slide["skill_offers"]
	if slide.has("chest_mode"):
		payload["chest_mode"] = slide["chest_mode"]
	if slide.has("gear"):
		payload["gear"] = slide["gear"]
	if slide.has("offers"):
		payload["offers"] = slide["offers"]


func _stand_reward_chest(box: Dictionary, owner: int, at: Vector3) -> Node3D:
	var is_unified := bool(box.get("unified", false)) and box.get("slide_specs") is Array and not (box.get("slide_specs") as Array).is_empty()
	var payload := {
		"surface": "", "tier": str(box.get("tier", Mods.RARITY_COMMON)),
		"payout": Mods.PAYOUT_GEAR, "mult": 1,
		"style": box.get("style", "chest"), "level": level, "owner": owner,
		"risk": bool(box.get("risk", false)), "arena_hoard": bool(box.get("arena_hoard", false)),
	}
	if owner > 0:
		payload["owner_name"] = _peer_name(owner)
		payload["owner_colour"] = _peer_colour(owner)
	if box.has("contract"):
		payload["contract"] = box.contract
	if is_unified:
		var slides: Array[Dictionary] = []
		for raw_s in (box.get("slide_specs") as Array):
			if raw_s is Dictionary:
				slides.append(_build_slide(raw_s as Dictionary, owner))
		payload["unified"] = true
		payload["slides"] = slides
		payload["slide_index"] = 0
		payload["slide_total"] = slides.size()
		_apply_slide_to_payload(payload, slides[0])
		payload["chest_label"] = str(box.get("label", "FLOOR REWARDS"))
	else:
		var single := _build_slide(box, owner)
		_apply_slide_to_payload(payload, single)
	var chest := _spawn_prop("chest", at, payload)
	var serial := int(chest.get_meta("serial"))
	_broadcast_prop(chest, "chest", payload)
	if payload.has("offers") and not (payload.offers as Dictionary).is_empty():
		draft_offers[serial] = payload.offers
	_owed_chests[serial] = owner
	return chest


## Periodic challenges run only on an active host field. No timers or delayed
## damage callbacks survive a last kill, gate change or return to town.
func _tick_trial(delta: float) -> void:
	var id: String = _trial.get("id", "")
	if id != "rain" and id != "regen": return
	_trial_clock += delta
	var interval := 3.5 if id == "rain" else 1.0
	if _trial_clock < interval: return
	_trial_clock = 0.0
	if id == "regen":
		for mob in _mobs:
			if is_instance_valid(mob) and mob.alive:
				mob.health = minf(mob.max_health, mob.health + 0.03 * mob.max_health)
	elif not _mobs.is_empty() or not _queue.is_empty() or _brood_pending() > 0:
		for body in _standing_bodies():
			_warn_blast(body.global_position, true)


func _warn_blast(at: Vector3, rain: bool) -> void:
	var event := TrialBlasts.warning(stage, at, rain)
	if event.is_empty(): return
	_blasts.show(stage, event)
	_broadcast(_blast_event(event))


func _blast_event(event: Dictionary) -> Dictionary:
	var tick := int(world.controller.sim_tick()) if is_instance_valid(world) and world.get("controller") != null and world.controller.has_method("sim_tick") else 0
	event.merge({"t": "trial_blast", "seed": run_seed, "field": _floor_serial, "tick": tick})
	return event


## A cleared stage pays its promised rewards before any route can be revealed.
func _clear_level() -> void:
	# Belt and braces: every reward below is stood on the island, and a run that
	# has ended has no island left to stand them on.
	if _client or not run_active or not is_instance_valid(stage) or (boss_level and (not _boss_fell or level_cleared)):
		return
	# Settling a player-triggered Opt-In Boss Ambush (from disturbing a Gilded Treasure Mound):
	# pays an extra Boss Ascension Chest (+1 SP) + Gilded Ambush Hoard per player and reopens gates!
	if _optin_boss_state == 1:
		_optin_boss_state = 2
		_boss_fell = false
		level_cleared = true
		wave_active = false
		queue_clear()
		_stand_optin_boss_rewards()
		_reveal_gates_if_ready()
		_status("OPT-IN BOSS DEFEATED  ·  CLAIM YOUR GILDED AMBUSH HOARD!", 6.0)
		_broadcast_state()
		return
	var first_clear := not _floor_clear_paid
	_floor_clear_paid = true
	level_cleared = true
	wave_active = false
	queue_clear()
	if first_clear:
		var is_detour := is_detour_biome(biome_id)
		for peer in players:
			var run = players[peer]
			if run == null or not is_instance_valid(run):
				continue
			run.stage_clear()
			_publish_inventory(run)
		var clear_gold := 6 + 2 * level + 4 * stage_index
		var portal_clear_bonus := maxf(0.0, _party_stat("portal_clear_gold_mult")) \
			+ (maxf(0.0, _party_stat("portal_risk_gold_mult")) if _risk_shrine_active else 0.0)
		if is_detour:
			var arena_clear_mult := BLOOD_ARENA_CLEAR_GOLD_MULT * (1.0 + portal_clear_bonus + maxf(0.0, _party_stat("portal_arena_gold_mult")))
			clear_gold = roundi(float(clear_gold) * arena_clear_mult)
		elif portal_clear_bonus > 0.0:
			clear_gold = roundi(float(clear_gold) * (1.0 + portal_clear_bonus))
		if loop_count > 0:
			clear_gold = roundi(float(clear_gold) * loop_gold_mult())
		var paid_clear := _earn_gold(clear_gold)
		var extra_caches := 0
		if boss_level or is_detour or is_reward_chest_level(level):
			var extra_chance := float(_party_stat("chest_chance"))
			if extra_chance > 0.0 and _rng.randf() < extra_chance:
				extra_caches += 1
			# Pay whole caches first; a combined chance over 100% still improves.
			var packages := _party_stat("extra_chest_islands")
			extra_caches += floori(packages)
			var remainder := packages - floorf(packages)
			if remainder > 0.0 and _rng.randf() < remainder:
				extra_caches += 1
		var portal_chest_stat := maxf(0.0, _party_stat("portal_extra_chest_chance"))
		var portal_bonus := floori(portal_chest_stat)
		var portal_rem := portal_chest_stat - floorf(portal_chest_stat)
		if portal_rem > 0.0 and _rng.randf() < portal_rem:
			portal_bonus += 1
		_stand_chests(false, extra_caches, false, true, portal_bonus)
		# Opt-In Boss Trigger (Gilded Treasure Mound): spawns optionally on cleared mid-act
		# combat floors (Floor 3+) without blocking portals — poke the bear for a bonus Boss Ascension Chest!
		var spawned_mound := false
		if not boss_level and not is_detour and not shop_level and effective_level() >= 3 \
				and level < FINAL_LEVEL and _optin_boss_state == 0:
			var mound_rng := RandomNumberGenerator.new()
			mound_rng.seed = (int(run_seed) ^ (effective_level() * 0x517cc1b7) ^ (biome_id.hash() * 17) ^ 0x7BEA50) & 0x7fffffff
			var mound_chance := OPTIN_MOUND_CHANCE_CAUSEWAY if biome_id == "drowned_causeway" else OPTIN_MOUND_CHANCE
			if mound_rng.randf() < mound_chance:
				_stand_optin_treasure_mound()
				spawned_mound = true
		if not _reveal_gates_if_ready():
			var sp_note := "+2 Skill Points (Skill Chest + Boss Ascension Chest)" if boss_level else (
				"+1 Skill Point (Ascension Skill Chest)" if is_detour else "+1 Skill Point")
			var mound_note := "  ·  Optional Gilded Treasure Mound shimmers nearby (Boss Ambush)!" if spawned_mound else ""
			if boss_level and _risk_shrine_active:
				_status("%d× Boss floor conquered  ·  %s  ·  claim your Warden's Hoard & %s Risk Shrine Chest!" % [
					_risk_mult, sp_note, _risk_reward_tier.to_upper()], 6.0)
			elif boss_level:
				_status("Boss defeated  ·  %s  ·  plus Warden's Hoard." % sp_note, 6.0)
			elif _risk_shrine_active:
				_status("%d× RISK FLOOR CONQUERED  ·  %s  ·  claim your Skill Chest & %s Risk Shrine Chest!%s" % [
					_risk_mult, sp_note, _risk_reward_tier.to_upper(), mound_note], 5.5)
			elif biome_id == "arena":
				_status("BLOOD ARENA CONQUERED  ·  %s  ·  +%d BONUS GOLD  ·  claim your Champion's Hoard!" % [sp_note, paid_clear], 6.0)
			elif _miniboss_slain:
				_status("Floor %d cleared  ·  %s  ·  claim your Skill Chest & Mini-Boss Hoard!%s" % [level, sp_note, mound_note], 5.5)
			elif level == 1 and loop_count == 0:
				_status("Floor 1 cleared  ·  %s  ·  open your First Skill Chest to unlock an active skill!" % sp_note, 5.0)
			else:
				_status("Floor %d cleared  ·  %s  ·  open your Skill Chest (3 RNG picks) to unlock the gate.%s" % [level, sp_note, mound_note], 4.5)
	else:
		_stand_chests(false, 0, false, false)
		if not _reveal_gates_if_ready():
			var reward_label := (_risk_reward_tier.to_upper() + " ") if not _risk_reward_tier.is_empty() else ""
			_status("Risk Shrine ambush defeated  ·  claim your %sRisk Shrine Chest!" % reward_label, 4.5)
	_broadcast_state()


func _chests_unlocked_gates() -> bool:
	return _owed_chests.is_empty() or _chest_touched


## The first call that observes a settled floor creates the routes. Later
## picks, late join syncs and duplicate opens cannot create another board.
func _reveal_gates_if_ready() -> bool:
	if _client or not run_active or not is_instance_valid(stage) or not (shop_level or level_cleared) \
			or not _chests_unlocked_gates() or _opened.has("chest"):
		return false
	_opened["chest"] = true
	if level == FINAL_LEVEL:
		_spawn_final_gates()
		_broadcast({"t": "unseal", "field": _floor_serial, "seed": run_seed})
		_status("ALL 5 REALMS CONQUERED!  Step through CLAIM VICTORY or BEGIN LOOP %d!" % (loop_count + 1), 6.5)
		return true
	var gates := _spawn_gates(level + 1)
	_broadcast({"t": "unseal", "field": _floor_serial, "seed": run_seed})
	var has_arena := false
	var choice_names: Array[String] = []
	for c: Dictionary in _board_contracts:
		if bool(c.get("blood_arena", false)):
			has_arena = true
		elif bool(c.get("biome_choice", false)):
			choice_names.append(floor_name(str(c.get("biome", ""))))
	var has_shrine := _risk_shrine_serial != 0
	if choice_names.size() >= 2:
		_status("Act complete! Choose your next realm: %s or %s!" % [choice_names[0], choice_names[1]], 5.5)
	elif choice_names.size() == 1:
		_status("Act complete! The portal to the final realm — %s — has opened!" % choice_names[0], 5.0)
	elif has_arena and has_shrine:
		_status("Exit gate, Risk Shrine & optional BLOOD ARENA portal (2× Gold Bonus) have opened!", 5.0)
	elif has_arena:
		_status("Exit gate & optional BLOOD ARENA portal (2× Gold Bonus) have opened!", 5.0)
	elif has_shrine:
		_status("The next gate & portal Risk Shrine have opened  ·  challenge it or move on." if gates == 1
			else "Choose your reward route, or challenge the portal Risk Shrine.", 3.5)
	else:
		_status("The exit gate has opened  ·  step through when ready.", 3.0)
	return true


## A disconnected guest can't collect its remaining boxes. Retire those
## personal rewards without forging an item, crediting gold, or blocking the
## connected party. A guest joining later is dealt in on the following floor.
func _on_reward_owner_left(peer_id: int) -> void:
	if _client or not run_active:
		return
	for prop in _props.duplicate():
		if prop is Fortune and prop.seat == peer_id:
			prop.discard()
	var removed := false
	for serial: int in _owed_chests.keys():
		if _owed_chests[serial] != peer_id:
			continue
		_owed_chests.erase(serial)
		var prop := prop_for_serial(serial)
		_props_by_serial.erase(serial)
		_props.erase(prop)
		_chest_paid.erase(serial)
		_users.erase(serial)
		draft_offers.erase(serial)
		if prop != null:
			_broadcast({"t": "prop_gone", "serial": serial})
			prop.hide()
			prop.queue_free()
		removed = true
	if removed:
		_reveal_gates_if_ready()
		_broadcast_state()


## Spawn the trusted route board for a freshly settled match and remember its
## exact contracts: the market re-stands these same portals without rolling.
func _spawn_gates(next_level: int) -> int:
	_board_contracts = _gate_contracts(next_level)
	return _stand_gates(_board_contracts)


## After conquering Floor 25 (all 5 biomes), offer two dramatic portals:
##   - Left (slot 0):  CLAIM VICTORY — settle the expedition and return to Hearthstead.
##   - Right (slot 2): LOOP N — begin a fresh 5-biome loop starting in a random realm
##     with huge swarms, heavy multipliers on everything, and tagged champion hordes.
func _spawn_final_gates() -> int:
	var next_loop := loop_count + 1
	var loop_biome := _first_biome(next_loop, run_biome_id)
	var victory_contract := {
		"kind": "victory",
		"biome": "wilderness",
		"faction": "watchers",
		"trial": TRIAL_OPEN,
		"trial_params": {},
		"chest": {"surface": "", "tier": Mods.RARITY_LEGENDARY, "mult": 1, "payout": Mods.PAYOUT_GEAR},
		"label": "RETURN TO HEARTHSTEAD" if loop_count == 0 else "LOOP %d CONQUERED  ·  RETURN HOME" % loop_count,
		"victory": true,
	}
	var loop_contract := {
		"kind": "combat",
		"biome": loop_biome,
		"faction": str(StageScript.biome(loop_biome).faction),
		"trial": TRIAL_OPEN,
		"trial_params": {},
		"chest": {"surface": "", "tier": Mods.RARITY_RARE if next_loop == 1 else Mods.RARITY_EPIC, "mult": 1, "payout": Mods.PAYOUT_GEAR},
		"label": "LOOP %d  ·  %.1f× SWARMS  ·  CHAMPION HORDE" % [next_loop, loop_swarm_mult(next_loop)],
		"next_level": 1,
		"loop_advance": true,
		"target_loop": next_loop,
	}
	_board_contracts = [victory_contract, loop_contract]
	var victory_payload := {
		"kind": "victory",
		"biome": "wilderness",
		"faction": "watchers",
		"title": "CLAIM VICTORY",
		"label": str(victory_contract.label),
		"name": "CLAIM VICTORY  ·  RETURN TO HEARTHSTEAD",
		"contract": victory_contract,
		"victory": true,
		"yaw": stage.gate_yaw(0),
	}
	var loop_payload := {
		"next_level": 1,
		"kind": "combat",
		"biome": loop_biome,
		"faction": str(StageScript.biome(loop_biome).faction),
		"title": "BEGIN LOOP %d" % next_loop,
		"label": "%s  ·  %.1f× SWARMS  ·  TAGGED CHAMPIONS" % [floor_name(loop_biome), loop_swarm_mult(next_loop)],
		"name": "LOOP %d  ·  %s" % [next_loop, floor_name(loop_biome)],
		"contract": loop_contract,
		"loop_advance": true,
		"target_loop": next_loop,
		"yaw": stage.gate_yaw(2),
	}
	var v_portal := _spawn_prop("portal", stage.gate_point(0, GATE_FAN, GATE_REACH), victory_payload)
	_broadcast_prop(v_portal, "portal", victory_payload)
	var l_portal := _spawn_prop("portal", stage.gate_point(2, GATE_FAN, GATE_REACH), loop_payload)
	_broadcast_prop(l_portal, "portal", loop_payload)
	return 2


## Stand the exit portals:
## - Branching biome transition (2 unvisited biome choices): Left (slot 0) & Right (slot 2),
##   with any post-clear Risk Shrine framed cleanly at center (slot 1).
## - Normal floor: Forward gate at center (slot 1), optional Blood Arena at right (slot 2),
##   and any post-clear Risk Shrine on the left flank.
func _stand_gates(contracts: Array[Dictionary]) -> int:
	var forward_count := 0
	for c: Dictionary in contracts:
		if not is_optional_contract(c):
			forward_count += 1
	var branching := forward_count >= 2
	var branch_slot := 0
	for idx in contracts.size():
		var contract: Dictionary = contracts[idx]
		var is_blood_arena := bool(contract.get("blood_arena", false))
		var is_biome_detour := bool(contract.get("biome_detour", false))
		var is_biome_choice := bool(contract.get("biome_choice", false))
		var gate_slot := 1
		if is_blood_arena:
			gate_slot = 2
		elif is_biome_detour:
			gate_slot = 0
		elif branching:
			gate_slot = 0 if branch_slot == 0 else 2
			branch_slot += 1
		var gate_biome := str(contract.get("biome", "wilderness"))
		var label := str(contract.get("label", ""))
		var destination := floor_name(gate_biome)
		var payload := {
			"next_level": int(contract.get("next_level", level + 1)),
			"kind": str(contract.get("kind", "combat")),
			"biome": gate_biome,
			"faction": str(contract.get("faction", "watchers")),
			"title": destination,
			"label": label,
			"name": "%s  ·  %s" % [label, destination],
			"contract": contract,
			"blood_arena": is_blood_arena,
			"biome_detour": is_biome_detour,
			"biome_choice": is_biome_choice,
			"optional": bool(contract.get("optional", false)),
			"yaw": stage.gate_yaw(gate_slot),
		}
		var portal = _spawn_prop("portal", stage.gate_point(gate_slot, GATE_FAN, GATE_REACH), payload)
		_broadcast_prop(portal, "portal", payload)
	if not contracts.is_empty():
		_stand_portal_risk_shrine(branching)
	return contracts.size()


func _kind_for_level(level_number: int) -> String:
	return "boss" if level_number % BOSS_EVERY == 0 else "combat"


## The kind of floor currently standing, including the uncounted market.
func _current_kind() -> String:
	return "market" if market_level else _kind_for_level(level)


## The luck the party's surfaces roll with: the highest any body carries.
func _party_luck() -> int:
	var best := 0
	for peer in players:
		var run = players[peer]
		if run != null and is_instance_valid(run):
			best = maxi(best, int(run.luck()))
	return best


## One hand per body, for the promise: a chest deals every body its own cards, so
## a surface is only promised where each of them can lay out a whole hand from
## the rows it has left.
func _party_hands() -> Array:
	var out: Array = []
	for peer in players:
		var run = players[peer]
		if run == null or not is_instance_valid(run):
			continue
		out.append({"tags": run.carrier_tags(), "taken": run.maxed_mods()})
	return out




func _party_stat(key: String) -> float:
	var best := 0.0
	for peer in players:
		var run = players[peer]
		if run != null and is_instance_valid(run):
			best = maxf(best, float(run.engine.stat(key)))
	return best


## Chests hold either RNG Skill choices (every floor) or gold, supplies, and PoE gear.
func _valid_chest_payload(payload: Dictionary) -> bool:
	var payout := str(payload.get("payout", Mods.PAYOUT_HOARD))
	if payout == Mods.PAYOUT_HOARD:
		return true
	if payout == Mods.PAYOUT_GEAR:
		return str(payload.get("offer_kind", "")) == "gear" and payload.get("gear") is Dictionary
	if payout == Mods.PAYOUT_SKILLS:
		return str(payload.get("offer_kind", "")) == "skill" and payload.get("skill_offers") is Array
	return false


func offers_of(payload: Dictionary, peer_id: int) -> Array:
	var run = players.get(peer_id)
	var owner := int(payload.get("owner", 0))
	if not is_instance_valid(run) or (owner > 0 and owner != peer_id) or not _valid_chest_payload(payload):
		return []
	var payout := str(payload.get("payout", ""))
	if payout != Mods.PAYOUT_GEAR and payout != Mods.PAYOUT_SKILLS:
		return []
	var table: Variant = payload.get("offers", {})
	if not table is Dictionary:
		return []
	var row: Variant = table.get(peer_id, [])
	return _legal_rewards(row, run, payload) if row is Array else []


func _legal_rewards(row: Array, _run, payload: Dictionary) -> Array:
	var legal: Array = []
	var okind := str(payload.get("offer_kind", ""))
	if okind == "gear":
		var pieces: Dictionary = payload.get("gear", {})
		for id in row:
			if id is String and pieces.has(id) and not legal.has(id):
				legal.append(id)
	elif okind == "skill":
		for id in row:
			if id is String and LecternTree.has_node(id) and not legal.has(id):
				legal.append(id)
	return legal


func _offers_for(serial: int, peer_id: int) -> Array:
	var prop: Node3D = _props_by_serial.get(serial)
	if prop != null and is_instance_valid(prop):
		return offers_of(Props.payload_of(prop), peer_id)
	return []


func _shop_wares(run) -> Array[Dictionary]:
	var rolls: Vector2i = _shop_rolls.get(run.player_id, Vector2i.ZERO)
	var eff_lvl := effective_level()
	var eff_island := maxi(stage_index + 1 + loop_count * 2, GearStats.tier_for_level(eff_lvl))
	var out: Array[Dictionary] = []
	out.append_array(ShopStock.weapons(run, eff_lvl, eff_island, _floor_serial, rolls.y))
	out.append_array(ShopStock.gear(run, eff_lvl, _floor_serial, rolls.y, eff_island, biome_id))
	out.append_array(ShopStock.supplies(run, eff_lvl))
	return out




# --- interaction -----------------------------------------------------------

## A breach's ordinary elites join the current objective. Clearing a boss
## floor dismisses survivors; only the faction boss pays keys.
func summon_breach(at: Vector3) -> int:
	if _client or not run_active or not wave_active or _boss_fell or level_cleared or shop_level \
			or not is_instance_valid(stage) or not is_instance_valid(field_relics):
		return 0
	var posts: Array[Vector3] = field_relics.breach_points(at, 3)
	if posts.size() < 2:
		return 0
	var before := _mobs.size()
	for post in posts:
		var spec := _pick_spec(true)
		if spec.is_empty():
			continue
		spec["breach"] = true
		_spawn_spec(spec, post)
	var stood := _mobs.size() - before
	if stood > 0:
		_status("Breach broken  ·  %d elites emerged." % stood, 2.8)
		_broadcast_state()
	return stood


func prop_for_serial(serial: int) -> Node3D:
	var prop: Node3D = _props_by_serial.get(serial)
	return prop if is_instance_valid(prop) and not prop.is_queued_for_deletion() else null


## A personal box is still worth opening if it rolled no cards: its owner
## collects the purse and releases the exit. A shared dropped card, on the
## other hand, was only dealt to the peers named in its offer table.
func chest_available(prop: Node3D, peer: int) -> bool:
	if not is_instance_valid(prop) or prop.is_queued_for_deletion() or not prop.is_visible_in_tree() \
			or Props.prop_kind(prop) != "chest" or prop.get_parent() != stage:
		return false
	var serial := int(prop.get_meta("serial", 0))
	if _props_by_serial.get(serial) != prop or _opened.has(serial) or (_users.get(serial, {}) as Dictionary).has(peer):
		return false
	var payload := Props.payload_of(prop)
	var owner := int(payload.get("owner", 0))
	if owner != 0:
		return owner == peer
	return not payload.has("offers") or not offers_of(payload, peer).is_empty()


func nearest_prop(at: Vector3, reach: float = INTERACT_REACH, actor = null) -> Node3D:
	return _resolve_prop(at, reach, actor, null, false)


func active_prop(actor) -> Node3D:
	return _local_prop(actor, false)


## True when the local crosshair directly sights an in-reach prop specimen
## (such as a Fortune card seal) rather than falling back to proximity.
func has_aimed_prop(actor) -> bool:
	if not run_active or _props.is_empty() or not is_instance_valid(actor) or not actor.alive or actor.downed \
			or not is_instance_valid(world) or not is_instance_valid(world.controller) \
			or world.controller.active_body() != actor:
		return false
	return bool(_resolve_prop_state(actor.global_position, INTERACT_REACH, actor, get_viewport().get_camera_3d(), false).aimed)


func clear_item_focus() -> void:
	if is_instance_valid(_focused_detail):
		_focused_detail.hide()
	_focused_detail = null


## Both the hint and the R press resolve the same object on THIS viewport. A
## ray on an in-reach specimen outranks proximity; with no hit, R retains its
## nearest-service/box behaviour but does not light a plaque behind the player.
func _local_prop(actor, present: bool) -> Node3D:
	if not run_active or _props.is_empty() or not is_instance_valid(actor) or not actor.alive or actor.downed \
			or not is_instance_valid(world) or not is_instance_valid(world.controller) \
			or world.controller.active_body() != actor:
		clear_item_focus()
		return null
	return _resolve_prop(actor.global_position, INTERACT_REACH, actor, get_viewport().get_camera_3d(), present)


func _resolve_prop(at: Vector3, reach: float, actor, camera: Camera3D, present: bool) -> Node3D:
	return _resolve_prop_state(at, reach, actor, camera, present).prop


func _resolve_prop_state(at: Vector3, reach: float, actor, camera: Camera3D, present: bool) -> Dictionary:
	var closest: Node3D
	var closest_sq := reach * reach
	var closest_reserved := false
	var aimed: Node3D
	var detail: Props.ItemDetail
	var origin := Vector3.ZERO
	var ray := Vector3.ZERO
	var depth := INF
	var peer := local_peer() if camera != null else 0
	for prop: Node3D in _props:
		if not is_instance_valid(prop) or prop.is_queued_for_deletion() or not prop.is_visible_in_tree():
			continue
		if Props.prop_kind(prop) == Props.RISK_SHRINE and bool(Props.payload_of(prop).get("spent", false)):
			continue
		var distance := prop.global_position.distance_squared_to(at)
		if distance > reach * reach or (actor != null and prop is Fortune and not prop.owns(actor, local_peer())):
			continue
		# Looking directly at a neighbour's lid still explains whose it is.
		# As a proximity fallback it must not steal R from a usable box, and
		# a spent shared card no longer participates in the local resolver.
		var reserved := false
		if peer > 0 and Props.prop_kind(prop) == "chest":
			var owner := int(Props.payload_of(prop).get("owner", 0))
			reserved = owner != 0 and owner != peer
			if not reserved and not chest_available(prop, peer):
				continue
		if closest == null or (closest_reserved and not reserved) or (closest_reserved == reserved and distance <= closest_sq):
			closest_reserved = reserved
			closest_sq = distance
			closest = prop
		if camera == null or not prop.has_meta(&"item_details"):
			continue
		if ray == Vector3.ZERO:
			var centre := camera.get_viewport().get_visible_rect().get_center()
			origin = camera.project_ray_origin(centre)
			ray = camera.project_ray_normal(centre)
		for candidate: Props.ItemDetail in prop.get_meta(&"item_details"):
			if not candidate.get_parent_node_3d().is_visible_in_tree():
				continue # sold sample
			var hit: Variant = candidate.bounds.intersects_ray(candidate.to_local(origin), candidate.global_basis.inverse() * ray)
			if hit is Vector3:
				var t := ray.dot(candidate.to_global(hit) - origin)
				if t > camera.near and t < depth:
					depth = t
					aimed = prop
					detail = candidate
	if aimed != null:
		_focus_cover.from = origin
		_focus_cover.to = origin + ray * (depth - 0.01)
		_focus_cover.collision_mask = 1 | 2 # world and hostiles, not the shoulder-view actor
		if not camera.get_world_3d().direct_space_state.intersect_ray(_focus_cover).is_empty():
			aimed = null
			detail = null
	if present and (not is_instance_valid(_focused_detail) or _focused_detail != detail):
		clear_item_focus()
		_focused_detail = detail
		if detail != null:
			detail.reveal()
	return {"prop": aimed if aimed != null else closest, "aimed": aimed != null}


## `R` on the island. True when the press belonged to the arena; the world's own
## loot, cages and town services are then never reached.
func interact(actor) -> bool:
	var prop := _local_prop(actor, false)
	clear_item_focus()
	if prop == null:
		return false
	var kind := Props.prop_kind(prop)
	if kind.is_empty():
		return false
	var serial := int(prop.get_meta("serial", 0))
	if prop is Fortune:
		if _client:
			send_request({"t": "fortune_use", "serial": serial, "field": _floor_serial, "seed": run_seed})
		else:
			prop.take(actor, local_peer())
		return true
	if _client:
		var payload := Props.payload_of(prop)
		# The shop is a local window over host-owned facts: the wares arrived with
		# the prop, so the guest opens the board here and the press that spends
		# anything still goes to the host.
		if kind in ["shop", Props.GEAR_STALL, Props.PEDDLER]:
			_open_shop(serial, actor)
			return true
		elif kind == Props.LECTERN:
			_open_lectern(actor)
			return true
		elif kind == Props.RISK_SHRINE:
			send_request({"t": "use", "serial": serial})
			return true
		elif kind == "chest" and payload.has("offers"):
			var chest_hud = world.get("roguelite_hud")
			var chest_offers: Array = offers_of(payload, local_peer())
			var chest_owner := int(payload.get("owner", 0))
			if chest_owner > 0 and chest_owner != local_peer():
				# The box is another soul's: say whose, and leave it alone. The
				# one press that spends it is its owner's.
				_status("%s'S CHEST  ·  open your own" % str(
					payload.get("owner_name", "ANOTHER SOUL")).to_upper(), 2.5)
				return true
			send_request({"t": "use", "serial": serial})
			var okind := str(payload.get("offer_kind", "gear"))
			if chest_hud != null and not chest_offers.is_empty() \
					and chest_hud.has_method("open_draft"):
				var g_desc := _slide_modal_descriptor(serial, local_peer(), prop)
				chest_hud.open_draft(serial, g_desc.offers,
					str(g_desc.title), str(g_desc.hint), str(g_desc.kind), str(g_desc.tier))
			elif chest_offers.is_empty():
				_status("This chest holds nothing you have not already taken.", 2.5)
			return true
		send_request({"t": "use", "serial": serial})
		# A chest opens for everyone at once in the wire's own time; locally the
		# prop stays until the host's `prop_gone` arrives.
		_status("Sent to the host.", 1.5)
		return true
	match kind:
		"chest":
			_open_chest(serial, actor)
		"shop", Props.GEAR_STALL, Props.PEDDLER:
			_open_shop(serial, actor)
		Props.LECTERN:
			_open_lectern(actor)
		Props.RISK_SHRINE:
			_activate_risk_shrine(serial, actor)
		"portal":
			if party_size() > 1:
				interact_gate_vote(local_peer(), serial)
			else:
				_take_portal(serial, actor)
		_:
			return false
	return true


func prompt_line(actor) -> String:
	var prop := _local_prop(actor, true)
	if not run_active or not is_instance_valid(actor) or not actor.alive or actor.downed:
		return ""
	if prop == null:
		if shop_level or level_cleared:
			return "Choose a gate." if (_opened.has("chest") and _chests_unlocked_gates()) else "Touch any chest to open the exit gates."
		return ""
	match Props.prop_kind(prop):
		Fortune.KIND:
			return "R  -  CLAIM YOUR FORTUNE CARD"
		"chest":
			var serial := int(prop.get_meta("serial", 0))
			if _opened.has(serial):
				return ""
			var chest_payload := Props.payload_of(prop)
			var owner := int(chest_payload.get("owner", 0))
			if owner > 0 and owner != local_peer():
				return "%s'S CHEST  ·  NOT YOURS" % str(
					chest_payload.get("owner_name", "ANOTHER SOUL")).to_upper()
			if not chest_available(prop, local_peer()):
				return ""
			if bool(chest_payload.get("optin_boss_trigger", false)) or bool(chest_payload.get("captain_ambush", false)):
				var mound_name := "SUNKEN TREASURE HOARD" if biome_id == "drowned_causeway" else "GILDED TREASURE MOUND"
				return "R  ·  DISTURB %s  (OPT-IN BOSS AMBUSH · +BOSS ASCENSION CHEST & HOARD)" % mound_name
			if str(chest_payload.get("payout", "")) == Mods.PAYOUT_SKILLS:
				var cm := str(chest_payload.get("chest_mode", LecternTree.CHEST_STANDARD))
				if cm == LecternTree.CHEST_FIRST_SKILL:
					return "R  ·  OPEN FIRST SKILL CHEST  (GUARANTEED ACTIVE SKILL)"
				if cm == LecternTree.CHEST_BOSS_UPGRADE:
					return "R  ·  OPEN %s  (NEXT-TIER UPGRADES)" % str(chest_payload.get("label", "BOSS ASCENSION CHEST")).to_upper()
				return "R  ·  OPEN SKILL CHEST  (3 RNG CHOICES)"
			return "R  -  OPEN THE CHEST"
		"shop", Props.PEDDLER:
			return "R  ·  PEDDLER & FORGE  (%d GOLD)" % gold()
		Props.LECTERN:
			var lrun = players.get(local_peer())
			var sp := int(lrun.available_skill_points()) if is_instance_valid(lrun) else 0
			return "R  ·  SKILL TREE  ·  %d SP AVAILABLE  (PRESS T ANYTIME)" % sp
		Props.RISK_SHRINE:
			var sp := Props.payload_of(prop)
			var mult := clampi(int(sp.get("mult", 2)), 2, 5)
			var tier_lbl := str(sp.get("tier", _risk_tier_for_mult(mult))).to_upper()
			if bool(sp.get("spent", false)):
				return "PORTAL EMPOWERED  ·  %d× NEXT LEVEL (%s CHEST)" % [mult, tier_lbl]
			return "R  ·  EMPOWER NEXT LEVEL %d×  (%d× MONSTERS, ELITES & BOSSES · %s CHEST)" % [
				mult, mult, tier_lbl]
		Props.GEAR_STALL:
			return "R  -  BROWSE GEAR  ·  %d GOLD" % gold()
		"portal":
			if wave_active and not level_cleared and not shop_level:
				return "GATE SEALED  ·  CLEAR THE FLOOR FIRST"
			if not _chests_unlocked_gates():
				return "GATE SEALED  ·  TOUCH A CHEST FIRST"
			var payload := Props.payload_of(prop)
			if bool(payload.get("victory", false)):
				return "R  ·  CLAIM VICTORY  ·  RETURN TO HEARTHSTEAD"
			if bool(payload.get("loop_advance", false)):
				var t_loop := int(payload.get("target_loop", loop_count + 1))
				var loop_biome_name := floor_name(str(payload.get("biome", "wilderness")))
				return "R  ·  BEGIN LOOP %d  ·  %s  (%.1f× SWARMS · TAGGED CHAMPIONS · HEAVY MULTIPLIERS)" % [
					t_loop, loop_biome_name, loop_swarm_mult(t_loop)]
			var risk_suffix := ("  ·  %d× RISK (%s CHEST)" % [_pending_risk_mult, _pending_risk_tier.to_upper()]) if _pending_risk_mult >= 2 else ""
			if bool(payload.get("blood_arena", false)):
				return "R  ·  ENTER BLOOD ARENA  (OPTIONAL BONUS · 2× GOLD)%s" % risk_suffix
			if bool(payload.get("biome_choice", false)):
				return "R  ·  ENTER %s  (%s)%s" % [str(payload.get("title", "NEXT REALM")), str(payload.get("label", "")), risk_suffix]
			if bool(payload.get("biome_detour", false)):
				return "R  ·  ENTER %s  (OPTIONAL BIOME · 2× GOLD)%s" % [str(payload.get("title", "DETOUR BIOME")), risk_suffix]
			return "R  -  TAKE THE GATE TO %s%s" % [str(payload.get("name", "THE NEXT LEVEL")), risk_suffix]
	return ""


func _open_chest(serial: int, actor) -> void:
	var prop: Node3D = _props_by_serial.get(serial)
	if prop == null or not is_instance_valid(prop) or _opened.has(serial):
		return
	var run = player_for(actor)
	if _client or not run_active or run == null or run.is_downed():
		return
	var peer := int(run.peer_id)
	var payload := Props.payload_of(prop)
	if not _valid_chest_payload(payload):
		_notice_peer(peer, "That chest does not match its promised reward.", 2.5)
		return
	var owner := int(payload.get("owner", 0))
	if owner > 0 and owner != peer:
		# A box is stood for one soul. The press on somebody else's is answered
		# with whose it is, and nothing of theirs is spent.
		_notice_peer(peer, "%s'S CHEST  ·  open your own" % str(
			payload.get("owner_name", "ANOTHER SOUL")).to_upper(), 2.5)
		return
	if bool(payload.get("optin_boss_trigger", false)) or bool(payload.get("captain_ambush", false)):
		_trigger_optin_boss_ambush(serial, prop, actor)
		return
	var first_touch_unlock := false
	if not _chest_touched and (_owed_chests.has(serial) or level_cleared or shop_level):
		_chest_touched = true
		first_touch_unlock = true
	var payout := str(payload.get("payout", Mods.PAYOUT_HOARD))
	var tier := str(payload.get("tier", ""))
	var style := str(payload.get("style", "chest"))
	var offers_table: Variant = draft_offers.get(serial, payload.get("offers", {}))
	var has_choice := (payout == Mods.PAYOUT_GEAR or payout == Mods.PAYOUT_SKILLS) \
		and offers_table is Dictionary and not (offers_table as Dictionary).is_empty()
	var users: Dictionary = _users.get(serial, {})
	if has_choice and users.has(peer):
		_notice_peer(peer, "You have already taken your choice from this chest.", 2.0)
		return
	var paid: Dictionary = _chest_paid.get(serial, {})
	var first_pay := not paid.has(peer)
	var payout_line := ""
	if first_pay:
		paid[peer] = true
		_chest_paid[serial] = paid
		if not has_choice and not _claim_use(serial, peer):
			_notice_peer(peer, "That chest has already given you its share.", 2.0)
			return
		var has_gear_slide := payout == Mods.PAYOUT_GEAR or payout == Mods.PAYOUT_HOARD
		var has_boss_or_risk := bool(payload.get("risk", false)) or bool(payload.get("arena_hoard", false)) or style == "elite"
		var has_arena_hoard := bool(payload.get("arena_hoard", false))
		if bool(payload.get("unified", false)) and payload.get("slides") is Array:
			for s_raw in (payload.get("slides") as Array):
				if s_raw is Dictionary and str((s_raw as Dictionary).get("payout", "")) != Mods.PAYOUT_SKILLS:
					has_gear_slide = true
					if bool((s_raw as Dictionary).get("risk", false)) or bool((s_raw as Dictionary).get("arena_hoard", false)):
						has_boss_or_risk = true
					if bool((s_raw as Dictionary).get("arena_hoard", false)):
						has_arena_hoard = true
		if not has_gear_slide:
			# Skill-only floor chest pays 0 extra chest gold (economy stays tight!).
			var total_slides := maxi(1, int(payload.get("slide_total", 1)))
			payout_line = "FLOOR REWARDS (1/%d)  ·  Choose 1 of 3 skills!" % total_slides
			_raise_on_first_chest(serial)
		else:
			var is_risk := bool(payload.get("risk", false)) or has_boss_or_risk
			var is_arena_hoard := has_arena_hoard
			var is_hoard := payout == Mods.PAYOUT_HOARD
			var pay_base := 14 + 3 * level + 6 * stage_index
			if style == "elite" or is_risk:
				pay_base = 34 + 5 * level + 12 * stage_index
			var paid_gold := pay_base
			if is_hoard:
				paid_gold = roundi(float(paid_gold) * 1.40)
			if is_arena_hoard:
				var arena_hoard_mult := BLOOD_ARENA_CHEST_GOLD_MULT * (1.0 + maxf(0.0, _party_stat("portal_arena_gold_mult")))
				paid_gold = roundi(float(paid_gold) * arena_hoard_mult)
			if loop_count > 0:
				paid_gold = roundi(float(paid_gold) * loop_gold_mult())
			_earn_gold(paid_gold, run)
			var supply_notes: Array[String] = ["+%dg" % paid_gold]
			if world != null and world.get("warband") != null and (boss_level or is_risk or is_arena_hoard or is_hoard):
				world.warband.add_supply("bandage", 1)
				supply_notes.append("+1 Bandage")
				if boss_level or is_arena_hoard:
					world.warband.add_supply("potion", 1)
					supply_notes.append("+1 Potion")
			var chest_prefix := "FLOOR REWARDS  ·  " if bool(payload.get("unified", false)) else ("BLOOD ARENA HOARD  ·  " if is_arena_hoard else ("SUPPLY CHEST  ·  " if is_hoard else "CHEST  ·  "))
			payout_line = chest_prefix + "  ·  ".join(supply_notes)
			_raise_on_first_chest(serial)
	if not payout_line.is_empty():
		_status(payout_line, 4.5)
	if first_touch_unlock:
		_reveal_gates_if_ready()
	if payout == Mods.PAYOUT_SKILLS or payout == Mods.PAYOUT_GEAR:
		var desc := _slide_modal_descriptor(serial, peer, prop)
		var cur_offers: Array = desc.get("offers", [])
		if cur_offers.is_empty():
			var adv := _advance_or_finish_chest(peer, serial, prop)
			if adv.has("next_slide"):
				var ns: Dictionary = adv.next_slide
				if int(run.peer_id) == local_peer():
					var hud_a = world.get("roguelite_hud")
					if hud_a != null and hud_a.has_method("open_draft"):
						hud_a.open_draft(serial, ns.offers, ns.title, ns.hint, ns.kind, ns.tier)
			else:
				_notice_peer(peer, "This chest is empty.", 2.5)
			state_changed.emit()
			return
		if int(run.peer_id) == local_peer():
			var hud = world.get("roguelite_hud")
			if hud != null and hud.has_method("open_draft"):
				hud.open_draft(serial, cur_offers, str(desc.title), str(desc.hint), str(desc.kind), str(desc.tier))
		state_changed.emit()
		return
	_release_if_spent(serial, "chest", prop)
	state_changed.emit()


## Format the HUD header, hint, kind, and offers for the active slide of a chest.
func _slide_modal_descriptor(serial: int, peer: int, prop: Node3D) -> Dictionary:
	var payload := Props.payload_of(prop)
	var payout := str(payload.get("payout", ""))
	var tier := str(payload.get("tier", Mods.RARITY_COMMON))
	var slide_idx := int(payload.get("slide_index", 0))
	var slide_total := maxi(1, int(payload.get("slide_total", 1)))
	var step_prefix := ("REWARD %d OF %d  ·  " % [slide_idx + 1, slide_total]) if slide_total > 1 else ""
	var offers := _offers_for(serial, peer)
	if payout == Mods.PAYOUT_SKILLS:
		var s_title := step_prefix + str(payload.get("label", "SKILL PATH"))
		var s_mode := str(payload.get("chest_mode", LecternTree.CHEST_STANDARD))
		var s_hint := "Choose 1 of 3 active skills (auto-bound to your hotbar)." \
			if s_mode == LecternTree.CHEST_FIRST_SKILL else \
			"Choose 1 of 3 presented skills to uncover & rank up (+1)."
		if slide_idx + 1 < slide_total:
			s_hint += " Next reward follows automatically."
		return {"serial": serial, "offers": offers, "title": s_title, "hint": s_hint,
			"kind": "skill", "tier": tier, "slide_index": slide_idx, "slide_total": slide_total}
	var g_title := step_prefix + str(payload.get("label", "GEAR DROP"))
	var g_hint := "Equip one piece immediately, or sell it right now for gold."
	if slide_idx + 1 < slide_total:
		g_hint += " Next reward follows automatically."
	return {"serial": serial, "offers": offers, "title": g_title, "hint": g_hint,
		"kind": "gear", "tier": tier, "slide_index": slide_idx, "slide_total": slide_total}


## Advance a unified slide-by-slide chest to its next slide, or finish & release it
## once every slide has been claimed. Returns `{"next_slide": desc}` if more slides remain.
func _advance_or_finish_chest(peer: int, serial: int, prop: Node3D) -> Dictionary:
	var payload := Props.payload_of(prop)
	if bool(payload.get("unified", false)) and payload.get("slides") is Array:
		var slides: Array = payload.get("slides")
		var next_idx := int(payload.get("slide_index", 0)) + 1
		if next_idx < slides.size():
			payload["slide_index"] = next_idx
			_apply_slide_to_payload(payload, slides[next_idx] as Dictionary)
			prop.set_meta("payload", payload)
			if payload.has("offers"):
				draft_offers[serial] = payload.offers
			else:
				draft_offers.erase(serial)
			_broadcast({"t": "prop", "serial": serial, "kind": "chest",
				"at": prop.global_position, "payload": payload, "refresh": true})
			var desc := _slide_modal_descriptor(serial, peer, prop)
			if not (desc.get("offers", []) as Array).is_empty():
				return {"next_slide": desc}
			# Skip empty slide cleanly if one ever occurs.
			return _advance_or_finish_chest(peer, serial, prop)
	_claim_use(serial, peer)
	_release_if_spent(serial, "chest", prop)
	return {}


## Stand an optional Gilded Treasure Mound on a cleared mid-act floor.
## Never added to `_owed_chests`: players can ignore it and exit freely, or poke
## the bear to unleash an Opt-In Boss Ambush for an extra Boss Ascension Chest & Hoard!
func _stand_optin_treasure_mound() -> Node3D:
	if _client or not is_instance_valid(stage) or _optin_mound_serial != 0:
		return null
	var at: Vector3 = stage.reward_point(0, 1, 0.0)
	var is_causeway := biome_id == "drowned_causeway"
	var payload := {
		"surface": "", "tier": Mods.RARITY_LEGENDARY, "payout": Mods.PAYOUT_HOARD,
		"mult": 1, "style": "treasure_mound", "level": level, "owner": 0,
		"optin_boss_trigger": true,
		"captain_ambush": is_causeway,
		"label": "SUNKEN TREASURE HOARD (OPT-IN BOSS)" if is_causeway else "GILDED TREASURE MOUND (OPT-IN BOSS)",
	}
	var mound := _spawn_prop("chest", at, payload)
	if mound != null:
		var serial := int(mound.get_meta("serial"))
		_optin_mound_serial = serial
		_broadcast_prop(mound, "chest", payload)
	return mound


func _trigger_optin_boss_ambush(serial: int, prop: Node3D, opener) -> void:
	if _client or not run_active or _optin_boss_state != 0 or not level_cleared or boss_level:
		return
	var at: Vector3 = prop.global_position if is_instance_valid(prop) else stage.reward_point(0, 1, 0.0)
	if _board_contracts.is_empty() and level < FINAL_LEVEL:
		_board_contracts = _gate_contracts(level + 1)
	# Withdraw any standing exit portals & unspent Risk Shrine until the ambush boss falls.
	_clear_props_of("portal")
	if _risk_shrine_serial != 0:
		_clear_props_of(Props.RISK_SHRINE)
		_risk_shrine_serial = 0
	_optin_boss_state = 1
	_optin_mound_serial = 0
	_boss_fell = false
	level_cleared = false
	wave_active = true
	_opened.erase("chest")
	_owed_chests.erase(serial)
	_opened[serial] = true
	_users.erase(serial)
	_chest_paid.erase(serial)
	draft_offers.erase(serial)
	if is_instance_valid(prop):
		_props.erase(prop)
		_props_by_serial.erase(serial)
		_broadcast({"t": "prop_gone", "serial": serial, "fx": "chest"})
		prop.hide()
		prop.queue_free()
	var faction := str(StageScript.biome(biome_id).faction)
	var pool: Array = BOSSES.get(faction, BOSSES["watchers"])
	var boss_spec: Dictionary = (pool[_rng.randi_range(0, pool.size() - 1)] as Dictionary).duplicate(true)
	boss_spec["boss"] = true
	boss_spec["optin_boss"] = true
	boss_spec = _draw_rite(boss_spec, effective_level(), _rite_rng)
	var before_count := _mobs.size()
	_spawn_spec(boss_spec, at)
	if _mobs.size() > before_count:
		var ambush_boss = _mobs.back()
		if is_instance_valid(ambush_boss):
			if ambush_boss.has_method("trigger_emerge_fx"):
				ambush_boss.call("trigger_emerge_fx")
			elif ambush_boss.has_method("trigger_awaken_fx"):
				ambush_boss.call("trigger_awaken_fx")
			if is_instance_valid(opener):
				if "_target" in ambush_boss:
					ambush_boss._target = opener
				if ambush_boss.get("_senses") != null:
					ambush_boss._senses.seen = true
				if ambush_boss.has_method("hunt"):
					ambush_boss.hunt(opener)
	var boss_title := str(BIOME_BOSS_NAMES.get(biome_id, "THE BIOME BOSS"))
	_status("OPT-IN AMBUSH!  %s BURSTS FROM THE TREASURE MOUND!" % boss_title, 6.5)
	_broadcast_state()


## Stand 1 personal Gilded Ambush Hoard (Gear Drop only — strictly 1 skill reward per floor!)
## for each player after defeating an opt-in Treasure Mound ambush boss.
func _stand_optin_boss_rewards() -> int:
	if _client or not is_instance_valid(stage):
		return 0
	var box := {
		"payout": Mods.PAYOUT_GEAR,
		"tier": Mods.RARITY_RARE,
		"style": "elite",
		"arena_hoard": true,
		"ilvl_bonus": 1,
		"label": "GILDED AMBUSH HOARD",
		"contract": active_contract,
	}
	var peers := player_peers()
	var total := peers.size()
	var ring := 0.0 if total <= 1 else 3.0
	for idx in total:
		_stand_reward_chest(box, peers[idx], stage.reward_point(idx, total, ring))
	return total


## Each roll owns its own uid, including two rolls of the same catalog item.
func _roll_and_pack_armor(run, prop: Node3D, peer: int) -> Dictionary:
	var eff_lvl := effective_level()
	var island := maxi(stage_index + 1 + loop_count * 2, GearStats.tier_for_level(eff_lvl))
	var piece := ArmorLoot.roll(_rng, eff_lvl, island, _worn_armor(run), int(run.luck()))
	_piece_serial += 1
	piece["uid"] = "%d:%d" % [run_seed, _piece_serial]
	run.pack_armor(piece)
	_pop_armor(piece, prop.global_position, run)
	_publish_inventory(run)
	_broadcast({"t": "armor_drop", "peer": peer, "piece": piece,
		"at": prop.global_position, "field": _floor_serial, "seed": run_seed})
	return piece


## Batch the resulting stacks into a single authoritative receipt.
func _take_roll(run, peer: int, roll: Array[String]) -> void:
	for id in roll:
		var result: Dictionary = run.take_mod(str(id))
		if not bool(result.get("ok", false)):
			continue
		# The following armor grant publishes both parts of the chest together.
		_notice_peer(peer, str(result.get("message", "")), 4.0)


## Book one peer's use of a shared prop. False when this peer has already had
## its helping.
func _claim_use(serial: int, peer_id: int) -> bool:
	var users: Dictionary = _users.get(serial, {})
	if users.has(peer_id):
		return false
	users[peer_id] = true
	_users[serial] = users
	return true


## Personal chests and the party-wide key payout take one claim. Shared card
## drops stay until each recipient has taken their choice.
func _release_if_spent(serial: int, fx_kind: String, prop: Node3D) -> bool:
	var users: Dictionary = _users.get(serial, {})
	var table: Dictionary = draft_offers.get(serial, {})
	var payload := Props.payload_of(prop)
	if table.is_empty():
		var one_claim: bool = int(payload.get("owner", 0)) > 0 or payload.get("payout") == Mods.PAYOUT_KEYS
		if users.size() < (1 if one_claim else maxi(1, players.size())):
			return false
	else:
		# A chest is spent once every body it drew for has taken a row - a body
		# it drew nothing for never holds it open.
		for peer in table:
			if not users.has(int(peer)):
				return false
	if prop == null or not is_instance_valid(prop):
		prop = _props_by_serial.get(serial)
	_opened[serial] = true
	_users.erase(serial)
	_chest_paid.erase(serial)
	draft_offers.erase(serial)
	if prop != null and is_instance_valid(prop):
		_props.erase(prop)
		_props_by_serial.erase(serial)
		var gone := {"t": "prop_gone", "serial": serial, "fx": fx_kind}
		if _deferring_prop_gone:
			_defer_prop_gone.append(gone)
		else:
			_broadcast(gone)
		if fx_kind == "chest":
			ProcFx.ring(stage, prop.global_position, Color(1.0, 0.8, 0.4), 2.4)
		prop.hide()
		prop.queue_free()
	if _owed_chests.erase(serial):
		_reveal_gates_if_ready()
	return true


## The first lid still brings the downed party onto its feet, even when the
## chooser steps away and finishes its draft later.
func _raise_on_first_chest(serial: int) -> void:
	if _level_raised or not _owed_chests.has(serial):
		return
	_level_raised = true
	for other_peer in players:
		var other = players[other_peer]
		if is_instance_valid(other) and other.revive_for_clear():
			_broadcast({"t": "revived", "peer": other_peer})


## The displayed identity is mandatory: filtering must never turn an old index
## into permission to grant its new neighbour, on either host or guest.
func choose_draft(peer_id: int, serial: int, index: int, expected_id: String, to_offhand: bool = false) -> Dictionary:
	if _client:
		var offered := _offers_for(serial, peer_id)
		if index < 0 or index >= offered.size() or expected_id != str(offered[index]):
			return {"ok": false, "message": "That offer has faded.", "offers": offered}
		send_request({"t": "choose", "serial": serial, "index": index, "id": expected_id, "offhand": to_offhand})
		return {"ok": true, "message": "Sent to the host."}
	var prop: Node3D = _props_by_serial.get(serial)
	if prop == null or _opened.has(serial):
		return {"ok": false, "message": "That choice is spent."}
	if not _can_choose(peer_id, serial, prop):
		return {"ok": false, "message": "Open your own chest and stay beside it to choose."}
	var offers := _offers_for(serial, peer_id)
	if index < 0 or index >= offers.size() or expected_id != str(offers[index]):
		return _refresh_refused_choice(peer_id, serial, "That reward is no longer on the chest.")
	var run = players.get(peer_id)
	if run == null or not is_instance_valid(run):
		return {"ok": false, "message": "That body is not in this run."}
	var users: Dictionary = _users.get(serial, {})
	if users.has(peer_id):
		return {"ok": false, "message": "You have already taken your choice."}
	var picked := str(offers[index])
	var okind := str(Props.payload_of(prop).get("offer_kind", ""))
	if okind == "gear":
		return _take_gear(peer_id, serial, prop, picked, to_offhand)
	if okind == "skill":
		return _take_skill(peer_id, serial, prop, picked)
	return {"ok": false, "message": "That chest reward cannot be drafted.", "offers": []}


func _take_skill(peer: int, serial: int, prop: Node3D, picked: String) -> Dictionary:
	var run = players[peer]
	var res: Dictionary = run.discover_and_grant_node(picked)
	if not bool(res.get("ok", false)):
		return {"ok": false, "message": str(res.get("message", "Could not unlock that skill node.")), "offers": _offers_for(serial, peer)}
	_reprice_peddler_for(run)
	_publish_inventory(run)
	var adv := _advance_or_finish_chest(peer, serial, prop)
	_refresh_unopened_skill_chests(peer)
	var msg := str(res.get("message", "Skill unlocked."))
	_notice_peer(peer, msg, 4.0)
	var out := {"ok": true, "id": picked, "message": msg}
	if adv.has("next_slide"):
		out["next_slide"] = adv.next_slide
	return out


## When a boss floor stands two Skill Chests (standard + Boss Ascension), picking from the
## first box can unlock a new branch or max a 1-rank keystone. Re-roll any still-unopened
## Skill Chest owned by `peer` so its next-tier options always reflect the latest tree.
func _refresh_unopened_skill_chests(peer: int) -> void:
	if _client:
		return
	var run = players.get(peer)
	if not is_instance_valid(run):
		return
	for prop in _props:
		if not is_instance_valid(prop) or Props.prop_kind(prop) != "chest":
			continue
		var s := int(prop.get_meta("serial", 0))
		if _opened.has(s) or (_chest_paid.get(s, {}) as Dictionary).has(peer):
			continue
		var payload := Props.payload_of(prop)
		if str(payload.get("payout", "")) != Mods.PAYOUT_SKILLS:
			continue
		if int(payload.get("owner", 0)) != peer:
			continue
		var cm := str(payload.get("chest_mode", LecternTree.CHEST_STANDARD))
		var s_offers := _skill_offers(peer, cm)
		var s_ids: Array[String] = []
		for row: Dictionary in s_offers:
			s_ids.append(str(row.id))
		payload["skill_offers"] = s_offers
		payload["offers"] = {peer: s_ids}
		prop.set_meta("payload", payload)
		draft_offers[s] = payload["offers"]
		_broadcast({"t": "prop", "serial": s, "kind": "chest", "at": prop.global_position, "payload": payload, "refresh": true})


## Skill Chest points must be spent on one of the 3 presented choices; banking SP
## for later is disallowed. Players who want to leave without claiming can simply
## close the modal and step through the open exit portals.
func skip_skill_chest(peer_id: int, _serial: int) -> Dictionary:
	var msg := "Skill Chest points must be spent on one of the 3 presented choices (cannot be banked)."
	if not _client:
		_notice_peer(peer_id, msg, 3.0)
	return {"ok": false, "message": msg}


func _take_gear(peer: int, serial: int, prop: Node3D, picked: String, to_offhand: bool = false) -> Dictionary:
	var run = players[peer]
	var piece: Dictionary = Props.payload_of(prop).gear[picked]
	if str(piece.get("slot", "")) == GearStats.WEAPON_SLOT:
		if to_offhand:
			var off_res: Dictionary = run.equip_offhand_piece(piece)
			if not bool(off_res.get("ok", false)):
				return {"ok": false, "message": str(off_res.get("message", "Could not equip in Off Hand.")), "offers": _offers_for(serial, peer)}
			_publish_inventory(run)
			var adv_o := _advance_or_finish_chest(peer, serial, prop)
			var omsg := "%s  ·  Equipped Off Hand" % str(piece.name)
			_notice_peer(peer, omsg, 4.0)
			var oout := {"ok": true, "id": picked, "message": omsg}
			if adv_o.has("next_slide"):
				oout["next_slide"] = adv_o.next_slide
			return oout
		if not run.equip_weapon_piece(piece):
			return {"ok": false, "message": "Could not equip that weapon.", "offers": _offers_for(serial, peer)}
		_publish_inventory(run)
		var adv_w := _advance_or_finish_chest(peer, serial, prop)
		var wmsg := "%s  ·  Dual Wielding (+ %s in Off Hand)" % [str(piece.name), str(run.last_equip_moved_to_offhand)] \
			if not str(run.last_equip_moved_to_offhand).is_empty() else "%s  ·  Equipped" % str(piece.name)
		_notice_peer(peer, wmsg, 4.0)
		var wout := {"ok": true, "id": picked, "message": wmsg}
		if adv_w.has("next_slide"):
			wout["next_slide"] = adv_w.next_slide
		return wout
	if str(piece.get("slot", "")) == GearStats.SHIELD_SLOT and PlayerScript.is_shield_id(str(piece.get("item_id", ""))):
		var sh_res: Dictionary = run.equip_shield_piece(piece, true, true)
		if not bool(sh_res.get("ok", false)):
			return {"ok": false, "message": str(sh_res.get("message", "Could not equip that shield.")), "offers": _offers_for(serial, peer)}
		_pop_armor(piece, prop.global_position, run)
		_publish_inventory(run)
		var adv_s := _advance_or_finish_chest(peer, serial, prop)
		var smsg := "%s  ·  %s" % [str(piece.name), "Packed (needs 1H)" if bool(sh_res.get("packed", false)) else "Equipped"]
		_notice_peer(peer, smsg, 4.0)
		var sout := {"ok": true, "id": picked, "message": smsg}
		if adv_s.has("next_slide"):
			sout["next_slide"] = adv_s.next_slide
		return sout
	var payload := {"kind":"run_armor", "piece":piece}
	var result: Dictionary = world.loot.receive_item(peer, piece.item_id, run.body.global_position, payload)
	if not result.ok:
		return {"ok": false, "message": result.message, "offers": _offers_for(serial, peer)}
	_pop_armor(piece, prop.global_position, run)
	_broadcast({"t": "armor_drop", "peer": peer, "piece": piece,
		"at": prop.global_position, "field": _floor_serial, "seed": run_seed})
	var adv_a := _advance_or_finish_chest(peer, serial, prop)
	var message := "%s  ·  Equipped" % str(piece.name)
	_notice_peer(peer, message, 4.0)
	var aout := {"ok": true, "id": picked, "message": message}
	if adv_a.has("next_slide"):
		aout["next_slide"] = adv_a.next_slide
	return aout


## Immediately sell an offered chest gear piece for gold instead of equipping it.
func sell_chest_offer(peer_id: int, serial: int, index: int, expected_id: String) -> Dictionary:
	if _client:
		send_request({"t": "chest_sell", "serial": serial, "index": index, "id": expected_id})
		return {"ok": true, "message": "Sent to the host."}
	var prop: Node3D = _props_by_serial.get(serial)
	if prop == null or _opened.has(serial):
		return {"ok": false, "message": "That choice is spent."}
	if not _can_choose(peer_id, serial, prop):
		return {"ok": false, "message": "Open your own chest and stay beside it to sell."}
	var offers := _offers_for(serial, peer_id)
	if index < 0 or index >= offers.size() or expected_id != str(offers[index]):
		return _refresh_refused_choice(peer_id, serial, "That reward is no longer on the chest.")
	var payload := Props.payload_of(prop)
	if payload.get("offer_kind") != "gear":
		return {"ok": false, "message": "Only gear offers can be sold."}
	var piece: Dictionary = payload.gear[expected_id]
	var run = players.get(peer_id)
	var value := int(run.sell_price_of(piece)) if is_instance_valid(run) else GearStats.sell_price(piece)
	_award_gold(value, false)
	var adv := _advance_or_finish_chest(peer_id, serial, prop)
	var msg := "Sold %s for +%d gold." % [str(piece.name), value]
	_notice_peer(peer_id, msg, 4.0)
	state_changed.emit()
	var out := {"ok": true, "id": expected_id, "gold": value, "message": msg}
	if adv.has("next_slide"):
		out["next_slide"] = adv.next_slide
	return out


func _open_lectern(actor) -> void:
	if not is_instance_valid(actor) or world.controller.active_body() != actor:
		return
	var hud = world.get("roguelite_hud")
	if is_instance_valid(hud) and hud.has_method("open_lectern"):
		hud.open_lectern()


func lectern_buy(peer_id: int, node_id: String) -> Dictionary:
	if _client:
		send_request({"t": "lectern_buy", "id": node_id})
		return {"ok": true, "message": "Sent to the host."}
	var run = players.get(peer_id)
	if not run_active or not is_instance_valid(run) or run.is_downed():
		return {"ok": false, "message": "Cannot study right now."}
	var res: Dictionary = run.spend_skill_node(node_id)
	if not bool(res.get("ok", false)):
		return res
	_reprice_peddler_for(run)
	_publish_inventory(run)
	_notice_peer(peer_id, str(res.message), 3.0)
	return res


func lectern_bind(peer_id: int, slot_key: String, skill_id: String) -> Dictionary:
	if _client:
		send_request({"t": "lectern_bind", "slot": slot_key, "skill": skill_id})
		return {"ok": true, "message": "Sent to the host."}
	var run = players.get(peer_id)
	if not run_active or not is_instance_valid(run) or not is_instance_valid(run.body):
		return {"ok": false, "message": "No active character."}
	if slot_key not in LecternTree.HOTKEYS:
		return {"ok": false, "message": "Invalid hotkey slot."}
	if not skill_id.is_empty() and not run.is_skill_unlocked(skill_id):
		return {"ok": false, "message": "Unlock that skill first."}
	var swapped_from: String = run.body.swap_or_bind_skill_slot(slot_key, skill_id) \
		if run.body.has_method("swap_or_bind_skill_slot") else ""
	if swapped_from.is_empty() and not run.body.has_method("swap_or_bind_skill_slot"):
		run.body.bind_skill_slot(slot_key, skill_id)
	_publish_inventory(run)
	var label := str(LecternTree.HOTKEY_LABELS[slot_key])
	if skill_id.is_empty():
		return {"ok": true, "slot": slot_key, "skill": "", "message": "Cleared [%s]." % label}
	var title := skill_id.replace("_", " ").capitalize()
	if not swapped_from.is_empty():
		return {"ok": true, "slot": slot_key, "skill": skill_id, "swapped_from": swapped_from,
			"message": "Swapped %s between [%s] and [%s]." % [title, str(LecternTree.HOTKEY_LABELS[swapped_from]), label]}
	return {"ok": true, "slot": slot_key, "skill": skill_id,
		"message": "Bound %s to [%s]." % [title, label]}


func lectern_refund(_peer_id: int, _node_id: String) -> Dictionary:
	return {"ok": false, "refund": 0, "message": "Skill tree choices are permanent for this run."}


func set_practice_bias(peer_id: int, practice: String, dir: int) -> Dictionary:
	if _client:
		send_request({"t": "lectern_bias", "practice": practice, "dir": dir})
		return {"ok": true, "message": "Sent to the host."}
	var run = players.get(peer_id)
	if not run_active or not is_instance_valid(run):
		return {"ok": false, "message": "No active run."}
	var res: Dictionary = run.set_practice_bias(practice, dir)
	if bool(res.get("ok", false)):
		_publish_inventory(run)
		_notice_peer(peer_id, str(res.message), 2.5)
	return res


## Immediately apply newly bought/refunded Peddler discounts to the current floor's
## Peddler wares (and append any newly unlocked extra slots without invalidating existing quotes).
func _reprice_peddler_for(run) -> void:
	if not is_instance_valid(run) or shop_wares.is_empty():
		return
	var peer := int(run.peer_id)
	var discount := float(run.engine.stat("shop_discount"))
	for stock_serial in shop_wares:
		var table: Dictionary = shop_wares[stock_serial]
		if not table.has(peer):
			continue
		var wares: Array = table[peer]
		for ware in wares:
			if ware is Dictionary and ware.has("list_price"):
				if str(ware.get("supply", "")) == "skill_point":
					var sp_price: int = run.peddler_sp_price()
					ware["list_price"] = sp_price
					ware["price"] = sp_price
					ware["bought_count"] = int(run.skill_points_bought)
				elif not bool(ware.get("fixed_price", false)):
					ware["price"] = ShopStock._price(ware, discount)
		_refresh_personal_stock(peer)


func forge_upgrade(peer_id: int, target_key: String = "main") -> Dictionary:
	if _client:
		send_request({"t": "forge_upgrade", "target": target_key})
		return {"ok": true, "message": "Sent to the host."}
	var run = players.get(peer_id)
	if not run_active or not is_instance_valid(run) or run.is_downed():
		return {"ok": false, "message": "Cannot forge right now."}
	if world.warband == null or world.warband.lent:
		return {"ok": false, "message": "Only the host purse can pay."}
	var res: Dictionary = run.upgrade_item_piece(target_key, int(world.warband.gold()))
	if not bool(res.get("ok", false)):
		return res
	_spend_gold(int(res.cost))
	_publish_inventory(run)
	_notice_peer(peer_id, str(res.message), 3.5)
	return res


func forge_reforge(peer_id: int, target_key: String = "main") -> Dictionary:
	if _client:
		send_request({"t": "forge_reforge", "target": target_key})
		return {"ok": true, "message": "Sent to the host."}
	var run = players.get(peer_id)
	if not run_active or not is_instance_valid(run) or run.is_downed():
		return {"ok": false, "message": "Cannot reforge right now."}
	if world.warband == null or world.warband.lent:
		return {"ok": false, "message": "Only the host purse can pay."}
	var res: Dictionary = run.reforge_item_piece(target_key, int(world.warband.gold()))
	if not bool(res.get("ok", false)):
		return res
	_spend_gold(int(res.cost))
	_publish_inventory(run)
	_notice_peer(peer_id, str(res.message), 3.5)
	return res


## Activate the portal-side Risk Shrine: empowers the NEXT level entered
## through the exit portal(s) with 2x/3x/4x/5x of the entire level's monsters,
## elites, bosses & brood for a promised Common/Uncommon/Rare/Legendary Chest.
func _activate_risk_shrine(serial: int, _actor) -> void:
	var prop: Node3D = _props_by_serial.get(serial)
	if prop == null or not is_instance_valid(prop) or not run_active or shop_level or market_level \
			or level >= FINAL_LEVEL or not is_instance_valid(stage) or _client:
		return
	var payload := Props.payload_of(prop)
	if bool(payload.get("spent", false)):
		return
	var mult := clampi(int(payload.get("mult", 2)), 2, 5)
	var tier := str(payload.get("tier", _risk_tier_for_mult(mult)))
	if not (tier in [Mods.RARITY_COMMON, Mods.RARITY_UNCOMMON, Mods.RARITY_RARE, Mods.RARITY_LEGENDARY]):
		tier = _risk_tier_for_mult(mult)
	payload["spent"] = true
	prop.set_meta("payload", payload)
	Props.set_shrine_spent(prop, mult, tier)
	_pending_risk_mult = mult
	_pending_risk_tier = tier
	var glow := Props.gate_glow({"risk": true, "tier": tier})
	ProcFx.ring(stage, prop.global_position, glow, 5.2)
	for other in _props:
		if Props.prop_kind(other) == "portal":
			ProcFx.ring(stage, other.global_position, glow, 5.8)
	_broadcast({"t": "shrine_spent", "serial": serial, "mult": _pending_risk_mult,
		"tier": _pending_risk_tier, "field": _floor_serial, "seed": run_seed})
	_status("PORTAL EMPOWERED  ·  Next level has %d× monsters, elites & bosses  ·  %s Chest awaits!" % [
		_pending_risk_mult, _pending_risk_tier.to_upper()], 5.5)
	state_changed.emit()
	_broadcast_state()


func _can_choose(peer: int, serial: int, prop: Node3D) -> bool:
	var run = players.get(peer)
	if not is_instance_valid(run) or not is_instance_valid(run.body) or not is_instance_valid(prop):
		return false
	var owner := int(Props.payload_of(prop).get("owner", 0))
	return run_active and Props.prop_kind(prop) == "chest" and (owner == 0 or owner == peer) \
		and _valid_chest_payload(Props.payload_of(prop)) \
		and not _opened.has(serial) and not (_users.get(serial, {}) as Dictionary).has(peer) \
		and (_chest_paid.get(serial, {}) as Dictionary).has(peer) \
		and run.body.alive and not run.body.downed \
		and run.body.global_position.distance_to(prop.global_position) <= INTERACT_REACH + 1.0


## Gear or a stack may have changed while the rewards were in the air. Keep
## the remaining genuine choices. An entirely exhausted chest cannot hold a
## party on an otherwise cleared floor, or pay gold a second time.
func _refresh_refused_choice(peer: int, serial: int, message: String) -> Dictionary:
	var prop := prop_for_serial(serial)
	var legal: Array[String] = []
	if _can_choose(peer, serial, prop):
		legal.assign(_offers_for(serial, peer))
		_write_offer_row(prop, serial, peer, legal)
		if legal.is_empty():
			_claim_use(serial, peer)
			_release_if_spent(serial, "chest", prop)
	return {"ok": false, "message": message, "offers": legal}


func _write_offer_row(prop: Node3D, serial: int, peer: int, row: Array) -> void:
	var payload := Props.payload_of(prop)
	var table: Dictionary = draft_offers.get(serial, payload.get("offers", {}))
	table[peer] = row
	draft_offers[serial] = table
	payload["offers"] = table
	prop.set_meta("payload", payload)


## Only gear transactions can use the other counter's stock. Range checks
## and reroll quotes always refer to the physical stall the player used.
func _stock_serial(serial: int) -> int:
	return int(Props.payload_of(prop_for_serial(serial)).get("shop_serial", serial))


func _open_shop(serial: int, actor) -> void:
	# R only reads the stall. No panel (or another soul's use packet) is never
	# permission to spend the purse, let alone sign a bargain.
	if not is_instance_valid(actor) or world.controller.active_body() != actor:
		return
	var hud = world.get("roguelite_hud")
	if is_instance_valid(hud) and hud.has_method("open_shop") and shop_wares.has(_stock_serial(serial)):
		hud.open_shop(serial, shop_wares_for(serial, local_peer()))


## Only this peer's unsold usable stock may be purchased. A visible sold row
## stays on the counter as a receipt without shifting another shopper's indices.
func shop_wares_for(serial: int, peer: int) -> Array:
	var run = players.get(peer)
	if not is_instance_valid(run):
		return []
	var prop := prop_for_serial(serial)
	if Props.prop_kind(prop) == Props.GEAR_STALL:
		return gear_wares_for(serial, peer)
	var stock: Dictionary = shop_wares.get(_stock_serial(serial), {})
	var wares: Array = []
	for ware: Dictionary in stock.get(peer, []):
		wares.append(ware)
	return wares


func gear_wares_for(serial: int, peer: int) -> Array[Dictionary]:
	var gear: Array[Dictionary] = []
	for ware: Dictionary in shop_wares.get(_stock_serial(serial), {}).get(peer, []):
		if ware.has("piece"): gear.append(ware)
	return gear


## Uncapped reroll cost scaling with floor level and every consecutive reroll
## on the current floor so late-run shop fishing never becomes trivial.
static func reroll_price(floor_level: int, roll_count: int, discount: float = 0.0) -> int:
	var lv := maxi(1, floor_level)
	var base := float(REROLL_BASE + REROLL_PER_LEVEL * (lv - 1))
	var rolls := maxi(0, roll_count)
	var raw := (base * pow(REROLL_GROWTH, float(rolls)) + float(rolls * (8 + 4 * lv))) * clampf(1.0 - discount, 0.25, 1.0)
	return maxi(5, int(roundi(raw / 5.0)) * 5)


func reroll_quote(serial: int, peer: int, _gear: bool = true) -> Dictionary:
	var run = players.get(peer)
	var stock_serial := _stock_serial(serial)
	if not run_active or not is_instance_valid(run) or not shop_wares.get(stock_serial, {}).has(peer):
		return {}
	var rolls: Vector2i = _shop_rolls.get(run.player_id, Vector2i.ZERO)
	var free_rolls := maxi(0, int(round(float(run.engine.stat("free_rerolls")))))
	var discount := clampf(float(run.engine.stat("reroll_discount")), 0.0, 0.70)
	var price := 0 if rolls.y < free_rolls else reroll_price(level, rolls.y - free_rolls, discount)
	return {"kind": "gear", "price": price,
		"player_id": run.player_id, "serial": serial, "field": _floor_serial, "seed": run_seed}


func reroll(serial: int, peer: int, quote: Dictionary) -> Dictionary:
	if _client:
		send_request({"t":"reroll", "serial":serial, "quote":quote})
		return {"ok":true, "message":"Sent to the host."}
	if not run_active or quote.is_empty() or quote != reroll_quote(serial, peer, true):
		return {"ok":false, "message":"That reroll price has changed. Read the stall again."}
	var run = players[peer]
	var refusal := _stall_refusal(prop_for_serial(serial), run, peer)
	if not refusal.is_empty(): return refusal
	var cost := int(quote.price)
	if world.warband.lent or world.warband.gold() < cost:
		return {"ok":false, "message":"Rerolling costs %d gold." % cost}
	var rolls: Vector2i = _shop_rolls.get(run.player_id, Vector2i.ZERO)
	rolls.y += 1
	var fresh: Array[Dictionary] = []
	var eff_lvl := effective_level()
	var eff_island := maxi(stage_index + 1 + loop_count * 2, GearStats.tier_for_level(eff_lvl))
	fresh.append_array(ShopStock.weapons(run, eff_lvl, eff_island, _floor_serial, rolls.y))
	fresh.append_array(ShopStock.gear(run, eff_lvl, _floor_serial, rolls.y, eff_island))
	fresh.append_array(ShopStock.supplies(run, eff_lvl))
	var stock_serial := _stock_serial(serial)
	_shop_rolls[run.player_id] = rolls
	shop_wares[stock_serial][peer] = fresh
	_spend_gold(cost)
	_publish_inventory(run, stock_serial)
	return {"ok":true, "message":"New Peddler stock  ·  Spent %d gold." % cost}


func training_left(_peer: int) -> int:
	return 0


func training_wares_for(_peer: int) -> Array[Dictionary]:
	return []


## Bind what the player actually read, including the body inside the soul's ring.
## The host compares the quote; it never accepts a client price or recipient.
func shop_quote(ware: Dictionary, peer: int) -> Dictionary:
	var run = players.get(peer)
	var quote := {"id": str(ware.get("id", "")), "price": int(ware.get("price", -1)),
		"player_id": int(run.player_id) if is_instance_valid(run) else -1,
		"seed": run_seed, "field": _floor_serial}
	if ware.has("roll"): quote["roll"] = ware.roll
	if ware.has("piece"): quote["kind"] = "gear"
	if ware.has("rank"):
		quote["kind"] = ware.kind
		quote["rank"] = ware.rank
		quote["lessons"] = training_left(peer)
	return quote


func _stall_refusal(prop: Node3D, run, peer_id: int) -> Dictionary:
	if Props.prop_kind(prop) not in ["shop", Props.GEAR_STALL, Props.PEDDLER]:
		return {"ok": false, "message": "That stall is gone."}
	if not is_instance_valid(run) or not is_instance_valid(run.body) or world.controller.body_for_peer(peer_id) != run.body:
		return {"ok": false, "message": "Only the soul seated in this body can buy for it."}
	if not run.body.alive or run.body.downed or run.body.global_position.distance_to(prop.global_position) > INTERACT_REACH + 0.5:
		return {"ok": false, "message": "Stand at the stall in your own living body."}
	return {}


func buy(serial: int, index: int, peer_id: int, quote: Dictionary) -> Dictionary:
	if _client:
		send_request({"t": "buy", "serial": serial, "index": index, "quote": quote})
		return {"ok": true, "message": "Sent to the host."}
	var prop := prop_for_serial(serial)
	if not run_active:
		return {"ok": false, "message": "That stall is gone."}
	var wares: Array = shop_wares_for(serial, peer_id)
	if index < 0 or index >= wares.size():
		return {"ok": false, "message": "That is not one of the wares."}
	var ware: Dictionary = wares[index]
	if quote != shop_quote(ware, peer_id):
		return {"ok": false, "message": "That offer or your seat has changed. Read the stall again."}
	var repeatable := str(ware.get("kind", "")) == "supply"
	if not repeatable and bool(ware.get("sold", false)):
		return {"ok": false, "message": "That one is already sold."}
	var run = players.get(peer_id)
	var refusal := _stall_refusal(prop, run, peer_id)
	if not refusal.is_empty():
		return refusal
	if not repeatable:
		ware["sold"] = true
		ware["buyer"] = _peer_name(peer_id)
	var result := _purchase(run, ware)
	if not result.ok:
		if not repeatable:
			ware.erase("sold")
			ware.erase("buyer")
	else:
		_publish_inventory(run, _stock_serial(serial))
	return result


func train(serial: int, peer_id: int, quote: Dictionary) -> Dictionary:
	if _client:
		send_request({"t": "train", "serial": serial, "quote": quote})
		return {"ok": true, "message": "Sent to the host."}
	if not run_active or not shop_wares.get(serial, {}).has(peer_id) or training_left(peer_id) <= 0:
		return {"ok": false, "message": "No lessons left here."}
	var prop := prop_for_serial(serial)
	var run = players[peer_id]
	var refusal := _stall_refusal(prop, run, peer_id)
	if not refusal.is_empty():
		return refusal
	# Match an entire fresh host quote, including effective rank, remaining
	# lessons, and buyer. Replaying a lesson after dropping a rank also fails.
	for ware in training_wares_for(peer_id):
		if ware.id != quote.get("id") or quote != shop_quote(ware, peer_id):
			continue
		var result := _purchase(run, ware)
		if result.ok:
			_lessons_used[run.player_id] = int(_lessons_used.get(run.player_id, 0)) + 1
			_publish_inventory(run)
		return result
	return {"ok": false, "message": "That lesson has changed. Check the current rank and price."}


func _purchase(run, ware: Dictionary) -> Dictionary:
	var price := int(ware.price)
	if price <= 0 or world.warband == null or world.warband.lent:
		return {"ok": false, "message": "The stall cannot take payment."}
	var balance := int(world.warband.gold())
	if balance < price:
		return {"ok": false, "message": "The stall wants %d gold; the purse holds %d." % [price, balance]}
	var result: Dictionary
	var wkind := str(ware.get("kind", ""))
	if wkind == "weapon":
		var wpiece: Dictionary = ware.piece
		if not run.equip_weapon_piece(wpiece):
			return {"ok": false, "message": "Could not equip that weapon."}
		if not str(run.last_equip_moved_to_offhand).is_empty():
			result = {"ok": true, "message": "Dual Wielding %s + %s!" % [
				GearStats.display_name(wpiece), str(run.last_equip_moved_to_offhand)]}
		else:
			result = {"ok": true, "message": "Equipped %s!" % GearStats.display_name(wpiece)}
	elif wkind == "gear":
		var piece: Dictionary = ware.piece
		if str(piece.get("slot", "")) == GearStats.SHIELD_SLOT and PlayerScript.is_shield_id(str(piece.get("item_id", ""))):
			result = run.equip_shield_piece(piece, true, true)
		else:
			result = world.loot.receive_item(run.peer_id, piece.item_id, run.body.global_position,
				{"kind":"run_armor", "piece":piece})
	elif wkind == "supply":
		var sk := str(ware.get("supply", ""))
		if sk == "skill_point":
			result = run.buy_peddler_skill_point()
			if result.ok:
				var next_sp_price: int = run.peddler_sp_price()
				for stock_serial in shop_wares:
					var table: Dictionary = shop_wares[stock_serial]
					if not table.has(run.peer_id):
						continue
					for w in table[run.peer_id]:
						if w is Dictionary and str(w.get("supply", "")) == "skill_point":
							w["list_price"] = next_sp_price
							w["price"] = next_sp_price
							w["bought_count"] = int(run.skill_points_bought)
		elif sk == "heal_full":
			var healed := float(run.body.max_health) * 0.6
			run.heal(healed)
			result = {"ok": true, "message": "Field Triage  ·  +%d HP" % roundi(healed)}
		else:
			world.warband.add_supply(sk, 1)
			result = {"ok": true, "message": "Bought 1 %s." % str(ware.name)}
	elif wkind == "ability":
		if not run.gain_ability(ware.id):
			return {"ok": false, "message": "That skill cannot be raised."}
		result = {"ok": true, "message": "%s  ·  Rank %d" % [ware.name, run.ability_level(ware.id)]}
	else:
		result = run.take_mod(ware.id)
	if result.ok:
		_spend_gold(price)
	return result


func _refresh_personal_stock(peer: int) -> void:
	if shop_wares.is_empty() or peer != local_peer():
		return
	var hud = world.get("roguelite_hud")
	for stall: Node3D in _props:
		var sk := Props.prop_kind(stall)
		if sk not in ["shop", Props.GEAR_STALL, Props.PEDDLER]:
			continue
		var serial := int(stall.get_meta("serial"))
		var wares := shop_wares_for(serial, peer)
		if sk in ["shop", Props.GEAR_STALL]:
			Props.update_stock(stall, wares)
		if is_instance_valid(hud) and hud.has_method("refresh_shop"):
			hud.refresh_shop(serial, wares)


## A gate out of a cleared level or a shop level. The host presses it - the host
## owns the level and the party follows; a guest's press is a request and is
## refused here rather than teleporting the table. The gate taken is the biome
## the next level is fought in.
func _take_portal(serial: int, actor) -> void:
	if _client or is_preparing():
		return
	var prop: Node3D = _props_by_serial.get(serial)
	if prop == null:
		return
	var run = player_for(actor)
	if run == null:
		return
	if int(run.peer_id) != local_peer():
		_status("The host takes the gate.", 2.0)
		return
	if wave_active and not level_cleared and not shop_level:
		_status("Defeat the Risk Shrine ambush first!" if _risk_shrine_active else "Clear the floor first.", 2.5)
		return
	if not _opened.has("chest") or not _chests_unlocked_gates():
		_status("Touch a chest to open the exit portals first.", 2.5)
		return
	if not level_cleared and not shop_level:
		return
	var payload := Props.payload_of(prop)
	if bool(payload.get("victory", false)):
		_finish_run(true)
		return
	if bool(payload.get("market", false)):
		_request_market_door()
		return
	_advance(str(payload.get("biome", biome_id)), payload.get("contract", {}), true)


func _peer_label(peer_id: int) -> String:
	if peer_id == local_peer():
		return "YOU"
	if world != null and world.get("warband") != null:
		return world.warband.roster.name_of(world.controller.player_for_peer(peer_id)).to_upper()
	return "P%d" % peer_id




## The small shopping portal opens the uncounted market on the current biome.
func _request_market_door() -> void:
	var market_biome := run_biome_id
	_request_door(market_biome, run_seed, stage_index, level,
		_next_variation(market_biome, level), {}, true)


## Tools may select a biome only when a matching trusted gate actually stands.
func advance_level(chosen_biome: String = "") -> void:
	_advance(chosen_biome, {}, false)


## Claim final victory from the standing Floor 30 Victory portal.
func claim_victory() -> bool:
	if not run_active or _client or is_preparing():
		return false
	for prop in _props:
		if Props.prop_kind(prop) == "portal" and bool(Props.payload_of(prop).get("victory", false)):
			_finish_run(true)
			return not run_active
	return false


## Enter the next difficulty loop from the standing Floor 30 Loop portal.
func begin_next_loop(live: bool = false) -> bool:
	if not run_active or _client or is_preparing():
		return false
	for prop in _props:
		if Props.prop_kind(prop) != "portal":
			continue
		var payload := Props.payload_of(prop)
		if bool(payload.get("loop_advance", false)):
			var before_loop := loop_count
			_advance(str(payload.get("biome", "wilderness")), payload.get("contract", {}), live)
			return is_preparing() if live else (loop_count == before_loop + 1 and level == 1)
	return false


func _advance(chosen_biome: String, contract: Dictionary, live: bool) -> void:
	if not run_active or _client or is_preparing():
		return
	if not (level_cleared or shop_level) or not _opened.has("chest") or not _chests_unlocked_gates():
		return
	var selected: Dictionary = {}
	for prop in _props:
		if Props.prop_kind(prop) != "portal":
			continue
		var offered: Dictionary = Props.payload_of(prop).get("contract", {})
		if bool(offered.get("victory", false)):
			continue
		var is_loop_opt := bool(offered.get("loop_advance", false))
		var is_detour_opt := is_optional_contract(offered)
		if level >= FINAL_LEVEL and not is_loop_opt:
			continue
		var expected_lvl := 1 if is_loop_opt else (maxi(1, level) if is_detour_opt else level + 1)
		if int(offered.get("next_level", 0)) != expected_lvl:
			continue
		if not chosen_biome.is_empty() and str(offered.get("biome", "")) != chosen_biome:
			continue
		if not contract.is_empty() and contract != offered:
			continue
		# Default unspecified advance_level() prefers the main forward gate over optional detours.
		if chosen_biome.is_empty() and contract.is_empty() and is_detour_opt:
			continue
		selected = offered
		break
	if selected.is_empty():
		return
	selected = selected.duplicate(true)
	if _pending_risk_mult >= 2 and not bool(selected.get("loop_advance", false)):
		var tp: Dictionary = (selected.get("trial_params", {}) as Dictionary).duplicate(true)
		tp["risk_mult"] = _pending_risk_mult
		tp["risk_tier"] = _pending_risk_tier
		selected["trial_params"] = tp
	var is_loop_advance := bool(selected.get("loop_advance", false))
	var is_detour_take := is_optional_contract(selected)
	var next := 1 if is_loop_advance else (maxi(1, level) if is_detour_take else level + 1)
	var next_island := 0 if is_loop_advance else (stage_index if is_detour_take else int((next - 1) / LEVELS_PER_ISLAND))
	var target := str(selected.biome)
	if live:
		_request_door(target, run_seed, next_island, next, _next_variation(target, next), selected)
	else:
		_enter_level(next, next_island, target, selected, null)


func _enter_level(next: int, next_island: int, target: String, contract: Dictionary,
		prepared: RogueliteStage) -> void:
	var is_loop := bool(contract.get("loop_advance", false))
	var is_detour_take := is_optional_contract(contract)
	if is_loop:
		loop_count = maxi(loop_count + 1, int(contract.get("target_loop", loop_count + 1)))
		_gate_salt += 1
		_variations.clear()
		visited_biomes = [target]
		run_biome_id = target
		for peer in players:
			var run = players[peer]
			if is_instance_valid(run) and is_instance_valid(run.body) and run.body.alive:
				run.heal(float(run.body.max_health))
				run.body.stamina = run.body.max_stamina
	elif not is_detour_take:
		if target in RUN_BIOMES:
			run_biome_id = target
			if target not in visited_biomes:
				visited_biomes.append(target)
	active_contract = contract
	_board_contracts.clear()
	for peer in players:
		var p_run = players[peer]
		if is_instance_valid(p_run) and p_run.has_method("clear_ossuary_chains"):
			p_run.clear_ossuary_chains()
		if is_instance_valid(p_run) and p_run.has_method("reset_liar_growth"):
			p_run.reset_liar_growth()
	MaceKnockback.clear_all(self)
	wave = int((next - 1) % LEVELS_PER_ISLAND) + 1
	stage_index = next_island
	_begin_island(target, [], prepared)
	_begin_level()
	_broadcast_state()


# --- ending ----------------------------------------------------------------

## Final victory settles only after the Sanctuary boss and every owed reward.
func _finish_run(won: bool = false) -> void:
	if _client or not run_active:
		return
	if won and (level != FINAL_LEVEL or not boss_level or not _boss_fell or not level_cleared or not _chests_unlocked_gates()):
		return
	var receipt := {"t": "end", "reason": "victory" if won else "wipe", "seed": run_seed,
		"level": level, "loop": loop_count, "effective_level": effective_level(),
		"biome": biome_id, "kills": total_kills,
		"keys_earned": keys_earned, "gold": gold()}
	_broadcast(receipt)
	_settle_wipe(receipt)


func _settle_wipe(receipt: Dictionary) -> void:
	var meta = get_node_or_null("/root/Roguelite")
	var previous_best := -1
	var banked_keys := -1
	if meta != null:
		previous_best = int(meta.best_level)
		banked_keys = int(meta.keys)
		meta.note_run(int(receipt.get("effective_level", receipt.level)), int(receipt.kills))
	# Keys and gold were paid during play. Acknowledging the page has no
	# economic or world-side effect, and cannot hold the other seats here.
	Perf.begin("wipe.restore")
	_close_run()
	Perf.end()
	Perf.begin("wipe.recap")
	run_wiped.emit(receipt, previous_best, banked_keys)
	Perf.end()


func _restore_town_seats() -> void:
	if _town_returns.is_empty():
		return
	var wb: Variant = world.get("warband") if is_instance_valid(world) else null
	if is_instance_valid(wb):
		for id in _town_returns:
			wb.enter_town(id)
	_town_returns.clear()


func _close_run() -> void:
	_cancel_door()
	_stage_ticket = 0
	run_active = false
	wave_active = false
	level_cleared = false
	shop_level = false
	market_level = false
	boss_level = false
	level = 0
	wave = 0
	loop_count = 0
	visited_biomes.clear()
	_pending_risk_mult = 0
	_pending_risk_tier = ""
	_risk_shrine_active = false
	_risk_chest_stood = false
	_floor_clear_paid = false
	_miniboss_active = false
	_miniboss_title = ""
	_miniboss_slain = false
	_guest_biomes.clear()
	_optin_boss_state = 0
	_optin_mound_serial = 0
	_risk_curse = ""
	_risk_mult = 0
	_risk_reward_tier = ""
	_risk_shrine_serial = 0
	_floors_since_pivot = 0
	_floors_without_gear_chest = 0
	active_contract.clear()
	_board_contracts.clear()
	_chest_paid.clear()
	_trial = {}
	_pending_floor_clock.clear()
	_suspended_builds.clear()
	_clear_gate_vote(true)
	_state_dirty = false
	# No island is measuring anything now; the next run starts from its depth.
	_earned_cap = 0
	_frame_ms = 0.0
	_budget_clock = 0.0
	queue_clear()
	_roster.clear()
	_clear_stage_props()
	_free_mobs()
	if stage != null and is_instance_valid(stage):
		stage.queue_free()
	stage = null
	if world != null and world.get("town") is Node3D:
		world.town.show()
	if world != null and world.get("atmosphere") != null:
		world.atmosphere.outdoors("town")
	for body in _saved.keys():
		if not is_instance_valid(body):
			continue
		var spot: Dictionary = _saved[body]
		(body as Node3D).global_position = spot.get("position", (body as Node3D).global_position)
		if not _client:
			world.sync_field_access(body)
		body.bounds = float(spot.get("bounds", 31.5))
		body.clear_hostile_status()
		if body.combat != null:
			body.combat.target_mask = int(spot.get("mask", 2))
		if world != null and world.has_method("_wire_projectiles"):
			world._wire_projectiles(body)
	# Return posts are host-only. Reset through the runners on both peers so
	# the guest's next packet cannot replay its last island inputs in town.
	var session = _session()
	if _client and session != null:
		world._cancel_revive()
		session.clear_predictions()
	for peer in players:
		var run = players[peer]
		if run == null or not is_instance_valid(run):
			continue
		if is_instance_valid(run.body):
			if _flag(run.body, "downed", false):
				run.body.revive_from_downed(1.0)
			world.controller.leave_floor(run.body)
		run.unbind()
		if not _client and not _town_returns.has(run.player_id):
			world.warband.enter_field(run.player_id)
		if is_instance_valid(world.controller.body_for_peer(peer)):
			world.controller.refresh_gear(run.player_id)
		run.queue_free()
	players.clear()
	_saved.clear()
	_restore_town_seats()
	if not _client and world != null and world.get("warband") != null:
		world.warband.reset_supplies()
		world.warband.reset_gold()
		gold_mirror = gold()
	_pending_inventory.clear()
	_chest_progress = 0
	_gold_remainder.clear()
	var hud = world.get("roguelite_hud") if world != null else null
	if hud != null and hud.has_method("close_all"):
		hud.close_all()
	state_changed.emit()


# --- firing and throwing ---------------------------------------------------

## Shots and thrown bows use the weapon's PoE base_damage (from ItemBases),
## plus Broadhead / local flat damage, before draw, gear, run and critical scaling.
func _shot_damage(rig, charge: float, plan: Dictionary, profile: Dictionary, run = null) -> float:
	var damage := 0.0
	var wep_base: float = float(run.weapon_base_damage("right")) if (run != null and is_instance_valid(run) and run.has_method("weapon_base_damage")) else 0.0
	if wep_base > 0.0 and is_instance_valid(rig):
		var power := 1.0 if CombatScript.Archer.crossbow_profile(rig.bow_index) else clampf(charge, 0.0, 1.0)
		var flat: float = rig.flat_bonus("flat_ranged") + float(plan.damage_add)
		damage = (wep_base + flat) * power * rig.ranged_scale()
	else:
		damage = CombatScript.bow_damage(rig, charge, float(plan.damage_add))
	var scale := float(plan.damage_scale) * float(profile.get("damage_mult", 1.0))
	if plan.crit: scale *= float(plan.crit_mult)
	return damage * scale

## A run body released a bow or a staff. Answers true when the run owned the
## shot; false leaves the campaign's own firing path to spend it.
func _bonus_run_for(actor) -> Variant:
	var run = player_for(actor)
	if run != null and is_instance_valid(run):
		return run
	if is_instance_valid(actor) and actor.has_method("bonus_run"):
		return actor.bonus_run()
	return null


func fire(actor, origin: Vector3, direction: Vector3, speed: float, charge: float) -> bool:
	var run = _bonus_run_for(actor)
	if run == null or not is_instance_valid(run):
		return false
	var is_copy := bool(actor.get("is_boy"))
	if not is_copy and run.is_downed():
		return true
	var plan: Dictionary = run.fire_plan(origin, direction, false, is_copy)
	if plan.is_empty():
		return false
	# The arena has no quiver: a run is fought with the weapon, not the campaign's
	# stock of shafts. `_spawn_runners` clears the body's ammo gate for the run and
	# `_close_run` hands the campaign's gate back.
	var rig = actor.rig
	var profile: Dictionary = run.active_profile()
	var primary := _shot_damage(rig, charge, plan, profile, run)
	if is_instance_valid(actor) and actor.has_meta(&"copy_damage_dealt_mult"):
		primary *= float(actor.get_meta(&"copy_damage_dealt_mult"))
	var shots := maxi(1, int(plan.get("shots", 1)))
	var split_shots := maxi(0, int(plan.get("split_shots", 0)))
	var arrow_split := maxi(0, int(plan.get("arrow_split", 0)))
	var split_end := 1 + split_shots
	var arrow_split_end := split_end + arrow_split
	var spread := deg_to_rad(float(plan.get("spread", 0.0)))
	# A split fan needs a fan: a bow with no spread of its own still looses its
	# extra shafts a couple of degrees apart, or they would fly as one arrow.
	if shots > 1:
		spread = maxf(spread, deg_to_rad(2.5))
	var crit := bool(plan.get("crit", false))
	var size := float(plan.get("size", 1.0))
	var travel := maxf(0.2, float(plan.get("speed", 1.0)))
	var fall := maxf(0.0, float(plan.get("drop", 1.0)))
	var warthog_shot := bool(plan.get("warthog", false))
	var wh_fire_share := float(plan.get("fire_share", 0.0)) if warthog_shot else 0.0
	var wh_fire_mult := (1.0 + maxf(0.0, float(run.engine.stat("fire_damage_mult")))) if warthog_shot else 1.0
	for index in shots:
		var angle := 0.0
		if shots > 1:
			angle = spread * (float(index) - float(shots - 1) * 0.5) * 0.5
		else:
			angle = _rng.randf_range(-spread, spread) * 0.5
		var shot_direction := direction.rotated(Vector3.UP, angle)
		# Scatter adds the last pair within the split budget, before fletching.
		var factor := 1.0
		if index >= split_end and index < arrow_split_end:
			factor = 0.25
		elif plan.scatter and index >= split_end - 2:
			factor = 0.4
		elif index > 0:
			factor = 0.5
		var damage := primary * factor * float(rig.last_arrow_damage_scale)
		if warthog_shot and wh_fire_share > 0.0:
			damage *= (1.0 - wh_fire_share) + wh_fire_share * wh_fire_mult
		var arrow := ArrowScript.new()
		arrow.source_id = int(actor.slot)
		arrow.shooter = actor
		if index == 0 and actor is WarbandBody:
			actor.tag_released_arrow(arrow)
		arrow.hit_mask = 1 | 2
		arrow.authoritative_damage = true
		arrow.heal_on_hit = rig.bow_heal_on_hit()
		arrow.crit = crit
		arrow.proc_coeff = float(plan.get("proc", 1.0))
		arrow.pierce_growth = run.engine.stat("pierce_growth")
		arrow.gravity_scale = fall
		arrow.damage_filter = run.damage_filter()
		arrow.bounces = int(plan.get("ricochet", 0))
		arrow.bounce_scale = run.engine.hop_scale()
		arrow.homing = float(plan.get("homing", 0.0))
		arrow.spiral = float(plan.get("spiral", 0.0))
		arrow.impact_scale = maxf(0.0, float(plan.get("knockback", 1.0))
			* float(profile.get("gore", 1.0)))
		arrow.homing_provider = Callable(self, "nearest_enemy")
		arrow.bounce_provider = Callable(self, "bounce_target")
		arrow.on_hit = run.hit_hook(profile, Elements.FIRE if warthog_shot else Elements.PHYSICAL,
			0.0, Elements.LIFE, 0.0, "ranged", actor)
		# A shaft that burns out without a body is the miss Hot Streak counts.
		if not is_copy and not arrow.impacted.is_connected(run.note_shot_impact):
			arrow.impacted.connect(run.note_shot_impact)
		world._arm_projectile(arrow, actor)
		world.add_child(arrow)
		if absf(size - 1.0) > 0.001:
			arrow.scale = Vector3.ONE * size
		# `launch` owns the pierce budget (it resets it from its own argument), so
		# the profile's pierce is handed there rather than written before it.
		arrow.launch(origin, shot_direction, speed * travel, damage,
			world._projectile_exclude(actor), rig.last_arrow_visual_origin,
			int(plan.get("pierce", 0)))
		world._keep_projectile(arrow)
	if warthog_shot and not is_copy and actor.has_method("apply_recoil_impulse"):
		var impulse := WarthogRecoil.shot_recoil_vector(direction, shots)
		actor.apply_recoil_impulse(impulse)
		WarthogRecoil.spawn_afterburner_fx(stage if is_instance_valid(stage) else world, origin, direction, shots > 1)
		_broadcast_fx("warthog_recoil", origin, [origin + direction * 2.0], {}, {"strong": shots > 1})
	if not is_copy and run.has_method("proc_spectral_orbit"):
		run.proc_spectral_orbit(shots)
	if shots > 1 or bool(plan.get("scatter", false)):
		ProcFx.flare(stage, origin, Color(0.85, 0.9, 1.0), 0.2)
		CombatReceipts.record_fx("flare", origin, [Color(0.85, 0.9, 1.0), 0.2])
	return true


## Full-Auto Mag Dump rotary-cannon arrow (20 arrows in 0.5s with near-zero gravity).
func fire_warthog_mag_arrow(actor, run, aim_point: Vector3, shot_index: int = 1) -> bool:
	if _client or not is_instance_valid(actor) or not is_instance_valid(run) or not is_instance_valid(world):
		return false
	if run.is_downed():
		return false
	var rig = actor.rig
	if not is_instance_valid(rig):
		return false
	var origin: Vector3 = rig.get_arrow_origin()
	if not origin.is_finite():
		origin = actor.global_position + Vector3.UP * 1.35
	var dir := aim_point - origin
	if dir.length_squared() < 0.001:
		dir = -rig.global_basis.z
	dir = dir.normalized()
	# Tight A-10 rotary-cannon spread (+/- 3.5 deg)
	var yaw_jit := deg_to_rad(_rng.randf_range(-3.5, 3.5))
	var pitch_jit := deg_to_rad(_rng.randf_range(-2.2, 2.2))
	var right_axis := dir.cross(Vector3.UP)
	if right_axis.length_squared() < 0.001:
		right_axis = Vector3.RIGHT
	var shot_dir := dir.rotated(Vector3.UP, yaw_jit).rotated(right_axis.normalized(), pitch_jit).normalized()
	var plan: Dictionary = run.fire_plan(origin, shot_dir, false, true)
	if plan.is_empty():
		return false
	var profile: Dictionary = run.active_profile()
	var primary := _shot_damage(rig, 1.0, plan, profile, run) * 0.56
	var wh_fire_share := 0.45
	var wh_fire_mult := 1.0 + maxf(0.0, float(run.engine.stat("fire_damage_mult")))
	var damage := primary * ((1.0 - wh_fire_share) + wh_fire_share * wh_fire_mult)
	var travel := maxf(0.4, float(plan.get("speed", 1.0))) * 1.18
	var base_speed := float(rig.bow_speed()) if rig.has_method("bow_speed") else 78.0
	var arrow := ArrowScript.new()
	arrow.source_id = int(actor.slot)
	arrow.shooter = actor
	arrow.hit_mask = 1 | 2
	arrow.authoritative_damage = true
	arrow.heal_on_hit = rig.bow_heal_on_hit()
	arrow.crit = bool(plan.get("crit", false))
	arrow.proc_coeff = float(plan.get("proc", 1.0)) * 0.65
	arrow.pierce_growth = run.engine.stat("pierce_growth")
	arrow.gravity_scale = maxf(0.0, float(plan.get("drop", 1.0)) * 0.45)
	arrow.damage_filter = run.damage_filter()
	arrow.bounces = int(plan.get("ricochet", 0))
	arrow.bounce_scale = run.engine.hop_scale()
	arrow.homing = float(plan.get("homing", 0.0))
	arrow.spiral = float(plan.get("spiral", 0.0))
	arrow.impact_scale = maxf(0.0, float(plan.get("knockback", 1.0)) * float(profile.get("gore", 1.0)))
	arrow.homing_provider = Callable(self, "nearest_enemy")
	arrow.bounce_provider = Callable(self, "bounce_target")
	arrow.on_hit = run.hit_hook(profile, Elements.FIRE, 0.0, Elements.LIFE, 0.0, "ranged", actor)
	world._arm_projectile(arrow, actor)
	world.add_child(arrow)
	arrow.launch(origin, shot_dir, base_speed * travel, damage,
		world._projectile_exclude(actor), origin, int(plan.get("pierce", 0)))
	world._keep_projectile(arrow)
	# Apply rapid rotary-cannon backward recoil on every mag-dump arrow!
	if actor.has_method("apply_recoil_impulse"):
		actor.apply_recoil_impulse(WarthogRecoil.shot_recoil_vector(shot_dir, 1, WarthogRecoil.MAG_DUMP_ARROW_RECOIL))
	if run.has_method("proc_spectral_orbit"):
		run.proc_spectral_orbit(1)
	if shot_index % 3 == 1:
		var fx_host: Node3D = stage if is_instance_valid(stage) else world
		WarthogRecoil.spawn_afterburner_fx(fx_host, origin, shot_dir, shot_index == 1)
		_broadcast_fx("warthog_recoil", origin, [origin + shot_dir * 2.0], {}, {"strong": shot_index == 1})
	return true


## Each slot spends one of its own charges for the entire volley.
func spend_skill(run, secondary: bool) -> bool:
	if not run.spend_throw(secondary):
		_notice_peer(int(run.peer_id), "Skill recharging.", 1.5)
		return false
	if int(run.active_profile().get("throw_charges", 0)) > 0:
		_publish_inventory(run)
	return true


## Active hotkey slot spend (rmb, f, g, 1..4) with per-slot cooldowns scaled by haste.
func spend_skill_slot(run, slot_key: String, id: String, combat_paid := false) -> bool:
	if not is_instance_valid(run) or run.is_downed() or id.is_empty():
		return false
	if run_active and not combat_paid and not run.is_skill_unlocked(id):
		return false
	var secondary := slot_key == "g"
	var body_combat = run.body.combat if is_instance_valid(run.body) else null
	if combat_paid and slot_key in ["f", "g"]:
		if is_instance_valid(body_combat):
			run.slot_cooldowns[slot_key] = float(body_combat.skill_cooldown(secondary))
		return true
	var left := float(run.slot_cooldowns.get(slot_key, 0.0))
	if slot_key in ["f", "g"] and is_instance_valid(body_combat):
		left = maxf(left, float(body_combat.skill_cooldown(secondary)))
	if left > 0.0001:
		if slot_key != "rmb":
			_notice_peer(int(run.peer_id), "Skill recharging.", 1.0)
		return false
	var rank := maxi(SkillRules.level(run.body), int(run.effective_skill_level(id)))
	var cd := float(run.effective_skill_cooldown(id, rank, 0.18))
	run.slot_cooldowns[slot_key] = cd
	if slot_key in ["f", "g"] and is_instance_valid(body_combat):
		body_combat.set_skill_cooldown(secondary, cd)
	return true


## Price one release, including its crit, before making any extra copies.
## Throwing never nocks spare arrows or emits a swing's crescent.
func throw_weapon(actor, origin: Vector3, direction: Vector3, speed: float,
		_charge: float, weapon: String, weapon_index: int, secondary := false) -> bool:
	var run = _bonus_run_for(actor)
	if run == null or not is_instance_valid(run):
		return false
	var is_copy := bool(actor.get("is_boy"))
	if not is_copy and run.is_downed():
		return true
	var profile: Dictionary = run.active_profile()
	if not is_copy and not spend_skill(run, secondary): return true
	var damage: float
	var plan: Dictionary
	if weapon == "bow":
		plan = run.fire_plan(origin, direction, true, is_copy)
		damage = _shot_damage(actor.rig, 1.0, plan, profile, run) * CombatScript.THROW_DAMAGE
	else:
		plan = run.melee_swing(direction, "right", true, is_copy)
		var wep_base: float = float(run.weapon_base_damage("right")) if run.has_method("weapon_base_damage") else 0.0
		if wep_base > 0.0 and is_instance_valid(actor.rig):
			var flat: float = actor.rig.flat_bonus("flat_melee") + float(plan.get("damage_add", 0.0))
			damage = (wep_base + flat) * actor.rig.melee_scale() * CombatScript.THROW_DAMAGE * float(plan.damage_scale)
		else:
			damage = CombatScript.throw_damage(actor.rig) * float(plan.damage_scale)
	damage *= 1.0 + run.engine.stat("throw_damage_mult")
	var throw_rank := maxi(SkillRules.level(actor), int(run.effective_skill_level("throw")))
	damage *= 1.0 + 0.10 * float(maxi(0, throw_rank - 1))
	var count: int = run.engine.throw_count()
	for index in count:
		# Keep the primary on the reticle and give only it the guest's prediction.
		var heading := direction if index == 0 else direction.rotated(Vector3.UP, deg_to_rad(-5.0 if index == 1 else 5.0))
		_launch_throw(run, origin, heading, speed, damage, weapon, weapon_index, plan, profile, actor)
	return true


## Melee Cleave Splash: damages all surrounding enemies within radius for
## `splash_damage` (scales with ability radius). The melee swing itself carries
## the visual feedback — no extra AoE ring/dome overlay.
func melee_cleave_splash(run, struck: Node3D, at: Vector3, splash_damage: float) -> int:
	if _client or run == null or not is_instance_valid(run) or not is_instance_valid(run.body):
		return 0
	if splash_damage <= 0.0 or not is_instance_valid(stage):
		return 0
	var radius: float = 3.0 * (1.0 + maxf(0.0, float(run.engine.stat("ability_radius"))))
	var hits := 0
	var source_slot := int(run.body.get("slot"))
	for mob in _mobs:
		if mob == struck or not is_instance_valid(mob) or not (mob is Node3D):
			continue
		if not _flag(mob, "alive", true) or _flag(mob, "replica", false):
			continue
		if (mob as Node3D).global_position.distance_to(at) > radius:
			continue
		if mob.has_method("take_damage"):
			var paid := splash_damage * Elements.multiplier(mob, Elements.PHYSICAL, run.body)
			mob.take_damage(paid, source_slot, false)
			hits += 1
			if mob.get("alive") == false:
				run.proc_hit(mob, true, paid)
	return hits


## Shield Block Thorns: blocking a melee or ranged blow with a shield erupts a
## steel retaliation shockwave damaging nearby enemies (and the attacker if close).
func shield_block_thorns(run, thorns_damage: float, attacker = null) -> int:
	if _client or run == null or not is_instance_valid(run) or not is_instance_valid(run.body):
		return 0
	if thorns_damage <= 0.0 or not is_instance_valid(stage):
		return 0
	var at: Vector3 = run.body.global_position
	var radius: float = 3.5 * (1.0 + maxf(0.0, float(run.engine.stat("ability_radius"))))
	var hits := 0
	var seen := {}
	var source_slot := int(run.body.get("slot"))
	for mob in _mobs.duplicate():
		if not is_instance_valid(mob) or not (mob is Node3D):
			continue
		if not _flag(mob, "alive", true) or _flag(mob, "replica", false):
			continue
		if (mob as Node3D).global_position.distance_to(at) > radius:
			continue
		if mob.has_method("take_damage"):
			seen[mob.get_instance_id()] = true
			var paid := thorns_damage * Elements.multiplier(mob, Elements.PHYSICAL, run.body)
			mob.take_damage(paid, source_slot, false)
			hits += 1
			if is_instance_valid(mob) and mob.get("alive") == false:
				run.proc_hit(mob, true, paid)
	if is_instance_valid(attacker) and attacker is Node3D and not seen.has(attacker.get_instance_id()) \
			and attacker != run.body and _flag(attacker, "alive", true) and not _flag(attacker, "replica", false) \
			and attacker.has_method("take_damage") and (attacker as Node3D).global_position.distance_to(at) <= maxf(radius, 4.8):
		var paid_a := thorns_damage * Elements.multiplier(attacker, Elements.PHYSICAL, run.body)
		attacker.take_damage(paid_a, source_slot, false)
		hits += 1
		if is_instance_valid(attacker) and attacker.get("alive") == false:
			run.proc_hit(attacker, true, paid_a)
	ProcFx.ring(stage, at, Color("94ccff"), radius)
	return hits


## Overheat supernova detonation: huge fire AoE around the player scaling with
## AoE radius & fire damage, outward knockback, burn application, kill credit,
## and multi-layered supernova visuals broadcast to all peers.
func overheat_explosion(run, base_damage: float, base_radius: float = 8.5) -> int:
	if _client or run == null or not is_instance_valid(run) or not is_instance_valid(run.body):
		return 0
	if base_damage <= 0.0 or not is_instance_valid(stage):
		return 0
	var at: Vector3 = run.body.global_position
	var floor_at := _ground(at)
	var radius: float = maxf(3.0, base_radius) * (1.0 + maxf(0.0, float(run.engine.stat("ability_radius"))))
	var hits := 0
	var source_slot := int(run.body.get("slot"))
	for mob in _mobs.duplicate():
		if not is_instance_valid(mob) or not (mob is Node3D):
			continue
		if not _flag(mob, "alive", true) or _flag(mob, "replica", false):
			continue
		var diff: Vector3 = (mob as Node3D).global_position - at
		if Vector2(diff.x, diff.z).length() > radius or absf(diff.y) > maxf(4.0, radius * 0.6):
			continue
		if mob.has_method("take_damage"):
			var amount := base_damage * Elements.multiplier(mob, Elements.FIRE, run.body)
			if mob.has_method("note_attacker"):
				mob.note_attacker(run.body)
			var before: float = float(mob.get("health"))
			mob.take_damage(amount, source_slot, false)
			if not is_instance_valid(mob):
				hits += 1
				continue
			var paid := clampf(before - float(mob.get("health")), 0.0, before)
			if paid > 0.0:
				hits += 1
				run.skill_hit(mob, paid, Elements.FIRE, false, false)
			if mob.get("alive") == true and mob is CharacterBody3D \
					and mob.get("boss") != true and mob.get("matriarch") != true:
				var away := Vector3(diff.x, 0.0, diff.z)
				var push_dir := away.normalized() if away.length_squared() > 0.001 else Vector3.FORWARD
				(mob as CharacterBody3D).velocity += push_dir * 9.5 + Vector3.UP * 2.8
	ProcFx.overheat_explosion(stage, floor_at, radius)
	Sfx.play("cinder_land", at + Vector3.UP * 1.2)
	Sfx.play("ember_fold", at + Vector3.UP * 1.2)
	_broadcast_fx("overheat", floor_at, [], {}, {"radius": radius})
	return hits


## Launch a rolling Screaming Meatball Katamari bowling ball along `aim_point`,
## flattening every enemy in a straight line before detonating into bone shrapnel.
func yeet_meatball_boulder(run, aim_point: Vector3, payload: Dictionary,
		weapon_dmg: float, ability_radius_bonus: float = 0.0, bone_shrapnel_rank: int = 0) -> Node3D:
	if _client or run == null or not is_instance_valid(run) or not is_instance_valid(run.body):
		return null
	var host: Node3D = stage if is_instance_valid(stage) else world
	if not is_instance_valid(host):
		return null
	var boulder: Node3D = ScreamingMeatball.launch_boulder(
		host, run.body, run, self, aim_point, payload, weapon_dmg,
		ability_radius_bonus, bone_shrapnel_rank, false)
	if boulder != null:
		_broadcast_fx("meatball_yeet", boulder.global_position, [aim_point], {},
			{"count": int(payload.get("count", 1)), "radius": ability_radius_bonus, "rank": bone_shrapnel_rank})
	return boulder


## Axe implicit proc: hurl the equipped axe at a random nearby opponent using the
## Throw skill's damage, rank scaling, copies, and coatings without consuming F cooldown.
func proc_axe_throw(run, struck: Node3D, actor_override = null) -> bool:
	if run == null or not is_instance_valid(run) or run.is_downed() or _client:
		return false
	var actor = actor_override if is_instance_valid(actor_override) else run.body
	if not is_instance_valid(actor) or not is_instance_valid(actor.rig) or not is_instance_valid(world):
		return false
	var enemy: Node3D = random_nearby_enemy(actor.global_position, struck, run.engine.rng)
	if enemy == null:
		return false
	var aim: Vector3 = enemy.get_aim_position() if enemy.has_method("get_aim_position") \
		else enemy.global_position + Vector3.UP
	return launch_throw_aimed(run, aim, actor)


## Launch the Throw skill projectile aimed at `aim` (shared by hotkey slots 1..4/RMB and axe procs).
func launch_throw_aimed(run, aim: Vector3, actor_override = null) -> bool:
	if run == null or not is_instance_valid(run) or run.is_downed() or _client:
		return false
	var actor = actor_override if is_instance_valid(actor_override) else run.body
	if not is_instance_valid(actor) or not is_instance_valid(actor.rig) or not is_instance_valid(world):
		return false
	var is_copy := bool(actor.get("is_boy"))
	var origin: Vector3 = actor.rig.get_throw_origin()
	var direction := origin.direction_to(aim)
	if direction.is_zero_approx():
		return false
	var profile: Dictionary = run.active_profile()
	var plan: Dictionary = run.melee_swing(direction, "right", true, is_copy)
	var damage: float = CombatScript.throw_damage(actor.rig) * float(plan.damage_scale)
	damage *= 1.0 + run.engine.stat("throw_damage_mult")
	var throw_rank := maxi(SkillRules.level(actor), int(run.effective_skill_level("throw")))
	damage *= 1.0 + 0.10 * float(maxi(0, throw_rank - 1))
	var speed: float = actor.rig.throw_speed()
	var weapon: String = actor.rig.throw_weapon_name()
	var weapon_index: int = actor.rig.throw_weapon_index()
	var count: int = run.engine.throw_count()
	for index in count:
		var heading := direction if index == 0 else direction.rotated(Vector3.UP, deg_to_rad(-5.0 if index == 1 else 5.0))
		_launch_throw(run, origin, heading, speed, damage, weapon, weapon_index, plan, profile, actor)
	return true


## Pick a random living nearby enemy within `max_range` metres. Prefers other
## nearby foes over the melee victim so thrown axes fan across packs, falling
## back to the victim when fighting solo.
func random_nearby_enemy(at: Vector3, struck: Node3D, rng: RandomNumberGenerator = null,
		max_range: float = 14.0) -> Node3D:
	var others: Array[Node3D] = []
	var fallback: Node3D = null
	var min_sq := 0.2 * 0.2
	var max_sq := max_range * max_range
	for mob in _mobs:
		if not is_instance_valid(mob) or not (mob is Node3D):
			continue
		if not _flag(mob, "alive", true) or _flag(mob, "replica", false):
			continue
		var dist_sq := (mob as Node3D).global_position.distance_squared_to(at)
		if dist_sq <= min_sq or dist_sq > max_sq:
			continue
		if mob == struck:
			fallback = mob as Node3D
		else:
			others.append(mob as Node3D)
	if not others.is_empty():
		var idx := rng.randi_range(0, others.size() - 1) if rng != null else randi_range(0, others.size() - 1)
		return others[idx]
	return fallback


func _launch_throw(run, origin: Vector3, direction: Vector3, speed: float, damage: float,
		weapon: String, weapon_index: int, plan: Dictionary, profile: Dictionary, actor_override = null) -> void:
	var actor = actor_override if is_instance_valid(actor_override) else run.body
	var is_copy := bool(actor.get("is_boy"))
	var thrown := ThrownScript.new()
	thrown.equip(actor, weapon, weapon_index)
	if not is_copy and "pending_shot_seq" in actor and int(actor.pending_shot_seq) > 0:
		thrown.shot_seq = int(actor.pending_shot_seq)
		thrown.shooter_peer = int(actor.peer_id) if "peer_id" in actor else 1
		actor.pending_shot_seq = 0
	thrown.hit_mask = 1 | 2 | 4
	thrown.authoritative_damage = true
	thrown.crit = plan.crit
	thrown.proc_coeff = float(profile.get("proc", 1.0)) * run.proc_multiplier()
	thrown.gore_mult = float(profile.get("gore", 1.0))
	thrown.impact_scale = maxf(0.0, float(profile.get("knockback", 1.0))
		* run.engine.knockback_multiplier())
	thrown.gravity_scale = 1.35 if str(profile.get("archetype", "")) in [
		"throwing_axe", "javelin"] else 1.0
	thrown.on_hit = run.hit_hook(profile, Elements.PHYSICAL, 0.0, Elements.LIFE, float(plan.get("wound_share", 0.0)), "throw", actor)
	thrown.on_splash = run.throw_splash.bind(_floor_serial)
	thrown.damage_filter = run.damage_filter()
	if not is_copy and weapon == "bow": thrown.impacted.connect(run.note_shot_impact)
	world._arm_projectile(thrown, actor)
	world.add_child(thrown)
	thrown.piece_id = ""
	thrown.launch(origin, direction, speed, damage, world._projectile_exclude(actor))
	world._keep_projectile(thrown)


## The nearest hostile a homing shot may turn toward: alive, not a replica and
## not already pierced.
func nearest_enemy(from: Vector3, exclude: Dictionary = {}) -> Node3D:
	var best: Node3D = null
	var best_distance := 30.0
	for mob in _mobs:
		if not is_instance_valid(mob) or not (mob is Node3D):
			continue
		if not _flag(mob, "alive", true) or _flag(mob, "replica", false):
			continue
		if exclude.has((mob as Node).get_instance_id()):
			continue
		var distance := (mob as Node3D).global_position.distance_to(from)
		if distance <= best_distance:
			best_distance = distance
			best = mob
	return best


## The melee victim is a fallback, not a distance threshold: even a closer
## enemy takes priority over hitting the same one again.
func reflex_throw_target(at: Vector3, struck: Node3D) -> Node3D:
	var farthest: Node3D
	var fallback: Node3D
	var best_sq := 0.3 * 0.3
	for mob in _mobs:
		if not is_instance_valid(mob) or not mob is Node3D:
			continue
		var distance_sq := (mob as Node3D).global_position.distance_squared_to(at)
		if distance_sq <= best_sq or distance_sq > 12.0 * 12.0:
			continue
		if not _flag(mob, "alive", true) or _flag(mob, "replica"):
			continue
		if mob == struck:
			fallback = mob
		else:
			farthest = mob
			best_sq = distance_sq
	return farthest if farthest != null else fallback


## A ricochet's next body: inside `reach` of the impact and not already struck.
func bounce_target(at: Vector3, taken: Dictionary = {}, reach: float = 12.0) -> Node3D:
	var best: Node3D = null
	var best_distance := reach
	for mob in _mobs:
		if not is_instance_valid(mob) or not (mob is Node3D):
			continue
		if not _flag(mob, "alive", true) or _flag(mob, "replica", false):
			continue
		if taken.has((mob as Node).get_instance_id()):
			continue
		var distance := (mob as Node3D).global_position.distance_to(at)
		if distance <= best_distance and distance > 0.3:
			best_distance = distance
			best = mob
	return best


# --- effects ---------------------------------------------------------------

## The proc engine's decisions become things in the world here. Host only: a
## guest's own effects arrive as the host's `fx` broadcast.
##
## Every branch that lands in the world also draws its own consequence, in the
## colour of the row that fired it (`_proc_colour`). The kinds are deliberately
## not interchangeable: a splash gouts, a spike rises, a whirlwind turns, a blast
## is a pressure front. A host and a guest run the same art for the same kind, so
## a peer that misses the event loses one flash and nothing else.
func execute_effect(run, effect: Dictionary) -> void:
	if run == null or not is_instance_valid(run) or effect.is_empty():
		return
	var at := _body_point(run)
	match str(effect.get("kind", "")):
		"heal":
			var healed: float = float(effect.get("amount", 0.0))
			run.heal(healed)
			ProcFx.heal_motes(world, at, _proc_colour(effect, ProcFx.HEAL),
				clampf(healed * 0.2, 0.3, 3.0))
			_broadcast_fx("heal", at, [], effect, {"power": healed})
		"currency":
			# A negative amount is the price a greed row charges for a landed
			# blow: it leaves the shared purse, it is not awarded backwards.
			var amount := float(effect.get("amount", 0.0))
			if amount < 0.0:
				amount = -mini(gold(), roundi(-amount))
				_spend_gold(int(-amount), true)
			else:
				amount = _earn_gold(amount, run, GoldReceipt.CONTACT)
			if amount == 0:
				return
			ProcFx.gold_glints(world, at, _proc_colour(effect, ProcFx.GOLD),
				clampf(absf(amount) * 0.2, 0.3, 3.0))
			_broadcast_fx("gold", at, [], effect, {"power": amount})
		"kill_credit":
			pass
		"arc":
			_spawn_arc(run, effect)
		"nova":
			_spawn_nova(run, effect)
		"chain":
			_spawn_chain(run, effect)
		"bomb":
			_spawn_bomb(run, effect)
		"shockwave":
			_spawn_shockwave(run, effect)
		"blast", "spike", "splash":
			_blast(run, effect, str(effect.get("kind", "blast")))
		"element_burst":
			_element_burst(run, effect)
		"zone":
			_open_zone(run, effect)
		"drop_card":
			_drop_card(run, effect)
		"level_up":
			_level_up(run, effect)
		"wound":
			run.defer_wound(effect.get("target"), float(effect.get("damage", 0.0)))
			var wound_at := _point_of(effect, at)
			ProcFx.wound_sear(world, wound_at, _proc_colour(effect, ProcFx.BLOOD))
			_broadcast_fx("wound", wound_at, [], effect)
		"affliction":
			elements.apply(effect.target, effect.element, effect.damage, run.body.slot, run)
		"bleed":
			# Bloodletting and its kin add a stronger, three-second wound.
			if is_instance_valid(effect.target) and effect.target.alive:
				elements.apply(effect.target, Elements.PHYSICAL, effect.damage, run.body.slot, run, effect.damage, effect.seconds)
				var wound_at: Vector3 = effect.target.global_position
				ProcFx.bleed_drip(stage, wound_at, effect.seconds, _proc_colour(effect, ProcFx.BLOOD))
				_broadcast_fx("bleed", wound_at, [], effect, {"seconds": effect.seconds})
		"whirlwind":
			_blast(run, effect, "whirlwind")


## The body a run's own effects are centred on: chest height, so a mote, a coin
## and a pillar all leave from the figure rather than from its boots.
func _body_point(run) -> Vector3:
	if run != null and is_instance_valid(run) and run.body != null \
			and is_instance_valid(run.body):
		return run.body.global_position + Vector3.UP * 1.1
	return stage.global_position if is_instance_valid(stage) else Vector3.ZERO


## Where an effect happened: the feet of the victim it named when it has one (a
## wound opens on the body that took it), otherwise the fallback the caller already
## resolved. Floor art starts on the floor.
func _point_of(effect: Dictionary, fallback: Vector3) -> Vector3:
	var target = effect.get("target")
	if target != null and is_instance_valid(target) and target is Node3D:
		return (target as Node3D).global_position
	return effect.get("position", fallback)


## The same point dropped onto the island's own floor. A shot's impact sits on the
## chest of the body it hit, and a pool, a thorn ring or a vortex drawn there would
## hang in the air - the damage volume is a cylinder, so its art is a ground
## area even when the blow landed high.
func _ground(at: Vector3) -> Vector3:
	if not is_instance_valid(stage):
		return at
	var support := ProcFx.floor_support(stage, at)
	return support.get("position", at)


## The colour a proc's art is drawn in: the effect kind's own hue, pulled toward
## the rarity of the row that fired it. Two players carrying Arrow Nova and
## Chain Lightning see different ribbons from the same hit, which is the whole
## point of naming the row on the request; a request with no row keeps the hue.
func _proc_colour(effect: Dictionary, base: Color) -> Color:
	var mod := str(effect.get("mod", ""))
	if mod.is_empty():
		return base
	var rarity := Mods.rarity_of(mod)
	var tint: Color = Mods.RARITY_COLOUR.get(rarity, base)
	return base.lerp(tint, 0.45)


## Unlike splash, these start from flat damage or the corpse's maximum HP,
## never the killing hit. Only paid hits spread a dose; they aren't attacks.
func _element_burst(run, effect: Dictionary) -> void:
	if fortune_field(run, effect.target, true) < 0: return
	var at: Vector3 = effect.target.global_position
	var element: String = effect.element
	var radius: float = effect.radius
	var damage: float = effect.damage * run.damage_multiplier()
	var points: Array[Vector3] = []
	# Defeat removes a mob synchronously and may book another kill.
	for mob in _mobs.duplicate():
		if fortune_field(run, mob) < 0 or _flag(mob, "replica"): continue
		if at.distance_squared_to(mob.global_position) > radius * radius: continue
		if mob.has_method("note_attacker"): mob.note_attacker(run.body)
		var before: float = mob.health
		var amount: float = damage * run.proximity_multiplier(mob.global_position) \
			* Elements.multiplier(mob, element, run.body)
		mob.take_damage(amount, run.body.slot, false)
		var paid: float = before - mob.health
		if paid <= 0.0: continue
		if element == Elements.NATURE:
			points.append(mob.get_aim_position() if mob.has_method("get_aim_position") else mob.global_position)
		if mob.alive:
			elements.apply(mob, element, paid, run.body.slot, run)
		else:
			run.proc_hit(mob, true, paid)
	var floor_at := _ground(at)
	ProcFx.element_burst(stage, floor_at, radius, element, points)
	_broadcast_fx("element_burst", floor_at, points, effect, {"radius": radius,
		"element": element, "seed": run_seed, "field": _floor_serial})


## One blow's spill: everything alive inside `radius` pays `damage`, never the
## body the blow already landed on. The `visual` names which art the consequence
## wears - a pressure front for a blast, a gout for splash damage, a ring of thorns
## for a spike, a spiral for a whirlwind - because four rows firing the same maths
## must never read as the same upgrade.
func _blast(run, effect: Dictionary, visual: String) -> void:
	var at: Vector3 = effect.get("position", run.body.global_position if run.body != null else Vector3.ZERO)
	var radius: float = maxf(0.5, float(effect.get("radius", 3.0)))
	var damage: float = float(effect.get("damage", 0.0))
	if damage <= 0.0:
		return
	var skip = effect.get("target")
	var source := int(run.body.slot) if run.body != null else -1
	var hit := false
	for mob in _mobs.duplicate():
		if not is_instance_valid(mob) or not (mob is Node3D):
			continue
		if mob == skip or not _flag(mob, "alive", true):
			continue
		if (mob as Node3D).global_position.distance_to(at) > radius:
			continue
		if mob.has_method("take_damage"):
			var amount := damage * Elements.exposure(mob, Elements.PHYSICAL)
			mob.take_damage(amount, source, false)
			hit = true
			if _flag(mob, "alive", true) == false:
				run.proc_hit(mob, true, amount)
	if not hit:
		return
	var colour := _proc_colour(effect, ProcFx.SPARK)
	var floor_at := _ground(at)
	# A crit burst is splash maths with a different promise: the star is the crit
	# itself, and the pressure front is only its wake.
	if str(effect.get("mod", "")) == "crit_blast":
		ProcFx.crit_star(world, at + Vector3.UP * 1.0, colour)
		ProcFx.blast_front(world, floor_at, radius, colour)
		_broadcast_fx("crit", at, [], effect, {"radius": radius, "floor": floor_at})
		return
	match visual:
		"spike":
			ProcFx.spike_ring(world, floor_at, radius, colour)
		"splash":
			ProcFx.splash_gout(world, floor_at, radius, colour)
		"whirlwind":
			# Melee swing carries the feedback; skip clunky AoE vortex overlay on hit.
			return
		_:
			ProcFx.blast_front(world, floor_at, radius, colour)
	_broadcast_fx(visual, floor_at, [], effect, {"radius": radius})


## A standing field: a shot's own aura. One entry, ticked at four a second, and
## it costs a dictionary rather than a node with an Area3D on it. The field's own
## art is a `proc_aura.gd` node that pulses for exactly the field's duration, so
## the light a player sees is the volume they are standing in.
func _open_zone(run, effect: Dictionary) -> void:
	var duration: float = maxf(0.1, float(effect.get("duration", 3.0)))
	var per_tick: float = float(effect.get("damage", 0.0)) * 0.25 * (1.0 + run.engine.stat("dot_damage_mult"))
	if per_tick <= 0.0:
		return
	var at: Vector3 = effect.get("position", run.body.global_position if run.body != null else Vector3.ZERO)
	var radius := float(effect.get("radius", 2.5))
	var floor_at := _ground(at)
	_zones.append({"position": at, "radius": radius,
		"per_tick": per_tick, "left": duration, "clock": 0.0,
		"source": int(run.body.slot) if run.body != null else -1, "run": run})
	ProcFx.zone_field(stage, floor_at, radius, duration,
		_proc_colour(effect, ProcFx.HEAL))
	_broadcast_fx("zone", floor_at, [], effect,
		{"radius": radius, "seconds": duration})


func _tick_zones(delta: float) -> void:
	if _zones.is_empty():
		return
	var keep: Array = []
	for entry in _zones:
		var zone: Dictionary = entry
		var left := float(zone.get("left", 0.0)) - delta
		var clock := float(zone.get("clock", 0.0)) + delta
		if left <= 0.0:
			continue
		if clock >= 0.25:
			clock = 0.0
			var at: Vector3 = zone.get("position", Vector3.ZERO)
			var radius: float = float(zone.get("radius", 2.5))
			var amount: float = float(zone.get("per_tick", 0.0))
			var source := int(zone.get("source", -1))
			var run = zone.get("run")
			if bool(zone.get("hostile", false)):
				for b in _standing_bodies():
					if not is_instance_valid(b) or not (b is Node3D):
						continue
					if (b as Node3D).global_position.distance_to(at) <= radius and b.has_method("take_damage"):
						b.take_damage(amount, -1, false)
			else:
				for mob in _mobs.duplicate():
					if not is_instance_valid(mob) or not (mob is Node3D):
						continue
					if not _flag(mob, "alive", true):
						continue
					if (mob as Node3D).global_position.distance_to(at) > radius:
						continue
					if mob.has_method("take_damage"):
						var tick := amount * Elements.exposure(mob, Elements.NATURE)
						mob.take_damage(tick, source, false)
						if run != null and _flag(mob, "alive", true) == false:
							run.proc_hit(mob, true, tick)
		zone["left"] = left
		zone["clock"] = clock
		keep.append(zone)
	_zones = keep


## Legacy proc-drop hook redirected to a pure gold/supply/gear cache (never cards).
func _drop_card(_run, effect: Dictionary) -> void:
	_spawn_wild_chest(effect.get("position", Vector3.ZERO))


## A free rank can never silently increase an obligation or level itself.
func _level_up(run, effect: Dictionary) -> void:
	var rows: Array[String] = []
	var tags: Array = run.carrier_tags()
	for id in run.engine.stacks:
		if id == "level_up" or Mods.rarity_of(id) == Mods.RARITY_GREED:
			continue
		if not run.mod_at_cap(id) and Mods.row_fits_carrier(id, tags):
			rows.append(str(id))
	var skills: Array[String] = run.trainable_abilities()
	if rows.is_empty() and skills.is_empty():
		return
	var index := _rng.randi_range(0, rows.size() + skills.size() - 1)
	var skill := index >= rows.size()
	var id := skills[index - rows.size()] if skill else rows[index]
	var raised: bool = run.gain_ability(id) if skill else run.take_mod(id).ok
	if raised:
		_publish_inventory(run)
		_notice_peer(int(run.peer_id), "LEVEL UP  ·  %s" % (AbilityRules.by_id(id).name if skill else Mods.name_of(id)), 4.0)
		# The row that raises other rows gets the tallest read in the file: a
		# column of gold out of the body, so the whole party sees who grew.
		var at := _body_point(run) - Vector3.UP * 1.1
		ProcFx.level_pillar(world, at, _proc_colour(effect, ProcFx.GOLD))
		_broadcast_fx("level_up", at, [], effect)


## A chest dropped by the wave rather than paid by the level: Bonus Chests' and
## Care Package's payout, laid where the body fell. One box a soul, like every other
## chest a level stands - an owner-less cache was the one box in the game two players
## could both open, and its rule (spent only once every soul at the party had taken
## its look) left it standing on every screen after the first soul was paid, which
## reads as a chest that never goes. A soul that is not inside a body is not owed
## one: it has no hands to open it with.
func _spawn_wild_chest(at: Vector3) -> void:
	var souls := player_peers()
	if souls.is_empty():
		souls.append(local_peer())
	var ground := Vector3(at.x, stage.global_position.y, at.z)
	var count := souls.size()
	var placed := 0
	for peer in souls:
		# A party's caches stand a step apart, so two bodies at the fall do not
		# press each other's box by accident.
		var spot := ground
		if count > 1:
			var angle := TAU * float(placed) / float(count)
			spot = Vector3(ground.x + cos(angle) * 1.3, ground.y, ground.z + sin(angle) * 1.3)
		placed += 1
		var wild_gear := _rng.randf() < 0.55
		var payload := {
			"payout": Mods.PAYOUT_GEAR if wild_gear else Mods.PAYOUT_HOARD,
			"tier": Mods.RARITY_UNCOMMON if stage_index >= 1 else Mods.RARITY_COMMON,
			"style": "mini", "level": level,
			"owner": int(peer), "owner_name": _peer_name(int(peer)),
			"owner_colour": _peer_colour(int(peer)),
			"label": "FALLEN CACHE" if wild_gear else "GOLD & SUPPLY CACHE",
		}
		if wild_gear:
			var gear := _gear_offers(int(peer), str(payload.tier), false)
			payload["offer_kind"] = "gear"
			payload["gear"] = gear
			payload["offers"] = {int(peer): gear.keys()}
		var chest = _spawn_prop("chest", spot, payload)
		if chest != null:
			if payload.has("offers"):
				draft_offers[int(chest.get_meta("serial"))] = payload["offers"]
			_broadcast_prop(chest, "chest", payload)
	_status("A CHEST FALLS  ·  the dead pay out", 3.0)


## A greed row's price in gold: it leaves the shared purse, and the plate reads
## the new total rather than a delta.
func _spend_gold(amount: int, combat_receipt: bool = false) -> void:
	if amount <= 0:
		return
	if world != null and world.get("warband") != null:
		world.warband.spend_gold(amount, combat_receipt)
		gold_mirror = gold()
		_broadcast({"t": "gold", "total": gold_mirror})


func _proc_projectile(run, effect: Dictionary, kind: String, origin: Vector3,
		direction: Vector3, speed: float, radius: float = 0.0) -> Node:
	var node = ProcProjectile.new()
	node.name = "Proc%s" % kind.capitalize()
	node.kind = kind
	node.source_id = int(run.body.slot) if run.body != null else -1
	node.shooter = run.body
	node.hit_mask = 1 | 2
	node.damage = float(effect.get("damage", 0.0))
	node.crit = bool(effect.get("crit", false))
	node.proc = float(effect.get("proc", 1.0))
	node.pierce = int(effect.get("pierce", 0))
	node.radius = radius
	node.delay = float(effect.get("delay", 1.2 if kind == "bomb" else 0.0))
	node.life = 0.42 if kind == "wave" else (node.delay + 0.5 if kind == "bomb" else 1.1)
	node.colour = _proc_colour(effect, ProcFx.BLOOD if kind == "bomb" else ProcFx.SPARK)
	node.hit_callback = Callable(run, "proc_hit")
	_proc_serial += 1
	var serial := _proc_serial
	var stamp := {"serial": serial, "seed": run_seed, "field": _floor_serial}
	node.presented.connect(func(at: Vector3, motion: Vector3, age: float, finished: bool) -> void:
		var packet := stamp.duplicate()
		packet.merge({"velocity": motion, "age": age, "finished": finished})
		_broadcast_fx("proc_motion", at, [], effect, packet))
	node.detonated.connect(func(at: Vector3, reach: float) -> void:
		var packet := stamp.duplicate()
		packet["radius"] = reach
		_broadcast_fx("bomb_contact", at, [], effect, packet))
	node.contacted.connect(func(at: Vector3, normal: Vector3, terrain: bool, sequence: int) -> void:
		var packet := stamp.duplicate()
		packet.merge({"normal": normal, "terrain": terrain, "sequence": sequence})
		_broadcast_fx("proc_contact", at, [], effect, packet))
	stage.add_child(node)
	node.launch(origin, direction, speed, float(effect.get("damage", 0.0)))
	var flight := stamp.duplicate()
	flight.merge({"carrier": kind, "radius": radius, "seconds": node.life, "delay": node.delay})
	_broadcast_fx("proc_flight", origin, [node.velocity], effect, flight)
	return node


func _spawn_arc(run, effect: Dictionary) -> void:
	var target = effect.get("target")
	if target == null or not is_instance_valid(target):
		return
	var at: Vector3 = effect.get("position", run.body.global_position)
	var target_at: Vector3 = (target as Node3D).global_position + Vector3.UP * 1.1
	var aim := (target_at - at)
	if aim.length_squared() < 0.001:
		return
	var node = _proc_projectile(run, effect, "dagger", at + Vector3.UP * 1.2,
		aim.normalized(), 26.0, 0.3)
	node.homing_target = target
	node.homing_turn = 8.0


func _spawn_nova(run, effect: Dictionary) -> void:
	var at: Vector3 = effect.get("position", run.body.global_position)
	var count := maxi(3, int(effect.get("count", 8)))
	var base := _rng.randf_range(0.0, TAU)
	for index in count:
		var angle := base + TAU * float(index) / float(count)
		var direction := Vector3(cos(angle), 0.0, sin(angle))
		_proc_projectile(run, effect, "splinter", at + Vector3.UP * 1.1,
			direction, 20.0, 0.45)
	ProcFx.nova_ring(world, at + Vector3.UP * 0.12,
		_proc_colour(effect, ProcFx.SPARK), count)
	_broadcast_fx("nova", at, [], effect, {"count": count})


func _spawn_chain(run, effect: Dictionary) -> void:
	var from: Vector3 = effect.get("position", run.body.global_position)
	var targets := int(effect.get("targets", 3))
	var damage := float(effect.get("damage", 0.0))
	var hit := {}
	var cursor := from + Vector3.UP * 1.2
	var last = effect.get("target")
	if last != null and is_instance_valid(last):
		hit[(last as Node).get_instance_id()] = true
		cursor = (last as Node3D).global_position + Vector3.UP * 1.2
	var points: Array = []
	for _index in targets:
		var found = _nearest_hostile_excluding(cursor, hit, 14.0)
		if found == null:
			break
		var point: Vector3 = (found as Node3D).global_position + Vector3.UP * 1.2
		points.append(point)
		hit[(found as Node).get_instance_id()] = true
		if found.has_method("take_damage"):
			if run.body != null and found.has_method("note_attacker"):
				found.note_attacker(run.body)
			var amount := damage * Elements.exposure(found, Elements.ICE)
			found.take_damage(amount, int(run.body.slot) if run.body != null else -1, false)
			if _flag(found, "alive", true) == false:
				run.proc_hit(found, true, amount)
		cursor = point
	if points.is_empty():
		return
	# One web for the whole chain, not one arc per leg: the legs of a chain are one
	# thing the player did, and the last node's halo is brighter than the last hop.
	ProcFx.chain_web(world, from + Vector3.UP * 1.2, points,
		_proc_colour(effect, ProcFx.BLOOD))
	_broadcast_fx("chain", from, points, effect)


func _nearest_hostile_excluding(from: Vector3, taken: Dictionary, reach: float):
	var best = null
	var best_distance := reach
	for mob in _mobs:
		if not is_instance_valid(mob) or not (mob is Node3D):
			continue
		if not _flag(mob, "alive", true) or _flag(mob, "replica", false):
			continue
		if taken.has((mob as Node).get_instance_id()):
			continue
		var distance := (mob as Node3D).global_position.distance_to(from)
		if distance <= best_distance:
			best_distance = distance
			best = mob
	return best


func _spawn_bomb(run, effect: Dictionary) -> void:
	var target = effect.get("target")
	var at: Vector3 = effect.get("position", run.body.global_position)
	if target != null and is_instance_valid(target):
		at = (target as Node3D).global_position + Vector3.UP * 1.0
	_proc_projectile(run, effect, "bomb", at,
		Vector3.ZERO, 0.0, float(effect.get("radius", 3.0)))
	# The carrier owns anticipation and its resolved detonation receipt. No second fuse.


func _spawn_shockwave(run, effect: Dictionary) -> void:
	if run.body == null:
		return
	var forward: Vector3 = effect.get("forward", Vector3.FORWARD)
	forward.y = 0.0
	if forward.length_squared() < 0.001:
		forward = -run.body.global_transform.basis.z
	forward = forward.normalized()
	var damage: float = float(effect.get("damage_scale", 0.45)) * float(run.active_profile().get("proc", 1.0)) * 60.0 * run.damage_multiplier()
	_proc_projectile(run, {"damage": damage, "pierce": effect.get("pierce", 1),
		"crit": bool(effect.get("crit", false)), "mod": effect.get("mod", "")}, "wave",
		run.body.global_position + Vector3.UP * 0.9 + forward * 1.2,
		forward, 18.0, 1.4)
	ProcFx.shockwave_arc(world, run.body.global_position,
		forward, _proc_colour(effect, ProcFx.SPARK))
	_broadcast_fx("wave", run.body.global_position,
		[run.body.global_position + forward * 6.0], effect)


## A lethal direct hit arrives just after `defeated`. Admit that corpse for
## its final receipt, never as the target of a new strike.
func fortune_field(run, target, allow_fallen := false) -> int:
	if _client or not run_active or not is_instance_valid(stage) or not is_instance_valid(run) \
			or players.get(run.peer_id) != run or not is_instance_valid(run.body) \
			or not run.body.authoritative or not is_instance_valid(target) \
			or target.is_queued_for_deletion() or target.has_meta(&"admin_practice"):
		return -1
	if target.get("alive") == true and _mob_specs.has(target.get_instance_id()):
		return _floor_serial
	if allow_fallen and target.get("alive") == false and (corpses.has(target) or _mob_specs.has(target.get_instance_id())):
		return _floor_serial
	return -1


## One effect, as its peers will draw it. `effect` travels for the two fields the
## art needs and gameplay never does: the row that fired it (the colour) and
## nothing else - damages are the host's, and a guest draws the consequence, not
## the maths. Radius, duration and power ride `extra` for the kinds that need them.
func _broadcast_fx(kind: String, at: Vector3, points: Array,
		effect: Dictionary = {}, extra: Dictionary = {}) -> void:
	var event := {"t": "fx", "kind": kind, "at": at, "points": points}
	var mod := str(effect.get("mod", ""))
	if not mod.is_empty():
		event["mod"] = mod
	for key in extra:
		event[key] = extra[key]
	_broadcast(event)


# --- wire ------------------------------------------------------------------

func _session():
	if world == null:
		return null
	var flow = world.get("flow")
	if flow == null:
		return null
	return flow.get("session")


func _broadcast(event: Dictionary) -> void:
	if _client:
		return
	var session = _session()
	if session != null and session.has_method("send_roguelite_event"):
		session.send_roguelite_event(event)


func _send_to(peer_id: int, event: Dictionary) -> void:
	if _client:
		return
	var session = _session()
	if session != null and peer_id > 1 and session.has_method("send_roguelite_to"):
		session.send_roguelite_to(peer_id, event)
	else:
		_broadcast(event)


func _build_state_event(full_inventory: bool = false) -> Dictionary:
	var event := {"t": "state", "seed": run_seed, "island": stage_index + 1,
		"stage": stage_index + 1, "level": level, "loop": loop_count, "wave": wave,
		"levels_per_island": LEVELS_PER_ISLAND, "biome": biome_id,
		"faction": str(StageScript.biome(biome_id).faction),
		"active": wave_active, "cleared": level_cleared,
		"boss_level": boss_level, "boss": boss_level, "shop_level": shop_level,
		"market_level": market_level, "field": _floor_serial, "contract": active_contract,
		"variation": stage_variation, "run_biome": run_biome_id,
		"visited_biomes": visited_biomes.duplicate(),
		"guest_biomes": _guest_biomes.duplicate(),
		"miniboss_active": _miniboss_active, "miniboss_title": _miniboss_title,
		"optin_boss_active": _optin_boss_state == 1,
		"gate_ticket": _stage_ticket,
		"keys_earned": keys_earned,
		"risk_active": _risk_shrine_active, "risk_curse": _risk_curse,
		"risk_mult": _risk_mult, "risk_tier": _risk_reward_tier,
		"pending_risk_mult": _pending_risk_mult, "pending_risk_tier": _pending_risk_tier,
		"kind": _current_kind(),
		"gold": gold(), "living": _live_mobs(), "kills": total_kills, "gates_open": _opened.has("chest")}
	if full_inventory:
		var kits: Array[Dictionary] = []
		for peer in players:
			kits.append(_inventory_event(players[peer]))
		event["kits"] = kits
	return event


func _broadcast_state(full_inventory: bool = false) -> void:
	if not run_active:
		return
	_state_dirty = false
	_broadcast(_build_state_event(full_inventory))


func _send_state_to(peer_id: int, full_inventory: bool = false) -> void:
	if not run_active:
		return
	_send_to(peer_id, _build_state_event(full_inventory))


func _mark_state_dirty() -> void:
	if _client or not run_active:
		return
	_state_dirty = true
	if not _state_flush_queued:
		_state_flush_queued = true
		call_deferred("_flush_dirty_state")


func _flush_dirty_state() -> void:
	_state_flush_queued = false
	if _state_dirty and run_active and not _client:
		_broadcast_state()


func _telegraph_lag(event: Dictionary) -> float:
	var lag := 0.0
	var ctrl = world.get("controller") if is_instance_valid(world) else null
	if ctrl != null:
		if event.has("tick") and ctrl.get("_clock") != null and ctrl._clock.newest_tick() >= 0:
			lag += maxf(0.0, float(ctrl._clock.newest_tick() - int(event.tick)) / 60.0)
		var actor = ctrl.active_body()
		if is_instance_valid(actor) and actor.has_method("prediction_one_way_seconds"):
			lag += float(actor.prediction_one_way_seconds())
	return clampf(lag, 0.0, 0.45)


func send_request(request: Dictionary) -> void:
	var session = _session()
	if session != null and session.has_method("send_roguelite_request"):
		session.send_roguelite_request(request)


## Host: a guest's request, already attributed by the wire's sender id.
func has_gate_vote() -> bool:
	return (not _gate_vote.is_empty()) if not _client else bool(_gate_vote_mirror.get("active", false))


## Start or confirm a 5-second cancelable co-op gate ready check (`serial == 0` = town waygate).
func interact_gate_vote(peer_id: int, serial: int = 0) -> void:
	if _client:
		send_request({"t": "gate_vote", "serial": serial})
		return
	if is_preparing():
		return
	if serial == 0 and run_active:
		return
	if serial > 0:
		if not run_active:
			return
		if wave_active and not level_cleared and not shop_level:
			_status("Defeat the Risk Shrine ambush first!" if _risk_shrine_active else "Clear the floor first.", 2.5)
			return
		if not _opened.has("chest") or not _chests_unlocked_gates() or (not level_cleared and not shop_level):
			_status("Touch a chest to open the exit portals first.", 2.5)
			return
		if not _props_by_serial.has(serial):
			return
	if party_size() <= 1:
		if serial == 0:
			request_start_run()
		else:
			_take_portal(serial, world.controller.body_for_peer(1))
		return
	if not _gate_vote.is_empty() and int(_gate_vote.get("serial", -1)) == serial:
		ready_gate_vote(peer_id)
		return
	var label := "THE BRIARWOOD"
	if serial > 0:
		var prop: Node3D = _props_by_serial.get(serial)
		if prop != null:
			var payload := Props.payload_of(prop)
			if bool(payload.get("victory", false)) or bool(payload.get("loop_advance", false)):
				label = str(payload.get("name", payload.get("title", "THE BRIARWOOD")))
			else:
				label = str(payload.get("label", floor_name(str(payload.get("biome", biome_id)))))
	var ready := {}
	ready[peer_id] = true
	_gate_vote = {"serial": serial, "label": label, "left": GATE_VOTE_SECONDS,
		"ready": ready, "initiator": peer_id, "last_sec": ceili(GATE_VOTE_SECONDS)}
	_publish_gate_vote()
	_check_gate_vote_launch()


func ready_gate_vote(peer_id: int) -> void:
	if _client:
		send_request({"t": "gate_vote", "serial": int(_gate_vote_mirror.get("serial", 0))})
		return
	if _gate_vote.is_empty():
		return
	(_gate_vote.ready as Dictionary)[peer_id] = true
	_publish_gate_vote()
	_check_gate_vote_launch()


func cancel_gate_vote(peer_id: int) -> void:
	if _client:
		send_request({"t": "gate_vote_cancel"})
		return
	if _gate_vote.is_empty():
		return
	_clear_gate_vote(true)
	_status("Gate travel cancelled by %s." % _peer_label(peer_id), 2.5)


func _clear_gate_vote(broadcast: bool = false) -> void:
	var had := not _gate_vote.is_empty() or bool(_gate_vote_mirror.get("active", false))
	_gate_vote.clear()
	_gate_vote_mirror.clear()
	if is_instance_valid(world) and world.get("hud") != null and world.hud.has_method("set_gate_vote"):
		world.hud.set_gate_vote({})
	if broadcast and had and not _client:
		_broadcast({"t": "gate_vote", "active": false})


func _vote_eligible_count() -> int:
	if run_active and not players.is_empty():
		return players.size()
	var session = _session()
	if session != null and session.has_method("peer_count"):
		return maxi(1, int(session.peer_count()))
	return 1


func _publish_gate_vote() -> void:
	if _gate_vote.is_empty():
		return
	var packet := {
		"t": "gate_vote",
		"active": true,
		"serial": int(_gate_vote.serial),
		"label": str(_gate_vote.label),
		"left": float(_gate_vote.left),
		"ready_count": (_gate_vote.ready as Dictionary).size(),
		"total": _vote_eligible_count(),
	}
	if is_instance_valid(world) and world.get("hud") != null and world.hud.has_method("set_gate_vote"):
		world.hud.set_gate_vote(packet)
	_broadcast(packet)


func _check_gate_vote_launch() -> void:
	if _gate_vote.is_empty():
		return
	if (_gate_vote.ready as Dictionary).size() >= _vote_eligible_count():
		_commit_gate_vote()


func _tick_gate_vote(delta: float) -> void:
	if _client:
		if bool(_gate_vote_mirror.get("active", false)):
			_gate_vote_mirror["left"] = maxf(0.0, float(_gate_vote_mirror.get("left", 0.0)) - delta)
			if is_instance_valid(world) and world.get("hud") != null and world.hud.has_method("set_gate_vote"):
				world.hud.set_gate_vote(_gate_vote_mirror)
		return
	if _gate_vote.is_empty():
		return
	_gate_vote["left"] = maxf(0.0, float(_gate_vote.left) - delta)
	var sec := ceili(float(_gate_vote.left))
	if sec != int(_gate_vote.last_sec):
		_gate_vote["last_sec"] = sec
		_publish_gate_vote()
	if float(_gate_vote.left) <= 0.0:
		_commit_gate_vote()


func _commit_gate_vote() -> void:
	var serial := int(_gate_vote.get("serial", 0))
	var initiator := int(_gate_vote.get("initiator", 1))
	_clear_gate_vote(true)
	if serial == 0:
		if request_start_run().ok:
			_requester = initiator
	else:
		var host_actor = world.controller.body_for_peer(1) if world != null and world.controller != null else null
		if is_instance_valid(host_actor):
			_take_portal(serial, host_actor)


func handle_request(peer_id: int, request: Dictionary) -> void:
	if _client: return
	if request.get("t") in ["armory_use", "armory_receipt"]:
		var session = _session()
		if session != null: session.armory_wire.request(session, peer_id, request)
		return
	if request.get("t") == "gate_vote":
		interact_gate_vote(peer_id, int(request.get("serial", 0)))
		return
	if request.get("t") == "gate_vote_cancel":
		cancel_gate_vote(peer_id)
		return
	if request.get("t") == "start":
		var actor = world.controller.body_for_peer(peer_id) if world != null else null
		if is_instance_valid(actor) and actor.alive and not actor.downed and world.town != null \
				and world.town.service_at(actor.global_position, actor) == "roguelite_portal":
			if request_start_run().ok:
				_requester = peer_id
		return
	if not run_active:
		if request.get("t") == "sync":
			if practice != null: practice.sync_peer(peer_id)
			if is_preparing(): _send_to(peer_id, _door)
		return
	var body = world.controller.body_for_peer(peer_id) if world != null else null
	if request.get("t") == "mounted":
		if is_instance_valid(body) and body.floor_pending and _current_field(request) \
				and request.get("ticket") == _stage_ticket:
			body.set_floor_pending(false)
			_pending_floor_clock.erase(peer_id)
			_retarget_mobs()
		return
	if is_instance_valid(body) and body.get("floor_pending") == true and request.get("t") != "sync":
		return
	match str(request.get("t", "")):
		"sync":
			# A guest that joined under a live run is owed the whole picture:
			# targeted strictly to `peer_id` so already-seated teammates aren't spammed.
			if run_active:
				_send_state_to(peer_id, true)
				if field_relics != null:
					field_relics.sync_peer(peer_id)
				for serial in _props_by_serial:
					var prop: Node3D = _props_by_serial[serial]
					if prop != null and is_instance_valid(prop):
						var packet := {"t": "prop", "serial": serial, "kind": Props.prop_kind(prop),
							"at": prop.global_position, "payload": Props.payload_of(prop)}
						if _users.has(serial):
							packet["users"] = _users[serial]
						_send_to(peer_id, packet)
				for mob in _mobs:
					if not is_instance_valid(mob) or not _mob_events.has(str(mob.name)):
						continue
					var event: Dictionary = _mob_events[str(mob.name)].duplicate()
					# Sync's preceding state already carries today's total. Never
					# replace it with an old constructor's count at birth.
					event.erase("living")
					event["at"] = mob.global_position
					if mob is BloodSpawn:
						event["snapshot"] = mob.snapshot()
					_send_to(peer_id, event)
				if elite_rites != null: elite_rites.sync_peer(peer_id)
				if practice != null: practice.sync_peer(peer_id)
				if is_instance_valid(stage) and is_instance_valid(stage.twist) and stage.twist.has_method("sync_peer"):
					stage.twist.sync_peer(peer_id)
				for warning in _blasts.pending():
					_send_to(peer_id, _blast_event(warning))
				for phase_row: Array in _fire_live.values():
					var packet: Dictionary = phase_row[0].duplicate()
					packet["age"] = float(Engine.get_physics_frames() - int(phase_row[1])) / Engine.physics_ticks_per_second
					packet["tick"] = Engine.get_physics_frames()
					_send_to(peer_id, packet)
				if _stage_ticket != 0:
					_send_to(peer_id, {"t": "gate_open", "ticket": _stage_ticket, "seed": run_seed})
				if is_preparing():
					_send_to(peer_id, _door)
		"fortune_use":
			var card := prop_for_serial(int(request.get("serial", 0))) as Fortune
			if card != null and _current_field(request):
				card.take(body, peer_id)
		"use":
			var serial := int(request.get("serial", 0))
			var prop := prop_for_serial(serial)
			if is_instance_valid(body) and prop != null and body.global_position.distance_to(prop.global_position) <= INTERACT_REACH + 0.5:
				_use_serial(serial, body, peer_id)
			else:
				_reply_to_draft(peer_id, serial, {"ok": false, "message": "Move closer to your chest."})
		"choose":
			var serial := int(request.get("serial", 0))
			var index := int(request.get("index", -1))
			_deferring_prop_gone = true
			var answer := choose_draft(peer_id, serial, index, str(request.get("id", "")), bool(request.get("offhand", false)))
			_deferring_prop_gone = false
			_reply_to_draft(peer_id, serial, answer)
			for gone in _defer_prop_gone:
				_broadcast(gone)
			_defer_prop_gone.clear()
		"chest_sell":
			var s_serial := int(request.get("serial", 0))
			var s_index := int(request.get("index", -1))
			_deferring_prop_gone = true
			var s_answer := sell_chest_offer(peer_id, s_serial, s_index, str(request.get("id", "")))
			_deferring_prop_gone = false
			_reply_to_draft(peer_id, s_serial, s_answer)
			for gone in _defer_prop_gone:
				_broadcast(gone)
			_defer_prop_gone.clear()
		"skill_skip":
			var sk_serial := int(request.get("serial", 0))
			_deferring_prop_gone = true
			var sk_answer := skip_skill_chest(peer_id, sk_serial)
			_deferring_prop_gone = false
			_reply_to_draft(peer_id, sk_serial, sk_answer)
			for gone in _defer_prop_gone:
				_broadcast(gone)
			_defer_prop_gone.clear()
		"lectern_buy":
			var l_answer := lectern_buy(peer_id, str(request.get("id", "")))
			var l_msg := str(l_answer.get("message", ""))
			if not l_msg.is_empty():
				var l_session = _session()
				if l_session != null and l_session.has_method("send_roguelite_to"):
					l_session.send_roguelite_to(peer_id, {"t": "notice", "text": l_msg, "seconds": 3.0})
		"lectern_refund":
			var rf_answer := lectern_refund(peer_id, str(request.get("id", "")))
			var rf_msg := str(rf_answer.get("message", ""))
			if not rf_msg.is_empty():
				var rf_session = _session()
				if rf_session != null and rf_session.has_method("send_roguelite_to"):
					rf_session.send_roguelite_to(peer_id, {"t": "notice", "text": rf_msg, "seconds": 3.0})
		"forge_upgrade":
			var fu_answer := forge_upgrade(peer_id, str(request.get("target", "main")))
			var fu_msg := str(fu_answer.get("message", ""))
			if not fu_msg.is_empty():
				var fu_session = _session()
				if fu_session != null and fu_session.has_method("send_roguelite_to"):
					fu_session.send_roguelite_to(peer_id, {"t": "notice", "text": fu_msg, "seconds": 3.5, "shop": true})
		"forge_reforge":
			var fr_answer := forge_reforge(peer_id, str(request.get("target", "main")))
			var fr_msg := str(fr_answer.get("message", ""))
			if not fr_msg.is_empty():
				var fr_session = _session()
				if fr_session != null and fr_session.has_method("send_roguelite_to"):
					fr_session.send_roguelite_to(peer_id, {"t": "notice", "text": fr_msg, "seconds": 3.5, "shop": true})
		"lectern_bind":
			lectern_bind(peer_id, str(request.get("slot", "")), str(request.get("skill", "")))
		"lectern_bias":
			var lb_res := set_practice_bias(peer_id, str(request.get("practice", "")), int(request.get("dir", 0)))
			var lb_msg := str(lb_res.get("message", ""))
			if not lb_msg.is_empty():
				var lb_session = _session()
				if lb_session != null and lb_session.has_method("send_roguelite_to"):
					lb_session.send_roguelite_to(peer_id, {"t": "notice", "text": lb_msg, "seconds": 2.5})
		"buy", "train", "reroll":
			var quote: Variant = request.get("quote")
			if not quote is Dictionary:
				return
			var serial := int(request.get("serial", 0))
			var answer: Dictionary
			match request.t:
				"train": answer = train(serial, peer_id, quote)
				"reroll": answer = reroll(serial, peer_id, quote)
				"buy": answer = buy(serial, int(request.get("index", -1)), peer_id, quote)
			var msg := str(answer.get("message", ""))
			if not msg.is_empty():
				var session = _session()
				if session != null and session.has_method("send_roguelite_to"):
					session.send_roguelite_to(peer_id, {"t": "notice", "text": msg, "seconds": 3.5, "shop": true})


func _reply_to_draft(peer: int, serial: int, answer: Dictionary) -> void:
	var session = _session()
	if session != null and session.has_method("send_roguelite_to"):
		var has_next := answer.has("next_slide")
		var reply := {"t": "draft_reply", "serial": serial, "field": _floor_serial,
			"claimed": (not has_next) and (bool(answer.get("ok", false)) or (_users.get(serial, {}) as Dictionary).has(peer)),
			"seed": run_seed, "ok": bool(answer.get("ok", false)), "message": str(answer.get("message", ""))}
		if has_next:
			reply["next_slide"] = answer.next_slide
		# No row means the interaction failed; [] explicitly retires an exhausted hand.
		if answer.has("offers"):
			reply["offers"] = answer.offers
		session.send_roguelite_to(peer, reply)


func _use_serial(serial: int, actor, peer_id: int = 1) -> void:
	var prop: Node3D = _props_by_serial.get(serial)
	if prop == null:
		return
	match Props.prop_kind(prop):
		"chest":
			_open_chest(serial, actor)
		"shop", Props.GEAR_STALL, Props.PEDDLER:
			_open_shop(serial, actor)
		Props.LECTERN:
			_open_lectern(actor)
		Props.RISK_SHRINE:
			_activate_risk_shrine(serial, actor)
		"portal":
			_take_portal(serial, actor)


## Guest: a reliable event from the host.
func _receive_door(event: Dictionary) -> bool:
	var kind := str(event.get("t", ""))
	# An end may outrun a slow renderer, including the first island's very
	# first draw. Book that host receipt once; don't build a world already gone.
	if kind == "end" and is_preparing() and event.get("seed") == _door.seed:
		var joined := not _held.is_empty()
		var held_field := -1
		if joined and not run_active: keys_earned = 0
		for pending in _held:
			if pending.get("seed") != event.seed: continue
			if pending.t == "state":
				held_field = int(pending.field)
				keys_earned = maxi(keys_earned, int(pending.get("keys_earned", 0)))
			elif pending.t == "keys" and pending.get("field") == held_field:
				_bank_key_receipt(pending)
		_cancel_door()
		if joined and not run_active and event.get("reason") in ["wipe", "victory"]:
			_settle_wipe(event)
			return true
	if kind == "gate_open" and _door.get("ticket") == event.get("ticket") and _door.get("seed") == event.get("seed"):
		_encounter_sent = true
		_mount_guest_if_ready()
		return true
	if not _held.is_empty():
		# Only a blocked state opens this FIFO. Preserve its order even across
		# a second door. A broken stream cannot grow an unlimited replay log.
		if _held.size() >= MAX_GATE_RECEIPTS:
			_cancel_door()
			var session = _session()
			if session != null:
				session.leave()
			push_error("Gate receipt backlog exceeded the session limit.")
		else:
			_held.append(event)
		return true
	match kind:
		"gate_prepare":
			if event.ticket > _next_ticket:
				_cancel_door()
				_next_ticket = event.ticket
				_prepare(event)
			return true
		"gate_cancel":
			if event.get("ticket") == _door.get("ticket") and event.get("seed") == _door.get("seed"):
				_cancel_door()
			return true
		"state":
			var ticket := int(event.get("gate_ticket", 0))
			if ticket == 0 or (ticket == _stage_ticket and run_active and event.seed == run_seed):
				return false # synchronous tools, or a state for the mounted ground
			if ticket != int(_door.get("ticket", 0)) or _door.get("seed") != event.seed:
				# Late join / expired hint: the reliable state is self-contained.
				_cancel_door()
				_next_ticket = maxi(_next_ticket, ticket)
				_prepare({"ticket": ticket, "seed": event.seed, "index": int(event.island) - 1,
					"level": event.level, "biome": event.biome, "variation": event.variation})
			_held.append(event)
			_mount_guest_if_ready()
			return true
	return false


func apply_event(event: Dictionary) -> void:
	if _client and _receive_door(event):
		return
	match str(event.get("t", "")):
		"armory_field", "armory_offer", "armory_result", "armory_dummy":
			var session = _session()
			if _client and session != null: session.armory_wire.event(session, event)
		"practice":
			if _client and practice != null: practice.receive(event)
		"elite_rite":
			if _client and elite_rites != null and _current_field(event): elite_rites.receive(event)
		"trial_blast":
			if _client and wave_active and _current_field(event):
				_blasts.show(stage, event, _telegraph_lag(event))
		"superboss_fx":
			if _client and _current_field(event) and is_instance_valid(stage):
				SuperbossFx.spawn_pulse_vfx(stage, str(event.get("variant", "")),
					event.get("at", Vector3.ZERO), event.get("targets", []))
		"infernal":
			if _client and _current_field(event) and is_instance_valid(stage):
				_fire_mirror.receive(stage, event, float(event.get("age", 0.0)) + _telegraph_lag(event))
		"relic":
			if _client and field_relics != null and _current_field(event):
				field_relics.apply_event(event)
		"biome_twist", "gorge_monolith":
			if _client and _current_field(event) and is_instance_valid(stage) \
					and is_instance_valid(stage.twist) and stage.twist.has_method("apply_event"):
				stage.twist.apply_event(event)
		"shrine_spent":
			if _client and _current_field(event):
				_pending_risk_mult = clampi(int(event.get("mult", _pending_risk_mult)), 2, 5)
				_pending_risk_tier = str(event.get("tier", _risk_tier_for_mult(_pending_risk_mult)))
				var sp_node := prop_for_serial(int(event.get("serial", 0)))
				var glow := Props.gate_glow({"risk": true, "tier": _pending_risk_tier})
				if sp_node != null:
					var sp_p := Props.payload_of(sp_node)
					sp_p["spent"] = true
					sp_node.set_meta("payload", sp_p)
					Props.set_shrine_spent(sp_node, _pending_risk_mult, _pending_risk_tier)
					if is_instance_valid(stage):
						ProcFx.ring(stage, sp_node.global_position, glow, 5.2)
				if is_instance_valid(stage):
					for other in _props:
						if Props.prop_kind(other) == "portal":
							ProcFx.ring(stage, other.global_position, glow, 5.8)
				_status("PORTAL EMPOWERED  ·  Next level has %d× monsters, elites & bosses  ·  %s Chest awaits!" % [
					_pending_risk_mult, _pending_risk_tier.to_upper()], 5.5)
				state_changed.emit()
		"fortune_end":
			if not _client or not _current_field(event):
				return
			var serial := int(event.get("serial", 0))
			var card := prop_for_serial(serial) as Fortune
			if card != null:
				card.mirror_end(event)
			elif serial > 0:
				_opened[serial] = true # Late constructor is terminal, not a grant.
		"draft_reply":
			if not _client or not _current_field(event):
				return
			var serial := int(event.get("serial", 0))
			# A shared card may still stand for another soul after this reply.
			if event.get("claimed", false) and prop_for_serial(serial) != null:
				_claim_use(serial, local_peer())
			var hud = world.get("roguelite_hud")
			if not is_instance_valid(hud):
				return
			if bool(event.get("ok", false)):
				if event.has("next_slide") and event.next_slide is Dictionary:
					var ns: Dictionary = event.next_slide
					hud.open_draft(serial, ns.get("offers", []), str(ns.get("title", "FLOOR REWARDS")),
						str(ns.get("hint", "")), str(ns.get("kind", "gear")), str(ns.get("tier", "")))
				else:
					hud.draft_accepted(serial)
			else:
				var offers: Array = event.get("offers", [])
				var prop := prop_for_serial(serial)
				if prop != null and event.has("offers"):
					_write_offer_row(prop, serial, local_peer(), offers)
					offers = _offers_for(serial, local_peer())
				hud.draft_refused(serial, offers, str(event.get("message", "")))
		"state":
			_apply_state(event)
		"prop":
			_apply_prop(event)
		"prop_gone":
			_apply_prop_gone(event)
		"inventory":
			if _client and _current_field(event):
				_receive_inventory(event)
				state_changed.emit()
		"armor_drop":
			if _client and _current_field(event):
				_pop_armor(event.piece, event.at, players.get(int(event.peer)))
		"gold":
			# The host's total, not a delta: a guest's plate is the host's purse.
			gold_mirror = maxi(0, int(event.get("total", gold_mirror)))
			state_changed.emit()
		"keys":
			if _client and _current_field(event):
				_bank_key_receipt(event)
		"mob":
			if _client and _current_field(event):
				_spawn_replica(event)
		"mob_batch":
			if _client and _current_field(event):
				var list: Variant = event.get("mobs", [])
				if list is Array:
					for item in list:
						if item is Dictionary:
							_spawn_replica(item)
				if event.has("living"):
					_synced_living = int(event.living)
		"mob_burst", "mob_dead":
			if _client and _current_field(event):
				_apply_mob_terminal(event)
		"fx":
			_apply_fx(event)
		"staff_fx":
			if _client and is_instance_valid(world.abilities):
				world.abilities.apply_staff_fx(event)
		"revived":
			var run = players.get(int(event.get("peer", 0)))
			if is_instance_valid(run) and is_instance_valid(run.body):
				run.body.revive_from_downed(0.5)
		"unseal":
			if _current_field(event):
				_opened["chest"] = true
				_chest_touched = true
		"stock":
			var serial := int(event.serial)
			var peer := int(event.peer)
			if _client and _current_field(event) and shop_wares.has(serial):
				shop_wares[serial][peer] = event.wares
				_refresh_personal_stock(peer)
		"notice":
			var notice_text := str(event.get("text", ""))
			_status(notice_text, float(event.get("seconds", 3.0)))
			if bool(event.get("shop", false)) and is_instance_valid(world) and world.get("roguelite_hud") != null \
					and world.roguelite_hud.has_method("show_shop_notice"):
				world.roguelite_hud.show_shop_notice(notice_text)
		"gate_vote":
			if _client:
				_gate_vote_mirror = event.duplicate() if bool(event.get("active", false)) else {}
				if is_instance_valid(world) and world.get("hud") != null and world.hud.has_method("set_gate_vote"):
					world.hud.set_gate_vote(_gate_vote_mirror)
		"end":
			# An end belongs only to the run this seat joined. Never let a
			# duplicate book it twice, or a late end close the next island.
			if not _client or not run_active or int(event.get("seed", -1)) != run_seed:
				return
			if event.get("reason") in ["wipe", "victory"]:
				_settle_wipe(event)
			else:
				_close_run()


func _current_field(event: Dictionary) -> bool:
	return run_active and int(event.get("seed", -1)) == run_seed \
		and int(event.get("field", -1)) == _floor_serial


func _apply_mob_terminal(event: Dictionary) -> void:
	var mob = _replicas.get(str(event.name))
	if not is_instance_valid(mob):
		return
	if event.t == "mob_burst":
		if mob is BloodSpawn: mob.show_burst(event.at, float(event.radius))
	else:
		mob.apply_snapshot(event.snapshot)
		note_replica_dead(mob)


func note_replica_dead(mob) -> void:
	if not _client or not is_instance_valid(mob):
		return
	var mob_name := str(mob.name)
	if not _replicas.has(mob_name):
		return
	if _replicas.get(mob_name) == mob:
		_replicas[mob_name] = null
	_mobs.erase(mob)
	if world != null and world.get("guards") is Array:
		world.guards.erase(mob)
	if not corpses.has(mob):
		corpses.append(mob)


func _apply_state(event: Dictionary, prepared: RogueliteStage = null) -> void:
	var was_running := run_active
	gold_mirror = int(event.get("gold", gold_mirror))
	var next_field := int(event.get("field", _floor_serial))
	run_seed = int(event.get("seed", run_seed))
	var new_stage := maxi(0, int(event.get("island", int(event.get("stage", 1)))) - 1)
	var new_level := int(event.get("level", level))
	var new_biome := str(event.get("biome", biome_id))
	var new_field := not was_running or new_level != level or next_field != _floor_serial
	if not was_running or new_level != level or next_field != _floor_serial:
		_clear_stage_props()
		# A new level on the wire is a new field: the last one's bodies, standing
		# or lying, are replicas of a wave the host has already left behind.
		_free_mobs()
	_floor_serial = next_field
	# Each field owns fresh geometry, including consecutive same-biome floors.
	var rebuild := prepared != null or new_field or not is_instance_valid(stage) or new_biome != biome_id
	if rebuild:
		stage_index = new_stage
		biome_id = new_biome
		var fallback_biome: String = RUN_BIOMES[clampi(new_stage, 0, RUN_BIOMES.size() - 1)]
		run_biome_id = str(event.get("run_biome", fallback_biome))
		run_active = true
		if not was_running:
			run_started.emit()
		stage_variation = int(event.get("variation", 0))
		_build_stage(prepared, new_level)
		_mount_stage_twist()
		_spawn_runners()
	if event.get("visited_biomes") is Array:
		visited_biomes.clear()
		for vb in event.get("visited_biomes"):
			visited_biomes.append(str(vb))
	if event.get("guest_biomes") is Array:
		_guest_biomes.clear()
		for gb in event.get("guest_biomes"):
			_guest_biomes.append(str(gb))
	_miniboss_active = bool(event.get("miniboss_active", false))
	_miniboss_title = str(event.get("miniboss_title", ""))
	_optin_boss_state = 1 if bool(event.get("optin_boss_active", false)) else (2 if _optin_boss_state == 1 else 0)
	for kit: Dictionary in event.get("kits", []):
		_receive_inventory(kit)
	level = new_level
	loop_count = int(event.get("loop", 0))
	wave = int(event.get("wave", wave))
	wave_active = bool(event.get("active", false))
	if not wave_active: _blasts.clear()
	level_cleared = bool(event.get("cleared", false))
	shop_level = bool(event.get("shop_level", false))
	market_level = bool(event.get("market_level", false))
	boss_level = bool(event.get("boss_level", false))
	if boss_level and level_cleared and not _mobs.is_empty():
		_dismiss_encounter()
	if bool(event.get("gates_open", false)):
		_opened["chest"] = true
		_chest_touched = true
	else:
		_opened.erase("chest")
		_chest_touched = false
	if event.has("contract"):
		var contract: Variant = event.get("contract", {})
		active_contract = contract if contract is Dictionary else {}
	total_kills = int(event.get("kills", total_kills))
	if event.has("living"):
		_synced_living = int(event.get("living", -1))
	_risk_shrine_active = bool(event.get("risk_active", false))
	_risk_curse = str(event.get("risk_curse", ""))
	_risk_mult = int(event.get("risk_mult", 0))
	_risk_reward_tier = str(event.get("risk_tier", ""))
	_pending_risk_mult = int(event.get("pending_risk_mult", 0))
	_pending_risk_tier = str(event.get("pending_risk_tier", ""))
	keys_earned = maxi(keys_earned if was_running else 0, int(event.get("keys_earned", 0)))
	state_changed.emit()
	if new_field and prepared == null:
		_report_mounted()




func _apply_prop(event: Dictionary) -> void:
	if not is_instance_valid(stage):
		return
	var serial := int(event["serial"])
	if event.get("kind") == "chest" and event.get("users") is Dictionary:
		_users[serial] = event.users
	if _props_by_serial.has(serial):
		if bool(event.get("refresh", false)):
			var existing: Node3D = _props_by_serial[serial]
			if is_instance_valid(existing):
				var r_payload: Dictionary = event.get("payload", {})
				existing.set_meta("payload", r_payload)
				if r_payload.get("offers") is Dictionary:
					draft_offers[serial] = r_payload["offers"]
		return # A joining peer's sync can re-announce a chest already standing.
	var at: Vector3 = event.get("at", Vector3.ZERO)
	var kind := str(event.get("kind", ""))
	var payload: Dictionary = event.get("payload", {})
	if kind == Fortune.KIND and (not _client or not _current_field(payload) or _opened.has(serial)):
		return
	var node := _spawn_prop(kind, at, payload, serial)
	if node == null:
		return
	if kind in ["shop", Props.PEDDLER]:
		shop_wares[serial] = payload.stock


func _apply_prop_gone(event: Dictionary) -> void:
	var serial := int(event.get("serial", 0))
	var prop: Node3D = _props_by_serial.get(serial)
	if not is_instance_valid(prop):
		return
	_opened[serial] = true
	_props_by_serial.erase(serial)
	_users.erase(serial)
	_props.erase(prop)
	prop.hide()
	prop.queue_free()
	var kind := str(event.get("fx", ""))
	if is_instance_valid(stage):
		match kind:
			"chest":
				ProcFx.ring(stage, (prop as Node3D).global_position if prop != null else stage.global_position,
					Color(1.0, 0.8, 0.4), 2.4)




## The host's effect, as a guest draws it. Every kind is the same art the host
## drew, in the same colour, because both sides read the row it names and mix the
## same tint; a kind nobody drew here is a host's newer build, and the guest
## simply shows nothing for it.
func _apply_fx(event: Dictionary) -> void:
	if not is_instance_valid(stage):
		return
	var kind := str(event.get("kind", ""))
	var at: Vector3 = event.get("at", Vector3.ZERO)
	var points: Array = event.get("points", [])
	var effect := {"mod": str(event.get("mod", ""))}
	var radius := float(event.get("radius", 2.0))
	var seconds := float(event.get("seconds", 1.0))
	var power := float(event.get("power", 1.0))
	match kind:
		"proc_flight":
			if not _client or not _current_field(event) or points.size() != 1 or not points[0] is Vector3: return
			var serial := int(event.get("serial", 0))
			if serial <= _proc_received_serial: return
			var motion: Vector3 = points[0]
			var carrier := str(event.get("carrier", ""))
			if carrier not in ["dagger", "splinter", "wave", "bomb"]: return
			_proc_received_serial = serial
			var node := _spawn_visual_proc(carrier, at, motion.normalized(), motion.length(), radius,
				seconds, float(event.get("delay", 0.0)), _proc_colour(effect,
				ProcFx.BLOOD if carrier == "bomb" else ProcFx.SPARK))
			_proc_visuals[serial] = {"node": weakref(node), "hit": 0, "carrier": carrier}
		"proc_motion":
			if not _client or not _current_field(event): return
			var serial := int(event.get("serial", 0))
			if not _proc_visuals.has(serial): return
			var node = _proc_visuals[serial].node.get_ref()
			if is_instance_valid(node):
				node.receive_motion(at, event.get("velocity", Vector3.ZERO), float(event.get("age", 0.0)))
				if bool(event.get("finished", false)): node.queue_free()
			if bool(event.get("finished", false)): _proc_visuals.erase(serial)
		"proc_contact":
			if not _client or not _current_field(event): return
			var serial := int(event.get("serial", 0))
			var sequence := int(event.get("sequence", 0))
			if not _proc_visuals.has(serial) or sequence <= int(_proc_visuals[serial].hit): return
			_proc_visuals[serial].hit = sequence
			ProcFx.contact(stage, at, _proc_colour(effect, ProcFx.SPARK),
				event.get("normal", Vector3.UP), bool(event.get("terrain", false)))
		"bomb_contact":
			if not _client or not _current_field(event): return
			var serial := int(event.get("serial", 0))
			if not _proc_visuals.has(serial) or _proc_visuals[serial].carrier != "bomb": return
			var node = _proc_visuals[serial].node.get_ref()
			if is_instance_valid(node): node.queue_free()
			_proc_visuals.erase(serial)
			ProcFx.blast_front(stage, at, radius, _proc_colour(effect, ProcFx.BLOOD))
		"nova":
			ProcFx.nova_ring(world, at + Vector3.UP * 0.12,
				_proc_colour(effect, ProcFx.SPARK), int(event.get("count", 8)))
		"chain":
			ProcFx.chain_web(world, at + Vector3.UP * 1.2, points,
				_proc_colour(effect, ProcFx.BLOOD))
		"wave":
			var wave_forward := Vector3.FORWARD
			if not points.is_empty():
				wave_forward = ((points[0] as Vector3) - at).normalized()
			ProcFx.shockwave_arc(world, at, wave_forward,
				_proc_colour(effect, ProcFx.SPARK))
		"element_burst":
			if _client and _current_field(event):
				ProcFx.element_burst(stage, at, radius, event.element, points)
		"blast":
			ProcFx.blast_front(world, at, radius, _proc_colour(effect,
				ProcFx.SPARK))
		"overheat":
			ProcFx.overheat_explosion(stage if is_instance_valid(stage) else world, at, radius)
		"meatball_yeet":
			var mb_host: Node3D = stage if is_instance_valid(stage) else world
			if is_instance_valid(mb_host) and not points.is_empty():
				var mb_payload := {"count": maxi(1, int(event.get("count", 1))), "origin": at, "total_hp": 40.0, "tints": []}
				ScreamingMeatball.launch_boulder(mb_host, mb_host, null, null, points[0] as Vector3,
					mb_payload, 40.0, float(event.get("radius", 0.0)), int(event.get("rank", 0)), true)
		"warthog_recoil":
			var wh_host: Node3D = stage if is_instance_valid(stage) else world
			var wh_dir: Vector3 = ((points[0] as Vector3) - at) if not points.is_empty() else Vector3.FORWARD
			WarthogRecoil.spawn_afterburner_fx(wh_host, at, wh_dir, bool(event.get("strong", false)))
		"splash":
			ProcFx.splash_gout(world, at, radius, _proc_colour(effect,
				ProcFx.SPARK))
		"spike":
			ProcFx.spike_ring(world, at, radius, _proc_colour(effect,
				ProcFx.SPARK))
		"whirlwind":
			pass
		"crit":
			ProcFx.crit_star(world, at + Vector3.UP * 1.0,
				_proc_colour(effect, ProcFx.SPARK))
			var crit_floor: Vector3 = event.get("floor", at)
			ProcFx.blast_front(world, crit_floor, radius, _proc_colour(effect,
				ProcFx.SPARK))
		"zone":
			ProcFx.zone_field(stage, at, radius, seconds,
				_proc_colour(effect, ProcFx.HEAL))
		"bleed":
			ProcFx.bleed_drip(stage, at, seconds, _proc_colour(effect,
				ProcFx.BLOOD))
		"heal":
			ProcFx.heal_motes(world, at, _proc_colour(effect, ProcFx.HEAL),
				clampf(power * 0.2, 0.3, 3.0))
		"gold":
			ProcFx.gold_glints(world, at, _proc_colour(effect, ProcFx.GOLD),
				clampf(absf(power) * 0.2, 0.3, 3.0))
		"wound":
			ProcFx.wound_sear(world, at, _proc_colour(effect, ProcFx.BLOOD))
		"level_up":
			ProcFx.level_pillar(world, at, _proc_colour(effect, ProcFx.GOLD))


## A guest's copy of a proc: the same body, the same flight, no damage.
func _spawn_visual_proc(kind: String, origin: Vector3, direction: Vector3,
		speed: float, radius: float, seconds: float, fuse: float, colour: Color) -> ProcProjectile:
	var node := ProcProjectile.new()
	node.visual_only = true
	node.kind = kind
	node.radius = radius
	node.life = seconds
	node.delay = fuse
	node.colour = colour
	stage.add_child(node)
	node.launch(origin, direction, speed, 0.0)
	return node


# --- the admin console ------------------------------------------------------
#
# A debug door into the loop, never a run rule. Everything here is the host's
# press, spells its refusal in the party's own line, and moves the same state the
# loop moves: a granted row is the row a chest pays, a re-stood gate is the gate
# `_spawn_gates` builds, a cleared wave is the wave `_clear_wave` books. That is
# the point - the console exists to reach the states the loop reaches slowly, not
# to invent states the loop cannot.

func rites_open() -> bool:
	return run_active and wave_active and not _boss_fell and not shop_level and is_instance_valid(stage)


func admin_mob_catalog() -> Array[Dictionary]:
	return Practice.Codex.rows()


func admin_spawn_mob(id: String, rank: String, peer_id: int, count: int = 1) -> Dictionary:
	if _client or practice == null: return {"ok": false, "message": "Host field required."}
	return practice.spawn(id, rank, peer_id, count)


func admin_clear_spawned() -> Dictionary:
	if _client or practice == null: return {"ok": false, "message": "Host field required."}
	var count := practice.count()
	practice.close()
	return {"ok": true, "count": count, "message": "Dismissed %d practice bodies." % count}


func admin_spawned_count() -> int:
	return practice.count() if practice != null else 0


## Every hostile on the field dies at once and the inbound queue is emptied, so
## the level clears on the next tick exactly as a finished wave does.
func admin_kill_all() -> Dictionary:
	if _client:
		return {"ok": false, "message": "The admin console is the host's."}
	if not run_active:
		return {"ok": false, "message": "No run is live."}
	if not wave_active and not (shop_level and (_blood_live() > 0 or _brood_pending() > 0)):
		return {"ok": false, "message": "Nothing is fighting: this level is already clear."}
	if boss_level and not _queue.is_empty() and _queue.front().get("boss", false):
		# The pit has an arrival delay. Never discard its unpaid objective and
		# leave an empty boss floor with no defeat or route forward.
		_spawn_next()
		if not _queue.is_empty() and _queue.front().get("boss", false):
			return {"ok": false, "message": "There is no room for the boss to enter yet."}
	var killed := 0
	_clearing_all = true
	for _pass in 4:
		var pass_killed := 0
		for mob in _mobs.duplicate():
			if not is_instance_valid(mob) or mob.get("alive") == false:
				continue
			if not (mob as Object).has_method("take_damage"):
				continue
			mob.take_damage(1.0e7, -1)
			pass_killed += 1
		killed += pass_killed
		if pass_killed == 0:
			break
	_clearing_all = false
	var queued := _queue.size() + _brood_pending()
	queue_clear()
	var line := "ADMIN  ·  %d bodies down  ·  %d inbound emptied" % [killed, queued]
	_status(line, 3.0)
	_broadcast_state()
	return {"ok": true, "killed": killed, "queued": queued, "message": line}


## Grant `amount` gold to the shared warband purse (works in town and in runs).
func admin_give_skill_points(peer_id: int, amount: int = 1) -> Dictionary:
	if _client or not run_active:
		return {"ok": false, "message": "Start a run first."}
	var run = players.get(peer_id)
	if not is_instance_valid(run):
		return {"ok": false, "message": "Player not in run."}
	var amt := maxi(1, amount)
	run.grant_skill_points(amt)
	_publish_inventory(run)
	_notice_peer(peer_id, "+%d Skill Point%s granted." % [amt, "" if amt == 1 else "s"], 3.0)
	return {"ok": true, "available": run.available_skill_points(), "message": "+%d SP granted." % amt}


func admin_give_gold(amount: int) -> Dictionary:
	if _client:
		return {"ok": false, "message": "The admin console is the host's."}
	if world == null or world.get("warband") == null:
		return {"ok": false, "message": "There is no warband purse to fund."}
	var clamped := clampi(int(amount), 0, 999999999)
	if clamped <= 0:
		return {"ok": false, "message": "Enter a gold amount greater than 0."}
	_award_gold(clamped, false)
	var total := gold()
	var line := "+%d gold  ·  total %d" % [clamped, total]
	_status("ADMIN  ·  " + line, 3.0)
	_broadcast_state()
	return {"ok": true, "amount": clamped, "total": total, "message": line}


## Administrative grants use the same compatibility and cap checks as rewards.
func admin_grant_mod(peer_id: int, mod_id: String, count: int = 1) -> Dictionary:
	if _client:
		return {"ok": false, "message": "The admin console is the host's."}
	if not Mods.has(mod_id):
		return {"ok": false, "message": "That is not an upgrade."}
	var run = players.get(int(peer_id))
	if run == null or not is_instance_valid(run):
		return {"ok": false, "message": "That body is not in the run."}
	var cap := Mods.max_stacks(mod_id)
	var granted := 0
	for _stack in maxi(1, count):
		if run.mod_at_cap(mod_id):
			break
		var answer: Dictionary = run.take_mod(mod_id)
		if not bool(answer.get("ok", false)):
			return answer
		granted += 1
	if granted <= 0:
		var spent := "%s is at its ceiling (%d)." % [Mods.name_of(mod_id), cap]
		_status("ADMIN  ·  " + spent, 2.5)
		return {"ok": false, "message": spent}
	var line := "%s  ·  %d/%d" % [Mods.name_of(mod_id), run.engine.stacks_of(mod_id), cap]
	_publish_inventory(run)
	_status("ADMIN  ·  " + line, 3.0)
	return {"ok": true, "count": granted, "stacks": int(run.engine.stacks_of(mod_id)),
		"message": line}


## Open a piece for this player and wear it in the hand it belongs to. In a run
## the body is re-dressed through the warband, exactly as the rack's own press
## does it; in the square the piece is worn on the roster.
func admin_give_weapon(peer_id: int, weapon_id: String) -> Dictionary:
	if _client:
		return {"ok": false, "message": "The admin console is the host's."}
	if not Weapons.has(weapon_id):
		return {"ok": false, "message": "That weapon is not in the armory."}
	var warband = world.get("warband") if world != null else null
	if warband == null:
		return {"ok": false, "message": "There is no warband to arm."}
	var player_id := int(world.controller.player_for_peer(peer_id))
	if player_id <= 0:
		return {"ok": false, "message": "No player is bound to that peer."}
	var meta = get_node_or_null("/root/Roguelite")
	if meta != null and meta.has_method("grant_weapon"):
		meta.grant_weapon(weapon_id)
	var result: Dictionary
	if warband.is_in_town(player_id):
		if Weapons.armory_fits_slot(weapon_id, "main"):
			result = warband.fit_armory(player_id, "main", weapon_id, true)
		else:
			result = warband.fit_admin_gear(player_id, {"main": weapon_id})
	else:
		if not warband.pack_of(player_id).owns(weapon_id) and warband.roster.equipped_of(player_id).get("main") != weapon_id:
			warband.grant_gear(player_id, weapon_id)
		result = warband.equip_player(player_id, "main", weapon_id)
	if result.get("ok", false):
		var run = players.get(peer_id)
		if is_instance_valid(run):
			run._roster_main_id = weapon_id
			run.weapon_piece = {}
			run.set_weapon(weapon_id)
		world.controller.refresh_gear(player_id)
	_status(str(result.get("message", Weapons.display_name(weapon_id))), 3.0)
	return result


## The Gear board fits plain catalogue items on the host's own character. Unlike
## the Weapons board it never grants an unlock or creates a transferable copy.
func admin_equip_gear(item_id: String, slot: String = "") -> Dictionary:
	var item: Dictionary = State.ITEMS.get(item_id, {})
	if slot.is_empty():
		slot = str(item.get("slot", ""))
	return _admin_fit({slot: item_id}, GearRules.item_name(item))


func admin_equip_armor_set(set_id: String) -> Dictionary:
	var index := ArmorData.SET_IDS.find(set_id)
	if index < 0:
		return {"ok": false, "message": "Unknown armor set."}
	var pieces := {}
	for slot in ArmorData.SLOTS:
		pieces[slot] = ArmorData.item_id(index, slot)
	return _admin_fit(pieces, "basic clothing" if set_id == "naked" else set_id + " armor")


func _admin_fit(pieces: Dictionary, title: String) -> Dictionary:
	if _client:
		return {"ok": false, "message": "The admin console is the host's."}
	if world == null or world.controller == null or world.warband == null or world.warband.lent:
		return {"ok": false, "message": "No local warband to equip."}
	var peer := local_peer()
	var body = world.controller.body_for_peer(peer)
	var player_id := int(world.controller.player_for_peer(peer))
	if not is_instance_valid(body) or not body.alive or body.downed or not world.warband.roster.has(player_id) \
			or (run_active and _inventory_owner(peer) == null):
		return {"ok": false, "message": "You need a living character to equip gear."}
	for slot: String in pieces:
		if not GearRules.allowed(State.ITEMS.get(pieces[slot], {}), slot):
			return {"ok": false, "message": "That piece cannot be equipped in this slot."}
	# Only armor has overlays. Stow them before the single armed notification
	# dresses the body and publishes the new kit, even for the same base item.
	if run_active:
		for slot: String in pieces:
			uncover_armor(peer, slot)
	var result: Dictionary = world.warband.fit_admin_gear(player_id, pieces)
	if result.ok:
		result.message = "Equipped %s." % title
	return result


## Grant one rank of a compatible ability to the selected player for this run.
func admin_give_ability(peer_id: int, ability_id: String) -> Dictionary:
	if _client:
		return {"ok": false, "message": "The admin console is the host's."}
	var run = players.get(peer_id)
	if not run_active or not is_instance_valid(run) or not run.gain_ability(ability_id):
		return {"ok": false, "message": "Select a usable, non-maxed ability in a live run."}
	var rank := int(run.ability_level(ability_id))
	var line := "%s  ·  Lv %d" % [str(AbilityRules.by_id(ability_id).name).capitalize(), rank]
	_publish_inventory(run)
	_status(line, 3.0)
	return {"ok": true, "level": rank, "message": line}


## Re-stand the three gates of the level the party is standing on. `roll` moves
## the board: the contracts are rolled again from a fresh route seed, so the
## party reads three different promises at three different prices.
func admin_stand_gates(roll: bool = false) -> Dictionary:
	if _client:
		return {"ok": false, "message": "The admin console is the host's."}
	if not run_active:
		return {"ok": false, "message": "No run is live."}
	if not (level_cleared or shop_level):
		return {"ok": false, "message": "Only a cleared level stands gates."}
	if not _opened.has("chest"):
		return {"ok": false, "message": "Claim the party's chests before raising gates."}
	_clear_props_of("portal")
	if roll:
		_gate_salt += 1
		_board_contracts = _gate_contracts(level + 1)
	elif _board_contracts.is_empty():
		_board_contracts = _gate_contracts(level + 1)
	_stand_gates(_board_contracts)
	var count := 0
	for prop in _props:
		if Props.prop_kind(prop) == "portal" \
				and not bool(Props.payload_of(prop).get("market", false)):
			count += 1
	var line := "%s  ·  %d gates" % ["ADMIN ROLL" if roll else "ADMIN", count]
	_status(line, 3.0)
	_broadcast_state()
	return {"ok": true, "gates": count, "rolled": roll, "message": line}


## Re-stand the level's boxes. `roll` re-rolls the promise itself - surface and
## tier - and writes it back into the contract, so the level is paid by the chest
## it now shows; a plain re-stand keeps the promise the party was already dealt.
## Either way every box is fresh, with its own three cards, and may be opened
## again.
func admin_stand_chests(roll: bool = false) -> Dictionary:
	if _client:
		return {"ok": false, "message": "The admin console is the host's."}
	if not run_active:
		return {"ok": false, "message": "No run is live."}
	if market_level:
		return {"ok": false, "message": "The market keeps no reward chest."}
	if not (level_cleared or shop_level):
		return {"ok": false, "message": "Only a cleared level stands a chest."}
	if stage == null or not is_instance_valid(stage):
		return {"ok": false, "message": "There is no island left to stand a box on."}
	# Re-deal an unclaimed boss bounty, never one the party has already banked.
	var restock_key := boss_level and _owed_chests.find_key(0) != null
	_clear_props_of("portal")
	_clear_props_of("chest")
	_clear_chest_books()
	var spec := _active_chest_spec()
	var copies := maxi(1, int(spec.get("mult", 1)))
	if roll and not boss_level:
		active_contract["chest"] = {"surface": "", "tier": Mods.RARITY_UNCOMMON if stage_index >= 1 else Mods.RARITY_COMMON, "mult": 1, "payout": Mods.PAYOUT_GEAR}
		spec = active_contract["chest"]
	var count := _stand_chests(restock_key, 0, true)
	var surface := ""
	var tier := str(spec.get("tier", Mods.RARITY_COMMON))
	var title := "WARDEN'S HOARD" if boss_level else "REWARD CHEST"
	if restock_key:
		title += " + KEY CHEST"
	elif _opens_island(level):
		title += " + DAMAGE CHEST"
	var line := "%s  ·  %s" % ["ADMIN ROLL" if roll else "ADMIN", title]
	_status(line, 3.0)
	_broadcast_state()
	return {"ok": true, "boxes": count, "rolled": roll,
		"surface": surface, "tier": tier, "message": line}


## Admin jumps preserve visited biome history and fill unvisited acts cleanly.
## Pass an optional `forced_biome` from `RUN_BIOMES` to jump directly into that realm.
func admin_goto_level(target: int, forced_biome: String = "") -> Dictionary:
	if _client:
		return {"ok": false, "message": "The admin console is the host's."}
	if not run_active:
		return {"ok": false, "message": "No run is live. Open one at the portal first."}
	if world == null or world.get("controller") == null:
		return {"ok": false, "message": "There is no world to stand a party in."}
	_cancel_door()
	var next := clampi(int(target), 1, FINAL_LEVEL)
	var next_island := int((next - 1) / LEVELS_PER_ISLAND)
	wave = int((next - 1) % LEVELS_PER_ISLAND) + 1
	stage_index = next_island
	var chosen := forced_biome if forced_biome in RUN_BIOMES else ""
	if chosen.is_empty():
		if next_island < visited_biomes.size():
			chosen = visited_biomes[next_island]
		else:
			var default_b: String = RUN_BIOMES[clampi(next_island, 0, RUN_BIOMES.size() - 1)]
			if default_b not in visited_biomes:
				chosen = default_b
			else:
				var rem := unvisited_biomes()
				chosen = rem[0] if not rem.is_empty() else default_b
	# Keep `visited_biomes` aligned with `next_island + 1` unique realms ending on `chosen`.
	var next_visited: Array[String] = []
	for vb in visited_biomes:
		if vb != chosen and next_visited.size() < next_island:
			next_visited.append(vb)
	for b: String in RUN_BIOMES:
		if next_visited.size() >= next_island:
			break
		if b != chosen and b not in next_visited:
			next_visited.append(b)
	next_visited.append(chosen)
	visited_biomes = next_visited
	run_biome_id = chosen
	biome_id = run_biome_id
	_route_rng.seed = (int(run_seed) ^ (next * 4177) ^ (_gate_salt * 104729)) \
		& 0x7fffffff
	var chest := {"surface": "", "tier": Mods.RARITY_LEGENDARY if next % BOSS_EVERY == 0 else (Mods.RARITY_UNCOMMON if next_island >= 1 else Mods.RARITY_COMMON),
		"mult": 1, "payout": Mods.PAYOUT_GEAR}
	active_contract = {
		"kind": _kind_for_level(next), "biome": biome_id,
		"faction": str(StageScript.biome(biome_id).faction),
		"trial": TRIAL_OPEN, "trial_params": {},
		"chest": chest, "label": _contract_label(chest, TRIAL_OPEN),
		"next_level": next,
	}
	_board_contracts.clear()
	_begin_island(biome_id)
	_begin_level()
	_broadcast_state()
	var line := "ADMIN  ·  LEVEL %d  ·  %s" % [level, floor_name(biome_id)]
	_status(line, 4.0)
	return {"ok": true, "level": level, "island": stage_index + 1, "message": line}


## Admin jump directly into any of the 5 main biomes (keeping the current floor)
## or into the optional Blood Pit (`arena`).
func admin_goto_biome(target_biome: String) -> Dictionary:
	if _client:
		return {"ok": false, "message": "The admin console is the host's."}
	if target_biome == "arena":
		return admin_goto_detour("arena")
	if target_biome not in RUN_BIOMES:
		return {"ok": false, "message": "Unknown biome: " + target_biome}
	if not run_active:
		start_run()
	return admin_goto_level(maxi(1, level), target_biome)


## Admin jump into an optional detour biome (`arena`), or redirect seamlessly
## when given one of the promoted main biomes.
func admin_goto_detour(detour_biome: String) -> Dictionary:
	if _client:
		return {"ok": false, "message": "The admin console is the host's."}
	if detour_biome in RUN_BIOMES:
		return admin_goto_biome(detour_biome)
	if not is_detour_biome(detour_biome):
		return {"ok": false, "message": "Unknown detour biome: " + detour_biome}
	if world == null or world.get("controller") == null:
		return {"ok": false, "message": "There is no world to stand a party in."}
	if not run_active:
		start_run()
	_cancel_door()
	var is_ba := detour_biome == "arena"
	var chest := {"surface": "", "tier": Mods.RARITY_LEGENDARY if stage_index >= 1 else Mods.RARITY_EPIC,
		"mult": 1, "payout": Mods.PAYOUT_GEAR}
	active_contract = {
		"kind": "combat", "biome": detour_biome,
		"faction": str(StageScript.biome(detour_biome).faction),
		"trial": TRIAL_OPEN,
		"trial_params": {"blood_arena": is_ba, "label": "2× Gold Bonus"},
		"chest": chest,
		"label": "OPTIONAL BONUS  ·  2× GOLD",
		"next_level": maxi(1, level),
		"blood_arena": is_ba, "optional": true,
	}
	_board_contracts.clear()
	_begin_island(detour_biome)
	_begin_level()
	_broadcast_state()
	var line := "ADMIN  ·  %s  ·  FLOOR %d" % [floor_name(detour_biome), level]
	_status(line, 4.0)
	return {"ok": true, "level": level, "biome": detour_biome, "message": line}


## Admin jump into the uncounted market on the current floor's board. It rolls
## the same next-level contracts a settled match would and enters the market.
func admin_goto_market() -> Dictionary:
	if _client:
		return {"ok": false, "message": "The admin console is the host's."}
	if not run_active:
		return {"ok": false, "message": "No run is live. Open one at the portal first."}
	if world == null or world.get("controller") == null:
		return {"ok": false, "message": "There is no world to stand a party in."}
	if level < 1 or level >= FINAL_LEVEL:
		return {"ok": false, "message": "There is no next level to shop before."}
	_cancel_door()
	_board_contracts = _gate_contracts(level + 1)
	_enter_market(run_biome_id, null)
	_stand_camp_props()
	var line := "ADMIN  ·  CAMP  ·  AFTER LEVEL %d" % level
	_status(line, 4.0)
	return {"ok": true, "level": level, "message": line}


## Close the run and put the party back on the square. No wipe is booked: the
## ledger records the runs a party loses, and this is not one.
func admin_goto_town() -> Dictionary:
	if _client:
		return {"ok": false, "message": "The admin console is the host's."}
	_cancel_door()
	if not run_active:
		return {"ok": true, "message": "Already in Hearthstead."}
	var reached := level
	# The guest tears down the island but books no loss. The normal admin
	# notice below tells both seats why they are back on the square.
	_broadcast({"t": "end", "reason": "town", "seed": run_seed, "level": reached})
	_close_run()
	var line := "ADMIN  ·  back to Hearthstead"
	_status(line, 4.0)
	return {"ok": true, "level": reached, "message": line}


## Take every prop of one kind off the island, with the books that go with it: a
## re-stood gate and a re-stood chest must not leave a spent serial behind.
func _clear_props_of(kind: String) -> int:
	if kind == "portal":
		_cancel_door() # The chosen gate's serial/contract is being withdrawn.
	var removed := 0
	for prop in _props.duplicate():
		if not is_instance_valid(prop) or Props.prop_kind(prop) != kind:
			continue
		var serial := int(prop.get_meta("serial", 0))
		_props.erase(prop)
		_props_by_serial.erase(serial)
		_opened.erase(serial)
		_users.erase(serial)
		_chest_paid.erase(serial)
		draft_offers.erase(serial)
		_owed_chests.erase(serial)
		shop_wares.erase(serial)
		_broadcast({"t": "prop_gone", "serial": serial})
		(prop as Node3D).hide()
		(prop as Node).queue_free()
		removed += 1
	return removed


## The chest books a fresh set of boxes starts without: what was paid, who took
## a helping, the drafts the last boxes dealt and the raise they gave.
func _clear_chest_books() -> void:
	_chest_paid.clear()
	_users.clear()
	draft_offers.clear()
	_owed_chests.clear()
	_opened.erase("chest")
	_level_raised = false
	_chest_touched = false


# --- reporting -------------------------------------------------------------

func _brood_pending() -> int:
	return _brood.pending() if _brood != null else 0


func state() -> Dictionary:
	return {
		"active": run_active,
		"biome": biome_id,
		"run_biome": run_biome_id,
		"visited_biomes": visited_biomes.duplicate(),
		"guest_biomes": _guest_biomes.duplicate(),
		"miniboss_active": _miniboss_active,
		"miniboss_title": _miniboss_title,
		"optin_boss_active": _optin_boss_state == 1,
		"variation": stage_variation,
		"seed": run_seed,
		"field": _floor_serial,
		"biome_name": floor_name(biome_id),
		"faction": str(StageScript.biome(biome_id).faction),
		"stage": stage_index + 1,
		"island": stage_index + 1,
		"level": level,
		"wave": wave,
		"level_in_island": wave,
		"levels_per_island": LEVELS_PER_ISLAND,
		"wave_active": wave_active,
		"cleared": level_cleared,
		"boss": boss_level,
		"boss_level": boss_level,
		"shop_level": shop_level,
		"market_level": market_level,
		"gates_open": _opened.has("chest"),
		"contract": active_contract,
		"trial": str(active_contract.get("trial", "")),
		"kind": _current_kind(),
		"gold": gold(),
		"keys": keys_earned,
		"kills": total_kills,
		"living": _live_mobs(),
		"party": players.size(),
		"roster": _roster.size(),
		"queue": _queue.size(),
		"brood_pending": _brood_pending(),
		"local_peer": local_peer(),
	}


func _status(text: String, seconds: float = 3.0) -> void:
	if world != null and world.get("hud") != null and world.hud.has_method("set_status"):
		world.hud.set_status(text, seconds)
	# A refusal or a bargain is the party's news, not the host's alone: the same
	# line goes to every guest so a press that did nothing says why there too.
	if not _client and not text.is_empty():
		_broadcast({"t": "notice", "text": text, "seconds": seconds})


## A personal line meant for one peer (bounds countdown, chest refusal, private
## upgrade confirmation) so another player's action does not clobber everyone's
## status banner.
func _notice_peer(peer_id: int, text: String, seconds: float = 3.0) -> void:
	if text.is_empty():
		return
	if _client or peer_id == local_peer():
		if world != null and world.get("hud") != null and world.hud.has_method("set_status"):
			world.hud.set_status(text, seconds)
		return
	var session = _session()
	if session != null and session.has_method("send_roguelite_to"):
		session.send_roguelite_to(peer_id, {"t": "notice", "text": text, "seconds": seconds})


## `Object.get` takes a property name and nothing else, while `Dictionary.get`
## takes a fallback. These three helpers keep the arena's many `bool(body.get(...,
## true))` reads from becoming a runtime error on a Node.
static func _flag(object, key: String, fallback: bool = false) -> bool:
	if object == null or not is_instance_valid(object):
		return fallback
	var value: Variant = object.get(key)
	return fallback if value == null else bool(value)


static func _num(object, key: String, fallback: float = 0.0) -> float:
	if object == null or not is_instance_valid(object):
		return fallback
	var value: Variant = object.get(key)
	return fallback if value == null else float(value)


func _world_bodies() -> Array:
	if world == null:
		return []
	var found: Variant = world.get("bodies")
	return found if found is Array else []
