extends RefCounted
## Immutable, socket-local models. Read the imported mesh resources directly;
## even a crowd of differently equipped bodies shares one set of surfaces.
const BANK := "res://assets/props/weapons/armory.glb"
static var _models: Dictionary[String, Mesh] = {}

static func _ensure_loaded() -> void:
	if not _models.is_empty():
		return
	var state := (load(BANK) as PackedScene).get_state()
	for i in state.get_node_count():
		if state.get_node_type(i) != &"MeshInstance3D":
			continue
		for p in state.get_node_property_count(i):
			if state.get_node_property_name(i,p) == &"mesh":
				_models[String(state.get_node_name(i))] = state.get_node_property_value(i,p)
				break
	_models["mace_iron"] = _build_spiked_morningstar()
	_models["mace_maul"] = _build_spiked_war_maul()


static func has_model(id: String) -> bool:
	_ensure_loaded()
	return _models.has(id)


static func model(id: String) -> Mesh:
	_ensure_loaded()
	return _models[id]


static func mount(parent: Node3D, id: String) -> MeshInstance3D:
	var view := MeshInstance3D.new()
	view.name = "Model"
	view.mesh = model(id)
	parent.add_child(view)
	return view


static func _pbr_mat(color: Color, metallic: float, roughness: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.metallic = metallic
	mat.roughness = roughness
	return mat


static func _append_primitive(st: SurfaceTool, prim: PrimitiveMesh, xform: Transform3D) -> void:
	var arrays := prim.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var idxs: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var n_basis := xform.basis.inverse().transposed()
	if idxs.is_empty():
		for i in verts.size():
			st.set_normal((n_basis * norms[i]).normalized())
			st.add_vertex(xform * verts[i])
	else:
		for i in idxs.size():
			var k := idxs[i]
			st.set_normal((n_basis * norms[k]).normalized())
			st.add_vertex(xform * verts[k])


static func _basis_along(dir: Vector3) -> Basis:
	var up := dir.normalized()
	var ref := Vector3.RIGHT if absf(up.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
	var x := ref.cross(up).normalized()
	var z := up.cross(x).normalized()
	return Basis(x, up, z)


static func _cyl(radius_top: float, radius_bot: float, height: float, radial: int = 12) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = radius_top
	c.bottom_radius = radius_bot
	c.height = height
	c.radial_segments = radial
	c.rings = 1
	return c


static func _spike_cone(base_radius: float, length: float, radial: int = 6) -> CylinderMesh:
	return _cyl(0.002, base_radius, length, radial)


## Heavy two-handed spiked morningstar extending along -Z from the grip pivot.
static func _build_spiked_morningstar() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var along_z := Basis(Vector3.RIGHT, -PI * 0.5) # +Y cylinder axis -> -Z

	# Surface 0: Long dark oak/leather-bound 2H haft.
	var st_wood := SurfaceTool.new()
	st_wood.begin(Mesh.PRIMITIVE_TRIANGLES)
	_append_primitive(st_wood, _cyl(0.024, 0.022, 1.38, 12), Transform3D(along_z, Vector3(0.0, 0.0, -0.35)))
	st_wood.commit(mesh)
	mesh.surface_set_material(0, _pbr_mat(Color("3c2b1e"), 0.08, 0.80))

	# Surface 1: Heavy blackened forged iron ball head, grip rings, collar, pommel.
	var st_iron := SurfaceTool.new()
	st_iron.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Heavy pommel cap behind grip (+Z)
	var pommel := SphereMesh.new()
	pommel.radius = 0.044
	pommel.height = 0.088
	pommel.radial_segments = 12
	pommel.rings = 8
	_append_primitive(st_iron, pommel, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 0.35)))
	# Iron reinforcement grip bands & heavy neck collar
	for z_band in [0.22, -0.18, -0.58, -0.92]:
		_append_primitive(st_iron, _cyl(0.031, 0.031, 0.055, 12), Transform3D(along_z, Vector3(0.0, 0.0, z_band)))
	_append_primitive(st_iron, _cyl(0.062, 0.036, 0.14, 12), Transform3D(along_z, Vector3(0.0, 0.0, -1.03)))
	# Massive iron morningstar head
	var head := SphereMesh.new()
	head.radius = 0.132
	head.height = 0.264
	head.radial_segments = 16
	head.rings = 10
	var head_center := Vector3(0.0, 0.0, -1.17)
	_append_primitive(st_iron, head, Transform3D(Basis.IDENTITY, head_center))
	# Heavy forged vertical/horizontal iron flanges around the ball
	var flange := BoxMesh.new()
	flange.size = Vector3(0.30, 0.028, 0.22)
	for i in 4:
		var rot := Basis(Vector3.FORWARD, float(i) * PI * 0.25)
		_append_primitive(st_iron, flange, Transform3D(rot, head_center))
	st_iron.commit(mesh)
	mesh.surface_set_material(1, _pbr_mat(Color("343840"), 0.86, 0.36))

	# Surface 2: Gleaming tapered steel spikes bristling from every angle + crown spike.
	var st_steel := SurfaceTool.new()
	st_steel.begin(Mesh.PRIMITIVE_TRIANGLES)
	var spike := _spike_cone(0.026, 0.145, 6)
	# Equatorial ring (8 spikes)
	for i in 8:
		var a := TAU * float(i) / 8.0
		var dir := Vector3(cos(a), sin(a), 0.0)
		var pos := head_center + dir * (0.11 + 0.065)
		_append_primitive(st_steel, spike, Transform3D(_basis_along(dir), pos))
	# Forward tilted ring (6 spikes) & rear tilted ring (6 spikes)
	for z_sign in [-1.0, 1.0]:
		for i in 6:
			var a := TAU * (float(i) + 0.5) / 6.0
			var dir := Vector3(cos(a) * 0.78, sin(a) * 0.78, z_sign * 0.62).normalized()
			var pos := head_center + dir * (0.11 + 0.062)
			_append_primitive(st_steel, spike, Transform3D(_basis_along(dir), pos))
	# Crown finial spike jutting straight forward along -Z
	var crown := _spike_cone(0.036, 0.21, 8)
	_append_primitive(st_steel, crown, Transform3D(_basis_along(Vector3.FORWARD), head_center + Vector3(0.0, 0.0, -0.11 - 0.095)))
	st_steel.commit(mesh)
	mesh.surface_set_material(2, _pbr_mat(Color("a5aeb8"), 0.94, 0.22))
	return mesh


