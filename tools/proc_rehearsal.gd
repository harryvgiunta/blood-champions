extends RefCounted
## Deterministic equipment and rolls for filming a live weapon attack or shield block.
## Does not call the ability runner's activation routine or synthesize its cues.
const Rules = preload("res://scripts/ability_rules.gd")
const Combat = preload("res://scripts/combat.gd")
const Run = preload("res://scripts/roguelite/run_player.gd")
const State = preload("res://scripts/player_state.gd")

static func prepare(actor, id: String, main: String, player_id: int = 1) -> void:
	var run = actor.roguelite
	if run == null:
		run = Run.new()
		actor.add_child(run)
		run.bind(actor, null, 1, player_id, main)
	else:
		run.set_weapon(main)
	run.ability_levels.clear()
	actor.rig.starter_choices.clear()
	if id.is_empty():
		actor.ability.roll_sample = func(): return 1.0
		return
	var item: Dictionary = State.ITEMS.get(main, {})
	if id in Rules.starter_options_for_item(item):
		actor.rig.starter_choices[Rules.starter_family_for_item(item)] = id
	# Exercise the actual choice at rank one. A higher rank would change not
	# only the selection order but also the wound and travel under review.
	var starter := Rules.primary_starter(actor.rig)
	if starter != id:
		run.gain_ability(id)
	var samples: Array[float] = []
	var shield_block := Rules.on_shield_block(Rules.by_id(id))
	for candidate: Dictionary in Rules.ABILITIES:
		var key := str(candidate.id)
		if (key != starter and key != id) or not Rules.fits_rig(candidate, actor.rig): continue
		if Rules.on_shield_block(candidate) != shield_block: continue
		if actor.rig.staff_active and (key == starter or not Rules.is_spell(candidate)): continue
		samples.append(0.0 if key == id else 1.0)
	var cursor := [0]
	actor.ability.roll_sample = func():
		var value: float = samples[cursor[0] % samples.size()]
		cursor[0] += 1
		return value

static func perform(actor, id: String) -> bool:
	if Rules.on_shield_block(Rules.by_id(id)):
		var forward: Vector3 = -actor.rig.global_basis.z
		actor.set_block(true, forward)
		var outcome: int = actor.receive_melee(10.0, -1, actor.global_position + forward)
		actor.set_block(false, Vector3.ZERO)
		return outcome == Combat.DEFENSE_BLOCK and actor.ability.active_id == id
	if actor.rig.staff_active:
		return actor.combat.begin_staff()
	if actor.rig.weapon == "bow":
		if actor.rig.is_crossbow(): return actor.combat.begin_draw() and actor.ability.active
		if actor.rig.draw_amount < 0.98: return false
		actor.combat.release_draw()
		return actor.ability.active
	return actor.combat.begin_melee("right", "overhead")
