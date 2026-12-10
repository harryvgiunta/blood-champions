extends SceneTree
## Every ability's art and every proc's consequence.
##
## Two contracts, both player-visible and both cheap to break silently:
##
##   * **One icon per skill.** The bar draws `AbilityRules.icon_texture`, which
##     answers null for a row with no file, and the tile then falls back to an
##     acronym. A shipped skill therefore cannot be allowed to point at a missing
##     file, and no two skills may share one: two different keys with the same
##     picture is a player pressing the wrong one. The two consumables are in the
##     table too - they are rows of the same bar.
##   * **One visual signature per skill, and one consequence per proc.** A cue
##     with no signature is a skill that plays a sound and nothing else; a proc
##     with no effect is a number that moves with no reason. This walks the real
##     catalog, calls the real entry points against a bare rig, and insists every
##     one of them draws something. It also lets the whole set of one-shots run
##     their clocks out and asserts they clean up, because a visual that never
##     frees is a leak the frame budget only finds later.
##
## The bands are deliberately loose: this asserts "there is art, it is unique, it
## arrives and it leaves", not a pixel layout. Art direction is judged by eye, in
## the game, not here.

const AbilityRules = preload("res://scripts/ability_rules.gd")
const Signatures = preload("res://scripts/ability_signatures.gd")
const ProcFx = preload("res://scripts/roguelite/proc_fx.gd")
const Fx = preload("res://scripts/vfx/mesh_vfx.gd")
const Aura = preload("res://scripts/roguelite/proc_aura.gd")
const Ink = preload("res://scripts/vfx/action_ink.gd")
const Stock = preload("res://scripts/vfx/mesh_vfx_materials.gd")
const MeshAbility = preload("res://scripts/vfx/mesh_ability_vfx.gd")
const ActionClock = preload("res://scripts/vfx/action_ink_clock.gd")

## The two automatic rows of the bar: consumables, not combat skills.
const CONSUMABLES := ["bandage", "healing_potion"]
## What the icon generator writes, and what the importer brings back.
const ICON_SIZE := Vector2i(256, 256)
## Long enough for the slowest one-shot here (the three-strike glow, the level
## pillar, an ash curtain) to finish and free itself. Nothing in this file may
## outlive this window.
const SETTLE_SECONDS := 4.0

