extends SceneTree
## Historical review fixture only. Actors, clocks, contact callbacks and VFX are
## loaded from the selected project, never copied from the current working tree.
## Launch through enemy_catalog.py for an isolated user:// and source hashes.
const DT := 1.0 / 60.0
const ARMOR := {"head": 0, "chest": 0, "hands": 0, "legs": 0, "feet": 0}

class Floor extends Node3D:
	func floor_point(at: Vector2) -> Vector3:
		return global_position + Vector3(at.x, 0.0, at.y)

# Implements the conductor's field contract, not a replacement rite or AI.
class FieldDirector extends Node:
	var stage: Node3D
	var bodies: Array = []
	var run_seed := 478
	var _floor_serial := 1
	var receipts: Array = []
	# Earlier packed conductors read the live-wave flags directly; newer
	# versions call rites_open(). Both describe this same active fixture.
	var run_active := true
	var wave_active := true
	var shop_level := false
	func is_client() -> bool: return false
	func rites_open() -> bool: return true
	func _standing_bodies() -> Array: return bodies
	func _nearest_body(_at: Vector3): return bodies[0]
	func _broadcast(packet: Dictionary) -> void:
		receipts.append(packet)

var field: Node3D
var stage: Floor
var director: FieldDirector
var target
var actor
var conductor
var eye: Camera3D
var label: Label
var out := ""
var frame_no := -1
var row: Dictionary = {}
var rows: Array = []
var cfg: Dictionary = {}
var running := false
var elapsed := 0.0
var last_state := ""
var error := ""
var legacy_native := false
var children: Array = []
var active_action := ""
var released_bow := false
var last_health := 0.0
var physics_ticks := 0
var defense_guard_started := false
var defense_attack_started := false
var defense_released := false
var defense_start := Vector3.ZERO

func _initialize() -> void:
	if not OS.get_environment("IRONWOOD_HISTORY_DISCOVER_OUT").is_empty():
		call_deferred("discover_source")
		return
	RenderingServer.frame_post_draw.connect(func(): frame_no += 1)
	call_deferred("run")

func event(kind: String, detail: Dictionary = {}) -> void:
	if row.is_empty(): return
	row.events.append({"kind": kind, "frame": frame_no + 1, "physics_tick": physics_ticks,
		"seconds": elapsed, "detail": detail})

func run() -> void:
	out = OS.get_environment("IRONWOOD_HISTORY_OUT")
	var sandbox := OS.get_environment("IRONWOOD_HISTORY_PROFILE_ROOT").replace("\\", "/").simplify_path()
	var user := OS.get_user_data_dir().replace("\\", "/").simplify_path()
	if DisplayServer.get_name() == "headless" or out.is_empty() or sandbox.is_empty() or not user.to_lower().begins_with(sandbox.to_lower() + "/"):
		push_error("Rendered isolated capture required; use enemy_catalog.py --capture")
		quit(2)
		return
	var catalog_path := OS.get_environment("IRONWOOD_HISTORY_CATALOG")
	var catalog = JSON.parse_string(FileAccess.get_file_as_string(catalog_path))
	if not catalog is Dictionary or not catalog.has("entries"):
		push_error("Missing enemy catalog: " + catalog_path)
		quit(2)
		return
	var wanted := OS.get_environment("IRONWOOD_HISTORY_IDS").split(",", false)
	var found := {}
	for entry: Dictionary in catalog.entries:
		if wanted.has(str(entry.key)):
			found[entry.key] = true
			await capture_case(entry)
	for key in wanted:
		if not found.has(key):
			rows.append({"catalog_key": key, "status": "unsupported", "error": "Catalog key not found"})
	var manifest := {"schema": 1, "source_profile": OS.get_environment("IRONWOOD_HISTORY_SOURCE"),
		"fps": 60, "frame_convention": "zero_based_drawn_frames_end_exclusive", "media_path": "enemy.avi",
		"source_manifest": "source.json", "cases": rows}
	var file := FileAccess.open(out.path_join("manifest.json"), FileAccess.WRITE)
	if file == null:
		push_error("Cannot write frame manifest")
		quit(2)
		return
	file.store_string(JSON.stringify(manifest, "\t"))
	file.close()
	var failed := false
	for result: Dictionary in rows:
		if result.status != "captured": failed = true
	var audio := root.get_node_or_null("Audio")
	if audio != null and audio.has_method("finish_playback"): await audio.finish_playback()
	print("ENEMY_HISTORY cases=", rows.size(), " failed=", failed)
	quit(1 if failed else 0)

