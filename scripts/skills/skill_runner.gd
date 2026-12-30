extends RefCounted
## Only the authority chooses an aim point, pays for the release and rolls copies.
## Throw keeps its existing physical item, recovery, prediction and hit receipts.
const Rules = preload("res://scripts/skills/skill_rules.gd")
const Cast = preload("res://scripts/skills/skill_cast.gd")
const Feedback = preload("res://scripts/skills/skill_feedback.gd")
const Projectiles = preload("res://scripts/skills/skill_projectiles.gd")
const Martial = preload("res://scripts/skills/skill_martial.gd")
const Fields = preload("res://scripts/skills/skill_fields.gd")
const Necromancy = preload("res://scripts/skills/skill_necromancy.gd")
const Effects = preload("res://scripts/skills/skill_effects.gd")
const Boys = preload("res://scripts/skills/the_boys.gd")
const TemporalAfterimage = preload("res://scripts/skills/temporal_afterimage.gd")
const SpectralOrbit = preload("res://scripts/skills/spectral_orbit.gd")
const Pyromancer = preload("res://scripts/skills/pyromancer.gd")
const Spells = preload("res://scripts/skills/skill_spells.gd")
const Stamina = preload("res://scripts/stamina.gd")
const GearStats = preload("res://scripts/roguelite/gear_stats.gd")

static func launch(world: Node3D, actor, point: Vector3, secondary := false) -> bool:
	return launch_slot(world, actor, "g" if secondary else "f", point, true)


static func launch_slot(world: Node3D, actor, slot_key: String, point: Vector3, combat_paid := false) -> bool:
	if not actor.authoritative or not actor.alive or actor.downed or actor.floor_pending: return false
	var id: String = actor.skill_for_slot(slot_key) if actor.has_method("skill_for_slot") else actor.skill_for(slot_key == "g")
	if id.is_empty(): return false
	if actor.is_boy and id in ["the_boys", "summon_demon", "raise_dead", "temporal_afterimage", "spectral_orbit"]: return false
	var run = actor.bonus_run() if actor.has_method("bonus_run") else actor.roguelite
	var stage: Node3D = world
	if actor.is_boy and is_instance_valid(actor.get_parent()) and actor.get_parent().get_parent() is Node3D:
		stage = actor.get_parent().get_parent() as Node3D
	var copies := 1
	var rank := Rules.level(actor)
	if actor.is_boy:
		var boy_ranks: Dictionary = actor.get_meta(&"boy_skill_ranks", {})
		if boy_ranks.has(id):
			rank = maxi(rank, int(boy_ranks[id]))
	if is_instance_valid(run):
		var director = run.director
		if not is_instance_valid(director) or director.is_client() or not director.is_running() \
				or not is_instance_valid(director.stage):
			return false
		if not actor.is_boy and not director.spend_skill_slot(run, slot_key, id, combat_paid):
			return false
		stage = director.stage
		copies = run.engine.throw_count()
		if run.has_method("effective_skill_level"):
			rank = maxi(rank, int(run.effective_skill_level(id)))
		if actor.is_boy and slot_key == "rmb":
			var now_s := Time.get_ticks_msec() * 0.001
			if now_s < float(actor.get_meta(&"boy_rmb_until", 0.0)):
				return false
			var cdr := clampf(float(run.engine.stat("throw_cooldown_reduction")), -0.5, 0.7)
			var cast_scale := maxf(0.35, float(run.spell_cast_scale()))
			var cd := maxf(0.18, Rules.cooldown(id, rank) * (1.0 - cdr) / cast_scale)
			actor.set_meta(&"boy_rmb_until", now_s + cd)
	elif slot_key == "rmb":
		var now_s := Time.get_ticks_msec() * 0.001
		if now_s < float(actor.get_meta(&"town_rmb_until", 0.0)):
			return false
		if not actor.is_boy and not Stamina.spend(actor, 16.0, true):
			return false
		var rmb_cd := maxf(0.25, Rules.cooldown(id, rank))
		actor.set_meta(&"town_rmb_until", now_s + rmb_cd)
	# The horizontal fan must also reach Blood Spawn (0.76 m tall).
	var at: Vector3 = actor.global_position + Vector3.UP * (0.7 if id == "fan_of_knives" else 1.05)
	Feedback.emit(stage, id, "release", at, Vector3.UP, 0.0, 0.0)
	var handler: Script
	match id:
		"throw":
			if is_instance_valid(run) and is_instance_valid(run.director) and run.director.has_method("launch_throw_aimed"):
				return run.director.launch_throw_aimed(run, point, actor)
			return false
		"ember_edge":
			actor.ember_edge.activate(actor, rank, copies)
			return true
		"ambush", "fly", "avatar":
			actor.skill_effects.activate(actor, id)
			Feedback.emit(stage, id, "storm" if id == "fly" else "ring", actor.global_position, -actor.rig.global_basis.z, 1.35, 0.58)
			return true
		"spectral_orbit":
			SpectralOrbit.activate(actor, rank, run, run.director if is_instance_valid(run) else null)
			return true
		"the_boys":
			Boys.summon(world, stage, actor, rank)
			return true
		"temporal_afterimage":
			TemporalAfterimage.summon(world, stage, actor, rank)
			return true
		"spectral_orbit":
			SpectralOrbit.activate(actor, rank, run, run.director if is_instance_valid(run) else null)
			return true
		"pyromancer":
			actor.skill_effects.root_left = Pyromancer.CHANNEL
			actor.roll.reset()
			actor.slide.reset()
			handler = Pyromancer
		"grapple_hook":
			actor.slide.reset()
			actor.roll.reset()
			actor.skill_effects.grapple.launch(slot_key == "g")
			copies = 1 # Only one tether can control this body.
			handler = Projectiles
		"fan_of_knives", "whirling_axe", "impale", "shield_ricochet", "barrage", "bone_shrapnel", "big_arrow":
			handler = Projectiles
		"earthsplitter", "blade_dance", "earthquake", "bladestorm":
			handler = Martial
		"raise_dead", "soul_harvest", "corpse_explosion", "summon_demon":
			handler = Necromancy
		"arrow_rain", "meteor", "fire_tornado", "fire_nova", "flame_wall", "phoenix", "bone_prison":
			handler = Fields
		"fireball", "fire_ray", "bone_spear":
			handler = Spells
		_:
			return false
	# These effects must claim spirits or deploy a single Dreadlord once, even on echo.
	var shared := id in ["raise_dead", "corpse_explosion", "fire_ray", "summon_demon"]
	var strike := Effects.commit(actor)
	for i in (1 if shared else copies):
		var cast := Cast.new()
		stage.add_child(cast)
		cast.setup(world, actor, id, handler.new(), at, point, rank, i, copies, slot_key == "g", strike)
	return true


