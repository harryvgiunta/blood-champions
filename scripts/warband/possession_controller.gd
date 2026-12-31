class_name PossessionController
extends Node
## One character per connected player. Only the authority advances combat;
## a guest predicts its own movement and sends attack intents with its view tick.

signal possession_changed(peer_id: int, player_id: int)
## A bow press that the quiver refused: the scene says so on the HUD. Emitted only
## when the ammunition gate is the reason the string would not come up.
signal draw_refused(peer_id: int)
signal shot_rejected(peer_id: int, seq: int)

const Actor = preload("res://scripts/warband/warband_body.gd")
const CombatScript = preload("res://scripts/combat.gd")
const CameraRig = preload("res://scripts/warband/possession_camera.gd")
const SyncScript = preload("res://scripts/warband/possession_sync.gd")
const ArmorData = preload("res://scripts/armor_data.gd")
const State = preload("res://scripts/player_state.gd")
const SeatLoadout = preload("res://scripts/seat_loadout.gd")
const WarbandState = preload("res://scripts/warband/warband_state.gd")
const SfxScript = preload("res://scripts/audio/sfx.gd")
const CombatReceipts = preload("res://scripts/warband/combat_receipts.gd")
const SkillRunner = preload("res://scripts/skills/skill_runner.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const StarterKits = preload("res://scripts/roguelite/starter_kits.gd")
const NetReplication = preload("res://scripts/net_replication.gd")
const LagCompensation = preload("res://scripts/lag_compensation.gd")
const ItemPassives = preload("res://scripts/item_passives.gd")
const Perf = preload("res://scripts/perf_probe.gd")


## The local ENet peer; offline play uses the host ID.
var local_peer_id := 1
## Local player and spectator camera.
var camera_rig: CameraRig
## Netcode half, built here so the controller is usable from any mode.
var sync
## The local character, including while dead and spectating.
var active_actor: Actor
## True when this process runs the authoritative simulation of the bodies.
var _authoritative := false
## The host's one-second history of every damageable capsule, and the tick the
## simulation is on. A guest's action names the tick it was drawing; the host
## resolves the blow against that frame instead of the present one.
var lag_history = LagCompensation.new()
## Extra bodies a scene wants in the history (the world's own mobs). They are
## recorded beside the warband's bodies, so a guest can hit what a guest saw.
var lag_extras := Callable()
## Whether the host keeps that history at all: true only while another peer is
## connected, because a rewind exists for a remote action and a solo party has
## none. One capsule sheet a tick for every body in the world is a millisecond in
## the delve's three hundred, spent on a frame nobody is asking.
var lag_tracking := false
## The guest's playout clock: the newest snapshot it has been handed and the
## tick it is currently drawing. Its actions carry that tick, which is the whole
## input to the host's rewind.
var _clock = NetReplication.NetClock.new()
## Separate 15 Hz mob playout clock so `view_tick()` reflects the exact mob
## interpolation buffer delay (8+ ticks) rather than lagging or leading by 1-5 ticks.
var _mob_clock = NetReplication.NetClock.new()
## A mode that calls `physics_step` itself (the admin arena does) sets this
## false so the bodies are never integrated twice per tick.
var auto_simulate := true
## Scene-owned gate: a pause menu or an inventory screen sets this false so the
## possessed body stops walking. Pointer capture stays the scene's business too,
## which is why the controller itself never touches `Input.mouse_mode` policy.
var input_enabled := true:
	set(value):
		if input_enabled and not value:
			cancel_attack()
			_dive_direction = Vector2.ZERO
			if is_instance_valid(active_actor):
				if is_instance_valid(active_actor.rig):
					active_actor.rig.strafing = false
				if active_actor.authoritative:
					active_actor.accept_network_input(Vector2.ZERO, false)
				elif active_actor.predicting:
					_guest_move(active_actor, Vector2.ZERO, false, null, null)
		input_enabled = value
## Authority-side handling for scene interactions (revive, loot and climb out).
var world_action: Callable = Callable()
var field_access := Callable()
var loot: WarbandLoot
## Spectating changes the camera target, never input ownership.
var watched: Actor = null

var _warband: WarbandState
var _bodies_root: Node3D
var _spawned: Array[Actor] = []
var _player_bodies: Dictionary[int, Actor] = {}
var _body_players: Dictionary[Actor, int] = {}
var _peer_actors: Dictionary[int, Actor] = {}
var _tick := 0
var _query := PhysicsRayQueryParameters3D.new()
var _last_step_frame := -1
var _attack_held := false
var _dive_direction := Vector2.ZERO
enum RightButton { UP, GUARD, OFFHAND, CAST, VOLLEY }
var _right_button := RightButton.UP
## Reliable button edges start/stop intent; only the host reads combat readiness.
## Snapshot latency cannot create extra requests or delay the next attack.
class HeldAttack:
	var mode: String
	var variant: String
	var technique := false
	var combo_index := 0
	var fired := false
	var released := false
	var buffer_until := 0.0
	var last_cycle_sec := 0.0
var _held_attacks: Dictionary[Actor, HeldAttack] = {}
var _held_offhands: Dictionary[Actor, HeldAttack] = {}
## Which side the next one-handed cut starts from; the locals cycle mixed melee combos.
var _next_swing_side := 1
var _next_combo_index := 0
var _last_combo_sec := 0.0
var _last_combo_key := ""
const COMBO_RESET_SECONDS := 4.5
## Guest-side monotonic shot correlation ID echoed by host missiles for reconciliation.
var _shot_seq_counter := 0
var _guest_offhand_variant := "diagonal_left"
var _guest_shift_held := false

func _ready() -> void:
	set_physics_process(true)
	# The tick this peer names with a swing is read back by the host against the
	# bodies it was looking at, so the clock that answers `view_tick()` trails the
	# newest snapshot by exactly the delay a remote body is drawn at. Left at its
	# default (a tick and a half) it named a frame 100 ms newer than the player's
	# eye, and every correction that was short is a blow that looked landed and
	# was not, or a body hit through a wall it had already stepped behind.
	_clock.configure(SIM_TICK_HZ, Actor.REPLICA_INTERP_DELAY)
	_mob_clock.configure(SIM_TICK_HZ, NetReplication.MOB_INTERVAL_SECONDS * 2.0)

## Set up the scene before the authority or its ownership snapshot adds players.
func setup(warband: WarbandState, camera_node: Camera3D, bodies_root: Node3D) -> void:
	_warband = warband
	if bodies_root == null:
		var holder := Node3D.new()
		holder.name = "Bodies"
		add_child(holder)
		bodies_root = holder
	_bodies_root = bodies_root
	if camera_rig == null:
		camera_rig = CameraRig.new()
		camera_rig.name = "PossessionCamera"
		add_child(camera_rig)
	if camera_node != null:
		camera_rig.adopt(camera_node)
	if _warband != null and not _warband.armed.is_connected(_on_warband_armed):
		_warband.armed.connect(_on_warband_armed)
	if sync == null:
		sync = SyncScript.new()
		sync.name = "PossessionSync"
		add_child(sync)
		sync.setup(self)

# --- spawning --------------------------------------------------------------

## Both sides receive the same stable character ID from the host. Duplicate
## snapshots are harmless; neither a peer nor a character can be rebound.
func spawn_player(peer_id: int, player_id: int, at: Vector3, authoritative: bool) -> Actor:
	if peer_id <= 0 or _warband == null or not _warband.roster.has(player_id):
		return null
	var existing := body_for_peer(peer_id)
	if existing != null:
		return existing if player_of(existing) == player_id else null
	if _player_bodies.has(player_id) or _bodies_root == null:
		return null
	_authoritative = authoritative
	var actor := Actor.new()
	# Damage source IDs must not be reused while old projectiles are in flight.
	var source := player_id - 1
	actor.slot = source if source < 90 else (1 << 30) + source
	actor.name = "Body%02d" % player_id
	actor.appearance = WarbandLooks.profile_for(player_id)
	actor.voice_id = VoiceLibrary.profile_for(player_id)
	_bodies_root.add_child(actor)
	actor.authoritative = authoritative
	actor.configure(peer_id, _warband.roster.name_of(player_id), at)
	actor.is_local = peer_id == local_peer_id
	actor.predicting = actor.is_local and not authoritative
	actor.frame_driven = authoritative and not actor.is_local
	actor.combat.damage_enabled = authoritative
	if actor.predicting:
		actor.interp_delay = 0.05
	_player_bodies[player_id] = actor
	_body_players[actor] = player_id
	_peer_actors[peer_id] = actor
	_spawned.append(actor)
	_apply_gear(actor, player_id)
	actor.restore_vitals(_warband.roster.find(player_id))
	actor.tree_exiting.connect(_on_body_exiting.bind(actor))
	actor.rig.loadout_changed.connect(_on_actor_loadout_changed.bind(actor))
	if actor.is_local:
		active_actor = actor
		watched = null
		camera_rig.follow(actor, true)
	possession_changed.emit(peer_id, player_id)
	return actor

## Dress both hands from the same equipped slots used by the inventory screen.
func _apply_gear(actor: Actor, player_id: int) -> void:
	actor.skill_id = _warband.skill_for(player_id)
	actor.skill_f_id = _warband.skill_for(player_id, true)
	var gear: Dictionary = _warband.roster.equipped_of(player_id)
	var main_id := str(gear.get("main", ""))
	var off_id := str(gear.get("off", ""))
	var pieces := {}
	for slot in ArmorData.SLOTS:
		var worn := str(gear.get(slot, ""))
		pieces[slot] = int(State.ITEMS.get(worn, {}).get("set", ArmorData.NONE)) \
			if not worn.is_empty() else ArmorData.NONE
	var loadout := {
		"main": main_id,
		"off": off_id,
		"armor": ArmorData.pack(pieces),
		"starter_armor_mask": StarterKits.starter_mask_for_equipped(gear),
		"starter_choices": _warband.starter_choices(player_id, main_id),
	}
	SeatLoadout.apply(actor.rig, loadout)
	if not is_instance_valid(actor.roguelite):
		actor.skill_id = _warband.skill_for(player_id)
		actor.skill_f_id = _warband.skill_for(player_id, true)
		if actor.get("extra_skills") is Dictionary:
			actor.extra_skills = {"rmb": "", "1": "", "2": "", "3": "", "4": ""}

# --- reading ---------------------------------------------------------------

func body_of(player_id: int) -> Actor:
	return _player_bodies.get(player_id)

func player_of(actor: Actor) -> int:
	return int(_body_players.get(actor, -1)) if is_instance_valid(actor) else -1

func bodies() -> Array[Actor]:
	return _spawned.duplicate()

## The body a peer is inside. `0` means this process's own peer.
func active_body(peer_id: int = 0) -> Actor:
	if peer_id == 0 or peer_id == local_peer_id:
		return active_actor
	return body_for_peer(peer_id)

## Scene focus may follow a living teammate after the local player's death.
func focus_body() -> Actor:
	if is_instance_valid(active_actor) and active_actor.alive:
		return active_actor
	return watching()

## Spectator view, not a controllable character.
func watching() -> Actor:
	return watched if is_instance_valid(watched) and watched.alive else null

## The peer inside the body being watched, or 0.
func watched_peer() -> int:
	var body := watching()
	return body.peer_id if body != null else 0

## Every peer this process has wired into a body, in id order.
func possessing_peers() -> Array[int]:
	var out: Array[int] = []
	out.assign(_peer_actors.keys())
	out.sort()
	return out

func body_for_peer(peer_id: int) -> Actor:
	return _peer_actors.get(peer_id)

func player_for_peer(peer_id: int) -> int:
	return player_of(body_for_peer(peer_id))

func refresh_gear(player_id: int) -> bool:
	var actor := body_of(player_id)
	if actor == null or not is_instance_valid(actor):
		return false
	# During a run the director owns the player's temporary gear and Lectern bindings.
	if is_instance_valid(actor.roguelite):
		var director = actor.roguelite.get("director")
		if is_instance_valid(director) and director.refresh_runner_gear(actor):
			return true
	_apply_gear(actor, player_id)
	return true

func _on_warband_armed(player_ids: Array) -> void:
	for raw_id in player_ids:
		refresh_gear(int(raw_id))

## Remove the character before another frame or pending packet can use it.
func remove_player(peer_id: int) -> void:
	var actor := body_for_peer(peer_id)
	if actor == null:
		return
	_on_body_exiting(actor)
	actor.queue_free()

func _on_body_exiting(actor: Actor) -> void:
	var player_id := player_of(actor)
	if player_id <= 0:
		return
	var peer_id := actor.peer_id
	_end_attacks(actor)
	_player_bodies.erase(player_id)
	_body_players.erase(actor)
	_peer_actors.erase(peer_id)
	_spawned.erase(actor)
	if is_instance_valid(camera_rig):
		camera_rig.forget(actor)
	if watched == actor:
		watched = null
	if active_actor == actor:
		active_actor = null
		_dive_direction = Vector2.ZERO
		_attack_held = false
		_right_button = RightButton.UP
	possession_changed.emit(peer_id, -1)

# --- simulation and input --------------------------------------------------

func _physics_process(delta: float) -> void:
	if auto_simulate:
		physics_step(delta)

## Advance the players exactly once for this physics tick: read the local
## body's intent, then host-step every body (or predict the guest's own). A mode
## with its own simulation clock calls this and turns `auto_simulate` off; the
## physics-frame guard below keeps a double call from integrating twice.
func physics_step(delta: float) -> void:
	Perf.begin("soul.step")
	_step_players(delta)
	Perf.end()

func _step_players(delta: float) -> void:
	var frame := Engine.get_physics_frames()
	if frame == _last_step_frame:
		return
	_last_step_frame = frame
	if not _authoritative:
		_clock.advance(delta)
		_mob_clock.advance(delta)
	if camera_rig != null:
		# Capture the start of this tick; only the eye interpolates from it to
		# the body's actual post-step feet. No simulation transform is written.
		_update_watch()
		camera_rig.begin_physics_step()
	if _spawned.is_empty():
		return
	_tick += 1
	var actor := active_actor
	if actor != null and is_instance_valid(actor):
		Perf.begin("soul.drive")
		_drive(actor)
		Perf.end()
		if (_attack_held or _right_button != RightButton.UP) and (not actor.alive or actor.downed): cancel_attack()
	if _authoritative:
		for body in _spawned:
			if not is_instance_valid(body) or body.floor_pending:
				continue
			body.combat.lag_tick = _tick
			body.combat.lag_rewind = lag_history
			if body.has_method("is_avatar_uncontrolled") and body.is_avatar_uncontrolled():
				_end_attacks(body)
			else:
				if body.rig.staff_active and _held_offhands.has(body): _step_attack(body, false, "left")
				if _held_attacks.has(body): _step_attack(body)
				if not body.rig.staff_active and _held_offhands.has(body): _step_attack(body, false, "left")
			body.step(delta, _spawned)
			# Drain excess WAN jitter backlog smoothly without dropping inputs.
			if body.frame_driven and body.queued_input_count() >= 6:
				body.step_catchup(delta, _spawned)
			if body.pending_shot_seq > 0:
				_settle_shot(body)
		# Recorded after the bodies moved, so frame `_tick` is what a peer that
		# acts on `_tick` was looking at.
		if lag_tracking:
			Perf.begin("lag.record")
			lag_history.record(_tick, _lag_subjects())
			Perf.end()
	elif actor != null and is_instance_valid(actor) and actor.predicting:
		_step_predicted_attack(actor)
		actor.predicted_step(delta, _spawned)

## The simulation tick the authority is on. It is the number a snapshot is named
## by and the number a peer's action is rewound to, so both sides count the same
## clock: one tick is one physics frame at 60 Hz.
func sim_tick() -> int:
	return _tick


## The guest's side of the playout clock: one snapshot arrival is one tick of the
## host's simulation, and the render tick it settles on is what its own swings
## are judged against.
func ingest_snapshot(tick: int) -> void:
	if tick > 0:
		_clock.ingest(tick, Time.get_ticks_msec() / 1000.0)

func ingest_mob_snapshot(tick: int) -> void:
	if tick > 0:
		_mob_clock.ingest(tick, Time.get_ticks_msec() / 1000.0)

## The server tick this peer is drawing right now. Uses the continuous server
## clock minus the active playout delay (accounting for 15 Hz mob buffer +
## jitter when mobs are streamed) so host lag-rewind matches what the guest sees.
func view_tick() -> int:
	if _clock.newest_tick() >= 0:
		if _mob_clock.newest_tick() >= 0:
			var delay_ticks := maxf(_clock.timeline.delay_ticks, _mob_clock.timeline.delay_ticks)
			return int(floor(_clock.server_tick() - delay_ticks))
		return _clock.render_tick()
	var actor := active_actor
	if actor != null and is_instance_valid(actor):
		return maxi(0, actor.view_tick)
	return 0

## The local player's body stays bound while its camera watches a living peer.
func _update_watch() -> void:
	if is_instance_valid(active_actor) and active_actor.alive:
		watched = null
		if camera_rig.active_body() != active_actor:
			camera_rig.follow(active_actor, true)
		return
	var target: Actor = null
	for peer_id in _peer_actors:
		if peer_id == local_peer_id:
			continue
		var body := body_for_peer(peer_id)
		if body != null and body.alive and (target == null or peer_id < target.peer_id):
			target = body
	if target == watched and camera_rig.active_body() == target:
		return
	watched = target
	if target == null:
		camera_rig.clear()
	else:
		camera_rig.follow(target, false)

static func _strafe_axis() -> int:
	return int(Input.is_physical_key_pressed(KEY_E)) - int(Input.is_physical_key_pressed(KEY_Q))

## WASD turns into travel; Q/E keep the body facing down the camera instead.
func _drive(actor: Actor) -> void:
	if not actor.alive:
		_dive_direction = Vector2.ZERO
		if actor.fly_ascend:
			_act("fly_ascend", false)
		return
	if actor.has_method("is_avatar_uncontrolled") and actor.is_avatar_uncontrolled():
		_dive_direction = Vector2.ZERO
		actor.rig.strafing = false
		if actor.fly_ascend:
			_act("fly_ascend", false)
		_end_attacks(actor)
		return
	if not input_enabled:
		actor.rig.strafing = false
		if actor.fly_ascend:
			_act("fly_ascend", false)
		# Menus and chest panels suppress keys, not the movement latch: send
		# neutral input on BOTH host and guest so opening a chest never leaves
		# the character walking forward.
		if actor.authoritative:
			actor.accept_network_input(Vector2.ZERO, false)
		elif actor.predicting:
			_guest_move(actor, Vector2.ZERO, false, null, null)
		return
	var want_ascend: bool = actor.skill_effects.fly_left > 0.0 and Input.is_physical_key_pressed(KEY_SPACE)
	if want_ascend != actor.fly_ascend:
		_act("fly_ascend", want_ascend)
	var side := _strafe_axis()
	actor.rig.strafing = side != 0
	var x := side if side != 0 else int(Input.is_physical_key_pressed(KEY_D)) - int(Input.is_physical_key_pressed(KEY_A))
	var z := float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
	var motion := Vector2(x, z).limit_length()
	var yaw := camera_rig.yaw if camera_rig != null else 0.0
	var right := Vector2(cos(yaw), -sin(yaw))
	var back := Vector2(sin(yaw), cos(yaw))
	var direction := right * motion.x + back * motion.y
	if _dive_direction != Vector2.ZERO:
		# The guest's jump edge and its lateral heading must share one numbered
		# frame, even if a key is released or the camera turns before this tick.
		direction = _dive_direction
		_dive_direction = Vector2.ZERO
	actor.view_right = Vector3(right.x, 0.0, right.y)
	var running := Input.is_physical_key_pressed(KEY_SHIFT)
	var sample := aim_sample()
	if actor.authoritative:
		var point: Vector3 = sample["point"]
		var origin: Vector3 = sample["origin"]
		_aim(actor, point, origin)
		actor.accept_network_input(direction, running)
	else:
		_guest_move(actor, direction, running, sample["point"], sample["origin"])

func _guest_move(actor: Actor, direction: Vector2, running: bool, point: Variant, origin: Variant) -> void:
	var view := view_tick()
	if typeof(point) == TYPE_VECTOR3:
		actor._apply_predicted_aim(point, origin)
	actor.update_input(direction, running, view)
	if sync != null:
		sync.send_move(player_of(actor), direction, running, point, origin,
			actor.latest_prediction_seq(), view, actor.input_history(), actor.latest_jump_word(), actor.rig.strafing)

## The centre ray of the view plus the first thing it hits, which is what the
## possessed body aims at. The possessed body itself and nothing else is
## excluded, matching the arena's crosshair query. `target` is that thing - the
## collider under the reticle, or null when the ray met nothing inside its reach -
## so a caller can ask what the player is looking at and not only where.
func aim_sample() -> Dictionary:
	var actor := active_actor
	if actor == null or not is_instance_valid(actor):
		return {"point": Vector3.ZERO, "origin": Vector3.ZERO, "target": null}
	var ray := camera_rig.aim_ray() if camera_rig != null \
		else {"origin": actor.global_position, "direction": -actor.global_basis.z}
	var origin: Vector3 = ray["origin"]
	var direction: Vector3 = ray["direction"]
	var point := origin + direction * 120.0
	var target: Variant = null
	if _bodies_root != null and _bodies_root.is_inside_tree():
		var anchor: Vector3 = actor.global_position + Vector3.UP * CameraRig.EYE_HEIGHT
		var depth := maxf(0.0, (anchor - origin).dot(direction))
		_query.from = origin + direction * depth
		_query.to = point
		# The world and the wood's own bodies. Layer 4 is other warband bodies: a
		# teammate is not a crosshair target, and `combat.target_mask` agrees.
		# Masking the mobs out here is what used to put every aim point through a
		# watcher and into the dirt behind it.
		_query.collision_mask = 1 | 2
		var excluded: Array[RID] = [actor.get_rid()]
		_query.exclude = excluded
		var space := _bodies_root.get_world_3d().direct_space_state
		var hit: Dictionary = space.intersect_ray(_query) if space != null else {}
		if not hit.is_empty():
			point = hit.position
			target = hit.get("collider")
	return {"point": point, "origin": origin, "target": target}

## Aim the body at a world point, optionally with the camera ray that produced
## it (the same pair the arena's `_set_aim` validates).
func _aim(actor: Actor, point: Vector3, origin: Variant = null) -> bool:
	if not CombatScript.aim_point_valid(actor.global_position, point):
		return false
	actor.combat.set_aim(point)
	if typeof(origin) == TYPE_VECTOR3:
		var from: Vector3 = origin
		var ray: Vector3 = point - from
		if from.is_finite() and from.distance_squared_to(actor.global_position) <= 256.0 \
				and ray.is_finite() and ray.length_squared() > 0.01:
			actor.combat.set_camera_ray(from, ray)
		else:
			actor.combat.clear_camera_ray(true)
	else:
		actor.combat.clear_camera_ray(true)
	if actor.combat.blocking:
		# The guard rides the crosshair, elevation included: the eye is where the
		# body is looking, so the same line that aims the blow raises the guard.
		var facing: Vector3 = point - (actor.global_position
			+ Vector3.UP * CombatScript.BLOCK_CHEST_HEIGHT)
		if facing.length_squared() > 0.000001:
			actor.combat.face_block(facing.normalized())
	return true

# Strafe relative to the guest's camera even when a release pins combat aim.
func _remote_view(actor: Actor, point: Vector3, origin: Variant) -> void:
	if not origin is Vector3 or not origin.is_finite() or origin.distance_squared_to(actor.global_position) > 256.0 \
			or not CombatScript.aim_point_valid(actor.global_position, point):
		return
	var right: Vector3 = (point - origin).cross(Vector3.UP)
	if right.length_squared() > 0.000001:
		actor.view_right = right.normalized()

## A movement frame for a peer's body, arriving from the wire. The frame's own
## number, the tick its owner was drawing and the frames behind it all travel
## with it: the authority simulates each numbered frame exactly once and can
## answer for the pose it produced.
func apply_move(player_id: int, direction: Vector2, running: bool, point: Variant = null,
		origin: Variant = null, seq: int = -1, view: int = -1,
		history: Array = [], jump: int = 0, strafing: bool = false) -> bool:
	var actor := body_of(player_id)
	if actor == null or not actor.authoritative or actor.floor_pending:
		return false
	if actor.has_method("is_avatar_uncontrolled") and actor.is_avatar_uncontrolled():
		actor.rig.strafing = false
		return false
	actor.rig.strafing = strafing
	if typeof(point) == TYPE_VECTOR3:
		_remote_view(actor, point, origin)
		# Apply immediately when queue is empty/fresh and no explicit release owns aim;
		# the frame also stores `(point, origin)` so queued movement steps stay synced.
		if actor.queued_input_count() <= 1 and Time.get_ticks_msec() * 0.001 > actor.pending_release_until:
			_aim(actor, point, origin)
	actor.accept_network_input(direction, running, seq, view, history, jump, point, origin)
	return true

## One validated combat verb on one body. Shared by the local driver and by the
## sync's remote intents, so a guest can only do what the host could do.
func apply_action(player_id: int, action: String, value: Variant = null,
		origin: Variant = null, view: int = -1) -> bool:
	var actor := body_of(player_id)
	if actor == null or not actor.authoritative:
		return false
	# Every damage-capable verb the host resolves for a peer is judged against
	# the bodies that peer was looking at, not against the ones that have moved
	# since. The window is cleared for the host's own body by `lag_ticks = 0`.
	arm_lag(actor, view)
	# Manual skills predict the cooldown, not a projectile. Even a stale
	# Throw packet must not replace or settle a bow draw's sequence.
	if action in ["throw", "skill_f"] and actor.skill_for(action == "skill_f") != "throw":
		return _perform(actor, action, value, origin)
	var seq := 0
	if value is Dictionary and value.get("shot_seq") is int and action in ["attack_down", "volley_down",
			"attack_up", "volley_up", "aim_release", "release", "throw", "skill_f"]:
		seq = value.shot_seq
	if seq > 0:
		if actor.pending_shot_seq > 0:
			_settle_shot(actor, true) # Superseded before the host could fire.
		actor.pending_shot_seq = seq
	var accepted := _perform(actor, action, value, origin)
	if actor.pending_shot_seq > 0:
		_settle_shot(actor, seq > 0 and not accepted)
	return accepted

## A successful launch consumes the sequence. Accepting a button edge alone
## isn't a launch: allow buffered taps and replacement skills
## to finish, then retire any prediction which produced no projectile.
func _settle_shot(actor: Actor, refused: bool = false) -> void:
	if not refused and actor.alive and not actor.downed and not actor.floor_pending:
		if actor.ability.active:
			return
		if actor.rig.weapon == "bow":
			var held := _held_offhands.get(actor, _held_attacks.get(actor)) as HeldAttack
			if held != null and (not held.fired or actor.rig.is_crossbow() \
					or actor.rig.phase in ["DRAWING", "HOLDING"]):
				return
	var seq := actor.pending_shot_seq
	actor.pending_shot_seq = 0
	shot_rejected.emit(actor.peer_id, seq)

func _pin_action_aim(actor: Actor, point: Vector3, origin: Variant, seconds: float = 0.28) -> void:
	actor.pending_release_aim = point
	actor.pending_release_origin = origin if typeof(origin) == TYPE_VECTOR3 else Vector3.INF
	actor.pending_release_until = Time.get_ticks_msec() * 0.001 + seconds

func _perform(actor: Actor, action: String, value: Variant, origin: Variant = null) -> bool:
	if not is_instance_valid(actor):
		return false
	# A channel begun just before a death still needs its refusal or release.
	if action == "revive" and world_action.is_valid():
		return bool(world_action.call(actor, action, value))
	if not actor.alive or actor.floor_pending:
		return false
	if actor.has_method("is_avatar_uncontrolled") and actor.is_avatar_uncontrolled():
		_end_attacks(actor)
		return false
	var combat = actor.combat
	match action:
		"attack_down", "off_attack_down", "cast_down", "volley_down":
			if actor.downed or typeof(value) != TYPE_DICTIONARY or typeof(value.get("aim")) != TYPE_VECTOR3 \
					or typeof(value.get("variant")) != TYPE_STRING or not _aim(actor, value.aim, origin):
				return false
			_pin_action_aim(actor, value.aim, origin, 0.25)
			var hand := "right" if action == "attack_down" else "left"
			if action == "off_attack_down" and actor.rig.weapon != "dual": return false
			if action == "cast_down" and not actor.rig.staff_active: return false
			if action == "volley_down" and actor.rig.weapon != "bow": return false
			var mode := "volley" if action == "volley_down" else ("staff" if action == "cast_down" else ("bow" if actor.rig.weapon == "bow" else "melee"))
			if mode == "melee" and (actor.rig.weapon not in ["sword", "dagger", "dual"] \
					or not actor.rig.accepts_melee_variant(hand, value.variant)):
				return false
			var holds := _held_offhands if hand == "left" else _held_attacks
			if holds.has(actor):
				if holds[actor].released:
					_end_attack(actor, false, hand)
				else:
					return true
			var held := HeldAttack.new()
			held.mode = mode
			held.variant = value.variant
			held.technique = bool(value.get("technique", false))
			held.combo_index = int(value.get("combo_index", _combo_index_for(actor.rig, hand, value.variant)))
			if not _held_attacks.has(actor) and not _held_offhands.has(actor):
				var cancel := _end_attacks.bind(actor)
				actor.rig.loadout_changed.connect(cancel)
				actor.tree_exiting.connect(cancel)
			holds[actor] = held
			# A bow has one string even when both buttons are down. RMB takes the
			# current unpaid draw; LMB's latch can resume when the volley ends.
			if mode == "volley" and actor.rig.phase in ["DRAWING", "HOLDING"]:
				var run = actor.roguelite
				if not is_instance_valid(run) or not run.extra_attacks.active:
					actor.combat.stop_for_action()
			_step_attack(actor, true, hand)
			return true
		"attack_up", "off_attack_up", "cast_up", "volley_up":
			# Always clear the latch, even when the last aim sample is invalid.
			# A valid sample can retarget an early bow release but is not its gate.
			var up_aim: Variant = value.get("aim") if typeof(value) == TYPE_DICTIONARY else value
			if typeof(up_aim) == TYPE_VECTOR3:
				_pin_action_aim(actor, up_aim, origin, 0.25)
				_aim(actor, up_aim, origin)
			if action == "cast_up" and actor.fire_ray_held_slot == "rmb":
				actor.fire_ray_held_slot = ""
			_end_attack(actor, true, "right" if action == "attack_up" else "left")
			return true
		"aim_release":
			# Guest auto-release (bow full draw / held repeater & crossbow cycles)
			# sends exact live aim & shot_seq so the host never fires along stale aim.
			if actor.downed or typeof(value) != TYPE_DICTIONARY or typeof(value.get("aim")) != TYPE_VECTOR3:
				return false
			var rel_aim: Vector3 = value.aim
			if not _aim(actor, rel_aim, origin):
				return false
			_pin_action_aim(actor, rel_aim, origin, 0.35)
			if actor.rig.weapon == "bow":
				if actor.rig.is_crossbow():
					var volley := bool(value.get("volley", false))
					if actor.combat.begin_draw(3 if volley else 1, volley):
						var hold_map := _held_offhands if volley else _held_attacks
						if actor.rig.is_automatic() and hold_map.has(actor) and not hold_map[actor].released:
							actor.rig.set_repeater_held(true)
						if hold_map.has(actor):
							hold_map[actor].fired = true
							hold_map[actor].last_cycle_sec = Time.get_ticks_msec() * 0.001
				elif actor.rig.phase == "HOLDING":
					actor.combat.release_draw()
			return true
		"draw":
			if typeof(value) != TYPE_VECTOR3:
				return false
			if not _aim(actor, value, origin):
				return false
			_pin_action_aim(actor, value, origin, 0.25)
			return combat.begin_draw()
		"release":
			var rel_val: Variant = value.get("aim") if typeof(value) == TYPE_DICTIONARY else value
			if typeof(rel_val) != TYPE_VECTOR3:
				return false
			if not _aim(actor, rel_val, origin):
				return false
			_pin_action_aim(actor, rel_val, origin, 0.25)
			combat.release_draw()
			return true
		"staff":
			if not actor.rig.staff_active or typeof(value) != TYPE_VECTOR3 or not _aim(actor, value, origin):
				return false
			_pin_action_aim(actor, value, origin, 0.25)
			var sw: Node3D = actor.roguelite.director.world if (actor.roguelite != null and actor.roguelite.director != null and is_instance_valid(actor.roguelite.director.world)) else get_parent() as Node3D
			return actor.cast_staff_primary(sw, value)
		"skill_slot":
			if actor.downed or typeof(value) != TYPE_DICTIONARY:
				return false
			if not is_instance_valid(actor.roguelite) and _warband != null and _warband.is_in_town(player_of(actor)):
				return false
			var slot_key := str(value.get("slot", ""))
			var slot_aim: Variant = value.get("aim")
			if slot_key not in ["rmb", "f", "g", "1", "2", "3", "4"] or not (slot_aim is Vector3) or not _aim(actor, slot_aim, origin):
				return false
			_pin_action_aim(actor, slot_aim, origin, 0.25)
			var slot_world: Node3D = null
			if actor.roguelite != null and actor.roguelite.director != null and is_instance_valid(actor.roguelite.director.world):
				slot_world = actor.roguelite.director.world
			else:
				slot_world = get_parent() as Node3D
			if slot_world == null:
				return false
			if actor.skill_for_slot(slot_key) == "fire_ray":
				actor.fire_ray_held_slot = slot_key
			SkillRunner.launch_slot(slot_world, actor, slot_key, slot_aim)
			return true
		"melee":
			if typeof(value) != TYPE_DICTIONARY:
				return false
			var aim: Variant = value.get("aim")
			var variant := str(value.get("variant", "overhead"))
			if typeof(aim) != TYPE_VECTOR3 or not actor.rig.accepts_melee_variant("right", variant):
				return false
			if not _aim(actor, aim, origin):
				return false
			_pin_action_aim(actor, aim, origin, 0.35)
			return combat.begin_melee("right", variant)
		"yeet_meatball":
			if actor.downed or typeof(value) != TYPE_DICTIONARY:
				return false
			var y_aim: Variant = value.get("aim")
			if typeof(y_aim) != TYPE_VECTOR3 or not (y_aim as Vector3).is_finite():
				return false
			return actor.has_method("yeet_meatball") and bool(actor.yeet_meatball(y_aim as Vector3))
		"warthog_mag_dump":
			if actor.downed or typeof(value) != TYPE_DICTIONARY:
				return false
			var w_aim: Variant = value.get("aim")
			if typeof(w_aim) != TYPE_VECTOR3 or not (w_aim as Vector3).is_finite():
				return false
			_aim(actor, w_aim as Vector3, origin)
			return actor.has_method("trigger_warthog_mag_dump") and bool(actor.trigger_warthog_mag_dump(w_aim as Vector3))
		"throw", "skill_f":
			var throw_aim: Variant = value.get("aim") if value is Dictionary else value
			if not throw_aim is Vector3 or not _aim(actor, throw_aim, origin):
				return false
			_pin_action_aim(actor, throw_aim, origin, 0.25)
			var is_sec := action == "skill_f"
			if actor.skill_for(is_sec) == "fire_ray":
				actor.fire_ray_held_slot = "g" if is_sec else "f"
			return combat.begin_throw(is_sec)
		"release_hook":
			if not value is bool: return false
			actor.skill_effects.grapple.release(value)
			return true
		"release_ray":
			if typeof(value) == TYPE_STRING and (str(value).is_empty() or actor.fire_ray_held_slot == str(value)):
				actor.fire_ray_held_slot = ""
			elif value == null:
				actor.fire_ray_held_slot = ""
			return true
		"dual_block":
			if actor.downed or actor.rig.weapon != "dual" or typeof(value) != TYPE_VECTOR3:
				return false
			var forward: Vector3 = value
			if not forward.is_finite() or forward.length_squared() < 0.25:
				return false
			actor.set_block(true, forward.normalized())
			return true
		"block":
			if typeof(value) != TYPE_DICTIONARY:
				return false
			if typeof(value.get("pressed")) != TYPE_BOOL or typeof(value.get("forward")) != TYPE_VECTOR3:
				return false
			var forward: Vector3 = value.forward
			if not forward.is_finite() or (value.pressed and forward.length_squared() < 0.25):
				return false
			if value.pressed and actor.rig.weapon == "dual": return false
			# The guard line carries the eye's elevation as well as its yaw: a
			# raised guard is a different defence from a level one.
			actor.set_block(value.pressed, forward.normalized())
			return true
		"jump":
			if typeof(value) != TYPE_BOOL:
				return false
			actor.press_jump(value)
			return true
		"fly_ascend":
			if typeof(value) != TYPE_BOOL:
				return false
			actor.fly_ascend = value and actor.skill_effects.fly_left > 0.0
			return true
		"crouch":
			if typeof(value) != TYPE_BOOL:
				return false
			actor.set_crouch(value)
			return true
		"consume":
			if typeof(value) != TYPE_STRING or value not in ["bandage", "potion"]:
				return false
			return actor.try_consume(str(value))
		"stop":
			_end_attacks(actor)
			actor.skill_effects.grapple.clear()
			actor.set_block(false, Vector3.ZERO)
			combat.stop()
			return true
		"nock":
			# The wheel inside a draw: another shaft on the string. The rig
			# clamps it to one plus `Archer.MAX_NOCK_STACK`.
			if typeof(value) != TYPE_INT:
				return false
			var notch := clampi(int(value), -1, 1)
			if notch == 0:
				return false
			if not actor.has_method("stack_nock"):
				return false
			if _held_offhands.has(actor) and _held_offhands[actor].mode == "volley":
				return false
			actor.stack_nock(notch)
			return true
		"loot_stuck":
			return pull_lodged(actor)
		"loot", "climb_out", "ping":
			if world_action.is_valid():
				return bool(world_action.call(actor, action, value))
	return false


## How close a body has to be for `K` to pull a blade out of it.
const LODGED_REACH := 2.6


## The body's `K`: the nearest body carrying a thrown blade gives one back, and
## the piece goes into its collector's hand. The soul's own back is asked too, so a
## blade that stuck in the thrower can be recovered. Answers whether one came out.
func pull_lodged(actor: Actor) -> bool:
	if loot == null or not is_instance_valid(actor) or not actor.alive or actor.downed or _warband == null or _warband.lent or player_of(actor) <= 0:
		return false
	if (field_access.is_valid() and not field_access.call(actor)) or _warband.is_in_town(player_of(actor)):
		return false
	var found: Actor = null
	var best := LODGED_REACH
	for candidate in _spawned:
		if not is_instance_valid(candidate) or candidate == actor:
			continue
		if not candidate.has_method("lodged_pieces") or candidate.lodged_pieces().is_empty():
			continue
		if field_access.is_valid() and not field_access.call(candidate): continue
		var gap: float = candidate.global_position.distance_to(actor.global_position)
		if gap > best:
			continue
		found = candidate
		best = gap
	if found == null and actor.has_method("lodged_pieces") \
			and not actor.lodged_pieces().is_empty():
		found = actor
	if found == null:
		return false
	var piece := str(found.lodged_pieces().back())
	if piece.is_empty() or not loot.receive_item(actor.peer_id, piece, actor.global_position).ok:
		return false
	found.take_lodged()
	var pick_at := actor.global_position + Vector3.UP
	SfxScript.pickup(pick_at)
	CombatReceipts.record_fx("pickup", pick_at)
	return true

# --- backward reconciliation ------------------------------------------------

## The longest rewind the host performs for one client action: half a second.
const MAX_LAG_TICKS := 30
## One tick is one physics frame - `sim_tick()`'s unit, the number a snapshot is
## named by and the number a peer's action is rewound to (`project.godot` holds
## the physics rate at 60 for every machine).
const SIM_TICK_HZ := 60.0

## Arms one body's damage window with the rewind its owner needs. `view` is the
## server tick that peer was drawing when it acted; a host-driven body carries
## none, so it resolves against the present.
func arm_lag(actor: Actor, view: int) -> void:
	if actor == null or not is_instance_valid(actor):
		return
	actor.combat.lag_rewind = lag_history
	actor.combat.lag_tick = _tick
	actor.combat.lag_ticks = 0
	# Only an action that arrived with a view tick came from a peer: the host's
	# own verbs pass -1 and resolve against the present.
	if view >= 0:
		actor.combat.lag_ticks = clampi(_tick - view, 0, MAX_LAG_TICKS)

## Every body the history keeps: the players, then whatever the scene adds (the
## world's own mobs), so a guest's blade finds the watcher it saw.
func _lag_subjects() -> Array:
	var out: Array = []
	for body in _spawned:
		if is_instance_valid(body) and not body.floor_pending:
			out.append(body)
	if lag_extras.is_valid():
		var extra: Variant = lag_extras.call()
		if extra is Array:
			out.append_array(extra)
	return out

## Drop the history at a scene hand-off: no frame from the last place is a pose
## a peer can act on in this one.
func clear_lag_history() -> void:
	lag_history.clear()

# --- input -----------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled:
		return
	# Ctrl + wheel belongs to the camera, never to the equipped weapon.
	if event is InputEventMouseButton and event.pressed and _zoom_press(event):
		get_viewport().set_input_as_handled()
		return
	if active_actor == null or not active_actor.alive:
		return
	if active_actor.has_method("is_avatar_uncontrolled") and active_actor.is_avatar_uncontrolled():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if _command(event):
			get_viewport().set_input_as_handled()
			return
	if event is InputEventMouseButton and event.pressed:
		_mouse_press(event)

func _input(event: InputEvent) -> void:
	if not input_enabled:
		return
	if event is InputEventMouseMotion:
		mouse_look(event)
		return
	if active_actor == null:
		return
	if event is InputEventKey and not event.pressed:
		if event.keycode == KEY_SPACE:
			if active_actor.fly_ascend:
				_act("fly_ascend", false)
		elif event.keycode in [KEY_F, KEY_G]:
			var secondary: bool = event.keycode == KEY_G
			var slot_k := "g" if secondary else "f"
			if active_actor.skill_for(secondary) == "grapple_hook": _act("release_hook", secondary)
			if active_actor.skill_for(secondary) == "fire_ray": _act("release_ray", slot_k)
		elif event.keycode in [KEY_1, KEY_2, KEY_3, KEY_4]:
			var num_slot := str(event.keycode - KEY_0)
			if active_actor.skill_for_slot(num_slot) == "fire_ray":
				_act("release_ray", num_slot)
	if event is InputEventMouseButton and not event.pressed:
		_mouse_release(event)

## Possession and its in-world reward inspection steer the very same eye.
func mouse_look(event: InputEventMouseMotion) -> void:
	if input_enabled and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and camera_rig != null \
			and (active_actor != null or watching() != null):
		camera_rig.rotate_view(-event.relative.x * 0.004, event.relative.y * 0.004)

func _command(event: InputEventKey) -> bool:
	var actor := active_actor
	var yaw := camera_rig.yaw if camera_rig != null else 0.0
	match event.keycode:
		KEY_Z:
			_act("consume", "bandage")
		KEY_V:
			_act("consume", "potion")
		KEY_SPACE:
			if actor.skill_effects.fly_left > 0.0:
				_act("fly_ascend", true)
				return true
			var roll := event.shift_pressed or Input.is_physical_key_pressed(KEY_SHIFT)
			var side := _strafe_axis() if roll else 0
			if side != 0:
				# Commit straight across the view, not along a held W/S diagonal
				# or the previous tick's movement. The host takes off immediately.
				var lateral := Vector2(cos(yaw), -sin(yaw)) * side
				if actor.authoritative:
					actor.move_direction = lateral
				else:
					_dive_direction = lateral
			_act("jump", roll)
		KEY_C:
			_act("crouch", not actor.crouch.crouch_requested)
		KEY_X:
			# Shoulder swap, as the frontier binds it: the eye crosses to the other
			# side of the body and the crosshair keeps pointing where it pointed.
			if camera_rig != null:
				camera_rig.swap()
		KEY_F, KEY_G:
			var secondary: bool = event.keycode == KEY_G
			# The wire verbs identify slots, not the physical keys bound to them.
			var action := "skill_f" if secondary else "throw"
			var sample := aim_sample()
			if actor.authoritative or actor.skill_for(secondary) != "throw":
				_act(action, sample.point, sample.origin)
			else:
				_act(action, {"aim": sample.point, "shot_seq": _next_shot_seq()}, sample.origin)
		KEY_1, KEY_2, KEY_3, KEY_4:
			var slot_key := str(event.keycode - KEY_0)
			if not actor.skill_for_slot(slot_key).is_empty():
				var sample := aim_sample()
				_act("skill_slot", {"slot": slot_key, "aim": sample.point}, sample.origin)
		_:
			return false
	return true

## Ctrl + the wheel: the eye in and out. Wheel up pulls the eye in, wheel down
## pushes it out. It does not look at the pointer: a panel that owns it is a
## full-rect `Control` that eats the event before any `_unhandled_input` sees it,
## so a menu is already the wall the wheel cannot cross. What it does need is a
## body on the boom - a soul between bodies has no distance to shorten.
func _zoom_press(event: InputEventMouseButton) -> bool:
	if not event.ctrl_pressed:
		return false
	var notches := 0
	match event.button_index:
		MOUSE_BUTTON_WHEEL_UP:
			notches = 1
		MOUSE_BUTTON_WHEEL_DOWN:
			notches = -1
		_:
			return false
	if camera_rig == null or camera_rig.active_body() == null:
		return false
	camera_rig.zoom_by(notches)
	return true

## Varied overhand melee combo sequences so LMB mixes angles naturally without
## repeating the same swing back-to-back or forcing underhand swings.
static func _melee_combo_for(rig, hand: String) -> Array[String]:
	if hand == "left":
		return ["diagonal_left", "diagonal_right"]
	if rig == null:
		return ["diagonal_right", "diagonal_left"]
	if rig.staff_active:
		return ["diagonal_right", "diagonal_left", "diagonal_right", "overhead"]
	if rig.swings_two_handed():
		if rig.accepts_melee_variant("right", "hewing_cut"):
			return ["diagonal_right", "diagonal_left", "diagonal_right", "hewing_cut"]
		return ["diagonal_right", "diagonal_left", "diagonal_right", "overhead"]
	if rig.main_hand_kind == "dagger":
		return ["diagonal_right", "diagonal_left", "diagonal_right", "stab", "overhead"]
	if rig.sword_index in [ItemPassives.AXE_INDEX, 3]:
		# Axes & clubs: varied overhand chops only (forehand diagonal -> backhand diagonal -> vertical overhead).
		return ["diagonal_right", "diagonal_left", "overhead"]
	# One-hand swords: forehand overhand slash -> backhand overhand slash -> quick thrust.
	return ["diagonal_right", "diagonal_left", "stab"]


func _on_actor_loadout_changed(actor: Actor) -> void:
	if actor == active_actor:
		_next_combo_index = 0
		_next_swing_side = 1
		_last_combo_key = ""


static func _combo_key(rig) -> String:
	if rig == null:
		return ""
	return "%s:%s:%d:%s" % [str(rig.weapon), str(rig.main_hand_kind), int(rig.sword_index), str(rig.sword_skin)]


static func _combo_index_for(rig, hand: String, variant: String) -> int:
	var combo := _melee_combo_for(rig, hand)
	var idx := combo.find(variant)
	return idx if idx >= 0 else 0


func _move_keys_held() -> bool:
	return Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_A) \
		or Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_D)


