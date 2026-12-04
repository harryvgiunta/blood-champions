extends SceneTree
## Use tools/armory_rehearsal.py (sandbox BEFORE autoload startup). The two eyes
## have separate physics worlds at identical coordinates. No translation of wire
## aims, muzzle positions or pose landmarks to arrange the shot.
const Rack = preload("res://scripts/roguelite/weapon_registry.gd")
const State = preload("res://scripts/player_state.gd")
const Seat = preload("res://scripts/seat_loadout.gd")
const Armor = preload("res://scripts/armor_data.gd")
const Body = preload("res://scripts/warband/warband_body.gd")
const Looks = preload("res://scripts/warband/warband_looks.gd")
const Clone = preload("res://scripts/ranger_clone.gd")
const Rules = preload("res://scripts/ability_rules.gd")
const Receiver = preload("res://scripts/warband/warband_abilities.gd")
const Director = preload("res://scripts/roguelite/run_director.gd")
const Player = preload("res://scripts/roguelite/run_player.gd")
const Bow = preload("res://scripts/bow.gd")
const Arrow = preload("res://scripts/arrow.gd")
const Thrown = preload("res://scripts/thrown_weapon.gd")
const Spell = preload("res://scripts/spell_projectile.gd")
const DT := 1.0 / 60.0
const BEATS := ["load", "live", "recover"]

# Boot only the campaign's real projectile receiver, not the campaign or UI.
class Lane extends "res://scripts/warband/world_scene.gd":
	func _ready() -> void:
		set_process(false)
		set_physics_process(false)
		set_process_input(false)
		set_process_unhandled_input(false)

# Observe the real receiver AFTER it applies the blow, in the substep which
# actually paid. Polling health on the next frame misattributes a fast cut.
class Partner extends Body:
	signal paid_hit(source: int, amount: float)
	func take_damage(amount: float, source_id: int, headshot := false, react := true, weapon_class := "") -> void:
		var before := health
		super(amount, source_id, headshot, react, weapon_class)
		if health < before: paid_hit.emit(source_id, before - health)

var stage: Control
var lanes: Array[Lane] = []
var labels: Array[Label] = []
var actors: Array = []
var victim: Body
var receiver: Receiver
var take_roots: Array[Node3D] = []
var row := {}
var report := {"hz": 60, "snapshot_hz": 20, "registry": [], "shields": [], "takes": []}
var plan: Array[Dictionary] = []
var out: String
var rendered: bool
var bad := 0
var tick := -1
var birth := -1
var impact := -1
var paid := -1
var cue := -1
var hand := "right"
var action := ""
var skill := ""
var ranked := false
var portraits: Array[Dictionary] = []
var baseline: Array = []
var previous: Array = []
var last_beat_pose: Array = []
var plates: Image
var aim := Vector3.ZERO
var projectile: Node3D
var hp_before := 0.0
var active_packet := false

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var sandbox := OS.get_environment("ARMORY_PROFILE").replace("\\", "/").simplify_path()
	var profile := OS.get_user_data_dir().replace("\\", "/").simplify_path()
	out = OS.get_environment("ARMORY_OUT")
	if sandbox.is_empty() or out.is_empty() or not profile.to_lower().begins_with(sandbox.to_lower() + "/"):
		push_error("Launch through python tools/armory_rehearsal.py: isolated user:// required")
		quit(2)
		return
	rendered = DisplayServer.get_name() != "headless"
	root.get_node("PerfOverlay").set_open(false)
	root.get_node("Audio").set_music_muted(true)
	_make_stage()
	_catalogue()
	var focus := OS.get_environment("ARMORY_PROBE")
	report.scope = "full" if focus.is_empty() else "diagnostic:" + focus
	if not focus.is_empty():
		plan = plan.filter(func(item): return focus in [item.main, item.off, item.rank, item.action])
		if plan.is_empty():
			push_error("No such diagnostic take: " + focus)
			quit(2)
			return
	for item in plan:
		await _rehearse(item)
		if not row.has("end_tick") or row.samples.size() != BEATS.size(): _fail("incomplete rehearsal")
		report.takes.append(row)
		if not row.errors.is_empty():
			bad += 1
			print("ARMORY_FAIL ", row.key, " ", row.errors)
		else:
			print("ARMORY_TAKE ", row.key, " paid=", paid, "t")
		for take in take_roots:
			take.queue_free()
		take_roots.clear()
		for node in lanes[0].projectiles:
			if is_instance_valid(node): node.queue_free()
		lanes[0].projectiles.clear()
		actors.clear()
		await process_frame
	var file := FileAccess.open(out.path_join("manifest.json"), FileAccess.WRITE)
	if file == null:
		push_error("Cannot write armory manifest")
		bad += 1
	else:
		file.store_string(JSON.stringify(report, "\t"))
		file.close()
	stage.queue_free()
	await process_frame
	await root.get_node("Audio").finish_playback()
	if bad == 0: print("ARMORY_OK " if focus.is_empty() else "ARMORY_PROBE_OK ", out)
	quit(1 if bad else 0)

