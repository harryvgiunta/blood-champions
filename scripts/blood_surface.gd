extends RefCounted
## Where a fighter's visible surface actually is.
##
## Blood has to lie on the clothes instead of floating beside them. The GL
## Compatibility renderer has no decal support and the collision body is only a
## capsule. Imported cloth is measured in bone rest space by the offline
## garment baker. A shell combines only the panels actually worn; a hit reads
## their radial envelopes in the live pose without reading any mesh arrays.
## Arbitrary combinations need no equip-time or first-hit geometry bake.
## Rigs built from primitives still use their own local triangle surfaces.
##
## Everything here is presentation. A failed measurement only means no body
## blood for that rig; it never gates damage.

const Measure = preload("res://scripts/blood_profile_measure.gd")
const ProfileData = preload("res://scripts/blood_profile_data.gd")
const Profiles = preload("res://assets/vfx/blood/garment_profiles.res")
const ANGLE_BUCKETS := Measure.ANGLE_BUCKETS
const AXIAL_BANDS := Measure.AXIAL_BANDS
const CACHE_LIMIT := 96
const SHELL_LIMIT := 24
## The stain sits this far off the measured surface so it never z-fights cloth.
const LIFT := 0.003

## Per-rig measurements, keyed by `rig.get_instance_id()`.
static var _cache: Dictionary = {}
## Per-visible-shell bone profiles, keyed by the shell signature: the same
## cloth on the same armature, without a rig attached.
static var _shells: Dictionary = {}
## Distinguish composing immutable panels from actually walking vertex data
## (only unbaked procedural cloth needs the latter).
static var shell_compositions := 0
static var measurements := 0

# --- measurement -----------------------------------------------------------

## Measured surface for one rig, cached until its visible meshes change (armor
## swaps, equipment, death meshes). Returns {} when the rig has nothing to paint.
static func body_for(rig: Node3D) -> Dictionary:
	if not is_instance_valid(rig):
		return {}
	var key := rig.get_instance_id()
	var meshes := _mesh_instances(rig)
	var skeleton := _bound_skeleton(rig, meshes)
	var signature := _signature(meshes) if skeleton != null else 0
	var entry = _cache.get(key)
	if entry != null and is_instance_valid(entry.rig) and int(entry.signature) == signature \
			and entry.body.skeleton == skeleton:
		return entry.body
	var body := _body(rig, meshes, skeleton, signature)
	body["signature"] = signature
	_cache[key] = {"signature": signature, "rig": rig, "body": body}
	_prune()
	return body

static func _body(rig: Node3D, meshes: Array, skeleton: Skeleton3D, signature: int) -> Dictionary:
	if skeleton == null or skeleton.get_bone_count() == 0:
		return {"rig": rig, "skeleton": skeleton, "bones": {}, "primitives": _primitive_list(meshes)}
	var key := "%d:%d" % [signature, skeleton.get_bone_count()]
	var shell: Dictionary = _shells.get(key, {})
	if shell.is_empty():
		shell = {"bones": _compose(meshes, skeleton)}
		_shells[key] = shell
		shell_compositions += 1
		_prune_shells()
	if shell.bones.is_empty():
		return {"rig": rig, "skeleton": skeleton, "bones": {}, "primitives": _primitive_list(meshes)}
	return _bind_shell(shell, rig, skeleton)

## No per-cell resampling when someone changes kit: each sleeve, belt etc.
## keeps its measured axial range. A bone with overlapping panels queries
## their outer surface; gaps between strips do not turn into solid tissue.
static func _compose(meshes: Array, skeleton: Skeleton3D) -> Dictionary:
	var bones := {}
	for mesh_node: MeshInstance3D in meshes:
		if mesh_node.skin == null or not mesh_node.is_visible_in_tree():
			continue
		var key := ProfileData.panel_key(mesh_node)
		var panel: Dictionary
		if Profiles.panels.has(key) and mesh_node.transform.is_equal_approx(Profiles.panel_transforms[key]):
			panel = Profiles.panels[key]
		else:
			# A genuinely new procedural asset (not a new combination of shipped
			# clothing) keeps the geometric fallback, never a guessed capsule.
			measurements += 1
			panel = Measure.measure_bones(skeleton, [mesh_node]).bones
		for src: Dictionary in panel.values():
			var bone: StringName = src.name
			if not bones.has(bone):
				var single := src.duplicate()
				single.erase("skeleton")
				bones[bone] = single
				continue
			var combined: Dictionary = bones[bone]
			if not combined.has("layers"):
				combined.layers = [combined.duplicate()]
			var layer := src
			if layer.has("skeleton"):
				layer = src.duplicate()
				layer.erase("skeleton")
			combined.layers.append(layer)
			combined.low = minf(combined.low, src.low)
			combined.high = maxf(combined.high, src.high)
			combined.length = maxf(combined.high - combined.low, 0.02)
			combined.peak = maxf(combined.peak, src.peak)
	return bones

