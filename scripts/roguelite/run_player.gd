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
const Combat = preload("res://scripts/combat.gd")
const ExtraAttacks = preload("res://scripts/roguelite/extra_attacks.gd")
const Weapons = preload("res://scripts/roguelite/weapon_registry.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const GearStats = preload("res://scripts/roguelite/gear_stats.gd")
const State = preload("res://scripts/player_state.gd")
const Traits = preload("res://scripts/attack_traits.gd")
const DamageNumbers = preload("res://scripts/damage_numbers.gd")
const Elements = preload("res://scripts/elements.gd")

## How often the standing bleed of Slippery Slope is applied. One tick per frame
## would be a hundred tiny damage numbers; four a second reads as a bleed.
const DRAIN_TICK := 0.25
## The same cadence for the standing aura, a deferred wound and a zone's tick.
const EFFECT_TICK := 0.25
## How long a kill's own buffs last: Ring Of Fury, Adrenaline Amulet.
const KILL_WINDOW := 4.0
## How still a body counts as planted for Steady Draw.
const PLANTED_SPEED := 0.6
const THROW_COATINGS := {"throw_fire": Elements.FIRE, "throw_nature": Elements.NATURE, "throw_cold": Elements.ICE}
## How much of a body's pool one blow may take as a floor, so Bribe and Damage
## Seeker can hurt without ever deleting the body outright.
const MIN_POOL := 25.0

var body = null
var director = null
var peer_id := 1
var player_id := -1
var engine
var weapon_id := ""
var _profile: Dictionary = {}
var skill_charges := Vector2i.ZERO
var _charge_clocks := Vector2.ZERO
var ability_levels: Dictionary = {}
## Only earned ranks appear in ability_levels, at their effective rank. Track
## which totals include a starter point so changing hands cannot mint one.
var _included_starters: Dictionary = {}
## Only non-common ability rewards need a record. Index by earned rank, so
## swapping the weapon that supplies a free rank never changes the next drop.
var ability_tiers: Dictionary = {}
## The layer currently spending a cue. Its own radius and echo apply, not the primary cast's.
var cue_runner: Node
var kills := 0
## Islands finished. Gemstone and Turbo Ring read it, and Level Up pays it out.
var islands := 0
## Worn armour overlays the roster. Ring and neck exist only for the run.
var armor: Dictionary = {}
var packed_armor: Dictionary = {} # unique piece uid -> complete rolled piece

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
var extra_attacks := ExtraAttacks.new()


func bind(owner_body, run_director, owner_peer: int, owner_player: int, main_weapon: String) -> void:
	body = owner_body
	director = run_director
	peer_id = maxi(1, owner_peer)
	player_id = owner_player
	name = "RoguelitePlayer%d" % peer_id
	set_weapon(main_weapon)
	if body != null:
		body.roguelite = self
		body.roguelite_hold_downed = true
		_base_max_health = body.max_health
	var seed_value := 0
	if director != null:
		seed_value = int(director.get("run_seed"))
	engine = EngineScript.new(seed_value, peer_id)
	if is_instance_valid(body) and is_instance_valid(body.get("ability")):
		body.ability.proc_rng.seed = engine.rng.seed ^ 0x4154544B
		if not body.rig.loadout_changed.is_connected(clear_extra_attacks):
			body.rig.loadout_changed.connect(clear_extra_attacks)
	apply_stats()


## An unchanged weapon keeps its charge and its partial recharge.
func set_weapon(id: String) -> void:
	if id == weapon_id:
		return
	clear_extra_attacks()
	weapon_id = id if Weapons.has(id) else ""
	_profile = Weapons.get_weapon(weapon_id)
	skill_charges = Vector2i.ONE * int(_profile.get("throw_charges", 0))
	_charge_clocks = Vector2.ZERO


func active_profile() -> Dictionary:
	return _profile

func _melee_profile(hand: String) -> Dictionary:
	return Weapons.get_weapon(body.rig.held_off_id) if hand == "left" else _profile


func has_throw(secondary := false) -> bool:
	return skill_charges[int(secondary)] > 0 or int(_profile.get("throw_charges", 0)) == 0

func spend_throw(secondary := false) -> bool:
	if not has_throw(secondary): return false
	if skill_charges[int(secondary)] > 0: skill_charges[int(secondary)] -= 1
	return true


func regen_throws(delta: float) -> void:
	var cap := int(_profile.get("throw_charges", 0))
	var base := float(_profile.get("throw_regen", 0.0))
	if base <= 0.0: return
	for i in 2:
		if skill_charges[i] >= cap: continue
		# A weapon's charge must not make either ready skill unusable.
		var regen := minf(base, body.combat.skill_interval(bool(i)))
		var elapsed := _charge_clocks[i] + delta
		var gained := floori((elapsed + 0.00001) / regen)
		skill_charges[i] = mini(cap, skill_charges[i] + gained)
		_charge_clocks[i] = maxf(0.0, elapsed - gained * regen) if skill_charges[i] < cap else 0.0


## Reward eligibility follows the piece actually worn, including during a gear
## refresh. The cached attack profile must not authorize the previous weapon.
func _main_row() -> Dictionary:
	var rig = body.rig if is_instance_valid(body) else null
	return State.ITEMS.get(str(rig.held_main_id) if is_instance_valid(rig) else weapon_id, {})


func _off_row() -> Dictionary:
	var rig = body.rig if is_instance_valid(body) else null
	return State.ITEMS.get(rig.get("held_off_id"), {}) if is_instance_valid(rig) else {}


func fits_carried_gear(definition: Dictionary) -> bool:
	return AbilityRules.fits_gear(definition, _main_row(), _off_row())


func _choices() -> Dictionary:
	var rig = body.rig if is_instance_valid(body) else null
	var choices: Variant = rig.get("starter_choices") if is_instance_valid(rig) else null
	return choices if choices is Dictionary else {}


func _primary() -> String:
	var choices := _choices()
	var dual: bool = not choices.is_empty() and _off_row().get("category") == "1h"
	return AbilityRules.starter_for_item(_main_row(), choices, dual)


func _free_rank(id: String) -> int:
	return int(not id.is_empty() and id == _primary())


func ability_level(id: String) -> int:
	return maxi(int(ability_levels.get(id, 0)), _free_rank(id))


func can_gain_ability(id: String) -> bool:
	var definition := AbilityRules.by_id(id)
	if definition.is_empty() or not fits_carried_gear(definition):
		return false
	var rank := ability_level(id)
	return (AbilityRules.is_unlockable(id) or (rank > 0 and not AbilityRules.CONSUMABLE_IDS.has(id))) \
		and rank < AbilityRules.MAX_PROC_LEVEL


## Includes the implicit starter even before the first paid rank.
func trainable_abilities() -> Array[String]:
	var ids: Array[String] = []
	for id in AbilityRules.catalog_ids():
		if ability_level(id) > 0 and can_gain_ability(id):
			ids.append(id)
	return ids


func _earned_ranks(id: String) -> int:
	return int(ability_levels.get(id, 0)) - int(_included_starters.has(id))


func upgrade_rarity(kind: String, id: String) -> String:
	if kind == "mod": return Mods.rarity_of(id)
	if not ability_tiers.has(id): return Mods.RARITY_COMMON
	return ability_tiers[id].get(_earned_ranks(id), Mods.RARITY_COMMON)


func gain_ability(id: String, tier: String = Mods.RARITY_COMMON) -> bool:
	if not can_gain_ability(id):
		return false
	ability_levels[id] = ability_level(id) + 1
	if _free_rank(id) > 0:
		_included_starters[id] = true
	if tier != Mods.RARITY_COMMON:
		ability_tiers.get_or_add(id, {})[_earned_ranks(id)] = tier
	apply_stats()
	return true


func inventory_snapshot() -> Dictionary:
	return {
		"gear": {"weapon_id": weapon_id, "throw_charges": skill_charges.x, "skill_f_charges": skill_charges.y,
			"armor": armor.duplicate(true), "packed_armor": packed_armor.duplicate(true)},
		"upgrades": {"ability_levels": ability_levels.duplicate(), "included_starters": _included_starters.duplicate(),
			"ability_tiers": ability_tiers.duplicate(true), "stacks": engine.stacks.duplicate()},
		"state": {"kills": kills, "islands": islands, "rate_window": _rate_window,
			"damage_window": _damage_window, "pool_debt": _pool_debt},
	}


func restore_inventory(snapshot: Dictionary) -> bool:
	var gear: Dictionary = snapshot.gear
	var upgrades: Dictionary = snapshot.upgrades
	var state: Dictionary = snapshot.get("state", {})
	var main := str(gear.weapon_id)
	var changed := main != weapon_id
	set_weapon(main)
	var cap := int(_profile.get("throw_charges", 0))
	skill_charges = Vector2i(clampi(int(gear.throw_charges), 0, cap), clampi(int(gear.get("skill_f_charges", cap)), 0, cap))
	var packed: Dictionary = gear.packed_armor
	if packed != packed_armor:
		packed_armor = packed.duplicate(true)
	var worn: Dictionary = gear.armor
	if worn != armor:
		armor = worn.duplicate(true)
		engine.set_worn(armor)
		changed = true
	var levels: Dictionary = upgrades.ability_levels
	var levels_changed := levels != ability_levels
	if levels_changed:
		ability_levels = levels.duplicate()
		ability_levels.erase("ember_edge") # Now an Armory skill, not a learned technique.
		for id in ability_levels:
			ability_levels[id] = clampi(int(ability_levels[id]), 0, AbilityRules.MAX_PROC_LEVEL)
	var tiers: Dictionary = upgrades.get("ability_tiers", {})
	if tiers != ability_tiers:
		ability_tiers = tiers.duplicate(true)
		ability_tiers.erase("ember_edge")
	var starters_changed: bool = _included_starters != upgrades.included_starters
	if starters_changed:
		_included_starters = upgrades.included_starters.duplicate()
	if levels_changed or starters_changed:
		# Free ranks are implicit. An old save can have just the included
		# starter point, which must not qualify as an earned technique.
		for id in upgrades.included_starters:
			if int(ability_levels.get(id, 0)) <= 1:
				ability_levels.erase(id)
				_included_starters.erase(id)
	var state_changed := false
	if not state.is_empty():
		var next_kills := int(state.get("kills", kills))
		var next_islands := int(state.get("islands", islands))
		var next_debt := float(state.get("pool_debt", _pool_debt))
		if next_kills != kills or next_islands != islands or absf(next_debt - _pool_debt) > 0.001:
			state_changed = true
		kills = next_kills
		islands = next_islands
		_pool_debt = next_debt
		_rate_window = maxf(0.0, float(state.get("rate_window", _rate_window)))
		_damage_window = maxf(0.0, float(state.get("damage_window", _damage_window)))
	var stacks_changed: bool = engine.replace_stacks(upgrades.stacks)
	# The caller dresses changed gear and refreshes once against the finished rig.
	if not changed and (stacks_changed or levels_changed or starters_changed or state_changed):
		apply_stats()
	return changed


func unbind() -> void:
	clear_extra_attacks()
	if engine != null:
		engine.clear_crescent()
	if body != null and is_instance_valid(body):
		body.roguelite = null
		body.roguelite_hold_downed = false
		body.max_health = _base_max_health
		body.health = minf(float(body.health), _base_max_health)
		body.refresh_stamina_limit()
		if is_instance_valid(body.rig):
			if body.rig.loadout_changed.is_connected(clear_extra_attacks):
				body.rig.loadout_changed.disconnect(clear_extra_attacks)
			body.rig.run_rate_scale = 1.0
			body.rig.run_spell_rate_scale = 1.0
			body.rig.run_off_rate_scale = 1.0
			body.rig.run_compact_rate = 1.0
			body.rig.bow_draw_scale = 1.0
			body.rig.bow_no_nock = false
		body = null
	director = null


func _physics_process(delta: float) -> void:
	if body == null or not is_instance_valid(body):
		clear_extra_attacks()
		return
	if body.get("floor_pending") == true:
		return
	if director != null and director.is_client():
		_damage_window = maxf(0.0, _damage_window - delta)
		_rate_window = maxf(0.0, _rate_window - delta)
		_apply_rate()
		extra_attacks.advance(self, delta)
		return
	if engine != null:
		engine.advance(delta)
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
	extra_attacks.advance(self, delta)
	_apply_standing_drain(delta)
	_apply_regen(delta)
	_tick_effects(delta)


func queue_extra_attacks(count: int) -> void:
	extra_attacks.enqueue(self, count)


func clear_extra_attacks() -> void:
	extra_attacks.clear(self)


## Both primary attacks and triggered actions use the equipped weapon's rate.
func _apply_rate() -> void:
	var rig = body.get("rig")
	if rig == null or not is_instance_valid(rig):
		return
	var profile := active_profile()
	var melee: bool = profile.get("weapon_class") in [Weapons.MELEE, Weapons.STAFF]
	rig.run_compact_rate = engine.stat("compact_rate_factor")
	var scale: float = engine.melee_attack_scale() if melee else engine.attack_scale()
	var timed_rate := timed_rate_multiplier()
	var common_rate: float = scale * timed_rate
	var want: float = common_rate * float(profile.get("attack_mult", 1.0))
	rig.run_spell_rate_scale = engine.attack_scale() * timed_rate * float(profile.get("attack_mult", 1.0))
	if absf(float(rig.run_rate_scale) - want) > 0.0001:
		rig.run_rate_scale = want
	if rig.weapon == "dual":
		rig.run_off_rate_scale = common_rate * float(_melee_profile("left").get("attack_mult", 1.0))
	if profile.get("item_kind") == "bow":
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
	var base: float = dps * step * (1.0 + engine.stat("dot_damage_mult"))
	var radius: float = engine.stat("aura_radius")
	var at: Vector3 = (body as Node3D).global_position
	for mob in director.live_mobs():
		if not is_instance_valid(mob) or not (mob is Node3D):
			continue
		if (mob as Node3D).global_position.distance_to(at) > radius:
			continue
		if mob.has_method("take_damage"):
			var tick := base * Elements.multiplier(mob, Elements.NATURE, body)
			mob.take_damage(tick, int(body.get("slot")), false)
			if mob.get("alive") == false: proc_hit(mob, true, tick)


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
			var amount := tick * Elements.exposure(target, Elements.PHYSICAL)
			target.take_damage(amount, int(entry.get("source", -1)), false)
			if target.get("alive") == false: proc_hit(target, true, amount)
		entry["left"] = left - tick
		if float(entry["left"]) > 0.0001:
			keep.append(entry)
	_wounds = keep


# --- the numbers -----------------------------------------------------------

## Refreshing gear must preserve the run's current health pool.
func health_pool() -> float:
	if engine == null:
		return _base_max_health
	return maxf(MIN_POOL, _base_max_health * engine.health_factor()
		+ engine.stat("max_hp_flat") - _pool_debt)


func apply_stats() -> void:
	if engine == null:
		return
	var primary := _primary()
	for id in ability_levels:
		var paid := _earned_ranks(id)
		if id == primary and paid < AbilityRules.MAX_PROC_LEVEL:
			_included_starters[id] = true
			ability_levels[id] = paid + 1
		else:
			_included_starters.erase(id)
			ability_levels[id] = paid
	engine.set_carrier(_kit_tags())
	if not is_instance_valid(body):
		return
	var pool := health_pool()
	if absf(float(body.max_health) - pool) > 0.01:
		body.max_health = pool
		body.health = minf(float(body.health), pool)
	body.refresh_stamina_limit()
	_apply_rate()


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
	var gear := 0.0
	if _planted():
		add += engine.stat("damage_planted_mult")
	else:
		gear += engine.stat("damage_moving")
	if hp < pool * 0.5:
		gear += engine.stat("damage_wounded")
	var fresh: float = engine.stat("damage_fresh")
	if fresh > 0.0 and body.stamina >= body.max_stamina * 0.75:
		gear += fresh
	# Keep open-ended upgrade counters on their curve. Limited gear slots
	# contribute the exact conditional percentage printed on the piece.
	return 1.0 + EngineScript.soft_bonus(add, 1.0) + gear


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


## Roll and slide tuning reads the engine's cached aggregate each frame.
## Treat it as read-only; returning it directly avoids a per-frame copy.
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
	amount *= (1.0 + engine.stat("dot_damage_mult")) / Elements.exposure(target, Elements.PHYSICAL)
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
	var tags := _kit_tags()
	if engine == null:
		return tags
	engine.set_carrier(tags)
	return tags


func _kit_tags() -> Array[String]:
	var main := _main_row()
	var family := AbilityRules.starter_family_for_item(main)
	var out: Array[String] = ["any"]
	var has_shield := AbilityRules.gear_fits_family(AbilityRules.TYPE_SHIELD, main, _off_row())
	if family.is_empty() and not has_shield:
		return out
	if not family.is_empty():
		out.append(family)
	if family in ["sword", "two_hand", "dagger"]:
		out.append("melee")
	elif family in ["bow", "staff"]:
		out.append("projectile")
	if family == "staff":
		out.append("two_hand")
		out.append("melee")
	if family == "bow" and int(main.get("index", 0)) < 3:
		out.append("string_bow")
	if has_shield:
		out.append("shield")
	var primary := _primary()
	if not primary.is_empty():
		_add_effect_tags(out, primary)
	for id in ability_levels:
		if fits_carried_gear(AbilityRules.by_id(str(id))):
			_add_effect_tags(out, str(id))
	return out


static func _add_effect_tags(tags: Array[String], id: String) -> void:
	var definition := AbilityRules.by_id(id)
	var traits := Traits.of(definition)
	if traits & Traits.Trait.DAMAGE and not tags.has("attack_proc"):
		tags.append("attack_proc")
	if traits & Traits.Trait.CLEAVE:
		if not tags.has("sweep"):
			tags.append("sweep")
		var scope := "sweep:" + _effect_family(AbilityRules.type_of(definition), definition)
		if not tags.has(scope):
			tags.append(scope)
	if traits & Traits.Trait.RADIUS and not tags.has("spell_radius"):
		tags.append("spell_radius")
	if AbilityRules.type_of(definition) == "shield" and not tags.has("shield_proc"):
		tags.append("shield_proc")


## A different weapon can make the next flat saving useful again. Keep the
## owned ranks intact, but don't offer a dead rank while this kit casts free.
func mod_at_cap(id: String) -> bool:
	return engine.stacks_of(id) >= Mods.max_stacks(id) or (id == "efficient_skill" \
		and is_instance_valid(body) and body.rig.weapon != "none" and Combat.skill_stamina(body) <= 0.0)


## Every row this body cannot take again: the ones already at their ceiling. A
## promise asks for this before it is made, so the chest it stands can still fill
## this body's hand.
func maxed_mods() -> Array[String]:
	var out: Array[String] = []
	if engine == null:
		return out
	for id in engine.stacks:
		if mod_at_cap(id):
			out.append(str(id))
	return out


## Up to `count` legal cards from the promised category and tier. Exhaustion or
## a gear change can leave fewer choices, including none; never fill the hand
## from an unrelated shelf. Big Chests and Hoarder adjust the requested count.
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
	var tags := carrier_tags()
	if not Mods.row_fits_carrier(mod_id, tags):
		return {"ok": false, "message": "%s does not fit this body's hands." % Mods.name_of(mod_id)}
	if mod_at_cap(mod_id):
		return {"ok": false, "message": "%s is already at its ceiling." % Mods.name_of(mod_id)}
	if not engine.add_mod(mod_id):
		return {"ok": false, "message": "That mod will not take."}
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


## The director supplies a unique id only for newly rolled loot. Picking it up
## again moves the same piece, with the same stat roll.
func pack_armor(piece: Dictionary) -> bool:
	var uid := str(piece.get("uid", ""))
	var slot := str(piece.get("slot", ""))
	if uid.is_empty() or not GearStats.BASE.has(slot) or packed_armor.has(uid) \
			or State.ITEMS.get(piece.item_id, {}).get("slot") != slot \
			or str(armor_piece(slot).get("uid", "")) == uid:
		return false
	packed_armor[uid] = piece
	return true


func equip_packed(uid: String, keep_displaced: bool = true) -> bool:
	var piece: Dictionary = packed_armor.get(uid, {})
	if piece.is_empty():
		return false
	var slot := str(piece.slot)
	var displaced := armor_piece(slot)
	packed_armor.erase(uid)
	if keep_displaced and not displaced.is_empty():
		packed_armor[displaced.uid] = displaced
	armor[slot] = piece
	engine.set_worn(armor)
	return true


func remove_worn(slot: String, expected: String, pack: bool) -> Dictionary:
	var piece := armor_piece(slot)
	if expected.is_empty() or str(piece.get("uid", "")) != expected:
		return {}
	armor.erase(slot)
	if pack:
		packed_armor[expected] = piece
	engine.set_worn(armor)
	return piece


func can_drop_upgrade(kind: String, key: String) -> bool:
	if kind == "ability":
		return _earned_ranks(key) > 0
	return kind == "mod" and engine != null and engine.stacks_of(key) > 0 \
		and Mods.rarity_of(key) != Mods.RARITY_GREED


func drop_upgrade(kind: String, key: String) -> bool:
	if not can_drop_upgrade(kind, key):
		return false
	if kind == "ability":
		var paid := _earned_ranks(key) - 1
		if ability_tiers.has(key):
			ability_tiers[key].erase(paid + 1)
			if ability_tiers[key].is_empty(): ability_tiers.erase(key)
		_included_starters.erase(key)
		if paid == 0:
			ability_levels.erase(key)
		else:
			ability_levels[key] = paid
	else:
		engine.remove_acquired(key)
	apply_stats()
	return true


# --- hooks called by the body and the world --------------------------------

## A shield bash uses shield bonuses even when the equipped primary is a sword.
func melee_family(hand: String = "right") -> String:
	var runner = _active_runner()
	if runner != null:
		var definition: Dictionary = runner.active_definition
		if AbilityRules.is_melee(definition):
			return _effect_family(AbilityRules.type_of(definition), definition)
	var item: Dictionary = _off_row() if hand == "left" else State.ITEMS.get(weapon_id, {})
	var family := AbilityRules.starter_family_for_item(item)
	return "two_hand" if family == "staff" else family if not family.is_empty() else "unarmed"


## A cord can be worn with any kit. Its Three Strike cuts are generic melee,
## never sword or staff hits because that happened to be the occupied hand.
static func _effect_family(family: String, definition: Dictionary) -> String:
	if family == "any" and AbilityRules.is_melee(definition):
		return "melee"
	return family


func ability_damage_multiplier(family: String) -> float:
	if engine == null or not _supports_modifier("skill_power"):
		return 1.0
	var runner = _active_runner()
	var contact := 1.0
	if runner != null:
		var definition: Dictionary = runner.active_definition
		family = _effect_family(family, definition)
		# These cuts pass through on_hit, which pays the withheld share as a
		# wound. Never pay full contact AND the same deferred damage again.
		if AbilityRules.is_melee(definition):
			contact *= (1.0 - engine.stat("melee_delay_share")) * conditional_multiplier() \
				* timed_damage_multiplier() * float(_profile.get("damage_mult", 1.0))
	return maxf(0.0, 1.0 + engine.stat_for(family, "skill_power")) * contact


func ability_recast_roll(family: String) -> bool:
	return engine != null and engine.chance_for(family, "ability_recast_chance")



func _active_runner():
	if is_instance_valid(cue_runner):
		return cue_runner
	var runner = body.get("ability") if is_instance_valid(body) else null
	return runner if is_instance_valid(runner) and runner.active else null


func _supports_modifier(key: String) -> bool:
	var runner = _active_runner()
	return runner == null or Traits.supports(runner.active_definition, key)


## The scene asks for extras on every cue of a barrage, double cut or wave.
## Later beats still pay their own pattern, never another upgrade budget.
func _first_effect() -> bool:
	var runner = _active_runner()
	return runner == null or runner.is_first_cue()


func ability_cleave(family: String) -> int:
	if engine == null or not _supports_modifier("ability_cleave"):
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
	# Each real activation owns one opening-strike (or shared travel-lane)
	# budget, whether the attack came from input or an earned bonus.
	return int(engine.stat_for(family, "ability_cleave"))


func ability_bounces(family: String) -> int:
	return maxi(0, int(round(engine.stat_for(family, "projectile_bounce")))) \
		if engine != null and _supports_modifier("projectile_bounce") else 0


func ability_pierce(family: String) -> int:
	return maxi(0, int(round(engine.stat_for(family, "ability_pierce")))) \
		if engine != null and _supports_modifier("ability_pierce") else 0


func ability_homing(family: String) -> float:
	return engine.stat_for(family, "arrow_homing") if engine != null and _supports_modifier("arrow_homing") else 0.0


func ability_speed_scale(family: String) -> float:
	if engine == null or not _supports_modifier("ability_speed_mult"):
		return 1.0
	return maxf(0.2, 1.0 + engine.stat_for(family, "ability_speed_mult"))


func ability_radius(family: String) -> float:
	if engine == null or not _supports_modifier("ability_radius"):
		return 0.0
	var bonus: float = engine.stat_for(family, "ability_radius")
	var runner = _active_runner()
	if runner == null or bonus <= 0.0:
		return bonus
	# Only widen an existing blast or beam, by at most half its native width.
	var effect: Dictionary = runner.active_definition.get("effect", {})
	return EngineScript.soft_bonus(bonus, 0.5 * float(effect.get("radius", 0.0)))


func ability_spiral(family: String) -> bool:
	return engine != null and _supports_modifier("bow_spiral") and engine.stat_for(family, "bow_spiral") > 0.0


func ability_arrow_split(family: String) -> int:
	return maxi(0, int(round(engine.stat_for(family, "arrow_split")))) \
		if engine != null and _supports_modifier("arrow_split") and _first_effect() else 0


func roll_extra_arrow(family: String) -> void:
	if engine != null and _supports_modifier("extra_arrow_chance") and _first_effect() and engine.chance_for(family, "extra_arrow_chance"):
		queue_extra_attacks(1)


func spell_damage_multiplier() -> float:
	if engine == null:
		return 1.0
	return maxf(0.0, 1.0 + engine.stat_for("staff", "spell_damage_mult"))


func spell_cast_scale() -> float:
	return 1.0 + engine.stat_for("staff", "spell_cast_mult") if engine != null else 1.0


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
func fire_plan(origin: Vector3, direction: Vector3, damage_only := false) -> Dictionary:
	if engine == null:
		return {}
	# A regular draw uses arrow bonuses, not ability-only power.
	var arrow_power: float = engine.stat_for("bow", "arrow_damage_mult")
	var plan: Dictionary = engine.on_weapon_fire(active_profile(), origin, direction, arrow_power, damage_only)
	plan["damage_scale"] = float(plan.get("damage_scale", 1.0)) \
		* conditional_multiplier() * timed_damage_multiplier()
	if damage_only: return plan
	var base_shots := maxi(1, int(plan.get("shots", 1)))
	var arrow_split := int(engine.stat_for("bow", "arrow_split"))
	if engine.chance_for("bow", "extra_arrow_chance"):
		queue_extra_attacks(1)
	plan["split_shots"] = base_shots - 1
	plan["arrow_split"] = arrow_split
	plan["shots"] = base_shots + arrow_split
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
func melee_swing(forward: Vector3, hand := "right", damage_only := false) -> Dictionary:
	if engine == null:
		return {"crit": false, "damage_scale": 1.0}
	var profile := _melee_profile(hand)
	var out: Dictionary = engine.on_melee_swing(profile, forward, damage_only)
	out["damage_scale"] = float(out.get("damage_scale", 1.0)) \
		* conditional_multiplier() * timed_damage_multiplier() * float(profile.get("damage_mult", 1.0))
	if damage_only: return out
	# While Crescent Wave is empowered by a landed hit, its crescents leave on
	# committed swings rather than waiting for another contact behind the blade.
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
	# adds to it, never scales it. Keep the first 35 points whole; subsequent
	# weapon power (including buffs) approaches +200% in total.
	var penalty: float = engine.stat("damage_penalty")
	var power: float = engine.stat("damage_mult") - penalty \
		+ (conditional_multiplier() - 1.0) + (timed_damage_multiplier() - 1.0)
	var weapon_bonus := minf(power, 0.35) + EngineScript.soft_bonus(power - 0.35, 1.65)
	var mult := maxf(0.0, ability_damage_multiplier(family) + weapon_bonus + penalty)
	return {
		# Price the compact after the soft cap: half damage is half of the
		# bolt that would have left this particular staff, even on a late floor.
		"damage": base_damage * mult * float(rolled.get("mult", 1.0)) * engine.stat("compact_damage_factor") * float(_profile.get("damage_mult", 1.0)),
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
func hit_hook(profile: Dictionary = {}, element := Elements.PHYSICAL,
		poison_total := 0.0, seconds := Elements.LIFE, wound_share := 0.0, kind := "ranged") -> Callable:
	var resolved := profile if not profile.is_empty() else active_profile()
	# Still the same missile after a gate, but no longer this floor's attack.
	if not is_instance_valid(director) or director.is_client():
		return Callable()
	var field: int = director._floor_serial
	return func(target, at: Vector3, paid: float, crit: bool, proc: float, fire_share := 0.0):
		projectile_hit(target, at, paid, crit, proc, resolved, field, element, poison_total, seconds, wound_share, kind, fire_share)


## A ranged projectile landed. Called from the arrow's own damage frame on the
## authority only.
func projectile_hit(target, at: Vector3, damage: float, crit: bool, proc: float,
		profile: Dictionary, field: int, element: String, poison_total: float, seconds: float,
		wound_share: float, kind: String, fire_share := 0.0) -> void:
	if not is_instance_valid(director) or field != director._floor_serial:
		return
	_landed({"kind": kind, "target": target, "position": at, "damage": damage,
		"crit": crit, "proc": proc, "profile": profile, "event": Traits.Hit.PROJECTILE,
		"element": element, "poison_total": poison_total, "seconds": seconds, "wound_share": wound_share,
		"fire_share": fire_share})


## A skill may have dozens of overlapping contacts. Status and kill credit
## belong to the paid hit, not a new weapon attack or Reflex activation.
func skill_hit(target: Node3D, damage: float, element: String, crit: bool, serrated: bool) -> void:
	if crit: DamageNumbers.critical(target)
	if target.alive:
		director.elements.apply(target, element, damage, body.slot, self)
		if serrated: director.elements.apply(target, Elements.PHYSICAL, damage, body.slot, self)
		apply_skill_coatings(target, damage)
	elif not target.has_meta(&"admin_practice"):
		proc_hit(target, true, damage)


## The shockwave delivers coatings and kill credit, never another on-hit roll.
func throw_splash(target, died: bool, damage: float, field: int) -> void:
	if not is_instance_valid(director) or field != director._floor_serial:
		return
	if died:
		proc_hit(target, true, damage)
	elif director.fortune_field(self, target) >= 0:
		apply_skill_coatings(target, damage)


func apply_skill_coatings(target, damage: float) -> void:
	for key: String in THROW_COATINGS:
		var count := int(engine.stat(key))
		if count == 0: continue
		var element: String = THROW_COATINGS[key]
		var dose: float = damage * (1.0 + engine.stat(element + "_damage_mult"))
		for i in count:
			director.elements.apply(target, element, dose, body.slot, self)


## A melee blow landed. Called by `WarbandBody.note_attack_landed`, which the
## shared `Combat` resolver already calls for every cut, cleave and skill arc.
func melee_hit(target, hand: String, damage: float, crit: bool, event: int,
		element := Elements.PHYSICAL, fire_share := 0.0) -> void:
	if not is_instance_valid(target) or not is_instance_valid(director) or director.is_client():
		return
	var family := melee_family(hand)
	var profile := _melee_profile(hand)
	var ctx := {"kind": "melee", "target": target,
		"position": target.global_position if target is Node3D else Vector3.ZERO,
		"damage": damage, "crit": crit, "hand": hand,
		"element": element, "fire_share": fire_share,
		"family": family,
		"proc": float(profile.get("proc", 1.0)) * proc_multiplier(),
		"profile": profile, "event": event}
	_landed(ctx)


func _landed(ctx: Dictionary) -> void:
	var target = ctx.target
	if engine == null or ctx.damage <= 0.0 or not is_instance_valid(target) or director.is_client():
		return
	var practice: bool = target.has_meta(&"admin_practice")
	if not practice and director.fortune_field(self, target, true) < 0:
		return
	if ctx.event != Traits.Hit.PROC and target.alive:
		var fire: float = ctx.damage * float(ctx.get("fire_share", 0.0))
		var poison := float(ctx.get("poison_total", 0.0))
		if poison > 0.0: poison *= 1.0 + engine.stat("nature_damage_mult")
		director.elements.apply(target, ctx.element, ctx.damage - fire, body.slot, self, poison, float(ctx.get("seconds", Elements.LIFE)))
		if fire > 0.0: director.elements.apply(target, Elements.FIRE, fire, body.slot, self)
		if ctx.kind == "throw": apply_skill_coatings(target, ctx.damage)
	if practice: return # Training grants neither on-hit rewards nor kills.
	if bool(ctx.get("crit", false)):
		DamageNumbers.critical(target)
	# Credit only the paid contact that actually killed this body. Synchronous
	# secondary effects may own a different kill; queued attacks land later.
	var died: bool = not target.alive
	var triggers := Traits.triggers(int(ctx.event))
	ctx["fortune_direct"] = not died and (triggers & Traits.Trigger.FORTUNE) != 0 and not is_downed()
	if triggers & Traits.Trigger.ON_HIT:
		_execute(engine.on_hit(ctx))
	if triggers & Traits.Trigger.MELEE_HIT and engine.stat("melee_throw_chance") > 0.0:
		_try_melee_throw(target)
	if died and triggers & Traits.Trigger.KILL:
		_kill(ctx)


func _try_melee_throw(struck: Node3D) -> void:
	if is_downed(): return
	# One roll and one cost per hit. Prefer the first slot while both are ready.
	var secondary: bool = not body.combat.can_trigger_throw()
	if (secondary and not body.combat.can_trigger_throw(true)) or not engine.chance_roll("melee_throw_chance"):
		return
	var enemy: Node3D = director.reflex_throw_target(body.global_position, struck)
	if enemy != null:
		var aim: Vector3 = enemy.get_aim_position() if enemy.has_method("get_aim_position") else enemy.global_position + Vector3.UP
		body.combat.trigger_throw(aim, secondary)


## A proc's own blow landed. It never rolls another proc, by construction: the
## fan-out is one deep.
func proc_hit(target, died: bool, damage: float) -> void:
	if died and is_instance_valid(director):
		_landed({"kind": "proc", "target": target, "event": Traits.Hit.PROC,
			"position": target.global_position if target is Node3D else Vector3.ZERO,
			"damage": damage, "proc": 0.0})


func _kill(ctx: Dictionary) -> void:
	var target = ctx.target
	if not is_instance_valid(target) or target.get("alive") != false or target.has_meta(&"run_kill_booked"):
		return
	if "last_hitter" in target and int(target.last_hitter) != int(body.slot):
		return
	target.set_meta(&"run_kill_booked", true)
	kills += 1
	if not is_downed():
		# The engine includes worn rolls and perks; only the off-hand focus
		# contributes a kill refund through the rig.
		var refund: float = engine.stat("stamina_on_kill") + float(body.trinket_stats.get("stamina_on_kill", 0.0))
		if refund > 0.0:
			body.stamina = minf(float(body.max_stamina), float(body.stamina) + refund)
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
		if request.get("kind") == "extra_attack":
			queue_extra_attacks(int(request.count))
		else:
			if request.get("kind") == "whirlwind" and is_instance_valid(body):
				body.rig.show_staff_whirlwind()
			director.execute_effect(self, request)