func make_fixture(distance: float) -> void:
	field = Node3D.new()
	field.name = "EnemyHistoricalStudio"
	root.add_child(field)
	current_scene = field
	stage = Floor.new()
	stage.name = "RogueliteIsland"
	field.add_child(stage)
	var ground := StaticBody3D.new()
	ground.collision_layer = 1
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(70, 1, 70)
	collision.shape = box
	ground.position.y = -0.5
	ground.add_child(collision)
	stage.add_child(ground)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(70, 70)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.20, 0.23, 0.25)
	material.roughness = 0.95
	plane.material = material
	floor_mesh.mesh = plane
	stage.add_child(floor_mesh)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color(0.055, 0.07, 0.09)
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color(0.75, 0.81, 0.9)
	environment.environment.ambient_light_energy = 0.65
	field.add_child(environment)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, -25, 0)
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	field.add_child(sun)
	eye = Camera3D.new()
	eye.fov = 50.0
	field.add_child(eye)
	var wide := active_action == "elite" or active_action == "brood"
	var size := maxf(1.0, distance / 7.0)
	if wide: size = maxf(size, 1.65)
	eye.position = Vector3(6.8, 5.4, 7.5) * size + Vector3.FORWARD * distance * 0.4
	eye.look_at(Vector3(0, 0.9, -distance * 0.4))
	if active_action == "elite" and str(cfg.get("rite", "")) in ["sunspokes", "cinder_tempest"] and ResourceLoader.exists("res://scripts/roguelite/elites/elite_conductor.gd"):
		# Radial rites are centred on the caster, not halfway to the quarry.
		# Keep their complete native spokes/fronts in view instead of clipping
		# the near bank. This is camera framing, never a separate design version.
		var conductor_script = load("res://scripts/roguelite/elites/elite_conductor.gd")
		var school = conductor_script.school_for(str(cfg.rite))
		if school != null:
			eye.projection = Camera3D.PROJECTION_ORTHOGONAL
			eye.size = float(school.BOOK[str(cfg.rite)].range) * 2.0 + 4.0
			eye.position = Vector3(18, 20, 18)
			eye.look_at(Vector3.UP)
			row["view"] = "three_quarter_radial_full_extent"
	eye.current = true
	label = Label.new()
	label.position = Vector2(18, 14)
	label.add_theme_font_size_override("font_size", 18)
	field.add_child(label)
	var body_script = load("res://scripts/warband/warband_body.gd")
	target = body_script.new()
	target.slot = 0
	target.authoritative = true
	field.add_child(target)
	target.configure(1, "Historical target", Vector3(0, 0.02, -distance))
	target.max_health = 10000.0
	target.health = 10000.0
	target.set_physics_process(false)
	target.global_rotation.y = PI
	director = FieldDirector.new()
	director.stage = stage
	director.bodies = [target]
	field.add_child(director)

func construct(spec: Dictionary):
	legacy_native = false
	if active_action == "native_clip_preview": return make_native_preview(spec)
	var kind := str(spec.kind)
	var path := ""
	match kind:
		"blood_spawn": path = "res://scripts/roguelite/blood_spawn.gd"
		"native":
			path = "res://scripts/roguelite/bestiary_wildkin.gd"
			if not ResourceLoader.exists(path):
				if str(spec.species) in ["wolf", "cinder_devil"]:
					path = "res://scripts/enemy.gd"
					legacy_native = true
				else: path = "res://scripts/forest_mob.gd"
		"devil": path = "res://scripts/devil_mob.gd"
		"watcher": path = "res://scripts/warband/cage_watcher.gd"
		"archer": path = "res://scripts/warband/watcher_archer.gd"
		"caster": path = "res://scripts/warband/watcher_caster.gd"
		"clone": path = "res://scripts/ranger_clone.gd"
		"depth": path = "res://scripts/delve_devil.gd"
	if path.is_empty() or not ResourceLoader.exists(path):
		error = "Actor source unavailable: " + path
		return null
	var script = load(path)
	if script == null:
		error = "Actor source failed to load: " + path
		return null
	var body = script.new()
	body.name = "HistoricalEnemy478"
	body.position = Vector3(0, 0.025, 0)
	if kind == "blood_spawn":
		body.configure(spec, 1.0, 1.0, 1.0)
	elif legacy_native:
		body.kind = 0 if spec.species == "wolf" else 2
		body.devil_weapon = str(spec.get("weapon", "claw"))
	elif kind == "native" and body.has_method("configure"):
		body.configure(spec)
	elif kind not in ["clone", "depth"]:
		body.mob_id = str(spec.get("species", "hell_goat"))
		if has_property(body, "force_variant_index"):
			body.force_variant_index = int(spec.get("variant_index", 0))
	if spec.get("duelist", false) and has_property(body, "duelist"): body.duelist = true
	# The campaign safe ring is not part of this neutral fixture.
	if has_property(body, "safe_center"): body.safe_center = Vector3(10000, 0, 10000)
	field.add_child(body)
	body.set_physics_process(false)
	if kind == "depth":
		body.authoritative = true
		body.configure(0, str(spec.get("weapon", "claw")), int(spec.get("depth", 1)), str(spec.role))
		body.spawn_at(Vector3(0, 0.025, 0), Vector3.FORWARD)
		body.target = target
	if kind == "clone":
		body.configure(0, 5, true, "direct")
		body.auto_ai = false
		var items = load("res://scripts/player_state.gd")
		var main := str(spec.get("main", "sword_arming"))
		if active_action == "clone_ability":
			var rules = load("res://scripts/ability_rules.gd")
			var native_definition: Dictionary = rules.by_id(str(cfg.ability))
			if not str(native_definition.get("item", "")).is_empty(): main = str(native_definition.item)
		row["source_equipped_item"] = main
		var board := main.begins_with("shield")
		body.rig.apply_loadout(items.build_loadout("sword_short" if board else main, main if board else "", ARMOR))
		body._main_item = "sword_short" if board else main
		if has_property(body, "ability_id"): body.ability_id = ""
		if body.has_method("_tint_rig"): body._tint_rig()
	# Match the production director's post-ready placement. Clone/depth bodies
	# own spawn_at; frontier/watchers use global_position + home in _build_*.
	var foot := Vector3(0, 0.025, 0)
	if body.has_method("spawn_at"):
		body.spawn_at(foot, Vector3.FORWARD)
	else:
		body.global_position = foot
		if has_property(body, "home"): body.home = foot
		body.velocity = Vector3.ZERO
		body.global_basis = Basis.IDENTITY
	if body.has_method("set_anchor"): body.set_anchor(foot)
	if kind == "archer": body.stand_watch()
	if kind == "watcher" and spec.has("weapon") and body.has_method("arm"):
		body.arm(str(spec.weapon))
	if str(spec.get("rank", "normal")) != "normal" and kind != "blood_spawn" and body.has_method("apply_rank"):
		body.apply_rank(str(spec.rank) == "boss")
	if has_property(body, "targets"):
		body.targets.append(target)
	if body.has_method("hunt"): body.hunt(target)
	# Hunt/wake may re-enable processing; the fixture owns the single tick.
	body.set_physics_process(false)
	if has_property(body, "_rng"): body._rng.seed = 478
	if has_property(body, "_fight_rng"): body._fight_rng.seed = 478
	if body.has_signal("attacked"):
		body.attacked.connect(_attack)
	if body.has_signal("fire_stage"):
		body.fire_stage.connect(func(packet): event("fire_stage", packet))
	if body.has_signal("ruptured"):
		body.ruptured.connect(func(_body, at, radius): event("ruptured", {"at": at, "radius": radius}))
	if body.has_signal("hatchling_born"):
		body.hatchling_born.connect(_birth)
	if kind == "clone" and body.get("ability") != null:
		body.ability.activated.connect(func(id, _definition): event("ability_begin", {"id": id}))
		body.ability.cue.connect(func(id, cue, index): event("ability_cue", {"id": id, "cue": cue, "index": index}))
		body.ability.finished.connect(func(id): event("ability_finished", {"id": id}))
	row["actor_script"] = path
	row["adapter"] = "legacy_enemy_gd" if legacy_native else "production_controller"
	return body

