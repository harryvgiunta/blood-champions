extends SceneTree
## Real damage entry points and shipping render state, with explicit presentation
## deltas so frame pacing cannot turn a 50 ms receipt into a flaky assertion.
const Feedback = preload("res://scripts/vfx/hit_feedback.gd")
const Stock = preload("res://scripts/vfx/mesh_vfx_materials.gd")
const Devil = preload("res://scripts/devil_mob.gd")
const Clone = preload("res://scripts/ranger_clone.gd")
const Ranger = preload("res://scripts/warband/warband_body.gd")
const Spawn = preload("res://scripts/roguelite/blood_spawn.gd")
const Visual = preload("res://scripts/roguelite/blood_spawn_visual.gd")
const Combat = preload("res://scripts/combat.gd")
const NetLimits = preload("res://scripts/net_limits.gd")
const BloodSurface = preload("res://scripts/blood_surface.gd")
var field: Node3D
var checks := 0
var failures := 0
var rendered := false
var proof := ""

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("HIT_FEEDBACK_FAIL " + message)

func make_actor(kind: String, remote := false):
	var actor
	match kind:
		"devil":
			actor = Devil.new()
			actor.mob_id = "beast"
			actor.replica = remote
			field.add_child(actor)
		"clone":
			actor = Clone.new()
			field.add_child(actor)
			actor.configure(17, 1, not remote)
			actor.auto_ai = false
		"ranger":
			actor = Ranger.new()
			actor.authoritative = not remote
			actor.slot = 7
			field.add_child(actor)
			actor.configure(2, "Receipt", Vector3.ZERO)
	actor.process_mode = Node.PROCESS_MODE_DISABLED
	return actor

func blob(remote := false, at := Vector3.ZERO):
	var actor := Spawn.new()
	actor.replica = remote
	actor.configure({"form": 2, "seed": 19}, 1.0, 1.0, 1.0)
	actor.position = at
	field.add_child(actor)
	actor.process_mode = Node.PROCESS_MODE_DISABLED
	return actor

func hurt(actor, amount := 2.0) -> void:
	if actor is Ranger:
		actor.take_damage(amount, 99, false, false)
	else:
		actor.take_damage(amount, 99, false)

func active(actor) -> bool:
	return is_instance_valid(actor._hit_feedback) and actor._hit_feedback.remaining > 0.0

func expire(actor) -> void:
	if is_instance_valid(actor._hit_feedback):
		actor._hit_feedback.advance(0.06)

func first_skin(actor) -> MeshInstance3D:
	for node in actor.find_children("*", "MeshInstance3D", true, false):
		if node.skin != null and node.is_visible_in_tree():
			return node
	return null

func protected_pose(actor) -> Dictionary:
	var transforms := {}
	var bones := {}
	var nodes: Array = [actor]
	nodes.append_array(actor.find_children("*", "Node3D", true, false))
	for node in nodes:
		# Shader punch cannot alter even a leaf draw: garment/arrow surface
		# consumers observe those transforms as well as rig and collision roots.
		transforms[node] = node.transform
		if node is Skeleton3D:
			var poses: Array[Transform3D] = []
			for index in node.get_bone_count():
				poses.append(node.get_bone_pose(index))
			bones[node] = poses
	return {"transforms": transforms, "bones": bones}

func assert_protected(saved: Dictionary, label: String) -> void:
	for node in saved.transforms:
		check(node.transform == saved.transforms[node], label + ": unchanged " + str(node.name))
	for skeleton in saved.bones:
		var poses: Array = saved.bones[skeleton]
		for index in poses.size():
			check(skeleton.get_bone_pose(index) == poses[index],
				label + ": unchanged bone " + str(index))

