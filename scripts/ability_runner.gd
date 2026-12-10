extends Node
## Per-actor ability lifecycle: eligibility, stamina spend, cooldown, committed
## travel, timed effect cues and the rig's ability animation.
##
## The runner never applies damage. A cue is a named beat in the definition
## (`cues`); the scene that owns authority turns it into arrows, a blast or a
## sector of damage. Item-granted definitions are resolved from the rig's
## current hands, so equipping a different weapon changes the skill.

signal activated(id: String, definition: Dictionary)
signal cue(id: String, cue: String, index: int)
signal finished(id: String)

const AbilityRules = preload("res://scripts/ability_rules.gd")
const AirJump = preload("res://scripts/warband/air_jump_state.gd")
## Discounts cannot erase a positive stamina price or an authored free-action timer.
const MIN_PRICE_SHARE := 0.30
const MIN_COOLDOWN_SECONDS := 1.0
const MIN_STAMINA := 2.0
const NO_CUES := []

var actor
var rig
var combat
var base_speed := 5.5
var active := false
## A paid spell keeps its clock even when another action takes the visible pose.
var casting_spell := false
## Distinguishes interrupted/restarted casts of the same spell for attached FX.
var activation_serial := 0
## Reason for the last finished signal; the ability clock has already been
## cleared when presentation listeners retire its held beam.
var finished_normally := false
var active_id := ""
var active_slot := -1
var active_definition: Dictionary = {}
var elapsed := 0.0
var duration := 0.0
var speed := 0.0
var travel_seconds := 0.0
var direction := Vector3.FORWARD
## Bodies already struck during this activation. A travelling skill sweeps the
## lane every tick and shares this set with its closing beat, so each body is
## only ever hit once per activation.
var active_victims: Dictionary = {}
## Legacy slot view for the AI, HUD and wire. Only the catalog clocks own time.
var cooldowns: PackedFloat32Array:
	get:
		_refresh_grants()
		return _slot_remaining
var _slot_remaining := PackedFloat32Array()
var _slot_indices := PackedInt32Array()
var _ready_at := PackedFloat64Array()
var _clock := 0.0
var _wire_slots: Variant
var _wire_clock := 0.0
var _grants: Array = []
var _grant_loadout: Array = []
var _grant_starters: Dictionary = {}
var _grant_weapon := ""
var _grant_hands := Vector4i.ZERO
var _staff_cast := false
var _cue_index := 0
var _first_effect_index := 0
var _emitting_first_effect := false
## One extra beat this activation earned from Echo Cast / Chain Cast. The scene
## consumes it once, so a six-cue barrage does not become twelve arrows.
var recast_pending := false


func setup(owner_actor, owner_rig, owner_combat, walk_speed: float) -> void:
	actor = owner_actor
	rig = owner_rig
	combat = owner_combat
	base_speed = maxf(walk_speed, 0.1)
	_slot_remaining.resize(AbilityRules.MAX_SLOT_COUNT)
	_slot_indices.resize(AbilityRules.MAX_SLOT_COUNT)
	_slot_indices.fill(-1)
	_ready_at.resize(AbilityRules.ABILITIES.size())
	_grants.clear()
	reset()
	_refresh_grants()


func definition(slot: int) -> Dictionary:
	_refresh_grants()
	return _grants[slot] if slot >= 0 and slot < _grants.size() else {}


func blocker(slot: int = 0) -> String:
	var definition := definition(slot)
	return _blocker(definition, slot, stamina_cost_for(definition))


