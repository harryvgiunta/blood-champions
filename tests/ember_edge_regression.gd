extends SceneTree
## Real staff contacts, on-hit boundaries, buff lifetime and replicated endpoint fire.
const Body = preload("res://scripts/warband/warband_body.gd")
const State = preload("res://scripts/player_state.gd")
const Rules = preload("res://scripts/ability_rules.gd")
const Traits = preload("res://scripts/attack_traits.gd")
const Player = preload("res://scripts/roguelite/run_player.gd")
const Effects = preload("res://scripts/warband/warband_abilities.gd")
const Card = preload("res://scripts/warband/skill_card.gd")
const StaffInk = preload("res://scripts/staff_ink.gd")
const DT := 1.0 / 120.0

class Pell extends StaticBody3D:
	var hits: Array[float] = []
	func receive_training_hit(_force: Vector3, damage: float) -> void:
		hits.append(damage)

class SplashTarget extends StaticBody3D:
	var alive := true
	var health := 1000.0
	var hits: Array[float] = []
	func get_aim_position() -> Vector3:
		return global_position
	func take_damage(damage: float, _source: int, _headshot: bool) -> void:
		hits.append(damage)
		health -= damage

var world := Node3D.new()
var body := Body.new()
var replica := Body.new()
var effects := Effects.new()
var target := Pell.new()
var player: Player
var checks := 0
var failures := 0
var rolls := 0
var die := 0.0
var bursts: Array[Dictionary] = []
var capture_dir := ""

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("EMBER_EDGE_FAIL " + message)

func near(actual: float, expected: float, message: String) -> void:
	check(absf(actual - expected) < 0.002, "%s: %.5f expected %.5f" % [message, actual, expected])

func sample() -> float:
	rolls += 1
	return die

func equip(weapon := "staff_fire") -> void:
	body.revive()
	body.position = Vector3.ZERO
	var kit := State.build_loadout(weapon, "", {})
	kit.starter_choices = {"staff": "ember_edge"}
	body.rig.apply_loadout(kit)
	body.combat.set_motion(Vector3.ZERO, false, true)
	body.combat.set_aim(Vector3(0, 1.0, -20))
	body.ability.roll_sample = sample
	body.rig.set_locomotion(Vector3.ZERO, true)
	if player != null:
		player.set_weapon(weapon)
		player.ability_levels.clear()
		player.engine.replace_stacks({})
		player.engine.set_worn({})
		body.rig.trinket_stats = {}
		player.apply_stats()
	rolls = 0
	die = 0.0
	target.hits.clear()
	bursts.clear()

func tick(delta: float) -> void:
	body.ember_edge.advance(body, delta)
	body.ability.advance(delta)
	body.rig.advance_animation(delta)
	body.combat.advance(delta)

func advance(seconds: float) -> void:
	var remaining := seconds
	while remaining > 0.000001:
		var delta := minf(DT, remaining)
		tick(delta)
		remaining -= delta

func strike(variant := "diagonal_right") -> float:
	target.hits.clear()
	check(body.combat.begin_melee("right", variant), "staff admits " + variant)
	advance(body.rig.melee_seconds("right") + DT)
	check(target.hits.size() == 1, "one physical contact for " + variant)
	return target.hits[0] if not target.hits.is_empty() else 0.0

func lit(rig) -> bool:
	var staff = rig.active_staff
	if staff == null: return false
	var fx = staff.get_node_or_null("EmberEdge")
	return fx != null and fx.is_visible_in_tree()

func capture(label: String) -> void:
	if capture_dir.is_empty(): return
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(capture_dir.path_join(label + ".png")) == OK, "captured " + label)