## One rig's view of a shell: the same profiles bound to that rig's skeleton.
static func _bind_shell(shell: Dictionary, rig: Node3D, skeleton: Skeleton3D) -> Dictionary:
	var carriers := {}
	for bone: StringName in shell.bones:
		var index := skeleton.find_bone(bone)
		if index < 0:
			continue
		var carrier: Dictionary = (shell.bones[bone] as Dictionary).duplicate()
		carrier.index = index
		carrier.skeleton = skeleton
		carriers[index] = carrier
	return {"rig": rig, "skeleton": skeleton, "bones": carriers, "primitives": []}

## The bone or primitive the blow's cloth belongs to. Thick limbs win ties, but
## proximity decides: blood lands on the body part that was actually hit.
static func nearest_carrier(body: Dictionary, at_world: Vector3) -> Dictionary:
	if not body.bones.is_empty():
		return _nearest_bone(body, at_world)
	if not body.primitives.is_empty():
		return _nearest_primitive(body, at_world)
	return {}

## A capsule contact is a combat receipt, not a place to hang a shaft. Clip the
## incoming line against the *posed* garment profiles and seat the point in the
## first substantial chord. A shot through the daylight between bent limbs may
## still pay the capsule hit, but leaves no arrow hanging there. All distances
## in the clipping interval are world metres, even on a scaled mercenary.
static func shaft_seat(rig: Node3D, at: Vector3, incoming: Vector3) -> Dictionary:
	var body := body_for(rig)
	var sk := body.get("skeleton") as Skeleton3D
	if not is_instance_valid(sk) or incoming.is_zero_approx(): return {}
	var direction := incoming.normalized()
	var scale_m := sk.global_basis.y.length()
	var result := {}
	var first := INF
	for carrier: Dictionary in body.bones.values():
		var pose := sk.global_transform * sk.get_bone_global_pose(int(carrier.index))
		var inv := pose.affine_inverse()
		var point := inv * at
		var ray := inv.basis * direction
		var axis: Vector3 = carrier.axis
		var height := point.dot(axis)
		var pitch := ray.dot(axis)
		var lo := -0.45 * scale_m # A raised elbow can be in front of the hull.
		var hi := 0.85 * scale_m
		if absf(pitch) > 0.00001:
			var a := (float(carrier.low) - height) / pitch
			var b := (float(carrier.high) - height) / pitch
			lo = maxf(lo, minf(a, b))
			hi = minf(hi, maxf(a, b))
		elif height < float(carrier.low) or height > float(carrier.high): continue
		var radial := point - axis * height
		var lateral := ray - axis * pitch
		var aa := lateral.length_squared()
		var bb := radial.dot(lateral)
		var cc := radial.length_squared() - float(carrier.peak) * float(carrier.peak)
		if aa > 0.000001:
			var disc := bb * bb - aa * cc
			if disc <= 0.0: continue
			var span := sqrt(disc)
			lo = maxf(lo, (-bb - span) / aa)
			hi = minf(hi, (-bb + span) / aa)
		elif cc >= 0.0: continue
		if hi <= lo or lo >= first: continue
		var entry := INF
		var exit := -INF
		# The profile has twelve measured axial bands. Look for a continuous
		# interior, not an outer belt loop or an isolated strand of hair.
		for sample in 13:
			var t := lerpf(lo, hi, sample / 12.0)
			var offset := radial + t * lateral
			var angle := atan2(offset.dot(carrier.v), offset.dot(carrier.u))
			var radius := _shell_radius(carrier, height + t * pitch, angle) * 0.78
			if radius > 0.0 and offset.length_squared() <= radius * radius:
				entry = minf(entry, t)
				exit = t
			elif entry != INF: break
		if exit - entry < 0.018 * scale_m or entry >= first: continue
		first = entry
		var depth := minf(0.095 * scale_m, (exit - entry) * 0.5)
		var tip := at + direction * (entry + depth)
		var up := Vector3.RIGHT if absf(direction.y) > 0.98 else Vector3.UP
		result = {"bone": sk.get_bone_name(int(carrier.index)),
			"local_tip": inv * Transform3D(Basis.looking_at(direction, up), tip)}
	return result

