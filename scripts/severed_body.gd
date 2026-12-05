extends RefCounted
## Death effects for a body a blade took apart.
##
## Two cuts, one file, because they share the wound:
## - **down** (`horizontal`): a two-handed side chop opens the body a third of the
##   way down. The bones above the cut own the upper piece, the corpse keeps its
##   lower half with those bones collapsed onto the cut, and the top falls away.
## - **apart** (`vertical`): a two-handed overhead slices the body in two down the
##   blade's own plane. Both halves are cut out of the rig, every layer the corpse
##   was drawing is hidden behind them, and the two fall apart.
##
## Rigged, upright bodies only: a cut only means something on a body tall enough
## to have a third of it, and a wolf is as long as it is tall. Presentation only -
## nothing here owns damage, loot or authority, and the host and every replica
## cut the same body from the same death cause.

const SeveredHead = preload("res://scripts/severed_head.gd")
const CorpsePhysics = preload("res://scripts/corpse_physics.gd")
const BloodFx = preload("res://scripts/blood_fx.gd")
const Geo = preload("res://scripts/geo.gd")

const WORLD_MASK := 1
## Where the sideways cut sits between the feet and the head.
const CUT_SHARE := 0.62
## A cut only means something on a body tall enough to have a third of it.
const MIN_HEIGHT := 1.2
const TOPPLE_DEGREES := 82.0
## The cut is a place, not a throw: the pieces tip over where they stand.
const COILS := 5
const LUMPS := 4

const KIND_DOWN := "horizontal"
const KIND_APART := "vertical"


## Cuts `visual` in two. `force` is the shove of the blow (the blade's travel);
## `kind` is `down` for a side chop and `apart` for an overhead. Returns the
## node the pieces hang from, or null when the body cannot be cut.
static func split(visual: Node3D, force: Vector3, damage: float,
		kind: String = KIND_DOWN) -> Node3D:
	if not is_instance_valid(visual):
		return null
	var skeleton := CorpsePhysics.skeleton_in(visual)
	if skeleton == null:
		return null
	var root := skeleton.get_global_transform().origin
	var head := _head_of(visual, skeleton)
	if head.y - root.y < MIN_HEIGHT:
		return null
	var push := Vector3(force.x, 0.0, force.z)
	if push.length_squared() < 0.001:
		push = Vector3.FORWARD
	push = push.normalized()
	if kind == KIND_APART:
		return _apart(visual, skeleton, root, push, damage)
	return _down(visual, skeleton, root, head, push, damage)


## The side chop: everything above a third down leaves as one piece.
static func _down(visual: Node3D, skeleton: Skeleton3D, root: Vector3, head: Vector3,
		push: Vector3, damage: float) -> Node3D:
	var cut := Vector3(root.x, lerpf(root.y, head.y, CUT_SHARE), root.z)
	var owned := _upper_bones(skeleton, cut.y)
	if owned.is_empty():
		return null
	var frame := Transform3D(skeleton.get_global_transform().basis.orthonormalized(), cut)
	var piece := SeveredHead.build_piece(visual, skeleton, frame, owned)
	if piece == null or piece.mesh == null or piece.mesh.get_surface_count() == 0:
		return null
	var holder := _holder(visual, frame)
	holder.add_child(piece)
	# The corpse keeps the lower two thirds and nothing above the cut, and the
	# collapse happens before the ragdoll is built from the lethal pose.
	_stump(skeleton, owned, cut)
	_wound(visual, cut, push, damage)
	_fall(holder, frame, piece, push, TOPPLE_DEGREES, 0.0, 0.0, piece.lowest)
	return holder


