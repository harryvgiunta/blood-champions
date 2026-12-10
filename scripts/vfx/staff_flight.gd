extends RefCounted
## Prepared stock compositions. The carrier stays at the caller's solved -Z tip;
## only child joints move. No particles, birth flash, or simulation clock.
const Fx = preload("res://scripts/vfx/mesh_vfx.gd")
const Stock = preload("res://scripts/vfx/mesh_vfx_materials.gd")
const Palette = preload("res://scripts/vfx/vfx_palette.gd")

class Flight extends Fx.Flight:
	var school := ""
	var joints: Array[Node3D] = []
	var seats: Array[Vector3] = []
	var angles: Array[Vector3] = []

	func _process(delta: float) -> void:
		age += delta
		# These small, deterministic secondary motions do not move or scale
		# the carrier. Overlapping casts have independent ages and joints.
		for i in joints.size():
			var joint := joints[i]
			var phase := float(i) * 1.7
			match school:
				"fireball":
					var turn := age * 2.2 + phase
					joint.position = seats[i] + Vector3(cos(turn), sin(turn), 0) * 0.025
					joint.rotation.z = angles[i].z + age * (0.7 if i % 2 == 0 else -0.9)
					joint.scale = Vector3.ONE * (1.0 + 0.08 * sin(age * 8.0 + phase))
				"cinder_lance":
					joint.position.z = seats[i].z + 0.045 * sin(age * 11.0 + phase)
					joint.rotation.z = age * (1.8 if i == 0 else -1.3)
				"bone_spear":
					joint.position.x = seats[i].x + 0.025 * sin(age * 7.0 - phase)
					joint.rotation.z = 0.10 * sin(age * 7.0 - phase)
				"splinter_bolt":
					joint.rotation = angles[i] + Vector3(0.05 * sin(age * 13.0 + phase),
						0.07 * sin(age * 9.0 - phase), 0.06 * sin(age * 11.0 + phase))
					joint.position.z = seats[i].z + 0.025 * sin(age * 12.0 + phase)
				"grave_bloom":
					var breath := 1.0 + 0.10 * sin(age * 4.5 + phase * 0.15)
					joint.position = Vector3(seats[i].x * breath, seats[i].y * breath, seats[i].z)
					joint.rotation.y = angles[i].y + 0.055 * sin(age * 4.5 + phase * 0.15)
				"orrery_seed":
					joint.rotation = angles[i] + Vector3(age * (0.8 + 0.35 * i),
						age * (-0.65 if i % 2 == 0 else 0.9), age * (1.1 if i % 2 == 0 else -1.3))

	func joint(at: Vector3, tilt := Vector3.ZERO) -> Node3D:
		var pivot := Node3D.new()
		add_child(pivot)
		pivot.position = at
		pivot.rotation = tilt
		joints.append(pivot)
		seats.append(at)
		angles.append(tilt)
		return pivot

static func _paint(colour: Color, heat := 0.9) -> ShaderMaterial:
	var paint := Stock.material(colour)
	# Coloured hot facets, not a shared white ball hiding the construction.
	paint.set_shader_parameter(&"hot_color", colour.lightened(0.25))
	paint.set_shader_parameter(&"hot_hdr", heat)
	paint.set_shader_parameter(&"rim_energy", 0.30)
	paint.set_shader_parameter(&"displacement", 0.0)
	return paint

static func _piece(parent: Node3D, id: String, paint: ShaderMaterial, title: String,
		size: Vector3, at := Vector3.ZERO, tilt := Vector3.ZERO) -> MeshInstance3D:
	var piece := Stock.node(parent, id, paint, title)
	var bounds := piece.mesh.get_aabb()
	piece.scale = size / bounds.size
	piece.rotation = tilt
	piece.position = at - piece.basis * bounds.get_center()
	return piece

