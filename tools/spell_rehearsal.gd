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
const HZ := 60

# Exactly one owner steps the real player clock, before the rig/flight clocks.
class Take extends Node3D:
	var roguelite # No run upgrades or session. The stage still owns all impacts.
	var caster: Body
	var other: Body
	var orbit: Shoulder
	var aim := Vector3.ZERO
	var pack: Band

	func spend_arrow() -> bool:
		return pack.take_arrows(1) == 1

	func _physics_process(delta: float) -> void:
		if caster == null:
			return
		orbit.begin_physics_step()
		caster.combat.set_aim(aim)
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
	var ids := Rules.catalog_ids()
	ids.append_array(["bandage", "healing_potion"])
	ids = _selection("IRONWOOD_REHEARSAL_IDS", ids)
	var possible_views: Array[String] = ["three_quarter", "shoulder", "motion"]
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
	stage.build("arena", SEED, 0)
	var air := Air.new()
	world.add_child(air)
	stage.apply_lighting(air)
	world.add_child(orbit)
	world.add_child(side_eye)
	side_eye.fov = 48.0
	wall = stage.global_position + Vector3(0, 1.5, -stage.radius + 3.0)
	Body.god_mode = true # training partner accepts targeting but loses no health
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
	file.store_string(JSON.stringify({"fps": HZ, "seed": SEED, "stage": "Blood Pit",
		"resolution": [root.size.x, root.size.y], "takes": rows}, "\t"))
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

func _shoot(id: String, view: String) -> void:
	var def := Rules.by_id(id)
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
	elif family == Rules.TYPE_ANY:
		main = "sword_short"
		if id == "three_strike": off = "sword_arming"
	# Leave six real physics steps after the socket, including the fastest
	# longbow's speed modifier. Never slow a projectile to manufacture a still.
	var lane_z := -21.6
	if bow:
		var bow_profile: Dictionary = ActorRig.BOW_DATA[int(State.ITEMS[main].index)]
		var speed := float(bow_profile.speed) * float(def.effect.get("arrow_speed_scale", 1.0))
		lane_z = wall.z + maxf(6.4, 1.6 + speed * 6.0 / HZ)
	var start := stage.floor_point(Vector2(0, lane_z if range_shot else -8.5))
	motion_view = view == "motion"
	motion_start = start
	row = {"id": id, "view": view, "main": main, "off": off, "samples": [], "events": []}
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
	var actor := _spawn(start, 0)
	take.caster = actor
	actor.rig.apply_loadout(State.build_loadout(main, off, ARMOUR, {}, true))
	# The starter is a separate choice on the dressed weapon, not a chest
	# assignment. Select the matching option when rehearsing that lesson.
	if Rules.is_starter(id) and id != str(Rules.STARTER_BY_FAMILY.get(family, "")):
		var item: Dictionary = State.ITEMS[off if family == Rules.TYPE_SHIELD else main]
		actor.rig.starter_choices[Rules.starter_family_for_item(item)] = id
	actor.rig.set_ability_loadout([id] if Rules.is_unlockable(id) else [])
	actor.rig.global_rotation.y = 0.0
	if actor.rig.skeleton == null or not Rules.fits_rig(def, actor.rig):
		error = "Rig or equipped kit does not fit the definition"
		return
	take.aim = wall if range_shot else start + Vector3(0, 1.3, -12)
	if id == "grave_bloom":
		# Open the four-metre flower high on the real 4.8 m pier instead of
		# burying its lowest petals below the stage's floor.
		take.aim += Vector3.UP * 2.65
	if Rules.is_melee(def):
		var distance := 4.0 if id == "backstab" else 1.2
		if id == "lunge_thrust": distance = 5.4
		if id == "shield_charge": distance = 3.7
		if id == "reedwake": distance = 3.2
		take.other = _spawn(start + Vector3.FORWARD * distance, 1)
		take.other.rig.apply_loadout(State.build_loadout("sword_arming", "", OTHER_ARMOUR))
		take.other.rig.global_rotation.y = PI
		take.other.combat.set_aim(start + Vector3.UP * 1.4)
		take.aim = take.other.global_position + Vector3.UP * 1.15
		if motion_view: take.other.hide() # The target still receives every normal cue/contact.
	if bow: take.pack.add_arrows(10)
	receiver = Receiver.new()
	take.add_child(receiver)
	receiver.setup(take, null)
	receiver.bind_body(actor)
	receiver.child_entered_tree.connect(_on_missile)
	actor.ability.cue.connect(_on_cue)
	orbit.yaw = 0.0
	orbit.pitch = 0.08 if range_shot else 0.19
	orbit.follow(actor, true)
	if view == "shoulder": orbit.camera.make_current()
	else: side_eye.make_current()
	if debug_ui: overlay.text = "%s   /   %s" % [def.name, view]
	_frame_camera()
	for warm in 18:
		await physics_frame
	if not actor.is_on_floor():
		error = "No floor under caster"
		return
	at_press = Engine.get_physics_frames()
	row["press_draw"] = frame_no + 1
	if dose.is_empty():
		var slot := -1
		for i in Rules.slots_for(actor.rig):
			if actor.ability.definition(i).get("id", "") == id: slot = i
		var receipt := actor.try_ability(slot)
		if not receipt.get("ok", false):
			error = "Ability refused: " + str(receipt)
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
		if not actor.try_consume(dose):
			error = "Body refused stocked medicine"
			return
	var cues: Array = def.get("cues", [])
	var first := 0.0 if cues.is_empty() else float(cues[0].at)
	var last := 0.0 if cues.is_empty() else float(cues.back().at)
	var channel := float(ActorRig.CONSUMABLE_DATA[dose].seconds) if not dose.is_empty() else 0.0
	var swung := false
	var interrupted := false
	var opened_at := -1
	# A missing cue, ground, missile, impact, cap or interrupt fails the take.
	# Never await a gameplay signal forever or substitute an idle screenshot.
	for _frame in 300:
		_frame_camera()
		await RenderingServer.frame_post_draw
		var tick := Engine.get_physics_frames() - at_press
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
						and absf(ray.beam_hit.z - wall.z) < 1.4 and tick >= first_born + 10 and not swung:
					_event("capped", {"length": ray.beam_length})
					_snap("capped")
					# Slew past the pier (not straight up into empty sky). The same
					# live beam must lose its terminal print at its full range.
					take.aim = start + Vector3(7.5, 2.3, -23)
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
				var peak_age := 36 if id == "grave_bloom" else (16 if id == "fireball" else 11)
				if not bow and age >= peak_age: _snap("peak")
				if age >= (15 if bow else peak_age + (20 if id == "grave_bloom" else 10)): _snap("after")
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
			if tick >= after_tick: _snap("after")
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
			row["end_draw"] = frame_no
			return
		await process_frame
	error = "Timed out at ticks=%d, events=%s, samples=%s" % [Engine.get_physics_frames()-at_press, row.events, captured.keys()]