## The overhead: the blade's own plane takes the body in two and both halves fall
## apart. The corpse draws nothing afterwards, because a vertical cut cannot be
## drawn with a bone: the halves are the body now.
static func _apart(visual: Node3D, skeleton: Skeleton3D, root: Vector3,
		push: Vector3, damage: float) -> Node3D:
	var normal := Vector3.UP.cross(push)
	if normal.length_squared() < 0.001:
		normal = Vector3.RIGHT
	normal = normal.normalized()
	var middle := Vector3(root.x, root.y + 1.0, root.z)
	var frame := Transform3D(skeleton.get_global_transform().basis.orthonormalized(),
		middle)
	var request := SeveredHead.capture_sides(visual, skeleton, frame, normal)
	if request == null:
		return null
	# Every layer the corpse was drawing goes - the skinned body, the static one
	# under it, the props - or a whole head would stand beside the cut pieces.
	for node in visual.find_children("*", "MeshInstance3D", true, false):
		(node as MeshInstance3D).visible = false
	var holder := _holder(visual, frame)
	var held := request.held
	held.name = "HeldCutPose"
	holder.add_child(held)
	var bounds := held.local_bounds
	var pending := PendingCut.new()
	pending.request = request
	pending.install_halves = _install_halves
	pending.held = held
	pending.normal = normal
	pending.center = bounds.get_center()
	pending.void_y = minf(-30.0, frame.origin.y - 30.0)
	var box := BoxShape3D.new()
	box.size = bounds.size.max(Vector3.ONE * 0.02)
	pending.attach(holder, box, Transform3D(frame.basis, frame * pending.center))
	_wound(visual, middle, push, damage)
	return holder


static func _install_halves(holder: Node3D, normal: Vector3, halves: Array,
		elapsed: float, velocity: Vector3, last_tick: int) -> void:
	# Both arms start at exactly the *current* held transform. Mesh, seam and
	# lowest vertex stay in the capture's local frame throughout the transfer.
	var frame := holder.global_transform
	for half in 2:
		var piece: SeveredHead.CutMesh = halves[half]
		if piece == null:
			continue
		var side := normal if half == 0 else -normal
		# The cut is a wound, not a parting: a face of meat closes the open side
		# of each half, or the two of them read as two whole bodies lying near each
		# other instead of one opened down the middle.
		_section(piece, frame, side)
		var arm := Node3D.new()
		arm.name = "BodyHalf"
		holder.add_child(arm)
		arm.top_level = true
		arm.global_transform = frame
		arm.add_child(piece)
		# Two halves, two falls: the cut holds for a breath, then each half goes
		# over its own base and lands flat, the far one a heartbeat later. A body
		# cut in two falls; it does not keep standing there in two pieces.
		_fall(arm, frame, piece, side,
			93.0 if half == 0 else 87.0, 0.12 if half == 0 else 0.19,
			-0.06 if half == 0 else 0.05, piece.lowest, elapsed, velocity, last_tick)


## Only this body advances gravity before publication. Both callbacks poll on
## the main thread; workers never retain the visual, the split or its proxy.
class PendingCut extends SeveredHead.WorldMotion:
	var request: SeveredHead.SideRequest
	var install_halves: Callable
	var held: SeveredHead.FrozenPose
	var normal: Vector3
	var center: Vector3
	var void_y: float
	var elapsed := 0.0
	var last_tick := -1

	func _physics_process(delta: float) -> void:
		var holder := get_parent() as Node3D
		advance(delta, 0.0)
		elapsed += delta
		last_tick = Engine.get_physics_frames()
		holder.global_position = global_position - global_basis * center
		if global_position.y < void_y:
			holder.queue_free()
		elif request != null:
			_poll(holder)
		elif at_rest():
			queue_free()

	func _process(_delta: float) -> void:
		_poll(get_parent() as Node3D)

	func _poll(holder: Node3D) -> void:
		if holder.is_queued_for_deletion() or holder.get_parent().is_queued_for_deletion() \
				or request == null or not request.ready():
			return
		var halves := request.publish()
		request = null
		set_process(false)
		if halves.is_empty() or (halves[0] == null and halves[1] == null):
			return # Keep drawing and dropping the captured body, never an empty holder.
		install_halves.call(holder, normal, halves, elapsed, velocity, last_tick)
		held.free()
		set_physics_process(false)
		queue_free()
		holder.remove_child(self)


