extends SceneTree
## Player admission, paid spell layers and on-hit techniques at stamina boundaries.
const Body = preload("res://scripts/warband/warband_body.gd")
const State = preload("res://scripts/player_state.gd")
const Rules = preload("res://scripts/ability_rules.gd")
const Player = preload("res://scripts/roguelite/run_player.gd")
const Effects = preload("res://scripts/warband/warband_abilities.gd")
const Traits = preload("res://scripts/attack_traits.gd")
const Stamina = preload("res://scripts/stamina.gd")
var world := Node3D.new()
var body := Body.new()
var player := Player.new()
var effects := Effects.new()
var failures := 0
var checks := 0
var rolls := 0
var activations := 0
var die := 0.0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("ABILITY_STAMINA_FAIL " + message)

func near(actual: float, expected: float, message: String) -> void:
	check(absf(actual - expected) < 0.00001, "%s: %.6f expected %.6f" % [message, actual, expected])

func sample() -> float:
	rolls += 1
	return die

func equip(weapon: String, off := "", starter := "") -> void:
	body.revive()
	body.combat.stop()
	body.rig.apply_loadout(State.build_loadout(weapon, off, {}))
	if not starter.is_empty():
		body.rig.starter_choices = {Rules.primary_family(body.rig): starter}
	player.set_weapon(weapon)
	player.ability_levels.clear()
	player.engine.replace_stacks({})
	player.apply_stats()
	body.stamina = body.max_stamina
	body.combat.set_motion(Vector3.ZERO, false, true)
	body.combat.set_aim(Vector3(0, 1, -20))
	body.ability.roll_sample = sample
	rolls = 0
	activations = 0
	die = 0.0

func clock(seconds: float) -> void:
	body.ability.advance(seconds)
	body.rig.advance_animation(seconds)
	body.combat.advance(seconds)

func run() -> void:
	root.add_child(world)
	current_scene = world
	body.authoritative = true
	world.add_child(body)
	body.configure(1, "Stamina caster", Vector3.ZERO)
	body.set_physics_process(false)
	body.rig.set_physics_process(false)
	body.add_child(player)
	player.bind(body, null, 1, 1729, "sword_short")
	player.set_physics_process(false)
	body.ability.activated.connect(func(_id, _definition): activations += 1)
	world.add_child(effects)
	effects.setup(world, null)
	effects.bind_body(body)
	effects.set_physics_process(false)
	await physics_frame
	melee_prices()
	bow_price()
	staff_prices()
	layer_prices()
	shield_prices()
	ember_prices()
	discounts()
	authority()
	player.unbind()
	world.free()
	await process_frame
	print("ABILITY_STAMINA_REGRESSION checks=", checks, " failures=", failures)
	quit(int(failures != 0))

func melee_prices() -> void:
	for row in [["sword_short", "quick_cut", 14.0], ["dagger_iron", "quick_stab", 8.0],
			["sword_great", "heavy_swing", 24.0], ["staff_bone", "heavy_swing", 24.0]]:
		var weapon: String = row[0]
		var id: String = row[1]
		var base: float = row[2]
		var price := float(Rules.by_id(id).stamina_cost)
		for exact in [false, true]:
			equip(weapon)
			if body.rig.staff_active:
				player.ability_levels[id] = 2
			body.stamina = base + price - (0.0 if exact else 0.001)
			check(body.combat.begin_melee(), weapon + " admits the affordable base swing")
			check((body.ability.active_id == id) == exact, weapon + " replacement requires full ability price")
			near(body.stamina, 0.0 if exact else price - 0.001, weapon + " charges only the performed action")
			var paid: float = body.stamina
			clock(3.0)
			near(body.stamina, paid, weapon + " authored cues and recovery never charge again")
		equip(weapon)
		body.stamina = 0.0
		check(not body.combat.begin_melee() and activations == 0 and rolls == 0,
			weapon + " empty pool cannot roll or perform an attack")
	# An unaffordable high-rank candidate cannot suppress a cheaper success.
	equip("sword_short")
	player.ability_levels["double_slash"] = 5
	body.stamina = 14.0 + float(Rules.by_id("quick_cut").stamina_cost)
	check(body.combat.begin_melee() and body.ability.active_id == "quick_cut",
		"affordable starter survives an unaffordable higher-rank technique")
	near(body.stamina, 0.0, "only the affordable replacement is purchased")

func bow_price() -> void:
	var price := float(Rules.by_id("snap_shot").stamina_cost)
	for exact in [false, true]:
		equip("bow_short")
		body.stamina = 12.0 + price - (0.0 if exact else 0.001)
		check(body.combat.begin_draw(), "bow begins an affordable draw")
		body.rig.advance_animation(body.rig.charge_seconds())
		body.combat.release_draw()
		check((body.ability.active_id == "snap_shot") == exact, "bow technique checks remaining stamina after shot")
		near(body.stamina, 0.0 if exact else price - 0.001, "bow pays shaft and affordable technique once")

