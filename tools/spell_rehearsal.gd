extends SceneTree
## Render on a real display via `python tools/spell_rehearsal.py`. The launcher
## isolates *autoload startup* as well as later writes, and fixes the frame rate.
## No direct VFX calls: the same body, equipment, runner, scene cue receiver,
## projectile physics, stage, light and shoulder eye that a run uses.

const Body = preload("res://scripts/warband/warband_body.gd")
const Rules = preload("res://scripts/ability_rules.gd")
const ActorRig = preload("res://scripts/archer.gd")
const State = preload("res://scripts/player_state.gd")
const Receiver = preload("res://scripts/warband/warband_abilities.gd")
const Stage = preload("res://scripts/roguelite/roguelite_stage.gd")
const Air = preload("res://scripts/world/environment_kit.gd")
const Shoulder = preload("res://scripts/warband/possession_camera.gd")
const Arrow = preload("res://scripts/arrow.gd")
const Bolt = preload("res://scripts/spell_projectile.gd")
const Ray = preload("res://scripts/fire_ray.gd")
const SEED := 38171
const ARMOUR := {"head": 0, "chest": 0, "hands": 1, "legs": 0, "feet": 0}
const OTHER_ARMOUR := {"head": 2, "chest": 1, "hands": 1, "legs": 1, "feet": 1}
const NO_NEIGHBOURS := []
const Band = preload("res://scripts/warband/warband_state.gd")
const Soul = preload("res://scripts/warband/possession_controller.gd")
const OVERHEAD := "greatsword_overhead"
const Attack = preload("proc_rehearsal.gd")
var observed_runner
const HZ := 60

# Exactly one owner steps the real player clock, before the rig/flight clocks.
class Take extends Node3D:
	var roguelite # No run upgrades or session. The stage still owns all impacts.
	var caster: Body
	var other: Body
	var orbit: Shoulder
	var aim := Vector3.ZERO
	var pack: Band
	var soul: Soul

	func _physics_process(delta: float) -> void:
		if caster == null:
			return
		orbit.begin_physics_step()
		caster.combat.set_aim(aim)
		if soul != null: caster.accept_network_input(Vector2.ZERO, false)
		caster.step(delta, NO_NEIGHBOURS, Engine.get_physics_frames())
		if other != null:
			other.step(delta, NO_NEIGHBOURS, Engine.get_physics_frames())

var world := Node3D.new()
var stage := Stage.new()
var orbit := Shoulder.new()
var side_eye := Camera3D.new()
var take: Take
var receiver: Receiver
var overlay: Label
var out := ""
var row := {}
var rows: Array[Dictionary] = []
var captured := {}
var at_press := 0
var tick_at_contact := -1
var impact_point := Vector3.ZERO
var first_born := -1
var flight: Node3D
var range_shot := false
var debug_ui := false
var motion_view := false
var motion_start := Vector3.ZERO
var frame_no := -1
var error := ""
var wall := Vector3.ZERO
var energy_review := false
var partner_hp := 0.0
var press_feet := Vector3.ZERO
var biome := "arena"

func _initialize() -> void:
	RenderingServer.frame_post_draw.connect(func(): frame_no += 1)
	node_added.connect(_mask_motion_ink)
	call_deferred("_run")