func has_property(object: Object, key: String) -> bool:
	for property in object.get_property_list():
		if property.name == key: return true
	return false

func _attack(attacker, amount: float, victim) -> void:
	# Same scene-owned damage contract as the normal world; no synthetic hit.
	victim.receive_melee(amount, 93, attacker.global_position, false)
	event("melee_contact", {"damage": amount, "attacker": str(attacker.name)})

func _birth(spec: Dictionary, at: Vector3) -> void:
	var script = load("res://scripts/roguelite/blood_spawn.gd")
	var baby = script.new()
	baby.name = "HistoricalHatchling%d" % children.size()
	baby.configure(spec, 1.0, 1.0, 1.0)
	baby.position = at
	field.add_child(baby)
	baby.set_physics_process(false)
	baby.targets.append(target)
	baby.hunt(target)
	children.append(baby)
	event("hatchling_born", {"spec": spec, "at": at, "name": str(baby.name)})

func capture_case(entry: Dictionary) -> void:
	seed(478)
	cfg = entry.capture.duplicate(true)
	var override_text := OS.get_environment("IRONWOOD_HISTORY_SPEC")
	if not override_text.is_empty():
		var overrides = JSON.parse_string(override_text)
		if not overrides is Dictionary:
			rows.append({"catalog_key": entry.key, "status": "unsupported", "error": "Invalid IRONWOOD_HISTORY_SPEC JSON"})
			return
		cfg.spec.merge(overrides, true)
	active_action = str(cfg.action)
	error = ""
	elapsed = 0.0
	physics_ticks = 0
	last_state = ""
	released_bow = false
	defense_guard_started = false
	defense_attack_started = false
	defense_released = false
	children.clear()
	row = {"catalog_key": entry.key, "name": entry.name, "source_profile": OS.get_environment("IRONWOOD_HISTORY_SOURCE"),
		"spec": cfg.spec, "action": active_action, "events": [], "fps": 60, "view": "three_quarter_neutral_fixture",
		"capture_mode": "historical_presentation_preview" if active_action == "native_clip_preview" else "production_controller"}
	make_fixture(float(cfg.get("distance", 1.45)))
	# Keep movie pacing independent of focus without interrupting the desktop.
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	label.text = str(entry.name) + "\n" + OS.get_environment("IRONWOOD_HISTORY_SOURCE")
	print("ENEMY_HISTORY_SETUP ", entry.key, " fixture")
	# Register the new floor/target transforms before any actor sweep. Each
	# case replaces an entire physics fixture, not just a rendered backdrop.
	await physics_frame
	await physics_frame
	actor = construct(cfg.spec)
	print("ENEMY_HISTORY_SETUP ", entry.key, " constructed")
	if is_instance_valid(actor):
		row["spawn_foot"] = actor.global_position
		if active_action == "mob_attack" and str(cfg.get("strike", "native")) != "bow" and actor.has_method("_contact_range"):
			# Creature wrist/weapon reach varies by species and equipped piece.
			# Place the target inside that real band, not a universal 1.45m gap.
			var contact_distance := minf(float(cfg.get("distance", 1.45)), float(actor._contact_range()) * 0.90)
			target.global_position.z = actor.global_position.z - contact_distance
			row["target_contact_distance"] = contact_distance
		elif active_action == "clone_ability" and actor.has_method("_cast_reach"):
			var rules = load("res://scripts/ability_rules.gd")
			var definition: Dictionary = rules.by_id(str(cfg.ability))
			if not definition.is_empty():
				var reach := float(actor._cast_reach(definition))
				var distance := minf(float(cfg.get("distance", 1.3)), reach * 0.85)
				target.global_position.z = actor.global_position.z - distance
				row["native_cast_reach"] = reach
				row["target_contact_distance"] = distance
		# Settle physics before choosing a move; do not spend the attack during setup.
		for tick in 18:
			await physics_frame
			if actor is CharacterBody3D:
				var before_move: Vector3 = actor.global_position
				actor.velocity.y -= 22.0 * DT
				var before_velocity: Vector3 = actor.velocity
				actor.move_and_slide()
				if Vector2(actor.global_position.x, actor.global_position.z).length() > 0.75 and not row.has("settle_displacement"):
					var contacts: Array = []
					for contact in actor.get_slide_collision_count():
						var hit: KinematicCollision3D = actor.get_slide_collision(contact)
						var collider = hit.get_collider()
						contacts.append({"collider": str(collider.get_path()) if collider is Node else str(collider),
							"position": hit.get_position(), "normal": hit.get_normal(), "collider_velocity": hit.get_collider_velocity()})
					row["settle_displacement"] = {"tick": tick, "before": before_move, "after": actor.global_position,
						"input_velocity": before_velocity, "platform_velocity": actor.get_platform_velocity(), "contacts": contacts}
			if str(cfg.spec.kind) == "clone": actor.combat.advance(DT)
		await RenderingServer.frame_post_draw
		row["start_frame"] = frame_no + 1
		last_health = target.health
		var framed := fixture_visible()
		if framed and begin_action():
			running = true
			var seconds := capture_seconds()
			row["capture_seconds"] = seconds
			var frames := ceili(seconds * 60.0)
			for tick in frames:
				await physics_frame
				tick_actor()
			running = false
			await RenderingServer.frame_post_draw
			row["end_frame_exclusive"] = frame_no + 1
			validate_receipts()
			row["status"] = "captured" if error.is_empty() else "failed"
		else:
			row["status"] = "unsupported" if framed else "failed"
	else:
		row["status"] = "unsupported"
	if not error.is_empty(): row["error"] = error
	row["target_health_delta"] = 10000.0 - target.health
	row["children_born"] = children.size()
	if active_action in ["clone_defense", "mob_brace"]:
		row["defender_health"] = actor.health if is_instance_valid(actor) else null
		row["defender_displacement"] = actor.global_position.distance_to(defense_start) if is_instance_valid(actor) else 0.0
	rows.append(row)
	print("ENEMY_HISTORY_CASE ", JSON.stringify(row))
	if conductor != null:
		conductor.clear()
		conductor = null
	if is_instance_valid(actor) and actor.has_method("cancel_brood"): actor.cancel_brood()
	field.queue_free()
	print("ENEMY_HISTORY_SETUP ", entry.key, " freeing")
	await process_frame
	await process_frame
	actor = null
	row = {}
	print("ENEMY_HISTORY_SETUP ", entry.key, " freed")

