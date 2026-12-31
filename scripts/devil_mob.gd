extends CharacterBody3D

## Authoritative frontier AI for the five imported devil mobs.
##
## The same shared state machine drives all profiles; behaviour, cadence and
## reach come from PROFILES. Presentation is entirely in DevilMobVisual, which
## samples the authored GLB clips. Damage and death stay here so the existing
## frontier combat, parry/block, damage numbers and loot paths are unchanged.

signal defeated(enemy: Node3D, reward: int)
signal attacked(attacker: CharacterBody3D, amount: float, victim: CharacterBody3D)
signal fire_stage(event: Dictionary)

const Visual = preload("res://scripts/devil_mob_visual.gd")
const RankBody = preload("res://scripts/roguelite/elites/rank_body.gd")
const MobArchetypes = preload("res://scripts/roguelite/elites/mob_archetypes.gd")
const Hitbox = preload("res://scripts/hitbox.gd")
const DamageNumbers = preload("res://scripts/damage_numbers.gd")
const BloodFx = preload("res://scripts/blood_fx.gd")
const HitFeedback = preload("res://scripts/vfx/hit_feedback.gd")
const CorpseHold = preload("res://scripts/corpse_hold.gd")
const NetReplication = preload("res://scripts/net_replication.gd")
const CorpsePhysics = preload("res://scripts/corpse_physics.gd")
const SeveredHead = preload("res://scripts/severed_head.gd")
const SeveredBody = preload("res://scripts/severed_body.gd")
const MobSenses = preload("res://scripts/mob_senses.gd")
const MobSteering = preload("res://scripts/mob_steering.gd")
const MobWander = preload("res://scripts/mob_wander.gd")
const DuelBrainScript = preload("res://scripts/warband/duel_brain.gd")
const CombatScript = preload("res://scripts/combat.gd")
const DemonFireScript = preload("res://scripts/warband/demon_fire.gd")
const MobLod = preload("res://scripts/mob_lod.gd")
const Elements = preload("res://scripts/elements.gd")
const SfxScript = preload("res://scripts/audio/sfx.gd")
const CombatReceipts = preload("res://scripts/warband/combat_receipts.gd")
const VoiceScript = preload("res://scripts/audio/voice.gd")
const VoiceEmitterScript = preload("res://scripts/audio/voice_emitter.gd")
const Perf = preload("res://scripts/perf_probe.gd")

## Per-mob gameplay profiles. Health, damage, reach, speed and cadence are
## deliberately close to the existing Cinder devil pack so the new mobs remain
## additions, not a difficulty spike. `kind` keeps the deterministic frontier
## loot rotation distinct from kinds 0..2.
const PROFILES := {
	"hell_goat": {
		"display": "Hellish goat man", "kind": 3,
		"health": 72.0, "damage": 13.0, "reach": 2.05,
		"walk_speed": 1.50, "run_speed": 4.00, "orbit": 5.5,
		"sight": 30.0, "gold": 10,
		"radius": 0.45, "height": 2.00, "aim": 1.65,
		"windup": 0.45, "strike": 0.18, "recover": 0.55,
		"cooldown": 1.35, "lunge": 6.2, "turn": 9.0,
		"behaviour": "charger", "strafe": 0.9, "blood": 1.05,
		"packed": true, "roam": 6.0,
	},
	"succubus": {
		"display": "Succubus", "kind": 4,
		"health": 46.0, "damage": 9.0, "reach": 1.85,
		"walk_speed": 1.40, "run_speed": 4.20, "orbit": 6.5,
		"sight": 28.0, "gold": 9,
		"radius": 0.32, "height": 2.05, "aim": 1.50,
		"windup": 0.36, "strike": 0.15, "recover": 0.45,
		"cooldown": 1.15, "lunge": 7.0, "turn": 10.0,
		"behaviour": "flyer", "strafe": 1.10, "blood": 0.95,
		"packed": true, "roam": 7.0,
	},
	"spawn": {
		"display": "Devil spawn", "kind": 5,
		"health": 22.0, "damage": 6.0, "reach": 1.45,
		"walk_speed": 1.30, "run_speed": 4.60, "orbit": 4.0,
		"sight": 26.0, "gold": 5,
		"radius": 0.30, "height": 1.05, "aim": 0.75,
		"windup": 0.30, "strike": 0.14, "recover": 0.40,
		"cooldown": 0.90, "lunge": 8.0, "turn": 12.0,
		"behaviour": "crawler", "strafe": 1.50, "blood": 0.55,
		"packed": true, "roam": 5.0,
	},
	"beast": {
		"display": "Hell beast", "kind": 6,
		"health": 130.0, "damage": 20.0, "reach": 2.50,
		"walk_speed": 1.40, "run_speed": 3.80, "orbit": 4.0,
		"sight": 26.0, "gold": 16,
		"radius": 0.55, "height": 1.65, "aim": 1.15,
		"windup": 0.65, "strike": 0.22, "recover": 0.70,
		"cooldown": 2.00, "lunge": 5.5, "turn": 5.5,
		"behaviour": "brute", "strafe": 0.2, "blood": 1.35,
		"packed": true, "roam": 8.0,
	},
	"gargoyle": {
		"display": "Gargoyle", "kind": 7,
		"health": 110.0, "damage": 17.0, "reach": 3.30,
		"walk_speed": 1.00, "run_speed": 2.80, "orbit": 4.8,
		"sight": 18.0, "gold": 14,
		"radius": 0.70, "height": 3.05, "aim": 2.35,
		"windup": 0.75, "strike": 0.24, "recover": 0.85,
		"cooldown": 2.20, "lunge": 3.2, "turn": 4.5,
		"behaviour": "sentinel", "strafe": 0.0, "blood": 1.20,
		"packed": false, "roam": 4.0,
	},
}

var mob_id := "hell_goat"
var profile: Dictionary = {}
var _rank_size := 1.0
var _rank_pace := 1.0
var _rank_power := 1.0
var _rite_held := false
var kind := 3
var player: CharacterBody3D
var targets: Array[CharacterBody3D] = []
## A director-issued order tracks a party member, not a sighting. Sight
## still decides whether a weapon or spell can be used at this position.
var wave_pursuit := false
var replica := false
## Buffered server states for the replica's delayed render.
var _timeline = NetReplication.mob_timeline()
var _applied_payload_tick := -1
var _timeline_discontinuity := false
var _silent_death := false
var _received_pose := false
var safe_center := Vector3.ZERO
var home := Vector3.ZERO
var health := 50.0
var max_health := 50.0
var _hit_serial := 0
var _hit_feedback: Node
## Slot of the ranger whose damage landed last.
var last_hitter := -1
var alive := true
var _impact_force := Vector3.ZERO
## The flight of a killing headshot, named by the arrow that landed it
## (`note_arrow_headshot`) or by the death snapshot a replica was handed. It is
## spent by the next blow, so a headshot that leaves the body standing cannot
## take a later kill's head.
var _head_shot := Vector3.ZERO
## The shove of a two-handed overhead that named this body before its blow: a
## killing chop splits it where the blade lands (`SeveredBody`).
var _cleave := Vector3.ZERO
var _cleave_kind := "horizontal"
## The class of the piece behind the blow in flight, named by the striker before
## its contact (`note_strike`) and spent by the blow that lands. A devil has no
## `Combat` and no stagger roll of its own: a blunt blow is the one that breaks
## its line (`Combat.blunt_stagger`), and the stagger state is its own.
var _strike_class := ""
var _sever := Vector3.ZERO
var _split := Vector3.ZERO
var state := "IDLE"

var _state_time := 0.0
var _stagger_duration := 0.0
var _attack_cooldown := 0.0
var _struck := false
var _strike_direction := Vector3.FORWARD
## Wire indices: zero is the original creature's single clip. Keep this list
## stable; the guest reads a choice, never rolls its own exchange.
const ATTACK_KEYS := ["", "overhead", "slash", "stab", "diagonal_left", "diagonal_right", "bow"]
const CLAW_EXCHANGE := ["diagonal_right", "diagonal_left", "overhead"]
var _stroke_reach := INF
var _committed_attack := ""
var _exchange_step := 0
var _achieved_motion := Vector3.ZERO
var _motion_rate := 1.0
var _replica_poise := 0
var _surface_target: CharacterBody3D
var _target_capsule: CapsuleShape3D
var _remote_floor := Vector3.UP
var _last_wire_time := 0.0
var _face_intent := Vector3.ZERO # An unalerted, stationary body has no reason to turn north.
var _move_intent := Vector3.ZERO
var _move_speed := 0.0
var _strafe_dir := 1.0
var _visual
var _body: Node3D
## The body's one physics capsule: what every arrow, thrown blade and swing stops
## on. Built from the profile in `_ready`; the shape is this body's own resource,
## so a subclass that draws its body at another size resizes it here.
var _collision: CollisionShape3D
## The noise this body makes: a cry going into the swing, one going down.
var _voice: VoiceEmitter
var _rng := RandomNumberGenerator.new()
var _target: CharacterBody3D
var _senses := MobSenses.new()
var _steering := MobSteering.new()
## The patch this body keeps to when it is calm: its own, or the pack's.
var _wander := MobWander.new()
## Tick budget: the further from the nearest ranger, the rarer the tick.
var _lod := MobLod.new()
## Presentation band last applied (0 shadowed, 1 animate-only, 2 resting).
var _present_band := -1
## Physics frames between two brain ticks, and the offset this body takes into
## them so a den never lands its brains on the same frame. A brain is a decision
## rate: where to stand, who to chase, whether to swing. None of that needs the
## drawn frame's rate, and a hall of a hundred of them doing it was a fifth of
## the cave's frame. The blow itself is not a decision and does not run on this
## clock (`_advance_strike`).
##
## **Physics frames, never drawn ones**: the gate below used to count rendered
## frames, which made the brain run `fps / THINK_FRAMES` times a second - 12 at
## 60 fps, 29 at 144, 4 at 21 - so a mob's reaction time was a property of the
## host's GPU, and in co-op of the whole party's fight. One figure now: 12 Hz on
## every machine, with the LOD budget still deciding how many of those a distant
## body gets.
const THINK_FRAMES := 5
var _phase := 0
## The physics frame perception last ran in, and the tick time banked for it.
var _sense_frame := -1
var _sense_bank := 0.0
## Parked by `MobCuller`: no tick, no draw, no state change while it is true.
var dormant := false
## Rested by its owner (`rest`): no brain at all, nothing hidden.
var resting := false
## Culled by its owner's eye: the body is past the fog wall and behind rock, so
## it is hidden and its rig is parked - but it is not dormant, so an owner that
## only asked for less drawing never silenced a fight.
var culled := false
## A replica's own last word on its feet: the physics body never moves here, so
## `is_on_floor()` is whatever the spawn left behind and the rig must read the
## snapshot's answer instead.
var _replica_grounded := true
## The clock of the last state a replica was handed. A copy the host has stopped
## naming - it died outside a peer's batch, or walked past the 70 m band - holds
## its last pose forever otherwise, a mob standing where the host has none.
var _state_at := -1.0
var stale := false
## How long a replica may go without a state before it leaves the screen. The
## host repeats an unchanged body once a second (`MOB_REFRESH_TICKS`) and names
## the ones it stops streaming at once (`receive_mob_leaves`), so this is only
## the last resort - a knot of missed datagrams. Shorter than one refresh, it hid
## a living mob for a quarter of a second, every second.
const STALE_SECONDS := 2.0
## The stream tick at which the host stopped naming this copy to this peer. A
## state from before that is a datagram still in flight, not news.
var _stream_left := -1
## Distance to the eye this machine draws through (`MobCuller.view_distance`), or
## -1 while nothing has measured it: what a body is drawn at is that camera's
## business, but the simulation follows every player.
var _view_distance := -1.0
## The drawn frame this body's brain last ran in, and the tick time it has banked
## from further ticks inside the same frame (`_physics_process`).
var _brain_frame := -1
var _brain_bank := 0.0
var _attacker: Node3D
## Time remaining in this hostile's guard between swings.
var _guard_left := 0.0
## A guarding body refuses to trade and takes a quarter off every blow it eats
## while the guard is up. The mob raises it itself between its own swings, so a
## fight is a conversation of openings rather than two blades passing through each
## other.
const GUARD_REDUCTION := 0.35
const GUARD_HOLD := 0.35
## Opt-in, and only a body that raises its own guard opts in - the warband's
## cultists, and the Hollow's duelists (`duelist`). The frontier's mobs keep the
## fight they were tuned for.
var guard_between_swings := false
## Seconds left on a rolled guard window (`brace`). A braced body refuses to
## trade: it holds its guard instead of swinging, and drops out of it into the
## swing when the window closes. The cultists brace on their own clock; the
## camp's watchers roll for it once an exchange.
var _braced := 0.0
## A duelist fights rather than grinds: it runs the ladder in `duel_brain.gd`
## instead of the walk-into-reach loop, guards on its temper's share and commits
## to a blow only into an opening. Set by whatever spawns the body before it
## enters the tree, or carried in the profile row as `"duelist": true`. Every
## other demon and every watcher keeps the grind.
var duelist := false
## What a duelist's temper is: how often it holds its guard, the beat before a
## blow, the seconds it circles, how far it leads a moving body, and that it
## waits for an opening. Its reach is the profile's, and how often it may swing
## stays the profile's own cooldown and clip timing.
const DUEL_TEMPER := {"guard": 0.55, "beat": 0.2, "step": 0.6, "lead": 0.3, "window": true}
## How far past its own reach a duelist stops closing: the band its swing already
## covers, so it starts the windup outside contact and carries itself in on the
## blow (the same gate the mob's own circle uses).
const DUEL_CLOSE_PAD := 1.15
## The guard a duelist writes on every brain tick while the ladder holds it up.
## Longer than one tick at 12 Hz, so a guard never blinks between two.
const DUEL_GUARD_HOLD := 0.2
## The ladder itself, built for a duelist and null for every other body.
var _duel = null
var _duel_temper: Dictionary = {}
## The fire kit (`demon_fire.gd`): the spells this body was born with, in the
## order it tries them, and the seconds left on each one's own clock. It is empty
## on every body whose owner names no spells, which is the whole frontier
## unchanged - a demon with a kit gets a third action beside its swing and guard.
var _fire_spells: Array[String] = []
var _fire_cooldowns: Dictionary = {}
## The spell winding up now ("" when none) and the seconds left on its tell. The
## windup is the tell the player answers; a stagger cancels it before it resolves.
var _cast_spell := ""
var _cast_left := -1.0
var _fire_serial := 0
## The point and the line the windup was aimed down. A cast lands where the
## target stood when it was loosed, and never follows it: that is the dodge.
var _cast_aim := Vector3.ZERO
var _cast_facing := Vector3.FORWARD
## What the cast leaves in the world: the coal a windup gathers, the fireball in
## the air and the burning ground this body has. The body frees all three.
var _cast_tell: Node3D
var _cast_missile: Node3D
var _cast_ray: Node3D
var _hazard: Node3D
## The beat before a body's second and third spell are ready, so a meeting is
## answered with fire and not with the whole kit on one tick.
const CAST_STAGGER := 1.5
## Two bodies of one family closer than this push apart (`_separate`).
const SEPARATION_RADIUS := 1.35
## The family's bodies by `SEPARATION_RADIUS` cell, gathered once per physics
## frame (`_crowd`): group name -> {cell: [body]}, and the frame it was taken.
## A delve fields 210 watchers in one family, so walking the whole group for
## every body that moved was 210 lookups per mover per tick.
static var _crowd_cells := {}
static var _crowd_frames := {}


