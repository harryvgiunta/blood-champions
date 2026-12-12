extends RefCounted
## A second, continuous bank behind the playable rim. Follow *every* exposed
## floor edge (including interior loops), never its bounding box. The inside
## contact, paths and marker clearances still belong to the authored rock.

const CLIFF := preload("res://scripts/world/shaders/woodland_cliff.gdshader")
static var _banks := {} # One mesh + collision per authored floor, never per seed.


static func raise_bank(parent: Node3D, key: String, faces: PackedVector3Array,
		material: Material, pace: Callable) -> void:
	if not _banks.has(key):
		var rim := {}
		# In XZ a terrace riser is a shared edge, not a hole. Each adjacent
		# triangle cancels its neighbour even across a UV seam or a step.
		for i in range(0, faces.size(), 3):
			if i % 384 == 0 and pace.is_valid(): await pace.call()
			for j in 3:
				var a := faces[i + j]
				var b := faces[i + (j + 1) % 3]
				var u := Vector2(a.x, a.z)
				var v := Vector2(b.x, b.z)
				if not rim.erase(Vector4(v.x, v.y, u.x, u.y)):
					rim[Vector4(u.x, u.y, v.x, v.y)] = a
		var links := {}
		for edge: Vector4 in rim:
			links[Vector2(edge.x, edge.y)] = Vector2(edge.z, edge.w)
		var contours: Array[PackedVector3Array] = []
		for edge: Vector4 in rim:
			var start := Vector2(edge.x, edge.y)
			if not links.has(start): continue
			var loop := PackedVector3Array()
			var at := start
			while true:
				var next: Vector2 = links[at]
				links.erase(at)
				loop.append(rim[Vector4(at.x, at.y, next.x, next.y)])
				at = next
				if at == start: break
			contours.append(loop)
		await _sculpt(key, contours, pace, Callable(parent, "sample_height"))
	_mount(parent, key, material)


## The pit's former box chords ran radially, leaving gaps between them. Root
## the new continuous escarpment inside the last strip of *visible* sand.
static func pit(parent: Node3D, outer: float, spokes: int, pace: Callable) -> void:
	const KEY := "blood_pit"
	if not _banks.has(KEY):
		var loop := PackedVector3Array()
		for i in spokes:
			var a := TAU * i / spokes
			loop.append(Vector3(cos(a), 0, sin(a)) * (outer - 1.15))
		await _sculpt(KEY, [loop], pace)
	_mount(parent, KEY, TextureLibrary.boulder_material(Color("92695f")))


static func _sculpt(key: String, contours: Array[PackedVector3Array], pace: Callable,
		height_at: Callable = Callable()) -> void:
	const BACK := 3.34
	var pit_wall := not height_at.is_valid()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var base := 0
	for loop in contours:
		var count := loop.size()
		var sides := 0
		for i in count:
			if i % 48 == 0 and pace.is_valid(): await pace.call()
			var p := loop[i]
			var incoming := loop[i - 1].direction_to(p).cross(Vector3.UP)
			var outgoing := p.direction_to(loop[(i + 1) % count]).cross(Vector3.UP)
			# A Godot upward face is clockwise from above. Keep the buttress
			# on the unplayable side, bounded even at re-entrant bridge corners.
			var outwards := -(incoming + outgoing).normalized()
			# Where a causeway cuts a diagonal shore the rock can run
			# across the gap and back over the next lane. Compress that
			# section into its own bed, including its hidden back face.
			if not pit_wall:
				for cut in 4:
					var toe := p + outwards * (BACK + 0.25)
					if not is_finite(height_at.call(Vector2(toe.x, toe.z))): break
					outwards *= 0.5
			var wave := sin(0.21 * p.x + 0.13 * p.z) * cos(0.09 * p.x - 0.24 * p.z)
			var chip := sin(1.83 * p.x + 1.19 * p.z)
			var crown := 10.5 + 1.72 * wave + 0.62 * chip
			if pit_wall: crown -= 2.7
			# On a Blender rim bury the root in the upper ledge. A second
			# surface at boot height would catch the camera and approach rays
			# before they hit the original face at concave corners. Only the
			# pit rises straight out of the sand.
			var root_y := -0.8 if pit_wall else 3.1
			var section := PackedVector2Array([
				Vector2(0.08, root_y), Vector2(0.18 + 0.09 * chip, crown * 0.49),
				Vector2(0.68 + 0.23 * wave, crown * 0.70), Vector2(0.42, crown * 0.83),
				Vector2(1.28 + 0.25 * chip, crown), Vector2(2.08, crown - 0.25 + 0.28 * wave),
				Vector2(2.92 + 0.20 * wave, crown * 0.66), Vector2(BACK, root_y - 0.5)])
			sides = section.size()
			for k in sides:
				var v := section[k]
				st.add_vertex(p + outwards * v.x + Vector3.UP * v.y)
				var a := base + i * sides + k
				var b := base + ((i + 1) % count) * sides + k
				var step := 1 if k + 1 < sides else 1 - sides
				for index in [a, a + step, b, b, a + step, b + step]: st.add_index(index)
		base += count * sides
	st.generate_normals()
	var mesh := st.commit()
	_banks[key] = [mesh, mesh.create_trimesh_shape()]


static func _mount(parent: Node3D, key: String, material: Material) -> void:
	var body := StaticBody3D.new()
	body.name = "IslandWall" if key == "blood_pit" else "HighBank"
	body.collision_layer = 1
	body.collision_mask = 0
	var view := MeshInstance3D.new()
	view.name = "Escarpment"
	view.mesh = _banks[key][0]
	view.material_override = material
	body.add_child(view)
	var hit := CollisionShape3D.new()
	hit.shape = _banks[key][1]
	body.add_child(hit)
	parent.add_child(body)


static func woodland_stone() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = CLIFF
	mat.set_shader_parameter("stone", TextureLibrary.texture("granite"))
	mat.set_shader_parameter("relief", TextureLibrary.texture("granite_n"))
	mat.set_shader_parameter("moss", TextureLibrary.texture("terrain_grass"))
	mat.set_shader_parameter("noise_map", TextureLibrary.texture("terrain_noise"))
	return mat
