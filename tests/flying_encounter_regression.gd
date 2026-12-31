extends SceneTree
## Live run constructors and serialized practice casts in separate physics worlds.
const Director = preload("res://scripts/roguelite/run_director.gd")
const Field = preload("res://tools/creature_rehearsal_field.gd")
const Flying = preload("res://scripts/flying_mob.gd")
const Codex = preload("res://scripts/roguelite/admin_mob_catalog.gd")
const Identity = preload("res://tests/admin_mob_catalog_regression.gd")
var failures := 0
var checks := 0
var host: Field
var guest: Field
var viewport: SubViewport

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FLYING_ENCOUNTER: " + message)

func frames(count: int) -> void:
	for _i in count: await physics_frame

func pools() -> void:
	var director := Director.new()
	var dice := RandomNumberGenerator.new()
	var rites := RandomNumberGenerator.new()
	var seen := {}
	for sample in 32:
		for biome in ["wilderness", "caves"]:
			dice.seed = 417 + sample
			rites.seed = 883 + sample
			var level := 5 if biome == "wilderness" else 10
			var wave := director._roll_wave(level, biome, 10.0, {}, dice, rites)
			check(wave.size() == 1 and wave[0].get("boss", false), "one paid boss, not two overlapping objectives")
			if wave.is_empty(): continue
			seen[wave[0].species] = true
			dice.seed = 417 + sample
			rites.seed = 883 + sample
			check(wave == director._roll_wave(level, biome, 10.0, {}, dice, rites), "preview and commit choose the same seeded boss")
		for level in [1, 2, 4, 5, 6]:
			dice.seed = 1099 + sample
			rites.seed = 773 + sample
			var biome := "caves" if level == 6 else "wilderness"
			for spec in director._roll_wave(level, biome, 20.0, {}, dice, rites):
				if spec.kind == "flying":
					check(level != 1, "opening tutorial floor does not roll flyers")
					check(spec.species == ("screech_bat" if biome == "caves" else "cursed_grimoire"), "flying species belongs to its biome")
					if not spec.get("elite", false):
						seen["normal_" + str(spec.species)] = true
						seen["%d_%s" % [level, spec.species]] = true
	for key in ["the_lich", "gargoyle", "screech_bat", "normal_cursed_grimoire", "normal_screech_bat"]:
		check(seen.has(key), "reachable encounter: " + key)
	for key in ["2_cursed_grimoire", "4_cursed_grimoire", "5_cursed_grimoire", "6_screech_bat"]:
		check(seen.has(key), "regular flyer is reachable without an elite roll: " + key)
	director.free()

func flyer_count(specs: Array[Dictionary]) -> int:
	var count := 0
	for spec in specs:
		if spec.kind == "flying" and not spec.get("boss", false): count += 1
	return count

func progression() -> void:
	var director := Director.new()
	var dice := RandomNumberGenerator.new()
	var rites := RandomNumberGenerator.new()
	var counts := {}
	var saw_flying_elite := false
	for sample in 32:
		var previous := 0
		for level in range(1, Director.FINAL_LEVEL + 1):
			var step := posmod(level - 1, Director.LEVELS_PER_ISLAND) + 1
			var index := int((level - 1) / Director.LEVELS_PER_ISLAND)
			var biome: String = Director.RUN_BIOMES[index]
			var budget := director._budget_at(index, step, 1.0)
			dice.seed = 1201 + sample
			rites.seed = 7001 + sample
			var wave := director._roll_wave(level, biome, budget, {}, dice, rites)
			var flyers := flyer_count(wave)
			if biome == "sanctuary":
				check(flyers == ceili(step / 3.0), "Caldera flocks build within their own depth block")
				var species := wave.map(func(spec): return spec.species)
				check("brimstone_ram" in species and "magma_salamander" in species, "every Sanctuary fight funds its ground pack")
			elif biome == "drowned_causeway":
				check(flyers == 0, "Drowned Causeway fields pure Tideborn ground & perched mortars")
			elif biome == "pale_gorge":
				check(flyers == ceili(step / 3.0), "Pale Gorge Frost-Valkyrie flocks build within their own depth block")
			elif level == 5:
				check(flyers >= previous, "Forest level 5 keeps its full flying progression without the old 0.25 throttle")
			else:
				check(flyers >= previous, "the flying group grows within each population band")
			check(flyers == counts.get(level, flyers), "the flying allotment does not depend on a lucky seed or elite roll")
			if biome != "drowned_causeway":
				check(flyers == 0 if level == 1 else flyers > 0, "the opening stays grounded; subsequent combat includes flyers")
			var spent := 0.0
			for spec in wave:
				spent += float(spec.cost)
				if spec.kind == "flying":
					if biome == "sanctuary":
						check(spec.species == "ashen_gargoyle", "Sanctuary fliers and flying bosses belong to the Caldera")
					elif biome == "pale_gorge":
						check(spec.species == "frost_valkyrie", "Pale Gorge fliers belong to the Frostbound")
					else:
						check(spec.species == ("screech_bat" if biome == "caves" else "cursed_grimoire"), "only Cave encounters field bats, including elites and bosses")
					if spec.get("elite", false): saw_flying_elite = true
			# A guaranteed elite is posted first but charged after reserved flyers.
			if biome not in ["drowned_causeway", "pale_gorge"]:
				var last := wave.back() as Dictionary
				if last.kind == "flying" and wave.front().get("elite", false): last = wave.front()
				check(spent - float(last.cost) < budget, "flyers spend the existing budget rather than adding an unpaid wave")
			dice.seed = 1201 + sample
			rites.seed = 7001 + sample
			check(wave == director._roll_wave(level, biome, budget, {}, dice, rites), "prepared and committed flying rosters remain identical")
			counts[level] = flyers
			previous = flyers
	check(counts[6] >= counts[5] and counts[10] > counts[6], "the Cave restores the full flying group and builds toward its boss")
	check(saw_flying_elite, "the level allotment still admits ranked flyers")
	for level in [2, 8, 11, 20, 22, 25]:
		check(flyer_count(director._roll_wave(level, "arena", 40.0, {}, dice, rites)) == 0, "Blood Pit remains a clone encounter")
	var bat_cost := 0.0
	for row: Dictionary in Director.FACTIONS.demons:
		if row.species == "screech_bat": bat_cost = float(row.cost)
	for affordable in range(3):
		var wave := director._roll_wave(6, "caves", bat_cost * affordable, {}, dice, rites)
		check(wave.size() == affordable and flyer_count(wave) == affordable, "an exhausted budget cannot create free flying reinforcements")
	check(flyer_count(director._roll_wave(6, "caves", bat_cost - 0.01, {}, dice, rites)) == 0, "an unaffordable flyer is not replaced by an over-budget random one")
	print("FLYING_LEVEL_COUNTS ", counts)
	director.free()