func _ready() -> void:
	# With which of the `THINK_FRAMES` this body thinks, so a den of thirty never
	# lands its brains on the same frame.
	_phase = absi(get_instance_id()) % THINK_FRAMES
	var table := _profiles()
	if not table.has(mob_id):
		push_error("Unknown mob id: " + mob_id)
		return
	profile = (table[mob_id] as Dictionary).duplicate(true)
	# A body whose profile names it a duelist fights the ladder below; the scene
	# that spawns it may also say so on the body itself, before it enters the tree.
	duelist = duelist or bool(profile.get("duelist", false))
	name = _node_prefix() + mob_id
	kind = int(profile.kind)
	max_health = float(profile.health)
	health = max_health
	home = global_position
	if MobSenses.can_target(player):
		var facing := player.global_position - global_position
		facing.y = 0.0
		if facing.length_squared() > 0.0001:
			rotation.y = atan2(-facing.x, -facing.z)
	collision_layer = 2
	# World and ranger bodies only. Mob-against-mob collision made every swept
	# move test seventy-four other capsules; the soft separation pass already
	# keeps a pack apart, so the physics query stays about the terrain.
	collision_mask = 1 | 4
	# One slide per move. A body on uneven ground reports three contacts and the
	# solver used to resolve each of them (~118 us a move instead of ~49 us);
	# the steering below already picks a lane around obstacles, so one resolve
	# is enough and the next tick continues along it.
	max_slides = 2
	# A body on a slope must keep its horizontal motion: the default stop
	# cancels it the moment the ground tilts, which read as crawling.
	floor_stop_on_slope = false
	floor_snap_length = 0.6
	floor_max_angle = deg_to_rad(46.0)
	var shape := CapsuleShape3D.new()
	shape.radius = float(profile.radius)
	shape.height = maxf(float(profile.height), shape.radius * 2.0 + 0.02)
	_collision = CollisionShape3D.new()
	_collision.shape = shape
	_collision.position.y = shape.height * 0.5
	add_child(_collision)
	_body = Node3D.new()
	add_child(_body)
	_visual = _visual_script().new()
	_visual.mob_id = mob_id
	_visual.profile = profile
	_body.add_child(_visual)
	add_to_group(_group_name())
	# One shared group for every wilderness mob: a struck mob's cry reaches
	# whatever is close enough to hear it.
	add_to_group(MobSenses.GROUP)
	_rng.seed = 7919 + int(absf(global_position.x) * 13.0) + int(absf(global_position.z) * 7.0)
	_strafe_dir = 1.0 if (_rng.randi() & 1) == 0 else -1.0
	_exchange_step = posmod(_rng.seed, CLAW_EXCHANGE.size())
	# A pack that meets the same barrier splits around both of its sides.
	_steering.bias = _strafe_dir
	# A duelist fights the shared ladder: its own clock in the fight, its temper
	# built from the profile's reach, and a guard raised on its own window rather
	# than on the cultists' cooldown clock.
	if duelist:
		guard_between_swings = true
		_duel_temper = DUEL_TEMPER.duplicate()
		_duel_temper["range"] = float(profile.reach)
		_duel_temper["pad"] = 0.0 if Visual.SPECIES.has(mob_id) else DUEL_CLOSE_PAD
		_duel = DuelBrainScript.new(_strafe_dir)
	# What this body throws, and when each spell is first ready. A body with no
	# kit is the frontier's own demon: nothing below is ever reached for it.
	_fire_spells.assign(_fire_kit())
	for index in _fire_spells.size():
		_fire_cooldowns[_fire_spells[index]] = float(index) * CAST_STAGGER
	_lod = MobLod.new(int(absf(global_position.x) * 7.0 + absf(global_position.z) * 13.0))
	_attack_cooldown = _rng.randf_range(0.25, 0.85)
	state = "IDLE"
	_state_time = 0.0
	# The voice is named by the profile, so a hollow warden and a gallowsroot look
	# their takes up in their own folders without this file knowing either one.
	_voice = VoiceEmitterScript.create(voice_id(), self, false, 2711 + int(absf(global_position.x)))
	# `node_added` marks a replica before this body has a capsule to hide; the
	# first state is a packet away, so the hidden copy must be settled here.
	_apply_shown()


## Applied after the species, silhouette, arm and floor dials on both peers.
## Resize from the finished capsule: a runt isn't a scaled full-size warden.
func apply_rank(boss: bool) -> void:
	if not is_node_ready():
		await ready
	var size := RankBody.size(boss)
	if is_equal_approx(size, _rank_size):
		return
	var ratio := size / _rank_size
	var pace_ratio := RankBody.pace(boss) / _rank_pace
	_rank_size = size
	_rank_pace = RankBody.pace(boss)
	_rank_power = RankBody.power(boss)
	RankBody.resize_capsule(_collision, ratio)
	for key in ["height", "radius", "reach", "aim"]:
		profile[key] = float(profile[key]) * ratio
	for key in ["walk_speed", "run_speed", "lunge"]:
		profile[key] = float(profile[key]) * pace_ratio
	if _duel != null:
		_duel_temper.range = profile.reach
	_set_rank_visual(size)


## Host only, once after difficulty and rank. Walk/run also drive the ranged
## stances and flight; leave attack clocks and committed strike travel alone.
func apply_trial(speed: float, damage: float) -> void:
	profile.walk_speed *= speed
	profile.run_speed *= speed
	# The common hit factor covers watcher arrows, fire, flight and ocular
	# attacks. Scaling profile.damage too would count some projectiles twice.
	_rank_power *= damage
	if damage != 1.0:
		set_meta(&"trial_damage", damage) # Elite rites have their own rank power.


func _set_rank_visual(size: float) -> void:
	_visual.set_rank_size(size)


func rank_tag_height() -> float:
	return RankBody.tag_height(self, _collision, head_hitbox_center(), head_hit_profile().y)


## The conductor has already committed this line. It supplies only the gesture's
## target and cue time; it remains the sole owner of the field and its damage.
func aim_elite_rite(at: Vector3, windup: float) -> void:
	if replica or not alive:
		return
	profile["cast_windup"] = maxf(0.05, windup)
	profile["cast_style"] = 2
	var direction := at - global_position
	var flat := Vector3(direction.x, 0.0, direction.z)
	if not flat.is_zero_approx():
		_cast_facing = flat.normalized()
		_face_intent = _cast_facing
	profile["pose_pitch"] = clampf(atan2(at.y + 0.9 - _throw_point().y, maxf(flat.length(), 0.1)), -0.8, 0.8)


## External spell owns the feet and normal attack selection, not the body.
## The ordinary CAST state already fits the snapshot and can't deal a blow.
func hold_elite_rite(active: bool) -> void:
	if replica or not alive or active == _rite_held:
		return
	if not active:
		_rite_held = false
		if state == "CAST": _enter("CIRCLE")
		return
	if state not in ["IDLE", "CIRCLE", "RETURN"]: return
	_rite_held = true
	_enter("CAST")
	_move_intent = Vector3.ZERO
	_move_speed = 0.0
	velocity.x = 0.0
	velocity.z = 0.0


## The voice this body speaks with: the profile id, which is also the folder of
## its takes. A mobset with no recordings answers an empty voice - silence, not
## an error.
func voice_id() -> String:
	return mob_id


## The profile table and the identity hooks are virtual so a second mobset can
## reuse this state machine instead of forking it. The five devils keep the
## defaults; scripts/forest_mob.gd overrides them.
func _profiles() -> Dictionary:
	return PROFILES


func _group_name() -> String:
	return "devil_mobs"


func _node_prefix() -> String:
	return "Devil_"


func _visual_script():
	return Visual


static func warm_creatures(ids: Array) -> void:
	for id in ids:
		if Visual.SPECIES.has(id):
			Visual.warm_fitted(Visual.SPECIES[id])
		elif Visual.SCENES.has(id):
			Visual.warm_native(str(Visual.SCENES[id]))


## Collect the creatures the worker has finished parsing: one call a frame while
## any are in flight, nothing at all after (`devil_mob_visual.gd`).
static func poll_creatures() -> void:
	Visual.poll()


## How long a body that has just been pointed at a party comes at it at a run.
## Long enough to cross an island, short enough that a body which has arrived
## drops the charge and fights on its own state machine.
const CHARGE_SECONDS := 12.0
## Seconds of the opening charge left. Counted down by the brain, set by `hunt`.
var _charge_time := 0.0