func capture_seconds() -> float:
	# Preserve the complete authored action and a 1.25s VFX tail, without
	# filming several unrelated idle exchanges for every ordinary cut.
	if active_action == "mob_attack" and actor.has_method("_windup_seconds"):
		var profile: Dictionary = actor.profile
		return maxf(2.0, float(actor._windup_seconds()) + float(profile.strike) + float(profile.recover) + 1.25)
	if active_action == "clone_attack" and str(cfg.strike) != "bow" and actor.rig.has_method("melee_seconds"):
		return maxf(3.0, float(actor.rig.melee_seconds("right")) + 1.5)
	return float(cfg.get("seconds", 5.0))

func begin_action() -> bool:
	event("trigger", {"action": active_action})
	if legacy_native:
		# enemy.gd normally selects this noticed quarry at the start of _think;
		# a deterministic explicit move starts at the same selection boundary.
		actor._target = target
	match active_action:
		"clone_defense":
			return begin_defense()
		"mob_brace":
			if not actor.has_method("brace"):
				error = "This source has no native brace action"
				return false
			actor.state = "CIRCLE"
			actor.brace(1.4)
			defense_start = actor.global_position
			row["input_route"] = "native brace(1.4), deterministic controller selection"
			row["normal_ai_selection_available"] = true
			event("brace_begin", {"guard_up": actor.guard_up()})
		"depth_attack":
			actor.target = target
			actor._begin_windup()
		"depth_arrival":
			actor.target = target
		"native_clip_preview":
			var animation: AnimationPlayer
			var players: Array[Node] = actor.find_children("*", "AnimationPlayer", true, false)
			if players.is_empty():
				error = "Historical GLB has no AnimationPlayer"
				return false
			animation = players[0]
			var clip := str(row.preview_clip)
			if not animation.has_animation(clip):
				for key in animation.get_animation_list():
					if str(key).get_slice("/", str(key).get_slice_count("/") - 1) == clip: clip = key
			if not animation.has_animation(clip):
				error = "Historical GLB lacks authored attack: " + clip
				return false
			animation.play(clip)
			event("native_clip_begin", {"clip": clip, "duration": animation.get_animation(clip).length})
		"blood_melee":
			if cfg.spec.get("matriarch", false): actor._brood_spent = true
			# Choose the native alternating exchange ordinal, not a hand-painted pose.
			if not has_property(actor, "_attempt"):
				error = "This source has no alternating Blood Spawn stroke"
				return false
			actor._attempt = 1 if cfg.strike == "STROKE" else 0
			actor.hunt(target)
		"blood_rupture", "blood_slain", "brood":
			actor.hunt(target)
		"elite":
			var path := "res://scripts/roguelite/elites/elite_conductor.gd"
			if not ResourceLoader.exists(path):
				error = "Elite conductor is absent in selected historical source"
				return false
			var script = load(path)
			conductor = script.new(director)
			actor.state = "CIRCLE"
			conductor._next_cast = INF
			var cast = conductor.begin(actor, target, str(cfg.rite))
			if cast == null:
				error = "Production conductor refused rite: " + str(cfg.rite)
				return false
		"fire":
			if not actor.has_method("_begin_cast"):
				error = "DemonFire controller API absent"
				return false
			var fire = load("res://scripts/warband/demon_fire.gd")
			var spell: Dictionary = fire.spell(str(cfg.rite))
			if spell.is_empty():
				error = "DemonFire rite absent: " + str(cfg.rite)
				return false
			if actor.has_method("set_fire_spell"): actor.set_fire_spell(str(cfg.rite))
			actor._target = target
			actor._begin_cast(str(cfg.rite), spell, Vector3.FORWARD)
		"clone_ability":
			if not actor.has_method("_try_ability"):
				error = "This historical clone has no item-skill controller"
				return false
			var rules = load("res://scripts/ability_rules.gd")
			var definition: Dictionary = rules.by_id(str(cfg.ability))
			if definition.is_empty() or not rules.fits_rig(definition, actor.rig):
				error = "Historical definition missing or incompatible equipped hand: " + str(cfg.ability)
				return false
			actor.ability_id = str(cfg.ability)
			actor._cast_wait = 0.0
			if not actor._try_ability(actor.global_position.distance_to(target.global_position)):
				error = "Production clone refused ability: " + str(cfg.ability)
				row["refusal_context"] = {"gap": actor.global_position.distance_to(target.global_position),
					"native_reach": actor._cast_reach(definition),
					"phase": str(actor.rig.phase), "blocking": actor.combat.blocking, "stamina": actor.stamina,
					"target": str(actor.get("_target")), "quarry": target.global_position}
				return false
		"clone_attack":
			if str(cfg.strike) == "bow":
				actor.combat.set_aim(target.get_aim_position())
				if not actor.combat.begin_draw():
					error = "Production clone bow refused draw"
					return false
			else:
				var script = actor.get_script()
				var constants: Dictionary = script.get_script_constant_map()
				var cuts: Array = constants.get("BLADE_CUTS", ["diagonal_right", "diagonal_left"])
				if actor.rig.weapon == "dagger": cuts = constants.get("DAGGER_CUTS", cuts)
				elif actor.rig.swings_two_handed() or actor.rig.staff_active: cuts = constants.get("HEAVY_CUTS", cuts)
				if not cuts.has(str(cfg.strike)):
					error = "Requested cut absent from this clone source vocabulary"
					return false
				actor._swing_count = cuts.find(str(cfg.strike))
				if not constants.has("BLADE_CUTS"): row["adapter"] = "legacy_clone_two_cut_exchange"
				actor._attack_cooldown = 0.0
				actor._blade_step(actor.global_position.distance_to(target.global_position), Vector3.FORWARD)
				if not actor._swing_pending:
					error = "Production clone refused melee commitment"
					return false
		"mob_attack":
			if legacy_native:
				if cfg.spec.species == "wolf":
					# This controller has no begin method: hunt owns its real windup.
					actor.hunt(target)
				elif str(cfg.strike) == "bow": actor._enter_devil_state("SHOOT")
				else: actor._devil_begin_windup(actor._attack_damage)
			else:
				if cfg.get("historical_only", false):
					var visual = load("res://scripts/devil_mob_visual.gd")
					var constants: Dictionary = visual.get_script_constant_map()
					if constants.get("SPECIES", {}).has(str(cfg.spec.species)):
						error = "Original native clip retired in selected source; refusing fitted-rig approximation"
						return false
				if str(cfg.strike) != "native":
					var selected := str(cfg.strike)
					if actor.has_method("_commit_attack"):
						actor._commit_attack(selected)
					else:
						# Earlier controllers selected directly on their production
						# presenter. Its slash is the authored right diagonal only.
						var vocabulary: Array = actor._visual.attack_names()
						if selected == "diagonal_right" and vocabulary.has("slash"): selected = "slash"
						if not vocabulary.has(selected):
							error = "Authored attack absent from selected historical source: " + str(cfg.strike)
							return false
						actor._visual.set_attack(selected)
						row["adapter"] = "legacy_presenter_attack_selection"
						row["source_attack"] = selected
						row["capture_mode"] = "historical_presentation_preview"
				actor._target = target
				actor._enter("WINDUP")
		"maneuver":
			var move := str(cfg.move)
			if legacy_native:
				match move:
					"STEP": actor._devil_start_step(Vector3.FORWARD)
					"SLIDE": actor._devil_start_slide(Vector3.FORWARD)
					"LEAP": actor._devil_start_leap(5.0, Vector3.FORWARD)
					"DIVE": actor._enter_devil_state("DIVE")
			else:
				if move == "STEP":
					if not actor._step.try_step(Vector3.RIGHT, actor.is_on_floor(), false):
						error = "Production cinder step refused grounded initiation"
						return false
				actor._start_move(move, Vector3.RIGHT if move in ["STEP", "SLIDE"] else Vector3.FORWARD)
				if move == "LEAP": actor.velocity.y = 6.5
		_:
			error = "Unsupported capture action: " + active_action
			return false
	return true

