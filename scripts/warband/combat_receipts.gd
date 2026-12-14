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

const Elements = preload("res://scripts/elements.gd")

## Compact wire records queued on the host for the current physics tick.
static var _pending: Array = []
## Victim instance_id -> Array of same-tick receipt metadata dictionaries so
## multi-hit volleys, two players hitting the same foe, or synchronous on_hit
## procs never overwrite each other's crit/contact enrichments.
static var _by_victim: Dictionary = {}
static var _by_victim_tick := -1
## Pending host/solo local hitmarker pulses flushed once at end-of-tick so
## `mark_critical()` folds into the single pulse (works in solo too, no double pulse).
static var _local_hits: Array = []
static var _local_flush_queued := false
## Counter for diagnostics/tests on guests.
static var received_hits := 0
static var received_defenses := 0
static var received_fx := 0


static func reset() -> void:
	_pending.clear()
	_by_victim.clear()
	_by_victim_tick = -1
	_local_hits.clear()
	_local_flush_queued = false
	received_hits = 0
	received_defenses = 0
	received_fx = 0


static func _ensure_tick(frame: int) -> void:
	if _by_victim_tick != frame:
		_by_victim.clear()
		_by_victim_tick = frame


static func _queue_local_flush() -> void:
	if not _local_flush_queued:
		_local_flush_queued = true
		Callable(CombatReceipts, "flush_local_hits").call_deferred()


static func flush_local_hits() -> void:
	_local_flush_queued = false
	if _local_hits.is_empty():
		return
	var queued := _local_hits
	_local_hits = []
	for hit in queued:
		notify_local_hit(int(hit.source), bool(hit.headshot), bool(hit.crit), bool(hit.lethal))


## Called by authoritative `take_damage` / `pay_cost` on every damageable entity
## (DevilMob & subclasses, BloodSpawn, RangerClone, WarbandBody).
static func record_damage(victim: Node3D, at: Vector3, amount: float, source_id: int,
		headshot: bool = false, lethal: bool = false, downed_only: bool = false,
		after_hp: float = -1.0, no_wound: bool = false) -> void:
	if not is_instance_valid(victim) or amount <= 0.0:
		return
	var want_local := local_hit_listener.is_valid()
	if not recording and not want_local:
		return
	var is_body := victim.has_meta("ironwood_player")
	var victim_slot := int(victim.get("slot")) if is_body else -999
	var elem_color := Color.TRANSPARENT
	var is_elem_tick := false
	if not lethal and victim.has_meta(&"element_tick"):
		is_elem_tick = true
		elem_color = victim.get_meta(&"element_tick")
	var frame := Engine.get_physics_frames()
	_ensure_tick(frame)
	var vid := victim.get_instance_id()
	var local_idx := -1
	if want_local and source_id >= 0 and source_id != victim_slot and not is_elem_tick:
		local_idx = _local_hits.size()
		_local_hits.append({
			"source": source_id,
			"headshot": headshot,
			"crit": false,
			"lethal": lethal,
		})
		_queue_local_flush()
	var wire_idx := -1
	if recording:
		# Coalesce simultaneous elemental DoT ticks of the same color on the same victim.
		if is_elem_tick and _by_victim.has(vid):
			var prior_list: Array = _by_victim[vid]
			for i in range(prior_list.size() - 1, -1, -1):
				var pmeta: Dictionary = prior_list[i]
				var pidx := int(pmeta.index)
				if pidx >= 0 and pidx < _pending.size():
					var pentry: Array = _pending[pidx]
					if (int(pentry[5]) & FLAG_ELEMENT_TICK) != 0 and pentry[8] is Dictionary \
							and pentry[8].get("ec") == elem_color:
						pentry[4] = float(pentry[4]) + amount
						if after_hp >= 0.0:
							pentry[7] = after_hp
						var hser: Variant = victim.get("_hit_serial")
						if hser != null:
							pentry[8]["hs"] = int(hser)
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
		var extra: Dictionary = {}
		if is_elem_tick:
			extra["ec"] = elem_color
		var hit_serial: Variant = victim.get("_hit_serial")
		if hit_serial != null and int(hit_serial) > 0:
			extra["hs"] = int(hit_serial)
		if victim.has_meta(Elements.MARKS):
			extra["elm"] = int(victim.get_meta(Elements.MARKS))
		var entry := [Kind.HIT, target_kind, target_key, at, amount, flags, source_id, after_hp,
			extra if not extra.is_empty() else null]
		wire_idx = _pending.size()
		_pending.append(entry)
	var list: Array = _by_victim.get(vid, [])
	list.append({
		"tick": frame,
		"index": wire_idx,
		"local_index": local_idx,
		"source": source_id,
		"headshot": headshot,
		"lethal": lethal,
		"crit": false,
		"enriched": false,
		"is_body": is_body,
		"victim_slot": victim_slot,
	})
	_by_victim[vid] = list