## Where the opening charge ends: the distance at which this body would rather
## fight than close. The state machine takes over inside it, so a charge is an
## arrival and never a new stance. An archer overrides this with its own ring.
func _charge_reach() -> float:
	# The run calls hunt() on every new caster. Charging to club reach before
	# consulting its kit made even a ready fireball open as a melee attack.
	if _senses.seen:
		for id in _fire_spells:
			if fire_cooldown(id) <= 0.0:
				return float(DemonFireScript.SPELLS[id].range)
	return maxf(1.0, float(profile.get("reach", 2.2)) * 0.85)


## Commit to a player and charge. Forest watchers override this wake rule.
func hunt(target: Node3D) -> void:
	if replica or not alive or not MobSenses.can_target(target) or target.get("alive") == false or target.get("downed") == true:
		return
	var body := target as CharacterBody3D
	if body == null:
		return
	if wave_pursuit and not _is_hostile(body):
		return
	mob_wake()
	player = body
	if state not in ["WINDUP", "STRIKE"]:
		_target = body
	_charge_time = CHARGE_SECONDS
	# A blow is not needed to start the pursuit: being pointed at a quarry is the
	# sighting, and it is what turns the body onto it (`_face_intent`).
	_senses.notice(body, body.global_position)


## True while this body has a pursuit of its own.
func hunting() -> bool:
	if wave_pursuit:
		return alive and MobSenses.can_target(player) and _is_hostile(player)
	return alive and _senses.aggressive() and MobSenses.can_target(_senses.target)


func _physics_process(delta: float) -> void:
	if resting or is_queued_for_deletion():
		return
	# Three clocks, and only the last one is a decision:
	#   * every physics tick - a blow already in the air, a corpse settling and
	#     what the eye reads (`_advance_presentation`);
	#   * once a drawn frame - everything the body can see, which is the rate a
	#     brain used to keep, so nothing that could be seen before is missed;
	#   * every `THINK_FRAMES` frames - where it stands, who it hunts, whether it
	#     swings. That is the quarter that cost a fifth of the cave's frame, and
	#     none of it needs the drawn frame's rate.
	# The clock that comes round is handed the whole elapsed time, so the
	# simulated time is unchanged - only work no eye could see is skipped.
	if not alive:
		# A ragdoll that falls five frames at a time drops a body through the
		# floor, so settling is not on the decision clock either.
		CorpsePhysics.settle_root(self, delta)
		return
	# A replica is the host's mob drawn here: `apply_snapshot` is the only writer
	# of its pose, health and state. Its brain never runs, and its body must not
	# integrate either - stepping it along the snapshot's velocity between packets
	# walks the copy ahead of the authority and then snaps it back, which reads as
	# stutter and, once the packets stop, as a mob that runs off on its own. What
	# is left is presentation: the rig still poses and advances its clips.
	if replica:
		# Between packet corrections, sample this phase, never predict the next
		# attack (or its damage). No animation restarts on a duplicate packet.
		_motion_rate = Elements.visual_motion(self)
		if _motion_rate > 0.0 and state in ["WINDUP", "STRIKE", "RECOVER", "CAST", "ERUPT"]:
			_state_time += delta * _motion_rate
		_advance_presentation()
		return
	# Draws, gaze and flight track between brain ticks. Lose the lock before
	# any of them can aim again, without redirecting a committed blow.
	if _target != null and not MobSenses.can_target(_target):
		if _senses.target == _target:
			_senses.clear()
		if wave_pursuit and player == _target:
			player = null # The wave roster still owns the body for area hits and reveal.
		_target = null
		_move_intent = Vector3.ZERO
		_face_intent = Vector3.ZERO
	# Gate the shared watcher, wildkin, ocular and flight clocks before
	# contact or LOD banking. Keep the simulated velocity (including a leap)
	# for thaw, but publish no travel while the capsule is held.
	_motion_rate = Elements.motion(self)
	if _motion_rate == 0.0:
		_achieved_motion = Vector3.ZERO
		_advance_presentation()
		return
	if _rite_held:
		_state_time += delta
		_advance_motion(delta)
		_advance_presentation()
		return
	_advance_strike(delta)
	_advance_cast(delta)
	_advance_motion(delta)
	_advance_presentation()
	if state == "STRIKE" and not _struck and _state_time >= float(profile.strike) * 0.34:
		# Movement and presentation have both reached contact; this is the
		# sole booking. A dodge, downed quarry or lost shot lane spends it too.
		_struck = true
		if is_instance_valid(_target) and _target.get("downed") != true and _is_hostile(_target):
			if _present_band < 2 and _committed_attack != "bow":
				_visual.refresh_strike_pose()
			_resolve_strike()
	# The physics frame, never the drawn one: `get_process_frames()` counts
	# rendered frames, so a brain gated on it thinks `fps / THINK_FRAMES` times a
	# second - 12 at 60 fps, 29 at 144, 4 at 21. Mobs reacted four times faster on
	# a better GPU, and in co-op the host's frame rate set every mob's reaction
	# time for the whole party. The tick budget decides *how often* a body thinks;
	# this gate only spreads those decisions over the frames inside one tick.
	var frame := Engine.get_physics_frames()
	# Sight every physics frame (the rate a 60 Hz brain used to keep, so nothing
	# that could be seen before is missed now), and a decision every
	# `THINK_FRAMES` of them - one figure on every machine, whatever the frame
	# rate is.
	if frame == _sense_frame:
		_sense_bank += delta
	else:
		_sense_frame = frame
		_advance_senses(delta + _sense_bank)
		_sense_bank = 0.0
	if frame == _brain_frame:
		_brain_bank += delta
		return
	if (frame + _phase) % THINK_FRAMES != 0:
		_brain_bank += delta
		return
	_brain_frame = frame
	var step := delta + _brain_bank
	_brain_bank = 0.0
	Perf.begin("mob.ai")
	_think(step)
	Perf.end()


func _think(delta: float) -> void:
	if dormant or replica:
		return
	if not alive:
		CorpsePhysics.settle_root(self, delta)
		return
	var nearest := _nearest_ranger()
	_cull_presentation(_present_distance(nearest))
	# Preserve the deep decision budget without letting wilderness dormancy
	# turn a distant wave into a statue.
	var ordered := wave_pursuit and hunting()
	var budget := _lod.slice(minf(nearest, MobLod.DORMANT_DISTANCE - 1.0) if ordered else nearest,
		delta, not ordered and not _senses.aggressive())
	if budget <= 0.0:
		return
	delta = budget
	# Sight, not proximity, decides whether this mob is in a fight - and sight is
	# already spent every tick by `_advance_senses`, so a brain this coarsely
	# budgeted never misses a sighting a per-frame brain would have made.
	var pursuit := ordered if wave_pursuit else _senses.aggressive()
	if _senses.woke:
		# The first sighting of a pack's member is the pack's sighting.
		MobSenses.alert_packmates(self, _senses.target, _senses.last_seen, _wander.group)
	# Keep the quarry as well as the line of an announced blow: perception can
	# acquire a different body behind it, but not hand it this swing.
	if state != "WINDUP" and state != "STRIKE":
		if wave_pursuit:
			_target = player if ordered else null
		else:
			_target = _senses.target if is_instance_valid(_senses.target) else _resolve_target()
	if not is_instance_valid(_target) and not pursuit and (not wave_pursuit or state in ["IDLE", "RETURN", "CIRCLE"]):
		_calm_tick(delta)
		return
	if state not in ["WINDUP", "STRIKE", "RECOVER", "CAST"]:
		_state_time += delta
	_attack_cooldown = maxf(0.0, _attack_cooldown - delta)
	_guard_left = maxf(0.0, _guard_left - delta)
	_braced = maxf(0.0, _braced - delta)
	_advance_cast_clock(delta)
	# Between its own swings a cultist is not wide open: it keeps its guard up
	# while it re-arms. That is what makes a swing an opening instead of a rhythm.
	# It is braced for most of its cycle and opens for the half second before it
	# can swing again: a cultist is something you catch off its guard, not something
	# you out-trade, and that is what makes the fight last. A duelist's guard is
	# its ladder's own window (`_duel_step`) and is left to it.
	if guard_between_swings and not duelist and _attack_cooldown > 0.30:
		_guard_left = maxf(_guard_left, GUARD_HOLD)
	var focus := _senses.focus() if pursuit or not is_instance_valid(_target) else _target.global_position
	if wave_pursuit:
		focus = player.global_position if ordered else global_position
	var to_target := focus - global_position
	to_target.y = 0.0
	var distance := to_target.length()
	var direction := to_target.normalized() if distance > 0.001 else Vector3.FORWARD
	# Town peace: a ranger inside the safe ring is never hunted, alerted or not.
	var aggro := pursuit and _aggro_allowed(focus)
	_charge_time = maxf(0.0, _charge_time - delta)
	# A local hunt gets an opening charge. A wave keeps its order: every time
	# it loses fighting ground it runs again, without restarting an exchange.
	if aggro and state in ["IDLE", "RETURN", "CIRCLE"] and (wave_pursuit or _charge_time > 0.0):
		var close: bool
		if wave_pursuit:
			var sighted := _senses.seen and _senses.target == _target
			close = not sighted or not _wave_weapon_in_range(distance)
			if close and sighted and not _fire_spells.is_empty():
				# Consult the actual cast gate (cooldown, brace, range, existing
				# hazard), not the range printed on an unavailable spell.
				if state != "CIRCLE": _enter("CIRCLE", false)
				_cast_step(distance, direction)
				if casting(): return
		else:
			close = distance > _charge_reach()
		if close:
			_move_intent = _steer(direction, focus)
			_move_speed = float(profile.run_speed)
			_face_intent = direction
			if state != "CIRCLE":
				_enter("CIRCLE", false)
			_separate()
			return
		_charge_time = 0.0
	_move_intent = Vector3.ZERO
	_move_speed = 0.0
	# Only an aware mob turns toward its quarry. A calm mob keeps the facing it
	# had, so walking up behind it stays possible.
	_face_intent = Vector3.ZERO
	match state:
		"IDLE":
			if aggro:
				_enter("CIRCLE")
			else:
				_return_home(delta)
		"RETURN":
			if aggro:
				_enter("CIRCLE")
			else:
				_return_home(delta)
		"CIRCLE":
			if not aggro:
				_enter("RETURN")
			elif not _duel_step(delta):
				_circle(delta, distance, direction)
			# The third action: fire is what a body does between blows, and it is
			# only asked once the swing the ladder decided on has had its say.
			_cast_step(distance, direction)
		"CAST":
			# The windup holds the line it was loosed on: the body plants and
			# looks where the fire is going, and the cast resolves on its own
			# clock (`_advance_cast`), not on this one.
			_face_intent = _cast_facing
		"WINDUP", "STRIKE":
			_face_intent = _strike_direction
		"RECOVER":
			var retreat := -direction
			var tangent := Vector3(-direction.z, 0.0, direction.x) * _strafe_dir
			_move_intent = _steer((retreat + tangent * 0.65).normalized())
			_move_speed = float(profile.walk_speed) * 0.75
			_face_intent = direction
		"STAGGER":
			if _state_time >= _stagger_duration:
				_enter("CIRCLE")
		"DEAD":
			return
	_separate()


## Distance to the closest player, without building a candidate list.
func _nearest_ranger() -> float:
	var best := INF
	if is_instance_valid(player):
		best = global_position.distance_squared_to(player.global_position)
	for candidate in targets:
		if is_instance_valid(candidate):
			best = minf(best, global_position.distance_squared_to(candidate.global_position))
	if best == INF:
		return INF
	return sqrt(best)


## Far bodies stop evaluating animation tracks and locomotion presentation; the
## skeleton keeps its last pose, which at that distance is a few pixels.
func _cull_presentation(nearest: float) -> void:
	var band := MobLod.band(nearest)
	if band == _present_band:
		return
	_present_band = band
	if is_instance_valid(_visual) and _visual.has_method("set_distance"):
		_visual.set_distance(nearest)


