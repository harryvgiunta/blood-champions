extends SceneTree
## Independent interaction contracts: carrier family is not payload capability,
## and a contact's origin decides its trigger budget before any dice are spent.
const Traits = preload("res://scripts/attack_traits.gd")
const Rules = preload("res://scripts/ability_rules.gd")
const Proc = preload("res://scripts/roguelite/proc_engine.gd")
const Player = preload("res://scripts/roguelite/run_player.gd")
const Body = preload("res://scripts/warband/warband_body.gd")
const State = preload("res://scripts/player_state.gd")
const Fixture = preload("res://tests/combat_proc_fixture.gd")
const Effects = preload("res://scripts/warband/warband_abilities.gd")

const CAPABILITIES := {
	"quick_cut": ["skill_power", "ability_recast_chance", "ability_cleave"],
	"backstab": ["skill_power", "ability_recast_chance"],
	"three_strike": ["skill_power", "ability_recast_chance", "ability_cleave"],
	"snap_shot": ["skill_power", "ability_recast_chance", "ability_pierce", "projectile_bounce", "arrow_split", "extra_arrow_chance", "arrow_homing", "bow_spiral", "ability_speed_mult"],
	"fireball": ["skill_power", "ability_recast_chance", "ability_pierce", "projectile_bounce", "ability_radius", "ability_speed_mult"],
	"bone_spear": ["skill_power", "ability_recast_chance", "ability_pierce", "projectile_bounce", "ability_speed_mult"],
	"fire_ray": ["skill_power", "ability_recast_chance", "ability_radius"],
	"ember_edge": ["skill_power"],
	"focus": [], "ember_ward": [], "energy_shield": [], "stone_skin": [],
	"charge": [], "dash": [], "bandage": [], "healing_potion": [],
}
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("ATTACK_CLASSIFICATION " + message)

func run() -> void:
	for definition in Rules.ABILITIES:
		var traits := Traits.of(definition)
		var effect: Dictionary = definition.get("effect", {})
		if definition.has("consume"):
			check(traits == Traits.Trait.MEDICINE, str(definition.id) + " medicine is neither a spell nor an attack")
		elif not definition.has("effect"):
			check(traits == Traits.Trait.MOVEMENT, str(definition.id) + " movement-only action has no damage capabilities")
		else:
			check(Traits.SHAPES.has(effect.get("kind", "")), str(definition.id) + " needs an explicit payload classification")
			check(not (traits & Traits.Trait.WARD) or not (traits & Traits.Trait.DAMAGE), str(definition.id) + " cannot make a ward a damaging hit")
	for id in CAPABILITIES:
		for key in Traits.MODIFIERS:
			check(Traits.supports(Rules.by_id(id), key) == CAPABILITIES[id].has(key), id + " modifier=" + key)
	check(not Traits.supports(Rules.by_id("fireball"), "unknown_modifier"), "unknown capabilities do not silently opt in")
	var hybrid := Traits.of(Rules.by_id("lunge_thrust"))
	check((hybrid & Traits.Trait.MOVEMENT) != 0 and (hybrid & Traits.Trait.MELEE) != 0,
		"travelling melee keeps both movement and contact capabilities")
	var ember := Rules.by_id("ember_edge")
	check(Rules.is_melee(ember) and not Rules.is_spell(ember) and not Rules.needs_standing(ember),
		"Ember Edge is melee damage, not a performed strike or spell")
	check(Rules.on_melee_hit(ember) and not Rules.performed_ids().has("ember_edge"),
		"the melee-hit passive does not require an animation performance")
	hit_matrix()
	await layer_scope()
	print("ATTACK_CLASSIFICATION_REGRESSION checks=", checks, " failures=", failures,
		" catalog=", Rules.ABILITIES.size(), " modifier_pairs=", CAPABILITIES.size() * Traits.MODIFIERS.size())
	quit(int(failures != 0))

