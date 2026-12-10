extends SceneTree
## Imported mesh, production presentation, receipt ordering and horde lifetime gate.
## Set IRONWOOD_ENEMY_VFX_PROOF and IRONWOOD_ENEMY_VFX_BIOME (wilderness/cave)
## on a display to capture the same effects on the actual shipped arena surfaces.
const Fx = preload("res://scripts/vfx/mesh_vfx.gd")
const Stock = preload("res://scripts/vfx/mesh_vfx_materials.gd")
const Palette = preload("res://scripts/vfx/vfx_palette.gd")
const Sign = preload("res://scripts/vfx/enemy_ability_vfx.gd")
const Fire = preload("res://scripts/warband/demon_fire.gd")
const Infernal = preload("res://scripts/vfx/schools/infernal_rites.gd")
const Mirror = preload("res://scripts/roguelite/infernal_mirror.gd")
const Conductor = preload("res://scripts/roguelite/elites/elite_conductor.gd")
const Clone = preload("res://scripts/ranger_clone.gd")
const Bolt = preload("res://scripts/spell_projectile.gd")
const Arrow = preload("res://scripts/arrow.gd")
const SpawnFx = preload("res://scripts/roguelite/blood_spawn_fx.gd")
const Wildkin = preload("res://scripts/roguelite/bestiary_wildkin.gd")
const Rules = preload("res://scripts/ability_rules.gd")
const State = preload("res://scripts/player_state.gd")
const Session = preload("res://scripts/warband/warband_session.gd")
const Abilities = preload("res://scripts/warband/warband_abilities.gd")
const Arena = preload("res://scripts/roguelite/arena_layout.gd")
const ARMOR := {"head": 0, "chest": 0, "hands": 0, "legs": 0, "feet": 0}
const DT := 1.0 / 60.0

class Floor extends Node3D:
	func floor_point(at: Vector2) -> Vector3: return Vector3(at.x, 0, at.y)

class FieldDirector extends Node:
	var stage: Node3D
	func rites_open() -> bool: return true
	func _standing_bodies() -> Array: return []

var world := Node3D.new()
var stage
var effects := Node3D.new()
var director := FieldDirector.new()
var clone: Clone
var eye: Camera3D
var origin := Vector3.ZERO
var target := Vector3(0, 0, -6)
var failures := 0
var checks := 0
var folder := ""
var rendered := false
var particle_completions := 0
var peak_emitters := 0
var peak_particles := 0
var frames_usec: Array[int] = []

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("ENEMY_VFX_FAIL " + message)

func frames(count: int) -> void:
	for _i in count: await physics_frame

func run() -> void:
	rendered = DisplayServer.get_name() != "headless"
	folder = OS.get_environment("IRONWOOD_ENEMY_VFX_PROOF")
	root.add_child(world)
	world.add_child(effects)
	world.add_child(director)
	if rendered and not folder.is_empty():
		DirAccess.make_dir_recursive_absolute(folder)
		root.size = Vector2i(960, 640)
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		stage = Arena.new()
		world.add_child(stage)
		var biome := OS.get_environment("IRONWOOD_ENEMY_VFX_BIOME")
		if biome.is_empty(): biome = "wilderness"
		await stage.build(biome, 0, 70291)
		var sky := WorldEnvironmentKit.new()
		sky.initial_place = "wilderness" if biome == "wilderness" else ""
		world.add_child(sky)
		if biome != "wilderness": sky.indoors(stage.environment)
		origin = stage.foot(Vector2(0, 4)) - Vector3.UP * (Arena.CONTACT_LIFT - 0.01)
		target = stage.foot(Vector2(0, -2)) - Vector3.UP * (Arena.CONTACT_LIFT - 0.01)
		eye = Camera3D.new()
		eye.fov = 57.0
		world.add_child(eye)
		eye.position = origin + Vector3(9, 8, 10)
		eye.look_at(origin + Vector3(0, 0.7, -3))
		eye.current = true
	else:
		stage = Floor.new()
		world.add_child(stage)
		var floor_body := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(100, 1, 100)
		shape.shape = box
		shape.position.y = -0.5
		floor_body.add_child(shape)
		stage.add_child(floor_body)
	director.stage = stage
	clone = Clone.new()
	clone.auto_ai = false
	clone.position = origin
	world.add_child(clone)
	clone.set_physics_process(false)
	clone.rig.set_physics_process(false)
	await frames(2)
	mesh_stock()
	await envelope_edges()
	await infernal_phases()
	await elite_phases()
	await clone_phases()
	await brood_phases()
	await maneuver_phases()
	await receipt_edges()
	await lifecycle_soak()
	world.queue_free()
	await process_frame
	await process_frame
	check(get_node_count_in_group(Fx.EMITTERS) == 0, "world teardown leaves no hostile emitter")
	check(get_node_count_in_group(Fx.EFFECTS) == 0, "world teardown leaves no hostile effect root")
	await root.get_node("Audio").finish_playback()
	print("ENEMY_VFX_REGRESSION checks=%d failures=%d peak_emitters=%d peak_particles=%d gpu_finished=%d" % [checks, failures, peak_emitters, peak_particles, particle_completions])
	quit(1 if failures else 0)

