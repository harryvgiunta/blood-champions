class_name WarbandBody
extends CharacterBody3D

signal fired(slot: int, origin: Vector3, direction: Vector3, speed: float, charge: float)
signal thrown_weapon(slot: int, origin: Vector3, direction: Vector3, speed: float, charge: float, weapon: String, weapon_index: int)
signal killed(slot: int, source: int)
signal consume_completed(kind: String)
signal overhead_landed
# Ghost of the Warband: a lethal blow that overkills by at most the contract's
# 10% knocks the body DOWNED instead of killing it. These bracket that state so
# the HUD, the crawl and the revive channel never have to poll for it.
signal downed_started(slot: int)
signal downed_ended(slot: int)
## Receipts for a confirmed hostile contact (including an intercepted blow).
signal struck_by(attacker: Node3D)
## Only a parry or a full block, never the guard input or a partial deflection.
signal defense_confirmed(parried: bool)
## A held guard came down because the pool behind it ran out. A stopped blow never
## emits this - it spends the pool and leaves the arm up - so this is the one
## drop the player did not ask for, and the scene says so on the soul's own body:
## an arm that comes down with the button still held looks like a button that
## stopped working.
signal guard_broken(slot: int)

const Archer = preload("res://scripts/archer.gd")
const SeatLoadout = preload("res://scripts/seat_loadout.gd")
const Combat = preload("res://scripts/combat.gd")
const BloodFx = preload("res://scripts/blood_fx.gd")
const HitFeedback = preload("res://scripts/vfx/hit_feedback.gd")
const BloodyFeet = preload("res://scripts/bloody_feet.gd")
const FootstepsScript = preload("res://scripts/audio/footsteps.gd")
const VoiceEmitterScript = preload("res://scripts/audio/voice_emitter.gd")
const BleedDrip = preload("res://scripts/warband/bleed_drip.gd")
const CONTACT_SHADER = preload("res://scripts/world/shaders/warband_contact.gdshader")
const DodgeRoll = preload("res://scripts/dodge_roll.gd")
const AirJump = preload("res://scripts/warband/air_jump_state.gd")
const JumpEnergy = preload("res://scripts/vfx/jump_energy.gd")
const RunningSlide = preload("res://scripts/running_slide.gd")
const Crouch = preload("res://scripts/crouch.gd")
## The colour a body is known by: its name plate and the accent under its feet. The
## same four are used wherever a player has to tell one body - or one chest - from
## another, so "mine is the teal one" is a rule a party learns once.
const RING_COLOURS := [Color("70c4cb"), Color("e4a75f"), Color("bfa1dc"),
	Color("86c48a")]