func _run() -> void:
	out = OS.get_environment("IRONWOOD_REHEARSAL_OUT")
	var sandbox := OS.get_environment("IRONWOOD_REHEARSAL_PROFILE").replace("\\", "/").simplify_path()
	var user_dir := OS.get_user_data_dir().replace("\\", "/").simplify_path()
	if DisplayServer.get_name() == "headless" or sandbox.is_empty() or out.is_empty() \
			or not user_dir.to_lower().begins_with(sandbox.to_lower() + "/"):
		push_error("Use python tools/spell_rehearsal.py: rendered viewport and isolated user profile required")
		await _finish(2)
		return
	energy_review = OS.get_environment("IRONWOOD_REHEARSAL_ENERGY") == "1"
	biome = OS.get_environment("IRONWOOD_REHEARSAL_BIOME")
	if biome.is_empty(): biome = "arena"
	if biome not in ["arena", "wilderness", "caves"]:
		push_error("Unknown rehearsal biome: " + biome)
		await _finish(2)
		return
	var ids: Array[String] = []
	for id in Rules.performed_ids():
		if not Rules.families_of(Rules.by_id(id)).has(Rules.TYPE_UNARMED): ids.append(id)
	ids.append_array(["bandage", "healing_potion"])
	if energy_review: ids.append(OVERHEAD)
	var catalog := ids.duplicate()
	ids = _selection("IRONWOOD_REHEARSAL_IDS", ids)
	var possible_views: Array[String] = ["three_quarter", "shoulder", "motion"]
	if energy_review: possible_views.assign(["energy"])
	var views := _selection("IRONWOOD_REHEARSAL_VIEWS", possible_views)
	if not error.is_empty() or DirAccess.make_dir_recursive_absolute(out) != OK:
		push_error("Bad capture configuration: " + error)
		await _finish(2)
		return
	seed(SEED)
	debug_ui = OS.get_environment("IRONWOOD_REHEARSAL_UI") == "1"
	root.get_node("PerfOverlay").set_open(false)
	root.get_node("PerfOverlay").set_process_input(false)
	root.get_node("PlayerState").save_path = sandbox.path_join("purse.json")
	root.get_node("Warband").save_path = sandbox.path_join("band.json")
	root.get_node("Roguelite").save_path = sandbox.path_join("run.json")
	root.get_node("Audio").set_music_muted(true) # movie gets diegetic sound, not the menu score
	root.add_child(world)
	current_scene = world
	world.add_child(stage)
	stage.build(biome, SEED, 0)
	var air := Air.new()
	world.add_child(air)
	stage.apply_lighting(air)
	world.add_child(orbit)
	world.add_child(side_eye)
	side_eye.fov = 48.0
	wall = stage.global_position + Vector3(0, 1.5, -stage.radius + 3.0)
	if biome != "arena":
		await physics_frame
		await physics_frame
		var from := stage.floor_point(Vector2.ZERO) + Vector3.UP * 1.5
		var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.FORWARD * 90.0, 1)
		var contact := stage.get_world_3d().direct_space_state.intersect_ray(query)
		if contact.is_empty():
			push_error("No authored terrain contact along the rehearsal lane")
			await _finish(2)
			return
		wall = contact.position
	Body.god_mode = not energy_review
	if debug_ui:
		overlay = Label.new()
		root.add_child(overlay)
		overlay.position = Vector2(22, 18)
		overlay.add_theme_constant_override("outline_size", 5)
	for id in ids:
		for view in views:
			await _shoot(id, view)
			if is_instance_valid(take):
				orbit.clear()
				take.queue_free()
				await process_frame
				await process_frame
			if not error.is_empty():
				push_error("%s/%s: %s" % [id, view, error])
				await _finish(1)
				return
			rows.append(row)
			print("REHEARSAL_TAKE ", id, " ", view, " ", row.samples)
	var file := FileAccess.open(out.path_join("manifest.json"), FileAccess.WRITE)
	if file == null:
		push_error("Cannot write rehearsal manifest")
		await _finish(1)
		return
	file.store_string(JSON.stringify({"fps": HZ, "seed": SEED, "stage": biome,
		"catalog": catalog, "resolution": [root.size.x, root.size.y], "takes": rows}, "\t"))
	file.close()
	print("REHEARSAL_OK ", out)
	await _finish(0)

func _selection(key: String, choices: Array[String]) -> Array[String]:
	var raw := OS.get_environment(key).strip_edges()
	if raw.is_empty():
		return choices
	var list: Array[String] = []
	for word in raw.split(","):
		var id := word.strip_edges()
		if id not in choices or id in list:
			error = "Unknown or repeated %s: %s" % [key, id]
			return []
		list.append(id)
	return list

func _finish(code: int) -> void:
	if is_instance_valid(world) and world.is_inside_tree():
		world.queue_free()
		await process_frame
		await process_frame
	Body.god_mode = false
	await root.get_node("Audio").finish_playback()
	quit(code)

func _spawn(at: Vector3, slot: int) -> Body:
	var body := Body.new()
	body.slot = slot
	body.authoritative = true
	body.is_local = slot == 0
	take.add_child(body)
	body.configure(slot + 1, "Champion" if slot == 0 else "Partner", at)
	body.combat.target_mask = 2
	if slot != 0:
		body.collision_layer = 2
		# Omit the opponent's floating nameplate from a clean take, not the rig.
		if not debug_ui:
			body._label.layers = 0
	return body

## Stage the equipped actor through the same personal field inventory as a run.
func _seat(id: String, family: String, main: String, off: String, start: Vector3) -> Body:
	var band := take.pack
	var gear := {"main": main, "off": off}
	for piece in ARMOUR:
		gear[piece] = ("armor_mail_" if piece == "hands" else "armor_leather_") + str(piece)
	band.reset_state()
	var player_id := band.ensure_host_player()
	band.enter_field(player_id)
	for slot in gear:
		if str(gear[slot]).is_empty(): continue
		var piece_id := str(gear[slot])
		var fitted := band.grant_gear(player_id, piece_id)
		if fitted.ok: fitted = band.equip_player(player_id, str(slot), piece_id)
		if not fitted.get("ok", false):
			error = "Cannot fit rehearsal kit: " + str(fitted)
			return null
	if Rules.is_starter(id) and id != str(Rules.STARTER_BY_FAMILY.get(family, "")):
		var chosen := band.choose_starter(player_id, main, id)
		if not chosen.get("ok", false):
			error = "Starter assignment refused: " + str(chosen)
			return null
	take.soul = Soul.new()
	take.soul.input_enabled = false
	take.soul.auto_simulate = false
	take.soul.camera_rig = orbit
	take.add_child(take.soul)
	take.soul.setup(band, null, take)
	var actor := take.soul.spawn_player(take.soul.local_peer_id, player_id, start, true)
	if actor == null or take.soul.player_of(actor) != player_id:
		error = "Could not spawn the equipped player"
		return null
	actor.combat.target_mask = 2
	actor._label.layers = 0
	row["player_id"] = player_id
	row["peer_id"] = take.soul.local_peer_id
	return actor