func mesh_stock() -> void:
	for id: String in Stock.MESH_IDS:
		var stock := Stock.mesh(id)
		check(stock == Stock.mesh(id) and stock.get_surface_count() == 1, id + " shares one imported surface")
		var a := stock.surface_get_arrays(0)
		var points: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
		check(points.size() == uv.size() and points.size() > 0, id + " retains UVs on import")
		var index: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		var count := index.size() if not index.is_empty() else points.size()
		check(count / 3 <= 384, id + " remains inside the particle triangle budget")
		for i in range(0, count, 3):
			var x := index[i] if not index.is_empty() else i
			var y := index[i+1] if not index.is_empty() else i+1
			var z := index[i+2] if not index.is_empty() else i+2
			check(points[x].is_finite() and (points[y]-points[x]).cross(points[z]-points[x]).length() > 0.00000001
				and absf((uv[y]-uv[x]).cross(uv[z]-uv[x])) > 0.000000001, id + " has finite noncollapsed position/UV triangles")

func layers(node: Node, label: String) -> void:
	var emitters := node.find_children("*", "GPUParticles3D", true, false)
	check(not emitters.is_empty(), label + " has GPU accents")
	check(node.find_children("*", "CPUParticles3D", true, false).is_empty(), label + " contains no CPU particle fallback")
	for p: GPUParticles3D in emitters:
		check(p.draw_pass_1 is ArrayMesh and p.process_material is ParticleProcessMaterial, label + " uses Blender mesh particles")
		check(p.process_material.scale_curve != null and p.process_material.color_ramp == null, label + " punches mesh size without whole-opacity fading")
		var ink := p.material_override as ShaderMaterial
		check(ink != null and ink.shader == Stock.VOLUME and ink.get_shader_parameter(&"particle_mode") == true, label + " erodes particle age through the shared volume shader")
		if p.one_shot:
			check(p.finished.is_connected(p.queue_free), label + " retires on GPU completion")
	for n in node.find_children("*", "GeometryInstance3D", true, false):
		var mesh: Mesh
		if n is MeshInstance3D: mesh = n.mesh
		elif n is MultiMeshInstance3D: mesh = n.multimesh.mesh
		if mesh != null: check(mesh is ArrayMesh, label + " contains no primitive spell mesh")
		var ink := n.material_override as ShaderMaterial
		if ink != null:
			check(ink.shader in [Stock.VOLUME, Stock.RING, Stock.TRAIL], label + " uses shared geometry shaders")
			check(ink.get_shader_parameter(&"noise_texture") == Stock.NOISE and float(ink.get_shader_parameter(&"hot_hdr")) >= 2.5, label + " retains noisy three-stop HDR contrast")

