extends Node
## Runs authored attack performances. Only the authority rolls on an admitted
## attack or successful shield block. Staff layers never own the pose.

signal activated(id: String, definition: Dictionary)
signal cue(id: String, cue: String, index: int)
signal finished(id: String)
signal layer_started(runner: Node)

const AbilityRules = preload("res://scripts/ability_rules.gd")
const SkillEffects = preload("res://scripts/skills/skill_effects.gd")
const AirJump = preload("res://scripts/warband/air_jump_state.gd")
const Stamina = preload("res://scripts/stamina.gd")
const NO_CUES := []

var actor
var rig
var combat
var base_speed := 5.5
var active := false
var shield_counter := false
## A paid spell keeps its clock even when another action takes the visible pose.
var casting_spell := false
## Distinguishes interrupted/restarted casts of the same spell for attached FX.
var activation_serial := 0
## Reason for the last finished signal; the ability clock has already been
## cleared when presentation listeners retire its held beam.
var finished_normally := false
var active_id := ""
var active_level := 1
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
var proc_rng := RandomNumberGenerator.new()
var roll_sample: Callable
var power := 1.0
var strike: SkillEffects.Strike
var charge := 1.0
var playback_rate := 1.0
var layered := false
var _layers: Array = []
var _enemy_recovery := 0.0
var _staff_cast := false
var _main_id := ""
var _cue_index := 0
var _first_effect_index := 0
var _emitting_first_effect := false


func setup(owner_actor, owner_rig, owner_combat, walk_speed: float) -> void:
	actor = owner_actor
	rig = owner_rig
	combat = owner_combat
	base_speed = maxf(walk_speed, 0.1)


## Called after the weapon's stance, recovery and ammunition gates. Returns
## true only when a performance takes the place of the ordinary attack.
func resolve_attack(seconds: float, draw: float = 1.0) -> bool:
	return _resolve_proc(seconds, draw, false)


func resolve_shield_block() -> bool:
	var run = actor.bonus_run() if actor.has_method("bonus_run") else actor.roguelite
	if run == null or not rig.shield_equipped or combat.stagger_time > 0.0 \
			or not rig.hands_ready_for_action() or rig.is_melee() or rig._roll_progress >= 0.0 \
			or rig._step_progress >= 0.0 or rig.slide_progress >= 0.0:
		return false
	return _resolve_proc(0.0, 1.0, true)


func _resolve_proc(seconds: float, draw: float, shield_block: bool) -> bool:
	if not actor.authoritative or not actor.alive or actor.downed or active:
		return false
	var starter := "" if shield_block else AbilityRules.primary_starter(rig)
	var staff: bool = rig.staff_active
	var staff_cast: bool = staff and not combat.staff_melee
	var primary_cast := AbilityRules.staff_cast(rig) if staff_cast else ""
	var cast_rate := 1.0
	var run = actor.bonus_run() if actor.has_method("bonus_run") else actor.roguelite
	if staff:
		cast_rate = rig.spell_attack_rate() * (run.spell_cast_scale() if run != null else 1.0)
	var owned: Dictionary = run.ability_levels if run != null else actor.get_meta(&"boy_abilities", {})
	var winner: Dictionary = {}
	var best := 0
	if staff_cast:
		winner = AbilityRules.by_id(primary_cast)
		if winner.is_empty() or not AbilityRules.is_spell(winner) \
				or not Stamina.spend(actor, float(winner.stamina_cost), true):
			return false
		best = clampi(int(owned.get(primary_cast, 0)), 1, AbilityRules.MAX_PROC_LEVEL)
		if run != null and run.has_method("effective_skill_level"):
			best = clampi(maxi(best, int(run.effective_skill_level(primary_cast))), 1, AbilityRules.MAX_PROC_LEVEL)
		_begin(winner, best, cast_rate, 1.0, true)
	var live_run: bool = run != null and is_instance_valid(run.director) and bool(run.director.run_active)
	for definition: Dictionary in AbilityRules.ABILITIES:
		var id := str(definition.id)
		# In a live ARPG roguelite run without explicitly granted legacy ability ranks,
		# starter weapon procs never hijack ordinary attacks or active Lectern skills.
		if live_run and owned.is_empty() and not roll_sample.is_valid():
			continue
		# Clamp before winner selection too: excess ranks cannot break a tie.
		var level := clampi(int(owned.get(id, 0)), int(id == starter), AbilityRules.MAX_PROC_LEVEL)
		if level <= 0 or (staff_cast and (id == primary_cast or not AbilityRules.is_spell(definition))):
			continue
		if AbilityRules.on_shield_block(definition) != shield_block or not AbilityRules.fits_rig(definition, rig):
			continue
		if not Stamina.can_pay(actor, float(definition.stamina_cost), true):
			continue
		var sample := float(roll_sample.call()) if roll_sample.is_valid() else proc_rng.randf()
		if sample >= AbilityRules.proc_chance(id, level):
			continue
		if staff and AbilityRules.is_spell(definition):
			if not Stamina.spend(actor, float(definition.stamina_cost), true):
				continue
			var layer = get_script().new()
			add_child(layer)
			layer.setup(actor, rig, combat, base_speed)
			layer.layered = true
			_layers.append(layer)
			layer_started.emit(layer)
			layer._begin(definition, level, cast_rate, 1.0, true)
		elif level > best:
			winner = definition
			best = level
	if staff_cast:
		return true
	if winner.is_empty() or not Stamina.can_pay(actor, float(winner.stamina_cost), true) \
			or (AbilityRules.needs_standing(winner) and not _stand_before_melee()):
		return false
	if not Stamina.spend(actor, float(winner.stamina_cost), true):
		return false
	var rate := float(rig.attack_rate()) if shield_block else float(winner.duration) / maxf(seconds, 0.01)
	if shield_block:
		shield_counter = true
		combat.stop_block()
	_begin(winner, best, rate, draw, false)
	return true




