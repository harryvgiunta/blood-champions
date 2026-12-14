extends RefCounted
## One host cast. A corpse's group membership is its unspent spirit, shared by
## both skills and all players. Loot, ragdolls and death replication stay intact.

const CORPSES := &"skill_corpses"
const SEARCH_RADIUS := 12.0
const BLAST_DELAY := 0.24
const BLAST_STAGGER := 0.1
const HARVEST_RADIUS := 9.0
const BEAT := 0.5
const SPIRIT_HEIGHT := 1.55
const HEART := Vector3.UP * 0.85
const REACH := 2.3
const SPEED := 7.0

class Blast:
	var at: Vector3
	var damage: float
	var due: float


## Non-solid allies, never hostile bodies, loot sources or independent clocks.
## The cast owns their lifetime; guests only see the same half-second flights.
class Servant extends Node3D:
	var flank: Vector3
	var start: Vector3
	var goal: Vector3
	var next_strike := 0.0


var _blasts: Array[Blast] = []
var _servants: Array[Servant] = []
var _next_blast := 0
var _next_beat := 0.0
var _lifetime := 0.0


func begin(c) -> void:
	if not c.actor.authoritative:
		return
	var here: Vector3 = c.actor.global_position
	if c.id == "soul_harvest":
		c.fx("ring", here, Vector3.UP, HARVEST_RADIUS, 0.45)
		return

	var raising: bool = c.id == "raise_dead"
	var count := 2 + floori(c.bonus / 4.0) if raising else 3 + floori(c.bonus / 3.0)
	var bodies := _nearest(c, here + HEART, SEARCH_RADIUS, count, true)
	if bodies.is_empty():
		c.fx("ring", here, Vector3.UP, SEARCH_RADIUS, 0.55)
		return
	# Claim the whole batch before any FX or damage can trigger another cast.
	for body in bodies:
		body.remove_from_group(CORPSES)
	_lifetime = 8.0 + 0.5 * c.bonus
	# Duplicate the effects, never the claim or the loot. The first wave
	# includes every selected spirit even when there is only one corpse.
	var total: int = bodies.size() * c.copies
	for i in total:
		var body := bodies[i % bodies.size()]
		if raising:
			var ally := Servant.new()
			var angle := TAU * i / total
			ally.flank = Vector3.RIGHT.rotated(Vector3.UP, angle) * 1.3
			c.add_child(ally)
			ally.global_position = body.global_position
			_servants.append(ally)
			c.fx("impact", ally.global_position, Vector3.UP, 0.85, 0.35)
		else:
			var blast := Blast.new()
			blast.at = body.global_position
			blast.damage = float(body.get("max_health")) * (0.45 + 0.05 * c.bonus)
			blast.due = BLAST_DELAY + BLAST_STAGGER * _blasts.size()
			_blasts.append(blast)
			c.fx("tell", blast.at, Vector3.UP, _radius(c), blast.due)


func step(c, _dt: float) -> bool:
	if not c.actor.authoritative:
		return true
	match c.id:
		"soul_harvest":
			while _next_beat < 3.0 * BEAT and c.elapsed >= _next_beat:
				_harvest(c)
				_next_beat += BEAT
			return c.elapsed >= 3.0 * BEAT
		"raise_dead":
			return _step_allies(c)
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
	var damage: float = c.weapon_damage * (0.35 + 0.035 * c.bonus)
	var drained := 0.0
	for victim in _nearest(c, here, HARVEST_RADIUS, 5 + floori(c.bonus / 2.0)):
		# A previous hit can kill another target through an on-kill effect.
		if not is_instance_valid(victim) or victim.is_queued_for_deletion() or victim.get("alive") == false:
			continue
		var practice := victim.has_method("receive_training_hit") or victim.has_meta(&"admin_practice")
		c.fx("beam", c.center(victim), here, 0.09, BEAT)
		var paid: float = c.hit(victim, damage, "nature")
		if not practice:
			drained += paid
	if drained > 0.0:
		c.actor.heal_from_hit(drained * (0.2 + 0.01 * c.bonus))


func _step_allies(c) -> bool:
	if _servants.is_empty():
		return true
	if c.elapsed >= _lifetime:
		for ally in _servants:
			c.fx("impact", ally.goal + HEART, Vector3.UP, 0.55, 0.3)
		return true
	if c.elapsed >= _next_beat:
		for ally in _servants:
			if _next_beat > 0.0:
				ally.global_position = ally.goal
			_plan_flight(c, ally)
		_next_beat += BEAT
	var progress := clampf(1.0 - (_next_beat - c.elapsed) / BEAT, 0.0, 1.0)
	for ally in _servants:
		ally.global_position = ally.start.lerp(ally.goal, progress)
	return false


func _plan_flight(c, ally: Servant) -> void:
	ally.start = ally.global_position
	var here := ally.start + HEART
	var focus: Vector3 = c.actor.global_position + HEART
	var foes := _nearest(c, here, SEARCH_RADIUS, 1)
	if not foes.is_empty():
		var foe := foes[0]
		focus = c.center(foe)
		# Match the feet, not the belly, of low-slung prey.
		focus.y = maxf(focus.y, foe.global_position.y + HEART.y)
		if _next_beat >= ally.next_strike and here.distance_squared_to(focus) <= REACH * REACH:
			ally.next_strike = _next_beat + 1.0
			var facing := here.direction_to(focus) if not here.is_equal_approx(focus) else -ally.flank.normalized()
			c.fx("slash", here, facing, REACH, 0.25)
			c.hit(foe, c.weapon_damage * (0.4 + 0.04 * c.bonus))
	# Spirits fly, including to aerial targets. Spread around the quarry or
	# escort the caster when idle; never path or strike through solid scenery.
	var to := here.move_toward(focus + ally.flank, SPEED * BEAT)
	if not here.is_equal_approx(to) and not c.clear_line(here, to):
		to = here.move_toward(focus, SPEED * BEAT) if c.clear_line(here, focus) else here
	ally.goal = to - HEART
	c.fx("summon", ally.start, ally.goal, SPIRIT_HEIGHT, BEAT)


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