## Shift is Sprint during movement: never hijack sprinting melee into an endless
## underhand swing, and never trap axes in underhand-only spam.
func _wants_technique(actor: Actor, shift_pressed: bool) -> bool:
	if not shift_pressed or actor == null or actor.rig == null:
		return false
	if actor.rig.player_technique().is_empty():
		return false
	if actor.rig.weapon == "sword" and actor.rig.main_hand_kind == "sword" \
			and actor.rig.sword_index in [ItemPassives.AXE_INDEX, 3]:
		return false
	if _move_keys_held() or actor.velocity.slide(Vector3.UP).length() > 0.5:
		return false
	return true


func _pick_local_combo_variant(rig, advance: bool = false) -> Dictionary:
	var key := _combo_key(rig)
	var now := Time.get_ticks_msec() * 0.001
	if key != _last_combo_key or (now - _last_combo_sec) > COMBO_RESET_SECONDS:
		_last_combo_key = key
		_next_combo_index = 0
		_next_swing_side = 1
	var combo := _melee_combo_for(rig, "right")
	var idx := posmod(_next_combo_index, combo.size())
	var variant: String = combo[idx]
	if advance:
		_last_combo_sec = now
		_next_combo_index = (idx + 1) % combo.size()
		_next_swing_side = 1 if combo[_next_combo_index] == "diagonal_right" else -1
	return {"variant": variant, "combo_index": idx}