## Converts a world point into the carrier's own space.
static func to_local(carrier: Dictionary, at_world: Vector3) -> Vector3:
	if str(carrier.kind) == "bone":
		var skeleton: Skeleton3D = carrier.skeleton
		if not is_instance_valid(skeleton):
			return at_world
		var posed: Transform3D = skeleton.global_transform \
			* skeleton.get_bone_global_pose(int(carrier.index))
		return posed.affine_inverse() * at_world
	var node: Node3D = carrier.node
	if not is_instance_valid(node):
		return at_world
	return node.global_transform.affine_inverse() * at_world

## Gravity in the carrier's space, so drips still run down on a raised arm.
static func down_local(carrier: Dictionary) -> Vector3:
	var down := Vector3.DOWN
	if str(carrier.kind) == "bone":
		var skeleton: Skeleton3D = carrier.skeleton
		if is_instance_valid(skeleton):
			var posed: Transform3D = skeleton.global_transform \
				* skeleton.get_bone_global_pose(int(carrier.index))
			return (posed.basis.inverse() * down).normalized()
		return down
	var node: Node3D = carrier.node
	if is_instance_valid(node):
		return (node.global_basis.inverse() * down).normalized()
	return down

## Bone attachments are reused per bone and freed by BloodField once their last
## stain expires; primitive rigs parent the stain straight to the limb mesh.
static func anchor_for(carrier: Dictionary) -> Node3D:
	if str(carrier.kind) == "bone":
		var skeleton: Skeleton3D = carrier.skeleton
		if not is_instance_valid(skeleton):
			return null
		var attach_name := "BloodBone_%d" % int(carrier.index)
		var existing := skeleton.get_node_or_null(attach_name) as BoneAttachment3D
		if existing != null and not existing.is_queued_for_deletion():
			return existing
		var attachment := BoneAttachment3D.new()
		attachment.name = attach_name
		attachment.set_meta("blood_attachment", true)
		attachment.bone_name = skeleton.get_bone_name(int(carrier.index))
		skeleton.add_child(attachment)
		return attachment
	var node: Node3D = carrier.node
	return node if is_instance_valid(node) else null

# --- patch geometry ---------------------------------------------------------

## Largest half-extents that still fit the measured cloth, so a patch never
## turns into a flat sheet by running off the end of its strip.
static func patch_extent(carrier: Dictionary) -> Vector2:
	if str(carrier.kind) == "bone":
		var span: float = maxf(float(carrier.high) - float(carrier.low), 0.02)
		var arc: float = maxf(float(carrier.peak), 0.02) * TAU
		return Vector2(maxf(span * 0.42, 0.025), maxf(arc * 0.20, 0.025))
	var half: Vector3 = carrier.half
	return Vector2(maxf(half.z * 0.7, 0.02), maxf(half.x * 0.7, 0.02))

