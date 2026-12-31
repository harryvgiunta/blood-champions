extends SceneTree
## From an imported project: Godot --headless --path . --script res://tools/bake_armory_goods.gd
## Rebuild after changing a goods GLB, a garment, the catalog or a display pose.
const Goods = preload("res://scripts/warband/armory_goods.gd")
const Catalog = Goods.Catalog
const Armor = Goods.Armor
const Bow = preload("res://scripts/bow.gd")
const LEATHER := {
	"head": ["Male_Ranger_Head_Hood"],
	"chest": ["Male_Ranger_Body", "Male_Ranger_Body_Belt_1", "Male_Ranger_Body_Belt_2", "Male_Ranger_Acc_Pauldron", "Male_Ranger_Arms"],
	"hands": ["Male_Ranger_Arms_Bracer"],
	"legs": ["Male_Ranger_Legs", "Ranger_Base_Calf"], "feet": ["Male_Ranger_Feet_Boots"],
}
static var _bronze: StandardMaterial3D

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var sheets := {}
	var libraries := {}
	var armor_only := OS.get_cmdline_user_args().has("--armor")
	for id: String in Catalog.ITEMS:
		var item: Dictionary = Catalog.ITEMS[id]
		if item.slot in ["main", "off"] or item.category == "jewelry":
			continue
		var path := Goods.source_path(item)
		if armor_only and path not in [Goods.RANGER, Goods.MAKESHIFT] and path not in Goods.BIOME_ARMOR.values():
			continue
		if not sheets.has(path):
			sheets[path] = Goods.Sheet.new()
			libraries[path] = Goods.source_meshes(load(path) as PackedScene)
		var originals: Dictionary = libraries[path]
		var model := _pattern(id, item, originals)
		if model == null:
			quit(1)
			return
		var parts := []
		for view: MeshInstance3D in model.get_children():
			var row := {"name": str(view.name), "at": view.transform}
			if view.material_override != null:
				row["override"] = view.material_override # only the bare cast's untextured bronze
			var key: Variant = originals.find_key(view.mesh)
			if key != null:
				row["source"] = key # reference the original, including its imported LODs
			else:
				row["mesh"] = view.mesh
				var paints := {}
				for s in view.mesh.get_surface_count():
					var mat := view.mesh.surface_get_material(s)
					var ref := _source_paint(originals, mat)
					if not ref.is_empty():
						paints[s] = ref
						view.mesh.surface_set_material(s, null)
					elif mat == null or (mat != _bronze and id != "arrow"):
						push_error("Unmapped display material: " + id)
						quit(1)
						return
				if not paints.is_empty():
					row["paints"] = paints
			parts.append(row)
		model.free()
		sheets[path].items[id] = parts
	for path: String in sheets:
		var out := Goods.bake_path(path)
		var err := ResourceSaver.save(sheets[path], out, ResourceSaver.FLAG_COMPRESS)
		if err != OK:
			push_error("Cannot save %s: %s" % [out, error_string(err)])
			quit(1)
			return
		print("BAKED_ARMORY_GOODS ", out, " (", sheets[path].items.size(), " pieces)")
	quit()

static func _source_paint(originals: Dictionary, mat: Material) -> Array:
	for key: String in originals:
		var mesh: Mesh = originals[key]
		for s in mesh.get_surface_count():
			if mesh.surface_get_material(s) == mat:
				return [key, s]
	return []

static func _metal() -> StandardMaterial3D:
	if _bronze == null:
		_bronze = StandardMaterial3D.new()
		_bronze.albedo_color = Color("a48261")
		_bronze.metallic = 0.46
		_bronze.roughness = 0.53
	return _bronze

# Re-lay the two separate gloves of a T-pose side by side, pointing the fingers
# forward on the bench. This is rigid on each half, including tangent frames.
# The linen shirt and shorts are their actual outer garment surfaces only. The
# cast of the bare hand terminates at the wrist, rather than showing a torn arm.
static func _tailor(source: Mesh, slot: String, bare: bool) -> Mesh:
	var result := ArrayMesh.new()
	var left := Basis(Vector3.UP, PI * 0.43)
	var right := Basis(Vector3.UP, -PI * 0.43)
	for s in source.get_surface_count():
		var mat := source.surface_get_material(s)
		if bare and slot in ["chest", "legs"] and mat != null and mat.resource_name.contains("Skin"):
			continue
		var arr := source.surface_get_arrays(s)
		arr[Mesh.ARRAY_BONES] = null
		arr[Mesh.ARRAY_WEIGHTS] = null
		if slot == "hands":
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var normals: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			var tangents := PackedFloat32Array()
			if arr[Mesh.ARRAY_TANGENT] != null:
				tangents = arr[Mesh.ARRAY_TANGENT]
			for i in v.size():
				var h := signf(v[i].x)
				# The cast has a flat-cut cuff at the wrist (x=.70). Collapse
				# proximal forearm vertices inside that cuff, away from view.
				if bare and absf(v[i].x) < 0.70:
					v[i] = Vector3(h * 0.70, 1.445, -0.068)
				var turn := left if h < 0.0 else (right if h > 0.0 else Basis.IDENTITY)
				v[i] = turn * (v[i] - Vector3(h * 0.69, 1.44, -0.062)) + Vector3(h * 0.13, 0, 0)
				normals[i] = turn * normals[i]
				if not tangents.is_empty():
					var t := i * 4
					var tangent := turn * Vector3(tangents[t], tangents[t+1], tangents[t+2])
					tangents[t] = tangent.x
					tangents[t+1] = tangent.y
					tangents[t+2] = tangent.z
			arr[Mesh.ARRAY_VERTEX] = v
			arr[Mesh.ARRAY_NORMAL] = normals
			if not tangents.is_empty():
				arr[Mesh.ARRAY_TANGENT] = tangents
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		result.surface_set_material(result.get_surface_count()-1, mat)
	return result

