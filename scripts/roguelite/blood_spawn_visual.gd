extends RefCounted
## A physics-owned body projects into two dense draw lists: its form and the
## stage's shared contact shadows. No node or material per animal; hit clocks
## enter a sparse per-batch list only while a paid receipt is visible.

const ART := "res://assets/characters/blood_spawn/"
const HIDE_SHADER := preload("res://scripts/world/shaders/blood_spawn.gdshader")
const CONTACT_SHADER := preload("res://scripts/world/shaders/warband_contact.gdshader")
const STORE_KEY := &"_blood_spawn_draws"
const HitFeedback = preload("res://scripts/vfx/hit_feedback.gd")

# The imports belong to the encounter, not a synchronous request made by the
# first animal of each shape. Only the instance buffers belong to a draw store.
const FORM_SCENES: Array[PackedScene] = [preload(ART + "form_0.glb"), preload(ART + "form_1.glb"),
	preload(ART + "form_2.glb"), preload(ART + "form_3.glb")]
const POSES: Array[Texture2D] = [preload(ART + "poses_0.png"), preload(ART + "poses_1.png"),
	preload(ART + "poses_2.png"), preload(ART + "poses_3.png")]
const PAINT = preload(ART + "hide.png")

class FormArt:
	var mesh: ArrayMesh
	var material: ShaderMaterial

static var _art: Array[FormArt] = []

# Values are also the clip IDs in blood_spawn.gdshader.
enum Clip { IDLE, CHASE, BITE, FUSE, HIT, DEAD, STROKE }

# Local sample in the sixteen evenly spaced STROKE poses for each form.
const STROKE_CONTACT := [8.0 / 15.0, 9.0 / 15.0, 7.0 / 15.0, 10.0 / 15.0]
# BITE pose 30: last measured open incisor frame, one key before contact.
const OPEN_JAW_PHASE := 0.60 * 6.0 / 7.0


class Support:
	## The cylinder stays vertical. Only the animal and its shadow lie on
	## the contacted plane; the shell's uphill rim is not its centre sole.
	static func pose(root: Transform3D, up: Vector3, drop: float, size: float) -> Transform3D:
		if up.y > 0.65:
			var right := up.cross(root.basis.z).normalized()
			root.basis = Basis(right, up, right.cross(up))
			root.origin.y -= drop
		if size != 1.0:
			root.basis = root.basis.scaled(Vector3.ONE * size)
		return root


class Slot:
	var index := -1
	# The last displayed values survive buffer growth and dense-list swaps.
	var at := Transform3D.IDENTITY
	var data := Color.WHITE
	# History belongs to the animal, never the instance index.
	var pending_index := -1
	var tick := -1
	var previous := Transform3D.IDENTITY
	var target := Transform3D.IDENTITY
	var target_pose := Color.WHITE
	var from_clip := -1.0
	var from_phase := 0.0
	var phase_step := 0.0
	var hit_left := 0.0
	var hit_index := -1


