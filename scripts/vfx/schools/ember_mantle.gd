extends RefCounted
## Ember Ward: a bud of beaten copper opens a short, shingled shoulder cape.
## Geometry is prepared in metres. The open gorget leaves the hands clear.
const Atelier := preload("res://scripts/vfx/atelier.gd")
const ENAMEL := preload("res://scripts/vfx/schools/ember_mantle.gdshader")
const Fit := preload("res://scripts/vfx/schools/sanctum_wards.gd")
enum Beat { GATHER, RELEASE, VEST, WORN, BRACER, REREBRACE }
const PAGES := {Beat.GATHER: &"ember_mantle/bud", Beat.WORN: &"ember_mantle/cape",
	Beat.BRACER: &"ember_mantle/bracer", Beat.REREBRACE: &"ember_mantle/rerebrace"}


static func dress(node: MeshInstance3D, stage: StringName) -> Array[ShaderMaterial]:
	var driven: Array[ShaderMaterial] = []
	var beat: int
	match stage:
		&"gather": beat = Beat.GATHER
		&"release": beat = Beat.RELEASE
		&"vest": beat = Beat.VEST
		_: return driven
	var paint := _material(beat)
	_install(node, beat, paint)
	driven.append(paint)
	return driven


## Three rigid carriers articulate at the actual staff elbow and shoulder.
## All three live UNDER the visibility token, never on a detached cue clock.
static func mantle(node: MeshInstance3D) -> void:
	var carrier := node.get_parent_node_3d()
	var rig := carrier.get_parent_node_3d() if carrier != null else null
	var paint := _material(Beat.WORN)
	var coat := Fit.Worn.new()
	coat.school = "ember_ward"
	# The cape is foot-relative; the page is chest-relative like the other vests.
	coat.chest_offset = Vector3.UP * Fit.CHEST_HEIGHT
	Fit.fit_chest(node, rig, coat)
	coat.position -= coat.basis.y * Fit.CHEST_HEIGHT
	_install(coat, Beat.WORN, paint)
	coat.paint = paint
	coat.watch(rig.get_parent() if rig != null else null, Fit.TAIL["ember_ward"])
	for section in [Beat.BRACER, Beat.REREBRACE]:
		var mount := Fit.joint(node, rig, &"lowerarm_r" if section == Beat.BRACER else &"upperarm_r")
		if mount != null:
			var sleeve := MeshInstance3D.new()
			mount.add_child(sleeve)
			_install(sleeve, section, paint)
	var seat := func() -> void:
		coat.set_awake(node.is_visible_in_tree())
		if coat.has_meta(&"phase"):
			(coat.get_meta(&"phase") as Tween).kill()
			coat.remove_meta(&"phase")
		if node.is_visible_in_tree():
			paint.set_shader_parameter(&"phase", 0.0)
			var clock := coat.create_tween()
			coat.set_meta(&"phase", clock)
			clock.tween_property(paint, "shader_parameter/phase", 1.0, 1.08)
	node.visibility_changed.connect(seat)
	if node.is_node_ready(): seat.call()
	else: node.ready.connect(seat, CONNECT_ONE_SHOT)


static func _material(beat: int) -> ShaderMaterial:
	var paint := ShaderMaterial.new()
	paint.shader = ENAMEL
	paint.set_shader_parameter("beat", beat)
	return paint


