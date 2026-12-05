extends Node3D
## Death effect: the head an arrow took off.
##
## A killing headshot is spent on the head. A rigged body keeps its skeleton: the
## head bone collapses into the neck it left, and the head itself is skinned once
## into a mesh of its own - only the triangles that head owns, at the pose it
## died in - so the corpse is left a stump and the head becomes a piece in the
## world. A procedural body hands its head node over whole. The head then lives
## as its own small body: the arrow's momentum throws it, gravity drops it, the
## ground stops it, and it rolls to a rest with the shaft still buried in it.
##
## Presentation only: nothing here owns damage, loot or authority. The host and
## every replica throw a head from the same death cause, so a guest sees the
## decapitation the host does.

const Bow = preload("res://scripts/bow.gd")
const BloodFx = preload("res://scripts/blood_fx.gd")
const CorpsePhysics = preload("res://scripts/corpse_physics.gd")
const Perf = preload("res://scripts/perf_probe.gd")
const Surface = preload("res://scripts/sever_surface.gd")
const Partition = preload("res://scripts/sever_partition.gd")
const Inputs = preload("res://scripts/sever_inputs.gd")
const FITTED = preload("res://assets/vfx/sever_inputs.res")

const WORLD_MASK := 1
const GRAVITY := 17.0
## The share of the arrow's speed the head takes, and its floor and ceiling: a
## 55 m/s shaft would fling a skull clean out of the fight, a slow one would drop
## it at the corpse's feet.
const SPEED_SHARE := 0.16
const MIN_SPEED := 3.2
const MAX_SPEED := 7.5
## The upward kick that makes the head arc instead of sliding down the shot's
## own line.
const LIFT := 1.7
const RESTITUTION := 0.26
## How much of the head's tangential speed the ground keeps on a bounce, and the
## friction it bleeds every frame it is rolling.
const GROUND_GRIP := 0.62
const GROUND_FRICTION := 2.2
const TUMBLE := 6.5
const REST_SPEED := 0.22
const REST_FRAMES := 3
## A head that has left its neck is a point, not a head: the corpse's bone keeps
## its joint and loses its volume.
const STUMP_SCALE := 0.001
const MIN_RADIUS := 0.09
const MAX_RADIUS := 0.30

var _motion: WorldMotion
var _radius := 0.18
var _base := Basis.IDENTITY
var _spin := Basis.IDENTITY
var _tumble := Vector3.ZERO
var _void_y := -30.0
## Only file-backed mesh *inputs* are shared. A new pose palette, output arrays,
## material selection and rigid mesh belong to each victim, even within a tick.
static var _sources := {}
static var _subsets := {}


class CutMesh extends MeshInstance3D:
	var lowest := Vector3.INF
	var seam := PackedVector3Array()


## Immutable packed inputs for the worker. The render hold uses the source
## meshes and separate, frozen render-server palettes; no live rig is retained.
class SurfaceJob:
	var input: Dictionary
	var palette: Array[Transform3D]
	var into: Transform3D
	var plane: Vector3
	var bisect: bool
	var result: Array

	func solve() -> void:
		var arrays := Surface.pose(input, palette, into)
		if bisect:
			result = Partition.partition(arrays, plane)
		else:
			var order: PackedInt32Array = input.get("first", PackedInt32Array())
			result = [{"arrays": arrays, "lowest": Surface.lowest_vertex(arrays, order)}]


## No AnimationPlayer, scripts, bone modifiers or physics skeleton. These are
## plain draw instances of the *original* material surfaces. Their only bone
## source is an immutable palette belonging to this victim.
class FrozenLayer extends MeshInstance3D:
	var palette_rid := RID()

	func _ready() -> void:
		if palette_rid.is_valid():
			RenderingServer.instance_attach_skeleton(get_instance(), palette_rid)


