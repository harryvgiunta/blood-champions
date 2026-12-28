extends RefCounted
## Receipt-only presentation. No effect clock can book damage or invent contact.
const Stock = preload("res://scripts/vfx/mesh_vfx_materials.gd")
const Fx = preload("res://scripts/vfx/mesh_vfx.gd")
const Elements = preload("res://scripts/elements.gd")
const Palette = preload("res://scripts/vfx/vfx_palette.gd")
const Aura = preload("res://scripts/roguelite/proc_aura.gd")
const Discharge = preload("res://scripts/vfx/proc_discharge.gd")
const Goods = preload("res://scripts/warband/armory_goods.gd")
const Radiance = preload("res://scripts/world/item_radiance.gd")
const BLOOD: Color = Palette.COLOURS["proc_blood"]
const SPARK: Color = Palette.COLOURS["proc_spark"]
const HEAL: Color = Palette.COLOURS["proc_heal"]
const GOLD: Color = Palette.COLOURS["proc_gold"]


static func lightning(parent: Node3D, from: Vector3, to: Vector3,
		colour: Color = BLOOD) -> void:
	Discharge.draw(parent, "ProcLightning", from, [to], colour)


static func ring(parent: Node3D, at: Vector3, colour: Color = BLOOD,
		size: float = 2.0, _hold: float = 0.26) -> void:
	_impact(parent, at, colour, size, "ProcRing", true)


static func flare(parent: Node3D, at: Vector3, colour: Color = SPARK,
		size: float = 0.5) -> void:
	_impact(parent, at, colour, size, "ProcFlare")


static func contact(parent: Node3D, at: Vector3, colour: Color, normal: Vector3, terrain: bool) -> void:
	Fx.impact(parent, at, colour, 0.4, normal, terrain)


## Gear is already granted. Show the actual slot leaving the lid, not a second
## (unclaimable) choice or a plaque. Both peers render the same catalog ID.
static func loot_pop(parent: Node3D, from: Vector3, hover: Vector3, to: Vector3,
		item_id: String, colour: Color) -> void:
	if parent == null or not is_instance_valid(parent):
		return
	var piece := Goods.build(item_id)
	if piece == null:
		return
	Radiance.apply(piece, colour, {})
	for child in piece.get_children():
		if child is GeometryInstance3D:
			child.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var node := Node3D.new()
	node.name = "LootPop"
	parent.add_child(node)
	node.top_level = true
	node.global_position = from
	node.add_child(piece)
	var spin := piece.create_tween()
	spin.tween_property(piece, "rotation:y", TAU, 1.3)
	var tween := node.create_tween()
	tween.tween_property(node, "global_position", hover, 0.30) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_interval(0.6)
	tween.tween_property(node, "global_position", to, 0.34) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(node, "scale", Vector3.ONE * 0.3, 0.34)
	tween.tween_callback(node.queue_free)


## A receipt's travel-only echo (Fortune thrown weapons). The destination is
## not a hit promise: this has a launch flash and a continuous wake, no arrival.
class Echo extends Node3D:
	var start := Vector3.ZERO
	var stop := Vector3.ZERO
	var seconds := 0.2
	var age := 0.0
	var trail: Fx.Line
	var core: Fx.Flight
	func _process(delta: float) -> void:
		age += delta
		global_position = start.lerp(stop, minf(age / seconds, 1.0))
		trail.set_endpoints(global_position.move_toward(start, 1.6), global_position)
		if age >= seconds:
			var erosion := Fx.Timing.out_expo((age - seconds) / 0.16)
			(trail.material_override as ShaderMaterial).set_shader_parameter(&"dissolve_progress", erosion)
			if core != null:
				(core.material_override as ShaderMaterial).set_shader_parameter(&"dissolve_progress", erosion)
		if age >= seconds + 0.16:
			queue_free()


class RootedSpike extends Fx.Assembly:
	var height := 1.0
	func _process(delta: float) -> void:
		if age + delta < 0.0:
			age += delta
			return
		if age < 0.0:
			delta += age
			age = 0.0
		super(delta)
		if core != null:
			(core.material_override as ShaderMaterial).set_shader_parameter(&"deformation", Vector3.ONE)
			core.position.y = height * 0.5 * Fx.Timing.punch(clampf(age / core_seconds, 0.0, 1.0))