## The culler's only call into a parked body: one distance check per sweep.
## Sight rays, steering, the state machine, the swept move and the skinning are
## all behind the physics process `mob_sleep` turns off.
##
## The tick budget follows the nearest player. Only the local camera distance
## determines what to draw.
func mob_lod_sweep(eye_distance: float = -1.0, view_distance: float = -1.0) -> void:
	if not alive:
		return
	if view_distance >= 0.0:
		_view_distance = view_distance
	var nearest := eye_distance if eye_distance >= 0.0 else _nearest_ranger()
	if replica:
		# A replica's band is its presentation and nothing else: no brain runs to
		# re-apply it, and a copy fifty metres up a hall was being skinned for the
		# shadow pass it does not need.
		_cull_presentation(_present_distance(nearest))
	if not MobLod.dormant(nearest, dormant):
		if dormant:
			mob_wake()
		return
	if dormant:
		return
	if replica or _may_sleep():
		mob_sleep()


## How far this body is from the eye that draws it: the camera on this machine
## when the culler has measured one, and the nearest ranger as the fallback for a
## scene with no camera behind it.
func _present_distance(nearest: float) -> float:
	return _view_distance if _view_distance >= 0.0 else nearest


## Only a calm body with its feet down may park. A body that is hunting has to
## keep running (that is the whole point of the pursuit memory), and one frozen
## mid-leap would hang in the air until a ranger walked back. A replica runs no
## AI at all, so it parks on distance alone.
func _may_sleep() -> bool:
	return not (wave_pursuit and hunting()) and not _senses.aggressive() and is_on_floor()


## Parked: the body keeps its position, health, pack, gold and corpse, and
## loses its physics process and its draw call. Nothing outside `MobSenses` can
## see it from here, and the frontier's fog is opaque well before it.
func mob_sleep() -> void:
	if dormant:
		return
	dormant = true
	if not replica:
		# Nothing banked from before the sleep; the first frame back is granted.
		_lod.resume()
		set_physics_process(false)
	_apply_shown()


## The owner's word that nothing can reach this body: a delve den asleep with the
## whole party out of its sight. While it holds the brain is skipped outright -
## unlike `mob_sleep` nothing is hidden, and the rig keeps its own clock on the
## band `nearest` puts it in. Lifting it hands the next tick back to the budget
## with nothing banked from the rest.
func rest(value: bool, nearest: float = INF) -> void:
	if value:
		_cull_presentation(_present_distance(nearest))
		# A body put to sleep mid-windup does not leave a tell standing over a
		# fire it will never throw.
		_cancel_cast()
	elif resting:
		_lod.resume()
	resting = value


func mob_wake() -> void:
	# A blow reaches a rested body as surely as a parked one (`take_damage`,
	# `stagger`): it thinks again this tick instead of at its owner's next look.
	rest(false)
	if not dormant:
		return
	dormant = false
	_lod.resume()
	set_physics_process(true)
	_apply_shown()
	# Re-apply the presentation band for the distance it woke at.
	_present_band = -1


## The owner's eye cannot reach this body: hide it and park its rig. It keeps
## its brain, its collision and its clock - a body behind the party is still a
## fight, and the party rounds a corner into it at full speed.
func set_culled(value: bool) -> void:
	if value == culled:
		return
	culled = value
	_apply_shown()


## One place decides whether the body and its rig are drawn: parked by the
## culler and culled by its owner are two reasons for the same treatment, and a
## rig that keeps sampling tracks while hidden costs what a visible one does.
##
## A replica that has never been sent a state is a third: the guest built this
## copy of the wood's mob, but the host may not have one there at all - killed
## before the join, or a body only the host fields. Until the wire proves it
## exists, it is neither drawn nor solid, so the guest cannot see a ghost or walk
## into one.
func _apply_shown() -> void:
	var unseen := replica and not _received_pose
	var hidden := dormant or culled or unseen or stale
	visible = not hidden
	if hidden:
		HitFeedback.stop(self)
	if (unseen or stale) and _collision != null:
		_collision.disabled = true
	elif _collision != null and _collision.disabled:
		_collision.disabled = false
	if replica:
		# A replica's only LOD is whether the local eye can see its state: a
		# hidden copy skips the clip pass; a shown one is posed on the band this
		# machine's own camera puts it in, not always at full detail.
		_present_band = 2 if hidden else MobLod.band(maxf(_view_distance, 0.0))
	if is_instance_valid(_visual) and _visual.has_method("set_parked"):
		_visual.set_parked(hidden)


## Take the replica switch from the session. A mob the host owns is marked before
## its first snapshot arrives, and until that snapshot it is a copy of a body
## that may not exist here: hide it and take its capsule out of the world.
func mark_replica() -> void:
	replica = true
	_apply_shown()


## The host has stopped naming this body to this peer: it walked out of that
## player's reach. The copy is put down here and kept down until the host names it
## again; the state that brings it back is a reset, not an interpolation from
## wherever it stood when it left. Waiting for `STALE_SECONDS` instead left a mob
## frozen in place for a second first.
func set_streamed(value: bool, tick: int = -1) -> void:
	if value:
		return
	_stream_left = maxi(_stream_left, tick)
	_received_pose = false
	_applied_payload_tick = -1
	stale = false
	_timeline.clear()
	_apply_shown()


## Nothing in sight and nothing remembered: keep the patch alive. This is the
## tick that used to freeze a calm mob - with no target the whole state machine
## was skipped, so a body that spawned at rest never moved again.
func _calm_tick(delta: float) -> void:
	if profile.is_empty():
		# `_ready` refuses an unknown mob id; never tick a body without a profile.
		return
	if state not in ["WINDUP", "STRIKE", "RECOVER"]:
		_state_time += delta
	_attack_cooldown = maxf(0.0, _attack_cooldown - delta)
	# The guard window is a beat in an exchange, not a state: it runs out even
	# when there is nothing left to fight. A duelist that loses its quarry must
	# not stand guard at a body that is no longer there.
	_braced = maxf(0.0, _braced - delta)
	_guard_left = maxf(0.0, _guard_left - delta)
	# A body out of the fight re-arms its spells as it re-arms its arm.
	_advance_cast_clock(delta)
	_move_intent = Vector3.ZERO
	_move_speed = 0.0
	_face_intent = Vector3.ZERO
	_return_home(delta)
	if _present_band > 1:
		# Nothing at this distance can see the pose: skip the cluster pass and
		# the locomotion presentation entirely.
		_move_intent = _move_intent.normalized() if _move_speed > 0.0 else Vector3.ZERO
		return
	_separate()


func _enter(next_state: String, reset_time := true) -> void:
	state = next_state
	if reset_time:
		_state_time = 0.0
	if next_state == "WINDUP":
		profile["effective_windup"] = _windup_seconds()
		# Book the equipped reach with the line and victim, not the render
		# LOD. A quarry backing out doesn't get clipped by an invisible blade.
		_stroke_reach = _contact_range()
		var line := _target.global_position - global_position if is_instance_valid(_target) else -global_basis.z
		if is_instance_valid(_target):
			var chest := _target.global_position + Vector3.UP
			if _target.has_method("get_aim_position"):
				chest = _target.get_aim_position()
			var aim := chest - get_aim_position()
			profile["pose_pitch"] = clampf(atan2(aim.y, maxf(Vector2(aim.x, aim.z).length(), 0.1)), -0.8, 0.8)
		line.y = 0.0
		_strike_direction = line.normalized() if line.length_squared() > 0.0001 else -global_basis.z
		_face_intent = _strike_direction
		_struck = false
		# The windup is the only warning a body gives, so the noise belongs to it
		# rather than to the blow: a player facing away is told anyway.
		_voice.say("attack")
		if mob_id in ["devil", "cinder_devil"] and _rng.randf() < 0.32:
			SfxScript.play("demon_snarl", get_aim_position())
	if next_state == "STRIKE" and _committed_attack != "bow":
		# The committed swing, heard from the body's own hand. `Sfx` reads the
		# piece the mob carries, so a watcher's club whooshes and a two-handed
		# piece draws the long arc.
		SfxScript.swing(self, blood_strike_point())


## Seconds from the swing being chosen to the blade coming down. The profile owns
## the number; a body that is a lesson rather than a fight stretches it (the cage
## watcher's `windup_scale`), because the telegraph is the only thing a new player
## can answer.
func _windup_seconds() -> float:
	return float(profile.get("windup", 0.45))


# --- the owner's difficulty --------------------------------------------------

## This body's share of its owner's difficulty: how often it
## swings. 1.0 is the body as authored, and the frontier's own mobs never leave it.
## The swing's telegraph and strike are the animation's and stay as authored - a
## body that swings twice as often still lands its blow on the clip's own impact
## frame - so this divides the wait *between* blows only.
var difficulty_rate := 1.0
## The pool, walk and run this body was born with, taken the first time a floor
## scales it: `apply_difficulty` sets from these rather than compounding, so a body
## re-scaled twice is still its authored self.
var _authored := {}


## Set this body's numbers for a floor of a given difficulty: `life` multiplies its
## pool and `rate` multiplies how fast it walks and runs and how often it swings
## (`difficulty_rate`, which `_cooldown_seconds` divides by). A body refilled to
## its new pool, since a floor scales a body at spawn and never under a fight.
##
## The authored numbers are taken on the first call and every later one sets from
## them, so the verb is idempotent: the same difficulty applied twice is the floor
## that difficulty asks for, not four times it.
func apply_difficulty(life: float, rate: float) -> void:
	if not alive:
		return
	if _authored.is_empty():
		_authored = {
			"max_health": max_health,
			"walk_speed": float(profile.get("walk_speed", 0.0)) / _rank_pace,
			"run_speed": float(profile.get("run_speed", 0.0)) / _rank_pace,
		}
	max_health = maxf(1.0, float(_authored["max_health"]) * life)
	health = max_health
	profile["walk_speed"] = float(_authored["walk_speed"]) * rate * _rank_pace
	profile["run_speed"] = float(_authored["run_speed"]) * rate * _rank_pace
	difficulty_rate = maxf(0.01, rate)


## Calm: the mob keeps its patch. It walks to the territory's current goal at
## its own walk speed, rests when it arrives, and hurries home if a chase left
## it outside.
func _return_home(_delta: float) -> void:
	var direction := _wander.step(self)
	var outside := _wander.outside(self)
	if direction.length_squared() > 0.0001:
		_move_intent = _steer(direction)
		_move_speed = float(profile.walk_speed) * (2.2 if outside else 1.0)
		_face_intent = _move_intent
		if state != ("RETURN" if outside else "IDLE"):
			_enter("RETURN" if outside else "IDLE", false)
		return
	_move_intent = Vector3.ZERO
	_move_speed = 0.0
	if state != "IDLE":
		_enter("IDLE", false)


func _circle(delta: float, distance: float, direction: Vector3) -> void:
	# Sight is gone but the pursuit memory is not: hunt the last known spot.
	if not _senses.seen:
		_hunt(delta)
		return
	var reach := _contact_range()
	var commit_range := reach if Visual.SPECIES.has(mob_id) or mob_id == "beast" else reach + DUEL_CLOSE_PAD
	# A guarding duelist or braced watcher waits for its guard to drop.
	if distance <= commit_range and _attack_cooldown <= 0.0 and not guard_up():
		_choose_attack()
		_enter("WINDUP")
		return
	var behaviour := str(profile.behaviour)
	if behaviour == "brute" or behaviour == "sentinel":
		if distance > minf(reach * 1.30, commit_range):
			_move_intent = _steer(direction)
			_move_speed = float(profile.run_speed) if distance > reach * 2.2 else float(profile.walk_speed)
			_face_intent = _move_intent
		else:
			var tangent := Vector3(-direction.z, 0.0, direction.x) * _strafe_dir
			_move_intent = _steer(tangent)
			_move_speed = float(profile.walk_speed) * 0.4
			_face_intent = direction
		return
	var orbit := float(profile.orbit)
	var closing := _attack_cooldown <= 0.0
	var radius := maxf(float(profile.radius) + _quarry_radius(), reach * 0.82) if closing else orbit
	var angle := atan2(global_position.z - _target.global_position.z,
		global_position.x - _target.global_position.x)
	angle += _strafe_dir * delta * float(profile.strafe) * (1.15 + 0.25 * sin(_state_time * 0.9))
	var ring := _target.global_position + Vector3(cos(angle), 0.0, sin(angle)) * radius
	var offset := ring - global_position
	offset.y = 0.0
	var desired := offset.normalized() if offset.length_squared() > 0.0001 else direction
	if distance > orbit + 3.5:
		desired = direction
	_move_intent = _steer(desired)
	var desired_speed := float(profile.run_speed) if distance > orbit + 2.0 else float(profile.walk_speed)
	if closing:
		desired_speed = float(profile.run_speed) if distance > radius + 1.4 else float(profile.walk_speed)
	_move_speed = desired_speed
	_face_intent = direction