func _make_stage() -> void:
	stage = Control.new()
	root.add_child(stage)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	for side in 2:
		var panel := SubViewportContainer.new()
		stage.add_child(panel)
		panel.position = Vector2(side * 480, 0)
		var view := SubViewport.new()
		view.size = Vector2i(480, 480)
		view.own_world_3d = true
		view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if rendered else SubViewport.UPDATE_DISABLED
		panel.add_child(view)
		var lane := Lane.new()
		view.add_child(lane)
		lanes.append(lane)
		var floor_body := StaticBody3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(28, 0.4, 28)
		var collider := CollisionShape3D.new()
		collider.shape = shape
		floor_body.add_child(collider)
		floor_body.position.y = -0.2
		lane.add_child(floor_body)
		var mesh := BoxMesh.new()
		mesh.size = shape.size
		var ground := MeshInstance3D.new()
		ground.mesh = mesh
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color("534c46")
		ground.material_override = mat
		floor_body.add_child(ground)
		var env := WorldEnvironment.new()
		env.environment = Environment.new()
		env.environment.background_mode = Environment.BG_COLOR
		env.environment.background_color = Color("312e32")
		env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.environment.ambient_light_color = Color("bcb4ac")
		lane.add_child(env)
		var light := DirectionalLight3D.new()
		light.rotation_degrees = Vector3(-48, -32, 0)
		light.shadow_enabled = rendered
		lane.add_child(light)
		var eye := Camera3D.new()
		eye.name = "Eye"
		lane.add_child(eye)
		eye.fov = 42
		eye.make_current()
		var title := Label.new()
		stage.add_child(title)
		title.position = panel.position + Vector2(7, 6)
		title.add_theme_constant_override("outline_size", 5)
		labels.append(title)
	lanes[0].child_entered_tree.connect(_born)

func _catalogue() -> void:
	report.registry = Rack.all_ids()
	for id in State.ITEMS:
		if State.ITEMS[id].kind == "shield": report.shields.append(id)
	if report.registry.is_empty() or report.shields.is_empty():
		bad += 1
		push_error("Empty rack/shield catalog")
	# Select actual generated roster looks, not hand-scaled test skeletons.
	for height in [Looks.HEIGHT_MIN, Looks.HEIGHT_MAX]:
		for id in range(1, 4097):
			var look := Looks.profile_for(id)
			if is_equal_approx(float(look.get("height", 0)), height):
				portraits.append(look)
				break
	if portraits.size() != 2:
		bad += 1
		push_error("Did not find both roster height extremes")
		return
	for p in portraits.size():
		for id in report.registry:
			var def := Rack.get_weapon(id)
			match str(def.item_kind):
				"bow": _case(id, "", "shoot", p)
				"sword", "dagger", "staff":
					_case(id, "", "strike", p)
					if def.item_kind != "staff" and int(def.throw_charges) > 0: _case(id, "", "throw", p)
					if def.item_kind == "staff":
						_case(id, "", "cast", p, "grave_bloom" if id == "staff_bone" else "fireball")
				_: _case(id, "", "unsupported", p) # red, never skip a new family
		for id in report.shields:
			_case("sword_arming", id, "strike", p)
			_case("sword_arming", id, "bash", p, "shield_bash")
		for wrist in ["right", "left"]:
			_case("sword_short", "dagger_iron", "dual", p, "", wrist)
	# Mercenary capsules have no elite morph. Use the *real* other consumer of
	# this rig which has ranks, rather than stamping "boss" on a tall player.
	for rank_name in ["normal", "elite", "boss"]:
		plan.append({"main": "", "off": "", "action": "rank_cut", "portrait": 0,
			"skill": "", "hand": "right", "rank": rank_name})

func _case(main: String, off: String, verb: String, p: int, cast_id := "", wrist := "right") -> void:
	plan.append({"main": main, "off": off, "action": verb, "portrait": p,
		"skill": cast_id, "hand": wrist, "rank": "mercenary"})