var checks := 0
var failures := 0
var stage: Node3D
var rig: Node3D


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
		print("ABILITY_FX_FAIL  ", message)


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	stage = Node3D.new()
	root.add_child(stage)
	rig = Node3D.new()
	stage.add_child(rig)
	rig.global_position = Vector3(2.0, 0.0, 3.0)
	_check_icons()
	await _check_effect_lifecycle()
	_check_coverage()
	if DisplayServer.get_name() != "headless": await _booked_support()
	_check_signatures()
	_check_spell_compositions()
	_check_proc_effects()
	await _settle()
	check(stage.get_child_count() == 1,
		"every one-shot freed itself (the stage holds the rig and nothing else, got %d)"
		% stage.get_child_count())
	print("ABILITY_FX_REGRESSION checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)


# --- icons -----------------------------------------------------------------

func _check_icons() -> void:
	var seen := {}
	var count := 0
	for id in AbilityRules.catalog_ids():
		_check_icon(str(id), seen)
		count += 1
	for id in CONSUMABLES:
		_check_icon(str(id), seen)
		count += 1
	check(seen.size() == count, "every skill has its own icon (%d files for %d rows)"
		% [seen.size(), count])


func _check_icon(id: String, seen: Dictionary) -> void:
	var definition: Dictionary = AbilityRules.by_id(id)
	check(not definition.is_empty(), "%s is in the catalog" % id)
	var path := str(definition.get("icon", ""))
	check(not path.is_empty(), "%s authors an icon path" % id)
	if path.is_empty():
		return
	check(not seen.has(path), "%s has its own icon, not %s's (%s)"
		% [id, str(seen.get(path, "?")), path])
	seen[path] = id
	check(ResourceLoader.exists(path), "%s's icon exists: %s" % [id, path])
	var texture := AbilityRules.icon_texture(id)
	check(texture != null, "%s's icon loads as a texture" % id)
	if texture == null:
		return
	check(texture.get_size() == Vector2(ICON_SIZE),
		"%s's icon is %s, got %s" % [id, str(ICON_SIZE), str(texture.get_size())])


# --- owned field and receipt lifecycle --------------------------------------

func _check_effect_lifecycle() -> void:
	var owner := Node3D.new()
	stage.add_child(owner)
	owner.position = Vector3(13, 4, -9)
	var field := ProcFx.zone_field(owner, owner.global_position + Vector3.RIGHT, 2.0, 1.0, ProcFx.HEAL) as Aura
	field.set_process(false)
	field._process(0.6)
	var material := field._core.material_override as ShaderMaterial
	check(is_zero_approx(float(material.get_shader_parameter(&"dissolve_progress"))),
		"a standing field holds its volume before the owned expiry tail")
	field._process(0.2)
	var erosion := float(material.get_shader_parameter(&"dissolve_progress"))
	check(erosion > 0.5 and erosion < 1.0,
		"field expiry uses crisp nonlinear erosion, not whole-volume alpha")
	field._process(0.21)
	check(field.is_queued_for_deletion(), "a field retires at its actual duration")
	var cancelled := ProcFx.zone_field(owner, owner.global_position, 2.0, 10.0, ProcFx.HEAL)
	var handle: WeakRef = weakref(cancelled)
	owner.free()
	check(handle.get_ref() == null, "owner teardown frees persistent field and its emitters")
	var anticipation := ProcFx.bomb_charge(stage, Vector3.ZERO, 2.0, 0.1, ProcFx.BLOOD)
	var birth_count := get_node_count_in_group(Fx.EFFECTS)
	Fx.seek(anticipation, 0.11)
	check(anticipation.is_queued_for_deletion() and get_node_count_in_group(Fx.EFFECTS) == birth_count,
		"a spent bomb warning cannot invent a detonation")
	await process_frame


# --- coverage tables -------------------------------------------------------

## Each combat skill must have at least one beat. A skill with no cue is a skill
## the scene never dresses, which is exactly the silent gap this file exists for.
func _check_coverage() -> void:
	var duplicate := {}
	for id in Signatures.signature_ids():
		var key := str(id)
		check(not duplicate.has(key), "%s is signed once" % key)
		duplicate[key] = true
	check(Signatures.missing_signatures().is_empty(),
		"every catalog skill has a signature, missing %s"
		% str(Signatures.missing_signatures()))
	for id in AbilityRules.catalog_ids():
		var definition: Dictionary = AbilityRules.by_id(str(id))
		var cues: Array = definition.get("cues", [])
		check(not cues.is_empty(), "%s declares a beat" % str(id))
	for id in CONSUMABLES:
		check(Signatures.has_signature(str(id)), "%s has a beat" % str(id))


# --- signatures ------------------------------------------------------------

## Exercise every public cue without a simulation (a guest cannot be asked
## to run gameplay a second time). Server-only processes have no optical work.
func _check_signatures() -> void:
	var eye: Camera3D
	if DisplayServer.get_name() != "headless":
		eye = Camera3D.new()
		stage.add_child(eye)
		eye.look_at_from_position(rig.global_position + Vector3(4, 3, 4), rig.global_position + Vector3.UP)
		eye.make_current()
	for id in AbilityRules.catalog_ids():
		var definition: Dictionary = AbilityRules.by_id(str(id))
		var cues: Array = definition.get("cues", [])
		for index in cues.size():
			var beat: Dictionary = cues[index]
			var before := get_nodes_in_group(Ink.ACTIVE)
			var drew := Signatures.cue(stage, rig, definition,
				str(beat.get("cue", "")), index, Vector3.FORWARD,
				Vector3(0.0, 0.0, 6.0))
			check(drew, "%s's %s beat is signed" % [str(id), str(beat.get("cue", ""))])
			var folded := Signatures.folded_bow(definition, index)
			var legacy := Signatures.LEGACY_ACTIONS.has(str(id)) or Signatures.Staff.is_legacy_staff(str(id))
			check(folded or legacy or Ink.has_event(str(id), str(beat.cue), index),
				"%s has a performed %s:%d" % [id, beat.cue, index])
			for composition: Node3D in get_nodes_in_group(Ink.ACTIVE):
				if composition in before: continue
				check(not folded, "%s's same-tick shafts share one performed muzzle" % id)
				check(_has_action_surface(composition), "%s's %s beat contains drawable geometry" % [id, beat.cue])
	for id in CONSUMABLES:
		var kind := "bandage" if str(id) == "bandage" else "potion"
		var before := stage.get_child_count()
		check(Signatures.consume(stage, rig, kind),
			"%s draws its own completion beat" % str(id))
		check(stage.get_child_count() > before,
			"%s's completion beat creates art" % str(id))
	# A skill that is not a signature at all must be refused, not guessed at.
	check(not Signatures.cue(stage, rig, {"id": "not_a_skill"}, "arc", 0,
		Vector3.FORWARD), "an unknown id draws nothing")
	if eye != null: eye.free()


# A supported shield slam breaks terrain. In midair it has only its board,
# never a crater at the moving body's feet. Each receipt stays where booked.
func _booked_support() -> void:
	var eye := Camera3D.new()
	stage.add_child(eye)
	eye.look_at_from_position(rig.position + Vector3(3, 2, 2), rig.position)
	eye.make_current()
	var earth := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(6, 0.2, 6)
	collider.shape = box
	earth.add_child(collider)
	stage.add_child(earth)
	earth.rotation.z = 0.21
	var up := earth.basis.y
	earth.position = rig.position - up * 0.10
	await physics_frame
	await physics_frame
	var slam := AbilityRules.by_id("shield_slam")
	Signatures.cue(stage, rig, slam, "ring", 0, Vector3.FORWARD)
	var terrain: MeshInstance3D
	for impression: MeshInstance3D in get_nodes_in_group(Ink.ACTIVE):
		if impression.mesh != null and impression.mesh.resource_name == "shield_slam/ring@terrain": terrain = impression
	check(terrain != null, "The supported tower board dislodges earth")
	if terrain != null:
		var place := terrain.global_transform
		check(place.basis.y.normalized().dot(up) > 0.999, "The crater sits in the sloping receiving plane")
		rig.position.y += 2.0
		var n := get_node_count_in_group(Ink.ACTIVE)
		Signatures.cue(stage, rig, slam, "ring", 0, Vector3.FORWARD)
		check(get_node_count_in_group(Ink.ACTIVE) == n + 1 and terrain.global_transform == place,
			"A raised board carries its air without creating or moving earth in space")
		rig.position.y -= 2.0
	earth.free()
	eye.free()


## Compare rendered geometry over time, not pigment or a prescribed mesh count.
## A shared stock library is fine; two spells with the same performance are not.
func _check_spell_compositions() -> void:
	var host := Node3D.new()
	stage.add_child(host)
	host.position = Vector3(-8, 2, 4)
	host.rotation.y = 0.6
	var loads := {}
	var releases := {}
	var ids := ["fireball", "cinder_lance", "bone_spear", "splinter_bolt", "grave_bloom", "orrery_seed", "fire_ray",
		"focus", "energy_shield", "stone_skin", "ember_ward"]
	for id: String in ids:
		var clock := ActionClock.new()
		clock.attach(host, rig, id, null, Vector3.FORWARD, Ink.beat)
		clock.set_physics_process(false)
		MeshAbility.beat(host, rig, id, "load", Vector3.FORWARD, Vector3.INF, Vector3.INF, clock)
		var cues: Array = AbilityRules.by_id(id).get("cues", [])
		if float(cues[0].at) <= 0.0:
			check(clock.load_pieces.is_empty(), "%s releases immediately without inventing a wind-up" % id)
			clock.free()
			continue
		check(not clock.load_pieces.is_empty(), "%s gathers before its release" % id)
		if clock.load_pieces.is_empty():
			clock.free()
			continue
		var mount := clock.load_pieces.back() as Node3D
		var effect := mount.get("effect") as Node3D
		var first := _geometry_key(mount)
		Fx.seek(effect, float(effect.get("seconds")) * 0.35)
		var grown := _geometry_key(mount)
		check(first != grown, "%s gather moves its geometry, not only its colour" % id)
		var signature := first + grown
		check(not loads.has(signature), "%s does not gather as %s with another colour" % [id, loads.get(signature, "another spell")])
		loads[signature] = id
		var before := mount.global_position
		var move := Vector3(0.6, 0.2, -0.4)
		rig.position += move
		mount.call(&"_process", 0.0)
		check(mount.global_position.is_equal_approx(before + move), "%s gather follows the live socket" % id)
		rig.position -= move
		clock.release_load()
		check(not mount.is_visible_in_tree() and mount.is_queued_for_deletion(), "%s cancelled gather disappears immediately" % id)
		MeshAbility.beat(host, rig, id, "load", Vector3.FORWARD, Vector3.INF, Vector3.INF, clock)
		var recast := clock.load_pieces.back() as Node3D
		check(recast != mount and _has_surface(recast), "%s can gather again without reviving the interrupted cast" % id)
		clock.retire()
		check(not recast.is_visible_in_tree(), "%s clock teardown retires its new gather too" % id)
	for id: String in ids:
		var event := "ward" if id in ["focus", "energy_shield", "stone_skin", "ember_ward"] else ("beam" if id == "fire_ray" else "cast")
		MeshAbility.beat(host, rig, id, event, Vector3.FORWARD, Vector3.INF, Vector3.INF, null)
		var release := host.get_child(-1) as Node3D
		var first := _geometry_key(release)
		Fx.seek(release, 0.14)
		var grown := _geometry_key(release)
		check(first != grown, "%s release has geometric motion" % id)
		var signature := first + grown
		check(not releases.has(signature), "%s does not release as %s with another colour" % [id, releases.get(signature, "another spell")])
		releases[signature] = id
		Fx.seek(release, SETTLE_SECONDS)
		check(release.is_queued_for_deletion(), "%s reconstructed release retires after its optical lifetime" % id)
	# Same-spell overlap must not erode another caster's fresh release.
	MeshAbility.beat(host, rig, "fireball", "cast", Vector3.FORWARD, Vector3.INF, Vector3.INF, null)
	var older := host.get_child(-1) as Node3D
	MeshAbility.beat(host, rig, "fireball", "cast", Vector3.FORWARD, Vector3.INF, Vector3.INF, null)
	var fresh := host.get_child(-1) as Node3D
	var fresh_shape := _geometry_key(fresh)
	Fx.seek(older, 0.50)
	check(float(_first_paint(older).get_shader_parameter(&"dissolve_progress")) > 0.5
		and is_zero_approx(float(_first_paint(fresh).get_shader_parameter(&"dissolve_progress")))
		and fresh_shape == _geometry_key(fresh), "overlapping casts do not share mutable motion or erosion")
	# A booked body contact is not a detonation, for every physical spell.
	for id: String in ids.slice(0, 6):
		MeshAbility.contact(host, id, Vector3(1, 2, 3), Vector3.RIGHT, 1.8, true, false)
		var passing := host.get_child(-1) as Node3D
		MeshAbility.contact(host, id, Vector3(1, 2, 3), Vector3.RIGHT, 1.8, false, false)
		var terminal := host.get_child(-1) as Node3D
		Fx.seek(passing, 0.12)
		Fx.seek(terminal, 0.12)
		check(_geometry_key(passing) != _geometry_key(terminal), "%s pass does not impersonate its terminal impact" % id)
	# No support search may turn a wall or air receipt into a flower on the floor.
	var slope := Vector3(0.2, 1, 0.1).normalized()
	for sample: Dictionary in [
		{"normal": slope, "terrain": true, "support": true},
		{"normal": Vector3.RIGHT, "terrain": true, "support": false},
		{"normal": Vector3.UP, "terrain": false, "support": false}]:
		var at := Vector3(7, 4, -2)
		MeshAbility.contact(host, "grave_bloom", at, sample.normal, 2.0, false, sample.terrain)
		var flower := host.get_child(-1) as Node3D
		Fx.seek(flower, 0.2)
		check(flower.global_position.is_equal_approx(at) and flower.global_basis.y.dot(sample.normal) > 0.999,
			"Grave Bloom stays on its supplied receiving plane")
		check((flower.get("mark") != null) == bool(sample.support), "Grave Bloom adds tendrils only to supplied walkable support")
	host.free()


func _geometry_key(node: Node3D) -> String:
	var surfaces: Array[String] = []
	_geometry_rows(node, node.global_transform.affine_inverse(), surfaces)
	surfaces.sort()
	return str(surfaces)


func _geometry_rows(node: Node, inverse: Transform3D, surfaces: Array[String]) -> void:
	if node is MeshInstance3D and node.mesh != null and node.is_visible_in_tree():
		var pose: Transform3D = inverse * node.global_transform
		var step := Vector3.ONE * 0.001
		surfaces.append(str([node.mesh.get_instance_id(), pose.origin.snapped(step),
			pose.basis.x.snapped(step), pose.basis.y.snapped(step), pose.basis.z.snapped(step)]))
	for child in node.get_children(): _geometry_rows(child, inverse, surfaces)


func _first_paint(node: Node) -> ShaderMaterial:
	if node is MeshInstance3D: return node.material_override as ShaderMaterial
	for child in node.get_children():
		var paint := _first_paint(child)
		if paint != null: return paint
	return null


# --- proc effects ----------------------------------------------------------

## Every consequence the arena can roll, called once with a live parent. Each has
## to create art; `_settle` then insists they all leave. The calls are written out
## rather than driven from a table because these are static functions on a script
## resource, not methods of an object, and a table would only hide a missing one
## behind a string.
func _check_proc_effects() -> void:
	_expect("arc_blade", func() -> void:
		ProcFx.arc_blade(stage, Vector3.ZERO, Vector3.UP * 2.0, ProcFx.SPARK))
	_expect("nova_ring", func() -> void:
		ProcFx.nova_ring(stage, Vector3.ZERO, ProcFx.SPARK, 8))
	_expect("chain_web", func() -> void:
		ProcFx.chain_web(stage, Vector3.ZERO, [Vector3.ONE, Vector3.UP * 3.0],
			ProcFx.BLOOD))
	_expect("bomb_charge", func() -> void:
		ProcFx.bomb_charge(stage, Vector3.ZERO, 3.0, 0.2, ProcFx.BLOOD))
	_expect("blast_front", func() -> void:
		ProcFx.blast_front(stage, Vector3.ZERO, 2.0, ProcFx.SPARK))
	_expect("splash_gout", func() -> void:
		ProcFx.splash_gout(stage, Vector3.ZERO, 2.0, ProcFx.BLOOD))
	_expect("spike_ring", func() -> void:
		ProcFx.spike_ring(stage, Vector3.ZERO, 2.0, ProcFx.SPARK))
	_expect("shockwave_arc", func() -> void:
		ProcFx.shockwave_arc(stage, Vector3.ZERO, Vector3.FORWARD, ProcFx.SPARK))
	_expect("whirl_vortex", func() -> void:
		ProcFx.whirl_vortex(stage, Vector3.ZERO, 2.0, ProcFx.SPARK))
	_expect("zone_field", func() -> void:
		ProcFx.zone_field(stage, Vector3.ZERO, 2.0, 0.4, ProcFx.HEAL))
	_expect("heal_motes", func() -> void:
		ProcFx.heal_motes(stage, Vector3.UP, ProcFx.HEAL, 1.0))
	_expect("gold_glints", func() -> void:
		ProcFx.gold_glints(stage, Vector3.UP, ProcFx.GOLD, 1.0))
	_expect("bleed_drip", func() -> void:
		ProcFx.bleed_drip(stage, Vector3.ZERO, 0.4, ProcFx.BLOOD))
	_expect("wound_sear", func() -> void:
		ProcFx.wound_sear(stage, Vector3.ZERO, ProcFx.BLOOD))
	_expect("level_pillar", func() -> void:
		ProcFx.level_pillar(stage, Vector3.ZERO, ProcFx.GOLD))
	_expect("double_flash", func() -> void:
		ProcFx.double_flash(stage, Vector3.UP, ProcFx.SPARK))
	_expect("crit_star", func() -> void:
		ProcFx.crit_star(stage, Vector3.UP, ProcFx.SPARK))
	_expect("kill_pop", func() -> void:
		ProcFx.kill_pop(stage, Vector3.ZERO, ProcFx.SPARK, 1.0))
	# Public receipt helpers remain covered independently of the catalog.
	_expect("lightning", func() -> void:
		ProcFx.lightning(stage, Vector3.ZERO, Vector3.UP * 2.0))
	_expect("ring", func() -> void: ProcFx.ring(stage, Vector3.ZERO))
	_expect("flare", func() -> void: ProcFx.flare(stage, Vector3.UP))


## Run one effect and insist it left something behind to look at.
func _expect(name: String, effect: Callable) -> void:
	var before := stage.get_child_count()
	effect.call()
	check(stage.get_child_count() > before, "the %s proc draws art" % name)


## Let every one-shot run out. A tween that ends in `queue_free` only frees when
## the frame clock advances, so this is a real wait rather than a claim.
func _settle() -> void:
	await create_timer(SETTLE_SECONDS).timeout


func _has_action_surface(node: Node) -> bool:
	if node is MeshInstance3D and not node.is_queued_for_deletion():
		var surface := node as MeshInstance3D
		if surface.mesh != null and surface.mesh.get_surface_count() > 0 and surface.mesh.get_aabb().size.length_squared() > 0.0:
			return true
	for child in node.get_children():
		if _has_action_surface(child): return true
	return false


func _has_surface(node: Node) -> bool:
	if node is MeshInstance3D and node.is_in_group(&"mesh_vfx_surfaces") and node.is_visible_in_tree() and not node.is_queued_for_deletion():
		var surface := node as MeshInstance3D
		if surface.mesh != null and surface.mesh.get_surface_count() > 0 and surface.mesh.get_aabb().size.length_squared() > 0.0:
			var paint := surface.get_active_material(0) as ShaderMaterial
			if paint != null and paint.shader in [Stock.VOLUME, Stock.TRAIL, Stock.RING]: return true
	for child in node.get_children():
		if _has_surface(child): return true
	return false