func _shoot(id: String, view: String) -> void:
	var def := Rules.by_id(id)
	var ordinary := energy_review and id == OVERHEAD
	if ordinary:
		# Camera and shot metadata only. Never register this row or feed it to the runner.
		def = {"name": "Greatsword overhead", "item": "sword_great", "duration": 0.0}
	var family := Rules.type_of(def)
	var kind := str(def.get("effect", {}).get("kind", ""))
	var dose := str(def.get("consume", ""))
	var bow := family == Rules.TYPE_BOW
	range_shot = bow or kind in ["projectile", "beam"]
	var main := str(def.get("item", ""))
	var off := ""
	if family == Rules.TYPE_SHIELD:
		off = main
		main = "sword_arming"
	elif family == Rules.TYPE_ANY and not ordinary:
		main = "sword_short"
	# Leave six real physics steps after the socket, including the fastest
	# longbow's speed modifier. Never slow a projectile to manufacture a still.
	var lane_z := -21.6 if biome == "arena" else wall.z - stage.global_position.z + 8.6
	if bow:
		var bow_profile: Dictionary = ActorRig.BOW_DATA[int(State.ITEMS[main].index)]
		var speed := float(bow_profile.speed) * float(def.effect.get("arrow_speed_scale", 1.0))
		lane_z = wall.z - stage.global_position.z + maxf(6.4, 1.6 + speed * 6.0 / HZ)
	var start := stage.floor_point(Vector2(0, lane_z if range_shot else -8.5))
	motion_view = view == "motion"
	motion_start = start
	row = {"id": id, "view": view, "main": main, "off": off, "samples": [], "events": []}
	if energy_review:
		row["outcome"] = {"struck": 0, "paid_ticks": [], "launches": 0, "wall_hits": 0,
			"forward_m": 0.0, "apex_m": 0.0, "ward_peak_s": 0.0, "verified": false}
		row["pose_track"] = []
	if motion_view: row["pose_track"] = []
	first_born = -1
	flight = null
	tick_at_contact = -1
	captured.clear()
	seed(SEED + Rules.index_of(id))
	take = Take.new()
	take.name = "RehearsalTake"
	take.process_physics_priority = -10
	take.pack = root.get_node("Warband")
	take.orbit = orbit
	world.add_child(take)
	var actor := _seat(id, family, main, off, start) if energy_review else _spawn(start, 0)
	if actor == null: return
	take.caster = actor
	if not energy_review:
		actor.rig.apply_loadout(State.build_loadout(main, off, ARMOUR))
	Attack.prepare(actor, "" if ordinary or not dose.is_empty() else id, main, int(row.get("player_id", 1)))
	actor.rig.global_rotation.y = 0.0
	if actor.rig.skeleton == null or (dose.is_empty() and not ordinary and not Rules.fits_rig(def, actor.rig)):
		error = "Rig or equipped kit does not fit the definition"
		return
	take.aim = wall if range_shot else start + Vector3(0, 1.3, -12)
	if id == "grave_bloom":
		# Open the four-metre flower high on the real 4.8 m pier instead of
		# burying its lowest petals below the stage's floor.
		take.aim += Vector3.UP * 2.65
	if Rules.is_melee(def) or ordinary or (energy_review and kind == "beam"):
		var distance := 4.0 if id == "backstab" else 1.2
		if id == "lunge_thrust": distance = 5.4
		if id == "shield_charge": distance = 3.7
		if id == "reedwake": distance = 3.2
		if energy_review:
			# Put the guard inside both strikes, but ahead of the driving
			# shoulder. Neither angle nor a damage radius stages a second hit.
			if id == "shield_charge": distance = 4.95
			if id == "needle_rush": distance = 2.38
			if id == "tidegate": distance = 1.9
			if kind == "beam": distance = 3.5
		take.other = _spawn(start + Vector3.FORWARD * distance, 1)
		take.other.rig.apply_loadout(State.build_loadout("sword_arming", "", OTHER_ARMOUR))
		take.other.rig.global_rotation.y = PI
		take.other.combat.set_aim(start + Vector3.UP * 1.4)
		if kind != "beam": take.aim = take.other.global_position + Vector3.UP * 1.15
		if energy_review:
			take.other.max_health = 1000.0
			take.other.health = take.other.max_health
			take.other.struck_by.connect(_on_struck)
		if motion_view: take.other.hide() # The target still receives every normal cue/contact.
	elif energy_review and kind == "projectile" and float(def.effect.get("radius", 0.0)) > 0.0:
		# The real missile still reaches terrain. A standing partner beside its
		# line takes the booked splash, making the target flash observable too.
		var nearby := wall + Vector3(1.2, 0, 0.8)
		var local := stage.to_local(nearby)
		var support := stage.floor_point(Vector2(local.x, local.z))
		if not support.is_finite():
			error = "No supported splash witness beside the authored contact"
			return
		take.other = _spawn(support, 1)
		take.other.rig.apply_loadout(State.build_loadout("sword_arming", "", OTHER_ARMOUR))
		take.other.max_health = 1000.0
		take.other.health = 1000.0
		take.other.struck_by.connect(_on_struck)
	receiver = Receiver.new()
	take.add_child(receiver)
	receiver.setup(take, null)
	receiver.bind_body(actor)
	receiver.child_entered_tree.connect(_on_missile)
	actor.ability.cue.connect(_on_cue)
	_watch_ability(actor.ability)
	orbit.yaw = 0.0
	orbit.pitch = 0.08 if range_shot else 0.19
	orbit.follow(actor, true)
	if view == "shoulder": orbit.camera.make_current()
	else: side_eye.make_current()
	if debug_ui: overlay.text = "%s   /   %s" % [def.name, view]
	_frame_camera()
	if energy_review:
		# A short cut from black outside the edit bounds gives the AVI its own
		# observable time origin, independent of splash/driver startup frames.
		var curtain := ColorRect.new()
		root.add_child(curtain)
		curtain.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		curtain.color = Color.BLACK
		for lead in 6: await RenderingServer.frame_post_draw
		curtain.hide()
		curtain.queue_free()
		row["start_draw"] = frame_no + 1
	for warm in (40 if energy_review else 18):
		await physics_frame
	if not actor.is_on_floor():
		error = "No floor under caster"
		return
	if bow and not actor.rig.is_crossbow() and not await _draw_shot(actor):
		error = "Could not reach full draw before release"
		return
	at_press = Engine.get_physics_frames()
	row["press_draw"] = frame_no + 1
	if energy_review:
		press_feet = actor.global_position
		row.outcome["stamina_before"] = actor.stamina
		row.outcome["ward_before_s"] = actor.ward_seconds
		if take.other != null:
			partner_hp = take.other.health
			row.outcome["partner_hp_before"] = partner_hp
	if ordinary:
		if not take.soul.act("melee", {"hand": "right", "variant": "overhead", "aim": take.aim}) \
				or not actor.rig.has_melee("right") or actor.ability.active:
			error = "Ordinary right-hand overhead refused"
			return
		def.duration = actor.rig.melee_seconds("right")
		row["input"] = "melee:right:overhead"
		_event("overhead_press")
	elif dose.is_empty():
		row["input"] = "shield_block" if Rules.on_shield_block(def) else "basic_attack"
		if not Attack.perform(actor, id) or not is_instance_valid(observed_runner) or observed_runner.active_id != id:
			error = "Combat action did not perform " + id
			return
		if id == "backstab" and not actor.has_meta("backstab_target"):
			error = "No live target under dagger crosshair"
			return
	else:
		actor.health = actor.max_health * 0.4
		take.pack.add_supply(dose, 1)
		actor.consume_completed.connect(func(kind_used: String):
			row["completed_dose"] = kind_used
			_event("completed_" + kind_used))
		if energy_review: row.outcome["hp_before"] = actor.health
		var used := take.soul.act("consume", dose) if energy_review else actor.try_consume(dose)
		if not used:
			error = "Body refused stocked medicine"
			return
	if energy_review: row.outcome["stamina_after_press"] = actor.stamina
	var cues: Array = def.get("cues", [])
	var rate := float(observed_runner.playback_rate) if is_instance_valid(observed_runner) else 1.0
	var first := 0.0 if cues.is_empty() else float(cues[0].at) / rate
	var last := 0.0 if cues.is_empty() else float(cues.back().at) / rate
	var channel := float(ActorRig.CONSUMABLE_DATA[dose].seconds) if not dose.is_empty() else 0.0
	var swung := false
	var interrupted := false
	var opened_at := -1
	# A missing cue, ground, missile, impact, cap or interrupt fails the take.
	# Never await a gameplay signal forever or substitute an idle screenshot.
	for _frame in (540 if energy_review else 300):
		_frame_camera()
		await RenderingServer.frame_post_draw
		var tick := Engine.get_physics_frames() - at_press
		if energy_review:
			if not captured.has("press"): _snap("press")
			_review_frame(actor, tick)
		if motion_view:
			_record_pose(actor, tick)
			var span := channel if not dose.is_empty() else float(def.duration)
			for timing: Vector2 in [Vector2(0.12, 0), Vector2(0.30, 1), Vector2(0.50, 2), Vector2(0.72, 3), Vector2(0.92, 4)]:
				if tick >= maxi(1, roundi(timing.x * span * HZ)):
					_snap(["load", "drive", "contact_pose", "follow", "recover"][int(timing.y)])
		if not dose.is_empty():
			if tick >= roundi(channel * HZ * 0.32): _snap("gather")
			if tick >= roundi(channel * HZ * 0.78): _snap("peak")
			if actor.consume_kind == "" and opened_at < 0:
				opened_at = tick
				_event("channel_end")
			if opened_at >= 0 and tick >= opened_at + 6 and row.get("completed_dose") == dose \
					and actor.health > actor.max_health * 0.4:
				_snap("after")
		elif kind == "beam":
			if tick >= maxi(1, roundi(first * HZ * 0.68)): _snap("opening")
			var beams := receiver.beams()
			if not beams.is_empty():
				var ray: Ray = beams[0]
				if ray._touches_wall and is_instance_valid(ray._wall_ink) and ray._wall_ink.visible \
						and absf(ray.beam_hit.z - wall.z) < 1.4 and tick >= first_born + (28 if energy_review else 10) and not swung:
					_event("capped", {"length": ray.beam_length})
					_snap("capped")
					# Sample a real clear lane: the arena's narrow pier direction can
					# still hit the enclosing berm or cave wall in a biome rehearsal.
					take.aim = _open_beam_aim(ray)
					if not take.aim.is_finite(): return
					if view == "shoulder": orbit.yaw = -0.28
					swung = true
					opened_at = tick
				elif swung and tick > opened_at + 11 and not ray._touches_wall \
						and is_instance_valid(ray._wall_ink) and not ray._wall_ink.visible \
						and is_equal_approx(ray.beam_length, ray.reach) and not interrupted:
					_event("uncapped", {"length": ray.beam_length})
					_snap("uncapped")
					actor.combat.stagger(0.28)
					_event("interrupt")
					interrupted = true
					opened_at = tick
			elif interrupted and not actor.ability.active and tick >= opened_at + 5:
				_snap("after")
		elif range_shot:
			if first > 0 and tick >= roundi(first * HZ * 0.68): _snap("gather")
			if first_born >= 0 and tick >= first_born and not captured.has("release"):
				_snap("release")
			if is_instance_valid(flight) and tick_at_contact < 0 and tick > first_born \
					and flight.global_position.z <= lerpf(start.z, wall.z, 0.45):
				_snap("flight")
			if not bow and tick_at_contact >= 0: _snap("contact")
			if tick_at_contact >= 0 and tick >= tick_at_contact + (3 if bow else 5): _snap("impact")
			if tick_at_contact >= 0:
				var age := tick - tick_at_contact
				# Sample each contact relative to the actual collision, not the
				# release clock. The flower unfurls well after the molten blast.
				var peak_age := 36 if id == "grave_bloom" else (8 if id == "fireball" else 11)
				if not bow and age >= peak_age: _snap("peak")
				if age >= (15 if bow else peak_age + (20 if id == "grave_bloom" else 10)) and tick >= roundi(last * HZ) and (id != "fireball" or not _mesh_fx_active()): _snap("after")
		elif ordinary:
			if actor.rig.melee_progress_for("right") >= 0.30: _snap("opening")
			if not row.outcome.paid_ticks.is_empty(): _snap("peak")
			if not actor.rig.has_melee("right"): _snap("after")
		else:
			if tick >= maxi(1, roundi(first * HZ * 0.70)): _snap("gather" if first > 0 else "opening")
			# Catch the first performed stroke separately from the return. A
			# still taken only after the last cue cannot show the two faces.
			if cues.size() > 1 and tick >= roundi(first * HZ) + 3 and tick < roundi(last * HZ):
				_snap("first_stroke")
			if not row.events.is_empty() and tick >= roundi(last * HZ) + 6:
				if kind != "ward" or actor.ward_seconds > 0.0: _snap("peak")
			var after_tick := roundi(last * HZ) + (32 if kind == "ward" else 16)
			if id in ["dash", "charge"]: after_tick = ceili(float(def.duration) * HZ) + 2
			if tick >= after_tick and (id != "ground_breaker" or not _mesh_fx_active()): _snap("after")
		if not error.is_empty(): return
		if captured.has("after"):
			var expected := ["gather", "peak", "after"]
			if kind == "beam": expected = ["opening", "capped", "uncapped", "after"]
			elif range_shot:
				expected = ["release", "flight", "impact", "after"]
				if first > 0: expected.append("gather")
				if not bow: expected.append("peak")
			elif first == 0.0 and dose.is_empty(): expected[0] = "opening"
			for key in expected:
				if not captured.has(key): error = "Missing live sample: " + str(key)
			if not cues.is_empty() and row.get("cue_count", 0) != cues.size(): error = "Missed runner cue"
			if id == "backstab" and start.distance_to(actor.global_position) < 2.0: error = "Blink failed"
			# Leave a clean tail on real-time/Movie Maker segments. Don't restart
			# a body halfway through its active animation just because a still landed.
			var finish := ceili(float(def.duration) * HZ) + 9 if motion_view else 0
			if error.is_empty() and (actor.ability.active or tick < maxi(opened_at + 12, finish)):
				await process_frame
				continue
			if energy_review and error.is_empty():
				# Observe full healing (including a band's gradual dressing), not just a completion puff.
				if not dose.is_empty() and actor._heal_remaining > 0.01:
					await process_frame
					continue
				if not row.has("action_end_draw"):
					row["action_end_draw"] = frame_no
					_verify_review(actor, def, kind, dose, ordinary)
					if not error.is_empty(): return
				if frame_no < int(row.action_end_draw) + 30:
					await process_frame
					continue
				_snap("tail")
			row["end_draw"] = frame_no
			return
		await process_frame
	error = "Timed out at ticks=%d, events=%s, samples=%s" % [Engine.get_physics_frames()-at_press, row.events, captured.keys()]

