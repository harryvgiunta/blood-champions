extends RefCounted
## A sector of a surveyor's instrument. The steel itself is the pivot of
## the moving index; nothing is flattened onto the ground below the cut.
const Atelier := preload("res://scripts/vfx/atelier.gd")
const Impression := preload("res://scripts/vfx/weapon_impression.gd")
const BRONZE := preload("res://scripts/vfx/schools/meridian_fall.gdshader")
enum Part { LIMB, INNER_RAIL, GRADUATION, GNOMON, INNER_JAW, OUTER_JAW }

static func cue(parent: Node3D, rig: Node3D, definition: Dictionary, cue_name: String,
		index: int, forward: Vector3, _aim: Vector3) -> void:
	if cue_name != "arc" or index != 0 or definition.get("id") != "meridian_fall":
		return
	var effect: Dictionary = definition["effect"]
	var blade := Impression.blade_frame(rig, forward)
	var tip := Impression.blade_tip(rig, forward)
	var axle := blade.origin.lerp(tip, 0.26)
	var blade_vector := blade.basis.transposed() * (tip - blade.origin)
	var half_angle := deg_to_rad(0.5 * float(effect["arc_degrees"]))
	# Bank across the shoulder on the performed blade's side. For a perfectly
	# vertical overhead, the side of the grip resolves the otherwise unsigned plane.
	var across := blade_vector.x
	if absf(across) < 0.08:
		across = (blade.basis.transposed() * (blade.origin - rig.global_position)).x
	var bearing := minf(0.86, half_angle * 0.82) * (-1.0 if across < 0.0 else 1.0)
	var horizontal := blade.basis * Vector3(sin(bearing), 0.0, -cos(bearing))
	var frame := Transform3D(Basis(horizontal, Vector3.UP, horizontal.cross(Vector3.UP)), axle)
	var reach := float(effect["radius"])
	# Intersect this oblique, upright dial plane with the paid horizontal
	# reach. Its footprint starts on the posed blade, not the actor's feet.
	var offset := (axle - rig.global_position).slide(Vector3.UP)
	var along := horizontal.dot(offset)
	var run := sqrt(maxf(0.0, reach * reach - offset.length_squared() + along * along)) - along
	var paint := ShaderMaterial.new()
	paint.shader = BRONZE
	paint.set_shader_parameter(&"span", clampf(run * 0.95, 0.35, reach))
	paint.set_shader_parameter(&"rise", clampf(tip.distance_to(blade.origin) * 0.90, 0.87, 1.46))
	paint.set_shader_parameter(&"clearance", maxf(0.05, axle.y - rig.global_position.y - 0.12))
	var dial := Atelier.flash(parent, frame, Atelier.mesh(&"meridian_fall/sector", _instrument), paint, 0.46)
	dial.extra_cull_margin = reach + 1.5

## Angular station (X), radius as fraction of the limb (Y), relief in metres
## (Z). Chamfer the edges in geometry: a glint still has a silhouette side-on.
static func _band(pen: Atelier.Pen, part: int, start: float, finish: float, inner: float,
		outer: float, bed: float, thickness: float, cuts: int) -> void:
	var rings: Array[PackedVector3Array] = []
	var bevel := (outer - inner) * 0.16
	for i in cuts + 1:
		var t := lerpf(start, finish, float(i) / cuts)
		rings.append(PackedVector3Array([
			Vector3(t, inner, bed - thickness * 0.34), Vector3(t, inner + bevel, bed - thickness),
			Vector3(t, outer - bevel, bed - thickness), Vector3(t, outer, bed - thickness * 0.34),
			Vector3(t, outer, bed + thickness * 0.34), Vector3(t, outer - bevel, bed + thickness),
			Vector3(t, inner + bevel, bed + thickness), Vector3(t, inner, bed + thickness * 0.34)]))
	pen.loft(rings, Color.WHITE, Vector2(float(part), 0.0))

static func _instrument(pen: Atelier.Pen) -> void:
	_band(pen, Part.LIMB, 0.0, 1.0, 0.84, 1.0, 0.0, 0.039, 52)
	# The inner fillet is interrupted. Long compass marks actually bridge the
	# open slots, while the minor divisions stop just below the main limb.
	_band(pen, Part.INNER_RAIL, 0.07, 0.41, 0.67, 0.71, 0.0, 0.022, 20)
	_band(pen, Part.INNER_RAIL, 0.48, 0.91, 0.67, 0.71, 0.0, 0.022, 24)
	for i in 19:
		var t := 0.04 + 0.05 * i
		var major := i % 3 == 0
		var width := 0.006 if major else 0.0033
		_band(pen, Part.GRADUATION, t-width, t+width, 0.65 if major else 0.79, 0.90, 0.0, 0.046, 1)
	# A diamond-section pointer. Its wide brass heel stays seated on the axle;
	# the tip runs between the graduated fillet and the mouth of the jaws.
	var needle: Array[PackedVector3Array] = []
	for section: Vector3 in [Vector3(0.008,0.043,0.049), Vector3(0.24,0.060,0.064),
			Vector3(0.69,0.022,0.035), Vector3(0.865,0.002,0.004)]:
		var r := section.x
		var w := section.y
		var d := section.z
		needle.append(PackedVector3Array([Vector3(-w,r,0.0), Vector3(0.0,r,-d),
			Vector3(w,r,0.0), Vector3(0.0,r,d)]))
	pen.loft(needle, Color.WHITE, Vector2(float(Part.GNOMON), 0.0))
	_band(pen, Part.INNER_JAW, -0.045, 0.006, 0.83, 0.924, 0.0, 0.055, 4)
	_band(pen, Part.OUTER_JAW, -0.045, 0.006, 0.925, 1.016, 0.0, 0.055, 4)