func run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="): capture_dir = arg.trim_prefix("--capture-dir=")
	if not capture_dir.is_empty():
		check(DisplayServer.get_name() != "headless", "visual rehearsal uses a renderer")
		DirAccess.make_dir_recursive_absolute(capture_dir)
	root.add_child(world)
	current_scene = world
	body.authoritative = true
	body.slot = 1
	world.add_child(body)
	world.add_child(replica)
	for actor in [body, replica]:
		actor.set_physics_process(false)
		actor.rig.set_physics_process(false)
	replica.position = Vector3(3, 0, 0)
	replica.hide()
	body.combat.damage_enabled = true
	body.combat.target_mask = 2
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.3
	capsule.height = 1.8
	shape.shape = capsule
	target.add_child(shape)
	target.collision_layer = 2
	target.position = Vector3(0, 0.9, -1.0)
	world.add_child(target)
	world.add_child(effects)
	effects.setup(world, null)
	effects.bind_body(body)
	effects.set_physics_process(false)
	body.ember_edge.burst.connect(func(at: Vector3, normal: Vector3, radius: float):
		bursts.append({"at": at, "normal": normal, "radius": radius}))
	var floor_body := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(20, 1, 20)
	floor_shape.shape = box
	floor_shape.position.y = -0.5
	floor_body.add_child(floor_shape)
	world.add_child(floor_body)
	var ground := MeshInstance3D.new()
	ground.mesh = PlaneMesh.new()
	ground.scale = Vector3(10, 1, 10)
	world.add_child(ground)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50, -25, 0)
	world.add_child(light)
	var air := WorldEnvironment.new()
	air.environment = Environment.new()
	air.environment.background_mode = Environment.BG_COLOR
	air.environment.background_color = Color("24323c")
	air.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	air.environment.ambient_light_energy = 0.5
	world.add_child(air)
	var eye := Camera3D.new()
	world.add_child(eye)
	eye.look_at_from_position(Vector3(3.0, 2.3, 4.0), Vector3(0, 1.0, 0))
	eye.fov = 55.0
	eye.make_current()
	await physics_frame
	await physics_frame
	equip("staff_fire")
	for frame in 90: await process_frame
	contact_lifetime()
	await flames("staff_fire")
	await wall_obstruction()
	await boundaries()
	await splash_contacts()
	blocking()
	replication()
	damage_scaling()
	spell_and_melee_abilities()
	bone_staff_exclusion()
	cleanup()
	await starter_bay_capture()
	if player != null:
		player.unbind()
		player.free()
	world.queue_free()
	await process_frame
	await process_frame
	await root.get_node("Audio").finish_playback()
	print("EMBER_EDGE_REGRESSION checks=", checks, " failures=", failures)
	quit(int(failures != 0))

func contact_lifetime() -> void:
	check(Rules.primary_starter(body.rig) == "ember_edge", "staff equips Ember Edge as its starter")
	check(not lit(body.rig), "staff is not permanently ignited at equip")
	die = 0.5
	var base: float = body.rig.melee_damage("right")
	near(strike(), base, "a failed activation still pays ordinary staff damage")
	check(rolls == 1 and body.ember_edge.left == 0.0, "a landed hit rolls once; exactly 50 percent fails")
	die = 0.499999
	near(strike("diagonal_left"), base, "the igniting contact is physical; subsequent hits gain fire")
	check(rolls == 2 and body.ember_edge.left > 0.0 and lit(body.rig), "a roll just below 50 percent ignites both ends")
	check(bursts.is_empty(), "the first igniting contact cannot prematurely explode")
	die = 0.5
	near(strike("overhead"), base + 18.0, "active overhead gains melee fire without requiring a refresh")
	check(bursts.size() == 1 and bursts[0].at.distance_to(body.global_position) > 0.5,
		"burning training contact makes one burst at the sampled weapon impact, not the feet")
	var before: float = body.ember_edge.left
	body.note_attack_landed(target, "right", 1.0, false, Traits.Hit.MELEE)
	near(body.ember_edge.left, before, "failed refresh does not extend ignition")
	die = 0.0
	body.note_attack_landed(target, "right", 1.0, false, Traits.Hit.MELEE)
	near(body.ember_edge.left, 7.0, "successful on-hit refresh resets to seven seconds")
	body.ember_edge.advance(body, 6.999)
	check(lit(body.rig) and body.melee_contact_bonus("right", Traits.Hit.MELEE) > 0.0, "fire remains active just before seven seconds")
	body.ember_edge.advance(body, 0.0011)
	check(body.ember_edge.left == 0.0 and not lit(body.rig), "fire expires at seven seconds without another success")
	die = 0.5
	near(strike(), base, "expired staff returns to physical damage even while attacking")