class FrozenPose extends Node3D:
	var local_bounds := AABB()
	var palettes: Array[RID] = []

	func freeze_palette(poses: Array[Transform3D]) -> RID:
		var rid := RenderingServer.skeleton_create()
		RenderingServer.skeleton_allocate_data(rid, poses.size(), false)
		for i in poses.size():
			RenderingServer.skeleton_bone_set_transform(rid, i, poses[i])
		palettes.append(rid)
		return rid

	func include_layer(source: MeshInstance3D, into: Transform3D, palette: RID) -> void:
		var layer := FrozenLayer.new()
		layer.skeleton = NodePath()
		layer.mesh = source.mesh
		layer.transform = into
		layer.layers = source.layers
		layer.cast_shadow = source.cast_shadow
		layer.transparency = source.transparency
		layer.material_override = source.material_override
		layer.material_overlay = source.material_overlay
		for b in source.get_blend_shape_count():
			layer.set_blend_shape_value(b, source.get_blend_shape_value(b))
		for param in RenderingServer.instance_geometry_get_shader_parameter_list(source.get_instance()):
			layer.set_instance_shader_parameter(param.name, source.get_instance_shader_parameter(param.name))
		for s in source.mesh.get_surface_count():
			var mat := source.get_surface_override_material(s)
			if mat != null:
				layer.set_surface_override_material(s, mat)
		layer.palette_rid = palette
		add_child(layer)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_PREDELETE:
			for rid in palettes:
				RenderingServer.free_rid(rid)


class SideRequest:
	var jobs: Array[SurfaceJob] = []
	var materials: Array[Material] = []
	var bisect: bool
	var held: FrozenPose
	var _task := -1

	func freeze(tree: SceneTree) -> void:
		# A worker only receives the plane and packed CPU inputs. It does not
		# draw, read a mesh, look up a bone or post callbacks into a dying scene.
		# Don't occupy every pool thread: the live world also uses them for
		# physics and culling. The authored hold allows one low-priority item
		# per cut, not a fork/join barrier in another subsystem's next frame.
		_task = WorkerThreadPool.add_task(_clip.bind(jobs), false, "Clip held pose")
		var root := tree.root
		var collector := root.get_node_or_null("CutTaskCollector") as TaskCollector
		if collector == null:
			collector = TaskCollector.new()
			collector.name = "CutTaskCollector"
			collector.process_mode = Node.PROCESS_MODE_ALWAYS
			root.add_child(collector, false, Node.INTERNAL_MODE_BACK)
		collector.pending.append(self)
		collector.set_process(true)

	static func _clip(work: Array[SurfaceJob]) -> void:
		for job in work:
			job.solve()

	func ready() -> bool:
		if _task < 0:
			return true
		if not WorkerThreadPool.is_task_completed(_task):
			return false
		_reap()
		return true

	func _reap() -> void:
		if _task >= 0:
			WorkerThreadPool.wait_for_task_completion(_task)
			_task = -1

	func publish() -> Array:
		if not ready():
			return [] # Never block a physics or draw frame waiting for clipping.
		var pieces := [null, null] if bisect else [null]
		for i in jobs.size():
			var result := jobs[i].result
			for side in result.size():
				var surface: Dictionary = result[side]
				if surface.is_empty():
					continue
				var piece: CutMesh = pieces[side]
				if piece == null:
					piece = CutMesh.new()
					piece.name = "GoreHalf" if bisect else "GorePiece"
					piece.mesh = ArrayMesh.new()
					pieces[side] = piece
				var mesh := piece.mesh as ArrayMesh
				mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surface.arrays, [], {}, Inputs.custom_flags(surface.arrays))
				mesh.surface_set_material(mesh.get_surface_count() - 1, materials[i])
				var low: Vector3 = surface.lowest
				if low.y < piece.lowest.y:
					piece.lowest = low
				if bisect:
					piece.seam.append_array(surface.seam)
		return pieces


## Owns task handles independently of individual corpse/level lifetimes. Only
## engine shutdown drains unfinished work. Scene changes never wait for it.
class TaskCollector extends Node:
	var pending: Array[SideRequest] = []

	func _process(_delta: float) -> void:
		for i in range(pending.size() - 1, -1, -1):
			if pending[i].ready():
				pending.remove_at(i)
		if pending.is_empty():
			set_process(false)

	func _exit_tree() -> void:
		for request in pending:
			request._reap()
		pending.clear()


