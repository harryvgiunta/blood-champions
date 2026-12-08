class_name RunDirector
extends Node
## The run director: one endless run of levels from the Start Run Portal to the
## wipe that ends it, and the host-authoritative owner of everything inside it.
##
## What it owns: the run seed, the island being fought on, the level counter and
## its budget, the mobs it spawns (their names, factions, elites and bosses), the
## gold a run pays, the unlock keys a boss drops, the reward chests, the shop
## level and its rack, the portal on, and the downed/revive contract of co-op.
##
## What it does not own: damage (the shared `Combat` and the mob classes), health
## (the bodies), movement (the possession controller) or the upgrade engine (each
## player's `RoguelitePlayer`). It asks those systems and reports what happened.
##
## Co-op shape. The host runs the whole loop. Guests receive three kinds of
## reliable event - `state` (which level and island), `prop` (which chest, rack or
## portal exists, with its serial), and `mob` (a spawned hostile, named so the
## session's snapshots find it) - plus unreliable `fx` flashes. Their inputs
## arrive as requests: start, use a prop, choose a draft, buy a ware, rebind a
## hand, swap hands. No guest ever spawns a wave, rolls a chest or applies a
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
const Practice = preload("res://scripts/roguelite/admin_spawn_service.gd")
const Wildkin = preload("res://scripts/roguelite/bestiary_wildkin.gd")
const PlayerScript = preload("res://scripts/roguelite/run_player.gd")
const Props = preload("res://scripts/roguelite/roguelite_props.gd")
const ProcFx = preload("res://scripts/roguelite/proc_fx.gd")
const FortuneStrikes = preload("res://scripts/roguelite/fortune_strikes.gd")
const ProcProjectile = preload("res://scripts/roguelite/proc_projectile.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const ArmorLoot = preload("res://scripts/roguelite/armor_loot.gd")
const Weapons = preload("res://scripts/roguelite/weapon_registry.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const State = preload("res://scripts/player_state.gd")
const ArmorData = preload("res://scripts/armor_data.gd")
const CombatScript = preload("res://scripts/combat.gd")
const CorpseHold = preload("res://scripts/corpse_hold.gd")
const ArrowScript = preload("res://scripts/arrow.gd")
const PlayerArcher = preload("res://scripts/archer.gd")
const ThrownScript = preload("res://scripts/thrown_weapon.gd")
const WatcherScript = preload("res://scripts/warband/cage_watcher.gd")
const ArcherScript = preload("res://scripts/warband/watcher_archer.gd")
const CasterScript = preload("res://scripts/warband/watcher_caster.gd")
const DemonFireScript = preload("res://scripts/warband/demon_fire.gd")
const DevilScript = preload("res://scripts/devil_mob.gd")
const BloodSpawn = preload("res://scripts/roguelite/blood_spawn.gd")
const Brood = preload("res://scripts/roguelite/blood_spawn_brood.gd")
const FieldRelics = preload("res://scripts/roguelite/field_relics.gd")
const Fortune = preload("res://scripts/roguelite/fortune_pickup.gd")
const EliteConductor = preload("res://scripts/roguelite/elites/elite_conductor.gd")
const InfernalMirror = preload("res://scripts/roguelite/infernal_mirror.gd")
const CloneScript = preload("res://scripts/ranger_clone.gd")
const CloneAi = preload("res://scripts/clone_ai.gd")
## The board a shop level's recruiter stands on: who there is to buy, what they
## carry and what they cost (`scripts/warband/recruit_catalog.gd`).
const Recruits = preload("res://scripts/warband/recruit_catalog.gd")
const DamageNumbers = preload("res://scripts/damage_numbers.gd")

## A run is levels, endless. Every level is a wave; every tenth level is a boss;
## a market stands at 6, 16, 26 ... and the full shop at 9, 19, 29 ... - the
## market is the breath after five combat levels, the shop is the one before the
## boss. A depth block is ten levels of one island's ground, and every cleared
## level stands three gates - the wood, the cave and the pit - so the faction
## fought is the party's own choice, for as long as the band keeps standing.
const LEVELS_PER_ISLAND := 10
const BOSS_EVERY := 10
## The mid-block market: five combat levels first, then a smaller stall and one
## extra chest, no Weapon Rack. This is Crab's current five-combat-then-shop beat.
const MARKET_LEVEL := 6
## The full shop stands at 9, 19, 29 ... - always the level before the boss.
const SHOP_LEVEL := BOSS_EVERY - 1
## The market carries fewer wares than the full shop; both add `shop_offers`.
const MARKET_WARES := 2
const SHOP_WARES := 3
const COMPACTS_PER_STOP := 2
## Every stop stands a recruiter: a board of three bodies, one of each archetype,
## sold for gold and re-rolled on every level load. A recruit is bought for the
## run - it spends no deployment place and adds no pool to the island
## (`_player_count`) - and it dies for good (`WarbandBody.expendable`).
const SHOP_HIRES := 3
## The two island gates that stand their whole level on the map at once: the wood
## and the caves put every body the level is worth on the ground the frame the
## level opens, spread over it (`_field_crowd`), and the level is cleared by
## sweeping the map rather than by outlasting a queue. A gate not listed here
## feeds its crowd from the queue below, one body a beat; the pit does, because a
## clone is a duellist and a ring of them walked in together is a wall, not a
## fight.
const MAP_SWEEP_BIOMES := ["wilderness", "caves"]
## How far in from a wall a body of that crowd is posted, and how much ground the
## party's own line keeps clear of it. A crowd that stood on the party's heads
## would be an ambush, not a map to clear.
const MAP_SWEEP_MARGIN := 5.0
const MAP_SWEEP_PARTY_CLEAR := 9.0

## The live cap and the spawn cadence of a queued wave: a pit's wave is a queue
## that feeds the island, not a crowd dropped on one frame. The budget below is
## how many bodies the level is worth; the queue fields them one at a time.
## The level's opening rhythm, one wait per body, as tuned: the first waits ten
## seconds, the next nine, down to one. The ten entries are the low-level wave;
## every body past the tenth comes at the tail. The waits keep the front of the
## queue slow and turn quick only at the end - not a straight ten-to-one ramp.
## These are the tuned seconds; `spawn_interval` scales them by `LEVEL_LENGTH`.
const SPAWN_STEPS := [10.0, 9.0, 8.0, 7.0, 6.0, 5.0, 4.0, 3.2, 2.2, 1.0]
const PLACEMENT_RETRY_SECONDS := 0.5
## A level is half the fight it was tuned as. `LEVEL_LENGTH` scales the bodies a
## level spends and the waits between them together, so the clock halves with the
## count: half the mobs arrive at the same press a second, and the level is simply
## twice as short. One number, because a shorter level that kept its old queue
## would be a shorter level only after the tenth body.
const LEVEL_LENGTH := 0.5
## The tail a queued wave settles at, after that scale: every body past the
## tenth comes at this wait. The opening wait is `SPAWN_STEPS[0]` at the same
## scale, and only a level that queues a wave ever asks for it.
const SPAWN_TAIL := 1.0 * LEVEL_LENGTH
## The most bodies a queued level keeps on the field at once: ten at the opening
## depth block, two more per block and per extra connected player. A field with
## nothing on it pulls the next body in at once (`_tick_spawn`), so this is the
## ceiling on pressure, not a metronome. A level that stands its whole crowd
## (`MAP_SWEEP_BIOMES`) keeps no ceiling at all: its crowd is already on the map.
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
## fought in waves that fit the frame rather than in a crowd that does not. This
## is the pit's guard and nothing else: the wood and the caves stand their whole
## crowd the frame they open and never ask a frame for leave to do it
## (`MAP_SWEEP_BIOMES`), so what the ground holds there is the level's own.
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
## The run opens under its own line. Level one is the first wave a new player
## swings at, so the health dial starts 30% under the curve above and is back on
## it by the opening island's last level: the ramp is the first island's own
## length, so the next island keeps the curve untouched. Only the pool is eased -
## `rate` is not, because a soft opening is a shorter fight, not a slower one.
const OPENING_HEALTH_SCALE := 0.7

## The island's edge is not a wall. A body may walk out past the treeline into the
## fog - the ground runs `RogueliteStage.OUTER_DEPTH` further - and this is what
## answers for it: a warning first, and then the middle of the map and a share of
## whatever life the body has left. `BOUNDS_COST` is a share of the *current* pool,
## so it can never be the blow that kills somebody.
const BOUNDS_SECONDS := 6.0
const BOUNDS_COST := 0.3

## The peer id an AI-driven body is filed under: a squadmate has no peer, so the
## run files it at `ALLY_PEER_BASE` + its mercenary id (`_peer_of_merc`). A real
## peer is a human at the table, and only humans scale the island (`_player_count`).
# ENet assigns humans positive 31-bit IDs, not consecutive seat numbers.
const ALLY_PEER_BASE := 1 << 31

## The three factions and what every biome fields. `cost` is the budget a body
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
	],
	"demons": [
		{"kind": "devil", "species": "spawn", "cost": 1.0, "weight": 5},
		{"kind": "devil", "species": "hell_goat", "cost": 2.0, "weight": 4},
		{"kind": "devil", "species": "succubus", "cost": 3.0, "weight": 3},
		{"kind": "devil", "species": "beast", "cost": 3.5, "weight": 2},
		{"kind": "devil", "species": "gargoyle", "cost": 4.5, "weight": 1},
	],
	# The pit fields its own: a wave of blood clones, never a watcher. Each
	# biome's table is its faction and nothing borrowed from another island.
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

## The boss each faction sends on its last wave.
const BOSSES := {
	"watchers": {"kind": "archer", "species": "hollow_warden", "cost": 10.0, "boss": true},
	"demons": {"kind": "devil", "species": "gargoyle", "cost": 10.0, "boss": true},
	"clones": {"kind": "clone", "species": "", "cost": 10.0, "boss": true},
}

## The three gates every cleared level stands, and the one the party takes is the
## island it fights next. Nothing cycles any more: the choice is the player's, so
## a run is the sequence of doors they walked through.
const GATES := [
	{"biome": "wilderness", "faction": "watchers"},
	{"biome": "caves", "faction": "demons"},
	{"biome": "arena", "faction": "clones"},
]

## A gate is a contract now: a destination, a trial, and the chest the next
## level keeps. Trials are the only combat modifiers in this first slice; the
## opening/elite/swarm three are enough to make the choice read without adding
## a new objective.
const TRIAL_OPEN := "open"
const TRIAL_ELITE := "elite"
const TRIAL_SWARM := "swarm"
const TRIALS := [TRIAL_OPEN, TRIAL_ELITE, TRIAL_SWARM]
const TRIAL_LABEL := {
	TRIAL_OPEN: "OPEN",
	TRIAL_ELITE: "ELITE",
	TRIAL_SWARM: "SWARM",
}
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
const FACTION_TUNING := {
	"watchers": {"health": 1.0, "rate": 1.0, "damage": 1.0},
	"demons": {"health": 1.45, "rate": 1.05, "damage": 1.35},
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
## Where the three gates stand: a shallow arc past the reward cluster, 24 degrees
## between neighbours so the arches never touch and a line of sight from the
## chest reads all three.
const GATE_REACH := 9.5
const GATE_FAN := 0.4189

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
## The island a level stands on, 0-based. It is `(level - 1) / LEVELS_PER_ISLAND`.
var stage_index := 0
var biome_id := "wilderness"
## How many islands of each biome this run has stood: the count is that biome's
## next variation (`RogueliteStage.VARIATIONS`), so crossing into the same ground
## again walks on to the next of its four levels.
var _variations: Dictionary = {}
## The level inside its island, 1..10. The global level is
## `stage_index * LEVELS_PER_ISLAND + wave`.
var wave := 0
var level := 0
var wave_active := false
## The level has been fought out and its rewards stand on the dirt.
var level_cleared := false
var boss_level := false
# Settle the faction boss's spent casualty receipt outside the damage stack,
# after the wipe check (a final rupture can hit both sides).
var _boss_fell := false
## A market or the full shop: an optional brood outside the protected stalls.
## `market_level` is the light version at level 6; `shop_level` is true for both.
var shop_level := false
var market_level := false
## A guest's copy of the host's purse. The host reads its own `Warband` total;
## a guest cannot see that machine's `PlayerState`, so the wire carries the total
## after every change and this is what the plate reads.
var gold_mirror := 0
var total_kills := 0
var keys_earned := 0
var draft_offers: Dictionary = {} # serial -> {peer_id: Array[String]}
var shop_wares: Dictionary = {}   # serial -> Array[Dictionary]
var _focused_detail: Props.ItemDetail
var _focus_cover := PhysicsRayQueryParameters3D.new()
## The recruiter's board each stop stood: serial -> Array[Dictionary] of
## `RecruitCatalog.offer` rows. Rolled with the stall's rack, on the level load.
var recruit_board: Dictionary = {} # serial -> Array[Dictionary]
## The contract the current level was fought under: its trial and the chest it
## promised. Set at run start, then by the gate the party takes.
var active_contract: Dictionary = {}
var _trial_budget_mult := 1.0
var _trial_live_cap_add := 0
var _trial_extra_elites := 0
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
## Which bodies have already been paid the chest's gold/armour. A choice chest
## is opened again by the same body until it picks; the payout happens once.
var _chest_paid: Dictionary = {}
## Outstanding end-of-floor rewards, serial -> actual owner. Opening a lid
## revives once. Only a settled pick (or a no-choice payout) clears the debt.
## Wild caches and leftovers were not dealt for this floor and do not gate it.
var _owed_chests: Dictionary[int, int] = {}
## True once this level's first reward chest has raised the downed.
var _level_raised := false

var _rng := RandomNumberGenerator.new()
var _fortune_rng := RandomNumberGenerator.new()
var _saved: Dictionary = {}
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
## Every body this level rolled, in the order it was rolled. A queued level
## drains it a body at a time; a level that stands its whole crowd has already
## spent it (`_field_crowd`), and it is kept so the level's own worth - the status
## line, the admin board, a test - is readable after the ground holds it.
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
var _serial := 0
var _mob_serial := 0
var _down_clock := 0.0
## Weapon state can reach a guest before its body is seated. Key by merc, not
## peer: a late rider can take over the same body's run.
var _pending_hands: Dictionary = {}
## Standing damage fields: a shot's own aura, a thrown void, a body's shockwave.
## One list, ticked at four a second, so a zone costs a dictionary and not a node.
var _zones: Array = []
## Open bleeds: one dictionary per body, ticked at four a second. A bleed is a
## hit's own delayed wound, not a zone: it follows the body it opened.
var _bleeds: Array = []
## Bodies put down since the last Bonus Chests payout.
var _chest_kills := 0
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
	if world != null and world.get("controller") != null:
		world.controller.possession_changed.connect(_on_runner_seated)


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
func run_of_merc(merc_id: int) -> Variant:
	if merc_id <= 0:
		return null
	for peer in players:
		var run = players[peer]
		if run != null and is_instance_valid(run) and int(run.merc_id) == merc_id:
			return run
	return null


## The armour a run has put on `merc_id`, `{slot: piece}`, empty when no run
## owns that body. The player page displays it over the wardrobe's own kit.
func armor_for_merc(merc_id: int) -> Dictionary:
	var run = run_of_merc(merc_id)
	if run == null:
		return {}
	var raw: Variant = run.armor
	return raw if raw is Dictionary else {}


## The actual two wrists on the raised set; the stowed set is not an off-hand.
func hands_for_merc(merc_id: int) -> Dictionary:
	var run = run_of_merc(merc_id)
	if run == null:
		return {}
	return {"main": run.active_weapon_id(), "off": run.offhand_ids[run.active_set]}


## The skill keys the run's own upgrades have bought the body this session, 0
## outside a run: `Widened Bar` is one per stack and the rig clamps the row at
## `AbilityRules.MAX_SLOT_COUNT`. The screen draws the row the fight fires, so it
## reads the same figure the body was dressed with.
func bar_keys_for_merc(merc_id: int) -> int:
	var run = run_of_merc(merc_id)
	if run == null or run.engine == null:
		return 0
	return clampi(int(run.engine.stat("hotbar_slots")), 0,
		AbilityRules.MAX_SLOT_COUNT - AbilityRules.SLOT_COUNT)


## The upgrades the run has taken on a body, in the pool's own order: one row per
## card with its stack count. Empty outside a run, which is what the screen says
## when no island is live.
func upgrades_for_merc(merc_id: int) -> Array[Dictionary]:
	var run = run_of_merc(merc_id)
	if run == null or run.engine == null:
		return []
	return run.engine.mod_list()


func local_peer() -> int:
	if world == null or world.get("controller") == null:
		return 1
	return int(world.controller.local_peer_id)


func party_size() -> int:
	var session = _session()
	if session != null and session.has_method("peer_count"):
		return maxi(1, int(session.peer_count()))
	# Offline, the wave belongs to one soul even when the square lent a squad:
	# the budget contract is per *connected player*, and an AI body is not one.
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


func _request_door(biome: String, chosen_seed: int, index: int, target: int,
		variation: int, contract: Dictionary) -> void:
	_next_ticket += 1
	var plan := {"t": "gate_prepare", "ticket": _next_ticket, "biome": biome,
		"seed": chosen_seed, "index": index, "level": target, "variation": variation}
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
	await job.prepare(plan.biome, plan.seed, plan.index, plan.variation)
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
	var starting: bool = plan.level == 1
	if party.is_empty() or (starting and run_active) or (not starting and (
			not run_active or level + 1 != plan.level or run_seed != plan.seed
			or not (level_cleared or shop_level) or not _opened.has("chest"))):
		_cancel_door()
		return
	_stage_ticket = plan.ticket
	if starting:
		_open_run(plan.seed, party, job.stage)
	else:
		_enter_level(plan.level, plan.index, plan.biome, contract, true, job.stage)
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
	if plan.biome not in MAP_SWEEP_BIOMES or step in [MARKET_LEVEL, SHOP_LEVEL]:
		return
	var dice := RandomNumberGenerator.new()
	var rites := RandomNumberGenerator.new()
	if plan.level == 1:
		dice.seed = plan.seed
		rites.seed = plan.seed ^ RITE_SALT
	else:
		dice.state = _rng.state
		rites.state = _rite_rng.state
	var params: Dictionary = contract.get("trial_params", {})
	var budget := _budget_at(plan.index, step, float(params.get("budget_mult", 1.0)))
	var extra := int(params.get("extra_elites", 0))
	var party := _collect_party()
	var skip := job.stage.entry_posts(party.size())
	_opening = {"dice": dice.state, "rites": rites.state, "budget": budget, "extra": extra, "skip": skip}
	var rolls := _roll_wave(plan.level, plan.biome, budget, extra, dice, rites)
	var posts := _crowd_posts(job.stage, plan.seed, plan.level, rolls.size(), skip)
	_opening.merge({"rolls": rolls, "after_dice": dice.state, "after_rites": rites.state, "posts": posts})
	var serial := 0 if plan.level == 1 else _mob_serial
	job.phase = "Mustering"
	await job._next_frame()
	for i in posts.size():
		var spec := rolls[i]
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
	if not _primed.is_empty() and _door.biome in MAP_SWEEP_BIOMES:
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
			_register_replica(e.name, mob)
		else:
			apply_event(e)
	for row in ready_bodies.values():
		row[0].queue_free()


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
	_loading.text = "%s  ·  %s" % [StageScript.biome(_door.biome).name,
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
	var session = _session()
	if session != null and session.has_signal("peer_left") and not session.peer_left.is_connected(_on_reward_owner_left):
		session.peer_left.connect(_on_reward_owner_left)
	run_seed = chosen_seed
	_rng.seed = run_seed
	run_active = true
	run_started.emit()
	stage_index = 0
	_variations.clear()
	wave = 1
	level = 1
	level_cleared = false
	shop_level = false
	market_level = false
	boss_level = false
	# The purse is not reset: gold is the player's, and a run spends what the
	# town's racks, vendors and bosses have filled.
	total_kills = 0
	keys_earned = 0
	draft_offers.clear()
	shop_wares.clear()
	recruit_board.clear()
	_chest_paid.clear()
	active_contract = _starter_contract()
	_route_rng.seed = run_seed
	_rite_rng.seed = run_seed ^ RITE_SALT
	_fortune_rng.seed = run_seed ^ 0x4672746e
	_gate_salt = 0
	_trial_budget_mult = 1.0
	_trial_live_cap_add = 0
	_trial_extra_elites = 0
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
	_serial = 0
	_mob_serial = 0
	_blood_serial = 0
	# The run holds the skills now: the last run's set is gone before the first
	# body is dressed, so no island starts with what the last one paid.
	var warband = world.get("warband") if world != null else null
	if warband != null:
		warband.begin_run()
	_begin_island(_first_biome(), built, prepared)
	_begin_level()
	_broadcast_state()


func _first_biome() -> String:
	# The wood always opens the run: it is the one island that teaches the loop
	# before a demon or a clone asks a harder question.
	return "wilderness"


## Stand a new island under the party: the biome changes, the bodies move in and
## a fresh runtime takes the rack's pair. The level itself is begun separately,
## so a shop level and a boss level use the same ground.
func _begin_island(new_biome: String, field: Array = [], prepared: RogueliteStage = null) -> void:
	biome_id = new_biome
	# A new island is a new edge: nothing counted outside the last one applies.
	_outside.clear()
	_outside_notice = 0.0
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
		var devils: Array[String] = []
		for row: Dictionary in FACTIONS[faction] + [BOSSES.get(faction, {})]:
			var species := str(row.get("species", ""))
			match str(row.get("kind", "")):
				"watcher", "archer", "caster":
					if WatcherVisual.SPECIES.has(species):
						DevilScript.Visual.warm_fitted(WatcherVisual.SPECIES[species])
				"devil": devils.append(species)
		DevilScript.warm_creatures(devils)


## Begin the level the run's counters currently name. A combat level rolls its
## wave; the shop level rolls nothing and stands the stalls; the boss level rolls
## the boss and its escort. On the wood and the caves the whole wave is posted on
## the map at once (`_field_crowd`); on the pit it is queued and fed in.
func _begin_level() -> void:
	_floor_serial += 1
	level = stage_index * LEVELS_PER_ISLAND + wave
	market_level = wave == MARKET_LEVEL
	shop_level = market_level or wave == SHOP_LEVEL
	boss_level = wave == BOSS_EVERY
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
	_apply_contract()
	if shop_level:
		# Guests clear the previous level's props on this state, before the new
		# stop's chests arrive.
		_broadcast_state()
		var stop_chest := _spawn_shop_level(market_level)
		_prepare_brood()
		var line := "Kit up and claim your chest to reveal the boss gates."
		if market_level:
			line = "Trade at the stall and claim your chest to reveal the gates."
		_status(line, 5.0)
		# The allies pick after the stop's line, exactly as they do after a wave.
		var stop_payout := str(stop_chest.get("payout", ""))
		if stop_payout == Mods.PAYOUT_CARDS or stop_payout == Mods.PAYOUT_SKILLS:
			_draft_ai(str(stop_chest.get("surface", "")), str(stop_chest.get("tier", "")))
		return
	wave_active = true
	# State owns teardown on a guest. Announce the new field BEFORE its first
	# reliable mob event, or the following state discards the new map sweep.
	_broadcast_state()
	var budget := wave_budget()
	if not _opening.is_empty() and _opening.dice == _rng.state and _opening.rites == _rite_rng.state \
			and _opening.budget == budget and _opening.extra == _trial_extra_elites:
		_rng.state = _opening.after_dice
		_rite_rng.state = _opening.after_rites
		_queue = _opening.rolls
	else:
		_queue = _roll_wave(level, biome_id, budget, _trial_extra_elites, _rng, _rite_rng)
	_roster = _queue.duplicate()
	_prepare_brood()
	# The wood and the caves stand the level on the ground it is fought on: every
	# body of the roster is posted across the map before the level's first drawn
	# frame, and what clears it is the map, not a queue.
	if stands_whole_map():
		_field_crowd()
	else:
		_spawn_clock = spawn_interval(0)
	if field_relics != null:
		field_relics.begin_floor()
	# The combat plate owns the live count; a birth or rupture changes it.
	# Don't keep a stale opening faction tally beside the actual total.
	var order := "Sweep the ground and its nests." if stands_whole_map() else "Hold the pit against the brood."
	_status("Defeat the faction boss to claim its hoard." if boss_level else order)
	_broadcast_state()


# Both the private entry and a direct tool roll exactly this roster. Preview
# dice are independent: cancelling a door cannot spend the live field's RNG.
func _roll_wave(at_level: int, biome: String, budget: float, extra: int,
		dice: RandomNumberGenerator, rites: RandomNumberGenerator) -> Array[Dictionary]:
	var rolled: Array[Dictionary] = []
	var step := posmod(at_level - 1, LEVELS_PER_ISLAND) + 1
	if step == BOSS_EVERY:
		var boss: Dictionary = BOSSES[StageScript.biome(biome).faction].duplicate(true)
		rolled.append(_draw_rite(boss, at_level, rites))
		budget -= 10.0
	elif step >= 2:
		extra += 1
	for _i in extra:
		var elite := _draw_spec(true, at_level, biome, dice, rites)
		if not elite.is_empty():
			rolled.append(elite)
			budget -= float(elite.cost)
	while budget > 0.0:
		var spec := _draw_spec(false, at_level, biome, dice, rites)
		if spec.is_empty():
			break
		rolled.append(spec)
		budget -= maxf(0.5, float(spec.cost))
	return rolled


func _prepare_brood() -> void:
	if _client or not is_instance_valid(stage):
		return
	var fixtures: Array[Vector3] = []
	if shop_level:
		for prop in _props:
			if is_instance_valid(prop):
				fixtures.append(prop.global_position)
		# Reserve safe ground for the exits now, without creating any visible
		# doorway, label, lamp, collider or interaction before the chests settle.
		for slot in GATES.size():
			fixtures.append(stage.gate_point(slot, GATE_FAN, GATE_REACH))
		fixtures.append_array(stage.entry_posts(maxi(1, players.size())))
	var seed_value := (run_seed ^ (level * 104729) ^ biome_id.hash()) & 0x7fffffff
	_brood = Brood.new(seed_value, level, boss_level, shop_level, _party_ground(), fixtures)


## Whether this level stands its whole crowd on the map the frame it opens.
func stands_whole_map() -> bool:
	return MAP_SWEEP_BIOMES.has(biome_id)


## Stand every body the level rolled on the ground at once, spread across it, and
## empty the queue in the same call. The level's clear condition is then the
## map's own - the last body on it - instead of a queue that still owes bodies.
func _field_crowd() -> void:
	var count := _queue.size()
	if count == 0:
		return
	var skip := _party_ground()
	var posts: Array[Vector3]
	if not _opening.is_empty() and _opening.posts.size() == count and _opening.skip == skip:
		posts = _opening.posts
	else:
		posts = _crowd_posts(stage, run_seed, level, count, skip)
	for index in posts.size():
		var spec: Dictionary = _queue[index]
		_spawn_spec(spec, posts[index])
	# A physically full floor cannot stack the excess at an unchecked post.
	# Keep the exact unpaid suffix on the normal queue until room opens up.
	_queue = _queue.slice(posts.size())
	_spawn_done = posts.size()
	_spawn_clock = 0.0


func _crowd_posts(ground, chosen_seed: int, target: int, count: int, skip: Array[Vector3]) -> Array[Vector3]:
	_crowd_rng.seed = chosen_seed * 31 + target
	var posts: Array[Vector3] = []
	if is_instance_valid(ground):
		posts = ground.spread_points(_crowd_rng, count, skip, MAP_SWEEP_MARGIN, MAP_SWEEP_PARTY_CLEAR)
	return posts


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


## A shop stop stands its business before the optional perimeter hatch. Trading
## and the gates never depend on clearing it. Only the full shop carries a rack.
## Answers the chest promise it stood, so the allies can read their card off it.
func _spawn_shop_level(market: bool = false) -> Dictionary:
	var wares := _shop_wares(market)
	var shop_payload := {
		"wares": wares,
		"market": market,
		"label": "THE MARKET" if market else "THE SHOP ISLAND",
	}
	# The stop's business is one cluster: the stall, the rack (full shop only) and
	# the chest stand a few paces apart, with the three gates beyond them.
	var shop = _spawn_prop("shop", stage.reward_point(0, 4, 3.2), shop_payload)
	if shop != null:
		shop_wares[int(shop.get_meta("serial"))] = wares
		_broadcast_prop(shop, "shop", shop_payload)
	# The recruiter stands his own desk at every stop, market or shop: three bodies
	# for sale, re-rolled with this level, on the fourth place of the cluster's own
	# ring - across from the stall, so a body reading one is not inside the other's
	# reach.
	var hires := _shop_hires()
	var recruiter_payload := {
		"hires": hires,
		"market": market,
		"label": "THE RECRUITER",
	}
	var recruiter = _spawn_prop("recruiter", stage.reward_point(3, 4, 3.2),
		recruiter_payload)
	if recruiter != null:
		recruit_board[int(recruiter.get_meta("serial"))] = hires
		_broadcast_prop(recruiter, "recruiter", recruiter_payload)
	if not market:
		var rack = _spawn_prop("rack", stage.reward_point(1, 4, 3.2), {})
		if rack != null:
			_broadcast_prop(rack, "rack", {})
	# Every stop offers one more upgrade: the safe level is also the breath
	# before the wall, and the chest is the one prop that deals one. Its surface
	# and tier are the route's own roll on this level, so a party that walks in
	# twice in the same seed reads the same promise.
	var chest_slot := 1 if market else 2
	var promise := _stand_stop_chest(chest_slot, maxi(1, player_peers().size()))
	_reveal_gates_if_ready()
	return promise


func _build_stage(prepared: RogueliteStage = null) -> void:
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
	# Which of the biome's four levels this island is. The count is per biome and
	# only ever climbs, so a party that crosses into the same ground twice stands
	# on a different one of the four until they have seen them all, and then round
	# again - not the same level with a new seed.
	var variation := int(_variations.get(biome_id, 0))
	_variations[biome_id] = variation + 1
	if prepared == null:
		stage.build(biome_id, run_seed, stage_index, variation)
	# The host moves the whole party onto the lift in this call. A guest's
	# position snapshot arrives separately: let its camera cull the square
	# until that player's view has actually left town.
	if not _client and world != null and world.get("town") is Node3D:
		world.town.hide()
	if world != null and world.get("atmosphere") != null:
		stage.apply_lighting(world.atmosphere)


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


func _move_party_in(field: Array) -> void:
	var posts: Array[Vector3] = stage.entry_posts(field.size()) if stage != null else []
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
				"weapon": str(body.rig.get("weapon")) if body.get("rig") != null else "",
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
		if body.has_method("revive_from_downed") and _flag(body, "downed", false) \
				and not _flag(body, "expendable", false):
			# The walk onto the island stands a soul up at full health; a hireling
			# on his chest is the ten seconds' business and is not carried in.
			body.revive_from_downed(1.0)


## One runtime per body. The loadout it applies is the body's own kit, read out of
## the inventory through `hand_pair_for`: the two weapon sets the town's page
## shows are the two hands the island carries, without the campaign's roster ever
## being written.
func _spawn_runners() -> void:
	# A body that already has a runtime keeps it: the mods are the *run's*, not
	# the island's, and a fresh engine on every portal would delete the draft the
	# party just fought for. The copy has to be a real one - a Dictionary is a
	# reference, so `players` on its own is emptied by the `clear()` below and
	# every body would walk onto the next island with an empty engine.
	var previous := players.duplicate()
	players.clear()
	for body in _world_bodies():
		if not is_instance_valid(body) or not _flag(body, "alive", true):
			continue
		var merc := _merc_of(body)
		var peer := _peer_of_merc(merc)
		var run = null
		for old_peer in previous:
			var candidate = previous[old_peer]
			if candidate != null and is_instance_valid(candidate) and candidate.body == body:
				run = candidate
				break
		if run != null and is_instance_valid(run):
			run.director = self
			run.peer_id = peer
			run.merc_id = merc
			players[peer] = run
			if body.get("combat") != null:
				body.combat.ammo_gate = Callable()
			_apply_hands(run, run.active_set)
			continue
		_add_runner(body, peer, merc)


func _add_runner(body, peer: int, merc: int) -> void:
	var pair := hand_pair_for(merc)
	var run = PlayerScript.new()
	world.add_child(run)
	var raised := int(world.warband.roster.active_weapon_set(merc))
	run.bind(body, self, peer, merc, pair[0], pair[1], raised)
	_read_offhands(run)
	if not run.set_usable(raised) and run.set_usable(1 - raised):
		run.active_set = 1 - raised
	players[peer] = run
	if body.get("combat") != null:
		body.combat.ammo_gate = Callable()
	_apply_hands(run, run.active_set)
	if _pending_hands.has(merc):
		_receive_hands(_pending_hands[merc])
	if not _client:
		if float(body.health) <= 1.0:
			body.health = float(body.max_health)


## A guest's seat can arrive after the island (and, on a replica, after the
## first state packet). Deal future chests to the rider, keeping the body's
## existing upgrades if it was already on the field.
func _on_runner_seated(peer: int, merc: int) -> void:
	if not run_active or not is_instance_valid(stage):
		return
	var previous = players.get(peer)
	if is_instance_valid(previous):
		if int(previous.merc_id) == merc:
			return
		_rekey_runner(previous, ALLY_PEER_BASE + int(previous.merc_id))
	if merc <= 0:
		return
	var body = world.controller.body_for_peer(peer)
	var run = player_for(body)
	if run != null:
		_rekey_runner(run, peer)
		_apply_hands(run, run.active_set)
	elif is_instance_valid(body):
		if not _client:
			_move_party_in([body])
		_add_runner(body, peer, merc)


func _rekey_runner(run, peer: int) -> void:
	var old := int(run.peer_id)
	players.erase(old)
	run.peer_id = peer
	players[peer] = run
	if _outside.has(old):
		_outside[peer] = _outside[old]
		_outside.erase(old)


## The two weapons a body carries into the run: the inventory's own hands, one per
## weapon set, in that order. Never a ledger and never a
## default pair - a body whose kit holds nothing walks in with empty hands.
func hand_pair_for(merc_id: int) -> Array[String]:
	var warband = world.get("warband") if world != null else null
	return Weapons.hand_pair(warband.roster if warband != null else null, merc_id)


func _read_offhands(run) -> bool:
	var changed := false
	for index in 2:
		var pair: Dictionary = world.warband.roster.weapon_set_pair(run.merc_id, index)
		# Don't duplicate an off-hand weapon promoted into an empty main hand.
		var off := str(pair.off) if str(pair.main) == run.weapon_ids[index] else ""
		if run.offhand_ids[index] != off:
			run.offhand_ids[index] = off
			changed = true
	return changed


func _merc_of(body) -> int:
	if world == null or world.get("controller") == null:
		return -1
	return int(world.controller.merc_of(body))


func _peer_of_merc(merc_id: int) -> int:
	if world == null or world.get("controller") == null:
		return 1
	for peer in world.controller.possessing_peers():
		if int(world.controller.merc_for_peer(peer)) == merc_id:
			return int(peer)
	# An unpossessed squadmate fights under its own mercenary id.
	return ALLY_PEER_BASE + maxi(1, merc_id)


## How many human souls are in the party. The island's pools scale with this and
## with nothing else: an AI body - a squadmate the town's desk swore, or a body
## hired off the shop's own board - fights the same wave a lone soul does, so
## buying help makes the fight longer to win, never newer to survive.
func _player_count() -> int:
	var count := 0
	for peer in players:
		if int(peer) < ALLY_PEER_BASE:
			count += 1
	return maxi(1, count)


## Dress the body for one hand without touching the roster: the campaign's kit
## keeps its armour, trinkets and copies; only the held piece and the pose change.
## An empty hand dresses the body bare rather than leaving the other hand's piece
## in it under this hand's name.
func _apply_hands(run, index: int) -> void:
	if run == null or not is_instance_valid(run) or run.body == null or index not in [0, 1]:
		return
	if _dress_weapon(run.body, run.merc_id, run.weapon_ids[index], run.offhand_ids[index]):
		run.active_set = index
		run.apply_stats()


## A roster/host snapshot or a possession change refreshes the same live run
## body in its *raised* hand. Neither the run engine nor its clocks are reset.
func refresh_runner_gear(body) -> bool:
	var run = player_for(body) if run_active else null
	if run == null:
		return false
	var changed := false
	if not _client:
		# A real fit can also take a piece from a different runner. Its raised
		# index stays run-local, but a donor cannot keep attacking with the copy.
		var ids := hand_pair_for(run.merc_id)
		if ids != run.weapon_ids:
			run.set_weapons(ids)
			changed = true
		if _read_offhands(run):
			changed = true
	_apply_hands(run, run.active_set)
	if changed:
		_broadcast(_hand_event(run, "hands"))
		state_changed.emit()
	return true


## Put one weapon in a body's hands while keeping everything else it wears. The
## roster is never written: a run's weapons are the run's, and the piece the
## campaign gave the body is still in its ledger when the island is done with it.
## An empty `weapon_id` is a bare hand, which is what a body whose kit carries no
## piece for that hand really holds.
func _dress_weapon(body, merc_id: int, weapon_id: String, off_id: String = "") -> bool:
	if body == null or not is_instance_valid(body):
		return false
	if not weapon_id.is_empty() and not Weapons.has(weapon_id):
		return false
	var gear: Dictionary = {}
	if world != null and world.get("warband") != null and merc_id > 0:
		gear = world.warband.roster.equipped_of(merc_id)
	# Armour a chest handed out in this run sits over the roster's kit for the
	# length of the run: a hand flip re-dresses the body, and the pieces the
	# party won on the island must not fall back to the wardrobe's set.
	var run = player_for(body)
	var pieces := {}
	for armor_slot in ArmorData.SLOTS:
		var won: Dictionary = run.armor_piece(str(armor_slot)) \
			if run != null and is_instance_valid(run) else {}
		if not won.is_empty():
			pieces[armor_slot] = int(won.get("set", ArmorData.NONE))
			continue
		var item_id := str(gear.get(str(armor_slot), ""))
		pieces[armor_slot] = int((State.ITEMS.get(item_id, {}) as Dictionary).get("set", ArmorData.NONE))
	var loadout := State.build_loadout(weapon_id, off_id, pieces, {"off": off_id}, true)
	if world != null and world.get("warband") != null and int(body.peer_id) > 0:
		loadout["starter_choices"] = world.warband.starter_choices(merc_id, weapon_id, off_id)
	if body.get("rig") != null and body.rig.has_method("apply_loadout"):
		# The player's equipped abilities ride into the run beside the piece: a
		# run body is still that mercenary's body, and a hand flip re-dresses it,
		# so the list has to come from the roster here or the bar would empty
		# every time the hands changed. It is read through the run, which drops
		# every skill this island has not paid.
		if world != null and world.get("warband") != null and merc_id > 0 \
				and body.rig.has_method("set_ability_loadout"):
			body.rig.set_ability_loadout(
				world.warband.ability_loadout(merc_id))
		body.rig.apply_loadout(loadout)
	if body.get("combat") != null:
		body.combat.stop()
	return true


## What a body wears right now, in the shape the loot's floor reads. The rig is
## the truth: a piece won from an earlier chest is already on it, so the next
## chest cannot roll under it.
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


## The catalog piece leaving the chest. Presentation only: it is already worn,
## and guests draw the same flight from the host's `armor` event.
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


## TAB inside a run. The campaign's swap is a roster verb; an arena run's swap is
## the other hand of the same kit, and it is the host's to make for a guest.
func swap_hands(body) -> void:
	var run = player_for(body)
	if run == null:
		return
	# Cursed Arsenal locks the *pieces*, not the hands: the pair cannot be
	# replaced for the rest of the run, but a body still reaches both of them.
	var next := 1 - int(run.active_set)
	# A bare set can be selected and fitted at the field armorer. Only two
	# completely bare sets leave nothing to swap.
	if not run.set_usable(next) and not run.set_usable(run.active_set):
		return
	if _client:
		send_request({"t": "swap"})
		_apply_hands(run, next)
		state_changed.emit()
		return
	_apply_hands(run, next)
	_broadcast(_hand_event(run, "hands"))
	# The page and the bar read the hand that is up: without this the character
	# screen still names the other piece and the keys still draw the skills only
	# the hand that is now stowed can fire.
	state_changed.emit()


## A field rack row remains usable only within reach of the full shop's rack.
func at_field_armorer(actor) -> bool:
	if not run_active or not shop_level or market_level or not is_instance_valid(actor):
		return false
	var prop := nearest_prop(actor.global_position, INTERACT_REACH, actor)
	return is_instance_valid(prop) and Props.prop_kind(prop) == "rack" \
		and absf(actor.global_position.y - prop.global_position.y) <= 2.0


## The authoritative armory just fitted the real set. Project that exact pair
## into the runner and guests; neither this nor the replica spends money.
func show_armory_hand(actor, _weapon_id: String) -> void:
	var run = player_for(actor)
	if run == null:
		return
	_show_worn_pair(run, int(world.warband.roster.active_weapon_set(run.merc_id)))


## Fit the admin grant from the stash, then project the resulting kit exactly
## as for the armory. No personally unlocked issue happens on this path.
func _wear_hand(run, slot: String, weapon_id: String) -> Dictionary:
	var warband = world.get("warband") if world != null else null
	if warband == null:
		return {"ok": false, "message": "There is no warband to draw the piece from."}
	var raised := int(run.active_set)
	var result: Dictionary = warband.equip_hand(int(run.merc_id), slot, weapon_id, raised)
	if not bool(result.get("ok", false)):
		return result
	_show_worn_pair(run, raised)
	return result


func _show_worn_pair(run, raised: int) -> void:
	run.set_weapons(hand_pair_for(int(run.merc_id)))
	_read_offhands(run)
	_apply_hands(run, raised)
	_broadcast(_hand_event(run, "rebind"))
	state_changed.emit()


func _hand_event(run, kind: String) -> Dictionary:
	return {"t": kind, "merc": run.merc_id, "peer": run.peer_id, "active_set": run.active_set,
		"weapon_ids": run.weapon_ids.duplicate(), "offhand_ids": run.offhand_ids.duplicate(),
		"throw_charges": run.throw_charges.duplicate()}


func _receive_hands(event: Dictionary) -> void:
	var merc := int(event["merc"])
	var run = run_of_merc(merc)
	if run == null:
		_pending_hands[merc] = event
		return
	_pending_hands.erase(merc)
	var index := int(event["active_set"])
	var changed: bool = run.weapon_ids != event.weapon_ids or run.offhand_ids != event.offhand_ids \
		or run.active_set != index
	if changed:
		var ids: Array[String] = []
		ids.assign(event.weapon_ids)
		run.set_weapons(ids)
		run.offhand_ids.assign(event.offhand_ids)
	if changed or event.t == "rebind":
		_apply_hands(run, index)
	run.throw_charges.assign(event.throw_charges)


# --- the frame -------------------------------------------------------------

func tick(delta: float) -> void:
	# Drain in town and on guests, before either early return. A caller that
	# drives the director without setup still gets the same one-time plan.
	if not _crowd_asked:
		_warm_every_crowd()
	DevilScript.poll_creatures()
	CaveKit.poll_room_loads()
	if practice != null: practice.step(delta)
	if not run_active:
		return
	_tick_throw_regen(delta)
	if elite_rites != null:
		elite_rites.step(delta)
	if _client:
		state_changed.emit()
		return
	_tick_bounds(delta)
	_tick_zones(delta)
	_tick_bleeds(delta)
	if _boss_fell and wave_active:
		_tick_down_check(delta)
		if run_active:
			_dismiss_encounter()
			_clear_wave()
			state_changed.emit()
		return
	if _brood != null and (wave_active or shop_level) and _brood.beat_due(delta):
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
		state_changed.emit()
		return
	if not wave_active:
		state_changed.emit()
		return
	# The frame's say in the crowd is a queue's guard: a level that already stands
	# its whole crowd asks nothing of it (`stands_whole_map`), and there is no
	# queue left to feed. The tick below still runs, because a queue is the clear
	# rule on every map: a level is not cleared while a body is still owed.
	if not stands_whole_map():
		_tick_budget(delta)
	_tick_spawn(delta)
	_tick_down_check(delta)
	# A wipe ends the run in that call: the stage is gone, the party is unbound,
	# and `_clear_level` would stand its props on nothing.
	if not run_active:
		state_changed.emit()
		return
	if not boss_level and _queue.is_empty() and _brood_pending() == 0 and _live_mobs() == 0:
		_clear_wave()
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
				or _flag(body, "downed", false):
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
	if soonest == INF:
		_outside_notice = 0.0
		return
	# The warning is the only thing between a body and its life, so it goes out on
	# the first frame outside and then once a second.
	_outside_notice += delta
	if _outside_notice >= 1.0 or _outside_notice == delta:
		_outside_notice = 0.0
		_status("RETURN TO THE FIGHT  ·  %d" % maxi(1, int(ceil(soonest))), 1.2)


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
	_status("OUT OF THE FIGHT  ·  %d life gone  ·  the middle of the ring" % roundi(paid), 4.0)


func _tick_throw_regen(delta: float) -> void:
	for peer in players:
		var run = players[peer]
		if run == null or not is_instance_valid(run):
			continue
		run.regen_throws(delta)


func _tick_down_check(_delta: float) -> void:
	var standing := 0
	for peer in players:
		var run = players[peer]
		if run == null or not is_instance_valid(run):
			continue
		if not run.is_downed():
			standing += 1
	# A cleared island is not a wipe: bodies on the dirt are waiting for the
	# chest to raise them. An uncleared expedition includes a stop where the
	# whole party has chosen to fight beyond the sanctuary.
	if standing == 0 and not players.is_empty() and (wave_active or shop_level):
		_finish_run(false)


# --- levels ----------------------------------------------------------------

## The level's spend. The island's base grows every ten levels, the level inside
## it grows every wave, and co-op scales the whole thing by +50% for every player
## past the first: two bodies do not fight the same wave.
func wave_budget() -> float:
	return _budget_at(stage_index, wave, _trial_budget_mult)


func _budget_at(index: int, step: int, trial_mult: float) -> float:
	var base := LEVEL_BUDGET * pow(ISLAND_GROWTH, float(maxi(0, index)))
	var growth := pow(WAVE_GROWTH, float(maxi(0, step - 1)))
	var party := 1.0 + 0.5 * float(maxi(0, party_size() - 1))
	# The greed rows that buy bodies are paid for in bodies: Rising Star, Up The
	# Ante and Juggernaut all add to the wave's own budget.
	return base * growth * party * (1.0 + _party_stat("enemy_count_mult")) \
		* trial_mult


func _pick_spec(force_elite: bool) -> Dictionary:
	return _draw_spec(force_elite, level, biome_id, _rng, _rite_rng)


func _draw_spec(force_elite: bool, at_level: int, biome: String,
		dice: RandomNumberGenerator, rites: RandomNumberGenerator) -> Dictionary:
	var faction := str(StageScript.biome(biome).faction)
	var pool: Array = FACTIONS.get(faction, FACTIONS["watchers"])
	var rows: Array[Dictionary] = []
	var total := 0.0
	for raw in pool:
		var row: Dictionary = (raw as Dictionary).duplicate(true)
		# A row may open later than the island does: the Hollow's caster first
		# walks at level five, whatever gate the party took to get there.
		if at_level < int(row.get("min_level", 0)):
			continue
		rows.append(row)
		total += float(row.get("weight", 1.0))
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
	if force_elite:
		chosen["elite"] = true
		chosen["cost"] = float(chosen.get("cost", 2.0)) * 1.6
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
	return LIVE_CAP_BASE + LIVE_CAP_PER_ISLAND * maxi(0, stage_index) \
		+ LIVE_CAP_PER_PLAYER * maxi(0, party_size() - 1) + _trial_live_cap_add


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


## The wait before the body at `index` of the queue: the opening ten follow
## `SPAWN_STEPS` (10, 9, 8 ... 3.2, 2.2, 1) and every later body comes at the
## tail, all of it scaled by `LEVEL_LENGTH`. The front of the queue is the slow
## part; the tail is quick.
func spawn_interval(index: int) -> float:
	var tuned := float(SPAWN_STEPS[index]) if index >= 0 and index < SPAWN_STEPS.size() \
		else float(SPAWN_STEPS[SPAWN_STEPS.size() - 1])
	return tuned * LEVEL_LENGTH


func queue_clear() -> void:
	_queue.clear()
	_placement_retry = 0.0
	_brood = null


## Feed the island one body at a time. The level's first body waits out its lead;
## after that, a field with nothing on it pulls the next body in at once, because
## an empty field is no pressure at all. A field that still has bodies waits for
## the level's own clock, and a field at the live cap waits for room.
func _tick_spawn(delta: float) -> void:
	if _queue.is_empty():
		return
	if _placement_retry > 0.0:
		_placement_retry = maxf(0.0, _placement_retry - delta)
		if _placement_retry > 0.0: return # Also gate the empty-field fast path.
	var live := 0
	for mob in _mobs:
		if is_instance_valid(mob) and not (mob is BloodSpawn) and _flag(mob, "alive", true):
			live += 1
	if live == 0 and _spawn_done > 0:
		_spawn_next()
		return
	# One duellist on ordinary pit floors. On its boss floor the queued
	# escort can field one companion, not a wall of clones or a dead queue.
	var cap := (2 if boss_level else 1) if biome_id == "arena" else _live_cap()
	if live >= cap:
		return
	_spawn_clock -= delta
	if _spawn_clock <= 0.0:
		_spawn_next()


## Field the next body of the queue and set the clock to the wait after it.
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
	var dice_before := _rng.state
	var at: Vector3 = stage.random_point(_rng, 6.0, held)
	if not at.is_finite():
		_rng.state = dice_before # No arrival: don't spend a loot/equipment roll.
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
		if not _flag(body, "downed", false) and not (body.has_method("is_downed") and body.is_downed()):
			out.append(body)
	return out


func _nearest_body(at: Vector3):
	var best = null
	var best_distance := INF
	for body in _standing_bodies():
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
## a straight line between them. The run is endless, so this is read from `level`
## and never from `wave`: the ramp belongs to the opening island, not to the first
## level of every island.
func opening_health_scale() -> float:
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


## The depth curve every faction's base rides: one number for the level, before
## the faction's own base is applied. The opening ramp is part of it, so a first
## level is soft whichever gate was taken; nothing else about the wave is.
func depth_health() -> float:
	return (1.0 + 0.13 * float(stage_index) + 0.055 * float(wave)) \
		* opening_health_scale()


func _spawn_spec(spec: Dictionary, at: Vector3) -> void:
	# The base is the faction's; the depth curve is one multiplier on top of it,
	# so a demon gate at level 12 is a harder island than the wood at level 12 and
	# both are easier than either at level 40. What a faction is worth is read
	# through `faction_scale`, so the opening island is fought on the yardstick and
	# the caves' own mass arrives with the depth that pays for it.
	var life := depth_health() * faction_scale("health")
	var rate := (1.0 + 0.05 * float(stage_index) + 0.02 * float(wave)) \
		* faction_scale("rate")
	if bool(spec.get("boss", false)):
		life *= 3.1
	elif bool(spec.get("elite", false)):
		life *= 1.9
		# The Brood's own configuration owns its scaled physique. Other
		# families adjust their actual travel and swing cadence in apply_rank.
		if spec.get("kind") == Brood.KIND:
			rate *= 1.12
	# One pool per *soul* in the run: a second human at the table doubles every
	# hostile's health, so the party's fight is longer, never easier. An AI body
	# is not a soul - a squadmate hired at the town's desk or a recruit taken on
	# at a shop swings for the party without making the island any heavier, which
	# is what makes buying help worth its gold.
	life *= float(_player_count())
	# The greed mods that make enemies crueller are the party's own: the worst
	# case of every player is what the island answers with.
	var enemy_damage := faction_scale("damage")
	var enemy_speed := 1.0
	for peer in players:
		var run = players[peer]
		if run == null or not is_instance_valid(run):
			continue
		enemy_damage = maxf(enemy_damage, 1.0 + run.engine.stat("enemy_damage_mult"))
		enemy_speed = maxf(enemy_speed, 1.0 + run.engine.stat("enemy_speed_mult"))
	rate *= enemy_speed
	# Double Trouble's own cost: every body arrives with a bigger pool.
	life *= 1.0 + _party_stat("enemy_health_mult")
	var mob = null
	match str(spec.get("kind", "watcher")):
		Brood.KIND:
			_blood_serial += 1
			var label := "RogueB_%08x_%04d" % [run_seed, _blood_serial]
			mob = _build_blood(spec, at, life, rate, enemy_damage, label, false)
		"devil":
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
		"at": mob.global_position, "life": life, "rate": rate, "damage": enemy_damage,
		"seed": run_seed, "field": _floor_serial, "serial": _mob_serial}
	_mob_events[str(mob.name)] = event
	_broadcast(event)
	if bool(spec.get("elite", false)) or bool(spec.get("boss", false)):
		_mark_elite(mob, bool(spec.get("boss", false)))
		if elite_rites != null and not mob is BloodSpawn:
			elite_rites.register(mob, str(StageScript.biome(biome_id).faction), bool(spec.get("boss", false)), level, run_seed)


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


## Local tell/release in real combat emits one reliable, presentation-only receipt.
func _on_fire_stage(event: Dictionary, mob: Node3D) -> void:
	if _client or not run_active or not _mob_specs.has(mob.get_instance_id()): return
	var payload := event.merged({"t": "infernal", "mob": String(mob.name), "field": _floor_serial, "seed": run_seed})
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


func _prefix_for(kind: String) -> String:
	match kind:
		"devil", "native": return "D"
		"caster": return "C"
		"archer": return "A"
	return "W"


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
		if "pool_scale" in mob:
			mob.pool_scale = maxf(0.05, life)
			mob.health_pool *= mob.pool_scale # private _ready ran at unit pool
			mob.max_health = maxf(mob.health_pool, 1.0)
			mob.health = mob.max_health
	else:
		match kind:
			"caster": mob = CasterScript.new()
			"archer": mob = ArcherScript.new()
			"devil": mob = DevilScript.new()
			"native": mob = Wildkin.new()
			_: mob = WatcherScript.new()
		if mob is Wildkin:
			mob.configure(spec)
			mob.host = world
		else:
			mob.mob_id = species
		if "pool_scale" in mob:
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
	var label: String = spec._name if parent != null else _mob_name("D")
	var kind := "native" if spec.get("kind") == "native" else "devil"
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
	if parent == null and world.has_method("_on_enemy_attack"):
		mob.attacked.connect(Callable(world, "_on_enemy_attack"))
	if mob.has_method("apply_difficulty"):
		mob.apply_difficulty(life, rate)
	if damage_scale > 1.0:
		mob.profile["damage"] = float(mob.profile.get("damage", 8.0)) * damage_scale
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
	mob.aggro_range = 60.0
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
	_register_replica(label, mob)


func _register_replica(label: String, mob) -> void:
	_replicas[label] = mob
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
	elif kind in ["native", "devil"]:
		mob = Wildkin.new() if kind == "native" else DevilScript.new()
		if kind == "native": mob.configure(spec)
		else: mob.mob_id = str(spec.get("species", "hell_goat"))
		_attach_mob(parent, mob, spec)
		mob.global_position = at
	elif kind == "clone":
		mob = CloneScript.new()
		_attach_mob(parent, mob, spec)
		mob.ai_tier = int(spec.get("ai_tier", CloneAi.current_tier))
		mob.configure(int(spec.get("slot", event.get("serial", 0))),
			int(spec.get("depth", stage_index + 1 + int(bool(spec.get("boss", false))))), false, "scene")
		mob.spawn_at(at)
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
	if mob.has_method("mark_replica"):
		mob.mark_replica()
	else:
		mob.set("replica", true)
	if kind != Brood.KIND and "safe_center" in mob:
		mob.safe_center = NO_SAFE_RING
	if bool(spec.get("elite", false)) or bool(spec.get("boss", false)):
		_mark_elite(mob, bool(spec.get("boss", false)))
	if event.has("snapshot"): mob.apply_snapshot(event.snapshot)
	return mob


func _mark_elite(mob, boss: bool) -> void:
	if mob == null or not is_instance_valid(mob):
		return
	if mob.has_method("apply_rank"):
		mob.apply_rank(boss)
	var label := Label3D.new()
	label.name = CorpseHold.RANK_TAG
	label.text = "MAW MATRIARCH" if mob is BloodSpawn and mob.matriarch else ("BOSS" if boss else "ELITE")
	label.font_size = 64 if boss else 40
	label.pixel_size = 0.006
	label.modulate = Color(1.0, 0.42, 0.26) if boss else Color(1.0, 0.78, 0.35)
	label.outline_modulate = Color(0.05, 0.03, 0.02, 0.9)
	label.outline_size = 14
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.position.y = float(mob.rank_tag_height()) if mob.has_method("rank_tag_height") else 2.6
	mob.add_child(label)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.4, 0.2)
	light.light_energy = 1.6
	light.omni_range = 6.0
	light.position = Vector3(0.0, 2.0, 0.0)
	mob.add_child(light)


func _free_mobs() -> void:
	if practice != null: practice.close()
	_boss_fell = false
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
	if elite_rites != null: elite_rites.clear()
	_fire_mirror.clear()
	_fire_live.clear()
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
			event = event.duplicate()
			event.cue = "cancel"
			_broadcast(event)
			_fire_live.erase(key)
	_mob_events.erase(str(enemy.name))
	var blood := str(spec.get("kind", "")) == Brood.KIND
	var main_boss := boss_level and wave_active and bool(spec.get("boss", false))
	if main_boss:
		_boss_fell = true
	if blood or main_boss:
		_broadcast({"t": "mob_dead", "name": str(enemy.name), "snapshot": enemy.snapshot(),
			"seed": run_seed, "field": _floor_serial})
	_mobs.erase(enemy)
	corpses.append(enemy)
	if world != null and world.get("guards") is Array and world.guards.has(enemy):
		world.guards.erase(enemy)
	total_kills += 1
	# The corpse isn't a container. Its killer's optional personal fortune
	# roll is separate from the wave's normal income.
	var killer = _killer_of(enemy)
	if killer != null and not enemy.has_meta(&"admin_practice") and not (blood and enemy.state == "BURST"):
		Fortune.try_drop(self, killer, "mob_card_chance", Fortune.hunt_scale(spec), enemy.global_position)
	var gain := ceili(maxf(1.0, float(reward)) * 2.5)
	if blood:
		gain = 1 if reward > 0 and enemy.state != "BURST" else 0
	_earn_gold(gain, killer, GoldReceipt.CASUALTY)
	if bool(spec.get("elite", false)) or bool(spec.get("boss", false)):
		# An elite or a boss comes apart in a way a runt does not: a low ring, a
		# scatter of ashes and a moment of dark red, sized to the body's pool.
		var pool := float((enemy as Object).get("max_health")) \
			if (enemy as Object).get("max_health") != null else 120.0
		ProcFx.kill_pop(stage, (enemy as Node3D).global_position,
			Color(1.0, 0.7, 0.3), clampf(pool / 120.0, 0.8, 3.0))
	# Bonus Chests pays on a body count, not on the level: a chest every
	# `extra_chest_kills` kills, dropped where the body fell.
	var rhythm := int(round(_party_stat("extra_chest_kills")))
	if rhythm > 0 and gain > 0 and not blood:
		_chest_kills += 1
		if _chest_kills >= rhythm:
			_chest_kills = 0
			_spawn_wild_chest((enemy as Node3D).global_position)
	if _blast_gold >= 0:
		_blast_casualty = true
		return
	state_changed.emit()
	# The living count and the purse are on the state: a kill is exactly the
	# moment a guest's plate has to hear about them.
	_broadcast_state()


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
		_broadcast_state()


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
			node = Props.shop(stage, at, payload.get("wares", []), payload)
		"recruiter":
			node = Props.recruiter(stage, at, payload.get("hires", []), payload)
		"rack":
			node = Props.rack(stage, at, payload)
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
	recruit_board.clear()
	_chest_paid.clear()
	_owed_chests.clear()
	_level_raised = false
	# A standing field belongs to the level that opened it: a new island is a new
	# set of coordinates and a fresh mob list. A bleed has the same lifetime.
	_zones.clear()
	_bleeds.clear()


## The contract a fresh run opens under. Level one has no gate behind it, so its
## chest is the island's first: an ABILITY chest of commons, three skills and one
## kept - the run opens by handing the player a skill, before a wave asks them to
## build a hand around one. A player who has opened every skill gets the teaching
## Attack chest instead, because a promise that pays nothing is not a promise.
func _starter_contract() -> Dictionary:
	var surface := Mods.CHEST_ABILITY if _ability_promise_available() else Mods.CHEST_ATTACK
	var chest := {"surface": surface, "tier": Mods.RARITY_COMMON, "mult": 1}
	return {
		"kind": "combat", "biome": "wilderness", "faction": "watchers",
		"trial": TRIAL_OPEN, "trial_params": {},
		"chest": chest, "label": _contract_label(chest, TRIAL_OPEN), "next_level": 1,
	}


func _skill_promise(promise: Dictionary) -> Dictionary:
	var tier := str(promise.get("tier", Mods.RARITY_COMMON))
	if tier == Mods.RARITY_UNCOMMON:
		tier = Mods.RARITY_COMMON
	elif tier == Mods.RARITY_RARE:
		tier = Mods.RARITY_EPIC
	return Mods.promise(Mods.CHEST_ABILITY, tier)


func _trial_params(trial: String) -> Dictionary:
	match trial:
		TRIAL_ELITE:
			return {"budget_mult": 0.9, "extra_elites": 1}
		TRIAL_SWARM:
			return {"budget_mult": 1.5, "live_cap_add": 6}
	return {}


## What the trial pays on top of the promise it already priced: a swarm gate
## doubles it. The rung an elite gate buys is part of the promise the gate rolled,
## so there is nothing about the tier left to do here - which is exactly why a
## second raise could never be added back by accident.
func _contract_chest(trial: String, promise: Dictionary) -> Dictionary:
	return {"surface": str(promise.get("surface", "")),
		"tier": str(promise.get("tier", "")),
		"mult": 2 if trial == TRIAL_SWARM else 1}


## The line under a gate's lintel: what it promises and what it costs.
func _contract_label(chest: Dictionary, trial: String) -> String:
	var label := "%s  ·  %s" % [
		Mods.surface_label(str(chest.get("surface", ""))),
		str(chest.get("tier", Mods.RARITY_COMMON)).to_upper()]
	if int(chest.get("mult", 1)) > 1:
		label += "  ·  2X"
	return "%s  ·  %s" % [label, str(TRIAL_LABEL.get(trial, trial.to_upper()))]


func _shuffle(items: Array) -> void:
	for index in range(items.size() - 1, 0, -1):
		var other := _route_rng.randi_range(0, index)
		var held = items[index]
		items[index] = items[other]
		items[other] = held


## The three doors of a cleared level. The factions stay in gate order so the
## three doors always face the same side of the reward cluster; what the route
## rolls is the **promise** - a chest surface and a tier - plus the trial that
## prices it. A party reads three different rewards and picks the one it wants
## and the fight it can stand.
func _gate_contracts(next_level: int) -> Array[Dictionary]:
	var kind := _kind_for_level(next_level)
	_route_rng.seed = (int(run_seed) ^ (next_level * 7919) ^ (_gate_salt * 104729)) \
		& 0x7fffffff
	var trials: Array = TRIALS.duplicate()
	_shuffle(trials)
	var island := stage_index + 1
	var luck := _party_luck()
	var hands := _party_hands()
	var skill_available := kind == "combat" and _ability_promise_available()
	var promised: Array = []
	var out: Array[Dictionary] = []
	for slot in GATES.size():
		var gate: Dictionary = GATES[slot]
		var gate_biome := str(gate.get("biome", "wilderness"))
		var gate_faction := str(gate.get("faction", "watchers"))
		var trial := TRIAL_OPEN
		var chest: Dictionary = {}
		var label := ""
		if kind == "combat":
			trial = str(trials[slot])
			var promise := Mods.roll_promise(_route_rng, island, luck, hands,
				trial == TRIAL_ELITE, promised, skill_available)
			# The teaching floor is the one deliberate repeat: each route
			# promises a skill while any remain. The trial still prices it.
			if _opens_island(next_level) and skill_available:
				promise = _skill_promise(promise)
			promised.append(str(promise.get("surface", "")))
			chest = _contract_chest(trial, promise)
			label = _contract_label(chest, trial)
		elif kind == "market":
			label = "MARKET"
		elif kind == "shop":
			label = "SHOP"
		elif kind == "boss":
			label = "HOARD"
			chest = {"surface": "", "tier": "", "mult": 1, "payout": Mods.PAYOUT_HOARD}
		var contract := {
			"kind": kind, "biome": gate_biome, "faction": gate_faction,
			"trial": trial, "trial_params": _trial_params(trial),
			"chest": chest, "label": label, "next_level": next_level,
		}
		out.append(contract)
	return out


## Every skill this run has already paid one of its bodies, by id: the pool a
## chest may still stand a card from, and the reason a second chest never offers
## what the first one gave. Empty before the first pick.
func _run_opened_skills() -> Dictionary:
	var opened: Dictionary = {}
	var warband = world.get("warband") if world != null else null
	if warband == null:
		return opened
	for merc_id in warband.roster.ids():
		for id in warband.run_skill_ids(int(merc_id)):
			opened[str(id)] = true
	return opened


## Whether the run can still promise a skill. A pick is the run's, so the pool is
## every skill this run has not paid yet - a fresh run can always promise one, and
## a run that has paid them all is handed a card chest instead.
func _ability_promise_available() -> bool:
	var opened := _run_opened_skills()
	for id in AbilityRules.unlockable_ids():
		if not opened.has(str(id)):
			return true
	return false


## Whether the level behind the gates is the first of a depth block - the level
## whose chest is the island's first.
func _opens_island(level_number: int) -> bool:
	return (int(level_number) - 1) % LEVELS_PER_ISLAND == 0


## The opening hand teaches skills for the recipient's actual kit, including
## their stowed set. Later chests keep one fitting choice when possible and
## may offer skills worth changing gear for.
func _ability_offers(peer_id: int) -> Array[String]:
	var run = players.get(int(peer_id))
	if run == null or not is_instance_valid(run):
		return []
	var opened := _run_opened_skills()
	var fits: Array[String] = []
	var wild: Array[String] = []
	for id in AbilityRules.unlockable_ids():
		if opened.has(id):
			continue
		if run.fits_carried_gear(AbilityRules.by_id(id)):
			fits.append(id)
		elif level != 1:
			wild.append(id)
	_fisher_yates(fits)
	if level == 1:
		return fits.slice(0, 3)
	_fisher_yates(wild)
	var out: Array[String] = []
	if not fits.is_empty():
		out.append(fits.pop_front())
	while out.size() < 3 and not wild.is_empty():
		out.append(wild.pop_front())
	while out.size() < 3 and not fits.is_empty():
		out.append(fits.pop_front())
	_fisher_yates(out)
	return out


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


## The offers one box lays out, a row per named peer. Each body rolls its own row
## off its own engine, so Big Chests and Hoarder move that body's count and no one
## else's. `chest_draft` is what guarantees every row is a whole hand, so a body is
## only left out when its own tier has nothing left for it at all.
##
## `only` names the peers to deal for: a box stood for one soul passes that soul,
## and the squad's own auto-draft passes the allies. Empty means every body in the
## run, which is what a shared cache a kill drops still deals.
func _chest_offers(surface: String, tier: String, only: Array = []) -> Dictionary:
	var table: Dictionary = {}
	var peers: Array = only if not only.is_empty() else players.keys()
	var skills := Mods.surface_payout(surface) == Mods.PAYOUT_SKILLS
	for peer in peers:
		var run = players.get(int(peer))
		if run == null or not is_instance_valid(run):
			continue
		var offers: Array = _ability_offers(int(peer)) if skills \
			else run.chest_draft(surface, tier)
		if offers.is_empty():
			continue
		table[int(peer)] = offers
	return table


func _active_chest_spec() -> Dictionary:
	var chest: Variant = active_contract.get("chest", {})
	if chest is Dictionary and not (chest as Dictionary).is_empty():
		return chest
	return {"surface": Mods.CHEST_ATTACK, "tier": Mods.RARITY_COMMON, "mult": 1}


# --- the level's boxes -----------------------------------------------------
#
# One box a soul. A co-op level does not stand one chest four bodies fight over:
# every player walks up to their own box, with their own name on it, and a 2X
# promise is a second box each. The rules that were about a shared prop - "the
# first main open raises the party", "the gates wait for the chest" - are still
# about the level, not the box.

## The souls a chest can be stood for: the peers actually inside a body this run
## owns, in id order. An AI squadmate is not one - it reads its card from the host
## the moment the level clears, so it never waits on a box nobody holds for it.
func player_peers() -> Array[int]:
	var held: Array = []
	if world != null and world.get("controller") != null:
		held = world.controller.possessing_peers()
	var out: Array[int] = []
	for peer in players:
		var id := int(peer)
		if id > 0 and held.has(id):
			out.append(id)
	out.sort()
	if out.is_empty():
		# A writer with no controller to ask - a harness, a guest whose field is
		# still building - still stands its boxes for the bodies it has.
		for peer in players:
			if int(peer) > 0 and int(peer) < ALLY_PEER_BASE:
				out.append(int(peer))
		out.sort()
	return out


## What a box's plate calls the soul it was stood for: the name the peer joined
## the session with, or its mercenary's name when nobody named the soul.
func _peer_name(peer_id: int) -> String:
	if world != null and world.has_method("soul_name"):
		var named := str(world.call("soul_name", peer_id))
		if not named.is_empty():
			return named
	var run = players.get(peer_id)
	if run != null and is_instance_valid(run) and int(run.merc_id) > 0 \
			and world != null and world.get("warband") != null:
		var merc_name := str(world.warband.roster.name_of(int(run.merc_id)))
		if not merc_name.is_empty():
			return merc_name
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


## Stand the level's boxes: every promise in `boxes`, once for every soul. Each
## one carries its owner's name and colour, and a main one carries that soul's own
## three-card draft, so opening a chest nobody else can take from is the whole of
## the interaction. The boxes stand in one ring on the island's party side - a
## soul's own set together - and the three gates stand one short walk past them.
##
## `slot_base`/`total` let a stop place its boxes inside its own cluster instead
## of taking the ring from the top.
func _stand_chests(boxes: Array[Dictionary], surface: String, tier: String,
		slot_base: int = 0, total: int = 0, reach: float = 0.0) -> void:
	if stage == null or not is_instance_valid(stage) or boxes.is_empty():
		return
	var souls := player_peers()
	var count := maxi(1, boxes.size() * maxi(1, souls.size()))
	var of := total if total > 0 else count
	# A ring wide enough to walk between the boxes but short of the gates at
	# 9.5 m: the walk after a wave stays a few paces.
	var ring := reach if reach > 0.0 else minf(7.0, 4.5 + 0.7 * float(count))
	var placed := 0
	for peer in souls:
		for box in boxes:
			# A promise carries the surface/tier and private draft. Every box in
			# this deal, including no-choice supplies, counts toward the reveal.
			var main := bool(box.get("main", false))
			var promise := bool(box.get("promise", main))
			var payout := str(box.get("payout", Mods.PAYOUT_ROLL))
			var style := str(box.get("style", "chest"))
			var payload := {
				"surface": surface if promise else "", "tier": tier if promise else "",
				"payout": payout, "mult": 1, "style": style, "level": level,
				"owner": peer, "owner_name": _peer_name(peer),
				"owner_colour": _peer_colour(peer),
			}
			if promise:
				payload["contract"] = active_contract
				if not surface.is_empty():
					payload["label"] = _chest_title(surface, tier, 1)
				if payout == Mods.PAYOUT_CARDS or payout == Mods.PAYOUT_SKILLS:
					payload["offers"] = _chest_offers(surface, tier, [peer])
					if payout == Mods.PAYOUT_SKILLS:
						payload["offer_kind"] = "skill"
			var at: Vector3 = stage.reward_point(slot_base + placed, of, ring)
			placed += 1
			var chest = _spawn_prop("chest", at, payload)
			if chest == null:
				continue
			var serial := int(chest.get_meta("serial"))
			_broadcast_prop(chest, "chest", payload)
			if payload.has("offers") and not (payload["offers"] as Dictionary).is_empty():
				draft_offers[serial] = payload["offers"]
			_owed_chests[serial] = int(peer)


func _apply_contract() -> void:
	_trial_budget_mult = 1.0
	_trial_live_cap_add = 0
	_trial_extra_elites = 0
	var params: Variant = active_contract.get("trial_params", {})
	if params is Dictionary:
		_trial_budget_mult = float((params as Dictionary).get("budget_mult", 1.0))
		_trial_live_cap_add = int((params as Dictionary).get("live_cap_add", 0))
		_trial_extra_elites = int((params as Dictionary).get("extra_elites", 0))


## The level is beaten. Every reward stands on the ground and the three gates
## wait for the chest to be opened: a fight pays gold, the chest pays what its
## surface promised - cards, keys or gear - and the gate taken decides the biome
## of the next level.
func _clear_level() -> void:
	# Belt and braces: every reward below is stood on the island, and a run that
	# has ended has no island left to stand them on.
	if _client or not run_active or not is_instance_valid(stage) or (boss_level and (not _boss_fell or level_cleared)):
		return
	level_cleared = true
	wave_active = false
	queue_clear()
	for peer in players:
		var run = players[peer]
		if run == null or not is_instance_valid(run):
			continue
		run.stage_clear()
	_earn_gold(12 + 6 * stage_index + 2 * wave)
	# The reward chest is the contract's promise: a chest surface and a tier
	# chosen at the gate before the fight. A surface of cards lays out three rows
	# for the soul the box was stood for; a Key chest pays keys and a Gear chest
	# pays armour, so the three doors are three different rewards, not three rolls
	# of one ladder. A harder gate can promise a second chest; a boss still keeps
	# its own hoard.
	var spec := _active_chest_spec()
	var surface := str(spec.get("surface", ""))
	var tier := str(spec.get("tier", ""))
	var copies := maxi(1, int(spec.get("mult", 1)))
	var payout := Mods.surface_payout(surface)
	var style := "chest"
	if boss_level:
		_award_keys(3 + int(stage_index / 2), "level %d boss falls" % level)
		surface = ""
		tier = ""
		copies = 1
		payout = Mods.PAYOUT_HOARD
		style = "elite"
	# The level's own boxes, in the order they stand: the contract's promise
	# (twice under a 2X gate), then the caches a body's own rows paid for.
	var boxes: Array[Dictionary] = []
	for copy in copies:
		boxes.append({"main": true, "payout": payout, "style": style})
	var extra_chance := float(_party_stat("chest_chance"))
	if extra_chance > 0.0 and _rng.randf() < extra_chance:
		boxes.append({"payout": Mods.PAYOUT_ROLL, "style": "mini"})
	# Care Package and Hoarder bury a chest on a rhythm rather than a chance: one
	# every `extra_chest_islands` islands, which is a promise a player can count.
	var island_rhythm := int(round(_party_stat("extra_chest_islands")))
	if island_rhythm > 0 and (stage_index + 1) % island_rhythm == 0:
		boxes.append({"payout": Mods.PAYOUT_ROLL, "style": "mini"})
	_stand_chests(boxes, surface, tier)
	if not _reveal_gates_if_ready():
		if boss_level:
			_status("Boss defeated  ·  +%d keys  ·  claim your hoard to reveal the gates." % (3 + int(stage_index / 2)), 6.0)
		else:
			_status("Floor %d cleared  ·  claim your chest to reveal the gates." % level, 3.5)
	# The allies choose after the clear line, so their picks are the line the
	# party reads rather than one the level's own message overwrites. They have
	# no box of their own: a squadmate reads its card from the host the moment
	# the chest stands.
	if payout == Mods.PAYOUT_CARDS or payout == Mods.PAYOUT_SKILLS:
		_draft_ai(surface, tier)
	_broadcast_state()


## The first call that observes a settled floor creates the routes. Later
## picks, late join syncs and duplicate opens cannot create another board.
func _reveal_gates_if_ready() -> bool:
	if _client or not run_active or not is_instance_valid(stage) or not (shop_level or level_cleared) \
			or not _owed_chests.is_empty() or _opened.has("chest"):
		return false
	_opened["chest"] = true
	_spawn_gates(level + 1)
	_broadcast({"t": "unseal", "field": _floor_serial, "seed": run_seed})
	_status("Three gates have opened. Choose your route.", 3.0)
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


## Each gate leads to the same next level but a different faction/contract.
func _spawn_gates(next_level: int) -> void:
	var contracts := _gate_contracts(next_level)
	for slot in contracts.size():
		var contract: Dictionary = contracts[slot]
		var gate_biome := str(contract.get("biome", "wilderness"))
		var label := str(contract.get("label", ""))
		var payload := {
			"next_level": next_level,
			"kind": str(contract.get("kind", "combat")),
			"biome": gate_biome,
			"faction": str(contract.get("faction", "watchers")),
			"title": str(StageScript.biome(gate_biome).name),
			"label": label,
			"name": "%s  ·  %s" % [label, str(StageScript.biome(gate_biome).name)],
			"contract": contract,
			# The Hollow's gates turn to face the party's own line; an island's
			# gates stand in their frame as the far rim always has.
			"yaw": stage.gate_yaw(slot),
		}
		var portal = _spawn_prop("portal", stage.gate_point(slot, GATE_FAN, GATE_REACH), payload)
		_broadcast_prop(portal, "portal", payload)


## What kind of level stands at `level_number`: a market at 6, the shop before
## every boss, a boss every tenth, and a fight in between.
func _kind_for_level(level_number: int) -> String:
	var mark := level_number % BOSS_EVERY
	if mark == 0:
		return "boss"
	if mark == MARKET_LEVEL:
		return "market"
	if mark == SHOP_LEVEL:
		return "shop"
	return "combat"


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


## Every family any body in the party can use. The shelf is shared; the buyer's
## own `take_mod` still refuses a row that does not fit the hand at the counter.
func _party_carrier_tags() -> Array[String]:
	var out: Array[String] = []
	for peer in players:
		var run = players[peer]
		if run == null or not is_instance_valid(run):
			continue
		for tag in run.carrier_tags():
			if not out.has(tag):
				out.append(tag)
	return out


func _party_stat(key: String) -> float:
	var best := 0.0
	for peer in players:
		var run = players[peer]
		if run != null and is_instance_valid(run):
			best = maxf(best, float(run.engine.stat(key)))
	return best


## The offers one peer may pick from. A chest's payload carries the whole party's
## table, because every machine draws only its own body's three cards; a payload
## that predates the table is read as the one shared row it was.
func offers_of(payload: Dictionary, peer_id: int) -> Array:
	var raw: Variant = payload.get("offers", [])
	if raw is Dictionary:
		var row: Variant = (raw as Dictionary).get(int(peer_id), [])
		return row if row is Array else []
	return raw if raw is Array else []


func _offers_for(serial: int, peer_id: int) -> Array:
	var table: Dictionary = draft_offers.get(serial, {})
	var row: Variant = table.get(int(peer_id))
	if row is Array:
		return row
	var prop: Node3D = _props_by_serial.get(serial)
	if prop != null and is_instance_valid(prop):
		return offers_of(Props.payload_of(prop), peer_id)
	return []


## The shop stop's chest: the same promise a gate makes, rolled by the route
## rather than chosen at a door. It stands where the wave would have, so a level
## spent in the stalls is still a level the run is paid for.
## Returns the promise it stood, so the squad can read its card off it.
func _stand_stop_chest(slot: int, souls: int) -> Dictionary:
	_route_rng.seed = int(run_seed) ^ (level * 4177)
	var island := stage_index + 1
	var promise := Mods.roll_promise(_route_rng, island, _party_luck(),
		_party_hands(), false, [], _ability_promise_available())
	var surface := str(promise.get("surface", ""))
	var tier := str(promise.get("tier", ""))
	var payout := Mods.surface_payout(surface)
	# The stop's own cluster: the stall and the rack keep their slots, and the
	# boxes go into the rest of the ring, a step wider for every extra soul.
	_stand_chests([{"payout": payout, "style": "chest", "promise": true}],
		surface, tier, slot, 4 + maxi(1, souls) - 1, 3.2 + 0.9 * float(maxi(0, souls - 1)))
	return {"surface": surface, "tier": tier, "payout": payout}


## Let every AI body take its pick at once. A squadmate has nobody to read the
## cards for it, so it chooses at random the moment the level clears and the
## party never waits on a body that cannot answer.
func _draft_ai(surface: String, tier: String) -> void:
	var allies := ai_peers()
	if allies.is_empty():
		return
	_ai_draft(_chest_offers(surface, tier, allies))


## Every run body no peer is inside: the warband's own squadmates. A squadmate
## fights on its own, so it drafts on its own too.
func ai_peers() -> Array[int]:
	var out: Array[int] = []
	var held: Array = []
	if world != null and world.get("controller") != null:
		held = world.controller.possessing_peers()
	for peer in players:
		var id := int(peer)
		if id > 0 and not held.has(id):
			out.append(id)
	return out


## The offer a squadmate takes for itself. The run's rng makes the pick, but a
## skill the body cannot perform is not an offer it can take: a fitting skill is
## preferred and the random pull runs across what the body can actually use, so a
## chest is never spent on a key that does nothing.
func _ai_pick(run, offers: Array) -> String:
	var usable: Array[String] = []
	var others: Array[String] = []
	for raw in offers:
		var id := str(raw)
		var definition: Dictionary = AbilityRules.by_id(id)
		if definition.is_empty() or AbilityRules.is_automatic(id):
			others.append(id)
			continue
		var rig = null
		if run != null and is_instance_valid(run) and run.body != null \
				and is_instance_valid(run.body):
			rig = run.body.get("rig")
		if rig != null and AbilityRules.fits_rig(definition, rig):
			usable.append(id)
	var pool: Array[String] = []
	pool.append_array(usable)
	pool.append_array(others)
	if pool.is_empty():
		return ""
	return pool[_rng.randi_range(0, pool.size() - 1)]


## The AI's half of the draft: one offer out of each ally's own three. The run's
## rng makes the pick, so the same seed fields the same allies the same way.
func _ai_draft(table: Dictionary) -> void:
	var picks: PackedStringArray = []
	for peer in ai_peers():
		var offers: Array = table.get(peer, [])
		if offers.is_empty():
			continue
		var run = players.get(peer)
		if run == null or not is_instance_valid(run):
			continue
		var picked := _ai_pick(run, offers)
		if picked.is_empty():
			continue
		var definition: Dictionary = AbilityRules.by_id(picked)
		if not definition.is_empty() and not AbilityRules.is_automatic(picked):
			# A squadmate has no ledger to write, so a skill it takes is the
			# run's, opened on its own body: it goes on the bar, and the party is
			# told whose hands took it.
			var warband = world.get("warband") if world != null else null
			if warband == null:
				continue
			warband.note_run_skill(int(run.merc_id), picked)
			var answer: Dictionary = warband.toggle_ability(int(run.merc_id), picked)
			if not bool(answer.get("ok", false)):
				continue
			_apply_hands(run, run.active_set)
			picks.append("%s: %s" % [_run_label(run),
				str(definition.get("name", picked)).capitalize()])
			continue
		var result: Dictionary = run.take_mod(picked)
		if not bool(result.get("ok", false)):
			continue
		_broadcast({"t": "mod", "peer": peer, "id": picked,
			"message": str(result.get("message", ""))})
		picks.append("%s: %s" % [_run_label(run), Mods.name_of(picked)])
	if picks.is_empty():
		return
	# The plate's banner is one line, so a full band's picks are named up to three
	# and counted after: seven names and seven mods would run off both edges.
	var shown := picks.slice(0, 3)
	var line := "THE ALLIES CHOOSE  ·  %s" % "  ·  ".join(shown)
	if picks.size() > shown.size():
		line += "  ·  +%d MORE" % (picks.size() - shown.size())
	_status(line, 5.0)


func _run_label(run) -> String:
	if run == null or not is_instance_valid(run):
		return "AN ALLY"
	if int(run.peer_id) == local_peer():
		return "YOU"
	if world != null and world.get("warband") != null and int(run.merc_id) > 0:
		var label := str(world.warband.roster.name_of(int(run.merc_id)))
		if not label.is_empty():
			return label.to_upper()
	return "AN ALLY"


func _shop_wares(market: bool = false) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var island := stage_index + 1
	var base := MARKET_WARES if market else SHOP_WARES
	var count := base + int(round(_party_stat("shop_offers")))
	var ids := Mods.roll_shelf(_rng, Mods.SOURCE_STALL, island, count,
		_party_luck(), [], _party_carrier_tags())
	# Ring Of Value keeps one ware at half price, and it is always the first: a
	# discount a player cannot find on the shelf is not a discount.
	var discount := _party_stat("shop_discount")
	for index in ids.size():
		var id := ids[index]
		var tier := Mods.rarity_of(id)
		var price := Mods.stall_price(tier, level)
		if index == 0 and discount > 0.0:
			price = maxi(1, int(round(float(price) * (1.0 - discount))))
		out.append({"id": id, "name": Mods.name_of(id), "price": price,
			"rarity": tier})
	# A separate signed ledger, never part of roll_shelf. Rotate through the whole
	# book in five visits without advancing the gear, chest or hire RNG streams.
	var compacts := Mods.compact_ids()
	var stop := floori(float(level - 1) / BOSS_EVERY) * 2 + (0 if market else 1)
	for slot in mini(COMPACTS_PER_STOP, compacts.size()):
		var id: String = compacts[posmod(run_seed + stop * COMPACTS_PER_STOP + slot, compacts.size())]
		out.append({"id": id, "name": Mods.name_of(id), "rarity": Mods.RARITY_GREED,
			"price": Mods.stall_price(Mods.RARITY_GREED, level), "compact": true})
	return out


## The recruiter's board for this visit: three bodies, one of each archetype, in a
## shuffled order, priced by the level the board stands on and carried in the kit
## that level's rung is worth (`RecruitCatalog`). Rolled once per level load off
## the run's own RNG - the same rng the stall's rack comes off - so two visits to
## two level-6 markets sell three different recruits, and the same seed sells the
## same three.
func _shop_hires() -> Array[Dictionary]:
	return Recruits.offers(_rng, level)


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


func clear_item_focus() -> void:
	if is_instance_valid(_focused_detail):
		_focused_detail.hide()
	_focused_detail = null


## Both the hint and the G press resolve the same object on THIS viewport. A
## ray on an in-reach specimen outranks proximity; with no hit, G retains its
## nearest-service/box behaviour but does not light a plaque behind the player.
func _local_prop(actor, present: bool) -> Node3D:
	if not run_active or _props.is_empty() or not is_instance_valid(actor) or not actor.alive or actor.downed \
			or not is_instance_valid(world) or not is_instance_valid(world.controller) \
			or world.controller.active_body() != actor:
		clear_item_focus()
		return null
	return _resolve_prop(actor.global_position, INTERACT_REACH, actor, get_viewport().get_camera_3d(), present)


func _resolve_prop(at: Vector3, reach: float, actor, camera: Camera3D, present: bool) -> Node3D:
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
		var distance := prop.global_position.distance_squared_to(at)
		if distance > reach * reach or (actor != null and prop is Fortune and not prop.owns(actor, local_peer())):
			continue
		# Looking directly at a neighbour's lid still explains whose it is.
		# As a proximity fallback it must not steal G from a usable box, and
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
	return aimed if aimed != null else closest


## `G` on the island. True when the press belonged to the arena; the world's own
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
		if kind == "shop":
			_open_shop(serial, actor)
			return true
		elif kind == "recruiter":
			# The board is the host's list of bodies for sale, carried with the
			# prop; the press that spends the gold still goes to the host.
			var desk_hud = world.get("roguelite_hud")
			if desk_hud != null and desk_hud.has_method("open_recruiter"):
				desk_hud.open_recruiter(serial, payload.get("hires", []))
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
			if chest_hud != null and not chest_offers.is_empty() \
					and chest_hud.has_method("open_draft"):
				var offer_kind := str(payload.get("offer_kind", "mod"))
				var hint := "Choose one upgrade from the promised chest."
				if offer_kind == "skill":
					hint = "Choose one ability. It is this run's: it goes on the bar " \
						+ "when the hands in them fit it, and the island takes it back " \
						+ "when the band leaves."
				chest_hud.open_draft(serial, chest_offers,
					str(payload.get("label", "THE CHEST KEEPS ITS PROMISE")), hint,
					offer_kind, str(payload.get("tier", "")))
			elif chest_offers.is_empty():
				_status("This chest holds nothing you have not already taken.", 2.5)
			return true
		elif kind == "rack":
			var town_node = world.get("town") if world != null else null
			var panel = town_node.get("forge_panel") if town_node != null else null
			if panel != null and panel.has_method("open"):
				panel.open("rack")
				return true
		send_request({"t": "use", "serial": serial})
		# A chest opens for everyone at once in the wire's own time; locally the
		# prop stays until the host's `prop_gone` arrives.
		_status("Sent to the host.", 1.5)
		return true
	match kind:
		"chest":
			_open_chest(serial, actor)
		"shop":
			_open_shop(serial, actor)
		"recruiter":
			_open_recruiter(serial, actor)
		"rack":
			var town_node = world.get("town") if world != null else null
			var panel = town_node.get("forge_panel") if town_node != null else null
			if panel != null and panel.has_method("open"):
				panel.open("rack")
		"portal":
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
			return "Choose a gate." if _opened.has("chest") else "The exits open when the party claims its chests."
		return ""
	match Props.prop_kind(prop):
		Fortune.KIND:
			return "G  -  CLAIM YOUR FORTUNE CARD"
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
			return "G  -  OPEN THE CHEST"
		"shop":
			return "G  -  SPEND %d GOLD" % gold()
		"recruiter":
			return "G  -  THE RECRUITER  ·  %d GOLD" % gold()
		"rack":
			return "G  -  THE FIELD ARMORER"
		"portal":
			var payload := Props.payload_of(prop)
			return "G  -  TAKE THE GATE TO %s" % str(payload.get("name", "THE NEXT LEVEL"))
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
	var owner := int(payload.get("owner", 0))
	if owner > 0 and owner != peer:
		# A box is stood for one soul. The press on somebody else's is answered
		# with whose it is, and nothing of theirs is spent.
		_status("%s'S CHEST  ·  open your own" % str(
			payload.get("owner_name", "ANOTHER SOUL")).to_upper(), 2.5)
		return
	var payout := str(payload.get("payout", Mods.PAYOUT_ROLL))
	var tier := str(payload.get("tier", ""))
	var style := str(payload.get("style", "chest"))
	var offers_table: Variant = draft_offers.get(serial, payload.get("offers", {}))
	var has_choice := (payout == Mods.PAYOUT_CARDS
			or payout == Mods.PAYOUT_SKILLS) and offers_table is Dictionary \
		and not (offers_table as Dictionary).is_empty()
	var users: Dictionary = _users.get(serial, {})
	if has_choice and users.has(peer):
		_status("You have already taken your choice from this chest.", 2.0)
		return
	# A choice chest can be opened again by the same body until it picks; its
	# payout is paid once, not once per look.
	var paid: Dictionary = _chest_paid.get(serial, {})
	var first_pay := not paid.has(peer)
	var landed: Dictionary = {}
	var roll: Array[String] = []
	var payout_line := ""
	if first_pay:
		paid[peer] = true
		_chest_paid[serial] = paid
		if not has_choice and not _claim_use(serial, peer):
			_status("That chest has already given you its share.", 2.0)
			return
		var pay_base := 24
		if style != "mini":
			pay_base = 60 if payout == Mods.PAYOUT_HOARD \
				else 38 + 26 * Mods.tier_rank(tier)
		_earn_gold(pay_base + 10 * stage_index, run)
		var island := stage_index + 1
		var excluded: Array = []
		for id in run.engine.stacks:
			if int(run.engine.stacks[id]) >= Mods.max_stacks(str(id)):
				excluded.append(str(id))
		match payout:
			Mods.PAYOUT_CARDS:
				# The card is the reward: the draft at the bottom of this
				# function is the whole of a card chest, and its armour is the
				# Gear chest's business.
				pass
			Mods.PAYOUT_SKILLS:
				# Three skills stand on the lid and the soul keeps one, for good:
				# the draft below is the whole of an ABILITY chest.
				pass
			Mods.PAYOUT_KEYS:
				var keys := Mods.payout_count(tier)
				_award_keys(keys, "a %s key chest" % tier)
				payout_line = "THE KEY CHEST PAYS  ·  %d key%s  ·  the rack spends them" \
					% [keys, "" if keys == 1 else "s"]
			Mods.PAYOUT_GEAR:
				# A gear chest pays a piece a tier, and a better tier rolls off a
				# higher set: the promise is the armour, not a card.
				var pieces := Mods.payout_count(tier)
				for _index in pieces:
					landed = _roll_and_wear_armor(run, prop, excluded,
						Mods.tier_rank(tier), peer)
				payout_line = "THE GEAR CHEST PAYS  ·  %d piece%s" % [
					pieces, "" if pieces == 1 else "s"]
			Mods.PAYOUT_HOARD:
				var count := maxi(2, 1 + int(round(run.engine.stat("chest_mods"))))
				roll = Mods.hoard(_rng, count, int(run.luck()), island, [],
					run.carrier_tags())
				_take_roll(run, peer, roll, excluded)
				landed = _roll_and_wear_armor(run, prop, excluded, 0, peer)
			_:
				var cache_count := 1 + int(round(run.engine.stat("chest_mods")))
				roll = Mods.roll_shelf(_rng, Mods.SOURCE_CACHE, island,
					cache_count, int(run.luck()), excluded, run.carrier_tags())
				_take_roll(run, peer, roll, excluded)
				landed = _roll_and_wear_armor(run, prop, excluded, 0, peer)
		_raise_on_first_chest(serial)
	if not landed.is_empty():
		_status(ArmorLoot.status_line(landed), 4.5)
	# A key or a gear chest's own line is the last thing read: it is what it paid.
	if not payout_line.is_empty():
		_status(payout_line, 4.5)
	if payout == Mods.PAYOUT_CARDS or payout == Mods.PAYOUT_SKILLS:
		var offers := _offers_for(serial, peer)
		if offers.is_empty():
			_claim_use(serial, peer)
			_release_if_spent(serial, "chest", prop)
			_status("This chest holds nothing you have not already taken.", 2.5)
			state_changed.emit()
			return
		if int(run.peer_id) == local_peer():
			var hud = world.get("roguelite_hud")
			if hud != null and hud.has_method("open_draft"):
				var title := str(payload.get("label", "THE CHEST KEEPS ITS PROMISE"))
				var kind := str(payload.get("offer_kind", "mod"))
				var hint := "Choose one upgrade from the promised chest."
				if kind == "skill":
					hint = "Choose one ability. It is this run's: it goes on the bar " \
						+ "when the hands in them fit it, and the island takes it back " \
						+ "when the band leaves."
				hud.open_draft(serial, offers, title, hint, kind, tier)
		state_changed.emit()
		return
	_release_if_spent(serial, "chest", prop)
	state_changed.emit()


## Roll one piece for a chest's opener and put it on: the slot is random, the set
## is what this level's ladder can pay raised by `floor_add` ranks, and a small
## chance that grows with the level welds one to three rows to it. Answers the
## piece as the body kept it.
func _roll_and_wear_armor(run, prop: Node3D, excluded: Array, floor_add: int,
		peer: int) -> Dictionary:
	var piece := ArmorLoot.roll(_rng, level, stage_index + 1, _worn_armor(run),
		int(run.luck()), excluded, run.carrier_tags(), floor_add)
	var landed: Dictionary = run.wear_armor(piece)
	if landed.is_empty():
		landed = piece
	_pop_armor(landed, prop.global_position, run)
	_broadcast({"t": "armor", "peer": peer, "piece": landed,
		"at": prop.global_position})
	return landed


## Take a rolled list of rows onto one body, one `mod` event a row so every
## machine books the same stacks in the same order.
func _take_roll(run, peer: int, roll: Array[String], excluded: Array) -> void:
	for id in roll:
		excluded.append(str(id))
		var result: Dictionary = run.take_mod(str(id))
		if not bool(result.get("ok", false)):
			continue
		_broadcast({"t": "mod", "peer": peer, "id": str(id),
			"message": str(result.get("message", ""))})
		_status(str(result.get("message", "")), 4.0)


## Book one peer's use of a shared prop. False when this peer has already had
## its helping.
func _claim_use(serial: int, peer_id: int) -> bool:
	var users: Dictionary = _users.get(serial, {})
	if users.has(peer_id):
		return false
	users[peer_id] = true
	_users[serial] = users
	return true


## Free a chest once the soul it was stood for has had its helping. A box with no
## cards is spent by its owner's press; a shared cache a kill drops is spent by
## the last body at the party.
func _release_if_spent(serial: int, fx_kind: String, prop: Node3D) -> bool:
	var users: Dictionary = _users.get(serial, {})
	var table: Dictionary = draft_offers.get(serial, {})
	var owner := int(Props.payload_of(prop).get("owner", 0)) if prop != null else 0
	if table.is_empty():
		# One soul's box needs one press; a shared cache still waits for every
		# body at the party to take its own look - and the count is the souls
		# *inside a body*, which are the only ones that can press it. A connected
		# soul with no body (down, waiting for the next free one) would otherwise
		# hold a cache open forever.
		if users.size() < (1 if owner > 0 else maxi(1, player_peers().size())):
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
		_broadcast({"t": "prop_gone", "serial": serial, "fx": fx_kind})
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


## A draft choice, host side. `peer` is the chooser (a guest's request carries
## the sender, never a claimed id).
func choose_draft(peer_id: int, serial: int, index: int) -> Dictionary:
	if _client:
		var offered := _offers_for(serial, peer_id)
		if index < 0 or index >= offered.size():
			return {"ok": false, "message": "That offer has faded.", "offers": []}
		send_request({"t": "choose", "serial": serial, "index": index, "id": str(offered[index])})
		return {"ok": true, "message": "Sent to the host."}
	var prop: Node3D = _props_by_serial.get(serial)
	if prop == null or _opened.has(serial):
		return {"ok": false, "message": "That choice is spent."}
	if not _can_choose(peer_id, serial, prop):
		return {"ok": false, "message": "Open your own chest and stay beside it to choose.", "offers": []}
	var offers := _offers_for(serial, peer_id)
	if index < 0 or index >= offers.size():
		return _refresh_refused_choice(peer_id, serial, "That reward is no longer on the chest.")
	var run = players.get(peer_id)
	if run == null or not is_instance_valid(run):
		return {"ok": false, "message": "That body is not in this run."}
	var users: Dictionary = _users.get(serial, {})
	if users.has(peer_id):
		return {"ok": false, "message": "You have already taken your choice."}
	var picked := str(offers[index])
	if not AbilityRules.by_id(picked).is_empty() \
			and not AbilityRules.is_automatic(picked):
		if world.warband.is_skill_open(int(run.merc_id), picked):
			return _refresh_refused_choice(peer_id, serial, "This skill is already in your book.")
		if level == 1 and not run.fits_carried_gear(AbilityRules.by_id(picked)):
			return _refresh_refused_choice(peer_id, serial, "Your carried gear no longer fits that skill.")
		return _take_ability(peer_id, serial, prop, picked)
	var result: Dictionary = run.take_mod(picked)
	if not bool(result.get("ok", false)):
		return _refresh_refused_choice(peer_id, serial, str(result.get("message", "That reward is no longer available.")))
	_claim_use(serial, peer_id)
	_broadcast({"t": "mod", "peer": peer_id, "id": picked,
		"message": str(result.get("message", ""))})
	_keep_leftovers(peer_id, prop, offers, picked)
	_release_if_spent(serial, Props.prop_kind(prop), prop)
	return result


func _can_choose(peer: int, serial: int, prop: Node3D) -> bool:
	var run = players.get(peer)
	if not is_instance_valid(run) or not is_instance_valid(run.body) or not is_instance_valid(prop):
		return false
	var owner := int(Props.payload_of(prop).get("owner", 0))
	return run_active and Props.prop_kind(prop) == "chest" and (owner == 0 or owner == peer) \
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
		var run = players[peer]
		var tags: Array = run.carrier_tags()
		for raw in _offers_for(serial, peer):
			var id := str(raw)
			var definition := AbilityRules.by_id(id)
			if not definition.is_empty():
				if not AbilityRules.is_automatic(id) and not world.warband.is_skill_open(int(run.merc_id), id) \
						and (level != 1 or run.fits_carried_gear(definition)):
					legal.append(id)
			elif Mods.has(id) and Mods.ready_of(id) and Mods.row_fits_carrier(id, tags) \
					and int(run.engine.stacks_of(id)) < Mods.max_stacks(id):
				legal.append(id)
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


## Faulty Chests: a card the chooser did not take stays on the ground as its own
## pickup, one a stack. The pickup is the same mini card chest a dropped card
## uses - one offer, that soul's own name on the lid - laid at the parent box's
## own feet so the walk back to it is a step, not a hunt.
func _keep_leftovers(peer_id: int, prop: Node3D, offers: Array,
		picked: String) -> void:
	if prop == null or not is_instance_valid(prop) or stage == null \
			or not is_instance_valid(stage):
		return
	var run = players.get(peer_id)
	if run == null or not is_instance_valid(run):
		return
	var kept := int(round(run.engine.stat("keep_offer")))
	if kept <= 0:
		return
	var left: Array[String] = []
	for id in offers:
		if str(id) != picked and not left.has(str(id)):
			left.append(str(id))
	kept = mini(kept, left.size())
	var at: Vector3 = prop.global_position
	var ground := Vector3(at.x, stage.global_position.y, at.z)
	for index in kept:
		var angle := TAU * float(index) / float(kept) + float(peer_id)
		var payload := {
			"payout": Mods.PAYOUT_CARDS, "style": "mini", "level": level,
			"owner": peer_id, "owner_name": _peer_name(peer_id),
			"owner_colour": _peer_colour(peer_id),
			"offers": {peer_id: [left[index]]}, "label": "AN UNCHOSEN CARD",
		}
		var card = _spawn_prop("chest", ground + Vector3(
			cos(angle) * 1.4, 0.0, sin(angle) * 1.4), payload)
		if card == null:
			continue
		draft_offers[int(card.get_meta("serial"))] = payload["offers"]
		_broadcast_prop(card, "chest", payload)


## A skill leaving an ABILITY chest. Two halves: the **skill** is this run's, and
## the run owns it - the body's key row is written here because the box that paid
## is standing on this machine, and the same skill is opened on every other
## machine's copy of the warband over the event below. Nothing is written to a
## player's ledger, and the whole set clears when the run ends.
func _take_ability(peer_id: int, serial: int, prop: Node3D, ability_id: String) -> Dictionary:
	var run = players.get(int(peer_id))
	if run == null or not is_instance_valid(run):
		return {"ok": false, "message": "That body is not in this run."}
	var definition: Dictionary = AbilityRules.by_id(ability_id)
	var display := str(definition.get("name", ability_id)).capitalize()
	var merc := int(run.merc_id)
	var warband = world.get("warband") if world != null else null
	if warband == null or merc <= 0:
		return {"ok": false, "message": "That body is not in this run."}
	warband.note_run_skill(merc, ability_id)
	var answer: Dictionary = warband.toggle_ability(merc, ability_id)
	var equipped := bool(answer.get("ok", false))
	_apply_hands(run, run.active_set)
	_claim_use(serial, peer_id)
	_broadcast({"t": "ability", "peer": peer_id, "merc": merc, "id": ability_id,
		"order": warband.assigned_keys(merc)})
	# The key is the skill's whatever the hands hold: the bar draws it only while
	# the carried pair can perform it, so the line says which piece it waits for
	# rather than pretending an empty key is a live one.
	var fitted: bool = run.fits_carried_gear(definition)
	var said := str(answer.get("message", "not on the bar"))
	if equipped:
		said = "on the bar" if fitted \
			else "on the bar, waiting for a %s" % AbilityRules.requirement_label(definition)
	var line := "%s  ·  %s" % [display, said]
	_status("THE ABILITY CHEST PAYS  ·  " + line, 5.0)
	_release_if_spent(serial, Props.prop_kind(prop), prop)
	state_changed.emit()
	return {"ok": true, "id": ability_id, "equipped": equipped, "message": line}


## Run keys aren't part of the saved warband mirror. Copy the host's resulting
## row (including an unchanged row for an incompatible skill); don't toggle on
## a lent warband, which would send another gear request back to the host.
func _apply_ability(event: Dictionary) -> void:
	var warband = world.get("warband") if world != null else null
	if warband == null:
		return
	var merc := int(event["merc"])
	warband.run_keys[merc] = event["order"]
	warband.note_run_skill(merc, str(event["id"]))
	var run = run_of_merc(merc)
	if run != null:
		_apply_hands(run, run.active_set)
	state_changed.emit()


func _open_shop(serial: int, actor) -> void:
	# G only reads the stall. No panel (or another soul's use packet) is never
	# permission to spend the purse, let alone sign a bargain.
	if not is_instance_valid(actor) or world.controller.active_body() != actor:
		return
	var hud = world.get("roguelite_hud")
	if is_instance_valid(hud) and hud.has_method("open_shop") and shop_wares.has(serial):
		hud.open_shop(serial, shop_wares[serial])


## Open the recruiter's board. The mirror of `_open_shop`: the host reads its own
## board out of `recruit_board`, and a guest's copy of it arrived with the prop's
## payload, so a guest's window is a local render of host-owned facts.
func _open_recruiter(serial: int, actor) -> void:
	var prop: Node3D = _props_by_serial.get(serial)
	if prop == null:
		return
	var hires: Array = recruit_board.get(serial, Props.payload_of(prop).get("hires", []))
	var hud = world.get("roguelite_hud")
	if hud != null and hud.has_method("open_recruiter"):
		hud.open_recruiter(serial, hires)
		return
	# No panel: the first body on the board is the press.
	var buyer = player_for(actor)
	var buyer_peer := int(buyer.peer_id) if buyer != null else local_peer()
	hire(serial, 0, buyer_peer)


## Buy one body off a recruiter's board. Host-authoritative exactly as `buy` is: a
## guest's press becomes a request and the host's answer is what stands a body up.
##
## The recruit is a warband mercenary from the frame it is paid for
## (`Warband.hire_recruit`), so it costs a place in no cap and its kit is locked;
## the field stands it up on the sprites' own frame (`stand_up_field`), and it is
## then handed a run runtime here, because `_spawn_runners` is otherwise called
## once an island. A recruit that dies is reaped like any dead name, and nothing
## in the run brings it back (`WarbandBody.expendable`).
func hire(serial: int, index: int, peer_id: int) -> Dictionary:
	if _client:
		send_request({"t": "hire", "serial": serial, "index": index})
		return {"ok": true, "message": "Sent to the host."}
	var prop: Node3D = _props_by_serial.get(serial)
	if prop == null:
		return {"ok": false, "message": "That recruiter is gone."}
	var board: Array = recruit_board.get(serial, [])
	if index < 0 or index >= board.size():
		return {"ok": false, "message": "That is not one of the recruiter's bodies."}
	var offer: Dictionary = board[index]
	if bool(offer.get("sold", false)):
		return {"ok": false, "message": "That one has already been bought."}
	var warband = world.get("warband") if world != null else null
	if warband == null:
		return {"ok": false, "message": "The warband is not here."}
	var result: Dictionary = warband.hire_recruit(offer)
	if not bool(result.get("ok", false)):
		return result
	# The body is the roster's from this frame, so the field can stand it up now
	# rather than on the next physics tick - and the runtime goes on it in the same
	# press, or the recruit would fight without its stats until the next island.
	if world.has_method("stand_up_field"):
		world.call("stand_up_field")
	_spawn_runners()
	gold_mirror = gold()
	_broadcast({"t": "gold", "total": gold_mirror})
	offer["sold"] = true
	board[index] = offer
	recruit_board[serial] = board
	_broadcast({"t": "sold", "serial": serial, "index": index,
		"price": int(offer.get("price", 0)), "peer": peer_id})
	_broadcast({"t": "notice", "text": str(result.get("message", "")), "seconds": 3.5})
	return result


## Pay a bought recruit off from the board that sold him. Host-authoritative like
## every other stop verb, and the inverse of `hire`: the runtime goes, the roster
## row goes (`Warband.dismiss_recruit`) and the body leaves the field on the same
## press (`WorldScene.dismiss_body`). Only a recruit may be dismissed - a sworn
## mercenary is the band's, and a body a human soul is inside is never taken out
## from under it.
func dismiss(merc_id: int) -> Dictionary:
	if _client:
		send_request({"t": "dismiss", "merc": merc_id})
		return {"ok": true, "message": "Sent to the host."}
	var warband = world.get("warband") if world != null else null
	if warband == null:
		return {"ok": false, "message": "The warband is not here."}
	var controller = world.get("controller") if world != null else null
	if controller != null and controller.has_method("possessing_peers"):
		for peer in controller.possessing_peers():
			if int(controller.call("merc_for_peer", peer)) == merc_id:
				return {"ok": false,
					"message": "A soul is inside that body: step out of it first."}
	var result: Dictionary = warband.dismiss_recruit(merc_id)
	if not bool(result.get("ok", false)):
		return result
	# The runtime goes with the name: a body that is no longer in the party must not
	# keep drafting, holding a peer row or feeding the party's own stats.
	players.erase(ALLY_PEER_BASE + maxi(1, merc_id))
	if world.has_method("dismiss_body"):
		world.call("dismiss_body", merc_id)
	_broadcast({"t": "notice", "text": str(result.get("message", "")), "seconds": 3.0})
	return result


## Bind what the player actually read, including the body inside the soul's ring.
## The host compares the quote; it never uses its price or merc as authority.
func shop_quote(ware: Dictionary, peer: int) -> Dictionary:
	var run = players.get(peer)
	return {"id": str(ware.get("id", "")), "price": int(ware.get("price", -1)),
		"merc": int(run.merc_id) if is_instance_valid(run) else -1,
		"seed": run_seed, "field": _floor_serial}


func buy(serial: int, index: int, peer_id: int, quote: Dictionary) -> Dictionary:
	if _client:
		send_request({"t": "buy", "serial": serial, "index": index, "quote": quote})
		return {"ok": true, "message": "Sent to the host."}
	var prop := prop_for_serial(serial)
	if not run_active or Props.prop_kind(prop) != "shop":
		return {"ok": false, "message": "That stall is gone."}
	var wares: Array = shop_wares.get(serial, [])
	if index < 0 or index >= wares.size():
		return {"ok": false, "message": "That is not one of the wares."}
	var ware: Dictionary = wares[index]
	if quote != shop_quote(ware, peer_id):
		return {"ok": false, "message": "That offer or your seat has changed. Read the stall again."}
	if bool(ware.get("sold", false)):
		return {"ok": false, "message": "That one is already sold."}
	var run = players.get(peer_id)
	if not is_instance_valid(run) or not is_instance_valid(run.body) or world.controller.body_for_peer(peer_id) != run.body:
		return {"ok": false, "message": "Only the soul seated in this body can buy for it."}
	if Array(ware.get("signers", [])).has(int(run.merc_id)):
		return {"ok": false, "message": "This body has already signed that compact."}
	if not run.body.alive or run.body.downed or run.body.global_position.distance_to(prop.global_position) > INTERACT_REACH + 0.5:
		return {"ok": false, "message": "Stand at the stall in your own living body."}
	var price := int(ware.get("price", -1))
	if price <= 0 or world.warband == null or world.warband.lent:
		return {"ok": false, "message": "The stall cannot take payment."}
	if gold() < price:
		return {"ok": false, "message": "The stall wants %d gold; the purse holds %d." % [
			price, gold()]}
	var result: Dictionary = run.take_mod(str(ware.get("id", "")))
	if not bool(result.get("ok", false)):
		return result
	_spend_gold(price)
	var buyer := _peer_name(peer_id)
	_record_sale(ware, int(run.merc_id), buyer)
	# Props have their own deep-copied payload. Late joiners must see the sale
	# without replaying the grant or subtracting the price again.
	Props.payload_of(prop)["wares"] = wares
	_broadcast({"t": "sold", "serial": serial, "index": index, "buyer": buyer,
		"merc": run.merc_id, "id": ware.id, "field": _floor_serial, "seed": run_seed})
	_broadcast({"t": "mod", "peer": peer_id, "merc": run.merc_id, "id": ware.id,
		"field": _floor_serial, "seed": run_seed, "message": str(result.get("message", ""))})
	_refresh_shop_board(serial)
	return result


# Ordinary stock is shared; a compact has a signature line for each body.
func _record_sale(ware: Dictionary, merc: int, buyer: String) -> void:
	if bool(ware.get("compact", false)):
		var signers: Array = ware.get("signers", [])
		if not signers.has(merc):
			signers.append(merc)
		ware["signers"] = signers
	else:
		ware["sold"] = true
		ware["buyer"] = buyer


func _refresh_shop_board(serial: int) -> void:
	var shop := prop_for_serial(serial)
	if shop != null:
		Props.update_stock(shop, shop_wares[serial])
	var hud = world.get("roguelite_hud")
	if is_instance_valid(hud) and hud.has_method("refresh_shop"):
		hud.refresh_shop(serial, shop_wares[serial])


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
	if not _opened.has("chest"):
		_status("Claim the party's chests first.", 2.5)
		return
	if not level_cleared and not shop_level:
		return
	var payload := Props.payload_of(prop)
	_advance(str(payload.get("biome", biome_id)), payload.get("contract", {}), true)


func _peer_label(peer_id: int) -> String:
	if peer_id == local_peer():
		return "YOU"
	if world != null and world.get("warband") != null:
		return world.warband.roster.name_of(_merc_for_peer(peer_id)).to_upper()
	return "P%d" % peer_id


func _merc_for_peer(peer_id: int) -> int:
	if world == null or world.get("controller") == null:
		return -1
	return int(world.controller.merc_for_peer(peer_id))


## Take the next level. Host only. `chosen_biome` is the gate the party walked
## through: the next level is fought in that biome, and the ground is rebuilt for
## it. A new depth block is new ground whatever the gate says, because the island
## itself moves.
func advance_level(chosen_biome: String = "") -> void:
	_advance(chosen_biome, {}, false)


func _advance(chosen_biome: String, contract: Dictionary, live: bool) -> void:
	if not run_active or _client or is_preparing():
		return
	if not (level_cleared or shop_level) or not _opened.has("chest"):
		return
	var next := level + 1
	var next_island := int((next - 1) / LEVELS_PER_ISLAND)
	var target := chosen_biome if not chosen_biome.is_empty() else biome_id
	var moved := next_island != stage_index or target != biome_id
	if live and moved:
		_request_door(target, run_seed, next_island, next, int(_variations.get(target, 0)), contract)
	else:
		_enter_level(next, next_island, target, contract, moved, null)


func _enter_level(next: int, next_island: int, target: String, contract: Dictionary,
		moved: bool, prepared: RogueliteStage) -> void:
	if not contract.is_empty():
		active_contract = contract
	wave = int((next - 1) % LEVELS_PER_ISLAND) + 1
	stage_index = next_island
	if moved:
		_begin_island(target, [], prepared)
	_begin_level()
	_broadcast_state()


# --- ending ----------------------------------------------------------------

## The run ends when the band does. There is no final level: the record is the
## level the last body fell on, and the boss key it earned stays banked.
func _finish_run(_won: bool = false) -> void:
	if _client or not run_active:
		return
	var receipt := {"t": "end", "reason": "wipe", "seed": run_seed,
		"level": level, "biome": biome_id, "kills": total_kills,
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
		meta.note_run(int(receipt.level), int(receipt.kills))
	# Keys and gold were paid during play. Acknowledging the page has no
	# economic or world-side effect, and cannot hold the other seats here.
	Perf.begin("wipe.restore")
	_close_run()
	Perf.end()
	Perf.begin("wipe.recap")
	run_wiped.emit(receipt, previous_best, banked_keys)
	Perf.end()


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
	active_contract.clear()
	_chest_paid.clear()
	_trial_budget_mult = 1.0
	_trial_live_cap_add = 0
	_trial_extra_elites = 0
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
	for peer in players:
		var run = players[peer]
		if run == null or not is_instance_valid(run):
			continue
		# A run is over; nobody leaves it on the dirt. The roster, the HUD and
		# the world's wipe rule all expect a party that is still standing - except
		# a hireling, who is nobody's to hand back: his ten seconds run on where he
		# fell, so the band loses him on the ground it happened.
		if run.body != null and is_instance_valid(run.body) \
				and _flag(run.body, "downed", false) \
				and not _flag(run.body, "expendable", false):
			run.body.revive_from_downed(1.0)
		run.unbind()
		run.queue_free()
	players.clear()
	for body in _saved.keys():
		if not is_instance_valid(body):
			continue
		var spot: Dictionary = _saved[body]
		(body as Node3D).global_position = spot.get("position", (body as Node3D).global_position)
		body.bounds = float(spot.get("bounds", 31.5))
		if body.combat != null:
			body.combat.target_mask = int(spot.get("mask", 2))
		if body.has_method("accept_network_input"):
			body.accept_network_input(Vector2.ZERO, false)
		if world != null and world.has_method("_wire_projectiles"):
			world._wire_projectiles(body)
	_saved.clear()
	# end_run's armed signal dresses the whole roster synchronously. Do it once,
	# after unbind has removed every runner's extra keys and run stat overrides.
	var warband = world.get("warband") if world != null else null
	if warband != null:
		warband.end_run()
	_pending_hands.clear()
	_chest_kills = 0
	_gold_remainder.clear()
	var hud = world.get("roguelite_hud") if world != null else null
	if hud != null and hud.has_method("close_all"):
		hud.close_all()
	state_changed.emit()


# --- firing and throwing ---------------------------------------------------

## A run body released a bow or a staff. Answers true when the run owned the
## shot; false leaves the campaign's own firing path to spend it.
func fire(actor, origin: Vector3, direction: Vector3, speed: float, charge: float) -> bool:
	var run = player_for(actor)
	if run == null or not is_instance_valid(run):
		return false
	if run.is_downed():
		return true
	var plan: Dictionary = run.fire_plan(origin, direction)
	if plan.is_empty():
		return false
	# The arena has no quiver: a run is fought with the weapon, not the campaign's
	# stock of shafts. `_spawn_runners` clears the body's ammo gate for the run and
	# `_close_run` hands the campaign's gate back.
	var rig = actor.rig
	var base := float(CombatScript.damage_for(int(rig.bow_index), charge,
		rig.ranged_scale(), rig.flat_bonus("flat_ranged")))
	var profile: Dictionary = run.active_profile()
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
	var damage_scale := float(plan.get("damage_scale", 1.0)) * float(profile.get("damage_mult", 1.0))
	var crit := bool(plan.get("crit", false))
	if crit:
		damage_scale *= float(plan.get("crit_mult", 2.0))
	# Broadhead's point: a point of damage on every shaft, added after the
	# multipliers so a share of the base never dilutes it.
	var flat := maxf(0.0, float(plan.get("damage_add", 0.0)))
	var size := float(plan.get("size", 1.0))
	var travel := maxf(0.2, float(plan.get("speed", 1.0)))
	var fall := maxf(0.0, float(plan.get("drop", 1.0)))
	for index in shots:
		var angle := 0.0
		if shots > 1:
			angle = spread * (float(index) - float(shots - 1) * 0.5) * 0.5
		else:
			angle = _rng.randf_range(-spread, spread) * 0.5
		var shot_direction := direction.rotated(Vector3.UP, angle)
		# The first arrow carries the full number; the split fan's extras carry
		# 85%, Split Fletching's carry 25%, and an extra from Double Nock or a
		# recast pays in full.
		var factor := 1.0
		if index >= 1 and index < split_end:
			factor = 0.85
		elif index >= split_end and index < arrow_split_end:
			factor = 0.25
		var damage := (base * damage_scale + flat) * factor
		var arrow := ArrowScript.new()
		arrow.source_id = int(actor.slot)
		arrow.shooter = actor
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
		arrow.on_hit = run.hit_hook(profile)
		# A shaft that burns out without a body is the miss Hot Streak counts.
		if not arrow.impacted.is_connected(run.note_shot_impact):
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
	if shots > 1 or bool(plan.get("scatter", false)):
		ProcFx.flare(stage, origin, Color(0.85, 0.9, 1.0), 0.2)
	return true


## A run body let a blade go. Multi-charge throwing weapons keep their own clock;
## anything else is one throw on a rhythm, exactly as the campaign has it.
func throw_weapon(actor, origin: Vector3, direction: Vector3, speed: float,
		charge: float, weapon: String, weapon_index: int) -> bool:
	var run = player_for(actor)
	if run == null or not is_instance_valid(run):
		return false
	if run.is_downed():
		return true
	var profile: Dictionary = run.active_profile()
	if not run.spend_throw():
		_status("No throw left in the hand  ·  it comes back.", 1.5)
		return true
	var rolled: Dictionary = run.engine.roll_crit()
	var crit: bool = bool(rolled.get("crit", false))
	var damage: float = float(CombatScript.throw_damage(weapon, weapon_index, charge,
		actor.rig.throw_scale()))
	damage *= run.damage_multiplier() * float(profile.get("damage_mult", 1.0))
	if crit:
		damage *= float(rolled.get("mult", 2.0))
	var thrown := ThrownScript.new()
	thrown.weapon = weapon
	thrown.weapon_index = weapon_index
	thrown.source_id = int(actor.slot)
	thrown.shooter = actor
	thrown.hit_mask = 1 | 2 | 4
	thrown.authoritative_damage = true
	thrown.crit = crit
	thrown.proc_coeff = float(profile.get("proc", 1.0)) * run.proc_multiplier()
	thrown.gore_mult = float(profile.get("gore", 1.0))
	thrown.impact_scale = maxf(0.0, float(profile.get("knockback", 1.0))
		* run.engine.knockback_multiplier())
	thrown.gravity_scale = 1.35 if str(profile.get("archetype", "")) in [
		"throwing_axe", "javelin"] else 1.0
	thrown.on_hit = run.hit_hook(profile)
	thrown.damage_filter = run.damage_filter()
	thrown.blade_length = float(PlayerArcher.dagger_profile(weapon_index).length) if weapon == "dagger" else float(PlayerArcher.SWORD_DATA[
			clampi(weapon_index, 0, PlayerArcher.SWORD_DATA.size() - 1)].length)
	world._arm_projectile(thrown, actor)
	world.add_child(thrown)
	thrown.piece_id = ""
	thrown.launch(origin, direction, speed, damage, world._projectile_exclude(actor))
	world._keep_projectile(thrown)
	return true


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
		"double":
			_direct_hit(run, effect)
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
		"bleed":
			_open_bleed(run, effect)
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
	return Vector3(at.x, stage.global_position.y, at.z)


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
			mob.take_damage(damage, source, false)
			hit = true
			if _flag(mob, "alive", true) == false:
				run.proc_hit(mob, true, damage)
	if not hit:
		return
	var colour := _proc_colour(effect, ProcFx.SPARK)
	var floor_at := _ground(at)
	# A crit burst is splash maths with a different promise: the star is the crit
	# itself, and the pressure front is only its wake.
	if str(effect.get("mod", "")) == "crit_blast":
		ProcFx.crit_star(world, at + Vector3.UP * 1.0, colour)
		ProcFx.blast_front(world, floor_at, radius, colour)
		_broadcast_fx("crit", floor_at, [], effect, {"radius": radius})
		return
	match visual:
		"spike":
			ProcFx.spike_ring(world, floor_at, radius, colour)
		"splash":
			ProcFx.splash_gout(world, floor_at, radius, colour)
		"whirlwind":
			ProcFx.whirl_vortex(world, floor_at, radius, colour)
		_:
			ProcFx.blast_front(world, floor_at, radius, colour)
	_broadcast_fx(visual, floor_at, [], effect, {"radius": radius})


## Double Tap's second booking: the same body, again, no proc of its own.
func _direct_hit(run, effect: Dictionary) -> void:
	var target = effect.get("target")
	if target == null or not is_instance_valid(target):
		return
	if not _flag(target, "alive", true) or not target.has_method("take_damage"):
		return
	var damaged := float(effect.get("damage", 0.0))
	if damaged <= 0.0:
		return
	var source := int(run.body.slot) if run.body != null else -1
	var before: Variant = target.get("health")
	target.take_damage(damaged, source, false)
	if not is_instance_valid(target):
		return
	if before != null:
		damaged = float(before) - float(target.get("health"))
		if damaged <= 0.0:
			return
	var at: Vector3 = (target as Node3D).global_position + Vector3.UP * 1.15
	ProcFx.double_flash(world, at, _proc_colour(effect, ProcFx.SPARK))
	_broadcast_fx("double", at, [], effect)
	if _flag(target, "alive", true) == false:
		run.proc_hit(target, true, damaged)


## A standing field: a shot's own aura. One entry, ticked at four a second, and
## it costs a dictionary rather than a node with an Area3D on it. The field's own
## art is a `proc_aura.gd` node that pulses for exactly the field's duration, so
## the light a player sees is the volume they are standing in.
func _open_zone(run, effect: Dictionary) -> void:
	var duration: float = maxf(0.1, float(effect.get("duration", 3.0)))
	var per_tick: float = float(effect.get("damage", 0.0)) * 0.25
	if per_tick <= 0.0:
		return
	var at: Vector3 = effect.get("position", run.body.global_position if run.body != null else Vector3.ZERO)
	var radius := float(effect.get("radius", 2.5))
	var floor_at := _ground(at)
	_zones.append({"position": at, "radius": radius,
		"per_tick": per_tick, "left": duration, "clock": 0.0,
		"source": int(run.body.slot) if run.body != null else -1, "run": run})
	ProcFx.zone_field(world, floor_at, radius, duration,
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
			for mob in _mobs.duplicate():
				if not is_instance_valid(mob) or not (mob is Node3D):
					continue
				if not _flag(mob, "alive", true):
					continue
				if (mob as Node3D).global_position.distance_to(at) > radius:
					continue
				if mob.has_method("take_damage"):
					mob.take_damage(amount, source, false)
					if run != null and _flag(mob, "alive", true) == false:
						run.proc_hit(mob, true, amount)
		zone["left"] = left
		zone["clock"] = clock
		keep.append(zone)
	_zones = keep


## One landed melee hit opens a bleed on the body: a quarter of the wound every
## quarter-second for `seconds`. It follows the body, so a mob that runs does not
## leave its blood behind, and it pays through the same `take_damage` funnel as
## every other wound.
func _open_bleed(run, effect: Dictionary) -> void:
	var target = effect.get("target")
	if target == null or not is_instance_valid(target) or not target.has_method("take_damage"):
		return
	var total := maxf(0.0, float(effect.get("damage", 0.0)))
	var seconds := maxf(0.1, float(effect.get("seconds", 3.0)))
	if total <= 0.0:
		return
	var ticks := maxf(1.0, seconds / 0.25)
	_bleeds.append({
		"target": target, "per_tick": total / ticks, "left": seconds,
		"clock": 0.0, "source": int(run.body.slot) if run.body != null else -1,
		"run": run,
	})
	# The wound is drawn where the body stands, and it keeps dripping for as long
	# as the clock does: one pool plus a drip emitter, never a node per tick.
	var at: Vector3 = (target as Node3D).global_position
	ProcFx.bleed_drip(world, at, seconds, _proc_colour(effect, ProcFx.BLOOD))
	_broadcast_fx("bleed", at, [], effect, {"seconds": seconds})


func _tick_bleeds(delta: float) -> void:
	if _bleeds.is_empty():
		return
	var keep: Array = []
	for entry in _bleeds:
		var target = entry.get("target")
		if target == null or not is_instance_valid(target) \
				or not _flag(target, "alive", true):
			continue
		var left := float(entry.get("left", 0.0)) - delta
		var clock := float(entry.get("clock", 0.0)) + delta
		if clock >= 0.25:
			clock = 0.0
			var amount := float(entry.get("per_tick", 0.0))
			var run = entry.get("run")
			target.take_damage(amount, int(entry.get("source", -1)), false)
			if run != null and _flag(target, "alive", true) == false:
				run.proc_hit(target, true, amount)
		if left > 0.0:
			entry["left"] = left
			entry["clock"] = clock
			keep.append(entry)
	_bleeds = keep


## Rare Treasure: a body leaves one card on the ground for whoever reaches it. The
## chest is the card, so the drop is a small cache holding one offer per body.
func _drop_card(run, effect: Dictionary) -> void:
	var candidates: Array[String] = []
	for id in run.engine.stacks:
		if int(run.engine.stacks[id]) < Mods.max_stacks(str(id)):
			candidates.append(str(id))
	var at: Vector3 = effect.get("position", Vector3.ZERO)
	var offer := Mods.roll_shelf(_rng, Mods.SOURCE_STALL, stage_index + 1, 1,
		int(run.luck()), candidates, run.carrier_tags())
	if offer.is_empty():
		return
	var table: Dictionary = {}
	for peer in players:
		var held = players[peer]
		if held == null or not is_instance_valid(held):
			continue
		if int(held.engine.stacks.get(offer[0], 0)) >= Mods.max_stacks(offer[0]):
			continue
		table[int(peer)] = offer
	if table.is_empty():
		return
	var card_payload := {"payout": Mods.PAYOUT_CARDS, "style": "mini",
		"offers": table, "label": "A CARD, DROPPED"}
	var card = _spawn_prop("chest", Vector3(at.x, stage.global_position.y, at.z),
		card_payload)
	if card == null:
		return
	draft_offers[int(card.get_meta("serial"))] = table
	_broadcast_prop(card, "chest", card_payload)


## Level Up: two carried rows gain a stack, chosen from what the body holds and
## has not finished. It is the pool's only row that writes to other rows.
func _level_up(run, effect: Dictionary) -> void:
	var picks := maxi(1, int(effect.get("count", 2)))
	var rows: Array[String] = []
	for id in run.engine.stacks:
		if int(run.engine.stacks[id]) < Mods.max_stacks(str(id)):
			rows.append(str(id))
	var raised := 0
	while raised < picks and not rows.is_empty():
		var index := _rng.randi_range(0, rows.size() - 1)
		var id := rows[index]
		rows.remove_at(index)
		if run.engine.add_mod(id):
			raised += 1
	if raised > 0:
		run.apply_stats()
		_status("LEVEL UP  ·  %d upgrade%s stronger" % [raised, "" if raised == 1 else "s"], 4.0)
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
		var payload := {"payout": Mods.PAYOUT_ROLL, "style": "mini",
			"owner": int(peer), "owner_name": _peer_name(int(peer)),
			"owner_colour": _peer_colour(int(peer))}
		var chest = _spawn_prop("chest", spot, payload)
		if chest != null:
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
	node.life = 1.1
	node.delay = float(effect.get("delay", 0.0))
	node.hit_callback = Callable(run, "proc_hit")
	world.add_child(node)
	node.launch(origin, direction, speed, float(effect.get("damage", 0.0)))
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
	ProcFx.arc_blade(world, at + Vector3.UP * 1.2, target_at,
		_proc_colour(effect, ProcFx.SPARK))
	_broadcast_fx("arc", at, [target_at], effect)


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
	_broadcast_fx("nova", at, [], effect)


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
			found.take_damage(damage, int(run.body.slot) if run.body != null else -1, false)
			if _flag(found, "alive", true) == false:
				run.proc_hit(found, true, damage)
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
	var node = _proc_projectile(run, effect, "bomb", at,
		Vector3.ZERO, 0.0, float(effect.get("radius", 3.0)))
	node.delay = float(effect.get("delay", 1.2))
	node.life = node.delay + 0.5
	ProcFx.bomb_charge(world, at, float(effect.get("radius", 3.0)),
		float(effect.get("delay", 1.2)),
		_proc_colour(effect, ProcFx.BLOOD))
	_broadcast_fx("bomb", at, [], effect, {"radius": float(effect.get("radius", 3.0)),
		"seconds": float(effect.get("delay", 1.2))})


func _spawn_shockwave(run, effect: Dictionary) -> void:
	if run.body == null:
		return
	var forward: Vector3 = effect.get("forward", Vector3.FORWARD)
	forward.y = 0.0
	if forward.length_squared() < 0.001:
		forward = -run.body.global_transform.basis.z
	forward = forward.normalized()
	var damage: float = float(effect.get("damage_scale", 0.45)) * float(run.active_profile().get("proc", 1.0)) * 60.0 * run.damage_multiplier()
	var node = _proc_projectile(run, {"damage": damage, "pierce": effect.get("pierce", 1),
		"crit": bool(effect.get("crit", false))}, "wave",
		run.body.global_position + Vector3.UP * 0.9 + forward * 1.2,
		forward, 18.0, 1.4)
	node.life = 0.42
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


func fortune_fx(style: String, start: Vector3, stop: Vector3, beat: int) -> void:
	if _client or not run_active or not is_instance_valid(stage):
		return
	FortuneStrikes.draw(stage, style, start, stop, beat)
	_broadcast_fx("fortune_strike", start, [stop], {}, {"style": style, "beat": beat,
		"seed": run_seed, "field": _floor_serial})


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


func _broadcast_state() -> void:
	# A late join must see the same exit state as the player who claimed the last reward.
	var kits: Array = []
	for run in players.values():
		if is_instance_valid(run):
			kits.append(_hand_event(run, "hands"))
	_broadcast({"t": "state", "seed": run_seed, "island": stage_index + 1,
		"stage": stage_index + 1, "level": level, "wave": wave,
		"levels_per_island": LEVELS_PER_ISLAND, "biome": biome_id,
		"faction": str(StageScript.biome(biome_id).faction),
		"active": wave_active, "cleared": level_cleared,
		"boss_level": boss_level, "boss": boss_level, "shop_level": shop_level,
		"market_level": market_level, "field": _floor_serial, "contract": active_contract,
		"variation": maxi(0, int(_variations.get(biome_id, 1)) - 1),
		"gate_ticket": _stage_ticket, "kits": kits,
		"keys_earned": keys_earned,
		"kind": _kind_for_level(level),
		"gold": gold(), "living": _live_mobs(), "kills": total_kills, "gates_open": _opened.has("chest")})


func send_request(request: Dictionary) -> void:
	var session = _session()
	if session != null and session.has_method("send_roguelite_request"):
		session.send_roguelite_request(request)


## Host: a guest's request, already attributed by the wire's sender id.
func handle_request(peer_id: int, request: Dictionary) -> void:
	if _client: return
	if request.get("t") in ["armory_use", "armory_receipt"]:
		var session = _session()
		if session != null: session.armory_wire.request(session, peer_id, request)
		return
	if request.get("t") == "start":
		var actor = world.controller.body_for_peer(peer_id) if world != null else null
		if is_instance_valid(actor) and actor.alive and not actor.downed and world.town != null \
				and world.town.service_at(actor.global_position, actor) == "roguelite_portal":
			if request_start_run().ok:
				_requester = peer_id
		return
	if not run_active:
		if request.get("t") == "sync" and practice != null: practice.sync_peer(peer_id)
		return
	var body = world.controller.body_for_peer(peer_id) if world != null else null
	match str(request.get("t", "")):
		"sync":
			# A guest that joined under a live run is owed the whole picture:
			# which island, which wave, what is standing on it and what is lying
			# on it.
			if run_active:
				_broadcast_state()
				if field_relics != null:
					field_relics.sync_peer()
				for serial in _props_by_serial:
					var prop: Node3D = _props_by_serial[serial]
					if prop != null and is_instance_valid(prop):
						var packet := {"t": "prop", "serial": serial, "kind": Props.prop_kind(prop),
							"at": prop.global_position, "payload": Props.payload_of(prop)}
						if _users.has(serial):
							packet["users"] = _users[serial]
						_broadcast(packet)
				for mob in _mobs:
					if not is_instance_valid(mob) or not _mob_events.has(str(mob.name)):
						continue
					var event: Dictionary = _mob_events[str(mob.name)].duplicate()
					event["at"] = mob.global_position
					if mob is BloodSpawn:
						event["snapshot"] = mob.snapshot()
					_broadcast(event)
				if elite_rites != null: elite_rites.sync_peer(peer_id)
				if practice != null: practice.sync_peer(peer_id)
				var session = _session()
				if session != null and session.has_method("send_roguelite_to"):
					for phase_row: Array in _fire_live.values():
						var packet: Dictionary = phase_row[0].duplicate()
						packet["age"] = float(Engine.get_physics_frames() - int(phase_row[1])) / Engine.physics_ticks_per_second
						session.send_roguelite_to(peer_id, packet)
				_broadcast_gate_open() # late join: fence its full replay as well
		"swap":
			if body != null:
				swap_hands(body)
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
				_reply_to_draft(peer_id, serial, {"ok": false, "offers": [], "message": "Move closer to your chest."})
		"choose":
			var serial := int(request.get("serial", 0))
			var index := int(request.get("index", -1))
			var offers := _offers_for(serial, peer_id)
			var answer: Dictionary
			if index < 0 or index >= offers.size() or str(request.get("id", "")) != str(offers[index]):
				answer = _refresh_refused_choice(peer_id, serial, "Choose one of the remaining rewards.")
			else:
				answer = choose_draft(peer_id, serial, index)
			_reply_to_draft(peer_id, serial, answer)
		"buy":
			var quote: Variant = request.get("quote")
			if not quote is Dictionary:
				return
			var answer := buy(int(request.get("serial", 0)), int(request.get("index", -1)), peer_id, quote)
			if not bool(answer.ok):
				var session = _session()
				if session != null:
					session.send_roguelite_to(peer_id, {"t": "notice", "text": answer.message, "seconds": 3.5})
		"hire":
			hire(int(request.get("serial", 0)), int(request.get("index", 0)), peer_id)
		"dismiss":
			dismiss(int(request.get("merc", -1)))


func _reply_to_draft(peer: int, serial: int, answer: Dictionary) -> void:
	var session = _session()
	if session != null and session.has_method("send_roguelite_to"):
		session.send_roguelite_to(peer, {"t": "draft_reply", "serial": serial, "field": _floor_serial,
			"claimed": (_users.get(serial, {}) as Dictionary).has(peer),
			"seed": run_seed, "ok": bool(answer.get("ok", false)), "offers": answer.get("offers", []),
			"message": str(answer.get("message", ""))})


func _use_serial(serial: int, actor, peer_id: int = 1) -> void:
	var prop: Node3D = _props_by_serial.get(serial)
	if prop == null:
		return
	match Props.prop_kind(prop):
		"chest":
			_open_chest(serial, actor)
		"shop":
			_open_shop(serial, actor)
		"rack":
			var town_node = world.get("town") if world != null else null
			var panel = town_node.get("forge_panel") if town_node != null else null
			if panel != null and panel.has_method("open"):
				panel.open("rack")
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
		if joined and not run_active and event.get("reason") == "wipe":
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
		"infernal":
			if _client and _current_field(event) and is_instance_valid(stage):
				_fire_mirror.receive(stage, event, float(event.get("age", 0.0)))
		"relic":
			if _client and field_relics != null and _current_field(event):
				field_relics.apply_event(event)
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
				hud.draft_accepted(serial)
			else:
				var offers: Array = event.get("offers", [])
				var prop := prop_for_serial(serial)
				if prop != null and not offers.is_empty():
					_write_offer_row(prop, serial, local_peer(), offers)
				hud.draft_refused(serial, offers, str(event.get("message", "")))
		"state":
			_apply_state(event)
		"prop":
			_apply_prop(event)
		"prop_gone":
			_apply_prop_gone(event)
		"mod":
			_apply_mod(event)
		"ability":
			_apply_ability(event)
		"armor":
			_apply_armor(event)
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
		"mob_burst", "mob_dead":
			if _client and _current_field(event):
				_apply_mob_terminal(event)
		"hands", "rebind":
			if _client:
				_receive_hands(event)
				state_changed.emit()
		"fx":
			_apply_fx(event)
		"staff_fx":
			if _client and is_instance_valid(world.abilities):
				world.abilities.apply_staff_fx(event)
		"revived":
			var run = players.get(int(event.get("peer", 0)))
			if run != null and is_instance_valid(run) \
					and not _flag(run.body, "expendable", false):
				run.body.revive_from_downed(0.5)
		"unseal":
			if _current_field(event):
				_opened["chest"] = true
		"sold":
			# The ware is the event's whole business: what it cost arrives as the
			# authoritative total on the `gold` event, so a guest never subtracts a
			# price of its own and never counts a purse twice.
			var serial := int(event.get("serial", 0))
			var wares: Array = shop_wares.get(serial, [])
			var index := int(event.get("index", 0))
			if _current_field(event) and index >= 0 and index < wares.size() and str(wares[index].id) == str(event.get("id", "")):
				var ware: Dictionary = wares[index]
				_record_sale(ware, int(event.get("merc", -1)), str(event.get("buyer", "")))
				_refresh_shop_board(serial)
		"notice":
			_status(str(event.get("text", "")), float(event.get("seconds", 3.0)))
		"end":
			# An end belongs only to the run this seat joined. Never let a
			# duplicate book it twice, or a late end close the next island.
			if not _client or not run_active or int(event.get("seed", -1)) != run_seed:
				return
			if event.get("reason") == "wipe":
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
		_replicas[str(event.name)] = null
		_mobs.erase(mob)
		world.guards.erase(mob)
		corpses.append(mob)


func _apply_state(event: Dictionary, prepared: RogueliteStage = null) -> void:
	var was_running := run_active
	var next_field := int(event.get("field", _floor_serial))
	run_seed = int(event.get("seed", run_seed))
	var new_stage := maxi(0, int(event.get("island", int(event.get("stage", 1)))) - 1)
	var new_level := int(event.get("level", level))
	var new_biome := str(event.get("biome", biome_id))
	if not was_running or new_level != level or next_field != _floor_serial:
		_clear_stage_props()
		# A new level on the wire is a new field: the last one's bodies, standing
		# or lying, are replicas of a wave the host has already left behind.
		_free_mobs()
	_floor_serial = next_field
	# Ground is rebuilt when the party moves to a new depth block, when the run
	# begins, or when a gate changed the biome inside the same block: the dressing
	# follows the door that was taken, not the island counter.
	var rebuild := prepared != null or not was_running or new_stage != stage_index \
		or not is_instance_valid(stage) or new_biome != biome_id
	if rebuild:
		stage_index = new_stage
		biome_id = new_biome
		run_active = true
		if not was_running:
			run_started.emit()
		# A run that has just begun holds no skill yet, on a guest's copy as much
		# as on the host's: the picks arrive as `ability` events from here on.
		var warband = world.get("warband") if world != null else null
		if not was_running and warband != null:
			warband.begin_run()
		_variations[biome_id] = int(event.get("variation", 0))
		_build_stage(prepared)
		_spawn_runner_replicas()
	for kit: Dictionary in event.get("kits", []):
		_receive_hands(kit)
	level = new_level
	wave = int(event.get("wave", wave))
	wave_active = bool(event.get("active", false))
	level_cleared = bool(event.get("cleared", false))
	shop_level = bool(event.get("shop_level", false))
	market_level = bool(event.get("market_level", false))
	boss_level = bool(event.get("boss_level", false))
	if boss_level and level_cleared and not _mobs.is_empty():
		_dismiss_encounter()
	if bool(event.get("gates_open", false)):
		_opened["chest"] = true
	else:
		_opened.erase("chest")
	var contract: Variant = event.get("contract", {})
	if contract is Dictionary and not (contract as Dictionary).is_empty():
		active_contract = contract
	gold_mirror = int(event.get("gold", gold_mirror))
	total_kills = int(event.get("kills", total_kills))
	keys_earned = maxi(keys_earned if was_running else 0, int(event.get("keys_earned", 0)))
	state_changed.emit()


func _spawn_runner_replicas() -> void:
	# Guests do not simulate, but their HUD needs a runtime per body for the mod
	# list and the local hand's profile. The body's own hooks are the host's.
	if players.is_empty():
		for body in _world_bodies():
			if not is_instance_valid(body):
				continue
			var merc := _merc_of(body)
			_add_runner(body, _peer_of_merc(merc), merc)


func _apply_prop(event: Dictionary) -> void:
	if not is_instance_valid(stage):
		return
	var serial := int(event["serial"])
	if event.get("kind") == "chest" and event.get("users") is Dictionary:
		_users[serial] = event.users
	if _props_by_serial.has(serial):
		return # A joining peer's sync can re-announce a chest already standing.
	var at: Vector3 = event.get("at", Vector3.ZERO)
	var kind := str(event.get("kind", ""))
	var payload: Dictionary = event.get("payload", {})
	if kind == Fortune.KIND and (not _client or not _current_field(payload) or _opened.has(serial)):
		return
	var node := _spawn_prop(kind, at, payload, serial)
	if node == null:
		return
	if kind == "shop":
		shop_wares[serial] = payload.get("wares", [])
	elif kind == "recruiter":
		recruit_board[serial] = payload.get("hires", [])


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


func _apply_mod(event: Dictionary) -> void:
	var peer := int(event.get("peer", 0))
	var run = players.get(peer)
	if event.has("merc"):
		if not _current_field(event):
			return
		run = run_of_merc(int(event.merc))
	if run == null or not is_instance_valid(run):
		return
	run.take_mod(str(event.get("id", "")))
	if peer == local_peer():
		_status(str(event.get("message", Mods.name_of(str(event.get("id", ""))))), 4.0)
	state_changed.emit()


## A chest's piece as the host rolled it. The body puts it on and takes its
## welded modifiers here, in the order the host took them, and the pop is drawn
## from the chest the host named - a guest's rig and engine carry what the
## host's do.
func _apply_armor(event: Dictionary) -> void:
	var run = players.get(int(event.get("peer", 0)))
	if run == null or not is_instance_valid(run):
		return
	var raw: Variant = event.get("piece", {})
	if not (raw is Dictionary) or (raw as Dictionary).is_empty():
		return
	var piece: Dictionary = raw
	var kept: Dictionary = run.wear_armor(piece)
	if kept.is_empty():
		kept = piece
	var at := Vector3.ZERO
	if run.body != null and is_instance_valid(run.body) and run.body is Node3D:
		at = (run.body as Node3D).global_position
	var sent: Variant = event.get("at")
	if sent is Vector3:
		at = sent
	_pop_armor(kept, at, run)
	state_changed.emit()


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
		"fortune_strike":
			if _client and _current_field(event) and points.size() == 1 and points[0] is Vector3:
				FortuneStrikes.draw(stage, str(event.get("style", "")), at, points[0], int(event.get("beat", 0)))
		"arc":
			if points.is_empty():
				return
			var aim: Vector3 = (points[0] as Vector3) - at
			if aim.length_squared() < 0.001:
				return
			ProcFx.arc_blade(world, at + Vector3.UP * 1.2, points[0],
				_proc_colour(effect, ProcFx.SPARK))
			_spawn_visual_proc("dagger", at + Vector3.UP * 1.2, aim.normalized(),
				26.0, 0.3)
		"nova":
			ProcFx.nova_ring(world, at + Vector3.UP * 0.12,
				_proc_colour(effect, ProcFx.SPARK), 8)
			for index in 8:
				var angle := TAU * float(index) / 8.0
				_spawn_visual_proc("splinter", at + Vector3.UP * 1.1,
					Vector3(cos(angle), 0.0, sin(angle)), 20.0, 0.45)
		"chain":
			ProcFx.chain_web(world, at + Vector3.UP * 1.2, points,
				_proc_colour(effect, ProcFx.BLOOD))
		"bomb":
			ProcFx.bomb_charge(world, at, radius, seconds,
				_proc_colour(effect, ProcFx.BLOOD))
			_spawn_visual_proc("bomb", at, Vector3.ZERO, 0.0, radius)
		"wave":
			var wave_forward := Vector3.FORWARD
			if not points.is_empty():
				wave_forward = ((points[0] as Vector3) - at).normalized()
			ProcFx.shockwave_arc(world, at, wave_forward,
				_proc_colour(effect, ProcFx.SPARK))
			_spawn_visual_proc("wave", at + Vector3.UP * 0.9 + wave_forward * 1.2,
				wave_forward, 18.0)
		"blast":
			ProcFx.blast_front(world, at, radius, _proc_colour(effect,
				ProcFx.SPARK))
		"splash":
			ProcFx.splash_gout(world, at, radius, _proc_colour(effect,
				ProcFx.BLOOD))
		"spike":
			ProcFx.spike_ring(world, at, radius, _proc_colour(effect,
				ProcFx.SPARK))
		"whirlwind":
			ProcFx.whirl_vortex(world, at, radius, _proc_colour(effect,
				ProcFx.SPARK))
		"double":
			ProcFx.double_flash(world, at, _proc_colour(effect, ProcFx.SPARK))
		"crit":
			ProcFx.crit_star(world, at + Vector3.UP * 1.0,
				_proc_colour(effect, ProcFx.SPARK))
			ProcFx.blast_front(world, at, radius, _proc_colour(effect,
				ProcFx.SPARK))
		"zone":
			ProcFx.zone_field(world, at, radius, seconds,
				_proc_colour(effect, ProcFx.HEAL))
		"bleed":
			ProcFx.bleed_drip(world, at, seconds, _proc_colour(effect,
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
		speed: float, radius: float = 0.0) -> void:
	var node = ProcProjectile.new()
	node.visual_only = true
	node.kind = kind
	node.radius = radius
	node.life = 1.0
	if kind == "bomb":
		node.delay = 1.2
		node.life = 1.7
	world.add_child(node)
	node.launch(origin, direction, speed, 0.0)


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
## the level clears on the next tick exactly as a finished wave does. On the wood
## and the caves the field is the whole wave already: there is no queue to empty.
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
	for mob in _mobs.duplicate():
		if not is_instance_valid(mob) or mob.get("alive") == false:
			continue
		if not (mob as Object).has_method("take_damage"):
			continue
		mob.take_damage(1.0e7, -1)
		killed += 1
	var queued := _queue.size() + _brood_pending()
	queue_clear()
	var line := "ADMIN  ·  %d bodies down  ·  %d inbound emptied" % [killed, queued]
	_status(line, 3.0)
	_broadcast_state()
	return {"ok": true, "killed": killed, "queued": queued, "message": line}


## Hand one peer's run body a row, `count` stacks at a time, up to the row's own
## ceiling. A row the body's hands do not fit is written to the engine anyway:
## a debug switch is the one place a row that no chest would deal can be read,
## and the row's keys act wherever they act.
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
	var forced := false
	for _stack in maxi(1, count):
		if int(run.engine.stacks_of(mod_id)) >= cap:
			break
		var answer: Dictionary = run.take_mod(mod_id)
		if not bool(answer.get("ok", false)):
			if not run.engine.add_mod(mod_id):
				break
			run.apply_stats()
			forced = true
		granted += 1
	if granted <= 0:
		var spent := "%s is at its ceiling (%d)." % [Mods.name_of(mod_id), cap]
		_status("ADMIN  ·  " + spent, 2.5)
		return {"ok": false, "message": spent}
	var line := "%s  ·  %d/%d%s" % [Mods.name_of(mod_id),
		int(run.engine.stacks_of(mod_id)), cap, "  ·  forced" if forced else ""]
	_broadcast({"t": "mod", "peer": int(peer_id), "id": mod_id, "message": line})
	_status("ADMIN  ·  " + line, 3.0)
	state_changed.emit()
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
	var meta = get_node_or_null("/root/Roguelite")
	if meta != null and meta.has_method("grant_weapon"):
		meta.grant_weapon(weapon_id)
	warband.grant_gear(weapon_id)
	var slot := Weapons.slot_of(weapon_id)
	var display := Weapons.display_name(weapon_id)
	var run = players.get(int(peer_id))
	if run != null and is_instance_valid(run):
		var worn: Dictionary = _wear_hand(run, slot, weapon_id)
		var line := "%s  ·  %s hand" % [display, slot]
		if not bool(worn.get("ok", false)):
			line = "%s  ·  %s" % [display, str(worn.get("message", ""))]
		_status("ADMIN  ·  " + line, 3.0)
		_broadcast_state()
		return {"ok": true, "message": line}
	var merc := _merc_for_peer(int(peer_id))
	var line := "%s  ·  in the shared stash" % display
	if merc > 0:
		var worn_town: Dictionary = warband.equip_hand(merc, slot, weapon_id)
		if world != null and world.get("controller") != null:
			world.controller.refresh_gear(merc)
		if bool(worn_town.get("ok", false)):
			line = "%s  ·  %s hand" % [display, slot]
	_status("ADMIN  ·  " + line, 3.0)
	return {"ok": true, "message": line}


## Open a skill for this run and put it on the body's bar. A skill whose family
## the hands do not fit is still opened - the run holds it - and the equip's
## refusal is what the line reports. There is no run to open it in otherwise: a
## skill is never the player's beyond the island.
func admin_give_ability(peer_id: int, ability_id: String) -> Dictionary:
	if _client:
		return {"ok": false, "message": "The admin console is the host's."}
	var definition: Dictionary = AbilityRules.by_id(ability_id)
	if definition.is_empty():
		return {"ok": false, "message": "That is not a skill."}
	var display := str(definition.get("name", ability_id)).capitalize()
	if AbilityRules.is_automatic(ability_id):
		var always := "%s  ·  always on the bar" % display
		_status("ADMIN  ·  " + always, 2.5)
		return {"ok": true, "message": always}
	if not run_active:
		var idle := "%s  ·  no run to open it in" % display
		_status("ADMIN  · " + idle, 2.5)
		return {"ok": false, "message": idle}
	var warband = world.get("warband") if world != null else null
	var run = players.get(int(peer_id))
	var merc := int(run.merc_id) if run != null and is_instance_valid(run) \
		else _merc_for_peer(int(peer_id))
	if warband == null or merc <= 0:
		var stranded := "%s  ·  no body to open it on" % display
		_status("ADMIN  ·  " + stranded, 2.5)
		return {"ok": false, "message": stranded}
	# The run holds it before the bar can: the dress below reads the opened set.
	warband.note_run_skill(merc, ability_id)
	var equipped: bool = warband.assigned_keys(merc).has(ability_id)
	var answer: Dictionary = warband.toggle_ability(merc, ability_id)
	# The bar is drawn at dress time: the body is re-dressed so the key the console
	# just filled is on the next frame's plate, not the next level's.
	if run != null and is_instance_valid(run):
		_apply_hands(run, run.active_set)
	elif world.get("controller") != null:
		world.controller.refresh_gear(merc)
	var line := "%s  ·  %s" % [display, "off the bar" if equipped else "on the bar"]
	if not bool(answer.get("ok", false)):
		line = "%s  ·  open; %s" % [display, str(answer.get("message", ""))]
	_status("ADMIN  ·  " + line, 3.0)
	return {"ok": true, "equipped": not equipped, "message": line}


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
	_spawn_gates(level + 1)
	var line := "%s  ·  %d gates" % ["ADMIN ROLL" if roll else "ADMIN", GATES.size()]
	_status(line, 3.0)
	_broadcast_state()
	return {"ok": true, "gates": GATES.size(), "rolled": roll, "message": line}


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
	if not (level_cleared or shop_level):
		return {"ok": false, "message": "Only a cleared level stands a chest."}
	if stage == null or not is_instance_valid(stage):
		return {"ok": false, "message": "There is no island left to stand a box on."}
	_clear_props_of("portal")
	_clear_props_of("chest")
	_clear_chest_books()
	var spec := _active_chest_spec()
	var surface := str(spec.get("surface", ""))
	var tier := str(spec.get("tier", ""))
	var copies := maxi(1, int(spec.get("mult", 1)))
	var payout := Mods.surface_payout(surface)
	var style := "chest"
	if boss_level:
		# A boss keeps its hoard: there is no surface to promise and no card to
		# re-roll, so the console stands the same elite box again.
		surface = ""
		tier = ""
		copies = 1
		payout = Mods.PAYOUT_HOARD
		style = "elite"
	elif roll:
		var promise := Mods.roll_promise(_rng, stage_index + 1, _party_luck(),
			_party_hands(), false, [], _ability_promise_available())
		surface = str(promise.get("surface", ""))
		tier = str(promise.get("tier", ""))
		payout = Mods.surface_payout(surface)
		active_contract["chest"] = {"surface": surface, "tier": tier, "mult": copies}
	var boxes: Array[Dictionary] = []
	for _copy in copies:
		boxes.append({"main": true, "payout": payout, "style": style})
	_stand_chests(boxes, surface, tier)
	var title := _chest_title(surface, tier, copies)
	var line := "%s  ·  %s" % ["ADMIN ROLL" if roll else "ADMIN",
		title if not title.is_empty() else "THE HOARD"]
	_status(line, 3.0)
	_broadcast_state()
	return {"ok": true, "boxes": boxes.size(), "rolled": roll,
		"surface": surface, "tier": tier, "message": line}


## Stand the party on any floor of the run. The island is rebuilt when the floor
## crosses a depth block, and the level's contract is the one a gate would have
## rolled for it, so a jumped-to level is a level the loop can hold.
func admin_goto_level(target: int) -> Dictionary:
	if _client:
		return {"ok": false, "message": "The admin console is the host's."}
	if not run_active:
		return {"ok": false, "message": "No run is live. Open one at the portal first."}
	if world == null or world.get("controller") == null:
		return {"ok": false, "message": "There is no world to stand a party in."}
	_cancel_door()
	var next := clampi(int(target), 1, 9999)
	var next_island := int((next - 1) / LEVELS_PER_ISLAND)
	wave = int((next - 1) % LEVELS_PER_ISLAND) + 1
	var moved := next_island != stage_index
	stage_index = next_island
	# The contract for the floor landed on: the biome the run is already in, an
	# open trial, and the surface and tier the route rolls for that depth.
	_route_rng.seed = (int(run_seed) ^ (next * 4177) ^ (_gate_salt * 104729)) \
		& 0x7fffffff
	var skill_available := _ability_promise_available()
	var promise := Mods.roll_promise(_route_rng, next_island + 1, _party_luck(),
		_party_hands(), false, [], skill_available)
	if _opens_island(next) and skill_available:
		# The first chest on a new island is an ABILITY chest, a jump included:
		# the console reaches the loop's states, it does not invent others.
		promise = _skill_promise(promise)
	var chest := {"surface": str(promise.get("surface", "")),
		"tier": str(promise.get("tier", "")), "mult": 1}
	active_contract = {
		"kind": _kind_for_level(next), "biome": biome_id,
		"faction": str(StageScript.biome(biome_id).faction),
		"trial": TRIAL_OPEN, "trial_params": {},
		"chest": chest, "label": _contract_label(chest, TRIAL_OPEN),
		"next_level": next,
	}
	if moved:
		_begin_island(biome_id)
	_begin_level()
	_broadcast_state()
	var line := "ADMIN  ·  LEVEL %d  ·  %s" % [level, str(StageScript.biome(biome_id).name)]
	_status(line, 4.0)
	return {"ok": true, "level": level, "island": stage_index + 1, "message": line}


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
		recruit_board.erase(serial)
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


# --- reporting -------------------------------------------------------------

func _brood_pending() -> int:
	return _brood.pending() if _brood != null else 0


func state() -> Dictionary:
	return {
		"active": run_active,
		"biome": biome_id,
		"biome_name": str(StageScript.biome(biome_id).name),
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
		"kind": _kind_for_level(level),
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
