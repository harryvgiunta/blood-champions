extends RefCounted
## The field's ranked spell clock. Outside a live elite fight this owns no
## processing nodes. Each elite learns three of its school's five rites; a
## boss learns all five. The rotation never consumes the run's loot RNG.
const Rite = preload("res://scripts/roguelite/elites/elite_rite.gd")
const MobSenses = preload("res://scripts/mob_senses.gd")
const Elements = preload("res://scripts/elements.gd")
const Astral = preload("res://scripts/roguelite/elites/astral_rites.gd")
const Caldera = preload("res://scripts/roguelite/elites/caldera_rites.gd")
const Mirror = preload("res://scripts/roguelite/elites/mirror_rites.gd")
const Sfx = preload("res://scripts/audio/sfx.gd")
const MAX_ACTIVE := 2
const MAX_ACTIVE_SPELLTWISTER := 4
const POLL := 0.16
const VOICES := {"watchers": "ray", "demons": "cinder_loose", "caldera": "cinder_loose", "clones": "swing_1h"}
const SCHOOLS := {"watchers": Astral, "demons": Caldera, "caldera": Caldera, "clones": Mirror}
var director
var _members: Dictionary = {} # combatant -> learned book and readiness
var _live: Dictionary[int, Rite] = {}
var _spent: Dictionary = {}
var _serial := 0
var _clock := 0.0
var _poll := 0.0
var _next_cast := 0.0

func _init(owner_director) -> void:
	director = owner_director

static func school_for(id: String):
	for school in SCHOOLS.values():
		if school.BOOK.has(id): return school
	return null

func _has_spelltwister() -> bool:
	for member: Dictionary in _members.values():
		if bool(member.get("spelltwister", false)):
			return true
	return false

func register(mob: Node3D, faction: String, boss: bool, level: int, seed_value: int, spelltwister := false) -> void:
	if director.is_client() or _members.has(mob): return
	var school = SCHOOLS.get(faction, Astral if spelltwister else null)
	if school == null: return
	var resolved_faction := faction if SCHOOLS.has(faction) else "watchers"
	var ids: Array = school.BOOK.keys()
	var variation := posmod(seed_value ^ String(mob.name).hash() ^ (level * 2039), 2147483629)
	var list: Array[String] = []
	var stride := 1 + variation % (ids.size() - 1) # five rites, so every nonzero stride is coprime
	var full_book := boss or spelltwister
	for i in (ids.size() if full_book else mini(3, ids.size())):
		list.append(ids[posmod(variation + stride * i, ids.size())])
	var first_delay := 0.8 + (variation % 6) * 0.10 if spelltwister else 1.6 + (variation % 12) * 0.12
	var base_power := 1.15 if spelltwister else (1.12 if boss else 1.0)
	_members[mob] = {"ids": list, "turn": 0, "ready": _clock + first_delay,
		"power": base_power * (1.0 + minf(0.55, (level - 1) * 0.015)),
		"faction": resolved_faction, "boss": boss, "spelltwister": spelltwister}

func clear() -> void:
	for cast: Rite in _live.values():
		_retire(cast, false)
	_live.clear()
	_spent.clear()
	_members.clear()
	_clock = 0.0
	_next_cast = 0.0
	_poll = 0.0

func forget(mob: Node3D) -> void:
	_members.erase(mob)
	for cast: Rite in _live.values():
		if cast.caster == mob: _retire(cast, not director.is_client())

