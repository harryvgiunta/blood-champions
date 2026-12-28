extends SceneTree
## Catalog execution, not definition self-comparison. Damage and contact schedules
## below are independent rank-one acceptance values for the equipped real kit.
## Repeat at the cap against the displayed multipliers, with the same contact
## counts, costs, travel windows, and unranked companions.
const Body = preload("res://scripts/warband/warband_body.gd")
const Clone = preload("res://scripts/ranger_clone.gd")
const Effects = preload("res://scripts/warband/warband_abilities.gd")
const Rules = preload("res://scripts/ability_rules.gd")
const State = preload("res://scripts/player_state.gd")
const Fixture = preload("res://tests/combat_proc_fixture.gd")

## Record receipts *after* the production defense/armor/health consumer, not a
## stand-in receiver. Every victim retains its real CharacterBody3D collider.
class Victim extends Body:
	var paid: Array[float] = []
	func take_damage(amount: float, source: int, headshot: bool = false,
			react: bool = true, weapon_class: String = "", incoming := Vector3.ZERO) -> void:
		var before := health
		super(amount, source, headshot, react, weapon_class, incoming)
		if health < before:
			paid.append(before - health)

## weapon, authored contact times, health lost per contact, authored duration.
const MELEE := {
	"double_slash": ["sword_short", [0.26, 0.52], [27.0, 27.0], 1.0],
	"lunge_thrust": ["sword_arming", [0.42], [68.4], 0.95],
	"spin_slash": ["sword_great", [0.16], [70.0], 0.3166667],
	"backstab": ["dagger_iron", [0.50], [28.0], 0.9],
	"quick_cut": ["sword_short", [0.30], [24.0], 0.7],
	"heavy_swing": ["sword_great", [0.38], [40.0], 0.9],
	"quick_stab": ["dagger_iron", [0.22], [12.6], 0.55],
	"shield_shove": ["sword_short", [0.30], [7.2], 0.7],
	"shield_bash": ["sword_short", [0.26], [27.0], 0.8],
	"shield_charge": ["sword_short", [0.34, 0.58], [18.0, 18.0], 1.15],
	"shield_slam": ["sword_short", [0.50], [39.6], 1.1],
	"butchers_cut": ["sword_short", [0.30], [27.0], 0.6],
	"gut_hook": ["sword_short", [0.34], [42.0], 0.7],
	"knife_work": ["dagger_iron", [0.10, 0.20, 0.30], [11.2, 11.2, 11.2], 0.36],
	"ground_breaker": ["sword_great", [0.42], [60.0], 0.85],
	"wide_sweep": ["sword_great", [0.38], [40.0], 0.75],
	"executioner": ["sword_great", [0.46], [110.0], 0.9],
	"rebuke": ["sword_short", [0.32], [23.4], 0.65],
	"three_strike": ["sword_short", [0.16, 0.40, 0.64], [16.8, 16.8, 36.0], 0.8],
	"crosscut": ["sword_short", [0.195, 0.39], [17.4, 17.4], 0.75],
	"fault_stamp": ["sword_great", [0.49], [27.5], 0.82],
	"needle_rush": ["dagger_iron", [0.22], [16.8], 0.50],
	"rim_hook": ["sword_short", [0.22], [13.5], 0.65],
	"silk_reprise": ["sword_arming", [0.20, 0.42], [12.16, 32.3], 0.80],
	"meridian_fall": ["sword_great", [0.48], [57.5], 1.02],
	"amber_hew": ["axe_makeshift", [0.52], [40.04], 0.96],
	"cairn_choir": ["branch_heavy", [0.42, 0.68], [15.3, 15.3], 0.92],
	"moth_stitch": ["dagger_iron", [0.12, 0.24], [11.48, 11.48], 0.44],
	"reedwake": ["javelin_iron", [0.23], [47.52], 0.68],
	"tidegate": ["sword_short", [0.26], [15.3], 0.64],
	"searing_arc": ["sword_arming", [0.30], [41.8], 0.70],
	"glacier_crash": ["sword_great", [0.50], [50.0], 1.0],
	"viper_fangs": ["dagger_iron", [0.15, 0.30], [15.4, 15.4], 0.50],
	"cinder_guard": ["sword_short", [0.35], [31.5], 0.80],
}
const RINGS := ["spin_slash", "shield_slam", "ground_breaker", "fault_stamp", "cairn_choir", "glacier_crash", "cinder_guard"]
const STAGGER := {"shield_shove": 0.2, "shield_bash": 0.55,
	"shield_charge": 0.45, "shield_slam": 0.65, "rebuke": 1.0,
	"rim_hook": 0.65, "tidegate": 0.72, "ground_breaker": 1.5,
	"fault_stamp": 0.36, "cairn_choir": 0.2, "backstab": 0.35, "glacier_crash": 0.55, "cinder_guard": 0.40}