func boundaries() -> void:
	equip()
	for event in [Traits.Hit.PROJECTILE, Traits.Hit.AREA, Traits.Hit.TICK, Traits.Hit.PROC]:
		body.note_attack_landed(target, "right", 20.0, true, event)
	check(rolls == 0 and body.ember_edge.left == 0.0, "ranged, area, periodic and secondary hits cannot ignite")
	body.note_attack_landed(target, "left", 20.0, false, Traits.Hit.MELEE)
	body.note_attack_landed(target, "right", 0.0, false, Traits.Hit.MELEE)
	check(rolls == 0, "empty damage and offhand contacts consume no activation roll")
	var target_at := target.position
	target.position = Vector3(10, 0.9, -20)
	target.force_update_transform()
	await physics_frame
	check(body.combat.begin_melee("right", "diagonal_right"), "a deliberate miss can swing")
	advance(body.rig.melee_seconds("right") + DT)
	check(rolls == 0 and not lit(body.rig), "missing the target never ignites the staff")
	body.ember_edge.receive(body, 7.0)
	check(body.combat.begin_melee("right", "diagonal_left"), "burning staff can miss")
	advance(body.rig.melee_seconds("right") + DT)
	check(rolls == 0 and bursts.is_empty(), "a burning miss cannot explode or refresh")
	target.position = target_at
	target.force_update_transform()
	await physics_frame
	body.authoritative = false
	body.note_attack_landed(target, "right", 20.0, false, Traits.Hit.MELEE)
	check(rolls == 0 and body.melee_contact_bonus("right", Traits.Hit.MELEE) == 0.0, "replica cannot roll or apply fire damage")
	body.authoritative = true
	body.enter_downed()
	body.note_attack_landed(target, "right", 20.0, false, Traits.Hit.MELEE)
	check(rolls == 0, "downed bodies cannot ignite")

func blocking() -> void:
	equip()
	body.ember_edge.receive(body, 7.0)
	var defender := Body.new()
	defender.authoritative = true
	world.add_child(defender)
	defender.set_physics_process(false)
	defender.rig.set_physics_process(false)
	defender.position = Vector3(0, 0, -1)
	defender.rig.apply_loadout(State.build_loadout("sword_arming", "shield_buckler", {}))
	defender.ability.roll_sample = func(): return 1.0
	defender.set_block(true, Vector3.BACK)
	var contact := {"damage": 20.0, "victims": {}, "variant": "ability", "event": Traits.Hit.MELEE}
	var health := defender.health
	var outcome: int = body.combat._resolve_melee_contact("right", contact, defender, defender.get_aim_position(), false)
	check(outcome == Body.Combat.DEFENSE_BLOCK and defender.health == health and rolls == 0 and bursts.is_empty(),
		"a blocked burning melee attack cannot pay damage, explode or roll ignition")
	defender.free()

func splash_target(at: Vector3, layer := 2, shapes := 1) -> SplashTarget:
	var unit := SplashTarget.new()
	unit.collision_layer = layer
	unit.position = at
	for index in shapes:
		var shape := CollisionShape3D.new()
		var sphere := SphereShape3D.new()
		sphere.radius = 0.04
		shape.shape = sphere
		shape.position.y = index * 0.01
		unit.add_child(shape)
	world.add_child(unit)
	return unit

func splash_contact(unit: Node3D, at: Vector3, event := Traits.Hit.MELEE) -> void:
	var contact := {"damage": 9.0, "victims": {}, "variant": "ability", "event": event}
	body.combat._resolve_melee_contact("right", contact, unit, at, false)

