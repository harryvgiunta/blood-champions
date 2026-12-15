extends "res://scripts/warband/cage_watcher.gd"
## The hollow warden with a bow: the trail's hidden archers.
##
## A watcher is a club-and-shiv ambusher; this one is the same authored body, the
## same variant table and the same sampler, with a shortbow in its hand and a
## different exchange: it never closes to blade reach. It holds a ring 8-16 m out,
## draws the shortbow, and puts a real `arrow.gd`
## shaft through the air with the cinder devil's own lead and drop - the arrow is
## spawned through the world's projectile list, so a co-op guest draws the same
## flight and only the host resolves the hit. When a body closes inside 6 m it
## gives ground 3-6 m rather than trading, and it never leaves the trees it was
## posted in: the leash is the group's own anchor, not the player's position.
##
## Hidden until sprung: `player` stays null and the body rests in its crouch, so
## nothing notices a body walking past at 25 m. The scene polls
## the three-group ambush and calls `begin_ambush()` on all three at once; a blow
## that lands on the archer springs it the same way.
##
## In a run, from level two, the wave also deals every archer one of the ranged
## fire rites from `DemonFire.RITE_POOL` - the ones that reach its 8-16 m bow
## ring, Fire Ray among them. It casts on its own clock in
## `CIRCLE`, between arrows, through the parent `devil_mob` windup; the fire is
## booked to the archer's own 91 and can hit every player in its shape. A
## campaign/trail archer has no wave spec and keeps its bow alone.

const ArrowScript = preload("res://scripts/arrow.gd")
const TerrainScript = preload("res://scripts/warband/terrain.gd")

## The catalog piece in the rig's bow slot.
const BOW_ITEM := "bow_short"

## The catalog ammunition the corpse gives back: the shafts a hidden archer was
## drawing from. The wood is where a band that ran its quiver dry re-supplies, and
## the body that was shooting at you is the one worth bending over. The bunch is
## 10-20 shafts, off the body's own identity (`carried_arrows()`), so a corpse
## killed on two machines still carries the same count.
const ARROW_ITEM := "arrow"
const CARRIED_ARROWS_MIN := 10
const CARRIED_ARROWS_MAX := 20

## The ring it holds: never inside this, never past that - and it retreats when a
## blade gets closer than the inner edge. The two numbers are what make fighting
## one a march up the trail instead of a scrum.
const HOLD_NEAR := 8.0
const HOLD_FAR := 16.0
const RETREAT_UNDER := 6.0
## An ambush is not a chase. The warden's own 3.6 m/s run made closing on one a
## footrace it always won; at two-thirds speed a walking body nearly holds it and
## a running body catches it. The sideways step is quieter again, so a body at
## the ring can actually line up a cut.
const MOVE_SCALE := 0.68
const STRAFE_SCALE := 0.70
## The farthest it will shoot: the outside edge of the hold band, so a body
## running the lane is only under fire while it is actually inside the ring.
const MAX_SHOT := 18.0
## The tree group it belongs to. Past this it walks home instead of following the
## player down the lane - an archer is an ambush, not a hunter.
const LEASH := 13.0

## **The lone archer.** A band of one is not a volley from cover: there is no
## packmate to cover the ground it gives up, so the body fights the way the
## arena's cloned ranger does instead of standing in its trees. It holds a longer
## ring, walks to a fresh spot around its post after every shot (and every time a
## blade closes), and answers contact by breaking to that spot rather than
## backstepping three metres. `elite` is set by the scene; the road's chain
## archers are not elite - they are the wood's small bodies with a shortbow, and
## they hold a post like everything else in their band.
const ELITE_HOLD_NEAR := 11.0
const ELITE_HOLD_FAR := 24.0
const ELITE_BREAK := 9.0
const ELITE_LEASH := 26.0
## How long it walks to the next spot before it starts looking for a shot again.
const ELITE_STEP_SECONDS := 2.2
## Where the next spot is drawn: a ring around the post, out of a blade's reach
## and inside its own.
const ELITE_SPOT_NEAR := 12.0
const ELITE_SPOT_FAR := 20.0

