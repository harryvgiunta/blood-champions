extends SceneTree
## Campaign number key -> real runner -> real, swept Arrow -> host packet -> guest Arrow.
## Run on a display with --fixed-fps 60 -- --capture-dir=.runtime/arrow-trails
## for the optical assertions. Headless checks routing/combat, not pixels.
const Body = preload("res://scripts/warband/warband_body.gd")
const Rules = preload("res://scripts/ability_rules.gd")
const State = preload("res://scripts/player_state.gd")
const Abilities = preload("res://scripts/warband/warband_abilities.gd")
const Controller = preload("res://scripts/warband/possession_controller.gd")
const Session = preload("res://scripts/warband/warband_session.gd")
const Arrow = preload("res://scripts/arrow.gd")
const ARMOUR := {"head": 0, "chest": 0, "hands": 0, "legs": 0, "feet": 0}
const STEP := 1.0 / 60.0
const STREAK := &"arrow_flight_streak"
const WALL_Z := -31.0
const AIM := Vector3(0, 1.45, WALL_Z)

# Replace transport only. Replay the same reliable events, in the same order,
# after clearing the host's screen: a good host streak cannot mask a bad guest.
class Recorder extends Session:
	var events: Array[Dictionary] = []
	var tick := 0
	func _has_peers() -> bool:
		return true
	func send_roguelite_event(event: Dictionary) -> void:
		if event.get("t") == "shaft_fx":
			events.append({"tick": tick, "wire": bytes_to_var(var_to_bytes(event))})

class Target extends StaticBody3D:
	var health := 10000.0
	var hits: Array[float] = []
	func take_damage(amount: float, _source: int, _head: bool) -> void:
		hits.append(amount)
		health -= amount

var world := Node3D.new()
var actor := Body.new()
var controls := Controller.new()
var receiver := Abilities.new()
var host := Recorder.new()
var guest := Session.new()
var eye := Camera3D.new()
var target := Target.new()
var rendered := false
var out := ""
var label := ""
var failures := 0
var checks := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("ARROW_SKILL_TRAILS_FAIL %s: %s" % [label, message])

func run() -> void:
	rendered = DisplayServer.get_name() != "headless"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="):
			out = arg.trim_prefix("--capture-dir=")
			if not out.is_empty() and out.is_relative_path(): out = "res://".path_join(out)
			out = ProjectSettings.globalize_path(out)
			if not rendered or out.is_empty() or DirAccess.make_dir_recursive_absolute(out) != OK:
				push_error("--capture-dir requires a real display and writable directory")
				quit(2)
				return
	root.add_child(world)
	current_scene = world
	root.get_node("PerfOverlay").set_open(false)
	world.add_child(eye)
	eye.fov = 56.0
	eye.look_at_from_position(Vector3(28, 8, -11), Vector3(0, 1, -15))
	eye.make_current()
	var sun := DirectionalLight3D.new()
	world.add_child(sun)
	sun.rotation_degrees = Vector3(-55, 30, 0)
	_box(StaticBody3D.new(), Vector3(0, 1.5, WALL_Z - 0.2), Vector3(16, 9, 0.4), Color("586773"))
	_box(target, Vector3(0, 1, -24), Vector3(8, 6, 0.2), Color("7a544a"))
	target.collision_layer = 0 # Only Skewer and the ordinary control hit the witness.
	actor.authoritative = true
	world.add_child(actor)
	actor.configure(1, "Archer", Vector3.ZERO)
	actor.rig.set_physics_process(false)
	actor.set_process(false)
	actor.combat.grounded = true
	controls.auto_simulate = false
	world.add_child(controls)
	controls.active_actor = actor
	world.add_child(receiver)
	receiver.setup(world, controls)
	receiver.bind_body(actor)
	root.add_child(host)
	host.controller = controls
	host._role = "host"
	host.attach_world(world)
	root.add_child(guest)
	guest.world = world
	guest._role = "client"
	guest.set_physics_process(false) # Playout is driven at the recorded beat below.
	await physics_frame
	await physics_frame
	var items := {}
	var skills := {}
	for id in Rules.catalog_ids():
		var def := Rules.by_id(id)
		if Rules.type_of(def) != Rules.TYPE_BOW:
			continue
		var kits: Array = [def.item]
		# Specialties must actually travel down *each* matching equipped profile,
		# including the twig bow and both crossbows, not just the art table's item.
		if def.has("starter_profiles"):
			kits.clear()
			for item in State.ITEMS:
				var gear: Dictionary = State.ITEMS[item]
				if gear.kind == "bow" and int(gear.index) in def.starter_profiles:
					kits.append(item)
		for item in kits:
			await _case(def, str(item))
			items[item] = true
		skills[id] = true
	for item in State.ITEMS:
		if State.ITEMS[item].kind == "bow" and not items.has(item):
			await _case(Rules.by_id(Rules.STARTER_BY_FAMILY[Rules.TYPE_BOW]), str(item))
			items[item] = true
	check(skills.has("twin_nock") and skills.has("heron_flight") and skills.has("belfry_bolt"),
		"alternate and both profile-specific starters were exercised")
	await _ordinary()
	_terminal_without_launch()
	host.detach_scene()
	guest.detach_scene()
	host.free()
	guest.free()
	world.queue_free()
	await process_frame
	await root.get_node("Audio").finish_playback()
	print("ARROW_SKILL_TRAILS_REGRESSION rendered=", rendered, " items=", items.keys(),
		" skills=", skills.keys(), " checks=", checks, " failures=", failures)
	quit(int(failures != 0))

