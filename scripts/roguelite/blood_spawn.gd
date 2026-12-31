extends CharacterBody3D
## Sole simulation owner. The batched visual samples this body's clock; it never
## decides a contact. Replicas only play poses and cannot enter the combat path.

signal defeated(enemy, reward: int)
signal ruptured(enemy, at: Vector3, radius: float)
signal hatchling_born(spec: Dictionary, at: Vector3)

const Visual = preload("res://scripts/roguelite/blood_spawn_visual.gd")
const Fx = preload("res://scripts/roguelite/blood_spawn_fx.gd")
const Blast = preload("res://scripts/roguelite/blood_spawn_blast.gd")
const DamageNumbers = preload("res://scripts/damage_numbers.gd")
const CombatReceipts = preload("res://scripts/warband/combat_receipts.gd")
const Hitbox = preload("res://scripts/hitbox.gd")
const NetReplication = preload("res://scripts/net_replication.gd")
const Senses = preload("res://scripts/mob_senses.gd")
const MobSteering = preload("res://scripts/mob_steering.gd")
const MobLod = preload("res://scripts/mob_lod.gd")
const Elements = preload("res://scripts/elements.gd")
const Brood = preload("res://scripts/roguelite/blood_spawn_brood.gd")
const RankBody = preload("res://scripts/roguelite/elites/rank_body.gd")
const Combat = preload("res://scripts/combat.gd")
const VoiceEmitter = preload("res://scripts/audio/voice_emitter.gd")

const RADIUS := Brood.BASE_RADIUS
const HEIGHT := Brood.BASE_HEIGHT
const STRIDE_METRES := 0.64
const GAIT_PLAYBACK_RATE := 0.40
const GRAVITY := 22.0
const BITE_START := 1.70
const ATTACK_HEIGHT := 0.98
const SNAP := 0.60
const ARM_REACH := 1.85
# The reach of the actual moving tooth/nail comes from the bake. This is
# the quarry's torso radius and a small allowance for the blade's width.
const CONTACT_PAD := 0.43
const FLINCH_GRACE := 0.95 # Longer than the ranger's longest 0.62s stagger.
const BUCK_SLIDE := 0.18
const BLAST_RADIUS := 3.4
const FUSE_SECONDS := 1.05  # No difficulty scaling on the escape window.
const DEATH_SECONDS := 0.5
const HOLD_SECONDS := 1.4
const EMERGE_SECONDS := 0.24
const HIT_SECONDS := 0.19
const LOAD_SECONDS := 0.80
const BIRTH_BEAT := 0.205
const CRAWL_SECONDS := 0.72
const MAW_CLOSE_SECONDS := 0.34
const FAN_YAWS := [0.0, 0.85, -0.85, 1.70, -1.70, PI]

static var _shell: CylinderShape3D
static var _contact_volume: CapsuleShape3D
static var _contact_query: PhysicsShapeQueryParameters3D

class Stroke:
	var edge := PackedVector3Array()
	var lower := PackedVector3Array()
	var upper := PackedVector3Array()
	var impact: float
	var seconds: float
	var approach: float
	var shoulder_yaw := 0.0
	var nail_reach := 0.0
	var crown_height: float

static var _strokes: Array[Stroke] = []

static func _read_strokes() -> void:
	if not _strokes.is_empty():
		return
	# The arm arcs and the head's buck are not a second, hand-estimated
	# hitbox rig. Measure the swept striking vertex in the *decoded* VAT.
	var book: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Visual.ART + "blood_spawn.json"))
	for entry: Dictionary in book.forms:
		var clip: Dictionary = entry.clips.stroke
		var stroke := Stroke.new()
		stroke.impact = float(clip.impact_phase)
		stroke.crown_height = float(entry.animated_bounds_m.max[1])
		stroke.seconds = float(clip.duration_s)
		for pair: Array in entry.clips.bite.contact_teeth_m:
			var lo: Array = pair[0]
			var hi: Array = pair[1]
			stroke.lower.append(Vector3(lo[0], lo[1], lo[2]))
			stroke.upper.append(Vector3(hi[0], hi[1], hi[2]))
		for p: Array in clip.contact_path_m:
			stroke.edge.append(Vector3(p[0], p[1], p[2]))
		var tip := stroke.edge[-1]
		if int(entry.id) != 0:
			stroke.shoulder_yaw = atan2(tip.x, -tip.z)
			stroke.nail_reach = Vector2(tip.x, tip.z).length()
		var slide := BUCK_SLIDE if int(entry.id) == 0 else 0.0
		var depth := sqrt(maxf(0.0, CONTACT_PAD * CONTACT_PAD - tip.x * tip.x))
		stroke.approach = clampf(-tip.z + slide + depth * 0.58, 0.85, 1.6)
		_strokes.append(stroke)

var alive := true
var health := 28.0
var max_health := 28.0
var _hit_serial := 0
var replica := false
var state := "EMERGE"
var last_hitter := -1
var player: Node3D
var targets: Array = []
var form := 0
var volatile_body := false
var fast := false
var phase_seed := 0
var matriarch := false
var hatchling := false
var body_size := 1.0
var _voice: VoiceEmitter
var _litter: Brood.Litter
var _brood_spent := false
var _born := 0
var _next_birth := 0.0
var _probe_after := -1
var _fan_index := 0
var _fan_turn := INF
var _last_delivery := 0.0
var _crawl_start := Vector3.ZERO
var _crawl_lip := Vector3.ZERO
var _crawl_end := Vector3.ZERO
var _mother_name := ""
var _mother: CharacterBody3D
var safe_center := Vector3.ZERO
var safe_radius := 0.0
var _sanctuaries := PackedVector3Array()

var _speed := 4.225
var _accel := 10.0
var _bite_seconds := 0.66
var _stroke_seconds := 0.8
var _stroke: Stroke
# Count attempts, not successful hits. An interrupted or dodged swing also
# spends its turn, and a re-streamed pose keeps the same local sound receipt.
var _attempt := 0
var _heard := -1
var _set_foot_attempt := -1
var _set_foot_left := 0.0
var _recovery := 0.50
var _damage := 8.0
var _blast_damage := 46.0
var _age := 0.0
var _hit_seconds := HIT_SECONDS
var _retry := 0.0
var _blocked_quarry: Node3D # A failed strike line, throttled by _retry.
var _stride := 0.0
var _squash := 0.0
var _prey: Node3D
var _heading := Vector3.FORWARD
var _charge_left := 0.0
var _launched := false
var _snapped := false
var _pending_impact := Vector3.ZERO
var _achieved := Vector3.ZERO
var _motion_rate := 1.0
# Exceptional contacts only: a crowd mate one fell ON is not walkable terrain.
var _supports: Array[CharacterBody3D] = []
var _steering := MobSteering.new()
var _wall := Vector3.ZERO
var _wall_tangent := Vector3.ZERO
var _wall_left := 0.0
# A jam is evidence from the last real sweep, not a list of nearby actors.
var _kin_blocker: CharacterBody3D
var _pass_side := Vector3.ZERO
var _pass_goal := 0.0
var _pass_until := 0.0
var _pass_after := 0.0
var _ledge_probe := 0.0
var _ledge_dir := Vector3.ZERO
var _foot_ray := PhysicsRayQueryParameters3D.new()
var _ground_drop := 0.0
var _handle
var _warning: Node
var _received := false
var _last_tick := -1
var _timeline: NetReplication.SnapshotTimeline
var _pose_floor := -1 # Immediate wounds must not roll back into a pending bite.
var _burst_shown := false
var _replica_normal := Vector3.ZERO
var _birth_fx: Fx.Birth
var _arrival_fx: Node3D
var _arrival_shown := false


