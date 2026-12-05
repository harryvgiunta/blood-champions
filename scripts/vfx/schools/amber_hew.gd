extends RefCounted
## A hewn shaving, not a projected hit decal. In the authoring block X is
## travel through the cleave, Y is relief in metres, Z is booked radial reach.
const Atelier = preload("res://scripts/vfx/atelier.gd")
const Pose = preload("res://scripts/vfx/weapon_impression.gd")
const RESIN = preload("res://scripts/vfx/schools/amber_hew.gdshader")

# Each station describes the inside and outside of the cut and how high the
# crown stands. The belly scoops back in behind the hanging terminal beard.
const BEARD := [
	Vector4(.04,.77,.78,.012), Vector4(.12,.67,.82,.08),
	Vector4(.25,.65,.88,.14), Vector4(.36,.71,.91,.17),
	Vector4(.50,.69,.945,.18), Vector4(.64,.72,.97,.19),
	Vector4(.74,.77,.98,.20), Vector4(.84,.74,.96,.22),
	Vector4(.92,.57,.90,.18), Vector4(.975,.48,.74,.105),
	Vector4(1.0,.50,.515,.012)]
const INNER_SPLIT := [
	Vector4(.035,.40,.415,.012), Vector4(.085,.38,.58,.064),
	Vector4(.18,.42,.62,.084), Vector4(.30,.43,.59,.095),
	Vector4(.47,.49,.62,.080), Vector4(.56,.52,.58,.062),
	Vector4(.63,.57,.578,.012)]
const OUTER_SPLIT := [
	Vector4(.00,.73,.75,.015), Vector4(.08,.80,.865,.060),
	Vector4(.18,.85,.91,.075), Vector4(.31,.91,.958,.070),
	Vector4(.42,.95,.975,.036), Vector4(.49,.981,.985,.008)]

static func cue(parent: Node3D, rig: Node3D, definition: Dictionary, cue_name: String,
		index: int, forward: Vector3, _aim: Vector3) -> void:
	if cue_name != "arc" or index != 0 or not is_instance_valid(parent) or not is_instance_valid(rig):
		return
	var effect: Dictionary = definition.get("effect", {})
	var radius := float(effect.get("radius", 0.0))
	var sector := deg_to_rad(float(effect.get("arc_degrees", 0.0)))
	if radius <= 0.0 or sector <= 0.0: return
	var at := Pose.blade_frame(rig, forward)
	var wrist := at.basis.transposed() * (at.origin - rig.global_position)
	var tip := at.basis.transposed() * (Pose.blade_tip(rig, forward) - at.origin)
	var edge := wrist + tip * .82
	var half_arc := minf(PI * .49, sector * .5)
	# The right-hand edge anchors the entry into the fan. A wrist already
	# across the torso still has a heel behind it, not a new full windup.
	var sampled := clampf(atan2(edge.x, -edge.z), -half_arc, half_arc)
	var start := clampf(sampled + half_arc * .54, half_arc * .20, half_arc)
	var mat := ShaderMaterial.new()
	mat.shader = RESIN
	mat.set_shader_parameter(&"angles", Vector2(start, -half_arc * .95))
	mat.set_shader_parameter(&"wrist", wrist)
	mat.set_shader_parameter(&"reach", radius)
	mat.set_shader_parameter(&"edge_y", clampf(edge.y, .40, 1.90))
	var mark := Atelier.flash(parent, at, Atelier.mesh(&"amber_hew/hewn_fan", _hewn_fan), mat, .43)
	var span := radius + wrist.length() + .80
	mark.custom_aabb = AABB(-Vector3.ONE * span, Vector3.ONE * span * 2.0)

# RGB carries the face finish (bark, bast, amber, bevel, healed seam or
# pulled resin), bank of the split, and the local block's grain seed.
static func _ink(finish: int, bank: float, seed_value: float) -> Color:
	return Color(float(finish) / 5.0, bank, seed_value)

static func _billet(p: Atelier.Pen, stations: Array, amber: bool, bank: float, lift: float) -> void:
	var prev := PackedVector3Array()
	for i in stations.size():
		var s: Vector4 = stations[i]
		var inner := s.y
		var outer := s.z
		var shoulder := lerpf(inner, outer, .67)
		var y := lift + .052 * sin(s.x * 3.4 + bank * 1.6)
		var ring := PackedVector3Array([
			Vector3(s.x, y - s.w * .19, inner), Vector3(s.x, y + s.w * .41, inner),
			Vector3(s.x, y + s.w * .78, lerpf(inner, outer, .17)),
			Vector3(s.x, y + s.w, shoulder), Vector3(s.x, y + s.w * .92, lerpf(inner, outer, .73)),
			Vector3(s.x, y + s.w * .15, outer), Vector3(s.x, y - s.w * .17, outer),
			Vector3(s.x, y - s.w * .48, lerpf(inner, outer, .44))])
		var seed_value := fposmod(float(i) * .3819 + bank, 1.0)
		if i > 0:
			for j in ring.size():
				var k := (j + 1) % ring.size()
				var finish := 0
				if amber:
					finish = 2 if j in [1,2,6,7] else (3 if j == 4 else (4 if j == 3 else 0))
				else:
					finish = 1 if j in [1,2,4,7] else (4 if j == 3 else 0)
				p.quad(prev[j], prev[k], ring[k], ring[j], _ink(finish, bank, seed_value))
		if i == 0 or i == stations.size() - 1:
			var hub := Vector3(s.x, y, lerpf(inner, outer, .45))
			for j in ring.size():
				var k := (j + 1) % ring.size()
				p.tri(hub, ring[k if i == 0 else j], ring[j if i == 0 else k], _ink(1, bank, seed_value))
		prev = ring

static func _thread(p: Atelier.Pen, a: Vector3, b: Vector3, breadth: float, seed_value: float) -> void:
	# In the shader the bank coefficient varies continuously along the thread:
	# the two roots follow their respective hunks, not a free-floating spark.
	# Sections use UV2 as the material coordinate across the sap bridge.
	var previous := PackedVector3Array()
	for i in 11:
		var t := float(i) / 10.0
		var v := a.lerp(b, t) - Vector3.UP * sin(PI * t) * .045
		var w := breadth * (.44 + .56 * pow(absf(2.0 * t - 1.0), 2.0))
		var section := PackedVector3Array([v + Vector3.LEFT * w, v + Vector3.UP * w * 1.3,
			v + Vector3.RIGHT * w, v + Vector3.DOWN * w])
		if i > 0:
			var mid := t - .05
			for j in 4:
				var k := (j + 1) % 4
				p.quad(previous[j], previous[k], section[k], section[j], _ink(5, 1.0 - mid, seed_value), Vector2(mid, 0.0))
		previous = section

static func _hewn_fan(p: Atelier.Pen) -> void:
	_billet(p, BEARD, true, 0.0, .0)
	_billet(p, INNER_SPLIT, false, 1.0, -.020)
	_billet(p, OUTER_SPLIT, false, .34, .044)
	_thread(p, Vector3(.16,.073,.575), Vector3(.30,.081,.71), .013, .23)
	_thread(p, Vector3(.29,.086,.57), Vector3(.39,.080,.73), .008, .64)
	_thread(p, Vector3(.41,.076,.596), Vector3(.49,.068,.71), .011, .88)
	_thread(p, Vector3(.56,.061,.56), Vector3(.68,.067,.746), .007, .39)