static func _mount(root: Node3D, part: String, mesh: Mesh, override: Material = null) -> void:
	var view := MeshInstance3D.new()
	view.name = part
	view.mesh = mesh
	view.material_override = override
	root.add_child(view)

static func _armor(root: Node3D, item: Dictionary, library: Dictionary) -> bool:
	var slot := String(item.slot)
	var set_name := String(Armor.SET_IDS[int(item["set"])])
	var bare := set_name == "naked"
	var cast := bare and slot in ["head", "feet", "hands"]
	var parts: Array = ["Armor_%s_%s" % [set_name.capitalize(), slot.capitalize()]]
	if set_name == "leather":
		parts.append_array(LEATHER[slot])
	elif bare and slot == "head":
		parts = ["Ranger_Head_SuperHero_Male", "Ranger_Head_Eyes"]
	for part: String in parts:
		var mesh: Mesh = library.get(part)
		if mesh == null:
			push_error("Armory goods: missing %s in %s" % [part, Goods.source_path(item)])
			return false
		if slot == "hands" or (bare and slot in ["chest", "legs"]):
			mesh = _tailor(mesh, slot, bare)
		_mount(root, part, mesh, _metal() if cast else null)
	return true

# Keep independently imported surfaces shared. Only pieces repeating the same
# material need baking (e.g. earthen cast eyes, two belts, three real shafts).
static func _batch(root: Node3D) -> void:
	var uses := {}
	for child: MeshInstance3D in root.get_children():
		for s in child.mesh.get_surface_count():
			var mat := child.get_active_material(s)
			uses[mat] = int(uses.get(mat, 0)) + 1
	var tools := {}
	for child: MeshInstance3D in root.get_children():
		var repeated := false
		for s in child.mesh.get_surface_count():
			if int(uses[child.get_active_material(s)]) > 1:
				repeated = true
				break
		if not repeated:
			continue
		for s in child.mesh.get_surface_count():
			var mat := child.get_active_material(s)
			var surface: SurfaceTool = tools.get(mat)
			if surface == null:
				surface = SurfaceTool.new()
				surface.begin(Mesh.PRIMITIVE_TRIANGLES)
				tools[mat] = surface
			surface.append_from(child.mesh, s, child.transform)
		child.free()
	if not tools.is_empty():
		var merged := ArrayMesh.new()
		for mat: Material in tools:
			var surface: SurfaceTool = tools[mat]
			surface.set_material(mat)
			surface.commit(merged)
		_mount(root, "JoinedFittings", merged)

static func _frame(root: Node3D, envelope: Vector3, max_scale: float) -> void:
	var bounds: AABB
	var first := true
	for child: MeshInstance3D in root.get_children():
		var box := child.transform * child.mesh.get_aabb()
		bounds = box if first else bounds.merge(box)
		first = false
	var extent := bounds.size.max(Vector3.ONE * 0.001)
	var ratios := envelope / extent
	var scale_factor := minf(max_scale, ratios[ratios.min_axis_index()])
	var center := bounds.get_center()
	var offset := Vector3(center.x, bounds.position.y, center.z)
	for child: Node3D in root.get_children():
		child.position = (child.position - offset) * scale_factor
		child.basis = child.basis.scaled(Vector3.ONE * scale_factor)

static func _pattern(item_id: String, item: Dictionary, originals: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Exhibit_" + item_id
	root.set_meta(&"item_id", item_id)
	if item.category == "armor":
		if not _armor(root, item, originals):
			root.free()
			return null
		_frame(root, Vector3(0.92, 0.94, 0.68), 1.55)
	else:
		# The small objects include their own fitted tray or stretcher in the
		# authored surface. The three arrow samples share the flight mesh.
		var model: Mesh = originals.get(item_id)
		if model == null:
			push_error("Armory goods: no specimen for " + item_id)
			root.free()
			return null
		_mount(root, "Sample_" + item_id, model)
		if item_id == "arrow":
			var arrow := Bow.create_arrow_visual()
			var part := arrow.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
			var mesh := part.mesh
			arrow.free()
			for i in 3:
				_mount(root, "Shaft%d" % i, mesh)
				var shaft := root.get_child(-1) as MeshInstance3D
				shaft.rotation.y = -PI * 0.5
				shaft.position = Vector3(-Bow.ARROW_LENGTH * 0.5, 0.118 + i * 0.09, 0.125 - i * 0.12)
		_frame(root, Vector3(1.0, 0.87, 0.66), 2.0)
	_batch(root)
	return root