## Projects a point onto the measured surface. `lift` is added along the normal.
## Returns {} where the rig has no cloth, so stains never hang in the air.
static func surface_point(carrier: Dictionary, local_point: Vector3,
		lift: float = LIFT) -> Dictionary:
	if str(carrier.kind) == "bone":
		var axis: Vector3 = carrier.axis
		# Never extrapolate past the measured strip: a patch edge beyond the
		# crown or the cuff used to ring the air around the head and read as
		# red feathers. Samples clamp to the last measured band instead.
		var h: float = clampf(local_point.dot(axis), float(carrier.low),
			float(carrier.high))
		var planar: Vector3 = local_point - axis * h
		var angle: float = 0.0 if planar.length_squared() < 0.000001 \
			else atan2(planar.dot(carrier.v), planar.dot(carrier.u))
		var radius := _shell_radius(carrier, h, angle)
		# Separate panels can leave a gap along a bone. A contact soak hugs the
		# nearer cuff; a shaft instead uses the true empty interval above.
		if radius < 0.0 and carrier.has("layers"):
			var nearest_h := h
			var distance := INF
			for layer: Dictionary in carrier.layers:
				var edge := clampf(h, layer.low, layer.high)
				if absf(edge - h) < distance:
					distance = absf(edge - h)
					nearest_h = edge
			h = nearest_h
			radius = _shell_radius(carrier, h, angle)
		if radius < 0.0:
			return {}
		var radial: Vector3 = carrier.u * cos(angle) + carrier.v * sin(angle)
		return {"point": axis * h + radial * (radius + lift),
			"normal": radial}
	var tris: PackedVector3Array = _primitive_tris(carrier)
	if tris.is_empty():
		return {}
	var hit := _closest_on_triangles(tris, local_point)
	if hit.is_empty():
		return {}
	var normal: Vector3 = hit.normal
	var inside: Vector3 = carrier.center - hit.point
	if normal.dot(inside) > 0.0:
		normal = -normal
	hit.normal = normal
	hit.point = (hit.point as Vector3) + normal * lift
	return hit

## Appends one stain patch: a small grid whose every vertex is projected onto
## the measured surface, so the sheet hugs a curved garment instead of floating
## in the tangent plane. Because each vertex sits on the shell (only `lift`
## above it), the patch reads as a flat colour stain, not a 3D card. A vertex
## with no cloth collapses onto the patch centre rather than hanging in the air.
## `half_up` runs along the patch's long axis, `half_wide` across it.
static func add_patch(tool: SurfaceTool, carrier: Dictionary, center_local: Vector3,
		up_local: Vector3, half_up: float, half_wide: float, rings: int,
		segments: int, rotate: float = 0.0, lift: float = LIFT, first_vertex: int = 0) -> bool:
	var middle := surface_point(carrier, center_local, lift)
	if middle.is_empty():
		return false
	var normal: Vector3 = middle.normal
	var up := up_local - normal * up_local.dot(normal)
	if up.length_squared() < 0.000001:
		up = normal.cross(Vector3.RIGHT)
		if up.length_squared() < 0.000001:
			up = normal.cross(Vector3.FORWARD)
	up = up.normalized()
	var across := normal.cross(up).normalized()
	if absf(rotate) > 0.000001:
		var turned := up * cos(rotate) + across * sin(rotate)
		across = -up * sin(rotate) + across * cos(rotate)
		up = turned.normalized()
		across = across.normalized()
	var origin: Vector3 = middle.point
	var misses := 0
	# Stage just the projected points until we know the patch has cloth.
	# Do not commit a temporary GPU mesh only to read it straight back.
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var count := (rings + 1) * (segments + 1)
	points.resize(count)
	normals.resize(count)
	for row in rings + 1:
		var along := float(row) / float(rings) * 2.0 - 1.0
		for column in segments + 1:
			var sideways := float(column) / float(segments) * 2.0 - 1.0
			var sample: Vector3 = center_local \
				+ up * (along * half_up) + across * (sideways * half_wide)
			var projected := surface_point(carrier, sample, lift)
			var point := origin
			var vertex_normal := normal
			if projected.is_empty():
				# A sample with no cloth collapses onto the patch centre instead
				# of floating beside the body as a flat card.
				point = origin
				misses += 1
			else:
				point = projected.point
				vertex_normal = projected.normal
			var idx := row * (segments + 1) + column
			points[idx] = point
			normals[idx] = vertex_normal
	if misses * 2 > count:
		return false
	for row in rings + 1:
		for column in segments + 1:
			var idx := row * (segments + 1) + column
			tool.set_normal(normals[idx])
			tool.set_uv(Vector2(float(row) / rings, float(column) / segments))
			tool.add_vertex(points[idx])
	for row in rings:
		for column in segments:
			var a := first_vertex + row * (segments + 1) + column
			var b := a + 1
			var c := a + segments + 1
			var d := c + 1
			tool.add_index(a)
			tool.add_index(c)
			tool.add_index(b)
			tool.add_index(b)
			tool.add_index(c)
			tool.add_index(d)
	return true