static func arc_blade(parent: Node3D, from: Vector3, to: Vector3, colour: Color) -> void:
	if not is_instance_valid(parent) or from.distance_squared_to(to) < 0.0001: return
	var root := Echo.new()
	root.name = "ProcArcBlade"
	root.start = from
	root.stop = to
	root.seconds = clampf(from.distance_to(to) / 24.0, 0.14, 0.30)
	parent.add_child(root)
	root.top_level = true
	root.global_position = from
	var axis := (to - from).normalized()
	root.global_basis = Basis.looking_at(axis, Vector3.RIGHT if absf(axis.y) > 0.98 else Vector3.UP)
	var blade := Fx.flight(root, colour, "slash_arc")
	root.core = blade
	blade.scale = Vector3(0.5, 0.5, 0.35)
	(blade.material_override as ShaderMaterial).set_shader_parameter(&"spin", 22.0)
	root.trail = Fx.line(root, from, from, colour, 0.12, 0.0, true)
	root.trail.top_level = true


static func nova_ring(parent: Node3D, at: Vector3, colour: Color, count: int) -> void:
	var root := _impact(parent, at, colour, 1.65, "ProcNovaRing", true)
	if root == null: return
	root.core.scale.y *= 0.45
	Fx.particles(root, "sharp_splinter", colour, {"amount": clampi(count, 4, 24),
		"size": 0.3, "speed": 5.0, "direction": Vector3.UP, "spread": 90.0, "gravity": Vector3.DOWN})


static func chain_web(parent: Node3D, from: Vector3, points: Array, colour: Color) -> void:
	Discharge.draw(parent, "ProcChainWeb", from, points, colour)


## Anticipation only. The projectile's resolved detonation owns the burst.
static func bomb_charge(parent: Node3D, at: Vector3, radius: float,
		delay: float, colour: Color) -> Node3D:
	if not is_instance_valid(parent): return null
	var root := Fx.charge(parent, at, colour, maxf(delay, 0.01))
	root.name = "ProcBombCharge"
	var support := floor_support(parent, at)
	if not support.is_empty():
		Fx.ground(root, support_pose(support), maxf(radius, 1.0), colour, maxf(delay, 0.01))
	return root


static func blast_front(parent: Node3D, at: Vector3, radius: float, colour: Color) -> void:
	var root := _impact(parent, at, colour, radius, "ProcBlastFront", true)
	if root != null: root.core.scale.y *= 0.92


