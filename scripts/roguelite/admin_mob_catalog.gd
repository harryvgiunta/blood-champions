extends RefCounted
## Closed list for the host's practice constructors. The UI gets labels and ranks,
## never paths, spawn flags, transforms, or mutable references into the allowlist.
const Watcher = preload("res://scripts/warband/cage_watcher.gd")
const Devil = preload("res://scripts/devil_mob.gd")
const Flying = preload("res://scripts/flying_mob.gd")
const Clone = preload("res://scripts/ranger_clone.gd")
const Brain = preload("res://scripts/clone_ai.gd")
const Items = preload("res://scripts/player_state.gd")
const Brood = preload("res://scripts/roguelite/blood_spawn_brood.gd")
const RankBody = preload("res://scripts/roguelite/elites/rank_body.gd")

const STANDARD: Array[String] = ["normal", "elite"]
const RANKED: Array[String] = ["normal", "elite", "boss"]
const MINI: Array[String] = ["normal"]
const BOSS_ONLY: Array[String] = ["boss"]
const MATRIARCH: Array[String] = ["elite"] # Her authored giant physique/litter replaces the ordinary rank curve.
# Enclosing radius and crown height, not melee reach or a replacement hitbox.
# Rounded up from the fitted/native GLB bounds (the warden's antlers count).
const WOOD := {"hollow_warden": Vector2(0.80, 2.75), "ossuary_stalker": Vector2(0.62, 2.25),
	"gallowsroot": Vector2(0.85, 2.55), "hollow_runt": Vector2(0.80, 2.75)}
const DEVILS := {"hell_goat": Vector2(1.13, 2.06), "succubus": Vector2(1.26, 2.16),
	"spawn": Vector2(0.65, 1.12), "beast": Vector2(1.64, 1.83), "gargoyle": Vector2(1.86, 3.40)}
const FORMS := ["Gullet", "Hook", "Strider", "Crown"]

static var _rows: Array[Dictionary] = []
static var _specs: Dictionary = {}


static func rows() -> Array[Dictionary]:
	_build()
	return _rows.duplicate(true)


static func spec_for(id: String, rank: String) -> Dictionary:
	_build()
	var choices: Dictionary = _specs.get(id, {})
	if not choices.has(rank):
		return {}
	return choices[rank].duplicate(true)


static func _add(id: String, title: String, group: String, school: String, description: String,
		ranks: Array[String], ctor: Dictionary, bounds: Vector2) -> void:
	assert(not _specs.has(id), "Duplicate practice constructor: " + id)
	_rows.append({"id": id, "name": title, "group": group, "description": description, "ranks": ranks})
	var choices := {}
	for rank in ranks:
		var size := 1.0
		if rank != "normal" and not ctor.get("matriarch", false):
			size = Flying.rank_size(str(ctor.species), rank == "boss") if ctor.kind == "flying" else RankBody.size(rank == "boss")
		choices[rank] = ctor.merged({"id": id, "group": group, "school": school, "rank": rank,
			"elite": rank == "elite", "boss": rank == "boss", "radius": bounds.x * size, "height": bounds.y * size})
		if ctor.kind == "flying": choices[rank].height += maxf(1.1, 0.4 * size)
	_specs[id] = choices


static func _build() -> void:
	if not _rows.is_empty():
		return
	_watchers()
	for species: String in DEVILS:
		var profile: Dictionary = Devil.PROFILES[species]
		_add("devil_" + species, profile.display, "Devils", "demons",
			"%s • %.1f m reach, %.1f s windup." % [str(profile.behaviour).capitalize(), profile.reach, profile.windup],
			RANKED if species == "gargoyle" else STANDARD, {"kind": "devil", "species": species}, DEVILS[species])
	_wildkin()
	_flying()
	_ocular()
	_tideborn()
	_frostbound()
	_clones()
	_blood()