# --- bone profiles ---------------------------------------------------------


## Rest-pose radius of the measured shell at a height along the bone axis and a
## specific angle, interpolated only across cells that actually hold cloth.
## Negative means the blow has no fabric under it.
static func _shell_radius(carrier: Dictionary, h: float, angle: float) -> float:
	var bucket := posmod(int(floor((angle + PI) / TAU * ANGLE_BUCKETS)), ANGLE_BUCKETS)
	if not carrier.has("layers"):
		return _panel_radius(carrier, h, bucket)
	var radius := -1.0
	for layer: Dictionary in carrier.layers:
		if h >= float(layer.low) and h <= float(layer.high):
			radius = maxf(radius, _panel_radius(layer, h, bucket))
	return radius

static func _panel_radius(carrier: Dictionary, h: float, bucket_a: int) -> float:
	var low: float = carrier.low
	var high: float = carrier.high
	var span := maxf(high - low, 0.01)
	var band_f := clampf((h - low) / span * float(AXIAL_BANDS) - 0.5, 0.0,
		float(AXIAL_BANDS - 1))
	# The baker has already selected the outermost neighbour or closest
	# sparse seam at every cell; only unbaked meshes need the search.
	var band_a := int(floor(band_f))
	if carrier.has("lookup"):
		return carrier.lookup[band_a * ANGLE_BUCKETS + bucket_a]
	var band_b := mini(band_a + 1, AXIAL_BANDS - 1)
	var bucket_b := (bucket_a + 1) % ANGLE_BUCKETS
	var radii: PackedFloat32Array = carrier.radii
	var outermost := -1.0
	for corner in 4:
		var band := band_b if corner >= 2 else band_a
		var bucket := bucket_b if corner % 2 == 1 else bucket_a
		outermost = maxf(outermost, radii[band * ANGLE_BUCKETS + bucket])
	if outermost > 0.0:
		return outermost
	# Sparse seam: carry the nearest measured cell across the gap so a patch edge
	# never collapses into the bone. Past that the cloth really is absent.
	var found := _nearest_cell(carrier, band_a, bucket_a)
	if found >= 0:
		return radii[found]
	return float(carrier.peak)

static func _nearest_cell(carrier: Dictionary, band: int, bucket: int) -> int:
	var radii: PackedFloat32Array = carrier.radii
	var best := -1
	var best_distance := 0.0
	for reach in range(1, 4):
		for offset_band in range(-reach, reach + 1):
			for offset_bucket in range(-reach, reach + 1):
				if maxi(absi(offset_band), absi(offset_bucket)) != reach:
					continue
				var band_index := band + offset_band
				if band_index < 0 or band_index >= AXIAL_BANDS:
					continue
				var bucket_index := (bucket + offset_bucket + ANGLE_BUCKETS) \
					% ANGLE_BUCKETS
				var cell := band_index * ANGLE_BUCKETS + bucket_index
				if radii[cell] <= 0.0:
					continue
				var distance := sqrt(float(offset_band * offset_band) * 2.0 \
					+ float(offset_bucket * offset_bucket))
				if best < 0 or distance < best_distance:
					best = cell
					best_distance = distance
		if best >= 0:
			return best
	return -1

static func _nearest_bone(body: Dictionary, at_world: Vector3) -> Dictionary:
	var skeleton: Skeleton3D = body.skeleton
	if not is_instance_valid(skeleton):
		return {}
	var best: Dictionary = {}
	var best_score := INF
	for profile in body.bones.values():
		var carrier: Dictionary = profile
		var posed: Transform3D = skeleton.global_transform \
			* skeleton.get_bone_global_pose(int(carrier.index))
		var origin := posed.origin
		var direction: Vector3 = posed.basis * (carrier.axis as Vector3)
		var length := maxf(float(carrier.length), 0.02)
		var tip := origin + direction.normalized() * length
		var distance := _segment_distance(at_world, origin, tip)
		if distance < best_score:
			best_score = distance
			best = carrier
	return best

