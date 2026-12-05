extends RefCounted
## +Y is travel, or the struck normal. Only the ember and socket folds are
## dense fuel; exhaust and the expanding footprint leave the world visible.
const Paint := preload("res://scripts/vfx/schools/solar_furnace.gdshader")
const Gas := preload("res://scripts/vfx/schools/solar_gas.gdshader")
const FlowMap := preload("res://assets/world/textures/terrain_noise.png")
static var _wake: ArrayMesh
static var _wake_paint: ShaderMaterial
static var _runoff: ArrayMesh
enum Beat { GATHER, RELEASE, FLIGHT, CONTACT, BURST }
const BEATS := {&"gather": Beat.GATHER, &"release": Beat.RELEASE, &"flight": Beat.FLIGHT,
	&"contact": Beat.CONTACT, &"burst": Beat.BURST}
static var _meshes := {}
static var _flight_paint: ShaderMaterial


static func dress(node: MeshInstance3D, stage: StringName) -> Array[ShaderMaterial]:
	var driven: Array[ShaderMaterial] = []
	if not BEATS.has(stage):
		return driven
	var beat: int = BEATS[stage]
	if not _meshes.has(beat):
		_meshes[beat] = FurnaceSkin.new().bake(beat)
	node.mesh = _meshes[beat]
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if beat == Beat.FLIGHT and _flight_paint != null:
		node.material_override = _flight_paint
	else:
		var mat := ShaderMaterial.new()
		mat.shader = Gas if beat >= Beat.CONTACT else Paint
		mat.resource_name = "Skimming pressure lip" if beat >= Beat.CONTACT else "Drawn ember"
		mat.set_shader_parameter(&"beat", beat)
		node.material_override = mat
		if beat == Beat.FLIGHT:
			_flight_paint = mat
		else:
			driven.append(mat)
	if beat == Beat.BURST or beat == Beat.FLIGHT:
		var flight := beat == Beat.FLIGHT
		var veil := MeshInstance3D.new()
		veil.name = "EntrainedWake" if flight else "RadialRunoff"
		if flight:
			if _wake == null:
				_wake = FurnaceSkin.new().wake()
			veil.mesh = _wake
		else:
			if _runoff == null:
				_runoff = FurnaceSkin.new().runoff()
			veil.mesh = _runoff
		veil.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var gas := _wake_paint if flight else null
		if gas == null:
			gas = ShaderMaterial.new()
			gas.shader = Gas
			gas.set_shader_parameter(&"beat", beat)
			gas.set_shader_parameter(&"runoff", not flight)
			gas.resource_name = "Split exhaust" if flight else "Molten runoff"
			if flight:
				gas.set_shader_parameter(&"flow_map", FlowMap)
				_wake_paint = gas
		veil.material_override = gas
		node.add_child(veil)
		if not flight:
			driven.append(gas)
	return driven


