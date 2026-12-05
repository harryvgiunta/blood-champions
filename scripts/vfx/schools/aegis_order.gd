extends RefCounted
## Shield pressure is struck from the displayed board, not the camera or the
## passive blocker. Only the first beat of Charge rides the moving equipment.
const Atelier = preload("res://scripts/vfx/atelier.gd")
const Foundry = preload("res://scripts/vfx/schools/aegis_order.gdshader")
enum Stroke { PISTON, FRACTURE, BOW, BREAKER, FAULT, VAULT }

# Alpha is a material class, not coverage (earth / enamel / steel / bronze).
const LOAM := Color(0.38, 0.265, 0.175, 0.0)
const SAND := Color(0.63, 0.49, 0.33, 0.0)
const ENAMEL := Color(0.225, 0.47, 0.49, 0.33)
const STEEL := Color(0.45, 0.53, 0.57, 0.66)
const BRONZE := Color(0.71, 0.44, 0.23, 1.0)
const SHEAR := Color(0.90, 0.64, 0.37, 1.0)

static func cue(parent: Node3D, rig: Node3D, definition: Dictionary, cue_name: String,
		index: int, forward: Vector3, _aim: Vector3) -> void:
	var id := str(definition.get("signature", definition.id))
	if cue_name != ("ring" if id == "shield_slam" else "arc"):
		return
	if index != 0 and not (id == "shield_charge" and index == 1):
		return
	var heading := Vector3(forward.x, 0.0, forward.z).normalized()
	if heading.is_zero_approx(): heading = Vector3.FORWARD
	var facing := Basis.looking_at(heading, Vector3.UP)
	var board := rig.get_node_or_null(^"Shield") as Node3D
	var carrier := rig
	var radius := 0.36
	var face := Transform3D(facing, rig.global_position + facing * Vector3(-0.32, 1.10, -0.43))
	if board != null and board.is_visible_in_tree():
		# A SignPose has only the already sampled transform and radius. The
		# live board has a separately pose-fitted visual, including its grip offset.
		var visual := board.get_node_or_null(^"Visual") as Node3D
		carrier = visual if visual != null else board
		face = carrier.global_transform.orthonormalized()
		if board.has_method(&"radius"): radius = float(board.call(&"radius"))
	face.origin -= face.basis.z * (0.037 * radius / 0.36)
	var fit := lerpf(1.0, radius / 0.36, 0.45)
	var at := Transform3D(face.basis.scaled_local(Vector3.ONE * fit), face.origin)
	match id:
		"shield_shove":
			_flash(parent, at, &"aegis/piston", _piston, Stroke.PISTON, 0.34)
		"shield_bash":
			_flash(parent, at, &"aegis/split_boss", _split_boss, Stroke.FRACTURE, 0.42)
		"shield_charge":
			# The prow follows the board through actual travel, never extrudes
			# behind it. The second receipt sheds it into the world, even on a stop.
			var running := index == 0
			_flash(carrier if running else parent, at, &"aegis/bow_wave", _bow_wave,
				Stroke.BOW if running else Stroke.BREAKER, 0.24 if running else 0.30)
		"shield_slam":
			var ground := _ground(rig, heading)
			# The lowest point on the actual striking rim, projected onto the
			# known support plane. No probing for terrain or a victim.
			var up := ground.basis.y
			var downhill := (-up).slide(face.basis.z).normalized()
			var rim := face.origin + downhill * radius
			ground.origin = rim - up * (rim - ground.origin).dot(up)
			var effect: Dictionary = definition.get("effect", {})
			ground.basis = ground.basis.scaled_local(Vector3.ONE * float(effect.get("radius", 2.9)))
			_flash(parent, ground, &"aegis/heaving_fault", _heaving_fault, Stroke.FAULT, 0.65)
		"rebuke":
			var upper := Vector3.UP.slide(face.basis.z).normalized()
			at.origin += upper * radius * 0.80
			# Pitch/roll of the rim sets the birth point; gravity defines the vault.
			at.basis = facing.scaled_local(Vector3.ONE * fit)
			_flash(parent, at, &"aegis/vault", _vault, Stroke.VAULT, 0.43)

static func _ground(rig: Node3D, heading: Vector3) -> Transform3D:
	var normal := Vector3.UP
	if rig.has_meta(&"sign_floor_up"):
		normal = rig.get_meta(&"sign_floor_up", Vector3.UP)
	else:
		var walker := rig.get_parent() as CharacterBody3D
		if walker != null and walker.is_on_floor(): normal = walker.get_floor_normal()
	var up := normal.normalized() if normal.is_finite() and normal.y > 0.5 else Vector3.UP
	return Transform3D(Basis.looking_at(heading.slide(up).normalized(), up), rig.global_position)

static func _flash(host: Node3D, at: Transform3D, key: StringName, draw: Callable, stroke: Stroke, seconds: float) -> void:
	var material := ShaderMaterial.new()
	material.shader = Foundry
	material.set_shader_parameter(&"stroke", stroke)
	var mark := Atelier.flash(host, at, Atelier.mesh(key, draw), material, seconds)
	mark.extra_cull_margin = 1.5