func tick_actor() -> void:
	elapsed += DT
	physics_ticks += 1
	if active_action == "clone_defense": step_defense()
	if active_action == "native_clip_preview": return
	if conductor != null:
		conductor.step(DT)
		while not director.receipts.is_empty(): event("elite_stage", director.receipts.pop_front())
	if is_instance_valid(actor) and not actor.is_queued_for_deletion():
		var state := str(actor.get("state"))
		if state != last_state:
			event("state", {"from": last_state, "to": state})
			last_state = state
		if active_action == "blood_slain" and state == "FUSE" and actor._age >= 0.35:
			actor.take_damage(actor.health + 1.0, 0)
			event("slain_during_fuse")
		if str(cfg.spec.kind) == "clone":
			if str(row.adapter) != "legacy_clone_two_cut_exchange":
				actor.combat.advance(DT)
				if active_action == "clone_defense" and str(cfg.defense) == "sidestep": actor.dodge.advance(DT, actor.is_on_floor())
				if actor.get("ability") != null:
					var motion_owns_clock: bool = has_property(actor, "_strike_support") and actor.ability.active_definition.has("strike_leap")
					if not motion_owns_clock: actor.ability.advance(DT)
			if active_action == "clone_attack" and str(cfg.strike) == "bow" and not released_bow and actor.rig.draw_amount >= 0.92:
				actor.combat.release_draw()
				released_bow = true
				event("bow_release")
			if str(row.adapter) == "legacy_clone_two_cut_exchange":
				actor._attack_cooldown = 1000.0
				actor.step(DT, [target])
			else:
				if active_action != "clone_defense" and actor.has_method("_committed_footwork"): actor._committed_footwork()
				actor._apply_motion(DT, Vector3.FORWARD)
		elif str(cfg.spec.kind) == "depth":
			actor._attack_cooldown = 1000.0
			actor.step(DT, [target], [])
		elif active_action == "elite":
			# Authority advances its real held CAST pose, without another attack.
			actor._attack_cooldown = 1000.0
			actor._physics_process(DT)
		else:
			# Advance authority normally. Cooldown prevents an unrelated second attack;
			# already committed windup/strike/maneuver timers are untouched.
			if has_property(actor, "_attack_cooldown") and active_action != "maneuver": actor._attack_cooldown = 1000.0
			if active_action == "fire":
				for id in actor._fire_cooldowns: actor._fire_cooldowns[id] = 1000.0
			elif active_action == "blood_melee" and state == "RECOVER":
				actor._retry = 1000.0
			if active_action == "mob_brace" and elapsed >= 2.0 and actor.has_method("_advance_motion") and actor.has_method("_advance_presentation"):
				# End the native guard hold without scheduling a second AI choice.
				actor._guard_left = 0.0
				actor._move_intent = Vector3.ZERO
				actor._move_speed = 0.0
				actor._advance_motion(DT)
				actor._advance_presentation()
			else:
				actor._physics_process(DT)
			if active_action == "mob_brace" and not defense_released and not actor.guard_up():
				defense_released = true
				event("brace_end")
	for baby in children:
		if is_instance_valid(baby) and not baby.is_queued_for_deletion(): baby._physics_process(DT)
	if target.health != last_health:
		event("target_damage", {"amount": last_health - target.health, "health": target.health})
		last_health = target.health