## An explicit practice rank, never the wave's elite bookkeeping flag (the
## Matriarch already pays its own pool and speed). Both seats use the spec.
static func size_for_spec(spec: Dictionary) -> float:
	if spec.get("hatchling", false): return Brood.MINI_SIZE
	if spec.get("matriarch", false): return Brood.MAW_SIZE
	var rank := str(spec.get("rank", "normal"))
	return RankBody.size(rank == "boss") if rank in ["elite", "boss"] else 1.0


func configure(spec: Dictionary, life: float, rate: float, damage_scale: float) -> void:
	form = clampi(int(spec.get("form", 0)), 0, 3)
	hatchling = bool(spec.get("hatchling", false))
	matriarch = not hatchling and bool(spec.get("matriarch", false))
	body_size = size_for_spec(spec)
	volatile_body = not (matriarch or hatchling) and bool(spec.get("volatile", false))
	fast = matriarch or bool(spec.get("fast", false))
	if matriarch:
		form = 0 # Gullet: a continuous shovel jaw and a low, planted creeping sole.
	elif hatchling and spec.has("mother"):
		_crawl_start = spec["jaw_at"]
		_crawl_lip = spec["lip_foot"]
		_crawl_end = spec["crawl_to"]
		_mother_name = str(spec["mother"])
		state = "CRAWL"
	phase_seed = int(spec.get("seed", 0))
	_steering.bias = 1.0 if posmod(phase_seed, 2) == 0 else -1.0
	_steering.gravity = GRAVITY
	_ledge_probe = float(posmod(phase_seed, 6)) / 60.0
	_foot_ray.collision_mask = 1
	safe_center = spec.get("safe_center", Vector3.ZERO)
	safe_radius = maxf(float(spec.get("safe_radius", 0.0)), 0.0)
	var extra: PackedVector3Array = spec.get("safe_posts", PackedVector3Array())
	_sanctuaries = extra.duplicate()
	_sanctuaries.append(safe_center)
	_steering.lane_allowed = _shop_lane_allowed if safe_radius > 0.0 else Callable()
	var pace := clampf(rate, 0.65, 1.5)
	max_health = (22.0 if fast else 28.0) * maxf(0.05, life)
	if matriarch:
		max_health *= 4.0
	health = max_health
	_speed = (6.825 if fast else 4.225) * pace
	_accel = (17.0 if fast else 10.0) * pace
	if matriarch:
		_speed *= 1.14
		_accel *= 1.25
	_bite_seconds = (0.54 if fast else 0.66) / pace
	_read_strokes()
	_stroke = _strokes[form]
	if matriarch:
		_litter = Brood.Litter.new(_stroke.lower[0].lerp(_stroke.upper[0], 0.5))
		_litter.count = int(spec.get("litter_count", Brood.LITTER_COUNT))
	_stroke_seconds = maxf(0.62, _stroke.seconds * (0.88 if fast else 1.0) / pace)
	_recovery = (0.40 if fast else 0.50) / pace
	_damage = (6.5 if fast else 8.0) * maxf(0.0, damage_scale)
	if matriarch:
		_damage *= 2.7
	_blast_damage = 46.0 * maxf(0.0, damage_scale)
	if not matriarch and not hatchling and body_size != 1.0:
		var boss := str(spec.rank) == "boss"
		var rank_pace := RankBody.pace(boss)
		max_health *= 3.1 if boss else 1.9
		health = max_health
		_damage *= RankBody.power(boss)
		_blast_damage *= RankBody.power(boss)
		_speed *= rank_pace
		_accel *= rank_pace
		_bite_seconds /= rank_pace
		_stroke_seconds /= rank_pace
		_recovery /= rank_pace
	_stride = float(posmod(phase_seed, 997)) / 997.0


## Apply after configure's pace cap and rank, not to the bite or birth clocks.
func apply_trial(speed: float, damage: float) -> void:
	_speed *= speed
	_accel *= speed
	_damage *= damage
	_blast_damage *= damage


# Prepared replicas leave the private viewport before joining the live field.
# Draw slots belong to a viewport, not to the one-time hurtbox setup below.
func _enter_tree() -> void:
	_handle = Visual.bind_body(self, form, volatile_body, phase_seed, body_size)
	if replica and _received:
		_present()


func _ready() -> void:
	if _stroke == null:
		_read_strokes()
		_stroke = _strokes[form]
		_stroke_seconds = _stroke.seconds
	add_to_group("blood_spawn")
	add_to_group(Senses.GROUP)
	_voice = VoiceEmitter.create("blood_spawn", self, false, int(phase_seed * 1000.0))
	collision_layer = 0 if replica else 2
	collision_mask = 0 if replica else (1 | 2 | 4)
	floor_snap_length = 0.24
	floor_max_angle = deg_to_rad(46.0)
	platform_floor_layers = 1
	max_slides = 4
	# Flat flanks resolve a shoulder collision sideways instead of lifting the
	# next blob onto a spherical shell. Only gravity and a committed hop lift it.
	if _shell == null:
		_shell = CylinderShape3D.new()
		_shell.radius = RADIUS
		_shell.height = HEIGHT
	var hurtbox := CollisionShape3D.new()
	hurtbox.name = "Hurtbox"
	hurtbox.position.y = HEIGHT * body_size * 0.5
	if body_size == 1.0:
		hurtbox.shape = _shell
	else:
		var sized := CylinderShape3D.new()
		sized.radius = RADIUS * body_size
		sized.height = HEIGHT * body_size
		hurtbox.shape = sized
	add_child(hurtbox)
	if state == "CRAWL" and not replica:
		# The child really travels from the lip, not from a locally guessed
		# replica transform. Ignore kin during the short, swept exit only.
		collision_mask = 1
		_mother = get_parent().get_node_or_null(NodePath(_mother_name)) as CharacterBody3D
		if is_instance_valid(_mother):
			add_collision_exception_with(_mother)
			_mother.add_collision_exception_with(self)
		var lane := _flat(_crawl_lip - _crawl_start)
		global_basis = Basis(Vector3.UP, atan2(-lane.x, -lane.z))
	if replica:
		mark_replica()
	_present()


func _exit_tree() -> void:
	_release_mother()
	if _handle != null:
		_handle.release()
		_handle = null


## Clear the tallest authored pose. A default humanoid nameplate at 2.6 m
## would hang across the open maw exactly when the children are emerging.
func rank_tag_height() -> float:
	return _stroke.crown_height * body_size + 0.42


func get_aim_position() -> Vector3:
	return global_position + Vector3.UP * (HEIGHT * body_size * 0.5)


func contact_normal() -> Vector3:
	if replica:
		return _replica_normal if _received else Vector3.ZERO
	return get_floor_normal() if is_on_floor() and _supports.is_empty() else Vector3.ZERO


func contact_drop() -> float:
	return _ground_drop