func paid_surfaces(kind: String) -> void:
	var actor = make_actor(kind)
	if not rendered:
		var hp: float = actor.health
		hurt(actor)
		hurt(actor)
		check(actor.health < hp and actor._hit_serial == 2, kind + ": headless authority books both paid receipts")
		check(not is_instance_valid(actor._hit_feedback), kind + ": headless authority allocates no overlay lease")
		actor.free()
		return
	var skin := first_skin(actor)
	check(skin != null, kind + ": real imported skin is present")
	if skin == null:
		actor.free()
		return
	var old_overlay := Stock.material(Color("446699"))
	skin.material_overlay = old_overlay
	var rest := skin.transform
	var spell := Stock.node(skin.get_parent(), "crystal_shard", Stock.material(Color.CYAN), "ExcludedSpell")
	var spell_pose := spell.transform
	var protected := protected_pose(actor)
	var hp: float = actor.health
	hurt(actor, 0.0)
	check(actor.health == hp and actor._hit_serial == 0 and not active(actor), kind + ": zero damage has no receipt")
	var measurements := BloodSurface.measurements
	hurt(actor)
	check(actor.health < hp and actor._hit_serial == 1, kind + ": actual HP loss increments once")
	var pulse := skin.material_overlay as ShaderMaterial
	check(active(actor) and pulse != null and pulse.shader == Stock.HIT_FLASH, kind + ": paid body uses the HDR hit shader")
	if kind == "ranger":
		check(BloodSurface.measurements == measurements, "a first paid hit retains baked garment profiles instead of walking their vertices")
	check(is_equal_approx(float(skin.material_overlay.get_shader_parameter("hdr_energy")), 3.4), kind + ": HDR white energy")
	check(skin.transform == rest and is_equal_approx(float(pulse.get_shader_parameter("scale_punch")), 1.0 + Feedback.PUNCH),
		kind + ": shader-only punch leaves measured skin geometry unchanged")
	assert_protected(protected, kind + " initial punch")
	check(spell.material_overlay == null and spell.transform == spell_pose, kind + ": shared spell surfaces are excluded")
	actor._hit_feedback.advance(0.025)
	check(is_equal_approx(float(pulse.get_shader_parameter("scale_punch")), 1.0 + Feedback.PUNCH * 0.25),
		kind + ": quadratic shader return, not linear fade")
	hurt(actor)
	check(actor._hit_serial == 2 and skin.transform == rest
		and is_equal_approx(float(pulse.get_shader_parameter("scale_punch")), 1.0 + Feedback.PUNCH), kind + ": repeated hit refresh never accumulates")
	actor._hit_feedback.advance(0.049)
	check(skin.material_overlay == pulse, kind + ": white persists through 49 ms")
	actor._hit_feedback.advance(0.002)
	check(skin.material_overlay == old_overlay and skin.transform == rest, kind + ": expiry restores previous overlay and pose")
	assert_protected(protected, kind + " expired punch")
	# A later owner must not be overwritten when this lease expires.
	hurt(actor)
	var external := Stock.material(Color("993344"))
	skin.material_overlay = external
	hurt(actor)
	check(skin.material_overlay == pulse, kind + ": repeat hit borrows a later external overlay")
	expire(actor)
	check(skin.material_overlay == external, kind + ": later overlay survives expiry")
	hurt(actor)
	field.remove_child(actor)
	check(skin.material_overlay == external and skin.transform == rest, kind + ": tree exit restores held render state")
	actor.free()

func death_cleanup(kind: String) -> void:
	var actor = make_actor(kind)
	if not rendered:
		hurt(actor, 10000.0)
		if kind == "ranger": hurt(actor)
		check(not actor.alive and not is_instance_valid(actor._hit_feedback), kind + ": headless death leaves no presentation owner")
		actor.free()
		return
	var skin := first_skin(actor)
	var previous := Stock.material(Color("446699"))
	if skin != null:
		skin.material_overlay = previous
	hurt(actor)
	check(active(actor), kind + ": lethal fixture starts with held feedback")
	hurt(actor, 10000.0)
	if kind == "ranger":
		# A campaign fighter is downed by the first blow and finished by the next.
		hurt(actor)
	check(not actor.alive and not is_instance_valid(actor._hit_feedback), kind + ": death frees feedback owner")
	if is_instance_valid(skin):
		check(skin.material_overlay == previous, kind + ": death restores pre-hit overlay")
	actor.free()