func splash_contacts() -> void:
	equip()
	var at := Vector3(4.0, 1.2, -4.0)
	var primary := splash_target(at)
	var close := splash_target(at + Vector3(0.64, 0, 0), 2, 2)
	var outside := splash_target(at + Vector3(0.78, 0, 0))
	var friendly := splash_target(at + Vector3(-0.4, 0, 0), 4)
	var covered := splash_target(at + Vector3(0, 0, -0.5))
	var wall := StaticBody3D.new()
	var wall_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.3, 0.4, 0.04)
	wall_shape.shape = box
	wall.add_child(wall_shape)
	wall.position = at + Vector3(0, 0, -0.25)
	world.add_child(wall)
	await physics_frame
	await physics_frame
	splash_contact(primary, at)
	near(primary.hits[0], 9.0, "activation contact pays physical damage only")
	check(close.hits.is_empty() and bursts.is_empty() and rolls == 1,
		"activation cannot splash before its on-hit roll")
	var health := body.health
	splash_contact(primary, at)
	check(primary.hits.size() == 2, "splash excludes the primary instead of paying it twice")
	near(primary.hits[1], 27.0, "primary receives physical plus eighteen fire exactly once")
	check(close.hits.size() == 1, "nearby hostile with two shapes receives one fire splash")
	if not close.hits.is_empty(): near(close.hits[0], 18.0, "nearby hostile receives rank-one fire only")
	check(outside.hits.is_empty() and friendly.hits.is_empty() and covered.hits.is_empty(),
		"splash excludes outside, friendly and wall-obstructed bodies")
	check(body.health == health and rolls == 2 and bursts.size() == 1,
		"splash cannot damage the caster or recursively roll ignition")
	if not bursts.is_empty():
		check(bursts[0].at.is_equal_approx(at), "burst preserves the exact contact point")
		near(bursts[0].radius, 0.7, "contact burst is only seven tenths of a metre")
	for event in [Traits.Hit.PROC, Traits.Hit.TICK, Traits.Hit.AREA, Traits.Hit.PROJECTILE]:
		splash_contact(primary, at, event)
	check(close.hits.size() == 1 and rolls == 2 and bursts.size() == 1,
		"secondary/status/area/ranged damage cannot explode or roll extra attacks")
	body.authoritative = false
	body.note_attack_landed(primary, "right", 27.0, false, Traits.Hit.MELEE, at, 18.0)
	check(close.hits.size() == 1 and bursts.size() == 1 and rolls == 2,
		"replica ignores a contact receipt's gameplay payload")
	body.authoritative = true
	# The existing reliable contact packet is presentation-only, even with live victims nearby.
	var packet: Dictionary = bytes_to_var(var_to_bytes({"t": "staff_fx", "player_id": 1,
		"seq": 8001, "id": "ember_edge", "beat": "contact", "at": at,
		"normal": Vector3.UP, "radius": 0.7}))
	effects.apply_staff_fx(packet)
	check(close.hits.size() == 1 and rolls == 2 and bursts.size() == 1,
		"remote compact explosion never resolves damage or another attack")
	var spark: StaffInk
	for node in world.get_children():
		if node is StaffInk and node._id == "ember_edge": spark = node
	check(is_instance_valid(spark), "reliable Ember contact creates its fiery burst")
	if is_instance_valid(spark):
		check(spark.global_position.is_equal_approx(at), "replicated burst stays at the authoritative impact")
		var bounds: AABB = spark.global_transform * spark.get_aabb()
		for child: MeshInstance3D in spark.get_children():
			bounds = bounds.merge(child.global_transform * child.get_aabb())
		check(bounds.size[bounds.size.max_axis_index()] < 1.0,
			"the full fiery halo remains smaller than a torso, not a fireball plume")
		spark._process(0.29)
		check(spark.is_queued_for_deletion(), "compact burst expires within three tenths of a second")
	# Put the caster inside the sphere: its own collision layer must not admit self-damage.
	body.position = at - Vector3.UP * 1.2
	body.force_update_transform()
	body.combat.target_mask = 2 | 4
	await physics_frame
	splash_contact(primary, at)
	check(body.health == health, "a caster inside its own splash remains excluded")
	body.combat.target_mask = 2
	body.position = Vector3.ZERO
	for node in [primary, close, outside, friendly, covered, wall]: node.free()