func _box(body: StaticBody3D, at: Vector3, size: Vector3, color: Color) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	var mesh := BoxMesh.new()
	mesh.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mesh.material = mat
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	body.add_child(visual)
	body.position = at
	world.add_child(body)

func _key(slot: int) -> void:
	for down in [true, false]:
		var key := InputEventKey.new()
		key.keycode = KEY_1 + slot
		key.physical_keycode = key.keycode
		key.pressed = down
		root.push_input(key, true)

func _case(def: Dictionary, item: String) -> void:
	label = item + "_" + str(def.id)
	actor.ability.reset()
	actor.rig.apply_loadout(State.build_loadout(item, "", ARMOUR, {}, true))
	actor.rig.starter_choices = {Rules.TYPE_BOW: def.id} if Rules.is_starter(def.id) else {}
	# A deliberately empty key: assigned skills must come from key 2, not a
	# direct call to try_ability(0) that happens to produce the desired missile.
	var slot := 0 if Rules.is_starter(def.id) else 1
	actor.rig.set_ability_loadout([] if slot == 0 else ["", def.id])
	check(actor.ability.definition(slot).get("id") == def.id and actor.rig.bow_index == State.ITEMS[item].index,
		"equipped item and campaign key agree")
	actor.stamina = actor.max_stamina
	actor.combat.set_aim(AIM)
	target.collision_layer = 2 if def.id == "skewer" else 0
	target.visible = target.collision_layer != 0
	await physics_frame
	host.events.clear()
	host.tick = 0
	target.hits.clear()
	var expected := int(def.effect.get("shots", 1))
	var damage := Rules.damage_for(def, actor.rig)
	var cost: float = actor.ability.stamina_cost_for(def)
	await _pass(def, item, expected, false)
	check(is_equal_approx(actor.max_stamina - actor.stamina, cost), "one activation paid the catalog cost once")
	var launches := 0
	var ends := 0
	for entry in host.events:
		if entry.wire.beat == "launch": launches += 1
		if entry.wire.beat == "end": ends += 1
	check(launches == expected and ends == expected, "each actual shaft produced one birth and terminal")
	await _pass(def, item, expected, true)
	if def.id == "skewer":
		check(target.hits.size() == 1 and is_equal_approx(target.hits[0], damage),
			"pierced witness paid once at real damage, not again on the guest")