const SHIELDS := ["shield_shove", "shield_bash", "shield_charge", "shield_slam", "rebuke", "rim_hook", "tidegate", "cinder_guard"]
## Independent travel integrals in metres at the body's 5.5 m/s base speed.
const TRAVEL := {"lunge_thrust": 5.346, "shield_bash": 0.484,
	"shield_charge": 4.356, "needle_rush": 1.32, "reedwake": 1.6335,
	"tidegate": 1.045, "dash": 11.0}
## weapon, release times, arrows per release, damage per body, bodies per arrow,
## authored duration. Recurve / longbow / crossbow prices include the run profile.
const BOW := {
	"barrage": ["bow_short", [0.22, 0.34, 0.46, 0.58, 0.70, 0.82], 1, 15.0, 1, 1.15],
	"triple_volley": ["bow_short", [0.0], 3, 26.6, 1, 0.26],
	"piercing_shot": ["bow_short", [0.0], 1, 78.0, 4, 0.26],
	"snap_shot": ["bow_short", [0.0], 1, 10.5, 1, 0.26],
	"rain_of_ash": ["bow_short", [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0], 1, 15.0, 1, 0.26],
	"skewer": ["bow_short", [0.0], 1, 114.0, 6, 0.26],
	"twin_nock": ["bow_short", [0.0], 2, 16.5, 1, 0.26],
	"heron_flight": ["bow_recurve", [0.0, 0.09, 0.18], 1, 15.694, 1, 0.26],
	"belfry_bolt": ["xbow_heavy", [0.0], 1, 95.22, 2, 0.26],
	"rime_fan": ["bow_short", [0.0], 3, 23.56, 1, 0.26],
	"briar_volley": ["bow_short", [0.0], 2, 30.4, 1, 0.26],
}
## weapon, release time, damage, pierce contacts, blast reaches flank, duration.
## Nonstarters deliberately execute beside the guaranteed 18-damage Fireball.
const STAFF := {
	"fireball": ["staff_fire", 0.50, 18.0, 1, true, 1.2],
	"bone_spear": ["staff_bone", 0.46, 38.5, 4, false, 1.15],
	"cinder_lance": ["staff_fire", 0.26, 70.0, 5, false, 0.55],
	"grave_bloom": ["staff_bone", 0.34, 50.0, 1, true, 0.7],
	"splinter_bolt": ["staff_bone", 0.28, 32.0, 2, false, 0.70],
	"orrery_seed": ["staff_fire", 0.36, 30.0, 2, true, 0.86],
	"thorn_lance": ["staff_bone", 0.35, 46.0, 4, false, 0.80],
	"sporeburst": ["staff_bone", 0.40, 43.0, 1, true, 0.85],
	"frost_shard": ["staff_bone", 0.25, 51.0, 3, false, 0.60],
	"winter_star": ["staff_bone", 0.45, 47.0, 1, true, 0.90],
	"sun_cinder": ["staff_fire", 0.40, 39.0, 2, true, 1.0],
	"blood_needle": ["staff_bone", 0.20, 44.0, 5, false, 0.50],
}
## weapon, health paid from a 20-point hit, stamina paid, ward life, pose duration.
const WARDS := {
	"focus": ["sword_short", 16.0, 4.8, 4.0, 0.5],
	"energy_shield": ["sword_short", 10.0, 20.0, 9.0, 0.9],
	"stone_skin": ["sword_short", 13.4, 10.56, 5.0, 0.5],
	"ember_ward": ["staff_fire", 12.0, 16.0, 6.0, 0.6],
}
const OTHER := {"fire_ray": "player", "dash": "player", "charge": "enemy_only",
	"bandage": "consumable", "healing_potion": "consumable"}