func envelope_edges() -> void:
	var cast := Fx.cast(effects, origin + Vector3.UP, Vector3.FORWARD, Palette.colour("fireball"))
	check(cast.flash != null and cast.core.mesh == Stock.mesh("muzzle_burst"), "cast opens with an authored star and thick core")
	Fx.seek(cast, 0.066)
	check(cast.flash == null and float((cast.core.material_override as ShaderMaterial).get_shader_parameter(&"scale_punch")) > 1.0, "star collapses by 65ms while core overshoots")
	var hit := Fx.impact(effects, target, Palette.colour("blood_spawn"), 2.0, Vector3.UP, true)
	Fx.seek(hit, 0.40)
	check(hit.flash == null and hit.lamp == null and hit.mark != null, "aged physical impact has no replayed flash or light and keeps its ground mark")
	check(float((hit.core.material_override as ShaderMaterial).get_shader_parameter(&"dissolve_progress")) > 0.5, "core erodes nonlinearly rather than alpha fading")
	var open_ray := Mirror.LockedRay.new()
	effects.add_child(open_ray)
	open_ray.global_position = origin + Vector3.UP
	open_ray.radius = 0.55
	open_ray.direction = Vector3.FORWARD
	open_ray.draw(8.0, false)
	check(open_ray.find_children("BeamContact", "MeshInstance3D", true, false).is_empty(), "open-air ray never invents a contact")
	var beam := open_ray.find_child("BeamCore", true, false) as MeshInstance3D
	check((beam.material_override as ShaderMaterial).get_shader_parameter(&"displacement_axes") == Vector3(1, 1, 0), "unit ray disables cap-axis churn before +Y rotation")
	var late_patch := Mirror._patch(effects, target, Fire.spell("ember_rain"), 3.0 + Fire.Patch.FADE * 0.5)
	var patch_core := late_patch.get_node("BurningVolume") as MeshInstance3D
	check(float((patch_core.material_override as ShaderMaterial).get_shader_parameter(&"dissolve_progress")) > 0.5, "late patch seeks the full burn and nonlinear erosion clocks once")
	await clear_effects()


func view(wide: bool) -> void:
	if eye == null: return
	eye.global_position = origin + (Vector3(9, 8, 10) if wide else Vector3(4, 3.6, 6.5))
	eye.look_at(origin + Vector3(0, 0.85, -3.5))

func clear_effects() -> void:
	Sign.cancel(clone.rig)
	# Remove carriers synchronously: a projectile must not get one more physics
	# tick and create its contact AFTER the next case's cleanup enumeration.
	for node in effects.get_children(): node.free()
	for node in stage.get_children():
		if node.is_in_group(Fx.EFFECTS): node.free()
	await process_frame

func capture(label: String) -> void:
	if not rendered or folder.is_empty(): return
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_jpg(folder.path_join(label + ".jpg"), 0.92) == OK, "captured " + label)

func infernal_phases() -> void:
	view(false)
	for id: String in Fire.SPELLS:
		var row := Fire.spell(id)
		var tell := Fire.telegraph(effects, origin + Vector3.UP * 1.2, row, origin, Vector3.FORWARD, target)
		layers(tell, id + " windup")
		await frames(10)
		await capture(id + "_windup")
		tell.queue_free()
		match str(row.shape):
			"projectile":
				var shot := Fire.launch(effects, origin + Vector3.UP * 1.2, target, row, func(at, data): Fire.blast(effects, at, data, null))
				layers(shot, id + " flight")
			"cone": Fire.breath(effects, origin, Vector3.FORWARD, row, null)
			"hazard": Fire.ember_rain(effects, target, row, Callable())
			"beam": Fire.ray(effects, clone, origin + Vector3.UP * 1.2, (target - origin - Vector3.UP * 1.2).normalized(), row)
		await frames(10)
		layers(effects, id + " active")
		await capture(id + "_active")
		await frames(30)
		await capture(id + "_impact")
		await clear_effects()