## Called by `DamageNumbers.critical(victim)` on the same physics tick as `take_damage`.
## Works identically in solo and co-op without double-pulsing the host hitmarker.
static func mark_critical(victim) -> void:
	if not is_instance_valid(victim) or not victim is Node:
		return
	var frame := Engine.get_physics_frames()
	if _by_victim_tick != frame:
		return
	var id := (victim as Node).get_instance_id()
	var list: Variant = _by_victim.get(id)
	if not list is Array or (list as Array).is_empty():
		return
	var arr: Array = list
	for i in range(arr.size() - 1, -1, -1):
		var meta: Dictionary = arr[i]
		if bool(meta.crit):
			continue
		meta.crit = true
		var idx := int(meta.index)
		if idx >= 0 and idx < _pending.size():
			var entry: Array = _pending[idx]
			entry[5] = int(entry[5]) | FLAG_CRIT
		var lidx := int(meta.local_index)
		if lidx >= 0 and lidx < _local_hits.size():
			_local_hits[lidx]["crit"] = true
		return


## Fold directional blood spray, melee foley, blade trail accent, and kill spatter
## into the matching same-tick damage receipt so guests get 1:1 visual & audio impact.
## Matches by `(victim, attacker_slot)` backwards so synchronous procs or volleys
## cannot clobber each other's receipts.
static func enrich_contact(victim, at: Vector3, direction: Vector3, foley_event: String = "",
		hand: String = "right", blade_landed: bool = false, kill_spatter: bool = false,
		impact_blood: bool = true, attacker_slot: int = -1) -> void:
	if not recording or not is_instance_valid(victim) or not victim is Node:
		return
	var frame := Engine.get_physics_frames()
	var id := (victim as Node).get_instance_id()
	var list: Variant = _by_victim.get(id) if _by_victim_tick == frame else null
	if list is Array and not (list as Array).is_empty():
		var arr: Array = list
		var chosen: Dictionary = {}
		# Prefer exact attacker_slot match that has not been enriched yet.
		for i in range(arr.size() - 1, -1, -1):
			var m: Dictionary = arr[i]
			if int(m.index) < 0 or bool(m.enriched):
				continue
			if attacker_slot < 0 or int(m.source) == attacker_slot:
				chosen = m
				break
		if chosen.is_empty():
			for i in range(arr.size() - 1, -1, -1):
				var m: Dictionary = arr[i]
				if int(m.index) >= 0 and (attacker_slot < 0 or int(m.source) == attacker_slot):
					chosen = m
					break
		if chosen.is_empty():
			for i in range(arr.size() - 1, -1, -1):
				var m: Dictionary = arr[i]
				if int(m.index) >= 0:
					chosen = m
					break
		if not chosen.is_empty():
			var idx := int(chosen.index)
			if idx >= 0 and idx < _pending.size():
				chosen.enriched = true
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
				if victim.has_meta(Elements.MARKS):
					extra["elm"] = int(victim.get_meta(Elements.MARKS))
				if attacker_slot >= 0 and int(entry[6]) < 0:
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
	flush_local_hits()
	if _pending.is_empty():
		_by_victim.clear()
		_by_victim_tick = -1
		return []
	var out := _pending
	_pending = []
	_by_victim.clear()
	_by_victim_tick = -1
	return out