func _mouse_press(event: InputEventMouseButton) -> void:
	var actor := active_actor
	var sample := aim_sample()
	var weapon: String = actor.rig.weapon
	match event.button_index:
		MOUSE_BUTTON_LEFT:
			if _attack_held: return
			_attack_held = true
			var use_tech := _wants_technique(actor, event.shift_pressed)
			_guest_shift_held = use_tech
			var pick := _pick_local_combo_variant(actor.rig, not actor.authoritative and weapon in ["sword", "dagger", "dual"] and not use_tech)
			var variant: String = actor.rig.player_technique() if use_tech else str(pick.variant)
			var payload := {"aim": sample["point"], "variant": variant,
				"technique": use_tech, "combo_index": int(pick.combo_index)}
			if not actor.authoritative and weapon == "bow" and actor.rig.is_crossbow():
				payload["shot_seq"] = _next_shot_seq()
			_act("attack_down", payload, sample["origin"])
			if weapon == "bow" and actor.combat.quiver_empty(): draw_refused.emit(local_peer_id)
		MOUSE_BUTTON_RIGHT:
			if _right_button != RightButton.UP: return
			if weapon == "bow":
				_right_button = RightButton.VOLLEY
				var vpayload := {"aim": sample.point, "variant": ""}
				if not actor.authoritative and actor.rig.is_crossbow():
					vpayload["shot_seq"] = _next_shot_seq()
				_act("volley_down", vpayload, sample.origin)
				if actor.combat.quiver_empty(): draw_refused.emit(local_peer_id)
				return
			if actor.has_staff_cast():
				_right_button = RightButton.CAST
				_act("cast_down", {"aim": sample.point, "variant": ""}, sample.origin)
				return
			if weapon == "dual":
				_right_button = RightButton.OFFHAND
				var cut := "diagonal_right" if actor.rig.melee_variant("left") == "diagonal_left" else "diagonal_left"
				_guest_offhand_variant = "diagonal_left" if cut == "diagonal_right" else "diagonal_right"
				_act("off_attack_down", {"aim": sample.point, "variant": cut}, sample.origin)
				return
			_right_button = RightButton.GUARD
			var look: Vector3 = camera_rig.aim_ray().direction if camera_rig != null else Vector3.FORWARD
			_act("block", {"pressed": true, "forward": look})
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
			var notch := 1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1
			if actor.has_method("has_meatball_loaded") and actor.has_meatball_loaded():
				_act("yeet_meatball", {"aim": sample.point}, sample.origin)
				return
			if weapon == "bow":
				if actor.has_method("can_warthog_mag_dump") and actor.can_warthog_mag_dump():
					_act("warthog_mag_dump", {"aim": sample.point}, sample.origin)
					return
				# The wire is live: a notch forward pulls another shaft out of the
				# quiver and pinches it between the fingers, a notch back puts one
				# away. Outside a draw the wheel does nothing on a bow.
				_act("nock", notch)
			elif actor.rig.staff_active:
				_melee("overhead", sample)
			elif weapon == "dual" and not (notch > 0 and actor.rig.main_hand_kind == "dagger"):
				var look: Vector3 = camera_rig.aim_ray().direction if camera_rig != null else Vector3.FORWARD
				_act("dual_block", look)
			elif weapon in ["sword", "dagger", "dual"]:
				var variant := "overhead" if (actor.rig.swings_two_handed() and not actor.rig.is_spear()) or notch < 0 else "stab"
				_melee(variant, sample)