func _mesh_fx_active() -> bool:
	for effect in get_nodes_in_group(&"mesh_vfx_assemblies"):
		if is_instance_valid(effect) and not effect.is_queued_for_deletion() and take.is_ancestor_of(effect): return true
	return false


## Leave the arena, equipment, hit decisions and clocks alone. Only hide
## the painted meshes so the fighter cannot be carried by a flash of art.
func _mask_motion_ink(node: Node) -> void:
	if energy_review and node is Node3D:
		# Silence only hit receipts and gore, never the lesson's own ink or the target reaction.
		if node is Label3D or node.name in [&"BloodField", &"BloodCoating", &"BloodSoak", &"BloodSmear", &"BloodSpray"]:
			(node as Node3D).hide()
	if not motion_view or not node is GeometryInstance3D: return
	var mat := (node as GeometryInstance3D).material_override as ShaderMaterial
	if mat != null and mat.shader != null and mat.shader.resource_path.begins_with("res://scripts/vfx/"):
		(node as GeometryInstance3D).layers = 0

func _record_pose(actor: Body, tick: int) -> void:
	var j: Dictionary = actor.rig.get_joint_positions()
	var hips: Vector3 = (j.right_hip + j.left_hip) * 0.5
	var hip_line: Vector3 = j.right_hip - j.left_hip
	var shoulders: Vector3 = j.right_shoulder - j.left_shoulder
	var track: Array = row.pose_track
	if not track.is_empty() and tick == track.back()[0]: return
	# Metres relative to the take's original floor; yaw angles stay in radians
	# (unwrap adjacent samples before measuring the axeman's full revolution).
	var hip := hips - motion_start
	var left: Vector3 = j.left_foot - motion_start
	var right: Vector3 = j.right_foot - motion_start
	track.append([tick, actor.global_position.y - motion_start.y, hip.x, hip.y, hip.z,
		atan2(hip_line.z, hip_line.x), atan2(shoulders.z, shoulders.x),
		left.x, left.y, left.z, right.x, right.y, right.z, actor.is_on_floor()])

