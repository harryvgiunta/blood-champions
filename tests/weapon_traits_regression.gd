extends SceneTree
## Weapon classes, attack clocks, directional guard and throwing traits,
## including independently dressed player and enemy hands.
##
## Run: godot --headless --path . --script res://tests/weapon_traits_regression.gd

const Archer = preload("res://scripts/archer.gd")
const Combat = preload("res://scripts/combat.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const ItemPassives = preload("res://scripts/item_passives.gd")
const State = preload("res://scripts/player_state.gd")
const SeatLoadout = preload("res://scripts/seat_loadout.gd")
const Actor = preload("res://scripts/warband/warband_body.gd")
const Thrown = preload("res://scripts/thrown_weapon.gd")

const CLUB := "club_makeshift"
const LIMB := "branch_heavy"

var checks := 0
var failures := 0


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		print("WEAPON_TRAITS_FAIL  ", message)
		push_error(message)


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	var holder := Node3D.new()
	root.add_child(holder)
	check_classes()
	check_club_clocks(holder)
	check_new_blows(holder)
	check_loadout_hands(holder)
	check_paired_seats(holder)
	check_directional_guard(holder)
	check_nock_stack(holder)
	check_lodged_blade(holder)
	check_stagger_rules(holder)
	check_starting_weapon()
	holder.queue_free()
	await process_frame
	print("WEAPON_TRAITS_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)


# --- 1. what a piece is ----------------------------------------------------

func check_classes() -> void:
	check(ItemPassives.sword_class(0) == "sword", "a shortsword is a sword")
	check(ItemPassives.sword_class(2) == "greatsword",
		"the greatsword is its own class, so its click chain can be its own")
	check(ItemPassives.sword_class(3) == "blunt", "the club is blunt steel")
	check(ItemPassives.sword_class(4) == "blunt", "the whole limb is blunt steel")
	check(ItemPassives.sword_class(5) == "axe", "the axe is edged, not blunt")
	check(ItemPassives.sword_class(2, true) == "staff",
		"a staff is its own class whatever profile it reuses")
	check(ItemPassives.class_of(State.ITEMS[CLUB]) == "blunt", "the club's row reads blunt")
	check(ItemPassives.class_of(State.ITEMS[LIMB]) == "blunt", "the limb's row reads blunt")
	check(ItemPassives.class_of(State.ITEMS["axe_makeshift"]) == "axe",
		"the axe's row reads axe")
	check(ItemPassives.class_of(State.ITEMS["sword_short"]) == "sword",
		"a shortsword's row reads sword")
	check(ItemPassives.class_of(State.ITEMS["dagger_ironwood"]) == "dagger",
		"a shiv's row reads dagger")
	check(ItemPassives.class_of(State.ITEMS["staff_fire"]) == "staff",
		"a staff's row reads staff")
	check(ItemPassives.class_of(State.ITEMS["shield_wood"]).is_empty(),
		"a board is not something a hand swings")
	# The one rate table: the shank is untouched and the club's is its own.
	check(is_equal_approx(ItemPassives.variant_rate("dagger", "stab"), 3.0),
		"the dagger's forward stab is still three times as fast")
	check(is_equal_approx(ItemPassives.variant_rate("dagger", "overhead"), 1.0),
		"the dagger's downward blow is its own clip")
	check(is_equal_approx(ItemPassives.variant_damage_scale("dagger", "overhead"), 2.0),
		"and it drives down for double")
	check(is_equal_approx(ItemPassives.variant_rate("blunt", "overhead"), 1.0),
		"the club's overhand is its profile's own clip, not a sped one")
	check(is_equal_approx(ItemPassives.variant_rate("blunt", "diagonal_right"), 1.0),
		"the club's sweep is not")
	check(is_equal_approx(ItemPassives.variant_rate("sword", "overhead"), 1.0),
		"a forged blade's overhand uses the unified base rate")
	check(is_equal_approx(ItemPassives.variant_rate("sword", "diagonal_right"), 1.15),
		"a 1H sword gets its native +15% slash speed implicit")
	check(is_equal_approx(ItemPassives.axe_throw_chance("axe"), 0.10),
		"axes carry a native 10% chance on hit to throw at a nearby opponent")
	var axe_rows: Array = ItemPassives.effect_rows("axe")
	var axe_row_text := " ".join(axe_rows.map(func(r: Dictionary): return "%s:%s" % [r.label, r.value]))
	check("10%" in axe_row_text and "Throw" in axe_row_text,
		"axe passive rows surface both the 10% throw proc and Throw skill grant (%s)" % axe_row_text)
	check(is_equal_approx(ItemPassives.variant_damage_scale("blunt", "overhead"), 1.0),
		"the class adds no damage on its own")
	# The greatsword's chain and the paired swords.
	check(is_equal_approx(ItemPassives.combo_rate("greatsword"), 1.3),
		"a greatsword's second cut comes round 30% quicker")
	check(is_equal_approx(ItemPassives.combo_rate("sword"), 1.0),
		"a one-hander's does not")
	check(is_equal_approx(ItemPassives.dual_rate("sword", "sword"), 1.2),
		"a matched pair of one-handers swings 20% quicker")
	check(is_equal_approx(ItemPassives.dual_rate("sword", "blunt"), 1.0),
		"a sword beside a club is not a pair")
	check(is_equal_approx(ItemPassives.dual_block_chance("sword", "sword"), 0.25),
		"a matched pair turns a quarter of what reaches the body")
	check(is_zero_approx(ItemPassives.dual_block_chance("sword", "dagger")),
		"a sword and a shiv turn nothing")


# --- 2. the blow on the rig ------------------------------------------------

func check_club_clocks(holder: Node3D) -> void:
	var rig := Archer.new()
	holder.add_child(rig)
	rig.set_physics_process(false)
	rig.set_weapon("sword")
	rig.set_sword(3)
	check(rig.swing_weapon_class("right") == "blunt", "the rig reads the club as blunt steel")
	check(is_equal_approx(float(Archer.SWORD_DATA[3].seconds), 0.9),
		"the catalog still authors the club at 0.9 s")
	check(rig.begin_melee("right", "overhead"), "the club starts its overhand")
	var overhand: float = float(rig.melee_seconds("right"))
	check(is_equal_approx(overhand, 0.55),
		"the club's overhand shares its unified attack speed (%.3f s)" % overhand)
	rig.abort_melee("right")
	check(rig.begin_melee("right", "diagonal_right"), "the club starts its sweep")
	var sweep: float = float(rig.melee_seconds("right"))
	check(is_equal_approx(sweep, 0.55),
		"the club's sweep matches its unified attack speed (%.3f s)" % sweep)
	rig.abort_melee("right")
	check(is_equal_approx(rig.swing_damage("right"), 6.0),
		"a plain club overhand deals its authored six (%.2f)" % rig.swing_damage("right"))



	# A forged blade uses the unified base speed + its native diagonal slash speed implicit.
	rig.set_sword(0)
	check(rig.swing_weapon_class("right") == "sword", "a shortsword reads as a sword")
	check(rig.begin_melee("right", "overhead"), "the shortsword starts its overhand")
	check(is_equal_approx(float(rig.melee_seconds("right")), 0.60),
		"a sword's overhand uses its unified base speed")
	check(is_equal_approx(rig.swing_damage("right"), 30.0),
		"and deals its own damage (%.2f)" % rig.swing_damage("right"))
	rig.abort_melee("right")
	check(rig.begin_melee("right", "stab"), "the shortsword starts its stab")
	check(is_equal_approx(float(rig.melee_seconds("right")), 0.60),
		"a sword's stab uses the exact same base speed as overhead")
	rig.abort_melee("right")
	check(rig.begin_melee("right", "diagonal_right"), "the shortsword starts its diagonal slash")
	check(is_equal_approx(float(rig.melee_seconds("right")), 0.60 / 1.15),
		"and its diagonal slash is 15% faster via the sword implicit")
	rig.abort_melee("right")

	# A staff is its own class.
	rig.set_staff(0, true)
	check(rig.swing_weapon_class("right") == "staff", "the staff still reads as a staff")
	rig.set_staff(0, false)


# --- 2b. the other three class rules ---------------------------------------

## The dagger's downward blow, the greatsword's click chain and the paired
## one-handers, all read off a real rig.
func check_new_blows(holder: Node3D) -> void:
	var rig := Archer.new()
	holder.add_child(rig)
	rig.set_physics_process(false)

	# The wheel-down of a shiv is the authored downward strike, for double.
	rig.set_weapon("dagger")
	check(rig.begin_melee("right", "overhead"), "the shiv starts its downward blow")
	check(is_equal_approx(float(rig.melee_seconds("right")), 0.525),
		"dagger overhead shares the unified 0.525 s base speed")
	check(is_equal_approx(rig.swing_damage("right"), 28.0),
		"the downward blow drives 14 damage down for double (%.2f)"
			% rig.swing_damage("right"))
	check(rig._melee_clip_for("right", "overhead").name
			!= rig._melee_clip_for("right", "stab").name,
		"and it is not the forward lunge's clip")
	rig.abort_melee("right")
	check(rig.begin_melee("right", "stab"), "the shiv's forward lunge still starts")
	check(is_equal_approx(float(rig.melee_seconds("right")), 0.525 / 3.0),
		"Prison shank makes the iron dagger's forward stab 3x faster than its unified base speed")
	check(is_equal_approx(rig.swing_damage("right"), 14.0),
		"the forward lunge is still the plain stab (%.2f)" % rig.swing_damage("right"))
	rig.abort_melee("right")

	# A greatsword's second click comes round 30% quicker; an overhead breaks the pair.
	rig.set_weapon("sword")
	rig.set_sword(2)
	check(rig.begin_melee("right", "diagonal_right"), "the first cut starts")
	var first: float = float(rig.melee_seconds("right"))
	check(is_equal_approx(first, 1.02), "the first cut is the authored 1.02 s (%.3f)" % first)
	rig.abort_melee("right")
	check(rig.begin_melee("right", "diagonal_left"), "the second cut starts")
	var second: float = float(rig.melee_seconds("right"))
	check(absf(second - first / 1.3) < 0.0001,
		"the second is 30%% quicker (%.3f s)" % second)
	rig.abort_melee("right")
	check(rig.begin_melee("right", "diagonal_right"), "the third cut starts the pair again")
	check(is_equal_approx(float(rig.melee_seconds("right")), first),
		"and it is the full authored cut again")
	rig.abort_melee("right")
	rig.begin_melee("right", "overhead")
	rig.abort_melee("right")
	check(rig.begin_melee("right", "diagonal_right"), "an overhead breaks the pair")
	check(is_equal_approx(float(rig.melee_seconds("right")), first),
		"so the cut after it is the full one")

	# Enemy blade pairs retain their own tempo and guard traits.
	rig.apply_loadout(State.build_enemy_loadout("sword_short", "sword_short", {}))
	check(rig.weapon == "dual", "an enemy with two shortswords uses both blades")
	check(is_equal_approx(rig.dual_block_chance(), 0.25),
		"the pair turns a quarter of what reaches it (%.2f)" % rig.dual_block_chance())
	check(rig.begin_melee("right", "overhead"), "the pair starts an overhand")
	check(absf(float(rig.melee_seconds("right")) - 0.60 / 1.2) < 0.0001,
		"and swings it 20%% quicker (%.3f s)" % float(rig.melee_seconds("right")))
	rig.abort_melee("right")
	rig.apply_loadout(State.build_enemy_loadout("sword_short", "dagger_iron", {}))
	check(is_zero_approx(rig.dual_block_chance()),
		"a sword beside a shiv turns nothing")

	# The axe's double damage is reserved for skills.
	rig.set_weapon("sword")
	rig.set_sword(5)
	check(rig.swing_weapon_class("right") == "axe", "the axe reads as an axe")
	rig.trinket_stats = {"melee_damage": 0.25, "flat_melee": 3.0}
	check(is_equal_approx(Combat.throw_damage(rig), 2.0 * (14.0 + 3.0) * 1.25), "the axe doubles the modified hit including flat damage")
	check(is_equal_approx(AbilityRules.damage_for(AbilityRules.by_id("quick_cut"), rig), (30.0 + 3.0) * 1.25 * 0.8 * 2.0),
		"flat melee damage precedes gear, skill share and axe multipliers")
	rig.apply_trinkets({})
	check(is_equal_approx(rig.throw_speed(), 56.0), "the axe launches at full speed")
	check(rig.begin_melee("right", "overhead"), "the axe starts its overhand")
	check(absf(float(rig.melee_seconds("right")) - 0.66) < 0.0001,
		"axe overhand matches its unified 0.66 s attack speed (%.3f s)" % float(rig.melee_seconds("right")))
	rig.abort_melee("right")
	for axe_v: String in ["diagonal_right", "diagonal_left", "stab", "rising_return"]:
		check(rig.begin_melee("right", axe_v), "axe starts %s" % axe_v)
		check(is_equal_approx(float(rig.melee_seconds("right")), 0.66),
			"axe %s matches unified 0.66 s speed (got %.3f)" % [axe_v, float(rig.melee_seconds("right"))])
		rig.abort_melee("right")

	# The axe's blade skills pay double as well, and only the axe's: the same cut
	# is priced off the same row whichever hand holds it, but the hafted head
	# carries weight the other classes do not.
	var cut: Dictionary = AbilityRules.by_id("quick_cut")
	var axe_cut: float = AbilityRules.damage_for(cut, rig)
	rig.set_sword(0)
	var sword_cut: float = AbilityRules.damage_for(cut, rig)
	rig.set_sword(3)
	var club_cut: float = AbilityRules.damage_for(cut, rig)
	check(sword_cut > 0.0, "the cut is priced above zero (%.1f)" % sword_cut)
	check(is_equal_approx(axe_cut, sword_cut * 2.0),
		"a blade skill with the axe is worth double (%.1f vs %.1f)"
		% [axe_cut, sword_cut])
	check(is_equal_approx(club_cut, sword_cut),
		"and the blunt tier is priced as the sword is (%.1f)" % club_cut)

	rig.apply_loadout(State.build_loadout("bow_short", "", {}))
	rig.trinket_stats = {"ranged_damage": 0.2, "flat_ranged": 5.0}
	check(is_zero_approx(Combat.bow_damage(rig, 0.0, 3.0)), "zero draw scales all flat damage to zero")
	check(is_equal_approx(AbilityRules.damage_for(AbilityRules.by_id("snap_shot"), rig), (30.0 + 5.0) * 1.2 * 0.35),
		"flat ranged damage precedes gear and the skill's share")


# --- 3. the weld reaching the hand ----------------------------------------
## The production path from the warband's ledger to the rig: `SeatLoadout.apply`
## is what `PossessionController._apply_gear` and every re-dress call, and its
## `hands` payload is the only way `overhead_*` reaches a hand.
func check_loadout_hands(holder: Node3D) -> void:
	var rig := Archer.new()
	holder.add_child(rig)
	rig.set_physics_process(false)
	var kit := {"main": CLUB, "off": "", "bow": 0, "sword": 3, "armor": 0,
		"trinkets": {"off": ""}}
	SeatLoadout.apply(rig, kit)
	check(rig.swing_weapon_class("right") == "blunt",
		"the loadout dresses the club (%s)" % rig.swing_weapon_class("right"))
	check(rig.begin_melee("right", "overhead"), "and that hand swings it")
	check(is_equal_approx(float(rig.melee_seconds("right")), 0.55),
		"the club swings on its unified speed (%.3f s)" % float(rig.melee_seconds("right")))
	check(is_equal_approx(rig.swing_damage("right"), 6.0),
		"dealing the plain six (%.2f)" % rig.swing_damage("right"))
	rig.abort_melee("right")


func check_paired_seats(holder: Node3D) -> void:
	var host := Actor.new()
	var guest := Actor.new()
	host.authoritative = true
	holder.add_child(host)
	holder.add_child(guest)
	for pair: Array in [["sword_short", "sword_makeshift"], ["sword_makeshift", "sword_short"], ["sword_short", "sword_short"]]:
		SeatLoadout.apply(host.rig, {"main": pair[0], "off": pair[1]})
		guest.apply_snapshot(host.snapshot())
		for body in [host, guest]:
			var rig = body.rig
			check(rig.weapon == "dual" and rig.held_off_id == pair[1], "The seat draws both swords: " + str(pair))
			if rig.weapon != "dual": continue
			check(rig.active_sword != rig.active_off_weapon and rig.active_sword.visible and rig.active_off_weapon.visible,
				"Identical profile indices still require separate visible props")
			check(rig.active_sword.skin == ("makeshift" if pair[0] == "sword_makeshift" else "")
				and rig.active_off_weapon.skin == ("makeshift" if pair[1] == "sword_makeshift" else ""),
				"Each short blade retains its own model family: " + str(pair))
			if pair[0] != pair[1]:
				check(rig.active_sword.get_node("Model").mesh != rig.active_off_weapon.get_node("Model").mesh,
					"A cleaver and a shortsword draw distinct geometry even at the same profile index")
	SeatLoadout.apply(host.rig, {"main": "throwing_axe", "off": "dagger_ironwood", "starter_choices": {"sword": "amber_hew"}})
	guest.apply_snapshot(host.snapshot())
	check(guest.rig.swing_weapon_class("left") == "dagger" and guest.rig.melee_base_damage("left") == 10.0
		and AbilityRules.main_item(guest.rig) == "throwing_axe" and AbilityRules.primary_starter(guest.rig) == "amber_hew",
		"The shiv keeps its damage without replacing the axe's identity or starter")
	SeatLoadout.apply(host.rig, {"main": "dagger_throwing", "off": CLUB,
		"starter_choices": {"dagger": "moth_stitch", "sword": "amber_hew"}})
	guest.apply_snapshot(host.snapshot())
	check(guest.rig.main_hand_kind == "dagger" and guest.rig.dagger_index == 2 and guest.rig.off_weapon_index == 3
		and guest.rig.melee_reach("left") == 1.7 and guest.rig.melee_base_damage("left") == 6.0
		and AbilityRules.primary_starter(guest.rig) == "moth_stitch" and guest.rig.starter_choices.size() == 1,
		"A knife main keeps its own specialty; a left club retains its reach and base damage")
	if guest.rig.weapon == "dual":
		var left_at: Vector3 = guest.rig.get_blade_tip("left")
		var right_at: Vector3 = guest.rig.get_blade_tip("right")
		host.rig.run_off_rate_scale = 2.0
		check(host.rig.begin_melee("left", "diagonal_left") and host.rig.begin_melee("right", "diagonal_right"),
			"The two arms can enter different cuts together")
		host.rig.advance_animation(0.115)
		guest.apply_snapshot(host.snapshot())
		check(guest.rig.has_melee("left") and guest.rig.has_melee("right")
			and guest.rig.melee_variant("left") == "diagonal_left" and guest.rig.melee_variant("right") == "diagonal_right"
			and is_equal_approx(guest.rig.melee_seconds("left"), 0.55 / 2.0)
			and is_equal_approx(guest.rig.melee_seconds("right"), 0.42),
			"A late guest uses each committed hand's own swing clock and direction")
		check(guest.rig.get_blade_tip("left").distance_to(left_at) > 0.01 and guest.rig.get_blade_tip("right").distance_to(right_at) > 0.01,
			"Both equipped prop tips leave their carry position on the guest")
	SeatLoadout.apply(host.rig, {"main": "dagger_ironwood", "off": "shield_kite"})
	guest.apply_snapshot(host.snapshot())
	check(guest.rig.weapon == "dagger" and guest.rig.shield_equipped and not guest.rig.off_weapon_active,
		"Replacing a paired weapon with a shield restores the guest's single-dagger guard")
	host.free()
	guest.free()


# --- 4. where the guard is held -------------------------------------------

## The guard is a cone around the eye, in three dimensions: level answers a blow
## from the front, raised misses it and answers one that falls on the head. The
## poses follow the same line - a raised greatsword's hilt climbs with it.
func check_directional_guard(holder: Node3D) -> void:
	var rig := Archer.new()
	holder.add_child(rig)
	rig.set_physics_process(false)
	rig.set_weapon("sword")
	rig.set_sword(2)
	var combat := Combat.new()
	combat.rig = rig
	combat.grounded = true
	holder.add_child(combat)
	check(combat.start_block(Vector3.FORWARD), "a level guard goes up")
	var front: Vector3 = rig.global_position + Vector3(0, 0, -2.0)
	var chest: Vector3 = rig.global_position + Vector3.UP * Combat.BLOCK_CHEST_HEIGHT
	var head: Vector3 = rig.global_position + Vector3.UP * 1.72
	check(combat.resolve_melee_defense(front, chest) != Combat.DEFENSE_NONE,
		"a level guard stops the blow it is set for")
	check(combat.resolve_melee_defense(front, head) != Combat.DEFENSE_NONE,
		"and the one that lands high, inside its cone")
	# Raised: the guard line is the sky now.
	combat.face_block(Vector3.UP)
	check(rig._block_pitch > 1.2, "looking up raises the guard (%.2f rad)" % rig._block_pitch)
	check(combat.resolve_melee_defense(front, chest) == Combat.DEFENSE_NONE,
		"a guard held up does not stop a blow from the front")
	check(combat.resolve_melee_defense(front, head) != Combat.DEFENSE_NONE,
		"it stops the one falling on it")
	# Lowered: the same rule the other way.
	combat.face_block(Vector3.DOWN)
	check(rig._block_pitch < -1.2, "looking down drops it (%.2f rad)" % rig._block_pitch)
	check(combat.resolve_melee_defense(front, chest) == Combat.DEFENSE_NONE,
		"a dropped guard leaves the chest open")
	check(combat.resolve_melee_defense(front, rig.global_position + Vector3.UP * 0.5)
			!= Combat.DEFENSE_NONE, "and covers the legs")
	# A board covers a wider cone than a blade.
	combat.stop_block()
	rig.set_shield(true)
	combat.start_block(Vector3(0.5, 1.0, -1.0).normalized())
	check(combat.resolve_melee_defense(front, chest) != Combat.DEFENSE_NONE,
		"a shield held between the two covers a front blow")
	rig.set_shield(false)

	# The pose follows the line: a raised greatsword lifts its hilt over the head.
	combat.stop_block()
	rig.set_blocking(true, Vector3.FORWARD)
	rig.advance_animation(0.5)
	var level_hilt: float = rig.get_blade_base("right").y - rig.global_position.y
	rig.face_block(Vector3(0.0, 1.0, -0.25).normalized())
	rig.advance_animation(0.5)
	var raised_hilt: float = rig.get_blade_base("right").y - rig.global_position.y
	check(raised_hilt > level_hilt,
		"a raised guard carries the hilt higher (%.2f -> %.2f)" % [level_hilt, raised_hilt])
	rig.set_blocking(false)


# --- 5. the wire, and the blade that stays in a body -----------------------

## Nock-stacking: the wheel inside a draw pulls a shaft at a time, the release
## fires the whole bundle fanned, and a fresh draw starts with one.
func check_nock_stack(holder: Node3D) -> void:
	var rig := Archer.new()
	holder.add_child(rig)
	rig.set_physics_process(false)
	rig.set_weapon("bow")
	rig.aim_at(Vector3(0.0, 1.7, -30.0))
	check(rig.nock_arrows() == 1, "a bow carries one shaft on the string")
	check(rig.stack_nock(1) == 1, "the wheel does nothing outside a draw")
	rig.begin_draw()
	check(rig.phase == "DRAWING", "the string comes back (%s)" % str(rig.phase))
	check(rig.stack_nock(1) == 2, "a notch forward pinches a second shaft")
	check(rig.stack_nock(1) == 3, "and a third")
	check(rig.stack_nock(1) == 4, "and a fourth")
	check(rig.stack_nock(1) == 4, "the bundle is capped at one plus three")
	check(rig.stack_nock(-1) == 3, "a notch back puts one away")
	var shots: Array[Vector3] = []
	rig.arrow_released.connect(func(_origin: Vector3, direction: Vector3,
			_speed: float, _charge: float) -> void:
		shots.append(direction))
	rig.release_string()
	check(shots.size() == 3, "the release fires one missile per shaft (%d)" % shots.size())
	check(shots.size() == 3 and shots[0].angle_to(shots[2]) > 0.02,
		"and the bundle opens out rather than firing one line three times")
	check(rig.nock_arrows() == 1, "the stack is spent")
	# The shot's own recovery: a bow cannot be drawn again until the last shaft
	# has left and the arms have settled.
	rig.advance_animation(1.4)
	check(rig.phase == "READY", "the shot recovers (%s)" % str(rig.phase))
	rig.begin_draw()
	check(rig.nock_arrows() == 1, "and a fresh draw starts with one shaft again")
	rig.cancel_draw()
	check(rig.nock_arrows() == 1, "a cancelled draw leaves nothing on the string")

	# Drawn extras must follow the actual nock and flight direction through aim
	# changes and bow swaps, not hang down from the string-hand bone.
	for bow in Archer.BOW_DATA.size():
		rig.set_bow(bow)
		rig.begin_draw()
		rig.stack_nock(2)
		for aim in [Vector3(0, 1.7, -30), Vector3(8, 8, -20), Vector3(-8, 0.2, -20)]:
			rig.aim_at(aim)
			rig.advance_animation(0.15)
			var shown := 0
			for prop in rig._nock_props:
				if not prop.is_visible_in_tree(): continue
				shown += 1
				var tip: Vector3 = prop.get_node("ArrowTip").global_position
				var forward: Vector3 = prop.global_position.direction_to(tip)
				check(forward.dot(rig.active_bow.get_arrow_direction()) > 0.99,
					"bow %d extra shaft follows the aimed shot rather than the hand's axes" % bow)
				check(prop.global_position.distance_to(rig.active_bow.get_nock_position()) < 0.08,
					"bow %d extra shaft remains nocked while aiming" % bow)
			check(shown == 2, "two additional nocked shafts are visible (%d)" % shown)
		rig.cancel_draw()
		for prop in rig._nock_props:
			check(not prop.is_visible_in_tree(), "cancelled draw hides every extra shaft")


## A blade thrown into a body stays there and is the thrower's to pull back out.
func check_lodged_blade(holder: Node3D) -> void:
	var body = Actor.new()
	body.authoritative = true
	holder.add_child(body)
	var blade = Thrown.new()
	blade.piece_id = "axe_makeshift"
	blade.weapon_index = 5
	holder.add_child(blade)
	check(body.lodge_weapon(blade, "axe_makeshift"), "the axe sticks in the body")
	check(body.lodged_pieces() == ["axe_makeshift"], "the body is carrying a piece (%s)"
		% str(body.lodged_pieces()))
	check(bool(blade.get("lodged")), "and the missile knows it is not flying")
	check(body.lodged_pieces().size() == 1, "one blade, one entry")
	for index in body.LODGED_LIMIT:
		var extra = Thrown.new()
		holder.add_child(extra)
		body.lodge_weapon(extra, "sword_short")
	check(body.lodged_pieces().size() == body.LODGED_LIMIT,
		"a body wears only so many blades (%d)" % body.lodged_pieces().size())
	check(str(body.take_lodged()) == "sword_short", "the newest comes out first")
	check(body.lodged_pieces().size() == body.LODGED_LIMIT - 1, "and the body keeps the rest")
	check(str(body.take_lodged(0)) == "axe_makeshift", "the first one comes out by index")
	check(body.lodged_pieces().size() == body.LODGED_LIMIT - 2, "two blades left")
	while not body.lodged_pieces().is_empty():
		body.take_lodged()
	check(body.take_lodged().is_empty(), "an empty body hands back nothing")
	body.free()


# --- 6. the roll a blow earns ---------------------------------------------

func check_stagger_rules(holder: Node3D) -> void:
	var blade := Combat.stagger_chance_for(6.0, 100.0, "sword")
	check(is_equal_approx(blade, 0.02222222),
		"a six-point blade hit rolls its own small chance (%.4f)" % blade)
	var blunt := Combat.stagger_chance_for(6.0, 100.0, "blunt")
	check(absf(blunt - (blade + 0.35)) < 0.000001,
		"the club adds its own weight on top (%.4f)" % blunt)
	var blade_seconds := Combat.stagger_seconds(6.0, 100.0, "sword")
	var blunt_seconds := Combat.stagger_seconds(6.0, 100.0, "blunt")
	check(is_equal_approx(blade_seconds, 0.152),
		"an edge's stagger is the damage ramp alone (%.3f s)" % blade_seconds)
	check(is_equal_approx(blunt_seconds, 0.228),
		"the club holds a body half again as long (%.3f s)" % blunt_seconds)
	check(Combat.stagger_seconds(200.0, 100.0, "blunt") <= Combat.HIT_STAGGER_MAX + 0.000001,
		"the longer hold never leaves the ceiling")

	# A mob: an edge never breaks its line, a club's head does.
	var blades := 0
	var blunt_lands := 0
	var blunt_wrong := 0
	for roll in 400:
		if Combat.blunt_stagger(6.0, 100.0, "sword") > 0.0:
			blades += 1
		var landed := Combat.blunt_stagger(6.0, 100.0, "blunt")
		if landed > 0.0:
			blunt_lands += 1
			if absf(landed - blunt_seconds) > 0.000001:
				blunt_wrong += 1
	check(blades == 0, "a blade never staggers a devil (%d of 400)" % blades)
	check(blunt_lands > 0, "a club does (%d of 400)" % blunt_lands)
	check(blunt_lands < 400, "and it is still a roll, not a certainty (%d of 400)" % blunt_lands)
	check(blunt_wrong == 0, "every landed blunt stagger is the rolled figure")

	# The campaign body's own roll, which the note feeds.
	var rig := Archer.new()
	holder.add_child(rig)
	rig.set_physics_process(false)
	var combat := Combat.new()
	combat.rig = rig
	holder.add_child(combat)
	var staggered := 0
	for roll in 400:
		combat.stagger_time = 0.0
		combat.stagger_from_damage(0.0, 100.0, "blunt")
		if combat.stagger_time > 0.0:
			staggered += 1
			if absf(combat.stagger_time - Combat.HIT_STAGGER_MIN * 1.5) > 0.000001:
				check(false, "a landed chip stagger is the blunt hold (%.3f)"
					% combat.stagger_time)
	check(staggered > 0, "the club's weight lands a stagger (%d of 400)" % staggered)
	var edged := 0
	for roll in 400:
		combat.stagger_time = 0.0
		combat.stagger_from_damage(0.0, 100.0, "sword")
		if combat.stagger_time > 0.0:
			edged += 1
	check(edged == 0, "a chip from an edge never staggers (%d of 400)" % edged)


func check_starting_weapon() -> void:
	var warband := preload("res://scripts/warband/warband_state.gd").new()
	var player_id := warband.ensure_host_player()
	var gear := warband.roster.equipped_of(player_id)
	check(gear.main == warband.STARTING_WEAPON and gear.off.is_empty(),
		"a new host starts with the issued bow and an empty off hand")
	check(warband.is_armory_issue(player_id, "main"), "the starter is an armory issue")
	warband.free()
