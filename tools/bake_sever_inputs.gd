extends SceneTree
## From an imported checkout, with a real renderer (not --headless):
## godot --path . --rendering-method gl_compatibility --script res://tools/bake_sever_inputs.gd
## Rebuild after changing a fitted GLB, its import settings or skin inclusion rules.
const Inputs = preload("res://scripts/sever_inputs.gd")
const Surface = preload("res://scripts/sever_surface.gd")
const PREFIX := "res://assets/characters/devils/fitted/ironwood_devil_"
const FITTED := ["gargoyle", "hell_goat", "spawn", "succubus"]
const OUT := "res://assets/vfx/sever_inputs.res"

var data := Inputs.new()
var surface_count := 0


func _initialize() -> void:
	_bake.call_deferred()


func _bake() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Use --rendering-method gl_compatibility without --headless; mesh surface data requires a renderer.")
		quit(1)
		return
	for kind in FITTED:
		var path: String = PREFIX + kind + ".glb"
		var scene := load(path) as PackedScene
		if scene == null:
			quit(1)
			return
		# Never enter the tree, play an animation, or read a pose. Only bind
		# names, skeleton ancestry and immutable mesh-local channels are used.
		var root := scene.instantiate()
		var parts := root.find_children("*", "MeshInstance3D", true, false)
		var ok := not parts.is_empty()
		for part: MeshInstance3D in parts:
			if not _mesh(path, part):
				push_error("Invalid fitted surface, skin or key: %s:%s" % [path, part.name])
				ok = false
				break
		root.free()
		if not ok:
			quit(1)
			return
	var err := ResourceSaver.save(data, OUT, ResourceSaver.FLAG_COMPRESS)
	if err != OK:
		push_error("Could not save %s: %s" % [OUT, error_string(err)])
	else:
		print("Baked %d fitted meshes / %d surfaces to %s" % [data.surfaces.size(), surface_count, OUT])
	quit(0 if err == OK else 1)


func _mesh(path: String, part: MeshInstance3D) -> bool:
	var mesh := part.mesh as ArrayMesh
	var key := Inputs.key(mesh)
	if key.is_empty() or not key.begins_with(path + "|") or data.surfaces.has(key):
		return false
	var mask := _head_mask(part)
	if mask.is_empty() or mesh.get_surface_count() == 0:
		return false
	var rows := []
	for s in mesh.get_surface_count():
		if mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
			rows.append({})
			continue
		var source := mesh.surface_get_arrays(s)
		var row := Inputs.prepare(source, mesh.surface_get_format(s))
		if row.is_empty() or row.used.is_empty():
			return false
		for bind: int in row.used:
			if bind >= mask.size():
				return false
		var head := Surface.select(row, mask)
		row.support = Inputs.prepare_support(row)
		row.head_mask = mask
		# A wholly head-owned material (eyes/teeth) already has its complete
		# compact input above. Don't serialize it a second time, or a cycle.
		row.whole_head = is_same(head, row)
		row.head = {} if row.whole_head else head
		rows.append(row)
		surface_count += 1
	data.surfaces[key] = rows
	return true


func _head_mask(part: MeshInstance3D) -> PackedByteArray:
	var rig := part.get_node_or_null(part.skeleton) as Skeleton3D
	var mask := PackedByteArray()
	if part.skin == null or rig == null:
		return mask
	mask.resize(part.skin.get_bind_count())
	for bind in mask.size():
		var limb := part.skin.get_bind_bone(bind)
		if limb < 0:
			limb = rig.find_bone(part.skin.get_bind_name(bind))
		if limb < 0 or limb >= rig.get_bone_count():
			return PackedByteArray()
		while limb >= 0:
			if rig.get_bone_name(limb).to_lower() == "head":
				mask[bind] = 1
				break
			limb = rig.get_bone_parent(limb)
	return mask if mask.has(1) else PackedByteArray()

