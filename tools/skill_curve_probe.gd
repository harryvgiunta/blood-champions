extends SceneTree
## Run headless with --path . --script res://tools/skill_curve_probe.gd.
## One press against an unguarded target. Read launched payloads (all shafts
## land, full beam contact) or the target's actual health delta for blade beats.
## No random damage rows, external procs, DoT, headshots or extra AoE victims.

const Actor = preload("res://scripts/warband/warband_body.gd")
const Scene = preload("res://scripts/warband/warband_abilities.gd")
const Run = preload("res://scripts/roguelite/run_player.gd")
const Rules = preload("res://scripts/ability_rules.gd")
const State = preload("res://scripts/player_state.gd")
const Combat = preload("res://scripts/combat.gd")
const Attack = preload("proc_rehearsal.gd")

const KITS := [
	["bow_short", "", ["twin_nock", "heron_flight", "barrage", "triple_volley", "rain_of_ash"]],
	["xbow_heavy", "", ["belfry_bolt"]],
	["staff_fire", "", ["fireball", "splinter_bolt", "orrery_seed", "cinder_lance", "fire_ray"]],
	["sword_short", "", ["crosscut", "silk_reprise", "double_slash", "three_strike"]],
	["dagger_iron", "", ["needle_rush", "moth_stitch", "knife_work"]],
	["sword_great", "", ["fault_stamp", "meridian_fall", "spin_slash", "executioner"]],
	["axe_makeshift", "", ["amber_hew"]],
	["club_makeshift", "", ["cairn_choir"]],
	["javelin_iron", "", ["reedwake"]],
	["sword_short", "shield_kite", ["rim_hook", "tidegate", "shield_charge", "rebuke", "energy_shield"]],
]

var failed := false


func _initialize() -> void:
	call_deferred("_report")


func _fighter(world: Node3D, slot: int, at: Vector3):
	var body := Actor.new()
	body.slot = slot
	body.authoritative = true
	world.add_child(body)
	body.configure(slot + 1, "Probe", at)
	body.set_physics_process(false)
	body.set_process(false)
	body.rig.set_physics_process(false)
	body.combat.grounded = true
	return body


func _report() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var caster = _fighter(world, 0, Vector3.ZERO)
	var target = _fighter(world, 1, Vector3.FORWARD * 1.0)
	target.collision_layer = 2
	target.max_health = 10000.0
	caster.combat.target_mask = 2
	caster.combat.damage_enabled = true
	caster.combat.aim_point = target.global_position + Vector3.UP
	var effects := Scene.new()
	world.add_child(effects)
	effects.setup(world, null)
	effects.bind_body(caster)
	await physics_frame
	print("Rank-one attacks against one target, including the guaranteed staff starter. Mid = two Focused Force stacks.")
	print("Deep = capped Focused Force, Overcharge and compatible damage modifiers.")
	for stage in ["base", "mid", "deep"]:
		for kit in KITS:
			var main := str(kit[0])
			var off := str(kit[1])
			caster.rig.apply_loadout(State.build_loadout(main, off, {}))
			var run := Run.new()
			run.bind(caster, null, 1, 1, main)
			if stage != "base":
				run.engine.add_mod("focused_force", 100 if stage == "deep" else 2)
			if stage == "deep":
				for id in ["overcharge", "arcane_focus", "arcane_surge", "shield_force", "momentum"]:
					if Run.Mods.row_fits_carrier(id, run.carrier_tags()):
						run.engine.add_mod(id, 100)
			run.apply_stats()
			print("\n%s %s/%s" % [stage, main, off])
			if not caster.rig.staff_active: _print_basic(caster, run, "right")
			for id in kit[2]:
				_sample(caster, target, effects, str(id))
			run.unbind()
			run.free()
	world.free()
	print("SKILL_CURVE_PROBE complete=", not failed)
	quit(1 if failed else 0)


func _print_basic(body, run, hand: String) -> void:
	var rig = body.rig
	if rig.weapon == "bow":
		var plan: Dictionary = run.fire_plan(Vector3.ZERO, Vector3.FORWARD)
		var damage := Combat.damage_for(rig.bow_index, 1.0, rig.ranged_scale(), rig.flat_bonus("flat_ranged"))
		damage *= float(plan.damage_scale) * float(run.active_profile().damage_mult)
		var cycle: float = rig.charge_seconds() + rig.release_seconds() + rig.recover_seconds()
		print("  full draw: %.2f HP / %.3f s = %.2f DPS" % [damage, cycle, damage / cycle])
		return
	for variant in ["overhead", "stab"]:
		var damage: float = rig.melee_damage(hand) * rig.variant_damage_scale(hand, variant)
		damage = body.roguelite_melee_swing(damage, hand, variant).damage
		var seconds: float = rig._duration_for(hand, variant)
		print("  %s %s: %.2f HP / %.3f s = %.2f DPS" % [hand, variant, damage, seconds, damage / seconds])


func _sample(body, target, effects, id: String) -> void:
	body.ability.reset()
	Attack.prepare(body, id, body.rig.held_main_id)
	body.stamina = body.max_stamina
	target.health = target.max_health
	if body.rig.weapon == "bow":
		if not body.combat.begin_draw():
			push_error("Probe refused bow draw")
			failed = true
			return
		for _frame in ceili(body.rig.charge_seconds() * 60.0) + 2:
			body.rig.advance_animation(1.0 / 60.0)
	var performed := []
	var record := func(key, _data): performed.append(key)
	var observe_layer := func(layer): layer.activated.connect(record)
	body.ability.activated.connect(record)
	body.ability.layer_started.connect(observe_layer)
	var accepted := Attack.perform(body, id)
	body.ability.activated.disconnect(record)
	body.ability.layer_started.disconnect(observe_layer)
	if not accepted or id not in performed:
		push_error("Combat action did not perform " + id)
		failed = true
		return
	var definition := Rules.by_id(id)
	var duration := float(definition.duration)
	# Deliver all authored beats synchronously. No real-time hits/misses or
	# regeneration can affect the sample between the press and this read.
	body.ability.advance(maxf(duration, body.ability.duration) / body.ability.playback_rate + 0.01)
	var payload := float(target.max_health - target.health)
	var missiles: Array = effects.missiles()
	var rays: Array = effects.beams()
	for shot in missiles:
		payload += float(shot.damage)
		shot.free()
	for ray in rays:
		payload += float(ray.damage_per_second * ray.seconds)
		ray.free()
	var ward := Rules.ward(definition)
	if not ward.is_empty():
		print("  %s: %.0f%% redirect for %.1f s" % [id, 100.0 * float(ward.absorb), ward.seconds])
		return
	if payload <= 0.0:
		push_error("No hit/payload for %s" % id)
		failed = true
	print("  %s: %.2f HP per attack, primary plus any staff layer; performed %s" % [id, payload, str(performed)])
