extends SceneTree
## Equip each hand ID on ONE real ranger, then compare the visible surfaces
## against the stand: material, triangle population, area and spatial spread.
## In particular a steel shortsword cannot stand in for the flint cleaver at
## the same index, and a grip without its MultiMesh limbs cannot pass as a bow.
const Exhibits = preload("res://scripts/warband/armory_exhibits.gd")
const State = preload("res://scripts/player_state.gd")
const Ranger = preload("res://scripts/archer.gd")
const Torch = preload("res://scripts/warband/torch_light.gd")
const MOUNT_COLOR := "4f4438ff"
var failures := 0
var rig
var _mounted_ids := {}

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func _run() -> void:
	rig = Ranger.new()
	root.add_child(rig)
	_check_patterns("xbow_heavy", false) # reward first, then the gallery
	_check_patterns("sword_short", true) # gallery first, then a ground drop
	for id: String in State.ITEMS:
		var exhibit := Exhibits.build(id)
		_check(exhibit != null, id + ": missing exhibit")
		if exhibit == null:
			continue
		var bounds: Array[Vector3] = []
		_static_vertices(exhibit, Transform3D.IDENTITY, bounds, id)
		_check(not bounds.is_empty(), id + ": empty drawables")
		if not bounds.is_empty():
			var box := AABB(bounds[0], bounds[1] - bounds[0])
			var claimed: AABB = exhibit.get_meta("display_bounds", AABB())
			_check(claimed.position.distance_to(box.position) < 0.002 and claimed.size.distance_to(box.size) < 0.003, id + ": advertised bounds differ from vertices")
			_check(absf(box.position.y) < 0.002 and Vector2(box.get_center().x, box.get_center().z).length() < 0.002, id + ": not seated at foot")
			_check(box.has_volume() and box.size.x <= 1.401 and box.size.y <= 2.051 and box.size.z <= 1.001, id + ": outside stand envelope")
		var row: Dictionary = State.ITEMS[id]
		if row.get("slot", "") in ["main", "off"]:
			_compare_hand(id, row, exhibit)
		exhibit.free()
	rig.free()
	await process_frame
	print("ARMORY_EXHIBITS_REGRESSION failures=%d" % failures)
	quit(int(failures != 0))

# Either consumer may load the per-ID asset first. Both use its original
# material resources; overrides and the rack's fork remain independent.
func _check_patterns(id: String, rack_first: bool) -> void:
	var row: Dictionary = State.ITEMS[id]
	var first := Exhibits.build_hand(id, row, rack_first) as MeshInstance3D
	var other := Exhibits.build_hand(id, row, not rack_first) as MeshInstance3D
	var repeat := Exhibits.build_hand(id, row, rack_first) as MeshInstance3D
	var rack := first if rack_first else other
	var loose := other if rack_first else first
	_check(first != repeat and first.mesh == repeat.mesh, id + ": repeated hand rebuilt instead of instancing")
	_check(rack.mesh != loose.mesh and rack.mesh.get_surface_count() == loose.mesh.get_surface_count() + 1, id + ": fork leaked or lost")
	for s in loose.mesh.get_surface_count():
		_check(rack.mesh.surface_get_material(s) == loose.mesh.surface_get_material(s), id + ": the authored forms no longer share their paint")
	var paint := StandardMaterial3D.new()
	first.set_surface_override_material(0, paint)
	_check(first.get_active_material(0) == paint and repeat.get_active_material(0) == repeat.mesh.surface_get_material(0), id + ": display override escaped its instance")
	first.set_surface_override_material(0, null)
	first.free()
	other.free()
	repeat.free()

func _static_vertices(n: Node, parent: Transform3D, bounds: Array[Vector3], id: String) -> void:
	_check(n.get_class() in ["Node3D", "MeshInstance3D"] and n.get_script() == null, id + ": live or non-model component " + n.get_class())
	if not n is Node3D:
		return
	var at: Transform3D = parent * n.transform
	if n is MeshInstance3D and n.mesh != null:
		for s in n.mesh.get_surface_count():
			var verts: PackedVector3Array = n.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
			for v in verts:
				var p := at * v
				if bounds.is_empty():
					bounds.assign([p, p])
				else:
					bounds[0] = bounds[0].min(p)
					bounds[1] = bounds[1].max(p)
	for child in n.get_children():
		_static_vertices(child, at, bounds, id)

