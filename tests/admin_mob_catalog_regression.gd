extends SceneTree
## Short constructor census, complementary to the long motion/contact rehearsal.
## Go through the director, on walkable ground with a possessed body. A wrong
## shape/clip/kit/rite fails even if the admin label and count look right.
const Book = preload("res://scripts/roguelite/admin_mob_catalog.gd")
const Field = preload("res://tools/creature_rehearsal_field.gd")
const Watcher = preload("res://scripts/warband/cage_watcher.gd")
const Archer = preload("res://scripts/warband/watcher_archer.gd")
const Caster = preload("res://scripts/warband/watcher_caster.gd")
const Devil = preload("res://scripts/devil_mob.gd")
const Native = preload("res://scripts/roguelite/bestiary_wildkin.gd")
const Flying = preload("res://scripts/flying_mob.gd")
const Ocular = preload("res://scripts/ocular_mob.gd")
const Lich = preload("res://scripts/warband/the_lich.gd")
const Tideborn = preload("res://scripts/tideborn_mob.gd")
const SeaCaptain = preload("res://scripts/sea_captain_mob.gd")
const Frostbound = preload("res://scripts/frostbound_mob.gd")
const GlacierSovereign = preload("res://scripts/glacier_sovereign_mob.gd")
const FrostValkyrie = preload("res://scripts/frost_valkyrie.gd")
const Clone = preload("res://scripts/ranger_clone.gd")
const Blood = preload("res://scripts/roguelite/blood_spawn.gd")
const RankBody = preload("res://scripts/roguelite/elites/rank_body.gd")
const Items = preload("res://scripts/player_state.gd")
const Brain = preload("res://scripts/clone_ai.gd")
const Brood = preload("res://scripts/roguelite/blood_spawn_brood.gd")
const DevilSkin = preload("res://scripts/devil_mob_visual.gd")
const WatcherSkin = preload("res://scripts/warband/watcher_visual.gd")

var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("ADMIN_MOB_CATALOG_FAIL " + message)