## Hostile AI keeps its authored price and recovery, without player slots.
func activate_enemy(definition: Dictionary) -> Dictionary:
	var cost := float(definition.get("stamina_cost", 0.0))
	if definition.is_empty() or actor.get("authoritative") != true or actor.get("alive") == false \
			or actor.has_method("resolve_weapon_attack") or active or _enemy_recovery > 0.0 \
			or combat.stagger_time > 0.0 or float(actor.stamina) < cost or not AbilityRules.fits_rig(definition, rig):
		return {"ok": false}
	var spell := AbilityRules.is_spell(definition)
	if not spell:
		var bow_ready: bool = AbilityRules.type_of(definition) == AbilityRules.TYPE_BOW \
			and rig.phase in ["DRAWING", "HOLDING", "RELEASE", "RECOVER"]
		if combat.blocking or rig._roll_progress >= 0.0 or rig.slide_progress >= 0.0 or rig._step_progress >= 0.0 \
				or (rig.phase != "READY" and not bow_ready):
			return {"ok": false}
	if AbilityRules.needs_standing(definition) and not _stand_before_melee():
		return {"ok": false}
	actor.stamina -= ceilf(cost)
	_enemy_recovery = float(definition.get("cooldown", 0.0)) if cost <= 0.0 else 0.0
	_begin(definition, 1, 1.0, 1.0, spell)
	return {"ok": true, "definition": definition}


func _begin(definition: Dictionary, level: int, rate: float, draw: float, mobile_spell: bool) -> void:
	var family := AbilityRules.type_of(definition)
	var run = actor.get("roguelite")
	var facing := _facing(definition)
	power = AbilityRules.proc_power(str(definition.id), level) if actor.has_method("resolve_weapon_attack") else 1.0
	# Staff layers are part of the paid swing; only its primary action reveals.
	var effect: Dictionary = definition.get("effect", AbilityRules.Traits.EMPTY_EFFECT)
	strike = SkillEffects.commit(actor, not layered) if effect.get("kind", "") != "ward" else null
	charge = draw
	playback_rate = maxf(rate, 0.01)
	if AbilityRules.Traits.supports(definition, "ability_recast_chance") \
			and run != null and not bool(actor.get("is_boy")) and run.ability_recast_roll(family):
		run.queue_extra_attacks(1)
	activation_serial += 1
	active = true
	active_id = str(definition.id)
	active_level = maxi(1, level)
	active_definition = definition
	casting_spell = mobile_spell
	_staff_cast = rig.staff_active
	_main_id = rig.held_main_id
	_first_effect_index = _first_effect_cue(definition)
	active_victims.clear()
	elapsed = 0.0
	duration = maxf(float(definition.duration), 0.01)
	travel_seconds = clampf(float(definition.get("travel_seconds", definition.duration)), 0.0, duration)
	speed = _travel_speed()
	direction = facing
	_cue_index = 0
	# A timed body state (the energy shield) starts with the activation; the
	# owner applies it so the reward and the bubble cannot disagree.
	if actor != null and is_instance_valid(actor) and actor.has_method("start_ward"):
		actor.start_ward(definition, power)
	if not layered:
		rig.ability_rate = playback_rate
		if casting_spell:
			rig.show_spell_pose(definition, direction, elapsed)
		else:
			rig.begin_ability(definition, direction)
	activated.emit(active_id, definition)
	_emit_due_cues()


## Player arcs and waves, like authored dashes, commit to the crosshair before
## the rig starts its pose. AI keeps its chosen facing unless the skill aims.
func _facing(definition: Dictionary) -> Vector3:
	var facing: Vector3 = -rig.global_basis.z
	facing.y = 0.0
	var effect: Dictionary = definition.get("effect", AbilityRules.Traits.EMPTY_EFFECT)
	var player_cut: bool = actor.has_method("resolve_weapon_attack") and effect.get("kind", "") in ["melee_arc", "melee_wave"]
	if (player_cut or AbilityRules.follows_aim(definition)) and is_instance_valid(combat):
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
	var crouch = actor.get("crouch")
	return not is_instance_valid(crouch) or crouch.force_stand()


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
		return AirJump.strike_speed(before / playback_rate, float(active_definition.cues[0].at) / playback_rate, delta)
	return 0.0