func replication() -> void:
	equip("staff_fire")
	body.note_attack_landed(target, "right", 10.0, false, Traits.Hit.MELEE)
	body.ember_edge.advance(body, 1.25)
	replica.show()
	var packet: Array = bytes_to_var(var_to_bytes(body.pack_body_snapshot()))
	replica.apply_snapshot(Body.unpack_body_snapshot(packet), 1)
	near(replica.ember_edge.left, 5.75, "late join receives the remaining lifetime rather than restarting seven seconds")
	check(lit(replica.rig) and replica.melee_contact_bonus("right", Traits.Hit.MELEE) == 0.0,
		"replica displays both burning ends without owning their damage")
	body.ember_edge.advance(body, 5.75)
	replica.apply_snapshot(body.snapshot(), 2)
	check(not lit(replica.rig), "expiry snapshot extinguishes the remote staff")
	replica.apply_snapshot(Body.unpack_body_snapshot(packet), 1)
	check(not lit(replica.rig), "stale active snapshot cannot reignite an expired remote staff")
	replica.hide()

func damage_scaling() -> void:
	player = Player.new()
	body.add_child(player)
	player.bind(body, null, 1, 1, "staff_fire")
	for fixture in [
		{"melee": 0, "spell": 0, "worn_melee": 0.0, "worn_spell": 0.0, "compact": false},
		{"melee": 1, "spell": 0, "worn_melee": 0.0, "worn_spell": 0.0, "compact": false},
		{"melee": 0, "spell": 1, "worn_melee": 0.0, "worn_spell": 0.0, "compact": false},
		{"melee": 1, "spell": 1, "worn_melee": 0.5, "worn_spell": 1.0, "compact": false},
		{"melee": 1, "spell": 1, "worn_melee": 0.5, "worn_spell": 1.0, "compact": true},
	]:
		equip()
		if fixture.melee: check(player.take_mod("sharp_claws").ok, "melee damage upgrade fits staff")
		if fixture.spell: check(player.take_mod("arcane_focus").ok, "spell damage upgrade fits staff")
		if fixture.compact: check(player.take_mod("glass_springs").ok, "compact fits staff")
		body.rig.trinket_stats = {"melee_damage": fixture.worn_melee, "spell_damage": fixture.worn_spell}
		player.apply_stats()
		body.note_attack_landed(target, "right", 10.0, false, Traits.Hit.MELEE)
		die = 0.5
		var compact := 0.5 if fixture.compact else 1.0
		var spell_power := 0.1 / 1.1 if fixture.spell else 0.0
		var profile := float(player.active_profile().damage_mult)
		var hand_power := float(Player.Mods.get_mod("sharp_claws").stats.melee_damage_mult) * int(fixture.melee)
		var physical: float = body.rig.melee_base_damage("right") * (1.0 + float(fixture.worn_melee)) \
			* (1.0 + hand_power) * compact * profile
		var fire := 18.0 * (1.0 + float(fixture.worn_melee) + float(fixture.worn_spell)) \
			* (1.0 + hand_power + spell_power) * compact * profile
		near(strike(), physical + fire, "paid melee contact uses either damage channel, additive fire bonuses and compact once")
		near(body.combat._swing_state("right").damage, physical, "spell bonus leaves the physical portion unchanged")
		for event in [Traits.Hit.PROJECTILE, Traits.Hit.AREA, Traits.Hit.TICK, Traits.Hit.PROC]:
			near(body.melee_contact_bonus("right", event), 0.0, "fire never leaks into a non-melee payload")
	equip()
	player.ability_levels = {"ember_edge": 10}
	die = 0.5
	body.note_attack_landed(target, "right", 10.0, true, Traits.Hit.MELEE)
	check(not lit(body.rig), "rank ten and critical hits cannot raise the fixed fifty-percent chance")
	die = 0.499999
	body.note_attack_landed(target, "right", 10.0, true, Traits.Hit.MELEE)
	near(body.ember_edge.left, 7.0, "rank ten cannot lengthen the fixed seven-second lifetime")
	var fire_at_cap := body.melee_contact_bonus("right", Traits.Hit.MELEE)
	var base_fire := 18.0 * float(player.active_profile().damage_mult)
	near(fire_at_cap, base_fire * Rules.proc_power("ember_edge", 10), "fire pays the displayed rank multiplier once")
	player.ability_levels.ember_edge = 9
	check(body.melee_contact_bonus("right", Traits.Hit.MELEE) < fire_at_cap, "the last rank improves live fire")
	player.ability_levels.ember_edge = 11
	near(body.melee_contact_bonus("right", Traits.Hit.MELEE), fire_at_cap, "excess ranks add no fire")

