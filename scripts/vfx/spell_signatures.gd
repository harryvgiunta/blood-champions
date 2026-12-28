extends RefCounted
## Small authored-stock compositions. Their clocks draw, never resolve a hit.
const Stock = preload("res://scripts/vfx/mesh_vfx_materials.gd")
const Palette = preload("res://scripts/vfx/vfx_palette.gd")
const Fx = preload("res://scripts/vfx/mesh_vfx.gd")
const Frames = preload("res://scripts/vfx/action_socket.gd")
const STAFF := ["fireball", "cinder_lance", "bone_spear", "splinter_bolt", "grave_bloom", "orrery_seed", "fire_ray"]
const WARDS := ["focus", "energy_shield", "stone_skin", "ember_ward"]

enum Phase { LOAD, RELEASE, PASS, IMPACT, INTERRUPT }

class Piece:
	var node: MeshInstance3D
	var at := Vector3.ZERO
	var travel := Vector3.ZERO
	var turn := Vector3.ZERO
	var rotation := Vector3.ZERO
	var size := Vector3.ONE
	var growth := Vector3.ONE
	var delay := 0.0

class Assembly extends Fx.Assembly:
	var phase := Phase.RELEASE
	var pieces: Array[Piece] = []
	var paints: Array[ShaderMaterial] = []

	func _process(delta: float) -> void:
		age += delta
		if age >= seconds:
			queue_free()
			return
		pose()

	func pose() -> void:
		var t := clampf(age / seconds, 0.0, 1.0)
		var loading := phase == Phase.LOAD
		for paint in paints:
			paint.set_shader_parameter(&"charge_progress", t if loading else 1.0)
			paint.set_shader_parameter(&"dissolve_progress", 0.0 if loading else Fx.Timing.erode(t, 0.46))
		for piece in pieces:
			var p := clampf((t - piece.delay) / (1.0 - piece.delay), 0.0, 1.0)
			var motion := smoothstep(0.0, 1.0, p) if loading else Fx.Timing.out_expo(p)
			piece.node.visible = t >= piece.delay
			piece.node.position = piece.at + piece.travel * motion
			piece.node.rotation = piece.rotation + piece.turn * motion
			piece.node.scale = piece.size * Vector3.ONE.lerp(piece.growth, motion)

static func _assembly(parent: Node3D, id: String, phase: Phase, seconds: float) -> Assembly:
	var root := Assembly.new()
	root.name = "Spell_" + id
	root.phase = phase
	root.seconds = seconds
	parent.add_child(root)
	root.add_to_group(Fx.EFFECTS)
	var paint := Stock.material(Palette.colour(id))
	paint.set_shader_parameter(&"displacement", 0.018 if id in ["fireball", "ember_ward"] else 0.0)
	paint.set_shader_parameter(&"hot_hdr", 1.8)
	paint.set_shader_parameter(&"rim_energy", 0.45)
	root.paints.append(paint)
	if id == "orrery_seed":
		var heart := Stock.material(Color("ffc458"))
		heart.set_shader_parameter(&"displacement", 0.0)
		heart.set_shader_parameter(&"hot_hdr", 2.2)
		root.paints.append(heart)
	return root

## Dimensions are in metres before rotation; immutable stock meshes stay shared.
static func _piece(root: Assembly, mesh_id: String, at: Vector3, size: Vector3,
		rotation := Vector3.ZERO, travel := Vector3.ZERO, turn := Vector3.ZERO,
		growth := Vector3.ONE, delay := 0.0, paint := 0) -> Piece:
	var piece := Piece.new()
	piece.node = Stock.node(root, mesh_id, root.paints[paint], mesh_id)
	piece.at = at
	piece.travel = travel
	piece.rotation = rotation
	piece.turn = turn
	piece.size = size / piece.node.mesh.get_aabb().size
	piece.growth = growth
	piece.delay = delay
	root.pieces.append(piece)
	return piece