static func _install(node: MeshInstance3D, beat: int, paint: ShaderMaterial) -> void:
	var shape := Beat.GATHER if beat in [Beat.RELEASE, Beat.VEST] else beat
	node.mesh = Atelier.mesh(PAGES[shape])
	node.material_override = paint
	if beat == Beat.VEST:
		# Release carries only the spent bud, not a second following garment.
		node.custom_aabb = AABB(Vector3(-2.2, 0.3, -2.2), Vector3(4.4, 3.0, 4.4))
	elif shape == Beat.WORN:
		node.extra_cull_margin = 0.055 # Hinging primaries; no emitter outside the hem.
	elif shape in [Beat.BRACER, Beat.REREBRACE]:
		node.extra_cull_margin = 0.035
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func _build(shape: int) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	if shape in [Beat.BRACER, Beat.REREBRACE]:
		_sleeve(surface, 0, shape == Beat.REREBRACE)
	elif shape == Beat.GATHER:
		_bud(surface, 0)
	else:
		_cape(surface, 0)
	surface.generate_normals()
	var plated := surface.commit()
	if shape == Beat.GATHER:
		plated.custom_aabb = AABB(Vector3(-0.38, -0.25, -0.38), Vector3(0.76, 0.70, 0.76))
	return plated


static func _bud(surface: SurfaceTool, base: int) -> int:
	# A hollow seed-case, cupped in two interlocking whorls. Its scales turn
	# inward at the nose instead of streaming away from the staff as pennants.
	for tier in 2:
		var count := 6 if tier == 0 else 4
		for i in count:
			var theta := TAU*(i+0.36*tier)/count
			var n := Vector3(cos(theta), 0, sin(theta))
			var sweep := Vector3(-n.z, 0, n.x)*0.036
			var a := n*(0.034-0.012*tier) + Vector3.UP*(-0.09+0.061*tier)
			var b := a+n*0.165+Vector3.UP*0.026
			var c := n*(0.163-0.055*tier)+Vector3.UP*(0.17+0.035*tier)+sweep
			var d := n*(0.063-0.043*tier)+Vector3.UP*(0.215+0.044*tier)+sweep
			base = _scale(surface, base, a, b, c, d, n, 0.079-0.02*tier,
					Vector2(float(i)/count, fposmod(i*0.618+tier*0.29, 1.0)), 0.5)
	return base


static func _cape(surface: SurfaceTool, base: int) -> int:
	# +Z is the ranger's back. Three staggered courses: short rolled collar,
	# broad shoulder covers, heavier central primaries reaching the lower ribs.
	const SWEEPS := [2.20, 1.98, 1.38]
	for tier in 3:
		var count := 9-tier
		for i in count:
			var f := float(i)/(count-1)
			var phi := lerpf(-float(SWEEPS[tier]), float(SWEEPS[tier]), f)
			var n := Vector3(sin(phi), 0, cos(phi))
			var back := maxf(n.z, 0.0)
			var seed := fposmod(i*0.618034+tier*0.382+0.17, 1.0)
			var a := Vector3(n.x*(0.155+0.087*tier), 1.565-0.124*tier,
					n.z*(0.122+0.076*tier)+0.018)
			var b := a+n*(0.094-0.033*tier)+Vector3.UP*(0.05-0.045*tier)
			var c := Vector3(n.x*(0.417-0.014*tier), a.y-0.09, n.z*(0.308+0.012*tier)+0.038)
			# Stagger and fan the primaries away from the middle feather. Seen
			# from the shoulder, the hem reads as points rather than a solid bib.
			var fan := sin(phi) * (0.026 + 0.018*tier)
			var d := Vector3(n.x*(0.397-0.044*tier)+fan, a.y-0.149-0.13*back-0.036*tier-0.038*seed,
					n.z*(0.292-0.012*tier)+0.034+back*0.024)
			base = _scale(surface, base, a, b, c, d, n, 0.115-0.005*tier+0.006*seed,
					Vector2((phi/2.48+1.0)*0.5, seed), 0.0, tier*0.5)
	return base