## Read the same attack gate for the first press and every subsequent cycle.
## Temporary interruptions keep the intent; death, missing input and gear changes
## retire it. No extra cooldown, damage roll or client-side combat clock.
func _step_attack(actor: Actor, first_press := false, hand := "right") -> bool:
	var holds := _held_offhands if hand == "left" else _held_attacks
	if not holds.has(actor): return false
	if hand == "right" and actor.rig.weapon == "bow" and _held_offhands.has(actor) \
			and _held_offhands[actor].mode == "volley": return false
	if not actor.alive or actor.downed or (actor.frame_driven and actor.input_age > 1.10):
		_end_attack(actor, false, hand)
		return false
	if (actor.combat.blocking and not first_press) or actor.rig.is_consuming(): return false
	var run = actor.roguelite
	if is_instance_valid(run):
		if run.extra_attacks.active: return false
		if run.extra_attacks.pending > 0 and actor.rig.phase not in ["DRAWING", "HOLDING"]: return false
	var held := holds[actor]
	if held.released and Time.get_ticks_msec() * 0.001 > held.buffer_until:
		_end_attack(actor, false, hand)
		return false
	var rig = actor.rig
	# Refresh a remote peer's aim from the freshest received release/move sample
	# so auto-released bows and held casts shoot where the player looks NOW.
	if actor.frame_driven:
		var now_sec := Time.get_ticks_msec() * 0.001
		if now_sec <= actor.pending_release_until and actor.pending_release_aim.is_finite():
			_aim(actor, actor.pending_release_aim,
				actor.pending_release_origin if actor.pending_release_origin.is_finite() else null)
		elif actor.latest_aim_point.is_finite():
			_aim(actor, actor.latest_aim_point,
				actor.latest_aim_origin if actor.latest_aim_origin.is_finite() else null)
	arm_lag(actor, actor.view_tick if actor != active_actor else -1)
	var started := false
	match held.mode:
		"bow", "volley":
			if rig.phase == "HOLDING":
				# Give a remote peer a short grace window at full draw for its
				# live `"attack_up"` or `"aim_release"` (carrying exact post-turn
				# aim & shot_seq) to arrive across WAN jitter before host fallback.
				if actor.frame_driven and not held.released and rig._phase_time < 0.28 \
						and Time.get_ticks_msec() * 0.001 > actor.pending_release_until:
					return false
				actor.combat.release_draw()
				started = true
			elif rig.phase == "DRAWING" and held.released and not rig.is_crossbow():
				# Buffered WAN bow tap: wait until minimum meaningful draw charge
				# instead of firing a 0-damage arrow on the exact tick draw began.
				if rig.draw_charge >= 0.22:
					actor.combat.release_draw()
					_end_attack(actor, true, hand)
					return true
				return false
			elif actor.frame_driven and rig.is_crossbow() and held.fired and not held.released \
					and rig.phase == "READY" and rig.hands_ready_for_action() \
					and Time.get_ticks_msec() * 0.001 - held.last_cycle_sec < 0.22 \
					and Time.get_ticks_msec() * 0.001 > actor.pending_release_until:
				# Wait briefly for guest's `"aim_release"` with fresh shot_seq & aim
				# before host auto-cycles a held crossbow/repeater as fallback.
				return false
			elif actor.combat.begin_draw(3 if held.mode == "volley" else 1, held.mode == "volley"):
				if rig.is_automatic() and not held.released: rig.set_repeater_held(true)
				held.last_cycle_sec = Time.get_ticks_msec() * 0.001
				started = true
		"staff":
			var sw: Node3D = actor.roguelite.director.world if (actor.roguelite != null and actor.roguelite.director != null and is_instance_valid(actor.roguelite.director.world)) else get_parent() as Node3D
			started = actor.cast_staff_primary(sw, actor.combat.aim_point)
		"melee":
			if actor.combat.begin_melee(hand, held.variant):
				if not held.technique:
					var combo := _melee_combo_for(actor.rig, hand)
					held.combo_index = (held.combo_index + 1) % combo.size()
					held.variant = combo[held.combo_index]
					if hand == "right" and actor == active_actor:
						_last_combo_key = _combo_key(actor.rig)
						_last_combo_sec = Time.get_ticks_msec() * 0.001
						_next_combo_index = held.combo_index
						_next_swing_side = 1 if held.variant == "diagonal_right" else -1
				started = true
	if started:
		held.fired = true
		if held.released:
			# For buffered non-crossbow bow taps that just started DRAWING at
			# charge=0, keep the latch alive briefly so the arrow builds charge.
			if held.mode in ["bow", "volley"] and not rig.is_crossbow() and rig.phase == "DRAWING":
				held.buffer_until = maxf(held.buffer_until, Time.get_ticks_msec() * 0.001 + 0.35)
				return true
			_end_attack(actor, true, hand)
	return started