func _body(take: Node3D, look: Dictionary, authority: bool, slot: int, at: Vector3) -> Body:
	var body: Body = Partner.new() if slot == 1 else Body.new()
	body.slot = slot
	body.appearance = look
	body.authoritative = authority
	body.is_local = authority and slot == 0
	take.add_child(body)
	body.configure(slot + 1, "", at)
	body._label.visible = false
	body.combat.target_mask = 2
	body.rig.set_physics_process(false) # one explicit 60 Hz pose writer below
	return body

func _setup(item: Dictionary) -> void:
	action = item.action
	skill = item.skill
	hand = item.hand
	ranked = action == "rank_cut"
	var look: Dictionary = portraits[item.portrait]
	var armor_set: String = "plate" if item.portrait == 1 else "naked"
	var pieces := {}
	for slot in Armor.SLOTS: pieces[slot] = Armor.SET_IDS.find(armor_set)
	row = item.duplicate()
	row.merge({"key": "%s_%s_%s_%s_%s_%d" % [item.main, item.off, action, hand, item.rank, item.portrait],
		"samples": [], "errors": {}, "extrema": [{}, {}], "look_id": look.merc_id,
		"armor_set": armor_set, "events": {}, "rarity": Rack.get_weapon(item.main).get("rarity", "offhand")})
	birth = -1
	impact = -1
	paid = -1
	cue = -1
	tick = -1
	projectile = null
	active_packet = false
	baseline = [{}, {}]
	last_beat_pose = [{}, {}]
	previous = [{}, {}]
	plates = null
	for side in 2:
		lanes[side].roguelite = null
		var take := Node3D.new()
		lanes[side].add_child(take)
		take_roots.append(take)
		var actor
		if ranked:
			actor = Clone.new()
			take.add_child(actor)
			# Pick an issued blade (not an arbitrary sword pose on a bow kit).
			for serial in range(4, 64):
				actor.configure(serial, 3, side == 0, "direct")
				if actor.rig.weapon == "sword" and not actor.rig.staff_active: break
			row.main = actor.held_weapon_id()
			if actor.rig.weapon != "sword": _fail("clone has no issued blade")
			if item.rank != "normal": actor.apply_rank(item.rank == "boss")
			actor.rig.set_physics_process(false)
		else:
			actor = _body(take, look, side == 0, 0, Vector3.ZERO)
			# Static identity is a seat loadout on both peers. Only the owner
			# ever presses an action; the copy receives body.snapshot().
			Seat.apply(actor.rig, {"main": item.main, "off": item.off, "armor": Armor.pack(pieces)},
				[] if skill.is_empty() else [skill], true)
			# Use the rack profile here as well as its item model. A hatchet
			# and a throwing axe share an index, but not a swing rate, proc,
			# charge bank or projectile. Leave all upgrade stacks empty.
			var dir := Director.new()
			take.add_child(dir)
			dir.world = lanes[side]
			dir.run_seed = 38171
			dir._rng.seed = dir.run_seed
			dir.run_active = true
			dir._client = side == 1
			lanes[side].roguelite = dir
			var player := Player.new()
			take.add_child(player)
			var ranged := Rack.slot_of(row.main) == Rack.RANGED
			player._active_slot = Rack.RANGED if ranged else Rack.MELEE
			player.bind(actor, dir, 1, int(look.merc_id), row.main if ranged else "", "" if ranged else row.main)
			dir.players[1] = player
			if side == 1: player.set_physics_process(false)
		actors.append(actor)
		var height := float(actor.rig.body_scale())
		row.height = height
		var target := Vector3(0, 1.04 * height, -0.12)
		var eye := lanes[side].get_node("Eye") as Camera3D
		eye.look_at_from_position(target + Vector3(2.65, 0.94, -2.0) * height, target, Vector3.UP)
		labels[side].text = "%s  /  %s\n%s  %s" % ["OWNER" if side == 0 else "REPLICA", row.main,
			item.off if not item.off.is_empty() else item.rank, action]
	var gap := 4.0 if action in ["shoot", "throw", "cast"] else 0.95
	victim = _body(take_roots[0], {}, true, 1, Vector3.FORWARD * gap)
	victim.rig.set_weapon("none")
	victim.collision_layer = 2
	(victim as Partner).paid_hit.connect(_paid_hit)
	# The camera studies the bearer; do not let the sparring partner occlude
	# its hands. Its real standing capsule, health, defense and damage stay on.
	victim.visible = false
	aim = victim.get_aim_position()
	if not ranked:
		lanes[0]._wire_projectiles(actors[0])
		receiver = Receiver.new()
		take_roots[0].add_child(receiver)
		receiver.setup(lanes[0], null)
		receiver.bind_body(actors[0])
		receiver.child_entered_tree.connect(_born)
		actors[0].ability.cue.connect(_cue)

