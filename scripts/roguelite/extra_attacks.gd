extends RefCounted
## Earned attacks share the ordinary combat path, serialized on the host. Pending
## work is a count, not one allocated node/closure per recursive proc. There is
## deliberately no chain or queue cap; every descendant stays at 5x normal rate.
const RATE := 5.0
var pending := 0
var active := false
var _field := -1
var _seed := 0
var _weapon := ""
var _variant := "diagonal_right"
var _staff_melee := false

func enqueue(run, count: int) -> void:
	if count <= 0 or not _can_run(run):
		return
	if (pending > 0 or active) and not _same_attack_context(run):
		_stop(run)
	if pending == 0 and not active:
		_field = run.director._floor_serial
		_seed = run.director.run_seed
		_weapon = run.body.rig.held_main_id
		_staff_melee = run.body.rig.staff_active and run.body.combat.staff_melee
	pending += count

func clear(run) -> void:
	pending = 0
	active = false
	if is_instance_valid(run.body) and is_instance_valid(run.body.rig):
		run.body.rig.extra_attack_rate = 1.0

func _can_run(run) -> bool:
	return is_instance_valid(run.body) and run.body.is_inside_tree() \
		and run.body.authoritative and run.body.alive and not run.body.downed \
		and is_instance_valid(run.director) and not run.director.is_client() \
		and run.director.run_active and run.director.players.get(run.peer_id) == run \
		and is_instance_valid(run.director.stage) and run.director.stage.contains(run.body.global_position) \
		and run.body.combat.stagger_time <= 0.0 and not run.body.combat.blocking \
		and not run.body.rig.is_consuming()

func _same_attack_context(run) -> bool:
	return run.director._floor_serial == _field and run.director.run_seed == _seed \
		and run.body.rig.held_main_id == _weapon

func _stop(run) -> void:
	var interrupt := active
	clear(run)
	if interrupt and is_instance_valid(run.body):
		run.body.combat.stop()

func advance(run, _delta: float) -> void:
	if pending == 0 and not active:
		return
	if not _can_run(run) or not _same_attack_context(run):
		_stop(run)
		return
	var body = run.body
	var rig = body.rig
	if active:
		if rig.weapon == "bow" and rig.phase == "HOLDING" and not rig.charge_frozen:
			body.combat.release_draw()
		if body.ability.active or rig.phase != "READY" or rig.is_melee():
			return
		active = false
		rig.extra_attack_rate = 1.0
	if pending == 0 or body.ability.active or not rig.hands_ready_for_action() or rig.is_melee():
		return
	body.update_combat_cover_side()
	rig.extra_attack_rate = RATE
	pending -= 1
	active = true
	var accepted := false
	if rig.staff_active and not _staff_melee:
		accepted = body.combat.begin_staff()
	elif rig.weapon == "bow":
		accepted = body.combat.begin_draw()
	elif rig.weapon in ["sword", "dagger", "dual"]:
		accepted = body.combat.begin_melee("right", _variant)
	if accepted:
		if rig.weapon != "bow" and (not rig.staff_active or _staff_melee):
			_variant = "diagonal_left" if _variant == "diagonal_right" else "diagonal_right"
	else:
		pending += 1
		active = false
		rig.extra_attack_rate = 1.0