static func _watchers() -> void:
	var caster_rites := ["fire_ray", "hellfire_breath", "ember_rain", "fireball"]
	var bow_rites := ["fireball", "ember_rain", "fire_ray", "fireball"] # All reach the bow's holding ring.
	for i in Watcher.SPECIES_IDS.size():
		var species: String = Watcher.SPECIES_IDS[i]
		var title: String = Watcher.WATCHER_PROFILES[species].display
		var table := Watcher.table_for(species)
		for j in table.size():
			var v: Dictionary = table[j]
			var bounds: Vector2 = WOOD[species] * float(v.scale)
			bounds.x = maxf(bounds.x, 0.8 * float(v.scale))
			_add("watcher_" + str(v.name).to_lower().replace(" ", "_"), v.name, "Watchers", "watchers",
				"%s • %s, %s opening, %d%% guard." % [title, Items.ITEMS[v.main].name, v.swing, roundi(100 * float(v.guard))],
				STANDARD, {"kind": "watcher", "species": species, "variant_index": j, "arm": v.main}, bounds)
		# Both ranged roles keep variant zero's silhouette. The caster
		# changes its dye and kit, not the size of the underlying creature.
		var ranged_bounds: Vector2 = WOOD[species] * float(table[0].scale)
		ranged_bounds.x = maxf(ranged_bounds.x, 0.85)
		var ranks := RANKED if species == Watcher.WARDEN_ID else STANDARD
		var bow := {"kind": "archer", "species": species, "variant_index": 0, "spell": ""}
		_add("archer_" + species, title + " archer", "Watchers", "watchers",
			"Shortbow; keeps a shooting lane.", ranks, bow, ranged_bounds)
		var rite: String = bow_rites[i]
		_add("rite_archer_" + species, title + " spellbow", "Watchers", "watchers", "Shortbow and " + rite.capitalize() + ".",
			ranks, bow.merged({"spell": rite}, true), ranged_bounds)
		rite = caster_rites[i]
		_add("caster_" + species, title + " caster", "Watchers", "watchers", "Club at contact; casts " + rite.capitalize() + ".",
			STANDARD, {"kind": "caster", "species": species, "variant_index": 0, "spell": rite}, ranged_bounds)
	_add("the_lich", "The Lich", "Watchers", "watchers",
		"First Watchers boss. Soul Bolt volleys, Grave Eruptions, Blight Nova, raises thralls, and enters Phase 2 at half health.",
		RANKED, {"kind": "lich", "species": "the_lich"}, Vector2(0.85, 2.75))

static func _flying() -> void:
	for species: String in ["cursed_grimoire", "screech_bat"]:
		var art: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/characters/flying/ironwood_" + species + ".json"))
		var box: Dictionary = art.animated_bounds_m
		var extent := Vector2(maxf(absf(box.min[0]), absf(box.max[0])), maxf(absf(box.min[2]), absf(box.max[2])))
		var bounds := Vector2(extent.length() + 0.04, float(box.max[1]) + 0.04)
		var book := species == "cursed_grimoire"
		_add(species, "Cursed grimoire" if book else "Screech bat", "Flying", "watchers" if book else "demons",
			"Random fireballs, bone spells, beams and ember rain; larger boss volleys." if book else "Roaming flight; random acoustic sprays and reflected echoes. Bosses spray longer.",
			RANKED, {"kind": "flying", "species": species}, bounds)

static func _ocular() -> void:
	for id: String in ["ocular_spider", "ocular_spider_sac", "ocular_spiderling"]:
		var baby := id == "ocular_spiderling"
		var carrier := id == "ocular_spider_sac"
		var species := "ocular_spiderling" if baby else "ocular_spider"
		var art: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/characters/ocular/ironwood_" + species + ".json"))
		var box: Dictionary = art.animated_bounds_m
		var extent := Vector2(maxf(absf(box.min[0]), absf(box.max[0])), maxf(absf(box.min[2]), absf(box.max[2])))
		var bounds := Vector2(extent.length() + 0.04, float(box.max[1]) + 0.04)
		_add(id, "Ocular spiderling" if baby else ("Ocular spider • white egg sac" if carrier else "Ocular spider"),
			"Ocular", "demons", "Agile leaping young; no further brood." if baby else
			("Medium threat: tracking corrosive gaze, petrifying flash, leap, skewer and poison bite." +
			(" Sac bursts into 20–50 spiderlings on death." if carrier else "")),
			MINI, {"kind": "ocular", "species": species, "egg_sac": carrier}, bounds)



