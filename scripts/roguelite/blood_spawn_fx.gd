extends RefCounted
## Presentation only. `at` is a world-space foot point; radius is in metres, not
## a mesh diameter. No world timers, gameplay callbacks, lights or collision.

const Rupture = preload("res://scripts/roguelite/blood_spawn_rupture.gdshader")
const Sounds = preload("res://scripts/audio/sfx.gd")
const SECONDS := 0.84
const BURST_LIMIT := 8
const SPOKES := 80
const FLOOR_BIAS := 0.055

static var _crown: ArrayMesh
static var _bead: SphereMesh


## One per arming body. Keep the silhouette level and in metres even under a
## rotated/scaled parent. The fuse is on the same physics clock as the body.
class FuseRing extends MeshInstance3D:
	var anchor: Node3D
	var seconds: float
	var elapsed := 0.0
	var ink: ShaderMaterial

	func _physics_process(delta: float) -> void:
		elapsed += delta
		if elapsed >= seconds or anchor.is_queued_for_deletion():
			hide()
			queue_free()
			return
		global_position = anchor.global_position
		ink.set_shader_parameter(&"phase", elapsed / seconds)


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
	ring.ink = _ink(1)
	ring.mesh = _boundary(_island(parent), parent.global_position, radius, 0.84)
	ring.material_override = ring.ink
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.top_level = true
	parent.add_child(ring)
	ring.global_transform = Transform3D(Basis.IDENTITY, parent.global_position)
	ring.tree_exiting.connect(ring.queue_free, CONNECT_ONE_SHOT)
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
	root.tree_exiting.connect(root.queue_free, CONNECT_ONE_SHOT)

	var rim_ink := _ink(2)
	_show_mesh(root, _boundary(island, at, radius, 0.64), rim_ink)
	var skin := _ink(0)
	var canopy := _show_mesh(root, _membrane(), skin)
	var breadth := minf(radius * 0.82, 2.8)
	var height := clampf(radius * 0.76, 0.55, 2.3)
	canopy.scale = Vector3(breadth, height, breadth)
	canopy.rotation.y = fposmod(at.x * 2.13 + at.z * 0.79, TAU)
	canopy.extra_cull_margin = 0.6
	var clock := root.create_tween().set_parallel(true)
	clock.tween_property(skin, "shader_parameter/phase", 1.0, SECONDS)
	clock.tween_property(rim_ink, "shader_parameter/phase", 1.0, SECONDS)
	_drops(root, height, clock)
	clock.chain().tween_callback(root.queue_free)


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


static func _ink(kind: int) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = Rupture
	material.set_shader_parameter(&"kind", kind)
	material.set_shader_parameter(&"phase", 0.0)
	return material


static func _show_mesh(root: Node3D, mesh: Mesh, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(node)
	return node


static func _boundary(stage: Node3D, at: Vector3, radius: float, inset: float) -> ArrayMesh:
	# Conform both rails to the cave's own floor field. Preserve the supplied
	# foot height on a raised terrace, which isn't part of that field.
	var origin := Vector2.ZERO
	var floor_y := at.y
	if stage != null:
		origin = Vector2(at.x - stage.global_position.x, at.z - stage.global_position.z)
		var floor_at: Vector3 = stage.call(&"floor_point", origin)
		floor_y = floor_at.y
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in SPOKES + 1:
		var s := float(i) / SPOKES
		var radial := Vector2.from_angle(TAU * s)
		for rail in 2:
			var offset := radial * (radius if rail == 1 else radius * inset)
			var y := FLOOR_BIAS
			if stage != null:
				var point: Vector3 = stage.call(&"floor_point", origin + offset)
				y += point.y - floor_y
			surface.set_normal(Vector3.UP)
			surface.set_uv(Vector2(s, float(rail)))
			surface.add_vertex(Vector3(offset.x, y, offset.y))
	for i in SPOKES:
		_quad_indices(surface, i * 2, 2)
	return surface.commit()


static func _quad_indices(surface: SurfaceTool, k: int, stride: int) -> void:
	surface.add_index(k)
	surface.add_index(k + 1)
	surface.add_index(k + stride)
	surface.add_index(k + 1)
	surface.add_index(k + stride + 1)
	surface.add_index(k + stride)


static func _membrane() -> ArrayMesh:
	if _crown != null:
		return _crown
	# One shared, double-sided mesh. Each whorl is made of curved sheets with
	# a pinched foot, a pleat down the spine and a scalloped, overhanging lip.
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 0xAB5CE55
	var base := 0
	const ROWS := 8
	const COLS := 6
	for whorl in 2:
		var sheets := 10 if whorl == 0 else 6
		for i in sheets:
			var angle := TAU * (i + 0.47 * whorl) / sheets + rng.randf_range(-0.12, 0.12)
			var reach := rng.randf_range(0.79, 1.0) * (1.0 - 0.48 * whorl)
			var lift := rng.randf_range(0.64, 0.87) + 0.21 * whorl
			var twist := rng.randf_range(-0.40, 0.40)
			var seed_value := rng.randf()
			for row in ROWS:
				var t := float(row) / (ROWS - 1)
				var crest := sin(t * 2.30)
				for col in COLS:
					var s := float(col) / (COLS - 1)
					var across := 2.0 * s - 1.0
					var a := angle + twist * t + across * (0.19 + 0.17 * crest)
					var r := reach * (0.07 + 0.19 * t + 0.69 * t * t)
					r += 0.045 * crest * cos(across * PI)
					var y := lift * crest + 0.075 * across * across * crest
					y += 0.08 * sin(8.2 * s + 22.0 * seed_value) * t * t * t
					surface.set_uv(Vector2(s, t))
					surface.set_uv2(Vector2(seed_value, 0.0))
					surface.add_vertex(Vector3(cos(a) * r, y, sin(a) * r))
			for row in ROWS - 1:
				for col in COLS - 1:
					_quad_indices(surface, base + row * COLS + col, COLS)
			base += ROWS * COLS
	surface.generate_normals()
	_crown = surface.commit()
	return _crown


static func _drops(root: Node3D, height: float, clock: Tween) -> void:
	if _bead == null:
		_bead = SphereMesh.new()
		_bead.radius = 0.055
		_bead.height = 0.17
		_bead.radial_segments = 6
		_bead.rings = 3
	var dye := StandardMaterial3D.new()
	dye.albedo_color = Color("e76468")
	dye.roughness = 0.39
	dye.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dye.emission_enabled = true
	dye.emission = Color("641029")
	var drops := CPUParticles3D.new()
	drops.emitting = false
	drops.one_shot = true
	drops.explosiveness = 1.0
	drops.amount = 22
	drops.lifetime = SECONDS * 0.94
	drops.direction = Vector3.UP
	drops.spread = 36.0
	drops.gravity = Vector3.DOWN * (height * 12.0)
	drops.initial_velocity_min = height * 3.7
	drops.initial_velocity_max = height * 4.8
	drops.scale_amount_min = 0.56
	drops.scale_amount_max = 1.42
	drops.particle_flag_align_y = true
	drops.mesh = _bead
	drops.material_override = dye
	drops.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	drops.position.y = 0.12 * height
	root.add_child(drops)
	drops.emitting = true
	clock.tween_property(dye, "albedo_color:a", 0.0, SECONDS * 0.36).set_delay(SECONDS * 0.52)