func spell_and_melee_abilities() -> void:
	equip()
	check(player.carrier_tags().has("spell_radius"), "Ember starter still offers upgrades for its real right-click Fireball")
	var before := effects.missiles().size()
	check(body.combat.begin_staff() and body.ability.active_id == "fireball", "Ember starter retains a real right-click spell")
	advance(body.ability.duration / body.ability.playback_rate + DT)
	check(effects.missiles().size() == before + 1 and not lit(body.rig), "ranged spell casts without activating melee ignition")
	check(player.gain_ability("spin_slash"), "staff with Ember Edge earns a two-handed melee ability")
	check(body.combat.begin_melee("right", "diagonal_right") and body.ability.active_id == "spin_slash", "staff performs the earned melee ability")
	advance(body.ability.duration / body.ability.playback_rate + DT)
	check(lit(body.rig), "paid melee ability hits can activate Ember Edge")
	body.combat.stop()

func cleanup() -> void:
	for transition in ["gear", "downed", "dead", "revive", "unbind"]:
		equip()
		body.note_attack_landed(target, "right", 10.0, false, Traits.Hit.MELEE)
		var old_staff = body.rig.active_staff
		check(lit(body.rig), transition + " starts with active fire")
		match transition:
			"gear": body.rig.apply_loadout(State.build_loadout("staff_bone", "", {}))
			"downed": body.enter_downed()
			"dead": body._die(99)
			"revive": body.revive()
			"unbind": player.unbind()
		check(body.ember_edge.left == 0.0 and not old_staff.get_node("EmberEdge").is_visible_in_tree(), transition + " clears the timed imbue")
		for end in ["Heel", "Head"]:
			check(not old_staff.get_node("EmberEdge/" + end + "/FireEmbers").emitting, transition + " stops " + end + " particles")

func flames(weapon: String) -> void:
	die = 0.0
	var staff = body.rig.active_staff
	var tip: float = staff.contact_tip_z
	body.note_attack_landed(target, "right", 10.0, false, Traits.Hit.MELEE)
	for variant in ["diagonal_right", "diagonal_left", "overhead"]:
		check(body.combat.begin_melee("right", variant), "flaming staff admits " + variant)
		for phase: float in [0.25, 0.55, 0.85]:
			var seconds: float = body.rig.melee_seconds("right")
			var step: float = maxf(0.0, seconds * phase - body.rig.melee_progress_for("right") * seconds)
			advance(step)
			var head: Node3D = staff.get_node("EmberEdge/Head")
			var heel: Node3D = staff.get_node("EmberEdge/Heel")
			check(head.global_position.distance_to(staff.to_global(Vector3(0, 0, tip))) < 0.001 \
				and heel.global_position.distance_to(staff.to_global(Vector3(0, 0, staff.SHAFT_START))) < 0.001,
				"both flames follow the rigid staff endpoints through " + variant)
			await capture("%s-%s-%02d" % [weapon, variant, int(phase * 100)])
		advance(body.rig.melee_seconds("right") + DT)
	near(staff.contact_tip_z, tip, "flame geometry never extends staff collision reach")
	body.note_attack_landed(target, "right", 10.0, false, Traits.Hit.MELEE)
	check(body.combat.begin_staff(), "ignition does not block right-click casting")
	advance(body.ability.duration * 0.55 / body.ability.playback_rate)
	await capture(weapon + "-cast")
	advance(body.ability.duration / body.ability.playback_rate + DT)
	for frame in 90: await process_frame
	await capture(weapon + "-idle")
	body.ember_edge.advance(body, 7.0)
	await capture(weapon + "-off")
	check(not lit(body.rig), "both ends extinguish together")
	if not capture_dir.is_empty():
		var card := Card.new()
		root.add_child(card)
		card.position = Vector2(24, 24)
		card.compose(Card.ability_entry("ember_edge", 1, true, true))
		await capture(weapon + "-starter")
		card.free()


