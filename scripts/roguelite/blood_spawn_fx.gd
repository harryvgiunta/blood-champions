extends RefCounted
## Presentation only. Authored Blender boundaries retain the exact world-space
## blast radius and terrain fit; GPU emitters never own damage or spawn clocks.

const Sounds = preload("res://scripts/audio/sfx.gd")
const Fx = preload("res://scripts/vfx/mesh_vfx.gd")
const Stock = preload("res://scripts/vfx/mesh_vfx_materials.gd")
const Palette = preload("res://scripts/vfx/vfx_palette.gd")
const SECONDS := 0.84
const BURST_LIMIT := 8
const FLOOR_BIAS := 0.055



## One per arming body. Keep the silhouette level and in metres even under a
## rotated/scaled parent. The fuse is on the same physics clock as the body.
class FuseRing extends MeshInstance3D:
	var anchor: Node3D
	var seconds: float
	var elapsed := 0.0
	var ink: ShaderMaterial
	var core: MeshInstance3D
	var inward: GPUParticles3D
	var rise: GPUParticles3D

	func _physics_process(delta: float) -> void:
		elapsed += delta
		if elapsed >= seconds or anchor.is_queued_for_deletion():
			hide()
			queue_free()
			return
		global_position = anchor.global_position
		var charge := smoothstep(0.0, seconds, elapsed)
		ink.set_shader_parameter(&"charge_progress", charge)
		core.scale = Vector3.ONE * lerpf(0.24, 0.48, Fx.Timing.out_expo(charge))
		(core.material_override as ShaderMaterial).set_shader_parameter(&"charge_progress", charge)
		inward.amount_ratio = lerpf(0.35, 1.0, clampf(elapsed / seconds, 0.0, 1.0))
		rise.amount_ratio = inward.amount_ratio


static func warning(parent: Node3D, radius: float, seconds: float) -> Node3D:
	if not _live(parent) or not is_finite(radius) or not is_finite(seconds) \
			or radius <= 0.0 or seconds <= 0.0:
		return null
	var old := parent.get_node_or_null(^"BloodFuseBoundary") as FuseRing
	if old != null:
		# A corrected/restarted cue replaces the old radius and clock; it does
		# not leave two competing outlines. A parent leaving the tree cancels it.
		parent.remove_child(old)
		old.queue_free()
	var ring := FuseRing.new()
	ring.name = "BloodFuseBoundary"
	ring.anchor = parent
	ring.seconds = seconds
	ring.ink = Stock.material(Palette.colour("blood_spawn"), Stock.RING)
	ring.ink.set_shader_parameter(&"inner_radius", 0.90)
	ring.ink.set_shader_parameter(&"radius_scale", radius)
	ring.mesh = _boundary(_island(parent), parent.global_position, radius)
	ring.material_override = ring.ink
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.top_level = true
	parent.add_child(ring)
	ring.global_transform = Transform3D(Basis.IDENTITY, parent.global_position)
	var color := Palette.colour("blood_spawn")
	ring.core = Stock.node(ring, "fractured_orb", Stock.material(color), "FuseCore")
	ring.core.position.y = 0.44
	ring.core.scale = Vector3.ONE * 0.24
	ring.inward = Fx.particles(ring, "diamond_ember", color, {"amount": 14, "life": 0.55, "size": 0.09, "radius": radius * 0.85, "speed": radius * 1.4, "inward": true, "one_shot": false})
	ring.rise = Fx.particles(ring, "sharp_splinter", color, {"amount": 12, "life": 0.65, "size": 0.09, "radius": radius * 0.95, "speed": 1.2, "spread": 8.0, "one_shot": false})
	return ring


static func burst(parent: Node3D, at: Vector3, radius: float) -> void:
	if not _live(parent) or not at.is_finite() or not is_finite(radius) or radius <= 0.0:
		return
	# The visual slot cap and the audible chorus are independent budgets.
	Sounds.brood("burst", at)
	var island := _island(parent)
	var stage := island if island != null else parent
	# Slots live on the stage, not on every exploding body or in a static list
	# of scene refs. Queued-for-deletion effects occupy their slot until freed.
	var slot := ""
	for i in BURST_LIMIT:
		var key := "BloodRupture%d" % i
		if not stage.has_node(NodePath(key)):
			slot = key
			break
	if slot.is_empty():
		return
	var root := Node3D.new()
	root.name = slot
	root.top_level = true
	stage.add_child(root)
	root.global_transform = Transform3D(Basis.IDENTITY, at)
	var rim_ink := Stock.material(Palette.colour("blood_spawn"), Stock.RING)
	rim_ink.set_shader_parameter(&"inner_radius", 0.90)
	rim_ink.set_shader_parameter(&"radius_scale", radius)
	_show_mesh(root, _boundary(island, at, radius), rim_ink)
	Fx.impact(root, at, Palette.colour("blood_spawn"), radius, Vector3.UP, true)
	var clock := root.create_tween()
	clock.tween_property(rim_ink, "shader_parameter/dissolve_progress", 1.0, SECONDS).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
	clock.tween_interval(1.4 - SECONDS)
	clock.tween_callback(root.queue_free)