func activate(slot: int = 0) -> Dictionary:
	var definition := definition(slot)
	var cost := stamina_cost_for(definition)
	var reason := _blocker(definition, slot, cost)
	if not reason.is_empty():
		return {"ok": false, "message": reason}
	# A blade skill or a committed dash needs an upright stance: cancel the
	# crouch first and only spend the cost once the body can actually stand.
	if AbilityRules.needs_standing(definition) and not _stand_before_melee():
		return {"ok": false, "message": "Not enough headroom to stand for %s."
			% str(definition.name).capitalize()}
	var family := AbilityRules.type_of(definition)
	var run = actor.get("roguelite") if actor != null and is_instance_valid(actor) else null
	var facing := _facing(definition)
	actor.stamina = maxf(0.0, float(actor.stamina) - cost)
	var seconds := cooldown_seconds(definition)
	_ready_at[_slot_indices[slot]] = _clock + seconds
	_slot_remaining[slot] = seconds
	# Echo pays a damage beat; travel and wards own no second hit.
	var effect: Dictionary = definition.get("effect", {})
	recast_pending = (effect.has("damage_scale") or effect.has("damage")) \
		and run != null and run.has_method("ability_recast_roll") and bool(run.ability_recast_roll(family))
	activation_serial += 1
	active = true
	active_id = str(definition.id)
	active_slot = slot
	active_definition = definition
	casting_spell = AbilityRules.is_spell(definition)
	_staff_cast = family == AbilityRules.TYPE_STAFF
	_first_effect_index = _first_effect_cue(definition)
	active_victims.clear()
	elapsed = 0.0
	duration = maxf(float(definition.duration), 0.01)
	travel_seconds = clampf(float(definition.get("travel_seconds", definition.duration)), 0.0, duration)
	speed = base_speed * maxf(float(definition.get("speed_scale", 0.0)), 0.0)
	direction = facing
	_cue_index = 0
	# A timed body state (the energy shield) starts with the activation; the
	# owner applies it so the reward and the bubble cannot disagree.
	if actor != null and is_instance_valid(actor) and actor.has_method("start_ward"):
		actor.start_ward(definition)
	if casting_spell:
		rig.show_spell_pose(definition, direction, elapsed)
	else:
		rig.begin_ability(definition, direction)
	activated.emit(active_id, definition)
	_emit_due_cues()
	return {"ok": true, "definition": definition}


## The line the skill is performed down. A travelling skill follows the live
## crosshair, so the dash lands where the player is looking; everything else
## keeps the heading the key was pressed from. The direction is locked for the
## activation, so the committed step never curves with the mouse.
func _facing(definition: Dictionary) -> Vector3:
	var facing: Vector3 = -rig.global_basis.z
	facing.y = 0.0
	if AbilityRules.follows_aim(definition) and is_instance_valid(combat):
		var offset: Vector3 = combat.aim_point - rig.global_position
		offset.y = 0.0
		if offset.length_squared() > 0.000001:
			facing = offset
	if facing.length_squared() < 0.000001:
		return Vector3.FORWARD
	return facing.normalized()


## A skill that cannot be performed from a crouch stands the owner up first. The rig drops its own crouch blend in `begin_ability`;
## the controller owns the capsule, the camera height and the crouch intent.
func _stand_before_melee() -> bool:
	if is_instance_valid(combat) and is_instance_valid(combat.cover):
		return combat.cover.force_stand()
	return true


func _blocker(definition: Dictionary, slot: int, cost: float) -> String:
	if definition.is_empty():
		return "That hand grants no skill."
	var ability_name := str(definition.name).capitalize()
	if active:
		return "Already using %s." % ability_name
	if actor.get("alive") == false or actor.get("downed") == true:
		return "You are down."
	if is_instance_valid(combat) and combat.stagger_time > 0.0:
		return "Recover your footing before using %s." % ability_name
	if not AbilityRules.is_spell(definition):
		if is_instance_valid(combat) and combat.blocking:
			return "Drop your guard before using %s." % ability_name
		if is_instance_valid(combat) and is_instance_valid(combat.cover) and combat.cover.active:
			return "Leave cover before using %s." % ability_name
		if float(rig._roll_progress) >= 0.0 or float(rig.slide_progress) >= 0.0 \
				or float(rig._step_progress) >= 0.0:
			return "Finish the movement before using %s." % ability_name
		# A bow skill fires on the key, even from a draw or a recovering shot.
		var phase := str(rig.phase)
		var bow_ready := AbilityRules.type_of(definition) == AbilityRules.TYPE_BOW \
			and phase in ["DRAWING", "HOLDING", "RELEASE", "RECOVER"]
		if (phase != "READY" and not bow_ready) or rig.is_consuming():
			return "Finish the current action before using %s." % ability_name
	if _slot_remaining[slot] > 0.0:
		return "%s ready in %.1f s." % [ability_name, _slot_remaining[slot]]
	if float(actor.stamina) < cost:
		return "Not enough stamina for %s." % ability_name
	return ""


