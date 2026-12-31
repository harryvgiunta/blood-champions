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
const ItemBases = preload("res://scripts/roguelite/item_bases.gd")
const LecternTree = preload("res://scripts/roguelite/lectern_tree.gd")
const ItemPassives = preload("res://scripts/item_passives.gd")
const State = preload("res://scripts/player_state.gd")
const Traits = preload("res://scripts/attack_traits.gd")
const DamageNumbers = preload("res://scripts/damage_numbers.gd")
const Elements = preload("res://scripts/elements.gd")
const SkillRunner = preload("res://scripts/skills/skill_runner.gd")
const SkillRules = preload("res://scripts/skills/skill_rules.gd")
const Meatball = preload("res://scripts/skills/screaming_meatball.gd")
const Warthog = preload("res://scripts/skills/warthog_recoil.gd")
const SpectralOrbit = preload("res://scripts/skills/spectral_orbit.gd")
const TemporalAfterimage = preload("res://scripts/skills/temporal_afterimage.gd")
const OssuaryChains = preload("res://scripts/skills/ossuary_chains.gd")
const MaceKnockback = preload("res://scripts/skills/mace_knockback.gd")
const ProcFx = preload("res://scripts/roguelite/proc_fx.gd")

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
## Overheat (upgrade after Ember Edge): +5% attack speed per attack while Ember
## Edge is active (20s/stack), starting at 5 max stacks (+2/level, 10 ranks).
## Reaching max stacks detonates for 10% self max HP and huge AoE fire damage.
const OVERHEAT_ATK_PER_STACK := 0.03
const OVERHEAT_STACK_DURATION := 20.0
const OVERHEAT_BASE_MAX_STACKS := 5
const OVERHEAT_STACKS_PER_LEVEL := 2
const OVERHEAT_SELF_HP_FRAC := 0.10
const OVERHEAT_BASE_RADIUS := 8.5
## "The Liar" Legendary Dagger — Uncapped Blade Growth:
## Every consecutive hit adds +1.5% weapon length, +1.5% bleed, and +1.5% cleave force
## for the rest of the wave (no cap).
const LIAR_GROWTH_PER_HIT := 0.015
## Starting gold price of a Skill Point from the Peddler; doubles with every buy.
const PEDDLER_SP_BASE_PRICE := 100

var body = null
var director = null
var peer_id := 1
var player_id := -1
var engine
var weapon_id := ""
var off_weapon_id := ""
var _roster_main_id := ""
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
## Rolled PoE-style weapon piece (local + global + skill implicit/bonus mods).
var weapon_piece: Dictionary = {}
## Optional second 1H weapon piece worn in the off-hand when Dual Wield is unlocked.
var off_weapon_piece: Dictionary = {}
## Display name of the previous 1H weapon automatically shifted into Off Hand on the last equip.
var last_equip_moved_to_offhand := ""
## Lectern passive & active skill ranks unlocked via Skill Chests / Skill Points: node_id -> rank.
var lectern_ranks: Dictionary = {}
## Skill Points earned from clearing floors / Skill Chests / Peddler purchases
## (bonus SP also comes live from worn Gear).
var skill_points_earned: int = 0
## Number of Skill Points bought from the Peddler this run (price = 100 * 2^bought).
var skill_points_bought: int = 0
## Practice Attunement bias direction per practice (-1 suppress, 0 neutral, +1 favor).
var practice_bias: Dictionary = {}
## Per-hotkey remaining cooldowns (seconds): slot_key ("rmb","f","g","1".."4") -> left.
var slot_cooldowns: Dictionary = {}
## Short internal cooldowns (seconds) per triggered proc skill so multi-hit bursts stay clean.
var _trigger_cd: Dictionary = {}
## Skills auto-bound onto empty hotkeys from equipped gear (`+N to [Skill]` / `grants`).
var _auto_bound_gear_skills: Dictionary = {}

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
## Remaining seconds for each active Overheat stack (each lasts 20s).
var _overheat_timers: Array[float] = []
var _liar_hits := {"right": 0, "left": 0}
## A deferred melee wound: `{target, left, total, source}` per hit.
var _wounds: Array = []
var extra_attacks := ExtraAttacks.new()
var warthog_dump := Warthog.MagDumpController.new()


func bind(owner_body, run_director, owner_peer: int, owner_player: int, main_weapon: String) -> void:
	body = owner_body
	director = run_director
	peer_id = maxi(1, owner_peer)
	player_id = owner_player
	name = "RoguelitePlayer%d" % peer_id
	_roster_main_id = main_weapon
	set_weapon(main_weapon)
	ensure_weapon_piece()
	if body != null:
		body.roguelite = self
		body.roguelite_hold_downed = true
		_base_max_health = body.max_health
		# Runs begin with no unearned active skills on F/G/1-4; staff RMB spells
		# come from the staff implicit and all other skills are unlocked at the Lectern.
		if director != null:
			body.skill_id = ""
			body.skill_f_id = ""
			if body.get("extra_skills") is Dictionary:
				body.extra_skills = {"rmb": "", "1": "", "2": "", "3": "", "4": ""}
			_sync_weapon_default_slots("")
	var seed_value := 0
	if director != null:
		seed_value = int(director.get("run_seed"))
	engine = EngineScript.new(seed_value, peer_id)
	engine.set_worn(worn_all())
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
	slot_cooldowns.erase("rmb")
	if engine != null:
		engine.set_worn(worn_all())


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
	var hotkeys := {}
	var sk_f := ""
	var sk_g := ""
	if is_instance_valid(body):
		if body.get("extra_skills") is Dictionary:
			hotkeys = (body.extra_skills as Dictionary).duplicate()
		sk_f = str(body.skill_id)
		sk_g = str(body.skill_f_id)
	return {
		"gear": {"weapon_id": weapon_id, "weapon_piece": weapon_piece.duplicate(true),
			"off_weapon_id": off_weapon_id, "off_weapon_piece": off_weapon_piece.duplicate(true),
			"throw_charges": skill_charges.x, "skill_f_charges": skill_charges.y,
			"armor": armor.duplicate(true), "packed_armor": packed_armor.duplicate(true)},
		"upgrades": {"ability_levels": ability_levels.duplicate(), "included_starters": _included_starters.duplicate(),
			"ability_tiers": ability_tiers.duplicate(true), "stacks": engine.stacks.duplicate(),
			"lectern_ranks": lectern_ranks.duplicate(), "skill_points_earned": skill_points_earned,
			"skill_points_bought": skill_points_bought,
			"practice_bias": practice_bias.duplicate()},
		"hotkeys": {"f": sk_f, "g": sk_g, "extra": hotkeys},
		"state": {"kills": kills, "islands": islands, "rate_window": _rate_window,
			"damage_window": _damage_window, "pool_debt": _pool_debt,
			"overheat_timers": _overheat_timers.duplicate()},
	}


func restore_inventory(snapshot: Dictionary) -> bool:
	var gear: Dictionary = snapshot.gear
	var upgrades: Dictionary = snapshot.upgrades
	var state: Dictionary = snapshot.get("state", {})
	var main := str(gear.weapon_id)
	var changed := main != weapon_id
	var piece_changed := false
	set_weapon(main)
	var cap := int(_profile.get("throw_charges", 0))
	skill_charges = Vector2i(clampi(int(gear.throw_charges), 0, cap), clampi(int(gear.get("skill_f_charges", cap)), 0, cap))
	var packed: Dictionary = gear.packed_armor
	if packed != packed_armor:
		packed_armor = packed.duplicate(true)
	var next_weapon_piece: Dictionary = gear.get("weapon_piece", {})
	if next_weapon_piece != weapon_piece:
		weapon_piece = next_weapon_piece.duplicate(true)
		piece_changed = true
	var next_off_id := str(gear.get("off_weapon_id", ""))
	if next_off_id != off_weapon_id:
		off_weapon_id = next_off_id if (is_one_hand_melee_id(next_off_id) or is_shield_id(next_off_id)) else ""
		changed = true
	var next_off_piece: Dictionary = gear.get("off_weapon_piece", {})
	if next_off_piece != off_weapon_piece:
		off_weapon_piece = next_off_piece.duplicate(true)
		piece_changed = true
	var worn: Dictionary = gear.armor
	if worn != armor:
		armor = worn.duplicate(true)
		changed = true
	var next_lectern: Dictionary = upgrades.get("lectern_ranks", {})
	var lectern_changed := next_lectern != lectern_ranks
	if lectern_changed:
		lectern_ranks = next_lectern.duplicate()
	var next_sp := int(upgrades.get("skill_points_earned", skill_points_earned))
	var sp_changed := next_sp != skill_points_earned
	skill_points_earned = next_sp
	var next_bought := maxi(0, int(upgrades.get("skill_points_bought", skill_points_bought)))
	if next_bought != skill_points_bought:
		skill_points_bought = next_bought
		sp_changed = true
	var next_bias: Dictionary = upgrades.get("practice_bias", practice_bias)
	var bias_changed := next_bias != practice_bias
	if bias_changed:
		practice_bias = next_bias.duplicate()
	if changed or piece_changed or lectern_changed or sp_changed:
		engine.set_lectern(LecternTree.stat_totals(lectern_ranks))
		engine.set_worn(worn_all())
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
		var oh_raw: Variant = state.get("overheat_timers")
		if oh_raw is Array:
			_overheat_timers.clear()
			for t_val in oh_raw:
				var rem := float(t_val)
				if rem > 0.0:
					_overheat_timers.append(rem)
	var hk: Variant = snapshot.get("hotkeys", {})
	if hk is Dictionary and not (hk as Dictionary).is_empty() and is_instance_valid(body):
		var hk_f := str(hk.get("f", ""))
		var hk_g := str(hk.get("g", ""))
		body.skill_id = hk_f
		body.skill_f_id = hk_g
		var extra: Variant = hk.get("extra", {})
		if extra is Dictionary and body.get("extra_skills") is Dictionary:
			for slot_key: String in extra:
				body.extra_skills[slot_key] = str(extra[slot_key])
	var stacks_changed: bool = engine.replace_stacks(upgrades.stacks)
	# The caller dresses changed gear and refreshes once against the finished rig.
	if not changed and (piece_changed or stacks_changed or levels_changed or starters_changed or state_changed or lectern_changed or sp_changed or bias_changed):
		apply_stats()
	return changed


func unbind() -> void:
	clear_extra_attacks()
	clear_meatball()
	warthog_dump.reset()
	if is_instance_valid(body):
		SpectralOrbit.clear(body)
		TemporalAfterimage.clear(body)
		OssuaryChains.clear(body)
		MaceKnockback.clear_all(body)
	reset_liar_growth()
	if engine != null:
		engine.clear_crescent()
	if body != null and is_instance_valid(body):
		body.roguelite = null
		body.roguelite_hold_downed = false
		if director != null:
			body.skill_id = ""
			body.skill_f_id = ""
			if body.combat != null:
				body.combat.throw_cooldown = 0.0
				body.combat.skill_f_cooldown = 0.0
		if body.get("extra_skills") is Dictionary:
			body.extra_skills = {"rmb": "", "1": "", "2": "", "3": "", "4": ""}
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
		_tick_overheat(delta)
		_tick_meatball(delta)
		_tick_slot_cooldowns(delta)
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
	_tick_overheat(delta)
	_tick_meatball(delta)
	_tick_slot_cooldowns(delta)
	_apply_rate()
	extra_attacks.advance(self, delta)
	warthog_dump.step(delta, body, self, director)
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
	var compact_rate: float = engine.stat("compact_rate_factor")
	rig.run_compact_rate = compact_rate
	var base_atk: float = engine.stat("attack_mult") + (engine.stat("melee_attack_mult") if melee else 0.0)
	var timed_add: float = timed_rate_multiplier() - 1.0
	var overheat_atk: float = overheat_attack_speed_bonus()
	var raw_rate: float = base_atk + timed_add + local_attack_speed()
	var common_rate: float = maxf(EngineScript.MIN_ATTACK_SCALE,
		(1.0 + EngineScript.diminish(raw_rate, 0.30, 0.45) + overheat_atk) * compact_rate)
	var want: float = common_rate * float(profile.get("attack_mult", 1.0)) * weapon_base_speed("right")
	var raw_spell_rate: float = engine.stat("attack_mult") + timed_add + local_attack_speed()
	rig.run_spell_rate_scale = maxf(EngineScript.MIN_ATTACK_SCALE,
		(1.0 + EngineScript.diminish(raw_spell_rate, 0.30, 0.45) + overheat_atk) * compact_rate) * float(profile.get("attack_mult", 1.0)) * weapon_base_speed("right")
	if absf(float(rig.run_rate_scale) - want) > 0.0001:
		rig.run_rate_scale = want
	if rig.weapon == "dual":
		var raw_off_rate: float = base_atk + timed_add + local_attack_speed("left")
		var off_rate: float = maxf(EngineScript.MIN_ATTACK_SCALE,
			(1.0 + EngineScript.diminish(raw_off_rate, 0.30, 0.45) + overheat_atk) * compact_rate)
		rig.run_off_rate_scale = off_rate * float(_melee_profile("left").get("attack_mult", 1.0)) * weapon_base_speed("left")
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