func step(delta: float) -> void:
	if _live.is_empty() and _members.is_empty(): return
	if not director.rites_open():
		clear()
		return
	_clock += delta
	for cast: Rite in _live.values():
		if not is_instance_valid(cast) or cast.is_queued_for_deletion(): continue
		if not cast.mirror and (not _alive(cast.caster) or (not cast.released and _staggered(cast.caster))):
			_retire(cast, true)
			continue
		# The warning still belongs to the caster. A field already released
		# is independent, and mirrors still wait for the host's release cue.
		if not cast.released and is_instance_valid(cast.caster) and Elements.visual_motion(cast.caster) == 0.0:
			continue
		var now := cast.age + delta
		if not cast.released:
			if now < 0.0:
				cast.sample(now)
				continue
			if cast.mirror: # still waiting on the host's release or interruption
				if cast.age < -0.001: cast.sample(-0.001)
				continue
			var fixed := cast.target
			var rule: Dictionary = school_for(cast.rite).BOOK[cast.rite]
			if rule.get("lock_at_release", false) and _alive(cast.quarry) and MobSenses.can_target(cast.quarry):
				fixed = cast.quarry.global_position
			# The field is now independent. Hand back the actor on this edge,
			# not on the last damage beat or a second timer in the mob brain.
			if cast.caster.has_method("hold_elite_rite"): cast.caster.hold_elite_rite(false)
			cast.release(fixed)
			_send(cast, "release")
			_sound(cast)
		cast.sample(minf(now, cast.duration))
		if now >= cast.duration:
			_finish_art(cast)
			_retire(cast, not cast.mirror)
	var cap := MAX_ACTIVE_SPELLTWISTER if _has_spelltwister() else MAX_ACTIVE
	if director.is_client() or _clock < _next_cast or _live.size() >= cap: return
	_poll -= delta
	if _poll > 0.0: return
	_poll = POLL
	for mob in _members.keys():
		var member: Dictionary = _members[mob]
		if not _alive(mob):
			_members.erase(mob)
			continue
		var is_twister := bool(member.get("spelltwister", false))
		if _clock < float(member.ready) or not _can_open(mob, is_twister): continue
		var nearest = director._nearest_body(mob.global_position)
		if not _alive(nearest) or not MobSenses.can_target(nearest): continue
		var ids: Array = member.ids
		# A close-range skill shouldn't starve the rest of a long-range book.
		for offset in ids.size():
			var n := (int(member.turn) + offset) % ids.size()
			var id: String = ids[n]
			var rule: Dictionary = SCHOOLS[member.faction].BOOK[id]
			var d: Vector3 = nearest.global_position - mob.global_position
			if d.length_squared() > pow(float(rule.range), 2) or absf(d.y) > 5.0: continue
			if not _clear_view(mob, nearest): break
			var cast := _open(mob, nearest, id, member.power)
			member.turn = (n + 1) % ids.size()
			var rest := 2.2 if is_twister else (4.0 if bool(member.boss) else 6.0)
			member.ready = _clock + cast.authored_windup + cast.duration + rest
			_next_cast = _clock + (0.65 if is_twister else maxf(1.5, cast.authored_windup + 0.6))
			return

func _alive(node) -> bool:
	return is_instance_valid(node) and node.is_inside_tree() and not node.is_queued_for_deletion() \
		and node.get("alive") == true and node.get("downed") != true

func _staggered(mob) -> bool:
	var combat = mob.get("combat")
	return mob.get("state") in ["STAGGER", "HIT", "DEAD"] or (is_instance_valid(combat) and combat.stagger_time > 0.0)

func _can_open(mob, is_twister := false) -> bool:
	if _staggered(mob): return false
	var st := str(mob.get("state"))
	if is_twister:
		if st not in ["IDLE", "CIRCLE", "RETURN", "ORBIT", "HUNT", "FLIGHT", ""]: return false
	elif st not in ["IDLE", "CIRCLE", "RETURN"]:
		return false
	if mob.has_method("casting") and mob.casting(): return false
	var runner = mob.get("ability")
	if is_instance_valid(runner) and runner.active: return false
	for cast: Rite in _live.values():
		if cast.caster == mob: return false
	return Elements.motion(mob) > 0.0

func _clear_view(mob, body) -> bool:
	return Rite.Blast.clear_line(mob.get_world_3d().direct_space_state, Rite.Blast.aim_of(mob), Rite.Blast.aim_of(body))

## Initiate on the host only. The selector uses learned IDs; rehearsals may
## exercise one specific authored rite without waiting for a random deal.
func begin(mob: Node3D, victim: Node3D, id: String, multiplier := 1.0) -> Rite:
	var school = school_for(id)
	if director.is_client() or school == null or not director.rites_open() \
		or _live.size() >= MAX_ACTIVE or not _alive(mob) or not _alive(victim): return null
	if not MobSenses.can_target(victim) or not _can_open(mob): return null
	return _open(mob, victim, id, multiplier)

func _open(mob: Node3D, victim: Node3D, id: String, multiplier: float) -> Rite:
	_serial += 1
	var at := mob.global_position
	var dir := victim.global_position - at
	dir.y = 0.0
	dir = dir.normalized() if dir.length_squared() > 0.0001 else -mob.global_basis.z
	var cast := _stand(_serial, id, mob, at, victim.global_position, dir,
		(director.run_seed ^ (_serial * 9923) ^ id.hash()) & 0x7fffffff, false)
	# Registration precedes the trial. Snapshot only its additional damage
	# here; the spell's own multiplier already accounts for rank and depth.
	cast.power = multiplier * float(mob.get_meta(&"trial_damage", 1.0))
	cast.quarry = victim
	if mob.has_method("aim_elite_rite"): mob.aim_elite_rite(cast.target, cast.windup)
	if mob.has_method("hold_elite_rite"): mob.hold_elite_rite(true)
	_send(cast, "begin")
	return cast