func make_native_preview(spec: Dictionary):
	# The original GLB and its authored attack are retained production resources.
	# This is explicitly NOT a controller capture or proof of historical damage.
	var visual = load("res://scripts/devil_mob_visual.gd")
	var constants: Dictionary = visual.get_script_constant_map()
	var species := str(spec.species)
	var path := str(constants.get("SCENES", {}).get(species, ""))
	var data: Dictionary = constants.get("DATA", {}).get(species, {})
	if path.is_empty() or data.is_empty() or not ResourceLoader.exists(path):
		error = "Original native production asset unavailable: " + species
		return null
	var body = load(path).instantiate()
	field.add_child(body)
	row["preview_asset"] = path
	row["preview_clip"] = str(data.attack)
	row["adapter"] = "retained_native_glb_authored_clip"
	row["actor_script"] = "res://scripts/devil_mob_visual.gd"
	return body

func validate_receipts() -> void:
	var kinds := {}
	var states := {}
	for receipt: Dictionary in row.events:
		kinds[receipt.kind] = true
		if receipt.kind == "state": states[receipt.detail.to] = true
	var observed := true
	match active_action:
		"mob_brace": observed = kinds.has("brace_begin") and kinds.has("brace_end")
		"clone_defense":
			match str(cfg.defense):
				"guard": observed = kinds.has("guard_input") and kinds.has("guard_release")
				"block": observed = kinds.has("block")
				"parry": observed = kinds.has("parry")
				"sidestep": observed = kinds.has("sidestep_begin") and kinds.has("sidestep_end") and actor.global_position.distance_to(defense_start) > 0.25
		"depth_attack": observed = states.has("WINDUP") and states.has("STRIKE") and kinds.has("target_damage")
		"depth_arrival": observed = states.has("EMERGE") and states.has("CHASE")
		"blood_melee": observed = states.has(str(cfg.strike)) and states.has("RECOVER")
		"blood_rupture": observed = states.has("FUSE") and kinds.has("ruptured")
		"blood_slain": observed = kinds.has("slain_during_fuse") and not kinds.has("ruptured")
		"brood": observed = children.size() == 10 and states.has("MAW_OPEN")
		"clone_ability": observed = kinds.has("ability_begin") and kinds.has("ability_cue") and kinds.has("ability_finished")
		"clone_attack": observed = kinds.has("bow_release") if str(cfg.strike) == "bow" else kinds.has("target_damage")
		"native_clip_preview": observed = kinds.has("native_clip_begin")
		"mob_attack": observed = kinds.has("target_damage") or kinds.has("melee_contact")
		"maneuver": observed = states.has(str(cfg.move))
		"fire", "elite":
			observed = false
			for receipt: Dictionary in row.events:
				if receipt.kind == "fire_stage" and receipt.detail.get("cue") == "release": observed = true
				if receipt.kind == "elite_stage" and receipt.detail.get("op") == "release": observed = true
	if not observed:
		error = "Required production action/finish receipts were not observed; this take is not coverage"
	row["action_receipts_verified"] = observed
	row["gameplay_verified"] = observed and row.capture_mode == "production_controller"
	if not row.has("normal_loadout_available"):
		row["normal_loadout_available"] = row.capture_mode == "production_controller"

