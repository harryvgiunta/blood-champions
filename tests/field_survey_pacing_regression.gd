extends SceneTree
## CPU attribution of the *opening* survey (not a second survey through the
## colliders it just mounted). Use the same portal route/seed as stage_transition_pacing.
## The selected floor must finish activation before its opening survey is timed.
const Field = preload("res://scripts/roguelite/field_relics.gd")
const Posts = preload("res://scripts/roguelite/relic_posts.gd")
const Props = preload("res://scripts/roguelite/roguelite_props.gd")
const Body = preload("res://scripts/warband/warband_body.gd")
const MobSenses = preload("res://scripts/mob_senses.gd")
const SEED := 982451653
const RUN_SEED := 567321788
const FRAME_US := 16667

class TimedSurvey extends Posts.Survey:
	var service_us := 0

	func reserve_services(director, entry: Vector3) -> void:
		var start := Time.get_ticks_usec()
		super.reserve_services(director, entry)
		service_us += Time.get_ticks_usec() - start

class TimedField extends Field:
	var samples := {}

	func _physics_process(delta: float) -> void:
		if not is_instance_valid(director.stage) or not director.stage.is_chamber() or Engine.get_physics_frames() < _survey_frame:
			super._physics_process(delta)
			return
		# Same scheduled host deal, split at the three synchronous boundaries.
		assert(not _closed and _same_floor() and _combat_floor() and director.wave_active)
		set_physics_process(false)
		var survey := TimedSurvey.new()
		var start := Time.get_ticks_usec()
		var prepared := survey.prepare(director, director.stage)
		var ready_at := Time.get_ticks_usec()
		assert(prepared)
		_survey = survey
		var posts := survey.layout(Posts.bonus_posts(director))
		var layout_at := Time.get_ticks_usec()
		var serial := 0
		var mount_us := 0
		for post in posts:
			serial += 1
			var mount_at := Time.get_ticks_usec()
			var body := _mount(serial, post.kind, post.at)
			mount_us += Time.get_ticks_usec() - mount_at
			body.struck.connect(_on_hit)
			director._broadcast(_receipt("spawn", body))
		var end := Time.get_ticks_usec()
		var sample := {"seed": director.run_seed, "level": director.level,
			"layout": director.stage.arena_layout.id, "prepare_us": ready_at - start,
			"reserve_services_us": survey.service_us, "layout_us": layout_at - ready_at,
			"mount_us": mount_us, "total_us": end - start,
			"posts": posts.size(), "lanes": survey.lanes, "layout_seed": survey.layout_seed}
		samples[director.level] = sample
		print("FIELD_SURVEY ", JSON.stringify(sample))

var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		push_error(why)

func settle() -> void:
	for _tick in 150:
		await physics_frame

## Rendered run only. Query the renderer's spatial index, not the scene tree:
## the objects returned in front of this eye must be actual reserved meshes,
## even though none of their CharacterBody3Ds is in a physics space or group.
func witness_draw(director: RunDirector, seen: Dictionary) -> void:
	var job = director._work
	if not is_instance_valid(job) or director._primed.is_empty(): return
	var eye: Camera3D = job.get_camera_3d()
	if eye == null or eye.cull_mask != job.CROWD_LAYER: return
	var primitives: int = job.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
	if primitives == 0: return
	for lamp: Light3D in job.find_children("*", "Light3D", true, false):
		if lamp.is_visible_in_tree() and lamp.layers & eye.cull_mask:
			seen["lit"] = true
			break
	for id in RenderingServer.instances_cull_convex(eye.get_frustum(), job.world_3d.scenario):
		var piece := instance_from_id(id) as MeshInstance3D
		if piece == null: continue
		if piece.is_inside_tree():
			if piece.get_parent() == job:
				for body in director._collect_party():
					for original: MeshInstance3D in body.find_children("*", "MeshInstance3D", true, false):
						if original.mesh != piece.mesh or original.get_skin_reference() == null: continue
						var same := original.material_overlay == piece.material_overlay
						for s in piece.mesh.get_surface_count():
							same = same and piece.get_active_material(s) == original.get_active_material(s)
						if same and original.get_world_3d() == director.world.get_world_3d(): seen.party = true
			continue
		for row: Array in director._primed.values():
			var mob = row[0]
			if not mob.is_ancestor_of(piece): continue
			if piece.get_skin_reference() != null: seen.skin = true
			for surface in piece.get_surface_override_material_count():
				if piece.get_surface_override_material(surface) != null: seen.override = true
			if mob.has_method("has_weapon_visual") and mob.has_weapon_visual():
				for hand in mob._visual.rig.held_weapon_nodes():
					if hand == piece or hand.is_ancestor_of(piece): seen.weapon = true
			seen[id] = true