## The cinder devil's bow, the one the frontier's own archers fire: 30 m/s with
## the arrow's own 4 m/s^2 drop, aimed a tenth of a second ahead. The string
## draws over the telegraph; the release is booked only if its lane is clear.
const ARROW_SPEED := 30.0
const ARROW_GRAVITY := 4.0
const LEAD_SECONDS := 0.12
const DRAW_SECONDS := 0.85
## A 16-bit loose serial and an 8-bit elevation fit exactly in x.w's float32.
## Yaw already rides on the body's snapshot; a blocked shot changes no serial.
const SHOT_MASK := 0xffff
const MAX_BOW_PITCH := 1.48
## The beat between two shafts. Three of these in one band is already a hard
## fight; it is the *number* of arrows, not one arrow's damage, that should hurt.
const COOLDOWN_SECONDS := 3.0
## What one shaft takes off, before the scene's `blow_scale` dial.
const ARROW_DAMAGE := 6.0
## A wave books a warden's blow under its own source id (91).
## The arrow carries the same id, so a death is attributed to the wood.
const DAMAGE_SOURCE := 91
## Terrain, the warband's bodies (layer 4) and the raised shield (layer 8).
## A mob's body (layer 2) is not
## in it, so a shaft never hits the archer's own pack.
const HIT_MASK := 1 | 4 | 8

## Where the archer's group stands. The scene sets it through `set_anchor()`; the
## archer holds the ground around it and never hunts past `LEASH` from it.
var anchor := Vector3.ZERO
## The world scene, for `_keep_projectile()` so co-op clients see the shaft.
var host: Node3D = null
## Shafts this body has released, for the scene and the regression.
var shots_fired := 0
## True once the ambush is sprung; a hidden archer crouches and holds its fire.
var ambush_awake := false
## True for the lone watchman whose brain is the arena clone's: see `ELITE_*`.
var elite := false
## What one shaft takes off this body's bow, before the scene's `blow_scale`: a
## runt's shortbow looses a runt's blow, a warden's the warden's.
var shot_damage := ARROW_DAMAGE

var _retreat := 0.0
var _bow_pitch := 0.0
var _has_anchor := false
## Seconds left walking to a fresh spot, and the spot itself (elite only).
var _step := 0.0
var _step_to := Vector3.ZERO


func _ready() -> void:
	# Before the parent's `_ready` reads them: the road's archers carry the
	# hardened pool, like every other road watcher, and the bow in their hand.
	# The scene's `pool_scale` is the parent's dial and lands there, once.
	health_pool = HARDENED_HEALTH
	weapon_item = BOW_ITEM
	super()
	# The numbers this body fights with are its own: a bow's reach is the ring,
	# not `profile.reach`, and the cooldown and draw are the arrow's clock.
	profile["damage"] = ARROW_DAMAGE
	profile["cooldown"] = COOLDOWN_SECONDS
	profile["windup"] = DRAW_SECONDS
	profile["lunge"] = 0.0 # The bow plants through the release; it isn't a thrust.
	_visual.configure_gait(name.hash(), MOVE_SCALE)
	profile["sight"] = 40.0
	profile["strafe"] = 0.55
	# A runt stays a runt at range: the wood's small body looses a third of a
	# warden's shaft, the same share its blade carries (`cage_watcher.RUNT_SHARE`).
	if mob_id == RUNT_ID:
		shot_damage = ARROW_DAMAGE * RUNT_SHARE
	weapon_item = BOW_ITEM
	_apply_weapon()
	_attack_cooldown = 0.4


## A bow in the open: the road's chain fields archers that are not hidden, so
## they stand their watch and fight whoever comes instead of sleeping in a crouch.
func stand_watch() -> void:
	ambush_awake = true


## An archer's charge ends at its own holding ring. It runs in to bow range and
## looses there, rather than closing to a blade's reach it never uses.
func _charge_reach() -> float:
	return ELITE_HOLD_NEAR if elite else HOLD_NEAR


## A wave bow needn't run all the way to the inner ring. It can fight as
## soon as the actual bow lane clears, including after leaving its post.
func _wave_weapon_in_range(_distance: float) -> bool:
	return global_position.distance_to(_target.global_position) <= (ELITE_HOLD_FAR if elite else HOLD_FAR) and _shot_lane(_bow_origin())


## The group's post. Held as both the roam home and the leash centre.
func set_anchor(point: Vector3) -> void:
	anchor = point
	home = point
	_has_anchor = true


## Spring the ambush on `target`: the scene calls this on the whole group on the
## same frame. Idempotent, and refused by a dead body.
func begin_ambush(target: Node3D) -> void:
	if ambush_awake or not alive or not MobSenses.can_target(target):
		return
	ambush_awake = true
	_retreat = 0.0
	# A beat of reaction before the first draw: the group has to see the body.
	_attack_cooldown = 0.9
	hunt(target)