## The duel ladder, for a body that fights a body rather than grinding it: it
## guards on its temper's share, steps off the line between blows and commits to
## a swing only when the target is in a window (`DuelBrainScript.observe`).
## Returns false for anything that is not a duelist with a target it can see, so
## the mob's own circle keeps every other body exactly as it was - and a duelist
## that loses its quarry falls back to the same hunt and wander it always had.
##
## It decides only what the mob's states already take: where to stand, where to
## look, whether the guard is up, and whether a windup starts. The windup, the
## strike's impact frame and the cooldowns stay the states' own (`_enter`,
## `_advance_strike`, `_cooldown_seconds`), so the tell a player answers and the
## pace of the fight do not change.
func _duel_step(delta: float) -> bool:
	if not duelist or _duel == null or not _senses.seen or not is_instance_valid(_target):
		return false
	var to_target := _target.global_position - global_position
	to_target.y = 0.0
	_duel_temper.range = _contact_range()
	var answer: Dictionary = _duel.tick(delta, _duel_temper, {
		"position": global_position,
		"target": _target.global_position,
		"target_velocity": _target.velocity,
		"ready": _attack_cooldown <= 0.0 and _braced <= 0.0,
		"target_open": _duel.observe(_target.get("combat")),
	})
	# The guard is the body's own window: the reduction `take_damage` applies and
	# the pose the sampler reads both come off this one answer.
	_guard_left = DUEL_GUARD_HOLD if bool(answer["guard"]) else 0.0
	var move: Vector3 = answer["move"]
	_move_intent = _steer(move) if move.length_squared() > 0.0001 else Vector3.ZERO
	if _move_intent.length_squared() > 0.0001:
		_move_speed = float(profile.run_speed) if bool(answer["run"]) else float(profile.walk_speed)
	else:
		_move_speed = 0.0
	if to_target.length_squared() > 0.0001:
		_face_intent = to_target.normalized()
	if not str(answer["swing"]).is_empty():
		_choose_attack()
		_enter("WINDUP")
	return true


# --- the fire kit -----------------------------------------------------------

## Ordinary devils (including the cavern gargoyle) and melee watchers have no
## rite. A Hollow caster supplies its fallback here; wave specs deal the caster
## or ranged watcher one spell after spawn.
func _fire_kit() -> Array[String]:
	return []


## The family every wound this body's fire books. A goatman is the demon family
## (93); the Hollow's watcher caster answers with the camp's own (90), so the
## blow that lands on a ranger is recorded against the body that threw it.
func fire_damage_source() -> int:
	return DemonFireScript.DAMAGE_SOURCE


## The kit this body was born with.
func fire_spells() -> Array[String]:
	return _fire_spells.duplicate()


## The beam this body's last cast left standing, for a scene or a regression.
func cast_beam() -> Node3D:
	return _cast_ray


## Give the body one spell after `_ready` - what a wave spec does for a caster or
## an archer that rolled a rite. The id must name a `DemonFire` row; the kit and
## its clock are replaced, so the body will reach for that one spell next.
func set_fire_spell(spell_id: String) -> bool:
	if DemonFireScript.spell(spell_id).is_empty():
		return false
	_fire_spells.clear()
	_fire_spells.append(spell_id)
	_fire_cooldowns.clear()
	_fire_cooldowns[spell_id] = 0.0
	return true


## Seconds left on one spell's clock, 0 when it may be thrown.
func fire_cooldown(spell_id: String) -> float:
	return float(_fire_cooldowns.get(spell_id, 0.0))


## Whether a windup is standing: the tell a player answers, and never a second
## cast on top of a first.
func casting() -> bool:
	return not _cast_spell.is_empty()


## Everyone this body's fire can burn: the same bodies its melee picks from, so
## the blast, the cone and the patch all read the live party.
func fire_targets() -> Array:
	return _candidates()


## The chest the fire comes out of: the rig's own drawn height, so a fitted
## goatman throws from the body it is actually wearing.
func _throw_point() -> Vector3:
	if _rank_size != 1.0:
		return get_aim_position()
	var chest := 1.12
	if is_instance_valid(_visual) and _visual.has_method("drawn_height"):
		chest *= maxf(0.4, float(_visual.drawn_height()))
	return global_position + Vector3.UP * chest


## The kit's clocks, on the brain's own budget like the swing's cooldown.
func _advance_cast_clock(delta: float) -> void:
	for spell_id in _fire_cooldowns.keys():
		_fire_cooldowns[spell_id] = maxf(0.0, float(_fire_cooldowns[spell_id]) - delta)


## The third action, beside a swing and a guard: the first spell of the kit that
## is off cooldown, in range and not already burning the ground. It never begins
## while the body is swinging, holding a rolled guard, or already winding one up -
## the state is the gate - so a demon with fire is still a duelist and not a
## turret. A spell is spent as its windup starts: interrupting the tell costs the
## body the cast.
func _cast_step(distance: float, direction: Vector3) -> void:
	if _fire_spells.is_empty() or replica or not _senses.seen:
		return
	if state != "CIRCLE" or casting() or _braced > 0.0:
		return
	if not is_instance_valid(_target) or not _aggro_allowed(_target.global_position):
		return
	for spell_id in _fire_spells:
		if fire_cooldown(spell_id) > 0.0:
			continue
		var row: Dictionary = DemonFireScript.SPELLS[spell_id]
		var gap := global_position.distance_to(_target.global_position) if wave_pursuit else distance
		if not DemonFireScript.in_range(row, gap):
			continue
		# One patch at a time per body: the ground is a place, not a rhythm.
		if str(row.get("shape", "")) == "hazard" and is_instance_valid(_hazard):
			continue
		if wave_pursuit:
			var aim := _target.global_position + Vector3.UP * 0.12
			if row.shape == "beam" or row.shape == "cone":
				aim = _target.get_aim_position() if _target.has_method("get_aim_position") else _target.global_position + Vector3.UP
			if row.shape == "cone" and not DemonFireScript.in_cone(global_position, direction, _target.global_position, row):
				continue
			if DemonFireScript.cover_clips(self, _throw_point(), aim):
				continue
		_begin_cast(spell_id, DemonFireScript.spell(spell_id), direction)
		return


func _begin_cast(spell_id: String, row: Dictionary, direction: Vector3) -> void:
	_cast_spell = spell_id
	_cast_aim = _target.global_position
	_cast_facing = direction
	if row.shape == "beam":
		_cast_aim = _target.get_aim_position() if _target.has_method("get_aim_position") else _target.global_position + Vector3.UP
	_cast_left = maxf(0.05, float(row.get("windup", 0.5)))
	if _rank_size != 1.0:
		_cast_left *= RankBody.WINDUP_SCALE
		row.windup = _cast_left # private spell row: the local tell follows the actual release
	_face_intent = direction
	profile["cast_windup"] = _cast_left
	profile["cast_style"] = 1 if spell_id == "fireball" else (2 if spell_id == "ember_rain" else 0)
	var line := _cast_aim - _throw_point()
	profile["pose_pitch"] = clampf(atan2(line.y, maxf(0.1, Vector2(line.x, line.z).length())), -0.8, 0.8) if row.shape in ["projectile", "beam"] else 0.0
	_fire_cooldowns[spell_id] = float(row.get("cooldown", 0.0))
	# The guard comes down for the windup: the tell is the opening, and a body
	# that reads it gets a free exchange.
	_guard_left = 0.0
	_enter("CAST")
	# The noise belongs to the tell rather than to the fire, as a swing's does.
	_voice.say("attack")
	_cast_tell = DemonFireScript.telegraph(get_parent() as Node3D, _throw_point(), row,
		global_position, _cast_facing, _cast_aim)
	_fire_serial += 1
	_fire_sign("begin", spell_id, _throw_point(), _fire_serial)


## Spends a windup on the physics tick, exactly as a blow's countdown is spent: the
## tell runs on the clock the eye reads and the fire lands on the frame its windup
## ends, not on the next decision.
func _advance_cast(delta: float) -> void:
	if _cast_left < 0.0:
		return
	_state_time += delta
	_cast_left -= delta
	if _cast_left > 0.0:
		return
	var spell_id := _cast_spell
	_cast_left = -1.0
	_cast_spell = ""
	_free_tell()
	if state != "CAST":
		# A stagger, a corpse or a hunt took the body off the windup: nothing is
		# spawned and nothing is burned.
		return
	# Evaluate the cue before CIRCLE begins the authored follow-through. The
	# hand that opens the spell and the origin published on the wire agree.
	_visual.set_combat("CAST", float(profile.cast_windup))
	_resolve_cast(spell_id)
	_enter("CIRCLE")
	# Ordinary casters spend an exchange on fire. A ranked caster returns
	# to its own weapon clock immediately; the spell cooldown was paid above.
	if _rank_size == 1.0: _attack_cooldown = _cooldown_seconds()


## The spell lands where the windup remembered it and down the line it reared back
## on. The target is not read again: fire is where the body was, so walking out of
## it is the answer, and a target that died mid-windup leaves the cast aimed at an
## empty patch of ground rather than at nothing.
func _resolve_cast(spell_id: String) -> void:
	var row: Dictionary = DemonFireScript.spell(spell_id)
	var parent := get_parent() as Node3D
	if row.is_empty() or not is_instance_valid(parent):
		return
	# spell() returns a private row; delayed patch/beam ticks retain this blow.
	row.damage = float(row.damage) * _rank_power
	var origin := _throw_point()
	if state == "CAST" and row.shape in ["projectile", "beam"]:
		origin = _visual.cast_origin()
		if row.shape == "beam" and not origin.is_equal_approx(_cast_aim):
			_cast_facing = origin.direction_to(_cast_aim)
	var at := global_position if row.shape == "cone" else (_cast_aim if row.shape == "hazard" else origin)
	if row.shape == "hazard" and has_meta(&"admin_practice") and DemonFireScript.cover_clips(self, origin, at + Vector3.UP * 0.12):
		_fire_sign("end", spell_id, at, _fire_serial)
		return
	_fire_sign("release", spell_id, at, _fire_serial)
	var effect: Node3D
	match str(row.get("shape", "")):
		"projectile":
			_cast_missile = DemonFireScript.launch(parent, origin, _cast_aim, row,
				Callable(self, "_fire_blast").bind(_fire_serial), has_meta(&"admin_practice"))
			effect = _cast_missile
		"cone":
			DemonFireScript.breath(parent, global_position, _cast_facing, row, self)
		"hazard":
			_hazard = DemonFireScript.ember_rain(parent, _cast_aim, row,
				Callable(self, "_fire_burn"))
			effect = _hazard
		"beam":
			_cast_ray = DemonFireScript.ray(parent, self, origin,
				_cast_facing, row)
			effect = _cast_ray
	if is_instance_valid(effect):
		effect.tree_exiting.connect(_fire_sign.bind("end", spell_id, at, _fire_serial), CONNECT_ONE_SHOT)
	elif row.shape == "cone":
		_fire_sign("end", spell_id, at, _fire_serial)


func _fire_sign(cue: String, spell_id: String, at: Vector3, serial: int, normal := Vector3.UP) -> void:
	if fire_stage.has_connections() and not replica:
		var event := {"cue": cue, "cast": serial, "spell": spell_id, "at": at,
			"feet": global_position, "forward": _cast_facing, "target": _cast_aim}
		if cue == "begin" and _rank_size != 1.0: event["windup"] = _cast_left
		if cue == "land":
			event["normal"] = normal
		fire_stage.emit(event)