## An unscaled sweep proxy, independent of the rig's (possibly scaled) visual
## frame. It can see scenery, but neither combat queries nor other debris see it.
## The piece owns it even during scene teardown; sleeping pieces discard it.
class WorldMotion extends CharacterBody3D:
	const SKIN := 0.001
	var support := Vector3.ZERO
	var quiet_ticks := 0
	var _support_check := KinematicCollision3D.new()

	func attach(piece: Node3D, shape: Shape3D, pose: Transform3D) -> void:
		collision_layer = 0
		collision_mask = WORLD_MASK
		top_level = true
		var slot := create_shape_owner(self)
		shape_owner_add_shape(slot, shape)
		piece.add_child(self, false, Node.INTERNAL_MODE_BACK)
		global_transform = pose

	func advance(delta: float, bounce: float) -> void:
		velocity += Vector3.DOWN * GRAVITY * delta
		support = Vector3.ZERO
		var remaining := delta
		# A floor followed by a wall (or vice versa) in one tick. Never spend
		# the remaining displacement without checking it from the safe point.
		for contact in 3:
			var motion := velocity * remaining
			if motion.length_squared() < 1e-12:
				break
			var hit := move_and_collide(motion, false, SKIN, true)
			if hit == null:
				break
			var normal := hit.get_normal()
			var incoming := -velocity.dot(normal)
			remaining *= clampf(hit.get_remainder().dot(motion) / motion.length_squared(), 0.0, 1.0)
			if incoming < 0.0:
				continue # Recovery from an initial overlap, already moving out.
			velocity = velocity.slide(normal)
			if incoming > 1.4:
				velocity = velocity * GROUND_GRIP + normal * incoming * bounce
				if bounce > 0.0:
					continue
			if normal.y > 0.5:
				if support == Vector3.ZERO:
					velocity = velocity.move_toward(Vector3.ZERO, GROUND_FRICTION * delta)
				support = normal

	func at_rest() -> bool:
		# Do not sleep at the apex, against a wall, or on a grade where the
		# next few ticks of tangential gravity will overcome rolling friction.
		if support == Vector3.ZERO or velocity.length_squared() >= REST_SPEED * REST_SPEED \
				or Vector3.DOWN.slide(support).length() * GRAVITY > GROUND_FRICTION:
			quiet_ticks = 0
			return false
		quiet_ticks += 1
		return quiet_ticks >= REST_FRAMES \
			and test_move(global_transform, Vector3.DOWN * (4.0 * SKIN), _support_check, SKIN, true) \
			and _support_check.get_normal().y > 0.5


## The guarantee that a piece of body is gone: the collapse runs last in the
## frame, after every writer a rig has (a clip solve, a ragdoll bake, a script
## posing the bone), so no pose pipeline can draw it back onto the corpse. With
## `point` set, the bones collapse onto one place in the skeleton instead of onto
## their own joints - a body taken off at a cut keeps a stump where the cut was.
class Stump extends Node:
	const COLLAPSE := 0.001
	var bones := PackedInt32Array()
	## Skeleton-space collapse point; `INF` collapses each bone on its own origin.
	var point := Vector3.INF
	var _skeleton: Skeleton3D

	func _ready() -> void:
		process_priority = 1000
		process_physics_priority = 1000
		_skeleton = get_parent() as Skeleton3D

	# Combat rigs solve on physics ticks as well as displayed frames. Under
	# catch-up or headless play several poses can land before an idle callback.
	func _physics_process(_delta: float) -> void:
		enforce()

	func _process(_delta: float) -> void:
		enforce()

	## Collapses the bones again if a pose write gave them volume back.
	## Idempotent, and the one place the removal can be checked from.
	func enforce() -> void:
		if _skeleton == null:
			return
		var count := _skeleton.get_bone_count()
		for bone in bones:
			if bone < 0 or bone >= count:
				continue
			var pose := _skeleton.get_bone_pose(bone)
			if pose.basis.get_scale().x < 0.01:
				continue
			if point.is_finite():
				var parent := _skeleton.get_bone_parent(bone)
				var parent_pose := Transform3D.IDENTITY if parent < 0 \
					else _skeleton.get_bone_global_pose(parent)
				_skeleton.set_bone_pose(bone, parent_pose.affine_inverse() \
					* Transform3D(Basis().scaled(Vector3.ONE * COLLAPSE), point))
			else:
				_skeleton.set_bone_pose(bone,
					Transform3D(pose.basis.scaled(Vector3.ONE * COLLAPSE), pose.origin))