func staff_prices() -> void:
	for id in ["fireball", "splinter_bolt"]:
		var price := float(Rules.by_id(id).stamina_cost)
		for amount in [0.0, price - 0.001, price]:
			equip("staff_fire", "", id)
			body.stamina = amount
			var before := effects.missiles().size()
			var accepted: bool = body.combat.begin_staff()
			check(accepted == (amount == price), id + " requires the complete spell price")
			near(body.stamina, 0.0 if accepted else amount, id + " rejected cast preserves stamina")
			if not accepted:
				check(activations == 0 and not body.ability.active and body.rig.phase == "READY"
					and effects.missiles().size() == before, id + " no paid pose, cue or missile on refusal")
			else:
				check(not body.combat.begin_staff(), id + " cannot debit a busy cast twice")
				clock(2.0)
				near(body.stamina, 0.0, id + " multiple cues do not spend more")
				check(effects.missiles().size() > before, id + " exact-price cast launches its real projectile")

func layer_prices() -> void:
	var primary := float(Rules.by_id("fireball").stamina_cost)
	var layer_price := float(Rules.by_id("cinder_lance").stamina_cost)
	for exact in [false, true]:
		equip("staff_fire")
		player.ability_levels = {"cinder_lance": 2, "fire_ray": 3}
		body.stamina = primary + layer_price - (0.0 if exact else 0.001)
		check(body.combat.begin_staff() and body.ability.active_id == "fireball",
			"primary spell is paid before any optional layer")
		check(body.ability._layers.size() == (1 if exact else 0), "each extra spell must afford its own price")
		if exact and not body.ability._layers.is_empty():
			check(body.ability._layers[0].active_id == "cinder_lance", "affordable layer starts; later expensive layer does not")
		near(body.stamina, 0.0 if exact else layer_price - 0.001, "layers cannot overdraw the shared pool")
		clock(3.0)
		near(body.stamina, 0.0 if exact else layer_price - 0.001, "layer cues never double-charge")

func shield_prices() -> void:
	var price := float(Rules.by_id("rim_hook").stamina_cost)
	for exact in [false, true]:
		equip("sword_short", "shield_buckler")
		check(player.gain_ability("rim_hook"), "shield earns a counter")
		body.stamina = Body.Combat.SHIELD_BLOCK_STAMINA + price - (0.0 if exact else 0.001)
		body.set_block(true, Vector3.FORWARD)
		check(body.block_ranged(Vector3.BACK, 99, null, body.get_aim_position()), "shield still pays its defensive block")
		check((body.ability.active_id == "rim_hook") == exact, "counter requires enough stamina after block")
		check(body.combat.blocking != exact, "unaffordable counter leaves the paid guard raised")
		near(body.stamina, 0.0 if exact else price - 0.001, "shield spends block plus only an affordable counter")

func ember_prices() -> void:
	var price := float(Rules.by_id("ember_edge").stamina_cost)
	equip("staff_fire", "", "ember_edge")
	body.stamina = price - 0.001
	body.ember_edge.on_hit(body, "right", 1.0, Traits.Hit.MELEE)
	check(body.ember_edge.left == 0.0 and rolls == 0, "unaffordable Ember Edge never ignites")
	near(body.stamina, price - 0.001, "unaffordable on-hit proc spends nothing")
	body.stamina = price
	body.ember_edge.on_hit(body, "right", 1.0, Traits.Hit.MELEE)
	near(body.stamina, 0.0, "Ember Edge spends once on ignition")
	body.ember_edge.advance(body, 2.0)
	var life: float = body.ember_edge.left
	body.ember_edge.on_hit(body, "right", 1.0, Traits.Hit.MELEE)
	near(body.ember_edge.left, life, "empty pool cannot refresh already-lit Ember Edge")
	body.stamina = price
	die = 1.0
	body.ember_edge.on_hit(body, "right", 1.0, Traits.Hit.MELEE)
	near(body.stamina, price, "failed on-hit chance is not billed")
	die = 0.0
	body.ember_edge.on_hit(body, "right", 1.0, Traits.Hit.MELEE)
	near(body.stamina, 0.0, "successful Ember refresh pays its price again")
	near(body.ember_edge.left, float(Rules.by_id("ember_edge").effect.seconds), "paid refresh restores full duration")

func discounts() -> void:
	equip("staff_fire", "", "splinter_bolt")
	check(player.take_mod("efficient_attacks").ok, "attack efficiency can be earned with a staff")
	var price := float(Rules.by_id("splinter_bolt").stamina_cost)
	near(Stamina.cost(body, price, true), price, "attack discount does not leak into ability price")
	check(player.take_mod("efficient_abilities").ok, "ability efficiency can be earned")
	body.stamina = price * 0.95
	check(body.combat.begin_staff(), "fractional exact discounted spell cost is admitted")
	near(body.stamina, 0.0, "spell uses its fractional discounted price without rounding")
	clock(2.0)
	for i in 9: check(player.take_mod("efficient_abilities").ok, "ability efficiency stacks")
	body.stamina = price * 0.5
	check(body.combat.begin_staff(), "maximum efficiency halves the spell price")
	near(body.stamina, 0.0, "discounted spell cannot go negative")
	near(Stamina.cost(body, 14.0), 13.3, "ability discount does not change attack discount")

func authority() -> void:
	equip("staff_fire")
	body.authoritative = false
	check(not body.combat.begin_staff() and not body.ability.resolve_attack(1.0), "replica cannot admit a spell")
	near(body.stamina, body.max_stamina, "replica never pays for simulated admission")
	body.authoritative = true
	body.enter_downed()
	var before: float = body.stamina
	check(not body.combat.begin_staff(), "downed player cannot cast")
	near(body.stamina, before, "downed cast spends nothing")