# Disable only the independent projectile clock; step the exact production
# physics function. Draw once per measured tick so neither fast travel nor the
# delayed third Heron shaft can skip the optical observation window.
func _pass(def: Dictionary, item: String, expected: int, replay: bool) -> void:
	var tag := "%s_%s_%s" % [item, def.id, "guest" if replay else "host"]
	label = tag
	var shots: Array[Arrow] = []
	var births: Array[int] = []
	var tick := [0]
	var born := func(node: Node):
		if node is Arrow:
			shots.append(node)
			births.append(tick[0])
	var parent: Node = world if replay else receiver
	parent.child_entered_tree.connect(born)
	var capture: bool = not out.is_empty() and item == def.item
	if capture:
		await _draw()
		_snap(tag + "_before")
	if not replay:
		_key(0 if Rules.is_starter(def.id) else 1)
		check(actor.ability.active_id == def.id, "plain number key opened the correct skill")
	var first_stop := -1
	var ended := 0
	var observations := 0
	for t in 96:
		tick[0] = t
		if replay:
			for entry in host.events:
				if entry.tick == t and entry.wire.beat == "launch":
					guest.receive_roguelite(entry.wire.duplicate())
			guest._flush_signs()
		else:
			host.tick = t
			if t > 0:
				actor.rig.advance_animation(STEP)
				actor.ability.advance(STEP)
		for i in shots.size():
			if not is_instance_valid(shots[i]): continue
			var arrow: Arrow = shots[i]
			if arrow.is_queued_for_deletion() or not arrow.flying:
				continue
			arrow.set_physics_process(false)
			if births[i] == t:
				check(arrow.ability_id == def.id and arrow.ability_index == i, "shaft %d kept its real id and pattern index" % i)
				check(arrow.authoritative_damage != replay and ((arrow.hit_mask == 0) == replay), "authority only on live shaft")
				var speed := float(Body.Archer.BOW_DATA[int(State.ITEMS[item].index)].speed) * float(def.effect.get("arrow_speed_scale", 1.0))
				check(is_equal_approx(arrow.velocity.length(), speed), "catalog speed at the actual launch")
			arrow._physics_process(STEP)
			if not arrow.flying:
				ended += 1
				check(absf(arrow.global_position.z - WALL_Z) < 0.03, "physical shaft stopped at the backstop")
				if first_stop < 0: first_stop = t
		if replay:
			for entry in host.events:
				if entry.tick == t and entry.wire.beat != "launch":
					guest.receive_roguelite(entry.wire.duplicate())
					if entry.wire.beat == "end":
						ended += 1
						if first_stop < 0: first_stop = t
			guest._flush_signs()
		await _draw()
		if rendered:
			var used := {}
			for i in shots.size():
				if t - births[i] not in [4, 7]: continue
				observations += 1
				if not is_instance_valid(shots[i]):
					check(false, "shaft retired before its flight sample")
					continue
				var sample := _ribbon(shots[i], used)
				check(not sample.is_empty(), "shaft %d tick %d has a distinct, nondegenerate trailing strip" % [i, t])
				if not sample.is_empty() and t - births[i] == 7:
					var save: bool = capture and i == 0
					if save: _snap(tag + "_flight")
					await _ink_pixels(sample.ink, sample.path, save, tag, i)
		if capture and t == first_stop: _snap(tag + "_impact")
		if ended == expected and shots.size() == expected and first_stop >= 0:
			break
	parent.child_entered_tree.disconnect(born)
	check(shots.size() == expected and ended == expected, "expected %d shafts and stops, got %d/%d" % [expected, shots.size(), ended])
	if rendered: check(observations == 2 * expected, "observed first and later airborne samples on every shaft")
	# Do not free the lodged host arrows until after checking the fade. Deleting
	# the entire fixture first would let a forever-tracing stuck bolt pass.
	var terminal := {}
	if rendered:
		for ink: MeshInstance3D in get_nodes_in_group(STREAK):
			if not ink.is_visible_in_tree(): continue
			var vertices: PackedVector3Array = ink.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			if vertices.size() < 2: continue
			var end := ink.to_global((vertices[-1] + vertices[-2]) * 0.5)
			terminal[ink] = end
			if not replay: check(end.z >= WALL_Z - 0.05, "host trace did not cross the swept wall")
	for frame in 12:
		await _draw()
		if frame != 2: continue
		for ink in terminal:
			if not is_instance_valid(ink) or not ink.is_visible_in_tree(): continue
			var vertices: PackedVector3Array = ink.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			if vertices.size() < 2: continue # A cleared mesh has stopped drawing.
			var end: Vector3 = ink.to_global((vertices[-1] + vertices[-2]) * 0.5)
			check(end.distance_to(terminal[ink]) < 0.06, "afterimage faded in place, not along an invented flight")
	check(get_nodes_in_group(STREAK).is_empty(), "no tracer survives the terminal/fade window")
	if capture: _snap(tag + "_after")
	for i in shots.size():
		if is_instance_valid(shots[i]): shots[i].free()