static func _segment_distance(point: Vector3, from: Vector3, to: Vector3) -> float:
	var span := to - from
	var length_squared := span.length_squared()
	if length_squared < 0.000001:
		return point.distance_to(from)
	var t := clampf((point - from).dot(span) / length_squared, 0.0, 1.0)
	return point.distance_to(from + span * t)

# --- primitive rigs --------------------------------------------------------

static func _primitive_list(meshes: Array) -> Array:
	var primitives: Array = []
	for node in meshes:
		var mesh_node := node as MeshInstance3D
		if mesh_node == null or mesh_node.mesh == null:
			continue
		if not mesh_node.is_visible_in_tree():
			continue
		var box := mesh_node.get_aabb()
		primitives.append({
			"kind": "primitive",
			"node": mesh_node,
			"center": box.get_center(),
			"half": box.size * 0.5,
			"radius": box.size.length() * 0.25,
			"tris": PackedVector3Array(),
		})
	return primitives

static func _nearest_primitive(body: Dictionary, at_world: Vector3) -> Dictionary:
	var best: Dictionary = {}
	var best_distance := INF
	for primitive in body.primitives:
		var carrier: Dictionary = primitive
		var node: Node3D = carrier.node
		if not is_instance_valid(node) or not node.is_visible_in_tree():
			continue
		var center: Vector3 = node.global_transform * (carrier.center as Vector3)
		var reach := maxf(float(carrier.radius), 0.02)
		var distance := at_world.distance_to(center) - reach
		if distance < best_distance:
			best_distance = distance
			best = carrier
	return best

static func _primitive_tris(carrier: Dictionary) -> PackedVector3Array:
	var cached: PackedVector3Array = carrier.tris
	if not cached.is_empty():
		return cached
	var node: MeshInstance3D = carrier.node
	if not is_instance_valid(node) or node.mesh == null:
		return cached
	var tris := PackedVector3Array()
	for surface in node.mesh.get_surface_count():
		var arrays := node.mesh.surface_get_arrays(surface)
		var vertices = arrays[Mesh.ARRAY_VERTEX]
		var indices = arrays[Mesh.ARRAY_INDEX]
		if vertices == null:
			continue
		var points: PackedVector3Array = vertices
		if indices == null:
			for index in range(0, points.size() - 2, 3):
				tris.append(points[index])
				tris.append(points[index + 1])
				tris.append(points[index + 2])
		else:
			var order: PackedInt32Array = indices
			for index in range(0, order.size() - 2, 3):
				tris.append(points[order[index]])
				tris.append(points[order[index + 1]])
				tris.append(points[order[index + 2]])
	carrier.tris = tris
	return tris

static func _closest_on_triangles(tris: PackedVector3Array, point: Vector3) -> Dictionary:
	var best := Vector3.ZERO
	var best_normal := Vector3.UP
	var best_distance := INF
	var index := 0
	while index + 2 < tris.size():
		var a := tris[index]
		var b := tris[index + 1]
		var c := tris[index + 2]
		var candidate := _closest_on_triangle(point, a, b, c)
		var distance := point.distance_squared_to(candidate)
		if distance < best_distance:
			best_distance = distance
			best = candidate
			best_normal = (b - a).cross(c - a)
		index += 3
	if best_distance == INF:
		return {}
	if best_normal.length_squared() < 0.000001:
		best_normal = Vector3.UP
	return {"point": best, "normal": best_normal.normalized(),
		"distance": sqrt(best_distance)}

static func _closest_on_triangle(point: Vector3, a: Vector3, b: Vector3,
		c: Vector3) -> Vector3:
	var ab := b - a
	var ac := c - a
	var ap := point - a
	var d1 := ab.dot(ap)
	var d2 := ac.dot(ap)
	if d1 <= 0.0 and d2 <= 0.0:
		return a
	var bp := point - b
	var d3 := ab.dot(bp)
	var d4 := ac.dot(bp)
	if d3 >= 0.0 and d4 <= d3:
		return b
	var vc := d1 * d4 - d3 * d2
	if vc <= 0.0 and d1 >= 0.0 and d3 <= 0.0:
		return a + ab * (d1 / (d1 - d3))
	var cp := point - c
	var d5 := ab.dot(cp)
	var d6 := ac.dot(cp)
	if d6 >= 0.0 and d5 <= d6:
		return c
	var vb := d5 * d2 - d1 * d6
	if vb <= 0.0 and d2 >= 0.0 and d6 <= 0.0:
		return a + ac * (d2 / (d2 - d6))
	var va := d3 * d6 - d5 * d4
	if va <= 0.0 and (d4 - d3) >= 0.0 and (d5 - d6) >= 0.0:
		return b + (c - b) * ((d4 - d3) / ((d4 - d3) + (d5 - d6)))
	var denominator := 1.0 / (va + vb + vc)
	return a + ab * (vb * denominator) + ac * (vc * denominator)