# A short ram with a worn steel skirt and a glazed, bread-loaf-shaped pressure
# face. The rear die is small enough to see where it meets the board's boss.
static func _piston(p: Atelier.Pen) -> void:
	_ram_die(p, PackedVector3Array([Vector3(0.18,0.13,0.015), Vector3(0.28,0.18,-0.045),
		Vector3(0.31,0.165,-0.15), Vector3(0.46,0.20,-0.195), Vector3(0.48,0.19,-0.235)]), STEEL)
	_ram_die(p, PackedVector3Array([Vector3(0.44,0.177,-0.194), Vector3(0.60,0.222,-0.22),
		Vector3(0.66,0.238,-0.275), Vector3(0.645,0.231,-0.31), Vector3(0.51,0.205,-0.388),
		Vector3(0.32,0.145,-0.43), Vector3(0.11,0.062,-0.448)]), ENAMEL)

static func _ram_die(p: Atelier.Pen, profile: PackedVector3Array, ink: Color) -> void:
	var rings: Array[PackedVector3Array] = []
	for section in profile:
		var ring := PackedVector3Array()
		for i in 24:
			var axis := Vector2.from_angle(TAU*i/24.0)
			var x := signf(axis.x) * pow(absf(axis.x), 0.72)
			var y := signf(axis.y) * pow(absf(axis.y), 0.86)
			ring.append(Vector3(x*section.x, y*section.y - 0.055*x*x, section.z + 0.09*x*x))
		rings.append(ring)
	p.loft(rings, ink)

# An irregular five-part bell. Each radial section runs down the hammered
# exterior, around the lip and back UP the hollow; gaps expose the shear faces.
static func _split_boss(p: Atelier.Pen) -> void:
	var seams := PackedFloat32Array([-0.28, 0.72, 2.17, 3.19, 4.73, TAU-0.28])
	for i in 5:
		var rings: Array[PackedVector3Array] = []
		var beat := Vector2(0.018*float((i*3)%5), (seams[i]+seams[i+1])*0.5/TAU)
		for k in 7:
			var a := lerpf(seams[i]+0.014, seams[i+1]-0.014, k/6.0)
			var ring := PackedVector3Array()
			for side in 2:
				for j in 9:
					var u := j/8.0 if side == 0 else (8-j)/8.0
					var angle := a + 0.15*sin(5.0*u + 2.0*a) + 0.09*(1.0-absf(2.0*u-1.0))
					var latitude := lerpf(0.07, 1.62, u)
					var thick := 1.0 if side == 0 else 0.79
					var r := thick * sin(latitude) * (1.0+0.038*cos(3.0*angle))
					ring.append(Vector3(0.59*r*cos(angle), 0.50*r*sin(angle),
						-0.11 - thick*0.45*cos(latitude) + 0.014*cos(4.0*angle)*u))
			rings.append(ring)
		p.loft(rings, BRONZE, beat, false)
		# A fan through this bent cross section would bridge empty space.
		for end in 2:
			var cut := rings[0 if end == 0 else rings.size()-1]
			for j in 8:
				if end == 0: p.quad(cut[j], cut[j+1], cut[16-j], cut[17-j], SHEAR, beat)
				else: p.quad(cut[j], cut[17-j], cut[16-j], cut[j+1], SHEAR, beat)

# A plunging bow in plan. The flutes are folds of one continuous skin (even
# on the return side), not bars glued to a flat wall. Section coordinates: Y,Z.
static func _bow_wave(p: Atelier.Pen) -> void:
	var section := PackedVector2Array([Vector2(-0.26,0.10), Vector2(-0.25,0.025),
		Vector2(-0.19,-0.105), Vector2(-0.15,-0.12), Vector2(-0.095,-0.08),
		Vector2(-0.035,-0.205), Vector2(0.01,-0.22), Vector2(0.055,-0.155),
		Vector2(0.145,-0.256), Vector2(0.193,-0.246), Vector2(0.215,-0.175),
		Vector2(0.176,-0.067), Vector2(0.088,-0.01), Vector2(0.04,-0.05),
		Vector2(-0.043,0.058), Vector2(-0.108,0.018), Vector2(-0.201,0.135)])
	var rings: Array[PackedVector3Array] = []
	for i in 31:
		var u := i/15.0-1.0
		var w := absf(u)
		var size := (0.09 + 0.91*pow(1.0-w*w, 0.62)) * (1.0+0.16*cos(PI*w*2.0))
		var ring := PackedVector3Array()
		for yz in section:
			ring.append(Vector3(1.06*u, -0.12 + 0.17*w*w + size*yz.x,
				-0.61 + 0.62*pow(w,1.48) + size*yz.y))
		rings.append(ring)
	p.loft(rings, STEEL)
	# A low keel joins the folded waterline to the boss (visible in profile).
	var keel: Array[PackedVector3Array] = []
	for xyz: Vector3 in [Vector3(0.095,0.085,0.005), Vector3(0.16,0.12,-0.16),
		Vector3(0.21,0.14,-0.42), Vector3(0.22,0.10,-0.65)]:
		keel.append(PackedVector3Array([Vector3(0,xyz.y-0.07,xyz.z),
			Vector3(xyz.x,0.025-0.07,xyz.z),Vector3(xyz.x*0.68,-xyz.y-0.07,xyz.z),
			Vector3(0,-xyz.y*1.55-0.07,xyz.z),Vector3(-xyz.x*0.68,-xyz.y-0.07,xyz.z),
			Vector3(-xyz.x,0.025-0.07,xyz.z)]))
	p.loft(keel, ENAMEL)

