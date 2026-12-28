extends RefCounted
## Drive a real weapon release in explicitly stepped combat rehearsals.
const Rules = preload("res://scripts/ability_rules.gd")
const Player = preload("res://scripts/roguelite/run_player.gd")

static func prepare(body, weapon: String, id: String) -> bool:
	var run: Player = body.roguelite
	if run == null:
		run = Player.new()
		body.add_child(run)
		run.bind(body, null, maxi(1, body.peer_id), 1, weapon)
	else:
		run.set_weapon(weapon)
	run.ability_levels.clear()
	body.rig.starter_choices = {}
	if Rules.is_starter(id) or Rules.primary_starter(body.rig) == id:
		body.rig.starter_choices = {Rules.primary_family(body.rig): id}
		if Rules.primary_starter(body.rig) != id:
			return false
	elif not run.gain_ability(id):
		return false
	run.apply_stats()
	# Only the desired rank-one skill succeeds. Rolls are in catalog order;
	# the staff starter is guaranteed and does not consume a roll.
	var prior := 0
	var candidates := 1
	var starter := Rules.primary_starter(body.rig)
	if not body.rig.staff_active and not Rules.on_shield_block(Rules.by_id(id)) and not starter.is_empty() and starter != id:
		candidates += 1
		if Rules.index_of(starter) < Rules.index_of(id): prior += 1
	var roll := [0]
	body.ability.roll_sample = func() -> float:
		var selected: bool = roll[0] == prior
		roll[0] = (roll[0] + 1) % candidates
		return 0.0 if selected else 1.0
	return true

static func loose(body) -> bool:
	if not body.combat.begin_draw():
		return false
	if not body.rig.is_crossbow():
		body.rig.advance_animation(body.rig.charge_seconds())
		body.combat.release_draw()
	return body.ability.active