## Price once in whole stamina: the compact tile, blocker and actual debit must
## agree even when a fractional run discount would round the label down.
func stamina_cost_for(definition: Dictionary) -> float:
	var base := float(definition.get("stamina_cost", 0.0))
	if base <= 0.0:
		return 0.0
	var mult := 1.0
	var run = actor.get("roguelite") if actor != null and is_instance_valid(actor) else null
	if run != null and run.has_method("ability_stamina_scale"):
		mult = float(run.ability_stamina_scale(AbilityRules.type_of(definition)))
	return ceilf(maxf(MIN_STAMINA, base * maxf(MIN_PRICE_SHARE, mult)))


func cooldown_seconds(definition: Dictionary) -> float:
	if float(definition.get("stamina_cost", 0.0)) > 0.0:
		return 0.0
	var base := maxf(0.0, float(definition.get("cooldown", 0.0)))
	var scale := maxf(MIN_PRICE_SHARE, AbilityRules.cooldown_scale(rig))
	return maxf(minf(base, MIN_COOLDOWN_SECONDS), base * scale)


## Movement consumers advance the same runner once. A missed or cancelled
## takeoff is never owed on a later frame; cue/damage authority is unchanged.
func advance_with_lift(delta: float) -> float:
	var before := elapsed
	var serial := activation_serial
	advance(delta)
	if not active or serial != activation_serial or not active_definition.has("strike_leap"):
		return 0.0
	var at := float(active_definition.strike_leap)
	if before < at and elapsed >= at:
		return AirJump.strike_speed(before, float(active_definition.cues[0].at), delta)
	return 0.0


func advance(delta: float) -> void:
	_clock += delta
	_refresh_grants(true)
	if not active:
		return
	if _staff_cast and not AbilityRules.rig_fits_family(AbilityRules.TYPE_STAFF, rig):
		cancel()
		return
	if not is_instance_valid(rig) or (not casting_spell and not rig.is_ability()) \
			or (is_instance_valid(combat) and combat.stagger_time > 0.0) \
			or actor.get("alive") == false:
		cancel()
		return
	# Rejoin at the current beat when the hands become free, not at wind-up.
	if casting_spell and rig.phase == "READY" and elapsed + delta < duration:
		rig.show_spell_pose(active_definition, direction, elapsed)
	elapsed += delta
	_emit_due_cues()
	if elapsed >= duration:
		if rig.is_ability():
			rig.cancel_ability()
		_finish(true)


## A wood bow and a crossbow both say "bow". The slot and HUD caches need
## the profile actually raised, even on a pose change without a new loadout.
func grant_hand_key() -> Vector4i:
	var main: int = rig.sword_index
	if rig.staff_active:
		main = -1 - int(rig.staff_index)
	elif rig.weapon == "bow":
		main = rig.bow_index
	elif rig.weapon == "dagger" or (rig.weapon == "dual" and rig.get("main_hand_kind") == "dagger"):
		main = -3 - int(rig.dagger_index)
	return Vector4i(main, int(rig.shield_variant) if rig.shield_equipped else -1,
		int(rig.swings_two_handed()), int(AbilityRules.starter_enabled(rig)))