class FurnaceSkin:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var flow := PackedVector2Array() # lengthwise station and lobe phase
	var mantle := PackedColorArray() # red distinguishes mantle from hot interior
	var indices := PackedInt32Array()

	func bake(beat: int) -> ArrayMesh:
		match beat:
			Beat.GATHER:
				_plume(Vector3(0,-0.12,0), Vector3(-0.035,0.02,0), Vector3(0.035,0.18,0),
					Vector3(0,0.27,0), 0.153,0.135,0.27,false)
				# Two hooked intake folds approach the seed across open air.
				for i in 2:
					var arm := Vector3(cos(2.8*i),0.0,sin(2.8*i))
					var curl := arm.cross(Vector3.UP)
					_plume(arm*0.075 + Vector3.UP*0.095, arm*0.64 + Vector3.UP*0.24,
						arm*0.51 + curl*0.30 - Vector3.UP*0.17,
						arm*0.17 + curl*0.27 - Vector3.UP*(0.28+i*0.08), 0.088,0.065,0.13+i*0.41)
			Beat.RELEASE:
				_plume(Vector3(0,-0.09,0),Vector3(-0.045,0.25,0.02),Vector3(0.065,0.79,-0.02),
					Vector3(0.035,1.03,0.02),0.135,0.105,0.33,false)
				_plume(Vector3(0,0.16,0),Vector3(-0.29,0.12,0.05),Vector3(-0.25,-0.23,0.11),
					Vector3(-0.11,-0.36,0.17),0.080,0.050,0.71)
			Beat.FLIGHT:
				# Start at the leading point. The luminous deposit sits forward of
				# the fork; no opaque geometry extends down either exhaust lane.
				_plume(Vector3(0,0.35,0),Vector3(-0.016,0.29,0.018),Vector3(0.018,0.07,0),
					Vector3(-0.02,-0.16,-0.012),0.233,0.197,0.27,false)
			Beat.CONTACT, Beat.BURST:
				_pressure_lip()
		var labels := ["Inhaling hooks", "Uncorking jet", "Leading ember", "Contact lip", "Skimming pressure lip"]
		var bounds := AABB(Vector3(-0.70,-0.57,-0.70),Vector3(1.40,2.20,1.40))
		if beat == Beat.FLIGHT:
			bounds = AABB(Vector3(-0.32,-0.20,-0.32),Vector3(0.64,0.58,0.64))
		if beat >= Beat.CONTACT:
			bounds = AABB(Vector3(-1.0,0,-1.0),Vector3(2.0,0.20,2.0))
		return _finish(labels[beat],bounds)

	func wake() -> ArrayMesh:
		# Different runs and bends give both the shoulder and broadside views
		# a slit of daylight. Both lanes are batched into a single surface.
		_plume(Vector3(0.11,0.12,0),Vector3(0.36,-0.18,-0.08),
			Vector3(0.42,-1.36,0.24),Vector3(0.19,-2.40,0.25),0.159,0.106,0.18)
		_plume(Vector3(-0.095,0.085,-0.045),Vector3(-0.35,-0.09,-0.28),
			Vector3(-0.34,-0.99,-0.25),Vector3(-0.20,-1.99,-0.13),0.132,0.087,0.79)
		return _finish("Forked slipstream", AABB(Vector3(-0.80,-2.62,-0.80),Vector3(1.60,2.94,1.60)))

	func runoff() -> ArrayMesh:
		# Four low splashes kick off the strike point. Unequal reaches and a
		# raised heel keep the first beat legible edge-on, without filling the rim.
		for i in 4:
			var a := TAU*i/4.0 + 0.26*sin(4.2*i)
			var r := Vector3(cos(a),0,sin(a))
			var swirl := r.cross(Vector3.UP)
			var reach := 0.53 + 0.16*sin(2.3*i)
			_plume(r*0.025+Vector3.UP*0.057, r*0.13+swirl*0.08+Vector3.UP*0.22,
				r*0.35-swirl*0.055+Vector3.UP*0.09, r*reach-swirl*0.12+Vector3.UP*0.023,
				0.061,0.045,float(i)/4.0)
		return _finish("Splayed molten seams",AABB(Vector3(-0.8,0,-0.8),Vector3(1.6,0.20,1.6)))

	func _pressure_lip() -> void:
		# Closed low annulus, not a flattened solid disk. UV.x walks from the
		# wispy inner apron to the leading edge, also round the underside.
		const SIDES := 40
		const SECTION := [Vector2(0.70,0.014),Vector2(0.85,0.080),Vector2(0.91,0.132),
			Vector2(0.97,0.056),Vector2(0.99,0.012),Vector2(0.84,0.009)]
		for row: Vector2 in SECTION:
			for k in SIDES:
				var a := TAU*k/SIDES
				var fold := sin(3.0*a + 0.54*sin(5.0*a))
				var eddy := 0.5 + 0.5*sin(7.0*a + 1.2*fold)
				var r := row.x*(0.964 + 0.018*fold + 0.017*eddy)
				points.append(Vector3(cos(a)*r, row.y*(0.77+0.55*eddy), sin(a)*r))
				normals.append(Vector3.ZERO)
				flow.append(Vector2(inverse_lerp(0.70,0.99,row.x),eddy))
				mantle.append(Color.WHITE)
		for j in SECTION.size():
			var ring := j*SIDES
			var next := ((j+1)%SECTION.size())*SIDES
			for k in SIDES:
				var q := (k+1)%SIDES
				_face(ring+k,ring+q,next+k)
				_face(ring+q,next+q,next+k)

	# Lathe a pressure cell on a bent spine; two displaced shoulders roll into
	# a narrow waist. End poles are single vertices; there is no open sheet,
	# coincident UV seam, or axis along which an entire lap vanishes.
	func _plume(a: Vector3,b: Vector3,c: Vector3,d: Vector3,width: float,depth: float,
			s: float, jacket := true) -> void:
		const ROWS := 10
		const SIDES := 10
		var start := points.size()
		var tangent := (b-a).normalized()
		var right := tangent.cross(Vector3.UP if absf(tangent.y)<0.8 else Vector3.FORWARD).normalized()
		for j in ROWS+1:
			# Cosine spacing buys resolution for the rounded ends.
			var lat := PI*float(j)/ROWS
			var u := 0.5-0.5*cos(lat)
			var mid := a.bezier_interpolate(b,c,d,u)
			tangent = a.bezier_derivative(b,c,d,u).normalized()
			right = right.slide(tangent).normalized()
			var up := tangent.cross(right)
			var radius := sin(lat) * (1.24-0.78*u + 0.14*sin(10.8*u+4.4*s))
			var pole := j == 0 or j == ROWS
			for k in (1 if pole else SIDES):
				var angle := TAU*k/SIDES
				var fold := 1.0 + 0.16*cos(3.0*angle+5.4*u+3.8*s) + 0.085*sin(2.0*angle-7.2*u)
				points.append(mid if pole else mid + radius*fold*(right*width*cos(angle) + up*depth*sin(angle)))
				normals.append(Vector3.ZERO)
				flow.append(Vector2(u,s))
				mantle.append(Color.WHITE if jacket else Color.BLACK)
		_close_rings(start,ROWS,SIDES)

	func _close_rings(start: int, rows: int, sides: int) -> void:
		var heel := start+1
		var brow := heel+(rows-2)*sides
		for k in sides:
			var q := (k+1)%sides
			_face(start,heel+q,heel+k)
			_face(brow+k,brow+q,brow+sides)
			for j in rows-2:
				var ring := heel+j*sides
				_face(ring+k,ring+q,ring+k+sides)
				_face(ring+q,ring+q+sides,ring+k+sides)

	func _face(a: int,b: int,c: int) -> void:
		var n := (points[b]-points[a]).cross(points[c]-points[a])
		normals[a] += n
		normals[b] += n
		normals[c] += n
		indices.append(a)
		indices.append(c) # Godot front faces are clockwise.
		indices.append(b)

	func _finish(label: String,bounds: AABB) -> ArrayMesh:
		for k in normals.size():
			normals[k] = normals[k].normalized()
		var data := []
		data.resize(Mesh.ARRAY_MAX)
		data[Mesh.ARRAY_VERTEX] = points
		data[Mesh.ARRAY_NORMAL] = normals
		data[Mesh.ARRAY_TEX_UV] = flow
		data[Mesh.ARRAY_COLOR] = mantle
		data[Mesh.ARRAY_INDEX] = indices
		var mesh := ArrayMesh.new()
		mesh.resource_name = label
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,data)
		mesh.custom_aabb = bounds
		return mesh