func _protected(at: Vector3, padding := 0.0) -> bool:
	if safe_radius > 0.0:
		var limit2 := (safe_radius + padding) * (safe_radius + padding)
		for post in _sanctuaries:
			if _flat(at - post).length_squared() <= limit2:
				return true
	return false


func _shop_lane_allowed(at: Vector3, step: Vector3) -> bool:
	return _shop_fraction(at, step) >= 1.0


func _shop_fraction(at: Vector3, step: Vector3) -> float:
	# Clip the *same* horizontal segment at the first inflated disc it enters.
	# Projecting a new direction off one desk could send it into the next one.
	var radius := safe_radius + (BLAST_RADIUS if volatile_body else RADIUS * body_size) + 0.03
	var length2 := step.length_squared()
	var fraction := 1.0
	for post in _sanctuaries:
		var radial := _flat(at - post)
		var inward := -radial.dot(step)
		if inward <= 0.0:
			continue
		var clearance := radial.length_squared() - radius * radius
		if clearance <= 0.0:
			return 0.0
		var discriminant := inward * inward - length2 * clearance
		if discriminant > 0.0:
			fraction = minf(fraction, clearance / (inward + sqrt(discriminant)))
	return fraction


static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


func _eligible(body) -> bool:
	return Senses.can_target(body) and body != self and Blast.living(body) and not _protected(body.global_position)


func hunt(body: Node3D) -> void:
	if not replica and alive and _eligible(body):
		player = body


func hunting() -> bool:
	return _eligible(player)


func _pick_quarry() -> void:
	if _eligible(player):
		return
	player = null
	var nearest := INF
	for body in targets:
		if not _eligible(body):
			continue
		var distance := global_position.distance_squared_to(body.global_position)
		if distance < nearest:
			player = body
			nearest = distance


func _enter(next: String) -> void:
	if state == "CHASE":
		_kin_blocker = null
		_pass_side = Vector3.ZERO
		_pass_after = 0.0
	if state == "FUSE" and next != "FUSE":
		_clear_warning()
	if state == "BITE" or state == "STROKE":
		_prey = null
		_charge_left = 0.0
	state = next
	if not replica and _voice != null and next in ["STROKE", "BITE", "FUSE"]:
		_voice.say("attack")
	if next not in ["MAW_LOAD", "MAW_OPEN"]:
		_clear_birth_fx()
	_age = 0.0


func _clear_warning() -> void:
	if is_instance_valid(_warning):
		_warning.queue_free()
	_warning = null


func _clear_birth_fx() -> void:
	if is_instance_valid(_birth_fx):
		_birth_fx.hide()
		_birth_fx.queue_free()
	_birth_fx = null


func _present_birth() -> void:
	var admitted := alive and (not replica or _received)
	if admitted and matriarch and state in ["MAW_LOAD", "MAW_OPEN"]:
		if not is_instance_valid(_birth_fx):
			_birth_fx = Fx.birth(self)
		var pose := Visual.Support.pose(global_transform, contact_normal(), _ground_drop, 1.0)
		var jaw := _litter.socket(pose)
		_birth_fx.sample(jaw, -pose.basis.z.normalized(), state == "MAW_LOAD",
			_age / LOAD_SECONDS if state == "MAW_LOAD" else _age)
	else:
		_clear_birth_fx()
	if admitted and hatchling and state == "CRAWL" and not _arrival_shown:
		# A real child constructor/replicated crawl is the receipt. Never
		# predict a birth from the mother's open jaw or its retry timer.
		_arrival_shown = true
		_arrival_fx = Fx.arrival(self, global_position)
	if not admitted and is_instance_valid(_arrival_fx):
		_arrival_fx.hide()
		_arrival_fx.queue_free()
		_arrival_fx = null


func _physics_process(delta: float) -> void:
	# Impact compression releases on the same clock through the collapse;
	# a fatal landing must not squash the baked corpse for its entire hold.
	if not replica or not alive:
		_squash = move_toward(_squash, 0.0, 4.8 * delta)
	if not alive:
		_age += delta
		_present()
		if _age >= HOLD_SECONDS:
			queue_free()
		return
	if replica:
		if _received:
			_replay(delta)
		return
	if _prey != null and not Senses.can_target(_prey):
		_prey = null # Finish the committed lane without following the body.
	_motion_rate = Elements.motion(self)
	if _motion_rate == 0.0:
		_achieved = Vector3.ZERO
		return
	# Hatchlings sweep to absolute keys instead of using velocity. Slow
	# that path's clock, keeping the real delta for measured travel.
	_age += delta * _motion_rate if state == "CRAWL" else delta
	_retry = maxf(0.0, _retry - delta)
	if state == "CRAWL":
		_crawl_out(delta)
		_present()
		return
	if state == "MAW_LOAD" or state == "MAW_OPEN" or state == "MAW_CLOSE":
		# The mother is braced against actual ground, not fixed in space if
		# a platform disappears or a body gets underneath her during the tell.
		_move(Vector3.ZERO, delta)
		if is_on_floor() and _supports.is_empty():
			_birth_step()
		else:
			_enter("RECOVER")
		_present()
		return
	var wanted := Vector3.ZERO
	if state == "CHASE":
		_pick_quarry()
		if is_instance_valid(player):
			wanted = _pursuit(delta)
	elif state == "BITE":
		wanted = _lunge(delta)
	elif state == "STROKE" and form == 0:
		# Travel only on the uncoiling beat. Difference two integrated keys
		# so a late physics tick cannot skip the short release or overshoot.
		var now := smoothstep(5.0 / 15.0, _stroke.impact, _age / _stroke_seconds)
		var last := smoothstep(5.0 / 15.0, _stroke.impact, (_age - delta) / _stroke_seconds)
		wanted = _heading * minf(_charge_left, BUCK_SLIDE * body_size * (now - last)) / delta
	elif state == "EMERGE" and _age >= EMERGE_SECONDS \
			or state == "RECOVER" and _age >= _recovery \
			or state == "HIT" and _age >= _hit_seconds:
		_enter("CHASE")
	if state == "MAW_LOAD": # The commitment tick is planted too.
		_present()
		return
	_move(wanted, delta)
	# Sample contact *after* the swept motion on the authored snap tick, even
	# if a slow tick crossed the landmark. Never replace the committed quarry.
	if state == "BITE" or state == "STROKE":
		var jaw := state == "BITE"
		var seconds := _bite_seconds if jaw else _stroke_seconds
		if not _snapped and _age >= (SNAP if jaw else _stroke.impact) * seconds:
			_snapped = true # Settle before any synchronous damage/reaction callbacks.
			if _eligible(_prey) and not _protected(global_position, RADIUS * body_size) and _melee_contact(_prey, jaw):
				_melee_hit(_prey)
		if alive and (state == "BITE" or state == "STROKE") and _age >= seconds:
			_enter("RECOVER")
	elif state == "FUSE" and _age >= FUSE_SECONDS:
		if not _protected(global_position, BLAST_RADIUS):
			_detonate()
		else:
			_enter("RECOVER")
	_present()


