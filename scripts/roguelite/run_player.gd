class_name RunPlayer
extends Node
## One player's run: the mods they carry, the numbers those mods produce, and the
## translation of the proc engine's decisions into effects the island can spawn.
##
## A `RoguelitePlayer` is created by the run director for each body that enters
## the portal and lives as a child of the world for the length of the run. It is
## the body's *second* brain: `WarbandBody` still owns health, downing and the
## rig, and this node owns only what the arena loop adds on top. The body reaches
## it through `body.roguelite`, and the four hook sites in the engine
## (`note_attack_landed`, `take_damage`, a shot's `on_hit`, the world's fire
## callback) are the only places the two touch.
##
## It rolls nothing for damage itself. `RogueliteProcEngine` decides; this node
## asks, and hands the answers to the director to execute. What it does own is
## the *state* a row's condition reads - health, purse, kills, islands, whether
## the body is planted - because that state lives here and nowhere else.

const EngineScript = preload("res://scripts/roguelite/proc_engine.gd")
const FortuneStrikes = preload("res://scripts/roguelite/fortune_strikes.gd")
const Weapons = preload("res://scripts/roguelite/weapon_registry.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const ArmorData = preload("res://scripts/armor_data.gd")
const State = preload("res://scripts/player_state.gd")
const BodyScript = preload("res://scripts/warband/warband_body.gd")
const DamageNumbers = preload("res://scripts/damage_numbers.gd")

## How often the standing bleed of Slippery Slope is applied. One tick per frame
## would be a hundred tiny damage numbers; four a second reads as a bleed.
const DRAIN_TICK := 0.25
## The same cadence for the standing aura, a deferred wound and a zone's tick.
const EFFECT_TICK := 0.25
## How long a kill's own buffs last: Ring Of Fury, Adrenaline Amulet.
const KILL_WINDOW := 4.0
## How still a body counts as planted for Steady Draw.
const PLANTED_SPEED := 0.6
## How much of a body's pool one blow may take as a floor, so Bribe and Damage
## Seeker can hurt without ever deleting the body outright.
const MIN_POOL := 25.0
const SWEEP_EFFECTS := ["melee_arc", "melee_ring", "melee_wave"]

var body = null
var director = null
var peer_id := 1
var merc_id := -1
var engine
## Physical roster order. A shield-only set has an empty weapon id and profile.
var weapon_ids: Array[String] = ["", ""]
var offhand_ids: Array[String] = ["", ""]
var active_set := 0
var _profiles: Array[Dictionary] = [{}, {}]
var throw_charges: Array[int] = [0, 0]
var _throw_clocks: Array[float] = [0.0, 0.0]
var kills := 0
## Islands finished. Gemstone and Turbo Ring read it, and Level Up pays it out.
var islands := 0
## Set when a Greed mod has locked the hands for the rest of the run.
var hands_locked := false
## The pieces a chest has put on this body, one per slot: `{slot: piece}`, where
## a piece is `{slot, set, item_id, name, level, mods}`. Empty until the first
## chest hands one out, and the roster's own kit is what the rig wears until
## then - `run_director._dress_weapon` merges this table over it. The run owns
## these; the campaign's armour is never written.
var armor: Dictionary = {}

var _base_max_health := 100.0
## Pool taken for the rest of the run by Damage Seeker. It is subtracted from the
## recomputed pool, so the next upgrade never hands the points back.
var _pool_debt := 0.0
var _drain_clock := 0.0
var _effect_clock := 0.0
## Seconds into the live level, for Regenerator's own window.
var _level_clock := 0.0
## Whether the wave was live on the last frame: the edge restarts the window.
var _wave_live := false
## Seconds left on the kill-triggered buffs.
var _damage_window := 0.0
var _rate_window := 0.0
## A deferred melee wound: `{target, left, total, source}` per hit.
var _wounds: Array = []
var _fortune := FortuneStrikes.new()


func bind(owner_body, run_director, owner_peer: int, owner_merc: int,
		first_weapon: String, second_weapon: String, raised_set: int = 0) -> void:
	body = owner_body
	director = run_director
	peer_id = maxi(1, owner_peer)
	merc_id = owner_merc
	name = "RoguelitePlayer%d" % peer_id
	set_weapons([first_weapon, second_weapon])
	active_set = clampi(raised_set, 0, 1)
	if body != null:
		body.roguelite = self
		body.roguelite_hold_downed = true
		_base_max_health = body.max_health
	var seed_value := 0
	if director != null:
		seed_value = int(director.get("run_seed"))
	engine = EngineScript.new(seed_value, peer_id)
	apply_stats()


## Rebinding an unchanged piece must not refill its throws or lose an in-flight
## projectile's profile. Even two copies of one piece have independent clocks.
func set_weapons(ids: Array[String]) -> void:
	for index in 2:
		if weapon_ids[index] == ids[index]:
			continue
		weapon_ids[index] = ids[index]
		_profiles[index] = Weapons.resolve(ids[index])
		throw_charges[index] = int(_profiles[index].get("throw_charges", 0))
		_throw_clocks[index] = 0.0


func active_weapon_id() -> String:
	return weapon_ids[active_set]


func active_profile() -> Dictionary:
	return _profiles[active_set]


func set_usable(index: int) -> bool:
	return not weapon_ids[index].is_empty() or not offhand_ids[index].is_empty()


func spend_throw() -> bool:
	if int(active_profile().get("throw_charges", 0)) == 0:
		return true  # A normal throw uses the rig's own cadence.
	if throw_charges[active_set] <= 0:
		return false
	throw_charges[active_set] -= 1
	return true


func regen_throws(delta: float) -> void:
	for index in 2:
		var cap := int(_profiles[index].get("throw_charges", 0))
		var regen := float(_profiles[index].get("throw_regen", 0.0))
		if throw_charges[index] >= cap or regen <= 0.0:
			continue
		_throw_clocks[index] += delta
		if _throw_clocks[index] >= regen:
			var restored := floori(_throw_clocks[index] / regen)
			throw_charges[index] = mini(cap, throw_charges[index] + restored)
			_throw_clocks[index] = fmod(_throw_clocks[index], regen) if throw_charges[index] < cap else 0.0


## A chest may offer skills for either usable set, but cannot combine a main
## from one set with the other's shield (or treat the stowed blade as a shield).
func fits_carried_gear(definition: Dictionary) -> bool:
	for index in 2:
		if index != active_set and not set_usable(index):
			continue
		if AbilityRules.fits_gear(definition, State.ITEMS.get(weapon_ids[index], {}),
				State.ITEMS.get(offhand_ids[index], {})):
			return true
	return false


func unbind() -> void:
	_fortune.clear()
	if body != null and is_instance_valid(body):
		body.roguelite = null
		body.roguelite_hold_downed = false
		body.max_health = _base_max_health
		body.health = minf(float(body.health), _base_max_health)
		if is_instance_valid(body.rig):
			body.rig.run_rate_scale = 1.0
			body.rig.run_compact_rate = 1.0
			body.rig.bow_draw_scale = 1.0
			body.rig.bow_no_nock = false
			# The extra keys were the run's: a body back in the square fires the
			# five the game ships with again.
			body.rig.ability_extra_slots = 0
		body = null
	director = null


func _physics_process(delta: float) -> void:
	if body == null or not is_instance_valid(body):
		_fortune.clear()
		return
	if engine != null:
		engine.advance(delta)
	if not _fortune.pending.is_empty():
		_fortune.advance(self, delta)
	# Regenerator's window is per level, so the clock restarts when a wave opens
	# rather than when the last one closed.
	var live := director != null and bool(director.get("wave_active"))
	if live and not _wave_live:
		_level_clock = 0.0
	_wave_live = live
	if live:
		_level_clock += delta
	_damage_window = maxf(0.0, _damage_window - delta)
	_rate_window = maxf(0.0, _rate_window - delta)
	_apply_rate()
	_apply_standing_drain(delta)
	_apply_regen(delta)
	_tick_effects(delta)


## The inventory can put a sword in the first set and a second sword in the
## other. Use the equipped set's profile, but the actual rig for family bonuses.
func _apply_rate() -> void:
	var rig = body.get("rig")
	if rig == null or not is_instance_valid(rig):
		return
	var profile := active_profile()
	var weapon := str(rig.get("weapon"))
	# The rig renders a staff as a sword with staff_active, not weapon == "staff".
	var melee := weapon != "bow" and not bool(rig.get("staff_active"))
	rig.run_compact_rate = engine.stat("compact_rate_factor")
	var scale: float = engine.melee_attack_scale() if melee else engine.attack_scale()
	var want: float = scale * timed_rate_multiplier() \
		* float(profile.get("attack_mult", 1.0))
	if absf(float(rig.run_rate_scale) - want) > 0.0001:
		rig.run_rate_scale = want
	if weapon == "bow":
		var draw := bow_draw_scale()
		if absf(float(rig.get("bow_draw_scale")) - draw) > 0.0001:
			rig.bow_draw_scale = draw
		rig.bow_no_nock = bow_no_nock()


## Slippery Slope: a body that plants its feet in a live wave bleeds. The drain
## is a share of the *pool*, not of current health, so it is a clock a player can
## read rather than a spiral.
func _apply_standing_drain(delta: float) -> void:
	if engine == null or body == null:
		return
	var drain: float = float(engine.stat("standing_drain"))
	if drain <= 0.0:
		return
	if director == null or not bool(director.get("wave_active")):
		_drain_clock = 0.0
		return
	var alive := _flag(body, "alive", true) and not _flag(body, "downed", false)
	if not alive:
		return
	var velocity: Vector3 = body.velocity if body is CharacterBody3D else Vector3.ZERO
	if Vector2(velocity.x, velocity.z).length() > PLANTED_SPEED:
		_drain_clock = 0.0
		return
	_drain_clock += delta
	while _drain_clock >= DRAIN_TICK:
		_drain_clock -= DRAIN_TICK
		var bite: float = maxf(1.0, float(body.max_health) * drain * DRAIN_TICK)
		body.health = maxf(0.0, float(body.health) - bite)
		if float(body.health) <= 0.001:
			if body.has_method("enter_downed"):
				body.enter_downed(-1)
			return


## Regenerator: a slow mending for the first `regen_window` seconds of a wave, and
## nothing at all under Bloodthirst, which is the row's whole bargain.
func _apply_regen(delta: float) -> void:
	if engine == null or body == null:
		return
	var rate: float = engine.stat("regen_hp_per_s")
	if rate <= 0.0 or engine.has_flag("bloodthirst"):
		return
	if director == null or not bool(director.get("wave_active")):
		return
	if _level_clock > engine.stat("regen_window"):
		return
	if not _flag(body, "alive", true) or _flag(body, "downed", false):
		return
	heal(rate * delta)


## The standing aura, the deferred melee wounds and any timed row that has to
## touch the world: one quarter-second, one loop.
func _tick_effects(delta: float) -> void:
	_effect_clock += delta
	if _effect_clock < EFFECT_TICK:
		return
	var step := _effect_clock
	_effect_clock = 0.0
	_apply_aura(step)
	_tick_wounds(step)


func _apply_aura(step: float) -> void:
	if engine == null or director == null or body == null:
		return
	var dps: float = engine.stat("aura_damage")
	if dps <= 0.0:
		return
	var radius: float = engine.stat("aura_radius")
	var at: Vector3 = (body as Node3D).global_position
	for mob in director.live_mobs():
		if not is_instance_valid(mob) or not (mob is Node3D):
			continue
		if (mob as Node3D).global_position.distance_to(at) > radius:
			continue
		if mob.has_method("take_damage"):
			mob.take_damage(dps * step, int(body.get("slot")), false)


func _tick_wounds(step: float) -> void:
	if _wounds.is_empty():
		return
	var keep: Array = []
	for wound in _wounds:
		var entry: Dictionary = wound
		var target = entry.get("target")
		var left := float(entry.get("left", 0.0))
		if left <= 0.0 or target == null or not is_instance_valid(target):
			continue
		if target.get("alive") == false:
			continue
		var tick: float = minf(left, float(entry.get("total", 0.0))
			/ maxf(0.01, float(entry.get("delay", 1.0))) * step)
		if tick <= 0.0:
			continue
		if target.has_method("take_damage"):
			target.take_damage(tick, int(entry.get("source", -1)), false)
		entry["left"] = left - tick
		if float(entry["left"]) > 0.0001:
			keep.append(entry)
	_wounds = keep


# --- the numbers -----------------------------------------------------------

## Also read by the gear refresh before it clamps current HP. A hand swap
## must not strip a full run pool down to the campaign maximum for one frame.
func health_pool() -> float:
	if engine == null:
		return _base_max_health
	return maxf(MIN_POOL, _base_max_health * engine.health_factor()
		+ engine.stat("max_hp_flat") - _pool_debt)


func apply_stats() -> void:
	if body == null or not is_instance_valid(body) or engine == null:
		return
	var pool := health_pool()
	if absf(float(body.max_health) - pool) > 0.01:
		body.max_health = pool
		body.health = minf(float(body.health), pool)
	_apply_rate()
	_apply_bar_keys()


## The keys a run's own upgrades bought this body. The bar is the rig's, so the
## figure rides on the rig and `AbilityRules.granted` lays the row out to it: a
## legendary slot upgrade is a key the fight can fire, not a promise on a screen.
## The ceiling is `AbilityRules.MAX_SLOT_COUNT` minus the five the game ships with.
func _apply_bar_keys() -> void:
	if body == null or not is_instance_valid(body) or engine == null:
		return
	var rig = body.get("rig")
	if rig == null or not is_instance_valid(rig):
		return
	var bonus := clampi(int(engine.stat("hotbar_slots")), 0,
		AbilityRules.MAX_SLOT_COUNT - AbilityRules.SLOT_COUNT)
	var raw: Variant = rig.get("ability_extra_slots")
	var have := int(raw) if raw is int or raw is float else 0
	if have == bonus:
		return
	rig.set("ability_extra_slots", bonus)


## Every multiplier that does not need to know what it is hitting: the rows with
## a counter behind them - health carried, gold in the purse, bodies put down,
## islands cleared, stacks held - all add on top of the flat damage rows.
func damage_multiplier() -> float:
	if engine == null:
		return 1.0
	return engine.damage_multiplier() * conditional_multiplier() \
		* timed_damage_multiplier()


func conditional_multiplier() -> float:
	if engine == null or body == null:
		return 1.0
	var add: float = 0.0
	var hp := float(body.health)
	var pool := maxf(1.0, float(body.max_health))
	if hp >= pool * 0.75:
		add += engine.stat("damage_high_hp_mult")
	add += engine.stat("damage_per_hp") * (hp / 10.0)
	add += engine.stat("damage_per_gold") * (float(_gold()) / 100.0)
	add += engine.stat("damage_per_kill") * (float(kills) / 20.0)
	add += engine.stat("damage_per_island") * float(islands)
	add += engine.stat("damage_per_stack") * float(engine.total_stacks())
	add += engine.stat("damage_per_mark") * float(engine.mark_kinds())
	if _planted():
		add += engine.stat("damage_planted_mult")
	# Counters (kills, gold, depth) have no terminal value. They buy a shared
	# conditional bonus, not unbounded damage for carrying one early card.
	return 1.0 + EngineScript.soft_bonus(add, 1.0)


## Danger Close and Eagle Eye: the only two rows that need the range to the body
## the blow is landing on, which is why they are a filter at contact and not a
## number at the shot.
func proximity_multiplier(at: Vector3) -> float:
	if engine == null or body == null or not is_instance_valid(body):
		return 1.0
	var distance: float = (body as Node3D).global_position.distance_to(at)
	var add: float = 0.0
	if distance <= engine.stat("close_range"):
		add += engine.stat("damage_close_mult")
	if distance >= engine.stat("far_range"):
		add += engine.stat("damage_far_mult")
	return maxf(0.0, 1.0 + add)


func damage_filter() -> Callable:
	return Callable(self, "proximity_multiplier")


func timed_damage_multiplier() -> float:
	if engine == null:
		return 1.0
	var add: float = 0.0
	if _damage_window > 0.0:
		add += engine.stat("damage_on_kill")
	return maxf(0.0, 1.0 + add)


func timed_rate_multiplier() -> float:
	if engine == null:
		return 1.0
	var add := EngineScript.soft_bonus(engine.stat("attack_per_island") * islands, 0.75)
	if _rate_window > 0.0:
		add += engine.stat("attack_on_kill")
	return maxf(0.0, 1.0 + add)


func move_scale() -> float:
	return 1.0 if engine == null else engine.move_scale()


## The Speed chest's whole business: the walk's own scale and the tuning the
## roll, the grounded side step and the sprint slide ask for. It hands back the
## engine's own aggregate rather than a copy, so a body tuning itself every frame
## allocates nothing; the keys are the surface's own list in `mod_catalog.gd`.
func movement() -> Dictionary:
	if engine == null:
		return {}
	return engine.stats()


func melee_reach() -> float:
	return 0.0 if engine == null else engine.stat("melee_reach")


## Slow Cut's ransom: the wound is held, not paid on the blade's own frame.
func wound_delay() -> float:
	return 0.0 if engine == null else engine.stat("melee_delay")


func defer_wound(target, amount: float) -> void:
	var delay := wound_delay()
	if delay <= 0.0 or target == null or not is_instance_valid(target) or amount <= 0.0:
		return
	_wounds.append({"target": target, "left": amount, "total": amount,
		"delay": delay, "source": int(body.get("slot")) if body != null else -1})


func _planted() -> bool:
	if body == null or not (body is CharacterBody3D):
		return false
	var velocity: Vector3 = body.velocity
	return Vector2(velocity.x, velocity.z).length() <= PLANTED_SPEED


func _gold() -> int:
	if director == null:
		return 0
	return int(director.gold())


func currency_multiplier() -> float:
	return maxf(0.0, 1.0 + engine.stat("currency_mult"))


func proc_multiplier() -> float:
	return engine.proc_multiplier()


func luck() -> int:
	return 0 if engine == null else engine.luck()


func hands_locked_now() -> bool:
	return hands_locked


## Bloodthirst's contract: nothing mends a body between fights. The body asks
## this before a bandage, a potion or its own slow regen pays a point.
func blocks_passive_healing() -> bool:
	return engine != null and engine.has_flag("bloodthirst")


func is_downed() -> bool:
	return body == null or not is_instance_valid(body) or _flag(body, "downed", false) or not _flag(body, "alive", true)


func heal(amount: float) -> void:
	if body == null or not is_instance_valid(body) or amount <= 0.0:
		return
	# Bloodthirst turns off the passive heals, never the ones a cut pays for:
	# the gore lifesteal and the harvest are exactly what it leaves standing.
	body.health = minf(float(body.max_health), float(body.health) + amount)


# --- the chest's draft -----------------------------------------------------

## The ability-family tags this body can use right now: its held family, the
## group that family belongs to, and the any-hand wildcard. A chest asks for this
## so a bow is never handed a staff-only card.
func carrier_tags() -> Array[String]:
	var out: Array[String] = []
	var rig = body.get("rig") if body != null and is_instance_valid(body) else null
	if rig != null and is_instance_valid(rig):
		for family in AbilityRules.starter_families(rig):
			if not out.has(family):
				out.append(family)
			if family in ["sword", "two_hand", "dagger", "shield", "unarmed"]:
				if not out.has("melee"):
					out.append("melee")
			elif family in ["bow", "staff"]:
				if not out.has("ranged"):
					out.append("ranged")
	if not out.has("any"):
		out.append("any")
	return out


## Every row this body cannot take again: the ones already at their ceiling. A
## promise asks for this before it is made, so the chest it stands can still fill
## this body's hand.
func maxed_mods() -> Array[String]:
	var out: Array[String] = []
	if engine == null:
		return out
	for id in engine.stacks:
		if int(engine.stacks[id]) >= Mods.max_stacks(str(id)):
			out.append(str(id))
	return out


## The chest's own row: `count` legal cards off the promise the gate named, never
## a row already at its ceiling, and never fewer than a choice - a bare shelf is
## topped up at the promised tier rather than left empty. Three cards, one more
## per `Big Chests` stack and one fewer per `Hoarder`, and the body picks one: the
## chest does not hand it a random row.
func chest_draft(chest_surface: String, tier: String, count: int = 0) -> Array[String]:
	var total := count if count > 0 else 3 + int(round(engine.stat("chest_offers")))
	return Mods.deal(engine.rng, Mods.promise(chest_surface, tier),
		maxi(1, total), maxed_mods(), carrier_tags())


func take_mod(mod_id: String) -> Dictionary:
	if engine == null:
		return {"ok": false, "message": "This body has no run."}
	if not Mods.has(mod_id):
		return {"ok": false, "message": "That is not a mod."}
	if not Mods.ready_of(mod_id):
		return {"ok": false, "message": "%s is not in the pool yet." % Mods.name_of(mod_id)}
	if not Mods.row_fits_carrier(mod_id, carrier_tags()):
		return {"ok": false, "message": "%s does not fit this body's hands." % Mods.name_of(mod_id)}
	if int(engine.stacks.get(mod_id, 0)) >= Mods.max_stacks(mod_id):
		return {"ok": false, "message": "%s is already at its ceiling." % Mods.name_of(mod_id)}
	if not engine.add_mod(mod_id):
		return {"ok": false, "message": "That mod will not take."}
	var flags: Dictionary = Mods.get_mod(mod_id).get("flags", {})
	if bool(flags.get("hands_locked", false)):
		hands_locked = true
	apply_stats()
	return {"ok": true, "id": mod_id, "name": Mods.name_of(mod_id),
		"message": "%s  ·  %s" % [Mods.name_of(mod_id), str(
			(Mods.get_mod(mod_id).get("description", "")))]}


# --- armour ----------------------------------------------------------------

## The piece this run is wearing in one slot, `{}` while the slot still wears the
## roster's own kit.
func armor_piece(slot: String) -> Dictionary:
	var raw: Variant = armor.get(slot, {})
	return raw if raw is Dictionary else {}


## Put a chest's piece on the body and take the modifiers welded to it. The piece
## is the run's, never the roster's: the campaign's kit is still hanging in the
## wardrobe when the portal spits the party back into the square. Answers the
## clean piece it kept - a row the engine refused is dropped from `mods` - so a
## guest can mirror exactly what landed on the host.
func wear_armor(piece: Dictionary) -> Dictionary:
	if engine == null:
		return {}
	var slot := str(piece.get("slot", ""))
	if not slot in ArmorData.SLOTS:
		return {}
	var set_index := clampi(int(piece.get("set", ArmorData.NONE)), 0,
		ArmorData.SET_IDS.size() - 1)
	var item_id := str(piece.get("item_id", ArmorData.item_id(set_index, slot)))
	var item: Dictionary = State.ITEMS.get(item_id, {})
	var clean := {
		"slot": slot,
		"set": set_index,
		"item_id": item_id,
		"name": str(piece.get("name", item.get("name", slot.capitalize()))),
		"level": maxi(1, int(piece.get("level", 1))),
		"mods": [],
	}
	var raw: Variant = piece.get("mods", [])
	if raw is Array:
		for id in raw:
			if bool(take_mod(str(id)).get("ok", false)):
				clean["mods"].append(str(id))
	if clean["mods"].is_empty():
		# A welded piece never lands bare. If the engine refused every row it
		# came with, the first row these stacks can still take is welded on in
		# their place - the catalog's order, not a roll, so a guest mirroring the
		# host's piece answers the same row off the same stacks.
		var spare := Mods.first_legal(maxed_mods(), carrier_tags())
		if not spare.is_empty() and bool(take_mod(spare).get("ok", false)):
			clean["mods"].append(spare)
	armor[slot] = clean
	var rig = body.get("rig") if body != null and is_instance_valid(body) else null
	if rig != null and is_instance_valid(rig) and rig.has_method("set_armor_piece"):
		rig.set_armor_piece(slot, set_index)
	return clean


# --- hooks called by the body and the world --------------------------------

## Skill hits belong to the performed beat (a shield bash isn't a sword hit).
## Ordinary dual-wielded swings belong to the wrist that landed the blow.
func melee_family(hand: String = "right") -> String:
	var runner = _active_runner()
	if runner != null:
		var definition: Dictionary = runner.active_definition
		var effect: Dictionary = definition.get("effect", {})
		var kind: String = effect.get("kind", "")
		if kind in SWEEP_EFFECTS or kind == "backstab":
			return _effect_family(AbilityRules.type_of(definition), definition)
	if body == null or not is_instance_valid(body):
		return "melee"
	var rig = body.get("rig")
	if rig == null or not is_instance_valid(rig):
		return "melee"
	if bool(rig.get("staff_active")):
		return "staff"
	if hand == "left" and rig.has_method("swing_weapon_class"):
		match str(rig.swing_weapon_class(hand)):
			"dagger": return "dagger"
			"greatsword": return "two_hand"
			"sword", "axe", "blunt": return "sword"
			_: return "shield" if bool(rig.get("shield_equipped")) else "unarmed"
	var weapon := str(rig.get("weapon"))
	if weapon == "bow":
		return "bow"
	if weapon == "dagger":
		return "dagger"
	if weapon in ["sword", "dual"]:
		if rig.has_method("swings_two_handed") and bool(rig.swings_two_handed()):
			return "two_hand"
		return "sword"
	return "unarmed"


## A cord can be worn with any kit. Its Three Strike cuts are generic melee,
## never sword or staff hits because that happened to be the occupied hand.
static func _effect_family(family: String, definition: Dictionary) -> String:
	if family == "any":
		var effect: Dictionary = definition.get("effect", {})
		var kind: String = effect.get("kind", "")
		if kind in SWEEP_EFFECTS or kind == "backstab":
			return "melee"
	return family


func ability_damage_multiplier(family: String) -> float:
	if engine == null:
		return 1.0
	var runner = _active_runner()
	var contact := 1.0
	if runner != null:
		var definition: Dictionary = runner.active_definition
		family = _effect_family(family, definition)
		var effect: Dictionary = definition.get("effect", {})
		# These cuts pass through on_hit, which pays the withheld share as a
		# wound. Never pay full contact AND the same deferred damage again.
		if effect.get("kind", "") in SWEEP_EFFECTS:
			contact -= engine.stat("melee_delay_share")
	return maxf(0.0, 1.0 + engine.stat_for(family, "skill_power")) * contact


func ability_recast_roll(family: String) -> bool:
	return engine != null and engine.chance_for(family, "ability_recast_chance")


func ability_stamina_scale(family: String) -> float:
	if engine == null:
		return 1.0
	return maxf(0.60, 1.0 + engine.stat_for(family, "ability_stamina_mult"))


func _active_runner():
	var runner = body.get("ability") if is_instance_valid(body) else null
	return runner if is_instance_valid(runner) and runner.active else null


## The scene asks for extras on every cue of a barrage, double cut or wave.
## Later beats still pay their own pattern, never another upgrade budget.
func _first_effect() -> bool:
	var runner = _active_runner()
	return runner == null or runner.is_first_cue()


func ability_cleave(family: String) -> int:
	if engine == null:
		return 0
	var runner = _active_runner()
	if runner != null and not runner.is_first_cue():
		# A travelling thrust shares its victim set across the lane and the
		# closing strike. Each query needs the same cap on that *one* set.
		var effect: Dictionary = runner.active_definition.get("effect", {})
		if not bool(effect.get("path_damage", false)):
			return 0
	if runner != null:
		family = _effect_family(family, runner.active_definition)
	var extra := int(engine.stat_for(family, "ability_cleave"))
	# The cue consumer passes the same integer to the strike and its echo.
	# Split whole bonus bodies between the two rather than doubling them.
	return extra >> 1 if runner != null and runner.recast_pending else extra


func ability_bounces(family: String) -> int:
	return maxi(0, int(round(engine.stat_for(family, "projectile_bounce")))) \
		if engine != null else 0


func ability_pierce(family: String) -> int:
	return maxi(0, int(round(engine.stat_for(family, "ability_pierce")))) \
		if engine != null else 0


func ability_homing(family: String) -> float:
	return engine.stat_for(family, "arrow_homing") if engine != null else 0.0


func ability_speed_scale(family: String) -> float:
	if engine == null:
		return 1.0
	return maxf(0.2, 1.0 + engine.stat_for(family, "ability_speed_mult"))


func ability_radius(family: String) -> float:
	if engine == null:
		return 0.0
	var bonus: float = engine.stat_for(family, "ability_radius")
	var runner = _active_runner()
	if runner == null or bonus <= 0.0:
		return bonus
	# Only widen an existing blast or beam, by at most half its native width.
	var effect: Dictionary = runner.active_definition.get("effect", {})
	return minf(bonus, 0.5 * float(effect.get("radius", 0.0)))


func ability_spiral(family: String) -> bool:
	return engine != null and engine.stat_for(family, "bow_spiral") > 0.0


func ability_arrow_split(family: String) -> int:
	return maxi(0, int(round(engine.stat_for(family, "arrow_split")))) \
		if engine != null and _first_effect() else 0


func ability_extra_arrow(family: String) -> bool:
	return engine != null and _first_effect() and engine.chance_for(family, "extra_arrow_chance")


func spell_damage_multiplier() -> float:
	if engine == null:
		return 1.0
	return maxf(0.0, 1.0 + engine.stat_for("staff", "spell_damage_mult"))


func bow_draw_scale() -> float:
	if engine == null:
		return 1.0
	return maxf(0.1, 1.0 + engine.stat_for("bow", "bow_draw_mult"))


func bow_no_nock() -> bool:
	return engine != null and engine.stat_for("bow", "bow_no_nock") > 0.0


func passive_block_roll() -> bool:
	return engine != null and engine.chance_for("shield", "passive_block_chance")


## A bow or a staff released. Answers the shot plan(s) the firing controllers
## execute: count, fan, size, speed, crit, pierce, ricochet, homing, proc.
func fire_plan(origin: Vector3, direction: Vector3) -> Dictionary:
	if engine == null:
		return {}
	# A regular draw, not a hotbar activation: Spiral Shot works on this
	# arrow; Focused Force and Overcharge do not.
	var arrow_power: float = engine.stat_for("bow", "arrow_damage_mult")
	var plan: Dictionary = engine.on_weapon_fire(active_profile(), origin, direction, arrow_power)
	plan["damage_scale"] = float(plan.get("damage_scale", 1.0)) \
		* conditional_multiplier() * timed_damage_multiplier()
	var base_shots := maxi(1, int(plan.get("shots", 1)))
	var arrow_split := int(engine.stat_for("bow", "arrow_split"))
	var extra := 1 if engine.chance_for("bow", "extra_arrow_chance") else 0
	plan["split_shots"] = base_shots - 1
	plan["arrow_split"] = arrow_split
	plan["shots"] = base_shots + arrow_split + extra
	plan["pierce"] = int(plan.get("pierce", 0)) + ability_pierce("bow")
	plan["ricochet"] = int(plan.get("ricochet", 0)) + ability_bounces("bow")
	plan["homing"] = float(plan.get("homing", 0.0)) + ability_homing("bow")
	plan["speed"] = maxf(0.2, 1.0 + engine.stat("projectile_speed_mult")
		+ engine.stat_for("bow", "ability_speed_mult"))
	plan["spiral"] = 4.0 if ability_spiral("bow") else 0.0
	return plan


## A shot's own landing, told to the engine's streak. Called by the arrow for both
## outcomes: a shaft that burns out without a body in it is the miss that wipes
## Hot Streak.
func note_shot_impact(enemy_hit: bool, _at: Vector3) -> void:
	if engine == null:
		return
	if not enemy_hit:
		engine.note_miss()


## One committed melee swing. The caller scales `state.damage` by the returned
## `damage_scale` and carries `crit` into the contact.
func melee_swing(forward: Vector3) -> Dictionary:
	if engine == null:
		return {"crit": false, "damage_scale": 1.0}
	var profile := active_profile()
	var out: Dictionary = engine.on_melee_swing(profile, forward)
	out["damage_scale"] = float(out.get("damage_scale", 1.0)) \
		* conditional_multiplier() * timed_damage_multiplier()
	# The swing's own effects - the crescent - leave at the moment the cut is
	# committed, not when it lands: `Combat` starts its sweep on the same frame
	# and a wave that waited for a contact would arrive behind the blade.
	# The profile's own weight rides the knockback too: a javelin throws a body
	# further than a knife even before a single Heavy Caliber is taken.
	out["knockback"] = float(out.get("knockback", 1.0)) \
		* float(profile.get("gore", 1.0))
	out["reach"] = melee_reach()
	out["wound_delay"] = wound_delay()
	_execute(out.get("requests", []))
	return out


## A staff's bolt, planned by the ability runner: the same damage mods and crit a
## shot gets, expressed as the numbers the projectile needs. `family` is the
## ability's family so the tagged staff rows answer only for staff casts.
func spell_plan(base_damage: float, family: String = "staff") -> Dictionary:
	if engine == null:
		return {"damage": base_damage, "crit": false, "proc": 1.0}
	var rolled: Dictionary = engine.roll_crit()
	var crit := bool(rolled.get("crit", false))
	# A cast's matching family and spell rows are one pool. Weapon damage
	# adds to it, never scales it. Keep the first Heavy Caliber whole;
	# subsequent weapon power (including buffs) approaches +200% in total.
	var penalty: float = engine.stat("damage_penalty")
	var power: float = engine.stat("damage_mult") - penalty \
		+ (conditional_multiplier() - 1.0) + (timed_damage_multiplier() - 1.0)
	var weapon_bonus := minf(power, 0.35) + EngineScript.soft_bonus(power - 0.35, 1.65)
	var mult := maxf(0.0, ability_damage_multiplier(family) + weapon_bonus + penalty)
	return {
		# Price the compact after the soft cap: half damage is half of the
		# bolt that would have left this particular staff, even on a late floor.
		"damage": base_damage * mult * float(rolled.get("mult", 1.0)) * engine.stat("compact_damage_factor"),
		"crit": crit,
		"proc": float(active_profile().get("proc", 1.0)) * proc_multiplier(),
		"bounces": ability_bounces(family),
		"pierce": ability_pierce(family),
		"speed": ability_speed_scale(family),
		"radius": ability_radius(family),
		"homing": ability_homing(family),
	}


## The projectile's `on_hit` for a run body: one callable per profile, so a blow
## knows which piece's coefficient it carried.
func hit_hook(profile: Dictionary = {}) -> Callable:
	var resolved := profile if not profile.is_empty() else active_profile()
	var style := "thrown" if resolved.get("slot") == Weapons.MELEE else "shaft"
	var runner = _active_runner()
	if profile.is_empty() and runner != null:
		var definition: Dictionary = runner.active_definition
		if definition.get("effect", {}).get("kind") == "projectile":
			style = AbilityRules.signature_id(str(definition.id))
	# Still the same missile after a gate, but no longer this floor's attack.
	if not is_instance_valid(director) or director.is_client():
		return Callable()
	return Callable(self, "projectile_hit").bind(resolved, style, director._floor_serial)


## A ranged projectile landed. Called from the arrow's own damage frame on the
## authority only.
func projectile_hit(target, at: Vector3, damage: float, crit: bool, proc: float,
		profile: Dictionary, style: String, field: int) -> void:
	if not is_instance_valid(director) or field != director._floor_serial:
		return
	_landed({"kind": "ranged", "target": target, "position": at, "damage": damage,
		"crit": crit, "proc": proc, "profile": profile, "is_melee": false,
		"fortune_style": style, "fortune_reach": FortuneStrikes.MISSILE_REACH})


## A melee blow landed. Called by `WarbandBody.note_attack_landed`, which the
## shared `Combat` resolver already calls for every cut, cleave and skill arc.
func melee_hit(target, hand: String, damage: float, crit: bool, direct_reach: float) -> void:
	if not is_instance_valid(target) or not is_instance_valid(director) or director.is_client():
		return
	var family := melee_family(hand)
	var profile := active_profile()
	var ctx := {"kind": "melee", "target": target,
		"position": target.global_position if target is Node3D else Vector3.ZERO,
		"damage": damage, "crit": crit, "hand": hand,
		"family": family,
		"proc": float(profile.get("proc", 1.0)) * proc_multiplier(),
		"profile": profile, "is_melee": true, "fortune_style": family,
		"fortune_reach": direct_reach}
	_landed(ctx)


func _landed(ctx: Dictionary) -> void:
	var target = ctx.target
	if engine == null or ctx.damage <= 0.0 or director.fortune_field(self, target, true) < 0:
		return
	if ctx.crit:
		DamageNumbers.critical(target)
	# Capture the direct result BEFORE Double Tap or another synchronous
	# request can finish this body. Only the blow that killed it owns the kill.
	var died: bool = not target.alive
	ctx["fortune_direct"] = not died and ctx.fortune_reach > 0.0 and not is_downed()
	_execute(engine.on_hit(ctx))
	if died:
		_kill(ctx)


## A proc's own blow landed. It never rolls another proc, by construction: the
## fan-out is one deep.
func proc_hit(target, died: bool, damage: float) -> void:
	if died and is_instance_valid(director) and director.fortune_field(self, target, true) >= 0:
		_kill({"kind": "proc", "target": target,
			"position": target.global_position if target is Node3D else Vector3.ZERO,
			"damage": damage, "proc": 0.0, "is_melee": false})


func _kill(ctx: Dictionary) -> void:
	var target = ctx.target
	if not is_instance_valid(target) or target.get("alive") != false or target.has_meta(&"run_kill_booked"):
		return
	if "last_hitter" in target and int(target.last_hitter) != int(body.slot):
		return
	target.set_meta(&"run_kill_booked", true)
	kills += 1
	# A kill is the trigger the temporary rows read: Ring Of Fury and Adrenaline
	# Amulet both start their window here.
	_damage_window = KILL_WINDOW
	_rate_window = KILL_WINDOW
	var position: Vector3 = ctx.get("position", Vector3.ZERO)
	# A body that lost its head or was opened in two counts as gibbed; the mob
	# classes carry that as the killing blow's own note (`_sever` for a head,
	# `_split` for a body cut in two), never as a boolean.
	var sever: Variant = target.get("_sever")
	var split: Variant = target.get("_split")
	var gibbed := (sever is Vector3 and (sever as Vector3) != Vector3.ZERO) or (split is Vector3 and (split as Vector3) != Vector3.ZERO)
	ctx["gibbed"] = gibbed
	var requests: Array = engine.on_kill(ctx)
	_execute(requests)
	if director != null:
		director.execute_effect(self, {"kind": "kill_credit", "target": target,
			"position": position, "gibbed": gibbed})


## A blow landing on this body, answered before the armour does its work.
func filter_incoming(amount: float, source_id: int) -> Dictionary:
	if engine == null:
		return {"dodged": false, "damage": amount}
	# A shield's passive guard: while the arm is not raised, the board can still
	# turn a blow. The roll is tagged `shield`, capped at 75% by its curve.
	if body != null and is_instance_valid(body):
		var rig = body.get("rig")
		var combat = body.get("combat")
		var raised := combat != null and is_instance_valid(combat) \
			and bool(combat.get("blocking"))
		if not raised and rig != null and is_instance_valid(rig) \
				and bool(rig.get("shield_equipped")) and passive_block_roll():
			return {"dodged": false, "damage": 0.0, "blocked": true}
	var answer: Dictionary = engine.on_player_damaged(amount, source_id)
	# Shockwave answers a blow that landed; Bribe and Damage Seeker take their
	# price in the same breath, which is what makes them bargains rather than
	# bookkeeping.
	_execute(answer.get("requests", []))
	if bool(answer.get("dodged", false)):
		return answer
	var pool_floor := float(engine.stat("max_hp_flat_on_hit"))
	if pool_floor < 0.0 and body != null:
		_pool_loss(-pool_floor)
	return answer


## Damage Seeker's own cost: three points off the pool for the rest of the run,
## floored so a carried row can never leave a body with nothing.
func _pool_loss(amount: float) -> void:
	if body == null or not is_instance_valid(body) or amount <= 0.0:
		return
	var floor_pool: float = maxf(MIN_POOL, _base_max_health * MIN_POOL / 100.0)
	var next: float = maxf(floor_pool, float(body.max_health) - amount)
	if next >= float(body.max_health) - 0.001:
		return
	_pool_debt += float(body.max_health) - next
	body.max_health = next
	body.health = minf(float(body.health), next)


func stage_clear() -> void:
	if engine == null:
		return
	islands += 1
	_level_clock = 0.0
	# One source of the clear heal: the engine's own `heal_on_clear`, which the
	# request below pays out. Bloodthirst is the one flag that switches it off,
	# and it says so at the engine so the two cannot disagree.
	_execute(engine.on_stage_clear(float(body.max_health) if body else 100.0,
		not engine.has_flag("bloodthirst")))


func revive_for_clear() -> bool:
	if body == null or not is_instance_valid(body):
		return false
	# The chest and the level's clear are the co-op contract for a soul: a
	# hireling whose ten seconds ran out is gone, and a box does not hire him back.
	if _flag(body, "expendable", false):
		return false
	if not _flag(body, "downed", false) or not _flag(body, "alive", true):
		return false
	body.revive_from_downed(0.5)
	return true


# --- execution -------------------------------------------------------------

static func _flag(object, key: String, fallback: bool = false) -> bool:
	if object == null or not is_instance_valid(object):
		return fallback
	var value: Variant = object.get(key)
	return fallback if value == null else bool(value)


func _execute(requests: Array) -> void:
	if requests.is_empty() or director == null:
		return
	for request in requests:
		if request.get("kind") == "fortune_strikes":
			_fortune.enqueue(self, request)
		else:
			director.execute_effect(self, request)
