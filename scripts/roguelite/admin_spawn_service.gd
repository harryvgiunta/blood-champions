extends Node
## Host-owned sparring field. It borrows the live mob constructors, never the
## wave's roster, RNG, loot receipts, run state, player seats or floor clock.
const Codex = preload("res://scripts/roguelite/admin_mob_catalog.gd")
const Posts = preload("res://scripts/roguelite/admin_spawn_posts.gd")
const Conductor = preload("res://scripts/roguelite/elites/elite_conductor.gd")
const InfernalMirror = preload("res://scripts/roguelite/infernal_mirror.gd")
const Blood = preload("res://scripts/roguelite/blood_spawn.gd")
const Flying = preload("res://scripts/flying_mob.gd")
const Ocular = preload("res://scripts/ocular_mob.gd")
const Lich = preload("res://scripts/warband/the_lich.gd")
const Tideborn = preload("res://scripts/tideborn_mob.gd")
const SeaCaptain = preload("res://scripts/sea_captain_mob.gd")
const Frostbound = preload("res://scripts/frostbound_mob.gd")
const GlacierSovereign = preload("res://scripts/glacier_sovereign_mob.gd")
const MAX_LIVE := 24
const MAX_ISSUED := 64 # Includes every Matriarch birth. Bounds corpses and terminal stamps, too.
const SESSION_SECONDS := 180.0
const CORPSE_SECONDS := 1.5

var director
var stage: Node3D # Actual parent of the bodies, projectiles, casts and transient art.
var elite_rites: Conductor
var run_seed := 0 # Independent identity for the shared rite conductor's packets.
var _floor_serial := 0 # Monotonic practice epoch; never reused for the life of the world.
var _scope := {}
var _replicas := {} # Stable name -> live actor (null is a terminal this session).
var _events := {} # Only constructors for currently living bodies.
var _litters := {} # Host-only: don't admit a mother whose ten children won't fit.
var _infernal := InfernalMirror.new()
var _fire_live := {}
var _issued := 0
var _ordinal := 0
var _remaining := 0.0
var _retarget := 0.0

func setup(owner_director) -> void:
	director = owner_director
	elite_rites = Conductor.new(self)

func count() -> int:
	return _events.size()

func is_client() -> bool:
	return director.is_client()

func rites_open() -> bool:
	return is_instance_valid(stage) and not stage.is_queued_for_deletion()

func epoch_root(epoch: int) -> Node3D:
	return stage if epoch == _floor_serial and rites_open() else null

func _standing_bodies() -> Array:
	return director._standing_bodies()

func _nearest_body(at: Vector3):
	return director._nearest_body(at)

func _current_field(packet: Dictionary) -> bool:
	return rites_open() and int(packet.get("field", -1)) == _floor_serial and int(packet.get("seed", -1)) == run_seed

func _open(epoch: int, scope: Dictionary) -> void:
	_floor_serial = epoch
	run_seed = epoch
	_scope = scope
	_issued = 0
	_remaining = SESSION_SECONDS
	_retarget = 0.0
	stage = Node3D.new()
	stage.name = "TrainingField%d" % epoch
	director.world.add_child(stage)