## Throws the head of `visual` off along `shot` - the arrow's velocity - and
## leaves a stump behind. Returns the flying head, or null when this body has no
## head to give.
static func sever(visual: Node3D, shot: Vector3, damage: float) -> Node3D:
	if not is_instance_valid(visual) or shot.length_squared() < 0.0001:
		return null
	var skeleton := CorpsePhysics.skeleton_in(visual)
	var bone := head_bone(skeleton)
	var head: Node3D = null
	if bone < 0 and visual.has_method("sever_head"):
		var cut: Variant = visual.call("sever_head")
		if cut is Node3D and is_instance_valid(cut):
			head = cut
			skeleton = null
	if bone < 0 and head == null:
		return null
	# The head's own frame: its bone (or node) handed over whole, spun about the
	# point a shot actually lands on rather than about the neck joint it hung
	# from, so the skull turns over on itself as it goes.
	var origin := Transform3D.IDENTITY
	if head != null:
		origin = head.global_transform
	else:
		origin = skeleton.get_global_transform() * skeleton.get_bone_global_pose(bone)
	var center := origin.origin
	if visual.has_method("head_hitbox_center"):
		var point: Variant = visual.call("head_hitbox_center")
		if point is Vector3 and (point as Vector3).is_finite():
			center = point
	var frame := Transform3D(origin.basis, center)
	var radius := MIN_RADIUS
	if visual.has_method("head_hit_profile"):
		var profile: Vector2 = visual.call("head_hit_profile")
		if profile.y > 0.0:
			var grown: float = maxf(visual.global_transform.basis.get_scale().y, 0.1)
			radius = clampf(profile.y * 1.35 * grown, MIN_RADIUS, MAX_RADIUS)
	var flight = new()
	flight.name = "SeveredHead"
	visual.add_child(flight)
	flight.top_level = true
	flight.setup(visual, shot, frame, frame.affine_inverse() * origin, radius,
		skeleton, bone, head, damage)
	_stump(visual, skeleton, bone, center, shot, damage)
	if bone >= 0:
		_spurt(flight, visual, skeleton, bone, shot, damage)
	return flight


## The deforming head bone. The rigs name it `Head` (the five devils, the ranger)
## or `head` (the Cinder devil, the forest mobs, the wolf), and the capitalised
## rigs carry an empty `head` helper below it, so the outer one is the head.
static func head_bone(skeleton: Skeleton3D) -> int:
	if skeleton == null:
		return -1
	var found := -1
	for index in skeleton.get_bone_count():
		if skeleton.get_bone_name(index).to_lower() != "head":
			continue
		if found < 0 or _is_ancestor_of(skeleton, index, found):
			found = index
	return found


static func _is_ancestor_of(skeleton: Skeleton3D, ancestor: int, bone: int) -> bool:
	var parent := skeleton.get_bone_parent(bone)
	while parent >= 0:
		if parent == ancestor:
			return true
		parent = skeleton.get_bone_parent(parent)
	return false


## What the corpse keeps: the head bone loses its volume where it hangs - so the
## stump stays welded to the neck and falls with the body - and the neck takes a
## fresh soak.
static func _stump(visual: Node3D, skeleton: Skeleton3D, bone: int,
		center: Vector3, shot: Vector3, damage: float) -> void:
	if skeleton != null and bone >= 0:
		# The frame the head leaves: shrink now, and keep it shrunk through the
		# modifier so no later pose solve can give the corpse its head back.
		var pose := skeleton.get_bone_pose(bone)
		skeleton.set_bone_pose(bone,
			Transform3D(pose.basis.scaled(Vector3.ONE * STUMP_SCALE), pose.origin))
		skeleton.force_update_all_bone_transforms()
		if skeleton.find_child("HeadStump", false, false) == null:
			var stump := Stump.new()
			stump.name = "HeadStump"
			stump.bones = PackedInt32Array([bone])
			skeleton.add_child(stump)
	var amount: float = maxf(damage, 10.0)
	if visual.has_method("blood_anchor"):
		var rig: Node3D = visual.call("blood_anchor")
		if is_instance_valid(rig):
			BloodFx.wound(visual, rig, center, amount, true, true)
	# The neck's own fountain, not a contact spray: a head coming off is the one
	# death in the game that should be read in blood from across the room.
	BloodFx.arterial(visual, center, shot, amount, 1.0)


## A decapitated body does not bleed once: three more jets leave the stump as the
## corpse goes down, each read from the neck as it is at that moment.
static func _spurt(flight: Node3D, visual: Node3D, skeleton: Skeleton3D, bone: int,
		shot: Vector3, damage: float) -> void:
	if not is_instance_valid(flight) or skeleton == null or bone < 0:
		return
	var tween := flight.create_tween()
	var times := [0.14, 0.30, 0.52]
	var shares := [0.62, 0.46, 0.34]
	var previous := 0.0
	for index in times.size():
		tween.tween_interval(float(times[index]) - previous)
		previous = float(times[index])
		tween.tween_callback(_pulse.bind(visual, skeleton, bone, shot,
			damage * float(shares[index])))