## The scene's marker: a group stays asleep until a body comes close or a blow
## wakes it.
func is_ambusher() -> bool:
	return true


## A hidden archer is not handed a quarry. `world_scene` re-targets every guard
## within 55 m each frame, which would spring the ambush from the far end of the
## lane; the group's own poll and a landed blow are the only ways in. Once sprung,
## the base hunt applies unchanged.
func hunt(target: Node3D) -> void:
	if not ambush_awake:
		return
	super(target)


## A landed blow springs the group's mark even before the archer could see it.
func note_attacker(attacker: Node3D) -> void:
	ambush_awake = true
	super(attacker)


## A blow is a sighting: the body turns on whoever struck it, wherever it stands.
func take_damage(amount: float, source_id: int, headshot: bool = false) -> void:
	ambush_awake = true
	super(amount, source_id, headshot)


## A rolled rite's damage is the archer's own family (91), not the demons' 93 and
## not the caster's 90: the shaft and the fire come from the same body.
func fire_damage_source() -> int:
	return DAMAGE_SOURCE


## A spell is a line or a blast through the field, not a single shaft: it can take
## every living player in its shape, not only the quarry this archer faces.
func fire_targets() -> Array:
	return _spell_candidates()


## A neighbour's cry inside earshot is a sighting too: an archer that answers one
## is no longer pretending to be a bush.
func hear_alert(attacker: Node3D, at: Vector3) -> void:
	if not MobSenses.can_target(attacker):
		return
	ambush_awake = true
	super(attacker, at)


## The hidden stance: no quarry. `world_scene` stamps `player` on every guard
## within `AGGRO_RADIUS` every frame and the field cannot know better, so the body
## clears it itself until the ambush is sprung. The inherited tick still runs -
## gravity, the culler and the crouch all need it - but with no candidates it can
## never see a passing player at twenty metres.
func _physics_process(delta: float) -> void:
	if not ambush_awake:
		player = null
		targets.clear()
	super(delta)


# --- the exchange ----------------------------------------------------------

## The hold. Inside its ring it stands its ground, steps around the quarry and
## looses when the cooldown is spent; inside `RETREAT_UNDER` it gives 3-6 m of
## ground first; past `HOLD_FAR` it walks in - but never past its own leash.
func _circle(delta: float, distance: float, direction: Vector3) -> void:
	if not is_instance_valid(_target):
		super(delta, distance, direction)
		return
	if not _senses.seen:
		# Losing the view is not losing the fight: walk the last sighting, still
		# inside the group's own leash.
		_hunt(delta)
		return
	var to_target := _target.global_position - global_position
	to_target.y = 0.0
	var gap := to_target.length()
	var facing := to_target.normalized() if gap > 0.001 else direction
	_face_intent = facing
	# The archer defends its post rather than chasing players down the trail.
	if _has_anchor and not wave_pursuit:
		var home_offset := anchor - global_position
		home_offset.y = 0.0
		if home_offset.length() > (ELITE_LEASH if elite else LEASH):
			_move_intent = _steer(home_offset.normalized())
			_move_speed = float(profile.run_speed) * MOVE_SCALE
			_face_intent = facing
			return
	# The lone watchman's one difference: it walks to the spot it picked instead
	# of holding the ground the last shaft left from.
	if elite and _step > 0.0:
		_step = maxf(0.0, _step - delta)
		var to_spot := _step_to - global_position
		to_spot.y = 0.0
		if to_spot.length() > 0.7:
			_move_intent = _steer(to_spot.normalized())
			_move_speed = float(profile.run_speed) * MOVE_SCALE
			_face_intent = facing
			return
		_step = 0.0
	if gap < (ELITE_BREAK if elite else RETREAT_UNDER) and _retreat <= 0.0:
		if elite:
			# Contact is answered by leaving it, not by a three-metre backstep: the
			# spot is out of blade reach and it keeps the bow up on the way there.
			_pick_step()
			return
		# One beat of giving ground per close: 0.8-1.4 s at the run speed is the
		# 3-6 m the ring wants back.
		_retreat = _rng.randf_range(0.8, 1.4)
	if _retreat > 0.0:
		_retreat = maxf(0.0, _retreat - delta)
		var tangent := Vector3(-facing.z, 0.0, facing.x) * _strafe_dir
		_move_intent = _steer((-facing + tangent * 0.30).normalized())
		_move_speed = float(profile.run_speed) * MOVE_SCALE
		_face_intent = facing
		return
	if gap > (ELITE_HOLD_FAR if elite else HOLD_FAR):
		_move_intent = _steer(facing)
		_move_speed = float(profile.run_speed) * MOVE_SCALE
		return
	# Inside the band: step sideways across the quarry's front, slowly, and keep
	# the bow up. Nothing here walks into a blade.
	var tangent := Vector3(-facing.z, 0.0, facing.x) * _strafe_dir
	_move_intent = _steer(tangent * 0.55)
	_move_speed = float(profile.walk_speed) * 0.85 * STRAFE_SCALE
	if _attack_cooldown > 0.0 or gap > (ELITE_HOLD_FAR if elite else MAX_SHOT) \
			or not _senses.seen:
		return
	if not _shot_lane(_bow_origin()):
		# A trunk in the way: hold the shot and re-aim a beat later instead of
		# probing the wood sixty times a second.
		_attack_cooldown = 0.25
		return
	_choose_attack()
	_enter("WINDUP")