func _fail(reason: String, detail := "") -> void:
	if not row.errors.has(reason): row.errors[reason] = {"tick": tick, "detail": detail}

func _born(node: Node) -> void:
	if not (node is Arrow or node is Spell or node is Thrown): return
	if tick < 0: return
	if birth >= 0: _fail("duplicate projectile")
	projectile = node
	birth = tick
	row.events.birth = tick
	node.connect("impacted", _contact)

func _contact(unit: bool, at: Vector3) -> void:
	if unit and impact < 0:
		impact = tick
		row.events.impact = {"tick": tick, "point": _xyz(at)}

func _paid_hit(source: int, amount: float) -> void:
	if tick < 0: return
	var rig = actors[0].rig
	if source != actors[0].combat.source_id or paid >= 0: _fail("unattributed or duplicate damage")
	paid = tick
	row.events.paid = {"tick": tick, "hp_delta": amount, "source": source, "pose_clock": rig._phase_time}
	if action in ["strike", "dual", "rank_cut"] and not rig.in_strike_window(hand):
		_fail("damage outside strike window")

func _cue(id: String, beat: String, _index: int) -> void:
	if id != skill: _fail("wrong skill cue", id)
	cue = tick
	row.events.cue = {"id": id, "beat": beat, "tick": tick}

func _start() -> bool:
	var actor = actors[0]
	if ranked:
		actor.hunt(victim)
		actor._blade_step(actor.global_position.distance_to(victim.global_position), Vector3.FORWARD)
		return actor.rig.has_melee(hand) and actor._swing_pending
	match action:
		"shoot": return actor.combat.begin_draw()
		"throw": return actor.combat.begin_throw()
		"strike", "dual":
			var variant := "stab" if actor.rig.weapon == "dagger" else "diagonal_right"
			return actor.combat.begin_melee(hand, variant)
		"cast", "bash":
			for slot in Rules.slots_for(actor.rig):
				if actor.ability.definition(slot).get("id", "") == skill:
					return bool(actor.try_ability(slot).get("ok", false))
	return false

func _step(send: bool) -> void:
	var actor = actors[0]
	if ranked:
		actor._apply_motion(DT, Vector3.FORWARD)
	else:
		actor.input_age = 0.0
		actor.combat.set_aim(aim)
		actor.step(DT, [], Engine.get_physics_frames())
	actor.rig.advance_animation(DT)
	var replica = actors[1]
	if send:
		replica.apply_snapshot(actor.snapshot(), Engine.get_physics_frames())
		if replica.rig.phase != "READY": active_packet = true
	else:
		replica.rig.advance_animation(DT)