func advance(delta: float) -> void:
	_enemy_recovery = maxf(0.0, _enemy_recovery - delta)
	var i := _layers.size() - 1
	while i >= 0 and i < _layers.size():
		var layer = _layers[i]
		layer.advance(delta)
		# A cue may synchronously interrupt the caster and retire all layers.
		if not layer.active and not layer.is_queued_for_deletion():
			_layers.remove_at(i)
			layer.queue_free()
		i -= 1
	if not active:
		return
	if not is_instance_valid(rig) or rig.held_main_id != _main_id \
			or (_staff_cast and not AbilityRules.rig_fits_family(AbilityRules.TYPE_STAFF, rig)) \
			or (shield_counter and not rig.shield_equipped) \
			or (not casting_spell and not rig.is_ability() and elapsed + delta * playback_rate < duration - 0.00001) \
			or (is_instance_valid(combat) and combat.stagger_time > 0.0) \
			or actor.get("alive") == false or actor.get("downed") == true:
		cancel()
		return
	# Rejoin at the current beat when the hands become free, not at wind-up.
	if not layered and casting_spell and rig.phase == "READY" and elapsed + delta * playback_rate < duration:
		rig.show_spell_pose(active_definition, direction, elapsed)
	elapsed += delta * playback_rate
	_emit_due_cues()
	if elapsed >= duration:
		if not layered and rig.is_ability() and rig.ability_id == active_id:
			rig.finish_ability()
		_finish(true)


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
		if layered and actor.roguelite != null:
			var run = actor.roguelite
			var previous = run.cue_runner
			run.cue_runner = self
			cue.emit(active_id, str(beat.cue), index)
			run.cue_runner = previous
		else:
			cue.emit(active_id, str(beat.cue), index)
		_emitting_first_effect = false


func cancel() -> void:
	for layer in _layers:
		layer.cancel()
		layer.queue_free()
	_layers.clear()
	if not active:
		return
	if not layered and is_instance_valid(rig) and rig.is_ability():
		rig.cancel_ability()
	_finish()


func reset() -> void:
	cancel()
	_enemy_recovery = 0.0




func locks_actions() -> bool:
	return active and not casting_spell


## Only the pure player dash buys more travel. Damaging lunges spend their
## power on the hit and must still arrive at the authored contact point.
func _travel_speed() -> float:
	var scale := maxf(float(active_definition.get("speed_scale", 0.0)), 0.0)
	if active_id == "dash":
		scale *= power
	return base_speed * scale * playback_rate


## Integrate only the part of this physics frame inside authored travel.
func step_velocity(delta: float) -> Vector3:
	if not active or speed <= 0.0 or elapsed >= travel_seconds:
		return Vector3.ZERO
	return direction * speed * minf(1.0, (travel_seconds - elapsed) / (playback_rate * delta))


## Wire order of the replicated ability state; values only, no key strings.
const SNAPSHOT_KEYS := ["active", "ability", "time", "duration", "heading", "rate", "mobile", "dash_power"]

func pack_snapshot() -> Array:
	var packed := [active, AbilityRules.index_of(active_id) if active else -1, elapsed, duration, direction, playback_rate, casting_spell]
	# Only a ranked Dash changes travel prediction. Keep the normal sheet small.
	if active_id == "dash" and power != 1.0:
		packed.append(power)
	return packed

static func unpack_snapshot(packed: Array) -> Dictionary:
	var state := {}
	for index in mini(SNAPSHOT_KEYS.size(),packed.size()):
		state[SNAPSHOT_KEYS[index]] = packed[index]
	return state

func snapshot() -> Dictionary:
	return unpack_snapshot(pack_snapshot())


func apply_snapshot(state: Variant) -> void:
	if typeof(state) == TYPE_ARRAY:
		state = unpack_snapshot(state)
	active = bool(state.get("active", false))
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
	casting_spell = active and bool(state.get("mobile", false))
	playback_rate = float(state.get("rate", 1.0))
	if is_instance_valid(rig):
		rig.ability_rate = playback_rate
	_first_effect_index = _first_effect_cue(active_definition) if active else -1
	if active and not active_definition.is_empty():
		# Rebuild the travel window a replica never computed itself: the same
		# speed, distance window and heading the authority is integrating.
		travel_seconds = clampf(float(active_definition.get("travel_seconds", duration)), 0.0, duration)
		power = float(state.get("dash_power", 1.0)) if active_id == "dash" else 1.0
		speed = _travel_speed()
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


func _finish(completed := false) -> void:
	if not active:
		return
	var ended := active_id
	active = false
	shield_counter = false
	strike = null
	casting_spell = false
	active_id = ""
	active_definition = {}
	active_victims.clear()
	elapsed = 0.0
	duration = 0.0
	speed = 0.0
	travel_seconds = 0.0
	_cue_index = 0
	_emitting_first_effect = false
	finished_normally = completed
	finished.emit(ended)