func hold_for_floor(actor: Actor) -> void:
	actor.fire_ray_held_slot = ""
	actor.fly_ascend = false
	_end_attacks(actor)
	actor.set_floor_pending(true)

func leave_floor(actor: Actor) -> void:
	actor.fire_ray_held_slot = ""
	actor.fly_ascend = false
	if actor == active_actor:
		cancel_attack()
	_end_attacks(actor)
	actor.set_floor_pending(false)
	actor.reset_field_motion()

func _end_attacks(actor: Actor) -> void:
	_end_attack(actor)
	_end_attack(actor, false, "left")

func _end_attack(actor: Actor, release := false, hand := "right") -> void:
	var holds := _held_offhands if hand == "left" else _held_attacks
	var held := holds.get(actor) as HeldAttack
	if held == null: return
	# WAN tap-input buffer: if a remote peer's button-up arrived in the same
	# jitter/retransmit burst as button-down just ticks before recovery ended,
	# hold the tap briefly so it fires on the first ready tick instead of dropping.
	if release and actor.frame_driven and not held.fired and not held.released:
		held.released = true
		held.buffer_until = Time.get_ticks_msec() * 0.001 + 0.22
		return
	holds.erase(actor)
	if not _held_attacks.has(actor) and not _held_offhands.has(actor):
		var cancel := _end_attacks.bind(actor)
		actor.rig.loadout_changed.disconnect(cancel)
		actor.tree_exiting.disconnect(cancel)
	if actor == active_actor:
		if hand == "left": _right_button = RightButton.UP
		else: _attack_held = false
	if held.mode not in ["bow", "volley"]: return
	if actor.rig.is_automatic():
		actor.rig.set_repeater_held(_held_attacks.has(actor) or _held_offhands.has(actor))
	if hand == "right" and _held_offhands.has(actor) and _held_offhands[actor].mode == "volley": return
	var run = actor.roguelite
	var bonus: bool = is_instance_valid(run) and run.extra_attacks.active
	if not bonus and actor.rig.phase in ["DRAWING", "HOLDING"]:
		# Only a bow has a partial draw. A crossbow press already committed its release.
		if not release: actor.combat.stop_for_action()
		elif not actor.rig.is_automatic(): actor.combat.release_draw()