## Regenerator + PoE standing-regen junk mod: mending during a live wave,
## suppressed entirely under Bloodthirst.
func _apply_regen(delta: float) -> void:
	if engine == null or body == null:
		return
	if engine.has_flag("bloodthirst"):
		return
	if director == null or not bool(director.get("wave_active")):
		return
	if not _flag(body, "alive", true) or _flag(body, "downed", false):
		return
	var total_rate := 0.0
	var rate: float = engine.stat("regen_hp_per_s")
	if rate > 0.0 and _level_clock <= engine.stat("regen_window"):
		total_rate += rate
	var stand: float = engine.stat("standing_regen")
	if stand > 0.0 and _planted():
		total_rate += stand
	if total_rate > 0.0:
		heal(total_rate * delta)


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
	engine.set_lectern(LecternTree.stat_totals(lectern_ranks))
	engine.set_carrier(_kit_tags())
	if not is_instance_valid(body):
		return
	var pool := health_pool()
	if absf(float(body.max_health) - pool) > 0.01:
		body.max_health = pool
		body.health = minf(float(body.health), pool)
	body.refresh_stamina_limit()
	if body.get("combat") != null:
		var trinket_stagger: float = 1.0
		if body.has_method("_sync_trinket_limits") and body.get("trinket_stats") is Dictionary:
			var TrinketStatsScript = load("res://scripts/trinket_stats.gd")
			if TrinketStatsScript != null:
				trinket_stagger = float(TrinketStatsScript.stagger_scale(body.trinket_stats))
		body.combat.stagger_scale = trinket_stagger * stagger_scale_multiplier()
	_sync_gear_granted_slots()
	OssuaryChains.trim_of(body, ossuary_chain_cap())
	if not hand_has_liar("right"):
		_liar_hits["right"] = 0
	if not hand_has_liar("left"):
		_liar_hits["left"] = 0
	_sync_liar_visual()
	_apply_rate()


func _tick_slot_cooldowns(delta: float) -> void:
	if not slot_cooldowns.is_empty():
		var done: Array[String] = []
		for key: String in slot_cooldowns:
			var left := maxf(0.0, float(slot_cooldowns[key]) - delta)
			if left <= 0.0:
				done.append(key)
			else:
				slot_cooldowns[key] = left
		for key: String in done:
			slot_cooldowns.erase(key)
	if not _trigger_cd.is_empty():
		var cd_done: Array[String] = []
		for key: String in _trigger_cd:
			var left := maxf(0.0, float(_trigger_cd[key]) - delta)
			if left <= 0.0:
				cd_done.append(key)
			else:
				_trigger_cd[key] = left
		for key: String in cd_done:
			_trigger_cd.erase(key)


static func is_one_hand_melee_id(id: String) -> bool:
	if id.is_empty() or not State.ITEMS.has(id) or not Weapons.has(id):
		return false
	return str((State.ITEMS[id] as Dictionary).get("category", "")) == "1h"


static func is_shield_id(id: String) -> bool:
	if id.is_empty() or not State.ITEMS.has(id):
		return false
	return str((State.ITEMS[id] as Dictionary).get("category", "")) == "shield"


func can_dual_wield() -> bool:
	if engine != null and engine.stat("dual_wield_unlock") > 0.0:
		return true
	return int(lectern_ranks.get("dual_wield", 0)) > 0


func has_shield_equipped() -> bool:
	return not off_weapon_id.is_empty() and is_shield_id(off_weapon_id) \
		and is_one_hand_melee_id(weapon_id)


func has_active_offhand() -> bool:
	if off_weapon_id.is_empty() or not is_one_hand_melee_id(weapon_id):
		return false
	if is_shield_id(off_weapon_id):
		return true
	return can_dual_wield() and is_one_hand_melee_id(off_weapon_id)


func shield_damage_bonus() -> float:
	if engine == null:
		return 0.0
	var wielding_shield: bool = (is_instance_valid(body) and is_instance_valid(body.rig) and bool(body.rig.shield_equipped)) \
		or has_shield_equipped()
	return float(engine.stat("shield_damage_mult")) if wielding_shield else 0.0


func worn_all() -> Dictionary:
	var out: Dictionary = armor.duplicate()
	if not weapon_piece.is_empty() and str(weapon_piece.get("item_id", "")) == weapon_id:
		out[GearStats.WEAPON_SLOT] = weapon_piece
	if has_active_offhand() and not off_weapon_piece.is_empty() \
			and str(off_weapon_piece.get("item_id", "")) == off_weapon_id:
		out["off"] = off_weapon_piece
	return out


func _weapon_piece_for_hand(hand: String) -> Dictionary:
	if hand == "left":
		if can_dual_wield() and not off_weapon_piece.is_empty() \
				and str(off_weapon_piece.get("item_id", "")) == off_weapon_id and is_one_hand_melee_id(off_weapon_id):
			return off_weapon_piece
		return {}
	if not weapon_piece.is_empty() and str(weapon_piece.get("item_id", "")) == weapon_id:
		return weapon_piece
	return {}


func local_phys_flat(hand := "right") -> float:
	var piece := _weapon_piece_for_hand(hand)
	if piece.is_empty():
		return 0.0
	return float(GearStats.local_stats(piece).get("local_phys_flat", 0.0))


func local_phys_pct(hand := "right") -> float:
	var piece := _weapon_piece_for_hand(hand)
	if piece.is_empty():
		return 0.0
	return float(GearStats.local_stats(piece).get("local_phys_pct", 0.0))


func local_attack_speed(hand := "right") -> float:
	var piece := _weapon_piece_for_hand(hand)
	if piece.is_empty():
		return 0.0
	return float(GearStats.local_stats(piece).get("local_attack_speed", 0.0))


func local_crit_chance(hand := "right") -> float:
	var piece := _weapon_piece_for_hand(hand)
	if piece.is_empty():
		return 0.0
	return float(GearStats.local_stats(piece).get("local_crit_chance", 0.0))


func weapon_base_damage(hand := "right") -> float:
	var piece := _weapon_piece_for_hand(hand)
	if not piece.is_empty():
		var bd := float(piece.get("base_damage", 0.0))
		if bd > 0.0:
			return bd
		var bid := str(piece.get("base_id", ""))
		if not bid.is_empty():
			var b := ItemBases.get_weapon(bid)
			if not b.is_empty():
				return float(b.get("base_damage", 0.0))
	var id := off_weapon_id if hand == "left" else weapon_id
	if not id.is_empty():
		var starter := ItemBases.starter_base_for(id)
		if not starter.is_empty():
			return float(starter.get("base_damage", 0.0))
	return 0.0


func weapon_base_speed(hand := "right") -> float:
	var piece := _weapon_piece_for_hand(hand)
	if not piece.is_empty():
		var bs := float(piece.get("base_speed", 0.0))
		if bs > 0.0:
			return bs
	return 1.0


func weapon_base_crit(hand := "right") -> float:
	var piece := _weapon_piece_for_hand(hand)
	if piece.is_empty() or bool(piece.get("starter", false)):
		return 0.0
	return maxf(0.0, float(piece.get("base_crit", 0.0)) - 0.05)


func stagger_scale_multiplier() -> float:
	if engine == null:
		return 1.0
	return maxf(0.25, 1.0 - clampf(float(engine.stat("stagger_resist")), 0.0, 0.75))


func _granted_skills() -> Dictionary:
	var granted := GearStats.granted_skills(worn_all())
	if not weapon_id.is_empty():
		var imp := LecternTree.weapon_implicit(weapon_id)
		if imp.has("grants") and imp.grants is Dictionary:
			for sk: String in imp.grants:
				granted[sk] = maxi(int(granted.get(sk, 0)), int(imp.grants[sk]))
	if has_active_offhand():
		var off_imp := LecternTree.weapon_implicit(off_weapon_id)
		if off_imp.has("grants") and off_imp.grants is Dictionary:
			for sk: String in off_imp.grants:
				granted[sk] = maxi(int(granted.get(sk, 0)), int(off_imp.grants[sk]))
	return granted


func _gear_skill_bonuses() -> Dictionary:
	return GearStats.skill_bonuses(worn_all())


func effective_skill_level(skill_id: String) -> int:
	var bonuses := _gear_skill_bonuses()
	# Fold engine `all_skills` (includes Lectern nodes like Polymath & Lich's Bargain) without double-counting gear.
	if engine != null:
		bonuses["all_skills"] = maxi(int(bonuses.get("all_skills", 0)), int(round(float(engine.stat("all_skills")))))
	return LecternTree.effective_skill_rank(skill_id, lectern_ranks, _granted_skills(), bonuses)


static func starter_weapon_uid(owner_peer: int, item_id: String) -> String:
	return "starter:%d:%s" % [maxi(1, owner_peer), item_id]


func ensure_weapon_piece() -> Dictionary:
	if not weapon_piece.is_empty() and str(weapon_piece.get("item_id", "")) == weapon_id:
		return weapon_piece
	if weapon_id.is_empty() or not State.ITEMS.has(weapon_id):
		return {}
	var starter := ItemBases.starter_base_for(weapon_id)
	var implicit := LecternTree.weapon_implicit(weapon_id)
	var imp_list: Array = []
	var imp_stats: Dictionary = {}
	if not starter.is_empty():
		for imp_raw in starter.get("implicits", []):
			if imp_raw is Dictionary:
				imp_list.append((imp_raw as Dictionary).duplicate())
				var ik := str((imp_raw as Dictionary).get("key", ""))
				imp_stats[ik] = float(imp_stats.get(ik, 0.0)) + float((imp_raw as Dictionary).get("val", 0.0))
	if not implicit.is_empty() and implicit.has("stats"):
		for ik: String in implicit.stats:
			if not imp_stats.has(ik):
				imp_stats[ik] = float(implicit.stats[ik])
				imp_list.append({"key": ik, "val": float(implicit.stats[ik])})
	var base_name := str(starter.get("name", State.ITEMS[weapon_id].name))
	var base_dmg := float(starter.get("base_damage", AbilityRules.ITEM_DAMAGE.get(weapon_id, 10.0)))
	var piece := {
		"uid": starter_weapon_uid(peer_id, weapon_id),
		"starter": true,
		"slot": GearStats.WEAPON_SLOT,
		"set": -1,
		"item_id": weapon_id,
		"base_id": str(starter.get("base_id", "")),
		"base_tier": int(starter.get("tier", 0)),
		"base_damage": base_dmg,
		"base_speed": float(starter.get("base_speed", 1.0)),
		"base_crit": float(starter.get("base_crit", 0.05)),
		"name": base_name,
		"base_name": base_name,
		"ilvl": 1,
		"level": 1,
		"tier": int(starter.get("tier", 0)),
		"rarity": GearStats.RARITY_NORMAL,
		"implicits": imp_list,
		"implicit_stats": imp_stats.duplicate(),
		"prefixes": [],
		"suffixes": [],
		"stats": imp_stats.duplicate(),
		"reforges": 0,
	}
	if not implicit.is_empty() and implicit.has("grants"):
		piece["grants"] = (implicit.grants as Dictionary).duplicate()
	elif not starter.is_empty() and starter.has("grants"):
		piece["grants"] = (starter.grants as Dictionary).duplicate()
	weapon_piece = piece
	if engine != null:
		engine.set_worn(worn_all())
	return weapon_piece


func refund_lectern_node(_node_id: String) -> Dictionary:
	return {"ok": false, "refund": 0, "message": "Skill tree choices are permanent for this run."}


func gear_skill_points() -> int:
	return 0


func total_skill_points() -> int:
	return skill_points_earned


func spent_skill_points() -> int:
	var spent := 0
	for id: String in lectern_ranks:
		spent += maxi(0, int(lectern_ranks[id]))
	return spent


func available_skill_points() -> int:
	return maxi(0, total_skill_points() - spent_skill_points())


func skill_point_debt() -> int:
	return 0


func grant_skill_points(amount: int) -> void:
	if amount > 0:
		skill_points_earned += amount


## Current Peddler price for +1 Skill Point: starts at 100g and doubles on every buy.
func peddler_sp_price() -> int:
	return PEDDLER_SP_BASE_PRICE * (1 << mini(maxi(0, skill_points_bought), 20))