# Clipped interlocking ground plates. Irregular outer boundary, sheared bed of
# sand below each exposed slab, fewer metal sills than actual earth sections.
static func _heaving_fault(p: Atelier.Pen) -> void:
	var edge := PackedVector2Array([Vector2(-0.93,-0.11),Vector2(-0.62,-0.54),
		Vector2(-0.16,-0.87),Vector2(0.47,-0.76),Vector2(0.86,-0.43),Vector2(0.91,0.13),
		Vector2(0.56,0.57),Vector2(0.08,0.72),Vector2(-0.48,0.66),Vector2(-0.81,0.35)])
	var seeds := PackedVector2Array([Vector2(-0.69,-0.17),Vector2(-0.47,-0.48),Vector2(-0.12,-0.63),
		Vector2(0.23,-0.59),Vector2(0.62,-0.45),Vector2(-0.36,-0.17),Vector2(0.02,-0.24),
		Vector2(0.40,-0.22),Vector2(0.70,-0.06),Vector2(-0.65,0.20),Vector2(-0.24,0.12),
		Vector2(0.12,0.055),Vector2(0.52,0.22),Vector2(-0.38,0.47),Vector2(0.04,0.47),Vector2(0.36,0.50)])
	for i in seeds.size():
		var c := seeds[i]
		var cell := edge
		for other in seeds:
			if other == c: continue
			var n := (other-c).normalized()
			cell = _keep_half(cell, (other+c)*0.5, n)
		var tilt := Vector2(0.18*cos(i*2.1), 0.19*sin(i*1.3))
		var h := 0.10 + 0.06*cos(i*3.7)
		var rock: Array[PackedVector3Array] = []
		for profile: Vector2 in [Vector2(0.86,-0.075),Vector2(1.015,0.01),Vector2(0.97,h*0.67),Vector2(0.86,h)]:
			rock.append(_bed_section(cell, c, profile.x, profile.y, tilt))
		p.loft(rock, LOAM.lerp(SAND, 0.25+0.53*float(i%7)/7.0), c)
		if i in [1,5,7,11,14]:
			var sill: Array[PackedVector3Array] = []
			sill.append(_bed_section(cell,c,0.90,h*0.80,tilt))
			sill.append(_bed_section(cell,c,0.88,h+0.013,tilt))
			sill.append(_bed_section(cell,c,0.76,h+0.023,tilt))
			p.loft(sill, BRONZE if i == 5 else STEEL, c)

static func _keep_half(poly: PackedVector2Array, point: Vector2, normal: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i+1)%poly.size()]
		var da := (a-point).dot(normal)
		var db := (b-point).dot(normal)
		if da <= 0.0: out.append(a)
		if (da < 0.0 and db > 0.0) or (da > 0.0 and db < 0.0): out.append(a.lerp(b, da/(da-db)))
	return out

static func _bed_section(cell: PackedVector2Array, c: Vector2, size: float, y: float, tilt: Vector2) -> PackedVector3Array:
	var section := PackedVector3Array()
	for point in cell:
		var q := c.lerp(point, size)
		section.append(Vector3(q.x, y + (q-c).dot(tilt), q.y))
	return section

# A lifted vault, like the underside of a greave struck inside-out. The
# abutments drop away on either side of an open space above the striking rim.
static func _vault(p: Atelier.Pen) -> void:
	var cross_section := PackedVector2Array([Vector2(-0.23,0.11),Vector2(-0.285,0.06),
		Vector2(-0.26,-0.06),Vector2(-0.12,-0.10),Vector2(0.045,-0.225),
		Vector2(0.105,-0.38),Vector2(0.16,-0.42),Vector2(0.20,-0.35),
		Vector2(0.18,-0.18),Vector2(0.093,-0.02),Vector2(-0.035,0.085)])
	var rings: Array[PackedVector3Array] = []
	for i in 29:
		var theta := lerpf(-1.68, 1.68, i/28.0)
		var crown := maxf(0.0,cos(theta))
		var section := PackedVector3Array()
		var thick := 0.32 + 0.68*pow(maxf(0.0, sin(PI*i/28.0)), 0.55)
		for yz in cross_section:
			section.append(Vector3((0.84+0.35*yz.x*thick)*sin(theta),
				-0.45 + 0.79*cos(theta) + yz.x*thick, -0.08 - 0.27*crown + yz.y*thick))
		rings.append(section)
	p.loft(rings, ENAMEL)