func defenses() -> void:
	var actor = make_actor("ranger")
	actor.rig.set_weapon("sword")
	actor.rig.set_shield(true)
	check(actor.combat.start_block(Vector3.FORWARD), "real fighter raises a guard")
	actor.combat.block_time = 1.0
	var hp: float = actor.health
	var answer: int = actor.receive_melee(8.0, 99, actor.global_position + Vector3.FORWARD * 1.2)
	check(answer == Combat.DEFENSE_BLOCK and actor.health == hp,
		"full guard stops actual melee damage")
	check(actor._hit_serial == 0 and not active(actor), "blocked melee cannot flash")
	actor.combat.stop_block()
	actor.ward_seconds = 1.0
	actor.ward_absorb = 1.0
	actor.ward_stamina_scale = 1.0
	actor.stamina = 100.0
	hurt(actor, 8.0)
	check(actor.health == hp and actor.stamina < 100.0 and actor._hit_serial == 0,
		"ward payment without HP loss cannot flash")
	actor.stamina = 0.0
	hurt(actor, 8.0)
	check(actor.health < hp and actor._hit_serial == 1 and active(actor) == rendered,
		"ward exhaustion books only actual HP loss and presents it on a renderer")
	expire(actor)
	var serial: int = actor._hit_serial
	var paid: float = actor.pay_cost(0.1)
	check(paid > 0.0 and actor._hit_serial == serial and not active(actor), "standing health cost is not a hit")
	actor.take_damage(2.0, actor.slot, false, false)
	check(actor._hit_serial == serial and not active(actor), "self damage does not manufacture a receipt")
	actor.free()

func wire(actor) -> Dictionary:
	if actor is Ranger:
		var packed: Array = actor.pack_body_snapshot()
		check(NetLimits.fits([10, 0, [[17, packed]]]), "paid-hit fighter packet fits the full RPC budget")
		return Ranger.unpack_body_snapshot(bytes_to_var(var_to_bytes(packed)))
	var state: Dictionary = actor.snapshot()
	check(NetLimits.fits([10, [[str(actor.name), state]]]), "paid-hit mob packet fits the RPC budget")
	return bytes_to_var(var_to_bytes(state))


func replicas(kind: String) -> void:
	var host = make_actor(kind)
	var guest = make_actor(kind, true)
	hurt(host)
	guest.apply_snapshot(wire(host), 10)
	check(guest._hit_serial == host._hit_serial and not active(guest), kind + ": admission seeds without flashing")
	if kind == "ranger":
		host.pay_cost(0.1)
	guest.apply_snapshot(wire(host), 11)
	check(not active(guest), kind + ": same receipt, including drain, cannot flash")
	hurt(host)
	var second: Dictionary = wire(host)
	guest.apply_snapshot(second, 12)
	check(active(guest) == rendered and guest._hit_serial == 2, kind + ": forward receipt reaches the local presentation mode")
	if rendered:
		var host_paint := first_skin(host).material_overlay as ShaderMaterial
		var guest_paint := first_skin(guest).material_overlay as ShaderMaterial
		host._hit_feedback.advance(0.025)
		check(host_paint != guest_paint and is_equal_approx(float(guest_paint.get_shader_parameter("scale_punch")), 1.0 + Feedback.PUNCH),
			kind + ": one actor's decay cannot change another actor's flash")
	expire(guest)
	guest.apply_snapshot(second, 12)
	guest.apply_snapshot(second, 11)
	guest.apply_snapshot(second, 13)
	check(not active(guest), kind + ": duplicate and stale snapshots do not replay flash")
	hurt(host)
	guest.apply_snapshot(wire(host), 12)
	check(not active(guest) and guest._hit_serial == 2, kind + ": stale higher receipt rejected with packet")
	guest.apply_snapshot(wire(host), 14)
	check(active(guest) == rendered and guest._hit_serial == 3, kind + ": later valid receipt is not lost")
	if kind != "ranger":
		guest.set_streamed(false, 15)
		check(not active(guest), kind + ": streamout releases feedback")
		hurt(host)
		guest.apply_snapshot(wire(host), 16)
		check(not active(guest) and guest._hit_serial == 4, kind + ": re-admission seeds unseen hits")
	else:
		var changed_seat: Dictionary = wire(host)
		changed_seat.peer = 999
		guest.apply_snapshot(changed_seat, 15)
		check(not active(guest), "seat replacement clears old pulse and seeds receipt")
	host.free()
	guest.free()