class DrawBatch extends MultiMeshInstance3D:
	var live: Array[Slot] = []
	var moving: Array[Slot] = []
	var flashing: Array[Slot] = []

	func setup(mesh: Mesh, material: Material, custom: bool) -> void:
		multimesh = MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.use_custom_data = custom
		# GLES3 packs instance colour and custom data into the same attribute.
		# Allocate both: otherwise pose bits can tint the mesh or zero sac alpha.
		multimesh.use_colors = custom
		multimesh.mesh = mesh
		material_override = material
		# Interpolating custom data between IDs (especially after a swap) would
		# sample an unrelated clip. The vertex shader interpolates poses instead.
		physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF

	func _ready() -> void:
		set_process(not moving.is_empty() or not flashing.is_empty())

	func _upload(slot: Slot) -> void:
		multimesh.set_instance_transform(slot.index, slot.at)
		if multimesh.use_colors:
			multimesh.set_instance_color(slot.index, Color.WHITE)
		if multimesh.use_custom_data:
			_upload_pose(slot)

	func _upload_pose(slot: Slot) -> void:
		# Fractional clip bits carry this slot's pulse, not instance colour:
		# COLOR remains the authored skin pigment and sac mask in GLES3.
		var pose := slot.data
		if slot.hit_left > 0.0:
			pose.r += 0.125 + 0.125 * slot.hit_left / HitFeedback.SECONDS
		multimesh.set_instance_custom_data(slot.index, pose)

	func paid_hit(slot: Slot) -> void:
		if slot.index < 0:
			return
		slot.hit_left = HitFeedback.SECONDS
		if slot.hit_index < 0:
			slot.hit_index = flashing.size()
			flashing.append(slot)
		_upload_pose(slot)
		set_process(true)

	func clear_hit(slot: Slot) -> void:
		if slot.hit_index < 0:
			return
		var tail: Slot = flashing.pop_back()
		if tail != slot:
			tail.hit_index = slot.hit_index
			flashing[tail.hit_index] = tail
		slot.hit_index = -1
		slot.hit_left = 0.0
		if slot.index >= 0:
			_upload_pose(slot)
		set_process(not moving.is_empty() or not flashing.is_empty())

	func advance_hits(delta: float) -> void:
		for i in range(flashing.size() - 1, -1, -1):
			var slot := flashing[i]
			slot.hit_left = maxf(0.0, slot.hit_left - delta)
			if slot.hit_left <= 0.0:
				clear_hit(slot)
			else:
				_upload_pose(slot)

	func _draw(slot: Slot, at: Transform3D, data: Color) -> void:
		if at != slot.at:
			slot.at = at
			multimesh.set_instance_transform(slot.index, at)
		if data != slot.data:
			slot.data = data
			_upload_pose(slot)

	func _unqueue(slot: Slot) -> void:
		if slot.pending_index < 0:
			return
		var tail: Slot = moving.pop_back()
		if tail != slot:
			tail.pending_index = slot.pending_index
			moving[tail.pending_index] = tail
		slot.pending_index = -1
		if moving.is_empty() and flashing.is_empty():
			set_process(false)

	func _process(delta: float) -> void:
		advance_hits(delta)
		var fraction := clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0)
		var tick := Engine.get_physics_frames()
		for i in range(moving.size() - 1, -1, -1):
			var slot := moving[i]
			if slot.tick != tick:
				_draw(slot, slot.target, slot.target_pose)
				_unqueue(slot)
				continue
			var at := slot.target
			if slot.previous.basis != at.basis:
				at = slot.previous.interpolate_with(at, fraction)
			else:
				at.origin = slot.previous.origin.lerp(at.origin, fraction)
			var pose := slot.target_pose # clip, sac and compression are never lerped
			if slot.phase_step != 0.0:
				pose.g = slot.from_phase + fraction * slot.phase_step
				if pose.r == Clip.CHASE:
					pose.g = fposmod(pose.g, 1.0)
			_draw(slot, at, pose)

	func submit(slot: Slot, at: Transform3D, data: Color, tick: int, smooth_phase := false) -> void:
		if slot.index >= 0:
			if tick < 0:
				slot.tick = -1
				_unqueue(slot)
				_draw(slot, at, data)
				slot.target = at
				slot.target_pose = data
				return
			# An extra presentation call in one physics step revises its endpoint;
			# it isn't another step. Preview, distant and discontinuous samples cut.
			if tick != slot.tick:
				slot.previous = slot.target
				slot.from_clip = slot.target_pose.r
				slot.from_phase = slot.target_pose.g
			var continuous := slot.tick >= 0 and tick <= slot.tick + 1 \
				and at.origin.distance_squared_to(slot.previous.origin) <= 1.0
			slot.target = at
			slot.target_pose = data
			slot.tick = tick
			slot.phase_step = 0.0
			if continuous and smooth_phase and data.r == slot.from_clip:
				var step := data.g - slot.from_phase
				if data.r == Clip.CHASE:
					step = wrapf(step, -0.5, 0.5)
				if step >= 0.0 and step < 0.4:
					slot.phase_step = step
			if continuous and (at != slot.previous or slot.phase_step != 0.0):
				if slot.pending_index < 0:
					slot.pending_index = moving.size()
					moving.append(slot)
					set_process(true)
			else:
				if not continuous:
					slot.previous = at
					slot.from_clip = data.r
					slot.from_phase = data.g
				_unqueue(slot)
				_draw(slot, at, data)
			return
		if live.size() == multimesh.instance_count:
			# Resizing clears the GPU buffer. Restore from CPU slots, never read
			# back GPU transforms on a birth, a death or a capacity increase.
			multimesh.instance_count = maxi(16, live.size() * 2)
			for other in live:
				_upload(other)
		slot.index = live.size()
		slot.at = at
		slot.data = data
		slot.tick = tick
		slot.previous = at
		slot.target = at
		slot.target_pose = data
		slot.from_clip = data.r
		slot.from_phase = data.g
		live.append(slot)
		_upload(slot)
		multimesh.visible_instance_count = live.size()

	func remove(slot: Slot) -> void:
		if slot.index < 0:
			return
		clear_hit(slot)
		_unqueue(slot)
		var last: Slot = live.pop_back()
		if last != slot:
			last.index = slot.index
			live[last.index] = last
			_upload(last)
		slot.index = -1
		multimesh.visible_instance_count = live.size()

	func _exit_tree() -> void:
		# The store can leave before its actors. Invalidate retained handles
		# here too, without asking a freed batch to restore GPU data later.
		for slot in live:
			slot.index = -1
			slot.pending_index = -1
			slot.hit_index = -1
			slot.hit_left = 0.0
		live.clear()
		moving.clear()
		flashing.clear()
		multimesh.visible_instance_count = 0
		set_process(false)