## The cut face of one half: the meat the blade went through, filled in the plane
## from where the piece's own triangles meet it - the outline of the section, not
## a box around the half, or the face is a billboard where the body used to be.
static func _section(piece: SeveredHead.CutMesh, frame: Transform3D, side: Vector3) -> void:
	var local := frame.basis.inverse() * side
	if local.length_squared() < 0.001:
		return
	local = local.normalized()
	# Exact intersections from clipping, before the mesh is even uploaded. Never
	# re-download each half and intersect its quantized triangles with the plane.
	var points := piece.seam
	piece.seam = PackedVector3Array()
	if points.size() < 3:
		return
	# Order the crossings around the middle of the section and fill it with a fan.
	var centre := Vector3.ZERO
	for point in points:
		centre += point
	centre /= float(points.size())
	centre -= local * local.dot(centre)
	var axis_a := Vector3.UP
	var axis_b := local.cross(axis_a)
	if axis_b.length_squared() < 0.001:
		axis_b = Vector3.RIGHT
	axis_b = axis_b.normalized()
	# Compute the angle once per crossing, not twice for every sort comparison.
	var ordered: Array[Vector2] = []
	var vertices := PackedVector3Array([centre - local * 0.02])
	var indices := PackedInt32Array()
	for index in points.size():
		ordered.append(Vector2(atan2(points[index].dot(axis_a), points[index].dot(axis_b)), index))
	ordered.sort()
	for index in ordered.size():
		vertices.append(points[int(ordered[index].y)] - local * 0.02)
		indices.append(0)
		indices.append(index + 1)
		indices.append((index + 1) % ordered.size() + 1)
	var normals := PackedVector3Array()
	normals.resize(vertices.size())
	normals.fill(local)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var meat := StandardMaterial3D.new()
	meat.albedo_color = Color("3a1214")
	meat.roughness = 0.5
	meat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var slab := MeshInstance3D.new()
	slab.name = "CutFace"
	slab.mesh = mesh
	slab.material_override = meat
	piece.add_child(slab)


static func _holder(visual: Node3D, frame: Transform3D) -> Node3D:
	var holder := Node3D.new()
	holder.name = "SplitBody"
	visual.add_child(holder)
	holder.top_level = true
	holder.global_transform = frame
	return holder


## The mesh keeps its authored tip, pause and final rock. Move its bounds
## through the world on physics ticks, rather than pinning every vertex to
## the height of a ray taken once at the cut (even if it missed the floor).
static func _fall(holder: Node3D, frame: Transform3D, piece: MeshInstance3D,
		force: Vector3, degrees: float, delay: float, lean: float, lowest: Vector3,
		elapsed: float = 0.0, velocity: Vector3 = Vector3.ZERO, last_tick: int = -1) -> void:
	var push := Vector3(force.x, 0.0, force.z)
	if push.length_squared() < 0.001:
		push = Vector3.FORWARD
	push = push.normalized()
	var axis := Vector3.UP.cross(push)
	if axis.length_squared() < 0.001:
		axis = Vector3.RIGHT
	axis = (Basis(push, lean) * axis.normalized()).normalized()
	var bounds := piece.get_aabb()
	var fall := Topple.new()
	fall.center = bounds.get_center()
	fall.arm = frame.basis * (fall.center - lowest)
	fall.start_basis = frame.basis
	fall.axis = axis
	fall.void_y = minf(-30.0, frame.origin.y - 30.0)
	fall.clock = elapsed - delay
	fall.full = deg_to_rad(degrees)
	fall.velocity = velocity
	fall.last_tick = last_tick
	var box := BoxShape3D.new()
	box.size = bounds.size.max(Vector3.ONE * 0.02)
	fall.attach(holder, box, Transform3D(frame.basis, frame * fall.center))


