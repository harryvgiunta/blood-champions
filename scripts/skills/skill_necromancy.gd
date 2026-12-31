extends RefCounted
## One host cast. A corpse's group membership is its unspent spirit, shared by
## both skills and all players. Loot, ragdolls and death replication stay intact.

const Raised = preload("res://scripts/skills/raised_skeletons.gd")
const Demon = preload("res://scripts/skills/summoned_demon.gd")
const Stamina = preload("res://scripts/stamina.gd")

const CORPSES := &"skill_corpses"
const SEARCH_RADIUS := 12.0
const BLAST_DELAY := 0.24
const BLAST_STAGGER := 0.1
const HARVEST_RADIUS := 11.0
const HARVEST_BREAK_RADIUS := 14.0
const HARVEST_DURATION := 4.0
const HARVEST_TICK := 0.25
const RAISE_BASE_DURATION := 24.0
const RAISE_DURATION_PER_LEVEL := 2.0
const HEART := Vector3.UP * 0.85

class Blast:
	var at: Vector3
	var damage: float
	var due: float


var _blasts: Array[Blast] = []
var _links: Array[Node3D] = []
var _crew: Node3D
var _demon: Node3D
var _next_blast := 0
var _next_beat := 0.0
var _lifetime := 0.0


func begin(c) -> void:
	if not c.actor.authoritative:
		return
	var here: Vector3 = c.actor.global_position
	if c.id == "summon_demon":
		var d_mult := 1.0 + maxf(-0.5, float(c.run.engine.stat("minion_duration_mult"))) if is_instance_valid(c.run) else 1.0
		_lifetime = (Demon.BASE_DURATION + Demon.DURATION_PER_LEVEL * float(c.bonus)) * d_mult
		_demon = Demon.deploy(c, _lifetime)
		return
	if c.id == "soul_harvest":
		c.fx("ring", here, Vector3.UP, HARVEST_RADIUS, 0.45)
		_links.clear()
		_next_beat = 0.0
		return

	var raising: bool = c.id == "raise_dead"
	var count: int = (2 + int(c.bonus)) if raising else (3 + floori(float(c.bonus) / 3.0))
	var bodies := _nearest(c, here + HEART, SEARCH_RADIUS, count, true)
	if bodies.is_empty():
		c.fx("ring", here, Vector3.UP, SEARCH_RADIUS, 0.55)
		return
	# Claim the whole batch before any FX or damage can trigger another cast.
	for body in bodies:
		body.remove_from_group(CORPSES)
	var dur_mult := 1.0 + maxf(-0.5, float(c.run.engine.stat("minion_duration_mult"))) if is_instance_valid(c.run) else 1.0
	_lifetime = (RAISE_BASE_DURATION + RAISE_DURATION_PER_LEVEL * float(c.bonus)) * dur_mult
	if raising:
		_crew = Raised.deploy(c, bodies, _lifetime)
		return
	# Duplicate the effects, never the claim or the loot. The first wave
	# includes every selected spirit even when there is only one corpse.
	var total: int = bodies.size() * c.copies
	for i in total:
		var body := bodies[i % bodies.size()]
		var blast := Blast.new()
		blast.at = body.global_position
		blast.damage = float(body.get("max_health")) * (0.25 + 0.025 * c.bonus)
		blast.due = BLAST_DELAY + BLAST_STAGGER * _blasts.size()
		_blasts.append(blast)
		c.fx("tell", blast.at, Vector3.UP, _radius(c), blast.due)