static func _tideborn() -> void:
	for row in [
		{"id": "anchor_brute", "title": "Anchor Brute", "desc": "Barnacle-crusted sea-giant dragging a massive iron anchor; overhead slams unleash lingering water-shockwaves.", "ranks": RANKED},
		{"id": "fin_stalker", "title": "Fin Stalker", "desc": "Fast pack rusher that skims half-submerged through black tidewater before lunging out of the surface.", "ranks": STANDARD},
		{"id": "reef_crab", "title": "Reef-Crab", "desc": "Armored skittering tide-crab that flanks in surround packs to pinch with bone claws; heavy chitinous carapace resists melee blows.", "ranks": RANKED},
		{"id": "abyssal_mortar", "title": "Abyssal Mortar", "desc": "Armored crustacean mortar that burrows to lob high-arcing acid globs and uproots to crawl closer when foes retreat.", "ranks": STANDARD},
		{"id": "sea_captain", "title": "Rotten Sea Captain", "desc": "Drowned Causeway boss emerging from the Sunken Treasure Hoard: Phantom Broadside, Naval-Mine Pinball, Harpoon-Chain Guillotine, and Maelstrom Turbine.", "ranks": BOSS_ONLY},
	]:
		var art: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/characters/tideborn/ironwood_" + str(row.id) + ".json"))
		var box: Dictionary = art.animated_bounds_m
		var extent := Vector2(maxf(absf(box.min[0]), absf(box.max[0])), maxf(absf(box.min[2]), absf(box.max[2])))
		var bounds := Vector2(minf(2.1, extent.length() + 0.04), minf(3.6, float(box.max[1]) + 0.04))
		_add(str(row.id), str(row.title), "Tideborn", "tideborn", str(row.desc), row.ranks,
			{"kind": "tideborn", "species": str(row.id)}, bounds)


static func _frostbound() -> void:
	for row in [
		{"id": "glacier_ram", "kind": "frostbound", "title": "Glacier Ram", "desc": "Frost-plated charger beast that locks its line and slide-charges across the ice; shatters monoliths on impact.", "ranks": RANKED},
		{"id": "shard_hound", "kind": "frostbound", "title": "Shard Hound", "desc": "Fast, brittle crystalline swarmer that shatters into a ring of slowing ice-spikes when killed.", "ranks": MINI},
		{"id": "rime_sapling", "kind": "frostbound", "title": "Rime Sapling", "desc": "Hollow-eyed miniature glacial tree elemental that lashes foes with twin ice whips at mid-range and swipes with left/right claws up close.", "ranks": RANKED},
		{"id": "frost_valkyrie", "kind": "flying", "title": "Frost Valkyrie", "desc": "Hovering spear-thrower that pins glacial ice-lances into the floor, raising temporary destructible ice walls.", "ranks": RANKED},
		{"id": "glacier_sovereign", "kind": "frostbound", "title": "Glacier Sovereign", "desc": "Pale Gorge boss warlord: Ice-Lance Firing Squad, Avalanche Pinball, Black-Ice Ricochet, Chasm-Splitter, and Prism-Core Detonation.", "ranks": BOSS_ONLY},
	]:
		var art: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/characters/frostbound/ironwood_" + str(row.id) + ".json"))
		var box: Dictionary = art.animated_bounds_m
		var extent := Vector2(maxf(absf(box.min[0]), absf(box.max[0])), maxf(absf(box.min[2]), absf(box.max[2])))
		var bounds := Vector2(minf(2.1, extent.length() + 0.04), minf(3.6, float(box.max[1]) + 0.04))
		_add(str(row.id), str(row.title), "Frostbound", "frostbound", str(row.desc), row.ranks,
			{"kind": str(row.kind), "species": str(row.id)}, bounds)


static func _wildkin() -> void:
	for species: String in ["hollow_warden", "ossuary_stalker", "gallowsroot"]:
		var label: String = Watcher.WATCHER_PROFILES[species].display
		_add("wild_" + species, label + " (native)", "Wildkin", "watchers",
			"Forest rig • %s, %.2f m reach." % [Watcher.WATCHER_PROFILES[species].behaviour, Watcher.WATCHER_PROFILES[species].reach],
			RANKED, {"kind": "native", "species": species}, WOOD[species])
	_add("wild_wolf", "Briar wolf", "Wildkin", "watchers", "Four-footed pursuit and a lunging bite.", RANKED,
		{"kind": "native", "species": "wolf"}, Vector2(1.23, 1.22))
	for weapon: String in ["claw", "sword", "dagger", "bow"]:
		_add("wild_cinder_" + weapon, "Cinder devil • " + weapon, "Wildkin", "demons",
			"Native cinder rig; " + ("draws and looses arrows." if weapon == "bow" else "closes for a " + weapon + " strike."),
			RANKED, {"kind": "native", "species": "cinder_devil", "weapon": weapon}, Vector2(1.65, 2.30))