var world := Node3D.new()
var body := Body.new()
var effects := Effects.new()
var targets: Array = []
var launched: Array = []
var failures := 0
var checks := 0
var case_id := "catalog"
var case_rank := 1
var case_power := 1.0
var elapsed := 0.0
var moving := false
var committed_travel := 0.0
var selected := ""
var executed: Array[String] = []
var finished: Array[String] = []

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("ATTACK_CATALOG %s rank %d: %s" % [case_id, case_rank, message])

func near(actual: float, expected: float, message: String, tolerance: float = 0.015) -> void:
	check(absf(actual - expected) <= tolerance,
		"%s expected=%.5f actual=%.5f" % [message, expected, actual])

func run() -> void:
	seed(413789)
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if args[i].begins_with("--id="): selected = args[i].trim_prefix("--id=")
		elif args[i] == "--id" and i + 1 < args.size(): selected = args[i + 1]
	var coverage := {}
	for table in [MELEE, BOW, STAFF, WARDS, OTHER]:
		for id in table:
			check(not coverage.has(id), "duplicate coverage " + id)
			coverage[id] = true
	for definition in Rules.ABILITIES:
		check(coverage.has(definition.id), "new catalog row needs execution coverage: " + str(definition.id))
	for id in coverage:
		check(not Rules.by_id(id).is_empty(), "removed catalog row retains stale coverage: " + id)
	check(selected.is_empty() or coverage.has(selected), "unknown --id=" + selected)
	root.add_child(world)
	current_scene = world
	world.add_child(body)
	body.configure(1, "Catalog caster", Vector3.ZERO)
	body.authoritative = true
	body.set_physics_process(false)
	body.set_process(false)
	body.rig.set_physics_process(false)
	body.combat.target_mask = 2
	body.combat.damage_enabled = true
	body.ability.finished.connect(func(id): finished.append(id))
	body.ability.layer_started.connect(func(layer):
		layer.finished.connect(func(id): finished.append(id)))
	world.add_child(effects)
	effects.setup(world, null)
	effects.bind_body(body)
	effects.set_physics_process(false)
	effects.child_entered_tree.connect(func(node):
		if node is Effects.Arrow or node is Effects.SpellProjectile or node is Effects.FireRay:
			node.set_physics_process(false)
			launched.append(node))
	var floor_body := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(100.0, 1.0, 100.0)
	floor_shape.shape = box
	floor_body.add_child(floor_shape)
	floor_body.position.y = -0.5
	world.add_child(floor_body)
	for i in 8:
		var target := Victim.new()
		target.slot = i + 10
		target.authoritative = true
		world.add_child(target)
		target.configure(i + 11, "Catalog victim", Vector3(30.0, 0.0, i * 2.0))
		target.collision_layer = 2
		target.set_physics_process(false)
		target.set_process(false)
		target.rig.set_physics_process(false)
		target.rig.apply_loadout(State.build_loadout("", "", {}))
		targets.append(target)
	await physics_frame
	await physics_frame
	for rank in [1, 10]:
		case_rank = rank
		for id in MELEE:
			if wants(id): await melee_case(id, MELEE[id])
		for id in BOW:
			if wants(id): await bow_case(id, BOW[id])
		for id in STAFF:
			if wants(id): await staff_case(id, STAFF[id])
		for id in WARDS:
			if wants(id): await ward_case(id, WARDS[id])
		if wants("fire_ray"): await beam_case()
		if wants("dash"): await dash_case()
	case_rank = 1
	if wants("charge"): await charge_case()
	for id in ["bandage", "healing_potion"]:
		if wants(id): await medicine_case(id)
	world.free()
	print("ATTACK_CATALOG_REGRESSION checks=", checks, " failures=", failures,
		" executed=", executed.size(), " ids=", ",".join(executed))
	quit(int(failures != 0))

func wants(id: String) -> bool:
	return selected.is_empty() or selected == id