func _strike_post() -> bool:
	if _retry > 0.0 and _blocked_quarry == player:
		return false
	if absf(player.global_position.y - global_position.y) <= ATTACK_HEIGHT * body_size \
			and not _protected(global_position, BLAST_RADIUS if volatile_body else RADIUS * body_size) \
			and Blast.clear_line(get_world_3d().direct_space_state, get_aim_position(), Blast.aim_of(player)):
		_blocked_quarry = null
		return true
	_blocked_quarry = player
	_retry = maxf(_retry, 0.22) # Don't retest the same covered post every tick.
	return false


func _melee_hit(body: Node3D) -> void:
	# Several animals may connect, but not take turns cancelling the same
	# ranger's escape step. Damage/defence still runs for every paid hit;
	# only the optional flinch is shared, and a dodge doesn't spend it.
	if body.has_method("note_attacker"):
		body.note_attacker(self)
	var outcome := Combat.DEFENSE_NONE
	if body is WarbandBody:
		var ranger := body as WarbandBody
		var tick := Engine.get_physics_frames()
		var react := tick >= int(ranger.get_meta(&"_brood_react_after", 0))
		var before := ranger.health
		outcome = ranger.receive_melee(_damage, Blast.SOURCE_ID, global_position, false, react)
		if react and outcome == Combat.DEFENSE_NONE and is_instance_valid(ranger) and ranger.health < before:
			ranger.set_meta(&"_brood_react_after", tick + ceili(FLINCH_GRACE * Engine.physics_ticks_per_second))
	elif body.has_method("receive_melee"):
		outcome = int(body.receive_melee(_damage * Elements.exposure(body, Elements.PHYSICAL), Blast.SOURCE_ID, global_position, false))
	else:
		body.call("take_damage", _damage * Elements.exposure(body, Elements.PHYSICAL), Blast.SOURCE_ID, false)
	if outcome == Combat.DEFENSE_PARRY:
		stagger(Combat.PARRY_STAGGER)
	if outcome in [Combat.DEFENSE_PARRY, Combat.DEFENSE_BLOCK, Combat.DEFENSE_WEAK_BLOCK]:
		var hit_at: Vector3 = body.get_aim_position() if body.has_method("get_aim_position") else body.global_position + Vector3.UP
		var def_kind := CombatReceipts.DefenseKind.PARRY if outcome == Combat.DEFENSE_PARRY else (
			CombatReceipts.DefenseKind.WEAK_BLOCK if outcome == Combat.DEFENSE_WEAK_BLOCK else CombatReceipts.DefenseKind.BLOCK)
		var sfx_event := "parry" if outcome == Combat.DEFENSE_PARRY else "block"
		Sfx.play(sfx_event, hit_at)
		Combat.spawn_impact(get_parent(), hit_at, "parry" if outcome == Combat.DEFENSE_PARRY else "block")
		var def_slot := int(body.slot) if body is WarbandBody else -1
		CombatReceipts.record_defense(hit_at, def_kind, sfx_event, def_slot)


func _melee_contact(body: Node3D, jaw: bool) -> bool:
	if (body.global_position - global_position).dot(_heading) < 0.0:
		return false
	# Query the target's real collider at the decoded closing teeth or claw,
	# on the same supporting plane and with the same mantle load as the draw.
	var at := Visual.Support.pose(global_transform, contact_normal(), _ground_drop, body_size)
	at.basis = at.basis * Basis.from_scale(Vector3(1.0 + 0.14 * _squash,
		1.0 - 0.34 * _squash, 1.0 + 0.14 * _squash))
	if jaw:
		return _edge_touches(body, at, _stroke.lower) or _edge_touches(body, at, _stroke.upper)
	return _edge_touches(body, at, _stroke.edge)


func _edge_touches(body: Node3D, at: Transform3D, path: PackedVector3Array) -> bool:
	if _contact_query == null:
		_contact_volume = CapsuleShape3D.new()
		_contact_query = PhysicsShapeQueryParameters3D.new()
		_contact_query.shape = _contact_volume
		_contact_query.collision_mask = Blast.VICTIM_LAYERS
	_contact_volume.radius = 0.12 * body_size
	var space := get_world_3d().direct_space_state
	var a := at * path[0]
	for i in range(1, path.size()):
		var b := at * path[i]
		var stem := b - a
		_contact_volume.height = stem.length() + 2.0 * _contact_volume.radius
		var axis := Basis(Quaternion(Vector3.UP, stem.normalized())) if not stem.is_zero_approx() else Basis.IDENTITY
		_contact_query.transform = Transform3D(axis, (a + b) * 0.5)
		for hit in space.intersect_shape(_contact_query, 32):
			if hit.collider == body and Blast.clear_line(space, get_aim_position(), b) \
					and Blast.clear_line(space, b, Blast.aim_of(body)):
				return true
		a = b
	return false


func _sound_attempt() -> void:
	if _heard >= _attempt:
		return
	var cue: String
	match state:
		"BITE": cue = "jaw"
		"STROKE": cue = "body" if form == 0 else "claw"
		"FUSE": cue = "prime"
		"MAW_LOAD": cue = "jaw"
		_: return
	_heard = _attempt
	Sfx.brood(cue, get_aim_position())

func _reach(asset_reach: float) -> float:
	# Scale the animal's part of the reach, never the quarry's torso radius.
	return (asset_reach - CONTACT_PAD) * body_size + CONTACT_PAD


func _braced() -> bool:
	return state == "FUSE" or state == "CRAWL" or state.begins_with("MAW_")


func _start_brood(offset: Vector3, delta: float) -> bool:
	if is_finite(_fan_turn):
		basis = Basis(Vector3.UP, rotate_toward(rotation.y, _fan_turn, 4.2 * delta))
		if absf(angle_difference(rotation.y, _fan_turn)) > 0.015: return true
		_fan_turn = INF # recheck the lane after turning, before spending a birth
		_probe_after = -1
	var tick := Engine.get_physics_frames()
	if tick < _probe_after:
		return false
	_probe_after = tick + ceili(0.18 * Engine.physics_ticks_per_second)
	var space := get_world_3d().direct_space_state
	_litter.query.exclude = [get_rid()] # The socket may overlap ONLY its own mother.
	if absf(player.global_position.y - global_position.y) > 2.5 or not Blast.clear_line(
			space, get_aim_position(), Blast.aim_of(player)):
		return false
	var yaw := atan2(-offset.x, -offset.z) if not offset.is_zero_approx() else rotation.y
	# One bounded patch per probe. In a tight corner try the next heading
	# on a later step, not six fans of physics casts in a single frame.
	var birth_yaw := yaw + float(FAN_YAWS[_fan_index])
	var pose := Visual.Support.pose(Transform3D(Basis(Vector3.UP, birth_yaw), global_position),
		contact_normal(), _ground_drop, 1.0)
	if not _litter.has_room(space, pose):
		_fan_index = (_fan_index + 1) % FAN_YAWS.size()
		return false
	if absf(angle_difference(rotation.y, birth_yaw)) > 0.07:
		_fan_turn = birth_yaw
		return true
	_fan_index = 0
	global_basis = Basis(Vector3.UP, birth_yaw)
	velocity = Vector3.ZERO
	_achieved = Vector3.ZERO
	_squash = 0.0
	_attempt += 1
	_enter("MAW_LOAD")
	_sound_attempt()
	return true