# configure(slot, depth, ...) rolls the kit from its own RNG, not an item override.
# Find real ctor seeds once, one representative of every main hand on every rung.
# This never consumes the session RNG and does not change the clone's armour roll.
static func _clone_slots(depth: int, kit: Array) -> Dictionary:
	var slots := {}
	var rng := RandomNumberGenerator.new()
	for slot in 1024:
		rng.seed = 9001 + slot * 7919 + depth * 131 # ranger_clone._roll_loadout
		var hand: String = kit[rng.randi_range(0, kit.size() - 1)]
		if not slots.has(hand):
			slots[hand] = slot
			if slots.size() == kit.size(): break
	return slots


static func _clones() -> void:
	const BOUNDS := Vector2(1.15, 2.12)
	for index in Clone.DEPTH_KIT.size():
		var depth := index + 1
		var kit: Array = Clone.DEPTH_KIT[index].main
		var slots := _clone_slots(depth, kit)
		for hand: String in kit:
			var ctor := {"kind": "clone", "species": "ranger_clone", "depth": depth, "slot": slots[hand], "main": hand, "ai_tier": -1}
			var piece: String = Items.ITEMS[hand].name
			# The first pit boss draws from rung two. Rank does not reroll the named kit.
			_add("clone_%d_%s" % [depth, hand], "Rung %d • %s" % [depth, piece], "Clones", "clones",
				"Depth kit %d; carries %s and fights at the session's AI tier." % [depth, piece],
				RANKED if depth > 1 else STANDARD, ctor, BOUNDS)
			if depth == 2 and hand == "sword_arming":
				for tier in Brain.TIERS.size():
					var p := Brain.profile(tier)
					_add("clone_brain_%d" % tier, "Duelist • " + str(p.name), "Clones", "clones",
						"Same arming sword; %.2f s reaction, %.2f s swing gap; %s." % [p.reaction, p.swing_gap,
							"item skill" if p.casts else "no casting"], RANKED, ctor.merged({"ai_tier": tier}, true), BOUNDS)


static func _blood() -> void:
	# The bake includes swept claws and the open jaw. Use its full envelope,
	# not the much smaller hurt cylinder, and keep up with new animation bakes.
	var art: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/characters/blood_spawn/blood_spawn.json"))
	var bounds: Array[Vector2] = []
	for form in FORMS.size():
		var box: Dictionary = art.forms[form].animated_bounds_m
		var x := maxf(absf(box.min[0]), absf(box.max[0]))
		var z := maxf(absf(box.min[2]), absf(box.max[2]))
		bounds.append(Vector2(Vector2(x, z).length() + 0.04, maxf(Brood.BASE_HEIGHT, box.max[1]) + 0.04))
	for form in FORMS.size():
		var title: String = FORMS[form]
		var key := "blood_" + title.to_lower()
		var base := {"kind": Brood.KIND, "species": key, "form": form, "fast": false,
			"volatile": false, "hatchling": false, "matriarch": false}
		for swift: bool in [false, true]:
			for fuse: bool in [false, true]:
				var id := key + ("_swift" if swift else "") + ("_volatile" if fuse else "")
				var label := ("Swift " if swift else "") + ("volatile " if fuse else "") + title
				_add(id, label.capitalize(), "Blood Spawn", "", ("Fast pursuit; " if swift else "Grounded pursuit; ") +
					("proximity fuse and rupture." if fuse else "jaw and nail strikes."), STANDARD,
					base.merged({"fast": swift, "volatile": fuse}, true), bounds[form])
		_add(key + "_hatchling", title + " hatchling", "Blood Spawn", "", "Miniature brood body; no fuse or litter.",
			MINI, base.merged({"hatchling": true}, true), bounds[form] * Brood.MINI_SIZE)
	_add("maw_matriarch", "Maw Matriarch", "Blood Spawn", "", "Giant Gullet; opens its jaws to deliver a litter of ten.",
		MATRIARCH, {"kind": Brood.KIND, "species": "maw_matriarch", "form": 0, "fast": true,
			"volatile": false, "hatchling": false, "matriarch": true}, bounds[0] * Brood.MAW_SIZE)