## Free triggered skill cast from gear or Lectern proc modifiers (no stamina or
## hotkey cooldown cost). Automatically scales with the player's Lectern rank and
## `+N to [Skill]` / `+N to all skills` gear bonuses, starting at `min_rank`.
## Pass a finite `origin_override` (e.g. an arrow's impact point) to originate
## the triggered skill where the hit landed rather than at the caster's body.
static func trigger_skill(world: Node3D, actor, id: String, point: Vector3, min_rank: int = 1,
		origin_override: Vector3 = Vector3.INF) -> bool:
	if not is_instance_valid(world) or not is_instance_valid(actor):
		return false
	if not actor.authoritative or not actor.alive or actor.downed or actor.floor_pending:
		return false
	if id.is_empty():
		return false
	if bool(actor.get("is_boy")) and id in ["the_boys", "summon_demon", "raise_dead", "temporal_afterimage", "spectral_orbit"]:
		return false
	var run = actor.bonus_run() if actor.has_method("bonus_run") else actor.roguelite
	var stage: Node3D = world
	if bool(actor.get("is_boy")) and is_instance_valid(actor.get_parent()) and actor.get_parent().get_parent() is Node3D:
		stage = actor.get_parent().get_parent() as Node3D
	var rank := maxi(1, min_rank)
	if is_instance_valid(run):
		var director = run.director
		if not is_instance_valid(director) or director.is_client() or not director.is_running() \
				or not is_instance_valid(director.stage):
			return false
		stage = director.stage
		var eff_rank: int = int(run.effective_skill_level(id)) if run.has_method("effective_skill_level") else 0
		if eff_rank > 0:
			rank = maxi(rank, eff_rank)
		elif run.has_method("worn_all"):
			var bonuses := GearStats.skill_bonuses(run.worn_all())
			var all_sk := int(bonuses.get("all_skills", 0))
			if run.engine != null:
				all_sk = maxi(all_sk, int(round(float(run.engine.stat("all_skills")))))
			rank = maxi(rank, min_rank + int(bonuses.get(id, 0)) + all_sk)
	var has_origin := origin_override.is_finite()
	var at: Vector3 = origin_override if has_origin else actor.global_position + Vector3.UP * (0.7 if id == "fan_of_knives" else 1.05)
	if id != "bladestorm":
		Feedback.emit(stage, id, "release", at, Vector3.UP, 0.0, 0.0)
	var handler: Script
	match id:
		"throw":
			if is_instance_valid(run) and is_instance_valid(run.director) and run.director.has_method("launch_throw_aimed"):
				return run.director.launch_throw_aimed(run, point, actor)
			return false
		"ember_edge":
			actor.ember_edge.activate(actor, rank, 1)
			return true
		"ambush", "fly", "avatar":
			actor.skill_effects.activate(actor, id)
			Feedback.emit(stage, id, "storm" if id == "fly" else "ring", actor.global_position, -actor.rig.global_basis.z, 1.35, 0.58)
			return true
		"spectral_orbit":
			SpectralOrbit.activate(actor, rank, run, run.director if is_instance_valid(run) else null)
			return true
		"fan_of_knives", "whirling_axe", "impale", "shield_ricochet", "barrage", "bone_shrapnel", "big_arrow":
			handler = Projectiles
		"earthsplitter", "blade_dance", "earthquake", "bladestorm":
			handler = Martial
		"raise_dead", "soul_harvest", "corpse_explosion", "summon_demon":
			handler = Necromancy
		"arrow_rain", "meteor", "fire_tornado", "fire_nova", "flame_wall", "phoenix", "bone_prison":
			handler = Fields
		"fireball", "fire_ray", "bone_spear":
			handler = Spells
		_:
			return false
	var strike := Effects.commit(actor)
	var cast := Cast.new()
	stage.add_child(cast)
	cast.setup(world, actor, id, handler.new(), at, point, rank, 0, 1, false, strike, true, has_origin)
	return true