func fixture_visible() -> bool:
	var foot: Vector3 = actor.global_position
	var aim: Vector3 = actor.get_aim_position() if actor.has_method("get_aim_position") else foot + Vector3.UP
	var viewport := root.get_visible_rect()
	var foot_in_frame := not eye.is_position_behind(foot) and viewport.has_point(eye.unproject_position(foot))
	var aim_in_frame := not eye.is_position_behind(aim) and viewport.has_point(eye.unproject_position(aim))
	var visible_meshes := 0
	for node in actor.find_children("*", "GeometryInstance3D", true, false):
		if not node.is_visible_in_tree(): continue
		if node is MeshInstance3D and node.mesh == null: continue
		if node is MultiMeshInstance3D and (node.multimesh == null or node.multimesh.instance_count == 0): continue
		var bounds: AABB = node.get_aabb()
		if bounds.size.is_zero_approx(): continue
		var center: Vector3 = node.global_transform * bounds.get_center()
		if not eye.is_position_behind(center) and viewport.has_point(eye.unproject_position(center)):
			visible_meshes += 1
	var blood_slot := false
	if str(cfg.spec.kind) == "blood_spawn" and actor.get("_handle") != null:
		var skin = actor._handle._skin
		blood_slot = skin.index >= 0 and skin.at.origin.distance_to(foot) < 0.5
	var in_fixture := Vector2(foot.x, foot.z).length() < 0.75 and absf(foot.y) < 0.5
	var shown: bool = actor.is_visible_in_tree() and foot_in_frame and aim_in_frame and (visible_meshes > 0 or blood_slot)
	row["fixture_visibility"] = {"actor_foot": foot, "actor_aim": aim,
		"in_fixture": in_fixture, "foot_in_frame": foot_in_frame, "aim_in_frame": aim_in_frame,
		"visible_meshes": visible_meshes, "blood_draw_slot": blood_slot, "passed": in_fixture and shown}
	if not in_fixture or not shown:
		error = "Caster is outside the fixture/camera or has no visible production geometry; refusing capture"
		return false
	var image_path := out.path_join(str(row.catalog_key).replace(".", "_") + "_fixture.jpg")
	var saved := root.get_texture().get_image().save_jpg(image_path, 0.93)
	if saved != OK:
		error = "Could not save pre-trigger visual gate frame"
		return false
	row["fixture_frame"] = image_path
	return true


func discover_source() -> void:
	# Metadata only: decode the selected runtime's real scripts, including PCK
	# bytecode. No controller is instantiated and no effects are rendered.
	var result := {"schema": 1, "scripts": {}, "abilities": {}, "fire": {}, "elites": {}}
	for path in ["scripts/ranger_clone.gd", "scripts/enemy.gd", "scripts/delve_devil.gd",
			"scripts/devil_mob.gd", "scripts/warband/cage_watcher.gd", "scripts/roguelite/bestiary_wildkin.gd",
			"scripts/roguelite/blood_spawn.gd", "scripts/ability_rules.gd", "scripts/warband/demon_fire.gd",
			"scripts/roguelite/elites/astral_rites.gd", "scripts/roguelite/elites/caldera_rites.gd", "scripts/roguelite/elites/mirror_rites.gd"]:
		if not ResourceLoader.exists("res://" + path):
			result.scripts[path] = {"available": false}
			continue
		var script = load("res://" + path)
		if script == null:
			result.scripts[path] = {"available": false, "error": "script_load_failed"}
			continue
		var methods: Array[String] = []
		for method in script.get_script_method_list(): methods.append(str(method.name))
		result.scripts[path] = {"available": true, "methods": methods}
		var constants: Dictionary = script.get_script_constant_map()
		if path.ends_with("cage_watcher.gd"):
			result.scripts[path]["variants"] = constants.get("VARIANTS", [])
		if path.ends_with("ability_rules.gd"):
			for definition: Dictionary in constants.get("ABILITIES", []):
				var id := str(definition.id)
				result.abilities[id] = {"item": definition.get("item", ""), "effect": definition.get("effect", {}),
					"duration": definition.get("duration", 0.0), "cues": definition.get("cues", []),
					"automatic": script.is_automatic(id) if script.has_method("is_automatic") else false}
		elif path.ends_with("demon_fire.gd"):
			result.fire = constants.get("SPELLS", {})
		elif path.contains("/elites/"):
			result.elites.merge(constants.get("BOOK", {}))
	if OS.get_environment("IRONWOOD_HISTORY_PACKED_METHODS") == "1":
		result["packed_methods"] = {}
		for path in ["scripts/archer.gd", "scripts/warband/watcher_visual.gd", "scripts/devil_mob_visual.gd",
				"scripts/ranger_clone.gd", "scripts/ability_signatures.gd", "scripts/staff_ink.gd", "scripts/ability_fx.gd",
				"scripts/arrow.gd", "scripts/spell_projectile.gd", "scripts/fire_ray.gd", "scripts/warband/demon_fire.gd",
				"scripts/roguelite/elites/elite_rite.gd", "scripts/roguelite/elites/astral_rites.gd",
				"scripts/roguelite/elites/caldera_rites.gd", "scripts/roguelite/elites/mirror_rites.gd"]:
			result.packed_methods[path] = packed_authored_methods("res://" + path)
	var file := FileAccess.open(OS.get_environment("IRONWOOD_HISTORY_DISCOVER_OUT"), FileAccess.WRITE)
	file.store_string(JSON.stringify(result, "\t"))
	file.close()
	print("ENEMY_HISTORY_DISCOVERY abilities=", result.abilities.size(), " elites=", result.elites.size())
	quit()