func prepare(id: String, weapon: String, off: String = "") -> void:
	case_id = id
	executed.append(id if case_rank == 1 else id + "@10")
	case_power = 1.0 if case_rank == 1 else Rules.proc_power(id, case_rank)
	elapsed = 0.0
	moving = false
	committed_travel = 0.0
	launched.clear()
	finished.clear()
	body.revive()
	body.position = Vector3.ZERO
	body.velocity = Vector3.ZERO
	body.rig.position = Vector3.ZERO
	body.rig.rotation = Vector3.ZERO
	body.rig.apply_loadout(State.build_loadout(weapon, off, {}))
	body.combat.set_motion(Vector3.ZERO, false, true)
	body.combat.set_aim(Vector3(0.0, 1.0, -20.0))
	body.combat.damage_enabled = true
	body.combat.target_mask = 2
	if id not in ["charge", "bandage", "healing_potion"]:
		check(Fixture.prepare(body, weapon, id), "real RunPlayer accepts compatible equipped skill")
		if case_rank > 1:
			body.roguelite.ability_levels[id] = case_rank
		body.roguelite.set_physics_process(false)
		body.roguelite.engine.rng.seed = 413789
	for i in targets.size():
		var target = targets[i]
		target.revive()
		target.collision_layer = 2
		target.position = Vector3(30.0, 0.0, i * 2.0)
		target.rig.position = Vector3.ZERO
		target.rig.rotation = Vector3.ZERO
		target.max_health = 10000.0
		target.health = 10000.0
		target.paid.clear()
		# A broad real capsule catches a whole fan without replacing damage.
		for child in target.get_children():
			if child is CollisionShape3D and child.shape is CapsuleShape3D:
				child.shape.radius = 0.7
				child.shape.height = 2.4

func start() -> void:
	var accepted := false
	if body.rig.staff_active:
		accepted = body.combat.begin_staff()
	elif body.rig.weapon == "bow":
		accepted = Fixture.loose(body)
	elif SHIELDS.has(case_id):
		body.set_block(true, Vector3.FORWARD)
		accepted = body.receive_melee(10.0, targets[0].slot, targets[0].global_position) == Body.Combat.DEFENSE_BLOCK
	else:
		accepted = body.combat.begin_melee("right", "overhead")
	check(accepted, "combat admitted the action")
	var found: bool = body.ability.active_id == case_id
	for layer in body.ability._layers:
		found = found or layer.active_id == case_id
	check(found, "requested authored runner executes, including parallel staff layers")
	near(total_paid(), 0.0, "release itself cannot damage a remote collider")

func total_paid() -> float:
	var total := 0.0
	for target in targets:
		total += 10000.0 - target.health
	return total

func receipts() -> int:
	var total := 0
	for target in targets: total += target.paid.size()
	return total

## Explicit ordering: existing flights finish this interval before new release
## cues. No engine-time damage, wall-clock timers, or ad-hoc hit callbacks.
func tick(delta: float) -> void:
	for node in launched:
		if not is_instance_valid(node) or node.is_queued_for_deletion(): continue
		if node is Effects.FireRay: node._physics_process(delta)
		elif node.flying: node._physics_process(delta)
	if moving:
		var travelling: bool = not body.ability.step_velocity(delta).is_zero_approx()
		body.step(delta, [])
		# After the travel window the normal locomotion controller brakes its
		# momentum. Measure the skill's distance before that separate motion.
		if travelling: committed_travel = -body.position.z
	else:
		body.ability.advance(delta)
		body.combat.advance(delta)
	body.rig.advance_animation(delta)
	elapsed += delta

func until(seconds: float, before_boundary := false) -> void:
	if moving:
		# move_and_slide consumes the engine's fixed physics interval, not an
		# arbitrary partial delta. Sample either side of a cue on real ticks.
		var boundary := seconds - (1.0 / 60.0 if before_boundary else 0.0)
		while elapsed < boundary - 0.0000001:
			tick(1.0 / 60.0)
	else:
		while elapsed < seconds - 0.0000001:
			tick(minf(1.0 / 60.0, seconds - elapsed))

func completed(id: String) -> void:
	check(finished.has(id), "authored performance reaches normal completion")
	check(not body.ability.active and body.ability._layers.is_empty(), "primary and layers release their action clocks")

