extends SceneTree
## Seeded activation boundaries and the real reward/inventory path for the balance pass.
## Optional real-display proof: -- --capture-dir=.runtime/proc-balance
const Proc = preload("res://scripts/roguelite/proc_engine.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const Traits = preload("res://scripts/attack_traits.gd")
const Player = preload("res://scripts/roguelite/run_player.gd")
const Body = preload("res://scripts/warband/warband_body.gd")
const State = preload("res://scripts/player_state.gd")
const Card = preload("res://scripts/warband/skill_card.gd")
const InventoryArt = preload("res://scripts/ui/inventory_art.gd")
const Specimen = preload("res://scripts/roguelite/reward_specimen.gd")
const Detail = preload("res://scripts/ui/inventory_detail.gd")
const Director = preload("res://scripts/roguelite/run_director.gd")
const Rules = preload("res://scripts/ability_rules.gd")

var checks := 0
var failures := 0
var success_seed := -1
var refusal_seed := -1
var capture_dir := ""

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("PROC_BALANCE_FAIL " + message)

func shown_crit(words: String) -> float:
	var found := RegEx.create_from_string("Critical hit chance: *([0-9]+(?:[.][0-9]+)?)%").search(words)
	return found.get_string(1).to_float() if found != null else NAN

func sample_seed(low: float, high: float) -> int:
	var oracle := RandomNumberGenerator.new()
	for candidate in 65536:
		oracle.seed = candidate
		var sample := oracle.randf()
		if sample >= low and sample < high:
			return candidate
	check(false, "independent seeded sample exists in [%s, %s)" % [low, high])
	return -1

func swing(engine: Proc) -> Array:
	return engine.on_melee_swing({"proc": 1.0}, Vector3.FORWARD).requests

func hit(engine: Proc, target: Node, seed_value: int, crit := false, coefficient := 1.0) -> void:
	engine.rng.seed = seed_value
	engine.on_hit({"target": target, "event": Traits.Hit.MELEE,
		"damage": 20.0, "crit": crit, "proc": coefficient})

func run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="):
			capture_dir = arg.trim_prefix("--capture-dir=")
			if not capture_dir.is_empty() and capture_dir.is_relative_path():
				capture_dir = "res://".path_join(capture_dir)
			capture_dir = ProjectSettings.globalize_path(capture_dir)
			if DisplayServer.get_name() == "headless" or capture_dir.is_empty() \
					or DirAccess.make_dir_recursive_absolute(capture_dir) != OK:
				push_error("--capture-dir requires a real display and writable directory")
				quit(2)
				return
	if not capture_dir.is_empty():
		root.size = Vector2i(760, 540)
		root.get_node("PerfOverlay").set_open(false)
	# Narrow samples on either side catch changes to the 10% threshold, not just
	# an always-successful zero roll. The refusal also catches crit doubling.
	success_seed = sample_seed(0.099, 0.10)
	refusal_seed = sample_seed(0.10, 0.101)
	var target := Node3D.new()
	staff_contacts(target)
	staff_fire()
	if not OS.get_cmdline_user_args().has("--staff-hybrid-only"):
		activation_matrix(target)
		refresh_and_removal(target)
		rejected_contacts(target)
		crit_stacks()
		await reward_inventory(target)
	target.free()
	print("PROC_BALANCE_REGRESSION checks=", checks, " failures=", failures)
	quit(int(failures != 0))

func has_effect(requests: Array, kind: String) -> bool:
	for request in requests:
		if request.get("kind") == kind:
			return true
	return false


func staff_contacts(target: Node) -> void:
	var player := Player.new()
	player.engine = Proc.new()
	for weapon in ["staff_fire", "sword_great", "sword_short", "dagger_iron"]:
		player.set_weapon(weapon)
		player.apply_stats()
		var family := player.melee_family()
		check(family == ("two_hand" if weapon in ["staff_fire", "sword_great"] else "sword" if weapon == "sword_short" else "dagger"),
			weapon + " resolves its physical contact family independently of spells")
		for id in ["whirling_fury", "whirlwind_edge", "bloodstorm"]:
			player.engine.replace_stacks({})
			var eligible: bool = family == "two_hand" or id == "bloodstorm"
			check(bool(player.take_mod(id).ok) == eligible, weapon + " receives only fitting " + id)
			if not eligible:
				continue
			# Independently choose a successful whirlwind roll, accounting for
			# Bloodstorm's preceding bleed roll without relying on global RNG.
			var oracle := RandomNumberGenerator.new()
			var seed_value := -1
			for candidate in 65536:
				oracle.seed = candidate
				if id == "bloodstorm":
					oracle.randf()
				if oracle.randf() < 0.01:
					seed_value = candidate
					break
			check(seed_value >= 0, "a deterministic successful whirlwind sample exists")
			player.engine.rng.seed = seed_value
			var requests: Array = player.engine.on_hit({"target": target, "event": Traits.Hit.MELEE,
				"damage": 20.0, "family": family})
			check(has_effect(requests, "whirlwind"), weapon + " physically triggers " + id)
			for event in [Traits.Hit.PROJECTILE, Traits.Hit.AREA, Traits.Hit.TICK, Traits.Hit.PROC]:
				player.engine.rng.seed = seed_value
				var before: int = player.engine.rng.state
				requests = player.engine.on_hit({"target": target, "event": event,
					"damage": 20.0, "family": family, "is_melee": true})
				check(not has_effect(requests, "whirlwind") and player.engine.rng.state == before,
					"non-melee event %d cannot spend %s's melee roll" % [event, id])
	player.set_weapon("staff_fire")
	player.engine.replace_stacks({})
	player.apply_stats()
	for id in ["whirling_fury", "bloodstorm", "arcane_focus"]:
		check(player.take_mod(id).ok, "staff accepts hybrid upgrade " + id)
	player.set_weapon("bow_short")
	player.apply_stats()
	check(is_zero_approx(player.engine.stat_for("two_hand", "whirlwind_chance"))
		and is_zero_approx(player.engine.stat_for("staff", "spell_damage_mult")),
		"a bow retires both incompatible halves of the former staff build")
	player.set_weapon("sword_short")
	player.apply_stats()
	check(player.engine.stat_for("sword", "whirlwind_chance") > 0.0
		and not player.engine.fits_equipment("whirling_fury")
		and is_zero_approx(player.engine.stat_for("staff", "spell_damage_mult")),
		"switching to one-hand melee preserves Bloodstorm but retires two-hand and spell upgrades")
	player.free()


func staff_fire() -> void:
	var actor := Body.new()
	actor.authoritative = true
	root.add_child(actor)
	actor.set_physics_process(false)
	actor.rig.set_physics_process(false)
	actor.rig.apply_loadout(State.build_loadout("staff_fire", "", {}))
	var player := Player.new()
	player.bind(actor, null, 1, -1, "staff_fire")
	actor.ability.active = true
	actor.ability.active_definition = Rules.by_id("fireball")
	check(player.melee_family() == "two_hand",
		"an active unrelated spell layer cannot relabel a physical staff contact")
	actor.ability.active = false
	actor.ability.active_definition = {}
	player.engine.replace_stacks({"blender": 1})
	player.engine.set_worn({})
	player.apply_stats()
	check(actor.rig.run_rate_scale > actor.rig.run_spell_rate_scale
		and is_equal_approx(actor.rig.run_spell_rate_scale, float(player.active_profile().get("attack_mult", 1.0))),
		"melee speed upgrades accelerate staff swings without accelerating spell playback")
	player.engine.replace_stacks({})
	player.apply_stats()
	var melee_rate: float = actor.rig.attack_rate()
	var cast_rate: float = actor.rig.spell_attack_rate() * player.spell_cast_scale()
	check(player.take_mod("spell_cast").ok, "staff receives its spell-only haste upgrade")
	check(is_equal_approx(actor.rig.attack_rate(), melee_rate)
		and actor.rig.spell_attack_rate() * player.spell_cast_scale() > cast_rate,
		"Spell Cast accelerates casting without accelerating physical staff swings")
	player.unbind()
	player.free()
	actor.free()


func activation_matrix(target: Node) -> void:
	for rank in range(1, 11):
		for critical in [false, true]:
			for coefficient in [0.0, 100.0]:
				for seed_value in [success_seed, refusal_seed]:
					var engine := Proc.new(417, 2)
					check(engine.add_mod("melee_shockwave", rank), "Crescent rank %d is owned" % rank)
					check(swing(engine).is_empty(), "owning Crescent does not emit it before a landed activation")
					var oracle := RandomNumberGenerator.new()
					oracle.seed = seed_value
					var expected := oracle.randf() < 0.10
					var before := engine.events
					hit(engine, target, seed_value, critical, coefficient)
					check(engine.events == before + 1 and engine.rng.state == oracle.state,
						"eligible contact spends exactly one seeded roll independent of crit, rank and coefficient")
					var waves := swing(engine)
					check(waves.size() == (1 if expected else 0),
						"10%% boundary rank=%d crit=%s coefficient=%s" % [rank, critical, coefficient])
					if not expected:
						continue
					if not waves.is_empty():
						check(waves[0].kind == "shockwave" and waves[0].mod == "melee_shockwave"
							and is_equal_approx(float(waves[0].damage_scale), 0.45 + 0.15 * (rank - 1)),
							"activation preserves the existing crescent and its per-rank damage")
					engine.advance(5.0 * rank - 0.25)
					check(swing(engine).size() == 1, "rank %d stays active just before its duration ends" % rank)
					engine.advance(0.25)
					check(swing(engine).is_empty(), "rank %d expires at exactly %d seconds" % [rank, rank * 5])
					engine.advance(1.0)
					check(swing(engine).is_empty(), "expired crescents never resume without another successful hit")
	# Identical run/peer seeds and event streams must reproduce activation.
	var left := Proc.new(931, 3)
	var right := Proc.new(931, 3)
	left.add_mod("melee_shockwave")
	right.add_mod("melee_shockwave")
	for contact in 32:
		var ctx := {"target": target, "event": Traits.Hit.MELEE, "damage": 1.0}
		left.on_hit(ctx)
		right.on_hit(ctx)
		check(swing(left) == swing(right) and left.rng.state == right.rng.state,
			"run seed reproduces contact %d and the resulting swing" % contact)
		left.advance(5.0)
		right.advance(5.0)

func refresh_and_removal(target: Node) -> void:
	var engine := Proc.new()
	engine.add_mod("melee_shockwave", 2)
	hit(engine, target, success_seed)
	engine.advance(8.0)
	hit(engine, target, success_seed)
	engine.advance(2.0)
	check(swing(engine).size() == 1, "a success refreshes beyond the original deadline")
	engine.advance(7.75)
	check(swing(engine).size() == 1, "the refreshed window retains its full ten seconds")
	engine.advance(0.25)
	check(swing(engine).is_empty(), "refresh expires at hit-time plus duration, not accumulated duration")
	hit(engine, target, success_seed)
	engine.advance(9.0)
	hit(engine, target, refusal_seed, true)
	engine.advance(1.0)
	check(swing(engine).is_empty(), "a failed critical roll does not refresh an active window")
	hit(engine, target, success_seed)
	engine.remove_acquired("melee_shockwave")
	engine.remove_acquired("melee_shockwave")
	engine.add_mod("melee_shockwave")
	check(swing(engine).is_empty(), "dropping the last stack clears activation even if immediately reacquired")
	hit(engine, target, success_seed)
	engine.replace_stacks({})
	engine.replace_stacks({"melee_shockwave": 1})
	check(swing(engine).is_empty(), "absolute inventory removal cannot resurrect a previous activation")
	hit(engine, target, success_seed)
	engine.set_worn({"hands": {"stats": {"power": 3}}})
	engine.set_worn({})
	check(not swing(engine).is_empty(), "changing gear cannot clear an earned activation")
	engine.set_carrier(["sword", "melee", "any"])
	hit(engine, target, success_seed)
	engine.set_carrier(["bow", "projectile", "any"])
	engine.set_carrier(["sword", "melee", "any"])
	check(swing(engine).is_empty(), "an incompatible equipment detour clears activation without a frame delay")

func rejected_contacts(target: Node) -> void:
	for event in [Traits.Hit.PROJECTILE, Traits.Hit.AREA, Traits.Hit.TICK, Traits.Hit.PROC]:
		var engine := Proc.new()
		engine.add_mod("melee_shockwave")
		engine.rng.seed = success_seed
		var before := engine.rng.state
		engine.on_hit({"target": target, "event": event, "damage": 20.0, "is_melee": true, "crit": true})
		check(engine.rng.state == before and engine.events == 0 and swing(engine).is_empty(),
			"non-melee event %d cannot activate or spend a Crescent roll" % event)
		# In particular, a Crescent's own PROC contact must not refresh it.
		hit(engine, target, success_seed)
		engine.advance(4.0)
		engine.rng.seed = success_seed
		engine.on_hit({"target": target, "event": event, "damage": 20.0, "is_melee": true})
		engine.advance(1.0)
		check(swing(engine).is_empty(), "non-melee event %d cannot refresh an active Crescent" % event)
	for damage in [0.0, -1.0]:
		var engine := Proc.new()
		engine.add_mod("melee_shockwave")
		engine.rng.seed = success_seed
		var before := engine.rng.state
		engine.on_hit({"target": target, "event": Traits.Hit.MELEE, "damage": damage})
		check(engine.rng.state == before and swing(engine).is_empty(), "unpaid melee contact cannot activate")
	var missed := Proc.new()
	missed.add_mod("melee_shockwave")
	missed.rng.seed = success_seed
	var before := missed.rng.state
	missed.note_miss()
	missed.on_hit({"target": null, "event": Traits.Hit.MELEE, "damage": 20.0})
	check(missed.rng.state == before and swing(missed).is_empty(), "misses and absent victims cannot activate")
	var unowned := Proc.new()
	unowned.rng.seed = success_seed
	before = unowned.rng.state
	unowned.on_hit({"target": target, "event": Traits.Hit.MELEE, "damage": 20.0})
	check(unowned.rng.state == before and swing(unowned).is_empty(), "unowned Crescent consumes no randomness")

func crit_stacks() -> void:
	var engine := Proc.new()
	for rank in range(1, 11):
		check(engine.add_mod("lucky_charm") and is_equal_approx(engine.stat("crit_chance"), 0.05 * rank),
			"Lucky Charm rank %d adds exactly five percentage points" % rank)
	check(not engine.add_mod("lucky_charm"), "Lucky Charm refuses an eleventh rank")
	engine.add_mod("crit_sharpshooter", 2)
	check(is_equal_approx(engine.stat("crit_chance"), 0.58) and is_equal_approx(engine.crit_multiplier(), Proc.CRIT_MULTIPLIER + 0.1),
		"Sharpshooter trades a point of chance for extra critical damage")
	engine.add_mod("anti_crit")
	check(is_equal_approx(engine.stat("crit_chance"), 0.53), "Anti Crit subtracts five points")
	engine.add_mod("crit_sharpshooter", 8)
	engine.remove_acquired("anti_crit")
	check(is_equal_approx(engine.stat("crit_chance"), 0.85), "combined crit bonuses stop at the shared 85% cap")
	engine.replace_stacks({"lucky_charm": 1, "anti_crit": 1})
	check(is_zero_approx(engine.stat("crit_chance")), "crit penalties retain the zero floor")
	engine.replace_stacks({"crit_sharpshooter": 10})
	check(is_equal_approx(engine.stat("crit_chance"), 0.4) and is_equal_approx(engine.crit_multiplier(), Proc.CRIT_MULTIPLIER + 0.5),
		"Sharpshooter alone has ten effective ranks below the shared chance cap")
	var skill_only := sample_seed(0.41, 0.59)
	engine.rng.seed = skill_only
	check(engine.roll_crit(0.2).crit, "a skill adds its crit bonus to the carrier's chance")
	engine.rng.seed = skill_only
	check(not engine.roll_crit().crit, "a skill bonus never leaks into an ordinary attack")
	engine.rng.seed = sample_seed(0.86, 1.0)
	check(not engine.roll_crit(1.0).crit, "skill bonuses obey the shared crit cap")

func reward_inventory(target: Node) -> void:
	var actor := Body.new()
	root.add_child(actor)
	actor.authoritative = true
	actor.set_physics_process(false)
	actor.rig.set_physics_process(false)
	var player := Player.new()
	actor.rig.apply_loadout(State.build_loadout("sword_short", "", {}))
	player.bind(actor, null, 1, -1, "sword_short")
	# Use the actual recipient's chest and stall eligibility, not only row tags.
	for weapon in ["sword_short", "dagger_iron", "sword_great", "bow_short", "bow_recurve", "bow_long", "xbow_heavy", "xbow_auto", "staff_fire"]:
		actor.rig.apply_loadout(State.build_loadout(weapon, "", {}))
		player.set_weapon(weapon)
		player.apply_stats()
		check(player.chest_draft(Mods.CHEST_CRITICAL, Mods.RARITY_COMMON, 100).has("lucky_charm"),
			weapon + " can actually receive Lucky Charm from a Common Critical chest")
		check(player.carrier_tags().has("string_bow") == (weapon in ["bow_short", "bow_recurve", "bow_long"]),
			weapon + " retains correct string-bow eligibility after removing Twig")
	var excluded: Array[String] = []
	for row in Mods.live_rows():
		if row.id != "lucky_charm":
			excluded.append(str(row.id))
	check(Mods.roll_shelf(player.engine.rng, Mods.SOURCE_STALL, 1, 1, 0, excluded, player.carrier_tags()) == ["lucky_charm"],
		"ordinary first-island shop generation can select Lucky Charm")
	check(player.engine.stacks_of("lucky_charm") == 0, "looking at chest and shop offers never grants a rank")
	check(player.take_mod("lucky_charm").ok and player.take_mod("lucky_charm").ok,
		"explicitly selecting Lucky Charm grants stackable ranks")
	var entry := Card.mod_entry("lucky_charm", 2, player.engine, "staff")
	check(entry.name == "Lucky Charm" and entry.group == Mods.INVENTORY_DAMAGE
		and entry.level == 2 and entry.active and is_equal_approx(shown_crit(entry.stats), 10.0),
		"inventory presents the named damage mod, current rank and accumulated crit chance")
	var icon := entry.icon as AtlasTexture
	var pendant := InventoryArt.mod_icon("coral_amulet") as AtlasTexture
	check(icon != null and pendant != null and (icon.atlas != pendant.atlas or not icon.region.intersects(pendant.region)),
		"Lucky Charm can be told apart from Coral Amulet when both are carried")
	var card := Detail.new()
	root.add_child(card)
	card.position = Vector2(36, 36)
	card.size = Vector2(688, 468)
	card.present(entry)
	var visible_title := false
	var visible_bonus := false
	for label: Label in card.find_children("*", "Label", true, false):
		visible_title = visible_title or (label.is_visible_in_tree() and label.text == "Lucky Charm")
		visible_bonus = visible_bonus or (label.is_visible_in_tree() and is_equal_approx(shown_crit(label.text), 10.0))
	check(visible_title and visible_bonus, "the composed visible inventory inspector displays Lucky Charm and its bonus")
	if not capture_dir.is_empty():
		await capture_inventory()
	card.free()
	var specimen := Specimen.build("lucky_charm", "mod", Mods.RARITY_COMMON)
	check(not specimen.find_children("*", "MeshInstance3D", true, false).is_empty(),
		"the world reward has a solid Lucky Charm specimen")
	specimen.free()
	check(player.can_drop_upgrade("mod", "lucky_charm") and player.drop_upgrade("mod", "lucky_charm")
		and player.engine.stacks_of("lucky_charm") == 1 and is_equal_approx(player.engine.stat("crit_chance"), 0.05),
		"dropping one charm removes exactly one rank and five crit points")
	check(player.drop_upgrade("mod", "lucky_charm") and not player.can_drop_upgrade("mod", "lucky_charm")
		and is_zero_approx(player.engine.stat("crit_chance")), "dropping the final charm removes its entire effect")
	actor.rig.apply_loadout(State.build_loadout("", "", {}))
	player.set_weapon("")
	player.apply_stats()
	check(not player.chest_draft(Mods.CHEST_CRITICAL, Mods.RARITY_COMMON, 100).has("lucky_charm")
		and not player.take_mod("lucky_charm").ok, "unarmed hands cannot receive an armed critical mod")
	actor.rig.apply_loadout(State.build_loadout("sword_short", "", {}))
	player.set_weapon("sword_short")
	player.apply_stats()
	check(player.take_mod("melee_shockwave").ok, "real melee inventory accepts Crescent")
	hit(player.engine, target, success_seed)
	var old_engine: Proc = player.engine
	player.unbind()
	check(swing(old_engine).is_empty(), "ending the run clears its active Crescent window")
	player.bind(actor, null, 1, -1, "sword_short")
	player.take_mod("melee_shockwave")
	check(swing(player.engine).is_empty(), "a newly bound run cannot inherit the previous activation")
	player.unbind()
	player.free()
	actor.free()

func capture_inventory() -> void:
	# Render the shipped inspector from its real awarded-rank entry, not a
	# replacement label or mock portrait. Three frames settle container layout.
	for frame in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	check(image != null and not image.is_empty(), "the rendered inventory viewport supplies a capture")
	if image == null or image.is_empty():
		return
	var path := capture_dir.path_join("lucky_charm_inventory.png")
	check(image.save_png(path) == OK, "Lucky Charm inventory capture is written")
	print("PROC_BALANCE_CAPTURE ", path)