func spawn(id: String, rank: String, peer_id: int, requested: int) -> Dictionary:
	if is_client(): return _fail("Only the host can stand practice bodies.")
	if requested < 1 or requested > 8: return _fail("Choose one to eight bodies.")
	var spec := Codex.spec_for(id, rank)
	if spec.is_empty(): return _fail("Unknown bestiary entry or unsupported rank.")
	var controller = director.world.get("controller")
	if peer_id <= 0 or peer_id >= (1 << 31) or not is_instance_valid(controller):
		return _fail("Select a living, possessed body.")
	if peer_id != director.local_peer():
		var session = director._session()
		if not is_instance_valid(session) or not session.connected_peers().has(peer_id):
			return _fail("That peer is no longer connected.")
	var body = controller.body_for_peer(peer_id)
	if not is_instance_valid(body) or not body is CharacterBody3D or not body.is_inside_tree() \
		or body.is_queued_for_deletion() or body.get("alive") != true or body.get("downed") == true \
		or not director.world.bodies.has(body): return _fail("That peer no longer has a living body here.")
	var issued_room := MAX_ISSUED - _issued if count() > 0 else MAX_ISSUED
	var blood_due := 0
	for label in _litters:
		issued_room -= int(_litters[label])
		if _replicas.get(label) is Blood: blood_due += int(_litters[label])
	var live_room := MAX_LIVE - count() - blood_due
	var room := mini(live_room, issued_room)
	if spec.get("matriarch", false): room = floori(float(room) / (Blood.Brood.LITTER_COUNT + 1))
	elif spec.get("egg_sac", false):
		# Reserve the complete burst against the issue limit; a committed brood
		# may temporarily exceed the ordinary practice live cap.
		room = mini(live_room, floori(float(issued_room) / 51.0))
	if room < 1: return _fail("Training field full. Dismiss it before spawning again.")
	var plan := Posts.plan(director, body, spec.radius, spec.height, mini(requested, room))
	if not plan.ok: return _fail(plan.message)
	if rites_open() and count() == 0: close()
	if not rites_open():
		_open(_floor_serial + 1, {"island": director.run_active, "seed": director.run_seed, "field": director._floor_serial})
		_send("open")
	var names: Array[String] = []
	for at: Vector3 in plan.positions:
		var mob = _stand(spec.duplicate(true), at)
		if is_instance_valid(mob): names.append(str(mob.name))
	if names.is_empty(): return _fail("No body could stand on the selected posts.")
	return {"ok": true, "count": names.size(), "names": names, "message": "Stood %d/%d %s (%s) near peer %d. %s" % [names.size(), requested, id, rank, peer_id, plan.message]}

func _fail(message: String) -> Dictionary:
	return {"ok": false, "count": 0, "message": message}

func _stand(spec: Dictionary, at: Vector3):
	_ordinal += 1
	var label := "Practice%d" % _ordinal
	spec._name = label
	if not spec.has("seed"): spec.seed = _ordinal * 991 + _floor_serial
	var boss := bool(spec.get("boss", false))
	var ranked := boss or bool(spec.get("elite", false))
	var life := 3.1 if boss else (1.9 if ranked else 1.0)
	var mob
	match str(spec.kind):
		"blood_spawn":
			life = 1.0 # Brood owns its special/ordinary rank multipliers before _ready.
			mob = director._build_blood(spec, at, life, 1.0, 1.0, label, false, stage)
			if mob.matriarch: mob.hatchling_born.connect(_birth.bind(mob, _floor_serial))
			mob.ruptured.connect(_burst)
		"watcher", "caster", "archer":
			mob = director._build_watcher(spec, at, life, 1.0, 1.0, spec.kind == "archer", spec.kind == "caster", stage)
		"devil", "native", "flying", "ocular", "lich", "tideborn", "frostbound", "gorge": mob = director._build_devil(spec, at, life, 1.0, 1.0, stage)
		"clone":
			mob = director._build_clone(spec, at, life, 1.0, stage)
			spec.ai_tier = mob.ai_tier
		_: return null
	var event := {"name": label, "spec": spec, "at": mob.global_position, "life": life, "rate": 1.0, "damage": 1.0}
	_register(event, mob)
	if spec.get("matriarch", false): _litters[label] = Blood.Brood.LITTER_COUNT
	if mob is Ocular:
		if spec.get("egg_sac", false): _litters[label] = 50
		mob.brood_released.connect(_ocular_birth.bind(mob, _floor_serial))
	if mob is Lich:
		mob.thrall_born.connect(_lich_thrall.bind(mob, _floor_serial))
	mob.defeated.connect(_defeated)
	if mob.has_signal("attacked"): mob.attacked.connect(_attack)
	if mob.has_signal("fire_stage"): mob.fire_stage.connect(_fire.bind(label))
	if ranked:
		director._mark_elite(mob, boss)
		if not mob is Blood and not mob is Flying and not mob is Ocular and not mob is Lich and not mob is Tideborn and not mob is SeaCaptain and not mob is Frostbound and not mob is GlacierSovereign: elite_rites.register(mob, str(spec.school), boss, maxi(1, director.level), run_seed)
	# First pose and pool arrive with the reliable constructor; ordinary lossy
	# snapshots take over from there, using the same name in world.guards.
	_send("spawn", event.merged({"snapshot": mob.snapshot()}))
	return mob