func _stand(seq: int, id: String, mob: Node3D, at: Vector3, fixed: Vector3, direction: Vector3, s: int, remote: bool) -> Rite:
	var school = school_for(id)
	var data: Dictionary = school.BOOK[id]
	var cast: Rite = school.new()
	cast.rite = id
	cast.name = "EliteRite%d" % seq
	cast.serial = seq
	cast.seed_value = s
	cast.origin = at
	cast.target = fixed
	cast.facing = direction
	cast.authored_windup = data.windup
	cast.duration = data.duration
	cast.age = -cast.windup
	cast.director = director
	cast.caster = mob
	cast.mirror = remote
	director.stage.add_child(cast)
	_live[seq] = cast
	cast.tree_exiting.connect(_unregister.bind(cast, not remote), CONNECT_ONE_SHOT)
	cast.sample(cast.age)
	return cast

func _sound(cast: Rite) -> void:
	var school = school_for(cast.rite)
	var cue: String = VOICES["watchers"] if school == Astral else (VOICES["demons"] if school == Caldera else VOICES["clones"])
	Sfx.play(cue, cast.origin + Vector3.UP)

func _finish_art(cast: Rite) -> void:
	# Completed paid impacts keep their own decay. Interruptions never detach
	# anything, so cancellation still erases the entire owned composition.
	for child in cast.get_children():
		if child is Rite.Fx.Assembly and not child.is_queued_for_deletion():
			child.reparent(cast.get_parent(), true)

func _retire(cast: Rite, notify: bool) -> void:
	if not is_instance_valid(cast): return
	_unregister(cast, notify)
	cast.hide()
	cast.queue_free()

# Also release a planted actor if the stage or effect is removed externally.
# A queued, already-retired field must not clear a subsequent warning's hold.
func _unregister(cast: Rite, notify: bool) -> void:
	if _live.get(cast.serial) != cast: return
	_live.erase(cast.serial)
	if notify: _send(cast, "end")
	if not cast.released and not cast.mirror and is_instance_valid(cast.caster) and cast.caster.has_method("hold_elite_rite"):
		cast.caster.hold_elite_rite(false)
	if cast.mirror: _spent[cast.serial] = true

func _packet(cast: Rite, op: String) -> Dictionary:
	return {"t":"elite_rite", "field":director._floor_serial, "seed":director.run_seed, "op":op,
		"serial":cast.serial, "id":cast.rite, "mob":String(cast.caster.name) if is_instance_valid(cast.caster) else "", "at":cast.origin,
		"target":cast.target, "dir":cast.facing, "style":cast.seed_value, "age":cast.age, "released":cast.released,
		"tick":Engine.get_physics_frames()}

func _send(cast: Rite, op: String) -> void:
	director._broadcast(_packet(cast, op))

func sync_peer(peer: int) -> void:
	var session = director._session()
	if not is_instance_valid(session) or not session.has_method("send_roguelite_to"): return
	for packet in live_packets(): session.send_roguelite_to(peer, packet)

func live_packets() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for cast: Rite in _live.values():
		if cast.released or _alive(cast.caster): out.append(_packet(cast, "sync"))
	return out

func receive(event: Dictionary) -> void:
	if not director.is_client() or not director._current_field(event) or not director.rites_open(): return
	var seq := int(event.get("serial", 0))
	if seq <= 0 or _spent.has(seq): return
	var op := str(event.get("op", ""))
	var cast: Rite = _live.get(seq)
	if op == "end":
		if cast != null:
			if float(event.get("age", 0.0)) >= cast.duration: _finish_art(cast)
			_retire(cast, false)
		else: _spent[seq] = true
		return
	var id := str(event.get("id", ""))
	if op not in ["begin", "release", "sync"] or school_for(id) == null: return
	var at: Vector3 = event.at
	var fixed: Vector3 = event.target
	var direction: Vector3 = event.dir
	if not at.is_finite() or not fixed.is_finite() or not direction.is_finite(): return
	var reconstructed := cast == null
	if cast == null:
		var mob: Node3D = director._replicas.get(str(event.mob))
		if (not is_instance_valid(mob) and not bool(event.get("released", false))) or _live.size() >= MAX_ACTIVE: return
		cast = _stand(seq, id, mob if is_instance_valid(mob) else null, at, fixed, direction, int(event.style), true)
	if cast.rite != id: return
	if bool(event.released) and not cast.released:
		cast.release(fixed)
		if op == "release": _sound(cast)
	var lag := float(director._telegraph_lag(event)) if director.has_method("_telegraph_lag") else 0.0
	var effective_age := float(event.get("age", 0.0)) + lag
	if cast.released:
		effective_age = clampf(effective_age, 0.0, cast.duration)
	else:
		effective_age = minf(effective_age, -0.001)
	if reconstructed:
		# Rebuild full birth clocks once; scheduled later impacts seek themselves.
		Rite.Fx.seek(cast, effective_age if cast.released else maxf(0.0, cast.windup + effective_age))
	if effective_age > cast.age and (op == "sync" or lag > 0.001):
		cast.sample(effective_age)