## Director calls this before clearing/wiping/tearing down the field. No
## deferred signal, timer or pending child constructor can outlive that call.
func cancel_brood() -> void:
	_brood_spent = true
	if alive and state.begins_with("MAW_"):
		_enter("RECOVER")
		_present()


func _birth_step() -> void:
	if is_queued_for_deletion() or get_parent().is_queued_for_deletion():
		cancel_brood()
		return
	_pick_quarry()
	if player == null:
		cancel_brood()
		return
	if state == "MAW_LOAD":
		if _age >= LOAD_SECONDS:
			_enter("MAW_OPEN")
			_next_birth = 0.0
			_last_delivery = 0.0
		return
	if state == "MAW_CLOSE":
		if _age >= MAW_CLOSE_SECONDS:
			_enter("RECOVER")
		return
	if _age < _next_birth:
		return
	if _born == _litter.count:
		_brood_spent = true
		_enter("MAW_CLOSE")
		return
	var space := get_world_3d().direct_space_state
	var pose := Visual.Support.pose(global_transform, contact_normal(), _ground_drop, 1.0)
	var jaw := _litter.socket(pose)
	var lip_foot := _litter.lip(space, pose, jaw)
	if lip_foot.is_finite():
		for probe in Brood.Litter.LANES:
			var lane := posmod(_born * 7 + probe, Brood.Litter.LANES)
			var to := _litter.landing(space, pose, lip_foot, lane)
			if not to.is_finite():
				continue
			var seed_value := (phase_seed ^ ((_born + 1) * 104729)) & 0x7fffffff
			var spec := {"kind": Brood.KIND, "hatchling": true, "volatile": false, "elite": false,
				"seed": seed_value, "form": posmod(_born + phase_seed, 4), "fast": false,
				"mother": str(name), "jaw_at": jaw, "lip_foot": lip_foot, "crawl_to": to}
			_born += 1 # Seal before the synchronous host spawn or a lethal callback.
			_last_delivery = _age
			_next_birth = _age + BIRTH_BEAT
			hatchling_born.emit(spec, jaw)
			return
	_next_birth = _age + BIRTH_BEAT
	# A moving crowd or newly raised wall can seal every checked lane. Walk
	# clear and finish this SAME litter; never reset _born or deliver in rock.
	if _age - _last_delivery > 1.0:
		_enter("MAW_CLOSE")


func _release_mother() -> void:
	if is_instance_valid(_mother):
		remove_collision_exception_with(_mother)
		_mother.remove_collision_exception_with(self)
	_mother = null


func _crawl_out(delta: float) -> void:
	var p := clampf(_age / CRAWL_SECONDS, 0.0, 1.0)
	# Crawl over the mandible first, then spread on the ground rather than
	# flying a straight diagonal through the air to the last rank.
	const LIP_BEAT := 0.38
	var wanted := _crawl_start.lerp(_crawl_lip, p / LIP_BEAT) if p < LIP_BEAT else \
		_crawl_lip.lerp(_crawl_end, (p - LIP_BEAT) / (1.0 - LIP_BEAT))
	var before := global_position
	var hit := move_and_collide(wanted - before)
	var step := global_position - before
	_achieved = step / delta
	if _flat(step).length_squared() > 0.000001:
		_turn_into(step, delta)
	_advance_gait(_flat(step).length())
	if hit != null or p >= 1.0:
		# Raised cover can stop a newborn, never tunnel it. Restore normal
		# crowd collision, gravity and combat after the committed exit.
		_release_mother()
		collision_mask = 1 | 2 | 4
		velocity = Vector3.ZERO
		_enter("CHASE")


func _turn_into(direction: Vector3, delta: float) -> void:
	var turn := atan2(-direction.x, -direction.z)
	basis = Basis(Vector3.UP, rotate_toward(rotation.y, turn, (8.4 if fast else 6.6) * delta))


func _ground_ahead(direction: Vector3, travel: float) -> bool:
	var n := contact_normal()
	if n.y <= 0.65: return false
	var step := direction * travel
	var projected := global_position + step
	projected.y -= _ground_drop + step.dot(n) / n.y
	_foot_ray.from = projected + Vector3.UP * 0.48
	_foot_ray.to = projected - Vector3.UP * 0.48
	var space := get_world_3d().direct_space_state
	var floor_hit := space.intersect_ray(_foot_ray)
	var walkable := cos(floor_max_angle)
	if not floor_hit.is_empty() and floor_hit.normal.y >= walkable:
		return true
	# At a basin toe or crest, the floor can leave the old tangent plane.
	# Walk short samples from the actual sole; a deeper endpoint ray alone
	# would also accept the bottom of a cliff as the next step.
	var count := maxi(1, ceili(travel / 0.30))
	var stride := step / float(count)
	var window := Vector3.UP * (stride.length() * tan(floor_max_angle) + 0.04)
	var at := global_position - Vector3.UP * _ground_drop
	for i in count:
		at += stride
		_foot_ray.from = at + window
		_foot_ray.to = at - window
		floor_hit = space.intersect_ray(_foot_ray)
		if floor_hit.is_empty() or floor_hit.normal.y < walkable:
			return false
		var next_normal: Vector3 = floor_hit.normal
		var old_rise := -stride.dot(n) / n.y
		var new_rise := -stride.dot(next_normal) / next_normal.y
		var rise: float = floor_hit.position.y - at.y
		if rise < minf(old_rise, new_rise) - 0.04 or rise > maxf(old_rise, new_rise) + 0.04:
			return false # A discontinuity between supports, not a walkable bend.
		at.y = floor_hit.position.y
		n = next_normal
	return true


func _skirt_wall(normal: Vector3, incoming: Vector3) -> void:
	var wall := _flat(normal).normalized()
	if _wall_left <= 0.0 or wall.dot(_wall) < 0.85:
		var tangent := Vector3.UP.cross(wall)
		var side := _flat(incoming).normalized().dot(tangent)
		if absf(side) < 0.14: side = -1.0 if phase_seed % 2 == 0 else 1.0
		_wall_tangent = signf(side) * tangent
	_wall = wall
	_wall_left = 0.72


func _open_flank(side: Vector3, travel: float) -> bool:
	var step := side * travel
	if safe_radius > 0.0 and not _shop_lane_allowed(global_position, step):
		return false
	if not _ground_ahead(side, travel + RADIUS * body_size):
		return false
	# Test the actual hurt cylinder against the live lane (kin, quarry, cover).
	# Follow the support plane with a little sole clearance so a floor contact
	# isn't mistaken for a blocked flank. This cast never moves the body.
	var n := contact_normal()
	step.y = -step.dot(n) / n.y
	var from := global_transform
	from.origin.y += 0.04
	return not test_move(from, step)


