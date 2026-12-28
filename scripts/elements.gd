extends RefCounted
## One authority clock per field. Each dose keeps its own expiry and source;
## only counts (four nibbles and a frozen bit) cross the mob snapshot stream.
const Fx = preload("res://scripts/ability_fx.gd")
const PHYSICAL := "physical"
const NATURE := "nature"
const FIRE := "fire"
const ICE := "ice"
const ORDER := [PHYSICAL, NATURE, FIRE, ICE]
const SHIFTS := {PHYSICAL: 0, NATURE: 4, FIRE: 8, ICE: 12}
const TINTS := {PHYSICAL: Color("ff7e86"), NATURE: Color("a1e96e"), FIRE: Color("ffab4e"), ICE: Color("79ddff")}
const DOT := {PHYSICAL: 0.16, NATURE: 0.12, FIRE: 0.32}
const CAP := 10
const LIFE := 4.0
const FREEZE_AT := 3
const FREEZE_TIME := 1.0
const FREEZE_REST := 4.0
const FROZEN := 1 << 16
const MARKS := &"element_stacks"
const MOTION := &"element_motion"
const TICK_TINT := &"element_tick"
const COLD_EXPOSURE := 0.04
const BLEED_EXPOSURE := 0.03
const POISON_SLOW := 0.25
const COLD_SLOW := 0.15
const EPS := 0.000001

class Dose:
	var run
	var source: int
	var rate: float
	var beat: float
	var next: float
	var end: float

class Afflictions:
	var target: Node
	var stacks := {}
	var thaw := 0.0
	var can_freeze := 0.0
	var next := INF

var _victims: Dictionary = {}
var _clock := 0.0

static func tint(element: String) -> Color:
	return TINTS.get(element, Color.WHITE)

static func summary(element: String) -> String:
	match element:
		NATURE: return "Poison: %d%% of hit over %ds. Slows %d%%." % [DOT[NATURE] * 100, LIFE, POISON_SLOW * 100]
		FIRE: return "Burn: %d%% of hit over %ds." % [DOT[FIRE] * 100, LIFE]
		ICE: return "Cold: +%d%% damage taken per stack for %ds. Slows %d%%; %d stacks freeze for %ds." % [COLD_EXPOSURE * 100, LIFE, COLD_SLOW * 100, FREEZE_AT, FREEZE_TIME]
		PHYSICAL: return "Bleed: %d%% of hit over %ds. +%d%% physical damage taken per stack." % [DOT[PHYSICAL] * 100, LIFE, BLEED_EXPOSURE * 100]
	return ""

static func motion(target: Node) -> float:
	return float(target.get_meta(MOTION, 1.0))

## Visual motion factor for replicas (which carry MARKS without owning an AI MOTION clock).
static func visual_motion(target: Node) -> float:
	if not is_instance_valid(target):
		return 1.0
	if target.has_meta(MOTION):
		return float(target.get_meta(MOTION))
	var marks := int(target.get_meta(MARKS, 0))
	if marks == 0:
		return 1.0
	if marks & FROZEN:
		return 0.0
	var speed := 1.0
	if count(marks, NATURE): speed = 1.0 - POISON_SLOW
	elif count(marks, ICE): speed = 1.0 - COLD_SLOW
	return speed

static func count(marks: int, element: String) -> int:
	return (marks >> int(SHIFTS[element])) & 15

static func exposure(target: Node, element: String) -> float:
	var marks := int(target.get_meta(MARKS, 0))
	if marks == 0:
		return 1.0
	var bonus := COLD_EXPOSURE * count(marks, ICE)
	if element == PHYSICAL:
		bonus += BLEED_EXPOSURE * count(marks, PHYSICAL)
	return 1.0 + bonus

## Called before defense. A later receipt uses the health actually lost. A
## missile carries its release element, not whatever is in the hand at impact.
static func multiplier(target: Node, element: String, attacker: Node) -> float:
	var scale := exposure(target, element)
	if is_instance_valid(attacker):
		var run = attacker.bonus_run() if attacker.has_method("bonus_run") else attacker.get("roguelite")
		if run != null:
			scale *= run.engine.element_power(element, int(target.get_meta(MARKS, 0)))
	return scale

static func present(target: Node, marks: int) -> void:
	var before := int(target.get_meta(MARKS, 0))
	if before == marks: return
	if marks == 0:
		target.remove_meta(MARKS)
		return
	target.set_meta(MARKS, marks)
	# One short accent on freeze or first poison, not one emitter per stack.
	if DisplayServer.get_name() == "headless" or not target is Node3D or not target.is_inside_tree(): return
	if (marks & FROZEN) and not (before & FROZEN):
		Fx.burst(target, target.global_position + Vector3.UP * 0.12, tint(ICE), 0.92)
	elif count(marks, NATURE) and not count(before, NATURE):
		var at: Vector3 = target.get_aim_position() if target.has_method("get_aim_position") else target.global_position
		Fx.burst(target, at, tint(NATURE), 0.48)

func is_empty() -> bool:
	return _victims.is_empty()