func buy_peddler_skill_point() -> Dictionary:
	return {
		"ok": false,
		"sp": available_skill_points(),
		"bought": skill_points_bought,
		"next_price": peddler_sp_price(),
		"message": "Skill Points are only earned from floor chests (1 per floor).",
	}


func set_practice_bias(practice: String, dir: int) -> Dictionary:
	if not (practice in LecternTree.PRACTICE_BRANCHES):
		return {"ok": false, "message": "Unknown practice."}
	var att_id := "attune_" + practice
	if int(lectern_ranks.get(att_id, 0)) <= 0:
		return {"ok": false, "message": "Unlock %s first." % str(LecternTree.NODES.get(att_id, {}).get("name", att_id))}
	var clamped_dir := clampi(dir, -1, 1)
	practice_bias[practice] = clamped_dir
	var lbl := LecternTree.practice_bias_label(practice, lectern_ranks, practice_bias)
	return {"ok": true, "practice": practice, "dir": clamped_dir,
		"message": "%s set to %s." % [str(LecternTree.BRANCH_LABELS.get(practice, practice.to_upper())), lbl]}


func _apply_node_rank_gain(node_id: String, source_label: String = "unlocked") -> Dictionary:
	var cur := int(lectern_ranks.get(node_id, 0))
	lectern_ranks[node_id] = cur + 1
	var node: Dictionary = LecternTree.NODES[node_id]
	if cur == 0 and node.has("attune_practice"):
		var ap := str(node.attune_practice)
		if not practice_bias.has(ap):
			practice_bias[ap] = 1
	var went_to_spellbook := false
	if cur == 0 and str(node.get("kind", "")) == "skill" and is_instance_valid(body):
		var already_bound := false
		for slot_key in ["rmb", "f", "g", "1", "2", "3", "4"]:
			if body.skill_for_slot(slot_key) == node_id:
				already_bound = true
				break
		if not already_bound:
			var bound := false
			# A starter Gnarled Staff begins with no innate RMB spell — auto-bind the
			# player's first unlocked active skill onto RMB so right-click casts immediately.
			var slot_order: Array = ["rmb", "f", "g", "1", "2", "3", "4"] \
				if weapon_id.begins_with("staff_") and str(body.skill_for_slot("rmb")).is_empty() \
				else ["f", "g", "1", "2", "3", "4"]
			for slot_key in slot_order:
				if str(body.skill_for_slot(slot_key)).is_empty():
					body.bind_skill_slot(slot_key, node_id)
					bound = true
					break
			went_to_spellbook = not bound
	apply_stats()
	var msg := "%s rank %d %s." % [str(node.name), cur + 1, source_label]
	if went_to_spellbook:
		msg = "%s %s -> Spellbook (press U to organize hotbar)." % [str(node.name), source_label]
	return {"ok": true, "cost": 0, "sp_cost": 1, "rank": cur + 1, "id": node_id, "message": msg}


## Discover & unlock/upgrade a card offered by an end-of-level Skill Chest.
## Every floor's Skill Chest carries its own +1 SP reward (earning +1 & spending +1
## atomically) so unequipping +SP gear never blocks or softlocks future chests.
func discover_and_grant_node(node_id: String) -> Dictionary:
	var granted := _granted_skills()
	var bonuses := _gear_skill_bonuses()
	if not LecternTree.has_node(node_id):
		return {"ok": false, "message": "Unknown skill node."}
	var cur := int(lectern_ranks.get(node_id, 0))
	if cur >= int(LecternTree.NODES[node_id].max_rank):
		return {"ok": false, "message": "Already at maximum rank."}
	if cur == 0 and not LecternTree.can_buy(node_id, lectern_ranks, granted, bonuses):
		var missing := LecternTree.missing_prereqs(node_id, lectern_ranks, granted, bonuses)
		if not missing.is_empty():
			return {"ok": false, "message": "Requires: %s." % ", ".join(missing)}
		return {"ok": false, "message": "Already at maximum rank."}
	skill_points_earned += 1
	return _apply_node_rank_gain(node_id, "learned")


## Spend 1 Skill Point directly from the personal Tree Viewer on an ALREADY discovered,
## non-maxed node. Gold can never buy skill points and undiscovered nodes stay locked behind RNG.
func spend_skill_node(node_id: String) -> Dictionary:
	var granted := _granted_skills()
	var bonuses := _gear_skill_bonuses()
	if not LecternTree.has_node(node_id):
		return {"ok": false, "message": "Unknown skill node."}
	if not LecternTree.is_discovered(node_id, lectern_ranks, granted, bonuses):
		return {"ok": false, "message": "Unexplored node — discover it via an end-of-level Skill Chest."}
	if int(lectern_ranks.get(node_id, 0)) >= int(LecternTree.NODES[node_id].max_rank):
		return {"ok": false, "message": "Already at maximum rank."}
	if available_skill_points() < 1:
		return {"ok": false, "message": "No Skill Points left. Clear floors or buy SP from the Peddler."}
	return _apply_node_rank_gain(node_id, "ranked up")


func forge_upgrade_cost(piece: Dictionary) -> int:
	var base := GearStats.upgrade_cost(piece)
	if base < 0:
		return -1
	var disc := clampf(float(engine.stat("forge_discount")), 0.0, 0.65) if engine != null else 0.0
	return maxi(5, roundi(float(base) * (1.0 - disc)))


func forge_reforge_cost(piece: Dictionary) -> int:
	var floor_lv := int(director.level) if is_instance_valid(director) else 1
	var base := GearStats.reforge_cost(piece, floor_lv)
	if base < 0:
		return -1
	var disc := clampf(float(engine.stat("forge_discount")), 0.0, 0.65) if engine != null else 0.0
	return maxi(5, roundi(float(base) * (1.0 - disc)))


func resolve_craft_piece(target_key: String) -> Dictionary:
	var key := target_key if not target_key.is_empty() else "main"
	if key == "main":
		return ensure_weapon_piece()
	if key == "off":
		return off_weapon_piece if (not off_weapon_piece.is_empty() and not off_weapon_id.is_empty()) else {}
	if armor.has(key) and armor[key] is Dictionary:
		return armor[key] as Dictionary
	if packed_armor.has(key) and packed_armor[key] is Dictionary:
		return packed_armor[key] as Dictionary
	return {}


func _commit_craft_piece(target_key: String, piece: Dictionary) -> void:
	var key := target_key if not target_key.is_empty() else "main"
	if key == "main":
		weapon_piece = piece
	elif key == "off":
		off_weapon_piece = piece
	elif armor.has(key):
		armor[key] = piece
	elif packed_armor.has(key):
		packed_armor[key] = piece
	if engine != null:
		engine.set_worn(worn_all())
	apply_stats()


## Ordered list of worn & packed items eligible for inspection in the Peddler Forge tab.
func craft_targets() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var main_p := ensure_weapon_piece()
	if not main_p.is_empty():
		out.append({"key": "main", "label": "MAIN HAND", "slot": GearStats.WEAPON_SLOT, "worn": true, "piece": main_p})
	if not off_weapon_piece.is_empty() and not off_weapon_id.is_empty():
		out.append({"key": "off", "label": "OFF HAND", "slot": str(off_weapon_piece.get("slot", "off")), "worn": true, "piece": off_weapon_piece})
	for slot_key in ["head", "chest", "hands", "legs", "feet", "ring", "neck"]:
		var p := armor_piece(slot_key)
		if not p.is_empty():
			out.append({"key": slot_key, "label": slot_key.to_upper(), "slot": slot_key, "worn": true, "piece": p})
	var packed_uids: Array[String] = []
	for uid in packed_armor:
		packed_uids.append(str(uid))
	packed_uids.sort()
	for uid in packed_uids:
		var p: Dictionary = packed_armor[uid]
		out.append({"key": uid, "label": "PACK", "slot": str(p.get("slot", "")), "worn": false, "piece": p})
	return out


func upgrade_item_piece(target_key: String, available_gold: int) -> Dictionary:
	var piece := resolve_craft_piece(target_key)
	if piece.is_empty():
		return {"ok": false, "cost": 0, "message": "Select an item to upgrade."}
	if GearStats.is_unique_piece(piece):
		return {"ok": false, "cost": 0, "message": "Uniques cannot be upgraded."}
	if not GearStats.can_upgrade_piece(piece):
		return {"ok": false, "cost": 0, "message": "Already at max crafted tier (Rare · 6 mods)."}
	var cost := forge_upgrade_cost(piece)
	if cost < 0:
		return {"ok": false, "cost": 0, "message": "Cannot upgrade this item."}
	if available_gold < cost:
		return {"ok": false, "cost": cost, "message": "Upgrading costs %d gold." % cost}
	var updated := piece.duplicate(true)
	var up_res := GearStats.upgrade_tier(updated, engine.rng)
	if not bool(up_res.get("ok", false)):
		return {"ok": false, "cost": 0, "message": "Cannot upgrade this item."}
	_commit_craft_piece(target_key, updated)
	var next_r := GearStats.rarity_label(GearStats.normalize_rarity(str(updated.get("rarity", ""))))
	return {"ok": true, "cost": cost, "rarity": str(updated.get("rarity", "")),
		"target_key": target_key,
		"message": "Upgraded to %s: %s (+2 random mods)!" % [next_r, GearStats.display_name(updated)]}


func reforge_item_piece(target_key: String, available_gold: int) -> Dictionary:
	var piece := resolve_craft_piece(target_key)
	if piece.is_empty():
		return {"ok": false, "cost": 0, "message": "Select an item to reforge."}
	if not GearStats.can_reforge_piece(piece):
		return {"ok": false, "cost": 0, "message": "Uniques cannot be reforged."}
	var cost := forge_reforge_cost(piece)
	if cost < 0:
		return {"ok": false, "cost": 0, "message": "Cannot reforge this item."}
	if available_gold < cost:
		return {"ok": false, "cost": cost, "message": "Reforging costs %d gold." % cost}
	var updated := piece.duplicate(true)
	GearStats.reforge_item(updated, engine.rng)
	_commit_craft_piece(target_key, updated)
	return {"ok": true, "cost": cost, "target_key": target_key,
		"message": "Reforged %s!" % GearStats.display_name(updated)}


func upgrade_equipped_weapon(available_gold: int) -> Dictionary:
	return upgrade_item_piece("main", available_gold)


func reforge_equipped_weapon(available_gold: int) -> Dictionary:
	return reforge_item_piece("main", available_gold)


func is_skill_unlocked(skill_id: String) -> bool:
	return LecternTree.is_skill_unlocked(skill_id, lectern_ranks, _granted_skills(), _gear_skill_bonuses())


## Every active skill currently owned by this player (Lectern ranks, weapon
## implicits, or worn item `+N to [Skill]` grants), in stable spellbook order.
func unlocked_active_skills() -> Array[String]:
	var granted := _granted_skills()
	var bonuses := _gear_skill_bonuses()
	var out: Array[String] = []
	for sk: String in LecternTree.Skills.IDS:
		if LecternTree.is_skill_unlocked(sk, lectern_ranks, granted, bonuses):
			out.append(sk)
	return out


## Source tag describing how this player currently knows `skill_id`.
func skill_source_label(skill_id: String) -> String:
	var sources: PackedStringArray = []
	if int(lectern_ranks.get(skill_id, 0)) > 0:
		sources.append("Lectern")
	var granted := _granted_skills()
	if int(granted.get(skill_id, 0)) > 0:
		sources.append("Weapon")
	var bonuses := _gear_skill_bonuses()
	if int(bonuses.get(skill_id, 0)) > 0:
		sources.append("Gear +%d" % int(bonuses.get(skill_id, 0)))
	return " · ".join(sources) if not sources.is_empty() else "Spellbook"


func buy_lectern_node(node_id: String, _available_gold: int = 0) -> Dictionary:
	return spend_skill_node(node_id)


func sell_price_of(piece: Dictionary) -> int:
	var base := GearStats.sell_price(piece)
	var bonus := maxf(0.0, float(engine.stat("sell_value_mult"))) if engine != null else 0.0
	return maxi(1, roundi(float(base) * (1.0 + bonus)))