func packed_pose(actor) -> Color:
	var handle = actor._handle
	return handle._form.multimesh.get_instance_custom_data(handle._skin.index)

func vat_slots() -> void:
	var first = blob(false, Vector3(-1.1, 0, 0))
	var second = blob(false, Vector3(1.1, 0, 0))
	var batch = first._handle._form
	check(batch == second._handle._form, "VAT fixtures share the real draw batch")
	var root_pose: Transform3D = first.transform
	var shell_pose: Transform3D = first.get_node("Hurtbox").transform
	var untouched: Color = packed_pose(second)
	var batch_pose: Transform3D = batch.transform
	var instance_pose: Transform3D = batch.multimesh.get_instance_transform(first._handle._skin.index)
	first.take_damage(0.0, 99)
	check(first._hit_serial == 0 and batch.flashing.is_empty(), "VAT zero damage does not enter pulse list")
	first.take_damage(2.0, 99)
	var hit: Color = packed_pose(first)
	check(first.health < first.max_health and first._hit_serial == 1, "VAT paid HP creates one receipt")
	check(first._handle._skin.hit_left > 0.0 and second._handle._skin.hit_left == 0.0,
		"VAT pulse clock belongs only to the paid animal")
	check(first._handle._skin.data.r == Visual.Clip.HIT, "VAT pulse does not replace the animated hit clip")
	# The headless dummy storage returns a constant colour for GPU readback.
	# Real-driver runs additionally exercise the uploaded packed pose itself.
	if rendered:
		check(hit.r > floorf(hit.r) and packed_pose(second) == untouched, "VAT GPU pulse isolates the paid slot")
		check(int(floorf(hit.r)) == Visual.Clip.HIT and hit.g == first._handle._skin.data.g,
			"VAT GPU flash retains the animated hit clip and phase")
	await snap("vat_hit")
	check(batch.material_overlay == null and batch.transform == batch_pose,
		"VAT never overlays or scales the whole batch")
	check(first.transform == root_pose and first.get_node("Hurtbox").transform == shell_pose,
		"VAT root and collision do not punch")
	check(batch.multimesh.get_instance_transform(first._handle._skin.index) == instance_pose,
		"VAT punch is shader-local, not even the slot transform")
	batch.advance_hits(0.025)
	var midway := packed_pose(first)
	check(is_equal_approx(first._handle._skin.hit_left, 0.025), "VAT pulse clock advances independently")
	if rendered:
		check(midway.r > floorf(midway.r) and midway.r < hit.r, "VAT GPU pulse decays independently")
	await snap("vat_half")
	first.take_damage(2.0, 99)
	check(is_equal_approx(first._handle._skin.hit_left, Feedback.SECONDS) and batch.flashing.size() == 1,
		"VAT repeated hit refreshes one pulse, never compounds")
	if rendered: check(is_equal_approx(fposmod(packed_pose(first).r, 1.0), 0.25), "VAT GPU refresh restarts the bounded pulse")
	# Removing the first slot swaps the second into its index. The receipt follows
	# the animal, not the dense list index; this catches whole-batch/swap leakage.
	second.take_damage(2.0, 99)
	first.free()
	check(second._handle._skin.index == 0 and second._handle._skin.hit_left > 0.0,
		"VAT dense slot swap retains the surviving animal's pulse")
	batch.advance_hits(0.051)
	check(second._handle._skin.hit_left == 0.0 and batch.flashing.is_empty(), "VAT expiry drains the active pulse list")
	if rendered: check(packed_pose(second).r == floorf(packed_pose(second).r), "VAT expiry clears uploaded hit bits")
	await snap("vat_expired")
	second.take_damage(2.0, 99)
	second.take_damage(10000.0, 99)
	check(not second.alive and second._handle._skin.hit_left == 0.0 and batch.flashing.is_empty(),
		"VAT death releases pending feedback before corpse pose")
	second.free()
	var volatile = blob()
	volatile._detonate()
	check(volatile._hit_serial == 0 and batch.flashing.is_empty(), "self detonation is never a paid hit")
	volatile.free()