func drain() -> void:
	var before := total_paid()
	for node in launched:
		if not is_instance_valid(node) or node.is_queued_for_deletion(): continue
		if node is Effects.FireRay:
			node._physics_process(9.0)
			check(node._stopped, "no active damaging ray after completion")
		else:
			node._physics_process(9.0)
			check(not node.flying or node.is_queued_for_deletion(), "no active damaging missile after flight lifetime")
	near(total_paid(), before, "cleanup cannot deal an unaccounted late hit")
	check(effects.practice_elements.is_empty(), "no live damaging poison remains")
	await process_frame

func synchronize() -> void:
	# physics_frame fires before broadphase updates. Settle both frames before
	# manually driving a query; otherwise it sees the preceding trial's shapes.
	await physics_frame
	await physics_frame

func melee_case(id: String, row: Array) -> void:
	prepare(id, row[0], "shield_buckler" if SHIELDS.has(id) else "")
	var fan := 3 if id == "three_strike" else (2 if id == "silk_reprise" else 1)
	if fan > 1:
		for i in 4: targets[i].position = Vector3((i - 1.5) * 0.22, 0.0, -1.2)
	else:
		targets[0].position = Vector3(0.0, 0.0, -1.0)
		targets[1].position = Vector3(0.0, 0.0, 1.0)
	if RINGS.has(id): fan = 2
	if TRAVEL.has(id):
		moving = true
		if id != "lunge_thrust": targets[0].position.z -= float(TRAVEL[id])
	if id == "backstab":
		targets[0].position.z = -3.0
		body.combat.set_aim(targets[0].get_aim_position())
	await synchronize()
	start()
	var rate: float = body.ability.playback_rate
	var accumulated := 0.0
	for i in row[1].size():
		if id != "lunge_thrust":
			until((float(row[1][i]) - 0.001) / rate, true)
			near(total_paid(), accumulated, "no wound before authored contact %d" % i)
		until((float(row[1][i]) + 0.001) / rate)
		accumulated += float(row[2][i]) * fan * case_power
		near(total_paid(), accumulated, "authored beat %d real health loss" % i)
		check(receipts() == (i + 1) * fan, "authored beat %d exact paid contacts" % i)
	until((float(row[3]) - 0.001) / rate, true)
	check(not finished.has(id), "performance retains its authored recovery duration")
	until((float(row[3]) + 0.02) / rate)
	completed(id)
	near(total_paid(), accumulated, "recovery never repeats damage")
	if STAGGER.has(id):
		check(targets[0].combat.stagger_time >= float(STAGGER[id]) - 0.001,
			"paid contact applies authored stagger to real target combat")
	if fan == 1: near(targets[1].health, 10000.0, "front attack excludes rear body")
	if TRAVEL.has(id): near(committed_travel, TRAVEL[id], "actual committed capsule travel", 0.05)
	if id == "backstab":
		check(body.position.z < -1.5 and body.position.distance_to(targets[0].position) < 1.5,
			"blink moved actual body behind target before the stab")
	await drain()
	print("CATALOG_CASE id=", id, " rank=", case_rank, " class=player health_loss=", total_paid(), " hits=", receipts())