# Safe to call immediately after constructing either a host or a replica. This
# checks *what* was built. Whether its attacks actually connect is rehearsed by
# tools/creature_rehearsal, not inferred from a bone existing on a mesh.
static func mismatch(spec: Dictionary, mob) -> String:
	if not is_instance_valid(mob) or not mob is CharacterBody3D or not mob.is_node_ready():
		return "no constructed physics body"
	if not mob.alive or mob.max_health <= 0 or not mob.has_method("take_damage"):
		return "not a live damage receiver"
	var s := RankBody.size(spec.rank == "boss") if spec.rank != "normal" else 1.0
	if spec.kind == "flying" and spec.rank != "normal": s = Flying.rank_size(spec.species, spec.rank == "boss")
	var collider: CollisionShape3D
	for child in mob.get_children():
		if child is CollisionShape3D:
			collider = child
			break
	if not collider or not collider.shape: return "missing body collider"
	if not (collider.shape is CapsuleShape3D or collider.shape is CylinderShape3D): return "unexpected collider shape"
	var height := float(collider.shape.get(&"height"))
	var radius := float(collider.shape.get(&"radius"))
	if height > float(spec.height) + 0.01 or radius > float(spec.radius) + 0.01:
		return "placement envelope smaller than constructed collider"
	if spec.kind == Brood.KIND:
		if not mob is Blood or mob.form != spec.form: return "wrong Blood Spawn form/constructor"
		if mob.volatile_body != spec.volatile or mob.fast != spec.fast: return "wrong pursuit/fuse"
		var size := Brood.MINI_SIZE if spec.hatchling else (Brood.MAW_SIZE if spec.matriarch else s)
		if not is_equal_approx(mob.body_size, size) or not is_equal_approx(radius, Blood.RADIUS * size):
			return "incorrect brood physique"
		if mob.hatchling != spec.hatchling or (mob._litter != null) != spec.matriarch: return "wrong brood lifecycle"
		var handle = mob._handle
		if not handle or not handle._store or not handle._form or handle._form != handle._store.forms.get(spec.form) or not handle._form.multimesh.mesh:
			return "no rendered VAT mesh for this form"
		if mob._stroke != Blood._strokes[spec.form] or mob._stroke.edge.size() < 2 or mob._damage <= 0.0:
			return "missing form's baked contact path"
		return ""
	if not collider.shape is CapsuleShape3D or not is_equal_approx(mob._rank_size, s): return "incorrect ranked capsule"
	if mob.find_children("*", "Skeleton3D", true, false).is_empty(): return "missing skinned rig"
	if spec.kind == "clone":
		if not mob is Clone or mob.depth != spec.depth or mob._main_item != spec.main: return "incorrect seeded depth kit"
		var kit := Items.build_enemy_loadout(spec.main, "", {})
		if mob.rig.weapon != kit.weapon or mob._issued_staff != kit.staff: return "main hand was not fitted"
		var kind: String = Items.ITEMS[spec.main].kind
		if int(mob.rig.get(kind + "_index")) != int(Items.ITEMS[spec.main].index): return "wrong equipped item index"
		if spec.ai_tier >= 0 and (mob.ai_tier != spec.ai_tier or mob._ai != Brain.profile(spec.ai_tier)):
			return "incorrect dueling clocks"
		if not mob._ai.casts and not mob.ability_id.is_empty(): return "noncaster tier received a skill"
		return ""
	if not mob is Devil or mob.mob_id != spec.species: return "incorrect species constructor"
	var stationary_turret: bool = spec.species == "abyssal_mortar"
	if mob.profile.reach <= 0 or (not stationary_turret and mob.profile.run_speed <= 0) or mob._strike_damage() <= 0:
		return "missing attack or chase profile"
	if spec.kind == "flying":
		if not mob is Flying or mob.motion_mode != CharacterBody3D.MOTION_MODE_FLOATING: return "wrong flying controller"
		if spec.species == "frost_valkyrie" and not mob is FrostValkyrie: return "wrong frost valkyrie controller"
		if not mob._visual._player.has_animation(mob._visual._data.attack): return "missing authored flight cast"
		if not mob.scale.is_equal_approx(Vector3.ONE): return "scaled flight physics root"
		return ""
	if spec.kind == "tideborn":
		if not (mob is Tideborn or mob is SeaCaptain) or not is_instance_valid(mob._visual): return "wrong tideborn controller or visual"
		if not is_instance_valid(mob._visual._instance) or mob._visual._instance.scene_file_path != mob._visual._scenes()[spec.species]:
			return "wrong tideborn GLB"
		if not mob._visual._player.has_animation(mob._visual._data.attack): return "missing tideborn attack track"
		if not mob.scale.is_equal_approx(Vector3.ONE): return "scaled tideborn physics root"
		return ""
	if spec.kind == "frostbound":
		if not (mob is Frostbound or mob is GlacierSovereign) or not is_instance_valid(mob._visual): return "wrong frostbound controller or visual"
		if not is_instance_valid(mob._visual._instance) or mob._visual._instance.scene_file_path != mob._visual._scenes()[spec.species]:
			return "wrong frostbound GLB"
		if not mob._visual._player.has_animation(mob._visual._data.attack): return "missing frostbound attack track"
		if not mob.scale.is_equal_approx(Vector3.ONE): return "scaled frostbound physics root"
		return ""
	if spec.kind == "ocular":
		if not mob is Ocular or mob.egg_sac != spec.get("egg_sac", false): return "wrong ocular species or sac variant"
		if not mob.scale.is_equal_approx(Vector3.ONE): return "scaled ocular physics root"
		return ""
	if spec.kind == "lich":
		if not mob is Lich or not is_instance_valid(mob._visual): return "wrong lich controller or visual"
		if not is_instance_valid(mob._visual.rig) or not is_instance_valid(mob._visual.rig.scepter_node): return "missing lich Soul Crook"
		if not mob.scale.is_equal_approx(Vector3.ONE): return "scaled lich physics root"
		return ""
	if spec.kind == "native" or spec.kind == "devil":
		var visual = mob._visual
		if not is_instance_valid(visual): return "missing creature presenter"
		if spec.kind == "native":
			if not mob is Native: return "native ordered, fitted watcher delivered"
			if spec.species == "cinder_devil":
				if mob.weapon != spec.weapon or mob.held_weapon_id() != Native.CINDER_ARMS[spec.weapon][0]: return "wrong cinder arm"
				if not is_equal_approx(mob.profile.reach, float(Native.CINDER_ARMS[spec.weapon][2]) * s): return "wrong cinder attack reach"
		elif mob.get_script() != Devil or mob.profile.behaviour != Devil.PROFILES[spec.species].behaviour:
			return "wrong devil brain"
		if spec.kind == "devil" and DevilSkin.SPECIES.has(spec.species):
			if not visual._fitted or visual._rig.body_skin.path != DevilSkin.SPECIES[spec.species].skin:
				return "wrong fitted devil skin"
		else:
			if not is_instance_valid(visual._instance) or visual._instance.scene_file_path != visual._scenes()[spec.species]:
				return "wrong native GLB"
			if not visual._player.has_animation(visual._data.attack): return "missing native attack track"
		return ""
	if not mob is Watcher or mob._visual.rig.body_skin.path != WatcherSkin.SPECIES[spec.species].skin: return "wrong watcher skin"
	if not mob.has_weapon_visual(): return "missing watcher weapon"
	var spells: Array = [] if spec.get("spell", "").is_empty() else [spec.spell]
	if mob.fire_spells() != spells: return "wrong fire kit"
	match spec.kind:
		"watcher":
			var variant: Dictionary = Watcher.table_for(spec.species)[spec.variant_index]
			if mob.get_script() != Watcher or mob.variant_signature() != Watcher.signature_of(variant): return "wrong fixed watcher variant"
			if mob.weapon_item != spec.arm or mob.swing_pool().is_empty(): return "missing selected melee exchange"
		"archer":
			if not mob is Archer or mob.weapon_item != Archer.BOW_ITEM or mob.shot_damage <= 0: return "missing shooting kit"
		"caster":
			if not mob is Caster or mob.caster_spell() != spec.spell or mob.swing_pool().is_empty(): return "missing caster's club or rite"
		_: return "unrecognized constructor"
	return ""

