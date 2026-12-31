extends RefCounted
## The Hollow's four rites use the Blender library on host and guest alike.
## Local +Y remains the shared beam/contact contract; damage owns its clock.
const Fx = preload("res://scripts/vfx/mesh_vfx.gd")
const Stock = preload("res://scripts/vfx/mesh_vfx_materials.gd")
const Palette = preload("res://scripts/vfx/vfx_palette.gd")
const Ribbon = preload("res://scripts/vfx/flight_ribbon.gd")
const IDS := {"projectile": "fireball", "cone": "hellfire_breath", "hazard": "ember_rain", "beam": "fire_ray"}

class MissileWake extends Node3D:
	var trail: Ribbon.Streak
	var age := 0.0

	func _process(delta: float) -> void:
		age += delta
		trail.sample(global_position, age)

static func _flat(direction: Vector3) -> Basis:
	var d := Vector3(direction.x, 0, direction.z)
	return Basis.looking_at(d.normalized(), Vector3.UP) if d.length_squared() > 0.000001 else Basis.IDENTITY

static func missile(parent: Node3D, velocity: Vector3) -> void:
	var colour := Palette.colour("fireball")
	var core := Fx.flight(parent, colour)
	if not velocity.is_zero_approx():
		core.global_basis = Basis.looking_at(velocity.normalized(), Vector3.RIGHT if absf(velocity.normalized().y) > 0.99 else Vector3.UP).scaled_local(Vector3.ONE * 0.65)
	var wake := MissileWake.new()
	parent.add_child(wake)
	wake.trail = Ribbon.Streak.new()
	wake.trail.install(Stock.mesh("trail_tube"), Stock.material(colour, Stock.TRAIL))
	wake.add_child(wake.trail)
	wake.trail.open(colour, colour, Ribbon.Style.SPELL, 0, "fireball")
	Fx.cast(parent, parent.global_position, velocity, colour)

## The carrier is [0,1] along +Y. Its sole writer is FireRay's solved line.
static func ray(parent: Node3D) -> MeshInstance3D:
	var carrier := MeshInstance3D.new()
	carrier.name = "InfernalBeam"
	parent.add_child(carrier)
	var colour := Palette.colour("fire_ray")
	var ink := Stock.material(colour)
	ink.set_shader_parameter(&"displacement_axes", Vector3(1, 1, 0))
	var core := Stock.node(carrier, "spiral_bolt", ink, "BeamCore")
	core.position.y = 0.5
	core.rotation.x = PI * 0.5
	core.scale = Vector3(0.85, 0.85, 1.0)
	Fx.line(carrier, carrier.global_position, carrier.to_global(Vector3.UP), colour, 0.12)
	var muzzle := Fx.cast(carrier, carrier.global_position, Vector3.UP, colour)
	muzzle.scale = Vector3(0.28, 0.28, 0.04)
	var stream := Fx.particles(carrier, "diamond_ember", colour, {"amount": 18,
		"life": 0.45, "size": 0.06, "speed": 0.06, "direction": Vector3.UP,
		"box": Vector3(0.18, 0.46, 0.18), "local": true, "gravity": Vector3.ZERO, "one_shot": false})
	stream.position.y = 0.5
	carrier.visible = false
	return carrier

static func ray_contact(parent: Node3D) -> MeshInstance3D:
	var colour := Palette.colour("fire_ray")
	var weld := Stock.node(parent, "warped_torus", Stock.material(colour), "BeamContact")
	weld.scale = Vector3.ONE * 0.42
	Fx.impact(weld, weld.global_position, colour, 0.65)
	Fx.particles(weld, "elongated_streak", colour, {"amount": 14, "life": 0.35,
		"size": 0.3, "speed": 2.0, "spread": 75.0, "local": true, "one_shot": false})
	return weld

## One world-only clip keeps the warning off the safe side of cover. A late
## network receipt may create this outside a physics callback.
class BeamStencil extends MeshInstance3D:
	var socket: Vector3
	var endpoint: Vector3
	var floor_y: float
	var half_width: float

	func _physics_process(_delta: float) -> void:
		set_physics_process(false)
		var query := PhysicsRayQueryParameters3D.create(socket, endpoint, 1)
		query.hit_from_inside = true
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		var stop: Vector3 = hit.get("position", endpoint)
		var along := Vector3(stop.x - socket.x, 0.0, stop.z - socket.z)
		var half_length := along.length() * 0.5
		if half_length < 0.001: return
		global_transform = Transform3D(Basis.looking_at(along.normalized(), Vector3.UP).scaled_local(Vector3(half_width, 0.3, half_length)),
			Vector3(socket.x, floor_y + 0.055, socket.z) + along * 0.5)
		visible = true