func bow_case(id: String, row: Array) -> void:
	prepare(id, row[0])
	for i in int(row[4]) + (1 if int(row[4]) < 6 else 0):
		targets[i].position = Vector3(0.0, 0.0, -3.0 - i * 2.0)
	await synchronize()
	start()
	var rate: float = body.ability.playback_rate
	if float(row[1][0]) > 0.0:
		until((float(row[1][0]) - 0.001) / rate)
		near(total_paid(), 0.0, "barrage windup has no premature arrow wound")
	var previous_time := -1.0
	for release_time in row[1]:
		var at := float(release_time)
		if at == previous_time: continue
		if at > 0.0:
			until((at - 0.001) / rate)
			var earlier := 0
			for scheduled in row[1]:
				if float(scheduled) < at: earlier += int(row[2])
			check(launched.size() == earlier, "no arrow before its authored release beat")
		until((at + 0.001) / rate)
		var due := 0
		for scheduled in row[1]:
			if float(scheduled) <= at: due += int(row[2])
		check(launched.size() == due, "all shafts on the authored release beat actually launch")
		previous_time = at
	until((float(row[5]) - 0.001) / rate)
	check(not finished.has(id), "bow performance retains its paid release/recovery window")
	until((float(row[5]) + 0.02) / rate + 1.0)
	completed(id)
	var arrows: int = row[1].size() * int(row[2])
	check(launched.size() == arrows, "exact authored arrow releases")
	near(total_paid(), float(row[3]) * arrows * int(row[4]) * case_power, "swept arrows pay expected aggregate health")
	check(receipts() == arrows * int(row[4]), "exact contacts including pierce exhaustion")
	if int(row[4]) < 6: near(targets[int(row[4])].health, 10000.0, "body beyond piercing budget is untouched")
	if id == "snap_shot":
		var before := total_paid()
		effects._physics_process(0.249)
		near(total_paid(), before, "poison waits for quarter-second tick")
		effects._physics_process(0.0011)
		near(total_paid(), before + 1.25 * case_power, "first poison tick pays real health")
		effects._physics_process(4.75)
		near(total_paid(), before + 25.0 * case_power, "five-second dose pays exactly twenty ticks")
		effects._physics_process(2.0)
		near(total_paid(), before + 25.0 * case_power, "expired poison never pays again")
	await drain()
	print("CATALOG_CASE id=", id, " rank=", case_rank, " class=player health_loss=", total_paid(), " hits=", receipts())

func staff_case(id: String, row: Array) -> void:
	prepare(id, row[0])
	# Wide spacing isolates terminal blasts from the previous pierced victim.
	for i in 6: targets[i].position = Vector3(0.0, 0.0, -3.0 - i * 6.0)
	var terminal: int = int(row[3]) - 1
	targets[6].position = Vector3(1.6, 0.0, -3.0 - terminal * 6.0)
	targets[7].position = Vector3(8.0, 0.0, -3.0)
	await synchronize()
	start()
	var rate: float = body.ability.playback_rate
	var primary_id: String = Rules.primary_starter(body.rig)
	var primary: bool = id == primary_id or id in ["fireball", "splinter_bolt", "orrery_seed"]
	until((minf(float(row[1]), 0.50) - 0.001) / rate)
	near(total_paid(), 0.0, "staff windup cannot wound before release")
	until((float(row[5]) - 0.001) / rate)
	check(not finished.has(id), "spell retains its own authored duration")
	until((maxf(float(row[5]), 1.2) + 0.02) / rate + 1.5)
	completed(id)
	var direct_hits: int = mini(6, int(row[3]) + (case_rank - 1 if id == "bone_spear" else 0))
	var expected: float = float(row[2]) * case_power * (direct_hits + (1 if row[4] else 0))
	var primary_flank := 0.0
	if not primary:
		if primary_id == "bone_spear":
			expected += 38.5 * 4.0
		else:
			expected += 18.0
			if terminal == 0:
				expected += 18.0
				primary_flank = 18.0
	near(total_paid(), expected, "real direct/piercing/blast damage plus guaranteed primary")
	check(launched.size() == (1 if primary else 2), "exact primary and parallel spell launches")
	near(targets[7].health, 10000.0, "spell cannot wound outside blast radius")
	if row[4]: near(10000.0 - targets[6].health, float(row[2]) * case_power + primary_flank, "terminal blast reaches off-axis body exactly once")
	else: near(targets[6].health, 10000.0, "nonexplosive spell leaves off-axis body untouched")
	await drain()
	print("CATALOG_CASE id=", id, " rank=", case_rank, " class=player health_loss=", total_paid(), " hits=", receipts())