func equip_weapon_piece(piece: Dictionary, stash_previous: bool = true) -> bool:
	var item_id := str(piece.get("item_id", ""))
	if item_id.is_empty() or not State.ITEMS.has(item_id) or not Weapons.has(item_id):
		return false
	if weapon_piece.is_empty() and not weapon_id.is_empty():
		ensure_weapon_piece()
	var prev_weapon_id := weapon_id
	var prev_piece := weapon_piece.duplicate(true)
	if stash_previous and not prev_piece.is_empty() and str(prev_piece.get("uid", "")).is_empty() \
			and not prev_weapon_id.is_empty():
		prev_piece["uid"] = starter_weapon_uid(peer_id, prev_weapon_id)
		prev_piece["starter"] = true
	var next_piece := piece.duplicate(true)
	next_piece["slot"] = GearStats.WEAPON_SLOT
	var next_uid := str(next_piece.get("uid", ""))
	var prev_uid := str(prev_piece.get("uid", ""))
	last_equip_moved_to_offhand = ""
	# When Dual Wield is unlocked, Off Hand is empty, and both weapons are 1H melee,
	# automatically slide the previous weapon (starter or looted!) into Off Hand
	# instead of hiding/stashing it — instant Dual Wielding!
	var auto_to_offhand := stash_previous and can_dual_wield() \
		and off_weapon_id.is_empty() and off_weapon_piece.is_empty() \
		and is_one_hand_melee_id(item_id) and is_one_hand_melee_id(prev_weapon_id) \
		and not prev_piece.is_empty() and not prev_uid.is_empty() and prev_uid != next_uid
	if auto_to_offhand:
		off_weapon_id = prev_weapon_id
		off_weapon_piece = prev_piece
		packed_armor.erase(prev_uid)
		last_equip_moved_to_offhand = GearStats.display_name(prev_piece)
	elif stash_previous and not prev_piece.is_empty():
		if not prev_uid.is_empty() and prev_uid != next_uid:
			packed_armor[prev_uid] = prev_piece
	if not next_uid.is_empty():
		packed_armor.erase(next_uid)
	weapon_piece = next_piece
	set_weapon(item_id)
	# Equipping a two-hander, bow, or staff automatically stashes any dual-wielded off-hand weapon.
	if not is_one_hand_melee_id(item_id) and (not off_weapon_id.is_empty() or not off_weapon_piece.is_empty()):
		var prev_off := off_weapon_piece.duplicate(true)
		var prev_off_uid := str(prev_off.get("uid", ""))
		if not prev_off_uid.is_empty():
			packed_armor[prev_off_uid] = prev_off
		off_weapon_id = ""
		off_weapon_piece = {}
	if engine != null:
		engine.set_worn(worn_all())
	if is_instance_valid(body):
		if is_instance_valid(director) and director.has_method("_dress_weapon"):
			director._dress_weapon(body, player_id, item_id)
		elif is_instance_valid(body.rig):
			var row: Dictionary = State.ITEMS[item_id]
			var kind := str(row.get("kind", "sword"))
			var index := int(row.get("index", 0))
			if kind in ["bow", "staff"] or bool(row.get("two_handed", false)):
				if body.rig.has_method("set_shield"): body.rig.set_shield(false)
				if body.rig.has_method("set_off_focus"): body.rig.set_off_focus("", 0, false)
			if kind == "staff":
				body.rig.set_weapon("sword")
				body.rig.set_staff(index, true)
				body.rig.held_main_id = item_id
			else:
				body.rig.set_staff(0, false)
				body.rig.set_weapon(kind)
				match kind:
					"bow": body.rig.set_bow(index)
					"dagger": body.rig.set_dagger_index(index)
					"sword": body.rig.set_sword(index)
				body.rig.held_main_id = item_id
		if body.has_method("bind_skill_slot"):
			_sync_weapon_default_slots(prev_weapon_id)
	apply_stats()
	return true


## Equip any one-handed weapon into the Off Hand (requires Dual Wield node + 1H main hand).
func equip_offhand_piece(piece: Dictionary, stash_previous: bool = true) -> Dictionary:
	if not can_dual_wield():
		return {"ok": false, "message": "Unlock Dual Wield in the Arcane Lectern first."}
	var item_id := str(piece.get("item_id", ""))
	if not is_one_hand_melee_id(item_id):
		return {"ok": false, "message": "Two-handed weapons, bows, and staves cannot be dual wielded."}
	if not is_one_hand_melee_id(weapon_id):
		return {"ok": false, "message": "Equip a one-handed main weapon to dual wield."}
	if weapon_piece.is_empty() and not weapon_id.is_empty():
		ensure_weapon_piece()
	var prev_piece := off_weapon_piece.duplicate(true)
	var next_piece := piece.duplicate(true)
	next_piece["slot"] = GearStats.WEAPON_SLOT
	var next_uid := str(next_piece.get("uid", ""))
	if not next_uid.is_empty() and next_uid == str(weapon_piece.get("uid", "")):
		return {"ok": false, "message": "That weapon is already equipped in your Main Hand."}
	if stash_previous and not prev_piece.is_empty():
		var prev_uid := str(prev_piece.get("uid", ""))
		if not prev_uid.is_empty() and prev_uid != next_uid:
			packed_armor[prev_uid] = prev_piece
	if not next_uid.is_empty():
		packed_armor.erase(next_uid)
	off_weapon_id = item_id
	off_weapon_piece = next_piece
	if engine != null:
		engine.set_worn(worn_all())
	if is_instance_valid(body):
		if is_instance_valid(director) and director.has_method("_dress_weapon"):
			director._dress_weapon(body, player_id, weapon_id)
		elif is_instance_valid(body.rig):
			var row: Dictionary = State.ITEMS[item_id]
			body.rig.set_off_weapon(str(row.get("kind", "sword")), int(row.get("index", 0)), item_id)
	apply_stats()
	return {"ok": true, "message": "Equipped %s in Off Hand!" % GearStats.display_name(next_piece)}


## Equip a shield in Off-Hand (pairs with any 1H melee weapon; no Dual Wield needed).
## When holding a 2H weapon, bow, or staff, packs the shield when `pack_if_2h` is true.
func equip_shield_piece(piece: Dictionary, stash_previous: bool = true, pack_if_2h: bool = true) -> Dictionary:
	var item_id := str(piece.get("item_id", ""))
	if not is_shield_id(item_id):
		return {"ok": false, "message": "That item is not a shield."}
	var next_piece := piece.duplicate(true)
	next_piece["slot"] = GearStats.SHIELD_SLOT
	var next_uid := str(next_piece.get("uid", ""))
	if not is_one_hand_melee_id(weapon_id):
		if not pack_if_2h:
			return {"ok": false, "message": "Equip a one-handed melee weapon to wield a shield."}
		if not next_uid.is_empty():
			packed_armor[next_uid] = next_piece
		return {"ok": true, "packed": true,
			"message": "Packed %s (equip a 1H weapon to wield it)." % GearStats.display_name(next_piece)}
	var prev_piece := off_weapon_piece.duplicate(true)
	if stash_previous and not prev_piece.is_empty():
		var prev_uid := str(prev_piece.get("uid", ""))
		if not prev_uid.is_empty() and prev_uid != next_uid:
			packed_armor[prev_uid] = prev_piece
	if not next_uid.is_empty():
		packed_armor.erase(next_uid)
	off_weapon_id = item_id
	off_weapon_piece = next_piece
	if engine != null:
		engine.set_worn(worn_all())
	if is_instance_valid(body):
		if is_instance_valid(director) and director.has_method("_dress_weapon"):
			director._dress_weapon(body, player_id, weapon_id)
		elif is_instance_valid(body.rig):
			body.rig.set_off_weapon("", 0, false)
			body.rig.set_shield_variant(body.rig.shield_variant_for(item_id))
			body.rig.set_shield(true)
			body.rig.held_off_id = item_id
	apply_stats()
	return {"ok": true, "packed": false, "message": "Equipped %s!" % GearStats.display_name(next_piece)}


func unequip_offhand(pack: bool = true) -> Dictionary:
	if off_weapon_id.is_empty() and off_weapon_piece.is_empty():
		return {}
	var removed := off_weapon_piece.duplicate(true)
	var uid := str(removed.get("uid", ""))
	if pack and not uid.is_empty():
		packed_armor[uid] = removed
	off_weapon_id = ""
	off_weapon_piece = {}
	if engine != null:
		engine.set_worn(worn_all())
	if is_instance_valid(body):
		if is_instance_valid(director) and director.has_method("_dress_weapon"):
			director._dress_weapon(body, player_id, weapon_id)
		elif is_instance_valid(body.rig):
			if body.rig.has_method("clear_off_weapon"):
				body.rig.clear_off_weapon()
			if body.rig.has_method("set_shield"):
				body.rig.set_shield(false)
			body.rig.held_off_id = ""
	apply_stats()
	return removed


func _sync_weapon_default_slots(prev_weapon_id: String) -> void:
	if not is_instance_valid(body) or not body.has_method("bind_skill_slot"):
		return
	var default_rmb := LecternTree.weapon_default_rmb(weapon_id)
	var prev_default_rmb := LecternTree.weapon_default_rmb(prev_weapon_id)
	if not default_rmb.is_empty():
		body.bind_skill_slot("rmb", default_rmb)
	elif not prev_default_rmb.is_empty() and body.has_method("skill_for_slot") \
			and str(body.skill_for_slot("rmb")) == prev_default_rmb and not is_skill_unlocked(prev_default_rmb):
		body.bind_skill_slot("rmb", "")
	var default_f := LecternTree.weapon_default_f(weapon_id)
	var prev_default_f := LecternTree.weapon_default_f(prev_weapon_id)
	if not default_f.is_empty():
		if body.has_method("skill_for_slot") and str(body.skill_for_slot("f")).is_empty():
			body.bind_skill_slot("f", default_f)
	elif not prev_default_f.is_empty() and body.has_method("skill_for_slot") \
			and str(body.skill_for_slot("f")) == prev_default_f and not is_skill_unlocked(prev_default_f):
		body.bind_skill_slot("f", "")


## Any item carrying `grants` or `+N to [Skill]` immediately unlocks that spell
## (bypassing tree prerequisites) and auto-binds it to the first empty hotkey
## slot so the player can use it right away, cleaning up when unequipped.
func _sync_gear_granted_slots() -> void:
	if not is_instance_valid(body) or not body.has_method("bind_skill_slot") or not body.has_method("skill_for_slot"):
		return
	var gear_skills: Array[String] = []
	var granted := _granted_skills()
	for sk: String in granted:
		if int(granted[sk]) > 0 and not gear_skills.has(sk):
			gear_skills.append(sk)
	var bonuses := _gear_skill_bonuses()
	for sk: String in bonuses:
		if sk != "all_skills" and int(bonuses[sk]) > 0 and not gear_skills.has(sk):
			gear_skills.append(sk)
	for sk: String in gear_skills:
		if _auto_bound_gear_skills.has(sk):
			continue
		_auto_bound_gear_skills[sk] = true
		var already := false
		for slot_key in ["rmb", "f", "g", "1", "2", "3", "4"]:
			if str(body.skill_for_slot(slot_key)) == sk:
				already = true
				break
		if already:
			continue
		for slot_key in ["f", "g", "1", "2", "3", "4"]:
			if str(body.skill_for_slot(slot_key)).is_empty():
				body.bind_skill_slot(slot_key, sk)
				break
	for old_sk: String in _auto_bound_gear_skills.keys():
		if not is_skill_unlocked(old_sk):
			for slot_key in ["rmb", "f", "g", "1", "2", "3", "4"]:
				if str(body.skill_for_slot(slot_key)) == old_sk:
					body.bind_skill_slot(slot_key, "")
			_auto_bound_gear_skills.erase(old_sk)


## Every multiplier that does not need to know what it is hitting: the rows with
## a counter behind them - health carried, gold in the purse, bodies put down,
## islands cleared, stacks held - all add on top of the flat damage rows.
func damage_multiplier() -> float:
	if engine == null:
		return 1.0
	var raw: float = engine.stat("damage_mult") \
		+ (conditional_multiplier() - 1.0) + (timed_damage_multiplier() - 1.0)
	return maxf(0.0, 1.0 + EngineScript.diminish(raw, 0.45, 0.85)) * engine.stat("compact_damage_factor")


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
	# Keep open-ended upgrade counters and stacked gear conditionals on smooth curves.
	# Single-piece / early gear bonuses stay exact up to +35%, then diminish smoothly.
	return 1.0 + EngineScript.soft_bonus(add, 0.40) + EngineScript.diminish(gear, 0.35, 0.25)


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
	return maxf(0.0, 1.0 + EngineScript.diminish(add, 0.25, 0.20))


func damage_filter() -> Callable:
	return Callable(self, "proximity_multiplier")


func timed_damage_multiplier() -> float:
	if engine == null:
		return 1.0
	var add: float = 0.0
	if _damage_window > 0.0:
		add += engine.stat("damage_on_kill")
	return maxf(0.0, 1.0 + EngineScript.diminish(add, 0.30, 0.25))


func timed_rate_multiplier() -> float:
	if engine == null:
		return 1.0
	var add := EngineScript.soft_bonus(engine.stat("attack_per_island") * islands, 0.50)
	if _rate_window > 0.0:
		add += EngineScript.diminish(engine.stat("attack_on_kill"), 0.25, 0.25)
	return maxf(0.0, 1.0 + add)


