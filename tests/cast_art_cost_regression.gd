extends SceneTree
## Geometry only, in a fresh process without the title. A shared mesh on the
## SECOND flight is not evidence that the first shot didn't have to sculpt it.
## These fixed shapes must come from serialized vertex data, and mutable per-cast
## uniforms must belong to each cast, never the shared mesh.
const Spell = preload("res://scripts/spell_projectile.gd")
const Ink = preload("res://scripts/staff_ink.gd")

var failures := 0

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var stage := Node3D.new()
	root.add_child(stage)
	# Actual _ready -> StaffInk.flight, before the first physics step. Keep
	# both live to distinguish sharing from a pool recycling the first shot.
	var a := Spell.new()
	var b := Spell.new()
	stage.add_child(a)
	stage.add_child(b)
	_check_geometry("Fireball flight", a, b)
	_check_materials("Fireball flight", a, b, false)

	# Exercise every staff flight across both baked legacy schools and ActionInk.
	for id: String in Ink.FLIGHTS:
		var first := Node3D.new()
		var repeat := Node3D.new()
		stage.add_child(first)
		stage.add_child(repeat)
		Ink.flight(first, id, false)
		Ink.flight(repeat, id, false)
		var label := "%s flight" % id
		_check_geometry(label, first, repeat)
		_check_materials(label, first, repeat, false)
		if not Ink.is_legacy_flight(id):
			var recipes := Ink.ActionInk.pages(id, "flight")
			var ok := not recipes.is_empty()
			for recipe: Dictionary in recipes:
				var mesh: Mesh = recipe.get("mesh")
				if not mesh is ArrayMesh or mesh.resource_path.is_empty() or not ResourceLoader.exists(mesh.resource_path.get_slice("::", 0)):
					ok = false
			if not ok:
				failures += 1
				push_error(id + " ActionInk flight pages must come from serialized ArrayMesh resources")
		first.free()
		repeat.free()

	# Terminal Grave Bloom, through its actual dress/contact factory.
	var hit_a := MeshInstance3D.new()
	var hit_b := MeshInstance3D.new()
	Ink.SEALS["grave_bloom"].dress(hit_a, &"burst")
	Ink.SEALS["grave_bloom"].dress(hit_b, &"burst")
	_check_geometry("Grave Bloom terminal impact", hit_a, hit_b)
	_check_materials("Grave Bloom terminal impact", hit_a, hit_b, true)
	hit_b.free()
	hit_a.free()
	stage.free()
	print("CAST_ART_COST_REGRESSION failures=", failures)
	quit(1 if failures else 0)

func _collect(node: Node, meshes: Dictionary) -> void:
	if node is MeshInstance3D:
		var surface := (node as MeshInstance3D).mesh
		if surface != null and surface.get_surface_count() > 0:
			meshes[surface] = true
	for child in node.get_children():
		_collect(child, meshes)

func _check_geometry(label: String, first: Node, repeat: Node) -> void:
	var cold := {}
	var hot := {}
	_collect(first, cold)
	_collect(repeat, hot)
	var unbaked := 0
	var unshared := 0
	for mesh: Mesh in cold:
		if not mesh is ArrayMesh or mesh.resource_path.is_empty() or not ResourceLoader.exists(mesh.resource_path.get_slice("::", 0)):
			unbaked += 1
		if not hot.has(mesh):
			unshared += 1
	print("CAST_ART_GEOMETRY %s first=%d repeat=%d unbaked=%d unshared=%d" % [label, cold.size(), hot.size(), unbaked, unshared])
	if cold.is_empty() or hot.size() != cold.size() or unbaked != 0 or unshared != 0:
		failures += 1
		push_error("%s must present prepared triangle data and reuse it for an overlapping cast" % label)

func _materials(node: Node, paints: Dictionary) -> void:
	if node is MeshInstance3D and node.mesh != null:
		for i in node.mesh.get_surface_count():
			var paint: Material = node.get_active_material(i)
			if paint != null:
				paints[paint] = true
	for child in node.get_children():
		_materials(child, paints)

func _check_materials(label: String, first: Node, repeat: Node, require_unique: bool) -> void:
	var cold := {}
	var hot := {}
	_materials(first, cold)
	_materials(repeat, hot)
	if cold.is_empty() or hot.is_empty():
		failures += 1
		push_error(label + " must bind ShaderMaterials")
		return
	for paint in cold:
		if not paint is ShaderMaterial or (require_unique and hot.has(paint)):
			failures += 1
			push_error(label + " must keep valid ShaderMaterials")
			return