## A gather and its release use the same silhouette but opposite assembly motion.
static func cast(parent: Node3D, id: String, pose: Transform3D, seconds := 0.0, interrupted := false) -> Assembly:
	var phase := Phase.LOAD if seconds > 0.0 else (Phase.INTERRUPT if interrupted else Phase.RELEASE)
	var root := _assembly(parent, id, phase, seconds if seconds > 0.0 else 0.62)
	root.global_transform = pose.orthonormalized()
	var load := phase == Phase.LOAD
	match id:
		"fireball":
			_piece(root, "fractured_orb", Vector3.ZERO, Vector3.ONE * 0.36,
				Vector3.ZERO, Vector3.ZERO, Vector3(0.4, 0.6, 0), Vector3.ONE * (1.25 if load else 0.65))
			for i in 4:
				var a := i * TAU / 4.0 + 0.4
				var radial := Vector3(cos(a), sin(a), 0.28 * (1 if i % 2 == 0 else -1))
				_piece(root, "fractured_orb", radial * (0.38 if load else 0.16), Vector3.ONE * 0.24,
					Vector3(a, 0, a), radial * (-0.22 if load else 0.30), Vector3(0.4, -0.7, 0.5))
		"cinder_lance":
			_piece(root, "energy_spike", Vector3(0, 0, -0.24), Vector3(0.075, 0.075, 0.90),
				Vector3.ZERO, Vector3(0, 0, -0.30) if not load else Vector3.ZERO,
				Vector3.ZERO, Vector3(1, 1, 1.30) if load else Vector3(0.45, 0.45, 1.2))
			for i in 2:
				_piece(root, "warped_torus", Vector3(0, 0, 0.18 + i * 0.22), Vector3(0.21, 0.025, 0.21),
					Vector3(PI * 0.5, 0, 0), Vector3(0, 0, -0.24 if load else 0.16),
					Vector3.ZERO, Vector3.ONE * (0.75 if load else 1.1), i * 0.12)
		"bone_spear":
			for i in 3:
				var z := 0.22 - i * 0.29
				var slide := Vector3(0, 0, -0.18 - i * 0.025)
				_piece(root, "crystal_shard", Vector3(0, 0, z), Vector3(0.14, 0.12, 0.36),
					Vector3.ZERO, slide, Vector3(0, 0.08 * (i - 1), 0), Vector3.ONE, i * 0.08)
				for side in [-1.0, 1.0]:
					_piece(root, "sharp_splinter", Vector3(side * 0.13, 0, z + 0.09), Vector3(0.09, 0.07, 0.32),
						Vector3(0, side * -0.72, 0), slide + Vector3(side * (-0.035 if load else 0.06), 0, 0),
						Vector3(0, side * (0.22 if load else -0.28), 0), Vector3.ONE, i * 0.08)
		"splinter_bolt":
			for i in 5:
				var side := -1.0 if i % 2 == 0 else 1.0
				var crooked := Vector3(side * (0.08 + i * 0.027), (i % 3 - 1) * 0.055, i * 0.07 - 0.12)
				_piece(root, "sharp_splinter", crooked * (1.7 if load else 1.0), Vector3(0.09, 0.075, 0.36 + i * 0.055),
					Vector3(side * 0.16, side * (0.18 + i * 0.055), i * 0.35),
					-crooked * 0.7 if load else Vector3(0.12 + side * i * 0.07, i * 0.025, -0.25),
					Vector3(0, -side * 0.20 if load else side * 0.45, 0.25))
		"grave_bloom":
			_piece(root, "fractured_orb", Vector3.ZERO, Vector3(0.22, 0.24, 0.32))
			for i in 5:
				var a := i * TAU / 5.0
				var radial := Vector3(cos(a), sin(a), 0)
				_piece(root, "crystal_shard", radial * (0.27 if load else 0.12), Vector3(0.18, 0.10, 0.43),
					Vector3(0, 0, a), -radial * (0.15 if load else 0.035) + Vector3(0, 0, -0.20 if not load else 0),
					Vector3.ZERO, Vector3(1, 1, 1.15))
		"orrery_seed":
			_piece(root, "diamond_ember", Vector3.ZERO, Vector3.ONE * 0.22,
				Vector3.ZERO, Vector3(0, 0, -0.26) if not load else Vector3.ZERO, Vector3(0, 0.9, 0), Vector3.ONE, 0.0, 1)
			for i in 3:
				_piece(root, "warped_torus", Vector3.ZERO, Vector3(0.62, 0.025, 0.62) * (1.3 if load else 1.0),
					Vector3(0.45 + i * 0.7, i * 0.6, i * 0.8), Vector3(0, 0, -0.30) if not load else Vector3.ZERO,
					Vector3(0.25, 0.75 + i * 0.35, -0.2), Vector3.ONE * (0.77 if load else 1.35), i * 0.14)
		"fire_ray":
			_piece(root, "elongated_streak", Vector3(0, 0, -0.22), Vector3(0.025, 0.025, 0.44),
				Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3(1, 1, 1.4))
			for i in 3:
				var a := i * TAU / 3.0
				var radial := Vector3(cos(a), sin(a), 0)
				_piece(root, "energy_spike", radial * (0.20 if load else 0.075), Vector3(0.065, 0.055, 0.20),
					Vector3(0, 0, a), radial * (-0.125 if load else 0.10) + Vector3(0, 0, 0.10 if not load else 0))
		"focus":
			for side in [-1.0, 1.0]:
				_piece(root, "slash_arc", Vector3(side * 0.22, 0, -0.22), Vector3(0.75, 0.022, 0.32),
					Vector3(PI * 0.5, 0, side * 0.7), Vector3(-side * 0.20, 0, -0.12),
					Vector3(0, 0, side * -0.45), Vector3.ONE * (0.85 if load else 0.45))
		"energy_shield":
			for i in 3:
				_piece(root, "slash_arc", Vector3(0, (i - 1) * 0.25, -0.32), Vector3(1.10, 0.075, 0.55),
					Vector3(0.3, 0, 0), Vector3(0, 0.08, -0.14), Vector3(0.25, 0, 0),
					Vector3(1.2, 1, 1.1) if not load else Vector3(1.0, 1, 0.8), i * 0.10)
		"stone_skin":
			for i in 5:
				var a := i * TAU / 5.0
				_piece(root, "crystal_shard", Vector3(cos(a) * 0.36, -0.72, sin(a) * 0.29), Vector3(0.23, 0.12, 0.34),
					Vector3(PI * 0.5, a, 0.25), Vector3(0, 0.24 if load else 0.48, 0),
					Vector3(0.2, 0, -0.15), Vector3.ONE, i * 0.06)
		"ember_ward":
			for i in 5:
				var a := i * TAU / 5.0
				_piece(root, "energy_spike", Vector3(cos(a) * 0.34, -0.25, sin(a) * 0.30), Vector3(0.16, 0.10, 0.48),
					Vector3(PI * 0.5, 0, 0.16 * cos(a)), Vector3(0, 0.22 if load else 0.62, 0),
					Vector3(0, 0.3, -0.12 * cos(a)), Vector3(0.75, 0.85, 1.25), i * 0.08)
	if interrupted:
		root.seconds = 0.22
		for piece in root.pieces:
			piece.travel = -piece.at * 0.5
			piece.turn *= 0.15
			piece.growth = Vector3.ONE * 0.12
			piece.delay = 0.0
	root.pose()
	return root