static func _pulse(visual: Node3D, skeleton: Skeleton3D, bone: int, shot: Vector3,
		damage: float) -> void:
	if not is_instance_valid(visual) or not is_instance_valid(skeleton):
		return
	if not skeleton.is_inside_tree():
		return
	var at: Vector3 = (skeleton.get_global_transform()
		* skeleton.get_bone_global_pose(bone)).origin
	BloodFx.arterial(visual, at, shot, maxf(damage, 8.0), 0.8)


func setup(visual: Node3D, shot: Vector3, frame: Transform3D, offset: Transform3D,
		radius: float, skeleton: Skeleton3D, bone: int, head: Node3D,
		damage: float) -> void:
	_base = frame.basis
	_void_y = minf(-30.0, frame.origin.y - 30.0)
	_radius = radius
	var sphere := SphereShape3D.new()
	sphere.radius = radius
	_motion = WorldMotion.new()
	_motion.attach(self, sphere, Transform3D(Basis.IDENTITY, frame.origin))
	if head != null:
		var holder := head.get_parent()
		if holder != null:
			holder.remove_child(head)
		head.top_level = false
		add_child(head)
		head.transform = offset
		head.visible = true
	elif skeleton != null and bone >= 0:
		var piece := _build_head(visual, skeleton, bone, frame)
		if is_instance_valid(piece):
			add_child(piece)
			# The piece comes out of a wound: it is wet before it is thrown.
			BloodFx.stain_projectile(piece, maxf(damage, 10.0))
	var direction := shot.normalized()
	var speed: float = clampf(shot.length() * SPEED_SHARE, MIN_SPEED, MAX_SPEED)
	_motion.velocity = direction * speed + Vector3.UP * LIFT
	# Rolling axis for a head moving along the shot, plus the tumble a head takes
	# in the air; the ground hands it the first and takes the second.
	var axis := Vector3.UP.cross(direction)
	if axis.length_squared() < 0.001:
		axis = Vector3.RIGHT
	_tumble = (axis.normalized() * 0.55 - _base.z.normalized() * 0.85).normalized() * TUMBLE
	_apply()
	_place_shaft(shot, maxf(damage, 10.0))


## The head as a mesh of its own: every skinned surface that draws on this rig is
## posed once at the lethal frame and only the triangles that head owns are kept,
## so the piece carries the rig's own skin, materials and normals and nothing of
## the body it left. The vertices are written in the head's frame, so the flight
## moves them rigidly and the corpse's own skin is never dragged along.
##
## Every mesh that skins to the skeleton is read, not only the body's own: a
## ranger's hood, coif or helm is a separate skinned mesh bound to the same bones,
## so it is part of the head and leaves with it. A mesh that is not drawn right
## now (the armour sets the body is not wearing) is never cut in.
func _build_head(visual: Node3D, skeleton: Skeleton3D, bone: int,
		frame: Transform3D) -> MeshInstance3D:
	var owned := {bone: true}
	for index in skeleton.get_bone_count():
		if _is_ancestor_of(skeleton, bone, index):
			owned[index] = true
	return build_piece(visual, skeleton, frame, owned)


## The head and side chop keep complete triangles by their three corners' bind
## ownership. The overhead clips the actual death pose against the blade plane.
static func build_piece(visual: Node3D, skeleton: Skeleton3D, frame: Transform3D,
		owned: Dictionary) -> CutMesh:
	return _extract(visual, skeleton, frame, owned, Vector3.ZERO, false)[0]


static func build_sides(visual: Node3D, skeleton: Skeleton3D, frame: Transform3D,
		normal: Vector3) -> Array:
	return _extract(visual, skeleton, frame, {}, (frame.basis.inverse() * normal).normalized(), true)


static func _extract(visual: Node3D, skeleton: Skeleton3D, frame: Transform3D,
		owned: Dictionary, plane: Vector3, bisect: bool) -> Array:
	Perf.begin("sever.extract")
	var request := _capture(visual, skeleton, frame, owned, plane, bisect)
	for job in request.jobs:
		job.solve()
	var pieces := request.publish()
	Perf.end()
	return pieces


