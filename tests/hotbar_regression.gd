extends SceneTree
## The skill bar: five keys, one assignment per key.
##
## A skill is opened at game time - a run's ABILITY chest pays it and the set
## clears when the run ends - and assigned to a key on a body. The body's hands
## decide which assigned skills actually reach the keys: a bow skill waits while
## the sword is out and comes back with the bow, and a skill this run has not
## opened waits too. The family starters are automatic and fill the first free
## keys behind the assignment; the bandage and the potion are not on the bar at all
## (Z and V). A run upgrade can buy up to five more keys, and ten is the ceiling.
## This walks the catalog layer, the run's skill set, the rig's grant, the
## warband's per-body assignment, its save round-trip, the character screen's
## SKILLS page and the co-op refusal.

const Actor = preload("res://scripts/warband/warband_body.gd")
const State = preload("res://scripts/player_state.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const SeatLoadout = preload("res://scripts/seat_loadout.gd")
const DollScript = preload("res://scripts/warband/warband_paperdoll.gd")
const HudScript = preload("res://scripts/warband/warband_hud.gd")
const MetaScript = preload("res://scripts/roguelite/roguelite_meta.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const ProcEngine = preload("res://scripts/roguelite/proc_engine.gd")
const RunPlayer = preload("res://scripts/roguelite/run_player.gd")

const ARMOR := {"head": 0, "chest": 0, "hands": 0, "legs": 0, "feet": 0}
const TEST_SAVE := "user://hotbar_regression_state.json"
const TEST_META := "user://hotbar_regression_meta.json"

var checks := 0
var failures := 0
var warband
var meta

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
		print("HOTBAR_FAIL  ", message)

func _initialize() -> void:
	call_deferred("run")

func _on_watchdog() -> void:
	check(false, "the regression did not finish in time")
	print("HOTBAR_REGRESSION checks=", checks, " failures=", failures)
	quit(1)

func _remove(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _same(actual: Array, expected: Array) -> bool:
	if actual.size() != expected.size():
		return false
	for index in actual.size():
		if str(actual[index]) != str(expected[index]):
			return false
	return true

func _ids(definitions: Array) -> Array:
	var out := []
	for definition in definitions:
		var id := str(definition.get("id", ""))
		if not id.is_empty():
			out.append(id)
	return out

func tile_id(tile) -> String:
	var definition = tile.get("_definition")
	return str(definition.get("id", "")) if definition is Dictionary else ""

func tile_key(tile) -> String:
	var label = tile.get("_key")
	return str(label.text) if label != null else ""

## Every Label under a card, joined: what the player would actually read on it.
func _label_text(node: Node) -> String:
	var parts := PackedStringArray()
	for child in node.get_children():
		if child is Label:
			parts.append((child as Label).text)
		elif child.get_child_count() > 0:
			parts.append(_label_text(child))
	return "  ".join(parts)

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
	actor.combat.grounded = true
	return actor


func run() -> void:
	var watchdog := create_timer(30.0)
	watchdog.timeout.connect(_on_watchdog)
	_remove(TEST_SAVE)
	_remove(TEST_META)
	warband = root.get_node("Warband")
	warband.save_path = TEST_SAVE
	warband.reset_state()
	meta = root.get_node("Roguelite")
	meta.save_path = TEST_META
	meta.reset(false)
	var world := Node3D.new()
	world.name = "World"
	root.add_child(world)
	_check_catalog()
	_check_run_skills()
	_check_rig(world)
	_check_warband()
	_check_widened_bar()
	_check_slots_and_save()
	_check_paperdoll()
	world.queue_free()
	warband.reset_state()
	meta.reset(false)
	_remove(TEST_SAVE)
	_remove(TEST_META)
	print("HOTBAR_REGRESSION checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)


## The layer above the definitions: every combat ability names a family, a
## family has one fitting answer, and only the real skills are for sale.
func _check_catalog() -> void:
	check(AbilityRules.type_of(AbilityRules.by_id("barrage")) == AbilityRules.TYPE_BOW,
		"barrage is a bow skill")
	check(AbilityRules.type_of(AbilityRules.by_id("double_slash")) == AbilityRules.TYPE_SWORD,
		"double slash is a sword skill")
	check(AbilityRules.type_of(AbilityRules.by_id("executioner")) == AbilityRules.TYPE_TWO_HAND,
		"executioner is a two-hand skill")
	check(AbilityRules.type_of(AbilityRules.by_id("backstab")) == AbilityRules.TYPE_DAGGER,
		"backstab is a dagger skill")
	check(_same(AbilityRules.families_of(AbilityRules.by_id("fireball")),
		[AbilityRules.TYPE_STAFF]), "the starter spell is a staff skill")
	var untagged: Array[String] = []
	for id in AbilityRules.catalog_ids():
		var tags := AbilityRules.families_of(AbilityRules.by_id(id))
		if not AbilityRules.ABILITY_FAMILIES.has(id) or tags.is_empty():
			untagged.append(id)
			continue
		for family in tags:
			if not AbilityRules.FAMILIES.has(family):
				untagged.append("%s:%s" % [id, family])
	check(untagged.is_empty(), "every combat ability wears a known family tag (%s)"
		% str(untagged))
	var bow: Dictionary = State.ITEMS["bow_short"]
	var sword: Dictionary = State.ITEMS["sword_short"]
	var great: Dictionary = State.ITEMS["sword_great"]
	var staff: Dictionary = State.ITEMS["staff_fire"]
	var shield: Dictionary = State.ITEMS["shield_kite"]
	var bare := {}
	check(AbilityRules.fits_gear(AbilityRules.by_id("barrage"), bow, {}),
		"a bow carries barrage")
	check(not AbilityRules.fits_gear(AbilityRules.by_id("barrage"), sword, {}),
		"a sword does not carry barrage")
	check(AbilityRules.fits_gear(AbilityRules.by_id("double_slash"), great, {}),
		"a greatsword is still a sword")
	check(AbilityRules.fits_gear(AbilityRules.by_id("executioner"), great, {}),
		"a two-hand skill fits a greatsword")
	check(not AbilityRules.fits_gear(AbilityRules.by_id("executioner"), sword, {}),
		"a one-hander does not fit a two-hand skill")
	check(AbilityRules.fits_gear(AbilityRules.by_id("cinder_lance"), staff, {}),
		"a staff carries its lance")
	check(AbilityRules.fits_gear(AbilityRules.by_id("fireball"), staff, {}),
		"a staff carries the starter spell")
	check(not AbilityRules.fits_gear(AbilityRules.by_id("fireball"), bow, {})
			and not AbilityRules.fits_gear(AbilityRules.by_id("fireball"), sword, {})
			and not AbilityRules.fits_gear(AbilityRules.by_id("fireball"), bare, {}),
		"the starter is not carried by a bow, a sword or an empty hand")
	# Two tags are alternatives: a row that wears both is usable from either kit.
	var shared := [AbilityRules.TYPE_SWORD, AbilityRules.TYPE_SHIELD]
	check(AbilityRules.fits_any_family(shared, sword, {}),
		"a shared row fits its sword tag")
	check(AbilityRules.fits_any_family(shared, bow, shield),
		"and its shield tag")
	check(not AbilityRules.fits_any_family(shared, bow, {}),
		"but not a kit whose hands fit neither tag")
	check(AbilityRules.requirement_label(AbilityRules.by_id("fireball")) == "STAFF"
			and AbilityRules.family_label(AbilityRules.by_id("fireball")) == "STAFF",
		"the rack names the starter's family")
	check(AbilityRules.fits_gear(AbilityRules.by_id("shield_charge"), sword, shield),
		"a shield skill fits the board in the off hand")
	check(AbilityRules.fits_gear(AbilityRules.by_id("charge"), bare, {}),
		"the bare hand carries the charge")
	check(not AbilityRules.fits_gear(AbilityRules.by_id("charge"), sword, {}),
		"a sword does not carry the bare-hand charge")
	check(AbilityRules.unlockable_ids().has("barrage")
			and AbilityRules.unlockable_ids().has("dash")
			and not AbilityRules.unlockable_ids().has("fireball")
			and not AbilityRules.unlockable_ids().has("charge")
			and not AbilityRules.unlockable_ids().has("bandage"),
		"the starter, fallback and consumables are never a run's to open")
	check(AbilityRules.unlockable_ids().size() == 28,
		"there are 28 skills a run can open, got %d"
		% AbilityRules.unlockable_ids().size())
	check(AbilityRules.is_automatic("fireball")
			and AbilityRules.is_automatic("charge")
			and AbilityRules.is_automatic("bandage"),
		"starter, fallback and consumables are automatic")
	check(not AbilityRules.is_automatic("barrage"), "barrage is a run's to open")


## A skill is the run's: opening it is the run director's business, it is open at
## once, and the set goes back to empty when the run ends. Nothing about it is
## written to the player's ledger.
func _check_run_skills() -> void:
	warband.reset_state()
	var merc: int = warband.add_mercenary("Soul")
	check(warband.run_skill_ids(merc).is_empty(),
		"a body holds no skill before a run opens one")
	check(not warband.is_skill_open(merc, "barrage"),
		"and barrage is not open")
	check(warband.is_skill_open(merc, "fireball"),
		"while the family starter is always open")
	warband.begin_run()
	check(warband.note_run_skill(merc, "barrage"), "the run opens barrage")
	check(warband.is_skill_open(merc, "barrage"), "and the body may fire it")
	check(not warband.note_run_skill(merc, "barrage"),
		"opening the same skill twice is not a second opening")
	check(warband.run_skill_ids(merc) == ["barrage"],
		"the run's set is one id, got %s" % str(warband.run_skill_ids(merc)))
	check(not warband.note_run_skill(merc, "fireball"),
		"and a starter is never booked as the run's")
	warband.end_run()
	check(warband.run_skill_ids(merc).is_empty(),
		"the run ends and the set is empty, got %s" % str(warband.run_skill_ids(merc)))
	check(not warband.is_skill_open(merc, "barrage"),
		"so barrage is closed again")
	check(meta.get("unlocked_abilities") == null,
		"and there is no player-level ability ledger to write")


## The rig: equipped ids laid on the keys the player chose, then the starters in
## the first free keys; a weapon swap changes the visible row, not the list. The
## bandage and the potion are not on this row at all.
func _check_rig(world: Node3D) -> void:
	var actor := fighter(world, 0, Vector3.ZERO)
	actor.rig.apply_loadout(State.build_loadout("bow_short", "", ARMOR, {}, true))
	actor.rig.set_ability_loadout(["barrage", "triple_volley", "double_slash",
		"dash"])
	check(_same(_ids(AbilityRules.granted(actor.rig)),
		["barrage", "triple_volley", "snap_shot", "dash", "focus"]),
		"a bow shows its bow skills, the starter in the first free key and the any-hand dash, got %s"
		% str(_ids(AbilityRules.granted(actor.rig))))
	check(AbilityRules.granted(actor.rig).size() == AbilityRules.SLOT_COUNT,
		"the hotbar is five keys wide")
	check(AbilityRules.granted(actor.rig).size() == AbilityRules.slots_for(actor.rig),
		"and it is exactly as wide as the rig's own bar")

	var hud := HudScript.new()
	hud.name = "Hud"
	world.add_child(hud)
	hud.set_body(actor, "Probe", 1)
	var tiles: Array = hud.ability_tiles()
	check(tiles.size() == AbilityRules.MAX_SLOT_COUNT,
		"the HUD builds every key a bar can ever have, got %d" % tiles.size())
	check(tile_id(tiles[0]) == "barrage", "the HUD draws the first assigned skill")
	check(tile_key(tiles[0]) == "1", "the tile numbers stay the keys")
	var shown := 0
	for tile in tiles:
		if (tile as Control).visible:
			shown += 1
	check(shown == AbilityRules.SLOT_COUNT,
		"a five-key bar shows five frames, got %d" % shown)

	# A local profile change can precede a fresh gear dress. A new crossbow
	# must not still show (or fire) a learned wood-bow discipline in that gap.
	actor.rig.starter_choices = {"bow": "heron_flight"}
	hud._refresh_skills()
	check(tile_id(tiles[2]) == "heron_flight", "the wood bow shows its chosen discipline")
	actor.rig.set_bow(int(State.ITEMS.xbow_heavy.index))
	hud._refresh_skills()
	check(tile_id(tiles[2]) == "snap_shot" and actor.ability.definition(2).id == "snap_shot",
		"the new bow profile drops Heron Flight in both HUD and runner")

	# A sword hand: the bow skills wait, the sword skill and the any-hand skill
	# ride, and the stored list is untouched.
	actor.rig.apply_loadout(State.build_loadout("sword_short", "", ARMOR, {}, true))
	check(_same(_ids(AbilityRules.granted(actor.rig)),
		["quick_cut", "focus", "double_slash", "dash"]),
		"a sword shows its own skill, the two starters in the keys the bow rows freed and the any-hand skill, got %s"
		% str(_ids(AbilityRules.granted(actor.rig))))
	check(_same(Array(actor.rig.ability_loadout),
		["barrage", "triple_volley", "double_slash", "dash"]),
		"the equipped list survives the swap")

	# Back to the bow: the two bow skills return to the keys they were given.
	actor.rig.apply_loadout(State.build_loadout("bow_short", "", ARMOR, {}, true))
	check(_same(_ids(AbilityRules.granted(actor.rig)),
		["barrage", "triple_volley", "snap_shot", "dash", "focus"]),
		"the bow brings its rows back to their own keys")

	# Bare hands: the fallback charge takes the first free key, then Focus, and
	# the any-hand dash the bar still carries keeps its own key.
	actor.rig.apply_loadout(State.build_loadout("", "", ARMOR, {}, true))
	check(_same(_ids(AbilityRules.granted(actor.rig)), ["charge", "focus", "dash"]),
		"an empty main hand shows the fallback charge, the any-hand starter and the any-hand skill, got %s"
		% str(_ids(AbilityRules.granted(actor.rig))))

	# A staff is a staff, not a greatsword: a two-hand skill does not slip in
	# through the staff's sword-index two.
	actor.rig.apply_loadout(State.build_loadout("staff_fire", "", ARMOR, {}, true))
	actor.rig.set_ability_loadout(["executioner", "cinder_lance", "dash"])
	check(_same(_ids(AbilityRules.granted(actor.rig)),
		["fireball", "cinder_lance", "dash", "focus"]),
		"a staff carries its lance and not a two-hand blade, got %s"
		% str(_ids(AbilityRules.granted(actor.rig))))

	_check_cast_prices_and_timers(actor, hud)
	hud.queue_free()

	# A run upgrade buys the rig another key, and the row grows to it.
	actor.rig.set("ability_extra_slots", 2)
	check(AbilityRules.granted(actor.rig).size() == AbilityRules.SLOT_COUNT + 2,
		"two keys bought by the run widen the bar, got %d"
		% AbilityRules.granted(actor.rig).size())
	actor.rig.set("ability_extra_slots", 99)
	check(AbilityRules.granted(actor.rig).size() == AbilityRules.MAX_SLOT_COUNT,
		"and the bar never passes its ceiling")
	actor.rig.set("ability_extra_slots", 0)

	# The seat hand-off carries the list beside the kit.
	SeatLoadout.apply(actor.rig, State.build_loadout("bow_short", "", ARMOR, {}, true),
		["barrage", "dash"], true)
	check(_same(Array(actor.rig.ability_loadout), ["barrage", "dash"]),
		"a dressing puts the body's assigned keys on the rig")


## Go through the real press, run stacks and tile rather than seeding the slot
## view: it is a projection for the AI and the HUD, not writable combat state.
func _check_cast_prices_and_timers(actor, hud) -> void:
	var runner = actor.ability
	var rig = actor.rig
	var bow := State.build_loadout("bow_short", "", ARMOR, {}, true)
	rig.apply_loadout(bow)
	rig.set_ability_loadout(["barrage", "triple_volley"])
	var run := RunPlayer.new()
	run.bind(actor, null, 1, -1, "bow_twig", "hatchet_makeshift")
	var barrage := AbilityRules.by_id("barrage")
	var list_price := float(barrage.stamina_cost)
	var list_time := float(barrage.cooldown)
	check(is_equal_approx(runner.stamina_cost_for(barrage), list_price)
		and is_equal_approx(runner.cooldown_seconds(barrage), list_time),
		"the unmodified shot costs its catalog price")
	run.engine.add_mod("light_hands", 4)
	run.engine.add_mod("quickening", 2)
	run.engine.add_mod("split_fletching", 1)
	run.engine.add_mod("echo_cast", 4)
	var cost: float = runner.stamina_cost_for(barrage)
	var run_time: float = runner.cooldown_seconds(barrage)
	check(cost >= ceilf(0.30 * list_price) and cost < list_price
		and run_time < list_time, "run stacks discount but do not erase the shot price")
	rig.trinket_stats["cooldown"] = 0.2
	var seconds: float = runner.cooldown_seconds(barrage)
	check(is_equal_approx(seconds, run_time * 0.8), "kit and run cooldown discounts both apply")
	rig.trinket_stats["cooldown"] = 1.0
	check(is_equal_approx(runner.cooldown_seconds(barrage), maxf(1.0, 0.30 * list_time)),
		"even 100% cooldown reduction cannot erase the final floor")
	var ward := AbilityRules.by_id("energy_shield")
	check(runner.cooldown_seconds(ward) >= float(AbilityRules.ward(ward).seconds) * 1.25,
		"even a perfect echo kit leaves a gap between uses of one ward")
	rig.trinket_stats["cooldown"] = 0.2

	actor.stamina = cost - 0.25
	hud._refresh_skills()
	var tiles: Array = hud.ability_tiles()
	check(tiles[0]._cost.text == "−%d" % int(cost) and tiles[0]._cooldown.text == "LOW",
		"the real tile draws the discounted integer price and its refusal")
	var rolls: int = run.engine.events
	var refused: Dictionary = runner.activate(0)
	check(not bool(refused.ok) and "stamina" in str(refused.message).to_lower()
		and is_equal_approx(actor.stamina, cost - 0.25) and is_zero_approx(runner.cooldowns[0])
		and run.engine.events == rolls, "a refused press does not spend, cool down or roll a bonus")

	# Pick the next successful point in the real seeded stream. No probability
	# assumption in the assertion: six simultaneous barrage cues share that roll.
	for _attempt in 256:
		var before: int = run.engine.rng.state
		if run.ability_recast_roll("bow"):
			run.engine.rng.state = before
			break
	var paid := {"beats": 0, "first": 0, "recast": 0, "split": 0}
	var record := func(_id: String, _cue: String, _index: int):
		paid.beats += 1
		paid.first += int(runner.is_first_cue())
		paid.recast += int(runner.take_recast())
		paid.split += int(run.ability_arrow_split("bow"))
	runner.cue.connect(record)
	rolls = run.engine.events
	actor.stamina = cost
	check(bool(runner.activate(0).ok) and is_zero_approx(actor.stamina),
		"exact affordability accepts and debits the displayed amount")
	runner.cue.disconnect(record)
	check(paid.beats == barrage.cues.size() and paid.first == 1 and paid.recast == 1
		and paid.split == 1 and run.engine.events == rolls + 1 and not runner.is_first_cue(),
		"six real beats spend one recast roll, one echo and one split, got %s" % str(paid))
	check(is_equal_approx(runner.cooldowns[0], seconds) and bool(runner.hud_states()[0].active),
		"the press starts its priced timer and marks its own tile active")
	runner.cancel()
	actor.stamina = actor.max_stamina
	rig.set_ability_loadout(["triple_volley", "barrage"])
	var moved: Array = runner.hud_states()
	check(is_equal_approx(moved[1].cooldown, seconds) and is_zero_approx(moved[0].cooldown)
		and is_equal_approx(runner.cooldowns[1], seconds), "reorder moves the timer, not the debt")
	hud._refresh_skills()
	check(tile_id(tiles[1]) == "barrage" and tiles[1]._cooldown.visible
		and not tiles[0]._cooldown.visible, "only the new barrage tile shows the countdown")
	var full: float = actor.stamina
	refused = runner.activate(1)
	check(not bool(refused.ok) and "ready in" in str(refused.message)
		and is_equal_approx(actor.stamina, full) and run.engine.events == rolls + 1,
		"the moved cooldown refuses even with full stamina; it spends nothing")

	rig.ability_extra_slots = 1
	rig.set_ability_loadout(["triple_volley", "", "", "", "", "barrage"])
	check(is_equal_approx(runner.cooldowns[5], seconds), "a skill can carry its debt to the sixth key")
	rig.ability_extra_slots = 0
	runner.advance(seconds * 0.25)
	check(runner.hud_states().size() == 5 and is_zero_approx(runner.cooldowns[5]),
		"shrink clears the invisible slot, not its skill's clock")
	rig.ability_extra_slots = 1
	check(is_equal_approx(runner.cooldowns[5], seconds * 0.75), "a shrunk-off key keeps ticking")
	rig.set_ability_loadout([])
	runner.advance(seconds * 0.125)
	rig.set_ability_loadout(["barrage"])
	check(is_equal_approx(runner.cooldowns[0], seconds * 0.625), "unassigned time still elapses")
	rig.apply_loadout(State.build_loadout("sword_short", "", ARMOR, {}, true))
	runner.advance(seconds * 0.125)
	check(is_zero_approx(runner.cooldowns[0]), "the sword does not inherit the stowed bow's debt")
	rig.apply_loadout(bow)
	hud._refresh_skills()
	check(is_equal_approx(runner.cooldowns[0], seconds * 0.5) and tile_id(tiles[0]) == "barrage",
		"a swap back restores the bow's timer without needing a frame first")
	runner.advance(seconds)
	check(runner.blocker(0).is_empty(), "the clock eventually expires without another reset")
	_check_snapshot_timers(actor)
	run.unbind()
	run.free()


func _check_snapshot_timers(actor) -> void:
	var runner = actor.ability
	var rig = actor.rig
	rig.set_ability_loadout(["barrage", "triple_volley"])
	# Actual pre-ledger wire order, not data emitted by the current packer.
	var old := [false, -1, -1, 0.0, 0.0, [3.5, 1.0], Vector3.FORWARD]
	runner.apply_snapshot(old)
	rig.set_ability_loadout(["triple_volley", "barrage"])
	runner.advance(0.5)
	check(is_equal_approx(runner.cooldowns[0], 0.5) and is_equal_approx(runner.cooldowns[1], 3.0),
		"legacy slot timers are imported onto their two distinct grants")
	var packed: Array = runner.pack_snapshot()
	check(packed.size() == 7 and is_equal_approx(packed[5][1], 3.0) and packed[6] == runner.direction,
		"legacy readers can still read the slot vector and heading at their wire offsets")
	# The guest applies the packet's ability block before it dresses the new
	# kit. The first HUD/AI read must attach these values to the *new* keys.
	actor.authoritative = false
	runner.apply_snapshot({"cooldowns": [4.25, 2.5]})
	rig.set_ability_loadout(["barrage", "triple_volley"])
	var replica: Array = runner.hud_states()
	check(replica[0].id == "barrage" and is_equal_approx(replica[0].cooldown, 4.25)
		and is_equal_approx(replica[1].cooldown, 2.5),
		"replica imports a legacy slot projection after the incoming grant change")
	actor.authoritative = true
	rig.set_ability_loadout([])
	check(is_zero_approx(runner.cooldowns[0]) and is_zero_approx(runner.cooldowns[1]),
		"both legacy timers are stowed before reset")
	runner.reset()
	rig.set_ability_loadout(["triple_volley", "barrage"])
	check(is_zero_approx(runner.cooldowns[0]) and is_zero_approx(runner.cooldowns[1]),
		"an explicit reset clears even the clocks that are off the bar")


## The warband owns the assignment and filters it by the body's current hands and
## by what this run has opened.
func _check_warband() -> void:
	warband.reset_state()
	var merc: int = warband.add_mercenary("Keys")
	for item_id in ["bow_short", "sword_short", "shield_kite", "focus_skull",
			"staff_fire"]:
		warband.stash.add(item_id, 1)
	# A run owns the skills it opens; this harness opens the ones it assigns.
	warband.begin_run()
	for id in ["barrage", "dash", "double_slash", "lunge_thrust", "butchers_cut",
			"gut_hook", "triple_volley"]:
		warband.note_run_skill(merc, id)
	check(bool(warband.equip_merc(merc, "main", "bow_short").get("ok", false)),
		"the body holds a bow")
	var started: Array = warband.hotbar_layout(merc)
	check(_same(started, ["snap_shot", "focus", "", "", ""]),
		"a bow carries its starter and the any-hand starter; medicine is not on the row, got %s"
		% str(started))

	var bow_skill: Dictionary = warband.toggle_ability(merc, "barrage")
	check(bool(bow_skill.get("ok", false)), "a bow skill equips on a bow: %s"
		% str(bow_skill.get("message", "")))
	# A skill the hands do not fit still takes its key. That is what an ABILITY
	# chest pays: the key is the skill's, and the bar draws it only while the
	# carried piece can perform it - hiding the key instead of the skill would
	# leave a chest able to pay something no hand could ever draw.
	var sword_skill: Dictionary = warband.toggle_ability(merc, "double_slash")
	check(bool(sword_skill.get("ok", false)),
		"a sword skill takes its key while a bow is held (%s)"
		% str(sword_skill.get("message", "")))
	check(Array(warband.assigned_keys(merc)).has("double_slash"),
		"and the key is the sword skill's while the bow is up")
	var any_skill: Dictionary = warband.toggle_ability(merc, "dash")
	check(bool(any_skill.get("ok", false)), "an any-hand skill equips on a bow")
	check(_same(warband.hotbar_layout(merc),
		["barrage", "snap_shot", "dash", "focus", ""]),
		"the assigned keys the bow performs come first and the starters fill the free ones, got %s"
		% str(warband.hotbar_layout(merc)))
	check(not Array(warband.hotbar_layout(merc)).has("double_slash"),
		"the sword row is not drawn while the bow is up, got %s"
		% str(warband.hotbar_layout(merc)))

	# The sword set: the waiting sword row comes up on the very key it was given,
	# and the bow row waits on its own.
	warband.equip_merc(merc, "main", "sword_short")
	check(_same(warband.hotbar_layout(merc),
		["quick_cut", "double_slash", "dash", "focus", ""]),
		"the sword draws its own row on the key it was given, got %s"
		% str(warband.hotbar_layout(merc)))
	check(_same(Array(warband.assigned_keys(merc)),
		["barrage", "double_slash", "dash"]),
		"the waiting bow row is still stored, on its own key")
	check(not Array(warband.hotbar_layout(merc)).has("barrage"),
		"and the bar stops drawing it with the bow gone")

	# Five keys are the bar: a sixth skill refuses rather than sliding the row.
	for id in ["lunge_thrust", "butchers_cut"]:
		warband.toggle_ability(merc, id)
	check(warband.assigned_keys(merc).size() == AbilityRules.SLOT_COUNT,
		"the bar holds five assigned skills, got %d"
		% warband.assigned_keys(merc).size())
	var overflow: Dictionary = warband.toggle_ability(merc, "gut_hook")
	check(not bool(overflow.get("ok", true)),
		"the sixth assigned skill is refused (%s)" % str(overflow.get("message", "")))
	warband.set_hotbar_order(merc, [])
	warband.equip_merc(merc, "main", "staff_fire")
	check(_same(warband.hotbar_layout(merc), ["fireball", "focus", "", "", ""]),
		"and a staff draws the starter spell the clear exposed")

	# The book tells the page what this run has opened; a closed row is still just
	# an id to the state.
	var book: Array = warband.ability_book(merc)
	var barrage_row: Dictionary = {}
	for row in book:
		if str(row.get("id", "")) == "barrage":
			barrage_row = row
	check(str(barrage_row.get("type", "")) == AbilityRules.TYPE_BOW,
		"the book names barrage's family")
	check(_same(barrage_row.get("types", []), [AbilityRules.TYPE_BOW]),
		"and carries its tag list")
	check(bool(barrage_row.get("open", false)),
		"the book reads the run's opened set")


## The bar's own legendary upgrade: one more key a stack, five stacks, and the
## ceiling is the engine's - the sixth card is refused, so a session's bar is
## never wider than ten keys.
func _check_widened_bar() -> void:
	var row: Dictionary = Mods.get_mod("widened_bar")
	check(not row.is_empty(), "the bar has its own upgrade row")
	check(str(row.get("rarity", "")) == Mods.RARITY_LEGENDARY,
		"and it is a legendary, got %s" % str(row.get("rarity", "")))
	check(int(row.get("max_stacks", 0)) == 5,
		"five cards are the whole staircase, got %d" % int(row.get("max_stacks", 0)))
	check(Mods.ready_of("widened_bar"), "the row is live, not a placeholder")
	check(AbilityRules.SLOT_COUNT + int(row.get("max_stacks", 0)) == AbilityRules.MAX_SLOT_COUNT,
		"five keys plus five cards is the ten-key ceiling")
	var engine = ProcEngine.new(7, 1)
	check(engine.add_mod("widened_bar"), "the card takes")
	check(is_equal_approx(engine.stat("hotbar_slots"), 1.0),
		"one card buys one key, got %.1f" % engine.stat("hotbar_slots"))
	for _copy in 4:
		engine.add_mod("widened_bar")
	check(is_equal_approx(engine.stat("hotbar_slots"), 5.0),
		"five cards buy five keys, got %.1f" % engine.stat("hotbar_slots"))
	check(not engine.add_mod("widened_bar"), "a sixth card is refused")


## One skill per key: the assignment is positional, keeps a hole where the player
## left one, survives the save round-trip, and a lent warband refuses the press.
func _check_slots_and_save() -> void:
	warband.reset_state()
	var merc: int = warband.add_mercenary("Moves")
	# The run opens what this harness assigns: a skill is never the player's.
	warband.begin_run()
	for id in ["triple_volley", "barrage", "backstab", "dash"]:
		warband.note_run_skill(merc, id)
	for item_id in ["bow_short", "sword_short", "staff_fire"]:
		warband.stash.add(item_id, 1)
	warband.equip_merc(merc, "main", "bow_short")
	var placed: Dictionary = warband.set_hotbar_slot(merc, 0, "barrage")
	check(bool(placed.get("ok", false)), "a key takes a skill: %s"
		% str(placed.get("message", "")))
	warband.set_hotbar_slot(merc, 2, "triple_volley")
	check(_same(Array(warband.assigned_keys(merc)),
		["barrage", "", "triple_volley"]),
		"assigning key 3 leaves the empty key it stepped over, got %s"
		% str(warband.assigned_keys(merc)))
	check(_same(warband.hotbar_layout(merc),
		["barrage", "snap_shot", "triple_volley", "focus", ""]),
		"the starters fill the free keys behind the assignment, got %s"
		% str(warband.hotbar_layout(merc)))

	warband.set_hotbar_slot(merc, 0, "")
	check(_same(Array(warband.assigned_keys(merc)),
		["", "", "triple_volley"]),
		"emptying a key leaves the rows behind it where they were, got %s"
		% str(warband.assigned_keys(merc)))
	check(_same(warband.hotbar_layout(merc),
		["snap_shot", "focus", "triple_volley", "", ""]),
		"the starters take the keys the empty row left, got %s"
		% str(warband.hotbar_layout(merc)))

	var misfit: Dictionary = warband.set_hotbar_slot(merc, 1, "double_slash")
	check(not bool(misfit.get("ok", true)),
		"a sword skill refuses a key while a bow is held (%s)" % str(misfit.get("message", "")))
	var automatic: Dictionary = warband.set_hotbar_slot(merc, 1, "snap_shot")
	check(not bool(automatic.get("ok", true)),
		"a family starter cannot be assigned")
	var locked: Dictionary = warband.set_hotbar_slot(merc, 1, "backstab")
	check(not bool(locked.get("ok", true)),
		"a skill this run has not opened cannot be assigned (%s)"
		% str(locked.get("message", "")))
	var beyond: Dictionary = warband.set_hotbar_slot(merc, AbilityRules.MAX_SLOT_COUNT, "dash")
	check(not bool(beyond.get("ok", true)), "there is no eleventh key")

	var saved: Dictionary = warband.to_dict()
	warband.reset_state()
	warband.from_dict(saved)
	check(warband.roster.count() == 1, "the body is back after the round-trip")
	check(warband.run_skill_ids(merc).is_empty(),
		"the run's opened set is not in the file, got %s"
		% str(warband.run_skill_ids(merc)))
	check(warband.assigned_keys(merc).is_empty(),
		"and neither is the row it laid, got %s" % str(warband.assigned_keys(merc)))
	check(_same(warband.hotbar_layout(merc), ["snap_shot", "focus", "", "", ""]),
		"a reloaded body fires only its starters until a run opens the rest, got %s"
		% str(warband.hotbar_layout(merc)))
	# A new run opens the skill again, but not the key it once sat on: that row
	# went with the island that laid it, so the skill waits for a press.
	warband.begin_run()
	warband.note_run_skill(merc, "triple_volley")
	check(_same(warband.hotbar_layout(merc), ["snap_shot", "focus", "", "", ""]),
		"an opened skill with no key laid on it waits for one, got %s"
		% str(warband.hotbar_layout(merc)))
	var relaid: Dictionary = warband.set_hotbar_slot(merc, 2, "triple_volley")
	check(bool(relaid.get("ok", false)),
		"and can be laid on a key again: %s" % str(relaid.get("message", "")))
	check(_same(warband.hotbar_layout(merc),
		["snap_shot", "focus", "triple_volley", "", ""]),
		"which fires from that key, got %s" % str(warband.hotbar_layout(merc)))

	warband.lent = true
	var lent_refusal: Dictionary = warband.set_hotbar_slot(merc, 0, "triple_volley")
	check(not bool(lent_refusal.get("ok", true)),
		"a lent warband refuses the assignment")
	warband.lent = false


## The character screen's SKILLS page: one tile per key it can have, the body's own
## row drawn on the five, a press on a key opening the picker, the key's own card
## on hover, and the review listing what this run has opened with the catalogue's
## words.
func _check_paperdoll() -> void:
	warband.reset_state()
	var merc: int = warband.add_mercenary("Keys")
	warband.begin_run()
	warband.note_run_skill(merc, "barrage")
	warband.note_run_skill(merc, "dash")
	warband.stash.add("bow_short", 1)
	warband.equip_merc(merc, "main", "bow_short")
	warband.set_hotbar_slot(merc, 2, "barrage")
	var doll = DollScript.new()
	doll.configure(warband)
	root.add_child(doll)
	doll.open(merc)
	doll.open_page("skills")
	check(doll.current_page() == "skills", "the screen opens the skills page")
	check(doll.hotbar_tiles.size() == AbilityRules.MAX_SLOT_COUNT,
		"the page builds every key a bar can have, got %d" % doll.hotbar_tiles.size())
	check(doll.bar_keys() == AbilityRules.SLOT_COUNT,
		"a body outside a run has the five keys the game ships with")
	check(_same(doll.hotbar_ids, warband.hotbar_layout(merc)),
		"the page's row is the body's own layout, got %s" % str(doll.hotbar_ids))
	check(tile_id(doll.hotbar_tiles[0]) == "snap_shot",
		"the first key draws the starter, got %s" % tile_id(doll.hotbar_tiles[0]))
	check(tile_id(doll.hotbar_tiles[2]) == "barrage",
		"key 3 draws the skill the player put there, got %s"
		% tile_id(doll.hotbar_tiles[2]))
	var shown := 0
	for index in doll.hotbar_buttons.size():
		if (doll.hotbar_buttons[index] as Control).visible:
			shown += 1
	check(shown == AbilityRules.SLOT_COUNT,
		"five keys are drawn for a five-key bar, got %d" % shown)

	# A press on a key raises the picker; choosing a row assigns it to that key.
	doll._on_skill_slot_pressed(2)
	check(doll._skill_slot_selected == 2, "a press on a key picks that key")
	check(doll._menu_box.visible, "and the picker opens")
	var cleared: Dictionary = doll.assign_skill(2, "")
	check(bool(cleared.get("ok", false)), "a key can be emptied from the page: %s"
		% str(cleared.get("message", "")))
	check(_same(warband.hotbar_layout(merc), ["snap_shot", "focus", "", "", ""]),
		"the emptied key is empty again, got %s" % str(warband.hotbar_layout(merc)))
	var placed: Dictionary = doll.assign_skill(2, "barrage")
	check(bool(placed.get("ok", false)), "and a skill can be put back on it: %s"
		% str(placed.get("message", "")))
	check(tile_id(doll.hotbar_tiles[2]) == "barrage",
		"the page repaints the key it just wrote")
	var locked: Dictionary = doll.assign_skill(3, "backstab")
	check(not bool(locked.get("ok", true)),
		"a skill this run has not opened is refused by the page (%s)"
		% str(locked.get("message", "")))

	# The key's own card: a press on the pointer is not needed, the hover is.
	check((doll.hotbar_buttons[2] as Button).tooltip_text.is_empty(),
		"the key raises no engine tooltip of its own")
	doll._hover_skill(2)
	check(doll._skill_card.visible, "hovering a key raises the page's own card")
	var card_text := _label_text(doll._skill_card)
	check(card_text.contains("Barrage") and card_text.contains("BOW")
			and card_text.contains("STAMINA"),
		"the card names the skill, its family and its price, got %s" % card_text)
	doll.hide_hover()
	check(not doll._skill_card.visible, "and leaving the key puts it away")
	doll._hover_skill(4)
	check(_label_text(doll._skill_card).contains("EMPTY KEY"),
		"an empty key says so, got %s" % _label_text(doll._skill_card))
	doll.hide_hover()

	# The review: the run's opened rows and their words are on the page, and the
	# run's upgrades are not (no island is live in this harness).
	check(doll._book_box.get_child_count() > 0,
		"the review lists the skills this run has opened")
	check(doll._book_head.text.begins_with("SKILLS THIS RUN"),
		"the review says what it is, got %s" % doll._book_head.text)
	check(doll._book_head.text.contains("2"),
		"and counts the two the run holds, got %s" % doll._book_head.text)
	check(doll._upgrade_head.text.begins_with("UPGRADES THIS RUN"),
		"and the upgrades have their own list, got %s" % doll._upgrade_head.text)

	# The gear page's rows: a press opens the alternatives and never unequips.
	doll.open_page("gear")
	var before := String(warband.roster.equipped_of(merc).get("main", ""))
	doll.slot_rows["main"]["button"].pressed.emit()
	check(doll._menu_box.visible, "a press on a worn slot raises its alternatives")
	check(String(warband.roster.equipped_of(merc).get("main", "")) == before,
		"and never takes the piece off")
	doll._on_slot_pressed("main")
	check(String(warband.roster.equipped_of(merc).get("main", "")) == before,
		"a second press still does not unequip")
	doll.close()
	doll.queue_free()