const Hitbox = preload("res://scripts/hitbox.gd")
const DamageNumbers = preload("res://scripts/damage_numbers.gd")
const ArmorData = preload("res://scripts/armor_data.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const AbilityRunner = preload("res://scripts/ability_runner.gd")
const AbilitySignatures = preload("res://scripts/ability_signatures.gd")
const Stamina = preload("res://scripts/stamina.gd")
const Perf = preload("res://scripts/perf_probe.gd")
const TrinketStats = preload("res://scripts/trinket_stats.gd")
const AbilityFx = preload("res://scripts/ability_fx.gd")
const NetReplication = preload("res://scripts/net_replication.gd")
const SeveredHead = preload("res://scripts/severed_head.gd")
const HostileStatus = preload("res://scripts/warband/hostile_status.gd")
const EmberEdge = preload("res://scripts/ember_edge.gd")
const Skills = preload("res://scripts/skills/skill_rules.gd")
const SkillRunner = preload("res://scripts/skills/skill_runner.gd")
const LecternTree = preload("res://scripts/roguelite/lectern_tree.gd")
const SkillEffects = preload("res://scripts/skills/skill_effects.gd")
const Boys = preload("res://scripts/skills/the_boys.gd")
const TemporalAfterimage = preload("res://scripts/skills/temporal_afterimage.gd")
const SpectralOrbit = preload("res://scripts/skills/spectral_orbit.gd")
const OssuaryChains = preload("res://scripts/skills/ossuary_chains.gd")
const Raised = preload("res://scripts/skills/raised_skeletons.gd")
const Elements = preload("res://scripts/elements.gd")
const CombatReceipts = preload("res://scripts/warband/combat_receipts.gd")
var practice_elements: Elements
const MAX_HEALTH := 100.0
const WALK_SPEED := 5.5
## Packed focus silhouettes in the `gear` snapshot field: three bits, so the
## two skull trinkets get their own glow on every peer.
const FOCUS_CODES := {"tome":1, "skull":2, "skull_life":3, "skull_death":4}
const FOCUS_KINDS := {1:"tome", 2:"skull", 3:"skull_life", 4:"skull_death"}
var slot := 0
var peer_id := 0
var display_name := ""
## The look this body wears (`WarbandLooks.profile_for`), set *before* the body
## enters the tree so the rig can bake the height in before it measures itself.
## Empty is the shipped ranger.
var appearance: Dictionary = {}
var rig
var combat
var ability
var afflictions := HostileStatus.new()
var ember_edge := EmberEdge.new()
var skill_effects := SkillEffects.new()
var is_boy := false
const EMPTY_SKILL_CODE := 255
var _skill_code := 0
var _skill_f_code := Skills.IDS.find(Skills.DEFAULT_F)
var skill_id := "throw":
	set(value):
		if value == skill_id: return
		var previous := skill_id
		if value.is_empty():
			_skill_code = EMPTY_SKILL_CODE
			skill_id = ""
		else:
			var idx := Skills.IDS.find(value)
			if idx < 0:
				_skill_code = EMPTY_SKILL_CODE
				skill_id = ""
			else:
				_skill_code = idx
				skill_id = Skills.IDS[idx]
		_unbind_skill(previous)
var skill_f_id := Skills.DEFAULT_F:
	set(value):
		if value == skill_f_id: return
		var previous := skill_f_id
		if value.is_empty() or not Skills.valid(value):
			skill_f_id = ""
			_skill_f_code = EMPTY_SKILL_CODE
		else:
			skill_f_id = value
			_skill_f_code = Skills.IDS.find(skill_f_id)
		_unbind_skill(previous)
## Customizable extra hotkeys for Lectern active skills (`rmb` for staves, plus `1`..`4`).
var extra_skills: Dictionary = {"rmb": "", "1": "", "2": "", "3": "", "4": ""}
## Active Fire Ray hold-to-channel slot (`""` when released) and channel flag.
var fire_ray_held_slot := ""
var fire_ray_channeling := false
## True while holding Space during active Fly flight to ascend continuously.
var fly_ascend := false
var roll
var slide
var crouch: Crouch
var bounds := 31.5
## How far behind the newest snapshot a remote body is drawn: 7.2 ticks of the
## 60 Hz clock, plus up to two packet intervals. `PossessionController`'s view
## clock is configured with this same figure, because the tick a peer names with
## a swing has to be the tick it was looking at - and a guest's blade is judged
## against the bodies it drew, so this delay is the whole margin the rewind has.
## Shortening it buys a fifth of a second of drawing and spends the window the
## lag-compensated blade is judged in.
const REPLICA_INTERP_DELAY := 0.12
var interp_delay := REPLICA_INTERP_DELAY
var view_right := Vector3.RIGHT
var health := MAX_HEALTH
var max_health := MAX_HEALTH
@export var one_health_grace_seconds := WarbandContracts.ONE_HEALTH_GRACE_SECONDS
@export var one_health_grace_cooldown_seconds := WarbandContracts.ONE_HEALTH_GRACE_COOLDOWN_SECONDS
var _one_health_grace_left := 0.0
## Belongs to this player across healing, revives and island transitions.
var _one_health_grace_cooldown_left := 0.0
var _hit_serial := 0
var _defense_receipt := 0
var _receipt_defense_time := -1.0
var _hit_feedback: Node
## Host-side freshest aim & release correlation for remote peers.
var latest_aim_point := Vector3.INF
var latest_aim_origin := Vector3.INF
var pending_shot_seq := 0
var floor_pending := false # Host has moved this guest; its new stage is not mounted yet.
var pending_release_aim := Vector3.INF
var pending_release_origin := Vector3.INF
var pending_release_until := 0.0
## Guest-side shot_seq attached to the next locally predicted projectile.
var pending_predicted_shot_seq := 0
var _local_action_until := 0.0
## True once a real local guest camera drives live 60 Hz aim prediction on this body.
var live_aim_predicted := false
var weapon_blood := 0.0
var alive := true
## The arena run this body is fighting, when one is on (`RoguelitePlayer`). Null
## in the campaign: every hook below is a no-op on the wood's own rules.
var roguelite = null:
	set(value):
		if value != roguelite:
			if is_instance_valid(ability): ability.cancel()
			if is_instance_valid(rig): _clear_skills()
			roguelite = value
			_reset_flight()
## True once a run's Speed kit has been written into this body's roll and
## slide, so the campaign's own constants are put back the frame the run ends.
var _movement_tuned := false
## True while a run holds this body: a downed body cannot bleed out and cannot be
## finished, because the run wakes it when the island is cleared. The flag is the
## body's own so the snapshot and the downed clock need no knowledge of the mode.
var roguelite_hold_downed := false
## The admin console's god switch (`F9`). It is a debug door, never a run rule:
## a body the console has marked takes no blow at all - no downing, no bleed, no
## bounds price - on the square and on the island alike, because the switch is
## read here rather than by either mode's own damage path. Static because the
## switch is the operator's, not one body's.
static var god_mode := false
## True while this body stands on the town's own ground. The square is the
## warband's home, so a body knocked down there is never carried off: the bleed
## clock stops killing and starts counting to the moment the town stands it back
## up, and a blow on a body already down cannot finish it. PvP in the market
## square still puts a player on the floor - it just never takes them out of the
## session. `WorldScene` sets this on the frame a body goes down, from where the
## body fell; the arena's own hold outranks it.
var home_ground := false
# Ghost of the Warband: the lifecycle a blow can put this body in. `alive` stays
# true while DOWNED - the body keeps its collision, its model and its claim on
# the slot, and only a finisher or the bleed clock kills it - so every existing
# `alive` check keeps its meaning.
var health_state := WarbandContracts.HealthState.ALIVE
var downed := false
## Seconds spent on the ground; the bleed clock reads this and nothing else.
var downed_seconds := 0.0
## The slot that put this body down, credited if it bleeds out.
var downed_by := -1
## The flight of an arrow that landed on this body's head, named by the shaft
## before its blow and spent by that blow (`note_arrow_headshot`). A campaign
## body only goes down from a blow, so a headshot takes the head on the finisher.
var _head_shot := Vector3.ZERO
## The class of the piece that dealt the blow in flight, named by the striker
## before its contact (`note_strike`) and spent by the blow that lands: a club
## rocks a body that a blade of the same reach only cuts.
var _strike_class := ""
## Where a noted blow would have landed: the guard is tested against the strike
## itself, so a raised guard and a level one are different defences.
var _strike_at := Vector3.INF
## The flight the corpse carries, so a replica throws the same head the host did.
var _sever := Vector3.ZERO
## The head has already left (`SeveredHead`): a replica reads a death off every
## snapshot it receives, and throws the head only once.
var _head_severed := false
## Seconds of standing, unhealed time banked toward the next point of the
## contract's slow regeneration (`HEALTH_REGEN_SECONDS` per point).
var _regen_elapsed := 0.0
var authoritative := false
var is_local := false
## The voice this body speaks with (`VoiceLibrary.VOICES`), and the emitter that
## decides whether it says anything: a grunt on a real blow, the line on a heavy
## one, a word over a kill, and the moans of a body bleeding on the ground.
var voice_id := "player"
var _voice: VoiceEmitter
static var _contact_plane: PlaneMesh
static var _contact_inks: Dictionary = {}
var _mark_style := -2
var _label_hp := -1
var _label_name := ""
## True on the one peer that owns this body over the wire: it integrates its
## own movement immediately and reconciles against the host's acknowledgements.
var predicting := false
var spawn_point := Vector3.ZERO
var move_direction := Vector2.ZERO
var run_requested := false
var jump_requested := false
var air := AirJump.new()
# A guest's key-down goes on one numbered movement frame (and its redundant
# copies), never also on the independent reliable action channel.
var _next_jump := AirJump.Edge.NONE
var _flight_epoch := 0
var _jump_fx_word := -1
var _last_contact_position := Vector3.INF
var _support := KinematicCollision3D.new()
var _ack_air := 0
var _ack_roll := Vector4.ZERO
var stamina := Stamina.MAX
var max_stamina := Stamina.MAX
## Worn trinket kit and its summed modifiers (see `TrinketStats`).
var trinkets: Dictionary = {"off":""}
var trinket_stats: Dictionary = {}
## The procs this body's kit arms, armed at dress time.
## Energy Shield ward: while it runs, `absorb` of every hit is paid from
## stamina at `stamina_scale` times that share instead of from health.
var ward_seconds := 0.0
var ward_absorb := 0.5
var ward_stamina_scale := 2.0
const WARD_IDS := ["energy_shield", "focus", "stone_skin", "ember_ward"]
var _ward_style := 0
var _ward_lives := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var _exhausted := false
var consume_kind := ""
var _consume_elapsed := 0.0
## Each medicine's own readiness, in seconds: the item table authors 9 s for a
## dressing and 12 s for a draught. The two keys are the body's own (`Z`, `V`), so
## the clock lives here with the channel instead of on a bar slot the player had
## to keep for medicine.
var consume_ready := {"bandage": 0.0, "potion": 0.0}
var _heal_remaining := 0.0
var _heal_rate := 0.0
var input_age := 0.0
## The collision a scene configured for this body, kept across death so the
## revive can restore it instead of guessing one kit for every mode.
var _body_layer := -1
var _body_mask := -1
var _label: Label3D
var _contact_mark: MeshInstance3D
var _contact_ray: RayCast3D
var _received_pose := false
var _last_snapshot_tick := -1
var _applied_payload_tick := -1
var _timeline_discontinuity := false
var _gear_bits := -1
## The owning peer's unacknowledged movement frames and the local body it
## integrates them into. Empty for every host-side or remote fighter.
var _prediction = NetReplication.InputRing.new()
## The remote fighter's server states, played back a short delay behind the
## host so uneven packet arrivals render as motion instead of jumps.
## The wire clock, not a timeline of its own: `WarbandBody.apply_snapshot` fills
## in the playout from `interp_delay` on every state it is handed.
var _timeline = NetReplication.body_timeline()
var _predicted_last := false
var _timeline_ready := false
## The frame being stepped. The acknowledgement captures its *end* pose.
var _pending_seq := -1
## Apply the newest owner correction on the physics tick, not in the RPC callback.
var _pending_state: Dictionary = {}
## Client movement frames the authority has received but not simulated yet.
var _input_queue: Array = []
## True when this tick consumed one of them; false leaves the pose untouched.
var _frame_consumed := false
## True once a peer's numbered frames drive this body. Only then does a tick
## with no frame hold the pose: a body this scene drives itself (the host's own
## body or a fixture) has no frame stream and simulates every tick.
var frame_driven := false
var ack_seq := -1
var ack_position := Vector3.ZERO
var ack_velocity := Vector3.ZERO
## The server tick this peer drew the world at when it last acted.
var view_tick := -1
## Measured reconciliation: how far the prediction had drifted at the last
## authoritative packet, and how many corrections/replayed frames it took.
var prediction_drift := 0.0
## How far the rig is drawn from its body after a correction. The simulation
## takes the authoritative pose at once (the acknowledgement compares absolute
## poses, so a partially corrected body re-reports its own glide as drift), and
## this offset is what the eye sees: the model starts where it stood and travels
## to the corrected pose over a few frames.
var _rig_offset := Vector3.ZERO
## Where the model is actually drawn in world space, rate-limited toward
## `global_position + _rig_offset` so no correction can hop it.
var _rig_drawn := Vector3.ZERO
var _rig_drawn_ready := false
## The last sixty-four comparisons of predicted and authoritative end poses.
var history: Array = []
var prediction_corrections := 0
var _last_motion := Vector3.ZERO
var _last_running := false
## A block press the body could not honour on the frame it arrived: a roll it is
## committed to, or a stagger holding the arms. The press is held for this long and
## raised the frame the body is free, so a defensive click is never swallowed by an
## animation the player cannot cancel. Long enough to outlast a dodge roll.
const BLOCK_PRESS_BUFFER := 0.75
var _block_request := Vector3.ZERO
var _block_request_left := 0.0
## Only a held guard resumes after a counter. Releasing it clears the direction.
var _counter_guard := Vector3.ZERO
## A predicted body's own translation only matches the host within this
## tolerance; anything above it is replayed from the authoritative state. A
## standing body still lands within half a walking frame, so the floor absorbs
## the tick of phase rather than half a step.
const RECONCILE_DISTANCE := 0.05
## Every frame of disagreement worth this many frames of the body's own travel
## is phase, not error: the authority names a tick, and a tick either side of
## the client's frame is a legitimate few centimetres. Correcting that would
## yank the body backwards on every packet.
const RECONCILE_SLACK_FRAMES := 2.0
## Ceiling on the smoothed tolerance, so a fast body still corrects a real shove.
const RECONCILE_MAX_DISTANCE := 0.25
## How fast the model closes a correction, in metres per second, and the widest
## offset it will hold. A drag of up to a metre reads as the character stepping
## into place instead of a pop.
const RIG_GLIDE_SPEED := 4.0
const RIG_GLIDE_LIMIT := 2.0
## The most the drawn model may move in one frame. It also has to keep up with a
## walking body, so this is well above a stride and well below a pop.
const RIG_DRAW_STEP := 0.35
## The most the model may trail its body, in metres. Beyond this the offset is
## stale (a death, a revive, a scene hand-off) and is dropped instead of glided.
const RIG_DRAW_LIMIT := 2.5
## Movement frames each packet repeats behind its own. Six frames recover
## 100 ms burst drops over real internet links while staying well under MTU.
const INPUT_REDUNDANCY := 6
## Absorb real-world internet jitter bursts without dropping frames; the host
## drains excess backlog smoothly when depth reaches 6+.
const INPUT_QUEUE_LIMIT := 12
var _floor_query := PhysicsRayQueryParameters3D.new()
## Prints a bloody trail when this body walks out of a death pool.
var _bloody_feet := BloodyFeet.new()
## The boots: one emitter per body, driven by the same foot plant the trail reads.
var _footsteps := FootstepsScript.new()
## The blood this body leaves on the ground while it is down. Built with the body
## and parked until it falls, so a fight never allocates one.
var _bleed_drip: BleedDrip
## Warthog recoil jet-momentum & near-zero gravity gunship timers.
var recoil_air_left := 0.0
var low_gravity_left := 0.0
var _recoil_liftoff := false

func _ready() -> void:
	set_meta("ironwood_player", true)
	collision_layer = 4
	# Fighters do not hard-collide with each other. A gentle authoritative
	# separation keeps bodies from stacking while allowing a close measure.
	collision_mask = 1
	floor_snap_length = 0.5
	if is_boy:
		max_slides = 2
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.3
	capsule.height = 1.8
	var collider := CollisionShape3D.new()
	collider.position.y = 0.9
	collider.shape = capsule
	add_child(collider)
	crouch = Crouch.new(self, collider)
	rig = Archer.new()
	rig.player_hands = true
	rig.off_weapon_active = false
	rig.appearance = appearance
	if is_boy:
		rig.sparse_props = true
		rig.minion_lod = true
		rig.view_paced = true
		rig.set_pose_stride(2)
	add_child(rig)
	_floor_query.collision_mask = 1
	if not is_boy:
		rig.set_ground_sampler(_floor_height)
	combat = Combat.new()
	add_child(combat)
	combat.setup(rig,position + Vector3(0,1.2,-20))
	combat.shot.connect(func(origin: Vector3,direction: Vector3,speed: float,charge: float):
		if authoritative and alive:
			fired.emit(slot,origin,direction,speed,charge))
	combat.thrown.connect(func(origin: Vector3,direction: Vector3,speed: float,charge: float,weapon_name: String,weapon_index: int,_secondary: bool):
		if authoritative and alive:
			thrown_weapon.emit(slot,origin,direction,speed,charge,weapon_name,weapon_index))
	combat.actor = self
	combat.target_mask = 4
	combat.source_id = slot
	combat.damage_enabled = false
	ability = AbilityRunner.new()
	add_child(ability)
	ability.setup(self,rig,combat,WALK_SPEED)
	ability.finished.connect(_finish_counter_guard)
	combat.weapon_attack = resolve_weapon_attack
	# A wire kit (or a mid-match paperdoll change) lands on the rig; the body
	# follows it into its maxima and its stagger resistance.
	rig.loadout_changed.connect(_sync_trinket_limits)
	rig.loadout_changed.connect(_clear_ember_edge)
	roll = DodgeRoll.new()
	add_child(roll)
	slide = RunningSlide.new()
	add_child(slide)
	slide.setup_contacts(collider)
	_build_body_marks()
	# Built and parked with the body: the drop carries its own drip, and no scene
	# has to know that it does.
	_bleed_drip = BleedDrip.new()
	_bleed_drip.name = "BleedDrip"
	add_child(_bleed_drip)
	# The voice is built here and pointed at `voice_id`, which a scene may change
	# before the body makes its first noise. `is_local` is read every frame, not
	# here: the scene seats the body's flags after it is in the tree.
	_voice = VoiceEmitterScript.create(voice_id, self, false, 3907 + slot)

func configure(owner_id: int, player_name: String, spawn: Vector3) -> void:
	peer_id = owner_id
	display_name = player_name
	spawn_point = spawn
	combat.damage_enabled = authoritative
	revive()

## Everything the frame stream owns, back to a blank slate. A body changes hands -
## a soul leaves it and another is seated - and the sequence numbers, the queue and
## the prediction ring all belong to the owner that left. Two machines need
## not start their counters anywhere near one another.
func reset_network_frames() -> void:
	_reset_flight()
	# A released body must not finish the old soul's damaging slide.
	if slide != null:
		slide.reset()
	_prediction.clear()
	_pending_seq = -1
	_pending_state = {}
	_predicted_last = false
	_timeline_ready = false
	ack_seq = -1
	ack_position = position
	ack_velocity = velocity
	_input_queue.clear()
	_frame_consumed = false
	frame_driven = false
	view_tick = -1

func _reset_flight() -> void:
	air.reset()
	_last_contact_position = Vector3.INF
	jump_requested = false
	_next_jump = AirJump.Edge.NONE
	recoil_air_left = 0.0
	low_gravity_left = 0.0
	_recoil_liftoff = false
	if roll != null:
		roll.reset()
	if authoritative:
		_flight_epoch += 1

func _flight_word() -> int:
	return (_flight_epoch << 8) | air.pack()

func _move_flight() -> void:
	# CharacterBody caches its previous floor inside move_and_slide(). After
	# restoring an airborne ACK that cached floor may belong to a later tick:
	# don't let its half-metre slope snap invent a landing below the capsule.
	var snap := floor_snap_length
	if _recoil_liftoff or (not air.grounded and is_on_floor()):
		floor_snap_length = 0.0
	_recoil_liftoff = false
	if is_boy and is_on_floor() and not roll.active:
		if ((Engine.get_physics_frames() + get_instance_id()) & 1) == 0:
			velocity.x *= 2.0
			velocity.z *= 2.0
			move_and_slide()
			velocity.x *= 0.5
			velocity.z *= 0.5
	else:
		move_and_slide()
	floor_snap_length = snap
	if authoritative:
		combat.after_strike_move(air.strike_flight, not air.grounded and is_on_floor())
	air.after_move(is_on_floor())
	_last_contact_position = position

## One sequence belongs to the whole nock. The rig emits each shaft
## synchronously; split/proc extras do not consume another prediction.
func tag_released_arrow(arrow) -> void:
	if pending_shot_seq <= 0:
		return
	arrow.shot_seq = pending_shot_seq
	arrow.shot_index = rig.release_index
	arrow.shooter_peer = peer_id
	if rig.release_index + 1 == rig.release_count:
		pending_shot_seq = 0

## A relocation keeps the same owner, but neither side can replay the old
## ground's movement, release aim or unacknowledged jump on the new ground.
func reset_field_motion() -> void:
	_clear_skills()
	reset_stance()
	velocity = Vector3.ZERO
	reset_network_frames()
	frame_driven = authoritative and not is_local
	pending_shot_seq = 0
	pending_release_until = 0.0
	latest_aim_point = Vector3.INF
	_block_request_left = 0.0

func set_floor_pending(waiting: bool) -> void:
	if floor_pending == waiting:
		return
	floor_pending = waiting
	if waiting:
		_store_body_collision()
		reset_field_motion()
	elif alive:
		_restore_body_collision()
		input_age = 0.0

func refill_stamina() -> void:
	stamina = max_stamina
	_exhausted = false

## Stand the body up fresh at its spawn point: full pools, no stance and no
## prediction history. `configure()` calls it, and so does a fixture that reuses
## a body.
func revive() -> void:
	position = spawn_point + Vector3(0,0.08,0)
	rig.cut_locomotion()
	_timeline.reset_to(position)
	_timeline_ready = false
	_predicted_last = false
	reset_network_frames()
	_rig_offset = Vector3.ZERO
	_rig_drawn = position
	_rig_drawn_ready = false
	_received_pose = false
	_last_snapshot_tick = -1
	remove_meta(&"receipt_hp_tick")
	velocity = Vector3.ZERO
	move_direction = Vector2.ZERO
	run_requested = false
	jump_requested = false
	input_age = 0.0
	_block_request_left = 0.0
	reset_stance()
	health = max_health
	_regen_elapsed = 0.0
	_one_health_grace_left = 0.0
	weapon_blood = 0.0
	refill_stamina()
	ward_seconds = 0.0
	_ward_lives.fill(0.0)
	rig.set_ward(false)
	_clear_skills()
	ability.reset()
	consume_kind = ""
	_consume_elapsed = 0.0
	_heal_remaining = 0.0
	_heal_rate = 0.0
	alive = true
	health_state = WarbandContracts.HealthState.ALIVE
	downed = false
	downed_seconds = 0.0
	downed_by = -1
	# The rig stands up and stops bleeding here exactly as it does on a revive.
	_clear_downed_state()
	combat.stop()
	combat.clear_camera_ray()
	# The blow that killed this body also staggered it, and a dead body never
	# drains that clock: a revived ranger would stand there for the rest of the
	# killing blow's stagger, refusing every left click.
	combat.stagger_time = 0.0
	roll.reset()
	rig.set_hit_react(0.0)
	rig.set_roll(-1.0,Vector3.FORWARD)
	combat.attack_progress = 1.0
	combat.left_melee_progress = 1.0
	combat.right_melee_progress = 1.0
	combat.melee_progress = 1.0
	rig.reset_attack_state()
	rig._sync_primary_hand()
	rig.global_rotation.y = atan2(spawn_point.x,spawn_point.z)
	combat.aim_point = Vector3(0,1.2,0)
	_restore_body_collision()
	rig.visible = true

## Restore roster state after configure(), without replaying a fall, wound or death.
func restore_vitals(record: Dictionary) -> void:
	clear_hostile_status()
	max_health = float(record.max_health)
	health = float(record.health)
	health_state = int(record.state) as WarbandContracts.HealthState
	alive = health_state != WarbandContracts.HealthState.DEAD
	downed = health_state == WarbandContracts.HealthState.DOWNED
	downed_seconds = float(record.downed_seconds)
	if downed:
		_begin_downed_state()
		_tick_downed_presentation(0.0)
	elif not alive:
		_store_body_collision()
		_hold_corpse()

## A dying body keeps the collision its scene configured, because a revive has
## to put it back.
func _store_body_collision() -> void:
	_body_layer = collision_layer
	_body_mask = collision_mask
	collision_layer = 0
	collision_mask = 0

func _restore_body_collision() -> void:
	# The collision the scene configured, or the body's own kit (layer 4, world
	# mask) when nothing was stored.
	collision_layer = _body_layer if _body_layer >= 0 else 4
	collision_mask = _body_mask if _body_mask >= 0 else 1

## Drops the rig into the prone drag pose and starts the drip. The state machine
## stays in this file; what runs here is only the body's own presentation of it,
## and every path into DOWNED calls it - the blow on the host, a replicated body
## reading the flag off the wire - so a body on the ground always looks like one.
func _begin_downed_state() -> void:
	if is_instance_valid(rig):
		# A downed body drags, it does not walk: the rig keeps whatever walk it
		# was in when the blow landed and keeps cycling its legs under the lie.
		# The crawl moves the body through its capsule itself, so this body's own
		# locomotion is what has to be zeroed here.
		rig.set_locomotion(Vector3.ZERO,true)
		rig.blood_loss = 0.0
		rig.set_downed(true)
	if _bleed_drip != null:
		_bleed_drip.attach(self)

## Puts the rig back on its feet and stops the drip. Shared by the spawn reset,
## the revive and the death, so no path can clear `downed` while leaving the
## prone pose - or a bleeding body - behind.
func _clear_downed_state() -> void:
	if is_instance_valid(rig):
		rig.set_downed(false)
		rig.blood_loss = 0.0
	if _bleed_drip != null:
		_bleed_drip.detach()

## The corpse: the rig stays where it fell, prone and spent, with the drip off.
## Shared by the death and by a replica reading a death off the wire, so a body
## that died on the host lies in the same pose on every screen watching it.
func _hold_corpse() -> void:
	if is_instance_valid(rig):
		rig.visible = true
		# The lie, held still: a corpse that kept the downed body's arm-over-arm
		# pull would read as a body still trying to crawl.
		rig.set_corpse(true)
		rig.blood_loss = 1.0
	if _bleed_drip != null:
		_bleed_drip.detach()

## How long this body has lain on the ground, as a 0..1 share of the bleed clock.
## The rig carries it so the drip (and anything later) reads the same number the
## clock that kills the body runs on.
func _tick_downed_presentation(delta: float) -> void:
	if not downed:
		return
	# Only the authority runs the bleed clock, because only it can kill the body.
	# A replica reads how long it has been lying here locally, so a remote body's
	# drip quickens too; nothing in this function decides a death.
	if not authoritative:
		downed_seconds = minf(downed_seconds + maxf(delta, 0.0), WarbandContracts.DOWNED_BLEED_SECONDS)
	if is_instance_valid(rig):
		rig.blood_loss = DownedRules.bleed_fraction(downed_seconds)

## Ghost of the Warband: a blow overkilled by at most 10% knocks this body down
## instead of killing it.
##
## The body keeps its collision and its model on purpose: it is still an
## obstacle, still finishable and still the thing a human walks over to pick up.
## What stops is intent - no swing in flight, no ability, no guard, no walk - and
## the bleed clock starts. Nothing here touches `alive`, so the snapshot and every
## existing "is this body there" check are unchanged.
func enter_downed(source_id: int = -1) -> void:
	if downed or not alive:
		return
	health = 0.0
	_one_health_grace_left = 0.0
	_reset_flight()
	downed = true
	health_state = WarbandContracts.HealthState.DOWNED
	downed_seconds = 0.0
	downed_by = source_id
	# A body on the ground is on the bleed clock, not the regen clock: the time
	# it spent standing before the blow buys nothing toward standing back up.
	_regen_elapsed = 0.0
	velocity = Vector3.ZERO
	move_direction = Vector2.ZERO
	run_requested = false
	jump_requested = false
	ability.reset()
	_clear_skills()
	roll.reset()
	slide.reset()
	# A knocked-down fighter is not mid-swing and not staggered: the stance reset
	# clears the attack progress, the guard and the flinch in one place.
	combat.stagger_time = 0.0
	reset_stance()
	_restore_body_collision()
	_reset_rig_glide()
	rig.visible = true
	_begin_downed_state()
	# The blow that puts a body down is the body's own: the first moan, then the
	# bleed clock's ragged ones (`VoiceEmitter.tick`).
	if _voice != null:
		_voice.downed()
	downed_started.emit(slot)

## Stand back up with the contract's share of max health. A corpse stays down.
func revive_from_downed(fraction: float = WarbandContracts.REVIVE_HEALTH_FRACTION) -> void:
	if not downed or not alive:
		return
	_reset_flight()
	downed = false
	downed_seconds = 0.0
	downed_by = -1
	# The town's hold is about where the body *fell*: once it is back on its feet
	# the ground is read again on the next fall.
	home_ground = false
	health_state = WarbandContracts.HealthState.ALIVE
	health = DownedRules.revive_health(max_health, fraction)
	_regen_elapsed = 0.0
	velocity = Vector3.ZERO
	combat.stagger_time = 0.0
	reset_stance()
	roll.reset()
	# The blow that put this body down also set its flinch; a fighter standing up
	# into a full-length stagger would refuse every input for a second.
	rig.set_hit_react(0.0)
	_restore_body_collision()
	_reset_rig_glide()
	rig.visible = true
	_clear_downed_state()
	if _voice != null:
		_voice.stood_up()
	downed_ended.emit(slot)

## A hostile this body put down: a line about it, if it feels like one. Called by
## the mob's own death through `Voice.kill_quip`, which is the only record a kill
## leaves behind - the mob names its killer by instance id. The roll, the cooldown
## and the choice of take are the emitter's (`VoiceLibrary.VOICES.player.kill`).
func voice_kill_quip() -> void:
	if _voice == null or not (is_local or authoritative):
		return
	_voice.killed()


## Ghost of the Warband: one frame of the downed crawl, moved through the body's
## own capsule so a wall, tree or crate stops it instead of being ghosted
## through. Never moves a body that is not downed.
func crawl_step(point: Vector3, speed: float, delta: float) -> void:
	if not downed or not alive:
		return
	var travel := Vector3(point.x - position.x, 0.0, point.z - position.z)
	var distance := travel.length()
	var step_length := minf(distance, maxf(speed, 0.0) * maxf(delta, 0.0))
	if step_length <= 0.0:
		velocity.x = 0.0
		velocity.z = 0.0
		return
	if not is_on_floor():
		# A newly placed body has no cached floor yet. A real floor snap
		# establishes support; it cannot drag a falling body across a gap.
		if velocity.y < 0.0:
			return
		apply_floor_snap()
		if not is_on_floor():
			return
	travel = travel / distance * step_length
	# `move_and_slide` advances by `velocity * delta`, so the velocity that
	# produces exactly this frame's step is the step over the frame's delta.
	velocity.x = travel.x / maxf(delta, 0.0001)
	velocity.z = travel.z / maxf(delta, 0.0001)
	velocity.y = 0.0
	move_and_slide()
	position.x = clampf(position.x, -bounds, bounds)
	position.z = clampf(position.z, -bounds, bounds)

## The one death path: the corpse and the kill credit. A finisher, the bleed
## clock and a lethal blow all land here, so a body that dies is a body that died
## the same way whatever put it down.
func _die(source_id: int, severed := Vector3.ZERO, damage := 0.0) -> void:
	HitFeedback.stop(self)
	health = 0.0
	_one_health_grace_left = 0.0
	_reset_flight()
	alive = false
	downed = false
	downed_seconds = 0.0
	_regen_elapsed = 0.0
	health_state = WarbandContracts.HealthState.DEAD
	combat.stop()
	_clear_skills()
	reset_stance()
	roll.reset()
	_store_body_collision()
	_reset_rig_glide()
	# An arrow in the head is spent on the head: it leaves before the corpse is
	# laid out, so the piece is cut from the pose the body died in.
	_sever = severed
	_head_severed = _sever == Vector3.ZERO or _throw_head(damage)
	# The drip stops on the frame the body dies, and the body keeps the ground:
	# its model stays in the lie it fell in, so a corpse is a thing you walk past
	# rather than a body that winked out of the world.
	_hold_corpse()
	if _voice != null:
		_voice.stood_up()
	killed.emit(slot, source_id)


## An arrow that lands on this body's head names its flight here before its blow,
## so the blow that finishes it can take the head off with the shaft still in it.
func note_arrow_headshot(velocity: Vector3, _amount: float) -> void:
	if alive:
		_head_shot = velocity


## The class of the piece behind a blow, named by the striker before its contact
## (`Combat` names the hand it swung with) and spent by the blow that resolves it:
## a blunt head staggers for far more of the roll than its damage alone earns.
## `at` is where the blow would land, which is what a raised guard is tested
## against (`Combat.resolve_melee_defense`); `INF` means the caller did not say.
func note_strike(weapon_class: String, at: Vector3 = Vector3.INF) -> void:
	if authoritative and alive:
		_strike_class = weapon_class
		_strike_at = at


## Throws this body's head off once. Returns true when there is no head left to
## throw, so a replica that reads the same death again does nothing.
func _throw_head(damage: float) -> bool:
	if _head_severed:
		return true
	if _sever == Vector3.ZERO or not is_instance_valid(rig):
		return true
	return SeveredHead.sever(rig, _sever, maxf(damage, 12.0)) != null

func resolve_weapon_attack(seconds: float, charge: float) -> bool:
	return ability.resolve_attack(seconds, charge)

func press_jump(roll_requested: bool) -> void:
	if skill_effects.root_left > 0.0 or skill_effects.fly_left > 0.0 or skill_effects.grapple.active: return
	if not alive or downed or _using_medicine() or combat.stagger_time > 0.0:
		return
	# A stage hand-off can move the root between two moves. CharacterBody's
	# contact flag still describes the old ground until the next collision.
	if air.grounded and not position.is_equal_approx(_last_contact_position):
		if not test_move(global_transform, Vector3.DOWN * 0.02, _support) \
				or _support.get_normal().dot(up_direction) < cos(floor_max_angle):
			air.reset()
	_sync_air_capacity()
	if not air.can_jump() or (air.grounded and roll.active) or roll.takeoff_pending:
		return
	if not crouch.prepare_jump():
		return
	combat.stop_for_airborne()
	_arm_takeoff(roll_requested, move_direction, -rig.global_basis.z)
	slide.reset()
	rig.set_slide(-1.0,Vector3.FORWARD)
	if roll.active:
		# The roll drops a draw or guard, not a swing or an ongoing spell.
		combat.stop_for_action(true)

func _sync_air_capacity() -> void:
	if authoritative:
		var bonus := int(roguelite_movement().get("air_jumps", 0)) if roguelite != null else 0
		air.set_bonus_jumps(bonus)

func _arm_takeoff(roll_requested: bool, motion: Vector2, facing: Vector3) -> void:
	if not air.can_jump():
		return
	if air.grounded and roll_requested:
		if not roll.active:
			roll.reset()
			roll.press_jump(Vector3(motion.x, 0, motion.y), facing, air.grounded, true)
		jump_requested = false
	elif not (air.grounded and roll.active):
		# The ground flip carries its original takeoff. A distinct paid kick
		# can open the tucked body early; neither press buys a second roll.
		if roll.active:
			roll.reset()
		jump_requested = true

func set_block(pressed: bool, forward: Vector3) -> void:
	if (not authoritative and not predicting) or not alive or downed:
		return
	if pressed:
		# No wind, no guard: an empty pool cannot hold a blade up, so the player
		# waits for it to knit back instead of leaning on a free defence.
		if stamina < Stamina.GUARD_MIN:
			return
		if ability.shield_counter:
			_counter_guard = forward
			return
		# The guard is the reflex action and takes the hands from whatever they were
		# doing; a press the body cannot honour yet is held rather than discarded
		# (`_flush_block_request`).
		_block_request = forward
		_block_request_left = BLOCK_PRESS_BUFFER
		if combat.start_block(forward,true):
			_block_request_left = 0.0
	else:
		_counter_guard = Vector3.ZERO
		_block_request_left = 0.0
		combat.stop_block()

## Spend a held block press the moment the body can take it. A roll and a stagger
## are the two states a guard cannot interrupt, so the press waits for them; an
## action the player chose *after* the press (a cut, a throw, a skill, a drink)
## owns the hands instead, and the press is spent rather than stealing it back.
func _flush_block_request(delta: float) -> void:
	if _block_request_left <= 0.0:
		return
	_block_request_left = maxf(0.0,_block_request_left-delta)
	if combat.blocking or _block_request_left <= 0.0:
		_block_request_left = 0.0
		return
	if not rig.can_guard() or stamina < Stamina.GUARD_MIN:
		_block_request_left = 0.0
		return
	if combat.stagger_time > 0.0 or rig._roll_progress >= 0.0:
		return
	if not rig.hands_ready_for_action():
		_block_request_left = 0.0
		return
	if combat.start_block(_block_request,true):
		_block_request_left = 0.0

## The striker behind the blow or the shaft about to land, named first - the same
## call a mob gets from every blade and missile (`arrow.gd`, `combat.gd`), and the
## one the scenes' blow handlers make before `receive_melee`. The body keeps
## nothing; `struck_by` hands the striker on.
func note_attacker(attacker: Node3D) -> void:
	if is_instance_valid(attacker) and attacker != self:
		struck_by.emit(attacker)

## Ranged guard follows the incoming flight, not the shooter's current position.
## No melee parry or blade-pair roll can turn a missile.
func block_ranged(incoming: Vector3, source_id: int, attacker: Node3D, at: Vector3) -> bool:
	if not authoritative or floor_pending or not alive or downed or source_id == slot or stamina <= 0.0 \
			or not combat.blocking or not rig.shield_equipped or rig.is_melee() or rig._roll_progress >= 0.0:
		return false
	if -incoming.normalized().dot(combat.block_normal) < cos(Combat.SHIELD_BLOCK_HALF_ANGLE):
		return false
	_pay_guard(incoming)
	_confirm_defense(false)
	note_attacker(attacker)
	Sfx.shaft_contact(at, false, rig.active_shield)
	CombatReceipts.record_defense(at, CombatReceipts.DefenseKind.BLOCK, "", slot, source_id)
	_on_shield_block(attacker)
	return true

func receive_ranged(amount: float, source_id: int, headshot: bool, incoming: Vector3) -> void:
	take_damage(amount, source_id, headshot, true, "", incoming)

## A counter borrows the guard hand for the authored clip. A missed roll leaves
## the original guard alone; a lowered-shield intercept never raises one.
func _on_shield_block(attacker: Node3D = null) -> void:
	var block_run = bonus_run()
	if not is_boy and block_run != null and block_run.has_method("on_shield_block"):
		block_run.on_shield_block(attacker)
	var guard: Vector3 = combat.block_normal if combat.blocking else Vector3.ZERO
	if ability.resolve_shield_block() and not guard.is_zero_approx():
		if stamina > 0.0:
			_counter_guard = guard
		else:
			guard_broken.emit(slot)
			CombatReceipts.record_defense(global_position + Vector3.UP * 1.2,
				CombatReceipts.DefenseKind.GUARD_BROKEN, "", slot)

func _finish_counter_guard(_id: String) -> void:
	if _counter_guard.is_zero_approx(): return
	var guard := _counter_guard
	_counter_guard = Vector3.ZERO
	if ability.finished_normally and alive and not downed and rig.shield_equipped \
			and stamina > 0.0 and input_age <= 1.10:
		combat.start_block(guard)

func _confirm_defense(parried: bool) -> void:
	# The upper bits count confirmations. The low bit identifies the latest
	# one, even if a block and a parry both landed between two snapshots.
	_defense_receipt = ((_defense_receipt & ~1) + 2) | int(parried)
	defense_confirmed.emit(parried)


func note_defense_receipt(parried: bool) -> void:
	_receipt_defense_time = Time.get_ticks_msec() * 0.001
	defense_confirmed.emit(parried)

func _pay_guard(push: Vector3) -> void:
	stamina = maxf(0.0, stamina - combat.block_stamina_cost())
	push.y = 0.0
	if push.length_squared() > 0.000001:
		push = push.normalized() * Combat.BLOCK_PUSH_SPEED
		velocity.x = push.x
		velocity.z = push.z

func receive_melee(amount: float, source_id: int, attacker_position: Vector3, headshot: bool = false,
		react: bool = true) -> int:
	DamageNumbers.begin_hit(self)
	# The note is this blow's alone: it is spent here whether the blow lands, is
	# turned, or never resolves at all, so it can never reach a later hit.
	var strike := _strike_class
	var strike_at := _strike_at
	_strike_class = ""
	_strike_at = Vector3.INF
	if not authoritative or floor_pending or not alive or source_id == slot:
		return Combat.DEFENSE_NONE
	if downed:
		# Ghost of the Warband: a body on the ground cannot guard, so the blow is
		# not a defence roll at all. `take_damage` owns the downed rule and turns
		# it into the contract's finisher check - a heavy strike ends the body, a
		# light one is shrugged off.
		take_damage(amount,source_id,headshot,false,strike)
		return Combat.DEFENSE_NONE
	var outcome: int = combat.resolve_melee_defense(attacker_position,strike_at)
	if outcome == Combat.DEFENSE_PARRY:
		if amount > 0.0: _confirm_defense(true)
		return outcome
	if outcome == Combat.DEFENSE_BLOCK or outcome == Combat.DEFENSE_WEAK_BLOCK:
		# A stopped blow is paid for in wind and in ground, never in guard: the
		# arm stays exactly where the player put it, so a crowd is held off by the
		# held blade instead of by clicking the same button again between blows.
		# The pool is the whole price, and `_resolve_motion` is what takes the arm
		# down when it runs dry. A shield is now the same rule as a blade - it
		# simply costs less.
		if rig.weapon != "dual" or combat.blocking:
			_pay_guard(global_position - attacker_position)
		if outcome == Combat.DEFENSE_BLOCK:
			if amount > 0.0: _confirm_defense(false)
			if rig.shield_equipped: _on_shield_block()
		else:
			# The raised dagger absorbs the impact: half damage, and the attacker's
			# swing continues. A turned blow rolls no stagger, blunt or not.
			take_damage(amount * Combat.WEAK_BLOCK_DAMAGE_SCALE,source_id,headshot,false,strike)
		return outcome
	take_damage(amount,source_id,headshot,react,strike,global_position - attacker_position)
	return Combat.DEFENSE_NONE

func clash_bounce(direction: Vector3) -> void:
	if not authoritative:
		return
	var planar := Vector3(direction.x,0.0,direction.z)
	if planar.length_squared() > 0.000001:
		planar = planar.normalized()
		velocity.x = planar.x * Combat.CLASH_BOUNCE_SPEED
		velocity.z = planar.z * Combat.CLASH_BOUNCE_SPEED

func stagger(seconds: float) -> void:
	if not authoritative or floor_pending:
		return
	combat.stagger(seconds)
	rig.set_hit_react(seconds)
	velocity.x = 0.0
	velocity.z = 0.0

func apply_hostile_status(id: String, seconds: float, magnitude: float, source_id: int) -> void:
	if not floor_pending:
		afflictions.apply(self, id, seconds, magnitude, source_id)

func clear_hostile_status() -> void:
	if afflictions.petrify_left > 0.0 and is_instance_valid(combat):
		combat.stagger_time = 0.0
		if is_instance_valid(rig): rig.set_hit_react(0.0)
	afflictions.clear()

## Host-authoritative blink used by the dagger backstab. The body appears at
## `point` facing `yaw` on the same simulation tick; the interpolation buffer
## is emptied so a remote peer snaps to the new pose instead of sliding there.
func teleport_to(point: Vector3, yaw: float) -> void:
	if not authoritative:
		return
	slide.reset()
	global_position = point
	velocity = Vector3.ZERO
	_timeline.reset_to(point,Vector3.ZERO,yaw)
	if is_instance_valid(rig):
		rig.cut_locomotion()
		rig.global_basis = Basis(Vector3.UP, yaw)


## The wheel while a draw is open: pinch another shaft onto the string (`+1`),
## or put one back (`-1`). The rig owns the count and the fan; the body only
## refuses a hand that is not on a bow, a dead body and a downed one.
func stack_nock(delta: int) -> int:
	if not alive or downed or not is_instance_valid(rig) or not rig.has_method("stack_nock"):
		return 0
	return int(rig.stack_nock(delta))


## The blades thrown into this body, newest last: `{piece, node}`. A thrown
## piece sticks where it landed and is the thrower's to pull back out, which is
## how an axe thrown in a fight comes home (`take_lodged`, bound to K).
const LODGED_LIMIT := 4
var _lodged: Array[Dictionary] = []


## Take a blade into the body. The projectile stops flying where it struck and
## becomes the body's, so `queue_free` on a spent missile never eats it. Answers
## whether the piece stuck.
func lodge_weapon(missile: Node3D, piece_id: String) -> bool:
	if not is_instance_valid(missile) or piece_id.is_empty():
		return false
	if not authoritative or not alive or _lodged.size() >= LODGED_LIMIT:
		return false
	if missile.has_method("claim_lodged_copy") and not missile.claim_lodged_copy(self):
		return false
	if missile is Node:
		missile.set("lodged", true)
		missile.set_physics_process(false)
		# The blade stays exactly where it struck: the node is re-parented to the
		# body, so its world pose is captured and re-applied, or it would jump by
		# the body's own offset the moment it stopped being the world's child.
		var pose := missile.global_transform
		var parent := missile.get_parent()
		if parent != null:
			parent.remove_child(missile)
		add_child(missile)
		missile.global_transform = pose
	_lodged.append({"piece": piece_id, "node": missile})
	return true


## The pieces still in the body, oldest first.
func lodged_pieces() -> Array[String]:
	var out: Array[String] = []
	for entry in _lodged:
		out.append(str(entry.get("piece", "")))
	return out


## Pull one blade back out and answer the catalog id it was. `index` -1 takes
## the newest. An empty answer means there was nothing in the body.
func take_lodged(index: int = -1) -> String:
	if _lodged.is_empty():
		return ""
	var at := clampi(index if index >= 0 else _lodged.size() - 1, 0, _lodged.size() - 1)
	var entry: Dictionary = _lodged[at]
	_lodged.remove_at(at)
	var node: Variant = entry.get("node")
	if is_instance_valid(node):
		(node as Node).queue_free()
	return str(entry.get("piece", ""))

func clear_lodged() -> void:
	while not _lodged.is_empty(): take_lodged()


func set_crouch(requested: bool) -> void:
	if not requested:
		slide.reset()
		rig.set_slide(-1.0,Vector3.FORWARD)
	if not alive or downed or not is_on_floor() or roll.active:
		return
	if requested and ability.locks_actions():
		return
	if requested and not crouch.crouch_requested:
		var sprinting: bool = _last_running and run_requested and not jump_requested \
			and not _exhausted and stamina > 1 and move_direction.length_squared() > 0.01
		slide.try_start(self, crouch, sprinting, roll.active)
	crouch.crouch_requested = requested

func reset_stance() -> void:
	clear_hostile_status()
	consume_kind = ""
	_consume_elapsed = 0.0
	_heal_remaining = 0.0
	_heal_rate = 0.0
	combat.stop()
	combat.left_melee_progress = 1.0
	combat.right_melee_progress = 1.0
	combat.melee_progress = 1.0
	rig._clear_melee()
	rig._sync_primary_hand()
	crouch.reset()
	slide.reset()
	rig.strafing = false
	rig.set_hit_react(0.0)
	view_right = Vector3.RIGHT
	jump_requested = false
	move_direction = Vector2.ZERO
	run_requested = false
	rig.set_crouch(0.0)
	rig.set_slide(-1.0,Vector3.FORWARD)

## The point other bodies aim at, and the point this body's own wounds open. It
## rides the body's own height, so a mob reaches for the chest that is actually
## there instead of a height only the tallest man has.
func get_aim_position() -> Vector3:
	return global_position + Vector3(0,1.2 * body_scale(),0)

## This body's height as a fraction of the authored rig. Presentation only: the
## capsule, health pool, reach and speed are independent of appearance.
func body_scale() -> float:
	return clampf(float(appearance.get("height", 1.0)), 0.80, 1.20)

func head_hitbox_center() -> Vector3:
	return rig.head_hitbox_center() if is_instance_valid(rig) else global_position

func head_hit_profile() -> Vector2:
	return rig.head_hit_profile() if is_instance_valid(rig) else Vector2.ZERO

func get_display_name() -> String:
	return display_name

func note_weapon_blood(amount: float) -> void:
	# Host-side tally replicated in snapshots so clients can coat the weapon
	# they render for this fighter. Purely cosmetic.
	weapon_blood += maxf(amount, 0.0)

## Apply a seat's worn trinket kit. Recomputes the maxima and clamps the live
## pools so a mid-match ring change cannot leave an over-full bar.
func apply_trinkets(kit: Dictionary) -> void:
	if is_instance_valid(rig):
		rig.apply_trinkets(kit)
	_sync_trinket_limits()

## A blow this body's own hand just landed, named by `Combat` at the one moment
## the attacker exists in the same call as the victim. The necklace's attack-side
## procs (`Trigger.HIT`) roll from here and nowhere else.
## Authoritative RunPlayer whose gear, Lectern passives, and bonuses apply to
## this body: the body's own `roguelite` for players, or the summoner's
## `roguelite` for "The Boys" exact copies (without transferring ownership or
## player hotbar cooldowns).
func bonus_run():
	if is_instance_valid(roguelite):
		return roguelite
	if is_boy and is_instance_valid(get_parent()):
		var owner_actor = get_parent().get("caster")
		if is_instance_valid(owner_actor) and is_instance_valid(owner_actor.get("roguelite")):
			return owner_actor.roguelite
	return null


func note_attack_landed(target: Node3D, hand: String,
		landed: float, crit: bool, event: int, at: Vector3 = Vector3.INF,
		contact_bonus: float = 0.0, element := Elements.PHYSICAL, fire_share := 0.0) -> void:
	# Only the body that owns its own simulation deals damage at all, so only it
	# may roll an attack-side proc: a replica rolling its own die would lay a
	# second poison on a body the host already poisoned.
	if not authoritative or not alive:
		return
	if target == null or not is_instance_valid(target):
		return
	if contact_bonus > 0.0 and landed > 0.0:
		ember_edge.splash(self, target, at, contact_bonus, landed * fire_share)
	if target.has_method("receive_training_hit"):
		return
	# The arena's on-melee-hit chain: the same landed blow, a second consumer.
	var run = bonus_run()
	if run != null:
		run.melee_hit(target, hand, landed, crit, event, element, fire_share, self)
	elif practice_elements != null and target.has_meta(&"admin_practice"):
		var staff_physical: bool = element == Elements.PHYSICAL and is_instance_valid(rig) and rig.staff_active
		if not staff_physical:
			practice_elements.apply(target, element, landed * (1.0 - fire_share), slot)
		if fire_share > 0.0: practice_elements.apply(target, Elements.FIRE, landed * fire_share, slot)


func skill_for(secondary := false) -> String:
	return skill_f_id if secondary else skill_id


func skill_for_slot(slot_key: String) -> String:
	match slot_key:
		"f": return skill_id
		"g": return skill_f_id
		"rmb":
			var bound := str(extra_skills.get("rmb", ""))
			if not bound.is_empty():
				return bound
			if is_instance_valid(rig) and rig.staff_active:
				return AbilityRules.staff_cast(rig)
			return ""
		_:
			return str(extra_skills.get(slot_key, ""))


## Single authoritative entry point for casting a staff's primary (RMB) spell.
## Returns true when this body currently holds a staff that can cast on Right Click
## (either via an unlocked skill bound to `rmb` or a higher-tier staff's native spell).
func has_staff_cast() -> bool:
	if not is_instance_valid(rig) or not rig.staff_active:
		return false
	return not skill_for_slot("rmb").is_empty() or not AbilityRules.staff_cast(rig).is_empty()


## Shared by human players (tap & held RMB) and The Boys so clones can never
## diverge from the caster's equipped staff, starter pick, or Lectern RMB binding.
func cast_staff_primary(world_node: Node3D, aim: Vector3) -> bool:
	if not is_instance_valid(rig) or not rig.staff_active:
		return false
	var rmb_skill := skill_for_slot("rmb")
	var native_cast := AbilityRules.staff_cast(rig)
	if rmb_skill.is_empty() and native_cast.is_empty():
		# Starter Gnarled Staff has NO innate spell — player swings in melee until unlocking a spell.
		return false
	var run = bonus_run()
	var legacy_run: bool = run != null and not run.ability_levels.is_empty()
	if not legacy_run and not rmb_skill.is_empty() and rmb_skill != native_cast:
		var sw: Node3D = world_node
		if sw == null and run != null and is_instance_valid(run.director) and is_instance_valid(run.director.world):
			sw = run.director.world
		if is_instance_valid(sw):
			if rmb_skill == "fire_ray":
				if fire_ray_channeling:
					return true
				fire_ray_held_slot = "rmb"
			return SkillRunner.launch_slot(sw, self, "rmb", aim)
	if not is_boy and not legacy_run and is_instance_valid(roguelite) and is_instance_valid(roguelite.director) \
			and roguelite.director.is_running() and not native_cast.is_empty() and Skills.valid(native_cast):
		if float(roguelite.slot_cooldowns.get("rmb", 0.0)) > 0.0001:
			return false
		if not combat.begin_staff():
			return false
		roguelite.director.spend_skill_slot(roguelite, "rmb", native_cast, true)
		return true
	if is_boy and not native_cast.is_empty() and Skills.valid(native_cast):
		var now_s := Time.get_ticks_msec() * 0.001
		if now_s < float(get_meta(&"boy_rmb_until", 0.0)):
			return false
		if not combat.begin_staff():
			return false
		var b_rank := maxi(1, int(run.effective_skill_level(native_cast))) if (is_instance_valid(run) and run.has_method("effective_skill_level")) \
			else maxi(1, int((get_meta(&"boy_skill_ranks", {}) as Dictionary).get(native_cast, int(get_meta(&"boy_level", 1)))))
		var cd := float(run.effective_skill_cooldown(native_cast, b_rank, 0.18)) if is_instance_valid(run) else maxf(0.18, Skills.cooldown(native_cast, b_rank))
		set_meta(&"boy_rmb_until", now_s + cd)
		return true
	return combat.begin_staff()


func bind_skill_slot(slot_key: String, id: String) -> void:
	var clean := id if (id.is_empty() or Skills.valid(id)) else ""
	match slot_key:
		"f":
			skill_id = clean
		"g":
			skill_f_id = clean
		"rmb", "1", "2", "3", "4":
			var prev := str(extra_skills.get(slot_key, ""))
			extra_skills[slot_key] = clean
			if not prev.is_empty() and prev != clean:
				_unbind_skill(prev)


## Assign `id` to `slot_key` while keeping hotbar slots unique:
## - Empty `id` clears `slot_key`.
## - If `id` is already bound in another hotbar slot, swaps the two slots
##   without dropping active buffs or minions (e.g. Raise Dead / Ember Edge).
func swap_or_bind_skill_slot(slot_key: String, id: String) -> String:
	var clean := id if (id.is_empty() or Skills.valid(id)) else ""
	var prev := skill_for_slot(slot_key)
	var swapped_from := ""
	if not clean.is_empty():
		for other_key: String in ["rmb", "f", "g", "1", "2", "3", "4"]:
			if other_key == slot_key:
				continue
			if skill_for_slot(other_key) == clean:
				swapped_from = other_key
				break
	# Assign destination first so active skills/minions stay bound during a swap.
	match slot_key:
		"f": skill_id = clean
		"g": skill_f_id = clean
		"rmb", "1", "2", "3", "4": extra_skills[slot_key] = clean
	if not swapped_from.is_empty():
		match swapped_from:
			"f": skill_id = prev
			"g": skill_f_id = prev
			"rmb", "1", "2", "3", "4": extra_skills[swapped_from] = prev
	elif not prev.is_empty() and prev != clean:
		_unbind_skill(prev)
	return swapped_from

func ambushing() -> bool:
	return skill_effects.hidden


func is_avatar_uncontrolled() -> bool:
	return not is_boy and skill_effects != null and skill_effects.avatar_left > 0.0

func active_skill_time(id: String) -> float:
	match id:
		"ember_edge": return ember_edge.left
		"ambush": return -1.0 if ambushing() else 0.0
		"avatar": return skill_effects.avatar_left
		"fly": return skill_effects.fly_left
		"the_boys": return Boys.time_left(self)
		"temporal_afterimage": return TemporalAfterimage.time_left(self)
		"spectral_orbit":
			var orb := SpectralOrbit.active_field(self)
			return float(orb.get("buff_left")) if orb != null else 0.0
		"raise_dead": return Raised.time_left(self)
		"pyromancer": return skill_effects.root_left
	return 0.0

func _unbind_skill(id: String) -> void:
	if not is_instance_valid(rig) or id == skill_id or id == skill_f_id or extra_skills.values().has(id): return
	match id:
		"ember_edge": _clear_ember_edge()
		"ambush": skill_effects.reveal(self)
		"avatar": skill_effects.receive(self, ambushing(), skill_effects.fly_left, 0.0)
		"fly": skill_effects.fly_left = 0.0
		"the_boys": Boys.clear(self)
		"temporal_afterimage": TemporalAfterimage.clear(self)
		"spectral_orbit": SpectralOrbit.clear(self)
		"raise_dead": Raised.clear(self)
		"grapple_hook": skill_effects.grapple.clear()

func _clear_skills() -> void:
	_clear_ember_edge()
	skill_effects.clear(self)
	if not is_boy: Boys.clear(self)
	if not is_boy: TemporalAfterimage.clear(self)
	if not is_boy: SpectralOrbit.clear(self)
	if not is_boy: OssuaryChains.clear(self)
	if not is_boy: Raised.clear(self)

func _clear_ember_edge() -> void:
	ember_edge.clear(self)


func melee_contact_bonus(hand: String, event: int) -> float:
	return ember_edge.contact_damage(self, hand, event)


## The arena's reading of one committed cut: the damage the mods make of it, and
## whether it crit. `Combat` asks this where it already asks the rig for a swing's
## number, so the swing and its procs are decided on the same beat. A body with no
## run answers the plain number, which is every body in the campaign.
func roguelite_melee_swing(damage: float, hand: String = "right",
		_variant: String = "") -> Dictionary:
	var run = bonus_run()
	if run == null or not authoritative or not alive or downed:
		return {"damage": damage, "crit": false, "knockback": 1.0}
	var forward: Vector3 = -rig.global_basis.z
	if combat != null and (combat.aim_point - global_position).length_squared() > 0.0001:
		forward = combat.aim_point - global_position
		forward.y = 0.0
		forward = forward.normalized()
	var answer: Dictionary = run.melee_swing(forward, hand, false, is_boy)
	var dealt_mult := float(get_meta(&"copy_damage_dealt_mult", 1.0))
	var base_dmg := damage
	var wep_base: float = float(run.weapon_base_damage(hand)) if run.has_method("weapon_base_damage") else 0.0
	if wep_base > 0.0 and is_instance_valid(rig):
		var variant_ratio: float = damage / maxf(0.01, float(rig.melee_damage(hand)))
		var flat: float = rig.flat_bonus("flat_melee")
		var eff_base := wep_base
		if hand != "left" and rig._staff_shown():
			flat *= Archer.STAFF_MELEE_WEIGHT
			if rig.staff_index != 2:
				eff_base = float(rig.melee_base_damage(hand)) * clampf(wep_base / 50.0, 0.28, 1.35)
		base_dmg = (eff_base + flat) * rig.melee_scale() * variant_ratio
	return {
		"damage": (base_dmg + float(answer.get("damage_add", 0.0))) * float(answer.get("damage_scale", 1.0)) * dealt_mult,
		"crit": bool(answer.get("crit", false)),
		"knockback": float(answer.get("knockback", 1.0)),
		"magnetic_weld": bool(answer.get("magnetic_weld", false)),
		"preserve_corpse": bool(answer.get("preserve_corpse", false)),
		"extra_victims": int(answer.get("extra_victims", 0)),
		"force_cleave": bool(answer.get("force_cleave", false)),
		"heavy_cleave": bool(answer.get("heavy_cleave", false)),
		"extra_half_angle": float(answer.get("extra_half_angle", 0.0)),
		# Big Claws' own metre (and The Liar's uncapped length growth), so `Combat` widens the sweep.
		"reach": float(answer.get("reach", 0.0)),
	}


func has_meatball_loaded() -> bool:
	var run = bonus_run()
	return run != null and run.has_method("has_meatball_loaded") and bool(run.has_meatball_loaded())


func yeet_meatball(aim_point: Vector3) -> bool:
	var run = bonus_run()
	if run == null or not run.has_method("yeet_meatball"):
		return false
	return run.yeet_meatball(aim_point) != null


## Apply jet-engine backward bow recoil impulse (A-10 Warthog keystone).
func apply_recoil_impulse(impulse: Vector3) -> void:
	if not alive or downed or not impulse.is_finite():
		return
	var next_vel := velocity + impulse
	var horiz := Vector2(next_vel.x, next_vel.z)
	if horiz.length() > 42.0:
		horiz = horiz.normalized() * 42.0
	velocity = Vector3(horiz.x, clampf(next_vel.y, -26.0, 26.0), horiz.y)
	recoil_air_left = maxf(recoil_air_left, 1.8)
	if impulse.y > 1.5:
		air.grounded = false
		air.strike_flight = false
		_recoil_liftoff = true


## Cut gravity to near-zero for 2s during Full-Auto Mag Dump gunship hover.
func activate_warthog_low_gravity(seconds: float = 2.0) -> void:
	if not alive or downed:
		return
	low_gravity_left = maxf(low_gravity_left, seconds)
	recoil_air_left = maxf(recoil_air_left, seconds)
	if velocity.y < -1.5:
		velocity.y = -0.35
	if air.grounded and velocity.y <= 0.5:
		velocity.y = 2.4
		air.grounded = false
		air.strike_flight = false
		_recoil_liftoff = true


func can_warthog_mag_dump() -> bool:
	var run = bonus_run()
	return run != null and run.has_method("can_warthog_mag_dump") and bool(run.can_warthog_mag_dump())


func trigger_warthog_mag_dump(aim_point: Vector3) -> bool:
	var run = bonus_run()
	if run == null or not run.has_method("trigger_warthog_mag_dump"):
		return false
	return bool(run.trigger_warthog_mag_dump(aim_point))


## The run's own movement multiplier, for the walk that carries a body across the
## island. A campaign body answers one.
func roguelite_move_scale() -> float:
	var run = bonus_run()
	if run == null:
		return 1.0
	return float(run.move_scale())


## The Speed chest's kit: the roll and the slide ask this once a
## frame, and a body with no run behind it gets an empty answer and its own
## constants.
func roguelite_movement() -> Dictionary:
	var run = bonus_run()
	if run == null:
		return {}
	return run.movement()


## Danger Close and Eagle Eye ask this at the body a blow is landing on, from the
## shared melee resolver.
func roguelite_proximity(at: Vector3) -> float:
	var run = bonus_run()
	if run == null:
		return 1.0
	return float(run.proximity_multiplier(at))




func _sync_trinket_limits() -> void:
	if not is_instance_valid(rig):
		return
	trinkets = rig.trinkets.duplicate()
	trinket_stats = rig.trinket_stats.duplicate()
	max_health = roguelite.health_pool() if roguelite != null \
		else TrinketStats.max_health(MAX_HEALTH, trinket_stats)
	health = minf(health, max_health)
	refresh_stamina_limit()
	var stagger_mult: float = float(roguelite.stagger_scale_multiplier()) if (roguelite != null and roguelite.has_method("stagger_scale_multiplier")) else 1.0
	combat.stagger_scale = TrinketStats.stagger_scale(trinket_stats) * stagger_mult


## As with health, gear and perk percentages add on the base, then flat points
## from the dressed kit apply once. A larger pool never grants free stamina.
func refresh_stamina_limit() -> void:
	var bonus: float = roguelite.engine.stat("max_stamina_mult") if roguelite != null else 0.0
	var lectern_flat: float = float(roguelite.engine.lectern_stats.get("stamina", 0.0)) if roguelite != null else 0.0
	max_stamina = TrinketStats.max_stamina(Stamina.MAX * (1.0 + bonus), trinket_stats) + lectern_flat
	stamina = minf(stamina, max_stamina)

## Only a completed channel produces a receipt; its receiver never applies a heal.
func show_medicine_completion(kind: String) -> void:
	AbilitySignatures.consume(get_parent() as Node3D, rig, kind)
	consume_completed.emit(kind)


## Start the Energy Shield ward from a successful activation.
func start_ward(definition: Dictionary, power: float = 1.0) -> void:
	var effect := AbilityRules.ward(definition)
	if effect.is_empty():
		return
	_ward_style = WARD_IDS.find(definition.id)
	_ward_lives[_ward_style] = float(effect.seconds) * power
	_sync_wards()

## Each ward protects a share of what passes the previous one. Refreshing a
## ward extends its life but never multiplies an effect with itself.
func _sync_wards() -> void:
	var blocked := 0.0
	var cost := 0.0
	ward_seconds = 0.0
	for i in WARD_IDS.size():
		if _ward_lives[i] <= 0.0: continue
		ward_seconds = maxf(ward_seconds, _ward_lives[i])
		if _ward_lives[_ward_style] <= 0.0: _ward_style = i
		var effect := AbilityRules.ward(AbilityRules.by_id(WARD_IDS[i]))
		var share := (1.0 - blocked) * float(effect.absorb)
		blocked += share
		cost += share * float(effect.stamina_scale)
	ward_absorb = blocked
	ward_stamina_scale = cost / blocked if blocked > 0.0 else 1.0
	rig.set_ward(ward_seconds > 0.0, WARD_IDS[_ward_style])

## Returns the damage that still reaches health after the ward's swap.
func _absorb_with_ward(applied: float) -> float:
	if ward_seconds <= 0.0 or applied <= 0.0:
		return applied
	var price: float = applied * ward_absorb * ward_stamina_scale
	var paid: float = minf(price, stamina)
	if paid <= 0.0:
		return applied
	stamina -= paid
	return applied - paid / ward_stamina_scale

func _tick_ward(delta: float) -> void:
	if ward_seconds <= 0.0:
		return
	var expired := false
	ward_seconds = 0.0
	for i in _ward_lives.size():
		if _ward_lives[i] <= 0.0: continue
		_ward_lives[i] = maxf(0.0, _ward_lives[i] - delta)
		ward_seconds = maxf(ward_seconds, _ward_lives[i])
		expired = expired or _ward_lives[i] <= 0.0
	if expired: _sync_wards()

## A share of the pool a body pays for something it *did*, not for something that
## hit it: no armour, no dodge, no ward and no downing blow in the way, because the
## charge is a price and not an attack. The run's out-of-bounds penalty is the one
## caller - it must take exactly a share of what the body has left, whatever gear
## it is wearing. Returns the life actually paid.
func pay_cost(fraction: float) -> float:
	if god_mode:
		return 0.0
	if not authoritative or floor_pending or not alive or downed or fraction <= 0.0:
		return 0.0
	var paid := maxf(0.0, health * clampf(fraction, 0.0, 1.0))
	if paid <= 0.0:
		return 0.0
	health = maxf(0.0, health - paid)
	DamageNumbers.spawn(self, get_aim_position(), paid, is_local)
	CombatReceipts.record_damage(self, get_aim_position(), paid, -1, false, false, false, health, true)
	return paid

## A campaign body dies by the ground, never by the blow: a lethal hit leaves it
## DOWNED for the whole bleed clock, any blow that lands on it there ends it, and
## a body that does die keeps its corpse where it fell.
func take_damage(amount: float, source_id: int, headshot: bool = false, react: bool = true,
		weapon_class: String = "", incoming := Vector3.ZERO) -> void:
	DamageNumbers.begin_hit(self)
	if god_mode:
		return
	if not authoritative or floor_pending or not alive or source_id == slot:
		return
	# A headshot is only worth a head if this blow is the arrow that named it: the
	# note is spent here whether the blow downs the body or finishes it. The
	# striking piece's class is spent the same way, and a call that names it
	# outright (a melee contact that went through the guard roll) wins over the note.
	var flight := _head_shot
	_head_shot = Vector3.ZERO
	var strike := weapon_class if not weapon_class.is_empty() else _strike_class
	_strike_class = ""
	# Consume this contact's notes, but no health, ward, proc or healing channel.
	if _one_health_grace_left > 0.0:
		return
	if downed:
		# A body the arena is holding waits out the wave as a spectator: the run
		# wakes it when the island is cleared, so a finisher on the dirt has
		# nothing to finish yet. And the town keeps its own: a blow on a body
		# lying in the square is not a finisher, because the square is where the
		# band gets its feet back.
		if roguelite_hold_downed or home_ground:
			return
		# A blow on a downed body is a finisher, not damage: lying in the dirt,
		# any blow that lands ends it - and an arrow in the head takes the head
		# with it, whatever armour the body is wearing.
		_die(source_id, flight, amount)
		return
	_cancel_consumable()
	if skill_effects.avatar_left > 0.0: amount *= 0.75
	if has_meta(&"copy_damage_taken_mult"):
		amount *= float(get_meta(&"copy_damage_taken_mult"))
	# The arena's dodge and incoming-damage layer: rolled before the armour, so a
	# dodged blow costs nothing at all and Glass Cannon's price is paid where the
	# number is still the blow's own. Exact copies ("The Boys") inherit the
	# summoner's defensive stats without mutating the player's max-HP debt or gold.
	var def_run = bonus_run()
	if def_run != null:
		var answer: Dictionary = def_run.filter_incoming_for_copy(amount, source_id, self) if is_boy \
			else def_run.filter_incoming(amount, source_id)
		if bool(answer.get("blocked", false)):
			if amount > 0.0:
				_confirm_defense(false)
				CombatReceipts.record_defense(get_aim_position(), CombatReceipts.DefenseKind.BLOCK,
					"block", slot, source_id)
			# A passive intercept needs an actual front-facing impact to counter;
			# ambient damage and rear hits carry no such opportunity.
			if amount > 0.0:
				if not is_boy and def_run.has_method("on_shield_block"):
					def_run.on_shield_block(null)
				if incoming.normalized().dot(rig.global_basis.z) >= cos(Combat.SHIELD_BLOCK_HALF_ANGLE):
					var guard: Vector3 = combat.block_normal if combat.blocking else Vector3.ZERO
					if ability.resolve_shield_block() and not guard.is_zero_approx():
						if stamina > 0.0:
							_counter_guard = guard
						else:
							guard_broken.emit(slot)
							CombatReceipts.record_defense(global_position + Vector3.UP * 1.2,
								CombatReceipts.DefenseKind.GUARD_BROKEN, "", slot)
			return
		if bool(answer.get("dodged", false)):
			return
		amount = float(answer.get("damage", amount))
	# A lethal save and an absorb move the *incoming* figure before the armour
	# channel sees it, which is the only place a modifier can stop a blow.
	var protection: float = maxf(0.0, rig.damage_reduction(headshot)
		- rig.armor_reduction(headshot) * afflictions.corrosion)
	var applied: float = amount * Hitbox.damage_multiplier(headshot) * (1.0 - protection)
	applied = _absorb_with_ward(applied)
	# Ghost of the Warband: the contract's single 10% overkill authority decides
	# whether this hit leaves the body standing, drops it DOWNED or kills it.
	# Nothing here re-derives the threshold.
	var outcome: Dictionary = DownedRules.resolve(health, max_health, applied)
	var before := health
	health = maxf(0.0, float(outcome.health))
	var saved_by_grace := false
	# Second-chance death gate: the first hit from > 1 HP that would drop a
	# standing player to <= 1 HP (including a lethal blow to 0 HP) clamps them
	# to 1 HP and grants temporary damage immunity on a cooldown.
	if not is_boy and before > 1.0 and health <= 1.0 \
			and _one_health_grace_cooldown_left <= 0.0 and one_health_grace_seconds > 0.0:
		saved_by_grace = health <= 0.0 or bool(outcome.died) or bool(outcome.downed)
		if saved_by_grace:
			health = 1.0
			outcome["health"] = 1.0
			outcome["downed"] = false
			outcome["died"] = false
		_one_health_grace_left = one_health_grace_seconds
		_one_health_grace_cooldown_left = one_health_grace_cooldown_seconds
		CombatReceipts.record_fx("grace", get_aim_position(), slot)
		if DisplayServer.get_name() != "headless" and is_inside_tree():
			AbilityFx.burst(self, get_aim_position(), Color("ffd966"), 1.35)
		if is_local and get_parent() != null:
			var hud = get_parent().get("hud")
			if is_instance_valid(hud) and hud.has_method("set_status"):
				hud.call("set_status", "SECOND CHANCE  ·  1 HP GRACE!", 1.6)
	HitFeedback.paid(self, before, health, rig)
	var tag := "DOWN" if health <= 0.0 else ("SAVED!" if saved_by_grace else "")
	DamageNumbers.spawn(self, get_aim_position(), applied, is_local, headshot, tag)
	BloodFx.wound(self,rig,get_aim_position(),applied,headshot,health <= 0,1.0)
	CombatReceipts.record_damage(self, get_aim_position(), applied, source_id, headshot,
		health <= 0.0, true, health)
	if react:
		var seconds: float = combat.stagger_from_damage(applied,max_health,strike)
		rig.set_hit_react(seconds)
	if bool(outcome.died) or bool(outcome.downed):
		# Nothing is killed outright: the wood puts a body on its chest, and the
		# bleed clock - or the blow that lands on it there - is the only thing here
		# that carries a body off. Nothing here re-derives the overkill threshold;
		# the outcome above is the resolver's.
		enter_downed(source_id)
		return
	# Still standing, so the blow is heard: the share of the pool it took decides
	# whether this is a grunt or the line a player remembers (`VoiceEmitter`).
	# A blow that puts a body down never gets here - going down has its own voice,
	# and two lines on one frame would be one cut off.
	if _voice != null:
		_voice.damage(applied / maxf(max_health, 1.0))

# Only the host spends a dose. Guests receive the channel in the rig pose.
func _using_medicine() -> bool:
	return consume_kind != "" or (predicting and rig.is_consuming())

func try_consume(kind: String) -> bool:
	if not authoritative or not alive or downed or consume_kind != "":
		return false
	# A run can close the passive heals (Bloodthirst): no dressing, no draught.
	if roguelite != null and roguelite.blocks_passive_healing():
		return false
	if not Archer.CONSUMABLE_DATA.has(kind) or health >= max_health-0.001:
		return false
	if float(consume_ready.get(kind, 0.0)) > 0.0:
		return false
	if combat.stagger_time > 0.0 or not is_on_floor() or roll.active or slide.active or ability.locks_actions():
		return false
	# A completed dressing or draught is paid from shared supplies.
	if consumable_stock(kind) <= 0:
		return false
	combat.stop_for_action()
	if not rig.begin_consumable(kind):
		return false
	var stock = _supplies()
	if stock != null:
		stock.take_supply(kind)
	consume_kind = kind
	_consume_elapsed = 0.0
	consume_ready[kind] = _consume_cooldown(kind)
	AbilitySignatures.consume_start(get_parent() as Node3D, rig, kind)
	return true


## How long one medicine stays spent after a dose: the catalogue's own cooldown
## for the row (`bandage`, `healing_potion`), and zero for a kind with no row.
func _consume_cooldown(kind: String) -> float:
	var id := "healing_potion" if kind == "potion" else kind
	return maxf(0.0, float(AbilityRules.by_id(id).get("cooldown", 0.0)))

## The warband's books, where the band's medicine is counted. Null in a scene
## that has no autoload (a bare-body harness), which reads as an empty pack.
func _supplies():
	return get_node_or_null("/root/Warband")


## Doses of one medicine the band is carrying: 0 when nothing is left, so the
## key can refuse and say so.
func consumable_stock(kind: String) -> int:
	var stock = _supplies()
	if stock == null or not stock.has_method("supply_count"):
		return 0
	return int(stock.supply_count(kind))


func _advance_consumable(delta: float) -> void:
	for kind in consume_ready:
		if float(consume_ready[kind]) > 0.0:
			consume_ready[kind] = maxf(0.0, float(consume_ready[kind]) - delta)
	if consume_kind != "":
		if not rig.is_consuming():
			consume_kind = ""
			_consume_elapsed = 0.0
		else:
			_consume_elapsed += delta
			var data: Dictionary = Archer.CONSUMABLE_DATA[consume_kind]
			if _consume_elapsed >= float(data.seconds):
				var kind := consume_kind
				consume_kind = ""
				_consume_elapsed = 0.0
				rig.end_consumable()
				# The channel's last tick is the beat the player was waiting for:
				# the binding knot closes, the draught goes down. Presentation
				# only, drawn by the shared signature table against the rig.
				show_medicine_completion(kind)
				if roguelite != null and roguelite.blocks_passive_healing():
					return
				if kind == "bandage":
					_heal_remaining = float(data.heal)
					_heal_rate = float(data.heal)/maxf(float(data.heal_seconds),0.001)
				else:
					health = minf(max_health,health+float(data.heal))
	if _heal_remaining > 0.0:
		var amount := minf(_heal_rate*delta,_heal_remaining)
		health = minf(max_health,health+amount)
		_heal_remaining = maxf(0.0,_heal_remaining-amount)

## Every standing warband body knits its wounds on its own: one point of health
## every `WarbandContracts.HEALTH_REGEN_SECONDS`, on the authority only.
func _advance_health_regen(delta: float) -> void:
	if roguelite != null and roguelite.blocks_passive_healing():
		return
	if health >= max_health:
		# A whole body banks nothing: the first wound starts a fresh clock.
		_regen_elapsed = 0.0
		return
	_regen_elapsed += maxf(delta, 0.0)
	# Frame deltas never sum to a whole five seconds (fifty 0.1 s ticks come to
	# 4.999999999999998), the same slack every other downed clock uses.
	while _regen_elapsed >= WarbandContracts.HEALTH_REGEN_SECONDS - DownedRules.CLOCK_SLACK:
		_regen_elapsed -= WarbandContracts.HEALTH_REGEN_SECONDS
		health = minf(max_health, health + WarbandContracts.HEALTH_REGEN_AMOUNT)

## Health on hit: what a piece of kit pays its wielder back for a wound it opens.
## The arena run's own `heal` takes the call when one is on, because that is where
## Bloodthirst's refusal lives; the campaign body simply mends. Answers the health
## actually gained, and never on a replica, in the arena, or with a running
## consumable channel to interfere with.
func heal_from_hit(amount: float) -> float:
	if amount <= 0.0 or not authoritative or not alive or downed:
		return 0.0
	if health >= max_health:
		return 0.0
	var before := health
	if roguelite != null and roguelite.has_method("heal"):
		roguelite.heal(amount)
	else:
		health = minf(max_health, health + amount)
	return maxf(0.0, health - before)

func _cancel_consumable() -> void:
	if consume_kind != "":
		consume_kind = ""
		_consume_elapsed = 0.0
		rig.cancel_consumable()

func step(delta: float, actors: Array) -> void:
	Perf.begin("body.step")
	_step_body(delta, actors)
	Perf.end()

func _step_body(delta: float, actors: Array) -> void:
	if floor_pending or (not authoritative and not predicting):
		return
	# The host advances both clocks even while this player is downed or dead.
	if authoritative:
		if _one_health_grace_left > 0.0:
			_one_health_grace_left = maxf(0.0, _one_health_grace_left - delta)
			if is_zero_approx(_one_health_grace_left): _one_health_grace_left = 0.0
		if _one_health_grace_cooldown_left > 0.0:
			_one_health_grace_cooldown_left = maxf(0.0, _one_health_grace_cooldown_left - delta)
			if is_zero_approx(_one_health_grace_cooldown_left): _one_health_grace_cooldown_left = 0.0
	if not alive:
		return
	afflictions.advance(self, delta)
	if downed:
		# Ghost of the Warband: a downed body keeps its ground and its collision
		# but has no intent - nothing here advances a swing, an ability or a
		# step. A downed player can still crawl while the bleed clock runs.
		if authoritative:
			# A fall or a mid-air knockdown must still reach actual support.
			# Crawl moves only after landing, so gravity is integrated once.
			if not is_on_floor():
				velocity.x = 0.0
				velocity.z = 0.0
				velocity.y -= AirJump.GRAVITY * delta
				move_and_slide()
			# CrawlToSafety reads this tick's intent after the body step. Leaving
			# these in the queue both froze the crawl and replayed it as a walk on revive.
			if _consume_input_frame():
				_commit_acknowledgement()
			elif frame_driven:
				move_direction = Vector2.ZERO
			downed_seconds += delta
			if DownedRules.bled_out(downed_seconds):
				# An arena run holds the bleed clock: a player who goes down while
				# a wave is live stays down as a spectator until the island is
				# cleared, and is woken at half HP off the reward chest. The town
				# does the same thing more slowly: the clock runs out and the body
				# stands back up, so a scrap in the square can floor a player but
				# never ends their session.
				if not roguelite_hold_downed:
					if home_ground:
						revive_from_downed()
					else:
						_die(downed_by)
		return
	_flush_block_request(delta)
	input_age += delta
	if authoritative:
		ember_edge.advance(self, delta)
		# Every authoritative body consumes its queued intent, including the
		# host's own fighter (which queues one local frame per tick with no
		# sequence number). `frame_driven` only decides whether a tick with an
		# empty queue may hold the pose.
		_frame_consumed = _consume_input_frame()
		_advance_consumable(delta)
		_advance_health_regen(delta)
		if is_avatar_uncontrolled():
			skill_effects.drive_avatar_berserk(self, delta)
			_frame_consumed = true
	if _using_medicine():
		move_direction = Vector2.ZERO
		run_requested = false
		jump_requested = false
		combat.stop_block()
	roll.advance(delta,air.grounded)
	var strike_lift := 0.0
	var travel: Vector3 = ability.step_velocity(delta)
	if authoritative:
		var cast_speed: float = ability.advance_with_lift(delta)
		if not ability.active and not ability.finished_normally:
			travel = Vector3.ZERO
		var can_lift: bool = air.grounded and not jump_requested and not roll.active \
			and not slide.active and not crouch.crouched and not crouch.crouch_requested \
			and crouch.crouch_amount <= 0.0 and combat.stagger_time <= 0.0
		strike_lift = combat.strike_lift(cast_speed, delta, can_lift, _support)
		_tick_ward(delta)
	if skill_effects.root_left > 0.0: strike_lift = 0.0
	if ability.locks_actions():
		slide.reset()
	var stale_limit := 1.10 if frame_driven else 0.65
	if input_age > stale_limit:
		move_direction = Vector2.ZERO
		run_requested = false
		slide.reset()
		combat.stop_block()
	if combat.stagger_time > 0.0:
		move_direction = Vector2.ZERO
		run_requested = false
		jump_requested = false
		combat.stop_block()
	if authoritative and frame_driven and not _frame_consumed and travel.is_zero_approx():
		# A tick the peer that owns this body sent no frame for. Repeating the
		# last intent would walk the body ahead of the frames that own it, and
		# every invented frame comes back as a correction that yanks its owner
		# forward. A body this scene drives itself (the host's own body, a
		# fixture) has no frame stream and simulates every tick. Committed skill
		# travel is a host decision and is never held for missing input.
		_hold_position(delta, strike_lift)
	else:
		Perf.begin("body.move")
		var motion := _resolve_motion(delta, travel)
		if strike_lift > 0.0:
			motion["strike_lift"] = strike_lift
		if predicting and not _prediction.records.is_empty():
			_prediction.records[-1]["motion"] = motion
			_prediction.records[-1]["dt"] = delta
		_integrate(delta,motion,actors)
		# The model trails a correction by a few frames while the body is exact.
		# Both the predicting peer and the authority pose their rig here.
		_glide_rig(delta)
		# The acknowledgement names the state the frame that consumed this
		# client frame produced, so its owner replays from exactly here.
		_commit_acknowledgement()
		Perf.end()
	skill_effects.advance(self, delta)
	if not authoritative:
		# The owning peer integrates its own translation; its rig stays on the
		# authoritative animation state so prediction never invents a pose.
		return
	_pose_movement()
	Perf.begin("body.combat")
	combat.advance(delta)
	Perf.end()
	if not is_boy:
		Perf.begin("body.feet")
		_bloody_feet.update(delta,self,rig)
		_footsteps.update(delta,self,rig,is_local)
		Perf.end()

## Use actual displacement for the stride but never turn into a shove. The
## camera's right axis is available on both the owning guest and the host.
func _pose_movement() -> void:
	var heading := Vector3(move_direction.x, 0.0, move_direction.y)
	if rig.strafing and not move_direction.is_zero_approx():
		heading = Vector3.UP.cross(view_right)
	var grounded: bool = is_on_floor() and not roll.active
	rig.set_crouch(crouch.crouch_amount)
	rig.set_slide(slide.progress if slide.active else -1.0, slide.direction)
	rig.set_locomotion(_last_motion, grounded, heading)
	rig.set_roll(roll.progress if roll.active else -1.0, roll.direction)
	combat.set_motion(_last_motion, _last_running or slide.active or roll.active, grounded)

## Apply the run's roll and slide bonuses, restoring the defaults on return.
func _tune_movement() -> void:
	if roguelite == null:
		if not _movement_tuned:
			return
		_movement_tuned = false
		roll.speed = DodgeRoll.SPEED
		slide.duration = RunningSlide.DURATION
		slide.start_speed = RunningSlide.START_SPEED
		slide.end_speed = RunningSlide.END_SPEED
		slide.contact_damage = 0.0
		return
	_movement_tuned = true
	var kit: Dictionary = roguelite_movement()
	if authoritative:
		air.set_bonus_jumps(int(kit.get("air_jumps", 0)))
	var roll_distance := float(kit.get("roll_distance", 0.0))
	var roll_speed := float(kit.get("roll_speed", 0.0))
	var slide_speed := float(kit.get("slide_speed", 0.0))
	var slide_duration := float(kit.get("slide_duration", 0.0))
	# `roll_distance` is metres, paid on the roll's own clock rather than by
	# stretching it, because the rig animates the roll over `DodgeRoll.DURATION`.
	roll.speed = maxf(0.1, (DodgeRoll.TRAVEL + roll_distance)
		/ DodgeRoll.DURATION * maxf(0.2, 1.0 + roll_speed))
	slide.duration = maxf(0.05, RunningSlide.DURATION
		* maxf(0.2, 1.0 + slide_duration))
	var slide_scale := maxf(0.2, 1.0 + slide_speed)
	slide.start_speed = RunningSlide.START_SPEED * slide_scale
	slide.end_speed = RunningSlide.END_SPEED * slide_scale
	slide.contact_damage = float(kit.get("slide_damage", 0.0))


## Resolve one physics tick's locomotion identically on the host and the owner.
func _resolve_motion(delta: float, travel: Vector3) -> Dictionary:
	_tune_movement()
	var direction := Vector3(move_direction.x,0,move_direction.y)
	var slide_velocity: Vector3 = slide.step(delta, self, crouch, direction, roll.active)
	var running: bool = run_requested and skill_effects.fly_left <= 0.0 and skill_effects.root_left <= 0.0 \
		and not crouch.crouched and not crouch.crouch_requested and not _exhausted \
		and stamina > 1 and direction.length_squared() > 0.01
	# A raised guard is held with the whole body and drains faster than the pool
	# knits back (13/s), so guarding is a timed trade, never a resting stance. The
	# impact that the guard actually stops is charged separately in `_pay_guard`.
	var stamina_rate: float = 0.0
	if ability.locks_actions() or fire_ray_channeling:
		stamina_rate = 0.0
	elif combat.blocking:
		stamina_rate = -Stamina.GUARD_DRAIN_PER_SECOND
	elif running or slide.active:
		stamina_rate = -Stamina.SPRINT_DRAIN_PER_SECOND
	elif not ability.casting_spell:
		var lectern_regen: float = float(roguelite.engine.lectern_stats.get("stamina_regen", 0.0)) if roguelite != null else 0.0
		stamina_rate = Stamina.REGEN_PER_SECOND * maxf(0.15, TrinketStats.stamina_regen(trinket_stats) + lectern_regen)
	stamina = clampf(stamina + delta * stamina_rate,0,max_stamina)
	if combat.blocking and stamina <= 0.0:
		# Out of wind the arm comes down by itself, and that is the only thing
		# that takes a guard the player is holding: no landed blow does. It stays
		# down until the pool is back over `GUARD_MIN`, so the drop cannot be
		# undone by a press on the same frame.
		combat.break_guard()
		guard_broken.emit(slot)
		if authoritative:
			CombatReceipts.record_defense(global_position + Vector3.UP * 1.2,
				CombatReceipts.DefenseKind.GUARD_BROKEN, "", slot)
	if stamina <= Stamina.SPRINT_EXHAUSTED:
		_exhausted = true
	elif stamina >= Stamina.SPRINT_RESUME:
		_exhausted = false
	crouch.step(delta)
	var pace := 2.2 if crouch.crouched or crouch.crouch_requested else 8.5 if running else WALK_SPEED
	var move_scale := float(rig.move_scale()) * roguelite_move_scale()
	if ambushing(): move_scale *= 1.0 + 0.10 * Skills.level(self)
	if skill_effects.avatar_left > 0.0: move_scale *= SkillEffects.AVATAR_MOVE_MULT
	var walk_speed := pace * move_scale
	var record := {"dir": move_direction, "speed": walk_speed, "cap": 0.0}
	if slide.active: record["replace"] = slide_velocity
	_last_running = running
	if skill_effects.root_left > 0.0:
		record["replace"] = Vector3.ZERO
		record["rooted"] = true
	elif authoritative and skill_effects.grapple.active:
		var pull: Variant = skill_effects.grapple.advance(self, delta)
		if pull != null: record["flight"] = pull
	elif skill_effects.fly_left > 0.0:
		record["flight"] = skill_effects.flight_velocity(self, direction, 8.5 * move_scale)
	elif not travel.is_zero_approx():
		record["replace"] = travel
		record["skill_travel"] = true
	elif ability.locks_actions():
		record["cap"] = walk_speed
	return record

func _active_stage() -> Node3D:
	if roguelite != null and is_instance_valid(roguelite):
		var d = roguelite.get("director")
		if is_instance_valid(d):
			var st = d.get("stage")
			if is_instance_valid(st) and st is Node3D:
				return st
	var tree := get_tree()
	if tree != null:
		var st := tree.get_first_node_in_group("roguelite_stage") as Node3D
		if is_instance_valid(st):
			return st
	return null


func _stage_surface(is_dashing: bool) -> Dictionary:
	var st := _active_stage()
	if st != null and st.has_method("surface_at"):
		return st.surface_at(global_position, is_dashing)
	return {}


func _integrate(delta: float, record: Dictionary, actors: Array, replay := false) -> void:
	var launching := jump_requested and air.can_jump() and not record.has("rooted")
	var committed: Variant = record.get("replace")
	var is_dashing: bool = bool(roll.active) or bool(slide.active) or bool(record.get("skill_travel", false))
	var surf := _stage_surface(is_dashing)
	var traction_scale := float(surf.get("traction_scale", 1.0))
	var roll_boost := float(surf.get("roll_boost", 1.0))
	var slide_boost := float(surf.get("slide_boost", 1.0))
	var current_vel: Vector3 = surf.get("current_vel", Vector3.ZERO)
	if record.has("flight"):
		committed = record.flight
	elif roll.active and not record.get("skill_travel", false) and not record.has("rooted"):
		committed = roll.velocity() * roll_boost
		if roll.takeoff_pending and roll_boost > 1.01 and not replay:
			var st := _active_stage()
			if st != null and st.has_method("on_player_ice_dash"):
				st.on_player_ice_dash(global_position, roll.direction)
	elif slide.active and committed != null and slide_boost > 1.01:
		committed = (committed as Vector3) * slide_boost
	if committed != null:
		var fixed: Vector3 = committed
		velocity.x = fixed.x
		velocity.z = fixed.z
		if not current_vel.is_zero_approx() and not record.has("flight"):
			velocity.x += current_vel.x
			velocity.z += current_vel.z
	elif launching and not air.grounded:
		# Replace momentum once, from this frame's camera-relative WASD. A
		# neutral press brakes straight up; replay uses the same recorded dir.
		var kick: Vector2 = record.dir * AirJump.LATERAL_KICK_SPEED
		velocity.x = kick.x
		velocity.z = kick.y
	else:
		var direction: Vector2 = record.dir
		var walk_speed := float(record.get("speed", WALK_SPEED))
		var target := direction * walk_speed
		# Pressure biases the desired stride, not the next frame's momentum.
		var pressure: Vector2
		if replay and record.has("pressure"):
			pressure = record.pressure
		else:
			pressure = _separation_velocity(actors)
			if predicting:
				# Neighbours have moved by the time an ACK replays this frame.
				record["pressure"] = pressure
		target = (target + pressure).limit_length(walk_speed)
		if not current_vel.is_zero_approx():
			target += Vector2(current_vel.x, current_vel.z)
		var planar_decel := 35.0
		if recoil_air_left > 0.0:
			planar_decel = 11.0 if air.grounded else 3.2
		elif traction_scale < 0.99 and air.grounded:
			planar_decel *= clampf(traction_scale, 0.15, 1.0)
		var planar := Vector2(velocity.x, velocity.z).move_toward(target, planar_decel * delta)
		velocity.x = planar.x
		velocity.z = planar.y
	var cap := float(record.get("cap",0.0))
	if cap > 0.0:
		var walked := Vector2(velocity.x,velocity.z).limit_length(cap)
		velocity.x = walked.x
		velocity.z = walked.y
	if record.has("flight"):
		velocity.y = record.flight.y
		air.strike_flight = false
	elif launching:
		if not air.grounded and not replay:
			rig.relaunch_air_pose()
			JumpEnergy.spawn(get_parent() as Node3D, rig.global_position)
		velocity.y = air.launch()
		if not replay and authoritative and roguelite != null and roguelite.has_method("on_jump"):
			roguelite.on_jump()
	elif roll.takeoff_pending and air.grounded:
		velocity.y = AirJump.ROLL_LIFT
	elif record.has("strike_lift"):
		velocity.y = float(record.strike_lift)
		air.strike_flight = true
	elif low_gravity_left > 0.0:
		if air.grounded:
			velocity.y = maxf(velocity.y, -0.2)
		else:
			velocity.y = maxf(velocity.y - AirJump.GRAVITY * 0.08 * delta, -3.5)
	else:
		velocity.y = air.falling(velocity.y, delta)
	recoil_air_left = maxf(0.0, recoil_air_left - delta)
	low_gravity_left = maxf(0.0, low_gravity_left - delta)
	jump_requested = false
	roll.takeoff_pending = false
	var before := position
	_move_flight()
	if authoritative and ability.active and record.get("skill_travel", false):
		_sweep_ability_path(global_position - (position - before))
	position.x = clampf(position.x,-bounds,bounds)
	position.z = clampf(position.z,-bounds,bounds)
	var actual := (position-before)/maxf(delta,0.0001)
	if not replay:
		if authoritative and alive and not downed and slide.active and slide.contact_damage > 0.0:
			slide.sweep_contacts(self, before, bounds, slot)
		slide.after_move(self,actual)
	_last_motion = actual

## Draws the model from its pre-correction pose to the corrected one. The body
## itself is already authoritative; only the presentation lags for a few frames.
## Anchors the drawn model to the body again and forgets any outstanding glide.
## Called whenever this peer stops predicting (death, grapple) and whenever the
## anchor could not possibly be a glide: a stale anchor is what leaves the model
## standing at an old corpse while the body is somewhere else.
func _reset_rig_glide() -> void:
	_rig_offset = Vector3.ZERO
	_rig_drawn = global_position
	_rig_drawn_ready = false
	if is_instance_valid(rig) and not rig.position.is_zero_approx():
		rig.position = Vector3.ZERO


func _glide_rig(delta: float) -> void:
	var wanted := global_position + _rig_offset
	if not _rig_drawn_ready:
		# First correction of a run: begin where the model already stood, so the
		# correction cannot hop it.
		_rig_drawn = rig.global_position
		_rig_drawn_ready = true
	_rig_drawn = _rig_drawn.move_toward(wanted,RIG_DRAW_STEP)
	_rig_offset = _rig_offset.move_toward(Vector3.ZERO,RIG_GLIDE_SPEED*maxf(delta,0.0))
	if _rig_offset.is_zero_approx():
		_rig_offset = Vector3.ZERO
	if _rig_drawn.distance_squared_to(global_position) < 0.000001:
		_rig_drawn = global_position
		_rig_drawn_ready = false
		rig.position = Vector3.ZERO
		return
	# A model this far from its body is not gliding, it is stale: anchor it.
	if _rig_drawn.distance_to(global_position) > RIG_DRAW_LIMIT:
		_reset_rig_glide()
		return
	rig.position = to_local(_rig_drawn)

## -- prediction and reconciliation ---------------------------------------

## The end pose of the newest input the authority actually stepped.
func _commit_acknowledgement() -> void:
	if _pending_seq < 0:
		return
	ack_seq = _pending_seq
	ack_position = position
	ack_velocity = velocity
	_ack_air = _flight_word()
	_ack_roll = _roll_baseline()
	_pending_seq = -1

func _roll_baseline() -> Vector4:
	return Vector4(roll.direction.x, roll.direction.z, roll.progress, 1.0) if roll.active else Vector4.ZERO

## Host side of the movement stream: queue the client's simulated frame. The
## authority pops exactly one per tick in `_consume_input_frame()`, so the pose
## it acknowledges always belongs to the same numbered frame the client
## recorded, and the frames behind the newest fill any gap a lost datagram left.
func accept_network_input(direction: Vector2, running: bool, seq: int = -1, view: int = -1,
		history: Array = [], jump: int = 0, aim_point_in: Variant = null,
		aim_origin_in: Variant = null) -> void:
	if not direction.is_finite():
		return
	if view >= 0:
		view_tick = view
	if typeof(aim_point_in) == TYPE_VECTOR3 and (aim_point_in as Vector3).is_finite():
		latest_aim_point = aim_point_in
		if typeof(aim_origin_in) == TYPE_VECTOR3 and (aim_origin_in as Vector3).is_finite():
			latest_aim_origin = aim_origin_in
		else:
			latest_aim_origin = Vector3.INF
	if seq >= 0:
		frame_driven = true
		# A frame the authority has already simulated can never be a fresh
		# intent: `unreliable_ordered` and a repeated send can both re-deliver.
		if seq <= ack_seq:
			return
		# Frames repeated behind this one fill the gaps a lost datagram left.
		for entry in history:
			if typeof(entry) != TYPE_ARRAY or (entry as Array).size() < 3:
				continue
			var past := int(entry[0])
			if past <= ack_seq or past >= seq:
				continue
			if not _input_queue.is_empty() and past <= int(_input_queue[-1].seq):
				continue
			_queue_input_frame(Vector2(entry[1]),bool(entry[2]),past,
				int(entry[3]) if entry.size() >= 4 and typeof(entry[3]) == TYPE_INT else 0)
		if not _input_queue.is_empty() and seq <= int(_input_queue[-1].seq):
			return
	_queue_input_frame(direction,running,seq,jump,aim_point_in,aim_origin_in)

func _queue_input_frame(direction: Vector2, running: bool, seq: int, jump: int,
		aim_point_in: Variant = null, aim_origin_in: Variant = null) -> void:
	var item := {"dir": direction.limit_length(), "run": running, "seq": seq, "jump": jump}
	if typeof(aim_point_in) == TYPE_VECTOR3 and (aim_point_in as Vector3).is_finite():
		item["aim"] = aim_point_in
		if typeof(aim_origin_in) == TYPE_VECTOR3 and (aim_origin_in as Vector3).is_finite():
			item["origin"] = aim_origin_in
	_input_queue.append(item)
	while _input_queue.size() > INPUT_QUEUE_LIMIT:
		# A stalled or saturated stream: keep the freshest frames so the body
		# follows the input the player is actually holding.
		_input_queue.pop_front()

func queued_input_count() -> int:
	return _input_queue.size()

## Consume one extra queued movement frame on a host tick when a WAN jitter
## burst has stacked 6+ frames, draining back toward low latency without
## dropping inputs or stretching roll/slide clocks.
func step_catchup(delta: float, actors: Array) -> void:
	if not authoritative or not frame_driven or not alive or downed or _input_queue.is_empty():
		return
	if ability.locks_actions() or combat.stagger_time > 0.0 or _using_medicine():
		return
	# Never double-step committed travel or double its stamina drain.
	if roll.active or slide.active or skill_effects.grapple.active or skill_effects.fly_left > 0.0:
		return
	if not _consume_input_frame():
		return
	roll.advance(delta, air.grounded)
	var motion := _resolve_motion(delta, Vector3.ZERO)
	_integrate(delta, motion, actors)
	_glide_rig(delta)
	_commit_acknowledgement()

## One frame of client intent becomes this tick's movement, and the frame it
## came from becomes the acknowledgement the next snapshot carries.
func _consume_input_frame() -> bool:
	if _input_queue.is_empty():
		return false
	var frame: Dictionary = _input_queue.pop_front()
	_apply_input_frame(frame)
	return true

## A tick with no client frame: keep the pose. Gravity and the floor still
## settle the body, and the walk velocity is preserved so the next frame
## continues from the momentum the peer's own body has.
func _hold_position(delta: float, strike_lift: float) -> void:
	if strike_lift > 0.0:
		air.strike_flight = true
	velocity.y = strike_lift if strike_lift > 0.0 else air.falling(velocity.y,delta)
	if skill_effects.fly_left > 0.0 or skill_effects.grapple.active: velocity.y = 0.0
	var held_x := velocity.x
	var held_z := velocity.z
	velocity.x = 0.0
	velocity.z = 0.0
	var before_y := position.y
	_move_flight()
	velocity.x = held_x
	velocity.z = held_z
	# The tick covered no ground, so the rig must not keep running on the spot:
	# the pose presentation below reads this travel, and a held body with a
	# running gait was the "stuck run" a peer saw on somebody else's body.
	_last_motion = Vector3.UP * ((position.y - before_y) / maxf(delta, 0.0001))

func _apply_input_frame(frame: Dictionary) -> void:
	move_direction = frame.dir
	run_requested = bool(frame.run)
	input_age = 0.0
	_apply_jump_word(int(frame.get("jump", 0)))
	var seq := int(frame.seq)
	if seq > ack_seq:
		_pending_seq = seq
	# Apply frame-synchronized aim when no fresh explicit combat release owns it.
	if frame.has("aim") and Time.get_ticks_msec() * 0.001 > pending_release_until:
		var pt: Vector3 = frame.aim
		if Combat.aim_point_valid(global_position, pt):
			combat.set_aim(pt)
			if frame.has("origin"):
				var from: Vector3 = frame.origin
				var ray := pt - from
				if from.is_finite() and from.distance_squared_to(global_position) <= 256.0 \
						and ray.is_finite() and ray.length_squared() > 0.01:
					combat.set_camera_ray(from, ray)
			if combat.blocking:
				var facing := pt - (global_position + Vector3.UP * Combat.BLOCK_CHEST_HEIGHT)
				if facing.length_squared() > 0.000001:
					combat.face_block(facing.normalized())

func _apply_jump_word(word: int) -> void:
	if word != 0 and (word >> 2) == _flight_epoch and (word & 3) in [AirJump.Edge.JUMP, AirJump.Edge.ROLL]:
		press_jump((word & 3) == AirJump.Edge.ROLL)

## Sample the raw controls once, before sending or simulating them. Numbering
## belongs to input, not prediction: grapples and the downed crawl still need new
## frames even though their translation comes exclusively from the host.
func update_input(direction: Vector2, running: bool, view: int = -1) -> void:
	if is_avatar_uncontrolled():
		return
	move_direction = direction.limit_length()
	run_requested = running
	input_age = 0.0
	if view >= 0:
		view_tick = view
	if predicting:
		# A new possession must overtake any input still in flight from this
		# process, even after leaving and re-entering the very same body.
		if _prediction.next_seq == 0:
			_prediction.next_seq = Engine.get_physics_frames()
		var word := ((_flight_epoch << 2) | _next_jump) if _next_jump != AirJump.Edge.NONE else 0
		_prediction.push({"dir": move_direction, "run": running, "jump": word})
		_next_jump = AirJump.Edge.NONE

func latest_jump_word() -> int:
	return int(_prediction.records[-1].jump) if not _prediction.records.is_empty() else 0

func latest_prediction_seq() -> int:
	return _prediction.latest_seq()

## The network ACK is committed locally only on the authority. The owning
## guest tracks it on the prediction ring when it consumes a snapshot.
func prediction_one_way_seconds() -> float:
	if not prediction_active() or _prediction.acked < 0:
		return 0.0
	return clampf(float(_prediction.latest_seq() - _prediction.acked) * 0.5 / NetReplication.WIRE_TICK_HZ, 0.0, 0.25)

## The newest `count` unacknowledged frames, oldest first, as `[seq, dir, run]`
## blocks. Each movement packet repeats them so one lost datagram cannot leave
## the authority permanently short of this peer's travel.
func input_history(count: int = INPUT_REDUNDANCY) -> Array:
	var out: Array = []
	var records: Array = _prediction.records
	var start := maxi(0,records.size() - maxi(count,0) - 1)
	for index in range(start,records.size() - 1):
		var record: Dictionary = records[index]
		var entry := [int(record.seq), Vector2(record.dir), bool(record.get("run",false))]
		if int(record.jump) != 0:
			entry.append(int(record.jump))
		out.append(entry)
	return out

func _mark_local_action(seconds: float = 0.45) -> void:
	_local_action_until = maxf(_local_action_until, Time.get_ticks_msec() * 0.001 + seconds)


## Client-side cosmetic prediction of locomotion and combat actions: the owning
## peer starts swings, bow draws/releases, guards, throws, slides and
## jumps on frame 0 with zero damage authority while the host remains truth.
func predict_action(action: String, value: Variant, origin: Variant = null) -> void:
	if not predicting or not alive:
		return
	match action:
		"jump":
			if typeof(value) == TYPE_BOOL:
				_next_jump = AirJump.Edge.ROLL if value else AirJump.Edge.JUMP
				_mark_local_action(0.45)
		"crouch":
			if typeof(value) == TYPE_BOOL:
				set_crouch(bool(value))
				_mark_local_action(0.35)
		"nock":
			# The stack is the shooter's own screen before the host confirms it:
			# the string hand draws the bundle on the frame the wheel turns.
			if typeof(value) == TYPE_INT:
				stack_nock(int(value))
				_mark_local_action(0.35)
		"block":
			if typeof(value) == TYPE_DICTIONARY and typeof(value.get("pressed")) == TYPE_BOOL \
					and typeof(value.get("forward")) == TYPE_VECTOR3:
				var forward: Vector3 = value.forward
				if forward.is_finite() and (not bool(value.pressed) or forward.length_squared() >= 0.25):
					if not (bool(value.pressed) and rig.weapon == "dual"):
						set_block(bool(value.pressed), forward.normalized() if bool(value.pressed) else Vector3.ZERO)
						_mark_local_action(0.45)
		"dual_block":
			if not downed and rig.weapon == "dual" and typeof(value) == TYPE_VECTOR3:
				var forward: Vector3 = value
				if forward.is_finite() and forward.length_squared() >= 0.25:
					set_block(true, forward.normalized())
					_mark_local_action(0.6)
		"yeet_meatball":
			if not downed and has_meatball_loaded():
				var run = bonus_run()
				if run != null and run.has_method("clear_meatball"):
					run.clear_meatball()
		"warthog_mag_dump":
			if not downed and can_warthog_mag_dump():
				activate_warthog_low_gravity(2.0)
		"cast_down", "staff":
			if downed:
				return
			var aim_pt: Variant = value.get("aim") if typeof(value) == TYPE_DICTIONARY else value
			if typeof(aim_pt) == TYPE_VECTOR3:
				_apply_predicted_aim(aim_pt, origin)
				if combat.predict_staff():
					_mark_local_action(0.55)
		"attack_down", "off_attack_down", "volley_down":
			if downed or typeof(value) != TYPE_DICTIONARY or typeof(value.get("aim")) != TYPE_VECTOR3:
				return
			_apply_predicted_aim(value.aim, origin)
			var hand := "right" if action == "attack_down" else "left"
			var shot_seq := int(value.get("shot_seq", 0))
			if shot_seq > 0:
				pending_predicted_shot_seq = shot_seq
			if action == "volley_down" and rig.weapon == "bow":
				if combat.predict_draw(3, true):
					_mark_local_action(0.6)
			elif action == "attack_down" and rig.weapon == "bow":
				if combat.predict_draw(1, false):
					if rig.is_automatic():
						rig.set_repeater_held(true)
					_mark_local_action(0.6)
			elif action == "off_attack_down" and rig.weapon == "dual":
				if combat.predict_melee("left", str(value.get("variant", "diagonal_left"))):
					_mark_local_action(0.55)
			elif action == "attack_down" and rig.weapon in ["sword", "dagger", "dual"]:
				if combat.predict_melee("right", str(value.get("variant", "diagonal_right"))):
					_mark_local_action(0.55)
			pending_predicted_shot_seq = 0
		"attack_up", "volley_up":
			var aim_pt: Variant = value.get("aim") if typeof(value) == TYPE_DICTIONARY else value
			var shot_seq := int(value.get("shot_seq", 0)) if typeof(value) == TYPE_DICTIONARY else 0
			if typeof(aim_pt) == TYPE_VECTOR3:
				_apply_predicted_aim(aim_pt, origin)
			if rig.weapon == "bow":
				if rig.is_automatic():
					rig.set_repeater_held(false)
				elif rig.phase in ["DRAWING", "HOLDING"]:
					pending_predicted_shot_seq = shot_seq
					if combat.predict_release_draw():
						_mark_local_action(0.5)
					pending_predicted_shot_seq = 0
		"draw":
			if typeof(value) == TYPE_VECTOR3:
				_apply_predicted_aim(value, origin)
				if combat.predict_draw():
					_mark_local_action(0.55)
		"release":
			var aim_pt: Variant = value.get("aim") if typeof(value) == TYPE_DICTIONARY else value
			var shot_seq := int(value.get("shot_seq", 0)) if typeof(value) == TYPE_DICTIONARY else 0
			if typeof(aim_pt) == TYPE_VECTOR3:
				_apply_predicted_aim(aim_pt, origin)
				pending_predicted_shot_seq = shot_seq
				if combat.predict_release_draw():
					_mark_local_action(0.5)
				pending_predicted_shot_seq = 0
		"melee":
			if typeof(value) == TYPE_DICTIONARY and typeof(value.get("aim")) == TYPE_VECTOR3:
				_apply_predicted_aim(value.aim, origin)
				if combat.predict_melee("right", str(value.get("variant", "overhead"))):
					_mark_local_action(0.55)
		"throw", "skill_f":
			var aim_pt: Variant = value.get("aim") if typeof(value) == TYPE_DICTIONARY else value
			var shot_seq := int(value.get("shot_seq", 0)) if typeof(value) == TYPE_DICTIONARY else 0
			if typeof(aim_pt) == TYPE_VECTOR3:
				_apply_predicted_aim(aim_pt, origin)
				pending_predicted_shot_seq = shot_seq
				if combat.predict_throw(action == "skill_f"):
					_mark_local_action(0.55)
				pending_predicted_shot_seq = 0
		"stop":
			set_block(false, Vector3.ZERO)
			combat.stop()


func _apply_predicted_aim(point: Vector3, origin: Variant = null) -> void:
	if not Combat.aim_point_valid(global_position, point):
		return
	live_aim_predicted = true
	combat.set_aim(point)
	if typeof(origin) == TYPE_VECTOR3:
		var from: Vector3 = origin
		var ray := point - from
		if from.is_finite() and from.distance_squared_to(global_position) <= 256.0 \
				and ray.is_finite() and ray.length_squared() > 0.01:
			combat.set_camera_ray(from, ray)
	if combat.blocking:
		var facing := point - (global_position + Vector3.UP * Combat.BLOCK_CHEST_HEIGHT)
		if facing.length_squared() > 0.000001:
			combat.face_block(facing.normalized())


## One frame of the owning peer's own movement: the same `step()` the authority
## runs for this body, minus damage, combat clocks, consumables and kits.
func predicted_step(delta: float, actors: Array) -> void:
	Perf.begin("body.predict")
	_predict_body(delta, actors)
	Perf.end()


func _predict_body(delta: float, actors: Array) -> void:
	if not prediction_active():
		return
	input_age = 0.0
	if not _pending_state.is_empty():
		var state := _pending_state
		_pending_state = {}
		reconcile(state,actors)
	if _prediction.records.is_empty():
		return
	var frame: Dictionary = _prediction.records[-1]
	if frame.has("pos"):
		return # No new input to predict.
	if int(frame.jump) != 0:
		frame["jump_unlocked"] = not _using_medicine() and combat.stagger_time <= 0.0
		frame["facing"] = -rig.global_basis.z
	_apply_jump_word(int(frame.get("jump", 0)))
	step(delta,actors)
	frame["pos"] = position
	frame["air"] = _flight_word()
	frame["vy"] = velocity.y
	frame["roll"] = _roll_baseline()
	# The owner's feet, hands, aim, guard, footsteps and bloody prints run at
	# full 60 Hz locally so guest game feel matches Player 1; authoritative
	# interrupts (stagger, abilities, consumables, downed) still reconcile cleanly.
	if prediction_active():
		_pose_movement()
		combat.advance(delta)
		_bloody_feet.update(delta, self, rig)
		_footsteps.update(delta, self, rig, is_local)


## Grapple travel and petrification use the host's movement samples.
func prediction_active() -> bool:
	return predicting and alive and not downed and not skill_effects.remote_pull and afflictions.petrify_left <= 0.0

## Compare the same numbered end pose on both machines. Keep the local travel
## since then: it already went through collision on its own physics ticks.
func reconcile(state: Dictionary, actors: Array) -> void:
	var packed: Variant = state.get("ack",null)
	if typeof(packed) != TYPE_ARRAY or (packed as Array).size() < 3:
		return
	var block: Array = packed
	var ack := int(block[0])
	if ack < 0 or ack > _prediction.latest_seq():
		return
	# One acknowledgement is reconciled once. Every snapshot the authority sends
	# while it has no fresh input repeats the last frame it consumed, and a
	# reordered datagram can re-deliver an older one: correcting for it again
	# would apply the same verdict twice.
	if ack <= int(_prediction.acked):
		return
	var pose: Vector3 = block[1]
	var sent_velocity: Vector3 = block[2]
	var predicted: Dictionary = _prediction.record_at(ack)
	_prediction.acknowledge(ack)
	if not predicted.has("pos"):
		# Outside the ring, or sampled while the host owned translation.
		return
	var shift: Vector3 = pose - Vector3(predicted.pos)
	prediction_drift = shift.length()
	if history.size() < 64:
		history.append({"ack":ack, "drift":prediction_drift, "predicted":predicted.get("pos",pose),
			"actual":pose, "latest":_prediction.latest_seq()})
	var has_air := block.size() >= 4
	var sent_roll: Vector4 = block[4] if block.size() >= 5 else Vector4.ZERO
	var vy_tol := 0.16 if air.grounded else 0.05
	var flight_differs := has_air and (int(predicted.get("air", -1)) != int(block[3])
		or absf(sent_velocity.y - float(predicted.get("vy", 0.0))) > vy_tol
		or not sent_roll.is_equal_approx(predicted.get("roll", Vector4.ZERO)))
	if prediction_drift <= reconcile_tolerance() and not flight_differs:
		return
	prediction_corrections += 1
	if prediction_drift > RIG_DRAW_LIMIT:
		# A teleport (including entry to an island), not a stride. Movement
		# predicted on the old ground is not a path on the new ground.
		_anchor_prediction(state)
		return
	# Keep the unacknowledged input: the host may still need it repeated.
	if not _rig_drawn_ready:
		# Anchor the model to the pose it is actually drawn at *before* the body
		# takes the authority's: anchoring after the shift would hop it.
		_rig_drawn = rig.global_position
		_rig_drawn_ready = true
	var before := position
	if has_air:
		# Restore exactly what the host spent at ACK; re-evaluate each later
		# edge from collision. Never replay stamina, contacts, hits or sounds.
		position = pose
		velocity = sent_velocity
		_restore_flight(int(block[3]))
		roll.reset()
		if sent_roll.w > 0.5:
			roll.active = true
			roll.direction = Vector3(sent_roll.x, 0.0, sent_roll.y)
			roll.progress = sent_roll.z
		var saved_slide_active: bool = slide.active
		var saved_slide_progress: float = slide.progress
		var saved_slide_dir: Vector3 = slide.direction
		for frame in _prediction.records:
			if not frame.has("pos") or not frame.has("motion"):
				continue
			var dt := float(frame.dt)
			var word := int(frame.jump)
			if word != 0 and (word >> 2) == _flight_epoch and bool(frame.get("jump_unlocked", false)) \
					and crouch.can_stand():
				_arm_takeoff((word & 3) == AirJump.Edge.ROLL, frame.dir, frame.facing)
			roll.advance(dt, air.grounded)
			_integrate(dt, frame.motion, actors, true)
			frame.pos = position
			frame.air = _flight_word()
			frame.vy = velocity.y
			frame.roll = _roll_baseline()
		slide.active = saved_slide_active
		slide.progress = saved_slide_progress
		slide.direction = saved_slide_dir
		if state.has("air"):
			air.capacity = AirJump.packed_capacity(int(state.air))
	else:
		# A pose-only acknowledgement has no flight state to replay.
		position += shift
		var has_later_pose := false
		for frame in _prediction.records:
			if frame.has("pos"):
				frame.pos = Vector3(frame.pos) + shift
				has_later_pose = true
		if not has_later_pose:
			velocity = sent_velocity
	_rig_offset = (_rig_offset + before - position).limit_length(RIG_GLIDE_LIMIT)

func _restore_flight(word: int) -> void:
	_flight_epoch = word >> 8
	air.restore(word & 255)
	_last_contact_position = position

## The disagreement worth correcting: a couple of frames of the body's own
## travel, so a tick of phase between the peer's frame numbering and the
## authority's tick is absorbed instead of snapping the body backwards.
func reconcile_tolerance() -> float:
	var travel: float = _last_motion.length() * get_physics_process_delta_time()
	return clampf(maxf(RECONCILE_DISTANCE,travel*RECONCILE_SLACK_FRAMES),
		RECONCILE_DISTANCE,RECONCILE_MAX_DISTANCE)

## How far behind the host this peer was drawing the world when it acted, in
## ticks. The host rewinds its hitboxes by exactly this much.
func lag_ticks(server_tick: int, limit: int) -> int:
	if view_tick < 0 or server_tick < 0:
		return 0
	return clampi(server_tick - view_tick,0,limit)

## A travelling skill sweeps the lane it has just crossed: after the body moved
## for the tick, every body inside the path arc takes one hit. The activation's
## victim set is shared with the closing thrust beat, so no body is hit twice.
func _sweep_ability_path(start: Vector3) -> void:
	var effect: Dictionary = ability.active_definition.get("effect", {})
	if not bool(effect.get("path_damage", false)):
		return
	var damage: float = AbilityRules.damage_for(ability.active_definition, rig) * ability.power
	var cleave := 0
	var run = bonus_run()
	if run != null:
		var family := AbilityRules.type_of(ability.active_definition)
		damage *= run.ability_damage_multiplier(family) * run.engine.melee_damage_multiplier()
		cleave = run.ability_cleave(family)
	combat.sweep_ability_lane(start, global_position, ability.direction, float(effect.get("path_radius", 1.0)),
		float(effect.get("path_arc_degrees", 180.0)), damage, float(effect.get("stagger", 0.0)), ability.active_victims, cleave,
		ability.active_definition.element, ability.strike)

func _separation_velocity(actors: Array) -> Vector2:
	# Hard fighter capsules would stop centres 0.6 m apart and shove a close
	# attacker off their aim. Bodies are now soft: a bounded push only grows
	# once the centres are inside 0.46 m, still leaving room to measure a stab.
	const REACH := 0.46
	var origin := Vector2(global_position.x, global_position.z)
	var push := Vector2.ZERO
	for other in actors:
		if other == self or not is_instance_valid(other) or not other.alive:
			continue
		var neighbour: Vector3 = other.global_position
		var offset := origin - Vector2(neighbour.x, neighbour.z)
		var squared := offset.length_squared()
		if squared >= REACH * REACH:
			continue
		var distance := sqrt(squared)
		if distance < 0.001:
			offset = Vector2.from_angle(TAU * float(slot) / 4.0)
		else:
			offset /= distance
		push += offset * (1.0 - distance / REACH)
	return push.limit_length() * 3.2

func _floor_height(point: Vector3) -> float:
	_floor_query.from = point + Vector3(0,1,0)
	_floor_query.to = point - Vector3(0,2,0)
	var hit := get_world_3d().direct_space_state.intersect_ray(_floor_query)
	return float(hit.position.y) if not hit.is_empty() else global_position.y

func gear_bits() -> int:
	var focus_code: int = FOCUS_CODES.get(rig.focus_kind, 0) if rig.focus_active else 0
	return focus_code | ((int(rig.focus_index) & 1) << 3) | ((int(rig.shield_variant) & 3) << 4) \
		| (int(rig.packed_hand_kit) << 6)

func _weapon_index() -> int:
	if rig.staff_active: return rig.staff_index
	match rig.weapon:
		"bow": return rig.bow_index
		"dagger": return rig.dagger_index
		"dual": return rig.dagger_index if rig.main_hand_kind == "dagger" else rig.sword_index
		"sword": return rig.sword_index
	return 0

## The named snapshot is the gameplay API. A datagram carries those same
## values positionally, as the nested animation and ability sheets do.
## Null optional slots distinguish absence from a legitimate zero value.
## Three bytes carry the weapon model and both skill slots. The next two bits are Ambush and Grapple.
## Changing the positional key also changes the session schema handshake.
const BODY_WIRE_KEYS := ["slot", "peer", "position", "velocity", "health", "maxh",
	"ward", "alive", "weapon_skill", "armor", "weapon", "gear", "weapon_blood",
	"stamina", "ability", "animation", "progress", "movement", "aim", "grounded",
	"crouch", "air", "wi", "ack", "sever", "hit", "afflictions", "ember", "throw_cooldown", "defense",
	"floor_pending", "downed_sec", "skills", "boys", "skeletons"]

func pack_body_snapshot() -> Array:
	var flight: Variant = null
	if peer_id != 0:
		_sync_air_capacity()
		flight = _flight_word()
	var ack: Variant = null
	if ack_seq >= 0 and (_ack_air >> 8) == _flight_epoch:
		ack = [ack_seq, ack_position, ack_velocity, _ack_air]
		if _ack_roll.w > 0.5:
			ack.append(_ack_roll)
	var weapon_skill := _weapon_index() | (_skill_code << 8) | (_skill_f_code << 16) \
		| (int(ambushing()) << 24) | (int(skill_effects.grapple.active) << 25)
	var timers := Vector4(combat.skill_f_cooldown, skill_effects.fly_left, skill_effects.avatar_left, skill_effects.root_left)
	return [slot, peer_id, position, velocity, health, max_health, ward_seconds,
		alive, weapon_skill, rig.armor_bits() | (ArmorData.SHIELD_BIT if rig.shield_equipped else 0),
		"staff" if rig.staff_active else rig.weapon, gear_bits(), weapon_blood, stamina, ability.pack_snapshot(),
		rig.pack_animation_state(rig.get_animation_state()), combat.attack_progress, combat.movement_mode,
		combat.aim_point, is_on_floor(), crouch.snapshot(), flight,
		_ward_style if ward_seconds > 0.0 and _ward_style != 0 else null, ack,
		Vector4(_sever.x, _sever.y, _sever.z, 1.0) if not alive and _sever != Vector3.ZERO else null,
		_hit_serial, afflictions.packet(), ember_edge.left if ember_edge.left > 0.0 else null,
		combat.throw_cooldown if combat.throw_cooldown > 0.0 else null, _defense_receipt,
		true if floor_pending else null, snappedf(downed_seconds, 0.1) if downed else null,
		timers if timers != Vector4.ZERO else null, Boys.pack(self) if not is_boy else null,
		Raised.pack(self) if not is_boy else null]

static func unpack_body_snapshot(packed: Array) -> Dictionary:
	if packed.size() != BODY_WIRE_KEYS.size():
		return {}
	var state := {}
	for index in packed.size():
		if packed[index] == null: continue
		var key: String = BODY_WIRE_KEYS[index]
		if key == "weapon_skill":
			var value := int(packed[index])
			var skill := (value >> 8) & 255
			var skill_f := (value >> 16) & 255
			state.weapon_index = value & 255
			state.skill_id = "" if skill == EMPTY_SKILL_CODE else (Skills.IDS[skill] if skill < Skills.IDS.size() else "")
			state.skill_f_id = "" if skill_f == EMPTY_SKILL_CODE else (Skills.IDS[skill_f] if skill_f < Skills.IDS.size() else "")
			state.ambush = bool(value & (1 << 24))
			state.grapple = bool(value & (1 << 25))
		else:
			state[key] = packed[index]
	return state

func snapshot() -> Dictionary:
	return unpack_body_snapshot(pack_body_snapshot())

func apply_snapshot(state: Dictionary, tick: int = -1, actors: Array = []) -> void:
	# Unreliable batches can arrive out of order. Filter per body, not per
	# batch: several datagrams can legitimately share a simulation tick.
	if tick >= 0:
		if tick <= _last_snapshot_tick:
			return
		_last_snapshot_tick = tick
	var replaced := peer_id != int(state.peer)
	peer_id = int(state.peer)
	# The name is static for the match and arrives with the roster, not the tick.
	if state.has("name"):
		display_name = str(state.name)
	var previous_health := health
	var previous_weapon_blood := weapon_blood
	var had_pose := _received_pose
	var next_health := float(state.health)
	var was_downed := downed
	alive = state.alive
	if not is_local:
		floor_pending = bool(state.get("floor_pending", false))
	if not alive or tick < 0 or tick >= int(get_meta(&"receipt_hp_tick", -1)):
		health = next_health
	downed = alive and health <= 0.0
	if downed and state.has("downed_sec"):
		downed_seconds = float(state.downed_sec)
	afflictions.receive(state.get("afflictions"))
	var word := int(state.get("air", 0))
	if predicting and state.has("air"):
		if _flight_epoch != (word >> 8):
			# A different life/seat/run cannot replay a press from this one.
			_reset_flight()
			_restore_flight(word)
			if had_pose:
				_anchor_prediction(state)
		else:
			air.capacity = AirJump.packed_capacity(word)
	crouch.apply_snapshot(state.crouch)
	skill_effects.remote_pull = bool(state.get("grapple", false))
	# Select the pose path with this snapshot's stance, then place any hits
	# and deaths at that pose rather than at the body's previous location.
	_ingest_pose(state,tick,actors,replaced)
	_observe_jump_energy(state, not had_pose or replaced)
	_received_pose = true
	max_health = float(state.get("maxh",max_health))
	ward_seconds = float(state.get("ward",ward_seconds))
	if is_instance_valid(rig):
		_ward_style = clampi(int(state.get("wi", 0)), 0, WARD_IDS.size() - 1)
		rig.set_ward(ward_seconds > 0.0, WARD_IDS[_ward_style])
	var host_stamina := float(state.get("stamina", stamina))
	if prediction_active() and had_pose and not replaced:
		var now_sec := Time.get_ticks_msec() * 0.001
		if absf(stamina - host_stamina) > 14.0 or host_stamina <= 0.01:
			stamina = host_stamina
		elif now_sec > _local_action_until and not run_requested and not combat.blocking:
			stamina = lerpf(stamina, host_stamina, 0.45)
		else:
			stamina = lerpf(stamina, host_stamina, 0.25)
	else:
		stamina = host_stamina
	ability.apply_snapshot(state.get("ability",{}))
	weapon_blood = float(state.get("weapon_blood",weapon_blood))
	var fresh_weapon_blood := 0.0
	if not authoritative and had_pose and not replaced and weapon_blood-previous_weapon_blood > 0.01:
		fresh_weapon_blood = weapon_blood-previous_weapon_blood
	if not authoritative and not CombatReceipts.client_receipt_driven and had_pose and not replaced and previous_health-health > 0.01:
		DamageNumbers.spawn(self, get_aim_position(), previous_health-health, is_local, false,
			("DOWN" if alive else "SLAIN") if health <= 0.0 else "")
		BloodFx.wound(self,rig,get_aim_position(),previous_health-health,false,health <= 0.0,1.0)
		# Every standing body's hurt voice plays on guests too (flat for local,
		# spatial for teammates), matching what Player 1 hears on the host.
		if _voice != null and health > 0.0:
			_voice.damage((previous_health-health) / maxf(max_health, 1.0))
	if was_downed != downed:
		if not downed or not state.has("downed_sec"):
			downed_seconds = 0.0
		if not alive:
			health_state = WarbandContracts.HealthState.DEAD
		elif downed:
			health_state = WarbandContracts.HealthState.DOWNED
		else:
			health_state = WarbandContracts.HealthState.ALIVE
		# The pose and the drip follow the flag here too. A remote body has to
		# lie on the ground and bleed like the one the host put down, and the
		# wire - which carries no presentation flag - is enough to say so.
		if downed:
			_begin_downed_state()
			# Play downed voice and arm bleed moans for BOTH local and teammates.
			if _voice != null:
				_voice.downed()
			downed_started.emit(slot)
		else:
			_clear_downed_state()
			if _voice != null:
				_voice.stood_up()
			downed_ended.emit(slot)
	# A campaign death leaves a corpse on every screen, not a body that disappears
	# the instant the authority says it is over - and a body that joined the scene
	# already dead is lying on the ground like every other one. Idempotent.
	if not alive:
		# A death that took a head with it: the flight rides the wire, and the
		# guest throws that head once.
		if not _head_severed and state.has("sever"):
			var flight: Vector4 = state.sever
			if flight.w > 0.5:
				_sever = Vector3(flight.x, flight.y, flight.z)
				_head_severed = _throw_head(12.0)
		_hold_corpse()
	collision_layer = 4 if alive else 0
	collision_mask = 1 if alive else 0
	var weapon_changed := false
	# Never let an older in-flight Ch 4 pose snapshot clobber a newer Ch 0
	# reliable loadout/starter update applied by receive_warband.
	var gear_current := tick < 0 or tick >= int(get_meta(&"gear_sync_tick", -1))
	if gear_current:
		skill_id = state.get("skill_id", "")
		skill_f_id = state.get("skill_f_id", "")
		var armor_bits := int(state.armor) & ArmorData.PIECE_MASK
		var shield_state := (int(state.armor) & ArmorData.SHIELD_BIT) != 0
		if rig.armor_bits() != armor_bits:
			rig.set_armor_bits(armor_bits)
		var prev_weapon := str(rig.weapon)
		var prev_staff := bool(rig.staff_active)
		var prev_bow := int(rig.bow_index)
		var kind := str(state.weapon)
		var index := int(state.weapon_index)
		var mode := "sword" if kind == "staff" else kind
		var gear := int(state.gear)
		var hands := gear >> 6
		if hands != rig.packed_hand_kit or (mode == "dual" and rig.weapon != mode):
			SeatLoadout.restore_hands(rig, hands)
		if rig.weapon != mode:
			rig.set_weapon(mode)
		if kind != "staff" and rig.staff_active:
			rig.set_staff(0, false)
		match kind:
			"bow":
				if rig.bow_index != index: rig.set_bow(index)
			"dagger":
				if rig.dagger_index != index: rig.set_dagger_index(index)
			"sword":
				if rig.sword_index != index: rig.set_sword(index)
			"staff":
				if not rig.staff_active or rig.staff_index != index: rig.set_staff(index, true)
		weapon_changed = prev_weapon != str(rig.weapon) or prev_staff != bool(rig.staff_active) \
			or (str(rig.weapon) == "bow" and prev_bow != int(rig.bow_index))
		if gear != _gear_bits:
			_gear_bits = gear
			var focus_code := gear & 7
			rig.set_off_focus(str(FOCUS_KINDS.get(focus_code, "")), (gear >> 3) & 1, focus_code != 0)
			rig.set_shield_variant((gear >> 4) & 3)
		if rig.shield_equipped != shield_state:
			rig.set_shield(shield_state)
	if fresh_weapon_blood > 0.0:
		BloodFx.stain_weapon(rig,fresh_weapon_blood)
	if not alive:
		_reset_rig_glide()
		reset_stance()
	rig.local_locomotion = prediction_active()
	if rig.local_locomotion:
		# Local prediction owns live aim, yaw, crouch/slide/strafe/roll and basic
		# combat animations so 20 Hz RTT-lagged snapshots never rewind the
		# guest's character. Authoritative host states (STAGGER, ABILITY,
		# BANDAGE, DRINK, weapon swap, or host-driven extra attacks when idle)
		# still take over cleanly.
		var anim_dict: Dictionary = Archer.unpack_animation_state(state.animation) \
			if typeof(state.animation) == TYPE_ARRAY else state.animation
		var host_phase := str(anim_dict.get("phase", "READY"))
		rig.extra_attack_rate = float(anim_dict.get("extra_rate", 1.0))
		var saved_aim: Vector3 = combat.aim_point
		var now_sec := Time.get_ticks_msec() * 0.001
		var host_locks_pose: bool = host_phase in ["STAGGER", "BANDAGE", "DRINK"] \
			or ability.locks_actions() or weapon_changed \
			or (host_phase == "ABILITY" and not (ability.casting_spell and rig.is_ability() and now_sec <= _local_action_until)) \
			or (host_phase == "GUARD" and not combat.blocking and now_sec > _local_action_until)
		if host_locks_pose:
			if host_phase in ["STAGGER", "BANDAGE", "DRINK"] or ability.locks_actions():
				combat.stop_block()
			rig.apply_animation_state(anim_dict)
			if host_phase in ["ABILITY", "GUARD"] or ability.active:
				combat.blocking = rig.is_blocking()
			if host_phase == "STAGGER":
				combat.stagger_time = maxf(rig._hit_react, afflictions.petrify_left)
			else:
				combat.stagger_time = afflictions.petrify_left
			if not ability.locks_actions() and host_phase != "STAGGER" and saved_aim.is_finite():
				combat.aim_point = saved_aim
				rig.aim_at(saved_aim, false)
		else:
			if rig.phase == "ABILITY" and not ability.active and now_sec > _local_action_until:
				rig.cancel_ability()
			if rig.is_consuming():
				rig.end_consumable()
			if rig._hit_react > 0.0:
				rig.set_hit_react(0.0)
			combat.stagger_time = afflictions.petrify_left
			# Host-initiated roguelite bonus/extra attacks when local guest is idle
			# (never replay RTT-delayed echoes of the guest's own normal actions).
			if rig.extra_attack_rate > 1.01 and now_sec > _local_action_until and rig.phase == "READY" \
					and not combat.blocking and host_phase not in ["READY", "GUARD", "STRAFE"]:
				rig.apply_animation_state(anim_dict)
				if saved_aim.is_finite():
					combat.aim_point = saved_aim
					rig.aim_at(saved_aim, false)
	else:
		# Apply remote combat/animation state immediately on snapshot arrival so
		# bow draws, releases, swings and staff casts stay synchronized with live
		# Ch 1/Ch 3 projectile births and CombatReceipts (while `_timeline` keeps
		# root translation smoothly interpolated with zero sawtooth drift).
		_apply_remote_pose(state, velocity, tick)
	var timers: Vector4 = state.get("skills", Vector4.ZERO)
	var local_busy := prediction_active() and Time.get_ticks_msec() * 0.001 <= _local_action_until
	for i in 2:
		var cd := timers.x if i else float(state.get("throw_cooldown", 0.0))
		var predicted: float = combat.skill_cooldown(bool(i))
		if not prediction_active() or cd > predicted + 0.15 or (not local_busy and absf(cd - predicted) > 0.10):
			combat.set_skill_cooldown(bool(i), cd)
	if gear_current:
		ember_edge.receive(self, float(state.get("ember", 0.0)))
		skill_effects.receive(self, bool(state.get("ambush", false)), timers.y, timers.z)
		skill_effects.root_left = timers.w
		if not is_boy: Boys.receive(self, state.get("boys"), tick)
		if not is_boy: Raised.receive(self, state.get("skeletons"), tick)
	if not authoritative and alive and not downed and rig.local_locomotion:
		AbilitySignatures.observe_pose(get_parent() as Node3D, rig, tick, ability)
	if not authoritative:
		HitFeedback.observe(self, int(state.get("hit", _hit_serial)), not had_pose or replaced, rig)
		# The first pose seeds the count. Later packets can recover a missed
		# confirmation without replaying it when the same pose is repeated or
		# when the immediate CombatReceipts defense packet already announced it.
		var receipt := int(state.get("defense", _defense_receipt))
		if not had_pose or replaced:
			_defense_receipt = receipt
		elif receipt > _defense_receipt:
			_defense_receipt = receipt
			if alive and not downed and Time.get_ticks_msec() * 0.001 - _receipt_defense_time > 0.35:
				defense_confirmed.emit(bool(receipt & 1))
	if not alive:
		HitFeedback.stop(self)

func _observe_jump_energy(state: Dictionary, reset: bool) -> void:
	var word := int(state.get("air", 0))
	var previous := _jump_fx_word
	_jump_fx_word = word
	# Owners already drew the predicted press. A new life/seat is a baseline,
	# not a takeoff; unchanged snapshots and reconciliation cannot repeat it.
	if authoritative or predicting or reset or previous < 0 or not alive or downed \
			or (previous >> 8) != (word >> 8) or (word & 1) != 0:
		return
	var spent := (word >> 1) & 7
	var kick := spent > ((previous >> 1) & 7) and spent < AirJump.UNLANDED
	if kick:
		JumpEnergy.spawn(get_parent() as Node3D, rig.global_position)

func _apply_remote_pose(pose: Dictionary, vel: Vector3, pose_tick: int) -> void:
	_applied_payload_tick = pose_tick
	if pose.has("crouch"):
		crouch.apply_snapshot(pose.crouch)
	rig.set_crouch(crouch.crouch_amount)
	rig.receive_locomotion(vel, bool(pose.get("grounded", true)) and Archer.animation_roll(pose.animation) < 0)
	rig.apply_animation_state(pose.animation)
	combat.attack_progress = pose.progress
	combat.movement_mode = pose.movement
	combat.aim_point = pose.aim
	combat.blocking = rig.is_blocking()
	combat.block_time = 0.0
	if predicting:
		combat.stagger_time = maxf(rig._hit_react, afflictions.petrify_left)
	if not authoritative and alive and not downed and pose_tick >= 0:
		AbilitySignatures.observe_pose(get_parent() as Node3D, rig, pose_tick, ability)


## Routes one authoritative pose. A predicting body reconciles against the
## acknowledgement; every other body feeds the delay buffer its render reads.
func _ingest_pose(state: Dictionary, tick: int, actors: Array, replaced: bool) -> void:
	_timeline_discontinuity = false
	var active := prediction_active()
	var switched := active != _predicted_last
	var from_buffer := _timeline_ready
	if switched or replaced:
		_timeline_ready = false
		_predicted_last = active
		_applied_payload_tick = -1
	var target: Vector3 = state.position
	var sent_velocity: Vector3 = state.velocity
	if active:
		if switched or replaced or not _received_pose:
			# With no predicted path (e.g. after a grapple), start at the host's
			# pose. But a newly seated guest may already be walking: the first
			# snapshot can predate ALL those inputs. Only an ack can correct them.
			if from_buffer or _prediction.records.is_empty() or not _prediction.records[-1].has("pos"):
				_anchor_prediction(state)
		_pending_state = state
		return
	_pending_state = {}
	if switched:
		_reset_rig_glide()
	_timeline.floor_delay_ticks = clampf(interp_delay/_timeline.tick_seconds,
		NetReplication.SnapshotTimeline.MIN_DELAY_TICKS,
		NetReplication.SnapshotTimeline.MAX_DELAY_TICKS)
	# Allow fast rolls, slides and dashes across 1-2 dropped packets without
	# false-teleporting; real teleports/respawns still jump well past this.
	_timeline.discontinuity_metres = 2.2
	var stamp := _pose_tick(tick)
	if replaced or not _timeline_ready:
		_timeline.reset_to(target, sent_velocity, 0.0, stamp, _pose_now())
		_timeline_ready = true
		_timeline_discontinuity = true
		position = target
		velocity = sent_velocity
		rig.cut_locomotion()
		return
	var restarts: int = _timeline.restarts
	_timeline.push(stamp, target, sent_velocity, 0.0, _pose_now())
	if _timeline.restarts != restarts:
		# This is already a timeline cut, not a displacement for the next draw.
		_timeline_discontinuity = true
		position = target
		rig.cut_locomotion()
	velocity = sent_velocity

## Cut to a new authoritative baseline while retaining the raw input the host
## may still be missing. None of the old-space predicted poses are comparable.
func _anchor_prediction(state: Dictionary) -> void:
	position = state.position
	velocity = state.velocity
	if state.has("air"):
		_restore_flight(int(state.air))
	_reset_rig_glide()
	for frame in _prediction.records:
		frame.erase("pos")

func _pose_now() -> float:
	return Time.get_ticks_msec()/1000.0

func _pose_tick(tick: int) -> int:
	return tick if tick >= 0 else _timeline.newest_tick() + 1

func _process(delta: float) -> void:
	Perf.begin("body.process")
	# The body's voice: the local body's own lines play flat - they are the ears
	# they come from - and every other body's are placed where it stands. The flag
	# is read here rather than at creation because the scene seats `is_local`
	# after the body is in the tree.
	if _voice != null:
		_voice.flat = is_local
		_voice.tick(delta)
	if not authoritative and _received_pose and not prediction_active():
		var before := position
		_timeline.advance(delta)
		var sample: Dictionary = _timeline.sample()
		position = sample.pos
		velocity = sample.vel
		if alive and not downed:
			rig.set_playout_travel((position-before)/maxf(delta,0.0001))
			_bloody_feet.update(delta, self, rig)
			_footsteps.update(delta, self, rig, false)
	_tick_downed_presentation(delta)
	if not is_boy:
		_update_body_marks()
	Perf.end()


func _build_body_marks() -> void:
	_label = Label3D.new()
	_label.position.y = 2.12 * body_scale()
	_label.font_size = 44
	_label.pixel_size = 0.0038
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.outline_size = 5
	_label.outline_modulate = Color("292222")
	rig.add_child(_label)
	if _contact_plane == null:
		_contact_plane = PlaneMesh.new()
		_contact_plane.size = Vector2(0.81, 0.73)
	_contact_mark = MeshInstance3D.new()
	_contact_mark.name = "BootContact"
	_contact_mark.mesh = _contact_plane
	_contact_mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_contact_mark.hide()
	add_child(_contact_mark)
	# The cached physics result has both point and normal, without allocating a
	# hit Dictionary per draw. Sample the drawn boots, including replica glide.
	_contact_ray = RayCast3D.new()
	_contact_ray.position.y = 0.28
	_contact_ray.target_position = Vector3.DOWN * 1.65
	_contact_ray.collision_mask = 1
	_contact_ray.enabled = not is_boy
	rig.add_child(_contact_ray)


static func _contact_ink(style: int) -> ShaderMaterial:
	if not _contact_inks.has(style):
		var material := ShaderMaterial.new()
		material.shader = CONTACT_SHADER
		var ink := Color.TRANSPARENT
		if style >= 0:
			ink = RING_COLOURS[style].lerp(Color("aa9872"), 0.24)
			ink.a = 0.71
		material.set_shader_parameter(&"ink", ink)
		_contact_inks[style] = material
	return _contact_inks[style]


func _update_body_marks() -> void:
	# is_local follows the possession router on this peer. Neither authority
	# nor being followed by a spectator makes this the viewer's own body.
	var style := -1 if is_local else posmod(slot, RING_COLOURS.size())
	if style != _mark_style:
		_mark_style = style
		_label.visible = not is_local and not is_boy
		if style >= 0:
			_label.modulate = RING_COLOURS[style].lerp(Color("e1d7bb"), 0.55)
		_contact_mark.material_override = _contact_ink(style)
	var hp := int(health)
	if not is_local and (hp != _label_hp or display_name != _label_name):
		_label_hp = hp
		_label_name = display_name
		_label.text = "%s  %d" % [display_name, hp]
	if _contact_ray.enabled != alive:
		_contact_ray.enabled = alive
	if not alive or ambushing() or not _contact_ray.is_colliding():
		_contact_mark.hide()
		return
	var normal := _contact_ray.get_collision_normal()
	var hit := _contact_ray.get_collision_point()
	var feet: Vector3 = rig.global_position
	var offset := feet - hit
	# A teleport can arrive between physics ticks. Don't carry a patch of the
	# last island into the new one; the next physics sample will place it.
	if normal.y < 0.55 or offset.length_squared() > 2.1:
		_contact_mark.hide()
		return
	var gap := offset.dot(normal) / normal.y
	if gap < -0.16 or gap > 1.32:
		_contact_mark.hide()
		return
	# Stay on the sampled plane between physics poses. The extra clearance is
	# for Hearthstead's render-only stones (tops 5 cm above its collider).
	var back: Vector3 = rig.global_basis.x.cross(normal).normalized()
	var footprint := Basis(normal.cross(back), normal, back)
	var weight := 1.0 - smoothstep(0.10, 1.34, gap)
	_contact_mark.global_transform = Transform3D(footprint.scaled(Vector3.ONE * maxf(weight, 0.02)),
		feet + Vector3.UP * (0.067 - gap))
	_contact_mark.show()