## A fireball arriving: the blast at the point it landed, out of this body's own
## hand. The shot supplies the point and surface; the fire is the demon's.
func _fire_blast(at: Vector3, row: Dictionary, serial := 0) -> void:
	_fire_sign("land", "fireball", at, serial, row.get("normal", Vector3.UP))
	DemonFireScript.blast(get_parent() as Node3D, at, row, self)


## One tick of this body's burning ground.
func _fire_burn(at: Vector3, row: Dictionary) -> void:
	DemonFireScript.burn(at, row, self)


## Takes the windup's coal off the screen.
func _free_tell() -> void:
	if is_instance_valid(_cast_tell):
		_cast_tell.queue_free()
	_cast_tell = null


## A windup that never lands: nothing is spawned, nothing is burned, and the tell
## comes off the screen. The spell stays spent.
func _cancel_cast() -> void:
	if not _cast_spell.is_empty(): _fire_sign("cancel", _cast_spell, _throw_point(), _fire_serial)
	_cast_left = -1.0
	_cast_spell = ""
	_free_tell()


## The body's own fire goes out with it: a windup is dropped, a patch is put out
## and a fireball still in the air is taken with the hand that threw it.
func _release_fire() -> void:
	_cancel_cast()
	if is_instance_valid(_cast_missile):
		_cast_missile.queue_free()
	_cast_missile = null
	if is_instance_valid(_cast_ray):
		_cast_ray.queue_free()
	_cast_ray = null
	if is_instance_valid(_hazard):
		_hazard.queue_free()
	_hazard = null


## Lost sight but still remembers: run down the place the ranger was last
## seen, then sweep the ground while the pursuit timer runs out. A ranger that
## landed a blow is followed live instead - it knows where its attacker is.
func _hunt(delta: float) -> void:
	var focus := _senses.focus()
	var offset := focus - global_position
	offset.y = 0.0
	if offset.length() > MobSenses.ARRIVE_DISTANCE:
		_move_intent = _steer(offset.normalized(), focus)
		_move_speed = float(profile.run_speed)
		_face_intent = _move_intent
		return
	if _senses.hunt > 0.0 and is_instance_valid(_senses.target):
		# Enraged and standing on the quarry: keep pressing until it is seen.
		_move_intent = _steer((_senses.target.global_position - global_position).normalized(), _senses.target.global_position)
		_move_speed = float(profile.run_speed)
		_face_intent = _move_intent
		return
	# Standing over the last sighting: scan the ground instead of freezing.
	rotation.y += sin(_state_time * 1.5) * delta * 1.7
	_face_intent = -global_basis.z


## The body moves, every tick, along the intent the brain last set. Motion is not
## a decision: handing `move_and_slide` the brain's five frames of delta swept a
## charging body a body-length in one step, with no capsule and no pose in
## between - which reads as teleporting, and puts every swing behind it.
func _advance_motion(delta: float) -> void:
	Perf.begin("mob.move")
	_turn(delta)
	_drive(delta)
	Perf.end()


## What the eye reads, on every physics tick. The state it shows is the brain's,
## but the clip advances when the body is drawn: a death held on the ground must
## not step five frames at a time.
func _advance_presentation() -> void:
	if _present_band > 1 or not is_instance_valid(_visual):
		return
	# A replica's physics body is never stepped, so its measured velocity is
	# meaningless: the run/walk clip has to read the motion the snapshot carried.
	var motion: Vector3 = velocity if replica else _achieved_motion
	var grounded: bool = _replica_grounded if replica else is_on_floor()
	_visual.set_support_normal(_remote_floor if replica else (get_floor_normal() if grounded else Vector3.UP))
	_visual.set_motion(motion, grounded)
	_visual.set_combat(state, _state_time)
	if replica:
		_visual.set_poise(bool(_replica_poise & 1), bool(_replica_poise & 2))
	else:
		_visual.set_poise(_present_blocking() and state != "CAST", _present_crouch())


## Everything the body can see, on every physics tick. Perception is a raycast
## and a memory clock, not a decision: a brain that thinks every fifth frame must
## not also see every fifth frame, or a ranger crosses a doorway unseen.
func _advance_senses(delta: float) -> void:
	if dormant or replica:
		return
	# Once already locked onto a living quarry, re-verify sight at 15 Hz (every 4 ticks,
	# staggered by instance id) instead of hammering 60 Hz dual raycasts per mob!
	if _senses.aggressive() and is_instance_valid(_senses.target) \
			and ((Engine.get_physics_frames() + get_instance_id()) & 3) != 0:
		_senses.memory = maxf(0.0, _senses.memory - delta)
		_senses.hunt = maxf(0.0, _senses.hunt - delta)
		return
	var nearest := _nearest_ranger()
	if nearest <= _sight_range():
		Perf.begin("mob.senses")
		_senses.step(self, _candidates(), delta, _sight_range(), _eye_height(), _is_hostile)
		if wave_pursuit and _senses.seen:
			# A nearer standing player in sight is a real fight here.
			# Keep it as the next movement goal without redirecting a booked blow.
			player = _senses.target
		Perf.end()
	else:
		_senses.age(delta)


## Perception picks a blow at 12 Hz. Once committed, the arm, step, contact
## and recovery use one 60 Hz clock, independent of the next decision/LOD tick.
func _advance_strike(delta: float) -> void:
	match state:
		"WINDUP":
			_state_time += delta
			if _state_time >= float(profile.get("effective_windup", _windup_seconds())):
				# Strike where the visible body actually turned, not at a new
				# position the opponent reached after seeing the load.
				_strike_direction = -global_basis.z.normalized()
				_face_intent = _strike_direction
				_enter("STRIKE")
		"STRIKE":
			_state_time += delta
			if _struck and _state_time >= float(profile.strike):
				_enter("RECOVER")
				_attack_cooldown = _cooldown_seconds()
		"RECOVER":
			_state_time += delta
			if _state_time >= float(profile.recover):
				_enter("CIRCLE")


func _resolve_strike() -> void:
	var to_target := _target.global_position - global_position
	to_target.y = 0.0
	# A sweeping cut covers the front arc; a point driven straight ahead is
	# narrower. A body dodging past the shoulder isn't hit behind the attacker.
	if to_target.length_squared() > 0.04 and (not _committed_attack.is_empty() or mob_id == "beast"):
		var facing := _strike_direction.dot(to_target.normalized())
		var threshold := 0.0
		if _committed_attack == "stab" or mob_id == "beast":
			threshold = 0.72
		elif _committed_attack == "overhead":
			threshold = 0.50
		if facing < threshold:
			return
	var spent := _state_time / maxf(0.01, float(profile.strike))
	var reach := minf(_stroke_reach, float(profile.reach)) * (1.0 + 0.18 * spent)
	if wave_pursuit and not _wave_melee_lane(reach, 2.4):
		return
	if to_target.length() <= reach and absf(_target.global_position.y - global_position.y) < 2.4:
		attacked.emit(self, _strike_damage(), _target)


func _resolve_target() -> CharacterBody3D:
	var nearest := INF
	var best: CharacterBody3D = null
	for candidate in targets:
		if not MobSenses.can_target(candidate) or candidate.get("alive") == false:
			continue
		var offset := candidate.global_position - global_position
		var planar := offset.x * offset.x + offset.z * offset.z
		if planar < nearest:
			nearest = planar
			best = candidate
	if best != null:
		return best
	return player if MobSenses.can_target(player) else null


## Players this mob could hunt, including its current quarry.
func _candidates() -> Array:
	var list: Array = []
	for candidate in targets:
		if is_instance_valid(candidate) and not list.has(candidate):
			list.append(candidate)
	if is_instance_valid(player) and not list.has(player):
		list.append(player)
	return list


## How far this profile can see. Distance alone never starts a fight.
func _sight_range() -> float:
	return float(profile.get("sight", 0.0))


## Whether this species moves as a band. A sentinel on its post does not.
func wanders_packed() -> bool:
	return bool(profile.get("packed", true))


## How far a calm body strays from where it spawned.
func wander_radius() -> float:
	return float(profile.get("roam", 7.0))


## A band is one species: the court's five species stand together but never
## merge into a single pack.
func pack_family() -> String:
	return mob_id


## Called by the world once every mob is placed: pack members share one patch.
func assign_territory(shared, ring_slot: int, pack_group: String) -> void:
	_wander.assign(shared, ring_slot, pack_group)


func _eye_height() -> float:
	return maxf(0.7, float(profile.get("height", 1.8)) * MobSenses.EYE_HEIGHT_FRACTION)


## Hostility also gates incidental hits. Ambush only affects target selection.
func _is_hostile(candidate: Node3D) -> bool:
	if not is_instance_valid(candidate) or candidate == self or candidate.get("alive") == false:
		return false
	if wave_pursuit and (not targets.has(candidate) or candidate.is_queued_for_deletion()
			or candidate.get("downed") == true or (candidate.has_method("is_downed") and candidate.call("is_downed"))):
		return false
	return not MobSenses.in_safe_ring(safe_center, candidate.global_position)


func _separate() -> void:
	var push := Vector3.ZERO
	var cells := _crowd()
	var cell := _crowd_cell(global_position)
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var near: Array = cells.get(Vector2i(cell.x + dx, cell.y + dz), [])
			for other in near:
				if other == self or not is_instance_valid(other) or not bool(other.get("alive")):
					continue
				var offset: Vector3 = global_position - other.global_position
				offset.y = 0.0
				var gap := offset.length()
				if gap > 0.001 and gap < SEPARATION_RADIUS:
					push += offset / gap * (SEPARATION_RADIUS - gap)
	if push.length_squared() > 0.0001:
		if _move_intent.length_squared() > 0.0001:
			if _steering.detouring():
				# The pack can still yield to the body in front, but a
				# shoulder push must not turn a cleared lane back into bark.
				_move_speed *= clampf(1.0 + push.dot(_move_intent), 0.55, 1.0)
				return
			_move_intent = (_move_intent + push * 0.85).normalized()
		else:
			_move_intent = push.normalized()
			_move_speed = maxf(_move_speed, float(profile.walk_speed) * 0.35)


## This family's bodies by cell, taken on the first separation of the physics
## frame. A body can only push off the nine cells round its own, because a cell
## is as wide as the push. Within a frame the cells are where the bodies stood
## when it began; the push itself reads where each neighbour is now.
func _crowd() -> Dictionary:
	var group := _group_name()
	var frame := Engine.get_physics_frames()
	if int(_crowd_frames.get(group, -1)) == frame:
		return _crowd_cells[group]
	var cells := {}
	for other in get_tree().get_nodes_in_group(group):
		var key := _crowd_cell((other as Node3D).global_position)
		if cells.has(key):
			(cells[key] as Array).append(other)
		else:
			cells[key] = [other]
	_crowd_cells[group] = cells
	_crowd_frames[group] = frame
	return cells


static func _crowd_cell(point: Vector3) -> Vector2i:
	return Vector2i(floori(point.x / SEPARATION_RADIUS), floori(point.z / SEPARATION_RADIUS))


## Cache the actual opposing body's shape, not its radius: a later elite mark
## or crouch may resize that resource. Never scan a horde to plant one lunge.
func _quarry_radius() -> float:
	if not is_instance_valid(_target):
		return 0.30
	if _surface_target != _target:
		_surface_target = _target
		_target_capsule = null
		for owner in _target.get_shape_owners():
			if _target.shape_owner_get_shape_count(owner) > 0:
				_target_capsule = _target.shape_owner_get_shape(owner, 0) as CapsuleShape3D
				if _target_capsule != null:
					break
	return _target_capsule.radius if _target_capsule != null else 0.30


## The old reach is still the hurt window. Approach with the arm the body
## actually carries; a naked wrist cannot span the length of a tree branch.
func _contact_range() -> float:
	var reach := float(profile.reach)
	var length: float = _visual.contact_length()
	if length <= 0.0:
		return reach
	var radius := _quarry_radius()
	return minf(reach, maxf(float(profile.radius) + radius + 0.08, length + radius))