func elite_phases() -> void:
	view(true)
	for school in Conductor.SCHOOLS.values():
		for id: String in school.BOOK:
			var cast = school.new()
			cast.rite = id
			cast.origin = origin
			cast.target = target
			cast.facing = Vector3.FORWARD
			cast.authored_windup = school.BOOK[id].windup
			cast.duration = school.BOOK[id].duration
			cast.age = -cast.windup
			cast.director = director
			cast.caster = clone
			cast.mirror = true
			effects.add_child(cast)
			cast.sample(-cast.windup * 0.4)
			layers(cast, id + " windup")
			await frames(7)
			await capture(id + "_windup")
			cast.release(target)
			var sampled := 0.0
			for i in 36:
				sampled += DT
				cast.sample(sampled)
				await physics_frame
			layers(cast, id + " active")
			await capture(id + "_active")
			cast.sample(minf(cast.duration - 0.1, 1.1))
			await frames(5)
			await capture(id + "_impact")
			await clear_effects()

func clone_phases() -> void:
	view(false)
	var covered := 0
	for id: String in Rules.catalog_ids():
		var definition := Rules.by_id(id)
		var effect: Dictionary = definition.get("effect", {})
		var kind := str(effect.get("kind", ""))
		if kind not in Rules.AI_KINDS or effect.get("path_damage", false): continue
		covered += 1
		var item := str(definition.get("item", "sword_short"))
		var board := item.begins_with("shield")
		clone.rig.apply_loadout(State.build_loadout("sword_short" if board else item, item if board else "", ARMOR))
		clone.ability.active = true
		clone.ability.active_id = id
		clone.ability.active_definition = definition
		Sign.prepare(clone.rig, id, clone.ability)
		var clock := Sign.Ink._clock(clone.rig)
		if clock != null:
			for gather in clock.load_pieces: layers(gather, id + " windup")
		await frames(4)
		await capture("clone_" + id + "_windup")
		Sign.cancel(clone.rig)
		if kind == "projectile":
			Sign.release(effects, clone.rig, id, origin + Vector3.UP * 1.3, Vector3.FORWARD)
			var shot := Bolt.new()
			shot.performance_id = id
			shot.hostile_visuals = true
			shot.kind = str(effect.get("projectile", "fireball"))
			effects.add_child(shot)
			shot.launch(origin + Vector3.UP * 1.3, Vector3.FORWARD, 9.0, 0.0, [], 0, false, origin, 0.0, 0, true)
			layers(shot, id + " flight")
		elif kind in ["barrage", "volley", "piercing_shot"]:
			Sign.cue(effects, clone.rig, definition, str(definition.cues[0].cue), 0, Vector3.FORWARD, target)
			var arrow := Arrow.new()
			arrow.ability_id = id
			arrow.hostile_visuals = true
			arrow.authoritative_damage = false
			arrow.hit_mask = 0
			effects.add_child(arrow)
			arrow.launch(origin + Vector3.UP * 1.3, Vector3.FORWARD, 9.0, 0.0, [])
			layers(arrow._skill_core, id + " arrow flight")
		else:
			for i in definition.cues.size():
				Sign.cue(effects, clone.rig, definition, str(definition.cues[i].cue), i, Vector3.FORWARD, target)
		await frames(7)
		if rendered: layers(effects, id + " release/active")
		await capture("clone_" + id + "_active")
		Sign.impact(effects, id, target + Vector3.UP * 0.25, Vector3.UP, maxf(0.55, float(effect.get("radius", 0.55))))
		await frames(7)
		await capture("clone_" + id + "_impact")
		clone.ability.active = false
		await clear_effects()
	check(covered >= 39, "every clone-eligible catalog shape was exercised")
	print("ENEMY_VFX_CLONE_COVERAGE ", covered)