## Colossal two-handed spiked war maul extending along -Z from the grip pivot.
static func _build_spiked_war_maul() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var along_z := Basis(Vector3.RIGHT, -PI * 0.5)
	var along_x := Basis(Vector3.FORWARD, PI * 0.5) # +Y cylinder axis -> -X / +X

	# Surface 0: Reinforced dark-ironwood war haft.
	var st_wood := SurfaceTool.new()
	st_wood.begin(Mesh.PRIMITIVE_TRIANGLES)
	_append_primitive(st_wood, _cyl(0.027, 0.024, 1.50, 12), Transform3D(along_z, Vector3(0.0, 0.0, -0.37)))
	st_wood.commit(mesh)
	mesh.surface_set_material(0, _pbr_mat(Color("2e2018"), 0.12, 0.76))

	# Surface 1: Massive blackened iron maul head, cheek straps, and heavy collars.
	var st_iron := SurfaceTool.new()
	st_iron.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Heavy iron butt cap + grip rings
	_append_primitive(st_iron, _cyl(0.044, 0.032, 0.09, 10), Transform3D(along_z, Vector3(0.0, 0.0, 0.38)))
	for z_band in [0.20, -0.22, -0.68, -1.00]:
		_append_primitive(st_iron, _cyl(0.035, 0.035, 0.06, 10), Transform3D(along_z, Vector3(0.0, 0.0, z_band)))
	# Long riveted iron cheek straps running down the shaft from the maul head
	var strap := BoxMesh.new()
	strap.size = Vector3(0.068, 0.024, 0.36)
	_append_primitive(st_iron, strap, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -1.04)))
	var head_center := Vector3(0.0, 0.0, -1.25)
	# Central heavy iron block + twin octagonal hammer drums spanning X
	var center_block := BoxMesh.new()
	center_block.size = Vector3(0.24, 0.21, 0.22)
	_append_primitive(st_iron, center_block, Transform3D(Basis.IDENTITY, head_center))
	_append_primitive(st_iron, _cyl(0.118, 0.118, 0.44, 8), Transform3D(along_x, head_center))
	# Flared iron striking face rims on both ends (+X / -X)
	for side in [-1.0, 1.0]:
		_append_primitive(st_iron, _cyl(0.138, 0.118, 0.055, 8),
			Transform3D(_basis_along(Vector3(side, 0.0, 0.0)), head_center + Vector3(side * 0.23, 0.0, 0.0)))
	st_iron.commit(mesh)
	mesh.surface_set_material(1, _pbr_mat(Color("2b2d34"), 0.88, 0.34))

	# Surface 2: Brutal steel spikes on both striking faces, rim studs, pommel spike, and top spear spike.
	var st_steel := SurfaceTool.new()
	st_steel.begin(Mesh.PRIMITIVE_TRIANGLES)
	var face_spike := _spike_cone(0.025, 0.135, 6)
	var face_offsets := [
		Vector2(0.0, 0.0),
		Vector2(0.062, 0.062), Vector2(-0.062, 0.062),
		Vector2(0.062, -0.062), Vector2(-0.062, -0.062),
	]
	for side in [-1.0, 1.0]:
		var dir := Vector3(side, 0.0, 0.0)
		var b := _basis_along(dir)
		for off: Vector2 in face_offsets:
			var pos := head_center + Vector3(side * (0.25 + 0.055), off.x, off.y)
			_append_primitive(st_steel, face_spike, Transform3D(b, pos))
	# Top & bottom brutal ridge spikes along +/-Y on the maul collar
	var ridge_spike := _spike_cone(0.024, 0.12, 6)
	for y_side in [-1.0, 1.0]:
		for x_off in [-0.09, 0.09]:
			_append_primitive(st_steel, ridge_spike,
				Transform3D(_basis_along(Vector3(0.0, y_side, 0.0)), head_center + Vector3(x_off, y_side * 0.155, 0.0)))
	# Colossal top piercing spike along -Z
	var top_spike := _spike_cone(0.042, 0.25, 8)
	_append_primitive(st_steel, top_spike, Transform3D(_basis_along(Vector3.FORWARD), head_center + Vector3(0.0, 0.0, -0.10 - 0.12)))
	# Butt pommel spike along +Z
	var butt_spike := _spike_cone(0.022, 0.10, 6)
	_append_primitive(st_steel, butt_spike, Transform3D(_basis_along(Vector3.BACK), Vector3(0.0, 0.0, 0.45)))
	st_steel.commit(mesh)
	mesh.surface_set_material(2, _pbr_mat(Color("aeb5be"), 0.94, 0.20))
	return mesh