func run() -> void:
	pools()
	progression()
	var band = root.get_node("Warband")
	band.save_path = "user://flying_encounter_band.json"
	band.reset_state()
	var player_id: int = band.ensure_host_player()
	viewport = SubViewport.new()
	viewport.own_world_3d = true
	viewport.size = Vector2i(320, 240)
	root.add_child(viewport)
	guest = Field.new()
	guest._client = true
	guest.player_id = player_id
	viewport.add_child(guest)
	host = Field.new()
	host.player_id = player_id
	root.add_child(host)
	current_scene = host
	host.link(guest)
	await frames(12)
	for species in ["cursed_grimoire", "screech_bat"]:
		for rank in ["normal", "boss"]:
			await encounter(species, rank)
	host.other = null
	host.queue_free()
	viewport.queue_free()
	await process_frame
	await process_frame
	print("FLYING_ENCOUNTER_REGRESSION checks=", checks, " failures=", failures)
	quit(1 if failures else 0)

func encounter(species: String, rank: String) -> void:
	host.quarry.health = host.quarry.max_health
	host.quarry.teleport_to(Vector3(0, 0.06, 0), 0.0)
	await frames(3)
	var spec := Codex.spec_for(species, rank)
	var result: Dictionary = host.roguelite.admin_spawn_mob(species, rank, 1)
	check(result.get("ok", false), species + "/" + rank + " can stand on a real surveyed post: " + str(result))
	if not result.get("ok", false): return
	var label: String = result.names[0]
	var mob = host.subject(label)
	var copy = guest.subject(label)
	check(mob is Flying and copy is Flying and copy.replica, "host and guest construct the flying species, not a ground watcher")
	if not mob is Flying or not copy is Flying: return
	check(Identity.mismatch(spec, mob).is_empty() and Identity.mismatch(spec, copy).is_empty(), "matching ranked art, shape and controller on both peers")
	check(mob.global_position.is_equal_approx(copy.global_position) and mob.global_position.y > 1.0, "constructor sends actual flight altitude without lifting the replica twice")
	check(not host.roguelite.practice.elite_rites._members.has(mob), "species-specific boss attacks are not overlaid with unrelated ground rites")
	var original_health: float = copy.health
	copy.take_damage(9999.0, 0)
	check(copy.alive and is_equal_approx(copy.health, original_health), "guest body cannot authorize a wound")
	var releases: Array[Dictionary] = []
	mob.fire_stage.connect(func(event: Dictionary):
		if event.cue == "release": releases.append(event.duplicate(true)))
	for _i in 240:
		await physics_frame
		if not releases.is_empty(): break
	check(not releases.is_empty(), "spawned " + species + " autonomously casts at the possessed player")
	if not releases.is_empty():
		var event: Dictionary = releases[0]
		var mirror = guest.roguelite.practice._infernal
		var state: Dictionary = mirror._mobs.get(label, {})
		var casts: Dictionary = state.get("casts", {})
		var slot: Dictionary = casts.get(int(event.cast), {})
		var effect = slot.get("node")
		if species == "screech_bat":
			check(is_instance_valid(effect) and effect.get_child_count() == event.shots.size(), "serialized release reconstructs every acoustic front on the guest")
		else:
			check(is_instance_valid(effect) and effect.replica and effect.spell_id == event.spell,
				"guest constructs the host-selected native book spell without its own spell roll")
		var received: Dictionary = event.merged({"mob": label})
		mirror.receive(guest.roguelite.practice.stage, received)
		check(slot.get("node") == effect, "duplicate release cannot create a second volley")
		if species == "screech_bat":
			for _i in 120:
				if int(slot.get("revision", 0)) > 0: break
				await physics_frame
			check(int(slot.get("revision", 0)) > 0, "live party contact sends its authoritative echo through the actual practice event route")
		mirror.receive(guest.roguelite.practice.stage, received.merged({"cue": "end"}, true))
		mirror.receive(guest.roguelite.practice.stage, received)
		check(not casts[int(event.cast)].has("node"), "late release cannot resurrect a retired volley")
	var keys: int = host.roguelite.keys_earned
	var kills: int = host.roguelite.total_kills
	host.roguelite.admin_clear_spawned()
	await frames(3)
	check(not is_instance_valid(mob) and not is_instance_valid(copy), "dismiss removes both authoritative and replicated bodies")
	check(not host.roguelite.practice.rites_open() and not guest.roguelite.practice.rites_open(), "dismiss removes both fields and all in-flight spells")
	check(keys == host.roguelite.keys_earned and kills == host.roguelite.total_kills, "practice pays no boss keys or encounter kills")