class DrawStore extends Node3D:
	var forms: Dictionary = {}
	var contacts: DrawBatch
	var _eye_tick := -1
	var _eye := Vector3.INF

	# Only nearby moving instances enter a render list; a closing jaw or claw
	# merits sub-tick samples farther out than an ordinary travelling body.
	func motion_tick(at: Vector3, attacking: bool) -> int:
		if not Engine.is_in_physics_frame() or not is_inside_tree():
			return -1
		var tick := Engine.get_physics_frames()
		if tick != _eye_tick:
			_eye_tick = tick
			var camera := get_viewport().get_camera_3d()
			_eye = camera.global_position if camera != null else Vector3.INF
		var range_squared := 32.0 * 32.0 if attacking else 16.0 * 16.0
		return tick if _eye.distance_squared_to(at) <= range_squared else -1

	func _ready() -> void:
		# top_level prevents subsequent inheritance; a transformed preview
		# parent must not supply an initial transform on tree entry either.
		global_transform = Transform3D.IDENTITY


class Handle:
	var _body: Node3D
	var _has_contact_normal := false
	var _has_contact_drop := false
	var _form: DrawBatch
	var _contacts: DrawBatch
	var _skin := Slot.new()
	var _shadow := Slot.new()
	var _store: DrawStore
	var _stroke_contact := 0.0
	var _entry_gait := -1.0
	var _armed := 0.0
	var _size := 1.0
	var _seed := 0.0
	var _burst := false
	var _pose := Color.WHITE
	var _last_clip := Clip.IDLE
	var _last_progress := 0.0
	var _impact_frame := -1
	var _impact_clip := Clip.BITE

	func paid_hit() -> void:
		if is_instance_valid(_form):
			_form.paid_hit(_skin)

	func clear_hit() -> void:
		if is_instance_valid(_form):
			_form.clear_hit(_skin)

	## Call after movement with normalized phase progress and gait cycles. A
	## stationary/preview body can also request IDLE with an explicit time.
	func present(phase: String, progress: float, stride_phase: float, squash: float) -> void:
		if not is_instance_valid(_body) or not is_instance_valid(_form):
			return
		var p := clampf(progress, 0.0, 1.0)
		var clip := Clip.IDLE
		var sample_time := p
		var compression := clampf(squash, 0.0, 1.0)
		_burst = false
		match phase:
			"CHASE", "CRAWL":
				clip = Clip.CHASE
				sample_time = fposmod(stride_phase, 1.0)
			"BITE": clip = Clip.BITE
			"STROKE": clip = Clip.STROKE
			"MAW_LOAD", "MAW_OPEN", "MAW_CLOSE":
				clip = Clip.BITE
				# Retain the original mantle load, then open the real rigged
				# jaw. Never advance across the bite's short closing key.
				sample_time = OPEN_JAW_PHASE
				if phase == "MAW_LOAD":
					sample_time *= smoothstep(0.0, 0.88, p)
				elif phase == "MAW_CLOSE":
					sample_time *= 1.0 - smoothstep(0.0, 1.0, p)
			"FUSE": clip = Clip.FUSE
			"HIT": clip = Clip.HIT
			"DEAD": clip = Clip.DEAD
			"BURST": _burst = true
			"EMERGE":
				sample_time = fposmod(_seed + p, 1.0)
				compression = maxf(compression, 1.0 - smoothstep(0.0, 0.85, p))
			_:
				sample_time = fposmod(_seed + p, 1.0)
		# Several physics steps can run before a single draw. Latch the actual
		# closing pose across that batch (including an immediate chase), never
		# delay a hit reaction, corpse or burst, and never advance combat here.
		var frame := Engine.get_process_frames()
		var attack := clip == Clip.BITE or clip == Clip.STROKE
		var contact := _stroke_contact if clip == Clip.STROKE else 0.60
		if clip != _last_clip:
			_entry_gait = _skin.data.g if _skin.index >= 0 and _skin.data.r == Clip.CHASE else -1.0
		if attack and not phase.begins_with("MAW_") and _last_clip == clip and _last_progress < contact and p >= contact:
			_impact_clip = clip
			_impact_frame = frame
		elif not attack and phase != "CHASE" and phase != "IDLE" and phase != "RECOVER":
			_impact_frame = -1
		_last_clip = clip
		_last_progress = p
		if frame == _impact_frame and (clip == _impact_clip or clip == Clip.CHASE or clip == Clip.IDLE):
			clip = _impact_clip
			sample_time = _stroke_contact if clip == Clip.STROKE else 0.60
		# 4.7 GLES3 _multimesh_instance_set_custom_data writes half-floats,
		# not UNORM bytes. The integer clip and fractional hit pulse stay separate.
		var sac := _armed
		if (attack or clip == Clip.FUSE) and _entry_gait >= 0.0:
			# Blue's two interior bands carry a frozen gait phase. The shader
			# reads it only in windup, using the actual rendered sub-tick phase.
			sac = 0.125 + 0.5 * _armed + 0.25 * _entry_gait
		_pose = Color(float(clip), sample_time, sac, compression)
		_sync()

	func _sync() -> void:
		if not is_instance_valid(_form) or not is_instance_valid(_contacts) or not is_instance_valid(_body):
			return
		if _burst or not _body.is_visible_in_tree() or _body.is_queued_for_deletion():
			_form.remove(_skin)
			_contacts.remove(_shadow)
			return
		# Both the shell and contact markers use this same support transform.
		var floor_up := Vector3.UP
		if _has_contact_normal:
			floor_up = _body.call(&"contact_normal")
		elif _body is CharacterBody3D:
			var actor := _body as CharacterBody3D
			floor_up = actor.get_floor_normal() if actor.is_on_floor() else Vector3.ZERO
		var drop := float(_body.call(&"contact_drop")) if _has_contact_drop else 0.0
		var at := Support.pose(_body.global_transform, floor_up, drop, _size)
		var attack := _pose.r == Clip.BITE or _pose.r == Clip.STROKE or _pose.r == Clip.FUSE
		var tick := _store.motion_tick(at.origin, attack)
		var smooth_phase := (attack or _pose.r == Clip.CHASE) and _impact_frame != Engine.get_process_frames()
		_form.submit(_skin, at, _pose, tick, smooth_phase)
		if floor_up.is_zero_approx():
			_contacts.remove(_shadow)
			return
		at.origin += floor_up * 0.012
		_contacts.submit(_shadow, at, Color.WHITE, tick)

	func release() -> void:
		if is_instance_valid(_body):
			if _body.tree_exiting.is_connected(release):
				_body.tree_exiting.disconnect(release)
			if _body.visibility_changed.is_connected(_sync):
				_body.visibility_changed.disconnect(_sync)
		if is_instance_valid(_form):
			_form.remove(_skin)
		if is_instance_valid(_contacts):
			_contacts.remove(_shadow)
		_body = null
		_store = null
		_form = null
		_contacts = null