func _crowd_direction(direct: Vector3) -> Vector3:
	if not _pass_side.is_zero_approx():
		if _age < _pass_until and global_position.dot(_pass_side) < _pass_goal:
			return _pass_side
		_pass_side = Vector3.ZERO
		_ledge_probe = 0.0 # back to the quarry, on newly checked ground
	if _age < _pass_after or not is_instance_valid(_kin_blocker):
		return direct
	# At cylinder contact the centre gap is the sum of both actual radii,
	# including a ranked lead or a littermate. Clear that much laterally
	# before turning in; a lost contact on the first free tick isn't a pass.
	var offset := _flat(global_position - _kin_blocker.global_position)
	var away := offset.normalized()
	var side := Vector3.UP.cross(away)
	var bearing := side.dot(direct)
	if absf(bearing) <= 0.12:
		# A lead already peeling away has first use of that shoulder. Two
		# followers with identical seeds need not file into the same opening.
		var crossing := side.dot(_kin_blocker.get_real_velocity())
		bearing = -crossing if absf(crossing) > 0.08 else (1.0 if posmod(phase_seed, 2) == 0 else -1.0)
	if bearing < 0.0:
		side = -side
	var travel := offset.length() + RADIUS * body_size * 0.5
	_pass_after = _age + 0.22 + 0.02 * posmod(phase_seed, 5)
	# Prefer the shorter tangent, use the stable seed only for a head-on
	# tie, and never pick an occupied side just because it won the tie.
	for attempt in 2:
		var lane := (side + away * 0.025).normalized()
		if _open_flank(lane, travel):
			_pass_side = lane
			_pass_goal = global_position.dot(lane) + travel
			_pass_until = _age + 0.55 + 1.7 * travel / _speed
			_ledge_probe = 0.0
			return lane
		side = -side
	return direct


func _pursuit(delta: float) -> Vector3:
	var offset := _flat(player.global_position - global_position)
	var distance := offset.length()
	var jaw := _attempt % 2 == 0
	var reach := _reach(ARM_REACH if volatile_body else (BITE_START if jaw else _stroke.approach))
	var direction := offset.normalized()
	var facing := -basis.z
	var planted := is_on_floor() and _supports.is_empty()
	if matriarch and not _brood_spent and _retry <= 0.0 and planted and distance <= 14.0:
		if _start_brood(offset, delta):
			return Vector3.ZERO
	# Only square up (or set the lead shoulder) at a real striking post.
	# A quarry can be a metre away on the other side of a wall or overhead.
	var posted := planted and distance <= reach and _strike_post()
	var shouldering := posted and not volatile_body and not jaw and form != 0
	var aim_yaw := _stroke.shoulder_yaw if shouldering else 0.0
	var aligned := distance < 0.01 or facing.dot(direction.rotated(Vector3.UP, aim_yaw)) > 0.991
	if shouldering:
		# A large hand can finish beyond a quarry pressed against its chest.
		# Try one short physical backstep, not an enlarged contact capsule (a
		# cornered animal can still miss; never back off a ledge or wait forever).
		var shortfall := _stroke.nail_reach * body_size - 0.80 * (0.30 + 0.12 * body_size) - distance
		if shortfall > 0.01:
			if _set_foot_attempt != _attempt:
				_set_foot_attempt = _attempt
				_set_foot_left = 0.26 if _ground_ahead(-direction, shortfall + RADIUS * body_size) else 0.0
			if _set_foot_left > 0.0:
				_set_foot_left -= delta
				_turn_into(direction.rotated(Vector3.UP, aim_yaw), delta)
				return -direction * minf(1.65, shortfall / delta)
	if posted and _retry <= 0.0 and (volatile_body or aligned):
		_retry = 0.22
		_attempt += 1
		if volatile_body:
			_enter("FUSE")
			_sound_attempt()
			_warning = Fx.warning(self, BLAST_RADIUS, FUSE_SECONDS)
			return Vector3.ZERO
		_prey = player
		_heading = direction if distance > 0.001 else -basis.z
		basis = Basis(Vector3.UP, atan2(-_heading.x, -_heading.z) + aim_yaw)
		_charge_left = clampf(distance - 0.65 * body_size, 0.0, 1.05 * body_size)
		if _charge_left > 0.1 and not _ground_ahead(_heading, _charge_left + 0.15 * body_size):
			_charge_left = 0.0 # Snap in place, never launch into a void.
		_launched = false
		_snapped = false
		_enter("BITE" if jaw else "STROKE")
		_sound_attempt()
		return Vector3.ZERO
	if _speed == 0.0:
		return Vector3.ZERO # No flank to time at zero travel speed.
	# Decelerate before overrunning a stationary quarry, not after crossing it.
	var room := maxf(0.0, distance - _reach(0.7))
	if planted and distance <= reach and not posted:
		room = INF # Radial separation says nothing about the length of this detour.
	var pace := minf(_speed, sqrt(2.0 * _accel * room))
	_wall_left = maxf(_wall_left - delta, 0.0)
	if posted:
		_pass_side = Vector3.ZERO
		pace *= maxf(0.0, facing.dot(direction))
	elif planted:
		direction = _crowd_direction(facing if direction.is_zero_approx() else direction)
		# Kin get their own swept pass. For terrain, route towards the live foot,
		# using the last contact normal only if steering sees no detour.
		if _pass_side.is_zero_approx():
			direction = _steering.steer(self, direction, HEIGHT * body_size * 0.5, RADIUS * body_size, player.global_position)
			if not _steering.detouring() and _wall_left > 0.0 and direction.dot(_wall) < -0.1:
				direction = (_wall_tangent + 0.08 * _wall).normalized()
	if not direction.is_zero_approx():
		_turn_into(direction.rotated(Vector3.UP, aim_yaw), delta)
	if pace > 0.0 and planted:
		_ledge_probe -= delta
		if _ledge_probe <= 0.0:
			_ledge_probe = 0.10
			var speed := _flat(velocity).length()
			var braking := 0.10 * speed + speed * speed / 40.0
			var ahead := minf(room + 0.14, braking + RADIUS * body_size + 0.14)
			_ledge_dir = Vector3.ZERO if _ground_ahead(direction, ahead) else direction
			if not _ledge_dir.is_zero_approx():
				# A down ray starting inside rock also sees no floor. Distinguish
				# that flank from a void before braking outside contact range.
				_foot_ray.from = get_aim_position()
				_foot_ray.to = _foot_ray.from + direction * ahead
				var hit := get_world_3d().direct_space_state.intersect_ray(_foot_ray)
				if not hit.is_empty() and absf(hit.normal.y) < 0.5:
					_skirt_wall(hit.normal, direction)
		if direction.dot(_ledge_dir) > 0.7:
			return Vector3.ZERO
	return direction * minf(pace, room / delta) * maxf(0.0, -basis.z.dot(direction))


func _lunge(delta: float) -> Vector3:
	var progress := _age / _bite_seconds
	if progress < 0.26 or progress >= SNAP or _charge_left <= 0.0:
		return Vector3.ZERO
	if not _launched:
		_launched = true
		if is_on_floor() and get_floor_normal().y > 0.98:
			velocity.y = 2.0  # Ballistic apex < 10 cm, well below another body.
	if is_instance_valid(_prey):
		var forward_room := (_prey.global_position - global_position).dot(_heading) - _reach(0.60)
		_charge_left = minf(_charge_left, maxf(0.0, forward_room))
	return _heading * minf(6.2 * body_size, _charge_left / delta)


func _advance_gait(metres: float) -> void:
	_stride = fposmod(_stride + metres * GAIT_PLAYBACK_RATE / (STRIDE_METRES * body_size), 1.0)