## Capture mesh/material references and current skin matrices on the main
## thread. Only the CPU partition job actually bakes full posed arrays.
static func capture_sides(visual: Node3D, skeleton: Skeleton3D, frame: Transform3D,
		normal: Vector3) -> SideRequest:
	Perf.begin("sever.extract")
	var plane := (frame.basis.inverse() * normal).normalized()
	var preview := FrozenPose.new()
	var request := _capture(visual, skeleton, frame, {}, plane, true, preview)
	if request.jobs.is_empty():
		preview.free()
		Perf.end()
		return null
	request.freeze(visual.get_tree())
	Perf.end()
	return request


static func _capture(visual: Node3D, skeleton: Skeleton3D, frame: Transform3D,
		owned: Dictionary, plane: Vector3, bisect: bool, preview: FrozenPose = null) -> SideRequest:
	var request := SideRequest.new()
	request.bisect = bisect
	request.held = preview
	var to_frame := frame.affine_inverse()
	var into_rig := to_frame * skeleton.global_transform
	# All scene and current-pose reads finish before the asynchronous handoff.
	var palettes := {}
	var bounds := AABB(Vector3.INF, Vector3.ZERO)
	var shown := visual.is_visible_in_tree()
	for node: MeshInstance3D in visual.find_children("*", "MeshInstance3D", true, false):
		if node.mesh == null or node.has_meta("blood_stain") or not node.visible:
			continue
		# Mesh.visible alone includes equipment beneath an invisible carrier
		# (e.g. the goat's packed-away TravelCase). Don't draw it in the cut.
		if shown and not node.is_visible_in_tree():
			continue
		var skinned := skins_to(node, skeleton)
		if not skinned and (not bisect or node.skin != null):
			continue # Rigid equipment has its own world transform. Foreign skins don't.
		var poses: Array[Transform3D] = []
		var mask := PackedByteArray()
		var gpu := RID()
		var into := into_rig if skinned else to_frame * node.global_transform
		if skinned:
			if not palettes.has(node.skin):
				var entry := _palette(node.skin, skeleton, owned, into_rig.basis, preview != null)
				if preview != null:
					entry.append(preview.freeze_palette(entry[2]))
				palettes[node.skin] = entry
			poses = palettes[node.skin][0]
			mask = palettes[node.skin][1]
			if poses.is_empty() or (not bisect and not mask.has(1)):
				continue
			if preview != null:
				gpu = palettes[node.skin][3]
		Perf.begin("sever.inputs")
		var sources := _surface_inputs(node.mesh)
		Perf.end()
		var first_job := request.jobs.size()
		for s in sources.size():
			var row: Dictionary = sources[s]
			if not bisect and not row.is_empty():
				Perf.begin("sever.select")
				row = _owned_input(node.mesh, s, row, mask)
				Perf.end()
			if row.is_empty() or (skinned and row.binds.is_empty()):
				continue
			var job := SurfaceJob.new()
			job.input = row
			job.palette = poses
			job.into = into
			job.plane = plane
			job.bisect = bisect
			request.jobs.append(job)
			request.materials.append(node.get_active_material(s))
			if preview != null:
				bounds = Inputs.include_bounds(bounds, row, poses, into)
		if preview != null and request.jobs.size() > first_job:
			preview.include_layer(node, into, gpu)
	if preview != null:
		preview.local_bounds = bounds
	return request


static func _palette(skin: Skin, skeleton: Skeleton3D, owned: Dictionary, basis: Basis,
		freeze: bool) -> Array:
	var poses: Array[Transform3D] = []
	var draw: Array[Transform3D] = []
	var mask := PackedByteArray()
	poses.resize(skin.get_bind_count())
	mask.resize(poses.size())
	if freeze:
		draw.resize(poses.size())
	var linear := Transform3D(basis, Vector3.ZERO)
	var zero := Transform3D(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), Vector3.ZERO)
	for bind in poses.size():
		var limb := bind_bone(skin, skeleton, bind)
		if limb >= 0 and limb < skeleton.get_bone_count():
			var bone := skeleton.get_bone_global_pose(limb) * skin.get_bind_pose(bind)
			poses[bind] = linear * bone
			if freeze:
				draw[bind] = bone
			mask[bind] = int(owned.has(limb))
		else:
			poses[bind] = zero
			if freeze:
				draw[bind] = zero
	return [poses, mask, draw]