## Menus, drafts and lost focus cannot leave a trigger running behind the UI.
func cancel_attack() -> void:
	var run = active_actor.roguelite if is_instance_valid(active_actor) else null
	var bonus: bool = is_instance_valid(run) and (run.extra_attacks.pending > 0 or run.extra_attacks.active)
	var guest_active: bool = is_instance_valid(active_actor) and not active_actor.authoritative \
		and (active_actor.rig.extra_attack_rate > 1.01 or Time.get_ticks_msec() * 0.001 <= active_actor._local_action_until)
	var tethered: bool = is_instance_valid(active_actor) and (active_actor.skill_effects.grapple.active or active_actor.skill_effects.remote_pull)
	var ray_held: bool = is_instance_valid(active_actor) and not active_actor.fire_ray_held_slot.is_empty()
	if ray_held:
		_act("release_ray", "")
	if is_instance_valid(active_actor) and active_actor.fly_ascend:
		_act("fly_ascend", false)
	if not _attack_held and _right_button == RightButton.UP and not bonus and not guest_active and not tethered: return
	_attack_held = false
	_right_button = RightButton.UP
	_act("stop", null)

func _notification(what: int) -> void:
	if what in [NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_FOCUS_OUT]: cancel_attack()

func _exit_tree() -> void:
	for actor: Actor in _held_attacks.keys(): _end_attack(actor)
	for actor: Actor in _held_offhands.keys(): _end_attack(actor, false, "left")