func vat_replica() -> void:
	var host = blob()
	var guest = blob(true)
	host.take_damage(2.0, 99)
	guest.apply_snapshot(wire(host), 10)
	check(guest._hit_serial == 1 and guest._handle._skin.hit_left == 0.0, "VAT admission seeds without a flash")
	host.take_damage(2.0, 99)
	guest.apply_snapshot(wire(host), 11)
	check(guest._handle._skin.hit_left > 0.0 and guest._hit_serial == 2, "VAT replica flashes forward receipt")
	guest._handle._form.advance_hits(0.06)
	guest.apply_snapshot(wire(host), 11)
	guest.apply_snapshot(wire(host), 9)
	check(guest._handle._skin.hit_left == 0.0, "VAT duplicate/stale receipts do not flash")
	guest.set_streamed(false, 12)
	host.take_damage(2.0, 99)
	guest.apply_snapshot(wire(host), 13)
	check(guest._hit_serial == 3 and guest._handle._skin.hit_left == 0.0, "VAT stream re-entry seeds unseen damage")
	host.take_damage(2.0, 99)
	guest.apply_snapshot(wire(host), 14)
	check(guest._handle._skin.hit_left > 0.0, "VAT new post-admission hit flashes")
	guest.set_streamed(false, 15)
	check(guest._handle._skin.index == -1 and guest._handle._skin.hit_left == 0.0,
		"VAT streamout removes slot and restores pulse state")
	host.free()
	guest.free()

func snap(label: String) -> void:
	if not rendered: return
	await RenderingServer.frame_post_draw
	if not proof.is_empty():
		check(root.get_texture().get_image().save_png(proof.path_join(label + ".png")) == OK, "captured " + label)

func run() -> void:
	field = Node3D.new()
	root.add_child(field)
	field.process_mode = Node.PROCESS_MODE_DISABLED
	rendered = DisplayServer.get_name() != "headless"
	proof = OS.get_environment("IRONWOOD_HIT_PROOF")
	if rendered:
		if not proof.is_empty(): DirAccess.make_dir_recursive_absolute(proof)
		var eye := Camera3D.new()
		root.add_child(eye)
		eye.position = Vector3(0, 2.3, 4.5)
		eye.look_at(Vector3(0, 0.55, 0))
		eye.current = true
		var sky := WorldEnvironment.new()
		var air := Environment.new()
		air.background_mode = Environment.BG_COLOR
		air.background_color = Color(0.012, 0.018, 0.028)
		air.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		air.ambient_light_color = Color(0.6, 0.65, 0.72)
		air.ambient_light_energy = 1.0
		air.tonemap_mode = Environment.TONE_MAPPER_FILMIC
		air.glow_enabled = true
		air.glow_intensity = 0.35
		air.glow_hdr_threshold = 0.95
		sky.environment = air
		root.add_child(sky)
		var key := DirectionalLight3D.new()
		key.rotation_degrees = Vector3(-45, -20, 0)
		key.light_energy = 0.8
		root.add_child(key)
	var floor_body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(30, 1, 30)
	collision.shape = shape
	floor_body.position.y = -0.5
	floor_body.add_child(collision)
	field.add_child(floor_body)
	for kind in ["devil", "clone", "ranger"]:
		paid_surfaces(kind)
		replicas(kind)
		death_cleanup(kind)
	defenses()
	await vat_slots()
	vat_replica()
	# Retain only the per-slot CPU receipt across field teardown; no Node may
	# survive it or keep a borrowed overlay/active draw lease.
	var last = blob()
	last.take_damage(2.0, 99)
	var slot = last._handle._skin
	field.free()
	check(slot.index == -1 and slot.hit_left == 0.0, "field teardown releases active VAT feedback")
	# Imported devil resources may have a worker read in flight at shutdown.
	while Devil.Visual.waiting() > 0:
		Devil.Visual.poll()
		await process_frame
	await process_frame
	print("HIT_FEEDBACK_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)
