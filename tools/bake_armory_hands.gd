extends SceneTree
## Rebuild from an imported project after changing a hand constructor, catalog
## variant, pose or fork: Godot --headless --path . --script res://tools/bake_armory_hands.gd
## The runtime reads one MeshLibrary per ID, not a scene with a gameplay rig.
const State = preload("res://scripts/player_state.gd")
const Archer = preload("res://scripts/archer.gd")
const Sword = preload("res://scripts/sword.gd")
const Dagger = preload("res://scripts/dagger.gd")
const Staff = preload("res://scripts/staff.gd")
const Bow = preload("res://scripts/bow.gd")
const Focus = preload("res://scripts/focus_item.gd")
const Torch = preload("res://scripts/warband/torch_light.gd")
const Shield = preload("res://scripts/shield.gd")
const Geo = preload("res://scripts/geo.gd")
const OUT := "res://assets/props/armory_hands"

class HandPattern:
	var grip: Vector3
	var grip_radius: float

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var err := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	if err != OK:
		push_error("Cannot create %s: %s" % [OUT, error_string(err)])
		quit(1)
		return
	var count := 0
	for id: String in State.ITEMS:
		var row: Dictionary = State.ITEMS[id]
		if row.get("slot", "") not in ["main", "off"]:
			continue
		var pattern := HandPattern.new()
		var loose := _bake_hand(id, row, false, pattern)
		if loose == null or loose.get_surface_count() == 0:
			push_error("Missing loose hand geometry: " + id)
			quit(1)
			return
		var mounted := loose
		if row.kind != "focus":
			# A rack cants the shield; a pickup needs its face exactly flat.
			mounted = _bake_hand(id, row, true, pattern) if row.kind == "shield" else loose.duplicate(false) as ArrayMesh
			_attach_mount(mounted, pattern.grip, pattern.grip_radius)
		var library := MeshLibrary.new()
		for i in 2:
			library.create_item(i)
			library.set_item_name(i, "Mounted" if i == 1 else "Loose")
			library.set_item_mesh(i, mounted if i == 1 else loose)
		err = ResourceSaver.save(library, OUT.path_join(id + ".res"), ResourceSaver.FLAG_COMPRESS)
		if err != OK:
			push_error("Cannot save %s: %s" % [id, error_string(err)])
			quit(1)
			return
		count += 1
	print("BAKED_ARMORY_HANDS %d catalog pieces, loose and mounted" % count)
	quit()


static func _bake_hand(item_id: String, row: Dictionary, mounted: bool, pattern: HandPattern) -> ArrayMesh:
	var source: Node3D
	var kind := str(row.kind)
	var index := int(row.get("index", 0))
	var pose := Basis.IDENTITY
	var mount := Vector3.ZERO
	var grip_radius := 0.033
	var limb_buffer := PackedFloat32Array()
	match kind:
		"sword", "dagger", "staff":
			# The actual models run from grip toward -Z; roll in the picture
			# plane AFTER turning the blade point-up and its broad face forward.
			pose = Basis(Vector3.BACK, -0.22) * Basis(Vector3.RIGHT, PI / 2.0)
			match kind:
				"sword":
					var blade := Sword.new()
					blade.sword_kind = index
					blade.blade_length = float(Archer.SWORD_DATA[index].length)
					blade.skin = "makeshift" if item_id == "sword_makeshift" else ""
					blade._build()
					source = blade
				"dagger":
					var knife := Dagger.new()
					knife.dagger_kind = index
					knife.blade_length = float(Archer.dagger_profile(index).length)
					knife._build()
					source = knife
					grip_radius = 0.020
				"staff":
					var staff := Staff.new()
					staff.staff_kind = index
					staff.blade_length = float(Archer.STAFF_DATA[index].length)
					staff._build()
					source = staff
					mount.z = Staff.SHAFT_START - 0.15
		"bow":
			var bow := Bow.new()
			var profile: Dictionary = Archer.BOW_DATA[index]
			bow.bow_kind = index
			bow.bow_length = float(profile.length)
			bow.style = str(profile.get("style", "bow"))
			bow._build()
			bow.set_draw(0.0)
			bow.set_arrow_visible(false)
			# Use the actual CPU pose, not renderer readback (unavailable on a
			# headless host). Each tapered cylinder gets its own segment frame.
			limb_buffer = bow._limb_buffer
			mount = bow.grip.position
			pose = Basis(Vector3.BACK, -0.12) * Basis(Vector3.UP, PI / 2.0)
			if bow.style == "crossbow":
				pose = Basis(Vector3.BACK, -0.18) * Basis(Vector3.RIGHT, 1.32)
			source = bow
		"shield":
			# Build just the switchable furniture, never _ready's collider.
			var board := Shield.new()
			board._visual = Node3D.new()
			board.add_child(board._visual)
			board._build()
			board.set_variant(index)
			mount.z = board.grip_depth()
			pose = Basis(Vector3.UP, PI - 0.12 if mounted else PI)
			source = board
		"focus":
			var relic := Focus.new()
			relic.focus_kind = str(row.focus)
			relic._build()
			# The laid tome presents its cover. The teeth are on the +Y
			# side of the hand model; seat the skull jaw-down, sockets forward.
			pose = Basis(Vector3.UP, -0.18) if relic.focus_kind == "tome" else Basis(Vector3.RIGHT, PI)
			source = relic
		"torch":
			source = Torch.build_visual()
			var cards := source.get_node("TorchCards") as MeshInstance3D
			for s in cards.mesh.get_surface_count():
				var flame := cards.get_active_material(s) as ShaderMaterial
				if flame != null and flame.shader == preload("res://scripts/world/shaders/flame.gdshader"):
					var still := flame.duplicate() as ShaderMaterial
					for parameter in ["frame_rate", "rise_speed", "flicker"]:
						still.set_shader_parameter(parameter, 0.0)
					cards.set_surface_override_material(s, still)
			mount = Vector3(0.012, -0.22, 0.006)
		_:
			return null
	var surfaces := {}
	_collect(source, Transform3D(pose, Vector3.ZERO), surfaces, limb_buffer)
	source.free()
	pattern.grip = pose * mount
	pattern.grip_radius = grip_radius
	return _commit(surfaces)