## The next spot around the post: drawn on the ring, out of a blade's reach, and
## inside the body's own leash. A lone archer that stood where it loosed was a
## turret; the arena's clone walks off its shot and the wood's does now as well.
func _pick_step() -> void:
	if not _has_anchor and not wave_pursuit:
		return
	var angle := _rng.randf_range(0.0, TAU)
	var radius := _rng.randf_range(ELITE_SPOT_NEAR, ELITE_SPOT_FAR)
	var offset := Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)
	if wave_pursuit and is_instance_valid(_target):
		_step_to = _target.global_position + offset
	else:
		_step_to = TerrainScript.grounded(anchor + offset)
	_step = ELITE_STEP_SECONDS


## This is a bow commitment, never the blade sampler's stab.
func _choose_attack() -> void:
	_commit_attack("bow")


## Track during the draw, not after it. Once the base locks the actual body
## yaw on entry to STRIKE, both the arrow and the held bow use that line.
func _advance_strike(delta: float) -> void:
	if state == "WINDUP" and is_instance_valid(_target):
		var origin := _bow_origin()
		var aim := _quarry_chest() + _target.velocity * LEAD_SECONDS
		var flight := origin.distance_to(aim) / ARROW_SPEED
		aim.y += 0.5 * ARROW_GRAVITY * flight * flight
		var line := aim - origin
		var flat := Vector3(line.x, 0.0, line.z)
		if flat.length_squared() > 0.0001:
			_face_intent = flat.normalized()
			_bow_pitch = clampf(atan2(line.y, flat.length()), -MAX_BOW_PITCH, MAX_BOW_PITCH)
			_visual.bow_pitch = _bow_pitch
	super(delta)


func _windup_seconds() -> float:
	return DRAW_SECONDS * maxf(0.0, windup_scale) / _rank_pace


func _cooldown_seconds() -> float:
	return COOLDOWN_SECONDS * maxf(0.0, swing_gap_scale) / maxf(0.01, difficulty_rate * _rank_pace)


## What one shaft is worth. The scene's `blow_scale` still weights it.
func _strike_damage() -> float:
	return shot_damage * blow_scale * _rank_power


## The release. No `attacked` signal: an arrow owns its own hit, so emitting the
## melee blow as well would book the damage twice. The rig plays the loose - it
## has been on the string since the windup opened - and the shaft leaves from the
## bow the body is actually holding.
func _resolve_strike() -> void:
	if not is_instance_valid(_target) or not alive:
		return
	# The release is once per shaft: solve it even if LOD skipped the last
	# drawn frame. Normal, runt and boss all leave the very same arrow rest.
	_visual.rig.refresh_bow_pose()
	var origin: Vector3 = _visual.rig.get_arrow_origin()
	if not _shot_lane(origin):
		return
	var heading := (_strike_direction * cos(_bow_pitch) + Vector3.UP * sin(_bow_pitch)).normalized()
	var parent := get_parent()
	if parent == null:
		return
	if is_instance_valid(_visual) and _visual.has_method("release_bow"):
		_visual.release_bow()
	var arrow := ArrowScript.new()
	arrow.source_id = DAMAGE_SOURCE
	arrow.shooter = self
	arrow.hit_mask = HIT_MASK
	arrow.authoritative_damage = true
	parent.add_child(arrow)
	arrow.launch(origin, heading, ARROW_SPEED, _strike_damage(), [get_rid()], origin)
	# The world's list is what a co-op guest's replays read: one call, so a shaft
	# drawn on the host is drawn on every peer.
	if is_instance_valid(host) and host.has_method("_keep_projectile"):
		host._keep_projectile(arrow)
	shots_fired += 1
	# A lone watchman does not loose twice from the same patch of dirt.
	if elite:
		_pick_step()