## The staff is in hand_r. +Y on each imported arm bone points distally:
## 240 mm from elbow to wrist, 251 mm from shoulder to elbow. The lames
## cant back towards the elbow, leaving the palm and inner joint uncovered.
static func _sleeve(surface: SurfaceTool, base: int, upper: bool) -> int:
	for row in 3:
		var station := row / 2.0
		for flank in 3:
			var seed := fposmod(0.19 + row * 0.618 + flank * 0.382, 1.0)
			var angle := 1.57 + (flank - 1) * 1.22 + 0.16 * sin(1.5 * row)
			var n := Vector3(sin(angle), 0.0, cos(angle))
			var radius := (0.073 if upper else 0.051) + 0.019 * station
			var root := n * radius + Vector3.UP * (0.229 - 0.079 * row)
			var b := root + n * 0.014 + Vector3.DOWN * 0.018
			var c := root + n * 0.020 + Vector3.DOWN * 0.046
			var tip := root + n * 0.011 + Vector3.DOWN * (0.082 + 0.013 * seed)
			var path := (0.26 if upper else 0.0) + station * 0.24
			base = _scale(surface, base, root, b, c, tip, n, radius * 0.75,
				Vector2(path, seed), 0.75, (angle + PI) / TAU)
	return base


## Closed asymmetric die-struck scale. Each section has a domed exterior,
## rolled edge and flatter reverse. The broad hammer depressions are in the
## mesh so the highlight turns with the fitted plate, without a bump lookup.
static func _scale(surface: SurfaceTool, base: int, a: Vector3, b: Vector3, c: Vector3,
		d: Vector3, facing: Vector3, breadth: float, stamp: Vector2, kind: float, course := 0.0) -> int:
	var rows := 4 if kind == 0.75 else 7
	var ring := 8 if kind == 0.75 else 10
	var code := Color(kind, 0.0, course)
	# Keep the transverse axis continuous as the crown folds over the shoulder.
	var rail := Vector3(-facing.z, 0, facing.x) * (-1.0 if kind == 0.5 else 1.0)
	for row in rows+1:
		var u := float(row)/rows
		var q := a.bezier_interpolate(b, c, d, u)
		var along := a.bezier_derivative(b, c, d, u).normalized()
		var across := rail.slide(along).normalized()
		var crown := across.cross(along)
		var bell := sin(PI*pow(u, 0.78))
		var w := breadth*(0.045+0.95*bell+0.28*(1.0-u))
		for k in ring:
			var theta := TAU*k/ring
			var v := cos(theta)
			var face := sin(theta)
			var shoulder := w*v*(1.0+0.11*v*(u-0.28))
			var depth := breadth*(0.027+0.093*(1.0-u)+0.35*bell)*face
			if face > 0.0:
				var dent := Vector2((u-0.40)*5.2, (v+0.36-0.18*stamp.y)*2.3)
				var dish := Vector2((u-0.68)*6.4, (v-0.38)*2.9)
				depth += w*face*(0.16*pow(1.0-absf(v), 2.0)-0.22*exp(-dent.length_squared())-0.21*exp(-dish.length_squared()))
			else:
				depth *= 0.39
			code.g = maxf(face, 0.0)
			_vertex(surface, q+across*shoulder+crown*depth, Vector2(u, v*0.5+0.5), stamp, code)
	# Emit topology after the full rings exist, including the wrapped neighbour.
	for row in rows:
		for k in ring:
			var j := base+row*ring+k
			var next := base+row*ring+(k+1)%ring
			_tri(surface, j, next, j+ring)
			_tri(surface, next, next+ring, j+ring)
	var tip := base+(rows+1)*ring
	code.g = 0.0
	_vertex(surface, a, Vector2(0, 0.5), stamp, code)
	_vertex(surface, d, Vector2(1, 0.5), stamp, code)
	for k in ring:
		var j := (k+1)%ring
		_tri(surface, tip, base+j, base+k)
		_tri(surface, tip+1, base+rows*ring+k, base+rows*ring+j)
	return tip+2


static func _vertex(surface: SurfaceTool, pos: Vector3, uv: Vector2, stamp: Vector2, code: Color) -> void:
	surface.set_uv(uv)
	surface.set_uv2(stamp)
	surface.set_color(code)
	surface.add_vertex(pos)


static func _tri(surface: SurfaceTool, a: int, b: int, c: int) -> void:
	surface.add_index(a)
	surface.add_index(b)
	surface.add_index(c)