func _rehearse(item: Dictionary) -> void:
	_setup(item)
	for warm in 18:
		await physics_frame
		_step(warm % 3 == 0)
	var actor = actors[0]
	if not actor.is_on_floor(): _fail("no physical floor")
	if action == "bash":
		actor.set_block(true, Vector3.FORWARD)
		for guard_tick in 12:
			await physics_frame
			_step(guard_tick % 3 == 0)
		for role in actors:
			if not role.rig.is_blocking() or not role.rig.active_shield.is_visible_in_tree(): _fail("shield did not guard")
		row.events.guard = true
		actor.set_block(false, Vector3.FORWARD)
	for side in 2:
		if not _kit(actors[side].rig): _fail("wrong kit on " + str(side))
		if not skill.is_empty() and not actors[side].rig._player.has_animation(str(Rules.by_id(skill).animation)):
			_fail("missing equipped ability clip on " + str(side))
		baseline[side] = _pose(actors[side].rig)
		if baseline[side].is_empty():
			_fail("missing rest sample on " + str(side))
			return
		previous[side] = baseline[side]
		last_beat_pose[side] = baseline[side]
	hp_before = victim.health
	for frame in 420:
		await physics_frame
		tick = frame
		if tick == 0 and not _start():
			_fail("gameplay action refused")
			return
		if action in ["shoot", "throw"] and birth < 0 and actor.rig.draw_amount >= 0.98:
			if action == "shoot": actor.combat.release_draw()
			else: actor.combat.release_throw()
		_step(tick % 3 == 0)
		if birth == tick:
			if not is_instance_valid(projectile):
				_fail("lost released tool")
			else:
				row.events.launch = {"origin": _xyz(projectile.global_position), "velocity": _xyz(projectile.get("velocity"))}
				if action == "throw" and (not projectile is Thrown or projectile.get("weapon_index") != State.ITEMS[row.main].index): _fail("wrong thrown piece")
				if action == "cast" and not projectile is Spell: _fail("wrong cast missile")
				if action == "shoot" and not projectile is Arrow: _fail("wrong shaft")
		var poses := []
		var measurements := []
		for side in 2:
			var pose := _pose(actors[side].rig)
			if pose.is_empty():
				_fail("missing live skeleton on " + str(side))
				return
			poses.append(pose)
			measurements.append(_measure(side, pose))
			previous[side] = pose
		var n := int(row.samples.size())
		if n < 3 and _phase(actor.rig, BEATS[n]) and _phase(actors[1].rig, BEATS[n]):
			# Never substitute a later idle render for an action that didn't play.
			for side in 2:
				var change := _travel(poses[side], last_beat_pose[side])
				measurements[side].rotation_since_beat_deg = change
				if change < 2.0: _fail("frozen " + BEATS[n] + " pose " + str(side), "%.3f degrees" % change)
				last_beat_pose[side] = poses[side]
				if rendered: _frame_proof(side, poses[side], measurements[side])
			var beat: String = BEATS[n]
			row.samples.append({"phase": beat, "tick": tick, "owner": measurements[0], "replica": measurements[1]})
			if rendered:
				await RenderingServer.frame_post_draw
				_capture(n)
		if tick > 3 and actor.rig.phase == "READY" and actors[1].rig.phase == "READY":
			break
	if not active_packet: _fail("replica never received an active action")
	if actor.rig.phase != "READY" or actors[1].rig.phase != "READY": _fail("failed to settle")
	if row.samples.size() != 3: _fail("missing phase", str(row.samples.size()) + " of 3")
	if paid < 0: _fail("target lost no health")
	if action in ["shoot", "throw", "cast"] and (birth < 0 or impact < birth or paid < impact or paid > impact + 1):
		_fail("missing or mistimed live projectile hit", "%d/%d/%d" % [birth, impact, paid])
	if action in ["cast", "bash"] and (cue < 0 or (birth != cue if action == "cast" else paid != cue)):
		_fail("effect not on skill cue")
	if action == "throw":
		var cap := int(Rack.get_weapon(row.main).throw_charges)
		var charges := int(lanes[0].roguelite._throw_charges.get(1, cap))
		row.events.charges_after = charges
		if charges != cap - 1: _fail("throw did not spend the registered charge")
	row.end_tick = tick

func _kit(rig) -> bool:
	if not is_instance_valid(rig.skeleton): return false
	if ranked: return is_equal_approx(float(rig.body_scale()), {"normal":1.0,"elite":1.3,"boss":1.5}[row.rank])
	var item: Dictionary = State.ITEMS.get(row.main, {})
	if item.is_empty(): return false
	for slot in Armor.SLOTS:
		if rig.armor_pieces.get(slot) != Armor.SET_IDS.find(row.armor_set): return false
	if action == "dual" and (rig.weapon != "dual" or rig.off_weapon_kind != State.ITEMS[row.off].kind or not rig._left_blade_node().visible): return false
	if row.off in report.shields and (not rig.shield_equipped or rig.shield_variant != State.ITEMS[row.off].index): return false
	if not is_equal_approx(float(rig.body_scale()), portraits[row.portrait].height): return false
	match str(item.kind):
		"bow": return rig.weapon == "bow" and rig.active_bow.visible and rig.bow_index == item.index
		"staff": return rig.staff_active and rig.active_staff.visible and rig.staff_index == item.index
		"dagger": return rig.weapon == "dagger" and rig.active_dagger.visible and rig.dagger_index == item.index
		"sword": return rig.weapon in ["sword", "dual"] and rig.active_sword.visible and rig.sword_index == item.index and (row.main != "sword_makeshift" or rig.sword_skin == "makeshift")
	return false