## The closing run ends at a usable weapon, not at the body's orbit radius.
## Bows and the Cinder's travelling attack have their own gates.
func _wave_weapon_in_range(distance: float) -> bool:
	return distance <= float(profile.reach) and _wave_melee_lane(_contact_range(), 2.4)


## A visible head beyond a lip is not a reachable body. Check the actual
## distance and striking lane; across a change of level, also test for a
## deck between the two sets of feet. Small ordinary slopes need no extra ray.
func _wave_melee_lane(reach: float, height: float) -> bool:
	var feet := _target.global_position
	var rise := absf(feet.y - global_position.y)
	if rise >= height or global_position.distance_squared_to(feet) > reach * reach:
		return false
	if rise > floor_snap_length and DemonFireScript.cover_clips(self,
			global_position + Vector3.UP * 0.15, feet + Vector3.UP * 0.15):
		return false
	return not DemonFireScript.cover_clips(self, get_aim_position(), feet + Vector3.UP)


func _drive(delta: float) -> void:
	var desired := _move_intent * _move_speed
	if state == "STRIKE":
		var spent := clampf(_state_time / maxf(0.01, float(profile.strike)), 0.0, 1.0)
		desired = _strike_direction * float(profile.lunge) * (1.0 - 0.62 * spent)
		# Keep the overhead's planted base; the thrust gets the profile's full
		# step. Unnamed creature attacks retain their authored travel.
		if _committed_attack == "overhead":
			desired = Vector3.ZERO
	elif state == "WINDUP" or state == "STAGGER" or state == "CAST":
		desired = Vector3.ZERO
	var control := 26.0 if is_on_floor() else 7.0
	velocity.x = move_toward(velocity.x, desired.x, control * delta)
	velocity.z = move_toward(velocity.z, desired.z, control * delta)
	# A planted thrust sweeps to the near surface, not up the round cap of a
	# smaller enemy. Keep tangential travel and the ordinary gravity/slope solve.
	if state in ["WINDUP", "STRIKE"] and is_instance_valid(_target):
		var to_quarry := _target.global_position - global_position
		if absf(to_quarry.y) < float(profile.height) * 0.65:
			to_quarry.y = 0.0
			var distance := to_quarry.length()
			if distance > 0.001:
				var axis := to_quarry / distance
				var clearance := maxf(0.0, distance - float(profile.radius) - _quarry_radius() - 0.025)
				velocity -= axis * maxf(0.0, velocity.dot(axis) - clearance / maxf(delta, 0.001))
	if is_on_floor() and velocity.y <= 0.0:
		# Zero, not a press: floor snapping keeps the body attached, and a
		# downward velocity spent a slide of the sweep (half the ground covered).
		velocity.y = 0.0
	elif not is_on_floor():
		velocity.y -= 18.0 * delta
	# A body with nothing to do does not ask the world where it can go: a sweep
	# for a body with no horizontal motion resolves to standing still anyway, and
	# it is the most expensive thing a mob does per tick - a capsule cast at the
	# terrain. Half of a stand-off is spent standing or circling on the spot.
	if MobLod.moving(self):
		# Under heavy Level 50 crowds, stagger non-boss grounded sweeps to 30 Hz
		# with 2x distance per slide, cutting capsule collision load in half while
		# keeping full movement speed and crisp 60 Hz sweeps on bosses & strikes.
		if MobLod.crowd_count >= 24 and not bool(get_meta(&"roguelite_boss", false)) and is_on_floor() and state not in ["WINDUP", "STRIKE"]:
			if ((Engine.get_physics_frames() + get_instance_id()) & 1) == 0:
				MobLod.slide_at_rate(self, _motion_rate * 2.0)
				_achieved_motion = get_real_velocity() * 0.5
		else:
			MobLod.slide_at_rate(self, _motion_rate)
			_achieved_motion = get_real_velocity()
	else:
		_achieved_motion = Vector3.ZERO


## The brain sets the facing intent; the feet and facing both integrate on
## the motion tick so a raised guard doesn't jump to a new yaw every 5 frames.
func _turn(delta: float) -> void:
	if _face_intent.length_squared() > 0.0001 and state != "STAGGER":
		rotation.y = lerp_angle(rotation.y, atan2(-_face_intent.x, -_face_intent.z),
			minf(delta * float(profile.turn), 1.0))


func _steer(direction: Vector3, goal := Vector3.INF) -> Vector3:
	return _steering.steer(self, direction, _collision.position.y, float(profile.radius), goal)


func stagger(seconds: float) -> void:
	if not alive:
		return
	mob_wake()
	# A blow that breaks the body breaks the spell with it: the windup is the only
	# thing standing between a telegraph and the fire, and a stagger takes it.
	_cancel_cast()
	state = "STAGGER"
	_state_time = 0.0
	_stagger_duration = maxf(0.0, seconds)
	_struck = true
	velocity.x = 0.0
	velocity.z = 0.0


## Open this body's own guard window for `seconds`: it holds the guard instead of
## swinging, and the next completed cooldown drops straight into the swing. The
## camp's watchers roll this gate once per exchange.
func brace(seconds: float) -> void:
	_braced = maxf(_braced, seconds)


## A raised guard: the body refuses to trade. Whoever owns the window - the
## brain's clock or the body's own roll - the swing gate reads this one answer.
func guard_up() -> bool:
	if _braced > 0.0:
		return true
	return guard_between_swings and _guard_left > 0.0


# --- identity hooks --------------------------------------------------------

## The swing the windup that is starting will play. A body with one attack says
## nothing; a body with several names one and the sampler plays it.
func _choose_attack() -> void:
	if Visual.SPECIES.has(mob_id):
		var cut: String = CLAW_EXCHANGE[_exchange_step]
		_commit_attack("stab" if mob_id == "spawn" and cut == "overhead" else cut)
		_exchange_step = (_exchange_step + 1) % CLAW_EXCHANGE.size()


func _commit_attack(key: String) -> void:
	_committed_attack = key
	if is_instance_valid(_visual):
		_visual.set_attack(key)


## What one landed strike takes off. A body whose arm matters more than its
## profile says so here instead of after the blow has been emitted.
func _strike_damage() -> float:
	return float(profile.damage) * _rank_power


## The beat between two swings. A scene may own this as a dial - a body that
## swings too often is not the same fight as one that does not - and the floor's
## difficulty scales it through `difficulty_rate`.
func _cooldown_seconds() -> float:
	return float(profile.cooldown) / maxf(0.01, difficulty_rate * _rank_pace)


## Whether a body at `focus` may be fought: the town's safe ring shuts every
## fight down, however the pursuit started.
func _aggro_allowed(focus: Vector3) -> bool:
	return not MobSenses.in_safe_ring(safe_center, focus)


## What the body is holding up, for the sampler. A duelist's guard is a stance
## the eye can read and answer; every body that grinds keeps the arms it was
## authored with.
func _present_blocking() -> bool:
	return duelist and guard_up()


func _present_crouch() -> bool:
	return false


func note_impact(force: Vector3) -> void:
	_impact_force = Vector3(force.x, 0.0, force.z)


func take_damage(amount: float, source_id: int, headshot: bool = false) -> void:
	if replica or not alive:
		return
	DamageNumbers.begin_hit(self)
	# A headshot is only worth a head, and a chop only worth a split, if this is
	# the blow that named it.
	var flight := _head_shot
	_head_shot = Vector3.ZERO
	var chop := _cleave
	_cleave = Vector3.ZERO
	# The piece behind the blow is spent here too, whatever comes of it.
	var strike := _strike_class
	_strike_class = ""
	# Being hit is not something a parked body can miss: it wakes and turns.
	mob_wake()
	last_hitter = source_id
	var applied := amount * Hitbox.damage_multiplier(headshot)
	applied = MobArchetypes.filter_damage(self, applied)
	# A raised guard turns most of the blow: you have to catch the cultist with
	# its blade down (its strike, or the moment its guard breaks on a stagger).
	var turned := false
	if guard_between_swings and _guard_left > 0.0:
		applied *= GUARD_REDUCTION
		turned = true
	var before := health
	health = maxf(0.0, health - applied)
	if not replica:
		HitFeedback.paid(self, before, health, blood_rig())
	DamageNumbers.spawn(self, get_aim_position(), applied, false, headshot, "SLAIN" if health <= 0.0 else "")
	BloodFx.wound(self, blood_rig(), get_aim_position(), applied, headshot,
		health <= 0.0, blood_scale())
	CombatReceipts.record_damage(self, get_aim_position(), applied, source_id, headshot,
		health <= 0.0, false, health)
	if health <= 0.0:
		_enter_dead(true, flight, applied, chop)
		return
	# A blunt head rocks the body where an edge would only open it: the same roll
	# the campaign's own bodies make, spent here as the mob's own stagger - which
	# stands it still, drops its guard window and cancels a windup or a cast.
	if not turned:
		var stunned := CombatScript.blunt_stagger(applied, max_health, strike)
		if stunned > 0.0:
			stagger(stunned)
	_respond_to_attack()


## An arrow that lands on the head names its flight here before its blow, so a
## killing shot can throw the head off with the shaft still in it.
func note_arrow_headshot(velocity: Vector3, _amount: float) -> void:
	if alive:
		_head_shot = velocity


## A two-handed overhead names its shove here before its blow: the chop that
## kills this body takes it in two (`SeveredBody`).
func note_cleave(force: Vector3, kind: String = "horizontal") -> void:
	if alive:
		_cleave = force
		_cleave_kind = kind


## The piece behind a blow, named by the striker before its contact: a blunt head
## is the one that breaks a devil's line (`Combat.blunt_stagger`). `at` is where
## the blow would land; a devil has no guard for it to matter to.
func note_strike(weapon_class: String, _at: Vector3 = Vector3.INF) -> void:
	if alive:
		_strike_class = weapon_class


## The projectile, blade or spell that landed names itself here before it
## applies damage, so this mob knows who to turn on even when the blow came
## out of the dark.
func note_attacker(attacker: Node3D) -> void:
	_attacker = attacker


## Any landed blow gives the mob the fight, and the cry pulls the neighbours
## inside `MobSenses.SHOUT_RADIUS` into the same hunt.
func _respond_to_attack() -> void:
	var attacker: Node3D = _attacker if is_instance_valid(_attacker) else null
	_attacker = null
	if attacker != null and (not MobSenses.can_target(attacker) or not _is_hostile(attacker)):
		return
	if attacker == null:
		# Unattributed damage (no shooter named): the nearest ranger will do.
		var nearest := _resolve_target()
		if not is_instance_valid(nearest) or not _is_hostile(nearest):
			return
		attacker = nearest
	_senses.notice(attacker, attacker.global_position)
	MobSenses.alert_pack(self, attacker, _senses.last_seen)
	MobSenses.alert_packmates(self, attacker, _senses.last_seen, _wander.group)


## A neighbour was struck within earshot: take up the hunt where it last saw.
func hear_alert(attacker: Node3D, at: Vector3) -> void:
	if not alive or replica:
		return
	if is_instance_valid(attacker) and (not MobSenses.can_target(attacker) or not _is_hostile(attacker)):
		return
	# A pack answers its own cry: the hunt is the gameplay, so the body comes
	# back for it and parks again when the pursuit clock runs out.
	mob_wake()
	_senses.hear(attacker, at)


func _death_velocity() -> Vector3:
	return Vector3.ZERO