func ready(director: RunDirector, new_ground: bool = true) -> bool:
	var deadline := Time.get_ticks_msec() + 30000
	var source = director.stage
	var old_level := director.level
	var private_id := 0
	var raising_frames := 0
	var reserved := {}
	var submitted := {}
	var witness := witness_draw.bind(director, submitted)
	var rendered := DisplayServer.get_name() != "headless" and root.can_draw()
	if rendered: RenderingServer.frame_post_draw.connect(witness)
	while director.is_preparing() and Time.get_ticks_msec() < deadline:
		check(director.stage == source and director.level == old_level, "Pending gate already replaced the live field")
		var job = director._work
		if is_instance_valid(job) and is_instance_valid(job.stage):
			var staged: RogueliteStage = job.stage
			check(staged.get_world_3d() != director.world.get_world_3d() and
				(private_id == 0 or staged.get_instance_id() == private_id), "Preparation escaped its private world or rebuilt another stage")
			private_id = staged.get_instance_id()
			if job.phase == "Raising": raising_frames += 1
		for row: Array in director._primed.values():
			var mob: Node = row[0]
			reserved[mob.get_instance_id()] = true
			check(not mob.is_inside_tree() and not director._mobs.has(mob) and not director.world.guards.has(mob)
				and not get_nodes_in_group(MobSenses.GROUP).has(mob)
				and not PhysicsServer3D.body_get_space(mob.get_rid()).is_valid(),
				"An uncommitted encounter became visible to combat/physics")
		await process_frame
	if rendered: RenderingServer.frame_post_draw.disconnect(witness)
	check(not director.is_preparing(), "Gate preparation did not finish")
	if director.is_preparing(): return false
	if new_ground:
		check(raising_frames >= 2 and is_instance_valid(director.stage) and director.stage.get_instance_id() == private_id,
			"The stage must be built over frames, then the same instance moved to the live world")
		if director.biome_id in RunDirector.RUN_BIOMES and not director.shop_level:
			if rendered:
				check(submitted.has("skin"), "No private draw of a reserved skinned mesh before publication")
				check(submitted.has("override"), "No private draw of the dressed surface overrides")
				check(submitted.has("party"), "No private draw of the still-live party's actual skin and materials")
				check(submitted.has("lit"), "Private actor draws lost the actual stage lights")
				for lamp: Light3D in director.stage.find_children("*", "Light3D", true, false):
					check(lamp.layers == 1, "Muster-only lamp layer leaked onto the live stage")
				if director.biome_id == "wilderness":
					check(submitted.has("weapon"), "No dressed hand submitted before publication")
				print("MUSTER_DRAW ", director.biome_id, " meshes=", submitted.keys().filter(func(k): return k is int).size())
			check(not reserved.is_empty() and reserved.size() == director._spawn_done
				and reserved.size() + director._queue.size() == director._roster.size(),
				"The gate readies every opening body and preserves all later arrivals")
			if director.biome_id == "caves":
				check(not director._queue.is_empty(), "Ordinary cave gates hold reinforcements back")
			for mob in director._mobs:
				if not mob is RunDirector.BloodSpawn:
					check(reserved.has(mob.get_instance_id()), "A readied actor was rebuilt at publication")
	return is_instance_valid(director.stage)