func ward_case(id: String, row: Array) -> void:
	prepare(id, row[0])
	await synchronize()
	start()
	var rate: float = body.ability.playback_rate
	var life := float(row[3]) * case_power
	near(body.ward_seconds, life, "ward starts on admitted activation, not presentation cue")
	body.health = 100.0
	body.stamina = 100.0
	body.take_damage(20.0, 99, false, false)
	near(100.0 - body.health, row[1], "real damage consumer retains ward remainder")
	near(100.0 - body.stamina, row[2], "ward transfers exact damage price to stamina")
	until((maxf(float(row[4]), 1.2) + 0.02) / rate)
	completed(id)
	body._tick_ward(life - 0.001)
	check(body.ward_seconds > 0.0, "ward survives until its own lifetime, beyond cast completion")
	body._tick_ward(0.002)
	var before: float = body.health
	var stamina: float = body.stamina
	body.take_damage(20.0, 99, false, false)
	near(before - body.health, 20.0, "expired ward no longer absorbs")
	near(body.stamina, stamina, "expired ward no longer charges stamina")
	await drain()
	print("CATALOG_CASE id=", id, " rank=", case_rank, " class=player ward_health=", row[1], " ward_stamina=", row[2], " life=", life)

func beam_case() -> void:
	prepare("fire_ray", "staff_fire")
	targets[0].position = Vector3(0.0, 0.0, -3.0)
	targets[1].position = Vector3(0.0, 0.0, -7.0)
	targets[2].position = Vector3(3.0, 0.0, -7.0)
	await synchronize()
	start()
	until(1.21)
	check(not body.ability.active and not body.ability._layers.is_empty(), "ray layer keeps its own long clock after primary recovery")
	until(2.42)
	completed("fire_ray")
	near(10000.0 - targets[0].health, 120.0 * case_power + 18.0, "ranked beam plus unranked primary burst")
	near(10000.0 - targets[1].health, 120.0 * case_power, "far body takes full two-point-four-second beam integral")
	near(targets[2].health, 10000.0, "off-axis body never burns")
	check(targets[1].paid.size() == 12, "twelve authored beam ticks, no finish tick duplication")
	await drain()
	print("CATALOG_CASE id=fire_ray rank=", case_rank, " class=player health_loss=", total_paid(), " hits=", receipts())

func dash_case() -> void:
	prepare("dash", "sword_short")
	moving = true
	await synchronize()
	start()
	var rate: float = body.ability.playback_rate
	var remote = targets[0].ability
	remote.apply_snapshot(body.ability.pack_snapshot())
	var travel: Vector3 = remote.step_velocity(1.0 / rate) / rate
	near(travel.distance_to(Vector3.FORWARD * 11.0 * case_power), 0.0, "replica predicts the ranked dash without local inventory")
	remote.reset()
	until(1.02 / rate)
	completed("dash")
	near(committed_travel, 11.0 * case_power, "dash moves the collision body its ranked distance", 0.05)
	near(total_paid(), 0.0, "movement replacement never swings a hidden basic blade")
	await drain()
	print("CATALOG_CASE id=dash rank=", case_rank, " class=player committed_travel=", committed_travel)

