extends SceneTree
## Geometry only, in a fresh process without the title. A shared mesh on the
## SECOND flight is not evidence that the first shot didn't have to sculpt it.
## These fixed shapes must come from serialized vertex data, including the
## secondary exhaust surface. No filename, triangle budget or timing threshold.
## Shader compilation and first visible draw need a displayed benchmark.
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

	# The missed stage even after a full title rehearsal: a terminal Grave
	# Bloom, not its shared gather/flight bud. Isolate the exact dress call
	# from StaffInk.contact's audio, damage and scene lifetime.
	var hit_a := MeshInstance3D.new()
	var hit_b := MeshInstance3D.new()
	Ink.SEALS["grave_bloom"].dress(hit_a, &"burst")
	Ink.SEALS["grave_bloom"].dress(hit_b, &"burst")
	_check_geometry("Grave Bloom terminal impact", hit_a, hit_b)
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
		# A PrimitiveMesh resource only serializes a tessellation recipe. The
		# authored vertex streams (including Bloom's custom morph data) are
		# the work we want off the cast frame. Allow packed subresources too.
		if not mesh is ArrayMesh or mesh.resource_path.is_empty() or not ResourceLoader.exists(mesh.resource_path.get_slice("::", 0)):
			unbaked += 1
		if not hot.has(mesh):
			unshared += 1
	print("CAST_ART_GEOMETRY %s first=%d repeat=%d unbaked=%d unshared=%d" % [label, cold.size(), hot.size(), unbaked, unshared])
	if cold.is_empty() or hot.size() != cold.size() or unbaked != 0 or unshared != 0:
		failures += 1
		push_error("%s must present prepared triangle data and reuse it for an overlapping cast" % label)