## Inspect mounted supplies outside the timing span. A valid survey must
## stand on the actual floor and leave the reward/portal approaches clear.
func check_supplies(field: TimedField, director: RunDirector) -> void:
	var stage := director.stage as RogueliteStage
	var floors := stage.floor_bodies()
	var space := stage.get_world_3d().direct_space_state
	var kinds := {}
	var held: Array[Vector3] = []
	var fixture_ids: Array[int] = []
	var exclusions: Array[RID] = []
	for floor_body in floors:
		exclusions.append(floor_body.get_rid())
	for fixture in field._live.values():
		var at: Vector3 = fixture.global_position
		kinds[fixture.kind] = true
		fixture_ids.append(fixture.get_instance_id())
		var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.5, at - Vector3.UP * 0.5, 1)
		var hit := space.intersect_ray(ray)
		check(floors.has(hit.get("collider")) and absf(hit.position.y - at.y) < 0.08,
			"Relic has no physical floor support at " + str(at))
		for other in held:
			check(Vector2(at.x - other.x, at.z - other.z).length() >= Posts.WALK_GAP - 0.01,
				"Opening supplies overlap")
		held.append(at)
		var hull := CylinderShape3D.new()
		hull.radius = 1.65
		hull.height = 3.3
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = hull
		query.collision_mask = 1
		query.exclude = exclusions
		query.transform.origin = at + Vector3.UP * hull.height * 0.5
		check(space.intersect_shape(query, 1).is_empty(), "Relic intersects arena geometry")
		var hub: Vector2 = field._survey.hub
		var local_at := stage.to_local(at)
		var flat := Vector2(local_at.x, local_at.z)
		for slot in 3:
			var gate := stage.to_local(stage.gate_point(slot, director.GATE_FAN, director.GATE_REACH))
			var near := Geometry2D.get_closest_point_to_segment(flat, hub, Vector2(gate.x, gate.z))
			check(flat.distance_to(near) >= 4.5 - 0.01, "Relic blocks a portal approach")
	for kind in Posts.KINDS:
		check(kinds.has(kind), "Opening survey omitted " + kind)
	field.begin_floor()
	await physics_frame
	await physics_frame
	var repeated: Array[int] = []
	for fixture in field._live.values():
		repeated.append(fixture.get_instance_id())
	check(repeated == fixture_ids, "Duplicate floor opening redealt supplies")

