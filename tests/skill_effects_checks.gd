extends RefCounted
## The two bindings share upgrades and a stamina pool, not an activation clock.
## Exercise real input, paid projectile contacts, replica state and flight movement.
const Body = preload("res://scripts/warband/warband_body.gd")
const Rules = preload("res://scripts/skills/skill_rules.gd")
const Receipts = preload("res://scripts/warband/combat_receipts.gd")
const Cast = preload("res://scripts/skills/skill_cast.gd")
const DT := 1.0 / 60.0

static func _kit(t, primary: String, second: String) -> void:
	t.equip("sword_short")
	t.body.skill_id = primary
	t.body.skill_f_id = second
	t.body.combat.target_mask = 2
	t.body.combat.set_skill_cooldown(false, 0.0)
	t.body.combat.set_skill_cooldown(true, 0.0)
	t.player.regen_throws(30.0)

static func _key(t, code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	t.check(t.controls._command(event), "a skill hotkey reaches possession")

static func _impact(t, victim, factor: float) -> void:
	t.check(t.world.projectiles.size() == 1, "the selected Throw slot launches one physical weapon")
	if t.world.projectiles.is_empty(): return
	var shot = t.world.projectiles[0]
	var before: float = victim.health
	shot._apply_body_hit(victim, victim.get_aim_position(), false)
	t.near(before - victim.health, shot.damage * factor, "damage on the released weapon")
	t.director.elements.clear() # Isolate each opening from the previous throw's Bleed exposure.
	t.clear_arrows()

static func _ambush_speed(t) -> void:
	var hero = t.body
	for level in [1, 4, Rules.MAX_LEVEL]:
		_kit(t, "ambush", "throw")
		t.player.engine.replace_stacks({"level_up_skill": level - 1})
		var running: bool = level != 1
		hero.update_input(Vector2.RIGHT, running)
		var base: float = hero._resolve_motion(DT, Vector3.ZERO).speed
		_key(t, KEY_F)
		for frame in 40:
			hero.update_input(Vector2.RIGHT, running)
			hero.step(DT, [hero])
		t.near(hero.velocity.x, base * (1.0 + 0.10 * level), "hidden movement at level %d" % level)
		t.check(hero.combat.begin_melee(), "an empty swing commits the opening attack")
		t.near(hero._resolve_motion(DT, Vector3.ZERO).speed, base, "a missed opening removes the speed bonus")

static func _bonus_cues() -> int:
	var cues := 0
	for packet in Receipts.drain():
		if packet[0] == Receipts.Kind.FX and packet[1] == "skill" and packet[3][0] == "ambush" and packet[3][1] == "impact":
			cues += 1
	return cues

static func exercise(t, victim) -> void:
	var hero = t.body
	var old_mask: int = hero.combat.target_mask
	var yaw: float = victim.rotation.y
	var guest := Body.new()
	t.world.add_child(guest)
	guest.set_physics_process(false)
	guest.rig.set_physics_process(false)
	_kit(t, "avatar", "ember_edge")
	var rate: float = hero.rig.attack_rate()
	var cast_rate: float = hero.rig.spell_attack_rate()
	var hp: float = hero.health
	hero.take_damage(10.0, -1, false, false)
	var loss: float = hp - hero.health
	_key(t, KEY_G)
	_key(t, KEY_F)
	_key(t, KEY_G)
	t.near(hero.stamina, 72.0, "one cost per ready slot; a second G is rejected")
	t.check(hero.ember_edge.left > 0.0 and hero.skill_effects.avatar_left > 0.0,
		"a one-charge weapon can use F immediately after G")
	t.near(hero.combat.skill_cooldown(true), 14.0, "G owns the Ember clock")
	t.near(hero.combat.skill_cooldown(), 20.0, "F owns the Avatar clock")
	t.near(hero.rig.attack_rate(), rate * 0.5, "Avatar halves physical speed")
	t.near(hero.rig.spell_attack_rate(), cast_rate * 0.5, "Avatar halves cast speed")
	hero.take_damage(10.0, -1, false, false)
	t.near(hp - hero.health, loss * 1.5, "Avatar halves incoming health loss")
	t.check(not hero.skill_effects._coated.is_empty() and guest.skill_effects._coated.is_empty(),
		"only the transformed rig receives silver")
	guest.apply_snapshot(Body.unpack_body_snapshot(bytes_to_var(var_to_bytes(hero.pack_body_snapshot()))), 1)
	t.check(guest.skill_f_id == "ember_edge" and guest.ember_edge.left > 0.0 and guest.skill_effects.avatar_left > 0.0
		and guest.combat.skill_cooldown(true) == 14.0 and guest.combat.skill_cooldown() == 20.0,
		"a guest receives both active effects and both independent clocks")
	hero.skill_f_id = "throw"
	hero.combat.set_skill_cooldown(true, 0.0)
	t.player.regen_throws(30.0)
	_key(t, KEY_G)
	hero.skill_effects.advance(hero, 8.0)
	t.near(hero.rig.attack_rate(), rate, "Avatar restores attack speed on expiry")
	t.check(hero.skill_effects._coated.is_empty(), "silver expires without changing the gear")
	_impact(t, victim, 3.0) # The attack retains its price through travel.
	_ambush_speed(t)
	var audio = t.root.get_node("Audio")
	var recording := Receipts.recording
	Receipts.recording = true
	Receipts.drain()
	for rear in [false, true]:
		_kit(t, "ambush", "throw")
		victim.rotation.y = 0.0 if rear else PI
		_key(t, KEY_F)
		for i in 15: hero.skill_effects.advance(hero, 1.0)
		t.check(hero.ambushing() and not hero.rig.visible, "Ambush has no time limit")
		hero.stamina = 0.0
		t.check(not hero.combat.begin_throw(true) and hero.ambushing(), "a rejected release cannot reveal the caster")
		hero.refill_stamina()
		_key(t, KEY_G)
		t.check(not hero.ambushing() and hero.rig.visible, "even before impact, a committed attack reveals")
		victim.rotation.y += PI # Turning to confront the revealed caster is too late.
		_impact(t, victim, 2.0 if rear else 1.0)
		t.check(_bonus_cues() == int(rear), "only a successful rear attack replicates the bonus flash")
		t.check((audio.last_event == "ambush_hit") == rear, "only a rear hit plays the Ambush snap")
		if rear: t.check(audio.last_event_position == victim.get_aim_position(), "the snap comes from the hit")
	_kit(t, "ambush", "impale")
	victim.rotation.y = 0.0
	_key(t, KEY_F)
	t.check(t.controls.apply_action(t.player_id, "skill_f", victim.get_aim_position()), "an aimed skill breaks stealth")
	t.check(_bonus_cues() == 0, "revealing and launching a projectile does not announce damage")
	for node in t.world.get_children():
		if node is Cast and node.id == "impale" and not node.is_queued_for_deletion():
			node._physics_process(0.1)
			node.free()
	t.check(_bonus_cues() == 1, "a piercing opening gives one shared accent across its contacts")
	t.director.elements.clear()
	Receipts.recording = recording
	victim.rotation.y = yaw
	_kit(t, "throw", "ambush")
	_key(t, KEY_G)
	t.check(hero.combat.begin_melee() and not hero.ambushing(), "swinging at empty space ends Ambush")
	_kit(t, "throw", "fly")
	_key(t, KEY_G)
	hero.combat.clear_camera_ray()
	var speed: float = 8.5 * hero.rig.move_scale() * hero.roguelite_move_scale()
	for frame in 180:
		var upward := frame >= 30 and frame < 60
		var heading := Vector3(0, 1.0 if upward else 0.0, -1.0)
		hero.combat.set_aim(hero.get_aim_position() + heading * 12.0)
		hero.accept_network_input(Vector2.UP if frame < 60 else Vector2.ZERO, false)
		hero.step(DT, [hero])
		if frame == 29:
			t.check(hero.global_position.y > 0.5 and not hero.is_on_floor(), "Fly takes off without a jump")
			t.near(hero.velocity.length(), speed, "flight uses full run speed without Shift")
		if frame == 55:
			t.check(hero.velocity.y > 2.0, "looking up climbs")
			t.near(hero.velocity.length(), speed, "pitch cannot add speed")
		if frame == 178:
			t.check(hero.velocity.is_zero_approx() and hero.global_position.y > 2.0 and hero.skill_effects.fly_left > 0.0,
				"releasing movement hovers until the third second elapses")
	hero.step(DT, [hero])
	t.check(hero.velocity.y < 0.0 and hero.skill_effects.fly_left == 0.0, "gravity returns after exactly three seconds")
	_kit(t, "throw", Rules.DEFAULT_F)
	hero.combat.target_mask = old_mask
	guest.free()
