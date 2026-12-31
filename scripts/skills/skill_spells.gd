extends RefCounted
## Active spell-skill handler for spells promoted from random weapon procs:
## Fireball, Bone Spear, and Fire Ray. Reuses the game's existing SpellProjectile
## and FireRay nodes so visuals, shields, piercing, and elemental marks stay unified.

const AbilityRules = preload("res://scripts/ability_rules.gd")
const SpellProjectile = preload("res://scripts/spell_projectile.gd")
const ProcEngine = preload("res://scripts/roguelite/proc_engine.gd")
const FireRay = preload("res://scripts/fire_ray.gd")
const Feedback = preload("res://scripts/skills/skill_feedback.gd")
const Sfx = preload("res://scripts/audio/sfx.gd")

var _done := false
var _beam: Node3D


func begin(c) -> void:
	if not c.actor.authoritative:
		_done = true
		return
	var def := AbilityRules.by_id(c.id)
	if def.is_empty():
		_done = true
		return
	match c.id:
		"fireball": Sfx.play("cinder_loose", c.origin)
		"bone_spear": Sfx.play("marrow", c.origin)
		"fire_ray": Sfx.play("ray", c.origin)
		_:
			_done = true
			return
	var abilities = c.world.get("abilities") if is_instance_valid(c.world) else null
	if is_instance_valid(abilities) and abilities.has_method("launch_skill_spell"):
		var origin_at: Vector3 = c.origin if c.pinned_origin else Vector3.INF
		var launched: Node3D = abilities.launch_skill_spell(c.actor, c.id, c.level, c.aim_point, c.strike, origin_at)
		if c.id == "fire_ray" and is_instance_valid(launched):
			_beam = launched
			return
		_done = true
		return
	# Standalone fallback (e.g. unit test without WarbandAbilities node).
	var effect: Dictionary = def.get("effect", {})
	var bonus := maxi(0, c.level - 1)
	var per_level_dmg := 0.09 if c.id == "bone_spear" else (0.05 if c.id == "fire_ray" else 0.07)
	var rank_bonus := ProcEngine.diminish(per_level_dmg * float(bonus), 0.50, 0.55)
	var base_damage: float = AbilityRules.damage_for(def, c.actor.rig) * (1.0 + rank_bonus)
	if is_instance_valid(c.run) and c.run.has_method("weapon_base_damage"):
		var spell_wep_base := float(c.run.weapon_base_damage("right"))
		if spell_wep_base > 0.0:
			var is_staff: bool = str(c.run.active_profile().get("item_kind", "")) == "staff"
			var eff_spell_base := spell_wep_base if is_staff else minf(spell_wep_base, 34.0)
			base_damage *= clampf(eff_spell_base / 50.0, 0.28, 1.35)
	var element := str(def.get("element", "fire"))
	var plan: Dictionary = c.run.spell_plan(base_damage, "staff", element) if is_instance_valid(c.run) else {}
	var damage: float = float(plan.get("damage", base_damage * c._power))
	if c.id == "fireball" or c.id == "bone_spear":
		var shot := SpellProjectile.new()
		shot.kind = str(effect.get("projectile", c.id))
		shot.performance_id = c.id
		shot.element = element
		shot.strike = c.strike
		shot.shooter = c.actor
		shot.source_id = int(c.actor.slot)
		shot.crit = bool(plan.get("crit", false))
		shot.proc_coeff = float(plan.get("proc", 1.0))
		if is_instance_valid(c.run):
			shot.on_hit = c.run.hit_hook({}, element)
			shot.bounces = int(plan.get("bounces", 0))
			shot.bounce_scale = c.run.engine.hop_scale()
			if is_instance_valid(c.run.director):
				shot.bounce_provider = Callable(c.run.director, "bounce_target")
		c.get_parent().add_child(shot)
		var excluded: Array[RID] = []
		if c.actor is CollisionObject3D:
			excluded.append(c.actor.get_rid())
		var speed := float(effect.get("speed", 24.0)) * float(plan.get("speed", 1.0))
		var base_radius := float(effect.get("radius", 0.0))
		var radius := (base_radius + 0.14 * float(bonus) + float(plan.get("radius", 0.0))) if base_radius > 0.0 else 0.0
		var pierce := int(effect.get("pierce", 0)) + (bonus if c.id == "bone_spear" else 0) + int(plan.get("pierce", 0))
		shot.launch(c.origin, c.direction, speed, damage, excluded, 1 | 2, true, c.origin, radius, pierce, false)
		shot.source_rig = c.actor.rig
		if radius > 0.0 and is_instance_valid(c.actor.combat):
			var combat_ref = c.actor.combat
			shot.detonated.connect(func(centre: Vector3, _dir: Vector3) -> void:
				if is_instance_valid(shot) and is_instance_valid(combat_ref):
					combat_ref.ability_blast(centre, shot.blast_radius, shot.damage,
						float(effect.get("stagger", 0.0)), shot._victims, shot.element, shot.strike))
		_done = true
		return
	if c.id == "fire_ray":
		var dps := damage * 0.90
		var held_channel: bool = not bool(c.actor.get("is_boy")) and not bool(c.pinned_origin) \
			and not str(c.actor.get("fire_ray_held_slot")).is_empty()
		var life := FireRay.CHANNEL_MAX_SECONDS if held_channel else (1.05 + 0.08 * float(bonus))
		var tick := float(effect.get("tick_seconds", 0.2))
		var reach := 13.5 + 0.50 * float(bonus)
		var radius := maxf(0.05, 0.34 + 0.02 * float(bonus) + float(plan.get("radius", 0.0)) * 0.5)
		var max_targets := 3 + floori(float(bonus) / 3.0) + int(plan.get("pierce", 0))
		var ray := FireRay.new()
		ray.ability_id = "fire_ray"
		ray.strike = c.strike
		c.get_parent().add_child(ray)
		var actor_ref = c.actor
		if held_channel:
			var drain_rate := FireRay.CHANNEL_STAMINA_PER_SECOND * maxf(0.50, 1.0 - 0.04 * float(bonus))
			ray.set_channel_mode(drain_rate)
			actor_ref.set("fire_ray_channeling", true)
			ray.tree_exiting.connect(func() -> void:
				if is_instance_valid(actor_ref):
					actor_ref.set("fire_ray_channeling", false), CONNECT_ONE_SHOT)
			ray.set_hold_source(func() -> bool:
				return is_instance_valid(actor_ref) and actor_ref.alive and not actor_ref.downed \
					and (actor_ref.combat == null or actor_ref.combat.stagger_time <= 0.0) \
					and (actor_ref.roll == null or not actor_ref.roll.active) \
					and not str(actor_ref.get("fire_ray_held_slot")).is_empty() \
					and float(actor_ref.get("stamina")) > 0.0)
		else:
			ray.set_hold_source(func() -> bool:
				return is_instance_valid(actor_ref) and actor_ref.alive and not actor_ref.downed \
					and (actor_ref.combat == null or actor_ref.combat.stagger_time <= 0.0))
		ray.launch(c.actor, c.actor.combat, c.actor.rig, dps, life, tick, reach, radius, float(effect.get("stagger", 0.0)), max_targets)
		ray.open_ink(ray.beam_origin, ray.beam_direction)
		_beam = ray
		return
	_done = true


func step(_c, _dt: float) -> bool:
	if _done:
		return true
	if _beam == null or not is_instance_valid(_beam) or _beam.is_queued_for_deletion():
		return true
	return false