func _run() -> void:
	for service in ["PlayerState", "Warband", "Roguelite"]:
		root.get_node(service).save_path = "user://relic_survey_%s.save" % service
	root.get_node("PlayerState").reset(false)
	root.get_node("Warband").reset_state()
	root.get_node("Roguelite").reset(false)
	var flow = root.get_node("GameFlow")
	flow.active = false
	flow.world_start = "town"
	Body.god_mode = true
	seed(SEED)
	var game = load("res://scenes/warband_world.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	var director: RunDirector = game.roguelite
	var hero: CharacterBody3D = game.controller.active_body()
	# Before there is a floor, equip the actual ledger with the timing hooks.
	director.field_relics.set_script(TimedField)
	director.field_relics.setup(director)
	var field := director.field_relics as TimedField
	hero.global_position = game.town.service_point("roguelite_portal") + Vector3.RIGHT * 2
	await settle()
	await process_frame
	seed(SEED)
	var accepted := director.request_start_run()
	check(accepted.get("ok", false) and director.is_preparing(), "Town request must begin preparation")
	var pending = director._work
	director.request_start_run() # Double press must neither reroll nor restart the floor.
	check(director._work == pending, "Duplicate press restarted preparation")
	if not await ready(director):
		quit(1)
		return
	check(director.run_seed == RUN_SEED and director.level == 1 and not director._roster.is_empty(),
		"Duplicate press changed the opening roll")
	# Start at the final forest floor (Floor 5); the next two real paid gates exercise
	# both a branching biome handoff and a fresh layout within the chosen act.
	check(director.admin_goto_level(RunDirector.BOSS_EVERY).get("ok", false), "Could not reach the forest boundary")
	var chosen_next_biome := ""
	for level in [RunDirector.BOSS_EVERY + 1, RunDirector.BOSS_EVERY + 2]:
		await settle()
		director._free_mobs()
		director.queue_clear()
		director.wave_active = false
		director.level_cleared = true
		director._reveal_gates_if_ready()
		var serial := -1
		for prop: Node3D in director._props:
			var payload := Props.payload_of(prop)
			if Props.prop_kind(prop) == "portal" \
					and not bool(payload.get("market", false)) \
					and not bool(payload.get("optional", false)):
				if chosen_next_biome.is_empty() or str(payload.get("biome", "")) == chosen_next_biome:
					chosen_next_biome = str(payload.get("biome", ""))
					serial = int(prop.get_meta("serial"))
					hero.global_position = prop.global_position + Vector3.RIGHT * 1.5
					break
		check(serial >= 0, "Missing next biome gate")
		if serial < 0: break
		await settle()
		await process_frame
		var old_stage_id: int = director.stage.get_instance_id()
		var previous_relics: Array[int] = []
		for fixture in field._live.values():
			previous_relics.append(fixture.get_instance_id())
		director._take_portal(serial, hero)
		if level == 11:
			check(director.is_preparing(), "Taking another biome needs a preparation")
			# Competing press in the same input batch: the chosen contract wins.
			for prop: Node3D in director._props:
				if Props.prop_kind(prop) == "portal" and int(prop.get_meta("serial")) != serial:
					director._take_portal(int(prop.get_meta("serial")), hero)
					break
		if not await ready(director): break
		await settle()
		check(director.stage.get_instance_id() != old_stage_id, "Portal retained the previous arena")
		for id in previous_relics:
			check(not is_instance_id_valid(id), "Previous floor supply survived the portal")
		var sample: Dictionary = field.samples.get(level, {})
		check(sample.get("seed") == RUN_SEED and sample.get("layout") == director.stage.arena_layout.id, "Survey ran on the wrong floor")
		check(sample.get("total_us", FRAME_US) < FRAME_US,
			"Opening relic survey alone consumed a full physics frame")
		await check_supplies(field, director)
	# Retire an in-flight arena build, then start a different run without
	# granting the old continuation a frame. It must never reclaim the lift.
	if not failures:
		director._free_mobs()
		director.queue_clear()
		director.wave_active = false
		director.level_cleared = true
		director._reveal_gates_if_ready()
		for prop: Node3D in director._props:
			var payload := Props.payload_of(prop)
			if Props.prop_kind(prop) == "portal" and payload.get("biome") == "caves" \
					and not bool(payload.get("market", false)):
				hero.global_position = prop.global_position + Vector3.BACK
				director.handle_request(1, {"t": "use", "serial": prop.get_meta("serial")})
				break
		check(director.is_preparing(), "Missing abandoned arena preparation")
		var until := Time.get_ticks_msec() + 10000
		while director.is_preparing() and not is_instance_valid(director._work.stage) and Time.get_ticks_msec() < until:
			await process_frame
		var abandoned := 0
		if director.is_preparing() and is_instance_valid(director._work.stage):
			abandoned = director._work.stage.get_instance_id()
		check(abandoned != 0, "Did not catch the private arena before activation")
		director.admin_goto_town()
		check(not director.is_preparing() and not director.run_active, "Town left a live gate")
		seed(SEED + 1)
		check(director.request_start_run().get("ok", false), "Could not start the replacement run")
		if await ready(director):
			await settle()
			check(abandoned != 0 and not is_instance_id_valid(abandoned), "Abandoned private ground survived cancellation")
			check(is_instance_valid(director.stage) and director.level == 1 and director.run_seed != RUN_SEED
				and director.stage.biome_id == "wilderness" and director.stage.seed_value == director.run_seed,
				"Abandoned gate committed over the replacement run")
	# Cancel while meshes are actually borrowed, not just during a disk read.
	# The normal door release retires the detached nodes before its viewport.
	if failures == 0 and DisplayServer.get_name() != "headless" and root.can_draw():
		director.admin_goto_town()
		seed(SEED)
		director.request_start_run()
		var submitted := {}
		var until := Time.get_ticks_msec() + 10000
		while director.is_preparing() and submitted.is_empty() and Time.get_ticks_msec() < until:
			await RenderingServer.frame_post_draw
			witness_draw(director, submitted)
		check(not submitted.is_empty(), "Did not catch an in-flight muster draw to cancel")
		director.admin_goto_town()
		await process_frame
		await process_frame
		for id in submitted:
			if id is int: check(not is_instance_id_valid(id), "A borrowed mesh survived its cancelled actor")
		check(not director.is_preparing() and not director.run_active, "Cancelled muster published its wave")
	game.queue_free()
	await process_frame
	await root.get_node("Audio").finish_playback()
	print("FIELD_SURVEY_PACING_REGRESSION failures=", failures)
	quit(int(failures != 0))