func _mouse_release(event: InputEventMouseButton) -> void:
	var actor := active_actor
	if event.button_index == MOUSE_BUTTON_LEFT and _attack_held:
		_attack_held = false
		var sample := aim_sample()
		if actor != null and not actor.authoritative and actor.rig.weapon == "bow" and not actor.rig.is_automatic() \
				and actor.rig.phase in ["DRAWING", "HOLDING"]:
			_act("attack_up", {"aim": sample["point"], "shot_seq": _next_shot_seq()}, sample["origin"])
		else:
			_act("attack_up", sample["point"], sample["origin"])
	elif event.button_index == MOUSE_BUTTON_RIGHT:
		var released := _right_button
		_right_button = RightButton.UP
		if released == RightButton.VOLLEY:
			var sample := aim_sample()
			if actor != null and not actor.authoritative and actor.rig.weapon == "bow" and not actor.rig.is_automatic() \
					and actor.rig.phase in ["DRAWING", "HOLDING"]:
				_act("volley_up", {"aim": sample.point, "shot_seq": _next_shot_seq()}, sample.origin)
			else:
				_act("volley_up", sample.point, sample.origin)
			return
		if released in [RightButton.OFFHAND, RightButton.CAST]:
			var sample := aim_sample()
			_act("cast_up" if released == RightButton.CAST else "off_attack_up", sample.point, sample.origin)
			return
		_act("block", {"pressed": false, "forward": Vector3.ZERO})