func _phase(rig, beat: String) -> bool:
	if action in ["strike", "dual", "rank_cut"]:
		if not rig.has_melee(hand): return false
		var window: Vector2 = rig._melee_window(hand)
		var t := float(rig._left_melee_time if hand == "left" else rig._right_melee_time)
		if beat == "load": return t >= window.x * 0.58 and t < window.x
		if beat == "live": return paid >= 0 and rig.in_strike_window(hand)
		return t >= lerpf(window.y, rig.melee_seconds(hand), 0.40)
	if action in ["shoot", "throw"]:
		if beat == "load": return rig.phase in ["DRAWING", "T_DRAW", "HOLDING", "T_HOLD"] and rig.draw_amount >= 0.70
		if beat == "live": return birth >= 0 and rig.phase in ["RELEASE", "T_RELEASE"]
		return rig.phase in ["RECOVER", "T_RECOVER"] and rig.get_recovery_progress() >= 0.30
	if not rig.is_ability() or rig.ability_id != skill: return false
	var def := Rules.by_id(skill)
	var at := float(def.cues[0].at)
	var t := float(rig._phase_time)
	if beat == "load": return t >= at * 0.5 and t < at
	if beat == "live": return cue >= 0 and t >= at - DT and t <= at + 3 * DT
	return t >= lerpf(at, float(def.duration), 0.58)

# Back up only as far as the sampled limbs and tool require. The close eye
# for a dagger should not crop the tip of a greatsword's overhead load.
func _frame_proof(side: int, pose: Dictionary, data: Dictionary) -> void:
	var eye := lanes[side].get_node("Eye") as Camera3D
	var points: Array = pose.j.values()
	points.append(pose.j.anchor + Vector3.UP * 0.26 * row.height)
	for tool in data.tools:
		points.append(Vector3(tool.tip[0], tool.tip[1], tool.tip[2]))
	for adjust in 12:
		var fits := true
		for p: Vector3 in points:
			if eye.is_position_behind(p) or not Rect2(12, 34, 456, 430).has_point(eye.unproject_position(p)):
				fits = false
				break
		if fits: return
		eye.global_position += eye.global_basis.z * 0.16 * row.height
	_fail("landmark outside proof frame " + str(side))

func _capture(column: int) -> void:
	row.samples[column].draw = Engine.get_frames_drawn()
	var image := root.get_texture().get_image()
	if image == null or image.is_empty():
		_fail("missing rendered frame")
		return
	image.resize(576, 288, Image.INTERPOLATE_LANCZOS)
	if plates == null: plates = Image.create_empty(image.get_width() * 3, image.get_height(), false, image.get_format())
	plates.blit_rect(image, Rect2i(Vector2i.ZERO, image.get_size()), Vector2i(column * image.get_width(), 0))
	if column == 2:
		row.image = str(row.key) + ".png"
		if plates.save_png(out.path_join(row.image)) != OK: _fail("could not save triptych")

func _xyz(v: Vector3) -> Array:
	return [snappedf(v.x, 0.0001), snappedf(v.y, 0.0001), snappedf(v.z, 0.0001)]

# Read the imported bones (including finger roots), not IK targets or synthetic
# animation scores. Parent-local rotations isolate wrist twist from a moving
# elbow; the global palm direction independently catches a hand folded back
# over a perfectly connected forearm. All clearance gates use model metres.
func _pose(rig) -> Dictionary:
	var sk := rig.skeleton as Skeleton3D
	if not is_instance_valid(sk) or not sk.is_visible_in_tree(): return {}
	var joints: Dictionary = rig.get_joint_positions()
	for point: Vector3 in joints.values():
		if not point.is_finite(): return {}
	var local := {}
	var world := {}
	var rest := {}
	for side in ["left", "right"]:
		var suffix := "_l" if side == "left" else "_r"
		for name in ["upperarm", "lowerarm", "hand", "middle_01"]:
			var bone := sk.find_bone(name + suffix)
			if bone < 0: return {}
			var xf: Transform3D = sk.global_transform * sk.get_bone_global_pose(bone)
			if not xf.is_finite() or absf(xf.basis.determinant()) < 0.00001: return {}
			var key: String = side + "_" + name
			world[key] = xf
			local[key] = sk.get_bone_pose_rotation(bone).normalized()
			rest[key] = sk.get_bone_rest(bone).basis.orthonormalized().get_rotation_quaternion()
	return {"j": joints, "world": world, "local": local, "rest": rest}

func _travel(a: Dictionary, b: Dictionary) -> float:
	var delta := 0.0
	for key in a.local:
		# A busy off hand cannot vouch for a frozen attacking hand.
		if action != "shoot" and not str(key).begins_with("left_" if action == "bash" or hand == "left" else "right_"): continue
		if not str(key).ends_with("middle_01"):
			delta = maxf(delta, rad_to_deg(a.local[key].angle_to(b.local[key])))
	return delta

