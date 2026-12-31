extends SceneTree
## End-to-end regression suite for The Drowned Causeway (Flooded Sea-Fort)
## and The Pale Gorge (Shattered Glacier):
## - Random extra detour gates (like Blood Arena): seeded rolls, boss/transition
##   exclusion, no detour-to-detour chaining, custom arches/seals/glows, async
##   GatePreparation travel, non-advancing floor/biome, 2x gold & hoard clear.
## - Drowned Causeway: grounded arena, wall-bolted Abyssal Mortars + high-arc
##   Acid Globs/Pools, Anchor-Brute overhead Water-Shockwave, Fin-Stalker
##   submerged skim + breach lunge, Crashing Surge Wave pushing players &
##   herding light enemies while bracing heavies/mortars & yielding to dashes.
## - Pale Gorge: grounded shattered glacier, 12 Destructible Frozen Monoliths
##   blocking layer-1 LOS until chipped/shattered by heavy attacks or charging
##   Glacier-Rams into hostile-only AoE shrapnel, Sheer Ice Patches extending
##   player DodgeRoll & RunningSlide distance, Shard-Hound death Ice-Spike
##   shatter ring, Frost-Valkyrie pinned destructible Ice-Lance Walls.
## - Co-op replica parity for both biomes, all 6 mobs, twists & InfernalMirror.

const WorldScene := preload("res://scenes/warband_world.tscn")
const Director := preload("res://scripts/roguelite/run_director.gd")
const Props := preload("res://scripts/roguelite/roguelite_props.gd")
const Mods := preload("res://scripts/roguelite/mod_catalog.gd")
const TidebornMob := preload("res://scripts/tideborn_mob.gd")
const SeaCaptainMob := preload("res://scripts/sea_captain_mob.gd")
const SeaCaptainSpells := preload("res://scripts/sea_captain_spells.gd")
const FrostboundMob := preload("res://scripts/frostbound_mob.gd")
const GlacierSovereignMob := preload("res://scripts/glacier_sovereign_mob.gd")
const GlacierSovereignSpells := preload("res://scripts/glacier_sovereign_spells.gd")
const FrostValkyrie := preload("res://scripts/frost_valkyrie.gd")
const DrownedCauseway := preload("res://scripts/roguelite/drowned_causeway.gd")
const PaleGorge := preload("res://scripts/roguelite/pale_gorge.gd")
const DrownedCausewayTwist := preload("res://scripts/roguelite/drowned_causeway_twist.gd")
const PaleGorgeTwist := preload("res://scripts/roguelite/pale_gorge_twist.gd")
const GlacierMonolith := preload("res://scripts/roguelite/glacier_monolith.gd")
const MagmaMark := preload("res://scripts/roguelite/magma_mark.gd")
const SanctuaryMob := preload("res://scripts/sanctuary_mob.gd")
const InfernalMirror := preload("res://scripts/roguelite/infernal_mirror.gd")
const AbyssalAcid := preload("res://scripts/abyssal_acid.gd")
const FrostLanceWall := preload("res://scripts/frost_lance_wall.gd")

var checks := 0
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("NEW_BIOMES_FAIL: " + msg)