func on_juiced_floor() -> bool:
	return is_instance_valid(director) \
		and (bool(director.get("_risk_shrine_active")) or RunDirector.is_detour_biome(str(director.get("biome_id"))))


func move_scale() -> float:
	if engine == null:
		return 1.0
	var bonus: float = float(engine.stat("portal_risk_move_mult")) if on_juiced_floor() else 0.0
	return maxf(0.2, engine.move_scale() + EngineScript.diminish(bonus, 0.20, 0.15))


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
	var is_weapon := slot == GearStats.WEAPON_SLOT
	var is_shield := slot == GearStats.SHIELD_SLOT and is_shield_id(str(piece.get("item_id", "")))
	if uid.is_empty() or (not is_weapon and not is_shield and not GearStats.BASE.has(slot)) or packed_armor.has(uid) \
			or State.ITEMS.get(piece.item_id, {}).get("slot") != slot:
		return false
	if is_weapon:
		if not Weapons.has(str(piece.item_id)) or str(weapon_piece.get("uid", "")) == uid \
				or str(off_weapon_piece.get("uid", "")) == uid:
			return false
	elif is_shield:
		if str(off_weapon_piece.get("uid", "")) == uid:
			return false
	elif str(armor_piece(slot).get("uid", "")) == uid:
		return false
	packed_armor[uid] = piece
	return true


func equip_packed(uid: String, keep_displaced: bool = true) -> bool:
	var piece: Dictionary = packed_armor.get(uid, {})
	if piece.is_empty():
		return false
	var slot := str(piece.get("slot", ""))
	if slot == GearStats.WEAPON_SLOT:
		packed_armor.erase(uid)
		return equip_weapon_piece(piece, keep_displaced)
	if slot == GearStats.SHIELD_SLOT and is_shield_id(str(piece.get("item_id", ""))):
		var res := equip_shield_piece(piece, keep_displaced, false)
		return bool(res.get("ok", false))
	var displaced := armor_piece(slot)
	packed_armor.erase(uid)
	if keep_displaced and not displaced.is_empty():
		packed_armor[displaced.uid] = displaced
	armor[slot] = piece
	engine.set_worn(worn_all())
	_sync_gear_granted_slots()
	return true


func remove_worn(slot: String, expected: String, pack: bool) -> Dictionary:
	if slot == "off":
		if expected.is_empty() or off_weapon_piece.is_empty() or str(off_weapon_piece.get("uid", "")) != expected:
			return {}
		var removed_off := off_weapon_piece.duplicate(true)
		if pack:
			packed_armor[expected] = removed_off
		off_weapon_id = ""
		off_weapon_piece = {}
		if engine != null:
			engine.set_worn(worn_all())
		apply_stats()
		return removed_off
	if slot == GearStats.WEAPON_SLOT:
		if expected.is_empty() or weapon_piece.is_empty() or str(weapon_piece.get("uid", "")) != expected:
			return {}
		var removing_starter := bool(weapon_piece.get("starter", false))
		if removing_starter and (off_weapon_piece.is_empty() or not is_one_hand_melee_id(off_weapon_id)):
			return {}
		var removed := weapon_piece.duplicate(true)
		var prev_weapon_id := weapon_id
		if pack:
			packed_armor[expected] = removed
		if removing_starter:
			# Promote the off-hand 1H weapon cleanly into Main Hand!
			var promoted := off_weapon_piece.duplicate(true)
			var promoted_id := off_weapon_id
			off_weapon_id = ""
			off_weapon_piece = {}
			weapon_piece = promoted
			set_weapon(promoted_id)
		else:
			var fallback := _roster_main_id if State.ITEMS.has(_roster_main_id) and Weapons.has(_roster_main_id) else ""
			var s_uid := starter_weapon_uid(peer_id, fallback) if not fallback.is_empty() else ""
			if not s_uid.is_empty() and packed_armor.has(s_uid):
				var restored: Dictionary = packed_armor[s_uid]
				packed_armor.erase(s_uid)
				weapon_piece = restored
				set_weapon(fallback)
			elif not s_uid.is_empty() and str(off_weapon_piece.get("uid", "")) == s_uid:
				var restored_off := off_weapon_piece.duplicate(true)
				off_weapon_id = ""
				off_weapon_piece = {}
				weapon_piece = restored_off
				set_weapon(fallback)
			else:
				weapon_piece = {}
				set_weapon(fallback)
				ensure_weapon_piece()
		if engine != null:
			engine.set_worn(worn_all())
		if is_instance_valid(body) and body.has_method("bind_skill_slot"):
			_sync_weapon_default_slots(prev_weapon_id)
		apply_stats()
		return removed
	var piece := armor_piece(slot)
	if expected.is_empty() or str(piece.get("uid", "")) != expected:
		return {}
	armor.erase(slot)
	if pack:
		packed_armor[expected] = piece
	engine.set_worn(worn_all())
	_sync_gear_granted_slots()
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


func _bonus_global(key: String) -> float:
	if engine == null:
		return 0.0
	return float(engine.lectern_stats.get(key, 0.0)) + float(engine.gear_stats.get(key, 0.0))


func ability_radius(family: String) -> float:
	if engine == null or not _supports_modifier("ability_radius"):
		return 0.0
	var bonus: float = engine.stat_for(family, "ability_radius") + _bonus_global("ability_radius")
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
	return maxf(0.0, 1.0 + engine.stat_for("staff", "spell_damage_mult") + _bonus_global("spell_damage_mult") + ossuary_spell_damage_bonus())


func cooldown_reduction() -> float:
	if engine == null:
		return 0.0
	var base_cdr := float(engine.stat("throw_cooldown_reduction"))
	var staff_mod := float(engine.stat_for("staff", "spell_cast_mult"))
	return clampf(base_cdr + staff_mod, -0.5, 0.75)


func effective_skill_cooldown(id: String, rank: int = -1, min_cd: float = 0.18) -> float:
	var eff_rank := rank if rank > 0 else maxi(1, effective_skill_level(id))
	var base_cd := SkillRules.cooldown(id, eff_rank)
	return maxf(min_cd, base_cd * (1.0 - cooldown_reduction()))


func spell_cast_scale() -> float:
	if engine == null:
		return 1.0
	var cd_haste := maxf(0.0, -_bonus_global("skill_cd_mult"))
	return maxf(0.2, 1.0 + engine.stat_for("staff", "spell_cast_mult") + _bonus_global("cast_speed_mult") + cd_haste + overheat_attack_speed_bonus())


func bow_draw_scale() -> float:
	if engine == null:
		return 1.0
	return maxf(0.1, 1.0 + engine.stat_for("bow", "bow_draw_mult") + _bonus_global("bow_draw_mult") + overheat_attack_speed_bonus())


func overheat_level() -> int:
	if engine == null:
		return 0
	return clampi(int(round(float(engine.stat("overheat_level")))), 0, 10)


func overheat_max_stacks() -> int:
	var lv := overheat_level()
	return (OVERHEAT_BASE_MAX_STACKS + OVERHEAT_STACKS_PER_LEVEL * (lv - 1)) if lv > 0 else 0


func overheat_stacks() -> int:
	return _overheat_timers.size() if overheat_level() > 0 else 0


func overheat_attack_speed_bonus() -> float:
	return float(_overheat_timers.size()) * OVERHEAT_ATK_PER_STACK if overheat_level() > 0 else 0.0


func _tick_overheat(delta: float) -> void:
	if _overheat_timers.is_empty():
		return
	if overheat_level() <= 0 or is_downed():
		_overheat_timers.clear()
		return
	var keep: Array[float] = []
	for rem: float in _overheat_timers:
		var next_rem := rem - delta
		if next_rem > 0.0001:
			keep.append(next_rem)
	_overheat_timers = keep


## Gain 1 Overheat stack (lasting 20s, +5% attack speed each) whenever the
## player attacks while Ember Edge is active. Detonates at max stacks!
func record_overheat_attack() -> bool:
	var lv := overheat_level()
	if lv <= 0 or is_downed() or not is_instance_valid(body):
		return false
	var edge = body.get("ember_edge")
	if edge == null or float(edge.left) <= 0.0:
		return false
	if is_instance_valid(director) and director.is_client():
		return false
	_overheat_timers.append(OVERHEAT_STACK_DURATION)
	var max_s := overheat_max_stacks()
	if _overheat_timers.size() >= max_s:
		_trigger_overheat_explosion(lv)
		return true
	_apply_rate()
	return false


func _trigger_overheat_explosion(lv: int) -> void:
	_overheat_timers.clear()
	_apply_rate()
	if not is_instance_valid(body):
		return
	# 1. Self-damage: 10% of maximum life upon exploding!
	var self_dmg: float = maxf(1.0, float(body.max_health) * OVERHEAT_SELF_HP_FRAC)
	body.health = maxf(0.0, float(body.health) - self_dmg)
	DamageNumbers.spawn(body, body.get_aim_position(), self_dmg, true)
	# 2. Explosion base damage: (weapon_dmg + fire_dmg_from_ember) * level of skill!
	var base_wep: float = weapon_base_damage("right")
	if base_wep <= 0.0:
		base_wep = Combat.throw_damage(body.rig) / Combat.THROW_DAMAGE if is_instance_valid(body.rig) else 12.0
	var eff_local_pct := EngineScript.diminish(local_phys_pct(), 0.40, 0.30)
	var weapon_dmg: float = (base_wep + local_phys_flat()) * (1.0 + eff_local_pct) * float(_profile.get("damage_mult", 1.0))
	var edge = body.get("ember_edge")
	var ember_fire := 0.0
	if edge != null:
		ember_fire = maxf(float(edge._damage), float(edge.contact_damage(body, "right", Traits.Hit.MELEE)))
	var blast_damage: float = (weapon_dmg + ember_fire) * float(lv)
	if is_instance_valid(director) and director.has_method("overheat_explosion"):
		director.overheat_explosion(self, blast_damage, OVERHEAT_BASE_RADIUS)
	if float(body.health) <= 0.001 and body.has_method("enter_downed"):
		body.enter_downed(-1)


func has_screaming_meatball() -> bool:
	return engine != null and float(engine.stat("screaming_meatball")) > 0.0


func is_wielding_mace() -> bool:
	if is_instance_valid(body) and is_instance_valid(body.rig) and body.rig.has_method("is_mace"):
		return bool(body.rig.is_mace())
	return weapon_id in ["mace_iron", "mace_maul"]


func screaming_meatball_active() -> bool:
	return has_screaming_meatball() and is_wielding_mace()


func has_mace_grand_slam() -> bool:
	return engine != null and float(engine.stat("mace_knockback_build")) > 0.0


func mace_launch_chance() -> float:
	if engine == null:
		return 0.0
	return clampf(float(engine.stat("mace_launch_chance")), 0.0, 0.95)


func has_mace_knockback_build() -> bool:
	return mace_launch_chance() > 0.0 or has_mace_grand_slam()


## Strictly requires wielding a 2H Mace/Hammer (`mace_iron`, `mace_maul`, or Unique 2H Maul).
func mace_knockback_active() -> bool:
	return is_wielding_mace() and has_mace_knockback_build()


## Total attack-speed factor feeding 2H Mace knockback & ragdoll launch velocity.
func mace_attack_speed_factor() -> float:
	if engine == null:
		return 1.0
	var raw: float = float(engine.stat("attack_mult")) + float(engine.stat("melee_attack_mult")) \
		+ (timed_rate_multiplier() - 1.0) + local_attack_speed("right") + overheat_attack_speed_bonus()
	var avatar_add := 0.0
	if is_instance_valid(body) and is_instance_valid(body.rig):
		avatar_add = maxf(0.0, float(body.rig.avatar_rate) - 1.0)
	return maxf(0.5, (1.0 + raw + avatar_add) * float(engine.stat("compact_rate_factor")))


func mace_knockback_speed_mult() -> float:
	return MaceKnockback.compute_knockback_scale(mace_attack_speed_factor(), has_mace_grand_slam())


func mace_launch_speed() -> float:
	var kb_stat := float(engine.stat("knockback_mult")) if engine != null else 0.0
	return MaceKnockback.compute_launch_speed(mace_attack_speed_factor(), kb_stat, has_mace_grand_slam())


## True weapon damage of the player's equipped 2H Mace for flying ragdoll collisions.
func mace_weapon_damage() -> float:
	var base_wep: float = weapon_base_damage("right")
	if base_wep <= 0.0:
		base_wep = float(body.rig.swing_damage("right")) if (is_instance_valid(body) and is_instance_valid(body.rig)) else 20.0
	if engine == null:
		return base_wep
	var profile := _melee_profile("right")
	var raw_off: float = float(engine.stat("damage_mult")) + float(engine.stat("melee_damage_mult")) \
		+ (conditional_multiplier() - 1.0) + (timed_damage_multiplier() - 1.0)
	var eff_off: float = maxf(0.5, 1.0 + EngineScript.diminish(raw_off, 0.45, 0.90)) \
		* float(engine.stat("compact_damage_factor"))
	var eff_local: float = 1.0 + EngineScript.diminish(local_phys_pct("right"), 0.40, 0.30)
	return (base_wep + local_phys_flat("right")) * eff_local * eff_off * float(profile.get("damage_mult", 1.0))


