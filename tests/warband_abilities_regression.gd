extends SceneTree
## Weapon-triggered actions, passive HUD ranks, guard input and authoritative spell receipts.

const Actor = preload("res://scripts/warband/warband_body.gd")
const State = preload("res://scripts/player_state.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const ControllerScript = preload("res://scripts/warband/possession_controller.gd")
const HudScript = preload("res://scripts/warband/warband_hud.gd")
const Skills = preload("res://scripts/skills/skill_rules.gd")
const AbilitiesScript = preload("res://scripts/warband/warband_abilities.gd")
const CameraRig = preload("res://scripts/warband/possession_camera.gd")
const Director = preload("res://scripts/roguelite/run_director.gd")
const ProcFixture = preload("res://tests/combat_proc_fixture.gd")
const Ink = preload("res://scripts/vfx/action_ink.gd")
const Ember = preload("res://scripts/vfx/schools/ember_mantle.gd")

## Replace only the socket. Exercise the real sender, director dispatch and
## receiver. Drive pose snapshots separately from solved flight/contact receipts.
class StaffWire extends RefCounted:
	var peers := 1
	var sent := 0
	var pending: Array[Dictionary] = []
	var guest
	func role() -> String:
		return "host"
	func peer_count() -> int:
		return peers
	func send_roguelite_event(event: Dictionary) -> void:
		sent += 1
		pending.append(event)
	func last_beat(beat: String) -> Dictionary:
		for i in range(pending.size() - 1, -1, -1):
			if pending[i].get("beat") == beat: return pending[i]
		return {}
	func deliver() -> void:
		for event in pending:
			guest.apply_event(event)
		pending.clear()

class StaffScene extends Node3D:
	var flow: Dictionary
	var abilities
	var roguelite

const ARMOR := {"head": 0, "chest": 0, "hands": 0, "legs": 0, "feet": 0}

var checks := 0
var failures := 0


func _initialize() -> void:
	call_deferred("run")


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
		print("WARBAND_ABILITIES_FAIL  ", message)


func _on_watchdog() -> void:
	check(false, "the regression did not finish in time")
	print("WARBAND_ABILITIES_REGRESSION checks=", checks, " failures=", failures)
	quit(1)


func key_event(code: Key, pressed: bool, shift: bool = false) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = pressed
	event.shift_pressed = shift
	return event




func mouse_event(button: MouseButton, pressed: bool) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	return event




## A real arena body with its own rig, built the way the campaign spawns one.
func fighter(parent: Node3D, index: int, at: Vector3) -> Node3D:
	var actor := Actor.new()
	actor.slot = index
	actor.authoritative = true
	parent.add_child(actor)
	actor.configure(index + 1, "Probe", at)
	actor.set_process(false)
	actor.rig.set_physics_process(false)
	actor.set_physics_process(false)
	actor.combat.set_motion(Vector3.ZERO, false, true)
	actor.combat.target_mask = 1 | 2
	actor.combat.damage_enabled = true
	# A bare harness has no floor to stand on; the skills only ask that the body
	# is not falling.
	actor.combat.grounded = true
	return actor


func run() -> void:
	var watchdog := create_timer(30.0)
	watchdog.timeout.connect(_on_watchdog)
	var world := Node3D.new()
	world.name = "World"
	root.add_child(world)
	var actor := fighter(world, 0, Vector3.ZERO)
	actor.rig.apply_loadout(State.build_loadout("", "", ARMOR))
	check(str(actor.rig.weapon) == "none", "an empty main hand holds nothing, got %s"
		% str(actor.rig.weapon))
	check(AbilityRules.primary_starter(actor.rig).is_empty() and not actor.combat.begin_melee("right", "diagonal_right"),
		"empty hands cannot trigger a weapon technique")

	var controller := ControllerScript.new()
	controller.name = "Controller"
	controller.auto_simulate = false
	world.add_child(controller)
	controller.active_actor = actor
	_check_input_and_medicine(controller, actor)
	_check_hud(world, actor)
	_check_guard_and_view(controller, actor, world)
	await _check_ability_node(world, actor, controller)
	await _check_staff_wire(world)

	world.queue_free()
	print("WARBAND_ABILITIES_REGRESSION checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)


func _check_input_and_medicine(controller, actor) -> void:
	actor.rig.apply_loadout(State.build_loadout("bow_short", "", ARMOR))
	check(ProcFixture.prepare(actor, "bow_short", "barrage"), "the archer owns Barrage")
	for shifted in [false, true]:
		controller._unhandled_input(key_event(KEY_1, true, shifted))
		controller._input(key_event(KEY_1, false, shifted))
	check(not actor.ability.active, "number keys do not activate the earned proc")

	# A dressing is bought, not free: the body is the gate - an empty pack refuses,
	# a whole body refuses, and a spent dose keeps its cooldown. The band's own
	# stock is the `Warband` autoload.
	var pack = root.get_node_or_null("Warband")
	check(pack != null, "the warband's books are up, where the medicine is counted")
	if pack != null:
		pack.supplies["bandage"] = 0
		pack.supplies["potion"] = 0
	actor.health = actor.max_health
	check(not actor.try_consume("bandage"), "an empty pack refuses a bandage")
	check(not actor.try_consume("potion"), "an empty pack refuses a draught")

	# With a stocked pack the body's own refusal answers instead, and the dose is
	# kept: a whole body wastes no bandage.
	if pack != null:
		pack.supplies["bandage"] = 3
		pack.supplies["potion"] = 2
	actor.health = actor.max_health
	check(not actor.try_consume("bandage"), "a whole body refuses a bandage")
	check(not actor.try_consume("potion"), "a whole body refuses a draught")
	if pack != null:
		check(pack.supply_count("bandage") == 3 and pack.supply_count("potion") == 2,
			"a refused dose is never spent, got %d bandages / %d potions"
			% [pack.supply_count("bandage"), pack.supply_count("potion")])

	# A wound takes the dose only from a body standing on its feet with stock in
	# the pack, and a dose starts the catalogue's own cooldown on that medicine.
	# This harness has no floor under the body, so the standing gate itself is the
	# refusal here; the clock and the catalogue's figure are checked directly.
	actor.health = actor.max_health * 0.5
	check(float(actor.get("consume_ready").get("bandage", -1.0)) == 0.0,
		"a fresh body has its dressing ready")
	check(is_equal_approx(actor._consume_cooldown("bandage"), 9.0), "a bandage keeps its nine-second timer")
	check(is_equal_approx(actor._consume_cooldown("potion"), 12.0), "a potion keeps its twelve-second timer")
	var stocked := 0
	if pack != null:
		stocked = pack.supply_count("bandage")
	check(not actor.try_consume("bandage"),
		"a body with no floor under it takes no dressing")
	if pack != null:
		check(pack.supply_count("bandage") == stocked,
			"and a refused dose is never spent, got %d of %d"
			% [pack.supply_count("bandage"), stocked])
	# A spent dose is gated by the clock the dose itself set.
	actor.consume_ready["bandage"] = 5.0
	check(not actor.try_consume("bandage"),
		"a spent dressing refuses until its clock runs out")
	actor.consume_ready["bandage"] = 0.0
	actor.ability.cancel()
	actor.rig.end_consumable()
	actor.consume_kind = ""
	actor.ability.reset()
	actor.rig.apply_loadout(State.build_loadout("", "", ARMOR))
	actor.stamina = actor.max_stamina


## Health and passive emblems describe the same character.
func _check_hud(world: Node3D, actor) -> void:
	actor.rig.apply_loadout(State.build_loadout("dagger_iron", "shield_buckler", ARMOR))
	check(ProcFixture.prepare(actor, "dagger_iron", "shield_bash") and actor.roguelite.gain_ability("shield_bash"),
		"the dagger and board carrier earns a second shield rank")
	var hud := HudScript.new()
	hud.name = "Hud"
	world.add_child(hud)
	hud.set_body(actor, "Probe", 1)
	var bar: ProgressBar = hud.stamina_bar()
	check(bar != null, "the HUD owns a stamina bar")
	if bar != null:
		check(bar.max_value > 0.0, "the stamina bar has a positive maximum")
		check(is_equal_approx(bar.max_value, float(actor.max_stamina)),
			"the stamina bar reads the body's maximum, got %.1f vs %.1f"
			% [bar.max_value, float(actor.max_stamina)])
		check(is_equal_approx(bar.value, float(actor.stamina)),
			"the stamina bar reads the body's stamina, got %.1f vs %.1f"
			% [bar.value, float(actor.stamina)])
	var ranks := {}
	for tile in hud.passive_tiles():
		ranks[tile.id] = tile.level
		check(tile.icon != null and tile.tooltip_text.contains("Rank %d" % tile.level), "the emblem reports its visible rank")
	check(ranks == {"quick_stab": 1, "shield_bash": 2},
		"HUD shows the dagger starter and the earned shield bash rank: %s" % ranks)
	var thrower := fighter(world, 2, Vector3(4, 0, 0))
	thrower.rig.apply_loadout(State.build_loadout("axe_makeshift", "", ARMOR))
	thrower.skill_f_id = "ember_edge"
	hud.set_body(thrower)
	var primary := hud._skill_slots[0]
	var secondary := hud._skill_slots[1]
	check(primary.find_child("Key", true, false).text == "F" and secondary.find_child("Key", true, false).text == "G",
		"the skill HUD identifies the two hotkeys in slot order")
	check(primary.art.is_visible_in_tree() and primary.title.text == Skills.title("throw")
		and secondary.art.is_visible_in_tree() and secondary.title.text == Skills.title("ember_edge")
		and primary.level.text == "Lv 1" and secondary.level.text == "Lv 1",
		"switching bodies restores both of the new champion's skills and levels")
	var duration := Skills.cooldown("throw")
	var ember_duration := Skills.cooldown("ember_edge")
	check(thrower.combat.begin_throw(true), "the secondary skill starts independently")
	hud._refresh_body()
	check(primary.timer.text == "READY" and primary.sweep.remaining == 0.0
		and secondary.timer.text.to_float() == ember_duration and secondary.sweep.remaining == 1.0,
		"G opens its shutter without putting F on cooldown")
	check(thrower.combat.begin_throw(), "the thrower launches on press")
	hud._refresh_body()
	check(primary.timer.text.to_float() == duration and primary.sweep.remaining == 1.0,
		"Throw counts down immediately with a full shutter")
	var guest := Actor.new()
	world.add_child(guest)
	thrower.rig.advance_animation(1.5)
	thrower.combat.advance(1.5)
	thrower.rig.apply_loadout(State.build_loadout("bow_short", "", ARMOR))
	guest.apply_snapshot(thrower.snapshot(), 1)
	hud.set_body(guest)
	check(primary.timer.is_visible_in_tree() and primary.timer.text.to_float() == duration - 1.5
		and secondary.timer.text.to_float() == ember_duration - 1.5
		and is_equal_approx(primary.sweep.remaining, 1.0 - 1.5 / duration)
		and is_equal_approx(secondary.sweep.remaining, 1.0 - 1.5 / ember_duration),
		"a joining guest sees each partial sweep at its own rate after a weapon swap")
	thrower.combat.advance(duration)
	guest.apply_snapshot(thrower.snapshot(), 2)
	hud._refresh_body()
	check(primary.timer.text == "READY" and primary.sweep.remaining == 0.0 and secondary.sweep.remaining > 0.0,
		"the guest clears only the expired timer and sweep")
	check(ProcFixture.prepare(thrower, "bow_short", "barrage"), "the archer has a separate starter")
	hud.set_body(thrower)
	var designs := {}
	for id: String in Skills.IDS:
		thrower.skill_id = id
		hud._refresh_body()
		var icon := primary.art.texture
		check(primary.title.text == Skills.title(id) and icon != null and not designs.has(icon),
			"changing the equipped skill updates the name and shows distinct art: " + id)
		designs[icon] = true
	thrower.roguelite.engine.add_mod("level_up_skill", 2)
	hud._refresh_body()
	check(primary.level.text == "Lv 3" and secondary.level.text == "Lv 3",
		"a live rank change applies to both bindings independently of passive ranks")
	thrower.skill_id = "fly"
	thrower.ember_edge.activate(thrower, 3, 1)
	hud._refresh_body()
	check(not primary.active.visible and secondary.active.is_visible_in_tree()
		and secondary.active.text.contains("7.0s") and secondary.sweep.remaining > 0.0,
		"Ember Edge on G shows its live effect alongside its recharge without lighting Fly on F")
	thrower.skill_f_id = "fly"
	thrower.skill_id = "ember_edge"
	thrower.ember_edge.activate(thrower, 3, 1)
	hud._refresh_body()
	check(primary.active.is_visible_in_tree() and not secondary.active.visible,
		"the live badge follows the skill when the two bindings trade places")
	thrower.ember_edge.clear(thrower)
	hud._refresh_body()
	check(not primary.active.visible, "clearing Ember Edge removes its timer")
	hud.set_body(null)
	check(not primary.art.is_visible_in_tree() and not secondary.art.is_visible_in_tree(),
		"a spectator has no equipped actions")
	guest.free()
	thrower.free()
	check(hud.passive_tiles().is_empty(), "removing the body clears its emblems")
	_check_defense_notice(world, hud)
	hud.queue_free()


func _check_defense_notice(world: Node3D, hud: HudScript) -> void:
	var guard = fighter(world, 3, Vector3(8, 0, 0))
	guard.rig.apply_loadout(State.build_loadout("sword_short", "shield_buckler", ARMOR))
	var notice := hud.get_node("Root/DefenseNotice") as Label
	hud.set_body(guard)
	hud.set_status("Other notice", 3.0)
	var front: Vector3 = guard.global_position + Vector3.FORWARD
	guard.set_block(true, Vector3.FORWARD)
	check(not guard.block_ranged(Vector3.FORWARD, 99, null, front) and not notice.visible,
		"neither raising a guard nor a rejected rear shot shows a block")
	guard.receive_melee(10.0, 99, front)
	check(notice.is_visible_in_tree() and hud.status_line() == "Other notice", "a stopped strike confirms without replacing the status")
	hud._process(0.6)
	check(notice.visible and notice.modulate.a < 1.0, "the block fades")
	guard.block_ranged(Vector3.BACK, 99, null, front)
	hud._process(0.2)
	check(notice.visible and notice.modulate.a == 1.0, "a projectile refreshes the fading notice")
	var guest := Actor.new()
	world.add_child(guest)
	hud.set_body(guest)
	guest.apply_snapshot(guard.snapshot(), 1)
	check(not notice.visible, "changing fighters and joining mid-guard do not replay old blocks")
	guard.receive_melee(10.0, 99, front)
	check(not notice.visible, "another fighter's block stays off the local HUD")
	var packet: Array = bytes_to_var(var_to_bytes(guard.pack_body_snapshot()))
	guest.apply_snapshot(Actor.unpack_body_snapshot(packet), 2)
	check(notice.visible, "a guest sees the host-confirmed block")
	hud._process(1.0)
	guest.apply_snapshot(guard.snapshot(), 3)
	check(not notice.visible, "repeated snapshots do not restart an expired notice")
	hud.set_body(guard)
	guard.set_block(false, Vector3.ZERO)
	guard.rig.apply_loadout(State.build_loadout("sword_short", "", ARMOR))
	guard.set_block(true, Vector3.FORWARD)
	check(guard.receive_melee(5.0, 99, front) == Actor.Combat.DEFENSE_PARRY
		and notice.is_visible_in_tree() and notice.text == "Parry!", "a timed sword parry confirms the actual outcome")
	var parry := Actor.unpack_body_snapshot(bytes_to_var(var_to_bytes(guard.pack_body_snapshot())))
	hud.set_body(guest)
	guest.apply_snapshot(parry, 4)
	check(notice.visible and notice.text == "Parry!", "a guest sees the confirmed parry, not a block")
	hud._process(1.0)
	guest.apply_snapshot(parry, 5)
	check(not notice.visible, "a repeated parry snapshot cannot revive the notice")
	hud.set_body(guard)
	guard.receive_melee(5.0, 99, front)
	guard.combat.advance(Actor.Combat.PARRY_WINDOW + 0.01)
	guard.receive_melee(5.0, 99, front)
	check(notice.visible and notice.text == "Blocked!", "holding guard past the window replaces Parry! with Blocked!")
	hud.set_body(guest)
	guest.apply_snapshot(guard.snapshot(), 6)
	check(notice.visible and notice.text == "Blocked!", "two defenses in one network interval show the latest outcome")
	hud.set_body(null)
	check(not notice.visible, "spectating clears the last block")
	guest.free()
	guard.free()


func _check_guard_and_view(controller, actor, world: Node3D) -> void:
	controller._unhandled_input(mouse_event(MOUSE_BUTTON_RIGHT, true))
	check(bool(actor.combat.blocking), "RMB raises the guard")
	controller._input(mouse_event(MOUSE_BUTTON_RIGHT, false))
	check(not bool(actor.combat.blocking), "releasing RMB drops the guard")

	var rig := CameraRig.new()
	rig.name = "Sight"
	world.add_child(rig)
	controller.camera_rig = rig
	rig.yaw = PI * 0.5
	rig.follow(actor, true)
	controller._drive(actor)
	check(actor.view_right.is_equal_approx(Vector3.FORWARD), "strafe follows camera yaw")
	var before: Dictionary = rig.aim_ray()
	controller._unhandled_input(key_event(KEY_X, true))
	rig.update(1.0)
	controller._drive(actor)
	var after: Dictionary = rig.aim_ray()
	check((after.origin - before.origin).dot(Vector3.FORWARD) < -0.5 and after.direction.is_equal_approx(before.direction),
		"X moves the eye across the body without turning the aim ray")
	check(actor.view_right.is_equal_approx(Vector3.FORWARD), "swapping shoulders does not reverse strafe")
	rig.yaw = -PI * 0.5
	controller._drive(actor)
	check(actor.view_right.is_equal_approx(Vector3.BACK), "turning the camera turns strafe")
	controller.camera_rig = null
	rig.queue_free()


## The scene half: binding is idempotent, a cue on the authority spawns one
## projectile, and a replica's cue is ignored.
func _check_ability_node(world: Node3D, actor, controller) -> void:
	var abilities = AbilitiesScript.new()
	abilities.name = "WarbandAbilities"
	world.add_child(abilities)
	abilities.setup(world, controller)
	abilities.bind_body(actor)
	abilities.bind_body(actor)
	check(abilities.bound_bodies().size() == 1,
		"binding one body twice leaves one connection, got %d"
		% abilities.bound_bodies().size())

	actor.rig.apply_loadout(State.build_loadout("bow_short", "", ARMOR))
	check(ProcFixture.prepare(actor, "bow_short", "barrage"), "the bow can perform Barrage")
	check(ProcFixture.loose(actor) and actor.ability.active_id == "barrage", "a charged shot becomes Barrage")
	actor.ability.advance(0.85 / actor.ability.playback_rate)
	check(actor.ability.active, "the replica check samples a live Barrage before recovery")
	check(abilities.missiles().size() == 6,
		"the barrage releases six sequential arrows, got %d" % abilities.missiles().size())

	# A body that does not own the simulation must not spawn a second one, even
	# if its runner is still holding the skill.
	actor.authoritative = false
	actor.ability.cue.emit("barrage", "shot", 1)
	check(abilities.missiles().size() == 6,
		"a replica's cue spawns nothing, got %d" % abilities.missiles().size())
	actor.authoritative = true
	actor.ability.cancel()

	# A staff cast resolves through the same node: the spell projectile is the
	# seventh missile, and its blast is wired to the body's own combat.
	actor.rig.apply_loadout(State.build_loadout("staff_fire", "", ARMOR))
	check(ProcFixture.prepare(actor, "staff_fire", "fireball"), "the staff carries Fireball")
	check(actor.combat.begin_staff(), "the staff attack starts Fireball")
	actor.ability.advance(0.6)
	check(abilities.missiles().size() == 7,
		"the cast cue spawns the spell, got %d missiles" % abilities.missiles().size())
	actor.ability.cancel()

	# Another release without a new draw cannot start a skill or spawn another bolt.
	actor.combat.release_draw()
	check(abilities.missiles().size() == 7, "a stray release after a cast has no projectile")
	_check_starter_venom(world, actor, abilities)
	await _check_fire_ray(world, actor, abilities)
	_check_tagged_casts(actor, abilities)
	abilities.queue_free()


## Exercise the actual multi-cue launch path, not just the upgrade accessor.
func _check_tagged_casts(actor, abilities) -> void:
	actor.ability.reset()
	actor.rig.apply_loadout(State.build_loadout("bow_short", "", ARMOR))
	check(ProcFixture.prepare(actor, "bow_short", "rain_of_ash"), "the run earns Rain of Ash")
	var run = actor.roguelite
	run.engine.add_mod("split_fletching", 3)
	var before: float = actor.stamina
	var old_count: int = abilities.missiles().size()
	check(ProcFixture.loose(actor) and actor.ability.active_id == "rain_of_ash", "a charged shot becomes Rain of Ash")
	var shots: Array = abilities.missiles().slice(old_count)
	var total := 0.0
	for arrow in shots:
		total += float(arrow.damage)
	var expected: float = 127.5 * run.active_profile().damage_mult * run.ability_damage_multiplier("bow")
	check(shots.size() == 10 and is_equal_approx(total, expected), "eight full shafts plus two quarter shafts per release")
	check(is_equal_approx(before - actor.stamina, 12.0 + float(AbilityRules.by_id("rain_of_ash").stamina_cost)),
		"multi-shot proc pays the base shot and one technique cost, not per bonus arrow")
	actor.ability.reset()
	actor.rig.apply_loadout(State.build_loadout("staff_fire", "", ARMOR))
	check(ProcFixture.prepare(actor, "staff_fire", "cinder_lance"), "the run earns Cinder Lance")
	run.engine.add_mod("ember_spread", 4)
	old_count = abilities.missiles().size()
	check(actor.combat.begin_staff(), "the staff launches its starter plus its owned spell")
	actor.ability.advance(0.51)
	var schools := {}
	for spell in abilities.missiles().slice(old_count):
		schools[spell.performance_id] = spell
	check(schools.size() == 2 and schools.has("fireball") and schools.has("cinder_lance"), "both schools released")
	if schools.has("cinder_lance"):
		var lance = schools.cinder_lance
		check(is_zero_approx(lance.blast_radius) and lance.pierce == 4 and is_equal_approx(lance.damage, 70.0), "the precision lance gains no blast")
	if schools.has("fireball"):
		var orb = schools.fireball
		check(orb.blast_radius > 3.0 and orb.pierce == 0 and is_equal_approx(orb.damage, 36.0), "only the starter widens its blast")
	actor.ability.cancel()


## The starter bow's venom: the shot's own arrow carries the dose, a landed shaft
## lays it on the body it opened, and the clock pays 5 a second for 5 s whether or
## not the skill is still being performed.
func _check_starter_venom(world: Node3D, actor, abilities) -> void:
	var victim := fighter(world, 6, Vector3(4.0, 0.0, -4.0))
	victim.health = 200.0
	victim.max_health = 200.0
	actor.rig.apply_loadout(State.build_loadout("bow_short", "", ARMOR))
	check(ProcFixture.prepare(actor, "bow_short", "snap_shot"), "the bow carries Snap Shot")
	actor.ability.reset()
	actor.stamina = actor.max_stamina
	actor.combat.grounded = true

	var effect: Dictionary = AbilityRules.by_id("snap_shot").get("effect", {})
	check(is_equal_approx(float(effect.get("poison_dps", 0.0)), 5.0),
		"the Snap Shot authors 5 dps, got %s" % str(effect.get("poison_dps")))
	# The earlier beats' shafts are still tracked; this check counts only its own.
	abilities._missiles.clear()
	check(ProcFixture.loose(actor) and actor.ability.active_id == "snap_shot", "the real bow release procs Snap Shot")
	var missiles: Array = abilities.missiles()
	check(missiles.size() == 1, "one shaft leaves, got %d" % missiles.size())
	if missiles.size() == 1:
		var arrow = missiles[0]
		check(arrow.on_hit.is_valid(), "the shaft carries an on-hit")
		var before: float = victim.health
		arrow.on_hit.call(victim, victim.global_position, 7.0, false, 1.0)
		for _step in 20:
			abilities._physics_process(0.25)
		var lost: float = before - victim.health
		check(absf(lost - 25.0) < 0.75,
			"5 dps for 5 s took %.2f, expected 25" % lost)
		var settled: float = victim.health
		for _step in 8:
			abilities._physics_process(0.25)
		check(is_equal_approx(victim.health, settled),
			"the dose stops when its clock runs out")
		# Each landed shaft keeps its own dose, even within the same beat.
		var rest: float = victim.health
		arrow.on_hit.call(victim, victim.global_position, 7.0, false, 1.0)
		arrow.on_hit.call(victim, victim.global_position, 7.0, false, 1.0)
		for _step in 20:
			abilities._physics_process(0.25)
		check(absf((rest - victim.health) - 50.0) < 0.75,
			"two stacking doses pay 50, got %.2f" % (rest - victim.health))
	abilities.practice_elements.clear()
	actor.ability.reset()
	victim.queue_free()


## Fire Ray is the one held spell: the cue stands a beam, the beam pays its DPS
## on a fifth-second tick to every body in its line, ignores a body outside it,
## stops at a wall, and stops the same frame its caster's cast does. The bodies
## stand on the mob layer (`2`), which is what the scene's target mask selects.
func _check_fire_ray(world: Node3D, actor, abilities) -> void:
	# Previous cases fired real arrows/spells in this world. They are still
	# flying even after the bookkeeping arrays were cleared: isolate this lane
	# before seating the three stationary beam targets in it.
	for child in abilities.get_children():
		if child is AbilitiesScript.Arrow or child is AbilitiesScript.SpellProjectile:
			abilities.remove_child(child)
			child.queue_free()
	actor.rig.apply_loadout(State.build_loadout("staff_fire", "", ARMOR))
	check(ProcFixture.prepare(actor, "staff_fire", "fire_ray"), "the staff earns Fire Ray")
	actor.ability.reset()
	actor.stamina = actor.max_stamina
	actor.combat.grounded = true
	# The world adopts a body against the wood's mobs (layer 2); a squadmate on
	# layer 4 is deliberately not in the mask.
	actor.combat.target_mask = 2
	var effect: Dictionary = AbilityRules.by_id("fire_ray").get("effect", {})
	check(str(effect.get("kind", "")) == "beam",
		"Fire Ray is the beam effect (%s)" % str(effect.get("kind", "")))
	check(is_equal_approx(float(effect.get("damage_scale", 0.0)), 1.0),
		"its damage share is a per-second figure (%s)"
			% str(effect.get("damage_scale")))

	var near := fighter(world, 7, Vector3(0.0, 0.0, -4.0))
	var far := fighter(world, 8, Vector3(0.0, 0.0, -8.0))
	var side := fighter(world, 9, Vector3(3.0, 0.0, -4.0))
	for victim in [near, far, side]:
		# A mob's layer, not a warband body's: the scene's target mask is 1 | 2
		# and a squadmate (layer 4) is deliberately not in it.
		victim.collision_layer = 2
		victim.health = 300.0
		victim.max_health = 300.0
	actor.combat.aim_point = Vector3(0.0, 1.2, -8.0)
	actor.combat.update_aim()
	await physics_frame

	abilities._beams.clear()
	abilities._missiles.clear()
	check(actor.combat.begin_staff(), "the staff attack starts its Fire Ray layer")
	var rays: Array = abilities.beams()
	check(rays.size() == 1, "the beam cue stands one ray (%d)" % rays.size())
	if rays.is_empty():
		actor.ability.cancel()
		_clear_fire_ray_probes([near, far, side], null)
		return
	var ray = rays[0]
	ray.set_physics_process(false)
	# This beam pays its opening dose immediately. Sample the five ticks at
	# t=0, .2, .4, .6, .8, not the *six* doses through t=1.0 inclusive.
	for beat in 5:
		ray._physics_process(0.0 if beat == 0 else 0.2)
	check(ray.beam_length > 7.0,
		"the ray reaches down the line (%.2f m)" % float(ray.beam_length))
	check(absf((300.0 - near.health) - 50.0) < 3.0,
		"the near body takes five ticks (%.2f)" % (300.0 - near.health))
	check(absf((300.0 - far.health) - 50.0) < 3.0,
		"so does the far body in the same line (%.2f)" % (300.0 - far.health))
	check(is_equal_approx(side.health, 300.0),
		"a body off the line is not in the beam (%.2f)" % side.health)
	# The first second is only part of a full channel. At full contact the
	# 2.4 s hold pays twelve 10-damage doses, not 120 damage each tick.
	ray._physics_process(1.61)
	check(absf((300.0 - near.health) - 120.0) < 3.0, "the full held ray pays 120 damage")
	check(ray.is_queued_for_deletion(), "the ray frees itself at the end of the cast")
	actor.ability.cancel()
	await process_frame
	abilities._beams.clear()

	# A wall stops the ray: the near body is still burnt, the far one is not.
	var wall := StaticBody3D.new()
	wall.name = "FireRayWall"
	wall.collision_layer = 1
	wall.collision_mask = 0
	var box := BoxShape3D.new()
	box.size = Vector3(8.0, 4.0, 0.4)
	var collider := CollisionShape3D.new()
	collider.shape = box
	wall.add_child(collider)
	world.add_child(wall)
	wall.global_position = Vector3(0.0, 2.0, -6.0)
	near.health = 300.0
	far.health = 300.0
	side.health = 300.0
	actor.ability.reset()
	actor.stamina = actor.max_stamina
	actor.combat.grounded = true
	actor.combat.aim_point = Vector3(0.0, 1.2, -8.0)
	await physics_frame
	check(actor.combat.begin_staff(), "Fire Ray starts again at the wall")
	var second: Array = abilities.beams()
	check(second.size() == 1, "one fresh ray at the wall (%d)" % second.size())
	if not second.is_empty():
		var wall_ray = second[0]
		wall_ray.set_physics_process(false)
		for beat in 5:
			wall_ray._physics_process(0.0 if beat == 0 else 0.2)
		check(wall_ray.beam_length < 6.0,
			"the wall caps the ray (%.2f m)" % float(wall_ray.beam_length))
		check(absf((300.0 - near.health) - 50.0) < 3.0,
			"the body before the wall still burns (%.2f)" % (300.0 - near.health))
		check(is_equal_approx(far.health, 300.0),
			"the body behind the wall does not (%.2f)" % far.health)
		# Move the same wall between the caster and the staff head. Even if the
		# tip projects beyond it, neither the jet nor its damage may start there.
		var chest: Vector3 = actor.get_aim_position()
		var head: Vector3 = actor.rig.cast_origin()
		box.size = Vector3.ONE * 0.12
		wall.global_position = chest.lerp(head, 0.55)
		await physics_frame
		await physics_frame
		var before: float = near.health
		wall_ray._physics_process(0.2)
		check(wall_ray._touches_wall and wall_ray.beam_length < 0.03
			and wall_ray.beam_hit.distance_to(wall.global_position) <= 0.11
			and near.health == before, "a wall crossing the staff stops the held ray at its near face")
		wall_ray._physics_process(1.61)
		check(wall_ray.is_queued_for_deletion(),
			"the wall's ray frees itself too")
	actor.ability.cancel()
	_clear_fire_ray_probes([near, far, side], wall)


func _clear_fire_ray_probes(victims: Array, extra: Node) -> void:
	for victim in victims:
		if is_instance_valid(victim):
			victim.queue_free()
	if is_instance_valid(extra):
		extra.queue_free()


## Two directors, one deterministic reliable queue. Both caster rigs occupy the
## same coordinates, but only the host presses keys. Observe the guest's actual
## meshes, not just the messages, with a real damageable body in the shot.
func _staff_scene(world: Node3D, guest: bool, at: Vector3) -> StaffScene:
	var scene := StaffScene.new()
	world.add_child(scene)
	var seats := ControllerScript.new()
	scene.add_child(seats)
	seats.auto_simulate = false
	var band = root.get_node("Warband")
	seats.setup(band, null, scene)
	var actor := seats.spawn_player(1, band.ensure_host_player(), at, not guest)
	actor.rig.set_physics_process(false)
	actor.combat.target_mask = 2
	actor.rig.apply_loadout(State.build_loadout("staff_fire", "", ARMOR))
	scene.abilities = AbilitiesScript.new()
	scene.add_child(scene.abilities)
	scene.abilities.setup(scene, seats)
	scene.abilities.bind_body(actor)
	scene.roguelite = Director.new()
	scene.add_child(scene.roguelite)
	scene.roguelite.world = scene
	scene.roguelite._client = guest
	return scene


## Match the actual installed, drawable resource, not a name, a clock or an
## invisible holder. Headless never allocates action pages; the wire, harm
## and solved transforms below remain testable without a renderer.
func _pages(parent: Node, id: String, event: String) -> Array[MeshInstance3D]:
	var book := Ink.pages(id, event)
	var found: Array[MeshInstance3D] = []
	for child in parent.find_children("*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		if not mesh.is_visible_in_tree() or mesh.is_queued_for_deletion() or mesh.mesh == null: continue
		for recipe: Dictionary in book:
			if mesh.mesh == recipe.mesh and mesh.mesh.get_surface_count() > 0:
				found.append(mesh)
				break
	return found


func _page(parent: Node, id: String, event: String) -> MeshInstance3D:
	var found := _pages(parent, id, event)
	return null if found.is_empty() else found[0]


func _ember_vest(parent: Node) -> MeshInstance3D:
	for child in parent.find_children("*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		var paint := mesh.material_override as ShaderMaterial
		if mesh.is_visible_in_tree() and not mesh.is_queued_for_deletion() and paint != null and paint.shader == Ember.ENAMEL:
			return mesh
	return null


func _check_staff_wire(world: Node3D) -> void:
	var start := Vector3(18, 0, 0)
	var rendered := DisplayServer.get_name() != "headless"
	var eye := Camera3D.new()
	world.add_child(eye)
	eye.look_at_from_position(start + Vector3(5, 3, 4), start + Vector3(0, 1, -3))
	eye.make_current()
	var host := _staff_scene(world, false, start)
	var guest := _staff_scene(world, true, start)
	var caster = host.abilities.controller().body_for_peer(1)
	var replica = guest.abilities.controller().body_for_peer(1)
	var wire := StaffWire.new()
	wire.guest = guest.roguelite
	host.flow = {"session": wire}
	var victim = fighter(world, 5, start + Vector3.FORWARD * 3.0)
	victim.collision_layer = 2
	victim.max_health = 1000.0
	victim.health = 1000.0
	var aim: Vector3 = victim.global_position + Vector3.UP * 1.1
	caster.combat.aim_point = aim
	replica.combat.aim_point = aim
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4, 4, 0.4)
	shape.shape = box
	wall.add_child(shape)
	world.add_child(wall)
	wall.global_position = start + Vector3(0, 2, -6)
	await physics_frame

	check(ProcFixture.prepare(caster, "staff_fire", "cinder_lance") and caster.combat.begin_staff(), "a solo host winds up Cinder Lance")
	caster.ability.cancel()
	check(wire.sent == 0, "a host with no guests doesn't send staff effects")
	wire.peers = 2
	caster.ability.reset()
	check(caster.combat.begin_staff(), "the shared wind-up starts")
	wire.deliver()
	var guest_activations := [0]
	replica.ability.activated.connect(func(_id, _definition): guest_activations[0] += 1)
	replica.apply_snapshot(caster.snapshot(), 1)
	var first := _page(guest, "cinder_lance", "load") if rendered else null
	check(replica.rig.is_ability() and replica.ability.active_id == "fireball" and guest_activations[0] == 0 and (not rendered or first != null),
		"the first accepted wind-up pose prepares ink without activating a guest cast")
	caster.ability.cancel()
	wire.deliver()
	replica.apply_snapshot(caster.snapshot(), 2)
	check(not replica.ability.active and (not rendered or _page(guest, "cinder_lance", "load") == null),
		"the cancelled pose retires the first gather without a release or flight")
	caster.ability.reset()
	caster.set_block(true, Vector3.FORWARD)
	# Recast before the first gather's deferred deletion. Its late end must
	# retire the old seal alone, not the new wind-up of the same school.
	check(caster.combat.begin_staff(), "a fresh cast follows the interrupted one")
	replica.apply_snapshot(caster.snapshot(), 3)
	check(caster.combat.blocking and replica.combat.blocking and replica.ability.active_id == "fireball",
		"a cast begun behind a raised staff keeps the guard and wind-up on both peers")
	await process_frame
	await process_frame
	wire.deliver()
	if rendered:
		var gather := _page(guest, "cinder_lance", "load")
		check(is_instance_valid(gather) and (not is_instance_valid(first) or not first.visible),
			"only the second preparation survives the interrupted cast")
	caster.ability.advance(0.28)
	var release := wire.last_beat("release")
	wire.deliver()
	check(not release.is_empty() and (not rendered or (_page(guest, "cinder_lance", "load") == null \
		and _page(guest, "cinder_lance", "cast") != null)), "the solved release retires its gather and draws the cast")
	var shots: Array = host.abilities.missiles()
	var bolt = null
	for child in guest.abilities.get_children():
		if child is AbilitiesScript.SpellProjectile and child.performance_id == "cinder_lance":
			bolt = child
	check(shots.size() == 1 and is_instance_valid(bolt), "a Cinder nib travels on both peers")
	if shots.size() == 1 and is_instance_valid(bolt):
		var shot = shots[0]
		if rendered:
			check(_page(bolt, "cinder_lance", "flight") != null and _page(shot, "cinder_lance", "flight") != null,
				"both solved missiles carry their own flight pages")
		shot.set_physics_process(false)
		bolt.set_physics_process(false)
		var at: Vector3 = shot.global_position
		var v: Vector3 = shot.velocity
		var before: float = victim.health
		bolt._physics_process(0.24)
		check(bolt.global_position.distance_to(at + v * 0.24) < 0.01
			and not bolt.is_queued_for_deletion() and victim.health == before,
			"guest flight crosses the live victim on the host's line without a local contact or wound")
		shot._physics_process(0.18)
		var pass_receipt := wire.last_beat("contact")
		wire.deliver()
		check(pass_receipt.has("resume") and (not rendered or _page(guest, "cinder_lance", "pass") != null) and bolt.global_position.is_equal_approx(shot.global_position),
			"the host's pierce leaves a spall and corrects the continuing flight")
		shot.blast_radius = 2.75 # A run-modified radius, not this school's catalogue zero.
		shot._physics_process(0.35)
		var terminal := wire.last_beat("contact")
		var local_mark := _page(host, "cinder_lance", "impact") if rendered else null
		before = victim.health
		wire.deliver()
		check(not terminal.is_empty() and not terminal.has("resume") and is_equal_approx(float(terminal.get("radius", 0.0)), 2.75)
			and absf(Vector3(terminal.at).z + 5.8) < 0.01 and Vector3(terminal.normal).dot(Vector3.BACK) > 0.99,
			"the wall strike carries the host surface, normal and actual blast radius")
		if rendered:
			var mirror_mark := _page(guest, "cinder_lance", "impact")
			check(is_instance_valid(local_mark) and is_instance_valid(mirror_mark)
				and mirror_mark.global_transform.is_equal_approx(local_mark.global_transform)
				and is_equal_approx(mirror_mark.global_basis.y.length(), 2.75)
				and mirror_mark.global_position.distance_to(Vector3(terminal.at) + 0.017 * Vector3(terminal.normal)) < 0.01,
				"host and mirror draw the same normal-offset mark at the run-modified radius")
		check(bolt.is_queued_for_deletion() and not bolt.visible and victim.health == before,
			"true impact retires flight without spending a second blast")
	caster.ability.cancel()
	caster.set_block(false, Vector3.FORWARD)
	replica.apply_snapshot(caster.snapshot(), 4) # No active Cinder pose when the held ray arrives.

	check(ProcFixture.prepare(caster, "staff_fire", "fire_ray") and caster.combat.begin_staff(), "the host opens its held ray")
	wire.deliver()
	var ray: AbilitiesScript.FireRay
	for child in guest.abilities.get_children():
		if child.get_script() == AbilitiesScript.FireRay:
			ray = child
			ray._physics_process(1.0 / 60.0)
	check(is_instance_valid(ray), "the replica holds its own ray from the opening beat")
	if is_instance_valid(ray):
		if rendered:
			var braid := _page(ray, "fire_ray", "ray")
			check(braid != null and braid.global_position.distance_to(ray.beam_origin) < 0.001
				and braid.to_global(Vector3.FORWARD).distance_to(ray.beam_hit) < 0.001,
				"the mounted ray spans the real muzzle and solved tip")
		ray.set_physics_process(false) # One caller steps this copy, including its cached final muzzle.
		var wound_calls := [0]
		ray.set_wound_source(func(_at, _dir, _length, _radius, _damage): wound_calls[0] += 1)
		var before: float = victim.health
		var messages := wire.sent
		for tick in 12:
			ray._physics_process(1.0 / 60.0)
		var spall := ray._wall_ink
		check(is_instance_valid(spall) and spall.is_visible_in_tree() and absf(spall.global_position.z + 5.8) < 0.01,
			"the engraving terminates on the wall beyond the unwounded guest victim")
		# Material age is measured from *this wall contact*. Drawing a frame
		# must not advance the physics line, damage clock or another cast.
		var solved_origin := ray.beam_origin
		var solved_tip := ray.beam_hit
		ray._process(0.12)
		ray._process(0.08)
		if is_instance_valid(spall):
			var weld := spall.get_active_material(0) as ShaderMaterial
			check(float(weld.get_shader_parameter(&"wall_age")) >= 0.12 - 0.0001,
				"the guest weld heats while that wall is under the ray")
		check(ray.beam_origin == solved_origin and ray.beam_hit == solved_tip and victim.health == before and wound_calls[0] == 0,
			"optical heating does not advance the solved line or spend damage")
		var old: Vector3 = ray.beam_direction
		replica.combat.aim_point = ray.beam_origin + Vector3.RIGHT * 10.0
		ray._physics_process(1.0 / 60.0)
		check(old.angle_to(ray.beam_direction) > 0.01 and ray.beam_direction.angle_to(Vector3.RIGHT) > 0.1,
			"a new snapshot turns the ray smoothly rather than snapping to its endpoint")
		for tick in 15:
			ray._physics_process(1.0 / 60.0)
		check(not ray._wall_ink.is_visible_in_tree() and wire.sent == messages and victim.health == before
			and wound_calls[0] == 0,
			"open air has no contact, additional network samples, or damage ticks")
		replica.combat.aim_point = ray.beam_origin + old * 10.0
		for tick in 20:
			ray._physics_process(1.0 / 60.0)
		var cold := ray._wall_ink
		check(is_instance_valid(cold) and cold.is_visible_in_tree(), "the guest beam can reach the wall again")
		if is_instance_valid(cold):
			ray._process(0.01)
			var weld := cold.get_active_material(0) as ShaderMaterial
			check(is_zero_approx(float(weld.get_shader_parameter(&"wall_age")))
				and float(weld.get_shader_parameter(&"burn_age")) >= 0.19,
				"recontact begins a cold weld, not a second release pulse")
		var last_muzzle := ray.beam_origin
		caster.ability.cancel()
		await process_frame
		await process_frame
		wire.deliver()
		check(not is_instance_valid(ray) or not ray.visible, "an interrupted ray terminates on the guest")
		if rendered:
			var smoke := _page(guest, "fire_ray", "interrupt")
			check(smoke != null and smoke.global_position.distance_to(last_muzzle) < 0.001 \
				and _pages(guest, "fire_ray", "interrupt").size() == 1 \
				and _page(guest, "fire_ray", "ray") == null and _page(guest, "fire_ray", "beam") == null,
				"cancel leaves only the detached remnant at the last guest muzzle")
			if smoke != null:
				smoke._process(smoke.seconds + 0.01)
				check(not smoke.visible and smoke.is_queued_for_deletion(), "the remnant has its own finite optical end")
	caster.ability.reset()
	check(caster.combat.begin_staff(), "a new ray can follow the cancelled one")
	wire.deliver()
	var expiring = null
	for child in guest.abilities.get_children():
		if not child.is_queued_for_deletion() and child.get_script() == AbilitiesScript.FireRay:
			expiring = child
	if is_instance_valid(expiring):
		expiring._physics_process(float(AbilityRules.by_id("fire_ray").duration) + 0.1)
	check(is_instance_valid(expiring) and expiring.is_queued_for_deletion() and not expiring.interrupted,
		"the replica ray expires on its own even before delivery of the host end")
	if rendered:
		check(_page(guest, "fire_ray", "interrupt") == null, "normal beam expiry does not forge a cancel remnant")
	var host_rays: Array = host.abilities.beams()
	caster.ability.advance(float(AbilityRules.by_id("fire_ray").duration) + 0.1)
	check(host_rays.size() == 1 and host_rays[0].is_queued_for_deletion() and not host_rays[0].interrupted,
		"normal runner completion is not classified as a cancelled ray")
	check(ProcFixture.prepare(caster, "staff_fire", "ember_ward") and caster.combat.begin_staff(), "the staff procs its ward")
	caster.ability.advance(0.32)
	var ward_release := wire.last_beat("release")
	wire.deliver()
	check(not ward_release.is_empty() and guest_activations[0] == 0 and (not rendered or _ember_vest(guest) != null) and caster.ward_seconds > 0.0
		and replica.ward_seconds == 0.0 and not replica.ability.active,
		"Ember Ward draws its release without starting a second ward or animation")
	for node in [host, guest, victim, wall, eye]:
		node.queue_free()