## A state change to STRIKE is not a loose: a trunk can deny the shot, and a
## guest must then lower its bow without playing a release. Use the existing
## fourth component; the other three are owned by the mob's combat snapshot.
func snapshot() -> Dictionary:
	var out := super()
	var action: Vector4 = out.x
	var elevation := roundi(remap(_bow_pitch, -MAX_BOW_PITCH, MAX_BOW_PITCH, 0.0, 255.0))
	action.w = ((shots_fired & SHOT_MASK) << 8) | elevation
	out.x = action
	return out


func _apply_subclass_pose(packet: Dictionary, admission: bool) -> void:
	var action: Vector4 = packet.get("x", Vector4.ZERO)
	var packed := int(action.w)
	var serial := packed >> 8
	_bow_pitch = remap(float(packed & 255), 0.0, 255.0, -MAX_BOW_PITCH, MAX_BOW_PITCH)
	if is_instance_valid(_visual):
		_visual.bow_pitch = _bow_pitch
		# Release the previous drawing pose before RECOVER can lower the arm.
		# First sight of an old serial, repeated packets, and interest re-entry
		# do not play back historical shots. No projectile is emitted here.
		if not admission and serial != (shots_fired & SHOT_MASK) and packet.a \
				and packet.s in ["STRIKE", "RECOVER"]:
			_visual.release_bow()
	shots_fired = serial


func apply_snapshot(packet: Dictionary, tick: int = -1) -> void:
	super(packet, tick)


## Where the shaft leaves: the bow the body is holding - its own arrow rest, at
## the end of a real draw - or, on a body with no rig answer, chest height a
## hand's width ahead of the body on the line the bow would be held.
func _bow_origin() -> Vector3:
	if _rank_size != 1.0 and is_instance_valid(_visual.rig.active_bow):
		return _visual.rig.get_arrow_origin()
	if is_instance_valid(_visual) and _visual.has_method("bow_origin"):
		return _visual.bow_origin()
	return global_position + Vector3(0.0, 1.50 * 0.86 * body_scale(), 0.0) \
		- global_basis.z * 0.45


func _quarry_chest() -> Vector3:
	if _target.has_method("get_aim_position"):
		return _target.get_aim_position()
	return _target.global_position + Vector3.UP


## The bow only looses at what it can see: scenery blocks the line, but a
## packmate standing in it does not (the mask is terrain only).
func _shot_lane(origin: Vector3) -> bool:
	if not is_instance_valid(_target) or not is_inside_tree():
		return false
	var query := PhysicsRayQueryParameters3D.new()
	query.from = origin
	query.to = _quarry_chest()
	query.collision_mask = 1
	query.hit_from_inside = wave_pursuit
	query.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## A lost sighting is not a licence to cross the map: the walk home is clamped to
## the group's post, and only inside it does the base pursuit hunt.
func _hunt(delta: float) -> void:
	if _has_anchor and not wave_pursuit:
		var home_offset := anchor - global_position
		home_offset.y = 0.0
		if home_offset.length() > LEASH:
			_move_intent = _steer(home_offset.normalized())
			_move_speed = float(profile.run_speed) * MOVE_SCALE
			_face_intent = _move_intent
			return
	super(delta)


## The archer carries what it fires. The base body stamps the field dressing every
## warden wears (and its vial of ichor where the variant says so); an archer adds
## the quiver it was drawing from, so its corpse is ammunition as well as kit - the
## only resupply out on the road.
func _stamp_carried() -> void:
	super()
	for index in carried_arrows(mob_id, name):
		carried.append(ARROW_ITEM)


## How many shafts a body's quiver holds: a pure function of its id and node name
## (the same identity `ichor_slot()` reads), between the two bounds inclusive.
static func carried_arrows(watcher_id: String, node_name: String) -> int:
	var spread := CARRIED_ARROWS_MAX - CARRIED_ARROWS_MIN + 1
	return CARRIED_ARROWS_MIN + ichor_slot(watcher_id, node_name) % spread


## The hidden stance: crouched until the ambush is sprung, and crouched again
## whenever the bow is re-arming. It stands for the draw itself.
func _present_crouch() -> bool:
	if not alive or state in ["WINDUP", "STRIKE", "RECOVER", "STAGGER", "CAST"]:
		return false
	return not ambush_awake or _attack_cooldown > 0.0