func _move(wanted: Vector3, delta: float) -> void:
	var planar := _flat(velocity)
	if state == "BITE" or state == "STROKE" or state == "FUSE":
		# Lock the charge to its launch lane; a sidestep cannot bend the hop.
		planar = wanted
	else:
		var drive := _accel if wanted.length_squared() > 0.0 else 20.0
		planar = planar.move_toward(wanted, drive * delta)
	if not _supports.is_empty():
		planar = planar.move_toward(_shed_supports(), 35.0 * delta)
	if safe_radius > 0.0:
		planar *= _shop_fraction(global_position, planar * delta)
	velocity.x = planar.x
	velocity.z = planar.z
	velocity.y = maxf(velocity.y - GRAVITY * delta, -24.0)
	var incoming := velocity
	var before := global_position
	MobLod.slide_at_rate(self, _motion_rate)
	var travelled := global_position - before
	_achieved = travelled / delta
	var step := _flat(travelled)
	_supports.clear() # rebuilt from this sweep; never phase through a crowd mate
	var up := get_floor_normal() if is_on_floor() else Vector3.ZERO
	_ground_drop = 0.0
	if up.y > 0.65:
		_ground_drop = RADIUS * body_size * _flat(up).length() / up.y
	var tread := travelled.length() if up.y > 0.65 else step.length()
	_advance_gait(tread)
	if state == "BITE" or state == "STROKE":
		_charge_left = maxf(0.0, _charge_left - maxf(0.0, step.dot(_heading)))
	_kin_blocker = null
	var opposition := 0.3
	var lost_drive := state == "CHASE" and wanted.dot(_achieved) < 0.55 * wanted.length_squared()
	for i in get_slide_collision_count():
		var contact := get_slide_collision(i)
		var normal := contact.get_normal()
		var impact := -incoming.dot(normal)
		if lost_drive:
			# One sweep can report the floor first and a shoulder second.
			for j in contact.get_collision_count():
				var face := contact.get_normal(j)
				var opposed := -wanted.dot(face)
				if absf(face.y) >= 0.5 or opposed <= opposition: continue
				var kin := contact.get_collider(j) as CharacterBody3D
				if kin != null and kin.is_in_group(&"blood_spawn"):
					opposition = opposed
					_kin_blocker = kin
		if impact > 1.2:
			_squash = maxf(_squash, clampf(impact / 6.0, 0.0, 1.0))
		if normal.y > 0.68:
			var other := contact.get_collider() as CharacterBody3D
			if other != null:
				if not _supports.has(other):
					_supports.append(other)
			elif up.dot(normal) > 0.995:
				# At a bevel only part of the rim may bear weight. Measure
				# the plane here rather than lowering by a whole radius.
				_ground_drop = clampf(normal.dot(global_position - contact.get_position()) / normal.y,
					0.0, _ground_drop + safe_margin)
		elif normal.y < 0.5 and impact > 0.15:
			# Stop normal to cover; remember the chosen side while skirting
			# it instead of reversing every time the quarry's bearing changes.
			if not contact.get_collider() is CharacterBody3D:
				_skirt_wall(normal, incoming)
			if state == "BITE" or state == "STROKE":
				_charge_left = 0.0
			velocity.x *= 0.65
			velocity.z *= 0.65


func _shed_supports() -> Vector3:
	var away := Vector3.ZERO
	for other in _supports:
		if is_instance_valid(other) and other.is_inside_tree():
			away += _flat(global_position - other.global_position).normalized()
	if away.length_squared() < 0.001:
		away = Vector3.RIGHT.rotated(Vector3.UP, float(posmod(phase_seed, 97)) * TAU / 97.0)
	return away.limit_length(1.0) * 2.4


func note_impact(force: Vector3) -> void:
	if alive and not replica:
		_pending_impact = _flat(force).limit_length(5.0)


func apply_blast_impulse(force: Vector3) -> void:
	if alive and not replica and not _braced():
		velocity += Blast.bounded_kick(velocity, _flat(force).limit_length(Blast.MAX_PUSH))


func stagger(seconds: float) -> void:
	if alive and not replica and not _braced() and seconds > 0.0:
		if state == "BITE" or state == "STROKE":
			velocity.x = 0.0
			velocity.z = 0.0
			_retry = maxf(_retry, seconds + 0.20)
		var remaining := _hit_seconds - _age if state == "HIT" else 0.0
		_hit_seconds = maxf(remaining, seconds)
		_enter("HIT")
		_present()


func take_damage(amount: float, source_id: int, headshot := false) -> void:
	if replica or not alive or amount <= 0.0:
		return
	DamageNumbers.begin_hit(self)
	var paid := amount * Hitbox.damage_multiplier(headshot)
	if has_meta(&"armor_dr"):
		paid *= 1.0 - clampf(float(get_meta(&"armor_dr", 0.0)), 0.0, 0.85)
	last_hitter = source_id
	var before := health
	health = maxf(health - paid, 0.0)
	if health < before:
		_hit_serial += 1
		if _handle != null:
			_handle.paid_hit()
	DamageNumbers.spawn(self, get_aim_position(), paid, false, headshot, "SLAIN" if health <= 0.0 else "")
	CombatReceipts.record_damage(self, get_aim_position(), paid, source_id, headshot,
		health <= 0.0, false, health, true)
	if health <= 0.0:
		if not replica and _voice != null:
			_voice.say("death")
		_finish("DEAD")  # Slain in fuse: clean death, no blast transaction.
		defeated.emit(self, 1)
	elif not has_meta(Elements.TICK_TINT):
		# Repeated poison ticks are not repeated physical interruptions.
		stagger(HIT_SECONDS)
		apply_blast_impulse(_pending_impact)
		_pending_impact = Vector3.ZERO


func _finish(terminal: String, elapsed := 0.0) -> void:
	if _handle != null:
		_handle.clear_hit()
	alive = false
	health = 0.0
	_release_mother()
	velocity = Vector3.ZERO
	_achieved = Vector3.ZERO
	_enter(terminal)
	_age = elapsed
	collision_layer = 0
	collision_mask = 0
	visible = true
	_present()


func _detonate() -> void:
	if replica or not alive:
		return
	var at := global_position  # FX and the reliable event take the world foot point.
	var origin := get_aim_position()  # The damage ray must start above the floor.
	# Seal our own receipt before calling into anyone else's damage signals.
	_finish("BURST")
	if not replica and _voice != null:
		_voice.say("death")
	_show_burst_once(at, BLAST_RADIUS)
	ruptured.emit(self, at, BLAST_RADIUS)
	Blast.resolve(self, origin, BLAST_RADIUS, _blast_damage, _protected)
	defeated.emit(self, 1)


func _show_burst_once(at: Vector3, radius: float) -> void:
	if not _burst_shown:
		_burst_shown = true
		Fx.burst(get_parent() as Node3D, at, radius)


## Reliable terminal event. This is strictly presentation: in particular, no
## overlap query and no defeated/ruptured signals on a guest.
func show_burst(at: Vector3, radius: float) -> void:
	if not replica or _burst_shown or (not alive and state != "BURST"):
		return
	_finish("BURST")
	_show_burst_once(at, radius)