func starter_bay_capture() -> void:
	if capture_dir.is_empty(): return
	var bay := preload("res://scripts/warband/armory_starter_bay.gd").new()
	world.add_child(bay)
	var eye := world.get_viewport().get_camera_3d()
	for weapon in ["staff_fire", "staff_bone"]:
		var rows: Array = []
		var options := Rules.starter_options_for_item(State.ITEMS[weapon])
		for slot in options.size():
			rows.append({"ability": options[slot], "slot": slot, "selected": options[slot] == "ember_edge"})
		bay.show_rows(rows)
		check(bay.get_node("Rite3").visible == (weapon == "staff_fire"), "only Ember Staff displays the Ember Edge starter stand")
		if weapon == "staff_fire":
			eye.look_at_from_position(Vector3(4, 2.1, -8.3), Vector3(4, 1.3, -12.2))
		else:
			eye.look_at_from_position(Vector3(0, 5, 9), Vector3(0, 1.7, -12.2))
		await capture(weapon + "-starter-rites")
	bay.free()


func wall_obstruction() -> void:
	equip()
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4.0, 3.0, 0.08)
	shape.shape = box
	wall.add_child(shape)
	wall.position = Vector3(0, 1.5, -0.6)
	world.add_child(wall)
	await physics_frame
	await physics_frame
	check(body.combat.begin_melee("right", "diagonal_right"), "staff can attempt a cut toward a wall")
	advance(body.rig.melee_seconds("right") + DT)
	check(target.hits.is_empty() and rolls == 0 and not lit(body.rig), "real wall contact stops the staff without triggering ignition behind it")
	wall.queue_free()
	await physics_frame
	await physics_frame


func bone_staff_exclusion() -> void:
	equip("staff_fire")
	player.ability_levels = {"ember_edge": 4}
	body.note_attack_landed(target, "right", 10.0, false, Traits.Hit.MELEE)
	check(lit(body.rig), "Ember Staff activates its owned Ember Edge ranks")
	body.rig.apply_loadout(State.build_loadout("staff_bone", "", {}))
	player.set_weapon("staff_bone")
	body.rig.starter_choices = {"staff": "ember_edge"}
	player.apply_stats()
	check(Rules.primary_starter(body.rig) == "fireball" and not player.can_gain_ability("ember_edge"),
		"a stale Ember selection cannot supply a Bone Staff starter or reward")
	var before := rolls
	body.note_attack_landed(target, "right", 10.0, false, Traits.Hit.MELEE)
	check(rolls == before and body.ember_edge.left == 0.0 and not lit(body.rig),
		"earned Ember ranks cannot ignite the Bone Staff or spend a proc roll")
	near(body.melee_contact_bonus("right", Traits.Hit.MELEE), 0.0, "Bone Staff never receives Ember fire damage")
	replica.show()
	var packet := body.snapshot()
	packet.ember = 7.0
	replica.apply_snapshot(packet, 3)
	check(replica.ember_edge.left == 0.0 and not lit(replica.rig),
		"a stale ignition snapshot cannot light the Bone Staff")
	replica.hide()