func _draw() -> void:
	await process_frame
	if rendered: await RenderingServer.frame_post_draw

# Mesh presence, a generous culling AABB or the old feathers at the socket are
# not evidence. Measure the actual submitted cross-sections in WORLD space.
func _ribbon(arrow: Arrow, used: Dictionary) -> Dictionary:
	var best := PackedVector3Array()
	var owner: MeshInstance3D
	var nearest := 1.26 # the tip or the nock of the actual metre-long shaft
	for node in get_nodes_in_group(STREAK):
		var ink := node as MeshInstance3D
		if not ink or not ink.is_visible_in_tree() or used.has(ink) or not ink.mesh or ink.mesh.get_surface_count() == 0:
			continue
		var arrays := ink.mesh.surface_get_arrays(0)
		if arrays.is_empty() or not arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array: continue
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var path := PackedVector3Array()
		var width := 0.0
		for j in range(0, vertices.size() - 1, 2):
			var a := ink.to_global(vertices[j])
			var b := ink.to_global(vertices[j + 1])
			var mid := (a + b) * 0.5
			if not mid.is_finite(): break
			width = maxf(width, a.distance_to(b))
			if path.is_empty() or mid.distance_to(path[-1]) > 0.025: path.append(mid)
		if path.size() < 3 or width < 0.01: continue
		var distance := arrow.global_position.distance_to(path[-1])
		var extent := (path[-1] - path[0]).dot(arrow.velocity.normalized())
		if distance < nearest and extent > maxf(1.0, arrow.velocity.length() * STEP * 1.35) and extent < 11.0 and path[-1].distance_to(arrow._spawn_position) > 2.5:
			nearest = distance
			best = path
			owner = ink
	if not owner: return {}
	used[owner] = true
	return {"ink": owner, "path": best}

# Isolate only this shaft in the real wide lens. Inspect its production paint
# first without mist, then without the bright strokes: neither can pass for the other.
func _ink_pixels(ink: MeshInstance3D, path: PackedVector3Array, capture: bool, tag: String, index: int) -> void:
	var old_layers := ink.layers
	var mask := eye.cull_mask
	ink.layers = 1 << 19
	eye.cull_mask = 1 << 19
	await _draw()
	if capture: _snap(tag + "_flight_mask")
	var paint := ink.material_override as ShaderMaterial
	var mist: float = paint.get_shader_parameter(&"mist_gain")
	paint.set_shader_parameter(&"mist_gain", 0.0)
	await _draw()
	var strokes := root.get_texture().get_image()
	if capture: _snap(tag + "_strokes")
	paint.set_shader_parameter(&"mist_gain", mist)
	paint.set_shader_parameter(&"stroke_gain", 0.0)
	await _draw()
	var vapor := root.get_texture().get_image()
	if capture: _snap(tag + "_vapour")
	paint.set_shader_parameter(&"stroke_gain", 1.0)
	eye.cull_mask = mask
	ink.layers = old_layers
	if strokes == null or strokes.is_empty() or vapor == null or vapor.is_empty():
		check(false, "rendered flight layer readback failed")
		return
	var size := Vector2i(strokes.get_size())
	var scale2 := Vector2(size) / root.get_visible_rect().size
	var start := eye.unproject_position(path[0]) * scale2
	var end := eye.unproject_position(path[-1]) * scale2
	var normal := (end - start).normalized().orthogonal()
	var mid := path[path.size() >> 1]
	var metre := ((eye.unproject_position(mid + eye.global_basis.y) - eye.unproject_position(mid)) * scale2).length()
	# Outside the old hairline, in actual metres at this camera. Both the
	# parted ribbons AND the cloud must cover several sections of this flight.
	var streak_bins := _bins(strokes, start, end, normal, metre, 0.14, 0.045)
	var cloud_bins := _bins(vapor, start, end, normal, metre, 0.20, 0.032)
	check(start.distance_to(end) >= 12.0 and streak_bins >= 4 and cloud_bins >= 3,
		"shaft %d spans %.1f px; broad strokes in %d/9 sections, cloud alone in %d/9" % [index, start.distance_to(end), streak_bins, cloud_bins])