func run() -> void:
	var warband = root.get_node("Warband")
	warband.reset_state()
	var field := Field.new()
	field.player_id = warband.ensure_host_player()
	root.add_child(field)
	current_scene = field
	await physics_frame
	await physics_frame
	var ids := {}
	for row: Dictionary in field.roguelite.admin_mob_catalog():
		check(not ids.has(row.id), "duplicate " + str(row.id))
		ids[row.id] = true
		for rank: String in row.ranks:
			var spec := Book.spec_for(row.id, rank)
			var key := "%s/%s" % [row.id, rank]
			check(spec.get("rank") == rank and spec.get("group") == row.group, key + " did not resolve")
			var receipt: Dictionary = field.roguelite.admin_spawn_mob(row.id, rank, 1)
			var names: Array = receipt.get("names", [])
			var found = field.subject(names[0]) if names.size() == 1 else null
			var reason := mismatch(spec, found) if receipt.get("ok", false) else str(receipt.get("message", "refused"))
			check(reason.is_empty(), key + ": " + reason)
			field.roguelite.admin_clear_spawned()
			await process_frame
			await physics_frame
	# Missing entries may never be silently excused by iterating the reduced list.
	for species: String in Watcher.SPECIES_IDS:
		for v: Dictionary in Watcher.table_for(species): check(ids.has("watcher_" + str(v.name).to_lower().replace(" ", "_")), v.name)
		for prefix in ["archer_", "rite_archer_", "caster_"]: check(ids.has(prefix + species), prefix + species)
	for species: String in Devil.PROFILES: check(ids.has("devil_" + species), species)
	for species in ["wolf", "hollow_warden", "ossuary_stalker", "gallowsroot"]: check(ids.has("wild_" + species), species)
	for species in ["cursed_grimoire", "screech_bat"]: check(ids.has(species), species)
	for id in ["ocular_spider", "ocular_spider_sac", "ocular_spiderling"]: check(ids.has(id), id)
	for arm: String in Native.CINDER_ARMS: check(ids.has("wild_cinder_" + arm), arm)
	for i in Clone.DEPTH_KIT.size():
		for main: String in Clone.DEPTH_KIT[i].main: check(ids.has("clone_%d_%s" % [i + 1, main]), main)
	for i in Brain.TIERS.size(): check(ids.has("clone_brain_%d" % i), "brain %d" % i)
	for form in ["gullet", "hook", "strider", "crown"]:
		for suffix in ["", "_swift", "_volatile", "_swift_volatile", "_hatchling"]: check(ids.has("blood_" + form + suffix), form + suffix)
	check(ids.has("maw_matriarch"), "missing adult")
	check(ids.has("the_lich"), "missing the_lich")
	for id in ["anchor_brute", "fin_stalker", "reef_crab", "abyssal_mortar", "sea_captain", "glacier_ram", "shard_hound", "rime_sapling", "frost_valkyrie", "glacier_sovereign"]:
		check(ids.has(id), "missing new biome mob: " + id)
	check(Book.spec_for("wild_wolf", "ELITE").is_empty() and Book.spec_for("../wolf", "normal").is_empty(), "unknown rank/path allowed")
	check(Book.spec_for("blood_crown_hatchling", "boss").is_empty() and Book.spec_for("wild_cinder_staff", "normal").is_empty(), "invalid lifecycle/role")
	var copy := Book.rows()
	copy[0].ranks.clear()
	var wolf := Book.spec_for("wild_wolf", "elite")
	wolf.species = "invalid"
	check(not Book.rows()[0].ranks.is_empty() and Book.spec_for("wild_wolf", "elite").species == "wolf", "caller changed allowlist")
	field.queue_free()
	await process_frame
	print("ADMIN_MOB_CATALOG_REGRESSION rows=", ids.size(), " checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)
