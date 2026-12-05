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
const Stamina = preload("res://scripts/stamina.gd")

const KITS := [
	["bow_short", "", ["twin_nock", "heron_flight", "barrage", "triple_volley", "rain_of_ash"]],
	["xbow_heavy", "", ["belfry_bolt"]],
	["staff_fire", "", ["fireball", "splinter_bolt", "orrery_seed", "cinder_lance", "fire_ray"]],
	["sword_short", "dagger_iron", ["crosscut", "silk_reprise", "double_slash", "three_strike"]],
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
	print("Standalone skill vs one hand; no AoE/procs/rotation. Mid = 2 Force/Quickening, 1 Light Hands.")
	print("Deep = max Force, Quickening, Light Hands, Overcharge, Battle Trance and fitting damage rows.")
	for stage in ["base", "mid", "deep"]:
		for kit in KITS:
			var main := str(kit[0])
			var off := str(kit[1])
			caster.rig.apply_loadout(State.build_loadout(main, off, {}, {}, true))
			var run := Run.new()
			var ranged := Run.Weapons.slot_of(main) == Run.Weapons.RANGED
			run.bind(caster, null, 1, -1, main if ranged else "", "" if ranged else main)
			if stage != "base":
				for id in ["focused_force", "quickening", "light_hands"]:
					run.engine.add_mod(id, 100 if stage == "deep" else (1 if id == "light_hands" else 2))
			if stage == "deep":
				for id in ["overcharge", "battle_trance", "arcane_focus", "arcane_surge", "shield_force", "momentum"]:
					if Run.Mods.row_fits_carrier(id, run.carrier_tags()):
						run.engine.add_mod(id, 100)
			run.apply_stats()
			print("\n%s %s/%s" % [stage, main, off])
			_print_basic(caster, run, "right")
			if caster.rig.has_melee("left"):
				_print_basic(caster, run, "left")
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
		damage *= float(plan.damage_scale) * float(run.ranged_profile.damage_mult)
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
	if Rules.is_starter(id):
		var row := Rules.by_id(id)
		var item: Dictionary = State.ITEMS.get(body.rig.held_off_id if Rules.type_of(row) == Rules.TYPE_SHIELD else body.rig.held_main_id, {})
		body.rig.starter_choices[Rules.starter_family_for_item(item)] = id
	body.rig.set_ability_loadout([] if Rules.is_starter(id) else [id])
	body.stamina = body.max_stamina
	target.health = target.max_health
	var slot := -1
	for index in Rules.slots_for(body.rig):
		if body.ability.definition(index).get("id", "") == id:
			slot = index
			break
	var press: Dictionary = body.try_ability(slot)
	if not press.ok:
		push_error("Probe could not cast %s: %s" % [id, press.message])
		failed = true
		return
	var duration: float = press.definition.duration
	var cooldown := float(body.ability.cooldowns[slot])
	var cost := float(body.max_stamina - body.stamina)
	# Deliver all authored beats synchronously. No real-time hits/misses or
	# regeneration can affect the sample between the press and this read.
	body.ability.advance(duration)
	var payload := float(target.max_health - target.health)
	var missiles: Array = effects.missiles()
	var rays: Array = effects.beams()
	for shot in missiles:
		payload += float(shot.damage)
		shot.free()
	for ray in rays:
		payload += float(ray.damage_per_second * ray.seconds)
		ray.free()
	var ward := Rules.ward(press.definition)
	if not ward.is_empty():
		print("  %s: %.0f%% redirect for %.1f s / %.2f s CD, %.0f stamina" % [id, 100.0 * float(ward.absorb), ward.seconds, cooldown, cost])
		return
	if payload <= 0.0:
		push_error("No hit/payload for %s" % id)
		failed = true
	# A cast locks the hands and stops stamina regeneration until it ends.
	var cycle := maxf(duration, cooldown)
	var sustained := maxf(cycle, duration + cost / Stamina.REGEN_PER_SECOND)
	print("  %s: %.2f HP/press, %.2f s CD, %.0f stamina, %.2f CD DPS, %.2f sustainable DPS" % [id, payload, cooldown, cost, payload / cycle, payload / sustained])