static func bind_body(body: Node3D, form: int, volatile_body: bool, phase_seed: int, body_size := 1.0) -> Handle:
	var handle := Handle.new()
	if not is_instance_valid(body) or not body.is_inside_tree() or form < 0 or form > 3:
		push_error("Blood Spawn requires a body in the tree and a form in 0..3")
		return handle
	# Keep sibling actors together even under different mob holders. Stop at
	# the viewport boundary: a lookbook's or GatePreparation's SubViewport must
	# own its own DrawStore so reparenting a prepared stage never leaks an orphan
	# BloodSpawnDraws child into the live world.
	var viewport := body.get_viewport()
	var scope := body.get_parent()
	if viewport is SubViewport:
		scope = viewport
	else:
		while scope != viewport and scope.get_parent() != viewport:
			scope = scope.get_parent()
	var store := scope.get_meta(STORE_KEY, null) as DrawStore if scope.has_meta(STORE_KEY) else null
	if store == null:
		store = DrawStore.new()
		store.name = "BloodSpawnDraws"
		store.top_level = true # buffers contain actor GLOBAL transforms
		scope.set_meta(STORE_KEY, store)
		if scope.is_node_ready():
			scope.add_child(store)
		else:
			# bind_body may be called in a child's _ready, while the parent
			# is still iterating children and cannot accept new siblings.
			scope.ready.connect(scope.add_child.bind(store), CONNECT_ONE_SHOT)
	if not store.forms.has(form):
		var batch := _make_form(form)
		store.forms[form] = batch
		if batch != null:
			store.add_child(batch)
	if store.forms[form] == null:
		return handle
	if store.contacts == null:
		var plane := PlaneMesh.new()
		plane.size = Vector2(1.14, 1.36)
		plane.subdivide_width = 0
		plane.subdivide_depth = 0
		var shadow := ShaderMaterial.new()
		shadow.shader = CONTACT_SHADER
		store.contacts = DrawBatch.new()
		store.contacts.name = "BloodSpawnContacts"
		store.contacts.setup(plane, shadow, false)
		store.contacts.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		store.add_child(store.contacts)
	handle._body = body
	handle._store = store
	handle._size = body_size
	handle._stroke_contact = STROKE_CONTACT[form]
	handle._has_contact_normal = body.has_method(&"contact_normal")
	handle._has_contact_drop = body.has_method(&"contact_drop")
	handle._armed = 1.0 if volatile_body else 0.0
	handle._seed = float(posmod(phase_seed * 73, 1021)) / 1021.0
	handle._form = store.forms[form]
	handle._contacts = store.contacts
	body.tree_exiting.connect(handle.release)
	body.visibility_changed.connect(handle._sync)
	handle.present("IDLE", 0.0, 0.0, 0.0)
	return handle


