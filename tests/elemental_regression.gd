extends SceneTree
## Resolve paid contacts against real hostiles. Step the field clock explicitly
## so expiry, simultaneous sources and frame hitches don't depend on wall time.
const Elements = preload("res://scripts/elements.gd")
const Rules = preload("res://scripts/ability_rules.gd")
const Traits = preload("res://scripts/attack_traits.gd")
const Body = preload("res://scripts/warband/warband_body.gd")
const Player = preload("res://scripts/roguelite/run_player.gd")
const Director = preload("res://scripts/roguelite/run_director.gd")
const Spawn = preload("res://scripts/roguelite/blood_spawn.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const State = preload("res://scripts/player_state.gd")
const Spell = preload("res://scripts/spell_projectile.gd")
const Arrow = preload("res://scripts/arrow.gd")
const Throw = preload("res://scripts/thrown_weapon.gd")
const Copy = preload("res://scripts/ui/ability_copy.gd")

var room := Node3D.new()
var host := Director.new()
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("ELEMENTAL_FAIL " + message)

func near(actual: float, expected: float, message: String) -> void:
	check(absf(actual - expected) < 0.002, "%s: %.4f vs %.4f" % [message, actual, expected])

func hero(peer: int, weapon: String) -> Player:
	var actor := Body.new()
	actor.authoritative = true
	room.add_child(actor)
	actor.configure(peer, "Champion", Vector3.ZERO)
	actor.set_physics_process(false)
	actor.rig.apply_loadout(State.build_loadout(weapon, "", {}))
	var player := Player.new()
	actor.add_child(player)
	player.bind(actor, host, peer, peer, weapon)
	player.set_physics_process(false)
	host.players[peer] = player
	return player

func hostile() -> Spawn:
	var enemy := Spawn.new()
	enemy.configure({"form": 0}, 10.0, 1.0, 1.0)
	enemy.position = Vector3(0, 0, -2)
	room.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.max_health = 1000.0
	enemy.health = 1000.0
	host._mob_specs[enemy.get_instance_id()] = {"kind": "blood_spawn"}
	return enemy

func run() -> void:
	root.add_child(room)
	host.stage = room
	host.world = room
	host.run_active = true
	var a := hero(1, "staff_bone")
	var b := hero(2, "bow_short")
	var enemy := hostile()
	await physics_frame
	await physics_frame
	check_doses(enemy)
	check_contacts(enemy, a, b)
	check_rewards(enemy, a, b)
	check_authority(a, b)
	check_copy()
	host.free()
	room.free()
	print("ELEMENTAL_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(int(failures > 0))

func check_doses(enemy: Spawn) -> void:
	var ledger := host.elements
	for element: String in ["nature", "fire"]:
		var before := enemy.health
		var share := 0.12 if element == "nature" else 0.32
		ledger.apply(enemy, element, 100.0, 1)
		ledger.advance(0.7)
		ledger.apply(enemy, element, 50.0, 2)
		near(enemy.health, before, element + " does not pay early")
		ledger.advance(3.3)
		near(before - enemy.health, share * (100.0 + 37.5), element + " keeps both doses through a long frame")
		near(Elements.motion(enemy), 0.75 if element == "nature" else 1.0, element + " controls only while present")
		ledger.advance(0.7)
		near(before - enemy.health, share * 150.0, element + " pays both totals without refreshing the first")
		check(ledger.is_empty() and Elements.motion(enemy) == 1.0, element + " ends cleanly")
	ledger.apply(enemy, "physical", 100.0, 1)
	ledger.apply(enemy, "physical", 103.0, 2)
	near(Elements.exposure(enemy, "physical"), 1.06, "two Bleeds increase physical hits")
	near(Elements.exposure(enemy, "fire"), 1.0, "Bleed does not boost fire")
	var hp := enemy.health
	ledger.advance(1.0)
	near(hp - enemy.health, 8.0 * 1.06, "Bleed damage is physical and never double-dips on exposure")
	ledger.apply(enemy, "ice", 50.0, 2)
	ledger.apply(enemy, "fire", 108.0, 2)
	hp = enemy.health
	ledger.advance(1.0)
	near(hp - enemy.health, 8.0 * 1.10 + 8.64, "Cold increases both physical and burning ticks")
	near(Elements.motion(enemy), 0.85, "cold slows before freeze")
	ledger.apply(enemy, "ice", 30.0, 1)
	ledger.apply(enemy, "ice", 30.0, 2)
	near(Elements.motion(enemy), 0.0, "third Cold freezes across player slots")
	ledger.advance(1.0)
	ledger.apply(enemy, "nature", 20.0, 2)
	for i in 12: ledger.apply(enemy, "ice", 10.0, 1)
	near(Elements.motion(enemy), 0.75, "freeze lockout leaves the strongest slow, not permanent stun")
	near(Elements.exposure(enemy, "nature"), 1.4, "Cold caps at ten")
	ledger.advance(3.0)
	ledger.apply(enemy, "ice", 10.0, 1)
	near(Elements.motion(enemy), 0.0, "fresh hit after cooldown can freeze again")
	ledger.clear()
	near(Elements.motion(enemy), 1.0, "field change immediately thaws a living body")
	for i in 13: ledger.apply(enemy, "fire", float(i + 1), 1)
	hp = enemy.health
	ledger.advance(15.0)
	near(hp - enemy.health, 85.0 * 0.32, "newest ten Burns pay once, including their last tick")
	var removed := hostile()
	ledger.apply(removed, "nature", 10.0, 1)
	removed.free()
	ledger.advance(0.1)
	check(ledger.is_empty(), "retiring a live target removes all doses")

func check_contacts(enemy: Spawn, a: Player, b: Player) -> void:
	var hit := enemy.get_aim_position()
	var hp := enemy.health
	var arrow := Arrow.new()
	arrow.shooter = b.body
	arrow.source_id = b.body.slot
	arrow.damage = 20.0
	arrow.on_hit = b.hit_hook()
	room.add_child(arrow)
	arrow._apply_body_hit(enemy, hit, false)
	var thrown := Throw.new()
	thrown.shooter = b.body
	thrown.source_id = b.body.slot
	thrown.damage = 20.0
	thrown.on_hit = b.hit_hook()
	room.add_child(thrown)
	thrown._apply_body_hit(enemy, hit, false)
	thrown.free()
	near(hp - enemy.health, 40.6, "ordinary shaft and throw share physical vulnerability")
	var spell := Spell.new()
	spell.shooter = a.body
	spell.source_id = a.body.slot
	spell.element = Rules.by_id("frost_shard").element
	spell.on_hit = a.hit_hook({}, spell.element)
	spell.damage = 10.0
	spell._apply_direct(enemy, hit)
	spell.free()
	near(hp - enemy.health, 50.6, "ice projectile ignores bleed")
	var combat = a.body.combat
	combat.target_mask = 2
	combat.source_id = a.body.slot
	combat.ability_blast(hit, 0.7, 10.0, 0.0, {}, "nature")
	combat.ability_beam(hit + Vector3.BACK, Vector3.FORWARD, 2.0, 0.5, 10.0)
	near(hp - enemy.health, 71.4, "blast and ray both benefit from Cold")
	near(Elements.motion(enemy), 0.75, "blast retains the seed's Nature after flight")
	hp = enemy.health
	var streak: int = a.engine.streak
	host.elements.advance(1.0)
	near(hp - enemy.health, 1.10 * 1.6 + 1.04 * (0.30 + 0.80), "each attack pays only the matching status")
	check(a.engine.streak == streak, "ticks never pay a fresh hit")
	host.elements.clear()
	combat.ability_strike(2.8, 360.0, 12.0, 0.0, true, true, {}, 3, 0, Callable(), Vector3.FORWARD, "ice")
	near(Elements.motion(enemy), 0.85, "a melee ring retains its own element")
	host.elements.clear()

func check_rewards(enemy: Spawn, a: Player, b: Player) -> void:
	var offers := a.chest_draft(Mods.CHEST_DAMAGE, Mods.RARITY_COMMON, 200)
	for id in ["lingering_pain", "cold_steel", "venom_oil", "burn_shot", "chill_shot"]:
		check(offers.has(id) and Mods.inventory_group_of(id) == Mods.INVENTORY_DAMAGE, "common damage offer: " + id)
	check(b.chest_draft(Mods.CHEST_DAMAGE, Mods.RARITY_COMMON, 200).has("bleed_shot") and not offers.has("bleed_shot"), "bow-only extra bleed respects staff kit")
	check(a.take_mod("lingering_pain").ok and a.take_mod("lingering_pain").ok, "damage over time stacks")
	var hp := enemy.health
	a.hit_hook({}, "fire").call(enemy, enemy.global_position, 100.0, false, 1.0)
	near(enemy.health, hp, "Lingering Pain never adds contact damage")
	host.elements.advance(4.0)
	near(hp - enemy.health, 32.0 * 1.30, "two ranks buy 30% more damage over time")
	check(a.engine.add_mod("lingering_pain", 8) and not a.take_mod("lingering_pain").ok, "tenth copy caps the bonus")
	check(not a.chest_draft(Mods.CHEST_DAMAGE, Mods.RARITY_COMMON, 200).has("lingering_pain"), "capped bonus leaves the chest")
	for id in ["venom_oil", "burn_shot", "chill_shot"]: check(a.engine.add_mod(id, 10), "coat a weapon with " + id)
	check(a.take_mod("mark_expert").ok, "can acquire Elemental Expert")
	near(Elements.multiplier(enemy, "physical", a.body), 1.0, "held ailments do not count as ailments on a foe")
	a.melee_hit(enemy, "right", 50.0, false, Traits.Hit.MELEE)
	near(Elements.multiplier(enemy, "physical", a.body), 1.16 * 1.07, "all four statuses count once on the next hit")
	near(Elements.multiplier(enemy, "fire", b.body), 1.04, "team shares exposure but not personal upgrades")
	var events: int = a.engine.events
	host.elements.advance(5.0)
	check(host.elements.is_empty() and a.engine.events == events, "stacking oils cannot recursively apply themselves")

func check_authority(a: Player, b: Player) -> void:
	var enemy := hostile()
	var stale := b.hit_hook({}, "fire")
	host._floor_serial += 1
	stale.call(enemy, enemy.position, 25.0, false, 1.0)
	host._client = true
	b.melee_hit(enemy, "right", 25.0, false, Traits.Hit.MELEE)
	host._client = false
	b.melee_hit(enemy, "right", 0.0, false, Traits.Hit.MELEE)
	check(host.elements.is_empty(), "stale, guest and unpaid contacts give no stacks")
	check(b.take_mod("stamina_on_kill").ok, "equip kill refund")
	b.body.stamina = 5.0
	enemy.health = 3.5
	host.elements.apply(enemy, "fire", 10.0, a.body.slot, a)
	host.elements.apply(enemy, "fire", 25.0, b.body.slot, b)
	host.elements.advance(5.0)
	check(not enemy.alive and a.kills == 0 and b.kills == 1 and b.body.stamina == 7.0,
		"only the owner of the lethal dose receives the kill and refund")
	check(host.elements.is_empty(), "death cancels pending ticks")

func check_copy() -> void:
	for id in Rules.catalog_ids():
		var row := Rules.by_id(id)
		var copy := Copy.new(row, 2, Rules.is_starter(id))
		var damaging := (Traits.of(row) & Traits.Trait.DAMAGE) != 0
		check(Elements.ORDER.has(copy.element) and (not copy.status.is_empty()) == damaging,
			id + ": only damage promises a status")
	var first := Copy.new(Rules.by_id("winter_star"), 1, false)
	var last := Copy.new(Rules.by_id("winter_star"), 10, false)
	check(first.outcome != last.outcome and first.status == last.status, "Ice rank increases the blast price, not freeze duration")
	var ward := Copy.new(Rules.by_id("ember_ward"), 2, false)
	check(ward.outcome.contains("6.36s") and not ward.description().contains("Burn"), "ward ranks buy lifetime, never a false Burn promise")