# --- shared helpers --------------------------------------------------------

## Only the visible skinned cloth identifies a measurement: an armor swap
## invalidates the profile, while a raised bow, a dropped weapon or a corpse's
## death pose does not. Primitive rigs never change their shell.
static func _signature(meshes: Array) -> int:
	var value := 17
	for node in meshes:
		var mesh_node := node as MeshInstance3D
		if mesh_node.skin == null or not mesh_node.is_visible_in_tree():
			continue
		# The cloth is the mesh and the skin that binds it to the armature, not
		# the node's name: two species can name their surface the same thing, and
		# a shell measured on one of them must never be painted onto the other.
		value = (value * 33 + str(mesh_node.name).hash()) % 2147483647
		value = (value * 33 + int(mesh_node.mesh.get_instance_id())) % 2147483647
		value = (value * 33 + int(mesh_node.skin.get_instance_id())) % 2147483647
		value = (value * 33 + hash(mesh_node.transform)) % 2147483647
	return value

static func _mesh_instances(rig: Node3D) -> Array:
	var ignored: Array[Node] = []
	if rig.has_method("weapon_anchor"):
		var held = rig.weapon_anchor()
		if is_instance_valid(held):
			ignored.append(held)
	for property in ["_melee_weapon", "_bow"]:
		var held = rig.get(property)
		if is_instance_valid(held):
			ignored.append(held as Node)
	var found: Array = []
	for node in rig.find_children("*", "MeshInstance3D", true, false):
		var mesh_node := node as MeshInstance3D
		if mesh_node == null or mesh_node.mesh == null:
			continue
		var skip := false
		for root in ignored:
			if root == mesh_node or (is_instance_valid(root) and root.is_ancestor_of(mesh_node)):
				skip = true
				break
		if not skip:
			found.append(mesh_node)
	return found


static func _find_skeleton(rig: Node3D) -> Skeleton3D:
	return _bound_skeleton(rig, _mesh_instances(rig))

static func _bound_skeleton(rig: Node3D, meshes: Array) -> Skeleton3D:
	if rig is Skeleton3D:
		return rig as Skeleton3D
	# The visible skin is the authority. A mounted skin can carry its own
	# imported armature that no longer animates anything: the watchers' fitted
	# skins keep their source Skeleton3D in the scene and repoint the mesh at
	# the ranger's live skeleton. Measuring the first armature found put body
	# blood in that dead rest pose, so the stains hung beside the moving body.
	for node in meshes:
		var mesh_node := node as MeshInstance3D
		if mesh_node == null or mesh_node.skin == null:
			continue
		if not mesh_node.is_visible_in_tree() or mesh_node.skeleton.is_empty():
			continue
		var bound := mesh_node.get_node_or_null(mesh_node.skeleton) as Skeleton3D
		if bound != null:
			return bound
	var found := rig.find_children("*", "Skeleton3D", true, false)
	return found[0] as Skeleton3D if not found.is_empty() else null

static func _prune() -> void:
	if _cache.size() <= CACHE_LIMIT:
		return
	for key in _cache.keys():
		var entry: Dictionary = _cache[key]
		if not is_instance_valid(entry.rig):
			_cache.erase(key)

## Shells are the cheap half of the table - a handful of kits per scene - so
## they only ever need forgetting, never measuring again: a shell whose rig is
## long dead still describes the cloth the next body of that kit will wear.
static func _prune_shells() -> void:
	if _shells.size() <= SHELL_LIMIT:
		return
	var keys := _shells.keys()
	for index in range(0, keys.size() - SHELL_LIMIT):
		_shells.erase(keys[index])