func _register(event: Dictionary, mob) -> void:
	_replicas[event.name] = mob
	_events[event.name] = event
	director.world.guards.append(mob)
	_issued += 1

func _birth(spec: Dictionary, at: Vector3, mother: Blood, epoch: int) -> void:
	if is_client() or epoch != _floor_serial or not rites_open() or not at.is_finite() \
		or count() >= MAX_LIVE or _issued >= MAX_ISSUED or not _owns(mother) or not mother.alive: return
	var label := str(mother.name)
	if int(_litters.get(label, 0)) < 1: return
	_litters[label] -= 1
	_stand(spec.duplicate(true), at)

func _ocular_birth(specs: Array, mother, epoch: int) -> void:
	if is_client() or epoch != _floor_serial or not rites_open() or not _owns(mother): return
	var label := str(mother.name)
	if int(_litters.get(label, 0)) < specs.size(): return
	_litters[label] = 0
	for spec in specs:
		_stand(spec.duplicate(true), spec.at)

func _lich_thrall(spec: Dictionary, at: Vector3, master: Lich, epoch: int) -> void:
	if is_client() or epoch != _floor_serial or not rites_open() or not at.is_finite() \
		or count() >= MAX_LIVE or _issued >= MAX_ISSUED or not _owns(master) or not master.alive: return
	var mob = _stand(spec.duplicate(true), at)
	if is_instance_valid(mob):
		master.track_thrall(mob)

func _owns(mob) -> bool:
	return is_instance_valid(mob) and _replicas.get(str(mob.name)) == mob

# A committed practice swing still belongs to this session at contact, and a
# wall entering the lane after the windup must turn a hit into a miss.
func _attack(mob, damage: float, victim) -> void:
	if not _owns(mob) or not mob.alive or not Blood.Blast.living(victim) or not mob.targets.has(victim): return
	if Blood.Blast.clear_line(stage.get_world_3d().direct_space_state, Blood.Blast.aim_of(mob), Blood.Blast.aim_of(victim)):
		director.world._on_enemy_attack(mob, damage, victim)

func _burst(mob, at: Vector3, radius: float) -> void:
	if _owns(mob): _send("burst", {"name": str(mob.name), "at": at, "radius": radius})

func _fire(event: Dictionary, label: String) -> void:
	if not _events.has(label): return
	var data := event.duplicate()
	data.mob = label
	var key := "%s/%d" % [label, event.cast]
	if event.cue in ["end", "cancel"]: _fire_live.erase(key)
	else: _fire_live[key] = [data, Engine.get_physics_frames()]
	_send("fire", data)

func _defeated(mob, _gold: int) -> void:
	if not _owns(mob): return
	var label := str(mob.name)
	elite_rites.forget(mob)
	for key in _fire_live.keys():
		var data: Dictionary = _fire_live[key][0]
		if data.mob == label:
			if data.spell != "ocular_death": _send("fire", data.merged({"cue": "cancel"}, true))
			_fire_live.erase(key)
	_send("dead", {"name": label, "snapshot": mob.snapshot()})
	_unlist(mob)

func _unlist(mob) -> void:
	var label := str(mob.name)
	_events.erase(label)
	_litters.erase(label)
	_replicas[label] = null
	director.world.guards.erase(mob)
	if count() == 0: _remaining = minf(_remaining, CORPSE_SECONDS)