func charge_case() -> void:
	prepare("charge", "")
	await synchronize()
	check(not body.combat.begin_melee(), "empty player hands cannot trigger enemy-only Charge")
	near(body.position.length(), 0.0, "refused player Charge does not move")
	var enemy := Clone.new()
	enemy.auto_ai = false
	world.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.rig.set_physics_process(false)
	# The clone base pace is 5.8 m/s, independent of the player's 5.5.
	for row in [["charge", "", "", 11.6, 10.0],
			["lunge_thrust", "sword_arming", "", 5.6376, 38.0],
			["shield_charge", "sword_short", "shield_kite", 4.5936, 35.0]]:
		enemy.position = Vector3(-10.0, 0.0, 0.0)
		enemy.rotation = Vector3.ZERO
		enemy.velocity = Vector3.ZERO
		enemy.rig.rotation = Vector3.ZERO
		enemy.rig.apply_loadout(State.build_enemy_loadout(row[1], row[2], {}))
		enemy.ability_id = row[0]
		enemy.stamina = 100.0
		enemy.combat.set_motion(Vector3.ZERO, false, true)
		enemy.combat.set_aim(Vector3(-10.0, 1.0, -20.0))
		await synchronize()
		near(enemy.position.z, 0.0, "hostile travel cannot precede activation")
		check(bool(enemy.ability.activate_enemy(Rules.by_id(row[0])).get("ok", false)), "enemy runner admits " + row[0])
		near(enemy.stamina, 100.0 - float(row[4]), "hostile performance pays authored stamina")
		near(enemy.position.z, 0.0, "admission is not an instantaneous teleport")
		for i in 80:
			if not enemy.ability.active: break
			enemy.step(1.0 / 60.0)
			enemy.rig.advance_animation(1.0 / 60.0)
		check(not enemy.ability.active and enemy.ability.finished_normally, "enemy " + row[0] + " completes")
		near(-enemy.position.z, float(row[3]), "hostile " + row[0] + " integrates actual committed travel", 0.20)
		var stopped: Vector3 = enemy.position
		# Exercise the production movement consumer without adding a new AI
		# patrol decision after the cast: residual cast velocity must be gone.
		for i in 12: enemy._apply_motion(1.0 / 60.0, Vector3.ZERO)
		near(Vector2(enemy.position.x - stopped.x, enemy.position.z - stopped.z).length(), 0.0,
			"finished hostile performance leaves no residual travel", 0.02)
		print("CATALOG_HOSTILE id=", row[0], " travelled=", -stopped.z)
	enemy.rig.apply_loadout(State.build_enemy_loadout("", "", {}))
	enemy.ability_id = "charge"
	enemy.stamina = 100.0
	check(bool(enemy.ability.activate_enemy(Rules.by_id("charge")).get("ok", false)), "second hostile Charge starts for interruption")
	for i in 6:
		enemy.step(1.0 / 60.0)
		enemy.rig.advance_animation(1.0 / 60.0)
	enemy.combat.stagger(0.5)
	var interrupted_at: Vector3 = enemy.position
	for i in 12: enemy._apply_motion(1.0 / 60.0, Vector3.ZERO)
	check(not enemy.ability.active and not enemy.ability.finished_normally, "stagger interrupts hostile Charge rather than completing it")
	near(Vector2(enemy.position.x - interrupted_at.x, enemy.position.z - interrupted_at.z).length(), 0.0,
		"interruption cancels the remaining committed travel", 0.02)
	print("CATALOG_CASE id=charge class=enemy_only variants=3 interruption=stagger")
	enemy.free()

func medicine_case(id: String) -> void:
	prepare(id, "sword_short")
	body.max_health = 100.0
	body.health = 20.0
	body.velocity = Vector3.DOWN
	await synchronize()
	body.move_and_slide()
	var pack = root.get_node_or_null("Warband")
	check(pack != null, "shared medicine autoload is present")
	if pack == null: return
	var kind := "potion" if id == "healing_potion" else "bandage"
	var saved: int = pack.supply_count(kind)
	pack.supplies[kind] = 1
	body.consume_ready[kind] = 0.0
	var done := [0]
	var receipt := func(completed_kind):
		if completed_kind == kind: done[0] += 1
	body.consume_completed.connect(receipt)
	check(body.try_consume(kind), "dedicated medicine control starts real body channel")
	check(pack.supply_count(kind) == 0, "accepted channel spends one shared dose")
	var duration := 0.5 if kind == "potion" else 3.0
	body._advance_consumable(duration - 0.001)
	near(body.health, 20.0, "medicine cannot heal before channel completion")
	check(done[0] == 0, "no early medicine completion receipt")
	body._advance_consumable(0.0011)
	check(done[0] == 1 and body.consume_kind.is_empty(), "one completion receipt for actual channel finish")
	if kind == "bandage":
		check(body.health < 20.1, "bandage starts a heal-over-time, not an instant heal")
		body._advance_consumable(3.0)
	near(body.health, 70.0 if kind == "potion" else 55.0, "exact completed medicine health gain")
	body._advance_consumable(2.0)
	near(body.health, 70.0 if kind == "potion" else 55.0, "completed medicine cannot heal twice")
	pack.supplies[kind] = 1
	check(not body.try_consume(kind), "cooldown refuses a second stocked dose")
	check(pack.supply_count(kind) == 1, "cooldown refusal does not spend shared stock")
	body.consume_completed.disconnect(receipt)
	pack.supplies[kind] = saved
	print("CATALOG_CASE id=", id, " class=consumable healed=", body.health - 20.0, " receipts=", done[0])