static func tell(root: Node3D, row: Dictionary, seconds: float, feet: Vector3, forward: Vector3, target: Vector3, age: float = 0.0) -> void:
	var shape := str(row.get("shape", "projectile"))
	var id: String = IDS[shape]
	var colour := Palette.colour(id)
	Fx.charge(root, root.global_position, colour, seconds)
	var radius := float(row.get("radius", 1.0))
	var warning: MeshInstance3D
	if shape == "beam" and feet.is_finite() and target.is_finite() and not target.is_equal_approx(root.global_position):
		var guide := BeamStencil.new()
		guide.name = "VfxDecal"
		guide.mesh = Stock.mesh("tapered_ring")
		guide.material_override = Stock.material(colour, Stock.RING)
		(guide.material_override as ShaderMaterial).set_shader_parameter(&"inner_radius", 0.90)
		guide.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		guide.socket = root.global_position
		guide.endpoint = guide.socket + guide.socket.direction_to(target) * float(row.range)
		guide.floor_y = feet.y
		guide.half_width = radius + 0.5
		guide.visible = false
		root.add_child(guide)
		Fx.particles(guide, "diamond_ember", colour, {"amount": 12, "life": 0.6,
			"radius": 0.9, "size": 0.045, "speed": 1.0, "local": true, "one_shot": false})
		warning = guide
	elif shape == "cone" and feet.is_finite():
		warning = Stock.node(root, "tapered_ring", Stock.material(colour, Stock.RING), "VfxDecal")
		(warning.material_override as ShaderMaterial).set_shader_parameter(&"inner_radius", 0.90)
		warning.global_transform = Transform3D(_flat(forward).scaled_local(Vector3(radius, 0.3, radius)), feet + Vector3.UP * 0.055)
		var arc := deg_to_rad(float(row.get("arc_degrees", 50.0))) * 0.5
		(warning.material_override as ShaderMaterial).set_shader_parameter(&"sector_half", arc)
		for side: float in [-1.0, 1.0]:
			var end := feet + _flat(forward) * Vector3(sin(arc * side), 0, -cos(arc)) * radius
			Fx.line(root, feet + Vector3.UP * 0.06, end + Vector3.UP * 0.06, colour, 0.055)
	elif target.is_finite():
		warning = Fx.ground(root, Transform3D(Basis.IDENTITY, target + Vector3.UP * 0.055), radius, colour, seconds)
		warning.name = "VfxDecal"
	if warning != null and not warning is Fx.Boundary:
		var paint := warning.material_override as ShaderMaterial
		var pulse := warning.create_tween()
		pulse.tween_property(paint, "shader_parameter/charge_progress", 1.0, seconds).from(0.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		pulse.custom_step(age)
	Fx.expire(root, seconds)
	Fx.seek(root, age)

static func patch(root: Node3D, radius: float, age: float = 0.0) -> Array[ShaderMaterial]:
	var colour := Palette.colour("ember_rain")
	Fx.impact(root, root.global_position, colour, radius, Vector3.UP, true)
	var boundary := Fx.ground(root, Transform3D(Basis.IDENTITY, root.global_position + Vector3.UP * 0.055), radius, colour)
	var core := Fx.flight(root, colour, "impact_dome")
	core.name = "BurningVolume"
	core.scale = Vector3(radius * 0.85, 0.55, radius * 0.85)
	var rain := Fx.particles(root, "energy_spike", colour, {"amount": 30, "life": 0.65,
		"size": 0.32, "speed": 3.8, "direction": Vector3.DOWN, "spread": 5.0,
		"box": Vector3(radius * 0.60, 0.01, radius * 0.60), "local": true, "one_shot": false})
	rain.position.y = 2.2
	var embers := Fx.particles(root, "fractured_orb", colour, {"amount": 8,
		"life": 0.95, "size": 0.35, "speed": 0.5, "radius": radius * 0.6, "local": true, "one_shot": false})
	var paints: Array[ShaderMaterial] = [boundary.material_override as ShaderMaterial, core.material_override as ShaderMaterial]
	# Only these instance paints erode; the shared particle stock stays immutable.
	for p: GPUParticles3D in [rain, embers, boundary.motes] + core.find_children("*", "GPUParticles3D", true, false):
		if p.material_override != null:
			p.material_override = p.material_override.duplicate()
			paints.append(p.material_override as ShaderMaterial)
	Fx.seek(root, age)
	return paints

static func release(parent: Node3D, at: Vector3, axis: Vector3, radius: float, arc_degrees: float = 0.0, age: float = 0.0) -> Node3D:
	if age >= 1.2: return null
	if arc_degrees <= 0.0:
		var burst := Fx.impact(parent, at, Palette.colour("fireball"), radius, axis, true)
		if burst != null:
			Fx.seek(burst, age)
		return burst
	var colour := Palette.colour("hellfire_breath")
	var root := Fx.impact(parent, at, colour, radius, Vector3.UP, true)
	if root == null:
		return null
	root.name = "HellfireBlast"
	root.global_basis = _flat(axis)
	root.core.mesh = Stock.mesh("twisted_funnel")
	root.core.position.y = 1.0
	root.core.scale = Vector3(radius * tan(deg_to_rad(arc_degrees) * 0.5), 0.65, radius)
	(root.wave.material_override as ShaderMaterial).set_shader_parameter(&"sector_half", deg_to_rad(arc_degrees) * 0.5)
	(root.mark.material_override as ShaderMaterial).set_shader_parameter(&"sector_half", deg_to_rad(arc_degrees) * 0.5)
	Fx.cast(root, at + Vector3.UP, axis, colour)
	Fx.line(root, at + Vector3.UP, at + Vector3.UP + _flat(axis) * Vector3.FORWARD * radius, colour, 0.3, 0.6)
	var sparks := Fx.particles(root, "elongated_streak", colour, {"amount": 28, "life": 0.5,
		"size": 0.55, "speed": radius * 1.8, "direction": Vector3.FORWARD,
		"spread": arc_degrees * 0.45, "local": true})
	sparks.position.y = 0.9
	Fx.seek(root, age)
	return root