static func _collect(node: Node3D, parent: Transform3D, surfaces: Dictionary,
		limbs: PackedFloat32Array) -> void:
	if not node.visible:
		return
	var at := parent * node.transform
	if node is MeshInstance3D:
		var part := node as MeshInstance3D
		if part.mesh != null:
			for s in part.mesh.get_surface_count():
				var mat := part.get_active_material(s)
				_append(surfaces, part.mesh, s, at, mat)
	elif node is MultiMeshInstance3D:
		var batch := (node as MultiMeshInstance3D).multimesh
		for i in batch.instance_count:
			var j := i * 12
			var segment := Transform3D(
				Vector3(limbs[j], limbs[j + 4], limbs[j + 8]),
				Vector3(limbs[j + 1], limbs[j + 5], limbs[j + 9]),
				Vector3(limbs[j + 2], limbs[j + 6], limbs[j + 10]),
				Vector3(limbs[j + 3], limbs[j + 7], limbs[j + 11]))
			_append(surfaces, batch.mesh, 0, at * segment, batch.mesh.surface_get_material(0))
	for child in node.get_children():
		if child is Node3D:
			_collect(child, at, surfaces, limbs)


static func _append(surfaces: Dictionary, mesh: Mesh, s: int, at: Transform3D, mat: Material) -> void:
	var tool: SurfaceTool = surfaces.get(mat)
	if tool == null:
		tool = SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		surfaces[mat] = tool
	tool.append_from(mesh, s, at)
	tool.set_material(mat)


static func _commit(surfaces: Dictionary) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for tool: SurfaceTool in surfaces.values():
		tool.commit(mesh)
	return mesh


## A narrow iron display fork, screwed to the plinth behind the grip. Short
## blades rest in it on their pommels; a shield's fork catches its rear bar.
static func _attach_mount(mesh: ArrayMesh, grip: Vector3, radius: float) -> void:
	var floor_y := mesh.get_aabb().position.y - 0.004
	var post := Vector3(grip.x, grip.y, grip.z - radius - 0.045)
	var foot := Vector3(post.x, floor_y, post.z)
	var parts := Node3D.new()
	var iron := Geo.material(Color("4f4438"), 0.64, 0.45)
	Geo.box(parts, Vector3(0.13, 0.013, 0.095), foot + Vector3.UP * 0.0065, iron)
	Geo.beam(parts, foot, post, 0.008, iron)
	for side in [-1.0, 1.0]:
		var prong := grip + Vector3(float(side) * radius, 0.0, 0.0)
		Geo.beam(parts, post, prong, 0.006, iron)
		Geo.beam(parts, prong, prong + Vector3(0.0, 0.012, 0.014), 0.006, iron)
	var mounting := {}
	_collect(parts, Transform3D.IDENTITY, mounting, PackedFloat32Array())
	(mounting[iron] as SurfaceTool).commit(mesh)
	parts.free()