## Tendrils reach the contacts the host paid, not a second local target search.
static func element_burst(parent: Node3D, at: Vector3, radius: float, element: String, points: Array) -> void:
	var colour := Elements.tint(element)
	var root := _impact(parent, at, colour, radius, "Proc" + element.capitalize() + "Burst", true)
	if root == null: return
	match element:
		Elements.FIRE:
			Fx.spawn_fire_puffs(root, Color("ff6418"), radius * 1.12, 16, 10)
			Fx.particles(root, "diamond_ember", Color("ff8c28"), {"amount": 22, "size": 0.16,
				"life": 0.92, "speed": 5.2, "spread": 72.0, "gravity": Vector3.UP * 1.4})
		Elements.ICE:
			root.core.scale.y *= 0.24
			Fx.particles(root, "crystal_shard", colour, {"amount": 24, "size": 0.54,
				"speed": 4.0, "spread": 85.0, "gravity": Vector3.DOWN * 7.0})
		Elements.NATURE:
			root.core.scale *= Vector3(0.32, 0.56, 0.32)
			var roots := Node3D.new()
			root.add_child(roots)
			roots.position.y = 0.14
			var start := roots.global_position
			for tip: Vector3 in points:
				var reach := tip - start
				var side := Vector3(-reach.z, 0, reach.x)
				var bend := side * 0.12 + Vector3.UP * 0.22
				_branch(roots, start, tip, bend, 0.12, colour)
				var fork := start + reach * 0.5 + bend
				_branch(roots, fork, tip + side * 0.25 + Vector3.UP * 0.28, -bend * 0.6, 0.065, colour)
			roots.scale = Vector3.ONE * 0.05
			roots.create_tween().tween_property(roots, "scale", Vector3.ONE, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


static func _branch(parent: Node3D, start: Vector3, tip: Vector3, bend: Vector3, width: float, colour: Color) -> void:
	var branch := Fx.line(parent, start, tip, colour, width, 0.9, true)
	var span := tip - start
	# The trail mesh narrows at point zero, so grow from the other end.
	branch.points[0] = span
	branch.points[1] = span * 0.76 - bend * 0.18
	branch.points[2] = span * 0.5 + bend
	branch.points[3] = span * 0.24 + bend * 0.32
	branch.points[4] = Vector3.ZERO
	branch.custom_aabb = branch.custom_aabb.grow(bend.length())
	var paint := branch.material_override as ShaderMaterial
	paint.set_shader_parameter(&"path_points", branch.points)
	paint.set_shader_parameter(&"path_count", 5)
	paint.set_shader_parameter(&"tail_erosion", 0.0)
	paint.set_shader_parameter(&"hot_color", Color("d6ff82"))
	paint.set_shader_parameter(&"edge_color", Color("563019"))


static func splash_gout(parent: Node3D, at: Vector3, radius: float, colour: Color) -> void:
	var root := _impact(parent, at, colour, radius, "ProcSplashGout", true)
	if root == null: return
	root.core.mesh = Stock.mesh("twisted_funnel")
	root.core.rotation.x = PI * 0.5
	root.core.scale = Vector3(radius * 0.5, radius * 0.5, 0.65)
	Fx.particles(root, "diamond_ember", colour, {"amount": 24, "size": 0.16,
		"life": 0.65, "speed": 4.0, "spread": 70.0, "gravity": Vector3.DOWN * 9.4})


static func spike_ring(parent: Node3D, at: Vector3, radius: float, colour: Color) -> void:
	var root := _impact(parent, at, colour, radius, "ProcSpikeRing", true)
	if root == null: return
	root.core.scale.y *= 0.4
	for i in 6:
		var angle := TAU * i / 6.0
		var foot := at + Vector3(cos(angle), 0.0, sin(angle)) * radius * 0.78
		var support := floor_support(parent, foot)
		if support.is_empty(): continue
		var spike := RootedSpike.new()
		root.add_child(spike)
		spike.global_transform = support_pose(support)
		spike.seconds = 0.85
		spike.core_seconds = 0.75
		spike.age = -0.04 * i
		spike.core = Stock.node(spike, "energy_spike", Stock.material(colour), "Thorn")
		spike.height = 0.8 + float(i % 3) * 0.15
		spike.core.rotation.x = PI * 0.5
		spike.core.scale = Vector3(0.35, 0.35, spike.height)
		(spike.core.material_override as ShaderMaterial).set_shader_parameter(&"scale_punch", 0.0)
		(spike.core.material_override as ShaderMaterial).set_shader_parameter(&"displacement_axes", Vector3(1, 1, 0))


## The travelling damage crest is ProcProjectile; this is its release only.
static func shockwave_arc(parent: Node3D, origin: Vector3, forward: Vector3, colour: Color) -> void:
	if not is_instance_valid(parent): return
	Fx.cast(parent, origin + Vector3.UP * 0.9 + forward * 1.2, forward, colour)


static func whirl_vortex(parent: Node3D, at: Vector3, radius: float, colour: Color) -> void:
	var root := _impact(parent, at, colour, radius, "ProcWhirlVortex", true)
	if root == null: return
	root.core.mesh = Stock.mesh("twisted_funnel")
	root.core.rotation.x = PI * 0.5
	root.core.scale = Vector3(radius * 0.8, radius * 0.8, radius * 0.6)
	var spin := root.create_tween()
	spin.tween_property(root.core, "rotation:y", TAU * 0.8, root.core_seconds)


static func zone_field(parent: Node3D, at: Vector3, radius: float,
		seconds: float, colour: Color) -> Node3D:
	if not is_instance_valid(parent): return null
	var field := Aura.new()
	field.configure(colour, radius, seconds)
	field.position = parent.to_local(at)
	parent.add_child(field)
	return field


static func heal_motes(parent: Node3D, at: Vector3, colour: Color, power: float) -> void:
	if not is_instance_valid(parent): return
	var root := Fx.cast(parent, at + Vector3.UP * 1.05, Vector3.UP, colour)
	root.name = "ProcHealMotes"
	Fx.particles(root, "diamond_ember", colour, {"amount": int(12 + clampf(power, 0, 3) * 8),
		"size": 0.12, "speed": 1.8, "radius": 0.8, "inward": true, "gravity": Vector3.UP * 0.6})


static func gold_glints(parent: Node3D, at: Vector3, colour: Color, power: float) -> void:
	var root := _impact(parent, at + Vector3.UP * 0.75, colour, 0.4, "ProcGoldGlints")
	if root == null: return
	root.core.mesh = Stock.mesh("diamond_ember")
	Fx.particles(root, "sharp_splinter", colour, {"amount": int(8 + clampf(power, 0, 3) * 4),
		"size": 0.18, "life": 0.62, "speed": 4.6, "spread": 52.0, "gravity": Vector3.DOWN * 14.0})


static func bleed_drip(parent: Node3D, at: Vector3, seconds: float, colour: Color) -> void:
	var field := zone_field(parent, at, 0.55, seconds, colour) as Aura
	if field == null: return
	field.name = "ProcBleedDrip"
	var drops := Fx.particles(field, "diamond_ember", colour, {"amount": 3, "life": 0.35,
		"size": 0.10, "speed": 0.5, "direction": Vector3.DOWN, "spread": 14.0,
		"gravity": Vector3.DOWN * 11.0, "one_shot": false})
	drops.position = Vector3.UP * 0.92
	field.emitters.append(drops)


static func wound_sear(parent: Node3D, at: Vector3, colour: Color) -> void:
	_double(parent, at + Vector3.UP * 1.05, colour, 0.17, 0.4, 0.3, "ProcWoundSear")


static func level_pillar(parent: Node3D, at: Vector3, colour: Color) -> void:
	var root := _impact(parent, at, colour, 1.7, "ProcLevelPillar", true)
	if root == null: return
	Fx.line(root, at, at + Vector3.UP * 6.0, colour, 0.32, 1.0)
	Fx.particles(root, "diamond_ember", colour, {"amount": 16, "life": 1.0,
		"size": 0.25, "speed": 6.0, "spread": 8.0, "gravity": Vector3.UP})




static func _double(parent: Node3D, at: Vector3, colour: Color, gap: float,
		first: float, second: float, label: String) -> void:
	var root := _impact(parent, at, colour, first, label)
	if root == null: return
	var clock := root.create_tween()
	clock.tween_interval(gap)
	clock.tween_callback(func() -> void: Fx.impact(root, at, colour, second))


static func crit_star(parent: Node3D, at: Vector3, colour: Color) -> void:
	var root := _impact(parent, at, colour, 0.85, "ProcCritStar")
	if root == null: return
	root.core.mesh = Stock.mesh("flash_star")
	root.core_seconds = 0.26
	for i in 6:
		var angle := TAU * i / 6.0
		var direction := Vector3(cos(angle), 0.55, sin(angle)).normalized()
		Fx.line(root, at + direction * 0.2, at + direction * 1.4, colour, 0.07, 0.26, true)


static func kill_pop(parent: Node3D, at: Vector3, colour: Color, power: float) -> void:
	var root := _impact(parent, at + Vector3.UP * 0.45, colour, 0.7 + clampf(power, 0, 3) * 0.3,
		"ProcKillPop", true)
	if root == null: return
	(root.core.material_override as ShaderMaterial).set_shader_parameter(&"edge_color", Color("240916"))


## Ground evidence is visual-only. Never alter the proc's booked centre/radius.
static func floor_support(parent: Node3D, at: Vector3) -> Dictionary:
	if not parent.is_inside_tree() or not at.is_finite(): return {}
	var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.3, at + Vector3.DOWN * 6.0, 1)
	var hit := parent.get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty() or (hit.normal as Vector3).y < 0.5: return {}
	return hit


static func support_pose(hit: Dictionary) -> Transform3D:
	var normal: Vector3 = hit.normal
	return Transform3D(Basis(Quaternion(Vector3.UP, normal)), hit.position + normal * 0.035)


static func _impact(parent: Node3D, at: Vector3, colour: Color, radius: float,
		label: String, ground := false) -> Fx.Assembly:
	if not is_instance_valid(parent): return null
	var root := Fx.impact(parent, at, colour, radius)
	root.name = label
	if ground:
		var support := floor_support(parent, at)
		if not support.is_empty():
			var ink := Stock.material(colour, Stock.RING)
			ink.set_shader_parameter(&"ground_stamp", true)
			ink.set_shader_parameter(&"inner_radius", 0.0)
			ink.set_shader_parameter(&"energy_strength", 0.45)
			root.mark = Stock.node(root, "rune_disc", ink, "GroundMark")
			root.mark.global_transform = support_pose(support)
			root.mark.scale *= Vector3.ONE * radius * 0.72
	return root