static func make(parent: Node3D, id: String) -> Flight:
	var core := Flight.new()
	core.name = "MeshFlight"
	core.school = id
	var colour := Palette.colour(id)
	var paint := _paint(Color("ffc458") if id == "orrery_seed" else colour,
		1.5 if id in ["fireball", "cinder_lance"] else 0.8)
	var accent := _paint(colour.darkened(0.18), 0.85)
	var mesh_id := "fractured_orb"
	var size := Vector3(0.48, 0.44, 0.52)
	match id:
		"cinder_lance":
			mesh_id = "energy_spike"
			size = Vector3(0.10, 0.10, 1.25)
		"bone_spear":
			mesh_id = "crystal_shard"
			size = Vector3(0.12, 0.12, 0.40)
		"splinter_bolt":
			mesh_id = "sharp_splinter"
			size = Vector3(0.12, 0.13, 0.85)
		"grave_bloom": size = Vector3(0.32, 0.30, 0.48)
		"orrery_seed":
			mesh_id = "diamond_ember"
			size = Vector3(0.22, 0.22, 0.58)
	core.mesh = Stock.mesh(mesh_id)
	core.material_override = paint
	var bounds := core.mesh.get_aabb()
	var shift := Vector3(-bounds.get_center().x, -bounds.get_center().y, -bounds.position.z)
	paint.set_shader_parameter(&"pivot_shift", shift)
	paint.set_shader_parameter(&"deformation", size / bounds.size)
	paint.set_shader_parameter(&"displacement_axes", Vector3(1, 1, 0))
	# Shader-normalised bounds, not the original stock's unshifted bounds.
	core.custom_aabb = AABB(Vector3(-size.x * 0.5, -size.y * 0.5, 0), size).grow(0.01)
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	core.visibility_range_end = 84.0
	parent.add_child(core)
	core.add_to_group(Fx.EFFECTS)
	core.add_to_group(&"mesh_vfx_surfaces")
	match id:
		"fireball":
			for i in 4:
				var angle := i * TAU / 4.0 + 0.4
				var lobe := core.joint(Vector3(cos(angle) * 0.17, sin(angle) * 0.16, 0.32 + 0.045 * (i % 2)))
				_piece(lobe, "fractured_orb", accent, "MoltenLobe", Vector3(0.28, 0.25, 0.30))
		"cinder_lance":
			for i in 2:
				var collar := core.joint(Vector3(0, 0, 0.40 + i * 0.43))
				_piece(collar, "tapered_ring", accent, "AlignedCollar", Vector3(0.24, 0.025, 0.24),
					Vector3.ZERO, Vector3(PI * 0.5, 0, 0))
		"bone_spear":
			var ivory := _paint(Color("e3d4aa"), 0.65)
			for i in 3:
				var vertebra := core.joint(Vector3(0, 0, 0.40 + i * 0.23))
				_piece(vertebra, "diamond_ember", ivory, "Vertebra", Vector3(0.15, 0.13, 0.28))
				for side in [-1.0, 1.0]:
					_piece(vertebra, "crystal_shard", ivory, "SweptBarb", Vector3(0.065, 0.065, 0.36),
						Vector3(side * 0.13, 0, 0.10), Vector3(0, side * -2.3, 0))
		"splinter_bolt":
			var wood := _paint(Color("ae793e"), 0.65)
			for i in 4:
				var side := -1.0 if i % 2 == 0 else 1.0
				var shard := core.joint(Vector3(side * (0.09 + i * 0.025), 0.045 * (i - 1), 0.52 + i * 0.045),
					Vector3(0.10 * (i - 1), side * 0.22, i * 0.7))
				_piece(shard, "sharp_splinter", wood, "CrookedSplinter", Vector3(0.075, 0.09, 0.68 - i * 0.065))
		"grave_bloom":
			for i in 6:
				var angle := i * TAU / 6.0
				var petal := core.joint(Vector3(cos(angle) * 0.15, sin(angle) * 0.15, 0.37),
					Vector3(0, 0.12, angle))
				_piece(petal, "crystal_shard", accent, "ClosedPetal", Vector3(0.13, 0.23, 0.60))
			_piece(core, "tapered_ring", accent, "Calyx", Vector3(0.24, 0.035, 0.24),
				Vector3(0, 0, 0.64), Vector3(PI * 0.5, 0, 0))
		"orrery_seed":
			var gold := _paint(Color("ffc458"), 1.1)
			for i in 3:
				var orbit := core.joint(Vector3(0, 0, 0.44), Vector3(0.65 + i * 0.65, i * 0.85, i * 0.55))
				var diameter := 0.68 + i * 0.045
				_piece(orbit, "warped_torus", accent, "OrbitCage", Vector3(diameter, 0.045, diameter))
				_piece(orbit, "diamond_ember", gold, "OrbitBead", Vector3.ONE * 0.075,
					Vector3(diameter * 0.5, 0, 0))
	core.set_process(DisplayServer.get_name() != "headless")
	return core