static func _live(node: Node3D) -> bool:
	return is_instance_valid(node) and node.is_inside_tree() and not node.is_queued_for_deletion()


static func _island(from: Node3D) -> Node3D:
	# The run keeps combatants and RogueliteIsland as siblings under world;
	# previews may pass the island itself or just a flat floor anchor.
	var node := from as Node
	while node is Node3D:
		if node.has_method(&"floor_point"):
			return node as Node3D
		var island := node.get_node_or_null(^"RogueliteIsland") as Node3D
		if _live(island) and island.has_method(&"floor_point"):
			return island
		node = node.get_parent()
	return null




static func _show_mesh(root: Node3D, mesh: Mesh, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(node)
	return node


static func _boundary(stage: Node3D, at: Vector3, radius: float) -> ArrayMesh:
	# Deform only the imported ring's vertices. Keep authored topology/UVs and
	# leave the cached source immutable; no runtime primitive reconstruction.
	var origin := Vector2.ZERO
	var floor_y := at.y
	if stage != null:
		origin = Vector2(at.x - stage.global_position.x, at.z - stage.global_position.z)
		var floor_at: Vector3 = stage.call(&"floor_point", origin)
		floor_y = floor_at.y
	var source := Stock.mesh("tapered_ring")
	var fitted := ArrayMesh.new()
	for surface in source.get_surface_count():
		var arrays := source.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for i in vertices.size():
			var p := vertices[i]
			p.x *= radius
			p.z *= radius
			p.y = p.y * 0.25 + FLOOR_BIAS
			if stage != null:
				var point: Vector3 = stage.call(&"floor_point", origin + Vector2(p.x, p.z))
				p.y += point.y - floor_y
			vertices[i] = p
		arrays[Mesh.ARRAY_VERTEX] = vertices
		fitted.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return fitted


class Birth extends Node3D:
	var core: MeshInstance3D
	var collar: MeshInstance3D
	var inward: GPUParticles3D
	var rise: GPUParticles3D
	var released := false

	func sample(at: Vector3, heading: Vector3, loading: bool, progress: float) -> void:
		global_position = at
		global_basis = Basis.looking_at(heading, Vector3.UP)
		var charge := clampf(progress, 0.0, 1.0) if loading else 1.0
		core.scale = Vector3.ONE * lerpf(0.16, 0.42, Fx.Timing.out_expo(charge))
		(core.material_override as ShaderMaterial).set_shader_parameter(&"charge_progress", smoothstep(0.0, 1.0, charge))
		(collar.material_override as ShaderMaterial).set_shader_parameter(&"charge_progress", smoothstep(0.0, 1.0, charge))
		if not loading and not released:
			released = true
			var muzzle := Fx.cast(self, at, heading, Palette.colour("brood_birth"))
			var wake := Fx.line(self, at, at + heading.normalized() * 0.9, Palette.colour("brood_birth"), 0.16, 0.4, true)
			Fx.seek(muzzle, progress)
			Fx.seek(wake, progress)
		collar.rotation.y = progress * 2.0
		inward.amount_ratio = 0.4 + charge * 0.6
		rise.amount_ratio = 0.35 if loading else 1.0


static func birth(parent: Node3D) -> Birth:
	var root := Birth.new()
	root.name = "MatriarchBirth"
	root.top_level = true
	parent.add_child(root)
	var color := Palette.colour("brood_birth")
	root.core = Stock.node(root, "fractured_orb", Stock.material(color), "BirthCore")
	root.collar = Stock.node(root, "warped_torus", Stock.material(color), "BirthVortex")
	root.collar.rotation.x = PI * 0.5
	root.collar.scale = Vector3.ONE * 0.58
	root.inward = Fx.particles(root, "diamond_ember", color, {"amount": 18, "life": 0.55, "size": 0.08, "radius": 0.7, "speed": 1.4, "inward": true, "local": true, "one_shot": false})
	root.rise = Fx.particles(root, "sharp_splinter", color, {"amount": 12, "life": 0.5, "size": 0.075, "speed": 0.8, "spread": 22.0, "local": true, "one_shot": false})
	return root


static func arrival(parent: Node3D, at: Vector3) -> Node3D:
	var root := Fx.impact(parent, at, Palette.colour("brood_birth"), 0.48, Vector3.UP, true)
	root.top_level = true
	root.global_position = at
	root.name = "BroodArrival"
	return root