func _on_struck(attacker: Node3D) -> void:
	if attacker != take.caster:
		error = "Partner struck by a body other than the possessed caster"
		return
	row.outcome.struck += 1
	_event("struck_by_caster", {"partner_hp_before": take.other.health})

func _review_frame(actor: Body, tick: int) -> void:
	_record_pose(actor, tick)
	var evidence: Dictionary = row.outcome
	if rig_owns_action(actor) and not evidence.has("performance_clip"):
		evidence.performance_clip = actor.rig.current_clip()
		if is_instance_valid(observed_runner) and observed_runner.layered:
			evidence.primary_spell = Rules.primary_starter(actor.rig)
	var feet := actor.global_position - press_feet
	evidence.forward_m = maxf(evidence.forward_m, -feet.z)
	evidence.ward_peak_s = maxf(evidence.ward_peak_s, actor.ward_seconds)
	if feet.y > float(evidence.apex_m):
		evidence.apex_m = feet.y
		evidence["apex_tick"] = tick
		evidence["apex_draw"] = frame_no
	if not actor.is_on_floor() and not evidence.has("takeoff_tick"):
		evidence["takeoff_tick"] = tick
	elif actor.is_on_floor() and evidence.has("takeoff_tick") and not evidence.has("landing_tick"):
		evidence["landing_tick"] = tick
		evidence["landing_draw"] = frame_no
		_snap("landing")
	if not actor.is_on_floor() and float(evidence.apex_m) > 0.04 and feet.y < float(evidence.apex_m) - 0.001:
		_snap("apex")
	if take.other != null:
		var hp := take.other.health
		if hp < partner_hp:
			evidence.paid_ticks.append({"tick": tick, "draw": frame_no, "paid": partner_hp - hp, "hp": hp})
			_snap("paid_contact")
		partner_hp = hp