func step(delta: float) -> void:
	if not rites_open(): return
	if not is_client():
		_remaining -= delta
		if _remaining <= 0.0:
			close()
			return
		_retarget -= delta
		if _retarget <= 0.0:
			_retarget = 0.75
			var targets: Array[CharacterBody3D] = director._body_targets()
			if targets.is_empty():
				close()
				return
			for label in _events:
				var mob = _replicas[label]
				if not is_instance_valid(mob): continue
				if "targets" in mob: mob.targets = targets
				if mob.has_method("hunting") and not mob.hunting(): mob.hunt(_nearest_body(mob.global_position))
	elite_rites.step(delta)

func close() -> void:
	if not rites_open(): return
	if not is_client(): _send("close")
	elite_rites.clear()
	_infernal.clear()
	for mob in _replicas.values():
		if not is_instance_valid(mob): continue
		director.world.guards.erase(mob)
		if mob is Blood and mob.matriarch: mob.cancel_brood()
		mob.set_physics_process(false)
		mob.collision_layer = 0
		mob.collision_mask = 0
	_events.clear()
	_litters.clear()
	_replicas.clear()
	_fire_live.clear()
	stage.process_mode = Node.PROCESS_MODE_DISABLED
	stage.hide()
	stage.queue_free()
	stage = null
	_scope.clear()

func _envelope(op: String, data: Dictionary) -> Dictionary:
	return {"t": "practice", "op": op, "epoch": _floor_serial, "scope": _scope.duplicate(), "data": data}

func _send(op: String, data: Dictionary = {}) -> void:
	director._broadcast(_envelope(op, data))

func _broadcast(packet: Dictionary) -> void:
	_send("rite", packet)

func sync_peer(peer: int) -> void:
	if is_client() or not rites_open(): return
	var session = director._session()
	if not is_instance_valid(session) or not session.has_method("send_roguelite_to"): return
	session.send_roguelite_to(peer, _envelope("open", {}))
	for label in _events:
		var mob = _replicas[label]
		if not is_instance_valid(mob) or not mob.alive: continue
		var event: Dictionary = _events[label].duplicate()
		event.at = mob.global_position
		event.snapshot = mob.snapshot()
		session.send_roguelite_to(peer, _envelope("spawn", event))
	for packet in elite_rites.live_packets(): session.send_roguelite_to(peer, _envelope("rite", packet))
	for row: Array in _fire_live.values():
		var data: Dictionary = row[0].duplicate()
		data.age = float(Engine.get_physics_frames() - int(row[1])) / Engine.physics_ticks_per_second
		session.send_roguelite_to(peer, _envelope("fire", data))

func receive(packet: Dictionary) -> void:
	if not is_client(): return
	var scope: Dictionary = packet.get("scope", {})
	if scope.get("island") != director.run_active or (director.run_active and not director._current_field(scope)): return
	var epoch := int(packet.get("epoch", 0))
	var op := str(packet.get("op", ""))
	if op == "open":
		if epoch > _floor_serial:
			close()
			_open(epoch, scope)
		return
	if epoch != _floor_serial or not rites_open() or _scope != scope: return
	var data: Dictionary = packet.get("data", {})
	var label := str(data.get("name", ""))
	match op:
		"spawn":
			if not label.is_empty() and not _replicas.has(label) and _issued < MAX_ISSUED:
				_register(data, director._build_replica(data, stage))
		"burst":
			var mob = _replicas.get(label)
			if mob is Blood: mob.show_burst(data.at, float(data.radius))
		"dead":
			var mob = _replicas.get(label)
			if is_instance_valid(mob):
				mob.apply_snapshot(data.snapshot)
				_unlist(mob)
		"fire":
			if _events.has(str(data.mob)): _infernal.receive(stage, data, float(data.get("age", 0.0)))
		"rite": elite_rites.receive(data)
		"close": close()