func _melee(variant: String, sample: Dictionary) -> bool:
	return _act("melee", {"aim": sample["point"], "variant": variant},
		sample["origin"])

## Route scene interactions through the same authority as player controls.
func act(action: String, value: Variant = null) -> bool:
	return _act(action, value)

## The way the player's eye is pointing, flat. The camera owns the aim ray; the
## body's own facing follows its feet, so a HUD line that says "behind you" has to
## read the view and not the rig.
func view_forward() -> Vector3:
	var yaw := camera_rig.yaw if camera_rig != null else 0.0
	return Vector3(-sin(yaw), 0.0, -cos(yaw))


func _next_shot_seq() -> int:
	_shot_seq_counter += 1
	return _shot_seq_counter


## Client-side held-attack continuation on the guest's own predicting body:
## chains melee swings (alternating sides), draws/auto-releases bows at full
## draw (sending exact live aim + shot_seq to the host), and fires repeater
## bursts on frame 0 so holding LMB/RMB feels identical to Player 1.
func _step_predicted_attack(actor: Actor) -> void:
	if not actor.prediction_active() or not input_enabled:
		return
	if actor.combat.blocking or actor.rig.is_consuming() or actor.rig.is_ability():
		return
	var rig = actor.rig
	if _right_button == RightButton.VOLLEY and rig.weapon == "bow":
		_step_predicted_bow(actor, true)
		return
	if _attack_held:
		if rig.weapon == "bow":
			_step_predicted_bow(actor, false)
		elif rig.weapon in ["sword", "dagger", "dual"]:
			if actor.combat.melee_progress_for("right") >= 1.0 - 0.000001 and rig.can_begin_melee("right"):
				var shift_live := Input.is_physical_key_pressed(KEY_SHIFT) or _guest_shift_held
				var use_tech := _wants_technique(actor, shift_live)
				var pick := _pick_local_combo_variant(rig, false)
				var variant: String = rig.player_technique() if use_tech else str(pick.variant)
				if actor.combat.predict_melee("right", variant):
					actor._mark_local_action(0.55)
					if not use_tech:
						_pick_local_combo_variant(rig, true)
	if _right_button == RightButton.CAST and actor.has_staff_cast():
		if rig.hands_ready_for_action():
			var sample := aim_sample()
			actor._apply_predicted_aim(sample["point"], sample["origin"])
			if actor.combat.predict_staff():
				actor._mark_local_action(0.55)
	if _right_button == RightButton.OFFHAND and rig.weapon == "dual":
		if actor.combat.melee_progress_for("left") >= 1.0 - 0.000001 and rig.can_begin_melee("left"):
			var cut := _guest_offhand_variant
			if actor.combat.predict_melee("left", cut):
				actor._mark_local_action(0.55)
				_guest_offhand_variant = "diagonal_left" if cut == "diagonal_right" else "diagonal_right"


func _step_predicted_bow(actor: Actor, volley: bool) -> void:
	var rig = actor.rig
	if rig.phase == "HOLDING":
		var sample := aim_sample()
		var shot_seq := _next_shot_seq()
		actor._apply_predicted_aim(sample["point"], sample["origin"])
		actor.pending_predicted_shot_seq = shot_seq
		if actor.combat.predict_release_draw():
			actor._mark_local_action(0.55)
			if sync != null:
				sync.send_action(player_of(actor), "aim_release",
					{"aim": sample["point"], "shot_seq": shot_seq, "volley": volley}, sample["origin"], view_tick())
		actor.pending_predicted_shot_seq = 0
		return
	if rig.phase == "READY" and rig.hands_ready_for_action():
		if rig.is_crossbow():
			var sample := aim_sample()
			var shot_seq := _next_shot_seq()
			actor._apply_predicted_aim(sample["point"], sample["origin"])
			actor.pending_predicted_shot_seq = shot_seq
			if actor.combat.predict_draw(3 if volley else 1, volley):
				if rig.is_automatic():
					rig.set_repeater_held(true)
				actor._mark_local_action(0.55)
				if sync != null:
					sync.send_action(player_of(actor), "aim_release",
						{"aim": sample["point"], "shot_seq": shot_seq, "volley": volley}, sample["origin"], view_tick())
			actor.pending_predicted_shot_seq = 0
		else:
			if actor.combat.predict_draw(3 if volley else 1, volley):
				actor._mark_local_action(0.6)


## Run one verb on the possessed body with the camera ray that produced it.
## A guest owns no combat authority: it predicts locomotion, aim, animation and
## cosmetic shots locally on frame 0 while handing every verb to the host.
func _act(action: String, value: Variant, origin: Variant = null) -> bool:
	var actor := active_actor
	if actor == null or not is_instance_valid(actor) or not actor.alive:
		return false
	if actor.authoritative:
		# The host's own body is the present: there is nothing to rewind.
		arm_lag(actor, -1)
		return _perform(actor, action, value, origin)
	actor.predict_action(action, value, origin)
	if action != "jump" and sync != null:
		sync.send_action(player_of(actor), action, value, origin, view_tick())
	return true