func rig_owns_action(actor: Body) -> bool:
	return actor.rig.is_ability() or actor.rig.is_melee() or actor.rig.is_consuming()

func _verify_review(actor: Body, def: Dictionary, kind: String, dose: String, ordinary: bool) -> void:
	var e: Dictionary = row.outcome
	var effect: Dictionary = def.get("effect", {})
	var cues: Array = def.get("cues", [])
	if not actor.alive or actor.downed or take.soul.active_body() != actor or Body.god_mode:
		error = "Lost live authority or possession"
	elif int(row.press_draw) - int(row.start_draw) < 30 or row.samples[0].draw != row.press_draw:
		error = "Missing pre-roll or press frame"
	elif not ordinary and dose.is_empty() and row.get("performed", "") != row.id:
		error = "Attack failed to perform the requested ability"
	if not error.is_empty(): return
	if take.other != null:
		var hits := 0
		for beat: Dictionary in cues:
			if beat.cue in ["arc", "ring", "wave", "stab"]: hits += 1
		if ordinary: hits = 1
		if kind == "beam": hits = 2 # At least two distinct paid physics ticks while held on the pier.
		if kind == "projectile" and float(effect.get("radius", 0.0)) > 0.0: hits = 1
		e["required_hits"] = hits
		e["partner_hp_after"] = take.other.health
		if hits == 0 or int(e.struck) < hits or e.paid_ticks.size() < hits or take.other.health >= float(e.partner_hp_before) \
				or not take.other.alive or take.other.downed:
			error = "Partner did not stay standing and pay every expected blow: " + str(e)
	if range_shot:
		var births := int(effect.get("shots", 1)) if kind in ["volley", "barrage"] else 1
		if int(e.launches) != births or (kind != "beam" and int(e.wall_hits) < 1):
			error = "Missing launched missile(s) or live masonry impact: " + str(e)
	if kind == "ward":
		e["ward_absorb"] = actor.ward_absorb
		e["ward_stamina_scale"] = actor.ward_stamina_scale
		if float(e.ward_before_s) > 0.0 or float(e.ward_peak_s) <= 0.0 or not is_equal_approx(actor.ward_absorb, float(effect.absorb)):
			error = "Ward never opened with its equipped definition"
	var intended: float = actor.ability.base_speed * float(def.get("speed_scale", 0.0)) * float(def.get("travel_seconds", 0.0))
	if intended > 0.0:
		e["intended_travel_m"] = intended
		if float(e.forward_m) < intended * 0.72: error = "Body failed to cover its committed lane: " + str(e)
	if def.has("strike_leap") and \
			(float(e.apex_m) < 0.04 or not e.has("landing_tick")):
		error = "No measurable takeoff, apex and landing"
	if not dose.is_empty():
		e["hp_after"] = actor.health
		e["healed"] = actor.health - float(e.hp_before)
		if row.get("completed_dose") != dose or float(e.healed) + 0.02 < float(ActorRig.CONSUMABLE_DATA[dose].heal):
			error = "Medicine failed to complete and deliver the heal: " + str(e)
	if ordinary and (actor.ability.activation_serial != 0 or not actor.rig.swings_two_handed()):
		error = "Not an ordinary two-hand cut"
	e.verified = error.is_empty()