class Topple extends SeveredHead.WorldMotion:
	const MAX_TURN_STEP := 0.12 # radians; bound reorientation beside thin walls
	var center := Vector3.ZERO # local offset from visual origin to box center
	var arm := Vector3.ZERO # world offset from hinge to center at the cut
	var start_basis := Basis.IDENTITY
	var axis := Vector3.RIGHT
	var clock := 0.0 # Physics seconds since this half's authored release.
	var full := 0.0
	var last_tick := -1
	var applied := 0.0
	var void_y := -30.0

	# Same authored quad-in, quad-in, sine-out rock as the side chop. Sampling
	# one physics clock means publishing a late mesh never restarts its delay.
	func target_angle() -> float:
		if clock < 0.0:
			return 0.0
		if clock < 0.20:
			var t := clock / 0.20
			return full * 0.45 * t * t
		if clock < 0.50:
			var t := (clock - 0.20) / 0.30
			return full * (0.45 + 0.55 * t * t)
		return full * (1.0 - 0.04 * sin(clampf((clock - 0.50) / 0.13, 0.0, 1.0) * PI * 0.5))

	func _physics_process(delta: float) -> void:
		# A physics poll can publish while the tree is dispatching this tick.
		# The shared sweep already spent it; don't apply gravity or time twice.
		var tick := Engine.get_physics_frames()
		if last_tick == tick:
			return
		last_tick = tick
		clock += delta
		var angle := target_angle()
		var blocked := false
		var holder := get_parent() as Node3D
		if angle != applied:
			var next := move_toward(applied, angle, MAX_TURN_STEP)
			var turn := Basis(axis, next)
			var swing := (turn * arm - Basis(axis, applied) * arm).slide(Vector3.UP)
			var before := global_transform
			global_basis = turn * start_basis
			# The hinge drives lateral motion, never the landing height. Sweep
			# the oriented bounds; don't keep tipping through a blocking wall.
			var hit := move_and_collide(swing, false, SKIN, true)
			if hit != null and absf(hit.get_normal().y) < 0.5 and swing.dot(hit.get_normal()) < 0.0:
				global_transform = before
				blocked = true
			else:
				applied = next
		advance(delta, 0.0)
		holder.global_transform = Transform3D(global_basis, global_position - global_basis * center)
		if global_position.y < void_y:
			holder.queue_free()
		elif clock >= 0.63 and (applied == angle or blocked) and at_rest():
			set_physics_process(false)
			queue_free() # Only the held mesh remains.


## The bones that own everything above the cut: every bone whose origin is above
## it, plus everything hanging off those bones (a jaw, a hand, a slung club).
static func _upper_bones(skeleton: Skeleton3D, cut_y: float) -> Dictionary:
	var owned := {}
	for index in skeleton.get_bone_count():
		var origin: Vector3 = (skeleton.get_global_transform()
			* skeleton.get_bone_global_pose(index)).origin
		if origin.y > cut_y:
			owned[index] = true
	var changed := true
	while changed:
		changed = false
		for index in skeleton.get_bone_count():
			if owned.has(index):
				continue
			var parent := skeleton.get_bone_parent(index)
			if parent >= 0 and owned.has(parent):
				owned[index] = true
				changed = true
	return owned


## The corpse's stump: every bone the piece took collapses onto the cut, so the
## body ends there and nothing above it is drawn.
static func _stump(skeleton: Skeleton3D, owned: Dictionary, cut: Vector3) -> void:
	var bones := PackedInt32Array()
	for index in owned:
		bones.append(int(index))
	var point := skeleton.get_global_transform().affine_inverse() * cut
	var stump := SeveredHead.Stump.new()
	stump.name = "BodyStump"
	stump.bones = bones
	stump.point = point
	skeleton.add_child(stump)
	stump.enforce()


## A body opened through the middle is the wettest thing in the game after a
## head: a fountain at the cut, and the guts on the floor under it.
static func _wound(visual: Node3D, at: Vector3, push: Vector3, damage: float) -> void:
	BloodFx.arterial(visual, at, push, maxf(damage, 30.0), 1.3)
	_spill(visual, at, push, maxf(damage, 30.0))