static func _static_init() -> void:
	for form in FORM_SCENES.size():
		_art.append(_prepare_form(form))


static func _prepare_form(form: int) -> FormArt:
	var poses := POSES[form]
	if poses.get_width() != 256 or poses.get_height() % 80 != 0:
		push_error("Blood Spawn VAT %d needs 80 vertical slices, each 256 pixels wide" % form)
		return null
	var state := FORM_SCENES[form].get_state()
	var frames: Dictionary[NodePath, Transform3D] = {}
	var source: ArrayMesh
	var to_body := Transform3D.IDENTITY
	for node in state.get_node_count():
		var local := Transform3D.IDENTITY
		var part: ArrayMesh
		for prop in state.get_node_property_count(node):
			match state.get_node_property_name(node, prop):
				&"transform": local = state.get_node_property_value(node, prop)
				&"mesh": part = state.get_node_property_value(node, prop) as ArrayMesh
		var frame: Transform3D = frames.get(state.get_node_path(node, true), Transform3D.IDENTITY) * local
		frames[state.get_node_path(node)] = frame
		if part != null:
			if source != null:
				push_error("Multiple meshes in Blood Spawn form %d" % form)
				return null
			source = part
			to_body = frame
	if source == null or source.get_surface_count() != 1:
		push_error("Blood Spawn form %d must import as one mesh with one surface" % form)
		return null
	var mesh := source.duplicate(false) as ArrayMesh
	var vat_bounds := (to_body * source.get_aabb()).grow(128.0 / 127.0)
	var compressed := Transform3D(Basis.from_scale(Vector3(1.14, 0.66, 1.14)), Vector3.ZERO)
	# MultiMesh then encloses this local box at every live instance transform.
	mesh.custom_aabb = vat_bounds.merge(compressed * vat_bounds)
	# An importer-generated position-only shadow mesh lacks our UV2 addresses.
	mesh.shadow_mesh = null
	var material := ShaderMaterial.new()
	material.shader = HIDE_SHADER
	material.set_shader_parameter("mesh_to_body", to_body)
	material.set_shader_parameter("normal_to_body", to_body.basis.inverse().transposed())
	material.set_shader_parameter("hide_paint", PAINT)
	material.set_shader_parameter("poses", poses)
	material.set_shader_parameter("hit_hdr_energy", HitFeedback.Stock.hit_overlay().get_shader_parameter("hdr_energy"))
	material.set_shader_parameter("hit_punch", HitFeedback.PUNCH)
	var art := FormArt.new()
	art.mesh = mesh
	art.material = material
	return art


## Shared presentation only; the warmup and every store use the same VAT
## mesh/paint pair. Instance transform and attack clocks remain store-local.
static func form_art(form: int) -> FormArt:
	return _art[form]


static func _make_form(form: int) -> DrawBatch:
	var art := form_art(form)
	if art == null:
		return null
	var batch := DrawBatch.new()
	batch.name = "BloodSpawnForm%d" % form
	batch.setup(art.mesh, art.material, true)
	return batch