func _frame_camera() -> void:
	if not side_eye.current: return
	if energy_review:
		var lane := float({"charge": 12.5, "dash": 12.5, "lunge_thrust": 6.0, "shield_charge": 5.0,
			"backstab": 5.2, "reedwake": 3.5, "needle_rush": 2.3, "tidegate": 2.0}.get(row.id, 1.1))
		# For missiles keep the whole lane in view *in perspective* rather
		# than making the archer a tiny figure at the edge of a broadside shot.
		if range_shot:
			var near_eye := motion_start + Vector3(-3.15,2.12,3.55)
			var mark := motion_start + Vector3(0,1.25,-2.75)
			if row.id == "grave_bloom": mark.y += 0.65
			side_eye.look_at_from_position(near_eye,mark)
			return
		if row.id in ["charge","dash"]:
			# Truck with the stride at constant height. The court markings and
			# the static eye height retain an honest reference for travel.
			var point := take.caster.global_position + Vector3(0,1.02,-0.65)
			side_eye.look_at_from_position(point+Vector3(-4.85,1.02,2.45),point)
			return
		var focus := motion_start + Vector3(0, 1.48, -lane * 0.5)
		var eye := Vector3(1.0, 0.17, 0.28).normalized()
		var reach := maxf(4.9, (lane + 3.8) / (2.0 * tan(deg_to_rad(side_eye.fov * 0.5)) * root.size.aspect()))
		# Lock both versions to the same floor line. Leave space above the
		# *raised tip* at apex as well as under the boots at landing.
		if row.id in [OVERHEAD, "heavy_swing", "meridian_fall", "executioner", "fault_stamp", "ground_breaker"]:
			focus.y += 0.35
			reach = maxf(reach, 5.65)
		if row.id in ["rim_hook","shield_charge","shield_shove","shield_bash","rebuke","shield_slam","tidegate"]:
			eye = Vector3(-1,0.27,0.48).normalized()
			if row.id == "shield_slam": reach = 5.4
		elif row.id in ["focus","ember_ward","energy_shield","stone_skin","bandage"]:
			eye = Vector3(-0.90,0.24,-0.88).normalized()
			focus = motion_start + Vector3.UP * 1.12
			reach = 3.60 if row.id == "bandage" else 4.15
		elif row.id == "healing_potion":
			eye = Vector3(1.0,0.12,-0.68).normalized()
			focus = motion_start+Vector3.UP*1.18
			reach = 3.55
		elif row.id in ["crosscut","three_strike","needle_rush","knife_work","moth_stitch"]:
			eye = Vector3(0.96,0.38,0.63).normalized()
		side_eye.look_at_from_position(focus + eye * reach, focus)
		return
	if motion_view:
		# A fixed broadside lens and floor line: do not ride the jump, yaw
		# with the spin, or dolly to the VFX when a missile strikes the wall.
		var focus := motion_start + Vector3(0.0, 1.28, -0.48 if row.id in ["tidegate", "reedwake"] else 0.0)
		side_eye.look_at_from_position(focus + Vector3(3.85, 0.22, 1.25), focus)
		return
	var feet := take.caster.global_position
	var focus := feet + Vector3(0, 1.12, -0.50 if is_instance_valid(take.other) else 0.0)
	var offset := Vector3(3.3, 1.45, -2.45)
	if range_shot:
		var end := wall
		if captured.has("capped") and not captured.has("after"):
			# The second half of the ray is still *in* the picture when it loses
			# the cap. Its world-space far end isn't the masonry any more.
			end = feet + (take.aim - feet).normalized() * 16.0
		focus = feet.lerp(end, 0.47) + Vector3.UP * 0.52
		offset = Vector3(5.3, 2.8, 2.9) * maxf(1.0, feet.distance_to(end) / 7.5)
		if tick_at_contact >= 0 and row.has("blast_radius"):
			var radius := float(row.blast_radius)
			if radius > 0.0:
				# Dolly round and out as the burst opens. Fit its full diameter
				# in the vertical FOV; don't change the spell's transform.
				var pan := smoothstep(0.0, 14.0, float(Engine.get_physics_frames() - tick_at_contact))
				focus = focus.lerp(impact_point, pan)
				var reach := radius * 1.15 / tan(deg_to_rad(side_eye.fov * 0.5))
				offset = offset.lerp(Vector3(0.48, 0.33, 0.81).normalized() * reach, pan)
	side_eye.look_at_from_position(focus + offset, focus, Vector3.UP)