func brood_phases() -> void:
	var body := Node3D.new()
	effects.add_child(body)
	body.global_position = target
	var fuse := SpawnFx.warning(body, 3.4, 1.05)
	layers(fuse, "volatile fuse")
	await frames(9)
	await capture("blood_spawn_windup")
	SpawnFx.burst(effects, target, 3.4)
	body.queue_free()
	await frames(9)
	layers(effects, "volatile rupture")
	await capture("blood_spawn_impact")
	await clear_effects()
	var mother := Node3D.new()
	effects.add_child(mother)
	var birth := SpawnFx.birth(mother)
	birth.sample(origin + Vector3.UP * 0.8, Vector3.FORWARD, true, 0.5)
	layers(birth, "Matriarch gather")
	await frames(7)
	await capture("brood_birth_windup")
	birth.sample(origin + Vector3.UP * 0.8, Vector3.FORWARD, false, 0.7)
	for i in 3: SpawnFx.arrival(effects, origin + Vector3(i-1, 0, -1.6))
	await frames(7)
	await capture("brood_birth_active")
	mother.queue_free()
	await clear_effects()

func maneuver_phases() -> void:
	var cinder := Wildkin.new()
	cinder.configure({"species": "cinder_devil", "weapon": "claw"})
	cinder.position = origin
	effects.add_child(cinder)
	cinder.set_physics_process(false)
	cinder.set_process(false)
	for move: String in Wildkin.CINDER_MOVES:
		cinder.state = move
		cinder._present_maneuver()
		layers(cinder._maneuver_fx, move + " active")
		cinder.global_position += Vector3.FORWARD * 0.3
		cinder._process(DT)
		check(cinder._maneuver_wake.points.size() >= 2, move + " draws a continuous wake through confirmed positions")
		await frames(5)
		await capture("cinder_" + move.to_lower() + "_active")
		cinder.state = "CIRCLE"
		cinder._present_maneuver()
		await frames(2)
	cinder.queue_free()
	await clear_effects()

func receipt_edges() -> void:
	for id: String in Fire.SPELLS:
		var mirror := Mirror.new()
		var event := {"mob": "fixture", "cast": 1, "spell": id, "cue": "begin", "at": origin + Vector3.UP,
			"feet": origin, "forward": Vector3.FORWARD, "target": target}
		mirror.receive(effects, event)
		var count := effects.get_child_count()
		mirror.receive(effects, event)
		check(effects.get_child_count() == count, id + " duplicate begin does not stack effects")
		event.cue = "cancel"
		mirror.receive(effects, event)
		event.cue = "release"
		mirror.receive(effects, event)
		await process_frame
		check(effects.get_child_count() == 0, id + " cancellation tombstone rejects delayed release")
		event.cast = 2
		mirror.receive(effects, event, 30.0)
		check(effects.get_child_count() == 0, id + " expired release never rekindles")
		mirror.clear()
		await clear_effects()
	var spent := Fx.charge(effects, origin, Palette.colour("fireball"), 0.01)
	await frames(3)
	check(not is_instance_valid(spent), "a charge may expire before the conductor release tick")
	var successor := Fx.charge(effects, origin, Palette.colour("fireball"), 0.5)
	Fx.retire(spent)
	check(is_instance_valid(successor) and not successor.is_queued_for_deletion(), "retiring a spent charge cannot cancel its successor")
	await clear_effects()
	var zero := Fx.impact(effects, target, Color.CORAL, 1.0, Vector3.ZERO)
	check(zero.global_basis.is_equal_approx(Basis.IDENTITY), "inside-shape zero normal remains finite")
	var late := Infernal.release(effects, target, Vector3.UP, 1.0, 0.0, 1.0)
	await frames(16)
	check(not is_instance_valid(late), "aged impact keeps only its remaining tail")
	await clear_effects()
	var session := Session.new()
	world.add_child(session)
	session.world = effects
	var shaft_sequence := 100
	for id: String in ["barrage", "snap_shot", "rain_of_ash", "heron_flight", "triple_volley", "twin_nock", "piercing_shot", "skewer"]:
		shaft_sequence += 1
		session._apply_shaft({"seq": shaft_sequence, "beat": "launch", "id": id, "hostile": true,
			"index": 0, "at": origin + Vector3.UP, "velocity": Vector3.FORWARD * 6,
			"gravity": 1.0, "spiral": 0.0, "tick": 0})
		var shaft: Arrow = session._shaft_mirrors[shaft_sequence]
		check(shaft.hostile_visuals and not shaft.authoritative_damage, id + " mirror retains hostile art without authority")
		layers(shaft._skill_core, id + " mirrored shaft")
		session._apply_shaft({"seq": shaft_sequence, "beat": "end", "tick": 0})
		await process_frame
	var packet := {"seq": 7, "beat": "contact", "contact": 1, "hostile": true, "id": "barrage", "at": target, "normal": Vector3.UP, "tick": 0}
	session._apply_shaft(packet)
	var before := effects.get_child_count()
	session._apply_shaft(packet)
	check(effects.get_child_count() == before and before > 0, "hostile arrow contact receipt draws exactly once")
	session._apply_shaft({"seq": 8, "beat": "end", "tick": 0})
	check(effects.get_child_count() == before, "arrow expiry is not a contact")
	session.queue_free()
	await clear_effects()
	var abilities := Abilities.new()
	world.add_child(abilities)
	abilities.setup(effects, null)
	var sequence := 0
	for id: String in ["fireball", "bone_spear", "cinder_lance", "grave_bloom", "splinter_bolt", "orrery_seed"]:
		sequence += 1
		var envelope := {"player_id": -2, "seq": sequence, "id": id, "hostile": true,
			"beat": "flight", "at": origin + Vector3.UP, "velocity": Vector3.FORWARD * 6}
		abilities.apply_staff_fx(envelope)
		var bolt: Bolt = abilities._staff_mirrors[Vector2i(-2, sequence)]
		check(bolt.hostile_visuals and not bolt.authoritative_damage, id + " mirror retains hostile art without authority")
		layers(bolt, id + " mirrored staff flight")
		envelope.beat = "end"
		abilities.apply_staff_fx(envelope)
		await process_frame
	check(abilities._staff_mirrors.is_empty(), "all hostile staff mirror carriers retire")
	abilities.queue_free()
	await clear_effects()