func _limit(side: int, key: String, value: float, bound: float, minimum := false) -> void:
	var worst: Dictionary = row.extrema[side]
	var old: float = worst.get(key, {}).get("value", INF if minimum else -INF)
	if (value < old if minimum else value > old):
		worst[key] = {"value": snappedf(value, 0.0001), "tick": tick}
	if not is_finite(value) or (value < bound if minimum else value > bound):
		_fail(("owner/" if side == 0 else "replica/") + key, "%.4f (limit %.4f)" % [value, bound])

func _measure(side: int, pose: Dictionary) -> Dictionary:
	var rig = actors[side].rig
	var scale_m := float(rig.body_scale())
	var j: Dictionary = pose.j
	var old: Dictionary = previous[side]
	var m := {"state": str(rig.phase), "clock": snappedf(float(rig._phase_time), 0.0001), "arms": {}}
	var sole_low := minf(j.left_foot.y, j.right_foot.y) / scale_m
	var sole_high := maxf(j.left_foot.y, j.right_foot.y) / scale_m
	_limit(side, "sole_low_m", sole_low, -0.05, true)
	_limit(side, "unplanted_pair_m", sole_low, 0.12)
	# The one-hand throw plays the imported overhead_one_hand: its authored
	# airborne leg kick is not a planted sole. Demand a support foot as above,
	# and keep the free sole below the pelvis, not below an idle boot height.
	var free_limit := 0.30
	if action == "throw" and not rig.swings_two_handed():
		free_limit = (float(j.left_hip.y) + float(j.right_hip.y)) * 0.5 / scale_m
	_limit(side, "sole_high_m", sole_high, free_limit)
	m.soles_y = [j.left_foot.y, j.right_foot.y]
	var arm_gap := INF
	for a in [[j.left_shoulder, j.left_elbow], [j.left_elbow, j.left_wrist]]:
		for b in [[j.right_shoulder, j.right_elbow], [j.right_elbow, j.right_wrist]]:
			var pts := Geometry3D.get_closest_points_between_segments(a[0], a[1], b[0], b[1])
			arm_gap = minf(arm_gap, pts[0].distance_to(pts[1]))
	_limit(side, "interarm_clear_m", arm_gap / scale_m, 0.024, true)
	m.arm_gap_m = arm_gap
	for wrist in ["left", "right"]:
		var elbow: Vector3 = j[wrist + "_elbow"]
		var joint: Vector3 = j[wrist + "_wrist"]
		var forearm := joint - elbow
		var palm: Vector3 = pose.world[wrist + "_middle_01"].origin - joint
		if minf(palm.length(), forearm.length()) < 0.008: _fail("collapsed arm " + wrist)
		var fold := rad_to_deg(forearm.angle_to(palm))
		_limit(side, wrist + "_fold_deg", fold, 110.0)
		_limit(side, wrist + "_elbow_step_m", elbow.distance_to(old.j[wrist + "_elbow"]) / scale_m, 0.25)
		_limit(side, wrist + "_elbow_floor_m", elbow.y / scale_m, 0.12, true)
		var arm := {"elbow": _xyz(elbow), "wrist": _xyz(joint), "fold_deg": snappedf(fold, 0.1)}
		for segment in ["lowerarm", "hand"]:
			var key: String = wrist + "_" + segment
			var rot: Quaternion = pose.local[key]
			var deviation := rad_to_deg(rot.angle_to(pose.rest[key]))
			var step := rad_to_deg(rot.angle_to(old.local[key]))
			_limit(side, key + "_rest_deg", deviation, 155.0 if segment == "hand" else 172.0)
			_limit(side, key + "_step_deg", step, 65.0)
			arm[segment + "_rest_deg"] = snappedf(deviation, 0.1)
			arm[segment + "_step_deg"] = snappedf(step, 0.1)
		m.arms[wrist] = arm
	m.tools = []
	if rig.weapon == "bow":
		var bow = rig.active_bow
		if not is_instance_valid(bow) or not bow.is_visible_in_tree():
			_fail("missing bow")
			return m
		var muzzle: Vector3 = bow.arrow_tip.global_position
		var rail: Vector3 = (muzzle - bow.nock.global_position).normalized()
		var grip: Vector3 = bow.grip.global_position
		var left_gap := grip.distance_to(rig.bow_hand.global_position) / scale_m
		_limit(side, "bow_grip_m", left_gap, 0.065)
		var bow_axis: Vector3 = -bow.global_basis.z.normalized() if rig.is_crossbow() else bow.global_basis.y.normalized()
		_tool_read(side, m, pose, "left", grip, muzzle, bow_axis)
		if rig.is_crossbow():
			var trigger: Vector3 = bow.to_global(Bow.CB_TRIGGER)
			_limit(side, "trigger_grip_m", trigger.distance_to(rig.string_hand.global_position) / scale_m, 0.12)
		elif rig.phase in ["DRAWING", "HOLDING"] and rig.draw_amount >= 0.7:
			_limit(side, "string_contact_m", bow.nock.global_position.distance_to(rig.string_hand.global_position) / scale_m, 0.11)
		if rig.phase in ["DRAWING", "HOLDING"] and rig.draw_amount >= 0.7:
			_limit(side, "shaft_aim_cos", rail.dot((aim - muzzle).normalized()), 0.65, true)
	else:
		for wrist in (["right", "left"] if rig.weapon == "dual" else ["right"]):
			var prop: Node3D = rig._left_blade_node() if wrist == "left" else (rig.active_staff if rig.staff_active else (rig.active_dagger if rig.weapon == "dagger" else rig.active_sword))
			if not is_instance_valid(prop) or not prop.is_visible_in_tree():
				# T_RELEASE intentionally stows the in-hand copy; a real, observed
				# projectile must have replaced it. Never sample a hidden blade.
				if rig.phase == "T_RELEASE" and birth >= 0:
					m.released = true
				else: _fail("missing visible " + wrist + " tool on " + str(side))
				continue
			var base: Vector3 = rig.get_blade_base(wrist)
			var tip: Vector3 = rig.get_blade_tip(wrist)
			var axis := (tip - base).normalized()
			var xf: Transform3D = pose.world[wrist + "_hand"]
			var socket: Transform3D = xf * (rig._sword_grip_left if wrist == "left" else rig._sword_grip)
			var grasp := prop.global_position
			if rig.staff_active: grasp = Geometry3D.get_closest_point_to_segment(socket.origin, base, tip)
			_limit(side, wrist + "_grip_error_m", grasp.distance_to(socket.origin) / scale_m, 0.11)
			_limit(side, wrist + "_grip_axis_cos", axis.dot(-socket.basis.z.normalized()), 0.70, true)
			_tool_read(side, m, pose, wrist, grasp, tip, axis)
			if rig.swings_two_handed() and rig.is_melee() and rig.in_strike_window("right"):
				var handle_a: Vector3 = base if rig.staff_active else prop.global_position
				var handle_b: Vector3 = tip if rig.staff_active else prop.to_global(Vector3(0, 0, 0.31))
				var support: Vector3 = rig.bow_hand.global_position
				var near := Geometry3D.get_closest_point_to_segment(support, handle_a, handle_b)
				_limit(side, "support_grip_m", support.distance_to(near) / scale_m, 0.085)
		if rig.shield_equipped:
			var board: Node3D = rig.active_shield
			if is_instance_valid(board) and board.is_visible_in_tree():
				var normal := -board.global_basis.z.normalized()
				var radius := float(board.call("radius")) * scale_m
				var bottom := board.global_position.y - radius * sqrt(maxf(0, 1.0 - normal.y * normal.y))
				_limit(side, "board_floor_m", bottom / scale_m, -0.03, true)
				_tool_read(side, m, pose, "left", board.global_position, board.global_position, normal)
			else: _fail("missing visible shield")
	return m

func _tool_read(side: int, sample: Dictionary, pose: Dictionary, wrist: String, grip: Vector3, tip: Vector3, axis: Vector3) -> void:
	var elbow: Vector3 = pose.j[wrist + "_elbow"]
	var joint: Vector3 = pose.j[wrist + "_wrist"]
	var palm: Vector3 = pose.world[wrist + "_middle_01"].origin - joint
	if not grip.is_finite() or not tip.is_finite() or not axis.is_normalized():
		_fail("invalid tool frame on " + str(side))
	_limit(side, "tip_floor_m", tip.y / row.height, -0.035, true)
	sample.tools.append({"wrist": wrist, "grip": _xyz(grip), "tip": _xyz(tip), "axis": _xyz(axis),
		"axis_palm_deg": snappedf(rad_to_deg(axis.angle_to(palm)), 0.1),
		"axis_forearm_deg": snappedf(rad_to_deg(axis.angle_to(joint - elbow)), 0.1)})