static func _owned_input(mesh: Mesh, surface: int, row: Dictionary, mask: PackedByteArray) -> Dictionary:
	# The fitted head is just a fixed subset of bind triangles. The palette,
	# not this table, determines where its vertices actually are at contact.
	if row.has("head_mask") and row.head_mask == mask:
		return row if row.get("whole_head", false) else row.head
	if not _sources.has(mesh.get_instance_id()):
		return Surface.select(row, mask)
	var key := "%d:%d:%s" % [mesh.get_instance_id(), surface, mask.hex_encode()]
	if not _subsets.has(key):
		if _subsets.size() >= 96:
			_subsets.erase(_subsets.keys()[0])
		_subsets[key] = Surface.select(row, mask)
	return _subsets[key]


## Godot needs a CPU copy for the cut. Imported rest meshes can serve many
## actors; runtime meshes/props can change, and never enter the shared table.
static func _surface_inputs(mesh: Mesh) -> Array:
	var shared := mesh is ArrayMesh and mesh.resource_path.contains(".glb::")
	var id := mesh.get_instance_id()
	if shared and _sources.has(id):
		return _sources[id]
	var sources := []
	if shared:
		var baked: Array = FITTED.lookup(mesh)
		if not baked.is_empty():
			_cache_sources(id, baked)
			return baked
	for s in mesh.get_surface_count():
		if mesh is ArrayMesh and (mesh as ArrayMesh).surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
			sources.append({})
		else:
			var format := (mesh as ArrayMesh).surface_get_format(s) if mesh is ArrayMesh else 0
			sources.append(Inputs.prepare(mesh.surface_get_arrays(s), format))
	if shared:
		_cache_sources(id, sources)
	return sources


static func _cache_sources(id: int, sources: Array) -> void:
	if _sources.size() >= 48:
		_sources.erase(_sources.keys()[0])
	_sources[id] = sources


static func bind_bone(skin: Skin, skeleton: Skeleton3D, bind: int) -> int:
	var limb := skin.get_bind_bone(bind)
	if limb >= 0:
		return limb
	var name := skin.get_bind_name(bind)
	return skeleton.find_bone(name) if name != StringName() else -1


## True when this mesh instance is skinned to `skeleton`: the imported rigs name
## it with a NodePath, and a mesh that names nothing is checked against a bind
## name, so a prop that merely sits near the body is never cut into.
static func skins_to(instance: MeshInstance3D, skeleton: Skeleton3D) -> bool:
	if instance.mesh == null or instance.skin == null or skeleton == null:
		return false
	if instance.skeleton != NodePath():
		var bound := instance.get_node_or_null(instance.skeleton)
		if bound != null:
			return bound == skeleton
	var skin := instance.skin
	return skin.get_bind_count() > 0 \
		and skeleton.find_bone(skin.get_bind_name(0)) >= 0


## The shaft stays where it landed: its tip inside the head, the rest of it out
## the back the way the shot was going.
func _place_shaft(shot: Vector3, damage: float) -> void:
	var direction := shot.normalized()
	var basis := Basis.looking_at(direction, Vector3.UP)
	var shaft := Bow.create_arrow_visual()
	add_child(shaft)
	# The arrow's modelled tip sits ARROW_LENGTH along its own -Z, so an origin
	# this far behind the head's centre puts the head on the arrow.
	var world := Transform3D(basis, global_position + basis.z * Bow.ARROW_LENGTH)
	shaft.transform = global_transform.affine_inverse() * world
	BloodFx.stain_projectile(shaft, damage)


func _physics_process(delta: float) -> void:
	_motion.advance(delta, RESTITUTION)
	if _motion.support != Vector3.ZERO:
		var axis := _motion.support.cross(_motion.velocity)
		if axis.length_squared() > 0.000001:
			_spin = Basis(axis.normalized(), axis.length() * delta / _radius) * _spin
	elif _tumble.length_squared() > 0.0001:
		_spin = Basis(_tumble.normalized(), _tumble.length() * delta) * _spin
	_apply()
	if _motion.at_rest():
		set_physics_process(false)
		_motion.queue_free()
	elif global_position.y < _void_y:
		queue_free()


func _apply() -> void:
	global_transform = Transform3D(_spin * _base, _motion.global_position)
