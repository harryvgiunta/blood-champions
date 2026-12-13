class_name CombatReceipts
extends RefCounted
## Authoritative combat feedback receipts streamed from host to guests at 60 Hz.
##
## Health snapshots (15–20 Hz unreliable) cannot carry individual crits, headshots,
## elemental tick tints, multi-hit splits, directional blood spray, blade trail
## flashes, melee hit/block/parry audio, kill quips, or BloodSpawn/RangerClone
## damage numbers. The host buffers exact receipts per physics tick — allowing
## same-tick enrichments (`DamageNumbers.critical`, melee foley, blood direction)
## to fold into the single receipt — and `WarbandSession` flushes them reliably
## within `NetLimits.PAYLOAD` at the end of every physics tick.

enum Kind {
	HIT = 0,
	DEFENSE = 1,
	FX = 2,
	PING = 3,
}

enum TargetKind {
	MOB = 0,
	BODY = 1,
	WORLD = 2,
}

enum DefenseKind {
	BLOCK = 0,
	PARRY = 1,
	WEAK_BLOCK = 2,
	CLASH = 3,
	GUARD_BROKEN = 4,
}

const FLAG_HEADSHOT := 1 << 0
const FLAG_CRIT := 1 << 1
const FLAG_LETHAL := 1 << 2
const FLAG_DOWNED_ONLY := 1 << 3
const FLAG_ELEMENT_TICK := 1 << 4
const FLAG_IMPACT_BLOOD := 1 << 5
const FLAG_KILL_SPATTER := 1 << 6
const FLAG_BLADE_LANDED := 1 << 7
const FLAG_LEFT_HAND := 1 << 8
const FLAG_NO_WOUND := 1 << 9

## Host sets true while connected guests exist; false keeps solo play allocation-free.
static var recording := false
## Client sets true while attached to a remote session so mob/body `apply_snapshot`
## skips lossy HP-diff damage numbers and relies on exact receipts instead.
static var client_receipt_driven := false
## Local HUD hitmarker callback: `func(attacker_slot: int, headshot: bool, crit: bool, kill: bool)`.
static var local_hit_listener: Callable = Callable()

## Compact wire records queued on the host for the current physics tick.
static var _pending: Array = []
## Victim instance_id -> {"tick": int, "index": int} for same-tick crit/contact enrichment.
static var _by_victim: Dictionary = {}
## Counter for diagnostics/tests on guests.
static var received_hits := 0
static var received_defenses := 0
static var received_fx := 0


static func reset() -> void:
	_pending.clear()
	_by_victim.clear()
	received_hits = 0
	received_defenses = 0
	received_fx = 0


## Called by authoritative `take_damage` / `pay_cost` on every damageable entity
## (DevilMob & subclasses, BloodSpawn, RangerClone, WarbandBody).
static func record_damage(victim: Node3D, at: Vector3, amount: float, source_id: int,
		headshot: bool = false, lethal: bool = false, downed_only: bool = false,
		after_hp: float = -1.0, no_wound: bool = false) -> void:
	if not is_instance_valid(victim) or amount <= 0.0:
		return
	var is_body := victim.has_meta("ironwood_player")
	var victim_slot := int(victim.get("slot")) if is_body else -999
	var elem_color := Color.TRANSPARENT
	var is_elem_tick := false
	if not lethal and victim.has_meta(&"element_tick"):
		is_elem_tick = true
		elem_color = victim.get_meta(&"element_tick")
	# Notify host-local hitmarker immediately for non-self hits (and skip passive DoT
	# ticks? No — subtle confirmation on active attacks; skip self-damage/world cost).
	if source_id >= 0 and source_id != victim_slot and not is_elem_tick:
		notify_local_hit(source_id, headshot, false, lethal)
	if not recording:
		return
	var flags := 0
	if headshot:
		flags |= FLAG_HEADSHOT
	if lethal:
		flags |= FLAG_LETHAL
	if downed_only:
		flags |= FLAG_DOWNED_ONLY
	if is_elem_tick:
		flags |= FLAG_ELEMENT_TICK
	if no_wound:
		flags |= FLAG_NO_WOUND
	var target_kind := TargetKind.BODY if is_body else TargetKind.MOB
	var target_key: Variant = victim_slot if is_body else str(victim.name)
	# Compact positional array:
	# [Kind.HIT, target_kind, target_key, at, amount, flags, source_id, after_hp,
	#  extra_dict_or_null]
	var extra: Variant = null
	if is_elem_tick:
		extra = {"ec": elem_color}
	var entry := [Kind.HIT, target_kind, target_key, at, amount, flags, source_id, after_hp, extra]
	var index := _pending.size()
	_pending.append(entry)
	_by_victim[victim.get_instance_id()] = {
		"tick": Engine.get_physics_frames(),
		"index": index,
		"source": source_id,
		"headshot": headshot,
		"lethal": lethal,
		"is_body": is_body,
		"victim_slot": victim_slot,
	}