## The floor under a point in the body's own world, or a body's own drop when the
## ray finds nothing (a scene with no ground under it).
static func _ground_at(visual: Node3D, point: Vector3) -> float:
	if not is_instance_valid(visual) or not visual.is_inside_tree():
		return point.y - 0.9
	var query := PhysicsRayQueryParameters3D.new()
	query.from = point + Vector3.UP * 1.4
	query.to = point - Vector3.UP * 3.0
	query.collision_mask = WORLD_MASK
	var hit := visual.get_world_3d().direct_space_state.intersect_ray(query)
	return (hit.position as Vector3).y if not hit.is_empty() else point.y - 0.9


## The head the body carries, or a human's worth above it when the rig does not
## say (the primitive rigs have no bones to ask).
static func _head_of(visual: Node3D, skeleton: Skeleton3D) -> Vector3:
	var head := skeleton.get_global_transform().origin + Vector3.UP * 1.6
	if visual.has_method("head_hitbox_center"):
		var point: Variant = visual.call("head_hitbox_center")
		if point is Vector3 and (point as Vector3).is_finite():
			head = point
	return head


## The guts: a heap of dark coils and offal on the floor under the cut, soaked,
## with the blood already pooled around it.
static func _spill(visual: Node3D, cut: Vector3, force: Vector3, damage: float) -> void:
	var pile := Node3D.new()
	pile.name = "Entrails"
	visual.add_child(pile)
	pile.top_level = true
	var ground := _ground_at(visual, cut)
	pile.global_position = Vector3(cut.x, ground + 0.02, cut.z)
	# Old blood and tallow, not a butcher's window: near-black maroon, wet.
	var meat := Geo.material(Color("2b0c0d"), 0.0, 0.38)
	var gut := Geo.material(Color("391012"), 0.0, 0.32)
	var tallow := Geo.material(Color("452a22"), 0.0, 0.55)
	var push := Vector3(force.x, 0.0, force.z)
	if push.length_squared() < 0.001:
		push = Vector3.FORWARD
	push = push.normalized()
	var spread := push.cross(Vector3.UP).normalized()
	# Coils: a few loops of gut lying over each other, squashed and uneven.
	for index in COILS:
		var coil := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 0.024 + 0.009 * float(index)
		torus.outer_radius = 0.062 + 0.015 * float(index)
		torus.rings = 12
		torus.ring_segments = 7
		coil.mesh = torus
		coil.material_override = gut if index % 2 == 0 else tallow
		coil.scale = Vector3(1.0, 0.55 + 0.1 * float(index), 0.8)
		coil.position = spread * (0.045 * float(index) - 0.06) \
			+ push * (0.07 * float(index % 2)) + Vector3.UP * (0.03 + 0.015 * float(index))
		coil.rotation = Vector3(PI * 0.5 + 0.3 * float(index), 0.9 * float(index),
			0.35 + 0.2 * float(index))
		pile.add_child(coil)
	# Offal: liver, kidney, heart - dark lumps under the loops.
	for index in LUMPS:
		var lump := Geo.sphere(pile, 0.07 - 0.014 * float(index),
			spread * (0.09 - 0.08 * float(index)) + push * (0.05 * float(index))
				+ Vector3.UP * 0.04,
			meat, Vector3(1.0, 0.5, 1.15))
		lump.rotation = Vector3(0.4 * float(index), 1.3 * float(index), 0.3)
	# A rope of gut trailing out of the heap into the pool.
	for index in 2:
		var start := spread * (-0.14 + 0.26 * float(index)) + Vector3.UP * 0.04
		var finish := start + push * (0.24 + 0.09 * float(index)) \
			+ spread * (0.10 - 0.20 * float(index))
		finish.y = 0.02
		Geo.beam(pile, start, finish, 0.016, gut, 6)
	BloodFx.stain_projectile(pile, damage)
