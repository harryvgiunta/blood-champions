extends RefCounted
## Closed, smooth pressure volumes. Local +Y is travel or the struck normal.
## A depth-writing chamber under one translucent, back-face-culled wake or veil.
const Paint := preload("res://scripts/vfx/schools/solar_furnace.gdshader")
const Gas := preload("res://scripts/vfx/schools/solar_gas.gdshader")
const FlowMap := preload("res://assets/world/textures/terrain_noise.png")
static var _wake: ArrayMesh
static var _wake_paint: ShaderMaterial
static var _soot: ArrayMesh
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
		mat.shader = Paint
		mat.set_shader_parameter(&"flow_map", FlowMap)
		mat.resource_name = "Pressure kernel and cooling rust"
		mat.set_shader_parameter(&"beat", beat)
		node.material_override = mat
		if beat == Beat.FLIGHT:
			_flight_paint = mat
		else:
			driven.append(mat)
	if beat == Beat.BURST or beat == Beat.FLIGHT:
		var flight := beat == Beat.FLIGHT
		var veil := MeshInstance3D.new()
		veil.name = "EntrainedWake" if flight else "LiftingChar"
		if flight:
			if _wake == null:
				_wake = FurnaceSkin.new().wake()
			veil.mesh = _wake
		else:
			if _soot == null:
				_soot = FurnaceSkin.new().smoke()
			veil.mesh = _soot
		veil.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var gas := _wake_paint if flight else null
		if gas == null:
			gas = ShaderMaterial.new()
			gas.shader = Gas
			gas.set_shader_parameter(&"flow_map", FlowMap)
			gas.set_shader_parameter(&"wake", flight)
			gas.resource_name = "Rolling exhaust" if flight else "Entrained ash"
			if flight:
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
			Beat.GATHER, Beat.FLIGHT:
				# Asymmetric folded combustion chamber, solid through the nose.
				_plume(Vector3(0.06,-0.39,0.05), Vector3(-0.09,-0.22,0.04),
					Vector3(0.09,0.19,-0.04), Vector3(-0.035,0.31,0.01), 0.29,0.28,0.27,false)
				if beat == Beat.GATHER:
					# Off-axis packets lie across the chamber; their backs fold in first.
					for i in 3:
						var arm := Vector3(cos(2.2*i),0.0,sin(2.2*i))
						var curl := arm.cross(Vector3.UP)
						_plume(arm*0.08 + Vector3.UP*0.20, arm*0.44 + Vector3.UP*0.08,
							arm*0.41 + curl*0.18 - Vector3.UP*0.22,
							arm*0.21 + curl*0.32 - Vector3.UP*(0.23+i*0.09), 0.16,0.14,0.12+i*0.31)
			Beat.RELEASE:
				_plume(Vector3(0,-0.15,0),Vector3(-0.06,0.06,0.01),Vector3(0.1,0.44,-0.03),
					Vector3(0.04,0.79,0.10),0.20,0.17,0.33,false)
				_plume(Vector3(0,0.32,0),Vector3(-0.28,0.19,0.06),Vector3(-0.25,-0.14,0.12),
					Vector3(-0.08,-0.26,0.21),0.14,0.11,0.71)
			Beat.CONTACT, Beat.BURST:
				_front(false)
		var labels := ["Inhaling furnace", "Uncorking vent", "Convective comet", "Pressure bruise", "Corrugated pressure bed"]
		var bounds := AABB(Vector3(-0.9,-1.95,-0.9), Vector3(1.8,3.0,1.8))
		if beat == Beat.CONTACT or beat == Beat.BURST:
			bounds = AABB(Vector3(-1.02,0,-1.02),Vector3(2.04,1.02,2.04))
		return _finish(labels[beat],bounds)

	# One continuous off-axis exhaust sleeve. It replaces three intersecting
	# solid tails; the entire flight still uses fewer triangles than before.
	func wake() -> ArrayMesh:
		_plume(Vector3(-0.035,0.27,0.01), Vector3(-0.13,-0.10,0.04),
			Vector3(0.54,-0.80,0.18), Vector3(0.09,-1.62,0.22), 0.335,0.30,0.46)
		return _finish("Sheared exhaust sleeve", AABB(Vector3(-0.9,-1.95,-0.9),Vector3(1.8,3.0,1.8)))

	func smoke() -> ArrayMesh:
		_front(true)
		return _finish("Entraining gas envelope",AABB(Vector3(-1.01,0,-1.01),Vector3(2.02,1.01,2.02)))

	# A single corrugated flame head. The toroidal shoulder swells past the
	# narrower lip beneath; its crest arrives at different heights and radii
	# around the face. No individual fingers peel off into eggs at full spread.
	func _front(envelope: bool) -> void:
		const ROWS := 18
		const SIDES := 52
		for j in ROWS+1:
			var phi := PI*j/ROWS
			var radial := sin(phi)
			var height := (1.0-cos(phi))*0.5
			var pole := j == 0 or j == ROWS
			for k in (1 if pole else SIDES):
				var a := TAU*k/SIDES
				var n := Vector3(cos(a)*radial,-cos(phi),-sin(a)*radial)
				var eddy := sin(3.0*a + 4.7*height + 0.9*sin(2.0*a+phi))
				var crest := 0.5 + 0.5*cos(5.0*a - 6.6*height + 1.3*eddy)
				var lip := 0.10*sin(3.0*phi+eddy) + 0.065*cos(6.0*phi+1.5*eddy)
				var width := 0.70 + radial*(0.115*eddy+0.16*crest + lip)
				var v := Vector3(n.x*width,0.028 + height*(0.41+radial*(0.11*eddy+0.16*crest)),n.z*width)
				v.x += height*(0.072+0.024*n.z)
				v.z += height*height*0.092
				# A compact raised heart. Gas, not solid fuel, owns the shoulders.
				if not envelope:
					v *= Vector3(0.54,0.76,0.54)
				points.append(v)
				normals.append(Vector3.ZERO)
				flow.append(Vector2(height,0.5 + radial*(0.22*eddy+0.14*(crest-0.5))))
				mantle.append(Color.WHITE)
		_close_rings(0,ROWS,SIDES)

	# Lathe a pressure cell on a bent spine; two displaced shoulders roll into
	# a narrow waist. End poles are single vertices; there is no open sheet,
	# coincident UV seam, or axis along which an entire lap vanishes.
	func _plume(a: Vector3,b: Vector3,c: Vector3,d: Vector3,width: float,depth: float,
			s: float, jacket := true) -> void:
		const ROWS := 13
		const SIDES := 14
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
			var radius := sin(lat) * (1.14-0.32*u + 0.17*sin(10.8*u+4.4*s))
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