## On-death proc for 2H Maces: killing an enemy has a chance to blast their slain
## ragdoll corpse backward as a frictionless, slightly glowing missile that slams
## other enemies for full weapon damage. Never insta-kills living enemies.
func try_mace_knockback_launch(target: Node3D, force_proc := false) -> Node3D:
	if not mace_knockback_active() or not is_instance_valid(body) or not is_instance_valid(target):
		return null
	if target.get("alive") == true:
		return null
	if target.has_meta(&"mace_launched") or target.has_meta(&"admin_practice"):
		return null
	var chance := mace_launch_chance()
	if not force_proc:
		if chance <= 0.0 or engine == null or engine.rng.randf() >= chance:
			return null
	var wep_dmg := mace_weapon_damage()
	var launch_spd := mace_launch_speed()
	var body_pos: Vector3 = body.global_position
	var away: Vector3 = target.global_position - body_pos
	away.y = 0.0
	var rig = body.get("rig")
	var fwd: Vector3 = -rig.global_basis.z if is_instance_valid(rig) else Vector3.FORWARD
	fwd.y = 0.0
	var away_n: Vector3 = away.normalized() if away.length_squared() > 0.001 else (fwd.normalized() if fwd.length_squared() > 0.001 else Vector3.FORWARD)
	var fwd_n: Vector3 = fwd.normalized() if fwd.length_squared() > 0.001 else away_n
	var launch_dir: Vector3 = away_n * 0.75 + fwd_n * 0.25
	launch_dir = launch_dir.normalized() if launch_dir.length_squared() > 0.001 else away_n

	var stage: Node3D = director.stage as Node3D if (is_instance_valid(director) and is_instance_valid(director.stage)) else body.get_parent() as Node3D
	if not is_instance_valid(stage):
		return null
	target.set_meta(&"mace_launched", true)
	var grand := has_mace_grand_slam()
	return MaceKnockback.launch_corpse(
		stage, body, self, director, target, launch_dir, launch_spd, wep_dmg,
		grand, chance * 0.55 if grand else 0.0, 0)


## --- "The Liar" Legendary Dagger (Uncapped Blade Growth) ---

func hand_has_liar(hand := "right") -> bool:
	var piece: Dictionary = off_weapon_piece if (hand == "left" and has_active_offhand()) else (weapon_piece if hand == "right" else {})
	if piece.is_empty():
		return false
	if str(piece.get("unique_id", "")) == "the_liar":
		return true
	var st: Variant = piece.get("stats")
	return st is Dictionary and float((st as Dictionary).get("liar_growth", 0.0)) > 0.0


func has_any_liar() -> bool:
	return hand_has_liar("right") or hand_has_liar("left")


func liar_hits(hand := "right") -> int:
	return int(_liar_hits.get(hand, 0)) if hand_has_liar(hand) else 0


func liar_length_mult(hand := "right") -> float:
	return 1.0 + LIAR_GROWTH_PER_HIT * float(liar_hits(hand))


func liar_bleed_bonus(hand := "right") -> float:
	return LIAR_GROWTH_PER_HIT * float(liar_hits(hand))


func liar_cleave_force_mult(hand := "right") -> float:
	return 1.0 + LIAR_GROWTH_PER_HIT * float(liar_hits(hand))


func record_liar_hit(hand := "right") -> int:
	if not hand_has_liar(hand):
		return 0
	var next: int = int(_liar_hits.get(hand, 0)) + 1
	_liar_hits[hand] = next
	_sync_liar_visual()
	return next


func reset_liar_growth() -> void:
	_liar_hits["right"] = 0
	_liar_hits["left"] = 0
	_sync_liar_visual()


func _sync_liar_visual() -> void:
	if not is_instance_valid(body) or not is_instance_valid(body.rig):
		return
	if body.rig.has_method("set_dagger_length_scale"):
		body.rig.set_dagger_length_scale("right", liar_length_mult("right") if hand_has_liar("right") else 1.0)
		body.rig.set_dagger_length_scale("left", liar_length_mult("left") if hand_has_liar("left") else 1.0)


func meatball_cluster() -> Node3D:
	return Meatball.active_cluster(body)


func meatball_count() -> int:
	var cluster := Meatball.active_cluster(body)
	return int(cluster.call("count")) if cluster != null else 0


func meatball_size_multiplier() -> float:
	return 1.0 + Meatball.SIZE_PER_BODY * float(meatball_count())


func meatball_blunt_bonus() -> float:
	return Meatball.BLUNT_PER_BODY * float(meatball_count())


func has_meatball_loaded() -> bool:
	return screaming_meatball_active() and meatball_count() > 0


func clear_meatball() -> void:
	var cluster := Meatball.active_cluster(body)
	if cluster != null:
		cluster.call("clear")
	if is_instance_valid(body) and is_instance_valid(body.rig):
		body.rig.meatball_size_mult = 1.0
		body.rig.meatball_radius_bonus = 0.0


func _tick_meatball(delta: float) -> void:
	if not is_instance_valid(body):
		return
	var cluster := Meatball.active_cluster(body)
	if cluster == null:
		if is_instance_valid(body.rig) and (body.rig.meatball_size_mult != 1.0 or body.rig.meatball_radius_bonus != 0.0):
			body.rig.meatball_size_mult = 1.0
			body.rig.meatball_radius_bonus = 0.0
		return
	if is_downed() or not screaming_meatball_active():
		cluster.call("clear")
		return
	cluster.call("step", delta)


## Scroll payoff: unstick the entire Katamari meatball (even mid-swing!) and yeet
## it forward like a rolling bowling ball, flattening enemies in a straight line
## before detonating into 360-degree bone shrapnel!
func yeet_meatball(aim_point: Vector3) -> Node3D:
	if not is_instance_valid(body) or is_downed() or not screaming_meatball_active():
		return null
	var cluster := Meatball.active_cluster(body)
	if cluster == null or int(cluster.call("count")) <= 0:
		return null
	var payload: Dictionary = cluster.call("detach_all")
	var count := int(payload.get("count", 0))
	if count <= 0:
		return null
	if is_instance_valid(director) and director.is_client():
		return null
	var base_wep: float = weapon_base_damage("right")
	if base_wep <= 0.0:
		base_wep = Combat.throw_damage(body.rig) / Combat.THROW_DAMAGE if is_instance_valid(body.rig) else 26.0
	var eff_local_pct := EngineScript.diminish(local_phys_pct(), 0.40, 0.30)
	var raw_off: float = engine.stat("damage_mult") + engine.stat("melee_damage_mult") \
		+ (conditional_multiplier() - 1.0) + (timed_damage_multiplier() - 1.0)
	var eff_off: float = maxf(0.5, 1.0 + EngineScript.diminish(raw_off, 0.45, 0.90))
	var blunt_mult: float = 1.0 + Meatball.BLUNT_PER_BODY * float(count)
	var wep_dmg: float = (base_wep + local_phys_flat()) * (1.0 + eff_local_pct) \
		* float(_profile.get("damage_mult", 1.0)) * eff_off * blunt_mult
	var rad_bonus: float = maxf(0.0, float(engine.stat("ability_radius"))) if engine != null else 0.0
	var shrap_rank: int = effective_skill_level("bone_shrapnel")
	if is_instance_valid(director) and director.has_method("yeet_meatball_boulder"):
		return director.yeet_meatball_boulder(self, aim_point, payload, wep_dmg, rad_bonus, shrap_rank)
	var host := body.get_parent() as Node3D
	if is_instance_valid(host):
		return Meatball.launch_boulder(host, body, self, director, aim_point, payload, wep_dmg, rad_bonus, shrap_rank, false)
	return null


func has_warthog() -> bool:
	return engine != null and float(engine.stat("a10_warthog")) > 0.0


func warthog_active() -> bool:
	if not has_warthog():
		return false
	if is_instance_valid(body) and is_instance_valid(body.rig):
		return str(body.rig.weapon) == "bow"
	return str(_profile.get("item_kind", "")) == "bow"


func warthog_speed() -> float:
	return Warthog.current_speed(body) if is_instance_valid(body) else 0.0


func warthog_speed_damage_multiplier() -> float:
	if not warthog_active():
		return 1.0
	return Warthog.speed_damage_multiplier(warthog_speed())


func can_warthog_mag_dump() -> bool:
	return warthog_active() and not is_downed() and warthog_dump.can_trigger()


func trigger_warthog_mag_dump(aim_point: Vector3) -> bool:
	if not can_warthog_mag_dump() or not is_instance_valid(body):
		return false
	if is_instance_valid(director) and director.is_client():
		return false
	var cdr: float = float(engine.stat("throw_cooldown_reduction")) if engine != null else 0.0
	return warthog_dump.begin(body, self, director, aim_point, cdr)


func proc_spectral_orbit(count: int = 1) -> int:
	if not is_instance_valid(body) or is_downed():
		return 0
	var field := SpectralOrbit.active_field(body)
	if field == null or not bool(field.call("is_buff_active")):
		return 0
	return int(field.call("spawn_blades", maxi(1, count)))


func spectral_orbit_count() -> int:
	var field := SpectralOrbit.active_field(body) if is_instance_valid(body) else null
	return int(field.call("blade_count")) if field != null else 0


func spectral_orbit_time_left() -> float:
	var field := SpectralOrbit.active_field(body) if is_instance_valid(body) else null
	return float(field.get("buff_left")) if field != null else 0.0


func temporal_afterimage_left() -> float:
	return TemporalAfterimage.time_left(body) if is_instance_valid(body) else 0.0


func ossuary_chain_cap() -> int:
	if engine == null:
		return 0
	return maxi(0, int(round(float(engine.stat("ossuary_chain_cap")))))


func ossuary_tethered_count() -> int:
	if not is_instance_valid(body):
		return 0
	return mini(ossuary_chain_cap(), OssuaryChains.tethered_count_of(body))


func ossuary_spell_damage_bonus() -> float:
	return float(ossuary_tethered_count()) * OssuaryChains.BONUS_PER_CORPSE


func clear_ossuary_chains() -> void:
	if is_instance_valid(body):
		OssuaryChains.clear(body)


func bow_no_nock() -> bool:
	return engine != null and engine.stat_for("bow", "bow_no_nock") > 0.0


func passive_block_roll() -> bool:
	if engine == null:
		return false
	var chance: float = clampf(engine.stat_for("shield", "passive_block_chance") + _bonus_global("passive_block_chance"), 0.0, 0.75)
	if chance <= 0.0:
		return false
	engine.events += 1
	return engine.rng.randf() < chance


## Retaliation hook called on every active or passive shield block: heals life
## on block, erupts shield thorns damage to nearby foes, and rolls Shield Ricochet.
func on_shield_block(attacker = null) -> void:
	if engine == null or is_downed() or not is_instance_valid(body):
		return
	var heal_amt := maxf(0.0, float(engine.stat("block_heal_flat")))
	if heal_amt > 0.0:
		heal(heal_amt)
	if not is_instance_valid(director) or director.is_client():
		return
	var thorns := maxf(0.0, float(engine.stat("shield_thorns")))
	if thorns > 0.0 and float(_trigger_cd.get("_shield_thorns", 0.0)) <= 0.0:
		_trigger_cd["_shield_thorns"] = 0.15
		var scaled_thorns := thorns * maxf(0.5, 1.0 + shield_damage_bonus())
		director.shield_block_thorns(self, scaled_thorns, attacker)
	var aim: Vector3
	if is_instance_valid(attacker) and attacker is Node3D and attacker.get("alive") != false:
		aim = attacker.get_aim_position() if attacker.has_method("get_aim_position") else (attacker as Node3D).global_position + Vector3.UP
	else:
		var nearest: Node3D = director.random_nearby_enemy(body.global_position, null, engine.rng) if director.has_method("random_nearby_enemy") else null
		if is_instance_valid(nearest):
			aim = nearest.get_aim_position() if nearest.has_method("get_aim_position") else nearest.global_position + Vector3.UP
		else:
			aim = body.global_position - body.rig.global_basis.z * 8.0 + Vector3.UP if is_instance_valid(body.rig) else body.global_position + Vector3.FORWARD * 8.0
	_try_roll_trigger("trigger_shield_ricochet_on_block", "shield_ricochet", aim, 0.55)