func _event(beat: String, fields: Dictionary = {}) -> void:
	var event := {"beat": beat, "tick": Engine.get_physics_frames() - at_press, "draw": frame_no}
	if energy_review and Engine.is_in_physics_frame(): event.draw = frame_no + 1
	event.merge(fields)
	row.events.append(event)

func _draw_shot(actor: Body) -> bool:
	if not actor.combat.begin_draw(): return false
	for _frame in ceili(actor.rig.charge_seconds() * HZ) + HZ:
		await physics_frame
		if actor.rig.draw_amount >= 0.98: return true
	return false

func _watch_ability(runner) -> void:
	observed_runner = null
	runner.activated.connect(_record_activation.bind(runner))
	runner.layer_started.connect(func(layer):
		layer.activated.connect(_record_activation.bind(layer))
		layer.cue.connect(_on_cue))

func _record_activation(id: String, _definition: Dictionary, runner) -> void:
	if id == row.get("id", ""):
		observed_runner = runner
		row["performed"] = id

func _on_cue(_id: String, beat: String, index: int) -> void:
	if _id != row.get("id", ""): return
	if energy_review:
		var cues: Array = Rules.by_id(_id).get("cues", [])
		if index != int(row.get("cue_count", 0)) or index >= cues.size() or cues[index].cue != beat:
			error = "Unexpected runner beat/index for " + _id
	row["cue_count"] = int(row.get("cue_count", 0)) + 1
	_event(beat, {"index": index})

func _on_missile(node: Node) -> void:
	if not (node is Arrow or node is Bolt or node is Ray): return
	if node is Bolt and node.performance_id != row.get("id", ""): return
	if node is Ray and node.ability_id != row.get("id", ""): return
	if energy_review: row.outcome.launches += 1
	if first_born < 0:
		first_born = Engine.get_physics_frames() - at_press
		flight = node as Node3D
	_event("shaft" if node is Arrow else ("beam_birth" if node is Ray else "bolt"))
	if node is Arrow or node is Bolt:
		node.connect("impacted", _on_contact)

func _on_contact(_unit: bool, point: Vector3) -> void:
	if energy_review and (_unit or point.y < stage.global_position.y + 0.08): return
	# The real pier is a 1.2 m square solid around the painted column. Edge
	# shafts of a wide fan can miss; accept only an actual hit on the pier.
	if absf(point.z - wall.z) > 0.68 or absf(point.x - wall.x) > 0.68: return
	if energy_review: row.outcome.wall_hits += 1
	if tick_at_contact < 0: tick_at_contact = Engine.get_physics_frames() - at_press
	impact_point = point
	if flight is Bolt: row["blast_radius"] = (flight as Bolt).blast_radius
	_event("pier_contact", {"world_position": [point.x, point.y, point.z]})

func _snap(beat: String) -> void:
	if captured.has(beat) or not error.is_empty(): return
	var path := "%s_%s_%s.png" % [row.id, row.view, beat]
	var image := root.get_texture().get_image()
	if image == null or image.is_empty() or image.save_png(out.path_join(path)) != OK:
		error = "Cannot capture rendered viewport to " + path
		return
	captured[beat] = true
	var sample := {"beat": beat, "png": path, "draw": frame_no,
		"physics_tick": Engine.get_physics_frames() - at_press}
	if is_instance_valid(flight) and (flight is Arrow or flight is Bolt):
		var p := flight.global_position
		sample["missile_at"] = [p.x, p.y, p.z]
	row.samples.append(sample)

func _open_beam_aim(ray: Ray) -> Vector3:
	var horizontal := ray.beam_direction.slide(Vector3.UP).normalized()
	var query := PhysicsRayQueryParameters3D.create(ray.beam_origin, ray.beam_origin, 1)
	query.hit_from_inside = true
	for angle: float in [55.0, -55.0, 80.0, -80.0, 110.0, -110.0, 150.0, -150.0]:
		for lift: float in [0.0, 0.12, -0.12]:
			var direction := (horizontal.rotated(Vector3.UP, deg_to_rad(angle)) + Vector3.UP * lift).normalized()
			query.to = query.from + direction * (ray.reach + 1.5)
			if ray.get_world_3d().direct_space_state.intersect_ray(query).is_empty(): return query.to
	error = "No unobstructed full-range beam lane in the authored biome"
	return Vector3.INF