func lifecycle_soak() -> void:
	var single := Fx.particles(effects, "diamond_ember", Color.CORAL,
		{"amount": 4, "life": 0.15, "one_shot": true})
	single.finished.connect(func(): particle_completions += 1)
	await frames(30)
	check(not is_instance_valid(single), "standalone one-shot emitter frees itself")
	if rendered: check(particle_completions == 1, "real GPU finished signal was observed")
	for wave in 24:
		for i in 6:
			Fx.impact(effects, origin + Vector3((i-3)*1.8, 0.15, -2-wave%3), Palette.colour("fireball"), 0.9)
		var emitters := get_nodes_in_group(Fx.EMITTERS)
		peak_emitters = maxi(peak_emitters, emitters.size())
		var slots := 0
		for p: GPUParticles3D in emitters: slots += p.amount
		peak_particles = maxi(peak_particles, slots)
		check(get_node_count_in_group(Fx.LAMPS) <= Fx.MAX_LIGHTS, "horde keeps the shared four-light cap")
		var start := Time.get_ticks_usec()
		await frames(6)
		if rendered: frames_usec.append((Time.get_ticks_usec() - start) / 6)
	await capture("horde_144_impacts")
	await frames(96)
	check(get_node_count_in_group(Fx.EMITTERS) == 0, "24 waves drain all emitters without clearing their owner")
	check(get_node_count_in_group(Fx.EFFECTS) == 0, "24 waves drain all transient roots")
	check(peak_particles <= 4096, "horde secondary density stays bounded")
	check(Fx._process_stock.size() <= 128 and Fx._spark_paints.size() <= 128, "particle resource caches remain bounded")
	if not frames_usec.is_empty():
		frames_usec.sort()
		print("ENEMY_VFX_RENDER_FRAME_USEC median=%d p95=%d" % [frames_usec[frames_usec.size()/2], frames_usec[floori(frames_usec.size()*0.95)]])