func hit_matrix() -> void:
	var target := Node3D.new()
	var oracle := RandomNumberGenerator.new()
	var seed_value := -1
	for candidate in 4096:
		oracle.seed = candidate
		if oracle.randf() < 0.01:
			seed_value = candidate
			break
	check(seed_value >= 0, "independent successful chance sample exists")
	# The third field is the only event kinds allowed to produce this request.
	var rows := [
		["time_claws", "wound", [Traits.Hit.MELEE]],
		["bloodletting", "bleed", [Traits.Hit.MELEE]],
		["lucky_single", "extra_attack", [Traits.Hit.MELEE, Traits.Hit.PROJECTILE]],
		["double_tap", "extra_attack", [Traits.Hit.MELEE, Traits.Hit.PROJECTILE, Traits.Hit.AREA, Traits.Hit.TICK]],
		["health_shot", "heal", [Traits.Hit.MELEE, Traits.Hit.PROJECTILE, Traits.Hit.AREA, Traits.Hit.TICK]],
		["heal_on_hit", "heal", [Traits.Hit.MELEE, Traits.Hit.PROJECTILE, Traits.Hit.AREA, Traits.Hit.TICK]],
	]
	for row in rows:
		for event in [Traits.Hit.MELEE, Traits.Hit.PROJECTILE, Traits.Hit.AREA, Traits.Hit.TICK, Traits.Hit.PROC]:
			var engine := Proc.new(1, 1)
			check(engine.add_mod(row[0]), "unit calculator accepts " + row[0])
			engine.rng.seed = seed_value
			var state: int = engine.rng.state
			var requests := engine.on_hit({"target": target, "event": event, "damage": 20.0,
				"family": "sword", "is_melee": true, "fortune_direct": true})
			var allowed: bool = row[2].has(event)
			check(requests.size() == (1 if allowed else 0), "%s event=%d exact request budget" % [row[0], event])
			if allowed and requests.size() == 1:
				check(requests[0].kind == row[1], "%s event=%d produces only its declared consequence" % [row[0], event])
			if not allowed:
				check(engine.rng.state == state and engine.events == 0, "%s event=%d rejection consumes no dice" % [row[0], event])
			if event == Traits.Hit.PROC:
				check(engine.streak == 0, "secondary damage cannot increment direct-hit streaks")
	# Equipment eligibility and event eligibility are independent. A pure engine
	# with no carrier above tests events; a real staff must reject Double Tap.
	var staff := Proc.new()
	staff.set_carrier(["staff", "projectile", "attack_proc", "any"])
	check(not staff.add_mod("double_tap"), "a projectile-capable staff is not a bow for Double Tap")
	check(staff.add_mod("spell_siphon"), "staff-only repeat modifier still fits the staff")
	target.free()

func layer_scope() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var actor := Body.new()
	world.add_child(actor)
	actor.authoritative = true
	actor.set_physics_process(false)
	actor.rig.set_physics_process(false)
	actor.rig.apply_loadout(State.build_loadout("staff_fire", "", {}))
	actor.combat.set_motion(Vector3.ZERO, false, true)
	actor.combat.set_aim(Vector3(0, 1, -30))
	check(Fixture.prepare(actor, "staff_fire", "fire_ray"), "real staff owns Fire Ray")
	var player: Player = actor.roguelite
	player.set_physics_process(false)
	check(player.gain_ability("ember_ward"), "real staff owns Ember Ward")
	actor.ability.roll_sample = func(): return 0.0
	for id in ["piercing_hex", "ricochet_rounds", "ember_spread", "long_flight", "echo_cast"]:
		check(player.engine.add_mod(id), "staff equips " + id)
	player.engine.rng.seed = 17
	var effects := Effects.new()
	world.add_child(effects)
	effects.setup(world, null)
	effects.bind_body(actor)
	effects.child_entered_tree.connect(func(node): node.set_physics_process(false))
	var observed := {}
	actor.ability.layer_started.connect(func(layer):
		layer.cue.connect(func(id, _cue, _index):
			observed[id] = {"pierce": player.ability_pierce("staff"), "bounce": player.ability_bounces("staff"),
				"radius": player.ability_radius("staff"), "speed": player.ability_speed_scale("staff"),
				"power": player.ability_damage_multiplier("staff")}))
	check(actor.combat.begin_staff(), "one real attack starts primary and independent spell layers")
	actor.ability.advance(0.51)
	check(observed.has("fire_ray") and observed.has("ember_ward"), "each layer consumed its own authored cue")
	if observed.has("fire_ray"):
		var beam: Dictionary = observed.fire_ray
		check(beam.pierce == 0 and beam.bounce == 0 and beam.radius > 0.0 and beam.speed == 1.0,
			"beam inherits radius but cannot receive the primary projectile's hops, pierce or speed")
	if observed.has("ember_ward"):
		var ward: Dictionary = observed.ember_ward
		check(ward.pierce == 0 and ward.bounce == 0 and ward.radius == 0.0 and ward.speed == 1.0 and ward.power == 1.0,
			"ward cue cannot borrow a parallel projectile's attack modifiers")
	var flights := effects.missiles()
	check(not flights.is_empty(), "guaranteed primary still releases alongside the classified layers")
	if not flights.is_empty():
		check(flights[0].pierce == 1 and flights[0].bounces == 1 and flights[0].blast_radius > 3.0,
			"classification preserves actual projectile pierce, bounce and native blast expansion")
	actor.ability.cancel()
	world.free()
	await process_frame