## Leave the arena, equipment, hit decisions and clocks alone. Only hide
## the painted meshes so the fighter cannot be carried by a flash of art.
func _mask_motion_ink(node: Node) -> void:
	if not motion_view or not node is MeshInstance3D: return
	var mat := (node as MeshInstance3D).material_override as ShaderMaterial
	if mat != null and mat.shader != null and mat.shader.resource_path.begins_with("res://scripts/vfx/schools/"):
		(node as MeshInstance3D).layers = 0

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

func _frame_camera() -> void:
	if not side_eye.current: return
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
	event.merge(fields)
	row.events.append(event)

func _on_cue(_id: String, beat: String, index: int) -> void:
	row["cue_count"] = int(row.get("cue_count", 0)) + 1
	_event(beat, {"index": index})

func _on_missile(node: Node) -> void:
	if not (node is Arrow or node is Bolt or node is Ray): return
	if first_born < 0:
		first_born = Engine.get_physics_frames() - at_press
		flight = node as Node3D
	_event("shaft" if node is Arrow else ("beam_birth" if node is Ray else "bolt"))
	if node is Arrow or node is Bolt:
		node.connect("impacted", _on_contact)

func _on_contact(_unit: bool, point: Vector3) -> void:
	# The real pier is a 1.2 m square solid around the painted column. Edge
	# shafts of a wide fan can miss; accept only an actual hit on the pier.
	if absf(point.z - wall.z) > 0.68 or absf(point.x - wall.x) > 0.68: return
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
