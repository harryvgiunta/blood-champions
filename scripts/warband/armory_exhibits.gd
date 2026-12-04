extends RefCounted
## Hearthstead's static collection. The hand models are made off-tree from the
## equipment constructors. Only their visible surfaces survive the mounting;
## nothing on a plinth is a body, a firing controller, a light or a ticking rig.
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
const Goods = preload("res://scripts/warband/armory_goods.gd")
const ENVELOPE := Vector3(1.4, 2.05, 1.0)

## +Z is the viewing face. Place the identity root at the *top* of the stand:
## the lowest vertex touches y=0; display_bounds is the measured local box.
static func build(item_id: String) -> Node3D:
	var row: Dictionary = State.ITEMS.get(item_id, {})
	if row.is_empty():
		return null
	var object: Node3D
	if row.get("slot", "") in ["main", "off"]:
		object = _hand(item_id, row)
	else:
		object = Goods.build(item_id)
		if object != null:
			object.name = "Goods"
			object.remove_meta("item_id")
	if object == null:
		push_error("No armory model for %s" % item_id)
		return null
	var box := _bounds(object, Transform3D.IDENTITY)
	if not box.has_volume():
		push_error("Empty armory model for %s" % item_id)
		object.free()
		return null
	var factor := minf(1.0, minf(ENVELOPE.x / box.size.x,
		minf(ENVELOPE.y / box.size.y, ENVELOPE.z / box.size.z)))
	var foot := Vector3(box.get_center().x, box.position.y, box.get_center().z)
	object.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * factor), -foot * factor) * object.transform
	var stand := Node3D.new()
	stand.name = "Exhibit_" + item_id
	stand.process_mode = Node.PROCESS_MODE_DISABLED
	stand.set_meta("item_id", item_id)
	stand.set_meta("display_bounds", AABB((box.position - foot) * factor, box.size * factor))
	stand.add_child(object)
	return stand


static func _hand(item_id: String, row: Dictionary) -> Node3D:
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
			pose = Basis(Vector3.UP, PI - 0.12)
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
	var soul: Material
	if kind == "focus" and str(row.focus) in Focus.SOUL:
		# The held script allocates three identical eye/brow materials.
		soul = (source as Focus)._soul_material(Focus.SOUL[row.focus])
	_collect(source, Transform3D(pose, Vector3.ZERO), surfaces, limb_buffer, soul)
	source.free()
	var mesh := _commit(surfaces)
	if kind != "focus":
		_attach_mount(mesh, pose * mount, grip_radius)
	var model := MeshInstance3D.new()
	model.name = "MountedPiece"
	model.mesh = mesh
	model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return model


static func _collect(node: Node3D, parent: Transform3D, surfaces: Dictionary,
		limbs: PackedFloat32Array, soul: Material = null) -> void:
	if not node.visible:
		return
	var at := parent * node.transform
	if node is MeshInstance3D:
		var part := node as MeshInstance3D
		if part.mesh != null:
			for s in part.mesh.get_surface_count():
				var mat := part.get_active_material(s)
				if soul != null and mat is StandardMaterial3D and mat.emission_enabled:
					mat = soul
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
			_collect(child, at, surfaces, limbs, soul)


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


## Use vertices for rotated goods rather than the corners of their old axis-
## aligned box: the latter leaves a pointed piece floating above the pedestal.
static func _bounds(node: Node3D, parent: Transform3D) -> AABB:
	var at := parent * node.transform
	var result := AABB()
	var any := false
	if node is MeshInstance3D and node.mesh != null and node.visible:
		var mesh: Mesh = node.mesh
		if at.basis.is_equal_approx(Basis.from_scale(at.basis.get_scale())):
			result = at * mesh.get_aabb()
			any = true
		else:
			for s in mesh.get_surface_count():
				var vertices: PackedVector3Array = mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
				for v in vertices:
					var p := at * v
					result = result.expand(p) if any else AABB(p, Vector3.ZERO)
					any = true
	for child in node.get_children():
		if child is Node3D and child.visible:
			var part := _bounds(child, at)
			if part.size != Vector3.ZERO:
				result = result.merge(part) if any else part
				any = true
	return result