func _present() -> void:
	if _handle == null:
		return
	var phase := state
	var progress := 0.0
	match state:
		"EMERGE": progress = _age / EMERGE_SECONDS
		"MAW_LOAD": progress = _age / LOAD_SECONDS
		"MAW_CLOSE": progress = _age / MAW_CLOSE_SECONDS
		"BITE": progress = _age / _bite_seconds
		"STROKE": progress = _age / _stroke_seconds
		"HIT": progress = _age / HIT_SECONDS
		"FUSE": progress = _age / FUSE_SECONDS
		"DEAD": progress = _age / DEATH_SECONDS
		"CHASE", "RECOVER":
			phase = "CHASE" if _flat(_achieved).length_squared() > 0.01 else "IDLE"
			progress = fposmod(_age, 1.0)
	if replica and alive and not _received:
		phase = "BURST"  # MultiMesh visibility is per instance, not our Node's flag.
	_handle.present(phase, clampf(progress, 0.0, 1.0), _stride, _squash)
	_present_birth()


func snapshot() -> Dictionary:
	return {"p": global_position, "y": rotation.y, "v": _achieved, "s": state,
		"t": _age, "k": _attempt, "a": alive, "h": health, "m": max_health, "q": Vector2(_stride, _squash),
		"n": contact_normal(), "g": _ground_drop, "hit": _hit_serial}


func mark_replica() -> void:
	replica = true
	if _timeline == null:
		_timeline = NetReplication.mob_timeline()
	if not _received and alive:
		visible = false
		collision_layer = 0
		collision_mask = 0
		_present()


func set_streamed(value: bool, tick := -1) -> void:
	if not replica or value or not alive or (tick >= 0 and tick <= _last_tick):
		return
	_last_tick = maxi(_last_tick, tick)
	if _handle != null:
		_handle.clear_hit()
	_received = false
	state = "EMERGE" # release the local tell as well as its visible ring
	visible = false
	collision_layer = 0
	_clear_warning()
	_timeline.clear()
	_present()


func pulse_receipt_hit() -> void:
	if _handle != null:
		_handle.paid_hit()


func apply_snapshot(snap: Dictionary, tick := -1) -> void:
	if not replica or not alive:
		return
	var terminal := not bool(snap.a)
	if not terminal and tick >= 0 and tick <= _last_tick:
		return
	_last_tick = maxi(tick, _last_tick)
	var at: Vector3 = snap.p
	var first := not _received
	var serial := int(snap.get("hit", _hit_serial))
	if not first and serial > _hit_serial and (tick < 0 or tick == _last_tick) and not terminal:
		if _handle != null:
			_handle.paid_hit()
	_hit_serial = serial if first else maxi(_hit_serial, serial)
	var yaw := float(snap.y)
	var incoming := str(snap.s)
	var previous_health := health
	_received = true
	var next_health := float(snap.h)
	if terminal or tick < 0 or tick >= int(get_meta(&"receipt_hp_tick", -1)):
		health = next_health
	max_health = float(snap.get("m", max_health))
	if not first and not CombatReceipts.client_receipt_driven and health < previous_health:
		DamageNumbers.spawn(self, get_aim_position(), previous_health - health, false, false,
			"SLAIN" if health <= 0.0 or terminal else "")
	var q: Vector2 = snap.get("q", Vector2.ZERO)
	if first:
		_stride = q.x
	if terminal:
		global_position = at
		basis = Basis(Vector3.UP, yaw)
		_clear_warning()
		if incoming == "BURST":
			show_burst(at, BLAST_RADIUS)
		else:
			# The terminal packet can be this guest's first sight of the body.
			# Place the scaled VAT on the host's support, not the last live pose.
			_replica_normal = snap.n
			_ground_drop = float(snap.get("g", 0.0))
			_squash = q.y
			_finish("DEAD", maxf(0.0, float(snap.t)))
		return
	collision_layer = 2
	collision_mask = 0
	velocity = snap.v
	_achieved = velocity
	var stamp := tick if tick >= 0 else _timeline.newest_tick() + 1
	var now := Time.get_ticks_msec() * 0.001
	if first:
		global_position = at
		basis = Basis(Vector3.UP, yaw)
		_pose_floor = stamp
		_timeline.reset_to(at, velocity, yaw, stamp, now)
	else:
		_timeline.push(stamp, at, velocity, yaw, now)
	# Annotate the motion sample with its own authoritative clock. Drawing
	# the newest teeth over the delayed root places a bite ahead of its hop.
	var newest: Dictionary = _timeline.samples[-1]
	newest["pose"] = snap
	if incoming == "HIT" and state != "HIT":
		_pose_floor = stamp
	# Arrival only queues a sample. Evaluating once here and again over the
	# delayed root next tick visibly re-opens a jaw on jittery interest edges.
	if first or incoming == "HIT":
		_sample_replica_pose()
		_present()
		visible = true


func _sample_replica_pose() -> void:
	var clock := maxf(_timeline.render_tick(), maxf(_timeline.oldest_tick(), _pose_floor))
	# On a lost packet the next state's host age also tells us the precise
	# tick it started, between wire samples. Never invent an attack in a gap.
	var entry: Dictionary = _timeline.samples[0]
	for i in range(_timeline.samples.size() - 1, -1, -1):
		var candidate: Dictionary = _timeline.samples[i]
		var began := float(candidate.tick) - float(candidate.pose.t) * NetReplication.WIRE_TICK_HZ
		if float(candidate.tick) <= clock or began <= clock + 0.001:
			entry = candidate
			break
	var pose: Dictionary = entry.pose
	var previous := state
	state = str(pose.s)
	_attempt = int(pose.k)
	_age = maxf(0.0, float(pose.t) + (clock - float(entry.tick)) / NetReplication.WIRE_TICK_HZ)
	_squash = Vector2(pose.q).y
	_replica_normal = pose.n
	_ground_drop = float(pose.get("g", 0.0))
	if state == "BITE" or state == "STROKE" or state == "CRAWL" or state.begins_with("MAW_"):
		basis = Basis(Vector3.UP, float(entry.yaw)) # committed lane, not pre-turn yaw
	_sound_attempt()
	if state == "FUSE" and previous != "FUSE":
		_warning = Fx.warning(self, BLAST_RADIUS, FUSE_SECONDS)
	if state == "FUSE" and is_instance_valid(_warning):
		var fuse_lag := 0.0
		if _timeline.has_advanced:
			fuse_lag += clampf((_timeline.server_tick() - clock) / NetReplication.WIRE_TICK_HZ, 0.0, 0.25)
			var parent := get_parent()
			var ctrl = parent.get("controller") if is_instance_valid(parent) else null
			if is_instance_valid(ctrl) and ctrl.has_method("active_body"):
				var actor = ctrl.active_body()
				if is_instance_valid(actor) and actor.has_method("prediction_one_way_seconds"):
					fuse_lag += float(actor.prediction_one_way_seconds())
		(_warning as Fx.FuseRing).elapsed = minf(_age + clampf(fuse_lag, 0.0, 0.45), FUSE_SECONDS)
	elif previous == "FUSE" and state != "FUSE":
		_clear_warning()


func _replay(delta: float) -> void:
	_timeline.advance(delta)
	var sample := _timeline.sample()
	var next: Vector3 = sample.pos
	var travel := next - global_position
	_achieved = travel / delta
	global_position = next
	basis = Basis(Vector3.UP, float(sample.yaw))
	_sample_replica_pose()
	var tread := travel.length() if _replica_normal.y > 0.65 else _flat(travel).length()
	_advance_gait(tread)
	_present()