func _run() -> void:
	var flow = root.get_node("GameFlow")
	flow.active = false
	flow.world_start = "town"
	var world = WorldScene.instantiate()
	root.add_child(world)
	for _i in 1800:
		if world.controller != null and not world.bodies.is_empty():
			break
		await physics_frame
	var d = world.roguelite
	var body = world.bodies[0]
	_check(d != null and is_instance_valid(body), "world, RunDirector, and player body ready")
	if d == null or not is_instance_valid(body):
		quit(1)
		return

	# 1. Verify Drowned Causeway & Pale Gorge are promoted into first-class RUN_BIOMES,
	#    roll naturally as 2-choice branching portals after Act 1 (Floor 5 -> 6), and
	#    Wandering Mini-Boss rolls ~20% on Floor 3+ (never Floor 1-2 or Boss floors).
	d.start_run()
	for _f in 4: await physics_frame
	_check(world.warband.supply_count("bandage") == 3,
		"players start each run with 3 bandages (got %d)" % world.warband.supply_count("bandage"))
	_check("drowned_causeway" in Director.RUN_BIOMES and "pale_gorge" in Director.RUN_BIOMES
		and Director.RUN_BIOMES.size() == 5 and Director.LEVELS_PER_ISLAND == 5 and Director.FINAL_LEVEL == 25,
		"all 5 biomes are first-class 5-floor acts (25-floor loop)")
	# Verify disabling controller input (opening a chest/panel) zeroes movement latch on host!
	world.controller.input_enabled = true
	body.accept_network_input(Vector2(0.0, -1.0), true)
	world.controller.input_enabled = false
	_check(body.move_direction.is_zero_approx() and not body.run_requested,
		"opening a chest/panel clears latched character movement input immediately")
	world.controller.input_enabled = true
	var seen_causeway := 0
	var seen_gorge := 0
	var causeway_seed := -1
	var gorge_seed := -1
	var mb_f12 := 0
	var mb_f34 := 0
	var mb_boss := 0
	var mb_seed := -1
	d.biome_id = "wilderness"
	d.run_biome_id = "wilderness"
	d.visited_biomes = ["wilderness"]
	for s in 80:
		d.run_seed = 7000 + s * 131
		var branch_board: Array = d._gate_contracts(6)
		_check(branch_board.size() == 2 and str(branch_board[0].biome) != str(branch_board[1].biome),
			"Act 1 -> Act 2 offers 2 distinct unvisited biome portals")
		for c: Dictionary in branch_board:
			_check(bool(c.get("biome_choice", false)) and not bool(c.get("optional", false)),
				"branching biome portal is a first-class forward route")
			if str(c.biome) == "drowned_causeway":
				seen_causeway += 1
				if causeway_seed < 0: causeway_seed = d.run_seed
			elif str(c.biome) == "pale_gorge":
				seen_gorge += 1
				if gorge_seed < 0: gorge_seed = d.run_seed
		if not d._roll_wandering_miniboss(1, "wilderness", 0).is_empty() or not d._roll_wandering_miniboss(2, "wilderness", 0).is_empty():
			mb_f12 += 1
		var mb3: Dictionary = d._roll_wandering_miniboss(3, "wilderness", 0)
		if not mb3.is_empty():
			mb_f34 += 1
			if mb_seed < 0: mb_seed = d.run_seed
		if not d._roll_wandering_miniboss(4, "wilderness", 0).is_empty():
			mb_f34 += 1
		if not d._roll_wandering_miniboss(5, "wilderness", 0).is_empty():
			mb_boss += 1
		_check(d._gate_contracts(5).size() == 1 and d._gate_contracts(10).size() == 1
			and d._gate_contracts(15).size() == 1 and d._gate_contracts(20).size() == 1
			and d._gate_contracts(25).size() == 1,
			"boss floors never spawn optional Blood Arena portals")
	_check(seen_causeway >= 12 and seen_gorge >= 12 and causeway_seed > 0 and gorge_seed > 0,
		"both Drowned Causeway (%d/80) and Pale Gorge (%d/80) roll naturally in Act 2 branching portals" % [seen_causeway, seen_gorge])
	_check(mb_f12 == 0 and mb_boss == 0 and mb_f34 >= 14 and mb_f34 <= 56 and mb_seed > 0,
		"Wandering Mini-Boss never spawns on Floor 1-2 (%d) or Boss (%d), and rolls ~20%% on mid-act Floor 3-4 (%d/160)" % [mb_f12, mb_boss, mb_f34])

	# Verify live Wandering Mini-Boss encounter spawns tagged mini-boss & awards MINI-BOSS HOARD on clear!
	if mb_seed > 0:
		d.run_seed = mb_seed
		var mb_board: Array = d._gate_contracts(3)
		var mb_contract: Dictionary = mb_board[0]
		_check("MINI-BOSS" in str(mb_contract.get("label", "")) and mb_contract.get("trial_params", {}).has("wandering_miniboss"),
			"mid-act floor gate telegraphs Wandering Mini-Boss when rolled")
		d._enter_level(3, 0, "wilderness", mb_contract, null)
		var mb_node = null
		for mob in d.live_mobs():
			if bool(d._mob_specs.get(mob.get_instance_id(), {}).get("miniboss", false)):
				mb_node = mob
				break
		_check(d._miniboss_active and is_instance_valid(mb_node) and mb_node.get_meta(&"miniboss", false),
			"entering a Wandering Mini-Boss floor spawns the live tagged mini-boss")
		if is_instance_valid(mb_node):
			mb_node.take_damage(mb_node.max_health * 10.0, 1, false)
			_check(d._miniboss_slain, "defeating the Wandering Mini-Boss sets _miniboss_slain")
		d.queue_clear()
		d._dismiss_encounter()
		d._clear_level()
		var mb_hoard_found := false
		for prop in d._props:
			if Props.prop_kind(prop) == "chest":
				var pp := Props.payload_of(prop)
				if str(pp.get("label", "")) == "MINI-BOSS HOARD":
					mb_hoard_found = true
				for sl in (pp.get("slides", []) as Array):
					if str((sl as Dictionary).get("label", "")) == "MINI-BOSS HOARD":
						mb_hoard_found = true
		_check(mb_hoard_found, "clearing a Wandering Mini-Boss floor includes a MINI-BOSS HOARD slide in the unified chest")

	# Verify Blood Arena detour never chains directly into another detour
	d.biome_id = "arena"
	d.run_seed = causeway_seed
	var det_board: Array = d._gate_contracts(3)
	_check(det_board.size() == 1 and not Director.is_optional_contract(det_board[0]),
		"Blood Arena detour never chains directly into another detour")

	# 2. Verify custom portal gate arches, distinct biome-choice glows, and custom waymark seals
	var gate_stand := Node3D.new()
	root.add_child(gate_stand)
	var cause_portal := Props.portal(gate_stand, Vector3.ZERO, "drowned_causeway", "THE DROWNED CAUSEWAY", {
		"biome": "drowned_causeway", "biome_choice": true,
		"contract": {"kind": "combat", "biome": "drowned_causeway", "biome_choice": true, "chest": {"payout": Mods.PAYOUT_GEAR, "tier": Mods.RARITY_COMMON}},
	})
	var gorge_portal := Props.portal(gate_stand, Vector3(6, 0, 0), "pale_gorge", "THE PALE GORGE", {
		"biome": "pale_gorge", "biome_choice": true,
		"contract": {"kind": "combat", "biome": "pale_gorge", "biome_choice": true, "chest": {"payout": Mods.PAYOUT_GEAR, "tier": Mods.RARITY_COMMON}},
	})
	var c_model := cause_portal.get_node("Model")
	var g_model := gorge_portal.get_node("Model")
	_check(c_model.find_child("Gate_Causeway", true, false) != null, "Drowned Causeway gate mounts custom Gate_Causeway arch")
	_check(g_model.find_child("Gate_Glacier", true, false) != null, "Pale Gorge gate mounts custom Gate_Glacier arch")
	_check(c_model.glow != g_model.glow and c_model.glow == Color(0.10, 0.82, 0.88) and g_model.glow == Color(0.55, 0.86, 1.0),
		"both biome-choice portals have distinct sea-teal and glacier-azure glows")
	var c_seal: Mesh = c_model.get_node("Route/Front").mesh
	var g_seal: Mesh = g_model.get_node("Route/Front").mesh
	_check(c_seal != null and g_seal != null and c_seal != g_seal,
		"both biome-choice portals mount distinct custom metallic waymark seals")
	gate_stand.queue_free()

	# 3. Live async GatePreparation travel into THE DROWNED CAUSEWAY via Act 1 -> Act 2 branching portal!
	d.run_seed = causeway_seed
	d.visited_biomes = ["wilderness"]
	d._enter_level(5, 0, "wilderness", {}, null)
	d._boss_fell = true
	d.queue_clear()
	d._dismiss_encounter()
	d._clear_level()
	for sc in d._props.duplicate():
		if Props.prop_kind(sc) == "chest":
			var sc_serial := int(sc.get_meta("serial"))
			d._owed_chests.erase(sc_serial)
			d._opened[sc_serial] = true
	d._reveal_gates_if_ready()
	var dc_gate: Node3D = null
	for prop in d._props:
		if Props.prop_kind(prop) == "portal" and str(Props.payload_of(prop).get("biome", "")) == "drowned_causeway":
			dc_gate = prop
			break
	_check(dc_gate != null, "cleared Act 1 boss floor with causeway_seed stands a live Drowned Causeway branching portal")
	if dc_gate != null:
		body.global_position = dc_gate.global_position
		var dc_prompt: String = d.prompt_line(body)
		_check("THE DROWNED CAUSEWAY" in dc_prompt and "ACT 2" in dc_prompt,
			"Drowned Causeway branching portal prompt advertises Act 2 realm (got '%s')" % dc_prompt)
		d._take_portal(int(dc_gate.get_meta("serial")), body)
		var dc_deadline := Time.get_ticks_msec() + 20000
		while d.is_preparing() and Time.get_ticks_msec() < dc_deadline:
			await process_frame
		_check(not d.is_preparing() and d.biome_id == "drowned_causeway" and d.run_biome_id == "drowned_causeway"
			and d.level == 6 and d.stage_index == 1 and not d.boss_level and "drowned_causeway" in d.visited_biomes,
			"async GatePreparation enters Drowned Causeway as first-class Act 2 Floor 6 (prep=%s biome=%s run_biome=%s lvl=%d)" % [
				str(d.is_preparing()), d.biome_id, d.run_biome_id, d.level])
		if not d.stage.is_causeway():
			world.queue_free()
			quit(1)
			return

	# 4. Verify Drowned Causeway encounter roster, wall-bolted mortars, and Crashing Surge Wave twist
	for _f in 6: await physics_frame
	var dc_stage = d.stage
	_check(dc_stage.is_causeway() and dc_stage.twist is DrownedCausewayTwist,
		"Drowned Causeway stage mounts DrownedCausewayTwist")
	var dc_brutes := 0
	var dc_stalkers := 0
	var dc_crabs := 0
	var dc_mortars := 0
	var dc_perched_mortars := 0
	var dc_blood_spawns := 0
	var sample_brute: TidebornMob = null
	var sample_stalker: TidebornMob = null
	var sample_crab: TidebornMob = null
	var sample_mortar: TidebornMob = null
	for mob in d.live_mobs():
		if mob is TidebornMob:
			match mob.mob_id:
				"anchor_brute":
					dc_brutes += 1
					if sample_brute == null: sample_brute = mob
				"fin_stalker":
					dc_stalkers += 1
					if sample_stalker == null: sample_stalker = mob
				"reef_crab":
					dc_crabs += 1
					if sample_crab == null: sample_crab = mob
				"abyssal_mortar":
					dc_mortars += 1
					if mob.is_perched(): dc_perched_mortars += 1
					if sample_mortar == null: sample_mortar = mob
		elif mob is RunDirector.BloodSpawn:
			dc_blood_spawns += 1
	_check(dc_brutes >= 1 and dc_stalkers >= 2 and dc_crabs >= 3 and dc_mortars >= 2 and dc_perched_mortars >= 2 and dc_blood_spawns == 0,
		"Drowned Causeway fields all 4 native Tideborn species (incl. Reef-Crabs) with 0 BloodSpawn (%d brutes, %d stalkers, %d crabs, %d/%d perched mortars, %d blood)" % [
			dc_brutes, dc_stalkers, dc_crabs, dc_perched_mortars, dc_mortars, dc_blood_spawns])
	if is_instance_valid(sample_crab):
		var hp0: float = sample_crab.health
		sample_crab.receive_melee(40.0, 1, body.global_position, false)
		var melee_taken: float = hp0 - sample_crab.health
		var hp1: float = sample_crab.health
		sample_crab.take_damage(40.0, 1, false)
		var ranged_taken: float = hp1 - sample_crab.health
		_check(melee_taken < ranged_taken * 0.65 and melee_taken > 10.0,
			"Reef-Crab carapace resists melee (%.1f) while taking full ranged/spell damage (%.1f)" % [melee_taken, ranged_taken])
	if is_instance_valid(sample_mortar):
		_check(sample_mortar.is_burrowed(), "perched Abyssal Mortar starts burrowed")
		sample_mortar.uproot_mortar()
		_check(not sample_mortar.is_burrowed() and not sample_mortar.is_perched() and sample_mortar.wave_push_scale() > 0.0,
			"Abyssal Mortar uproots cleanly to crawl closer")
		sample_mortar.burrow_mortar()
		_check(sample_mortar.is_burrowed() and sample_mortar.wave_push_scale() == 0.0,
			"Abyssal Mortar burrows back in cleanly to resume shelling")

	# Verify Surge Wave pushes players & Fin-Stalkers sideways, yields to dashing, and spares bolted Mortars
	var twist_dc: DrownedCausewayTwist = dc_stage.twist
	var lanes := DrownedCauseway.wave_lanes(dc_stage.arena_layout)
	_check(lanes.size() == 3, "Drowned Causeway defines 3 Surge Wave lanes")
	twist_dc.trigger_surge(1, 1, 0.1, 3.0)
	for _f in 18: await physics_frame # enter TRANSIT
	_check(twist_dc.is_wave_active(), "triggered Surge Wave enters active TRANSIT sweep")
	var wave_pos := Vector3(twist_dc._wave_x, float(lanes[1].y) + 0.5, float(lanes[1].z))
	var cur_walk: Vector3 = dc_stage.surface_at(wave_pos, false).get("current_vel", Vector3.ZERO)
	var cur_dash: Vector3 = dc_stage.surface_at(wave_pos, true).get("current_vel", Vector3.ZERO)
	_check(cur_walk.x > 10.0 and cur_dash.x < cur_walk.x * 0.3,
		"Surge Wave applies strong lateral current when walking (%.1f) and drops sharply when dashing (%.1f)" % [cur_walk.x, cur_dash.x])
	if is_instance_valid(sample_brute) and is_instance_valid(sample_stalker) and is_instance_valid(sample_mortar):
		_check(sample_stalker.wave_push_scale() > 1.0 and sample_brute.wave_push_scale() < 0.3 and sample_mortar.wave_push_scale() == 0.0,
			"Surge Wave differentiates light Fin-Stalkers (%.2f), bracing Anchor-Brutes (%.2f), and bolted Abyssal Mortars (%.2f)" % [
				sample_stalker.wave_push_scale(), sample_brute.wave_push_scale(), sample_mortar.wave_push_scale()])

	# Verify clearing a regular Drowned Causeway combat floor (Floor 6) pays normal clear
	# loot and lets the player leave WITHOUT forcing Sea Captain, while an OPT-IN Sunken
	# Treasure Mound does NOT block exit portals — and poking it unleashes Rotten Sea Captain
	# with all 4 iconic spells for a bonus Boss Ascension Chest + Gilded Ambush Hoard!
	d.queue_clear()
	d._dismiss_encounter()
	d._clear_level()
	_check(d.level_cleared and not d.wave_active, "clearing regular Drowned Causeway Floor 6 settles cleanly without forcing a boss")
	var mound_prop: Node3D = null
	for prop in d._props:
		if Props.prop_kind(prop) == "chest" and bool(Props.payload_of(prop).get("optin_boss_trigger", false)):
			mound_prop = prop
			break
	if mound_prop == null:
		mound_prop = d._stand_optin_treasure_mound()
	_check(mound_prop != null and str(Props.payload_of(mound_prop).get("style", "")) == "treasure_mound"
		and not d._owed_chests.has(int(mound_prop.get_meta("serial"))),
		"Opt-In Sunken Treasure Mound stands without entering _owed_chests (never blocks exit portals)")
	for sc_dc in d._props.duplicate():
		if Props.prop_kind(sc_dc) == "chest" and str(Props.payload_of(sc_dc).get("payout", "")) == Mods.PAYOUT_SKILLS:
			d._owed_chests.erase(int(sc_dc.get_meta("serial")))
			d._chest_touched = true
	d._reveal_gates_if_ready()
	var pre_ambush_portals: Array = d._props.filter(func(p): return Props.prop_kind(p) == "portal" and not bool(Props.payload_of(p).get("optional", false)))
	_check(pre_ambush_portals.size() == 1 and int(Props.payload_of(pre_ambush_portals[0]).get("next_level", 0)) == 7
		and str(Props.payload_of(pre_ambush_portals[0]).get("biome", "")) == "drowned_causeway",
		"player can freely ignore the Opt-In Treasure Mound and advance to Floor 7 Drowned Causeway")
	var g_before_dc_ambush: int = d.gold()
	if mound_prop != null:
		body.global_position = mound_prop.global_position + Vector3(0.0, 0.0, 1.5)
		var mound_serial := int(mound_prop.get_meta("serial"))
		d._open_chest(mound_serial, body)
		var captain: SeaCaptainMob = null
		for mob in d.live_mobs():
			if mob is SeaCaptainMob:
				captain = mob as SeaCaptainMob
				break
		_check(captain != null and d.optin_boss_active() and d.wave_active and not d.level_cleared
			and d._props.filter(func(p): return Props.prop_kind(p) == "portal").is_empty(),
			"disturbing the Opt-In Treasure Mound seals portals and unleashes the Rotten Sea Captain")
		if captain != null:
			var cap_events: Array[Dictionary] = []
			captain.fire_stage.connect(func(ev: Dictionary) -> void: cap_events.append(ev))
			# Exercise all 4 iconic Sea Captain spells live!
			captain._fire_captain_spell("broadside")
			captain._fire_captain_spell("mines")
			captain._fire_captain_spell("guillotine")
			captain._fire_captain_spell("maelstrom")
			await physics_frame
			var cap_spells: Array[String] = []
			for ev in cap_events:
				cap_spells.append(str(ev.get("spell", "")))
			_check(SeaCaptainSpells.BROADSIDE in cap_spells and SeaCaptainSpells.MINES in cap_spells
				and SeaCaptainSpells.GUILLOTINE in cap_spells and SeaCaptainSpells.MAELSTROM in cap_spells,
				"Rotten Sea Captain casts & replicates all 4 signature spells (%s)" % str(cap_spells))
			# Verify Maelstrom Turbine physically applies inward + swirling current AND spawns varying 3D heights!
			var mael_sample := Vector3(captain.global_position.x + 8.0, float(lanes[1].y) + 0.5, captain.global_position.z)
			var mael_cur: Vector3 = twist_dc.current_at(mael_sample, false)
			_check(mael_cur.x < -1.0 and absf(mael_cur.z) > 1.0,
				"Maelstrom Turbine applies physical inward + swirling whirlpool current (cur=%s)" % str(mael_cur))
			var mael_node: SeaCaptainSpells.MaelstromTurbine = null
			for sn in captain._active_spells:
				if sn is SeaCaptainSpells.MaelstromTurbine:
					mael_node = sn as SeaCaptainSpells.MaelstromTurbine
					break
			if mael_node != null:
				for _mi in 4:
					mael_node._age += 0.45
					mael_node._step_maelstrom(0.45)
				var min_my := INF
				var max_my := -INF
				for mp: Dictionary in mael_node._projectiles:
					var py := float((mp.pos as Vector3).y)
					min_my = minf(min_my, py)
					max_my = maxf(max_my, py)
				_check(max_my - min_my >= 0.95,
					"Maelstrom Turbine spiral spans varying 3D jump/weave/duck elevations (span=%.2fm)" % (max_my - min_my))
			# Verify Spiked Naval-Mine Pinball spawns 15 smackable mines that rocket into the Captain!
			var pinball_node: SeaCaptainSpells.NavalMinePinball = null
			for sn in captain._active_spells:
				if sn is SeaCaptainSpells.NavalMinePinball:
					pinball_node = sn as SeaCaptainSpells.NavalMinePinball
					break
			_check(pinball_node != null and pinball_node._mines.size() == 15,
				"Spiked Naval-Mine Pinball spawns 15 interactive spiked sea-mines")
			if pinball_node != null and not pinball_node._mines.is_empty():
				var m0: SeaCaptainSpells.SeaMineBody = pinball_node._mines[0]
				m0.take_damage(20.0, 1, false)
				_check(m0.reflected and m0.vel.length() > 30.0,
					"smacking/shooting a sea-mine launches it at high speed back toward the Sea Captain")
			# Defeat the Opt-In Rotten Sea Captain -> pays boss gold + Boss Ascension Chest + Gilded Ambush Hoard & reopens gates!
			captain.take_damage(captain.max_health * 10.0, 1, false)
			d.tick(0.05)
			await physics_frame
	_check(d.gold() > g_before_dc_ambush + 100, "defeating Opt-In Rotten Sea Captain pays boss gold bounty")
	var dc_hoard := false
	for prop in d._props:
		if Props.prop_kind(prop) == "chest":
			var lbl := str(Props.payload_of(prop).get("label", ""))
			if lbl == "GILDED AMBUSH HOARD":
				dc_hoard = true
	_check(dc_hoard, "defeating Opt-In Boss stands bonus GILDED AMBUSH HOARD (no extra skill chest; strictly 1 SP/floor)")
	var dc_exit_portals: Array = d._props.filter(func(p): return Props.prop_kind(p) == "portal" and not bool(Props.payload_of(p).get("optional", false)))
	_check(dc_exit_portals.size() == 1 and int(Props.payload_of(dc_exit_portals[0]).get("next_level", 0)) == 7
		and str(Props.payload_of(dc_exit_portals[0]).get("biome", "")) == "drowned_causeway",
		"defeating Opt-In Boss reopens the forward gate to Floor 7 Drowned Causeway")

	# Verify Drowned Causeway Act Boss floor (Floor 10) guarantees Rotten Sea Captain directly!
	d._enter_level(10, 1, "drowned_causeway", {}, null)
	var act_captain: SeaCaptainMob = null
	for mob in d.live_mobs():
		if mob is SeaCaptainMob:
			act_captain = mob as SeaCaptainMob
			break
	_check(d.boss_level and act_captain != null, "Drowned Causeway Act Boss floor (Floor 10) spawns Rotten Sea Captain directly")

	# 5. Live async GatePreparation travel into THE PALE GORGE via Act 1 -> Act 2 branching portal!
	d.run_seed = gorge_seed
	d.visited_biomes = ["wilderness"]
	d._enter_level(5, 0, "wilderness", {}, null)
	d._boss_fell = true
	d.queue_clear()
	d._dismiss_encounter()
	d._clear_level()
	for sc in d._props.duplicate():
		if Props.prop_kind(sc) == "chest":
			d._owed_chests.erase(int(sc.get_meta("serial")))
	d._reveal_gates_if_ready()
	var pg_gate: Node3D = null
	for prop in d._props:
		if Props.prop_kind(prop) == "portal" and str(Props.payload_of(prop).get("biome", "")) == "pale_gorge":
			pg_gate = prop
			break
	_check(pg_gate != null, "cleared Act 1 boss floor with gorge_seed stands a live Pale Gorge branching portal")
	if pg_gate != null:
		d._take_portal(int(pg_gate.get_meta("serial")), body)
		var pg_deadline := Time.get_ticks_msec() + 20000
		while d.is_preparing() and Time.get_ticks_msec() < pg_deadline:
			await process_frame
		_check(not d.is_preparing() and d.biome_id == "pale_gorge" and d.run_biome_id == "pale_gorge"
			and d.level == 6 and d.stage_index == 1 and not d.boss_level and "pale_gorge" in d.visited_biomes,
			"async GatePreparation enters Pale Gorge as first-class Act 2 Floor 6")
		if not d.stage.is_gorge():
			world.queue_free()
			quit(1)
			return

	# 6. Verify Pale Gorge native roster, Destructible Frozen Monoliths, and Sheer Ice Dash-Sling
	for _f in 6: await physics_frame
	var pg_stage = d.stage
	_check(pg_stage.is_gorge() and pg_stage.twist is PaleGorgeTwist,
		"Pale Gorge stage mounts PaleGorgeTwist")
	var pg_rams := 0
	var pg_hounds := 0
	var pg_saplings := 0
	var pg_valks := 0
	var pg_blood_spawns := 0
	var sample_hound: FrostboundMob = null
	for mob in d.live_mobs():
		if mob is FrostboundMob:
			if mob.mob_id == "glacier_ram": pg_rams += 1
			elif mob.mob_id == "shard_hound":
				pg_hounds += 1
				if sample_hound == null: sample_hound = mob
			elif mob.mob_id == "rime_sapling":
				pg_saplings += 1
		elif mob is FrostValkyrie:
			pg_valks += 1
		elif mob is RunDirector.BloodSpawn:
			pg_blood_spawns += 1
	_check(pg_rams >= 1 and pg_hounds >= 2 and pg_saplings >= 1 and pg_valks >= 1 and pg_blood_spawns == 0,
		"Pale Gorge fields all 4 native Frostbound species with 0 BloodSpawn (%d rams, %d hounds, %d rime saplings, %d valkyries, %d blood)" % [
			pg_rams, pg_hounds, pg_saplings, pg_valks, pg_blood_spawns])

	# Verify 12 Destructible Frozen Monoliths: layer-1 LOS block -> light chip -> heavy shatter into AoE shrapnel
	var twist_pg: PaleGorgeTwist = pg_stage.twist
	var monos: Array = twist_pg.monoliths()
	_check(monos.size() == 12, "Pale Gorge mounts all 12 Destructible Frozen Monoliths (got %d)" % monos.size())
	if not monos.is_empty():
		var m0: GlacierMonolith = monos[0]
		var space: PhysicsDirectSpaceState3D = pg_stage.get_world_3d().direct_space_state
		var los_q := PhysicsRayQueryParameters3D.create(
			m0.global_position + Vector3(-4.0, 1.5, 0.0),
			m0.global_position + Vector3(4.0, 1.5, 0.0), 1)
		var los_hit: Dictionary = space.intersect_ray(los_q)
		_check(not los_hit.is_empty() and los_hit.collider.get_meta("glacier_monolith", null) == m0,
			"intact Frozen Monolith blocks layer-1 projectile/LOS rays")
		var hp_before := m0.hp
		m0.receive_cover_hit(18.0, 1, false, Vector3.FORWARD)
		_check(m0.alive and m0.hp < hp_before, "light attack chips Frozen Monolith without shattering it")
		# Position a nearby Shard-Hound beside the monolith to prove AoE shrapnel hurts hostiles!
		var hp_hound_before := 0.0
		if is_instance_valid(sample_hound):
			sample_hound.global_position = m0.global_position + Vector3(2.8, 0.0, 0.0)
			hp_hound_before = sample_hound.health
		m0.receive_cover_hit(25.0, 1, true, Vector3.FORWARD)
		_check(not m0.alive, "heavy attack instantly shatters Frozen Monolith")
		var los_after: Dictionary = space.intersect_ray(los_q)
		_check(los_after.is_empty() or los_after.collider.get_meta("glacier_monolith", null) != m0,
			"shattered Frozen Monolith immediately clears layer-1 cover collision")
		if is_instance_valid(sample_hound):
			_check(not sample_hound.alive or sample_hound.health < hp_hound_before,
				"shattered Frozen Monolith AoE shrapnel damages nearby enemies")

	# Verify Sheer Ice Patch surface query & extended DodgeRoll momentum
	var patches := PaleGorge.ice_patches_world(pg_stage)
	_check(patches.size() >= 6, "Pale Gorge has authored Sheer Ice Patches (%d)" % patches.size())
	if not patches.is_empty():
		var p0: Dictionary = patches[0]
		var ice_pt: Vector3 = p0.center
		var ice_surf: Dictionary = pg_stage.surface_at(ice_pt, true)
		_check(bool(ice_surf.get("on_ice", false)) and float(ice_surf.get("traction_scale", 1.0)) < 0.5
			and float(ice_surf.get("roll_boost", 1.0)) >= 1.5 and float(ice_surf.get("slide_boost", 1.0)) >= 1.4,
			"Sheer Ice Patch reports low traction and dash/slide boost (surf=%s)" % str(ice_surf))
		# Compare single-tick roll velocity on snow vs on sheer ice
		var snow_pt: Vector3 = pg_stage.entry_posts(1)[0]
		body.global_position = snow_pt
		body.roll.direction = Vector3.FORWARD
		body.roll.active = true
		body.roll.progress = 0.2
		body._integrate(1.0 / 60.0, {"dir": Vector2.ZERO, "speed": 5.5, "cap": 0.0}, [], true)
		var snow_roll_spd := Vector2(body.velocity.x, body.velocity.z).length()
		body.global_position = ice_pt
		body._integrate(1.0 / 60.0, {"dir": Vector2.ZERO, "speed": 5.5, "cap": 0.0}, [], true)
		var ice_roll_spd := Vector2(body.velocity.x, body.velocity.z).length()
		body.roll.reset()
		_check(ice_roll_spd > snow_roll_spd * 1.45,
			"DodgeRoll speed extends significantly on Sheer Ice (snow=%.2f m/s -> ice=%.2f m/s)" % [snow_roll_spd, ice_roll_spd])

	# 6b. Verify co-op guest twist replication events for Pale Gorge monoliths
	if monos.size() >= 2:
		var m1: GlacierMonolith = monos[1]
		var was_client: bool = twist_pg._is_client
		twist_pg._is_client = true
		twist_pg.apply_event({
			"t": PaleGorgeTwist.EVENT_TYPE,
			"op": "shatter",
			"id": m1.id,
			"rev": 99,
			"hp": 0.0,
			"seed": twist_pg._seed,
			"field": twist_pg._field,
		})
		twist_pg._is_client = was_client
		_check(not m1.alive, "co-op guest PaleGorgeTwist.apply_event mirrors monolith shatter cleanly")

	# 7. Verify InfernalMirror accepts all 6 new biome spell IDs cleanly for co-op guests
	var mirror := InfernalMirror.new()
	var mirror_root := Node3D.new()
	root.add_child(mirror_root)
	var sample_events := [
		{"mob": "T1", "cast": 1, "cue": "release", "spell": AbyssalAcid.SHOCKWAVE, "at": Vector3.ZERO, "radius": 5.0, "life": 2.0},
		{"mob": "T2", "cast": 1, "cue": "release", "spell": AbyssalAcid.ACID, "at": Vector3(0, 2, 0), "target": Vector3(0, 0, -8), "flight": 1.5, "arc": 10.0, "radius": 2.4, "life": 5.0},
		{"mob": "T3", "cast": 1, "cue": "release", "spell": AbyssalAcid.BREACH, "at": Vector3.ZERO, "forward": Vector3.FORWARD},
		{"mob": "G1", "cast": 1, "cue": "release", "spell": FrostLanceWall.WAKE, "at": Vector3.ZERO, "forward": Vector3.FORWARD, "length": 12.0, "radius": 1.2, "life": 0.85},
		{"mob": "G2", "cast": 1, "cue": "release", "spell": FrostLanceWall.SHATTER, "at": Vector3.ZERO, "radius": 3.4, "life": 2.2},
		{"mob": "G3", "cast": 1, "cue": "land", "spell": FrostLanceWall.LANCE, "at": Vector3.ZERO, "forward": Vector3.FORWARD, "wall": true, "life": 8.0},
		{"mob": "G4", "cast": 1, "cue": "release", "spell": FrostLanceWall.WHIP, "at": Vector3.ZERO, "forward": Vector3.FORWARD, "reach": 7.4},
		{"mob": "G5", "cast": 1, "cue": "release", "spell": FrostLanceWall.QUAKE, "at": Vector3.ZERO, "start_radius": 1.5, "max_radius": 16.0, "band": 1.65, "duration": 1.15},
		{"mob": "G6", "cast": 1, "cue": "release", "spell": FrostLanceWall.AVALANCHE, "at": Vector3.ZERO, "points": [Vector3(0, 0, -5), Vector3(3.5, 0, -5)], "radius": 2.35, "delay": 0.95, "stagger": 0.1, "pool_life": 3.2},
		{"mob": "S1", "cast": 1, "cue": "release", "spell": MagmaMark.SHOCKWAVE, "at": Vector3.ZERO, "start_radius": 1.5, "max_radius": 15.5, "band": 1.65, "duration": 1.15},
		{"mob": "S2", "cast": 1, "cue": "release", "spell": MagmaMark.ERUPTION, "at": Vector3.ZERO, "points": [Vector3(0, 0, -5), Vector3(-3.5, 0, -5)], "radius": 2.35, "delay": 0.95, "stagger": 0.1, "pool_life": 3.4},
		{"mob": "K1", "cast": 1, "cue": "release", "spell": SeaCaptainSpells.BROADSIDE, "at": Vector3.ZERO, "seed": 11, "basin_r": 24.0},
		{"mob": "K2", "cast": 1, "cue": "release", "spell": SeaCaptainSpells.MINES, "at": Vector3.ZERO, "seed": 22, "basin_r": 24.0},
		{"mob": "K3", "cast": 1, "cue": "release", "spell": SeaCaptainSpells.GUILLOTINE, "at": Vector3.ZERO, "seed": 33, "basin_r": 24.0},
		{"mob": "K4", "cast": 1, "cue": "release", "spell": SeaCaptainSpells.MAELSTROM, "at": Vector3.ZERO, "seed": 44, "basin_r": 24.0},
		{"mob": "V1", "cast": 1, "cue": "release", "spell": GlacierSovereignSpells.SPEARS, "at": Vector3.ZERO, "seed": 51, "basin_r": 24.0},
		{"mob": "V2", "cast": 1, "cue": "release", "spell": GlacierSovereignSpells.PINBALL, "at": Vector3.ZERO, "seed": 52, "basin_r": 24.0},
		{"mob": "V3", "cast": 1, "cue": "release", "spell": GlacierSovereignSpells.BLACK_ICE, "at": Vector3.ZERO, "seed": 53, "basin_r": 24.0},
		{"mob": "V4", "cast": 1, "cue": "release", "spell": GlacierSovereignSpells.CHASM, "at": Vector3.ZERO, "seed": 54, "basin_r": 24.0},
		{"mob": "V5", "cast": 1, "cue": "release", "spell": GlacierSovereignSpells.PRISM, "at": Vector3.ZERO, "seed": 55, "basin_r": 24.0},
	]
	for ev in sample_events:
		mirror.receive(mirror_root, ev, 0.0)
	_check(mirror_root.get_child_count() >= sample_events.size(),
		"InfernalMirror renders all 20 Tideborn, Frostbound, Ram Boss, Sea Captain & Glacier Sovereign custom spell mirrors (children=%d)" % mirror_root.get_child_count())

	# 7b. Verify Brimstone Ram Boss & Glacier-Ram Boss both cast their 2 new engaging spells
	#     (jumpable expanding Shockwave Ring + predictive/flanking Eruption/Avalanche Barrage)!
	var boss_ground: Vector3 = pg_stage.entry_posts(1)[0]
	var brim_boss := SanctuaryMob.new()
	brim_boss.mob_id = SanctuaryMob.RAM
	brim_boss.boss = true
	brim_boss.elite = true
	pg_stage.add_child(brim_boss)
	brim_boss.global_position = boss_ground
	brim_boss._target = body
	brim_boss.health = brim_boss.max_health * 0.45 # Enraged (<55% HP) triggers double shockwave!
	var brim_events: Array[Dictionary] = []
	brim_boss.fire_stage.connect(func(ev: Dictionary) -> void: brim_events.append(ev))
	brim_boss._release_shockwave(boss_ground, true)
	brim_boss._release_eruption_barrage()
	_check(brim_boss._active_waves.size() == 1 and brim_boss._pending_echo_waves.size() == 1
		and brim_boss._active_eruptions.size() >= 6,
		"Brimstone Ram Boss unleashes Caldera Shockwave (+ Phase-2 echo) and >=6 predictive/flanking Brimstone Eruptions (erupts=%d)" % brim_boss._active_eruptions.size())
	var brim_spells: Array[String] = []
	for ev in brim_events:
		brim_spells.append(str(ev.get("spell", "")))
	_check(MagmaMark.SHOCKWAVE in brim_spells and MagmaMark.ERUPTION in brim_spells,
		"Brimstone Ram Boss emits co-op wire receipts for both new boss spells (%s)" % str(brim_spells))
	brim_boss.queue_free()

	var glac_boss := FrostboundMob.new()
	glac_boss.mob_id = FrostboundMob.GLACIER_RAM
	glac_boss.boss = true
	glac_boss.elite = true
	pg_stage.add_child(glac_boss)
	glac_boss.global_position = boss_ground
	glac_boss._target = body
	glac_boss.health = glac_boss.max_health * 0.45
	var glac_events: Array[Dictionary] = []
	glac_boss.fire_stage.connect(func(ev: Dictionary) -> void: glac_events.append(ev))
	glac_boss._release_quake(boss_ground, true)
	glac_boss._release_avalanche_volley()
	_check(glac_boss._active_quakes.size() == 1 and glac_boss._pending_echo_quakes.size() == 1
		and glac_boss._active_avalanches.size() >= 5,
		"Glacier-Ram Boss unleashes Permafrost Quake (+ Phase-2 echo) and >=5 Avalanche Spires (spires=%d)" % glac_boss._active_avalanches.size())
	var glac_spells: Array[String] = []
	for ev in glac_events:
		glac_spells.append(str(ev.get("spell", "")))
	_check(FrostLanceWall.QUAKE in glac_spells and FrostLanceWall.AVALANCHE in glac_spells,
		"Glacier-Ram Boss emits co-op wire receipts for both new boss spells (%s)" % str(glac_spells))
	glac_boss.queue_free()

	# 8. Verify Pale Gorge regular combat floor clears cleanly without forcing Glacier Sovereign,
	#    while Pale Gorge Act Boss floor (Floor 10) directly fields THE GLACIER SOVEREIGN with
	#    all 5 signature spells and stands Skill + Boss Ascension + Warden's Hoard on defeat!
	d._free_mobs()
	d._clear_level()
	_check(d.level_cleared and not d.wave_active, "clearing regular Pale Gorge Floor 6 settles cleanly without forcing Glacier Sovereign")
	d._enter_level(10, 1, "pale_gorge", {}, null)
	twist_pg = d.stage.twist
	var sovereign: GlacierSovereignMob = null
	for mob in d.live_mobs():
		if mob is GlacierSovereignMob:
			sovereign = mob as GlacierSovereignMob
			break
	_check(d.boss_level and sovereign != null and d.wave_active and not d.level_cleared,
		"Pale Gorge Act Boss floor (Floor 10) directly fields THE GLACIER SOVEREIGN")
	if sovereign != null:
		var sov_events: Array[Dictionary] = []
		sovereign.fire_stage.connect(func(ev: Dictionary) -> void: sov_events.append(ev))
		sovereign._fire_sovereign_spell("spears")
		sovereign._fire_sovereign_spell("pinball")
		sovereign._fire_sovereign_spell("black_ice")
		sovereign._fire_sovereign_spell("chasm")
		sovereign._fire_sovereign_spell("prism")
		await physics_frame
		var sov_spells: Array[String] = []
		for ev in sov_events:
			sov_spells.append(str(ev.get("spell", "")))
		_check(GlacierSovereignSpells.SPEARS in sov_spells and GlacierSovereignSpells.PINBALL in sov_spells
			and GlacierSovereignSpells.BLACK_ICE in sov_spells and GlacierSovereignSpells.CHASM in sov_spells
			and GlacierSovereignSpells.PRISM in sov_spells,
			"Glacier Sovereign Boss casts & replicates all 5 signature Pale Gorge spells (%s)" % str(sov_spells))
		# Verify Black-Ice Ricochet triples player dash boost anywhere on the glacier!
		var bi_surf: Dictionary = twist_pg.surface_at(d.stage.entry_posts(1)[0], false)
		_check(float(bi_surf.get("roll_boost", 1.0)) >= 2.5 and bool(bi_surf.get("on_ice", false)),
			"Black-Ice Ricochet flash-freezes entire glacier floor to triple dash distance (roll_boost=%.2f)" % float(bi_surf.get("roll_boost", 1.0)))
		# Verify Prism-Core Detonation DPS-check shell shatter cancels blast & chunks Sovereign!
		var hp_pre_shell := sovereign.health
		if is_instance_valid(sovereign._prism_node) and is_instance_valid(sovereign._prism_node.shell_body):
			sovereign._prism_node.shell_body.take_damage(9999.0, 1, false)
		_check(sovereign.health < hp_pre_shell,
			"shattering Prism-Core crystal shell early chunks & staggers the Glacier Sovereign")
		# Defeat the Glacier Sovereign -> stands Skill Chest + Boss Ascension Chest + Warden's Hoard!
		sovereign.take_damage(sovereign.max_health * 10.0, 1, false)
		d.tick(0.05)
		await physics_frame
	var pg_chests: Array = []
	for prop in d._props:
		if Props.prop_kind(prop) == "chest":
			pg_chests.append(prop)
	var pg_slides: Array = Props.payload_of(pg_chests[0]).get("slides", []) if not pg_chests.is_empty() else []
	_check(pg_chests.size() == 1 and pg_slides.size() >= 2,
		"Pale Gorge Act Boss clear stands 1 unified slide-by-slide chest per player with Skill + Warden's Hoard slides (chests=%d slides=%d)" % [pg_chests.size(), pg_slides.size()])
	mirror.clear()
	mirror_root.queue_free()

	world.queue_free()
	await process_frame
	print("NEW_BIOMES_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