## The local death: stopped combat collision, falling root, the limp ragdoll
## and the shared hold. Replicas call it with `announce = false` so gold and the
## kill stay on the host.
func _enter_dead(announce: bool, severed := Vector3.ZERO, damage := 0.0,
		cleaved := Vector3.ZERO) -> void:
	Perf.begin("mob.dead")
	HitFeedback.stop(self)
	alive = false
	_rite_held = false
	state = "DEAD"
	_struck = true
	# A demon's fire goes out with it: a windup is dropped, a patch is put out and
	# a fireball still in the air is taken with the hand that threw it. Nothing
	# this body made outlives it.
	_release_fire()
	_sever = severed
	_split = cleaved
	var fall := _impact_force if _impact_force.length_squared() > 0.0001 \
		else CorpsePhysics.fall_direction(self, velocity)
	set_deferred("collision_layer", 0)
	set_deferred("collision_mask", 1)
	velocity = _death_velocity()
	# The head comes away before the ragdoll is built from the lethal pose, so
	# the stump the corpse keeps is the one the bones were read in.
	if is_instance_valid(_visual):
		if severed != Vector3.ZERO:
			SeveredHead.sever(_visual, severed, maxf(damage, 12.0))
		elif cleaved != Vector3.ZERO:
			SeveredBody.split(_visual, cleaved, maxf(damage, 30.0), _cleave_kind)
		_visual.die(fall)
	# Presentation, so every machine that runs this body hears it: the authority
	# because it killed it, a replica because the snapshot just said so. Already-dead
	# distant corpses entering interest settle silently without phantom screams.
	if not _silent_death:
		_voice.say("death")
	_silent_death = false
	if announce:
		Perf.begin("mob.defeated")
		defeated.emit(self, int(profile.gold))
		# Only the authority resolves a killer's `last_hitter` id, so only it
		# asks the killer for a line.
		VoiceScript.kill_quip(last_hitter)
		CombatReceipts.record_fx("kill_quip", global_position, last_hitter)
		Perf.end()
	# Keep the settled body intact for the shared five minutes.
	Perf.begin("corpse.hold")
	CorpseHold.hold(self)
	Perf.end()
	Perf.end()


## The death cause the wire carries: w = 1 a head (xyz the arrow's flight),
## w = 2 a body opened across, w = 3 one sliced in half (xyz the chop's shove).
func _death_cause() -> Vector4:
	if _sever != Vector3.ZERO:
		return Vector4(_sever.x, _sever.y, _sever.z, 1.0)
	if _split != Vector3.ZERO:
		return Vector4(_split.x, _split.y, _split.z,
			3.0 if _cleave_kind == "vertical" else 2.0)
	return Vector4.ZERO


func snapshot() -> Dictionary:
	var bits := int(_present_blocking() and state != "CAST") | (int(_present_crouch()) << 1)
	var windup := float(profile.get("effective_windup", _windup_seconds()))
	if state == "CAST":
		windup = float(profile.get("cast_windup", 0.65))
		bits |= int(profile.get("cast_style", 0)) << 2
	if state in ["CAST", "WINDUP", "STRIKE", "RECOVER"]:
		bits |= (roundi(float(profile.get("pose_pitch", 0.0)) * 127.0) & 255) << 4
	# Two signed 6-bit slope components. Flat is zero, and the complete
	# action word remains exactly representable by a Vector4 float32.
	if is_on_floor():
		var normal := get_floor_normal()
		bits |= (roundi(normal.x * 31.0) & 63) << 12
		bits |= (roundi(normal.z * 31.0) & 63) << 18
	return {
		"p": global_position,
		"y": rotation.y,
		"v": _achieved_motion if alive else Vector3.ZERO,
		"g": is_on_floor(),
		"s": state,
		"t": _state_time,
		# The scaled pool, because the host's difficulty (a wave's life) is not
		# the authored number the guest built its copy with.
		"m": max_health,
		"h": health,
		"hit": _hit_serial,
		"a": alive,
		# The death that took a piece: w = 1 is a head (xyz the arrow's flight),
		# w = 2 a body opened across, w = 3 one sliced in half (xyz the chop's shove).
		"k": _death_cause(),
		"x": Vector4(ATTACK_KEYS.find(_committed_attack), windup, bits, 0.0),
	}


## Feeds one authoritative pose into the render buffer. The first packet and
## any teleport restart the buffer; everything else interpolates.
func _ingest_pose(state: Dictionary, tick: int) -> void:
	_timeline_discontinuity = false
	var point: Vector3 = state.p
	var yaw := float(state.y)
	var speed: Vector3 = state.v
	var at := tick if tick >= 0 else _timeline.newest_tick() + 1
	var now := Time.get_ticks_msec()/1000.0
	if not _received_pose:
		_timeline.reset_to(point, speed, yaw, at, now, state)
		global_position = point
		rotation.y = yaw
		_received_pose = true
		_timeline_discontinuity = true
		_applied_payload_tick = -1
		return
	var restarts: int = _timeline.restarts
	_timeline.push(at, point, speed, yaw, now, state)
	if _timeline.restarts != restarts:
		_timeline_discontinuity = true
		global_position = point
	rotation.y = _timeline.sample().yaw


func _process(delta: float) -> void:
	Perf.begin("mob.process")
	_replay_tick(delta)
	Perf.end()


func _replay_tick(delta: float) -> void:
	if _voice != null:
		_voice.tick(delta)
	if not replica or not alive or not _received_pose:
		return
	if not stale and _state_at > 0.0 \
			and Time.get_ticks_msec() / 1000.0 - _state_at > STALE_SECONDS:
		stale = true
		_apply_shown()
	_timeline.advance(delta)
	var sample: Dictionary = _timeline.sample()
	global_position = sample.pos
	rotation.y = sample.yaw
	if sample.has("payload"):
		var ptick := int(sample.get("payload_tick", -1))
		if ptick != _applied_payload_tick:
			_apply_replica_pose(sample.payload, false, ptick)


func _apply_subclass_pose(_snap: Dictionary, _admission: bool) -> void:
	pass


## Apply the playout-aligned combat/locomotion pose, voice, and swing cues at
## the exact server tick currently drawn by `_timeline` so windups and slashes
## match interpolated feet and facing.
func _apply_replica_pose(snap: Dictionary, admission: bool, ptick: int) -> void:
	_applied_payload_tick = ptick
	var previous_state := self.state
	var previous_time := _state_time
	var continuing: bool = not admission and previous_state == snap.s and float(snap.t) >= _last_wire_time
	self.state = snap.s
	_state_time = snap.t
	_last_wire_time = _state_time
	if continuing and self.state in ["CAST", "WINDUP", "STRIKE", "RECOVER"]:
		_state_time = maxf(previous_time, _state_time)
	var action: Vector4 = snap.get("x", Vector4.ZERO)
	var key := int(action.x)
	if key >= 0 and key < ATTACK_KEYS.size() and _committed_attack != ATTACK_KEYS[key]:
		_commit_attack(ATTACK_KEYS[key])
	if self.state == "CAST":
		profile["cast_windup"] = action.y
	else:
		profile["effective_windup"] = action.y
	var bits := int(action.z)
	_replica_poise = bits & 3
	profile["cast_style"] = (bits >> 2) & 3
	profile["pose_pitch"] = float((((bits >> 4) & 255) ^ 128) - 128) / 127.0
	var nx := float((((bits >> 12) & 63) ^ 32) - 32) / 31.0
	var nz := float((((bits >> 18) & 63) ^ 32) - 32) / 31.0
	_remote_floor = Vector3(nx, sqrt(maxf(0.0, 1.0 - nx * nx - nz * nz)), nz).normalized()
	velocity = snap.v
	_replica_grounded = bool(snap.get("g", true))
	_apply_subclass_pose(snap, admission)
	if alive and is_instance_valid(_visual):
		_advance_presentation()
	if not admission and alive:
		if (previous_state != "WINDUP" and self.state == "WINDUP") \
				or (previous_state != "CAST" and self.state == "CAST"):
			_voice.say("attack")
		if previous_state != "STRIKE" and self.state == "STRIKE" and _committed_attack != "bow":
			SfxScript.swing(self, blood_strike_point())


func _obsolete_sample(tick: int) -> bool:
	return tick >= 0 and (tick <= _stream_left or (_received_pose and tick <= _timeline.newest_tick()))


## Presentation-side mirror of the host's mob: the host owns AI, damage and
## gold, so a replica only replays the snapshot it was handed.
func apply_snapshot(state: Dictionary, tick: int = -1) -> void:
	if _obsolete_sample(tick):
		return # Reject the whole sample, not just its transform: no stale wrist, loose or life.
	var hit_admission := not _received_pose or stale
	var previous_health := health
	var was_alive := alive
	_ingest_pose(state, tick)
	# The pool the host scaled this body to: a wave's life rides on it, and a bar
	# that only knew the authored pool would read a doubled body as half dead.
	max_health = float(state.get("m", max_health))
	var next_health := float(state.h)
	alive = state.a
	if not alive or tick < 0 or tick >= int(get_meta(&"receipt_hp_tick", -1)):
		health = next_health
	_state_at = Time.get_ticks_msec() / 1000.0
	stale = false
	if replica:
		# The host's clock is the only one a replica has: lift the rest its
		# owner's build put it under, and put the rig back on the animation band
		# a replica always reads at. Without this a delve copy stays `resting`
		# and its walk clip never advances, so the mob glides with its legs set.
		rest(false)
		if dormant:
			mob_wake()
		_apply_shown()
	# Buffer animation/action pose on `_timeline` during live playout so windups,
	# swings and audio align with interpolated root motion. Apply immediately on
	# admission, teleports, death, or synchronous unit tests.
	if hit_admission or _timeline_discontinuity or not alive or tick < 0 or not _timeline.has_advanced:
		_apply_replica_pose(state, hit_admission, tick)
	HitFeedback.observe(self, int(state.get("hit", _hit_serial)), hit_admission, blood_rig())
	if not hit_admission and not CombatReceipts.client_receipt_driven and health < previous_health:
		var applied: float = previous_health - health
		DamageNumbers.spawn(self, get_aim_position(), applied, false, false, "SLAIN" if health <= 0.0 else "")
		BloodFx.wound(self, blood_rig(), get_aim_position(), applied, false,
			health <= 0.0, blood_scale())
	if was_alive and not alive:
		var cause: Vector4 = state.get("k", Vector4.ZERO)
		_cleave_kind = "vertical" if cause.w > 2.5 else "horizontal"
		var sever_damage := maxf(previous_health - health, 30.0)
		_silent_death = bool(state.get("silent", false))
		_enter_dead(false,
			Vector3(cause.x, cause.y, cause.z) if cause.w > 0.5 and cause.w < 1.5 \
				else Vector3.ZERO,
			sever_damage,
			Vector3(cause.x, cause.y, cause.z) if cause.w > 1.5 else Vector3.ZERO)
		# Clear the replica's copy of the kit after the pose is pinned, just as
		# on the authority. Taking it earlier can solve an empty-handed stance.
		if replica:
			if has_method("take_weapon_item"):
				call("take_weapon_item")
			if has_method("take_off_item"):
				call("take_off_item")


func get_aim_position() -> Vector3:
	if _rank_size != 1.0:
		return _visual.rank_chest_position()
	return global_position + Vector3(0.0, float(profile.get("aim", 1.0)), 0.0)


## The imported body that the blood field measures for cloth stains.
func blood_rig() -> Node3D:
	if is_instance_valid(_visual):
		var anchor: Node3D = _visual.blood_anchor()
		if is_instance_valid(anchor):
			return anchor
	return _body


func blood_scale() -> float:
	return float(profile.get("blood", 1.0))


## These mobs fight with claws: nothing to stain, but the striking hand still
## comes away wet when the blow lands.
func blood_strike_point() -> Vector3:
	if is_instance_valid(_visual):
		return _visual.strike_hand_position()
	return get_aim_position()


func get_display_name() -> String:
	return str(profile.get("display", mob_id))


func held_weapon_id() -> String:
	return ""


func head_hitbox_center() -> Vector3:
	if is_instance_valid(_visual):
		return _visual.head_hitbox_center()
	return get_aim_position()


func head_hit_profile() -> Vector2:
	var authored := Vector2(0.25, 0.12)
	if is_instance_valid(_visual):
		authored = _visual.head_hit_profile()
	# The zone is a band across the body, so it can never be narrower than the
	# capsule the arrow actually stops on.
	return Vector2(Hitbox.head_zone_radius(authored.x, float(profile.get("radius", 0.3))),
		authored.y)


func is_dead() -> bool:
	return not alive


## Whether this body is in a pursuit right now: it saw, heard or was struck by
## something it hunts and the memory has not run out. A scene that keeps bodies
## asleep until they notice somebody (the delve's dens) asks this.
func alerted() -> bool:
	return alive and _senses.aggressive()