## A bow or a staff released. Answers the shot plan(s) the firing controllers
## execute: count, fan, size, speed, crit, pierce, ricochet, homing, proc.
func fire_plan(origin: Vector3, direction: Vector3, damage_only := false, is_copy := false) -> Dictionary:
	if engine == null:
		return {}
	# A regular draw uses arrow bonuses, not ability-only power.
	var arrow_power: float = engine.stat_for("bow", "arrow_damage_mult") + engine.stat("arrow_damage_mult")
	var plan: Dictionary = engine.on_weapon_fire(active_profile(), origin, direction, arrow_power, damage_only, local_crit_chance() + weapon_base_crit("right"), not is_copy)
	var raw_off: float = engine.stat("damage_mult") + arrow_power \
		+ (engine.windup_multiplier() - 1.0) + (engine.streak_multiplier() - 1.0) \
		+ (conditional_multiplier() - 1.0) + (timed_damage_multiplier() - 1.0)
	var eff_off: float = maxf(0.0, 1.0 + EngineScript.diminish(raw_off, 0.45, 0.85)) * engine.stat("compact_damage_factor")
	var eff_local: float = 1.0 + EngineScript.diminish(local_phys_pct(), 0.40, 0.30)
	var wh_active := warthog_active()
	var wh_speed := warthog_speed() if wh_active else 0.0
	var wh_mult := Warthog.speed_damage_multiplier(wh_speed) if wh_active else 1.0
	plan["damage_add"] = float(plan.get("damage_add", 0.0)) + local_phys_flat()
	plan["damage_scale"] = eff_off * eff_local * wh_mult
	if wh_active:
		plan["warthog"] = true
		plan["warthog_speed_mult"] = wh_mult
		plan["fire_share"] = 0.35
	if damage_only: return plan
	var base_shots := maxi(1, int(plan.get("shots", 1)))
	var arrow_split := int(engine.stat_for("bow", "arrow_split"))
	if not is_copy and not extra_attacks.active and (engine.chance_for("bow", "extra_arrow_chance") or engine.chance_roll("extra_attack_chance")):
		queue_extra_attacks(1)
	plan["split_shots"] = base_shots - 1
	plan["arrow_split"] = arrow_split
	plan["shots"] = base_shots + arrow_split
	plan["pierce"] = int(plan.get("pierce", 0)) + ability_pierce("bow") + maxi(0, int(round(engine.stat("pierce")))) \
		+ (Warthog.railgun_bonus_pierce(wh_speed) if wh_active else 0)
	plan["ricochet"] = int(plan.get("ricochet", 0)) + ability_bounces("bow") + maxi(0, int(round(engine.stat("ricochet"))))
	plan["homing"] = float(plan.get("homing", 0.0)) + ability_homing("bow")
	plan["speed"] = maxf(0.2, 1.0 + engine.stat("projectile_speed_mult")
		+ engine.stat_for("bow", "ability_speed_mult") + (Warthog.railgun_speed_bonus(wh_speed) if wh_active else 0.0))
	plan["spiral"] = 4.0 if ability_spiral("bow") else 0.0
	if not is_copy:
		record_overheat_attack()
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
func melee_swing(forward: Vector3, hand := "right", damage_only := false, is_copy := false) -> Dictionary:
	if engine == null:
		return {"crit": false, "damage_scale": 1.0}
	var profile := _melee_profile(hand)
	var out: Dictionary = engine.on_melee_swing(profile, forward, damage_only, local_crit_chance(hand) + weapon_base_crit(hand))
	var hand_mult := maxf(0.2, 1.0 + EngineScript.diminish(engine.stat("offhand_damage_mult"), 0.40, 0.35)) if hand == "left" else 1.0
	var share: float = engine.stat("melee_delay_share")
	var raw_off: float = engine.stat("damage_mult") + engine.stat("melee_damage_mult") \
		+ shield_damage_bonus() \
		+ (conditional_multiplier() - 1.0) + (timed_damage_multiplier() - 1.0)
	var eff_off: float = maxf(0.0, 1.0 + EngineScript.diminish(raw_off, 0.45, 0.90)) \
		* engine.stat("compact_damage_factor") * maxf(0.0, 1.0 - share) * float(out.get("crit_mult", 1.0))
	var eff_local: float = 1.0 + EngineScript.diminish(local_phys_pct(hand), 0.40, 0.30)
	var meatball_active := hand == "right" and screaming_meatball_active()
	var meatball_mult := (1.0 + meatball_blunt_bonus()) if meatball_active else 1.0
	out["damage_add"] = local_phys_flat(hand)
	out["damage_scale"] = eff_off * eff_local * float(profile.get("damage_mult", 1.0)) * hand_mult * meatball_mult
	if damage_only: return out
	# While Crescent Wave is empowered by a landed hit, its crescents leave on
	# committed swings rather than waiting for another contact behind the blade.
	# The profile's own weight rides the knockback too: a javelin throws a body
	# further than a knife even before a single Heavy Caliber is taken.
	var mace_kb_active := hand == "right" and mace_knockback_active()
	var liar_active := hand_has_liar(hand)
	var liar_n := liar_hits(hand) if liar_active else 0
	var liar_mult := liar_length_mult(hand) if liar_active else 1.0
	if mace_kb_active:
		out["preserve_corpse"] = true
	if meatball_active:
		out["knockback"] = 0.0
		out["magnetic_weld"] = true
		out["extra_victims"] = mini(14, meatball_count() * 2)
	else:
		var kb_val: float = float(out.get("knockback", 1.0)) * float(profile.get("gore", 1.0))
		if mace_kb_active:
			kb_val *= mace_knockback_speed_mult()
		if liar_active and liar_n > 0:
			kb_val *= liar_cleave_force_mult(hand)
		out["knockback"] = kb_val
	var base_reach_bonus := melee_reach()
	if liar_active and liar_n > 0:
		var base_wep_reach: float = float(body.rig.melee_reach(hand)) if (is_instance_valid(body) and is_instance_valid(body.rig)) else 1.35
		base_reach_bonus += base_wep_reach * (liar_mult - 1.0)
		out["extra_victims"] = maxi(int(out.get("extra_victims", 0)), mini(120, 1 + int(liar_n / 2)))
		if liar_n >= 5:
			out["force_cleave"] = true
		if liar_n >= 15:
			out["heavy_cleave"] = true
		out["extra_half_angle"] = clampf(float(liar_n) * 0.008, 0.0, PI * 0.49 - deg_to_rad(75.0))
	out["reach"] = base_reach_bonus
	out["wound_delay"] = wound_delay()
	if not is_copy:
		_execute(out.get("requests", []))
		record_overheat_attack()
		proc_spectral_orbit(1)
	return out


## A staff's bolt, planned by the ability runner: the same damage mods and crit a
## shot gets, expressed as the numbers the projectile needs. `family` is the
## ability's family so the tagged staff rows answer only for staff casts.
func spell_plan(base_damage: float, family: String = "staff", _element: String = "") -> Dictionary:
	if engine == null:
		return {"damage": base_damage, "crit": false, "proc": 1.0}
	var rolled: Dictionary = engine.roll_crit(weapon_base_crit("right"))
	var crit := bool(rolled.get("crit", false))
	# A cast's matching family, global spell rows, and weapon bonuses all add into
	# ONE unified pool curved smoothly above the knee so late-run spell hits stay bounded.
	# Note: elemental multipliers (`fire_damage_mult`) apply once in `Elements.multiplier`
	# at contact, never duplicated here.
	var penalty: float = engine.stat("damage_penalty")
	var raw_spell: float = (ability_damage_multiplier(family) - 1.0) \
		+ (engine.stat("damage_mult") - penalty) \
		+ (conditional_multiplier() - 1.0) + (timed_damage_multiplier() - 1.0) \
		+ _bonus_global("spell_damage_mult") + ossuary_spell_damage_bonus()
	var mult := maxf(0.0, 1.0 + EngineScript.diminish(raw_spell, 0.45, 0.90) + penalty)
	if is_instance_valid(body) and (cue_runner == null or cue_runner == body.get("ability")):
		record_overheat_attack()
		proc_spectral_orbit(1)
	return {
		# Price the compact after the soft cap: half damage is half of the
		# bolt that would have left this particular staff, even on a late floor.
		"damage": base_damage * mult * float(rolled.get("mult", 1.0)) * engine.stat("compact_damage_factor") * float(_profile.get("damage_mult", 1.0)),
		"crit": crit,
		"proc": float(active_profile().get("proc", 1.0)) * proc_multiplier(),
		"bounces": ability_bounces(family) + maxi(0, int(round(_bonus_global("ricochet")))),
		"pierce": ability_pierce(family) + maxi(0, int(round(_bonus_global("pierce")))),
		"speed": ability_speed_scale(family) * maxf(0.2, 1.0 + _bonus_global("projectile_speed_mult")),
		"radius": ability_radius(family),
		"homing": ability_homing(family),
	}


## The projectile's `on_hit` for a run body: one callable per profile, so a blow
## knows which piece's coefficient it carried.
func hit_hook(profile: Dictionary = {}, element := Elements.PHYSICAL,
		poison_total := 0.0, seconds := Elements.LIFE, wound_share := 0.0, kind := "ranged",
		attacker = null) -> Callable:
	var resolved := profile if not profile.is_empty() else active_profile()
	# Still the same missile after a gate, but no longer this floor's attack.
	if not is_instance_valid(director) or director.is_client():
		return Callable()
	var field: int = director._floor_serial
	return func(target, at: Vector3, paid: float, crit: bool, proc: float, fire_share := 0.0):
		projectile_hit(target, at, paid, crit, proc, resolved, field, element, poison_total, seconds, wound_share, kind, fire_share, attacker)


## A ranged projectile landed. Called from the arrow's own damage frame on the
## authority only.
func projectile_hit(target, at: Vector3, damage: float, crit: bool, proc: float,
		profile: Dictionary, field: int, element: String, poison_total: float, seconds: float,
		wound_share: float, kind: String, fire_share := 0.0, attacker = null) -> void:
	if not is_instance_valid(director) or field != director._floor_serial:
		return
	_landed({"kind": kind, "target": target, "position": at, "damage": damage,
		"crit": crit, "proc": proc, "profile": profile, "event": Traits.Hit.PROJECTILE,
		"element": element, "poison_total": poison_total, "seconds": seconds, "wound_share": wound_share,
		"fire_share": fire_share, "attacker": attacker})