## Grant resolution allocates definitions and scratch arrays, so only do it on
## a kit/width/assignment change. Compare contents to catch in-place reorders.
func _refresh_grants(tick: bool = false) -> void:
	if not is_instance_valid(rig):
		return
	var slots := AbilityRules.slots_for(rig)
	var weapon: String = rig.weapon
	var hands := grant_hand_key()
	var assigned: Array = rig.ability_loadout
	var starters: Dictionary = rig.starter_choices
	var changed := slots != _grants.size() or weapon != _grant_weapon or hands != _grant_hands \
		or assigned != _grant_loadout or starters != _grant_starters
	if changed:
		_grant_weapon = weapon
		_grant_hands = hands
		_grant_loadout = assigned.duplicate()
		_grant_starters = starters.duplicate()
		_grants = AbilityRules.granted(rig)
		for slot in _slot_indices.size():
			_slot_indices[slot] = AbilityRules.index_of(str(_grants[slot].id)) \
				if slot < _grants.size() and not _grants[slot].is_empty() else -1
	if _wire_slots != null:
		# Gear is applied later in the same body snapshot. Bind the incoming
		# visible timers on first use, after the rig knows its new hands.
		for slot in mini(slots, _wire_slots.size()):
			var index := _slot_indices[slot]
			# Older peers may send positive timers for stamina-priced skills.
			if index >= 0 and cooldown_seconds(_grants[slot]) > 0.0:
				_ready_at[index] = _wire_clock + maxf(0.0, float(_wire_slots[slot]))
		_wire_slots = null
		changed = true
	if tick or changed:
		_project_cooldowns()


func _project_cooldowns() -> void:
	for slot in _slot_indices.size():
		var index := _slot_indices[slot]
		_slot_remaining[slot] = maxf(0.0, _ready_at[index] - _clock) if index >= 0 else 0.0


## Split shafts and extra cleave are paid on the first damaging beat. A melee
## wind-up/takeoff is only presentation and does not use the bonus.
func _first_effect_cue(definition: Dictionary) -> int:
	var cues: Array = definition.get("cues", NO_CUES)
	for index in cues.size():
		var beat: String = cues[index].get("cue", "")
		if beat != "wind" and beat != "dash" and beat != "blink":
			return index
	return -1


func is_first_cue() -> bool:
	return _emitting_first_effect


func _emit_due_cues() -> void:
	var cues: Array = active_definition.get("cues", NO_CUES)
	var serial := activation_serial
	while active and activation_serial == serial and _cue_index < cues.size():
		var index := _cue_index
		var beat: Dictionary = cues[index]
		if elapsed < float(beat.get("at", 0.0)):
			break
		_cue_index += 1
		_emitting_first_effect = index == _first_effect_index
		cue.emit(active_id, str(beat.get("cue", "")), index)
		_emitting_first_effect = false


func cancel() -> void:
	if not active:
		return
	if is_instance_valid(rig) and rig.is_ability():
		rig.cancel_ability()
	_finish()


func reset() -> void:
	if active:
		_finish()
	active = false
	active_id = ""
	active_slot = -1
	active_definition = {}
	active_victims.clear()
	elapsed = 0.0
	duration = 0.0
	speed = 0.0
	travel_seconds = 0.0
	_cue_index = 0
	recast_pending = false
	_clock = 0.0
	_wire_slots = null
	_ready_at.fill(0.0)
	_slot_remaining.fill(0.0)
	if is_instance_valid(rig) and rig.is_ability():
		rig.cancel_ability()


## Consume this activation's extra beat, if any. The scene calls it after the
## first effect it spawns, so one recast is one extra arrow, spell or cut.
func take_recast() -> bool:
	if not recast_pending:
		return false
	recast_pending = false
	return true


func locks_actions() -> bool:
	return active and not casting_spell


func velocity() -> Vector3:
	return direction * speed if active and elapsed <= travel_seconds else Vector3.ZERO


## Every hotbar slot in one pass. The HUD asks once a frame instead of walking
## the whole worn kit once per tile.
func hud_states() -> Array:
	_refresh_grants()
	var out: Array = []
	for slot in _grants.size():
		var definition: Dictionary = _grants[slot]
		out.append({} if definition.is_empty() else _hud_state(definition, slot))
	return out


func _hud_state(definition: Dictionary, slot: int) -> Dictionary:
	var cost := stamina_cost_for(definition)
	var running := active and str(definition.id) == active_id
	return {
		"id": str(definition.id),
		"active": running,
		"cooldown": _slot_remaining[slot],
		"stamina_cost": cost,
		"affordable": float(actor.stamina) >= cost if is_instance_valid(actor) else true,
	}