func _compare_hand(id: String, row: Dictionary, exhibit: Node3D) -> void:
	var held: Node3D
	if row.kind == "torch":
		held = Torch.build_visual()
	else:
		var off := str(row.slot) == "off"
		rig.apply_loadout(State.build_loadout("sword_short" if off else id, id if off else "", {}))
		match str(row.kind):
			"sword": held = rig.active_sword
			"dagger": held = rig.active_dagger
			"staff": held = rig.active_staff
			"focus": held = rig.active_focus
			"shield": held = rig.active_shield
			"bow":
				held = rig.active_bow
				rig.active_bow.set_draw(0.0)
				rig.active_bow.set_arrow_visible(false)
	_check(held != null, id + ": no equipped reference")
	if held == null:
		return
	# Same-index equipment must remain distinguishable after swapping the
	# actual rig: in particular, three axes and three different short knives.
	if row.kind in ["sword","dagger","staff","shield","bow"]:
		var path := "Model"
		if row.kind == "shield": path = "Visual/Model"
		if row.kind == "bow": path = "Furniture/Model" if rig.is_crossbow() else "Grip/Model"
		var part := held.get_node(path) as MeshInstance3D
		_check(not _mounted_ids.has(part.mesh), id + ": same sculpture as " + str(_mounted_ids.get(part.mesh)))
		_mounted_ids[part.mesh] = id
		for s in part.mesh.get_surface_count():
			var paint := part.get_active_material(s) as BaseMaterial3D
			_check(paint != null and paint.albedo_texture != null and paint.normal_enabled and paint.normal_texture != null,
				id + ": missing pigment or normal map")
	var expected := {}
	var actual := {}
	var buffer := PackedFloat32Array()
	if row.kind == "bow":
		buffer = rig.active_bow._limb_buffer
	# Ignore only the ranger hand socket; keep every child-local fitting and
	# variant scale. A stored shield's presentation offset can rotate the board.
	_sample(held, held.transform.affine_inverse(), expected, buffer)
	_sample(exhibit, Transform3D.IDENTITY, actual, PackedFloat32Array())
	if row.kind == "torch":
		held.free()
	for key: String in actual.keys():
		if key.begins_with(MOUNT_COLOR + "/"):
			actual.erase(key)
	_check(not expected.is_empty() and actual.size() == expected.size(), id + ": wrong material count")
	var parts := exhibit.find_children("*", "MeshInstance3D", true, false)
	_check(parts.size() == 1, id + ": hand model not batched")
	if parts.size() == 1:
		var model := parts[0] as MeshInstance3D
		_check(model.mesh.get_surface_count() == expected.size() + int(row.kind != "focus"), id + ": redundant material draws")
	for key: String in expected:
		_check(actual.has(key), id + ": missing material " + key)
		if not actual.has(key):
			continue
		var live: Measures = expected[key]
		var shown: Measures = actual[key]
		_check(live.count == shown.count and absf(live.area - shown.area) < maxf(0.0001, live.area * 0.003), id + ": wrong triangles for " + key)
		_check(absf(live.spread() - shown.spread()) < 0.00025, id + ": wrong shape for " + key)
	# Material CENTRES must stay together, too (a right blade on a detached
	# haft must not pass just because neither individual surface was stretched).
	var keys := expected.keys()
	for i in keys.size():
		for j in range(i):
			var a: String = keys[i]
			var b: String = keys[j]
			if actual.has(a) and actual.has(b):
				var distance: float = expected[a].center().distance_to(expected[b].center())
				var mounted: float = actual[a].center().distance_to(actual[b].center())
				_check(absf(distance - mounted) < 0.002, id + ": detached fitting " + a)
				if row.kind in ["sword", "dagger", "staff"]:
					var tipward: float = expected[b].center().z - expected[a].center().z
					var upwards: float = actual[a].center().y - actual[b].center().y
					if absf(tipward) > 0.12:
						_check(upwards * signf(tipward) > absf(tipward) * 0.65, id + ": inverted or edge-on blade")

class Measures:
	var count := 0
	var area := 0.0
	var sum := Vector3.ZERO
	var squares := 0.0
	func triangle(a: Vector3, b: Vector3, c: Vector3) -> void:
		count += 3
		area += (b - a).cross(c - a).length() * 0.5
		sum += a + b + c
		squares += a.length_squared() + b.length_squared() + c.length_squared()
	func center() -> Vector3:
		return sum / count
	func spread() -> float:
		return squares / count - center().length_squared()

func _sample(node: Node3D, parent: Transform3D, result: Dictionary, buffer: PackedFloat32Array) -> void:
	if not node.visible:
		return
	var at := parent * node.transform
	if node is MeshInstance3D and node.mesh != null:
		for s in node.mesh.get_surface_count():
			_measure(node.mesh, s, node.get_active_material(s), at, result)
	elif node is MultiMeshInstance3D:
		var batch: MultiMesh = node.multimesh
		for i in batch.instance_count:
			# Native MultiMesh buffer: three rows of four floats. Read the
			# CPU copy even in headless mode (no GPU buffer readback).
			var frame := Transform3D.IDENTITY
			for r in 3:
				var k := 12 * i + 4 * r
				frame.basis.x[r] = buffer[k]
				frame.basis.y[r] = buffer[k + 1]
				frame.basis.z[r] = buffer[k + 2]
				frame.origin[r] = buffer[k + 3]
			_measure(batch.mesh, 0, batch.mesh.surface_get_material(0), at * frame, result)
	for child in node.get_children():
		if child is Node3D:
			_sample(child, at, result, buffer)

func _measure(mesh: Mesh, s: int, mat: Material, at: Transform3D, book: Dictionary) -> void:
	var key := "default"
	if mat is StandardMaterial3D:
		key = "%s/%.2f/%.2f/%s/%d" % [mat.albedo_color.to_html(), mat.metallic, mat.roughness, mat.emission_enabled, mat.shading_mode]
	elif mat is ORMMaterial3D:
		key = "%s/%s/%s" % [mat.resource_name, mat.albedo_color.to_html(), mat.emission_enabled]
	elif mat is ShaderMaterial:
		key = mat.shader.resource_path
	if not book.has(key):
		book[key] = Measures.new()
	var m: Measures = book[key]
	var arrays := mesh.surface_get_arrays(s)
	var points: PackedVector3Array = at * (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array)
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	if indices.is_empty():
		for i in range(0, points.size(), 3):
			m.triangle(points[i], points[i + 1], points[i + 2])
	else:
		for i in range(0, indices.size(), 3):
			m.triangle(points[indices[i]], points[indices[i + 1]], points[indices[i + 2]])