## A skill may have dozens of overlapping contacts. Status and kill credit
## belong to the paid hit, not a new weapon attack or Reflex activation.
func skill_hit(target: Node3D, damage: float, element: String, crit: bool, serrated: bool,
		apply_element := true) -> void:
	if crit: DamageNumbers.critical(target)
	if target.alive:
		if apply_element:
			director.elements.apply(target, element, damage, body.slot, self)
		elif element == Elements.PHYSICAL and engine != null \
				and engine.stacks_of("bleed_shot") > 0 and engine.chance_roll("rend_chance"):
			director.elements.apply(target, Elements.PHYSICAL, damage, body.slot, self)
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
		element := Elements.PHYSICAL, fire_share := 0.0, attacker = null) -> void:
	if not is_instance_valid(target) or not is_instance_valid(director) or director.is_client():
		return
	var family := melee_family(hand)
	var profile := _melee_profile(hand)
	var ctx := {"kind": "melee", "target": target,
		"position": target.global_position if target is Node3D else Vector3.ZERO,
		"damage": damage, "crit": crit, "hand": hand,
		"element": element, "fire_share": fire_share,
		"family": family, "attacker": attacker,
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
	var attacker = ctx.get("attacker")
	var is_copy := is_instance_valid(attacker) and bool(attacker.get("is_boy"))
	var act_body = attacker if is_copy else body
	var hit_hand := str(ctx.get("hand", "right"))
	var liar_hit: bool = not is_copy and not practice and str(ctx.kind) == "melee" and int(ctx.event) != Traits.Hit.PROC and hand_has_liar(hit_hand)
	if liar_hit:
		record_liar_hit(hit_hand)
	if ctx.event != Traits.Hit.PROC and target.alive:
		var fire: float = ctx.damage * float(ctx.get("fire_share", 0.0))
		var poison := float(ctx.get("poison_total", 0.0))
		if poison > 0.0: poison *= 1.0 + engine.stat("nature_damage_mult")
		var item_kind := str(ctx.get("profile", {}).get("item_kind", ""))
		var no_innate_bleed: bool = ctx.element == Elements.PHYSICAL and (
			(ctx.kind == "ranged" and item_kind == "bow")
			or item_kind == "staff"
			or str(ctx.get("family", "")) == "staff"
		)
		if not no_innate_bleed:
			var elem_paid: float = ctx.damage - fire
			if liar_hit and ctx.element == Elements.PHYSICAL:
				elem_paid = maxf(elem_paid, ctx.damage * 0.5) * (1.0 + liar_bleed_bonus(hit_hand))
			director.elements.apply(target, ctx.element, elem_paid, body.slot, self, poison, float(ctx.get("seconds", Elements.LIFE)))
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
	if not is_copy and triggers & Traits.Trigger.MELEE_HIT and not extra_attacks.active and engine.chance_roll("extra_attack_chance"):
		queue_extra_attacks(1)
	if not is_copy and triggers & Traits.Trigger.MELEE_HIT and engine.stat("melee_throw_chance") > 0.0:
		_try_melee_throw(target)
	if triggers & Traits.Trigger.MELEE_HIT and not is_downed():
		_try_axe_implicit_throw(target, str(ctx.get("hand", "right")), act_body)
		_try_melee_splash(target, ctx)
		if died and not is_copy and str(ctx.get("hand", "right")) == "right" and mace_knockback_active():
			try_mace_knockback_launch(target)
		if not is_copy and str(ctx.get("hand", "right")) == "right" and screaming_meatball_active() \
				and not target.has_meta(&"mace_launched"):
			if died:
				Meatball.absorb_kill(body, target, director)
			elif target.alive:
				Meatball.magnetic_pull(body, target)
	if (triggers & (Traits.Trigger.ON_HIT | Traits.Trigger.MELEE_HIT)) != 0 and not is_downed():
		_try_skill_triggers(ctx, target, triggers, act_body)
	if died and triggers & Traits.Trigger.KILL:
		_kill(ctx)


func _try_axe_implicit_throw(struck: Node3D, hand := "right", act_body = null) -> void:
	var who = act_body if is_instance_valid(act_body) else body
	if not is_instance_valid(director) or not is_instance_valid(who) or not is_instance_valid(who.rig):
		return
	var chance: float = engine.stat("axe_throw_chance")
	if chance <= 0.0:
		chance = ItemPassives.axe_throw_chance(who.rig.swing_weapon_class(hand))
	if chance <= 0.0:
		return
	if engine.rng.randf() >= chance:
		return
	director.proc_axe_throw(self, struck, who)


func _try_melee_splash(struck: Node3D, ctx: Dictionary) -> void:
	if engine == null or not is_instance_valid(director):
		return
	var splash_pct: float = EngineScript.diminish(engine.stat("melee_splash_pct"), 0.50, 0.45)
	if splash_pct <= 0.0:
		return
	var splash_dmg: float = float(ctx.get("damage", 0.0)) * clampf(splash_pct, 0.0, 1.0)
	if splash_dmg <= 0.0:
		return
	var at: Vector3 = ctx.get("position", struck.global_position if is_instance_valid(struck) and struck is Node3D else Vector3.ZERO)
	director.melee_cleave_splash(self, struck, at, splash_dmg)


func _can_trigger_proc(skill_id: String, cooldown_s: float) -> bool:
	if float(_trigger_cd.get(skill_id, 0.0)) > 0.0:
		return false
	_trigger_cd[skill_id] = cooldown_s
	return true


func _try_roll_trigger(stat_key: String, skill_id: String, aim: Vector3, cooldown_s: float,
		origin_override: Vector3 = Vector3.INF, act_body = null) -> bool:
	var who = act_body if is_instance_valid(act_body) else body
	if not is_instance_valid(who):
		return false
	var is_copy := bool(who.get("is_boy"))
	if is_copy and skill_id in ["the_boys", "summon_demon", "raise_dead"]:
		return false
	var chance: float = engine.stat(stat_key)
	if chance <= 0.0:
		return false
	if is_copy:
		var now_s := Time.get_ticks_msec() * 0.001
		var copy_cds: Dictionary = who.get_meta(&"boy_trigger_cd", {})
		if now_s < float(copy_cds.get(skill_id, 0.0)):
			return false
		if engine.rng.randf() >= clampf(chance, 0.0, 1.0):
			return false
		if SkillRunner.trigger_skill(director.world, who, skill_id, aim, 1, origin_override):
			copy_cds[skill_id] = now_s + cooldown_s
			who.set_meta(&"boy_trigger_cd", copy_cds)
			return true
		return false
	if float(_trigger_cd.get(skill_id, 0.0)) > 0.0:
		return false
	if engine.rng.randf() >= clampf(chance, 0.0, 1.0):
		return false
	if SkillRunner.trigger_skill(director.world, who, skill_id, aim, 1, origin_override):
		_trigger_cd[skill_id] = cooldown_s
		return true
	return false


func _try_skill_triggers(ctx: Dictionary, target, triggers: int, act_body = null) -> void:
	var who = act_body if is_instance_valid(act_body) else body
	if engine == null or not is_instance_valid(director) or not is_instance_valid(who) or not is_instance_valid(director.world):
		return
	var target_alive := is_instance_valid(target) and bool(target.get("alive") != false)
	var hit_pos: Vector3 = ctx.get("position", Vector3.INF) as Vector3
	var aim: Vector3 = target.get_aim_position() if is_instance_valid(target) and target.has_method("get_aim_position") \
		else (hit_pos if hit_pos.is_finite() else who.global_position + Vector3.UP)
	if not hit_pos.is_finite():
		hit_pos = aim
	var is_crit := bool(ctx.get("crit", false))
	var is_ranged_hit: bool = str(ctx.get("kind", "")) in ["ranged", "throw"] \
		or int(ctx.get("event", 0)) == Traits.Hit.PROJECTILE
	# Arrows / ranged projectiles activate triggered procs right where the arrow
	# landed (instead of back at the archer) whenever spatially applicable.
	var shot_dir: Vector3 = (aim - (who.global_position + Vector3.UP * 1.15))
	shot_dir = shot_dir.normalized() if shot_dir.length_squared() > 0.0001 \
		else (-who.rig.global_basis.z if is_instance_valid(who.rig) else Vector3.FORWARD)
	var impact_origin := Vector3.INF
	var impact_fireball_origin := Vector3.INF
	var impact_fireball_aim := aim
	var impact_spear_origin := Vector3.INF
	var impact_spear_aim := aim
	var impact_fan_origin := Vector3.INF
	var impact_fan_aim := aim
	var impact_field_origin := Vector3.INF
	if is_ranged_hit:
		impact_origin = hit_pos
		impact_field_origin = hit_pos + Vector3.UP * 0.85
		impact_fan_origin = Vector3(hit_pos.x, maxf(hit_pos.y, aim.y - 0.3), hit_pos.z)
		impact_fan_aim = impact_fan_origin + shot_dir * 6.0
		impact_spear_origin = aim - shot_dir * 0.35
		impact_spear_aim = aim + shot_dir * 18.0
		if target_alive:
			impact_fireball_origin = aim - shot_dir * 0.35
			impact_fireball_aim = aim + shot_dir * 8.0
		else:
			# Victim died to the arrow itself: detonate right into the ground at impact.
			impact_fireball_origin = hit_pos + Vector3.UP * 0.55
			impact_fireball_aim = hit_pos - Vector3.UP * 2.0
	if triggers & Traits.Trigger.MELEE_HIT:
		var is_2h: bool = (is_instance_valid(who.rig) and bool(who.rig.swings_two_handed())) \
			or str(_main_row().get("category", "")) == "2h"
		if is_2h:
			_try_roll_trigger("two_hand_ww_chance", "bladestorm", aim, 1.0, Vector3.INF, who)
		_try_roll_trigger("trigger_whirlwind_on_hit", "bladestorm", aim, 1.0, Vector3.INF, who)
		_try_roll_trigger("trigger_whirling_axe_on_hit", "whirling_axe", aim, 0.45, Vector3.INF, who)
		_try_roll_trigger("trigger_earthquake_on_hit", "earthquake", aim, 1.0, Vector3.INF, who)
	if triggers & Traits.Trigger.ON_HIT:
		_try_roll_trigger("trigger_fireball_on_hit", "fireball", impact_fireball_aim, 0.30, impact_fireball_origin, who)
		_try_roll_trigger("trigger_bone_spear_on_hit", "bone_spear", impact_spear_aim, 0.30, impact_spear_origin, who)
		_try_roll_trigger("trigger_fire_nova_on_hit", "fire_nova",
			hit_pos if is_ranged_hit else who.global_position, 0.55, impact_origin, who)
		_try_roll_trigger("trigger_arrow_rain_on_hit", "arrow_rain", aim, 1.1, impact_field_origin, who)
		_try_roll_trigger("trigger_fan_knives_on_hit", "fan_of_knives", impact_fan_aim, 0.35, impact_fan_origin, who)
		if is_crit:
			_try_roll_trigger("trigger_fireball_on_crit", "fireball", impact_fireball_aim, 0.25, impact_fireball_origin, who)
			_try_roll_trigger("trigger_meteor_on_crit", "meteor", aim, 1.1, impact_field_origin, who)
			_try_roll_trigger("trigger_ember_edge_on_crit", "ember_edge", aim, 2.0, Vector3.INF, who)


## Jump hook called by WarbandBody on real jump takeoffs (Legendary Fly boots & Sky-Leap passive).
func on_jump() -> bool:
	if engine == null or is_downed() or not is_instance_valid(director) or director.is_client() \
			or not is_instance_valid(body) or not is_instance_valid(director.world):
		return false
	if body.skill_effects != null and float(body.skill_effects.fly_left) > 0.0:
		return false
	var aim: Vector3 = body.global_position - body.rig.global_basis.z * 6.0 if is_instance_valid(body.rig) else body.global_position + Vector3.FORWARD * 6.0
	return _try_roll_trigger("trigger_fly_on_jump", "fly", aim, 3.2)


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
	if not is_downed() and is_instance_valid(director) and is_instance_valid(director.world):
		var chain_cap := ossuary_chain_cap()
		if chain_cap > 0:
			OssuaryChains.try_tether_kill(body, target, chain_cap, director)
		_try_roll_trigger("trigger_corpse_explosion_on_kill", "corpse_explosion", position, 0.75)
		_try_roll_trigger("trigger_raise_dead_on_kill", "raise_dead", position, 1.2)
	if director != null:
		director.execute_effect(self, {"kind": "kill_credit", "target": target,
			"position": position, "gibbed": gibbed})


## Defensive filter for an exact copy ("The Boys"): inherits the player's
## passive shield block, dodge chance, incoming damage modifiers, and risk-floor
## DR without mutating the player's own max-HP debt, gold, or shockwave requests.
func filter_incoming_for_copy(amount: float, _source_id: int, copy_body) -> Dictionary:
	if engine == null:
		return {"dodged": false, "damage": amount}
	if is_instance_valid(copy_body):
		var rig = copy_body.get("rig")
		var combat = copy_body.get("combat")
		var raised := combat != null and is_instance_valid(combat) and bool(combat.get("blocking"))
		if not raised and rig != null and is_instance_valid(rig) \
				and bool(rig.get("shield_equipped")) and passive_block_roll():
			return {"dodged": false, "damage": 0.0, "blocked": true}
	var dodge := maxf(0.0, float(engine.stat("dodge_chance")))
	if dodge > 0.0 and engine.chance_roll("dodge_chance"):
		return {"dodged": true, "damage": 0.0}
	var out := maxf(0.0, (amount + float(engine.stat("damage_taken_flat"))) * maxf(0.0, 1.0 + float(engine.stat("damage_taken_mult"))))
	if on_juiced_floor():
		var risk_dr: float = clampf(engine.stat("portal_risk_dr"), 0.0, 0.40)
		if risk_dr > 0.0:
			out *= (1.0 - risk_dr)
	return {"dodged": false, "damage": out}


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
	if not bool(answer.get("dodged", false)) and engine.stat("dodge_chance") > 0.0 and engine.chance_roll("dodge_chance"):
		answer["dodged"] = true
		answer["damage"] = 0.0
	if not bool(answer.get("dodged", false)) and on_juiced_floor():
		var risk_dr: float = clampf(engine.stat("portal_risk_dr"), 0.0, 0.40)
		if risk_dr > 0.0:
			answer["damage"] = float(answer.get("damage", amount)) * (1.0 - risk_dr)
	# Shockwave answers a blow that landed; Bribe and Damage Seeker take their
	# price in the same breath, which is what makes them bargains rather than
	# bookkeeping.
	_execute(answer.get("requests", []))
	if bool(answer.get("dodged", false)):
		return answer
	var thorns := maxf(0.0, float(engine.stat("thorns_flat")))
	if thorns > 0.0 and is_instance_valid(director) and not director.is_client() \
			and float(_trigger_cd.get("_thorns_flat", 0.0)) <= 0.0:
		_trigger_cd["_thorns_flat"] = 0.25
		if director.has_method("shield_block_thorns"):
			director.shield_block_thorns(self, thorns, null)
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