## Local Y is the supplied receiving normal. No probing or invented floor plane.
static func contact(parent: Node3D, id: String, at: Vector3, outward: Vector3,
		radius: float, continues: bool, terrain: bool) -> Assembly:
	var root := _assembly(parent, id, Phase.PASS if continues else Phase.IMPACT, 0.34 if continues else 0.85)
	root.radius = radius
	root.global_position = at
	if outward.is_finite() and not outward.is_zero_approx():
		var normal := outward.normalized()
		var x := normal.cross(Vector3.UP if absf(normal.y) < 0.95 else Vector3.FORWARD).normalized()
		root.global_basis = Basis(x, normal, x.cross(normal))
	var reach := 0.28 if continues else (radius if radius > 0.0 else 0.55)
	match id:
		"fireball":
			# Billowing multi-lobe organic fire core + rolling fiery cloud puffs (no faceted polygon orbs!).
			var core_blob := _piece(root, "fractured_orb", Vector3.ZERO,
				Vector3.ONE * (0.28 if continues else minf(0.82, reach * 0.62)),
				Vector3(0.0, 0.4, 0.0), Vector3.UP * (reach * 0.24),
				Vector3(0.15, 0.85, -0.10), Vector3.ONE * 1.48)
			core_blob.node.mesh = Stock.fire_blob_mesh()
			(core_blob.node.material_override as ShaderMaterial).set_shader_parameter(&"displacement", 0.0)
			(core_blob.node.material_override as ShaderMaterial).set_shader_parameter(&"blob_boil", 0.26)
			for i in (2 if continues else 4):
				var a := i * TAU / (2.0 if continues else 4.0) + 0.35
				var radial := Vector3(cos(a), 0.24 + 0.16 * (i % 2), sin(a))
				var lobe := _piece(root, "fractured_orb", radial * 0.08,
					Vector3.ONE * (0.20 if continues else minf(0.54, reach * 0.42)),
					Vector3(0.0, a, 0.0), radial * reach * 0.56 + Vector3.UP * (0.18 * (i % 2)),
					Vector3(0.2, -0.5, 0.15), Vector3.ONE * 1.32, i * 0.03)
				lobe.node.mesh = Stock.fire_blob_mesh()
				(lobe.node.material_override as ShaderMaterial).set_shader_parameter(&"displacement", 0.0)
				(lobe.node.material_override as ShaderMaterial).set_shader_parameter(&"blob_boil", 0.26)
			if not continues:
				Fx.spawn_fire_puffs(root, Color("ff6c1e"), maxf(0.85, reach * 0.85), 16, 10)
			else:
				Fx.spawn_fire_puffs(root, Color("ff7828"), 0.55, 6, 0)
		"cinder_lance", "fire_ray":
			var ray := id == "fire_ray"
			for i in (3 if continues or ray else 6):
				var fan := Vector3((i - 2) * 0.12, 0.7 + i * 0.06, (i % 2 - 0.5) * 0.17).normalized()
				_piece(root, "elongated_streak", Vector3.UP * 0.025, Vector3(0.025, 0.025, 0.18 if ray else 0.32),
					Frames.axis(fan).get_euler(), fan * (minf(reach, 0.35) if ray else reach), Vector3.ZERO, Vector3(0.6, 0.6, 0.6), i * 0.035)
		"bone_spear":
			for i in (3 if continues else 7):
				var side := -1.0 if i % 2 == 0 else 1.0
				var fan := Vector3(side * (0.3 + i * 0.07), 0.3 + i * 0.06, (i % 3 - 1) * 0.15)
				_piece(root, "crystal_shard", Vector3(side * 0.05, 0.04, 0), Vector3(0.10, 0.08, 0.16 + i * 0.02),
					Vector3(0.4, side * 0.6, 0), fan * reach, Vector3(side * 1.4, 0.5, side * 0.7))
		"splinter_bolt":
			for i in (3 if continues else 6):
				var fan := Vector3(-0.22 + i * 0.19, 0.2 + i * 0.09, (i % 3 - 1) * 0.16)
				_piece(root, "sharp_splinter", Vector3.ZERO, Vector3(0.065, 0.045, 0.22 + i * 0.035),
					Vector3(i * 0.12, i * 0.31, 0.3), fan * reach, Vector3(i * 0.15, 0.9, -0.6))
		"grave_bloom":
			_piece(root, "fractured_orb", Vector3.UP * 0.08, Vector3.ONE * (0.13 if continues else 0.24))
			for i in (3 if continues else 6):
				var a := i * TAU / (3.0 if continues else 6.0)
				var radial := Vector3(cos(a), 0, sin(a))
				_piece(root, "crystal_shard", radial * 0.08 + Vector3.UP * 0.14, Vector3(0.22, 0.10, 0.42) * (0.5 if continues else 1.0),
					Vector3(PI * 0.42, -a - PI * 0.5, 0), radial * reach * 0.48 + Vector3.UP * 0.08,
					Vector3(-PI * 0.42, 0, 0), Vector3(1.2, 1, 1.2), i * 0.035)
			if terrain and not continues and outward.is_finite() and not outward.is_zero_approx() and outward.normalized().y >= 0.48:
				for i in 4:
					var a := i * TAU / 4.0 + 0.3
					var radial := Vector3(cos(a), 0, sin(a))
					var tendril := _piece(root, "sharp_splinter", radial * 0.06 + Vector3.UP * 0.035,
						Vector3(0.055, 0.035, reach * 0.60), Vector3(0, -a - PI * 0.5, 0),
						radial * reach * 0.30, Vector3.ZERO, Vector3(1, 1, 1.2), 0.18)
					if root.mark == null: root.mark = tendril.node
		"orrery_seed":
			_piece(root, "diamond_ember", Vector3.UP * 0.12, Vector3.ONE * (0.12 if continues else 0.25),
				Vector3.ZERO, Vector3.UP * reach * 0.20, Vector3(0, 1.1, 0), Vector3.ONE * 0.5, 0.0, 1)
			for i in (2 if continues else 3):
				_piece(root, "warped_torus", Vector3.UP * 0.12, Vector3(0.32, 0.024, 0.32),
					Vector3(0.55 + i * 0.5, i * 0.8, i * 0.65), Vector3((i - 1) * reach * 0.20, reach * 0.25, 0),
					Vector3(0.4, 1.3 + i * 0.5, 0.3), Vector3.ONE * (1.6 if continues else maxf(1.6, reach * 2.5)), i * 0.15)
	root.pose()
	return root