func packed_authored_methods(resource_path: String) -> Dictionary:
	# Godot's GDSC tokenizer buffer format (versions 100/101), documented in
	# godotengine/godot modules/gdscript/gdscript_tokenizer_buffer.cpp.
	# Hash lexical method bodies, resolving identifier/literal tables and
	# retaining indentation, but excluding comments, source lines and table IDs.
	# This is read-only equality evidence, not a decompiler or a visual claim.
	var stored := resource_path
	if FileAccess.file_exists(resource_path + ".remap"):
		var remap := ConfigFile.new()
		if remap.load(resource_path + ".remap") == OK:
			stored = str(remap.get_value("remap", "path", ""))
	if stored.is_empty() or not FileAccess.file_exists(stored): return {"status": "absent"}
	var bytes := FileAccess.get_file_as_bytes(stored)
	if bytes.size() < 12 or bytes.slice(0, 4).get_string_from_ascii() != "GDSC": return {"status": "not_token_buffer"}
	var version := bytes.decode_u32(4)
	if version not in [100, 101]: return {"status": "unknown_tokenizer_version", "version": version}
	var expanded := bytes.decode_u32(8)
	var data := bytes.slice(12)
	if expanded > 0: data = data.decompress(expanded, FileAccess.COMPRESSION_ZSTD)
	if data.size() < 16: return {"status": "invalid_token_buffer"}
	var names: Array[String] = []
	var values: Array = []
	var at := 16
	for _i in data.decode_u32(0):
		var count := data.decode_u32(at)
		at += 4
		var name := ""
		for _j in count:
			name += String.chr(data.decode_u32(at) ^ 0xb6b6b6b6)
			at += 4
		names.append(name)
	for _i in data.decode_u32(4):
		var length := data.decode_var_size(at)
		if length <= 0: return {"status": "invalid_literal"}
		values.append(var_to_str(data.decode_var(at)))
		at += length
	var line_count := data.decode_u32(8)
	at += line_count * 8 # Absolute source lines are not authored-code identity.
	var columns := {}
	for _i in line_count:
		columns[data.decode_u32(at)] = data.decode_u32(at + 4)
		at += 8
	var tokens: Array = []
	var types: Array[int] = []
	for i in data.decode_u32(12):
		var width := 4 if data[at] & 0x80 else 1
		var encoded := data.decode_u32(at) if width == 4 else int(data[at])
		var type := encoded & 0x7f
		var value: Variant = null
		if type in [1, 2]: value = names[encoded >> 8]
		elif type == 3: value = values[encoded >> 8]
		tokens.append([type, value, columns.get(i, -1)])
		types.append(type)
		at += width + 4
	if at != data.size(): return {"status": "token_length_mismatch"}
	var methods := {}
	var declarations := {}
	for i in tokens.size() - 1:
		# FUNC=60, CONST=57, VAR=70, IDENTIFIER=2 in both formats.
		if types[i] not in [57, 60, 70] or types[i + 1] != 2: continue
		if types[i] == 70 and int(columns.get(i, 1)) > 1: continue
		var key := str(tokens[i + 1][1])
		var base_column := int(columns.get(i, 1))
		var end := i + 2
		while end < tokens.size():
			if columns.has(end) and int(columns[end]) <= base_column and types[end] in [55, 56, 57, 58, 59, 60, 66, 67, 70]: break
			end += 1
		var body: Array = []
		var identifiers := {}
		for j in range(i, end):
			var token: Array = tokens[j]
			body.append([token[0], token[1], int(token[2]) - base_column if int(token[2]) >= 0 else -1])
			if types[j] == 2: identifiers[str(token[1])] = true
		var value := {"sha256": JSON.stringify(body).sha256_text(), "identifiers": identifiers.keys(), "tokens": body.size()}
		var destination: Dictionary = methods if types[i] == 60 else declarations
		if not destination.has(key): destination[key] = []
		destination[key].append(value) # Preserve same-named methods in nested classes.
	return {"status": "decoded", "version": version, "method": "GDSC-lexical-method-identifiers-literals-relative-indent-v1", "methods": methods, "declarations": declarations}

func begin_defense() -> bool:
	var action := str(cfg.defense)
	defense_start = actor.global_position
	row["normal_ai_selection_available"] = true
	row["input_route"] = "native combat/dodge API, deterministic selection; no synthetic hit"
	if action == "sidestep":
		if actor.get("dodge") == null or not actor.dodge.try_step(Vector3.RIGHT, actor.is_on_floor(), false):
			error = "Native combat sidestep is unavailable or refused"
			return false
		event("sidestep_begin")
		return true
	if action in ["guard", "block"]:
		defense_guard_started = actor.combat.start_block(Vector3.FORWARD)
		if not defense_guard_started:
			error = "Equipped source weapon cannot raise a native guard"
			return false
		event("guard_input")
	if action in ["block", "parry"]:
		var items = load("res://scripts/player_state.gd")
		target.rig.apply_loadout(items.build_loadout("sword_arming", "", ARMOR))
		target.rig.global_rotation.y = PI
		target.combat.target_mask = actor.collision_layer
		target.combat.damage_enabled = true
		target.combat.set_aim(actor.get_aim_position())
		target.combat.defense_resolved.connect(func(_slot, point, parried): event("parry" if parried else "block", {"position": point}))
	return true

func step_defense() -> void:
	var action := str(cfg.defense)
	if action == "sidestep":
		if not defense_released and not actor.dodge.active:
			defense_released = true
			event("sidestep_end", {"displacement": actor.global_position.distance_to(defense_start)})
		return
	if action in ["block", "parry"]:
		if not defense_attack_started and elapsed >= 0.40:
			defense_attack_started = target.combat.begin_melee("right", "overhead")
			if not defense_attack_started:
				error = "Native opposing strike refused"
			else: event("opposing_strike_input")
		# The actual native strike window is the parry clock, not guessed time.
		if action == "parry" and not defense_guard_started and target.rig.in_strike_window("right"):
			defense_guard_started = actor.combat.start_block(Vector3.FORWARD)
			if defense_guard_started: event("guard_input")
		target.combat.advance(DT)
	if not defense_released and elapsed >= 2.0:
		actor.combat.stop_block()
		defense_released = true
		event("guard_release")