## Wire order of the replicated ability state; values only, no key strings.
const SNAPSHOT_KEYS := ["active","slot","ability","time","duration","cooldowns","heading"]

func pack_snapshot() -> Array:
	# Same values snapshot() builds (the ability index is computed, not a
	# property), so the packed array cannot drift from the dictionary.
	var state := snapshot()
	var packed: Array = []
	packed.resize(SNAPSHOT_KEYS.size())
	for index in SNAPSHOT_KEYS.size():
		packed[index] = state.get(SNAPSHOT_KEYS[index])
	return packed

static func unpack_snapshot(packed: Array) -> Dictionary:
	var state := {}
	for index in mini(SNAPSHOT_KEYS.size(),packed.size()):
		state[SNAPSHOT_KEYS[index]] = packed[index]
	return state

func snapshot() -> Dictionary:
	var index := AbilityRules.index_of(active_id) if active else -1
	_refresh_grants()
	return {
		"active": active,
		"slot": active_slot,
		"ability": index,
		"time": elapsed,
		"duration": duration,
		"cooldowns": Array(_slot_remaining),
		# The committed heading is what lets a predicting peer integrate the
		# same dash instead of being dragged along by corrections.
		"heading": direction,
	}


func apply_snapshot(state: Variant) -> void:
	if typeof(state) == TYPE_ARRAY:
		state = unpack_snapshot(state)
	recast_pending = false  # A replica never rolls or inherits the host's bonus.
	active = bool(state.get("active", false))
	active_slot = int(state.get("slot", -1))
	active_id = ""
	active_definition = {}
	if active:
		var index := int(state.get("ability", -1))
		if index >= 0:
			active_definition = AbilityRules.by_index(index)
			active_id = str(active_definition.get("id", ""))
	elapsed = float(state.get("time", 0.0))
	duration = float(state.get("duration", 0.0))
	_staff_cast = active and AbilityRules.type_of(active_definition) == AbilityRules.TYPE_STAFF
	casting_spell = active and AbilityRules.is_spell(active_definition)
	_first_effect_index = _first_effect_cue(active_definition) if active else -1
	if active and not active_definition.is_empty():
		# Rebuild the travel window a replica never computed itself: the same
		# speed, distance window and heading the authority is integrating.
		travel_seconds = clampf(float(active_definition.get("travel_seconds", duration)), 0.0, duration)
		speed = base_speed * maxf(float(active_definition.get("speed_scale", 0.0)), 0.0)
		var heading: Variant = state.get("heading", null)
		if typeof(heading) == TYPE_VECTOR3 and Vector3(heading).length_squared() > 0.000001:
			var flat := Vector3(heading.x, 0.0, heading.z)
			if flat.length_squared() > 0.000001:
				direction = flat.normalized()
	# A replica must not replay cues the host already fired before the first
	# snapshot of this activation arrived.
	_cue_index = 0
	if active:
		var cues: Array = active_definition.get("cues", NO_CUES)
		while _cue_index < cues.size() and elapsed >= float(cues[_cue_index].get("at", 0.0)):
			_cue_index += 1
	# Only visible keys travel over the wire. A packet says nothing about the
	# stowed skills; hidden clocks remain local and a visible zero means ready.
	var values: Variant = state.get("cooldowns")
	if values is Array or values is PackedFloat32Array:
		_wire_slots = values
		_wire_clock = _clock
		if is_instance_valid(actor) and actor.get("authoritative") == true:
			_refresh_grants()


func _finish(completed := false) -> void:
	if not active:
		return
	var ended := active_id
	active = false
	casting_spell = false
	active_id = ""
	active_slot = -1
	active_definition = {}
	active_victims.clear()
	elapsed = 0.0
	duration = 0.0
	speed = 0.0
	travel_seconds = 0.0
	_cue_index = 0
	recast_pending = false
	_emitting_first_effect = false
	finished_normally = completed
	finished.emit(ended)