func _bins(image: Image, start: Vector2, end: Vector2, normal: Vector2, metre: float, inner: float, threshold: float) -> int:
	var bounds := Rect2i(Vector2i.ZERO, image.get_size())
	var lit := 0
	for i in 9:
		var center := start.lerp(end, (float(i) + 1.0) / 10.0)
		var ref := Vector2i(center + normal * (1.6 * metre + 4.0))
		if not bounds.has_point(ref): continue
		var background := image.get_pixelv(ref)
		var found := false
		for offset in range(maxi(1, ceili(metre * inner)), maxi(2, ceili(metre * 0.72)) + 1):
			for side in [-1, 1]:
				var point := Vector2i(center + normal * (offset * float(side)))
				if not bounds.has_point(point): continue
				var c := image.get_pixelv(point)
				if maxf(absf(c.r - background.r), maxf(absf(c.g - background.g), absf(c.b - background.b))) >= threshold:
					found = true
					break
			if found: break
		if found: lit += 1
	return lit

func _snap(suffix: String) -> void:
	var image := root.get_texture().get_image()
	check(image != null and not image.is_empty() and image.save_png(out.path_join(suffix + ".png")) == OK, "write " + suffix)

func _ordinary() -> void:
	label = "ordinary"
	target.collision_layer = 2
	target.hits.clear()
	await physics_frame
	await physics_frame
	var plain := Arrow.new()
	world.add_child(plain)
	plain.set_physics_process(false)
	var origin := Vector3(0, 1, -1)
	plain.launch(origin, Vector3.FORWARD, 120.0, 11.0, [])
	guest.receive_arrow(origin, Vector3.FORWARD, 120.0, -77)
	var copy: Arrow = guest._shaft_mirrors.get(-77)
	check(is_instance_valid(copy), "normal lossy receiver created its actual replica")
	if copy: copy.set_physics_process(false)
	for t in 18:
		plain._physics_process(STEP)
		if copy: copy._physics_process(STEP)
		if t == 6:
			await _draw()
			check(get_nodes_in_group(STREAK).is_empty(), "basic host and guest shafts have no ability streak")
	check(not plain.flying and target.hits == [11.0], "ordinary swept contact paid its original damage once")
	check(copy and copy.flying and copy.position.z < WALL_Z, "basic replica never judged the same contact")

# Late join: a named terminal by itself mounts on the wearer, without
# inventing a flight between the scene origin and the bone.
func _terminal_without_launch() -> void:
	label = "terminal without a birth"
	controls._merc_bodies[1] = actor
	guest.controller = controls
	var seq := guest._last_shaft + 1
	guest.receive_roguelite({"t": "shaft_fx", "beat": "end", "seq": seq, "tick": 0,
		"merc": 1, "bone": &"spine_02", "local_tip": Transform3D.IDENTITY, "left": 2.0,
		"id": "skewer", "index": 0})
	guest._flush_signs()
	var seated: Arrow = guest._shaft_mirrors.get(seq)
	check(is_instance_valid(seated) and not seated.flying and actor.is_ancestor_of(seated), "mounted retained named shaft")
	check(get_nodes_in_group(STREAK).is_empty(), "a seat without flight produces no flash of tracer")