func clear() -> void:
	for affliction: Afflictions in _victims.values():
		_reset(affliction.target)
	_victims.clear()

func _reset(target) -> void:
	if is_instance_valid(target):
		present(target, 0)
		if target.has_meta(MOTION): target.remove_meta(MOTION)

## Normal DoTs inherit the priced hit, but not its exposure: that is evaluated
## once, on each tick. A technique with its own dose replaces the normal share.
func apply(target: Node, element: String, paid: float, source: int, run = null,
		custom_total := 0.0, seconds := LIFE) -> void:
	if paid <= 0.0 or not is_instance_valid(target) or target.is_queued_for_deletion() \
			or target.get("alive") != true or target.get("replica") == true or not target.has_method("take_damage"):
		return
	var id := target.get_instance_id()
	var victim: Afflictions = _victims.get(id)
	if victim == null:
		victim = Afflictions.new()
		victim.target = target
		_victims[id] = victim
	if not victim.stacks.has(element): victim.stacks[element] = []
	var stack: Array = victim.stacks[element]
	if stack.size() >= CAP: stack.pop_front()
	var dose := Dose.new()
	dose.run = run
	dose.source = source
	dose.end = _clock + seconds
	if element == ICE:
		dose.next = dose.end
		if stack.size() + 1 >= FREEZE_AT and _clock + EPS >= victim.can_freeze:
			victim.thaw = _clock + FREEZE_TIME
			victim.can_freeze = _clock + FREEZE_REST
			victim.next = minf(victim.next, victim.thaw)
	else:
		var total := custom_total if custom_total > 0.0 else paid * float(DOT[element]) / exposure(target, element)
		if run != null: total *= 1.0 + run.engine.stat("dot_damage_mult")
		dose.rate = total / seconds
		dose.beat = 0.25 if custom_total > 0.0 else 1.0
		dose.next = _clock + dose.beat
	victim.next = minf(victim.next, dose.next)
	stack.append(dose)
	_publish(victim, _clock)

func _publish(victim: Afflictions, now: float) -> void:
	var marks := FROZEN if victim.thaw > now + EPS else 0
	for element: String in victim.stacks:
		marks |= victim.stacks[element].size() << int(SHIFTS[element])
	present(victim.target, marks)
	var speed := 1.0
	if marks & FROZEN: speed = 0.0
	elif count(marks, NATURE): speed = 1.0 - POISON_SLOW
	elif count(marks, ICE): speed = 1.0 - COLD_SLOW
	if speed < 1.0: victim.target.set_meta(MOTION, speed)
	elif victim.target.has_meta(MOTION): victim.target.remove_meta(MOTION)

func advance(delta: float) -> void:
	if _victims.is_empty(): return
	_clock += delta
	# A lethal tick can seed a burst on previously unmarked enemies. Process
	# only the victims present at the start of this step.
	for id: int in _victims.keys():
		var victim: Afflictions = _victims[id]
		var target := victim.target
		if is_instance_valid(target) and not target.is_queued_for_deletion() and target.get("alive") == true and target.get("replica") != true:
			while victim.next <= _clock + EPS:
				if not _step(victim): break
			if not victim.stacks.is_empty() and is_instance_valid(target) and target.get("alive") == true:
				continue
		_reset(target)
		_victims.erase(id)

## Process in time order even on a long frame. Coalesce simultaneous doses
## from one owner, so a fan of arrows doesn't emit a fan of tiny numbers.
func _step(victim: Afflictions) -> bool:
	var now := victim.next
	var changed := false
	if victim.thaw > 0.0 and victim.thaw <= now + EPS:
		victim.thaw = 0.0
		changed = true
	victim.next = victim.thaw if victim.thaw > 0.0 else INF
	for element: String in ORDER:
		if not victim.stacks.has(element): continue
		var stack: Array = victim.stacks[element]
		var owner: Dose
		var amount := 0.0
		var kept := 0
		for dose: Dose in stack:
			if dose.next <= now + EPS:
				if element != ICE:
					if owner != null and owner.source != dose.source:
						if not _pay(victim.target, owner, element, amount): return false
						amount = 0.0
					owner = dose
					amount += dose.rate * dose.beat
				if dose.end <= now + EPS:
					changed = true
					continue
				dose.next += dose.beat
			victim.next = minf(victim.next, dose.next)
			stack[kept] = dose
			kept += 1
		if owner != null and not _pay(victim.target, owner, element, amount): return false
		if kept == 0: victim.stacks.erase(element)
		elif kept < stack.size(): stack.resize(kept)
	if changed: _publish(victim, now)
	return true

func _pay(target, owner: Dose, element: String, amount: float) -> bool:
	amount *= exposure(target, element)
	target.set_meta(TICK_TINT, tint(element))
	target.take_damage(amount, owner.source, false)
	if not is_instance_valid(target): return false
	target.remove_meta(TICK_TINT)
	if target.get("alive") == false:
		if is_instance_valid(owner.run): owner.run.proc_hit(target, true, amount)
		return false
	return true