func step(c, dt: float) -> bool:
	if not c.actor.authoritative:
		return true
	match c.id:
		"summon_demon":
			return not is_instance_valid(_demon) or _demon.step_demon(dt)
		"soul_harvest":
			while _next_beat < HARVEST_DURATION and c.elapsed >= _next_beat:
				_harvest(c)
				_next_beat += HARVEST_TICK
			return c.elapsed >= HARVEST_DURATION
		"raise_dead":
			return not is_instance_valid(_crew) or _crew.step_crew(dt)
		"corpse_explosion":
			while _next_blast < _blasts.size() and c.elapsed >= _blasts[_next_blast].due:
				var blast := _blasts[_next_blast]
				_next_blast += 1
				var center := blast.at + Vector3.UP * 0.45
				c.fx("impact", center, Vector3.UP, _radius(c) * 0.45, 0.4)
				c.fx("ring", blast.at, Vector3.UP, _radius(c), 0.35)
				c.blast(center, _radius(c), blast.damage)
			return _next_blast == _blasts.size()
	return true


func _radius(c) -> float:
	return 4.0 + 0.2 * c.bonus


func _harvest(c) -> void:
	var here: Vector3 = c.actor.global_position + HEART
	var max_links := maxi(1, int(c.level))
	var break_sq := HARVEST_BREAK_RADIUS * HARVEST_BREAK_RADIUS
	# Retain living tethered enemies in range; drop fallen/distant links so new
	# nearby enemies can be latched up to N = level simultaneous links.
	var kept: Array[Node3D] = []
	for victim in _links:
		if not is_instance_valid(victim) or victim.is_queued_for_deletion() or not c.can_hit(victim):
			continue
		var target_pt: Vector3 = c.center(victim)
		if target_pt.distance_squared_to(here) > break_sq or not c.clear_line(here, target_pt):
			continue
		kept.append(victim)
		if kept.size() >= max_links:
			break
	if kept.size() < max_links:
		for candidate in _nearest(c, here, HARVEST_RADIUS, max_links):
			if not kept.has(candidate):
				kept.append(candidate)
				if kept.size() >= max_links:
					break
	_links = kept
	var damage: float = c.weapon_damage * (0.09 + 0.010 * c.bonus)
	var drained := 0.0
	var active_links := 0
	for victim in _links:
		# A previous hit can kill another target through an on-kill effect.
		if not is_instance_valid(victim) or victim.is_queued_for_deletion() or victim.get("alive") == false:
			continue
		var practice := victim.has_method("receive_training_hit") or victim.has_meta(&"admin_practice")
		c.fx("beam", c.center(victim), here, 0.15, HARVEST_TICK + 0.08)
		var paid: float = c.hit(victim, damage, "nature")
		active_links += 1
		if not practice:
			drained += paid
	if drained > 0.0:
		c.actor.heal_from_hit(drained * (0.18 + 0.01 * c.bonus))
	if active_links > 0:
		var stamina_gain: float = float(active_links) * (8.0 + 1.0 * float(c.bonus))
		c.actor.stamina = minf(float(c.actor.max_stamina), float(c.actor.stamina) + stamina_gain)
		if c.actor.get("_exhausted") == true and float(c.actor.stamina) >= Stamina.SPRINT_RESUME:
			c.actor.set("_exhausted", false)


## A small nearest-first list; never sort a whole horde or retain a scene's
## dead between casts. Sight checks only for candidates that can make the cut.
func _nearest(c, at: Vector3, radius: float, limit: int, fallen := false) -> Array[Node3D]:
	var nodes: Array = c.world.get_tree().get_nodes_in_group(CORPSES) if fallen else c.enemies(at, radius)
	var picks: Array[Node3D] = []
	var distances: Array[float] = []
	var far := radius * radius
	for unit: Node3D in nodes:
		if fallen and (unit.is_queued_for_deletion() or not c.world.is_ancestor_of(unit)
				or unit.get("alive") != false or unit.get("replica") == true
				or unit.has_meta(&"admin_practice") or str(unit.get("state")) == "BURST"):
			continue
		var point: Vector3 = unit.global_position + HEART if fallen else c.center(unit)
		var d := point.distance_squared_to(at)
		if d > far or (picks.size() == limit and d >= distances[-1]) or not c.clear_line(at, point):
			continue
		if picks.size() == limit:
			picks.pop_back()
			distances.pop_back()
		var index := distances.bsearch(d, false)
		distances.insert(index, d)
		picks.insert(index, unit)
	return picks