## Called by `DamageNumbers.critical(victim)` on the same physics tick as `take_damage`.
static func mark_critical(victim) -> void:
	if not is_instance_valid(victim) or not victim is Node:
		return
	var id := (victim as Node).get_instance_id()
	var meta: Variant = _by_victim.get(id)
	if meta is Dictionary and int(meta.tick) == Engine.get_physics_frames():
		var idx := int(meta.index)
		if idx >= 0 and idx < _pending.size():
			var entry: Array = _pending[idx]
			entry[5] = int(entry[5]) | FLAG_CRIT
		var source_id := int(meta.source)
		if source_id >= 0 and source_id != int(meta.victim_slot):
			notify_local_hit(source_id, bool(meta.headshot), true, bool(meta.lethal))


## Fold directional blood spray, melee foley, blade trail accent, and kill spatter
## into the matching same-tick damage receipt so guests get 1:1 visual & audio impact.
static func enrich_contact(victim, at: Vector3, direction: Vector3, foley_event: String = "",
		hand: String = "right", blade_landed: bool = false, kill_spatter: bool = false,
		impact_blood: bool = true, attacker_slot: int = -1) -> void:
	if not recording or not is_instance_valid(victim) or not victim is Node:
		return
	var id := (victim as Node).get_instance_id()
	var meta: Variant = _by_victim.get(id)
	if meta is Dictionary and int(meta.tick) == Engine.get_physics_frames():
		var idx := int(meta.index)
		if idx >= 0 and idx < _pending.size():
			var entry: Array = _pending[idx]
			var flags := int(entry[5])
			if impact_blood:
				flags |= FLAG_IMPACT_BLOOD
			if blade_landed:
				flags |= FLAG_BLADE_LANDED
			if kill_spatter:
				flags |= FLAG_KILL_SPATTER
			if hand == "left":
				flags |= FLAG_LEFT_HAND
			entry[5] = flags
			if at.is_finite():
				entry[3] = at
			var extra: Dictionary = entry[8] if entry[8] is Dictionary else {}
			if direction.is_finite() and direction.length_squared() > 0.0001:
				extra["d"] = direction.normalized()
			if not foley_event.is_empty():
				extra["s"] = foley_event
			if attacker_slot >= 0:
				entry[6] = attacker_slot
			if not extra.is_empty():
				entry[8] = extra
			return
	# Fallback if a contact occurred without a prior `record_damage` (e.g. non-standard victim).
	if impact_blood or not foley_event.is_empty():
		record_fx("contact", at, {
			"d": direction.normalized() if direction.is_finite() and direction.length_squared() > 0.0001 else Vector3.UP,
			"s": foley_event,
			"b": impact_blood,
		})


## Hit confirmation ping for non-HP targets (TrainingDummy, BreakableBody/FieldRelic).
static func record_target_ping(attacker_slot: int, at: Vector3, kill: bool = false) -> void:
	if attacker_slot < 0:
		return
	notify_local_hit(attacker_slot, false, false, kill)
	if not recording:
		return
	_pending.append([Kind.PING, attacker_slot, at, FLAG_LETHAL if kill else 0])


## Authoritative block, parry, weak block, blade clash, or guard-break receipt.
static func record_defense(at: Vector3, kind: int, sfx_event: String,
		defender_slot: int = -1, attacker_slot: int = -1) -> void:
	if not recording:
		return
	_pending.append([Kind.DEFENSE, kind, at, sfx_event, defender_slot, attacker_slot])


## Compact one-shot combat audio / VFX receipt (swings, pickup, slide, kill_pop, flare, kill_quip).
static func record_fx(name: String, at: Vector3, extra: Variant = null) -> void:
	if not recording:
		return
	_pending.append([Kind.FX, name, at, extra])


static func notify_local_hit(attacker_slot: int, headshot: bool, crit: bool, kill: bool) -> void:
	if local_hit_listener.is_valid():
		local_hit_listener.call(attacker_slot, headshot, crit, kill)


## Returns and clears the current physics tick's queued receipts.
static func drain() -> Array:
	if _pending.is_empty():
		_by_victim.clear()
		return []
	var out := _pending
	_pending = []
	_by_victim.clear()
	return out
